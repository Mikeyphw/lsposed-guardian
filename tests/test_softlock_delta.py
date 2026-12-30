"""SL01–SL05: hermetic recovery tests; fake Vector, no Android/root/reboots."""
import json
import pathlib
import subprocess
import unittest
import test_softlock_extended as ext


class DeltaTests(unittest.TestCase):
    def setUp(self):
        self.x = ext.ExtendedSoftlockTests('test_normal_home_qualified_without_restart')
        self.x.setUp()
        self.addCleanup(self.x.doCleanups)
        self.f = self.x.s.f
        f = self.f
        cfg = f.state/'config.conf'
        cfg.write_text(cfg.read_text().replace('SOFTLOCK_DELTA_AUTO=0','SOFTLOCK_DELTA_AUTO=1'))
        self.scopes = f.base/'scopes.json'
        self.scopes.write_text(json.dumps({'mod.alpha':[{'APP_PACKAGE':'com.android.systemui','USER_ID':0}]}))
        f.env['FAKE_SCOPE_FILE'] = str(self.scopes)
        self.versions = f.base/'versions'
        self.versions.write_text('mod.alpha 1\nmod.beta 1\nmod.gamma 1\n')
        f.env['FAKE_VERSIONS'] = str(self.versions)
        v=f.vector.read_text()
        v=v.replace("print(json.dumps({'success':True,'data':scope.get(args[2],[])},indent=2)); sys.exit(0)", "scope=json.load(open(os.environ['FAKE_SCOPE_FILE']))\n  print(json.dumps({'success':True,'data':scope.get(args[2],[])},indent=2)); sys.exit(0)")
        v=v.replace("if args==['status']:", """if args[:2] in (['scope','rm'],['scope','add']):
  p=os.environ['FAKE_SCOPE_FILE']; scope=json.load(open(p)); app,user=args[3].rsplit('/',1); row={'APP_PACKAGE':app,'USER_ID':int(user)}
  if os.environ.get('FAKE_SCOPE_MUTATE_FAIL')=='1': print(json.dumps({'success':True})); sys.exit(0)
  if args[1]=='rm': scope[args[2]].remove(row)
  else: scope.setdefault(args[2],[]).append(row)
  json.dump(scope,open(p,'w')); print(json.dumps({'success':True})); sys.exit(0)
if args==['status']:""")
        f.vector.write_text(v)
        d=f.fakebin/'dumpsys'; d.write_text('''#!/bin/sh
case "$1" in
 package) awk -v p="$2" '$1==p{print " versionCode=" $2}' "$FAKE_VERSIONS"; exit 0;;
 window)
 echo '  Window #0 Window{2a u0 Normal App}:'
 if [ "$FAKE_SL_ACTIVITY" = fallback ] && [ ! -s "$FAKE_SOFT_RESTART_LOG" ]; then echo '    mAttrs=WM.LayoutParams{ty=2021}'; else echo '    mAttrs=WM.LayoutParams{ty=1}'; fi
 echo '    isOnScreen=true';;
 activity) echo 'topResumedActivity=ActivityRecord{123 u0 com.android.launcher/.Launcher t1}';;
esac
''')
        (f.fakebin/'pidof').write_text('''#!/bin/sh
case "$1" in
 system_server) if [ -s "$FAKE_SOFT_RESTART_LOG" ]; then echo 555; else echo 333; fi;;
 com.android.systemui) echo 444;;
esac
''')
        self.previous = f.boot.read_text().strip()
        self.current = '11111111-2222-3333-4444-555555555555'
        self.root = f.state/'softlock-delta'
        self.incident = self.root/'incidents'/self.current

    def good(self):
        self.f.run_shell('service.sh')
        self.assertEqual((self.root/'latest-healthy').read_text().strip(),self.previous)

    def incident_boot(self):
        self.f.env['FAKE_SL_ACTIVITY']='fallback'
        self.f.next_boot(self.current)
        self.f.run_shell('service.sh')

    def result(self): return (self.incident/'result').read_text().strip()
    def restarts(self): return (self.f.base/'restarts.log').read_text()
    def mods(self): return json.loads(self.f.mods.read_text())

    def test_enabled_delta_quarantines_all_then_verifies_and_advances_checkpoint(self):
        self.good()
        self.f.mods.write_text(json.dumps({'mod.alpha':True,'mod.beta':True,'mod.gamma':True}))
        self.incident_boot()
        self.assertEqual(self.mods(),{'mod.alpha':True,'mod.beta':False,'mod.gamma':False})
        self.assertEqual(self.restarts().strip(),'ctl.restart zygote')
        self.assertEqual(self.result(),'verified_recovered')
        self.assertEqual((self.root/'latest-healthy').read_text().strip(),self.current)
        self.assertTrue((self.f.state/'quarantine/active/mod.beta.record').exists())
        self.assertTrue((self.f.state/'quarantine/active/mod.gamma.record').exists())
        self.assertEqual((self.f.state/'snapshots/last-good.boot-id').read_text().strip(),self.previous)

    def test_scope_delta_removes_only_added_scope_and_can_be_reversed(self):
        self.good()
        self.scopes.write_text(json.dumps({'mod.alpha':[{'APP_PACKAGE':'com.android.systemui','USER_ID':0},{'APP_PACKAGE':'system','USER_ID':0}]}))
        self.incident_boot()
        self.assertTrue(self.mods()['mod.alpha'])
        self.assertEqual(json.loads(self.scopes.read_text())['mod.alpha'],[{'APP_PACKAGE':'com.android.systemui','USER_ID':0}])
        self.assertEqual(self.result(),'verified_recovered')
        self.f.run_shell('guardian.sh','softlock-delta-undo-scope',self.current,'mod.alpha','system','0','--apply')
        self.assertEqual(len(json.loads(self.scopes.read_text())['mod.alpha']),2)
        self.f.run_shell('guardian.sh','softlock-delta-undo-scope',self.current,'mod.alpha','system','0','--apply',expect=1)

    def test_version_change_quarantines_same_package(self):
        self.good(); self.versions.write_text('mod.alpha 2\nmod.beta 1\n')
        self.incident_boot()
        self.assertFalse(self.mods()['mod.alpha']); self.assertEqual(self.result(),'verified_recovered')

    def test_no_delta_no_blind_restart(self):
        self.good(); self.incident_boot()
        self.assertEqual(self.result(),'no_actionable_delta'); self.assertEqual(self.restarts(),'')
        self.assertTrue(self.mods()['mod.alpha'])

    def test_no_healthy_reference_does_not_mutate(self):
        self.incident_boot()
        self.assertEqual(self.result(),'no_verified_healthy_reference'); self.assertEqual(self.restarts(),'')

    def test_corrupt_checkpoint_fails_closed(self):
        self.good(); (self.root/'healthy'/self.previous/'config.tsv').write_text('invalid\n')
        self.f.mods.write_text(json.dumps({'mod.alpha':True,'mod.beta':True})); self.incident_boot()
        self.assertEqual(self.result(),'no_verified_healthy_reference'); self.assertTrue(self.mods()['mod.beta']); self.assertEqual(self.restarts(),'')

    def test_failed_scope_mutation_no_restart(self):
        self.good(); self.scopes.write_text(json.dumps({'mod.alpha':[{'APP_PACKAGE':'com.android.systemui','USER_ID':0},{'APP_PACKAGE':'system','USER_ID':0}]}))
        self.f.env['FAKE_SCOPE_MUTATE_FAIL']='1'; self.incident_boot()
        self.assertEqual(self.result(),'partial_or_unverified_no_restart'); self.assertEqual(self.restarts(),''); self.assertTrue((self.incident/'pending').exists())

    def test_failed_restart_no_retry_or_baseline_promotion(self):
        self.good(); self.f.mods.write_text(json.dumps({'mod.alpha':True,'mod.beta':True})); self.f.env['FAKE_RESTART_FAILED']='1'
        self.incident_boot(); self.assertEqual(self.result(),'restart_unverified_no_retry'); self.assertFalse(self.mods()['mod.beta'])
        self.assertEqual((self.root/'latest-healthy').read_text().strip(),self.previous)
        self.f.run_shell('service.sh'); self.assertEqual(self.restarts(),''); self.assertEqual(self.result(),'restart_unverified_no_retry')

    def test_disarm_prevents_repair(self):
        self.good(); self.f.run_shell('guardian.sh','softlock-off'); self.f.mods.write_text(json.dumps({'mod.alpha':True,'mod.beta':True})); self.incident_boot()
        self.assertFalse(self.incident.exists()); self.assertTrue(self.mods()['mod.beta']); self.assertEqual(self.restarts(),'')

    def test_protected_delta_blocks_entire_batch(self):
        self.good(); self.f.mods.write_text(json.dumps({'mod.alpha':True,'mod.beta':True,'com.android.protected':True})); self.incident_boot()
        self.assertEqual(self.result(),'protected_or_pending_module'); self.assertTrue(self.mods()['mod.beta']); self.assertEqual(self.restarts(),'')

    def test_unrelated_mutation_stops_repair(self):
        self.good(); self.f.mods.write_text(json.dumps({'mod.alpha':True,'mod.beta':True,'mod.gamma':True})); self.f.env['FAKE_TOGGLE_MODE']='mutate-other'
        self.incident_boot(); self.assertEqual(self.result(),'partial_or_unverified_no_restart'); self.assertEqual(self.restarts(),'')

    def test_restart_receipt_resumes_without_second_restart(self):
        self.good(); self.f.mods.write_text(json.dumps({'mod.alpha':True,'mod.beta':True})); self.incident_boot()
        self.assertEqual(self.result(),'verified_recovered')
        # Model interruption after request but before final service completion.
        (self.incident/'result').write_text('restart_requested\n')
        (self.f.state/'boot/pending-id').write_text(self.current+'\n')
        (self.f.state/'boot/last-success-id').unlink()
        (self.f.state/'softlock/restart-verification').write_text('pending_framework_restart\n')
        self.f.run_shell('service.sh')
        self.assertEqual(self.result(),'verified_recovered'); self.assertEqual(self.restarts().count('ctl.restart'),1)

    def ash(self, state='stable', boot=None, lock=False):
        root=self.f.base/'ash-modules'
        mod=root/'AshLooper'; mod.mkdir(parents=True,exist_ok=True)
        (mod/'module.prop').write_text('id=AshLooper\nversionCode=260\n')
        ash=self.f.base/'ash-state'; (ash/'locks').mkdir(parents=True,exist_ok=True)
        self.f.env.update(GUARDIAN_ASH_MODULE_ROOT=str(root),GUARDIAN_ASH_STATE_DIR=str(ash))
        (ash/'boot_state.prop').write_text(f'boot_id={boot or self.current}\nstate={state}\nloops=0\ndisable=none\n')
        if lock: (ash/'locks/service.lock').mkdir()
        return ash

    def test_ash_stable_released_allows_delta(self):
        self.good(); self.ash()
        self.f.mods.write_text(json.dumps({'mod.alpha':True,'mod.beta':True}))
        self.incident_boot()
        self.assertEqual(self.result(),'verified_recovered')
        self.assertEqual((self.incident/'coordination').read_text().strip(),'ash_stable')
        self.assertEqual(self.restarts().count('ctl.restart'),1)

    def test_ash_stable_but_locked_defers_without_mutation(self):
        self.good(); self.ash(lock=True)
        self.f.mods.write_text(json.dumps({'mod.alpha':True,'mod.beta':True}))
        self.incident_boot()
        self.assertEqual(self.result(),'ash_deferred')
        self.assertTrue(self.mods()['mod.beta']); self.assertEqual(self.restarts(),'')
        self.assertEqual((self.incident/'coordination').read_text().strip(),'ash_watchdog_active')

    def test_ash_reclaims_ownership_after_first_action(self):
        self.good(); self.ash()
        v=self.f.vector.read_text().replace("with open(modules_path,'w') as fp: json.dump(mods,fp)", """with open(modules_path,'w') as fp: json.dump(mods,fp)
  if args[1]=='disable':
    os.mkdir(os.path.join(os.environ['GUARDIAN_ASH_STATE_DIR'],'locks','service.lock'))""")
        self.f.vector.write_text(v)
        self.f.mods.write_text(json.dumps({'mod.alpha':True,'mod.beta':True,'mod.gamma':True}))
        self.incident_boot()
        self.assertEqual(self.result(),'partial_or_unverified_no_restart')
        self.assertFalse(self.mods()['mod.beta']); self.assertTrue(self.mods()['mod.gamma'])
        self.assertEqual(self.restarts(),'')

    def test_ash_stale_receipt_defers(self):
        self.good(); self.ash(boot=self.previous)
        self.f.mods.write_text(json.dumps({'mod.alpha':True,'mod.beta':True}))
        self.incident_boot()
        self.assertEqual(self.result(),'ash_deferred')
        self.assertEqual(self.restarts(),''); self.assertTrue(self.mods()['mod.beta'])

    def test_ash_failed_receipt_defers(self):
        self.good(); self.ash(state='failed')
        self.f.mods.write_text(json.dumps({'mod.alpha':True,'mod.beta':True}))
        self.incident_boot()
        self.assertEqual(self.result(),'ash_deferred'); self.assertEqual(self.restarts(),'')

    def test_ash_duplicate_receipt_defers(self):
        self.good(); ash=self.ash()
        with (ash/'boot_state.prop').open('a') as f: f.write('state=stable\n')
        self.f.mods.write_text(json.dumps({'mod.alpha':True,'mod.beta':True}))
        self.incident_boot()
        self.assertEqual(self.result(),'ash_deferred'); self.assertEqual(self.restarts(),'')

    def test_journal_inspect_qualification_and_module_undo(self):
        self.good(); self.f.mods.write_text(json.dumps({'mod.alpha':True,'mod.beta':True})); self.incident_boot()
        self.assertIn(self.current,self.f.run_shell('guardian.sh','softlock-delta-list'))
        raw=self.f.run_shell('guardian.sh','softlock-delta-inspect','current')
        self.assertIn('journal=verified_applied_prefix',raw)
        self.assertIn('action\t1\tD\tmod.beta',raw)
        self.assertIn('repair_evidence=verified_config_and_changed_pid',self.f.run_shell('guardian.sh','softlock-delta-qualification','current'))
        self.f.run_shell('guardian.sh','softlock-delta-undo',self.current,'1','--apply')
        self.assertTrue(self.mods()['mod.beta'])
        self.assertEqual((self.incident/'undo-1').read_text().strip(),'verified')
        self.f.run_shell('guardian.sh','softlock-delta-undo',self.current,'1','--apply',expect=1)
        self.assertEqual(self.restarts().count('ctl.restart'),1)

    def test_journal_tamper_refuses_undo(self):
        self.good(); self.f.mods.write_text(json.dumps({'mod.alpha':True,'mod.beta':True})); self.incident_boot()
        (self.incident/'applied').write_text('1\tD\tmod.gamma\tnew_module\t\n')
        self.assertIn('journal=no_verified_applied_prefix',self.f.run_shell('guardian.sh','softlock-delta-inspect','current'))
        self.f.run_shell('guardian.sh','softlock-delta-undo',self.current,'1','--apply',expect=1)
        self.assertFalse(self.mods()['mod.beta'])

    def test_reconcile_unverified_restart_never_restarts(self):
        self.good(); self.f.mods.write_text(json.dumps({'mod.alpha':True,'mod.beta':True})); self.incident_boot()
        (self.incident/'result').write_text('restart_unverified_no_retry\n')
        self.f.run_shell('guardian.sh','softlock-delta-verify','--apply')
        self.assertEqual(self.result(),'verified_recovered')
        self.assertEqual(self.restarts().count('ctl.restart'),1)

    def test_loaded_unique_critical_delta_prioritizes_candidate(self):
        a=self.f.base/'plan'; b=self.f.base/'config'; a.write_text('D\tmod.beta\tnew_module\nD\tmod.gamma\tnew_module\n'); b.write_text('M\tmod.beta\t1\nM\tmod.gamma\t1\nS\tmod.beta\tsystem\t0\n')
        inc=self.f.state/'incidents'/self.previous;inc.mkdir(parents=True,exist_ok=True);(inc/'loaded').write_text('mod.beta\n')
        cmd='. lib/common.sh; . lib/incident.sh; . lib/softlock-delta.sh; sd_loaded_candidate "$1" "$2"'
        p=subprocess.run(['sh','-c',cmd,'sh',str(a),str(b)],cwd=pathlib.Path(__file__).resolve().parents[1],env=self.f.env,capture_output=True,text=True,check=True)
        self.assertEqual(p.stdout.strip(),'mod.beta')

    def test_scope_plan_empty_reference_and_removed_scope_no_enable(self):
        a=self.f.base/'a'; b=self.f.base/'b'; a.write_text('M\tmod.alpha\t1\nS\tmod.alpha\tsystem\t0\n');b.write_text('M\tmod.alpha\t1\n')
        cmd=' . lib/softlock-delta.sh; sd_plan_delta "$1" "$2"'
        p=subprocess.run(['sh','-c',cmd,'sh',str(a),str(b)],cwd=pathlib.Path(__file__).resolve().parents[1],capture_output=True,text=True,check=True)
        self.assertEqual(p.stdout,'')

if __name__=='__main__': unittest.main()
