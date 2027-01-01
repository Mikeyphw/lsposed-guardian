#!/system/bin/sh
MODDIR="${0%/*}"
. "$MODDIR/lib/common.sh" || exit 1
. "$MODDIR/lib/vector-compat.sh" || exit 1
. "$MODDIR/lib/backup-vault.sh" || exit 1
. "$MODDIR/lib/crash.sh" || exit 1
. "$MODDIR/lib/history.sh" || exit 1
. "$MODDIR/lib/quarantine.sh" || exit 1
. "$MODDIR/lib/recovery-lab.sh" || exit 1
. "$MODDIR/lib/quarantine-lab.sh" || exit 1
. "$MODDIR/lib/qualification.sh" || exit 1
. "$MODDIR/lib/boot-probe.sh" || exit 1
. "$MODDIR/lib/boot-trial.sh" || exit 1
. "$MODDIR/lib/one-shot.sh" || exit 1
. "$MODDIR/lib/policy.sh" || exit 1
. "$MODDIR/lib/auto-quarantine.sh" || exit 1
. "$MODDIR/lib/safe-mode.sh" || exit 1
. "$MODDIR/lib/softlock.sh" || exit 1
. "$MODDIR/lib/incident.sh" || exit 1
. "$MODDIR/lib/softlock-delta.sh" || exit 1
. "$MODDIR/lib/manual-recovery.sh" || exit 1
. "$MODDIR/lib/forced-recovery.sh" || exit 1
init_state || { echo 'Cannot initialize Guardian state (root required)' >&2; exit 1; }
load_config

help_text() {
  cat <<'USAGE'
LSPosed Guardian (Vector adapter)
Usage: guardian.sh COMMAND [ARGS]

  status            Show recovery state and current framework health
  report            Emit machine-readable JSON diagnostic evidence
  doctor            Diagnose boot recovery, Vector CLI, backup and AshLooper
  vector-capabilities  Runtime Vector API support (read-only, minimum versions)
  incidents         List retained boot evidence IDs
  incident [BOOT_ID|current]  Show softlock/early-failure and LSPosed attribution evidence
  incident-plan [BOOT_ID|current]  Preview verified baseline recovery (read-only)
  incident-restore BOOT_ID --apply  Manually stage verified incident baseline for next boot
  backup-enable --apply  Enable optional manual database snapshot vault
  backup-disable         Disable manual snapshot creation
  backup status|list|create|verify|inspect|modules|compare|menu|tools|restore
  backup limit N --apply  Retain newest N verified snapshots (1..20)
  modules           List enabled/disabled modules using Vector CLI
  scope-structured PKG  Validate and list structured Vector scope targets
  history-module PKG     Verify last 12 samples for one installed module
  suspects APP      List active modules with APP in their scope (read-only)
  crashes           Show crash-buffer process counts (read-only)
  collect           Capture bounded read-only crash event history now
  selftest          Test crash parsing, deduplication and persistence in isolation
  events            Show last 30 saved crash events (with fresh capture)
  triage            Summarize retained crash events by process (no logcat read)
  collector-health  Show poll outcome and last recorded failure reason
  correlate APP     Show recent crash count and explicitly scoped enabled modules
  snapshot          Capture current Vector config as OBSERVED (never overwrite pinned baseline)
  changes           Diff currently enabled modules against pinned recovery baseline
  assess APP        Read-only crash history + current scope candidates + baseline delta
  history           Show last 12 sampled Vector config checkpoints
  history-health    Show latest historical sampler heartbeat
  history-changes   Show differences between last 2 VERIFIED observations
  history-capture   Take a timestamped read-only enabled-module/scope checkpoint
  decision APP      Conservative historical crash correlation; never toggles modules
  recovery-plan APP Review-only escalation plan; never toggles modules
  recovery-lab      Verify staged restore mechanics on ISOLATED copied database
  quarantine-lab    Fault-inject real quarantine logic against ISOLATED fake Vector
  qualification     Read-only recovery qualification boundaries and lab outcomes
  promote --apply   Explicitly replace pinned recovery baseline with current Vector snapshot
  integrity         Read-only snapshot checksum/SQLite validation status
  quarantine-status Show active or interrupted manual quarantines
  panel             Compact read-only management overview (Termux-friendly)
  quarantine-ledger Show sanitized manual toggle ledger (read-only)
  boot-probe-stage --apply  Record read-only early boot probe on next hardware boot
  boot-probe-status         Inspect post-fs-data and subsequent Vector health evidence
  boot-trial-stage --apply  Stage one-shot real-boot COPY-ONLY WAL rehearsal
  boot-trial-status         Inspect copied DB/WAL rehearsal and post-boot Vector health
  boot-trial-cancel         Cancel a not-yet-started copy-only trial
  one-shot-preflight       Read-only readiness for manually staged LIVE DB restoration
  one-shot-stage --apply   Explicitly arm ONE live Vector DB swap on next hardware boot
  one-shot-status         Report actual swap and independent post-boot health
  one-shot-finalize       Verify and seal existing HEALTH=PASS receipt (no DB mutation)
  crash-audit             Read-only retained crash-history provenance
  one-shot-cancel         Cancel a pending request BEFORE a swap begins
  quarantine PKG    Preview single-module quarantine
  quarantine PKG --apply  Disable one Vector module and save rollback evidence
  rollback PKG --apply    Re-enable only a Guardian-quarantined module
  quarantine-reconcile PKG --apply  Resolve interrupted disable transaction
  rollback-reconcile PKG --apply  Resolve interrupted rollback transaction
  auto-allow PKG --apply  Explicitly allowlist an eligible module for automatic quarantine
  auto-deny PKG --apply   Remove a module from the automatic allowlist
  auto-arm --apply       Enable conservative scoped crash response (allowlist required)
  automatic-on --apply   Enable unattended scoped response + Vector bootloop fallback
  automatic-off         Stop new automatic actions without reboot
  automatic-status      Show automatic policy and bootloop state
  recovery-next-boot --apply       Arm one forced repair for next kernel boot
  recovery-next-boot-status        Inspect queued/claimed request
  recovery-next-boot-cancel        Cancel queued or active authorization
  recovery-next-boot-verify --apply Reconcile existing restart; never restarts
  manual-recovery-status|doctor|history  Inspect Lockdown recovery (read-only)
  manual-recovery-on --apply   Enable next-boot Lockdown listener
  manual-recovery-off          Stop manual recovery admission
  manual-recovery-verify --apply  Reconcile an interrupted manual restart (never restarts)
  manual-recovery-auth-on --apply  Allow conservative strong-auth fallback
  manual-recovery-auth-off     Disable fallback
  softlock-status       Show current-boot softlock observation and rescue receipt
  softlock-events       Show last 30 root-logged softlock decisions
  softlock-probe        Read-only single boot-progress window probe
  softlock-on --apply   Opt into post-boot rescue (arms bounded Vector fallback)
  softlock-off          Stop future post-boot automatic rescue actions
  softlock-delta-on --apply  Automatically repair confirmed delta and restart framework
  softlock-delta-off         Disarm automatic delta repair
  softlock-delta-list        List recent incident IDs and outcomes
  softlock-delta-inspect ID  Inspect verified applied actions (ID or current)
  softlock-delta-qualification ID  Export read-only recovery evidence
  softlock-delta-verify --apply  Reconcile current restart without restarting
  softlock-delta-undo ID INDEX --apply  Reverse one verified action
  softlock-delta-undo-scope BOOT_ID MODULE TARGET USER --apply  Restore one journaled scope
  softlock-session-probe  Read-only boot-progress/FallbackHome classification
  softlock-suspect PKG --apply  Preapprove ONE suspect; no immediate mutation
  softlock-selective-on --apply  Opt into one selective quarantine + Zygote restart
  softlock-selective-off         Disarm selective rescue independently
  softlock-verify       Read-only post-restart UI-signal verification
  auto-disarm           Disable automatic quarantine immediately
  auto-status           Show allowlist and last automatic action
  auto-tick --apply      Run one guarded auto-quarantine evaluation now (no bypass)
  auto-preview APP      Read-only auto-quarantine plan for an app process
  safe-mode-arm --apply Enable no-DB-write bootloop fallback for next hardware boot
  safe-mode-disarm      Disable bootloop fallback (does not re-enable Vector)
  safe-mode-status      Show bootloop fallback and Vector marker
  exclusion-add PKG --apply  Ignore crashes from one Android package
  exclusion-remove PKG --apply  Remove an optional crash exclusion
  cooldown-set SECONDS --apply  Set automatic quarantine cooldown (1h..7d)
  notifications-on --apply   Opt in to best-effort Android action notifications
  notifications-off         Disable new Android action notifications
  notifications-status      Inspect transport and last acceptance/error
  notifications-test --apply  Send one explicit Android delivery test
  arm               Legacy unsafe auto SQLite restore retired (refused)
  disarm            Observe only; never automatically restore
  restore --apply   Queue known-good database restore for the NEXT hardware boot
  cancel-restore    Cancel a queued manual restore
  disable PACKAGE   Disable one module through Vector; does not restart apps
  enable PACKAGE    Re-enable one module through Vector; does not restart apps
  scope PACKAGE     Show that module's scope using Vector
  reset-failures    Reset the failed-boot counter and recovery latch
  help              Show help

Automatic quarantine and bootloop safe mode are opt-in and disabled on upgrade.
Snapshots retain all Vector module data, scopes and preferences. Disable/enable
changes apply to newly spawned processes; existing hooks may persist until restart.
USAGE
}

