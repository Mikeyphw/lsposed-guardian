"""MR07: one-shot forced next-kernel-boot recovery, isolated fake Android."""
import json
import unittest
import test_softlock_delta as delta


class ForcedTests(unittest.TestCase):
    def setUp(self):
        self.d = delta.DeltaTests('test_no_delta_no_blind_restart')
        self.d.setUp()
        self.addCleanup(self.d.doCleanups)
        self.f = self.d.f
        self.root = self.f.state/'forced-recovery'
        self.claim = self.root/'claims'/self.d.current
        self.later = '22222222-3333-4444-5555-666666666666'

    def cli(self, *args, **kw):
        return self.f.run_shell('guardian.sh', *args, **kw)

    def arm(self):
        return self.cli('recovery-next-boot', '--apply')

    def disarm_flags(self):
        p = self.f.state/'config.conf'
        p.write_text(p.read_text().replace('SOFTLOCK_DELTA_AUTO=1','SOFTLOCK_DELTA_AUTO=0').replace('SOFTLOCK_MONITOR=1','SOFTLOCK_MONITOR=0')+'\nMANUAL_RECOVERY_ENABLED=0\n')

    def result(self):
        return (self.claim/'attempt/result').read_text().strip()

    def test_arm_without_health_vector_or_flags_and_same_boot_is_not_consumed(self):
        self.disarm_flags()
        self.f.vector.rename(self.f.vector.with_suffix('.unavailable'))
        (self.f.fakebin/'getprop').write_text('#!/bin/sh\nexit 1\n')
        self.assertIn('recovery_next_boot=armed',self.arm())
        self.arm()
        self.f.run_shell('post-fs-data.sh')
        self.assertEqual((self.root/'queued').read_text().strip(),self.d.previous)
        self.assertFalse(self.claim.exists())
        self.assertEqual(self.d.restarts(),'')

    def test_forced_repair_before_completion_with_all_flags_off_and_no_signal(self):
        self.d.good()
        self.disarm_flags()
        self.arm()
        self.f.mods.write_text(json.dumps({'mod.alpha':True,'mod.beta':True}))
        (self.f.fakebin/'getprop').write_text('''#!/bin/sh
case "$1" in
 sys.boot_completed) if [ -s "$FAKE_SOFT_RESTART_LOG" ]; then echo 1; else echo 0; fi;;
 init.svc.zygote) echo running;;
esac
''')
        self.f.next_boot(self.d.current)
        self.assertFalse((self.root/'queued').exists())
        # Explicit forced lane is independent of stale health certification.
        (self.f.state/'boot/last-success-id').write_text(self.d.current+'\n')
        self.f.run_shell('service.sh')
        self.assertEqual(self.result(),'verified_recovered')
        self.assertFalse(self.d.mods()['mod.beta'])
        self.assertEqual(self.d.restarts().strip(),'ctl.restart zygote')
        self.assertEqual((self.d.incident/'trigger').read_text().strip(),'forced')
        self.f.run_shell('service.sh')
        self.assertEqual(self.d.restarts().strip(),'ctl.restart zygote')
        self.assertIn('recovery_next_boot_result=verified_recovered',self.cli('recovery-next-boot-status'))

    def test_no_delta_no_restart_or_second_attempt(self):
        self.d.good(); self.arm(); self.f.next_boot(self.d.current)
        self.f.run_shell('service.sh')
        self.assertEqual(self.result(),'no_actionable_delta')
        self.f.mods.write_text(json.dumps({'mod.alpha':True,'mod.beta':True}))
        self.f.run_shell('service.sh')
        self.assertTrue(self.d.mods()['mod.beta'])
        self.assertEqual(self.d.restarts(),'')

    def test_consumed_even_when_service_never_starts(self):
        self.arm(); self.f.next_boot(self.d.current)
        self.assertTrue((self.claim/'origin').exists())
        self.f.next_boot(self.later)
        self.assertFalse((self.root/'queued').exists())
        self.assertFalse((self.root/'claims'/self.later).exists())

    def test_cancel_queued_and_emergency_disarm(self):
        self.arm()
        self.cli('automatic-off')
        self.assertFalse((self.root/'queued').exists())
        self.arm()
        self.cli('recovery-next-boot-cancel')
        self.f.next_boot(self.d.current)
        self.assertFalse(self.claim.exists())

    def test_cancel_claim(self):
        self.arm(); self.f.next_boot(self.d.current)
        self.cli('recovery-next-boot-cancel')
        self.assertTrue((self.claim/'cancelled').exists())
        self.assertFalse((self.root/'queued').exists())

    def test_missing_reference_is_not_permission_for_blind_reboot(self):
        self.arm()
        self.f.next_boot(self.d.current)
        self.f.run_shell('service.sh')
        self.assertEqual(self.result(),'no_verified_healthy_reference')
        self.assertEqual(self.d.restarts(),'')

    def test_offline_restore_conflict_is_not_bypassed(self):
        self.arm()
        (self.f.state/'boot/manual-restore').write_text('legacy\n')
        self.f.next_boot(self.d.current)
        self.f.run_shell('service.sh')
        self.assertEqual(self.result(),'cancelled_or_conflict')
        self.assertEqual(self.d.restarts(),'')

    def test_vector_unavailable_never_mutates_and_does_not_retry(self):
        self.d.good(); self.arm()
        self.f.mods.write_text(json.dumps({'mod.alpha':True,'mod.beta':True}))
        self.f.vector.rename(self.f.vector.with_suffix('.unavailable'))
        self.f.next_boot(self.d.current)
        self.f.run_shell('service.sh')
        self.assertEqual(self.result(),'framework_unavailable')
        self.assertTrue(self.d.mods()['mod.beta'])
        self.assertEqual(self.d.restarts(),'')
        self.f.vector.with_suffix('.unavailable').rename(self.f.vector)
        self.f.run_shell('service.sh')
        self.assertTrue(self.d.mods()['mod.beta'])
        self.assertEqual(self.d.restarts(),'')

    def test_ash_ownership_is_never_bypassed(self):
        self.d.good(); self.arm(); self.d.ash(lock=True)
        self.f.mods.write_text(json.dumps({'mod.alpha':True,'mod.beta':True}))
        self.f.next_boot(self.d.current)
        self.f.run_shell('service.sh')
        self.assertEqual(self.result(),'ash_deferred')
        self.assertTrue(self.d.mods()['mod.beta'])
        self.assertEqual(self.d.restarts(),'')

    def test_completed_historical_restore_does_not_block(self):
        self.d.good(); self.arm()
        tx=self.f.state/'one-shot/transaction'
        tx.mkdir(parents=True,exist_ok=True)
        (tx/'phase').write_text('HEALTH_CONFIRMED\n')
        self.f.next_boot(self.d.current)
        self.f.run_shell('service.sh')
        self.assertEqual(self.result(),'no_actionable_delta')
