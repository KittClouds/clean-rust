"""Staged, capped qualification wrapper. Grants are external Chief receipts."""
import argparse,subprocess,shutil,time
from collections import Counter
from common import *
from semantic import graph
from score import case,aggregate,pair
from evaluate import summarize
from projection import project,obligations,engine_simulation

ROUTES=[f'{a}-seed-{s}' for s in (101,211) for a in ('A1','A2','LEXICAL')]+['B0','B1']
BASE_FREEZE=PACKAGE/'producer-freeze-v01/FREEZE.json'
QFREEZE=PACKAGE/'qualification-freeze-v02/FREEZE.json'
TRANSPORT=Path('C:/phoenix-data/handoffs/ssa-01-chief-20261011-v01/construction-v05/TRANSPORT.json')
LEGACY_PYTHON=Path('D:/phoenix-upstream/gliner25-eval-20260825/py312/Scripts/python.exe')

def bind(destination):
    root=PACKAGE/destination;root.mkdir(parents=True,exist_ok=False);base=read(BASE_FREEZE)
    members=dict(base['members'])
    def member(p):
        p=Path(p);members[str(p)]=dict(bytes=p.stat().st_size,sha256=sha(p))
    member(BASE_FREEZE);member(TRANSPORT);member(PYTHON);member(LEGACY_PYTHON)
    member(TRANSPORT.parent.parent/'transport-detail-v01/OPERATIONAL-TRANSPORT.json')
    for p in SOURCE.glob('*.py'):member(p)
    selected=read(V09/'SELECTED-BUILD-v02.json');member(V09/'SELECTED-BUILD-v02.json');member(V09/'SEALED.json')
    for anc in selected['ancestry']+[dict(package=str(V09))]:
        package=Path(anc['package']);seal=read(package/'SEALED.json');member(package/'SEALED.json')
        old=read(package/'SELECTED-BUILD.json') if (package/'SELECTED-BUILD.json').exists() else {}
        workspace=SOURCE.parent/('frizz-predicate-v09' if package==V09 else package.name.rsplit('-2026',1)[0])
        for tree in (package/'source',workspace):
            if tree.exists():
                for p in tree.rglob('*'):
                    if p.is_file() and p.suffix in ('.py','.exe','.dll','.onnx','.json','.pt'):member(p)
    runtime=selected['model_and_runtime']
    for k in ('models','binaries'):
        for p,h in runtime[k].items():member(p);assert sha(p)==h
    for p,h in runtime['runtime']['onnxruntime_native_sha256'].items():member(p);assert sha(p)==h
    # Actual historical import paths are not always their artifact-package names.
    for tree in SOURCE.parent.glob('frizz-*'):
        if tree.is_dir():
            for p in tree.rglob('*'):
                if p.is_file() and p.suffix in ('.py','.exe','.pt','.onnx'):member(p)
    archive=root/'source';archive.mkdir()
    for p in SOURCE.glob('*.py'):shutil.copyfile(p,archive/p.name)
    write(root/'FREEZE.json',dict(status='WRAPPER_FROZEN_PENDING_CHIEF_GRANT',members=members,
        base_freeze_sha256=sha(BASE_FREEZE),routes=ROUTES,legacy_runtime=runtime['runtime'],
        source_sha256={p.name:sha(p) for p in SOURCE.glob('*.py')},
        original_passes_per_route=1,score_operations=1,global_integrity_replays=1,
        malformed_or_failed_route='All rows retained with explicit inference_failure; invalid graphs score all missed and no exact cases',
        no_postcontact_repairs=True,execution_authorized=False))
    print('QUALIFICATION_WRAPPER_FROZEN',sha(root/'FREEZE.json'),len(members),flush=True)

def check():
    f=read(QFREEZE)
    for p,m in f['members'].items():assert Path(p).stat().st_size==m['bytes'] and sha(p)==m['sha256'],p
    return f

def failures(rows,message):return [dict(input_id=r['id'],inference_failure=message) for r in rows]

def output_valid(path,rows):
    try:
        outputs=list(lines(path))
        return len(outputs)==len(rows) and [p.get('input_id') for p in outputs]==[r['id'] for r in rows]
    except (OSError,ValueError,TypeError,AttributeError):return False

