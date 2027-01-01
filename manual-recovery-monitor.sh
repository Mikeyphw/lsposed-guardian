#!/system/bin/sh
MODDIR="${0%/*}"
. "$MODDIR/lib/common.sh" || exit 1
. "$MODDIR/lib/crash.sh" || exit 1
. "$MODDIR/lib/history.sh" || exit 1
. "$MODDIR/lib/vector-compat.sh" || exit 1
. "$MODDIR/lib/quarantine.sh" || exit 1
. "$MODDIR/lib/boot-probe.sh" || exit 1
. "$MODDIR/lib/boot-trial.sh" || exit 1
. "$MODDIR/lib/one-shot.sh" || exit 1
. "$MODDIR/lib/safe-mode.sh" || exit 1
. "$MODDIR/lib/softlock.sh" || exit 1
. "$MODDIR/lib/incident.sh" || exit 1
. "$MODDIR/lib/softlock-delta.sh" || exit 1
. "$MODDIR/lib/manual-recovery.sh" || exit 1
init_state || exit 1
mr_listen
