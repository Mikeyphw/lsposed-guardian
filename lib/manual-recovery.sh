#!/system/bin/sh
# MR01–MR06: dedicated boot-only user-request lane; never forge auto evidence.
MR_ROOT="$STATE_DIR/manual-recovery"
MR_STATS_ID=1280526157
mr_dir() { printf '%s/%s\n' "$MR_ROOT" "$(boot_id)"; }
mr_unresolved() (
  id=$(boot_id); sd_id "$id" && [ "$MANUAL_RECOVERY_ENABLED" = 1 ] &&
    [ "$AUTO_RECOVERY" = 0 ] && [ "$(read_first "$BOOT_DIR/current-id")" = "$id" ] &&
    [ "$(read_first "$BOOT_DIR/last-success-id")" != "$id" ] &&
    { [ "$(read_first "$BOOT_DIR/pending-id")" = "$id" ] ||
      [ "$(read_first "$BOOT_DIR/last-process-stable-id")" = "$id" ]; } &&
    [ ! -e "$BOOT_DIR/manual-restore" ] && [ ! -e "$OS_REQ" ] &&
    [ "$(read_first "$SL_DIR/selective-attempt")" != "$id" ] &&
    [ "$(read_first "$SL_DIR/recovery-attempt")" != "$id" ]
)
mr_request_pending() (
  load_config; mr_unresolved && [ -s "$(mr_dir)/request" ] &&
    [ "$(read_first "$(mr_dir)/result")" = requested ]
)
mr_authorized() (
  mr_unresolved || exit 1
  dir=$(mr_dir)
  case "$(read_first "$dir/request")" in statsd_lockdown) :;; strong_auth_transition) [ "$MANUAL_RECOVERY_AUTH_FALLBACK" = 1 ] || exit 1;; *) exit 1;; esac
  [ "$(read_first "$dir/result")" = dispatching ]
)
mr_uptime() { awk '{if($1~/^[0-9]+([.][0-9]+)?$/) print int($1); exit}' /proc/uptime; }
# Wire-encoded StatsdConfig, documented in docs/MANUAL_RECOVERY.md.
mr_stats_config() {
  printf '\010\315\216\315\342\004\022\004\010\002\020\001\072\015\010\001\022\011\010\132\022\005\010\001\050\342\002\142\024\143\157\155\056\141\156\144\162\157\151\144\056\163\171\163\164\145\155\165\151'
}
mr_stats_read() (
  dir="$1"; start="$2"; now=$(mr_uptime)
  is_number "$now" && is_number "$start" || exit 2
  # Bound both command wall time and temporary report size. Never retain report bytes.
  trap 'rm -f "$dir/report.$$" "$dir/bytes.$$"' EXIT
  (ulimit -f 2048; timeout 5 cmd stats dump-report "$MR_STATS_ID" --include_current_bucket --proto > "$dir/report.$$" 2>/dev/null) || exit 2
  [ -s "$dir/report.$$" ] || exit 2
  od -An -v -tu1 "$dir/report.$$" > "$dir/bytes.$$" || exit 2
  awk -v start="$start" -v now="$now" -v config="$MR_STATS_ID" -f "$MODDIR/lib/manual-recovery-report.awk" "$dir/bytes.$$"
)
mr_stats_start() (
  dir="$1"
  # Discard any retained report from this config before (re)registering it.
  timeout 5 cmd stats config remove "$MR_STATS_ID" >/dev/null 2>&1 || exit 1
  mr_stats_config > "$dir/config.$$" || exit 1
  trap 'rm -f "$dir/config.$$"' EXIT
  timeout 5 cmd stats config update "$MR_STATS_ID" < "$dir/config.$$" >/dev/null 2>&1
)
# Diagnostic/explicit opt-in fallback; a lockdown auth flag can also be set
# programmatically, so never treat an initial/stale flag as a button press.
mr_auth_state() (
  user=$(timeout 5 am get-current-user 2>/dev/null); is_number "$user" || exit 2
  raw=$(timeout 5 dumpsys lock_settings 2>/dev/null) || exit 2
  result=$(printf '%s\n' "$raw" | awk -v user="$user" '
    /^[[:space:]]*(StrongAuthFlags|PrimaryAuthFlags) state:/ {active=1; next}
    active && /^[[:space:]]*userId=/ {
      line=$0; sub(/^[[:space:]]*userId=/,"",line); split(line,a,", ")
      if(a[1]!=user) next
      if(a[2]!~/^(strongAuthFlags|primaryAuthFlags)=[0-9a-fA-F]+$/) {bad=1; next}
      sub(/^[^=]+=/,"",a[2]); hex=tolower(a[2]); val=0
      for(i=1;i<=length(hex);i++) val=(val*16+index("0123456789abcdef",substr(hex,i,1))-1)%64
      found++; state=int(val/32)
    }
    active && /^[[:space:]]*[A-Za-z].*state:/ {active=0}
    END {if(!bad&&found==1) print state; else exit 2}') || exit 2
  case "$result" in 0|1) echo "$result";; *) exit 2;; esac
)
mr_status() (
  dir=$(mr_dir)
  echo "manual_recovery_enabled=$MANUAL_RECOVERY_ENABLED"
  echo "manual_recovery_auth_fallback=$MANUAL_RECOVERY_AUTH_FALLBACK"
  echo "manual_recovery_boot_id=$(boot_id)"
  echo "manual_recovery_session=$(if mr_unresolved; then echo unresolved; else echo closed_or_ineligible; fi)"
  echo "manual_recovery_backend=$(read_first "$dir/backend")"
  echo "manual_recovery_request=$(read_first "$dir/request")"
  echo "manual_recovery_result=$(read_first "$dir/result")"
  echo "manual_recovery_delta_result=$(read_first "$SD_ROOT/incidents/$(boot_id)/result")"
  echo "manual_recovery_heartbeat=$(read_first "$dir/heartbeat")"
  echo 'manual_recovery_device_qualification=UNVERIFIED'
)
mr_doctor() (
  mr_status
  for tool in cmd timeout od awk; do
    printf '%s=%s\n' "$tool" "$(if command -v "$tool" >/dev/null 2>&1; then echo present; else echo missing; fi)"
  done
  echo "manual_recovery_current_auth_flag=$(mr_auth_state || echo unknown)"
  echo 'manual_recovery_statsd_access=requires_live_listener_evidence'
)
mr_history() (
  ls -1dt "$MR_ROOT"/*/ 2>/dev/null | head -n 32 | while IFS= read -r dir; do
    dir=${dir%/}; id=${dir##*/}; sd_id "$id" || continue
    printf '%s\t%s\t%s\n' "$id" "$(read_first "$dir/request")" "$(read_first "$dir/result")"
  done
)
mr_dispatch() (
  dir="$1"
  # Shared service lock serializes the existing boot service, its automatic
  # repair/legacy watchdog, and this lane. The main service yields on request.
  lock="${GUARDIAN_LOCK_DIR:-/dev/lsposed_guardian_service_lock}"
  n=0
  while ! mkdir "$lock" 2>/dev/null; do
    mr_request_pending && [ "$n" -lt 60 ] || { write_atomic "$dir/result" service_busy_or_closed; exit 1; }
    sleep 2; n=$((n+1))
  done
  trap 'rmdir "$lock" 2>/dev/null || :' EXIT
  load_config
  mr_request_pending && [ "$(read_first "$SL_DIR/restart-request")" != "$(boot_id)" ] && [ ! -e "$SD_ROOT/incidents/$(boot_id)" ] || { write_atomic "$dir/result" already_handled_or_closed; exit 1; }
  mkdir -p "$SL_DIR" && chmod 700 "$SL_DIR" || exit 1
  write_atomic "$dir/result" dispatching && sync || exit 1
  if sd_recover manual; then
    mr_finalize "$dir"
  else
    write_atomic "$dir/result" "repair_refused_or_unverified"
    exit 1
  fi
)
mr_finalize() (
  dir="$1"; id=$(boot_id)
  [ "$dir" = "$(mr_dir)" ] && [ -s "$dir/request" ] &&
    [ "$(read_first "$SD_ROOT/incidents/$id/trigger")" = manual ] &&
    [ "$(read_first "$SD_ROOT/incidents/$id/result")" = verified_recovered ] &&
    [ "$(read_first "$SL_DIR/decision")" = clear ] &&
    [ "$(read_first "$SL_DIR/boot-id")" = "$id" ] || exit 1
  # No pinned DB promotion. Use the same verified rolling reference only.
  write_atomic "$BOOT_DIR/last-success-id" "$id" &&
    write_atomic "$BOOT_DIR/failures" 0 && write_atomic "$BOOT_DIR/auto-reboot-count" 0 || exit 1
  rm -f "$BOOT_DIR/pending-id"
  [ "$(read_first "$SD_ROOT/latest-healthy")" = "$id" ] || sd_checkpoint ||
    log WARN 'Manual recovery verified; healthy delta checkpoint unavailable'
  write_atomic "$dir/result" verified_recovered
)
mr_verify() (
  # Explicit reconciliation after interrupted restart, never issues another restart.
  lock="${GUARDIAN_LOCK_DIR:-/dev/lsposed_guardian_service_lock}"
  dir=$(mr_dir); [ -s "$dir/request" ] &&
    [ "$(read_first "$SD_ROOT/incidents/$(boot_id)/trigger")" = manual ] || exit 1
  mkdir "$lock" 2>/dev/null || exit 1
  trap 'rmdir "$lock" 2>/dev/null || :' EXIT
  sd_resume && mr_finalize "$dir"
)

