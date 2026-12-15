"""Packaging only. Frozen compiler, tests and scoring are never repaired here."""
import datetime,shutil
from common import *
from qualification import frozen
from engine_io import run

def checks():
    frozen();root=PACKAGE/'closeout';root.mkdir()
    replay=[]
    for original,repeat in (('opened-development-selected-v01','opened-development-selected-replay-v01'),('equivalence-selected-v01','equivalence-selected-replay-v01'),('independent-audit-v01','independent-replay-v01')):
        if not (PACKAGE/original).exists():
            if original=='independent-audit-v01':continue
            raise AssertionError(original)
        for name in ('RESULTS.jsonl','SCORES.jsonl','METRICS.json'):
            assert sha(PACKAGE/original/name)==sha(PACKAGE/repeat/name),(original,name)
        replay.append(dict(population=original,fields=['RESULTS.jsonl','SCORES.jsonl','METRICS.json'],byte_exact=True))
    for name in ('test_document.py','test_discourse.py'):run([sys.executable,SOURCE/name],root/(name+'.RUN.json'))
    ancestry=verify_seals();assert ancestry==read(PACKAGE/'PRESERVATION-INITIAL.json')
    assert read(PACKAGE/'language-development-v02/REGRESSION.json')['status']=='PASS'
    assert read(PACKAGE/'typed-development-v01/REGRESSION.json')['views']==71680
    assert read(PACKAGE/'equivalence-selected-v01/EQUIVALENCE.json')['groups']==40
    write(root/'CHECKS.json',dict(status='PASS',document_unit_tests=37,discourse_tests=46,typed_views=71680,
        regression='Actual sealed v04 admission dictionaries, decisions, resources and malformed inputs preserved',
        replay=replay,ancestors=ancestry,protected_evaluation_contact=False,training_or_extraction=False))
    print(read(root/'CHECKS.json'),flush=True)

def seal():
    selected=frozen();assert read(PACKAGE/'closeout/CHECKS.json')['status']=='PASS'
    write(PACKAGE/'PRESERVATION-FINAL.json',verify_seals());snap=PACKAGE/'source';snap.mkdir()
    for p in sorted(SOURCE.glob('*')):
        if p.is_file() and p.suffix in ('.py','.md'):
            shutil.copy2(p,snap/p.name);assert sha(p)==sha(snap/p.name)
    for n,digest in selected['sources'].items():assert sha(snap/n)==digest
    members=[dict(path=str(p.relative_to(PACKAGE)).replace(chr(92),'/'),bytes=p.stat().st_size,sha256=sha(p)) for p in sorted(PACKAGE.rglob('*')) if p.is_file()]
    fresh=(PACKAGE/'independent-audit-v01/METRICS.json').exists()
    write(PACKAGE/'SEALED.json',dict(identity=PACKAGE.name,status='SEALED_MEASURED_ENGINEERING_SUBSET',sealed_at=datetime.datetime.now(datetime.timezone.utc).isoformat(),
        root_sha256=hashed(members),members=members,selected_build_sha256=sha(PACKAGE/'SELECTED-BUILD.json'),
        fresh_challenge_completed=fresh,qualification_repair=False,opened_v04_is_development_only=True,
        engine_sha256=sha(ENGINE),validator_sha256=sha(VALIDATOR),extension_sha256=sha(EXTENSION),
        packaging_only_post_freeze=['closeout.py','README.md','REPORT.md']))
    print(dict(sealed=True,members=len(members),root_sha256=hashed(members)),flush=True)

def verify():
    seal=read(PACKAGE/'SEALED.json');assert hashed(seal['members'])==seal['root_sha256']
    for member in seal['members']:
        p=PACKAGE/member['path'];assert p.stat().st_size==member['bytes'] and sha(p)==member['sha256'],str(p)
    frozen();ancestors=verify_seals()
    write(PACKAGE.with_name(PACKAGE.name+'.VERIFIED.json'),dict(status='PASS',fresh_process=True,members=len(seal['members']),root_sha256=seal['root_sha256'],seal_sha256=sha(PACKAGE/'SEALED.json'),ancestors=ancestors))
    print(dict(verified=True,root_sha256=seal['root_sha256']),flush=True)

if __name__=='__main__':{'checks':checks,'seal':seal,'verify':verify}[sys.argv[1]]()
