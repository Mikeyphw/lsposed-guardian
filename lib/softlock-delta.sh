#!/system/bin/sh
# SL01–SL05: immutable healthy checkpoints and forward-only incident journal.
SD_ROOT="$STATE_DIR/softlock-delta"
sd_init() { mkdir -p "$SD_ROOT/healthy" "$SD_ROOT/incidents" && chmod 700 "$SD_ROOT" "$SD_ROOT/healthy" "$SD_ROOT/incidents"; }
sd_id() { printf '%s\n' "$1" | grep -Eq '^[a-fA-F0-9]{8}-[a-fA-F0-9]{4}-[a-fA-F0-9]{4}-[a-fA-F0-9]{4}-[a-fA-F0-9]{12}$'; }
sd_package() { printf '%s\n' "$1" | grep -Eq '^[A-Za-z0-9_]+(\.[A-Za-z0-9_]+)+$' && case "$1" in com.android.*|android.*|com.openai.chatgpt) return 1;; *) return 0;; esac; }
sd_version() (
  # Missing package metadata is explicitly unknown, never a version delta.
  command -v timeout >/dev/null 2>&1 || { echo unknown; exit; }
  v=$(timeout 5 dumpsys package "$1" 2>/dev/null | awk '/^[[:space:]]*versionCode=[0-9]+([[:space:]]|$)/ {sub(/^[[:space:]]*versionCode=/, "");sub(/[[:space:]].*$/, ""); print; exit}')
  case "$v" in ''|*[!0-9]*) echo unknown;; *) echo "$v";; esac
)
# Capture only enabled modules, explicit scopes and best-effort APK version.
# Re-read enabled inventory after scopes; the caller uses two identical captures
# when attesting a checkpoint or planning a mutation.
sd_capture() (
  dest="$1"; tmp="$dest.capture.$$"
  trap 'rm -f "$tmp".*' EXIT HUP INT TERM
  vector_enabled_manifest "$tmp.enabled" || exit 1
  [ "$(wc -l < "$tmp.enabled" | tr -d ' ')" -le 128 ] || exit 1
  start=$(date +%s); is_number "$start" || exit 1
  : > "$tmp.rows" || exit 1
  while IFS= read -r pkg; do
    [ -n "$pkg" ] || continue
    now=$(date +%s); is_number "$now" && [ "$((now-start))" -lt 90 ] || exit 1
    printf '%s\n' "$pkg" | grep -Eq '^[A-Za-z0-9_]+(\.[A-Za-z0-9_]+)+$' || exit 1
    printf 'M\t%s\t%s\n' "$pkg" "$(sd_version "$pkg")" >> "$tmp.rows" || exit 1
    vector_bounded 8 --json scope ls "$pkg" > "$tmp.raw" 2>/dev/null &&
      grep -Eq '"success"[[:space:]]*:[[:space:]]*true' "$tmp.raw" &&
      grep -Eq '"data"[[:space:]]*:[[:space:]]*\[' "$tmp.raw" &&
      history_scope_rows "$tmp.raw" > "$tmp.scope" || exit 1
    # Every scope field occurrence must be accounted for; unknown/partial JSON fails closed.
    rows=$(wc -l < "$tmp.scope" | tr -d ' ')
    [ "$(grep -Eo '"APP_PACKAGE"[[:space:]]*:' "$tmp.raw" | wc -l | tr -d ' ')" = "$rows" ] &&
      [ "$(grep -Eo '"USER_ID"[[:space:]]*:' "$tmp.raw" | wc -l | tr -d ' ')" = "$rows" ] || exit 1
    # A nonempty array with no parsed scope is not an empty scope.
    if [ ! -s "$tmp.scope" ]; then
      tr -d '[:space:]' < "$tmp.raw" | grep -Fq '"data":[]' || exit 1
    fi
    while IFS="$(printf '\t')" read -r app user; do
      [ -n "$app" ] || continue
      printf 'S\t%s\t%s\t%s\n' "$pkg" "$app" "$user" >> "$tmp.rows" || exit 1
    done < "$tmp.scope"
  done < "$tmp.enabled"
  vector_enabled_manifest "$tmp.after" && cmp -s "$tmp.enabled" "$tmp.after" || exit 1
  LC_ALL=C sort -u "$tmp.rows" > "$dest.tmp.$$" && mv -f "$dest.tmp.$$" "$dest"
)
sd_capture_verified() (
  sd_capture "$1" && sd_capture "$1.check" && cmp -s "$1" "$1.check" || { rm -f "$1.check"; exit 1; }
  rm -f "$1.check"
)
sd_validate() {
  [ -f "$1" ] && [ ! -L "$1" ] && LC_ALL=C sort -cu "$1" && awk -F '\t' '
    $1=="M" && NF==3 && $2~/^[A-Za-z0-9_]+(\.[A-Za-z0-9_]+)+$/ && ($3=="unknown" || $3~/^[0-9]+$/) && !m[$2]++ {next}
    $1=="S" && NF==4 && m[$2] && $3~/^[A-Za-z_][A-Za-z0-9_.:]*$/ && $4~/^[0-9]+$/ {next}
    {bad=1} END {exit bad}' "$1"
}
# Only a completed healthy UI observation (or verified rescue) may advance the
# rolling reference. Passive configuration sampling is NOT health certification.
sd_checkpoint() (
  { [ "$SOFTLOCK_MONITOR" = 1 ] || { { [ "$(read_first "$SD_ROOT/incidents/$(boot_id)/trigger")" = manual ] || [ "$(read_first "$SD_ROOT/incidents/$(boot_id)/trigger")" = forced ]; } &&
      [ "$(read_first "$SD_ROOT/incidents/$(boot_id)/result")" = verified_recovered ]; }; } &&
    [ "$(read_first "$SL_DIR/decision")" = clear ] &&
    [ "$(read_first "$SL_DIR/boot-id")" = "$(boot_id)" ] && boot_complete || exit 1
  sd_init || exit 1
  id=$(boot_id); sd_id "$id" || exit 1
  version=$(vector_version_code); is_number "$version" || exit 1
  dir="$SD_ROOT/healthy/$id"; mkdir "$dir" 2>/dev/null || exit 1
  sd_capture_verified "$dir/config.tsv" && sd_validate "$dir/config.tsv" || exit 1
  hash=$(db_sha "$dir/config.tsv"); [ "${#hash}" -eq 64 ] || exit 1
  write_atomic "$dir/sha256" "$hash" && write_atomic "$dir/vector-version" "$version" &&
    write_atomic "$dir/epoch" "$(date +%s)" && write_atomic "$dir/complete" "$id" && sync &&
    write_atomic "$SD_ROOT/latest-healthy" "$id" || exit 1
  # Keep the most recent 16 checkpoint directories; current pointer is never removed.
  ls -1dt "$SD_ROOT/healthy"/*/ 2>/dev/null | tail -n +17 | while IFS= read -r old; do
    name=$(basename "$old"); [ "$name" != "$id" ] && sd_id "$name" && rm -rf "$old"
  done
)
sd_reference() (
  id=$(read_first "$SD_ROOT/latest-healthy"); sd_id "$id" && [ "$id" != "$(boot_id)" ] || exit 1
  dir="$SD_ROOT/healthy/$id"
  [ "$(read_first "$dir/complete")" = "$id" ] && [ "$(read_first "$dir/vector-version")" = "$(vector_version_code)" ] &&
    sd_validate "$dir/config.tsv" && [ "$(db_sha "$dir/config.tsv")" = "$(read_first "$dir/sha256")" ] || exit 1
  printf '%s\n' "$dir/config.tsv"
)
# Pure planner: never re-enable a disabled module or restore a removed scope.
# Added scopes on already enabled modules are removed rather than disabling them.
sd_plan_delta() {
  awk -F '\t' 'FILENAME==ARGV[1] {if($1=="M") old[$2]=$3; else scopes[$2 SUBSEP $3 SUBSEP $4]=1; next}
    $1=="M" {if(!($2 in old)) {print "D\t" $2 "\tnew_module"; disabled[$2]=1}
      else if($3!="unknown" && old[$2]!="unknown" && $3!=old[$2]) {print "D\t" $2 "\tversion_changed"; disabled[$2]=1}; next}
    $1=="S" && !disabled[$2] && !(($2 SUBSEP $3 SUBSEP $4) in scopes) {print "R\t" $2 "\t" $3 "\t" $4}' "$1" "$2" | LC_ALL=C sort -u
}
sd_suspect() (
  # Existing independent crash attribution requires repeated distinct PIDs,
  # boot-scoped prior observations and a still-current explicit scope.
  : > "$1.suspects" || exit 1
  for target in system_server com.android.systemui com.android.phone com.android.settings; do
    result=$(history_decision "$target" "$(boot_id)") || continue
    printf '%s\n' "$result" | grep -Fxq 'decision=REVIEW_SINGLE_SCOPED_MODULE' || continue
    printf '%s\n' "$result" | sed -n 's/^candidate_for_manual_review=//p' >> "$1.suspects"
  done
  LC_ALL=C sort -u "$1.suspects" > "$1.unique"
  [ "$(wc -l < "$1.unique" | tr -d ' ')" = 1 ] || exit 1
  pkg=$(head -n 1 "$1.unique"); sd_package "$pkg" || exit 1
  printf '%s\n' "$pkg"
)
# A uniquely changed critical module with explicit current-boot Vector load
# evidence is a corroborated recovery candidate, not a causal conclusion.
sd_loaded_candidate() (
  incident="$IN_ROOT/$(boot_id)"; [ -s "$incident/loaded" ] || exit 1
  awk -F '\t' 'FILENAME==ARGV[1] {if($1=="D") d[$2]=1; if($1=="R" && $4==0 && ($3=="system" || $3=="android" || $3=="com.android.systemui")) c[$2]=1; next}
    $1=="S" && $4==0 && ($3=="system" || $3=="android" || $3=="com.android.systemui") && d[$2] {c[$2]=1}
    END{for(p in c) print p}' "$1" "$2" | LC_ALL=C sort -u > "$1.critical"
  [ "$(wc -l < "$1.critical" | tr -d ' ')" = 1 ] || exit 1
  pkg=$(head -n 1 "$1.critical"); grep -Fxq "$pkg" "$incident/loaded" && sd_package "$pkg" || exit 1
  printf '%s\n' "$pkg"
)
sd_allowed() {
  sd_package "$1" || return 1
  case ",$CRASH_EXCLUDE_PACKAGES," in *,"$1",*) return 1;; esac
  [ ! -e "$STATE_DIR/quarantine/pending/$1.record" ] && [ ! -e "$STATE_DIR/quarantine/pending/$1.rollback" ] &&
    [ ! -e "$STATE_DIR/quarantine/active/$1.record" ]
}

# AshReXcue is the hardware watchdog owner. Its published same-boot receipt
# and released watchdog locks are observations, not a cross-project lease.
sd_coord_status() (
  if ! ash_present; then echo ash_absent; exit; fi
  ash_version_supported || { echo ash_unsupported; exit; }
  root="${GUARDIAN_ASH_STATE_DIR:-/data/adb/ashlooper}"
  file="$root/boot_state.prop"
  [ -f "$file" ] && [ ! -L "$file" ] || { echo ash_receipt_missing; exit; }
  awk -F= -v id="$(boot_id)" '
    $1=="boot_id" || $1=="state" || $1=="loops" || $1=="disable" {
      if(NF!=2 || seen[$1]++) bad=1; v[$1]=$2
    }
    END {
      if(bad || !seen["boot_id"] || !seen["state"] || !seen["loops"] || !seen["disable"]) print "ash_receipt_invalid"
      else if(v["boot_id"]!=id) print "ash_receipt_stale"
      else if(v["state"]=="booting" || v["state"]=="monitoring") print "ash_watchdog_active"
      else if(v["state"]=="stable" && v["loops"]=="0" && v["disable"]=="none") print "ash_stable"
      else print "ash_recovery_or_unknown"
    }' "$file"
)
sd_coord_guard() (
  state=$(sd_coord_status)
  if [ "$state" = ash_stable ]; then
    root="${GUARDIAN_ASH_STATE_DIR:-/data/adb/ashlooper}"
    for lock in "$root/locks/service.lock" "$root/locks/state.lock"; do
      if [ -e "$lock" ] || [ -L "$lock" ]; then state=ash_watchdog_active; break; fi
    done
  fi
  [ -z "${1:-}" ] || write_atomic "$1/coordination" "$state" || exit 1
  case "$state" in ash_absent|ash_stable) exit 0;; *) exit 1;; esac
)
sd_coord_wait() (
  dir="$1"; n=0
  while ! sd_coord_guard "$dir"; do
    case "$(read_first "$dir/coordination")" in ash_watchdog_active|ash_receipt_missing|ash_receipt_stale) :;; *) exit 1;; esac
    [ "$n" -lt 12 ] || exit 1
    sleep 5
    n=$((n+1))
  done
)
# Guard immediately before the actual command, also inside quarantine lock.
# Re-evaluate the lane's authority at every mutation, including inside the
# quarantine lock. Manual requests never manufacture automatic confirmation.
sd_lane_armed() (
  load_config
  case "$(read_first "$1/trigger")" in
    forced) fr_authorized ;;
    manual) [ "$AUTO_RECOVERY" = 0 ] && mr_authorized ;;
    automatic|'') [ "$AUTO_RECOVERY" = 0 ] && [ "$SOFTLOCK_DELTA_AUTO" = 1 ] && [ "$SOFTLOCK_MONITOR" = 1 ];;
    *) exit 1;;
  esac
)
sd_framework_ready() (
  if boot_complete; then exit 0; fi
  case "$(read_first "$1/trigger")" in manual|forced) sd_lane_armed "$1" || exit 1;; *) exit 1;; esac
    [ "$(getprop init.svc.zygote 2>/dev/null)" = running ] &&
    vector_bounded 8 status >/dev/null 2>&1
)
sd_action_guard() (
  dir="$1"
  sd_lane_armed "$dir" && sd_coord_guard "$dir" && [ "$(boot_id)" = "$(basename "$dir")" ] &&
    sd_framework_ready "$dir" && [ "$(pidof system_server 2>/dev/null | awk '{print $1}')" = "$(read_first "$dir/old-system-server")" ]
)

sd_status() {
  echo "softlock_delta_auto=$SOFTLOCK_DELTA_AUTO"
  echo "softlock_delta_healthy_boot=$(read_first "$SD_ROOT/latest-healthy")"
  sd_current="$SD_ROOT/incidents/$(boot_id)"
  echo "softlock_delta_result=$(read_first "$sd_current/result")"
  echo "softlock_delta_coordination=$(read_first "$sd_current/coordination")"
  echo "softlock_delta_ash_state=$(sd_coord_status)"
  echo "softlock_delta_plan_source=$(read_first "$sd_current/source")"
  echo "softlock_delta_actions=$([ -f "$sd_current/plan" ] && wc -l < "$sd_current/plan" | tr -d ' ' || echo 0)"
}
# Scope changes are journaled with exact target/user pair; full enabled/scope
# state is re-read and compared after each command, not inferred from CLI success.
sd_apply() (
  dir="$1"; cmp -s "$dir/plan" "$dir/plan.sealed" && [ "$(db_sha "$dir/before")" = "$(read_first "$dir/before.sha256")" ] &&
    [ "$(db_sha "$dir/plan")" = "$(read_first "$dir/plan.sha256")" ] && cp "$dir/before" "$dir/expected" || exit 1
  tab=$(printf '\t'); n=0
  while IFS="$tab" read -r op pkg arg user; do
    sd_lane_armed "$dir" || exit 1
    sd_action_guard "$dir" && sd_allowed "$pkg" &&
      [ "$(pidof system_server 2>/dev/null | awk '{print $1}')" = "$(read_first "$dir/old-system-server")" ] || exit 1
    sd_capture "$dir/current" && cmp -s "$dir/current" "$dir/expected" || exit 1
    n=$((n+1)); write_atomic "$dir/pending" "$n|$op|$pkg|$arg|$user" && sync || exit 1
    case "$op" in
      D) awk -F '\t' -v p="$pkg" '$2!=p' "$dir/expected" > "$dir/next" || exit 1
         (q_apply "$pkg" auto "$dir") || exit 1;;
      R) awk -F '\t' -v p="$pkg" -v a="$arg" -v u="$user" '!($1=="S" && $2==p && $3==a && $4==u)' "$dir/expected" > "$dir/next" || exit 1
         (q_init && q_lock && sd_capture "$dir/locked-current" && cmp -s "$dir/locked-current" "$dir/expected" && sd_action_guard "$dir" &&
           vector_bounded 15 --json scope rm "$pkg" "$arg/$user" > "$dir/scope-command-$n" 2>&1 &&
           grep -Eq '"success"[[:space:]]*:[[:space:]]*true' "$dir/scope-command-$n") || exit 1;;
      *) exit 1;;
    esac
    sd_capture "$dir/current" && cmp -s "$dir/current" "$dir/next" || exit 1
    if [ "$op" = D ]; then cp "$STATE_DIR/quarantine/active/$pkg.record" "$dir/quarantine-$n.record" || exit 1; fi
    mv -f "$dir/next" "$dir/expected" && printf '%s\t%s\t%s\t%s\t%s\n' "$n" "$op" "$pkg" "$arg" "$user" >> "$dir/applied" && sync || exit 1
    rm -f "$dir/pending"
  done < "$dir/plan"
  sd_capture_verified "$dir/after" && cmp -s "$dir/after" "$dir/expected" && ! cmp -s "$dir/before" "$dir/after"
)
# One durable incident directory per kernel boot. No blind restart, no retries
# after partial application, no hardware reboot or SQLite writes in this lane.
sd_recover() (
  sd_init || exit 1
  id=$(boot_id); sd_id "$id" || exit 1
  lane="${1:-automatic}"
  case "$lane" in
    forced) fr_authorized || exit 1;;
    manual) [ "$AUTO_RECOVERY" = 0 ] && mr_authorized || exit 1;;
    automatic)
      [ "$AUTO_RECOVERY" = 0 ] && [ "$SOFTLOCK_DELTA_AUTO" = 1 ] && [ "$SOFTLOCK_MONITOR" = 1 ] &&
        [ "$(read_first "$SL_DIR/decision")" = confirmed ] && [ "$(read_first "$SL_DIR/boot-id")" = "$id" ] &&
        [ "$(read_first "$BOOT_DIR/pending-id")" = "$id" ] || exit 1;;
    *) exit 1;;
  esac
  { [ "$lane" = forced ] || [ "$(read_first "$BOOT_DIR/last-success-id")" != "$id" ]; } &&
    [ ! -e "$BOOT_DIR/manual-restore" ] && [ ! -e "$OS_REQ" ] &&
    [ "$(getprop init.svc.zygote 2>/dev/null)" = running ] && command -v setprop >/dev/null 2>&1 || exit 1
  pid=$(pidof system_server 2>/dev/null | awk '{print $1}'); is_number "$pid" || exit 1
  dir="$SD_ROOT/incidents/$id"; mkdir "$dir" 2>/dev/null || exit 1
  # Serialize with other delta incidents; existing quarantine operations use their own lock.
  write_atomic "$dir/trigger" "$lane" && write_atomic "$dir/result" planning && write_atomic "$dir/old-system-server" "$pid" || exit 1
  sd_coord_wait "$dir" || { write_atomic "$dir/result" ash_deferred; exit 1; }
  write_atomic "$dir/coordination-admission" "$(read_first "$dir/coordination")" || exit 1
  sd_action_guard "$dir" || { write_atomic "$dir/result" restart_blocked; exit 1; }
  ref=$(sd_reference) || ref=
  [ -z "$ref" ] || cp "$ref" "$dir/reference" || exit 1
  sd_capture_verified "$dir/before" && sd_validate "$dir/before" || { write_atomic "$dir/result" inventory_unverified; exit 1; }
  # Collect current crash evidence before consulting same-boot history. Explicit
  # Vector loads remain supporting evidence, never sole authorization.
  crash_collect >/dev/null 2>&1 || :
  : > "$dir/delta" || exit 1
  if [ -n "$ref" ]; then sd_plan_delta "$dir/reference" "$dir/before" > "$dir/delta" || exit 1; fi
  suspect=$(sd_suspect "$dir/attribution") || suspect=
  if [ -n "$suspect" ] && awk -F '\t' -v p="$suspect" '$1=="M" && $2==p{found=1} END{exit !found}' "$dir/before"; then
    printf 'D\t%s\tcorrelated_suspect\n' "$suspect" > "$dir/plan" && write_atomic "$dir/source" crash_correlation || exit 1
  elif [ -n "$ref" ] && suspect=$(sd_loaded_candidate "$dir/delta" "$dir/before"); then
    # Preserve scope-only repair rather than disabling the entire changed module.
    awk -F '\t' -v p="$suspect" '$2==p' "$dir/delta" > "$dir/plan" && write_atomic "$dir/source" loaded_critical_delta || exit 1
  else
    [ -n "$ref" ] || { write_atomic "$dir/result" no_verified_healthy_reference; exit 1; }
    cp "$dir/delta" "$dir/plan" && write_atomic "$dir/source" healthy_delta || exit 1
  fi
  if [ ! -s "$dir/plan" ]; then write_atomic "$dir/result" no_actionable_delta; exit 1; fi
  # Preflight ALL rows before the first change. Refuse oversized/unsafe batches.
  [ "$(wc -l < "$dir/plan" | tr -d ' ')" -le 32 ] || { write_atomic "$dir/result" delta_too_large; exit 1; }
  while IFS="$(printf '\t')" read -r op pkg arg user; do
    sd_allowed "$pkg" || { write_atomic "$dir/result" protected_or_pending_module; exit 1; }
  done < "$dir/plan"
  cp "$dir/plan" "$dir/plan.sealed" && write_atomic "$dir/plan.sha256" "$(db_sha "$dir/plan")" &&
    write_atomic "$dir/before.sha256" "$(db_sha "$dir/before")" && write_atomic "$dir/result" applying && sync || exit 1
  sd_apply "$dir" || { write_atomic "$dir/result" partial_or_unverified_no_restart; exit 1; }
  sd_lane_armed "$dir" && [ "$(boot_id)" = "$id" ] && [ "$(pidof system_server 2>/dev/null | awk '{print $1}')" = "$pid" ] || { write_atomic "$dir/result" restart_blocked; exit 1; }
  write_atomic "$dir/after.sha256" "$(db_sha "$dir/after")" && write_atomic "$dir/result" restart_requested && sync || exit 1
  SOFTLOCK_ZYGOTE_RESTART=1
  if sl_soft_restart "$dir"; then sd_verify_repaired "$dir"; exit $?; fi
  write_atomic "$dir/result" restart_unverified_no_retry
  exit 1
)

# Manual reversal of an individually verified scope removal; never restore the
# entire prior scope or re-enable modules. A durable pending undo blocks retries.
sd_undo_scope() (
  id="$1"; pkg="$2"; app="$3"; user="$4"
  sd_id "$id" && sd_package "$pkg" && printf '%s\n' "$app" | grep -Eq '^[A-Za-z_][A-Za-z0-9_.:]*$' && is_number "$user" || exit 2
  boot_complete && [ "$(read_first "$BOOT_DIR/last-success-id")" = "$(boot_id)" ] || exit 1
  dir="$SD_ROOT/incidents/$id"; sd_journal_valid "$dir" && [ ! -e "$dir/pending" ] || exit 1
  sd_coord_guard || exit 1
  q_init && q_lock || exit 1
  n=$(awk -F '\t' -v p="$pkg" -v a="$app" -v u="$user" '$2=="R" && $3==p && $4==a && $5==u {print $1}' "$dir/applied")
  is_number "$n" && [ ! -e "$dir/undo-$n" ] || exit 1
  sd_capture_verified "$dir/undo-$n.before" || exit 1
  awk -F '\t' -v p="$pkg" -v a="$app" -v u="$user" '$1=="M" && $2==p{en=1} $1=="S" && $2==p && $3==a && $4==u{present=1} END{exit !(en&&!present)}' "$dir/undo-$n.before" || exit 1
  (set -C; printf 'pending\n' > "$dir/undo-$n") || exit 1
  { cat "$dir/undo-$n.before"; printf 'S\t%s\t%s\t%s\n' "$pkg" "$app" "$user"; } | LC_ALL=C sort -u > "$dir/undo-$n.expected" || exit 1
  sync
  sd_coord_guard && vector_bounded 15 --json scope add "$pkg" "$app/$user" > "$dir/undo-$n.command" 2>&1 &&
    grep -Eq '"success"[[:space:]]*:[[:space:]]*true' "$dir/undo-$n.command" &&
    sd_capture_verified "$dir/undo-$n.after" && cmp -s "$dir/undo-$n.after" "$dir/undo-$n.expected" || exit 1
  write_atomic "$dir/undo-$n" verified
)

# Only an explicitly armed legacy hardware fallback may handle an incident
# with no actionable repair. No escalation after a partial/unknown mutation or
# restart; AshReXcue remains sole hardware-reboot owner when present.
sd_escalate() (
  dir="$SD_ROOT/incidents/$(boot_id)"; [ -d "$dir" ] || exit 1
  case "$(read_first "$dir/trigger")" in automatic|'') :;; *) exit 1;; esac
  case "$(read_first "$dir/result")" in no_actionable_delta|no_verified_healthy_reference) :;; *) exit 1;; esac
  load_config
  [ "$SOFTLOCK_DELTA_AUTO" = 1 ] && [ "$AUTO_SOFTLOCK" = 1 ] && [ "$SOFTLOCK_SELECTIVE" = 0 ] &&
    [ "$AUTO_SAFE_MODE" = 1 ] && [ "$AUTO_BOOTLOOP_REBOOT" = 1 ] || exit 1
  ash_present && { write_atomic "$dir/escalation" ashrexcue_hardware_owner; exit 1; }
  [ ! -e "$dir/escalation" ] && write_atomic "$dir/escalation" legacy_bounded_fallback_requested && sync || exit 1
  sl_recover
)

# Durable verification can resume if a framework restart killed the original
# root service shell. Never issue another restart from this path.
sd_verify_repaired() (
  dir="$1"; verified_pid="${SL_NEW_PID:-}"; is_number "$verified_pid" && [ "$(read_first "$SL_DIR/restart-verification")" = ui_signals_clear_not_device_certified ] &&
    [ "$(db_sha "$dir/after")" = "$(read_first "$dir/after.sha256")" ] &&
    sd_capture_verified "$dir/post-restart" && cmp -s "$dir/post-restart" "$dir/after" || { write_atomic "$dir/result" restart_config_unverified; exit 1; }
  new=$(pidof system_server 2>/dev/null | awk '{print $1}'); is_number "$new" && [ "$new" = "$verified_pid" ] && [ "$new" != "$(read_first "$dir/old-system-server")" ] && sd_coord_guard "$dir" || exit 1
  write_atomic "$dir/new-system-server" "$new" && sl_record clear delta_repair_verified && write_atomic "$dir/result" verified_recovered
)
sd_resume() (
  id=$(boot_id); sd_id "$id" || exit 1
  dir="$SD_ROOT/incidents/$id"
  case "$(read_first "$dir/result")" in restart_requested|restart_unverified_no_retry|restart_config_unverified|verified_recovered) :;; *) exit 1;; esac
  [ "$(read_first "$SL_DIR/restart-request")" = "$id" ] || exit 1
  old=$(read_first "$dir/old-system-server"); is_number "$old" || exit 1
  new=$(pidof system_server 2>/dev/null | awk '{print $1}'); is_number "$new" && [ "$new" != "$old" ] || exit 1
  if sl_watch_restart "$old"; then sd_verify_repaired "$dir"; exit $?; fi
  write_atomic "$dir/result" restart_unverified_no_retry
  exit 1
)


# Sealed plan and exact applied-prefix validation; unknown pending actions are
# never advertised as reversible. Historical receipts are read-only.
sd_journal_valid() (
  dir="$1"
  [ -d "$dir" ] && [ ! -L "$dir" ] && [ -f "$dir/plan" ] && [ -f "$dir/applied" ] &&
    [ ! -L "$dir/plan" ] && [ ! -L "$dir/applied" ] &&
    cmp -s "$dir/plan" "$dir/plan.sealed" &&
    [ "$(db_sha "$dir/plan")" = "$(read_first "$dir/plan.sha256")" ] &&
    awk -F '\t' 'FILENAME==ARGV[1]{p[FNR]=$0; next}
      {i++; idx=$1; sub(/^[^\t]*\t/,"",$0); sub(/\t$/,"",$0); if($0!=p[i] || $0=="" || idx!=i) bad=1}
      END{exit bad}' "$dir/plan" "$dir/applied"
)
sd_list() (
  ls -1dt "$SD_ROOT/incidents"/*/ 2>/dev/null | head -n 64 | while IFS= read -r dir; do
    dir=${dir%/}
    [ -d "$dir" ] && [ ! -L "$dir" ] || continue
    id=${dir##*/}; sd_id "$id" || continue
    printf '%s\t%s\n' "$id" "$(read_first "$dir/result")"
  done
)
sd_inspect() (
  id="$1"; [ "$id" != current ] || id=$(boot_id)
  sd_id "$id" || exit 2
  dir="$SD_ROOT/incidents/$id"; [ -d "$dir" ] && [ ! -L "$dir" ] || exit 1
  echo "boot_id=$id"
  for key in result trigger source coordination coordination-admission old-system-server new-system-server plan.sha256 after.sha256 pending; do
    printf '%s=%s\n' "$(printf '%s' "$key" | tr '.-' '__')" "$(read_first "$dir/$key")"
  done
  if sd_journal_valid "$dir"; then
    echo 'journal=verified_applied_prefix'
    while IFS="$(printf '\t')" read -r n op pkg arg user; do
      printf 'action\t%s\t%s\t%s\t%s\t%s\t%s\n' "$n" "$op" "$pkg" "$arg" "$user" "$(read_first "$dir/undo-$n")"
    done < "$dir/applied"
  else echo 'journal=no_verified_applied_prefix'; fi
)
sd_undo() (
  id="$1"; n="$2"
  sd_id "$id" && is_number "$n" && [ "$n" -ge 1 ] && [ "$n" -le 32 ] || exit 2
  dir="$SD_ROOT/incidents/$id"; sd_journal_valid "$dir" || exit 1
  [ ! -e "$dir/pending" ] && [ ! -e "$dir/undo-$n" ] || exit 1
  boot_complete && [ "$(read_first "$BOOT_DIR/last-success-id")" = "$(boot_id)" ] && sd_coord_guard || exit 1
  row=$(awk -F '\t' -v n="$n" '$1==n{print}' "$dir/applied")
  [ -n "$row" ] || exit 1
  IFS="$(printf '\t')" read -r idx op pkg arg user <<EOF
$row
EOF
  sd_package "$pkg" || exit 1
  case "$op" in
    R) sd_undo_scope "$id" "$pkg" "$arg" "$user";;
    D) record="$dir/quarantine-$n.record"
       [ -s "$record" ] && [ "$(cut -d '|' -f2 "$record")" = "$id" ] || exit 1
       (set -C; printf 'pending\n' > "$dir/undo-$n") && sync || exit 1
       (q_rollback "$pkg" "$record") && write_atomic "$dir/undo-$n" verified;;
    *) exit 1;;
  esac
)
sd_qualification() (
  sd_inspect "$1" || exit $?
  id="$1"; [ "$id" != current ] || id=$(boot_id)
  dir="$SD_ROOT/incidents/$id"
  echo "android_sdk=$(getprop ro.build.version.sdk)"
  echo "current_boot=$(boot_id)"
  echo "current_vector_version=$(vector_version_code)"
  echo 'physical_device_certified=0'
  if [ "$(read_first "$dir/result")" = verified_recovered ] &&
     sd_journal_valid "$dir" && [ -s "$dir/post-restart" ] &&
     cmp -s "$dir/post-restart" "$dir/after" &&
     [ "$(db_sha "$dir/after")" = "$(read_first "$dir/after.sha256")" ] &&
     is_number "$(read_first "$dir/new-system-server")" &&
     [ "$(read_first "$dir/new-system-server")" != "$(read_first "$dir/old-system-server")" ]; then
    echo 'repair_evidence=verified_config_and_changed_pid'
  else echo 'repair_evidence=incomplete'; fi
)
