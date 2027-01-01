#!/system/bin/sh
# Preserve snapshots and logs for a potential recovery/reinstall. Disarm on uninstall.
STATE=/data/adb/lsposed-guardian
CFG="$STATE/config.conf"
if [ -f "$CFG" ]; then
  { sed '/^MANUAL_RECOVERY_ENABLED=/d;s/^AUTO_RECOVERY=.*/AUTO_RECOVERY=0/' "$CFG"; printf '\nMANUAL_RECOVERY_ENABLED=0\n'; } > "$CFG.uninstall-tmp" &&
    chmod 600 "$CFG.uninstall-tmp" && mv -f "$CFG.uninstall-tmp" "$CFG"
fi
rm -f "$STATE/boot/manual-restore" "$STATE/forced-recovery/queued"
exit 0