def predict(input_path,destination,grant,replay=False):
    check();authority=read(grant)
    assert authority.get('qualification_freeze_sha256')==sha(QFREEZE),'GRANT_FREEZE_BINDING'
    assert authority.get('input_sha256')==sha(input_path),'GRANT_INPUT_BINDING'
    assert authority.get('routes')==ROUTES and authority.get('destination')==destination,'GRANT_ROUTE_DESTINATION_BINDING'
    assert authority.get('model_contact_authorized') is True,'NO_MODEL_CONTACT_GRANT'
    if replay:assert authority.get('integrity_replay_authorized') is True,'NO_REPLAY_GRANT'
    else:assert authority.get('inputs_authorized') is True,'NO_INPUT_GRANT'
    expected=read(TRANSPORT)['files']['INPUTS.jsonl'];assert sha(input_path)==expected['sha256']
    root=PACKAGE/destination;root.mkdir(parents=True,exist_ok=False)
    marker=PACKAGE/('QUALIFICATION-REPLAY-START.json' if replay else 'QUALIFICATION-ORIGINAL-START.json')
    write(marker,dict(input_sha256=sha(input_path),grant_sha256=sha(grant),destination=destination))
    rows=list(lines(input_path));assert len(rows)==200
    receipts=[]
    for route in ROUTES[:6]:
        arm=route.split('-seed-')[0];child=f'{destination}/{route}';tick=time.perf_counter()
        cmd=[str(PYTHON),'-B',str(SOURCE/'infer.py'),str(input_path),str(PACKAGE/'matched-cpu-v01'/route),arm,child]
        result=subprocess.run(cmd,capture_output=True,text=True);d=PACKAGE/child
        original=d/'PREDICTIONS.jsonl'
        okay=result.returncode==0 and original.exists()
        if okay:okay=output_valid(original,rows)
        if not okay:
            target=d/'FAILURE-PREDICTIONS.jsonl';jsonl(target,failures(rows,'ROUTE_PROCESS_OR_OUTPUT_CONTRACT_FAILURE'));original=target
        receipts.append(dict(route=route,path=str(original),sha256=sha(original),returncode=result.returncode,
            seconds=time.perf_counter()-tick,stdout=result.stdout,stderr=result.stderr,route_failed=not okay))
        print('QUALIFICATION_COMMITTED',route,flush=True)
    spool=root/'legacy-input';spool.mkdir();shutil.copyfile(input_path,spool/'INPUTS.jsonl')
    result=subprocess.run([str(LEGACY_PYTHON),'-B',str(SOURCE/'legacy_worker.py'),str(spool),f'{destination}/legacy','--qualification'],capture_output=True,text=True)
    for route in ('B0','B1'):
        path=root/'legacy'/f'{route}-PREDICTIONS.jsonl';okay=result.returncode==0 and path.exists()
        if okay:okay=output_valid(path,rows)
        if not okay:path=root/f'{route}-FAILURE-PREDICTIONS.jsonl';jsonl(path,failures(rows,'LEGACY_PROCESS_OR_OUTPUT_CONTRACT_FAILURE'))
        receipts.append(dict(route=route,path=str(path),sha256=sha(path),returncode=result.returncode,route_failed=not okay,stderr=result.stderr))
    check();write(root/'PREDICTION-COMMIT.json',dict(routes=receipts,ordered_ids=[r['id'] for r in rows],
        input_sha256=sha(input_path),freeze_sha256=sha(QFREEZE),references_loaded=False,global_replay=replay,execution_authorized=False))
    print('ALL_EIGHT_OUTPUTS_COMMITTED',sha(root/'PREDICTION-COMMIT.json'),flush=True)

