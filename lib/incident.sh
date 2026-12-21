#!/system/bin/sh
# Boot-scoped evidence; no automatic reboots, toggles or DB writes.
IN_ROOT="$STATE_DIR/incidents"
in_id_valid() {
  case "$1" in ''|*[!a-fA-F0-9-]*) return 1;; esac
  [ "${#1}" -eq 36 ] && printf '%s\n' "$1" | grep -Eq '^[a-fA-F0-9]{8}-[a-fA-F0-9]{4}-[a-fA-F0-9]{4}-[a-fA-F0-9]{4}-[a-fA-F0-9]{12}$'
}
in_uptime() { awk 'NR==1 && $1~/^[0-9]+[.][0-9]+$/ {print int($1)}' "${GUARDIAN_UPTIME_PATH:-/proc/uptime}"; }
in_bound() { command -v timeout >/dev/null 2>&1 && timeout 4 "$@"; }
# Query only a private verified SQLite family copy; never edit live WAL/SHM.
in_inventory_query() (
  IQ="$(sqlite_tool)" || exit 1
  [ -f "$1" ] && [ ! -L "$1" ] || exit 1
  in_bound "$IQ" -readonly "$1" "SELECT DISTINCT m.module_pkg_name,s.app_pkg_name FROM modules m JOIN scope s ON m.mid=s.mid WHERE m.enabled=1 AND m.module_pkg_name!='lspd' AND s.user_id=0 AND s.app_pkg_name IN ('system','android','com.android.systemui') ORDER BY 1,2 LIMIT 4097;" > "$2.tmp.$$" || { rm -f "$2.tmp.$$"; exit 1; }
  if [ "$(wc -l < "$2.tmp.$$")" -gt 4096 ] || grep -Evq '^[a-zA-Z0-9_.]+\|(system|android|com\.android\.systemui)$' "$2.tmp.$$"; then
    rm -f "$2.tmp.$$"; exit 1
  fi
  mv -f "$2.tmp.$$" "$2"
)
in_inventory() { private_db_view "$1" in_inventory_query "$2"; }
in_register() {
  [ "$SOFTLOCK_MONITOR" = 1 ] && vector_version_supported || return 1
  IN_ID="$(boot_id)"; in_id_valid "$IN_ID" || return 1
  IN_DIR="$IN_ROOT/$IN_ID"
  mkdir -p "$IN_DIR" || return 1
  chmod 700 "$IN_ROOT" "$IN_DIR" || return 1
  [ ! -e "$IN_DIR/started" ] || return 0
  write_atomic "$IN_DIR/started" "$(in_uptime)" || return 1
  write_atomic "$IN_DIR/vector-version" "$(vector_version_code)" || :
  if ash_version_supported; then write_atomic "$IN_DIR/ash-version" "$(ash_version_code)" || :; fi
  # Registration is nonblocking: retain metadata only. Before any restore
  # or scope comparison, revalidate the digest and SQLite integrity.
  IN_BID="$(read_first "$SNAP_DIR/last-good.boot-id")"
  IN_SHA="$(read_first "$SNAP_DIR/last-good.sha256")"
  if [ -n "$IN_BID" ] && [ "${#IN_SHA}" -eq 64 ] &&
     [ ! -e "$SNAP_DIR/baseline-in-progress" ] &&
     [ "$IN_BID" = "$(read_first "$SNAP_DIR/last-good.complete")" ]; then
    write_atomic "$IN_DIR/baseline-id" "$IN_BID" || :
    write_atomic "$IN_DIR/baseline-sha" "$IN_SHA" || :
  fi
}
in_start() {
  in_register || return 1
  [ ! -e "$IN_DIR/service-started" ] || return 0
  write_atomic "$IN_DIR/service-started" "$(in_uptime)" || return 1
  # Preserve the baseline identity at the time of the incident, not a later one.
  if recovery_baseline_ready &&
    [ "$(read_first "$IN_DIR/baseline-sha")" = "$(read_first "$SNAP_DIR/last-good.sha256")" ] &&
    [ "$(read_first "$IN_DIR/baseline-id")" = "$(read_first "$SNAP_DIR/last-good.boot-id")" ]; then
    in_inventory "$SNAP_DIR/last-good.db" "$IN_DIR/baseline.scopes" || :
  fi
  # Bounded retention; never discard current boot.
  ls -1dt "$IN_ROOT"/*/ 2>/dev/null | tail -n +21 | while IFS= read -r IN_OLD; do
    [ "$IN_OLD" != "$IN_DIR/" ] && in_id_valid "$(basename "$IN_OLD")" && rm -rf "$IN_OLD"
  done
}
# Pure evaluator: observed delayed start, persistent locked + fallback after
# completion and a same-boot 30-line burst (latched, not summed across polls).
in_evaluate() {
  awk -F '|' '
    NF==6 && $1~/^[0-9]+$/ {
      if($2=="absent") absent=$1
      if($2=="present" && !seen) {seen=1; late=(absent>=75 && $1>=90)}
      if($6~/^[0-9]+$/ && $6>=30) burst=1
      if($3=="1" && $4=="RUNNING_LOCKED" && $5=="FALLBACK") {
        if(!locked){locked=1; first=$1}
        if(late && burst && $1-first>=15) found=1
      } else locked=0
    }
    END{if(found) print "correlated_softlock"; else print "insufficient_evidence"}
  ' "$1"
}
in_sample() {
  [ -n "${IN_DIR:-}" ] && [ "$(boot_id)" = "$IN_ID" ] || return 0
  IN_NOW="$(in_uptime)"; is_number "$IN_NOW" || return 0
  IN_PRE="$(read_first "$IN_DIR/last-sample")"
  if is_number "$IN_PRE" && [ "$((IN_NOW-IN_PRE))" -lt 15 ]; then return 0; fi
  # PID was observed absent vs unknown; missing command is not evidence.
  IN_UI=unknown
  if command -v pidof >/dev/null 2>&1; then
    IN_PID="$(pidof com.android.systemui 2>/dev/null)"; IN_PID_RC=$?
    if [ "$IN_PID_RC" -eq 0 ] && printf '%s\n' "$IN_PID" | grep -Eq '^[0-9]+([[:space:]][0-9]+)*$'; then IN_UI=present
    elif [ "$IN_PID_RC" -eq 1 ]; then IN_UI=absent; fi
  fi
  IN_COMPLETE="$(getprop sys.boot_completed 2>/dev/null)"
  [ "$IN_COMPLETE" = 1 ] || IN_COMPLETE=0
  IN_USER="$(in_bound am get-current-user 2>/dev/null)" || IN_USER=unknown
  IN_STATE=unknown IN_HOME=unknown
  if is_number "$IN_USER"; then
    IN_STATE="$(in_bound am get-started-user-state "$IN_USER" 2>/dev/null)" || IN_STATE=unknown
    case "$IN_STATE" in RUNNING_LOCKED|RUNNING_UNLOCKING|RUNNING_UNLOCKED|BOOTING) :;; *) IN_STATE=unknown;; esac
    IN_RES="$(in_bound cmd package resolve-activity --brief --user "$IN_USER" -a android.intent.action.MAIN -c android.intent.category.HOME 2>/dev/null)" || IN_RES=''
    case "$IN_RES" in *FallbackHome*) IN_HOME=FALLBACK;; */*) IN_HOME=REAL;; esac
  fi
  IN_COUNT=unknown
  if in_bound logcat -b main -b system -b crash -d -t 400 -v epoch > "$IN_DIR/log.tmp.$$" 2>/dev/null; then
    IN_COUNT="$(awk -v now="$(date +%s)" -v up="$IN_NOW" '
      $1~/^[0-9]+[.][0-9]+$/ && $1>=now-up && $1>=now-90 && $1<=now+2 {
        s=tolower($0); if(s~/systemui/ && s~/fatal|exception|fail|error|deadlock|timeout|timed out|anr|crash/) n++
      } END{print n+0}' "$IN_DIR/log.tmp.$$")"
  fi
  # Keep earliest observed scope checkpoint and the latest, clearly distinct.
  if in_inventory "$DB" "$IN_DIR/latest.scopes"; then
    if [ ! -e "$IN_DIR/first.scopes" ]; then
      cp "$IN_DIR/latest.scopes" "$IN_DIR/first.scopes" &&
        write_atomic "$IN_DIR/first-scope-uptime" "$IN_NOW" || :
    fi
    write_atomic "$IN_DIR/latest-scope-uptime" "$IN_NOW" || :
    # Only explicit package load lines from a boot-bounded Vector logcat window.
    if [ -f "$IN_DIR/log.tmp.$$" ]; then
      awk -v now="$(date +%s)" -v up="$IN_NOW" 'NR==FNR {split($0,a,"|"); p[a[1]]=1; next}
        $1~/^[0-9]+[.][0-9]+$/ && $1>=now-up && $1<=now+2 && /VectorModuleManager/ && /[Ll]oad(ing|ed) module/ {
          for(i=1;i<=NF;i++){x=$i;gsub(/^[^a-zA-Z0-9_]+|[^a-zA-Z0-9_.]+$/,"",x);if(x in p)print x}
        }' "$IN_DIR/latest.scopes" "$IN_DIR/log.tmp.$$" >> "$IN_DIR/loaded.tmp" 
      { cat "$IN_DIR/loaded" 2>/dev/null || :; cat "$IN_DIR/loaded.tmp"; } |
        LC_ALL=C sort -u > "$IN_DIR/loaded.new.$$" &&
        mv -f "$IN_DIR/loaded.new.$$" "$IN_DIR/loaded" && rm -f "$IN_DIR/loaded.tmp" || :
    fi
  fi
  rm -f "$IN_DIR/log.tmp.$$"
  [ "$(boot_id)" = "$IN_ID" ] || return 0
  printf '%s|%s|%s|%s|%s|%s\n' "$IN_NOW" "$IN_UI" "$IN_COMPLETE" "$IN_STATE" "$IN_HOME" "$IN_COUNT" >> "$IN_DIR/samples" || return 0
  write_atomic "$IN_DIR/last-sample" "$IN_NOW" || :
  sync -f "$IN_DIR/samples" 2>/dev/null || :
  if [ "$(in_evaluate "$IN_DIR/samples")" = correlated_softlock ]; then
    if [ ! -e "$IN_DIR/softlock" ]; then
      write_atomic "$IN_DIR/softlock" "$IN_NOW" && log WARN 'Research softlock signature observed; no automatic rescue authorized'
    fi
  fi
}
# Ash logs can span boots: accept explicit watchdog reasons only within a
# matching Boot ID section. Manual reboot or missing logs is not failure proof.
in_ash_reason() {
  [ -s "$IN_DIR/ash-version" ] && version_at_least "$(read_first "$IN_DIR/ash-version")" "$ASH_MIN_VERSION" || return 1
  for IN_LOG in "${GUARDIAN_ASH_LOG_DIR:-/cache/looper}"/AshReXcueSession-*.log; do
    [ -f "$IN_LOG" ] && [ ! -L "$IN_LOG" ] || continue
    tail -n 5000 "$IN_LOG" | awk -v id="$IN_ID" '
      /\[Boot ID:/ {matchid=(index($0,"[Boot ID: " id "]")>0)}
      matchid && /Error boot did NOT complete within/ {print "boot_timeout"; exit}
      matchid && /Error framework restart limit reached/ {print "framework_restart_limit"; exit}
      matchid && /Error watched process missing/ {print "watched_process_missing"; exit}
    '
  done | head -n 1
}
in_report() {
  IN_ID="${1:-$(boot_id)}"; [ "$IN_ID" != current ] || IN_ID="$(boot_id)"
  in_id_valid "$IN_ID" || { echo 'Invalid kernel boot ID' >&2; return 2; }
  IN_DIR="$IN_ROOT/$IN_ID"
  [ -d "$IN_DIR" ] || { echo 'No retained early-boot evidence for this boot' >&2; return 1; }
  echo "boot_id=$IN_ID"
  echo "vector_version=$(read_first "$IN_DIR/vector-version")"
  IN_REASON="$(read_first "$IN_DIR/ash-failure")"
  if [ -z "$IN_REASON" ]; then IN_REASON="$(in_ash_reason || :)"; fi
  echo "ash_failure=${IN_REASON:-not_established}"
  echo "research_softlock=$([ -s "$IN_DIR/softlock" ] && echo correlated || echo not_established)"
  echo "sample_count=$([ -f "$IN_DIR/samples" ] && wc -l < "$IN_DIR/samples" || echo 0)"
  echo "first_scope_uptime=$(read_first "$IN_DIR/first-scope-uptime")"
  echo "latest_scope_uptime=$(read_first "$IN_DIR/latest-scope-uptime")"
  echo 'attribution=review_only_not_causal'
  if [ -f "$IN_DIR/first.scopes" ]; then
    echo 'Early configured LSPosed candidates (package|target):'
    cat "$IN_DIR/first.scopes"
    if [ -f "$IN_DIR/baseline.scopes" ]; then
      echo 'New enabled critical scopes relative to pinned baseline:'
      LC_ALL=C comm -13 "$IN_DIR/baseline.scopes" "$IN_DIR/first.scopes"
    else echo 'baseline_comparison=unavailable'; fi
    echo 'Observed explicit Vector load lines (package only; target not inferred):'
    [ ! -f "$IN_DIR/loaded" ] || cat "$IN_DIR/loaded"
  else echo 'early_inventory=unavailable'; fi
  if [ -f "$IN_DIR/latest.scopes" ]; then
    echo 'Latest observed critical scopes (package|target):'
    cat "$IN_DIR/latest.scopes"
  fi
  if command -v history_decision >/dev/null 2>&1; then
    for IN_TARGET in system_server com.android.systemui; do
      echo "existing_blame_finder_target=$IN_TARGET (incident boot only)"
      (history_decision "$IN_TARGET" "$IN_ID") || :
    done
  fi
  echo 'Scope alone is not proof.' 
  echo 'automatic_action=none'
}
in_plan() {
  in_report "$1" || return $?
  echo "incident_baseline_id=$(read_first "$IN_DIR/baseline-id")"
  if recovery_baseline_ready && [ -s "$IN_DIR/baseline-sha" ] &&
    [ "$(read_first "$IN_DIR/baseline-sha")" = "$(read_first "$SNAP_DIR/last-good.sha256")" ]; then
    echo 'backup=verified_incident_baseline_available'
  else echo 'backup=missing_changed_or_unverified'; fi
  echo 'automatic_offline_restore=BLOCKED_UNQUALIFIED'
  echo 'Manual incident-restore BOOT_ID --apply requires all one-shot rehearsal, rescue, schema and backup gates.'
  echo 'AshReXcue owns boot recovery when installed; no automatic mutation or reboot.'
}

in_reconcile_previous() (
  for IN_DIR in "$IN_ROOT"/*; do
    [ -d "$IN_DIR" ] || continue
    IN_ID="${IN_DIR##*/}"
    in_id_valid "$IN_ID" && [ "$IN_ID" != "$(boot_id)" ] || continue
    [ ! -e "$IN_DIR/ash-failure" ] || continue
    IN_REASON="$(in_ash_reason || :)"
    [ -z "$IN_REASON" ] || write_atomic "$IN_DIR/ash-failure" "$IN_REASON"
  done
)