mr_listen() (
  load_config; mr_unresolved || exit 0
  for tool in cmd timeout od awk; do command -v "$tool" >/dev/null 2>&1 || exit 0; done
  mkdir -p "$MR_ROOT" || exit 1
  dir=$(mr_dir); mkdir -p "$dir" || exit 1
  mkdir "$dir/listener.lock" 2>/dev/null || exit 0
  ls -1dt "$MR_ROOT"/*/ 2>/dev/null | tail -n +33 | while IFS= read -r old; do
    old=${old%/}; [ "$old" != "$dir" ] && sd_id "${old##*/}" && rm -rf "$old"
  done
  registered=0; attempted=0
  trap 'if [ "$attempted" = 1 ]; then timeout 5 cmd stats config remove "$MR_STATS_ID" >/dev/null 2>&1 || :; fi; rmdir "$dir/listener.lock" 2>/dev/null || :' EXIT
  trap 'exit 1' HUP INT TERM
  [ ! -e "$dir/request" ] || exit 0
  [ "$(read_first "$SL_DIR/restart-request")" != "$(boot_id)" ] || exit 0
  write_atomic "$dir/result" listening || exit 1
  start=0; previous=unknown; failures=0
  while :; do
    load_config; mr_unresolved || break
    [ ! -e "$SD_ROOT/incidents/$(boot_id)" ] || break
    write_atomic "$dir/heartbeat" "$(date +%s)" || exit 1
    event=idle
    if [ "$registered" = 0 ]; then
      attempted=1
      if mr_stats_start "$dir"; then
        registered=1; start=$(mr_uptime); is_number "$start" || exit 1
      else
        write_atomic "$dir/backend" statsd_unavailable || exit 1
      fi
    fi
    if [ "$registered" = 1 ]; then
      if event=$(mr_stats_read "$dir" "$start"); then
        failures=0; write_atomic "$dir/backend" statsd_report_readable || exit 1
      else
        event=idle; failures=$((failures+1)); write_atomic "$dir/backend" statsd_report_unverified || exit 1
        if [ "$failures" -ge 3 ]; then
          timeout 5 cmd stats config remove "$MR_STATS_ID" >/dev/null 2>&1 || :
          registered=0
        fi
      fi
    fi
    source=
    if [ "$event" = press ]; then source=statsd_lockdown; fi
    if [ "$MANUAL_RECOVERY_AUTH_FALLBACK" = 1 ]; then
      observed=$(mr_auth_state) || observed=unknown
      # Only a clean transition AND independent visible boot progress when
      # statsd is unavailable. The fallback isn't equivalent to an exact click.
      if [ -z "$source" ] && { [ "$registered" = 0 ] || [ "$failures" -gt 0 ]; } &&
         [ "$previous" = 0 ] && [ "$observed" = 1 ] && sl_probe; then
        source=strong_auth_transition
      fi
      previous="$observed"
    fi
    if [ -n "$source" ]; then
      load_config; mr_unresolved || break
      (set -C; printf '%s\n' "$source" > "$dir/request") || exit 1
      write_atomic "$dir/result" requested && sync || exit 1
      log WARN "Manual boot recovery explicitly requested: $source"
      mr_dispatch "$dir"; exit $?
    fi
    sleep 5
  done
  write_atomic "$dir/result" closed
)
