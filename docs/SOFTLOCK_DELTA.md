# SL01–SL05 + SL07: automatic repair before soft reboot

Status: host implementation; real Android/Vector/AshReXcue qualification pending. Automatic delta repair is ON by default by explicit project-owner request. Existing configs without `SOFTLOCK_DELTA_AUTO` inherit ON; `softlock-off` and `automatic-off` persist OFF. This is independent of legacy `AUTO_SOFTLOCK`, which still controls the older hardware fallback and is OFF by default.

- SL01: independent root-private rolling reference, one immutable checksummed enabled-module/scope/version checkpoint per verified healthy hardware boot; versionCode is read from bounded package dumps and marked unknown when unavailable. It never promotes the pinned SQLite recovery baseline. A periodic historical observation is NOT proof the newly configured hooks were ever loaded. Healthy checkpoints advance after a clear boot or independently verified repair, not ordinary history polls. Sixteen recent checkpoint directories retained; current reference preserved. Vector version change invalidates comparison until a newly verified healthy boot.
- SL02: collect recent crash evidence and consult same-boot historical unique-scope decisions; an explicit Vector load line combined with a uniquely changed critical-scope module is corroboration (not causality). Otherwise select the whole actionable delta relative to the latest verified healthy reference. A unique crash suspect may be used when no reference exists, but arbitrary modules never are. Version unknown is not a version change. No automatic re-enable of removed modules or restored removed scopes.
- SL03: disable newly enabled/updated modules through the existing quarantine journal; remove only newly added scope rows on already-enabled modules. Seal before/plan hashes, persist a pending record before each change, read back the complete enabled configuration, stop on drift, retain applied/uncertain records. 128 enabled-module inventory cap, 90-second capture budget (plus one bounded command), 32-action limit. Scope mutations use Vector's `scope rm` and existing quarantine lock. Use `guardian.sh rollback PACKAGE --apply` for disabled module reversal, and `guardian.sh softlock-delta-undo-scope BOOT_ID MODULE TARGET USER --apply` for one verified scope addition. Undo is explicit and may reintroduce the problem; no automatic undo.
- SL04: after complete, verified nonempty repair, same kernel boot and same old system_server PID, request exactly one primary Zygote restart via existing `sl_soft_restart`. No RescueParty counter changes, no direct live DB edits. If no actionable delta, no restart. If AshReXcue is present, SL07 requires its same-boot stable receipt and released watchdog locks before any automatic repair or framework restart. Guardian never requests a hardware reboot in that case.
- SL05: require a changed system_server PID, healthy Vector and two clear UI probes, then verify configuration still equals the repaired postimage. Only then clear the incident and advance the healthy checkpoint. Partial/uncertain operations or failed restart do not retry or auto-escalate. If no actionable delta/reference, the independently armed legacy hardware fallback can run only without AshReXcue, otherwise leave ownership to AshReXcue. No full reboot by default. Persistent journals survive interruption; if the service runs again in the same boot it resumes verification of a durable restart request without repeating it. An interrupted scope write is not automatically retried or undone.

## Operator checks

```
guardian.sh softlock-status
guardian.sh softlock-delta-off
guardian.sh softlock-delta-on --apply
guardian.sh softlock-off
```

Inspect `$STATE_DIR/softlock-delta/incidents/<kernel-boot-id>/` for root-private before/reference/delta/plan/expected/applied/pending/after and result receipts. No user unlock alone triggers repair. A fully frozen Binder/Vector interface is unverified rather than authority to mutate. Continuous runtime soft-lock detection (SL06) is not included; no physical device is touched by host tests. On first upgrade with no healthy delta checkpoint, attribution must independently yield a unique suspect or the system makes no blind change. The boot service captures the first rolling checkpoint after a clean boot.


## SL07 — ownership, incident review and physical qualification

SL06 is intentionally omitted: detection stays boot-only. When AshReXcue is
installed, Guardian queries its existing root-private boot receipt
(boot_id, state, loops and disable) and checks service/state locks. It waits
up to 60 seconds for an active/missing/stale receipt to settle, otherwise
defers without changing modules. Every automatic mutation and the final
restart are guarded again. An ownership change after a partial repair blocks
restart and preserves the journal. AshReXcue remains hardware reboot owner.
This is conservative observational coordination, not a shared atomic lease:
manual watchdog relaunches or other external restart commands can still race.
Unknown contracts fail closed. No AshReXcue files or locks are modified.

```sh
guardian.sh softlock-delta-list
guardian.sh softlock-delta-inspect current
guardian.sh softlock-delta-qualification current
guardian.sh softlock-delta-verify --apply
guardian.sh softlock-delta-undo BOOT_ID ACTION_INDEX --apply
```

The WebUI recovery journal lists incident IDs, action and undo status.
Undo requires a healthy boot, a verified applied prefix and explicit
confirmation. Module undo additionally binds the original quarantine
record; pre-SL07 module actions without that binding must use the existing
manual rollback workflow. Scope undo uses exact target/user identity.
A pending undo or mutation is not retried automatically. Verification can
resume a same-boot restart receipt with a changed PID, clear UI and exact
configuration even after an unverified outcome. It never issues a restart
or certifies that Guardian caused a separately observed PID change.

Physical acceptance (Android 16, actual Vector and AshReXcue):
1. Install candidate ZIP on a recoverable test device; run runtime parity
   and boot cleanly. Check a healthy checkpoint and AshReXcue stable receipt.
2. On a naturally occurring or independently controlled test incident,
   observe whether AshReXcue is still active. Guardian must defer if the
   watchdog does not release; it must not mutate or request a competing restart.
3. With AshReXcue stable, capture before/after config, plan and applied
   actions, then verify exactly one framework request, changed system_server
   PID, clear UI, unchanged kernel boot ID and repaired configuration.
4. Run the read-only qualification command and archive output alongside
   actual device logs and evidence. An operator must independently verify
   usability and timing; the command never claims physical certification.
5. Verify explicit undo on a disposable configuration only. Undo may
   reintroduce the faulty hooks; it never restarts by itself.

No real device is attached to host regression tests. The evidence command
does not automatically arm recovery or trigger a test soft-lock.