# Explicit operator-approved next-hardware-boot restoration. Reuse the
# one-shot journal, same current-state rescue backup and real rehearsal gates;
# unlike the rehearsal payload, this is the previously verified baseline.
in_stage_restore() {
  IN_ID="$1"; in_id_valid "$IN_ID" && [ "$IN_ID" != "$(boot_id)" ] || { echo 'Select a prior incident boot ID' >&2; return 1; }
  IN_DIR="$IN_ROOT/$IN_ID"
  [ -d "$IN_DIR" ] || return 1
  IN_REASON="$(read_first "$IN_DIR/ash-failure")"
  if [ -z "$IN_REASON" ]; then IN_REASON="$(in_ash_reason || :)"; fi
  case "$IN_REASON" in boot_timeout|framework_restart_limit|watched_process_missing) :;;
    *) [ -s "$IN_DIR/softlock" ] || { echo 'No corroborated incident evidence' >&2; return 1; };; esac
  recovery_baseline_ready || { echo 'Verified pinned baseline unavailable' >&2; return 1; }
  IN_DIGEST="$(read_first "$IN_DIR/baseline-sha")"
  IN_BASE_ID="$(read_first "$IN_DIR/baseline-id")"
  [ -n "$IN_DIGEST" ] && [ -n "$IN_BASE_ID" ] && [ "$IN_BASE_ID" != "$IN_ID" ] &&
    [ "$IN_DIGEST" = "$(read_first "$SNAP_DIR/last-good.sha256")" ] &&
    [ "$IN_BASE_ID" = "$(read_first "$SNAP_DIR/last-good.boot-id")" ] &&
    version_at_least "$(read_first "$SNAP_DIR/last-good.vector-version")" "$VECTOR_MIN_VERSION" ||
    { echo 'Incident baseline identity changed or unsupported' >&2; return 1; }
  # Preserve all prior safeguards including the independently verified
  # current-state rescue database and the real copy-only rehearsal.
  os_stage_checks || return 1
  os_schema_matches "$DB" "$SNAP_DIR/last-good.db" || { echo 'Incident baseline schema incompatible' >&2; return 1; }
  os_stage_payload "$SNAP_DIR/last-good.db" "$IN_DIGEST" "$SNAP_DIR/last-good.enabled" || return 1
  echo "incident_restore_staged=$IN_ID"
  echo 'AshReXcue recovery ownership unchanged; Guardian will not initiate reboot.'
}
