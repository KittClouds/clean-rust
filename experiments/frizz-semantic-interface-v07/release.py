"""Freeze, commit, replay; no qualification-dependent repair or selection."""
import argparse,shutil,time
from util import *
from bridge import call,old,OLD,preserve
from diagnostic import infer
def freeze():
    ancestor=read(V06/'SELECTED-BUILD.json')
    write(PACKAGE/'SELECTED-BUILD.json',dict(identity=PACKAGE.name,
        sources={p.name:sha(p) for p in sorted(SOURCE.glob('*.py')) if p.name!='closeout.py'},
        routing_head_sha256=sha(PACKAGE/'ROUTING-HEAD.json'),ancestor_selected_build_sha256=sha(V06/'SELECTED-BUILD.json'),
        models=ancestor['models'],binaries=ancestor['binaries'],runtime=read(V06/'RUNTIME.json'),
        model='same local frozen cross-encoder/nli-deberta-v3-small',backbone_updates=False,
        routing_fit='one 800-update CPU routing head, existing opened source annotations only; no world/decision targets',
        proposition_and_binding='unchanged sealed v06; explicit entity bindings and compound goal preservation retained',
        thresholds=dict(routing=.70,routing_margin=.25,contextual_BODY=.90,contextual_BODY_margin=.35,proposition=.96,proposition_margin=.35),
        protected_evaluation_contact=False,qualification_inferences=1,integrity_replays=1,
        readiness_metadata=dict(path='C:/phoenix-data/handoffs/frizz-v07-chief-20261010-v01/readiness-v01/READINESS.json',sha256='17321b8acd72c8eb4e1b5c4961af7bd13c13cb8be1e7c5ba1494119f449e4ab3'),
        release_abi=dict(path='C:/phoenix-data/handoffs/frizz-v07-chief-20261010-v01/readiness-v01/RELEASE-ABI.json',sha256='ea46a39bc0268ae494bbae2ba5c381febc23a34d41b99baa4b45f25ee5bb203d'),
        hold_contract=dict(path='C:/phoenix-data/handoffs/frizz-v07-chief-20261010-v01/readiness-v01/HOLD-CONTRACT.json',sha256='151c2f078b023b5eb47cd7522c05c4ae39637901026f190d90815128ade1d760'),
        exposure='Only public Chief v07 metadata and compact status; no construction history/private files or panel inputs/references before freeze',
        no_post_contact_repairs=True,ancestry=preserve(),packaging_only_post_freeze=['README.md','REPORT.md','closeout.py']))
    print('Frozen',sha(PACKAGE/'SELECTED-BUILD.json'),flush=True)
def frozen():
    f=read(PACKAGE/'SELECTED-BUILD.json')
    for n,h in f['sources'].items():assert sha(SOURCE/n)==h,n
    assert sha(PACKAGE/'ROUTING-HEAD.json')==f['routing_head_sha256']
    assert sha(V06/'SELECTED-BUILD.json')==f['ancestor_selected_build_sha256']
    for name in ('readiness_metadata','release_abi','hold_contract'):
        assert sha(f[name]['path'])==f[name]['sha256']
    for p,h in {**f['models'],**f['binaries'],**f['runtime'].get('onnxruntime_native_sha256',{})}.items():assert sha(p)==h,p
    import platform,numpy,onnxruntime,tokenizers
    r=f['runtime'];assert (platform.python_version(),numpy.__version__,onnxruntime.__version__,tokenizers.__version__)==(r['python'],r['numpy'],r['onnxruntime'],r['tokenizers'])
    return f
def qualify(inp):
    frozen();infer(inp,'chief-audit-v01','learned-first',None,retain=True)
    ins=list(lines(inp));outs=list(lines(PACKAGE/'chief-audit-v01/RESULTS.jsonl'))
    assert len(ins)==224 and len({i['case_id'] for i in ins})==224
    assert [i['case_id'] for i in ins]==[o['case_id'] for o in outs]
    write(PACKAGE/'PREDICTION-COMMIT.json',dict(identity=PACKAGE.name,cases=len(ins),exact_case_ids=[i['case_id'] for i in ins],
        selected_build_sha256=sha(PACKAGE/'SELECTED-BUILD.json'),inputs_path=str(inp),inputs_sha256=sha(inp),
        predictions_path=str(PACKAGE/'chief-audit-v01/RESULTS.jsonl'),predictions_sha256=sha(PACKAGE/'chief-audit-v01/RESULTS.jsonl'),
        references_contact=False,qualification_inferences=1,procedural_shared_user_isolation=True))
    print('Committed',sha(PACKAGE/'PREDICTION-COMMIT.json'),flush=True)
def replay(inp):
    frozen();c=read(PACKAGE/'PREDICTION-COMMIT.json');assert sha(inp)==c['inputs_sha256']
    infer(inp,'chief-integrity-replay-v01','learned-first',None,retain=True)
    equal=sha(PACKAGE/'chief-integrity-replay-v01/RESULTS.jsonl')==c['predictions_sha256']
    write(PACKAGE/'INTEGRITY-REPLAY.json',dict(status='PASS' if equal else 'FAIL',fresh_process=True,replay_count=1,
        original_sha256=c['predictions_sha256'],replay_sha256=sha(PACKAGE/'chief-integrity-replay-v01/RESULTS.jsonl'),no_repairs_or_selection=True))
    assert equal,'REPLAY_MISMATCH'
if __name__=='__main__':
    p=argparse.ArgumentParser();p.add_argument('mode',choices=['freeze','qualify','replay','score']);p.add_argument('inputs',nargs='?');p.add_argument('--references');a=p.parse_args()
    if a.mode=='freeze':freeze()
    elif a.mode=='qualify':qualify(Path(a.inputs))
    elif a.mode=='replay':replay(Path(a.inputs))
    else:
        frozen();call('evaluate','score',Path(a.inputs),Path(a.references),PACKAGE/'chief-audit-v01')
        from diagnostic import routing_score
        shutil.copy2(a.references,PACKAGE/'chief-audit-v01/REFERENCES.jsonl');routing_score(PACKAGE/'chief-audit-v01')
