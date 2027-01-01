> **v0.14.0-alpha.2 — MR07 forced next-boot recovery (host-only candidate):** arm from a root terminal using `guardian.sh recovery-next-boot --apply`; no UI, health, Vector or detection prerequisites to arm. Consumed once at the next kernel boot. See [manual recovery](docs/MANUAL_RECOVERY.md).

> **v0.14.0-alpha.1 — MR01–MR06 manual Lockdown recovery (host-only candidate):** enabled by default for unresolved hardware boots. Independent statsd listener, same verified suspect/delta repair engine, no blind restart. Healthy-session Lockdown remains unchanged. Device access is unqualified. See [manual recovery](docs/MANUAL_RECOVERY.md).

> **v0.13.1 — SL01–SL05 + SL07 automatic delta repair (host-qualified only):** A confirmed post-boot soft lock now automatically selects a corroborated module or rolls back newly enabled modules, changed APK versions and added scopes against the latest UI-certified hardware-boot checkpoint, then verifies the resulting configuration and requests one primary-Zygote restart. No blind restart, no unattended SQLite restore. Existing configurations without the new `SOFTLOCK_DELTA_AUTO` key inherit the requested ON default; `guardian.sh softlock-off` explicitly disarms all soft-lock responses. Guardian defers to an active or unverified AshReXcue watchdog; incident journals expose verified actions and explicit undo. No continuous runtime monitor. See [recovery contract](docs/SOFTLOCK_DELTA.md).

> **v0.12.4 host implementation (not device-qualified):** Adds corroborated FallbackHome/keyguard and process-start failure observations, independently opt-in single-module quarantine plus one Zygote restart, runtime capability-based support for future Vector versions, and an optional verified manual-only SQLite backup vault. None is automatically armed on upgrade; live DB restore remains blocked. [Safety contract and device limits](docs/ROADMAP.md).

> **v0.12.2 post-boot soft-lock guard:** Guardian now recognizes a sustained visible Android boot-progress window after framework boot completion, with a separate opt-in, one-shot Vector rescue and WebUI control. [Scope, risks and device acceptance](docs/SOFTLOCK_V0122.md). Detection runs without enabling an automatic reboot.

> **v0.12.1 audited WebUI hotfix:** One consolidated KernelSU WebUI redesign. See [docs/WEBUI_V012.md](docs/WEBUI_V012.md) for the protection dashboard, automatic controls, sampler diagnostics, modules, activity and rollback limitations. This update does **not** enable any automatic action during installation. See [the requirement-by-requirement audit](docs/WEBUI_V012_AUDIT.md) for delivered functions and device acceptance still open.

# LSPosed Guardian v0.9.0 — consolidated isolated fault-lab and full-output WebUI

Independent KernelSU/Vector safety monitor. Upgrading from v0.8 retains `/data/adb/lsposed-guardian` recovery history, the pinned legacy baseline, and the `com.openai.chatgpt` crash exclusion. **Automatic recovery is disabled and unqualified; this release never promotes legacy snapshots or silently enables module toggles.**

## Consolidated v0.9 features

- Incorporates the user-confirmed v0.8 full-output KernelSU WebUI fix into the installed module ZIP. The callback form of `ksu.exec` preserves stdout/stderr/exit code instead of reporting only one module.
- Full Vector module inventory with enabled/disabled filtering and search, discrepancy warning against the daemon's enabled count, and **per-module read-only explicit scope inspection**.
- `qualification`: reports recovery gates separately from lab successes. A sandbox pass **cannot** certify live quarantine or actual early-boot restoration.
- `quarantine-lab`: executes Guardian's actual journal/disable/rollback/reconcile functions against a synthetic in-process Vector backend and private sandbox directory, injecting no-op success, lost acknowledgement, ledger write failure, and unrelated inventory mutation. No call to the installed Vector CLI.
- `recovery-lab`: retains its copied-DB staging/corruption/interruption tests, adding post-commit fault rollback with WAL/SHM preservation **within a simulation**. This does **not** mean actual `offline_restore` is qualified.
- Keeps all v0.7/v0.8 crash exclusion, historical scope tracking, pinned snapshot, manual transaction and recovery safety gates.

## Upgrade

Install `LSPosed-Guardian-v0.9.0.zip` via KernelSU or:

```sh
su -c 'ksud module install /sdcard/Download/LSPosed-Guardian-v0.9.0.zip'
```

Reboot. Open the Guardian WebUI and verify **Modules** lists the entire Vector inventory; tap **Scopes** to inspect a module. The UI never enables/disables modules, sets scopes, queues restoration or runs arbitrary commands. The WebUI has no network requests or external dependencies.

