"""Packaging and integrity only: never changes inference, selection or scoring."""
import datetime,shutil
from collections import Counter,defaultdict
from util import *
from bridge import preserve
from release import frozen
def evidence():
    """Aggregate frozen scores; no inference, normalization or re-scoring."""
    frozen();handoff=PACKAGE/'qualification-handoffs/references-release-v01'
    returned=read(handoff/'RETURN.json')
    for r in returned['releases']:
        assert sha(handoff/Path(r['path']).name)==r['sha256']
    caveat=read(handoff/'ENCODING-SEMANTICS-CAVEAT.json')
    assert sha(handoff/'ENCODING-SEMANTICS-CAVEAT.json')==returned['encoding_caveat_sha256']
    affected=set(caveat['affected_case_ids']);groups=defaultdict(Counter)
    failures=defaultdict(Counter);examples={}
    for row in lines(PACKAGE/'chief-audit-v01/SCORES.jsonl'):
        label='encoding_affected' if row['case_id'] in affected else 'sequence_not_detected'
        groups[label].update(row['counts'])
        first=(row.get('issues') or ['NONE'])[0]
        failures[label][first]+=1
        failures['valid' if row['valid'] else 'boundary'][first]+=1
        examples.setdefault((label,first),row['case_id'])
    write(PACKAGE/'FRESH-SCORE-STRATA.json',dict(
        operation='Post-score descriptive aggregation only; unchanged frozen SCORES.jsonl',
        scores_sha256=sha(PACKAGE/'chief-audit-v01/SCORES.jsonl'),
        encoding_caveat_sha256=sha(handoff/'ENCODING-SEMANTICS-CAVEAT.json'),
        groups={k:dict(v) for k,v in groups.items()},
        first_failures={k:dict(v) for k,v in failures.items()},
        examples=[dict(stratum=k[0],first_issue=k[1],case_id=v) for k,v in examples.items()],
        not_clean_language_confirmation=True,no_input_repair=True,no_new_inference=True,
        qualification_inferences=1,integrity_replays_authorized_total=1,
        replay_timing='After reference release; compare original committed bytes only'))
    print({k:dict(v) for k,v in groups.items()},flush=True)

def checks():
    f=frozen();root=PACKAGE/'closeout';root.mkdir(parents=True,exist_ok=False)
    assert read(PACKAGE/'typed-v01/REGRESSION.json')['views']==71680
    assert read(PACKAGE/'language-selected-v03/REGRESSION.json')['historical_valid_admissions_preserved']==241
    assert read(PACKAGE/'units-selected-v03/CHECKS.json')['status']=='PASS'
    replay=read(PACKAGE/'INTEGRITY-REPLAY.json')
    assert replay['status']=='PASS' and replay['fresh_process'] and replay['replay_count']==1
    c=read(PACKAGE/'PREDICTION-COMMIT.json');assert c['cases']==224
    assert sha(c['predictions_path'])==c['predictions_sha256']
    assert replay['original_sha256']==replay['replay_sha256']==c['predictions_sha256']
    assert c['selected_build_sha256']==sha(PACKAGE/'SELECTED-BUILD.json')
    assert sha(PACKAGE/'chief-integrity-replay-v01/RESULTS.jsonl')==c['predictions_sha256']
    assert [r['case_id'] for r in lines(PACKAGE/'chief-audit-v01/SCORES.jsonl')]==c['exact_case_ids']
    strata=read(PACKAGE/'FRESH-SCORE-STRATA.json')
    assert strata['scores_sha256']==sha(PACKAGE/'chief-audit-v01/SCORES.jsonl')
    assert read(PACKAGE/'chief-audit-v01/INFERENCE.json')['cases']==224
    assert read(PACKAGE/'chief-audit-v01/METRICS.json')['totals']['cases']==224
    ancestors=preserve();assert ancestors==f['ancestry']
    write(root/'CHECKS.json',dict(status='PASS',selected_build_sha256=sha(PACKAGE/'SELECTED-BUILD.json'),
        typed_views=71680,typed_roots=35840,historical_opened_language_cases=352,historical_valid_admissions_preserved=241,
        historical_negative_nonexecuting=92,unit_tests=dict(v07=10,v06=27,v05_document=37,v05_discourse=46),
        broader_ancestor_language_replay='Sealed v06 transitive preservation, not a fresh v07 rerun of every historical population',
        qualification_inferences=1,baseline_inferences=0,integrity_replays=1,post_contact_repairs=0,
        replay_timing='After reference release',prediction_sha256=c['predictions_sha256'],
        qualification_semantic_guarantee=False,protected_evaluation_contact=False,GPU_used=False,ancestors=ancestors))
    print(read(root/'CHECKS.json'),flush=True)
def seal():
    f=frozen();assert read(PACKAGE/'closeout/CHECKS.json')['status']=='PASS'
    assert (SOURCE/'REPORT.md').exists();write(PACKAGE/'PRESERVATION-FINAL.json',preserve())
    snapshot=PACKAGE/'source';snapshot.mkdir()
    for p in sorted(SOURCE.iterdir()):
        if p.is_file() and p.suffix in ('.py','.md'):
            shutil.copy2(p,snapshot/p.name);assert sha(p)==sha(snapshot/p.name)
    for n,h in f['sources'].items():assert sha(snapshot/n)==h
    for name in ('README.md','REPORT.md'):shutil.copy2(SOURCE/name,PACKAGE/name)
    members=[dict(path=p.relative_to(PACKAGE).as_posix(),bytes=p.stat().st_size,sha256=sha(p)) for p in sorted(PACKAGE.rglob('*')) if p.is_file()]
    m=read(PACKAGE/'chief-audit-v01/METRICS.json')['totals']
    write(PACKAGE/'SEALED.json',dict(identity=PACKAGE.name,status='SEALED_MEASURED_ROUTING_ITERATION',
        sealed_at=datetime.datetime.now(datetime.timezone.utc).isoformat(),root_sha256=hashed(members),members=members,
        selected_build_sha256=sha(PACKAGE/'SELECTED-BUILD.json'),qualification=m,
        qualified_general_language_interface=False,independent_human_authorship=False,
        procedural_shared_user_isolation=True,post_contact_repairs=0,protected_evaluation_contact=False,GPU_used=False))
    print(dict(seal_sha256=sha(PACKAGE/'SEALED.json'),members=len(members),root_sha256=hashed(members)),flush=True)
def verify():
    s=read(PACKAGE/'SEALED.json');assert hashed(s['members'])==s['root_sha256']
    for r in s['members']:
        p=PACKAGE/r['path'];assert p.stat().st_size==r['bytes'] and sha(p)==r['sha256'],p
    actual={p.relative_to(PACKAGE).as_posix() for p in PACKAGE.rglob('*') if p.is_file() and p!=PACKAGE/'SEALED.json'}
    assert actual=={r['path'] for r in s['members']},'Unexpected package members'
    frozen();ancestors=preserve()
    write(PACKAGE.with_name(PACKAGE.name+'.VERIFIED.json'),dict(status='PASS',fresh_process=True,
        seal_sha256=sha(PACKAGE/'SEALED.json'),members=len(s['members']),root_sha256=s['root_sha256'],ancestors=ancestors))
    print(dict(verified=True,members=len(s['members']),root_sha256=s['root_sha256']),flush=True)
if __name__=='__main__':{'evidence':evidence,'checks':checks,'seal':seal,'verify':verify}[sys.argv[1]]()
