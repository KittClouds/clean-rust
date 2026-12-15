"""Freeze before independently authored input contact; exact replay only."""
import argparse
from util import *
from ancestor import preserve
from review import PROVIDERS
from run import execute

def freeze(public_readiness):
    public=Path(public_readiness)
    assert public.is_dir() and not any(p.name in ('inputs.jsonl','references.jsonl','groups.jsonl') for p in public.rglob('*')),'Metadata only'
    predecessor=read(V08/'SELECTED-BUILD.json')
    sources={p.relative_to(SOURCE).as_posix():sha(p) for p in SOURCE.rglob('*') if p.is_file() and 'bin' not in p.relative_to(SOURCE).parts
        and p.suffix in ('.py','.rs','.toml','.lock','.md') and p.name not in ('README.md','REPORT.md','closeout.py')}
    original=read(PACKAGE/'SELECTED-BUILD.json')
    for name,h in original['sources'].items():assert sha(PACKAGE/'selected-source-v01'/name)==h,name
    write(SELECTED,dict(identity=PACKAGE.name+'-selected-v02',sources=sources,scanner_sha256=sha(SCANNER),
        pre_contact_transport_repair=True,prior_selected_sha256=sha(PACKAGE/'SELECTED-BUILD.json'),
        prior_selected_source_snapshot='selected-source-v01',prior_fresh_input_exposures=0,prior_qualification_runs=0,
        source_selected=True,no_ACT_authority=True,training_updates=0,GPU_used=False,
        providers=list(PROVIDERS),recommended='reviewed',recommendation_scope='Strict finite semantic gate; not general language qualification',
        procedure='Whole-construction explicit predicate/knowledge certificate; legacy successes reviewed; NLI competitors incl NONE recorded, not truth',
        model_and_runtime=predecessor['model_and_runtime'],predecessor_seal_sha256=sha(V08/'SEALED.json'),
        corpus={p.relative_to(PACKAGE).as_posix():sha(p) for p in (PACKAGE/'development-corpus-v02').rglob('*') if p.is_file()},
        public_readiness={str(p):sha(p) for p in public.rglob('*') if p.is_file()},
        training_before_adjudication=False,independent_agent_not_human=True,post_input_repairs=0,
        inference_limit='One global pass of all six named routes, after explicit input authorization',
        replay_limit='One global hash-preserving fresh-process replay after commitment and explicit authorization',
        qualification_passes=1,integrity_replay_allowance=1,references_contacted=False,ancestry=preserve()))
    print(dict(selected_build_sha256=sha(SELECTED)),flush=True)

def frozen():
    s=read(SELECTED)
    for p,h in s['sources'].items():assert sha(SOURCE/p)==h,p
    for p,h in s['corpus'].items():assert sha(PACKAGE/p)==h,p
    for p,h in s['public_readiness'].items():assert sha(p)==h,p
    assert sha(SCANNER)==s['scanner_sha256'] and sha(V08/'SEALED.json')==s['predecessor_seal_sha256']
    runtime=s['model_and_runtime']
    for p,h in {**runtime['models'],**runtime['binaries'],**runtime['runtime']['onnxruntime_native_sha256']}.items():assert sha(p)==h,p
    import platform,numpy,onnxruntime,tokenizers
    assert (platform.python_version(),numpy.__version__,onnxruntime.__version__,tokenizers.__version__)==tuple(runtime['runtime'][k] for k in ('python','numpy','onnxruntime','tokenizers'))
    return s

def inference(path,destination):
    frozen();execute(path,destination);frozen()

def replay(input_path,original):
    frozen();execute(input_path,'independent-replay-v01');frozen()
    a=read(PACKAGE/original/'PREDICTION-COMMIT.json');b=read(PACKAGE/'independent-replay-v01/PREDICTION-COMMIT.json')
    same=a['output_hashes']==b['output_hashes'] and a['input_sha256']==b['input_sha256']
    write(PACKAGE/'INTEGRITY-REPLAY.json',dict(status='PASS' if same else 'FAIL',fresh_process=True,
        original=a['output_hashes'],replay=b['output_hashes'],inputs_unchanged=a['input_sha256']==b['input_sha256'],
        post_input_repairs=0,replay_count=1))
    assert same,'BYTE_REPLAY_MISMATCH'
    print('REPLAY_PASS',flush=True)

if __name__=='__main__':
    p=argparse.ArgumentParser();p.add_argument('mode',choices=['freeze','inference','replay']);p.add_argument('path');p.add_argument('destination',nargs='?');a=p.parse_args()
    {'freeze':lambda:freeze(a.path),'inference':lambda:inference(a.path,a.destination),'replay':lambda:replay(a.path,a.destination)}[a.mode]()