## Real-device acceptance (automatically copies output to Termux clipboard)

```sh
G=/data/adb/modules/lsposed_guardian/guardian.sh
OUT=$(mktemp)
{
  for task in 'selftest' 'doctor' 'quarantine-lab' 'recovery-lab' 'qualification' 'quarantine-status' 'integrity' 'report'; do
    printf '\n=== %s ===\n' "$task"
    su -c "$G $task"
    printf 'exit_code=%s\n' "$?"
  done
} 2>&1 | tee "$OUT"
if command -v termux-clipboard-set >/dev/null 2>&1 && termux-clipboard-set < "$OUT"; then
  echo 'Copied complete diagnostics to Termux clipboard'
  rm -f "$OUT"
else
  echo "Clipboard unavailable. Copy from: $OUT"
fi
```

Expected isolated-lab markers: `PASS_GUARDIAN_ISOLATED_QUARANTINE_LAB`, `PASS_GUARDIAN_ISOLATED_RECOVERY_LAB`; `qualification=UNQUALIFIED` and `actual_early_boot_restore_test=NOT_VERIFIED` MUST remain. A successful lab does not change `device_restore_qualified=0`.

## Explicit limits and next gate

No real device was used by host regressions. No writable WebUI, no automatic quarantine, and no actual early-boot restore was qualified. Real-device qualification requires a disposable Android setup with a test Vector config, controlled failed-boot injection, verified SELinux/context and WAL/journal behavior, and independently recoverable rollback. Do not manually set `RECOVERY_DEVICE_QUALIFIED=1`, run `arm`, or queue `restore --apply` on your daily-use device.

## Public source and Devtool development

This repository contains the consolidated repaired **Guardian 0.9.0** source (including the Android-tested quarantine-lab journal fix). It is intended to live at `~/Code/lsposed-guardian` on Termux. The generated `devtoolw` launcher delegates every workflow to Devtool's canonical runner, not to a second scheduler.

```sh
./devtoolw check         # source + all host regressions + WebUI + deterministic packaging
./devtoolw build         # creates verified ZIPs in dist/
./devtoolw install       # explicit root-module install via ksud, preserves installer TTY
./devtoolw device-check # read-only diagnostics copied to Termux clipboard
./devtoolw doctor
./devtoolw preflight
```

**Safety:** `install` modifies a KernelSU module and requires explicit invocation. It does not reboot. The real early-boot restore gate is not qualified; leave Guardian in OBSERVE mode. CI artifacts are release candidates, not device-certified releases. Read [docs/DEVELOPMENT.md](docs/DEVELOPMENT.md) and [docs/WRAPPER.md](docs/WRAPPER.md).

### Repository qualification gate (post-bootstrap hardening)

The `./devtoolw install` workflow now runs the full test DAG and exact-evidence qualification before flashing. The public GitHub Actions jobs are a checked host-compatible mirror, not a substitute for native Devtool execution. Neither host acceptance nor isolated labs qualify early-boot restoration. See `docs/DEVTOOL_INTEGRATION_IMPROVEMENTS.md`.


## Guardian v0.10.0 personal automation consolidation (2026-10-28)
Source-bound v0.9.4 -> v0.10.0 integrates v0.9.5 staged/active KernelSU parity and crash-continuity receipts, explicit allowlist auto quarantine with reversible journal, and optional non-SQLite bootloop safe mode. Old unjournaled `offline_restore()` is permanently retired; automatic SQLite restoration is not qualified or enabled. See `docs/PERSONAL_AUTOMATION.md`. Open evidence: real Android opt-in behavior, offline undo in custom recovery, startup-race/power-loss interruption. Status: host implementation; native device acceptance pending.

### Automatic personal mode (v0.11.0)

After installing and rebooting the updated module, use **one command** to allow
unattended narrowly scoped crash quarantine and KernelSU Vector safe-mode
fallback: `sudo /system/bin/sh /data/adb/modules/lsposed_guardian/guardian.sh automatic-on --apply`.
No per-module allowlist or confirmation is required for later eligible incidents.
Stop future actions with `automatic-off`. See
[`docs/AUTOMATIC_PERSONAL_MODE.md`](docs/AUTOMATIC_PERSONAL_MODE.md).
No unattended SQLite restore. If AshReXcue is installed, it remains responsible
for platform-wide bootloop decisions; Guardian does not run a competing
KernelSU reboot or Vector disable mechanism.

## v0.12.3 packaging correction

Fixes a v0.12.2 install ZIP omission of `lib/softlock.sh`; verifies all static runtime shell imports during source validation and package verification and checks the file during runtime parity. See `docs/ROADMAP.md`.

### Audited v0.12.4 feature boundary

