#!/system/bin/sh
MODDIR="${0%/*}"
. "$MODDIR/lib/common.sh" || exit 0
. "$MODDIR/lib/crash.sh" || exit 0
. "$MODDIR/lib/history.sh" || exit 0
. "$MODDIR/lib/vector-compat.sh" || exit 0
. "$MODDIR/lib/quarantine.sh" || exit 0
. "$MODDIR/lib/boot-probe.sh" || exit 0
. "$MODDIR/lib/boot-trial.sh" || exit 0
. "$MODDIR/lib/one-shot.sh" || exit 0
. "$MODDIR/lib/safe-mode.sh" || exit 0
. "$MODDIR/lib/softlock.sh" || exit 0
. "$MODDIR/lib/incident.sh" || exit 0
. "$MODDIR/lib/softlock-delta.sh" || exit 0
. "$MODDIR/lib/manual-recovery.sh" || exit 0
. "$MODDIR/lib/forced-recovery.sh" || exit 0
init_state || exit 0
load_config
ID="$(boot_id)"
[ -n "$ID" ] || exit 0
# Refuse to label a different boot successful (or run after a missing boot hook).
# A claimed explicit request owns this boot before any health admission.
if fr_reserved; then
  LOCK="${GUARDIAN_LOCK_DIR:-/dev/lsposed_guardian_service_lock}"
  mkdir "$LOCK" 2>/dev/null || exit 0
  trap 'rmdir "$LOCK" 2>/dev/null || :' EXIT HUP INT TERM
  fr_run || log WARN 'Forced next-boot recovery unresolved; no retry or healthy promotion'
  exit 0
fi
if [ "$MANUAL_RECOVERY_ENABLED" = 1 ] && mr_unresolved && command -v cmd >/dev/null 2>&1; then
  sh "$MODDIR/manual-recovery-monitor.sh" </dev/null >/dev/null 2>&1 &
fi
[ "$(read_first "$BOOT_DIR/pending-id")" = "$ID" ] || { log WARN 'No matching pending boot record'; exit 0; }
LOCK="${GUARDIAN_LOCK_DIR:-/dev/lsposed_guardian_service_lock}"
mkdir "$LOCK" 2>/dev/null || exit 0
trap 'rmdir "$LOCK" 2>/dev/null || :' EXIT HUP INT TERM

in_reconcile_previous || :
in_start || :
in_sample || :
WAITED=0
while ! boot_complete; do
  mr_request_pending && exit 0
  if [ "$WAITED" -ge "$BOOT_WAIT_SECONDS" ]; then
    log WARN 'Boot completion timeout; pending observation preserved'
    mr_request_pending && exit 0
    sm_watchdog_reboot boot-timeout || :
    exit 0
  fi
  sleep 5
  WAITED=$((WAITED + 5))
  in_sample || :
done
log BOOT 'Android boot completed; starting stability checks'
# A pre-failure same-boot scope observation can support crash attribution.
if [ "$SOFTLOCK_DELTA_AUTO" = 1 ]; then
  (history_capture >/dev/null 2>&1 || :) </dev/null >/dev/null 2>&1 &
fi

STABLE=0
PREVIOUS_PID=''
SYSTEMUI_STRIKES=0
ELAPSED=0
while [ "$ELAPSED" -lt "$STABILITY_SECONDS" ]; do
  mr_request_pending && exit 0
  if ! boot_complete; then
    log WARN 'Boot completion flag disappeared; pending observation preserved'
    exit 0
  fi
  if [ "$CHECK_SYSTEMUI" = 1 ]; then
    PID="$(pidof com.android.systemui 2>/dev/null | awk '{print $1}')"
    if [ -z "$PID" ] || { [ -n "$PREVIOUS_PID" ] && [ "$PID" != "$PREVIOUS_PID" ]; }; then
      SYSTEMUI_STRIKES=$((SYSTEMUI_STRIKES + 1))
      log WARN "SystemUI instability observed ($SYSTEMUI_STRIKES/3)"
      if [ "$SYSTEMUI_STRIKES" -ge 3 ]; then
        log WARN 'SystemUI crash loop: pending boot deliberately not marked stable'
        mr_request_pending && exit 0
        sm_watchdog_reboot systemui-three-strikes || :
        exit 0
      fi
    fi
    [ -z "$PID" ] || PREVIOUS_PID="$PID"
  fi
  sleep 5
  ELAPSED=$((ELAPSED + 5))
  in_sample || :
done
STABLE=1
if [ "$SYSTEMUI_STRIKES" -gt 0 ]; then
  log WARN 'SystemUI instability during observation; treating boot as unqualified'
  exit 0
fi

# A stable SystemUI PID does not prove Android dismissed the boot-progress dialog.
# Observe current boot BEFORE rotating success receipts or beginning collectors.
SL_OBSERVE_RESULT=0
# Reconcile a durable restart request without issuing a second restart.
if sd_resume; then
  if [ "$(read_first "$SD_ROOT/incidents/$ID/trigger")" = manual ]; then
    mr_finalize "$(mr_dir)" || :
    exit 0
  fi
  SL_DELTA_REPAIRED=1
