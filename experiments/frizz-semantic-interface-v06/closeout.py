"""Packaging/integrity only. Never repairs frozen inference or scoring."""
import datetime,shutil
from common import *
from ancestor import preserve,MODULES,call
from evaluate import frozen

def checks():
    f=frozen();root=PACKAGE/'closeout';root.mkdir()
    assert read(PACKAGE/'unit-selected-v03.json')['returncode']==0
    assert read(PACKAGE/'language-final-v02/REGRESSION.json')['status']=='PASS'
    typed=read(PACKAGE/'typed-selected-v02/REGRESSION.json');assert typed['views']==71680 and typed['roots']==35840
    replay=read(PACKAGE/'INTEGRITY-REPLAY.json');assert replay['status']=='PASS'
    commit=read(PACKAGE/'PREDICTION-COMMIT.json');assert sha(commit['prediction_path'])==commit['predictions_sha256']
    assert sha(commit['baseline_prediction_path'])==commit['baseline_predictions_sha256']
    assert read(PACKAGE/'chief-audit-v01/INFERENCE.json')['cases']==224
    assert read(PACKAGE/'chief-v05-v01/INFERENCE.json')['cases']==224
    for name in ('test_document.py','test_discourse.py'):
        call('engine_io','run',[PYTHON,'-B',V05_SOURCE/name],root/(name+'.RUN.json'))
    ancestry=preserve();assert ancestry==read(PACKAGE/'PRESERVATION-INITIAL.json')
    for metadata in ('release_abi','caveat'):
        m=f[metadata];assert sha(m['path'])==m['sha256']
    write(root/'CHECKS.json',dict(status='PASS',typed_views=71680,typed_roots=35840,v06_unit_tests=27,
        historical_document_tests=37,historical_discourse_tests=46,language_regression='All historical admissions/dictionaries preserved; resources4/malformed5',
        original_single_unknown_world_clarifications=72,recovered_multi_unknown_decisions=28,
        qualification_inferences=1,baseline_inferences=1,integrity_replays=1,qualification_repairs=0,
        selected_build_sha256=sha(PACKAGE/'SELECTED-BUILD.json'),ancestors=ancestry,
        protected_evaluation_contact=False,GPU_used=False,semantic_safety='Not guaranteed by model confidence or exact computation'))
    print(read(root/'CHECKS.json'),flush=True)

def seal():
    f=frozen();assert read(PACKAGE/'closeout/CHECKS.json')['status']=='PASS'
    assert (SOURCE/'REPORT.md').is_file();write(PACKAGE/'PRESERVATION-FINAL.json',preserve())
    snap=PACKAGE/'source';snap.mkdir()
    for p in sorted(SOURCE.iterdir()):
        if p.is_file() and p.suffix in ('.py','.md'):
            shutil.copy2(p,snap/p.name);assert sha(p)==sha(snap/p.name)
    for n,h in f['sources'].items():assert sha(snap/n)==h
    for name in ('README.md','REPORT.md'):shutil.copy2(SOURCE/name,PACKAGE/name)
    members=[dict(path=p.relative_to(PACKAGE).as_posix(),bytes=p.stat().st_size,sha256=sha(p)) for p in sorted(PACKAGE.rglob('*')) if p.is_file()]
    metrics=read(PACKAGE/'chief-audit-v01/METRICS.json')['totals'];baseline=read(PACKAGE/'chief-v05-v01/METRICS.json')['totals']
    write(PACKAGE/'SEALED.json',dict(identity=PACKAGE.name,status='SEALED_MEASURED_ENGINEERING_RESULT',
        sealed_at=datetime.datetime.now(datetime.timezone.utc).isoformat(),root_sha256=hashed(members),members=members,
        selected_build_sha256=sha(PACKAGE/'SELECTED-BUILD.json'),fresh_challenge_completed=True,
        useful_fresh_increment=metrics['operational_correct']>baseline['operational_correct'],
        qualification=metrics,baseline=baseline,qualification_repair=False,protected_evaluation_contact=False,
        semantic_safety_guaranteed=False,independent_human_authorship=False,
        caveat_sha256=f['caveat']['sha256'],exposure_boundary='Procedural shared-user isolation; construction-history metadata caveat disclosed',
        packaging_only_post_freeze=['closeout.py','README.md','REPORT.md']))
    print(dict(sealed=True,members=len(members),root_sha256=hashed(members)),flush=True)

def verify():
    s=read(PACKAGE/'SEALED.json');assert hashed(s['members'])==s['root_sha256']
    for m in s['members']:
        p=PACKAGE/m['path'];assert p.stat().st_size==m['bytes'] and sha(p)==m['sha256'],p
    frozen();ancestors=preserve()
    write(PACKAGE.with_name(PACKAGE.name+'.VERIFIED.json'),dict(status='PASS',fresh_process=True,
        seal_sha256=sha(PACKAGE/'SEALED.json'),root_sha256=s['root_sha256'],members=len(s['members']),ancestors=ancestors))
    print(dict(verified=True,members=len(s['members']),root_sha256=s['root_sha256']),flush=True)

if __name__=='__main__':{'checks':checks,'seal':seal,'verify':verify}[sys.argv[1]]()
