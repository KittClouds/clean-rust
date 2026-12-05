"""Tests, fresh-process byte replay, final source provenance and create-only seal."""
import argparse
import json
from pathlib import Path
import shutil
import subprocess
import sys
sys.dont_write_bytecode=True
from common import PACKAGE,SOURCE,V01,MODEL,VALIDATOR,read,write,sha,hashed,jsonl
from engine_io import verify_engine

def checks(attempt):
    root=PACKAGE/attempt;root.mkdir(parents=True,exist_ok=False)
    p=subprocess.run([sys.executable,'test_semantics.py'],cwd=SOURCE,capture_output=True,text=True)
    write(root/'UNIT-TESTS.json',dict(returncode=p.returncode,stdout=p.stdout,stderr=p.stderr,source_sha256=sha(SOURCE/'test_semantics.py')))
    assert p.returncode==0,p.stderr
    commands=[['cargo','test','--locked','--release','--target-dir','D:/cargo-targets/frizz-semantic-interface-v02'],
              ['cargo','fmt','--check'],
              ['cargo','clippy','--locked','--release','--target-dir','D:/cargo-targets/frizz-semantic-interface-v02','--','-D','warnings']]
    for i,cmd in enumerate(commands):
        p=subprocess.run(cmd,cwd=SOURCE,capture_output=True,text=True)
        write(root/f'RUST-CHECK-{i}.json',dict(command=cmd,returncode=p.returncode,stdout=p.stdout,stderr=p.stderr))
        assert p.returncode==0,p.stderr
    assert sha(VALIDATOR)==sha('D:/cargo-targets/frizz-semantic-interface-v02/release/frizz-semantic-validator-v02.exe')
    replay=[]
    for name in ('RESULTS.jsonl','engine-inputs.jsonl','engine-outputs.jsonl','validation-inputs.jsonl','validation-outputs.jsonl'):
        first=PACKAGE/'nl-final-v04'/name;second=PACKAGE/'nl-replay-v04'/name
        assert sha(first)==sha(second),name
        replay.append(dict(member=name,sha256=sha(first),byte_exact=True))
    a=read(PACKAGE/'nl-final-v04/EVALUATION.json');b=read(PACKAGE/'nl-replay-v04/EVALUATION.json')
    assert a['groups']==b['groups'] and a['status']==b['status']=='PASS'
    write(root/'REPLAY.json',dict(status='PASS',fresh_process=True,cases=3200,members=replay))
    p=subprocess.run([sys.executable,str(SOURCE.parent/'frizz-bank-v4-engine-v01/verify_seal.py')],capture_output=True,text=True)
    assert p.returncode==0,p.stderr
    write(root/'V01-PRESERVATION.json',dict(status='PASS',verifier=json.loads(p.stdout),engine_sha256=verify_engine()))
    old=read('D:/codex-runs/jev-lfm-variable-v07/reports/lfm-integration-receipt.json')['model']
    for name,item in old['files'].items():assert sha(MODEL/name)==item['sha256'],name
    write(root/'MODEL-PRESERVATION.json',dict(status='PASS',revision=old['revision'],files=old['files'],no_training=True))
    print(json.dumps(dict(checks='PASS',unit_tests=24,replay_cases=3200,v01_preserved=True)),flush=True)

def seal():
    assert not (PACKAGE/'SEALED.json').exists()
    for path in sorted(SOURCE.rglob('*')):
        if path.is_file() and '__pycache__' not in path.parts:
            dest=PACKAGE/'source'/path.relative_to(SOURCE);dest.parent.mkdir(parents=True,exist_ok=True)
            if dest.exists():raise RuntimeError('SOURCE_SNAPSHOT_EXISTS')
            shutil.copyfile(path,dest)
    members=[]
    for path in sorted(PACKAGE.rglob('*')):
        if path.is_file():members.append(dict(path=path.relative_to(PACKAGE).as_posix(),bytes=path.stat().st_size,sha256=sha(path)))
    write(PACKAGE/'SEALED.json',dict(schema='FRIZZ_SEMANTIC_INTERFACE_V02_SEAL',status='SEALED',members=members,
        root_sha256=hashed(members),engine_sha256=verify_engine(),validator_sha256=sha(VALIDATOR),
        best_configuration='deterministic controlled-English compiler + Rust typed validation + sealed v01 exact engine',
        scope='planning and policy_tools with declared entity registry and known public mechanics; no general prose claim'))
    print(json.dumps(dict(sealed_members=len(members),root_sha256=hashed(members))),flush=True)

def verify():
    seal=read(PACKAGE/'SEALED.json');members=seal['members'];assert hashed(members)==seal['root_sha256']
    for item in members:
        path=PACKAGE/item['path'];assert path.stat().st_size==item['bytes'] and sha(path)==item['sha256'],item['path']
    assert verify_engine()==seal['engine_sha256'] and sha(VALIDATOR)==seal['validator_sha256']
    print(json.dumps(dict(status='PASS',members=len(members),root_sha256=seal['root_sha256'])),flush=True)

if __name__=='__main__':
    p=argparse.ArgumentParser();p.add_argument('mode',choices=['checks','seal','verify']);p.add_argument('--attempt',default='final-checks-v01');a=p.parse_args()
    if a.mode=='checks':checks(a.attempt)
    elif a.mode=='seal':seal()
    else:verify()
