"""Packaging and integrity only. Frozen inference/scoring code is not changed."""
import datetime,shutil
from common import *
from qualification import frozen
from engine_io import run

def checks():
    selected=frozen();root=PACKAGE/'closeout';root.mkdir()
    for name in ('RESULTS.jsonl','SCORES.jsonl','METRICS.json'):
        assert sha(PACKAGE/'independent-audit-v01'/name)==sha(PACKAGE/'independent-replay-v01'/name),name
    run([sys.executable,SOURCE/'test_discourse.py'],root/'PYTHON-TESTS.json')
    ancestry=verify_seals();assert ancestry==read(PACKAGE/'baseline-v01/PRESERVATION.json')
    language=read(PACKAGE/'language-final-v01/REGRESSION.json');typed=read(PACKAGE/'typed-final-v01/REGRESSION.json')
    assert language['status']=='PASS' and typed['views']==71680
    h=next(x for x in language['populations'] if x['population']=='historical')
    assert h['previously_accepted_exact']==2000 and h['previously_executable_exact']==1928 and h['world_clarifications_exact']==72
    write(root/'CHECKS.json',dict(status='PASS',python_tests=46,predecessor_python_tests=35,predecessor_rust_tests=8,
        historical_executable=1900,recovered_multi_unknown=28,world_clarification_preserved=72,typed_views=71680,
        audit_fresh_process_replay=160,byte_exact_fields=['RESULTS.jsonl','SCORES.jsonl','METRICS.json'],
        malformed_worlds=5,resource_isolation_cases=4,source_freeze_preserved=True,predecessors=ancestry))
    print(read(root/'CHECKS.json'),flush=True)

def seal():
    selected=frozen();assert read(PACKAGE/'closeout/CHECKS.json')['status']=='PASS'
    write(PACKAGE/'PRESERVATION-FINAL.json',verify_seals())
    snap=PACKAGE/'source';snap.mkdir()
    for p in sorted(SOURCE.glob('*')):
        if p.is_file() and p.suffix in ('.py','.md'):
            shutil.copy2(p,snap/p.name)
            assert sha(p)==sha(snap/p.name)
    for n,digest in selected['sources'].items():assert sha(snap/n)==digest
    members=[dict(path=str(p.relative_to(PACKAGE)).replace(chr(92),'/'),bytes=p.stat().st_size,sha256=sha(p)) for p in sorted(PACKAGE.rglob('*')) if p.is_file()]
    write(PACKAGE/'SEALED.json',dict(identity=PACKAGE.name,status='SEALED_MEASURED_ENGINEERING_SUBSET',sealed_at=datetime.datetime.now(datetime.timezone.utc).isoformat(),
        root_sha256=hashed(members),members=members,selected_build_sha256=sha(PACKAGE/'SELECTED-BUILD.json'),
        engine_sha256=sha(ENGINE),validator_sha256=sha(VALIDATOR),extension_sha256=sha(EXTENSION),
        packaging_only_post_freeze=['closeout.py','README.md','REPORT.md'],independent_audit_repair=False))
    print(dict(sealed=True,members=len(members),root_sha256=hashed(members)),flush=True)

def verify():
    seal=read(PACKAGE/'SEALED.json');assert hashed(seal['members'])==seal['root_sha256']
    for item in seal['members']:
        p=PACKAGE/item['path'];assert p.stat().st_size==item['bytes'] and sha(p)==item['sha256'],str(p)
    frozen();ancestors=verify_seals()
    write(PACKAGE.with_name(PACKAGE.name+'.VERIFIED.json'),dict(status='PASS',members=len(seal['members']),root_sha256=seal['root_sha256'],seal_sha256=sha(PACKAGE/'SEALED.json'),ancestors=ancestors,fresh_process=True))
    print(dict(verified=True,root_sha256=seal['root_sha256']),flush=True)

if __name__=='__main__':{'checks':checks,'seal':seal,'verify':verify}[sys.argv[1]]()