else
  # A previously interrupted change/restart cannot be silently promoted by a
  # later normal observation in the same kernel boot. Require reconciliation.
  if [ -d "$SD_ROOT/incidents/$ID" ]; then
    case "$(read_first "$SD_ROOT/incidents/$ID/result")" in
      ash_deferred|planning|applying|partial_or_unverified_no_restart|restart_requested|restart_blocked|restart_config_unverified|restart_unverified_no_retry|verified_recovered)
        log WARN 'Prior delta transaction unresolved; no repeat or healthy promotion'; exit 0;;
    esac
  fi
  sl_observe || SL_OBSERVE_RESULT=$?
fi
mr_request_pending && exit 0
if [ "$SL_OBSERVE_RESULT" -eq 2 ]; then
  if [ "$SOFTLOCK_DELTA_AUTO" = 1 ]; then
    # New automatic lane owns this incident; never fall through after a partial repair.
    if ! sd_recover; then
      sd_escalate || :
      exit 0
    fi
    SL_OBSERVE_RESULT=0
    SL_DELTA_REPAIRED=1
  else
    sl_recover || :
    exit 0
  fi
fi
if [ "$SL_OBSERVE_RESULT" -ne 0 ] || { [ "${SL_DELTA_REPAIRED:-0}" != 1 ] && [ -n "${IN_DIR:-}" ] && [ -s "$IN_DIR/softlock" ]; }; then
  # An unknown or delayed UI cannot be certified as a healthy user session.
  # It also must not be counted as an early-boot failure: Android's framework
  # processes remained stable. Preserve both classifications independently.
  write_atomic "$BOOT_DIR/last-process-stable-id" "$ID" || exit 0
  write_atomic "$BOOT_DIR/failures" 0 || exit 0
  write_atomic "$BOOT_DIR/auto-reboot-count" 0 || :
  rm -f "$BOOT_DIR/pending-id"
  log WARN 'Process boot stable; post-boot UI unverified. No known-good baseline promotion or automatic rescue.'
  # Independent read-only collectors remain useful even on unsupported ROMs.
  # They cannot turn this unverified UI state into a success receipt.
  if [ "$PASSIVE_CRASH_MONITOR" = 1 ]; then
    sh "$MODDIR/crash-monitor.sh" </dev/null >/dev/null 2>&1 &
  fi
  if [ "$HISTORY_MONITOR" = 1 ]; then
    sh "$MODDIR/history-monitor.sh" </dev/null >/dev/null 2>&1 &
  fi
  exit 0
fi

# A failed snapshot must not make an otherwise stable boot count as a bootloop.
# Only rotate a known-good DB when Vector's own consistent backup succeeds.
mr_request_pending && exit 0
successful_snapshot || :
mr_request_pending && exit 0
write_atomic "$BOOT_DIR/last-success-id" "$ID"
write_atomic "$BOOT_DIR/failures" 0
write_atomic "$BOOT_DIR/auto-reboot-count" 0 || :
rm -f "$BOOT_DIR/pending-id" "$BOOT_DIR/recovery-performed"
log HEALTH 'Boot stable, consecutive-failure counter cleared'
# Separate rolling UI-certified reference; never overwrite the pinned DB.
{ [ "$SOFTLOCK_DELTA_AUTO" != 1 ] && [ "$MANUAL_RECOVERY_ENABLED" != 1 ]; } || sd_checkpoint || log WARN 'Healthy delta checkpoint unavailable'
# A previous one-shot softlock attempt stays latched while Vector is disabled.
# Only a *later* stable boot with Vector restored/healthy releases that latch.
if [ -s "$STATE_DIR/softlock/recovery-attempt" ] &&
   [ ! -e /data/adb/modules/zygisk_vector/disable ] &&
   vector status >/dev/null 2>&1; then
  cp "$STATE_DIR/softlock/recovery-attempt" "$STATE_DIR/softlock/last-recovery-attempt" 2>/dev/null || :
  rm -f "$STATE_DIR/softlock/recovery-attempt"
  log HEALTH 'Prior softlock rescue latch released after Vector healthy restoration'
fi
# Read-only history state attestation; failure never makes a healthy boot fail.
crash_continuity_boot || log WARN 'Crash continuity boot checkpoint unavailable'
bp_stable || :
bt_stable || :
os_stable || :
# Start the read-only collector only after a healthy boot; never delay recovery for it.
if [ "$PASSIVE_CRASH_MONITOR" = 1 ]; then
  sh "$MODDIR/crash-monitor.sh" </dev/null >/dev/null 2>&1 &
fi

# Start independent read-only module/scope sampler, with no coupling to the
# crash collector and no impact on boot stability qualification.
if [ "$HISTORY_MONITOR" = 1 ]; then
  sh "$MODDIR/history-monitor.sh" </dev/null >/dev/null 2>&1 &
fi
exit 0
