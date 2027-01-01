#!/bin/sh
# Native Termux read-only acceptance. Full stdout/stderr copied to Termux clipboard.
set -u
G=/data/adb/modules/lsposed_guardian/guardian.sh
OUT=$(mktemp "${TMPDIR:-/data/local/tmp}/guardian-check.XXXXXX") || exit 1
status=0
{
  for task in selftest doctor quarantine-lab recovery-lab qualification integrity report softlock-status softlock-delta-list manual-recovery-doctor manual-recovery-history; do
    printf '\n=== %s ===\n' "$task"
    su -c "'$G' $task"
    rc=$?
    printf 'exit_code=%s\n' "$rc"
    [ "$rc" -eq 0 ] || status=1
  done
  printf '\n=== active / staged runtime parity ===\n'
  python3 "$(dirname "$0")/runtime_parity.py" || status=1
  printf '\n=== historical acceptance export ===\n'
  python3 "$(dirname "$0")/acceptance_export.py" || status=1
} > "$OUT" 2>&1
cat "$OUT"
if command -v termux-clipboard-set >/dev/null 2>&1 && termux-clipboard-set < "$OUT"; then
  echo 'PASS_GUARDIAN_OUTPUT_COPIED_TO_TERMUX_CLIPBOARD'
  rm -f "$OUT"
else
  echo "Clipboard unavailable; diagnostics saved: $OUT"
fi
exit "$status"
