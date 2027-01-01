"""MR01–MR06: wire-format and isolated manual recovery integration fixtures."""
import json
import pathlib
import subprocess
import unittest
import test_softlock_delta as delta

ROOT = pathlib.Path(__file__).resolve().parents[1]
CONFIG = 1280526157

def vi(n):
    out=bytearray()
    while n>=128:
        out.append((n&127)|128); n>>=7
    out.append(n)
    return bytes(out)

def integer(f,v): return vi(f*8)+vi(v)
def nested(f,v): return vi(f*8+2)+vi(len(v))+v

def report(ts=100, event=354, config=CONFIG, uid=0, metric=2, aggregate=False):
    atom=nested(90,integer(1,event))
    stamp=ts*10**9
    record=(nested(4,nested(1,atom)+integer(2,stamp)) if aggregate else
            integer(1,stamp)+nested(2,atom))
    return nested(1,integer(1,uid)+integer(2,config))+nested(2,nested(1,
        integer(1,metric)+nested(4,nested(1,record))))

class WireTests(unittest.TestCase):
    def decode(self, raw, start=80, now=110):
        return subprocess.run(['awk','-v',f'config={CONFIG}','-v',f'start={start}',
            '-v',f'now={now}','-f',str(ROOT/'lib/manual-recovery-report.awk')],
            input=' '.join(map(str,raw))+'\n',text=True,capture_output=True)
    def test_valid_exact_press_plain_and_aggregated(self):
        for a in (True,False):
            self.assertEqual(self.decode(report(aggregate=a)).stdout.strip(),'press')
    def test_wrong_event_metric_stale_and_future_never_authorize(self):
        for fixture in (report(event=349),report(metric=9),report(ts=79),report(ts=112)):
            self.assertEqual(self.decode(fixture).stdout.strip(),'idle')
    def test_wrong_config_or_uid_missing_key_and_truncated_refused(self):
        for fixture in (report(config=99),report(uid=2000),b'',report()[:-1],b'\x00'):
            p=self.decode(fixture); self.assertEqual(p.returncode,2); self.assertNotIn('press',p.stdout)
    def test_matching_byte_sequence_in_unknown_proto_field_ignored(self):
        self.assertEqual(self.decode(report(event=349)+nested(99,report())).stdout.strip(),'idle')
    def test_exact_config_wire_bytes(self):
        p=subprocess.run(['sh','-c','. ./lib/manual-recovery.sh; mr_stats_config'],cwd=ROOT,capture_output=True,check=True)
        want=integer(1,CONFIG)+nested(2,integer(1,2)+integer(2,1))+nested(7,
            integer(1,1)+nested(2,integer(1,90)+nested(2,integer(1,1)+integer(5,354))))+nested(12,b'com.android.systemui')
        self.assertEqual(p.stdout,want)