set_auto() {
  TARGET="$1"
  [ -f "$CFG" ] || return 1
  TEMP="$CFG.tmp.$$"
  grep -q '^AUTO_RECOVERY=' "$CFG" || { echo 'Missing AUTO_RECOVERY config; refusing change' >&2; return 1; }
  if ! sed "s/^AUTO_RECOVERY=.*/AUTO_RECOVERY=$TARGET/" "$CFG" > "$TEMP"; then return 1; fi
  chmod 600 "$TEMP" 2>/dev/null || :
  mv -f "$TEMP" "$CFG" || return 1
  log CONFIG "Auto recovery set to $TARGET"
  echo "AUTO_RECOVERY=$TARGET"
}

personal_config_set() {
  PCS_KEY="$1" PCS_VALUE="$2"
  case "$PCS_KEY" in AUTO_QUARANTINE|AUTO_QUARANTINE_ALLOWLIST|AUTO_QUARANTINE_POLICY|AUTO_SAFE_MODE|AUTO_BOOTLOOP_REBOOT|AUTO_QUARANTINE_COOLDOWN_SECONDS|CRASH_EXCLUDE_PACKAGES|ACTION_NOTIFICATIONS|AUTO_SOFTLOCK|SOFTLOCK_DELTA_AUTO|MANUAL_RECOVERY_ENABLED|MANUAL_RECOVERY_AUTH_FALLBACK|SOFTLOCK_SELECTIVE|SOFTLOCK_ZYGOTE_RESTART|SOFTLOCK_SUSPECT|BACKUP_VAULT_ENABLED|BACKUP_VAULT_LIMIT) : ;; *) return 1;; esac
  case "$PCS_VALUE" in *[!a-zA-Z0-9_.,]*) return 1;; esac
  PCS_TEMP="$CFG.personal.$$"
  # Rewrite a known key or append it. No eval, no shell metacharacters.
  if grep -q "^$PCS_KEY=" "$CFG"; then
    sed "s/^$PCS_KEY=.*/$PCS_KEY=$PCS_VALUE/" "$CFG" > "$PCS_TEMP" || return 1
  else
    { cat "$CFG"; printf '%s=%s\n' "$PCS_KEY" "$PCS_VALUE"; } > "$PCS_TEMP" || return 1
  fi
  chmod 600 "$PCS_TEMP" || return 1
  mv -f "$PCS_TEMP" "$CFG"
}

check_pkg() {
  case "$1" in
    ''|lspd|*[!a-zA-Z0-9_.]*|.*|*..*|*.)
      echo 'Invalid module package or protected framework pseudo-module' >&2; return 1;;
    *.*) return 0;;
    *) echo 'Expected an Android package name with at least one dot' >&2; return 1;;
  esac
}

check_target() {
  [ "$1" = system_server ] && return 0
  check_pkg "$1"
}

status() {
  echo "LSPosed Guardian $(guardian_version)"
  echo "mode=$([ "$AUTO_RECOVERY" = 1 ] && echo ARMED || echo OBSERVE)"
  echo "boot_id=$(boot_id)"
  echo "pending_boot=$(read_first "$BOOT_DIR/pending-id")"
  echo "last_stable_boot=$(read_first "$BOOT_DIR/last-success-id")"
  echo "consecutive_failed_boots=$(read_first "$BOOT_DIR/failures")"
  echo "failure_threshold=$FAILURE_THRESHOLD"
  echo "stable_observation_seconds=$STABILITY_SECONDS"
  echo "manual_restore_queued=$([ -f "$BOOT_DIR/manual-restore" ] && echo yes || echo no)"
  echo "recovery_attempted=$([ -f "$BOOT_DIR/recovery-performed" ] && echo yes || echo no)"
  echo "snapshot=$({ recovery_baseline_ready && echo available; } || echo unqualified_or_missing)"
  echo "snapshot_validation=$(snapshot_integrity_level last-good)"
  echo "sqlite_verifier=$({ sqlite_tool >/dev/null && echo available; } || echo unavailable)"
  echo "device_restore_qualified=$RECOVERY_DEVICE_QUALIFIED"
  echo "auto_quarantine=$AUTO_QUARANTINE"
  echo "auto_safe_mode=$AUTO_SAFE_MODE"
  echo "auto_quarantine_policy=$AUTO_QUARANTINE_POLICY"
  echo "auto_bootloop_reboot=$AUTO_BOOTLOOP_REBOOT"
  echo "auto_softlock=$AUTO_SOFTLOCK"
  echo "baseline_policy=pinned"
  echo "baseline_boot=$(baseline_boot_label)"
  echo "baseline_provenance=$(baseline_provenance)"
  echo "observed_boot=$(read_first "$SNAP_DIR/observed.complete")"
  echo "vector_cli=$([ -x "$VECTOR_CLI" ] && echo available || echo missing)"
  echo "vector_db=$([ -f "$DB" ] && echo available || echo missing)"
  echo "state_directory=$STATE_DIR"
  echo "quarantine_active=$(find "$STATE_DIR/quarantine/active" -maxdepth 1 -name '*.record' -type f 2>/dev/null | wc -l | tr -d ' ')"
  echo "quarantine_pending=$(find "$STATE_DIR/quarantine/pending" -maxdepth 1 -type f \( -name '*.record' -o -name '*.rollback' \) 2>/dev/null | wc -l | tr -d ' ')"
  echo "passive_crash_monitor=$([ "$PASSIVE_CRASH_MONITOR" = 1 ] && echo enabled || echo disabled)"
  echo "stored_crash_events=$(crash_count_all)"
  echo "historical_checkpoints=$([ -f "$HIST_INDEX" ] && wc -l < "$HIST_INDEX" | tr -d ' ' || echo 0)"
  echo "history_recent_poll=$({ history_recent_poll && echo yes; } || echo no)"
  echo "collector_recent_poll=$({ monitor_recent_poll && echo yes; } || echo no)"
  echo "collector_last_poll_epoch=$(read_first "$MON_DIR/last-epoch")"
  echo "collector_last_poll_result=$(read_first "$MON_DIR/last-result")"
  echo "collector_last_poll_reason=$(read_first "$MON_DIR/last-reason")"
  echo "collector_last_failure_boot=$(read_first "$MON_DIR/last-failure-boot")"
  echo "collector_last_failure_reason=$(read_first "$MON_DIR/last-failure-reason")"
  echo "collector_last_failure_epoch=$(read_first "$MON_DIR/last-failure-epoch")"
  echo '--- Vector ---'
  vector status 2>&1 || echo 'Vector daemon not reachable'
}