The optional manual backup vault provides SHA-verified, same-second-versioned
snapshots, bounded regular config files alongside Vector's consistent DB,
retention (1–20), numbered terminal menu, explicit SHA-pinned fzf/bat opt-in,
module lists, comparison and WebUI inspection. It never installs a scheduler
or restores the live database. See
`docs/ROADMAP.md` for the precise device and
recovery limitations. The post-boot observer preserves a distinct
process-stable/UI-unverified result on unsupported ROMs.


### Termux native host qualification (v0.12.4)

The source-bound required artifact validator runs every current Python test,
WebUI regression, ZIP build/verification and the early-boot laboratory. It
uses the existing `tools/run_host_tests.py --workers 2 --timeout 180` and
`tools/qualify_host.py` for the 71 original core tests, preserving source
provenance and independent test receipts. To accommodate Termux subprocess
startup latency, backup-vault and one-shot suites are split into bounded
subprocess groups using exact dynamic unittest discovery; each test is
executed exactly once. Two independent host lanes reduce wall-clock time.
Missing tests, failed/empty discovery, timeouts, code failures and incomplete
source qualification remain fatal. The policy never runs Android-device
operations and never relaxes SQLite restore safety.

### Devtool native executable overlay and validation scopes (v0.12.4)

Guardian's source-bound Devtool executable-overlay v2 `.pyz` uses Devtool's
canonical checksum-pinned bootstrap and requires native validation before an
atomic source commit. Its **Termux validation is deliberately targeted**:
selected Vector compatibility, softlock fail-closed, selective rescue, manual
vault, one-shot/boot denial, security and CI coverage contracts, plus source,
WebUI, package build, archive verification and isolated boot laboratory.
This is not the full repository regression or device qualification.

The full Python suite remains mandatory for hosted pull-request and release
candidate workflows: preexisting core, automation, one-shot, boot trial,
parity and contract jobs plus Vector compatibility, softlock, extended
softlock, backup vault and boot probe suites. Missing or failing CI is not
qualified. Real Vector/Android actions remain a separate explicitly approved
device gate; no auto-root install, restore, reboot, merge or release occurs.

## v0.12.5: AshReXcue boot-incident evidence

Minimum supported versionCodes: **Vector 3112** (2.2) and **AshReXcue 201**
(10.1). There is no upper version pin. Runtime CLI/SQLite contract checks
still apply; older or unrecognized AshReXcue installations still retain reboot
ownership. A one-shot restore records the actual staging version and refuses
if the installed version changes before execution (restage after updating);
the live and payload schemas must agree.

Guardian registers the kernel boot before the service and samples early boot
through the stability and softlock observation windows. The research signature
is a late SystemUI appearance (observed absent at >=75 s, first present at
>=90 s), at least 30 matching SystemUI error lines in one recent boot-bounded
log window, and persistent boot-completed RUNNING_LOCKED plus resolved
FallbackHome for at least 15 seconds. It is **observation only** and blocks
known-good promotion; it does not authorize automatic recovery. Missing probes
do not count as affirmative signals. Thresholds are derived from one device's
research evidence and are not device-qualified.

Commands:

* `guardian.sh incidents` — retained kernel boot IDs.
* `guardian.sh incident BOOT_ID` — per-boot evidence, early and baseline
  enabled critical scopes, explicit Vector module loading evidence where
  available, and AshReXcue watchdog reason matched by kernel boot ID.
* `guardian.sh incident-plan BOOT_ID` — verifies that the same pinned
  known-good snapshot is still available, without restoring it.
* `guardian.sh incident-restore BOOT_ID --apply` — explicitly stage the verified
  incident baseline for the next hardware boot, using the existing one-shot journal.
* `guardian.sh vector-capabilities` — compatibility floors and runtime checks.

The early inventory uses read-only SQLite with the Vector scope schema. If
SQLite or that schema is unavailable, attribution stays unknown. AshReXcue
watchdog events identify a failed boot, **not its cause**. The existing
crash-history blame finder continues to work independently; neither scope
membership nor an explicit module-load line establishes causality. If Guardian
never reached the service or AshReXcue logs have rotated, evidence may be
incomplete. No root-module list is used as an LSPosed suspect list.

Unattended incident rollback remains blocked. Manual incident restoration requires
a corroborated earlier incident, the same attested pinned baseline, a matching
schema, a stable current boot, a real copy-only rehearsal, and the separately
verified current-state rescue backup. It uses the existing one-shot journal,
retains original DB/sidecars and validates expected enabled modules afterward.
The new incident rollback path has not been device-qualified. AshReXcue remains the platform reboot
owner, and the new detector does not disable any module or restart anything.