class ManualTests(unittest.TestCase):
    def setUp(self):
        self.d=delta.DeltaTests('test_enabled_delta_quarantines_all_then_verifies_and_advances_checkpoint')
        self.d.setUp(); self.addCleanup(self.d.doCleanups)
        self.f=self.d.f
        self.f.run_shell('guardian.sh','manual-recovery-status')
        self.d.good()
        self.f.next_boot(self.d.current)
        self.mr=self.f.state/'manual-recovery'/self.d.current
        # Model the real listener after the auto detector missed the loading UI:
        # no confirmed receipt, even automatic delta repair and monitor disabled.
        cfg=self.f.state/'config.conf'
        cfg.write_text(cfg.read_text().replace('SOFTLOCK_DELTA_AUTO=1','SOFTLOCK_DELTA_AUTO=0').replace('SOFTLOCK_MONITOR=1','SOFTLOCK_MONITOR=0'))
        self.f.env['FAKE_SL_ACTIVITY']='fallback'
        self.f.mods.write_text(json.dumps({'mod.alpha':True,'mod.beta':True}))
        self.cmdlog=self.f.base/'stats-calls'
        self.f.env['FAKE_STATS_CALLS']=str(self.cmdlog)

    def fake_stats(self):
        cmd=self.f.fakebin/'cmd'
        # Produce a fresh report from the same boot clock used by the listener.
        cmd.write_text('''#!/usr/bin/env python3
import os,sys
a=sys.argv[1:]
with open(os.environ['FAKE_STATS_CALLS'],'a') as f: f.write(' '.join(a)+'\\n')
if a[:2]==['stats','config']:
    if a[2]=='update': sys.stdin.buffer.read()
    sys.exit(0)
if a[:2]==['stats','dump-report']:
    sys.path.insert(0,'''+repr(str(ROOT/'tests'))+''')
    from test_manual_recovery import report
    t=int(float(open('/proc/uptime').read().split()[0]))
    sys.stdout.buffer.write(report(ts=t))
    sys.exit(0)
sys.exit(1)
'''); cmd.chmod(0o755)

    def test_default_on_and_existing_config_without_key(self):
        cfg=self.f.state/'config.conf'
        cfg.write_text('\n'.join(x for x in cfg.read_text().splitlines() if not x.startswith('MANUAL_RECOVERY_ENABLED='))+'\n')
        self.assertIn('manual_recovery_enabled=1',self.f.run_shell('guardian.sh','manual-recovery-status'))
    def test_exact_event_recovers_after_pending_marker_was_cleared(self):
        self.fake_stats()
        (self.f.state/'boot/pending-id').unlink()
        (self.f.state/'boot/last-process-stable-id').write_text(self.d.current+'\n')
        self.f.run_shell('manual-recovery-monitor.sh')
        self.assertEqual(self.d.result(),'verified_recovered')
        self.assertEqual((self.d.incident/'trigger').read_text().strip(),'manual')
        self.assertFalse(self.d.mods()['mod.beta'])
        self.assertEqual(self.d.restarts().strip(),'ctl.restart zygote')
        self.assertEqual((self.d.root/'latest-healthy').read_text().strip(),self.d.current)
        self.assertEqual((self.mr/'result').read_text().strip(),'verified_recovered')
        self.assertEqual(self.cmdlog.read_text().count('config remove'),2)
        self.f.run_shell('manual-recovery-monitor.sh')
        self.assertEqual(self.d.restarts().count('ctl.restart'),1)
    def test_no_delta_does_not_restart_or_retry(self):
        self.fake_stats()
        self.f.mods.write_text(json.dumps({'mod.alpha':True,'mod.beta':False}))
        self.f.run_shell('manual-recovery-monitor.sh',expect=1)
        self.assertEqual(self.d.result(),'no_actionable_delta')
        self.assertEqual(self.d.restarts(),'')
        self.f.run_shell('manual-recovery-monitor.sh')
        self.assertEqual(self.d.restarts(),'')
    def test_healthy_boot_never_installs_listener_or_recovers(self):
        self.fake_stats()
        (self.f.state/'boot/last-success-id').write_text(self.d.current+'\n')
        self.f.run_shell('manual-recovery-monitor.sh')
        self.assertFalse(self.cmdlog.exists()); self.assertTrue(self.d.mods()['mod.beta'])
    def test_disarm_and_emergency_off(self):
        self.fake_stats()
        self.f.run_shell('guardian.sh','manual-recovery-off')
        self.f.run_shell('manual-recovery-monitor.sh')
        self.assertFalse(self.cmdlog.exists())
        self.f.run_shell('guardian.sh','manual-recovery-on','--apply')
        self.f.run_shell('guardian.sh','automatic-off')
        self.assertIn('manual_recovery_enabled=0',self.f.run_shell('guardian.sh','manual-recovery-status'))
    def test_prior_incident_cannot_be_repeated(self):
        self.fake_stats()
        self.d.incident.mkdir(parents=True)
        (self.d.incident/'result').write_text('partial_or_unverified_no_restart\n')
        self.f.run_shell('manual-recovery-monitor.sh')
        self.assertFalse(self.cmdlog.exists())
        self.assertEqual(self.d.restarts(),'')
    def test_precompletion_exact_event_and_recovery(self):
        self.fake_stats()
        p=self.f.fakebin/'getprop'
        p.write_text('''#!/bin/sh
case "$1" in
 sys.boot_completed) if [ -s "$FAKE_SOFT_RESTART_LOG" ]; then echo 1; else echo 0; fi;;
 init.svc.zygote) echo running;;
esac
''')
        self.f.run_shell('manual-recovery-monitor.sh')
        self.assertEqual(self.d.result(),'verified_recovered')
        self.assertEqual(self.d.restarts().strip(),'ctl.restart zygote')
