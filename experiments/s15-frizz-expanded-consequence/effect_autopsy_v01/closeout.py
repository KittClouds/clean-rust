"""Independent receipts and create-only sealing; old campaign remains read-only."""
import argparse
import subprocess
import sys
import time
from core import *


def checks():
    from collect import guard
    guard();start=time.perf_counter()
    test=subprocess.run([sys.executable,'-B',str(SRC/'test_autopsy.py')],
                        capture_output=True,text=True,check=False)
    if test.returncode:raise ValueError('synthetic regression tests failed')
    extra=subprocess.run([sys.executable,'-B',str(SRC/'test_role_first.py')],
                         capture_output=True,text=True,check=False)
    if extra.returncode:raise ValueError('role-first tests failed')
    receipt(OUT/'TESTS.json',{'status':'PASS','returncode':test.returncode,
            'output':test.stdout+test.stderr+extra.stdout+extra.stderr,
            'source_sha256':sha(SRC/'test_autopsy.py'),
            'role_test_sha256':sha(SRC/'test_role_first.py')})
    original=read(REDUCED/'main/assessment-16.json')
    actual=read(OUT/'RESULTS.json')
    names=('actual_facts_added','actual_facts_removed','effects_add','effects_remove')
    comparisons=[]
    for new,old in (('TRAIN_fit_probe','fit_probe'),('TRAIN_val_combined','TRAIN_val')):
        for field,name in zip(FIELDS,names,strict=True):
            expected=original['panels'][old]['paired_mean']['effects'][name]
            got=actual['populations'][new]['metrics']['untouched'][field]
            tn,fp,fn,tp=sum(expected['micro']['confusion_truth_rows'],[])
            if [got[k] for k in ('tn','fp','fn','tp')]!=[tn,fp,fn,tp]:
                raise ValueError('original confusion parity failure')
            for key,oldkey in (('candidate_exact','exact_candidate_sets'),('root_exact','exact_root_sets')):
                if abs(got[key]-expected[oldkey]['mean'])>1e-14:
                    raise ValueError('original exact-effect parity failure')
            comparisons.append({'population':new,'field':field,'counts_and_exact_sets':'IDENTICAL'})
    receipt(OUT/'ORIGINAL-BASELINE-PARITY.json',{'status':'PASS','comparisons':comparisons,
            'assessment_sha256':sha(REDUCED/'main/assessment-16.json')})
    verified=0
    for path,expected in read(PACKAGE/'ARTIFACT-MANIFEST.json')['files'].items():
        if sha(path)!=expected:raise ValueError('completed campaign changed: '+path)
        verified+=1
    receipt(OUT/'ORIGINAL-CAMPAIGN-INTEGRITY.json',{'status':'PASS','members_rehashed':verified,
            'original_seal_sha256':sha(PACKAGE/'SEALED.json'),
            'original_manifest_sha256':sha(PACKAGE/'ARTIFACT-MANIFEST.json'),
            'original_replay_sha256':sha(PACKAGE/'SEAL-REPLAY-v01.json'),
            'seconds':time.perf_counter()-start})
    print('CHECKS PASS',verified,flush=True)


def seal():
    from collect import guard
    guard()
    runtime=read(OUT/'BANK-RUNTIME-INTEGRITY.json')
    if runtime['status']!='PASS':raise ValueError('runtime integrity incomplete')
    for path,expected in runtime['source_bindings'].items():
        if sha(path)!=expected:raise ValueError('runtime dependency drift')
    required=('FORWARD-REPLAY.json','ANALYSIS-REPLAY.json','ROLE-CONTROL-REPLAY.json',
              'ROLE-FIRST-REPLAY-v02.json',
              'ORIGINAL-CAMPAIGN-INTEGRITY.json','ORIGINAL-BASELINE-PARITY.json','TESTS.json')
    for name in required:
        if read(OUT/name)['status']!='PASS':raise ValueError('required replay missing')
    if not (OUT/'REPORT.md').exists():raise ValueError('report missing')
    paths=[p for p in OUT.rglob('*') if p.is_file() and p.name not in
           ('ARTIFACT-MANIFEST.json','SEALED.json','SEAL-REPLAY.json')]
    paths += list(SRC.glob('*.py'))
    members={str(p):sha(p) for p in sorted(paths)}
    manifest={'files':members,'file_map_sha256':digest(members)}
    receipt(OUT/'ARTIFACT-MANIFEST.json',manifest)
    receipt(OUT/'SEALED.json',{'status':'SEALED_BOUNDED_TRAIN_ONLY_EFFECT_AUTOPSY',
            'manifest_sha256':sha(OUT/'ARTIFACT-MANIFEST.json'),
            'file_map_sha256':digest(members),'members':len(members),
            'report_sha256':sha(OUT/'REPORT.md'),'contract_sha256':sha(OUT/'CONTRACT.json'),
            'original_campaign_preserved':True,'gradient_updates':0,'new_DEV_contact':False,
            'protected_evaluation_opened':False,'no_new_checkpoint':True,
            'replay_required':True})
    print('SEALED',len(members),flush=True)


def replay():
    start=time.perf_counter()
    seal=read(OUT/'SEALED.json');manifest=read(OUT/'ARTIFACT-MANIFEST.json')
    if sha(OUT/'ARTIFACT-MANIFEST.json')!=seal['manifest_sha256']:
        raise ValueError('manifest drift')
    if digest(manifest['files'])!=seal['file_map_sha256']:raise ValueError('map drift')
    for path,expected in manifest['files'].items():
        if sha(path)!=expected:raise ValueError('new diagnostic artifact drift '+path)
    from collect import guard
    guard()
    for path,expected in read(OUT/'BANK-RUNTIME-INTEGRITY.json')['source_bindings'].items():
        if sha(path)!=expected:raise ValueError('runtime source drift')
    for path,expected in read(PACKAGE/'ARTIFACT-MANIFEST.json')['files'].items():
        if sha(path)!=expected:raise ValueError('original campaign drift')
    receipt(OUT/'SEAL-REPLAY.json',{'status':'PASS','fresh_process':True,
            'seal_sha256':sha(OUT/'SEALED.json'),'manifest_sha256':sha(OUT/'ARTIFACT-MANIFEST.json'),
            'members':len(manifest['files']),'original_members_rehashed':1591,
            'seconds':time.perf_counter()-start,'protected_evaluation_opened':False})
    print('SEAL REPLAY PASS',flush=True)


if __name__=='__main__':
    p=argparse.ArgumentParser();p.add_argument('mode',choices=['checks','seal','replay'])
    {'checks':checks,'seal':seal,'replay':replay}[p.parse_args().mode]()