doctor() {
  status
  echo '--- Diagnostics ---'
  ash_compat_status
  if ash_present; then
    echo 'AshLooper/AshReXcue: detected; Guardian never initiates reboots'
  else
    echo 'AshLooper/AshReXcue: not detected at common module IDs'
  fi
  if [ -f "$DB-wal" ]; then echo 'Vector WAL: present (expected while live; never edit DB now)'; fi
  echo "Snapshot verification: $(snapshot_integrity_level last-good)"
  if [ -f "$SNAP_DIR/baseline-in-progress" ]; then echo 'Recovery baseline: update interrupted; restore and arming blocked'; fi
  echo '--- Recent Guardian log ---'
  [ ! -f "$LOG_DIR/guardian.log" ] || tail -n 20 "$LOG_DIR/guardian.log"
}

# All commands that affect the daemon go through Vector's own authenticated CLI.
case "${1:-help}" in
  help|-h|--help) help_text ;;
  incidents)
    [ -z "${2:-}" ] || { echo 'Usage: guardian.sh incidents'; exit 2; }
    for I_DIR in "$IN_ROOT"/*; do [ -d "$I_DIR" ] && in_id_valid "${I_DIR##*/}" && echo "${I_DIR##*/}"; done
    : ;;
  incident-restore)
    case "${2:-}" in -h|--help) echo 'Usage: guardian.sh incident-restore BOOT_ID --apply (manual next hardware boot; guarded journal)'; exit 0;; esac
    [ "${3:-}" = --apply ] && [ -z "${4:-}" ] || { echo 'Usage: guardian.sh incident-restore BOOT_ID --apply' >&2; exit 2; }
    in_stage_restore "${2:-}" ;;
  incident|incident-plan)
    case "${2:-}" in -h|--help) echo "Usage: guardian.sh $1 [BOOT_ID|current] (review only)"; exit 0;; esac
    [ -z "${3:-}" ] || exit 2
    if [ "$1" = incident ]; then in_report "${2:-current}"; else in_plan "${2:-current}"; fi ;;
  status) status ;;
  report)
    if [ "${2:-}" != '' ]; then echo 'report takes no parameters' >&2; exit 2; fi
    if recovery_baseline_ready; then SNAPSHOT_VALID=true; else SNAPSHOT_VALID=false; fi
    if cli_ready; then CLI_AVAILABLE=true; else CLI_AVAILABLE=false; fi
    if [ -f "$BOOT_DIR/manual-restore" ]; then QUEUED=true; else QUEUED=false; fi
    if [ -f "$BOOT_DIR/recovery-performed" ]; then ATTEMPTED=true; else ATTEMPTED=false; fi
    FAILURES="$(read_first "$BOOT_DIR/failures")"
    is_number "$FAILURES" || FAILURES=0
    # Kernel boot IDs are restricted to hex, hyphens; never emit untrusted data unescaped.
    ID="$(boot_id | tr -cd 'a-fA-F0-9-')"
    GOOD="$(read_first "$BOOT_DIR/last-success-id" | tr -cd 'a-fA-F0-9-')"
    printf '{"schema_version":1,"producer":"lsposed-guardian","version":"%s","qualification":"UNQUALIFIED",' "$(guardian_version)"
    printf '"timestamp_utc":"%s","boot_id":"%s","last_stable_boot_id":"%s",' "$(stamp)" "$ID" "$GOOD"
    printf '"recovery_armed":%s,"consecutive_failed_boots":%s,"failure_threshold":%s,' "$([ "$AUTO_RECOVERY" = 1 ] && echo true || echo false)" "$FAILURES" "$FAILURE_THRESHOLD"
    EVENT_COUNT="$(crash_count_all)"
    printf '"snapshot_valid":%s,"vector_cli_available":%s,"manual_restore_queued":%s,"recovery_attempted":%s,' "$SNAPSHOT_VALID" "$CLI_AVAILABLE" "$QUEUED" "$ATTEMPTED"
    H_COUNT="$([ -f "$HIST_INDEX" ] && wc -l < "$HIST_INDEX" | tr -d ' ' || echo 0)"
    printf '"stored_crash_events":%s,"historical_checkpoints":%s,"passive_crash_monitor":%s,' "$EVENT_COUNT" "$H_COUNT" "$([ "$PASSIVE_CRASH_MONITOR" = 1 ] && echo true || echo false)"
    if monitor_recent_poll; then MON_RECENT=true; else MON_RECENT=false; fi
    MON_AT="$(read_first "$MON_DIR/last-epoch")"
    is_number "$MON_AT" || MON_AT=0
    MON_RESULT="$(read_first "$MON_DIR/last-result")"
    case "$MON_RESULT" in ok|error|busy) : ;; *) MON_RESULT=unknown ;; esac
    MON_REASON="$(read_first "$MON_DIR/last-reason")"
    case "$MON_REASON" in ok|unknown|state-unavailable|logcat-missing|collector-busy|boot-id-unavailable|logcat-failed|parse-failed|history-merge-failed) : ;; *) MON_REASON=unknown ;; esac
    FAIL_REASON="$(read_first "$MON_DIR/last-failure-reason")"
    case "$FAIL_REASON" in
      '') FAIL_REASON_JSON=null ;;
      state-unavailable|logcat-missing|boot-id-unavailable|logcat-failed|parse-failed|history-merge-failed) FAIL_REASON_JSON="\"$FAIL_REASON\"" ;;
      *) FAIL_REASON_JSON='"unknown"' ;;
    esac
    Q_ACTIVE="$(find "$STATE_DIR/quarantine/active" -maxdepth 1 -name '*.record' -type f 2>/dev/null | wc -l | tr -d ' ')"
    Q_PENDING="$(find "$STATE_DIR/quarantine/pending" -maxdepth 1 -type f \( -name '*.record' -o -name '*.rollback' \) 2>/dev/null | wc -l | tr -d ' ')"
    if history_recent_poll; then H_RECENT=true; else H_RECENT=false; fi
    H_RESULT="$(read_first "$HIST_DIR/last-result")"
    case "$H_RESULT" in ok|error|busy) : ;; *) H_RESULT=unknown ;; esac
    printf '"history_recent_poll":%s,"history_last_poll_result":"%s",' "$H_RECENT" "$H_RESULT"
    SL_STATE="$(read_first "$STATE_DIR/softlock/decision")"
    [ "$(read_first "$STATE_DIR/softlock/boot-id")" = "$(boot_id)" ] || SL_STATE=not_observed_this_boot
    case "$SL_STATE" in clear|confirmed|unverified|observing|disabled|not_observed_this_boot) : ;; *) SL_STATE=not_observed_this_boot ;; esac
    printf '"softlock_monitor_enabled":%s,"softlock_rescue_armed":%s,"softlock_state":"%s",' "$([ "$SOFTLOCK_MONITOR" = 1 ] && echo true || echo false)" "$({ [ "$AUTO_SOFTLOCK" = 1 ] || [ "$SOFTLOCK_DELTA_AUTO" = 1 ]; } && echo true || echo false)" "$SL_STATE"
    printf '"quarantine_active":%s,"quarantine_pending":%s,"automatic_quarantine_enabled":%s,"excluded_crash_packages":["com.openai.chatgpt"],' "$Q_ACTIVE" "$Q_PENDING" "$([ "$AUTO_QUARANTINE" = 1 ] && echo true || echo false)"
    printf '"collector_recent_poll":%s,"collector_last_poll_epoch":%s,"collector_last_poll_result":"%s","collector_last_poll_reason":"%s","collector_last_failure_reason":%s,' "$MON_RECENT" "$MON_AT" "$MON_RESULT" "$MON_REASON" "$FAIL_REASON_JSON"
        # Metadata pre-dating v0.5 has no recorded origin boot; report null rather than inventing one.
    BASELINE_BOOT="$(read_first "$SNAP_DIR/last-good.boot-id")"
    BASELINE_BOOT="$(printf '%s' "$BASELINE_BOOT" | tr -cd 'a-zA-Z0-9-')"
    if [ -n "$BASELINE_BOOT" ]; then BASELINE_BOOT_JSON="\"$BASELINE_BOOT\""; else BASELINE_BOOT_JSON=null; fi
    printf '"baseline_policy":"pinned","baseline_boot_id":%s,"baseline_provenance":"%s","snapshot_validation":"%s","observed_snapshot_available":%s}\n' \
      "$BASELINE_BOOT_JSON" "$(baseline_provenance)" "$(snapshot_integrity_level last-good)" "$([ "$(read_first "$SNAP_DIR/observed.complete")" = "$(boot_id | tr -cd 'a-fA-F0-9-')" ] && echo true || echo false)"
    ;;
  backup-enable)
    [ "${2:-}" = --apply ] && [ -z "${3:-}" ] || exit 2
    personal_config_set BACKUP_VAULT_ENABLED 1 || exit 1
    echo 'backup_vault_enabled=1; no scheduler or restore enabled' ;;
  backup-disable)
    [ -z "${2:-}" ] || exit 2
    personal_config_set BACKUP_VAULT_ENABLED 0 || exit 1
    echo 'backup_vault_enabled=0; existing snapshots retained' ;;
  backup)
    case "${2:-status}" in
      status) [ -z "${3:-}" ] || exit 2; bv_status ;;
      list) [ -z "${3:-}" ] || exit 2; bv_list ;;
      create) [ "${3:-}" = --apply ] && [ -z "${4:-}" ] || exit 2; bv_create ;;
      verify) [ -n "${3:-}" ] && [ -z "${4:-}" ] || exit 2;
        bv_verify "$3" && echo "snapshot=$3 integrity=verified" || { echo 'Snapshot validation FAILED' >&2; exit 1; } ;;
      inspect) [ -n "${3:-}" ] && [ -z "${4:-}" ] || exit 2; bv_inspect "$3" ;;
      modules) [ -n "${3:-}" ] && [ -z "${4:-}" ] || exit 2; bv_show_modules "$3" ;;
      compare) [ -n "${3:-}" ] && [ -n "${4:-}" ] && [ -z "${5:-}" ] || exit 2; bv_compare "$3" "$4" ;;
      tools) [ -z "${3:-}" ] || exit 2; bv_tools ;;
      menu) [ -z "${3:-}" ] || exit 2; bv_menu ;;
      limit)
        [ "${4:-}" = --apply ] && [ -z "${5:-}" ] || exit 2
        case "${3:-}" in ''|*[!0-9]*) exit 2;; esac
        [ "$3" -ge 1 ] && [ "$3" -le 20 ] || exit 2
        personal_config_set BACKUP_VAULT_LIMIT "$3" || exit 1
        echo "backup_vault_limit=$3; prior backups unchanged until next manual creation" ;;
      restore) [ -n "${3:-}" ] && [ -z "${5:-}" ] || exit 2;
        [ -z "${4:-}" ] || [ "$4" = --apply ] || exit 2; bv_restore_preview "$3" ;;
      *) echo 'Unsupported backup command' >&2; exit 2 ;;
    esac ;;
  vector-capabilities)
    [ -z "${2:-}" ] || exit 2
    vc_status
    ash_compat_status ;;
  doctor) doctor ;;
  panel)
    echo "LSPOSED GUARDIAN $(guardian_version) / READ-ONLY PANEL"
    echo '------------------------------------------------'
    # Local state only: do not invoke the Vector daemon or the heavyweight
    # full doctor command from this compact panel.
    echo "mode=$([ "$AUTO_RECOVERY" = 1 ] && echo ARMED || echo OBSERVE)"
    echo "last_stable_boot=$(read_first "$BOOT_DIR/last-success-id")"
    echo "device_restore_qualified=$RECOVERY_DEVICE_QUALIFIED"
    echo "collector_recent_poll=$({ monitor_recent_poll && echo yes; } || echo no)"
    echo "history_recent_poll=$({ history_recent_poll && echo yes; } || echo no)"
    echo '--- Recovery ---'
    echo "observed=$(snapshot_integrity_level observed)"
    echo "baseline=$(snapshot_integrity_level last-good)"
    echo '--- Quarantine ---'
    q_status
    echo '--- Last historical samples ---'
    history_recent | tail -n 4
    echo '--- Controls ---'
    echo 'Open the KernelSU module WebUI for read-only monitoring and previews.'
    echo 'Changes require separate, explicit CLI commands; no automatic actions.'
    ;;
  quarantine-lab)
    [ "${2:-}" = '' ] || { echo 'quarantine-lab takes no options' >&2; exit 2; }
    quarantine_lab ;;
  qualification)
    [ "${2:-}" = '' ] || { echo 'qualification takes no options' >&2; exit 2; }
    qualification_report ;;
  recovery-lab)
    [ "${2:-}" = '' ] || { echo 'recovery-lab takes no options' >&2; exit 2; }
    recovery_lab ;;
  recovery-plan)
    check_target "${2:-}" || exit 2
    [ "${3:-}" = '' ] || { echo 'Unexpected extra arguments' >&2; exit 2; }
    recovery_plan "$2" ;;

  history) history_recent ;;
  history-changes) history_changes ;;
  history-health) history_health ;;
  history-capture)
    history_capture && echo 'history_capture=ok (read-only Vector sampling)' || { echo 'history_capture=failed' >&2; exit 1; }
    ;;
  decision)
    check_target "${2:-}" || exit 2
    history_decision "$2"
    ;;
  integrity)
    echo "baseline=$(snapshot_integrity_level last-good)"
    echo "observed=$(snapshot_integrity_level observed)"
    echo "sqlite_verifier=$({ sqlite_tool >/dev/null && echo available; } || echo unavailable)"
    echo "device_restore_qualified=$RECOVERY_DEVICE_QUALIFIED"
    ;;
  boot-probe-stage)
    [ "${2:-}" = --apply ] && [ -z "${3:-}" ] || { echo "Requires boot-probe-stage --apply" >&2; exit 2; }
    bp_stage ;;
  boot-probe-status)
    [ -z "${2:-}" ] || { echo "No arguments expected" >&2; exit 2; }
    bp_status ;;
  boot-trial-stage)
    [ "${2:-}" = --apply ] && [ -z "${3:-}" ] || { echo "Requires boot-trial-stage --apply" >&2; exit 2; }
    bt_stage ;;
  boot-trial-status)
    [ -z "${2:-}" ] || { echo "No arguments expected" >&2; exit 2; }
    bt_status ;;
  boot-trial-cancel)
    [ -z "${2:-}" ] || { echo "No arguments expected" >&2; exit 2; }
    bt_cancel ;;
  one-shot-preflight)
    [ -z "${2:-}" ] || exit 2
    os_stage_checks ;;
  one-shot-stage)
    [ "${2:-}" = --apply ] && [ -z "${3:-}" ] || exit 2
    os_stage ;;
  one-shot-status)
    [ -z "${2:-}" ] || exit 2
    os_status ;;
  one-shot-finalize)
    [ -z "${2:-}" ] || exit 2
    os_finalize ;;
  one-shot-cancel)
    [ -z "${2:-}" ] || exit 2
    os_cancel ;;
  quarantine-status) q_status ;;
  quarantine-ledger)
    if [ -s "$STATE_DIR/quarantine/events.tsv" ]; then
      cat "$STATE_DIR/quarantine/events.tsv"
    else echo 'No quarantine events'; fi ;;
  quarantine)
    check_pkg "${2:-}" || exit 2
    case "${3:-}" in
      '') q_preview "$2" ;;
      --apply) q_apply "$2" ;;
      *) echo 'Expected quarantine PACKAGE [--apply]' >&2; exit 2 ;;
    esac ;;
  rollback)
    check_pkg "${2:-}" || exit 2
    if [ "${3:-}" != --apply ]; then
      echo 'Preview only: rollback PACKAGE --apply re-enables one Guardian-quarantined module.'
      q_status
    else q_rollback "$2"; fi ;;
  rollback-reconcile)
    check_pkg "${2:-}" || exit 2
    [ "${3:-}" = --apply ] || { echo 'Explicit --apply required for rollback reconciliation' >&2; exit 2; }
    q_reconcile_rollback "$2" ;;
  quarantine-reconcile)
    check_pkg "${2:-}" || exit 2
    [ "${3:-}" = --apply ] || { echo 'Explicit --apply required for reconciliation' >&2; exit 2; }
    q_reconcile "$2" ;;

  modules) vector modules ls ;;
  scope-structured)
    check_pkg "${2:-}" || exit 2
    [ -z "${3:-}" ] || exit 2
    SI_BASE="$HIST_DIR/inspect-$$"
    history_init || exit 1
    if ! vector --json scope ls "$2" > "$SI_BASE.json" 2>/dev/null ||
       ! grep -Eq '"success"[[:space:]]*:[[:space:]]*true' "$SI_BASE.json" ||
       ! history_scope_rows "$SI_BASE.json" > "$SI_BASE.rows"; then
      rm -f "$SI_BASE.json" "$SI_BASE.rows"
      echo 'Structured scope inspection unavailable' >&2; exit 1
    fi
    SI_TOTAL="$(wc -l < "$SI_BASE.rows" | tr -d ' ')"
    is_number "$SI_TOTAL" || { rm -f "$SI_BASE.json" "$SI_BASE.rows"; exit 1; }
    printf 'scope_count=%s\n' "$SI_TOTAL"
    while IFS="$(printf '\t')" read -r SI_PKG SI_UID; do
      printf 'scope=%s|%s\n' "$SI_PKG" "$SI_UID"
    done < "$SI_BASE.rows"
    rm -f "$SI_BASE.json" "$SI_BASE.rows" ;;
  history-module)
    check_pkg "${2:-}" || exit 2
    [ -z "${3:-}" ] || exit 2
    history_module_observations "$2" ;;
  selftest)
    sh "$MODDIR/selftest.sh"
    ;;
  collect)
    crash_collect || { echo "Crash buffer capture failed: $CR_CAPTURE_REASON" >&2; exit 1; }
    echo "Stored crash events: $(crash_count_all)"
    ;;
  events) crash_show ;;
  triage) crash_triage ;;
  collector-health)
    echo "collector_recent_poll=$({ monitor_recent_poll && echo yes; } || echo no)"
    echo "collector_last_poll_boot=$(read_first "$MON_DIR/last-boot")"
    echo "collector_last_poll_epoch=$(read_first "$MON_DIR/last-epoch")"
    echo "collector_last_poll_result=$(read_first "$MON_DIR/last-result")"
    echo "collector_last_poll_reason=$(read_first "$MON_DIR/last-reason")"
    echo "collector_last_failure_boot=$(read_first "$MON_DIR/last-failure-boot")"
    echo "collector_last_failure_epoch=$(read_first "$MON_DIR/last-failure-epoch")"
    echo "collector_last_failure_reason=$(read_first "$MON_DIR/last-failure-reason")"
    echo 'Note: prior v0.3 failures do not contain a reason; raw logcat errors are not retained.'
    ;;
  correlate)
    TARGET="${2:-}"
    check_target "$TARGET" || exit 2
    crash_collect || echo 'Crash buffer unavailable, using retained event history' >&2
    CR_N="$(crash_count_recent "$TARGET")"
    case ",$CRASH_EXCLUDE_PACKAGES," in *,$TARGET,*) echo "recovery_decision=EXCLUDED_BY_USER" ;; esac
    echo "Recent crashes for $TARGET: $CR_N in ${CRASH_WINDOW_SECONDS}s"
    if [ "$CR_N" -ge 3 ]; then
      echo 'Repeated crashes observed; this alone does not identify an Xposed module'
    else
      echo 'No repeated crash pattern established in the time window'
    fi
    sh "$MODDIR/guardian.sh" suspects "$TARGET"
    ;;
  snapshot)
    if ! boot_complete; then echo 'Boot is not completed; snapshot refused' >&2; exit 1; fi
    successful_snapshot || exit 1
    echo "Observed: $SNAP_DIR/observed.db (pinned recovery baseline unchanged)"
    ;;
  changes)
    if [ ! -f "$SNAP_DIR/last-good.enabled" ]; then echo 'No pinned module manifest is available' >&2; exit 1; fi
    NOW_MAN="$STATE_DIR/changes-now-$$.enabled"
    if ! vector_enabled_manifest "$NOW_MAN"; then
      echo 'Cannot obtain current enabled modules; refusing to infer changes' >&2; exit 1
    fi
    echo 'Current enabled modules vs pinned recovery baseline (not crash causality):'
    echo "  baseline_boot=$(baseline_boot_label)"
    echo "  baseline_provenance=$(baseline_provenance)"
    echo '  Enabled since baseline:'
    DELTA="$(LC_ALL=C grep -Fxv -f "$SNAP_DIR/last-good.enabled" "$NOW_MAN" || :)"
    [ -z "$DELTA" ] && echo '    (none)' || printf '%s\n' "$DELTA" | sed 's/^/    + /'
    echo '  Disabled since baseline:'
    DELTA="$(LC_ALL=C grep -Fxv -f "$NOW_MAN" "$SNAP_DIR/last-good.enabled" || :)"
    [ -z "$DELTA" ] && echo '    (none)' || printf '%s\n' "$DELTA" | sed 's/^/    - /'
    rm -f "$NOW_MAN"
    ;;
  assess)
    TARGET="${2:-}"
    check_target "$TARGET" || exit 2
    echo "Read-only assessment: $TARGET"
    case ",$CRASH_EXCLUDE_PACKAGES," in *,$TARGET,*) echo "recovery_decision=EXCLUDED_BY_USER (not evidence of LSPosed failure)" ;; esac
    if [ -s "$CRASH_FILE" ]; then
      awk -F '\t' -v pkg="$TARGET" '
        $3 == pkg || index($3, pkg ":") == 1 { count++; if (last < $2+0) last=$2+0; boots[$1]=1 }
        END {for (b in boots) n++; printf "Retained crashes=%d across_boots=%d latest_epoch=%.0f\n",count+0,n+0,last+0}
      ' "$CRASH_FILE"
    else
      echo 'Retained crashes=0 across_boots=0 latest_epoch=0'
    fi
    sh "$MODDIR/guardian.sh" suspects "$TARGET" || exit 1
    sh "$MODDIR/guardian.sh" changes || exit 1
    echo 'No causal attribution: current scopes and modules may differ from those at crash time.'
    ;;
  promote)
    if [ "${2:-}" != '--apply' ]; then echo 'Explicit promote --apply required' >&2; exit 2; fi
    promote_snapshot || exit 1
    ;;
  automatic-on)
    [ "${2:-}" = --apply ] && [ -z "${3:-}" ] || { echo 'automatic-on requires --apply' >&2; exit 2; }
    # One-time authorization for unattended reversible actions. No unverified
    # Vector SQLite restore, no baseline promotion, and no current module toggle.
    [ "$AUTO_RECOVERY" = 0 ] && boot_complete &&
      [ "$(read_first "$BOOT_DIR/last-success-id")" = "$(boot_id)" ] &&
      [ "$PASSIVE_CRASH_MONITOR" = 1 ] && [ "$HISTORY_MONITOR" = 1 ] &&
      vector status >/dev/null 2>&1 &&
      [ ! -e "$BOOT_DIR/manual-restore" ] && [ ! -e "$OS_REQ" ] || {
      echo 'Refusing automatic mode: Android/Vector not stable, passive monitors disabled, or restore pending' >&2; exit 1; }
    # Persist the mode first, then its individually validated switches. If
    # interrupted in between, only narrower permissions can result.
    personal_config_set AUTO_QUARANTINE_POLICY all_scoped || exit 1
    personal_config_set AUTO_SAFE_MODE 1 || exit 1
    personal_config_set AUTO_BOOTLOOP_REBOOT 1 || exit 1
    personal_config_set AUTO_QUARANTINE 1 || exit 1
    personal_config_set SOFTLOCK_DELTA_AUTO 1 || exit 1
    echo 'PASS_GUARDIAN_AUTOMATIC_MODE_ARMED'
    echo 'scoped_crash_response=ALL_ELIGIBLE_UNIQUE_SCOPED_MODULES'
    echo 'bootloop_response=VECTOR_KSU_DISABLE_AND_BOUNDED_WATCHDOG'
    echo 'automatic_sqlite_restore=DISABLED'
    echo 'current_modules_modified=false'
    ;;
  automatic-off)
    fr_cancel || exit 1
    personal_config_set MANUAL_RECOVERY_ENABLED 0 || exit 1
    # Disable live collector responses immediately (reload per poll); boot
    # hook reads the same file on every next boot. Preserve any past marker.
    personal_config_set AUTO_QUARANTINE 0 || exit 1
    personal_config_set AUTO_SAFE_MODE 0 || exit 1
    personal_config_set AUTO_BOOTLOOP_REBOOT 0 || exit 1
    personal_config_set SOFTLOCK_DELTA_AUTO 0 || exit 1
    personal_config_set AUTO_SOFTLOCK 0 || exit 1
    personal_config_set SOFTLOCK_SELECTIVE 0 || exit 1
    personal_config_set SOFTLOCK_ZYGOTE_RESTART 0 || exit 1
    echo 'PASS_GUARDIAN_AUTOMATIC_MODE_DISARMED'
    echo 'existing_quarantines_and_disable_markers_preserved=true'
    ;;
  automatic-status)
    ag_status
    sm_status
    echo "auto_bootloop_reboot=$AUTO_BOOTLOOP_REBOOT"
    echo "auto_softlock=$AUTO_SOFTLOCK"
    echo "softlock_delta_auto=$SOFTLOCK_DELTA_AUTO"
    echo "crash_exclude_packages=$CRASH_EXCLUDE_PACKAGES"
    echo "collector_monitor_enabled=$PASSIVE_CRASH_MONITOR"
    echo "history_monitor_enabled=$HISTORY_MONITOR"
    echo "last_stable_boot_id=$(read_first "$BOOT_DIR/last-success-id")"
    echo "watchdog_reboot_count=$(read_first "$BOOT_DIR/auto-reboot-count")"
    echo "notifications_enabled=$ACTION_NOTIFICATIONS"
    echo 'legacy_unjournaled_sqlite_restore=DISABLED'
    ;;
  recovery-next-boot) [ "$#" -eq 2 ] && [ "$2" = --apply ] || exit 2; fr_arm ;;
  recovery-next-boot-status) [ "$#" -eq 1 ] || exit 2; fr_status ;;
  recovery-next-boot-cancel) [ "$#" -eq 1 ] || exit 2; fr_cancel ;;
  recovery-next-boot-verify) [ "$#" -eq 2 ] && [ "$2" = --apply ] || exit 2; fr_verify ;;
  manual-recovery-status) [ "$#" -eq 1 ] || exit 2; mr_status ;;
  manual-recovery-doctor) [ "$#" -eq 1 ] || exit 2; mr_doctor ;;
  manual-recovery-history) [ "$#" -eq 1 ] || exit 2; mr_history ;;
  manual-recovery-verify) [ "$#" -eq 2 ] && [ "$2" = --apply ] || exit 2; mr_verify ;;
  manual-recovery-on)
    [ "$#" -eq 2 ] && [ "$2" = --apply ] || exit 2
    personal_config_set MANUAL_RECOVERY_ENABLED 1 || exit 1
    echo 'manual_recovery_enabled=1; listener starts on next boot' ;;
  manual-recovery-off)
    [ "$#" -eq 1 ] || exit 2
    personal_config_set MANUAL_RECOVERY_ENABLED 0 || exit 1
    echo 'manual_recovery_enabled=0; prior journals preserved' ;;
  manual-recovery-auth-on)
    [ "$#" -eq 2 ] && [ "$2" = --apply ] || exit 2
    personal_config_set MANUAL_RECOVERY_AUTH_FALLBACK 1 || exit 1
    echo 'manual_recovery_auth_fallback=1; requires fresh transition and visible boot-progress' ;;
  manual-recovery-auth-off)
    [ "$#" -eq 1 ] || exit 2
    personal_config_set MANUAL_RECOVERY_AUTH_FALLBACK 0 || exit 1
    echo 'manual_recovery_auth_fallback=0' ;;
  softlock-status) sl_status; sd_status; mr_status; fr_status ;;
  softlock-delta-on)
    [ "${2:-}" = --apply ] && [ -z "${3:-}" ] || exit 2
    personal_config_set SOFTLOCK_DELTA_AUTO 1 || exit 1
    echo "Automatic delta repair armed; no immediate mutation" ;;
  softlock-delta-off)
    personal_config_set SOFTLOCK_DELTA_AUTO 0 || exit 1
    echo "Automatic delta repair disarmed; existing journals preserved" ;;
  softlock-delta-list) [ "$#" -eq 1 ] || exit 2; sd_list ;;
  softlock-delta-inspect) [ "$#" -eq 2 ] || exit 2; sd_inspect "$2" ;;
  softlock-delta-qualification) [ "$#" -eq 2 ] || exit 2; sd_qualification "$2" ;;
  softlock-delta-verify) [ "$#" -eq 2 ] && [ "$2" = --apply ] || exit 2; sd_resume ;;
  softlock-delta-undo) [ "$#" -eq 4 ] && [ "$4" = --apply ] || exit 2; sd_undo "$2" "$3" ;;
  softlock-delta-undo-scope)
    [ "${6:-}" = --apply ] && [ -z "${7:-}" ] || exit 2
    sd_undo_scope "$2" "$3" "$4" "$5" ;;
  softlock-events)
    if [ -s "$STATE_DIR/softlock/events.tsv" ]; then tail -n 30 "$STATE_DIR/softlock/events.tsv"; else echo "No softlock events recorded"; fi ;;
  softlock-probe)
    if sl_probe; then echo 'softlock_probe=visible_boot_progress';
    else SL_PROBE_RC=$?; if [ "$SL_PROBE_RC" = 1 ]; then echo 'softlock_probe=no_boot_progress_window'; else echo 'softlock_probe=unverified'; fi; fi ;;
  softlock-session-probe)
    [ -z "${2:-}" ] || exit 2
    echo "softlock_session_signal=$(sl_session_signal)" ;;
  softlock-suspect)
    check_pkg "${2:-}" || exit 2
    [ "${3:-}" = --apply ] && [ -z "${4:-}" ] || exit 2
    case "$2" in com.android.*|android.*) echo 'Protected framework package' >&2; exit 1;; esac
    case ",$CRASH_EXCLUDE_PACKAGES," in *,"$2",*) echo 'Excluded package' >&2; exit 1;; esac
    [ "$AUTO_SOFTLOCK" = 0 ] && [ "$SOFTLOCK_SELECTIVE" = 0 ] || {
      echo 'Disarm selective actions before changing suspect' >&2; exit 1;
    }
    personal_config_set SOFTLOCK_SUSPECT "$2" || exit 1
    echo "softlock_suspect=$2; module_changed=false" ;;
  softlock-selective-on)
    [ "${2:-}" = --apply ] && [ -z "${3:-}" ] || exit 2
    [ "$AUTO_RECOVERY" = 0 ] && [ "$SOFTLOCK_MONITOR" = 1 ] &&
      boot_complete && [ "$(read_first "$BOOT_DIR/last-success-id")" = "$(boot_id)" ] &&
      [ ! -e "$STATE_DIR/softlock/selective-attempt" ] &&
      [ ! -e "$BOOT_DIR/manual-restore" ] && [ ! -e "$OS_REQ" ] &&
      vector status >/dev/null 2>&1 || {
      echo 'Selective rescue requires verified stable Android/Vector and no pending restore' >&2; exit 1;
    }
    [ -n "$SOFTLOCK_SUSPECT" ] && check_pkg "$SOFTLOCK_SUSPECT" &&
      [ -z "$(read_first "$STATE_DIR/softlock/selective-attempt")" ] || exit 1
    q_preview "$SOFTLOCK_SUSPECT" | grep -Fq 'is ENABLED' || {
      echo 'Selected suspect must be enabled and not already quarantined' >&2; exit 1;
    }
    [ "$(getprop init.svc.zygote 2>/dev/null)" = running ] &&
      command -v setprop >/dev/null 2>&1 || {
      echo 'Primary zygote restart unavailable on this ROM' >&2; exit 1;
    }
    # Arm only selective recovery: no implicit permission for a full reboot.
    [ "$AUTO_SOFTLOCK" = 1 ] || personal_config_set AUTO_SOFTLOCK 1 || exit 1
    personal_config_set SOFTLOCK_ZYGOTE_RESTART 1 || exit 1
    personal_config_set SOFTLOCK_SELECTIVE 1 || exit 1
    personal_config_set SOFTLOCK_DELTA_AUTO 0 || exit 1
    echo 'selective_softlock=ARMED_ONCE_ON_CONFIRMED_EVIDENCE; no_module_mutated_now=true' ;;
  softlock-selective-off)
    personal_config_set SOFTLOCK_SELECTIVE 0 || exit 1
    personal_config_set SOFTLOCK_ZYGOTE_RESTART 0 || exit 1
    echo 'selective_softlock=OFF; past_journals_preserved=true' ;;
  softlock-verify) sl_verify_restart ;;
  softlock-on)
    [ "${2:-}" = --apply ] && [ -z "${3:-}" ] || { echo 'softlock-on requires --apply' >&2; exit 2; }
    # Independent from crash collector and historical scope sampler. This
    # explicit action also arms only the bounded fallback it requires.
    [ "$SOFTLOCK_MONITOR" = 1 ] && [ "$AUTO_RECOVERY" = 0 ] &&
      boot_complete && [ "$(read_first "$BOOT_DIR/last-success-id")" = "$(boot_id)" ] &&
      [ "$(read_first "$STATE_DIR/softlock/decision")" != confirmed ] &&
      [ ! -e "$STATE_DIR/softlock/recovery-attempt" ] &&
      [ ! -e "$BOOT_DIR/manual-restore" ] && [ ! -e "$OS_REQ" ] &&
      vector status >/dev/null 2>&1 || {
        echo 'Refusing softlock rescue: stable boot and Vector required, or a restore/recovery is pending' >&2; exit 1;
      }
    if ash_present; then
      echo 'Refusing Guardian softlock rescue: AshReXcue owns boot protection' >&2; exit 1
    fi
    if sl_probe; then
      echo 'Refusing softlock rescue: boot-progress window is visible now' >&2; exit 1
    else
      SL_PROBE_RC=$?
      [ "$SL_PROBE_RC" -eq 1 ] || { echo 'Refusing softlock rescue: this ROM has not exposed a verifiable window inventory' >&2; exit 1; }
    fi
    personal_config_set AUTO_SAFE_MODE 1 || exit 1
    personal_config_set AUTO_BOOTLOOP_REBOOT 1 || exit 1
    personal_config_set AUTO_SOFTLOCK 1 || exit 1
    echo 'PASS_GUARDIAN_SOFTLOCK_ARMED; bounded Vector fallback and watchdog armed, crash policy unchanged' ;;
  softlock-off)
    fr_cancel || exit 1
    personal_config_set MANUAL_RECOVERY_ENABLED 0 || exit 1
    personal_config_set SOFTLOCK_SELECTIVE 0 || exit 1
    personal_config_set SOFTLOCK_ZYGOTE_RESTART 0 || exit 1
    personal_config_set SOFTLOCK_DELTA_AUTO 0 || exit 1
    personal_config_set AUTO_SOFTLOCK 0 || exit 1
    echo 'PASS_GUARDIAN_SOFTLOCK_DISARMED; disable markers unchanged' ;;
  auto-allow|auto-deny)
    [ "${3:-}" = --apply ] && [ -z "${4:-}" ] || { echo 'Explicit PKG --apply required' >&2; exit 2; }
    ag_pkg_safe "${2:-}" || { echo 'Protected or invalid package' >&2; exit 2; }
    AG_EDIT=''
    OLDIFS="$IFS"; IFS=,
    for AG_ENTRY in $AUTO_QUARANTINE_ALLOWLIST; do
      [ -n "$AG_ENTRY" ] || continue
      [ "$AG_ENTRY" != "$2" ] || continue
      AG_EDIT="${AG_EDIT:+$AG_EDIT,}$AG_ENTRY"
    done
    IFS="$OLDIFS"
    if [ "$1" = auto-allow ]; then AG_EDIT="${AG_EDIT:+$AG_EDIT,}$2"; fi
    personal_config_set AUTO_QUARANTINE_ALLOWLIST "$AG_EDIT" || exit 1
    echo "allowlist=$AG_EDIT" ;;
  auto-arm)
    [ "${2:-}" = --apply ] && [ -z "${3:-}" ] || exit 2
    [ "$AUTO_QUARANTINE_POLICY" = allowlist ] && [ -n "$AUTO_QUARANTINE_ALLOWLIST" ] && [ "$PASSIVE_CRASH_MONITOR" = 1 ] &&
      [ "$HISTORY_MONITOR" = 1 ] && boot_complete &&
      [ "$(read_first "$BOOT_DIR/last-success-id")" = "$(boot_id)" ] &&
      monitor_recent_poll && history_recent_poll && vector status >/dev/null 2>&1 || {
      echo 'Auto quarantine preflight not ready; arm refused' >&2; exit 1; }
    OLDIFS="$IFS"; IFS=,
    for AG_ENTRY in $AUTO_QUARANTINE_ALLOWLIST; do
      if ! ag_pkg_safe "$AG_ENTRY"; then IFS="$OLDIFS"; exit 1; fi
    done
    IFS="$OLDIFS"
    personal_config_set AUTO_QUARANTINE 1 || exit 1
    echo 'AUTO_QUARANTINE=1; allowlist only, at most one action per boot, no reboot' ;;
  auto-disarm)
    personal_config_set AUTO_QUARANTINE 0 || exit 1
    echo 'AUTO_QUARANTINE=0' ;;
  auto-status) ag_status ;;
  auto-tick)
    [ "${2:-}" = --apply ] && [ -z "${3:-}" ] || exit 2
    ag_tick ;;
  auto-preview)
    check_pkg "${2:-}" || exit 2
    if AG_CAND="$(ag_plan_app "$2")"; then echo "eligible_allowlisted_module=$AG_CAND"; else echo 'eligible_allowlisted_module=NONE'; fi
    echo 'causality=NOT_ESTABLISHED; action=NONE' ;;
  safe-mode-arm)
    [ "${2:-}" = --apply ] && [ -z "${3:-}" ] || exit 2
    [ "$(read_first "$BOOT_DIR/last-success-id")" = "$(boot_id)" ] &&
      boot_complete && [ ! -e "$BOOT_DIR/safe-mode-request" ] || exit 1
    personal_config_set AUTO_SAFE_MODE 1 || exit 1
    echo 'AUTO_SAFE_MODE=1; when boot threshold reached, Vector disable marker requested for next boot' ;;
  safe-mode-disarm)
    fr_cancel || exit 1
    personal_config_set MANUAL_RECOVERY_ENABLED 0 || exit 1
    personal_config_set SOFTLOCK_SELECTIVE 0 || exit 1
    personal_config_set SOFTLOCK_ZYGOTE_RESTART 0 || exit 1
    personal_config_set SOFTLOCK_DELTA_AUTO 0 || exit 1
    personal_config_set AUTO_SOFTLOCK 0 || exit 1
    personal_config_set AUTO_SAFE_MODE 0 || exit 1
    echo 'AUTO_SAFE_MODE=0; any existing Vector disable marker is preserved' ;;
  safe-mode-status) sm_status ;;
  exclusion-add|exclusion-remove)
    [ "${3:-}" = --apply ] && [ -z "${4:-}" ] || { echo 'Requires PKG --apply' >&2; exit 2; }
    check_pkg "${2:-}" || exit 2
    case "$2" in lspd|android|com.android.systemui|system_server) echo 'Protected package cannot be edited' >&2; exit 2;; esac
    if [ "$1" = exclusion-remove ] && [ "$2" = com.openai.chatgpt ]; then
      echo 'Mandatory ChatGPT crash exclusion cannot be removed' >&2; exit 2
    fi
    EX_EDIT=''
    EX_OLDIFS="$IFS"; IFS=,
    for EX_ITEM in $CRASH_EXCLUDE_PACKAGES; do
      [ -n "$EX_ITEM" ] || continue
      [ "$EX_ITEM" != "$2" ] || continue
      EX_EDIT="${EX_EDIT:+$EX_EDIT,}$EX_ITEM"
    done
    IFS="$EX_OLDIFS"
    if [ "$1" = exclusion-add ]; then EX_EDIT="${EX_EDIT:+$EX_EDIT,}$2"; fi
    [ "${#EX_EDIT}" -le 2048 ] || { echo 'Too many exclusions' >&2; exit 2; }
    personal_config_set CRASH_EXCLUDE_PACKAGES "$EX_EDIT" || exit 1
    echo "crash_exclude_packages=$EX_EDIT" ;;
  notifications-on)
    [ "${2:-}" = --apply ] && [ -z "${3:-}" ] || exit 2
    personal_config_set ACTION_NOTIFICATIONS 1 || exit 1
    echo 'notifications_enabled=1; transport_delivery_unverified=true' ;;
  notifications-off)
    [ -z "${2:-}" ] || exit 2
    personal_config_set ACTION_NOTIFICATIONS 0 || exit 1
    echo 'notifications_enabled=0' ;;
  notifications-status)
    [ -z "${2:-}" ] || exit 2
    echo "notifications_enabled=$ACTION_NOTIFICATIONS"
    echo "notifications_transport=$([ -x /system/bin/cmd ] && echo present_unverified || echo unavailable)"
    echo "notifications_last_result=$(read_first "$STATE_DIR/notifications/last-result")"
    echo "notifications_last_accepted_epoch=$(read_first "$STATE_DIR/notifications/last-accepted-epoch")"
    echo "notifications_last_failure_epoch=$(read_first "$STATE_DIR/notifications/last-failure-epoch")"
    echo 'delivery_confirmation=NOT_AVAILABLE_FROM_SHELL' ;;
  notifications-test)
    [ "${2:-}" = --apply ] && [ -z "${3:-}" ] || exit 2
    [ "$ACTION_NOTIFICATIONS" = 1 ] || { echo 'First enable notifications in Settings' >&2; exit 1; }
    guardian_notify test || { echo 'Android notification transport unavailable or rejected; check notifications-status' >&2; exit 1; }
    echo 'Shell accepted test notification; confirm manually in Android notification shade' ;;
  cooldown-set)
    [ "${3:-}" = --apply ] && [ -z "${4:-}" ] || { echo 'Requires SECONDS --apply' >&2; exit 2; }
    case "${2:-}" in 3600|10800|21600|43200|86400|172800|604800) : ;; *) echo 'Unsupported cooldown; choose 1, 3, 6, 12, 24, 48 or 168 hours' >&2; exit 2;; esac
    personal_config_set AUTO_QUARANTINE_COOLDOWN_SECONDS "$2" || exit 1
    echo "cooldown_seconds=$2" ;;
  arm)
    echo 'Legacy unjournaled automatic SQLite restore retired. Use safe-mode-arm or manually staged one-shot.' >&2
    exit 1
    ;;
  disarm) set_auto 0 ;;
  restore)
    echo 'Legacy queued offline restore retired; use verified one-shot-stage --apply instead.' >&2
    exit 1 ;;
  cancel-restore) rm -f "$BOOT_DIR/manual-restore"; echo 'Queued restore cancelled' ;;
  reset-failures)
    write_atomic "$BOOT_DIR/failures" 0
    rm -f "$BOOT_DIR/recovery-performed"
    echo 'Failure count and recovery latch reset'
    ;;
  disable|enable)
    PKG="${2:-}"
    check_pkg "$PKG" || exit 2
    vc_toggle_ready || { echo "Vector compatibility check failed: $VC_LAST_REASON" >&2; exit 1; }
    # Confirm successful change from a read-back; CLI request acceptance by itself
    # does not prove that this particular package changed state.
    if ! vector --json modules "$1" "$PKG" > "$LOG_DIR/last-toggle.json" 2>&1; then
      echo 'Vector declined module operation; see last-toggle.json' >&2; exit 1
    fi
    if ! vector --json modules ls -e > "$LOG_DIR/last-modules.json" 2>&1; then
      echo 'Vector state read-back unavailable' >&2; exit 1
    fi
    if sed -n 's/.*"PACKAGE"[[:space:]]*:[[:space:]]*"\([a-zA-Z0-9_.]*\)".*/\1/p' "$LOG_DIR/last-modules.json" | grep -Fxq "$PKG"; then
      ENABLED=1
    else
      ENABLED=0
    fi
    if [ "$1" = enable ] && [ "$ENABLED" -ne 1 ]; then
      echo 'Enable did not persist in Vector configuration' >&2; exit 1
    fi
    if [ "$1" = disable ] && [ "$ENABLED" -ne 0 ]; then
      echo 'Disable did not persist in Vector configuration' >&2; exit 1
    fi
    log MODULE "User-requested $1 $PKG confirmed via Vector read-back"
    echo "$1 succeeded: $PKG (newly spawned processes only)"
    ;;
  scope)
    check_pkg "${2:-}" || exit 2
    vector scope ls "$2"
    ;;
  suspects)
    TARGET="${2:-}"
    check_target "$TARGET" || exit 2
    if [ "$TARGET" = system_server ]; then
      SCOPE_TARGET=system
    else
      SCOPE_TARGET="$TARGET"
    fi
    TMP_MODS="$STATE_DIR/suspects-$$.json"
    if ! vector --json modules ls -e > "$TMP_MODS"; then
      rm -f "$TMP_MODS"; echo 'Cannot read Vector module configuration' >&2; exit 1
    fi
    echo "Enabled modules scoped to $TARGET:"
    FOUND=0
    for MOD in $(sed -n 's/.*"PACKAGE"[[:space:]]*:[[:space:]]*"\([a-zA-Z0-9_.]*\)".*/\1/p' "$TMP_MODS" | sort -u); do
      [ "$MOD" = 'lspd' ] && continue
      if vector --json scope ls "$MOD" 2>/dev/null | grep -F -q '"APP_PACKAGE": "'"$SCOPE_TARGET"'"'; then
        echo "  $MOD"
        FOUND=1
      fi
    done
    rm -f "$TMP_MODS"
    [ "$FOUND" -eq 1 ] || echo '  (none found; this is not proof no hooks are involved)'
    ;;
  crash-audit)
    [ -z "${2:-}" ] || exit 2
    crash_audit ;;
  crashes)
    if ! command -v logcat >/dev/null 2>&1; then echo 'logcat unavailable' >&2; exit 1; fi
    echo 'Crash-buffer process counts (not definitive proof of hook causality):'
    logcat -b crash -d -t 700 2>/dev/null |
      sed -n 's/.*Process: \([^ ,]*\), PID:.*/\1/p' | sort | uniq -c | sort -rn | head -n 25
    ;;
  *) echo "Unknown command: $1" >&2; help_text; exit 2 ;;
esac
