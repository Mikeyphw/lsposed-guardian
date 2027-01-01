#!/system/bin/sh
# MR07: persistent explicit request for exactly the next kernel boot.
# This lane does not require boot health, UI evidence or any enabled auto flag.
FR_ROOT="$STATE_DIR/forced-recovery"
fr_id() { printf '%s\n' "$1" | grep -Eq '^[a-fA-F0-9]{8}-[a-fA-F0-9]{4}-[a-fA-F0-9]{4}-[a-fA-F0-9]{4}-[a-fA-F0-9]{12}$'; }
fr_dir() { printf '%s/claims/%s\n' "$FR_ROOT" "$(boot_id)"; }
fr_init() {
  umask 077
  mkdir -p "$FR_ROOT/claims" && chmod 700 "$FR_ROOT" "$FR_ROOT/claims"
}
# Boot-scoped lock: a killed caller cannot prevent claims on a later boot.
fr_lock() {
  fr_init && fr_id "$(boot_id)" || return 1
  FR_LOCK="$FR_ROOT/lock-$(boot_id)"
  mkdir "$FR_LOCK" 2>/dev/null || return 1
  trap 'rmdir "$FR_LOCK" 2>/dev/null || :' EXIT
}
fr_arm() (
  fr_lock || exit 1
  id=$(boot_id)
  # Never move an older unclaimed request to another boot or overwrite it.
  if [ -e "$FR_ROOT/queued" ]; then
    [ "$(read_first "$FR_ROOT/queued")" = "$id" ] || { echo 'Existing request is unclaimed; cancel it first' >&2; exit 1; }
  else
    write_atomic "$FR_ROOT/queued" "$id" && sync || exit 1
  fi
  echo "recovery_next_boot=armed; origin_boot=$id; reboot_not_requested=true"
)
fr_claimed() (
  id=$(boot_id); fr_id "$id" || exit 1
  dir=$(fr_dir); origin=$(read_first "$dir/origin")
  fr_id "$origin" && [ "$origin" != "$id" ]
)
fr_restore_clear() (
  [ ! -e "$BOOT_DIR/manual-restore" ] && [ ! -e "$OS_REQ" ] || exit 1
  [ -e "$OS_TX" ] || exit 0
  # A completed historical restore receipt is not an active transaction.
  case "$(read_first "$OS_TX/phase")" in
    HEALTH_CONFIRMED|ABORTED_ORIGINAL_RESTORED|REFUSED_BEFORE_SWAP) exit 0;;
    *) exit 1;;
  esac
)
fr_claim() (
  [ -e "$FR_ROOT/queued" ] || exit 0
  fr_lock || exit 1
  id=$(boot_id); origin=$(read_first "$FR_ROOT/queued")
  fr_id "$origin" || exit 1
  [ "$origin" != "$id" ] || exit 0
  dir=$(fr_dir)
  mkdir -p "$dir" || exit 1
  [ ! -e "$dir/origin" ] || exit 1
  # Record conflicts before the offline restore hook consumes its request.
  if ! fr_restore_clear; then
    write_atomic "$dir/conflict" offline_restore || exit 1
  fi
  # Atomic transfer: no request can be inherited by a third kernel boot.
  mv "$FR_ROOT/queued" "$dir/origin" && sync || exit 1
  write_atomic "$FR_ROOT/latest-claim" "$id" || :
  log BOOT 'Explicit one-shot next-boot recovery claimed'
)
fr_reserved() (
  fr_claimed && { [ ! -e "$(fr_dir)/cancelled" ] || [ -d "$(fr_dir)/attempt" ]; }
)
fr_cancel() (
  # Do not create state on emergency-off if nothing has ever been armed.
  [ -d "$FR_ROOT" ] || { echo 'recovery_next_boot=not_armed'; exit 0; }
  fr_lock || exit 1
  if fr_claimed; then write_atomic "$(fr_dir)/cancelled" "$(boot_id)" || exit 1; fi
  rm -f "$FR_ROOT/queued" && sync || exit 1
  echo 'recovery_next_boot=cancelled; existing_mutations_preserved=true'
)
fr_authorized() (
  fr_claimed || exit 1
  dir=$(fr_dir)
  [ "$(read_first "$dir/attempt/result")" = dispatching ] &&
    [ ! -e "$dir/cancelled" ] && [ ! -e "$dir/conflict" ] &&
    fr_restore_clear &&
    [ "$(read_first "$SL_DIR/selective-attempt")" != "$(boot_id)" ] &&
    [ "$(read_first "$SL_DIR/recovery-attempt")" != "$(boot_id)" ]
)
fr_ready() (
  [ "$(getprop init.svc.zygote 2>/dev/null)" = running ] &&
    is_number "$(pidof system_server 2>/dev/null | awk '{print $1}')" &&
    vector_bounded 8 status >/dev/null 2>&1
)
fr_finalize() (
  id=$(boot_id); dir=$(fr_dir)
  fr_claimed && [ "$(read_first "$SD_ROOT/incidents/$id/trigger")" = forced ] &&
    [ "$(read_first "$SD_ROOT/incidents/$id/result")" = verified_recovered ] &&
    [ "$(read_first "$SL_DIR/decision")" = clear ] &&
    [ "$(read_first "$SL_DIR/boot-id")" = "$id" ] || exit 1
  write_atomic "$BOOT_DIR/last-success-id" "$id" &&
    write_atomic "$BOOT_DIR/failures" 0 && write_atomic "$BOOT_DIR/auto-reboot-count" 0 || exit 1
  rm -f "$BOOT_DIR/pending-id"
  [ "$(read_first "$SD_ROOT/latest-healthy")" = "$id" ] || sd_checkpoint ||
    log WARN 'Forced recovery verified; healthy delta checkpoint unavailable'
  write_atomic "$dir/attempt/result" verified_recovered
)
# Called only under the service lock. A durable attempt precedes all live reads.
fr_run() (
  fr_claimed || exit 1
  dir=$(fr_dir); id=$(boot_id)
  if ! mkdir "$dir/attempt" 2>/dev/null; then
    [ "$(read_first "$dir/attempt/result")" = verified_recovered ] && exit 0
    [ "$(read_first "$SD_ROOT/incidents/$id/trigger")" = forced ] &&
      sd_resume && fr_finalize
    exit $?
  fi
  write_atomic "$dir/attempt/result" dispatching && sync || exit 1
  fr_authorized || { write_atomic "$dir/attempt/result" cancelled_or_conflict; exit 1; }
  mkdir -p "$SL_DIR" && chmod 700 "$SL_DIR" || exit 1
  waited=0
  while ! fr_ready; do
    fr_authorized || { write_atomic "$dir/attempt/result" cancelled_or_conflict; exit 1; }
    [ "$waited" -lt "$BOOT_WAIT_SECONDS" ] || { write_atomic "$dir/attempt/result" framework_unavailable; exit 1; }
    sleep 5; waited=$((waited+5))
  done
  fr_authorized || { write_atomic "$dir/attempt/result" cancelled_or_conflict; exit 1; }
  if sd_recover forced; then fr_finalize; exit $?; fi
  result=$(read_first "$SD_ROOT/incidents/$id/result")
  write_atomic "$dir/attempt/result" "${result:-repair_refused_or_unverified}"
  exit 1
)
fr_verify() (
  fr_claimed && [ "$(read_first "$SD_ROOT/incidents/$(boot_id)/trigger")" = forced ] || exit 1
  lock="${GUARDIAN_LOCK_DIR:-/dev/lsposed_guardian_service_lock}"
  mkdir "$lock" 2>/dev/null || exit 1
  trap 'rmdir "$lock" 2>/dev/null || :' EXIT
  sd_resume && fr_finalize
)
fr_status() (
  echo "recovery_next_boot_queued_from=$(read_first "$FR_ROOT/queued")"
  id=$(read_first "$FR_ROOT/latest-claim")
  fr_claimed && id=$(boot_id)
  fr_id "$id" || exit 0
  dir="$FR_ROOT/claims/$id"
  echo "recovery_next_boot_claimed_boot=$id"
  echo "recovery_next_boot_origin=$(read_first "$dir/origin")"
  echo "recovery_next_boot_cancelled=$([ -e "$dir/cancelled" ] && echo true || echo false)"
  result=$(read_first "$dir/attempt/result")
  echo "recovery_next_boot_result=${result:-claimed_not_dispatched}"
)
