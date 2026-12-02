"""Create-only provenance, independent prior-package verification and sealing."""
import argparse
import subprocess
import sys
import time
from core import *


def prior_integrity():
    result={}
    for name,p in (('acquisition',PACKAGE),('autopsy',AUTO)):
        manifest=read(p/'ARTIFACT-MANIFEST.json');seal=read(p/'SEALED.json')
        if sha(p/'ARTIFACT-MANIFEST.json')!=seal['manifest_sha256']: raise ValueError('prior manifest identity')
        if digest(manifest['files'])!=seal['file_map_sha256']: raise ValueError('prior file map')
        for path,h in manifest['files'].items():
            if sha(path)!=h: raise ValueError('prior sealed member changed '+path)
        result[name]={'members_rehashed':len(manifest['files']),'seal_sha256':sha(p/'SEALED.json'),
                      'manifest_sha256':sha(p/'ARTIFACT-MANIFEST.json'),'status':'PASS'}
    return result


def tests():
    output=[]
    for name in ('test_binding.py','test_procedure.py'):
        p=subprocess.run([sys.executable,'-B',str(SRC/name)],capture_output=True,text=True)
        if p.returncode:raise ValueError(p.stdout+p.stderr)
        output.append(p.stdout+p.stderr)
    return {'status':'PASS','output':output,'sources':{str(SRC/n):sha(SRC/n) for n in ('test_binding.py','test_procedure.py')}}


def checks():
    from fit_readouts import fitguard
    fitguard();start=time.perf_counter()
    receipt(OUT/'TESTS.json',tests());receipt(OUT/'PRIOR-PACKAGE-INTEGRITY.json',
          {'status':'PASS','packages':prior_integrity(),'seconds':time.perf_counter()-start})
    receipt(OUT/'STRUCTURAL-CONTROLS.json',{
        'original_decoder_source_sha256':sha(AUTO/'RESULTS.json'),
        'role_literal_scaffold_source_sha256':sha(AUTO/'ROLE-FIRST-RESULTS-v02.json'),
        'warning':'Separate additional positive-effect template grammar control; never an input, output mask or hard rule in either learned readout',
        'populations':{p:{'original_decoder':read(AUTO/'RESULTS.json')['populations'][p]['metrics']['untouched']['actual_joint'],
                          'role_literal_scaffold':read(AUTO/'ROLE-FIRST-RESULTS-v02.json')[p]['metrics']['role_first_consistent_zero']['actual_joint']}
                      for p in PARTS}})
    print('CHECKS PASS',flush=True)


def seal():
    from fit_readouts import fitguard
    fitguard()
    for name in ('READOUT-REPLAY.json','TRUNK-REPLAY.json','TESTS.json','PRIOR-PACKAGE-INTEGRITY.json'):
        if read(OUT/name)['status']!='PASS':raise ValueError('required PASS missing')
    if not (OUT/'REPORT.md').exists(): raise ValueError('report missing')
    paths=[p for p in OUT.rglob('*') if p.is_file() and p.name not in ('SEALED.json','SEAL-REPLAY.json','ARTIFACT-MANIFEST.json')]
    paths += list(SRC.glob('*.py'))
    members={str(p):sha(p) for p in sorted(paths)}
    receipt(OUT/'ARTIFACT-MANIFEST.json',{'files':members,'file_map_sha256':digest(members)})
    receipt(OUT/'SEALED.json',{'status':'SEALED_BOUNDED_FROZEN_Z_BINDING_INCREMENT',
             'members':len(members),'manifest_sha256':sha(OUT/'ARTIFACT-MANIFEST.json'),
             'file_map_sha256':digest(members),'contract_sha256':sha(OUT/'CONTRACT.json'),
             'results_sha256':sha(OUT/'RESULTS.json'),'report_sha256':sha(OUT/'REPORT.md'),
             'trunk_updates':0,'backbone_extractions':0,'readout_fits':2,
             'no_new_DEV_contact':True,'protected_evaluation_opened':False,'prior_packages_preserved':True})
    print('SEALED',len(members),flush=True)


def replay():
    start=time.perf_counter();spec=read(OUT/'SEALED.json');manifest=read(OUT/'ARTIFACT-MANIFEST.json')
    if sha(OUT/'ARTIFACT-MANIFEST.json')!=spec['manifest_sha256'] or digest(manifest['files'])!=spec['file_map_sha256']:
        raise ValueError('new manifest identity')
    for p,h in manifest['files'].items():
        if sha(p)!=h: raise ValueError('new member drift '+p)
    guard();old=prior_integrity()
    receipt(OUT/'SEAL-REPLAY.json',{'status':'PASS','fresh_process':True,'members':len(manifest['files']),
            'prior_packages':old,'seal_sha256':sha(OUT/'SEALED.json'),
            'seconds':time.perf_counter()-start,'protected_evaluation_opened':False})
    print('SEAL REPLAY PASS',flush=True)


if __name__=='__main__':
    p=argparse.ArgumentParser();p.add_argument('mode',choices=['tests','checks','seal','replay'])
    m=p.parse_args().mode
    if m=='tests':print(tests(),flush=True)
    else:{'checks':checks,'seal':seal,'replay':replay}[m]()