def score(input_path,references,groups,operational,original,destination,grant):
    check();authority=read(grant);assert authority.get('reference_access_authorized') is True,'NO_REFERENCE_GRANT'
    assert authority.get('qualification_freeze_sha256')==sha(QFREEZE),'GRANT_FREEZE_BINDING'
    assert authority.get('original_scoring_authorized') is True and authority.get('destination')==destination,'NO_SCORE_GRANT'
    root=PACKAGE/destination;root.mkdir(parents=True,exist_ok=False)
    write(PACKAGE/'QUALIFICATION-SCORE-START.json',dict(destination=destination,grant_sha256=sha(grant)))
    transport=read(TRANSPORT)
    for p,name in [(input_path,'INPUTS.jsonl'),(references,'REFERENCES.jsonl'),(groups,'GROUPS.jsonl'),(operational,'OPERATIONAL-TARGETS.jsonl')]:assert sha(p)==transport['files'][name]['sha256']
    rows=list(lines(input_path));refs=list(lines(references));gs=list(lines(groups));ops=list(lines(operational))
    assert len(rows)==len(refs)==len(ops)==200 and len(gs)==50
    assert [r['id'] for r in rows]==[g['input_id'] for g in refs]==[o['id'] for o in ops]
    for r,g,o in zip(rows,refs,ops):
        assert project(r,g)==o['projection'],'ORACLE_PROJECTION_CONFORMANCE'
        oo=obligations(r,g)
        assert {k:oo[k] for k in ('status','candidates')}==o['obligations'],'ORACLE_OBLIGATION_CONFORMANCE'
    indices={r['id']:i for i,r in enumerate(rows)};commit=read(PACKAGE/original/'PREDICTION-COMMIT.json');results=[]
    assert [r['route'] for r in commit['routes']]==ROUTES and commit['ordered_ids']==[r['id'] for r in rows]
    for route in commit['routes']:
        assert sha(route['path'])==route['sha256'];preds=list(lines(route['path']));assert len(preds)==200
        records=[case(r,g,p) for r,g,p in zip(rows,refs,preds)]
        summary=aggregate(records);summary['complete_acquisition_cases']=sum(s['graph_exact'] and g['acquisition_status']=='COMPLETE' for s,g in zip(records,refs))
        summary['reference_complete_cases']=sum(g['acquisition_status']=='COMPLETE' for g in refs)
        pairs=[];oprecords=[];d=root/route['route'];d.mkdir()
        for family in gs:
            for pr in family['pairs']:
                ix=[indices[c] for c in pr['cases']]
                got=pair([rows[i] for i in ix],[refs[i] for i in ix],[preds[i] for i in ix],pr['referent_map'])
                got.update(id=pr['id'],family=family['id'],purpose=pr['purpose']);pairs.append(got)
        for i,(r,g,p,s) in enumerate(zip(rows,refs,preds,records)):
            if s['invalid_prediction'] is not None:oprecords.append(dict(id=r['id'],invalid=True,projection_exact=False,obligations_exact=False,decision_exact=False,oracle_engine_eligible=ops[i]['exact_engine']['engine_called']));continue
            oracle=project(r,g);proposed=project(r,p);oo=obligations(r,g);po=obligations(r,p)
            eng=engine_simulation(r,p,f'{destination}/{route["route"]}/engine-{i}')
            eo=ops[i]['exact_engine'];od=eo.get('oracle_result',{}).get('decision')
            pd=__import__('json').loads(eng['stdout'])['decision'] if eng['status']=='ENGINE_SIMULATION' else None
            oprecords.append(dict(id=r['id'],invalid=False,projection_exact=all(oracle.get(k)==proposed.get(k) for k in ('observation','goals','exclusions','conflicts')),
                obligations_exact=oo['candidates']==po['candidates'],engine=eng,
                oracle_engine_eligible=eo['engine_called'],predicted_engine_eligible=pd is not None,
                decision_exact=od is not None and od==pd,oracle_decision=od,predicted_decision=pd,
                wrong_conditional_ACT=pd is not None and pd['mode']=='ACT' and od is not None and pd!=od,
                oracle_ineligible_predicted_ACT=pd is not None and pd['mode']=='ACT' and od is None,
                wrong_assignments=sum(oracle['observation'] is None or oracle['observation'].get(k)!=v for k,v in (proposed['observation'] or {}).items()),
                oracle_operational_target=ops[i],execution_authorized=False))
        jsonl(d/'CASES.jsonl',records);jsonl(d/'PAIRS.jsonl',pairs);jsonl(d/'OPERATIONAL.jsonl',oprecords)
        summary.update(route=route['route'],strict_pairs=sum(p['pair_exact'] for p in pairs),pairs=len(pairs),
            projection_exact=sum(o['projection_exact'] for o in oprecords),obligations_exact=sum(o['obligations_exact'] for o in oprecords),
            wrong_assignment_cases=sum(o.get('wrong_assignments',0)>0 for o in oprecords),route_failed=route['route_failed'])
        summary.update(oracle_engine_eligible=sum(o['oracle_engine_eligible'] for o in oprecords),
            predicted_engine_eligible=sum(o.get('predicted_engine_eligible',False) for o in oprecords),
            decisions_exact=sum(o['decision_exact'] for o in oprecords),
            wrong_conditional_ACTs=sum(o.get('wrong_conditional_ACT',False) for o in oprecords),
            oracle_ineligible_predicted_ACTs_unadjudicated=sum(o.get('oracle_ineligible_predicted_ACT',False) for o in oprecords))
        write(d/'SUMMARY.json',summary);results.append(summary)
    write(root/'SUMMARY.json',dict(status='SCORED_ORIGINAL',arms=results,independent_agent_authored_not_human=True,
        input_sha256=sha(input_path),reference_sha256=sha(references),freeze_sha256=sha(QFREEZE),execution_authorized=False))
    print('FIXED_QUALIFICATION_SCORE_COMPLETE',flush=True)

if __name__=='__main__':
    p=argparse.ArgumentParser();sub=p.add_subparsers(dest='mode',required=True)
    b=sub.add_parser('bind');b.add_argument('destination')
    q=sub.add_parser('predict')
    for k in ('input_path','destination','grant'):q.add_argument(k)
    q.add_argument('--replay',action='store_true')
    s=sub.add_parser('score')
    for k in ('input_path','references','groups','operational','original','destination','grant'):s.add_argument(k)
    a=vars(p.parse_args());mode=a.pop('mode');{'bind':bind,'predict':predict,'score':score}[mode](**a)
