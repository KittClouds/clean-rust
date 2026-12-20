"""Freeze engineering choices, all-row audit commit, exact fresh-process replay."""
from common import *
from bridge import preserve
from run import execute,PROVIDERS
def freeze():
    development=PACKAGE/'development-v03';selection={}
    for p in PROVIDERS:
        a=read(development/p/'ATOMIC-METRICS.json')['slices'].get('selection',{})
        f=read(development/p/'FRAME-METRICS.json')['slices'].get('selection',{})
        selection[p]=dict(atomic=a,frames=f)
    eligible=[p for p in PROVIDERS if selection[p]['frames'].get('wrong_ACT',0)==0]
    selected=max(eligible,key=lambda p:(selection[p]['frames'].get('operational_exact',0),selection[p]['atomic'].get('joint_true_positive',0)))
    predecessor=read(V07/'SELECTED-BUILD.json')
    sources={str(p.relative_to(SOURCE)):sha(p) for p in SOURCE.rglob('*') if p.is_file() and 'bin' not in p.relative_to(SOURCE).parts and p.suffix in ('.py','.rs','.toml','.lock','.md') and p.name not in ('closeout.py','README.md','REPORT.md')}
    write(PACKAGE/'SELECTED-BUILD.json',dict(identity=PACKAGE.name,sources=sources,
        scanner_sha256=sha(SCANNER),corpus={str(p.relative_to(PACKAGE)):sha(p) for p in (PACKAGE/'corpus').rglob('*') if p.is_file()},
        model_and_runtime=predecessor,predecessor_seal_sha256=sha(V07/'SEALED.json'),
        selection=selection,recommended_frame_provider=selected,recommended_atomic_provider='legacy',
        selection_rule='Among zero-wrong-ACT selection procedures, maximize exact operational frames, then exact atomic acquisition; no audit selection',
        source_selection_fixture=True,not_independent_fresh_language=True,backbone_updates=False,training_updates=0,
        NLI_threshold=.90,NLI_margin=.20,providers=list(PROVIDERS),post_audit_repairs=False,ancestry=preserve()))
    print(dict(selected=selected,selected_build_sha256=sha(PACKAGE/'SELECTED-BUILD.json')),flush=True)
def frozen():
    s=read(PACKAGE/'SELECTED-BUILD.json')
    for p,h in s['sources'].items():assert sha(SOURCE/p)==h,p
    for p,h in s['corpus'].items():assert sha(PACKAGE/p)==h,p
    assert sha(SCANNER)==s['scanner_sha256']
    assert sha(V07/'SEALED.json')==s['predecessor_seal_sha256']
    for p,h in {**s['model_and_runtime']['models'],**s['model_and_runtime']['binaries']}.items():assert sha(p)==h,p
    for p,h in s['model_and_runtime']['runtime']['onnxruntime_native_sha256'].items():assert sha(p)==h,p
    import platform,numpy,onnxruntime,tokenizers
    runtime=s['model_and_runtime']['runtime']
    assert (platform.python_version(),numpy.__version__,onnxruntime.__version__,tokenizers.__version__)==tuple(runtime[k] for k in ('python','numpy','onnxruntime','tokenizers'))
    return s
def audit():
    frozen();execute('audit-v01',['audit']);frozen()
def replay():
    frozen();original=read(PACKAGE/'audit-v01/PREDICTION-COMMIT.json')
    execute('audit-replay-v01',['audit']);again=read(PACKAGE/'audit-replay-v01/PREDICTION-COMMIT.json')
    passed=original['output_hashes']==again['output_hashes']
    write(PACKAGE/'INTEGRITY-REPLAY.json',dict(status='PASS' if passed else 'FAIL',fresh_process=True,
        comparison='All six providers, atomic/contrast/complete-frame outputs, exact bytes',
        original=original['output_hashes'],replay=again['output_hashes'],post_audit_repairs=False))
    assert passed,'BYTE_REPLAY_MISMATCH'
if __name__=='__main__':{'freeze':freeze,'audit':audit,'replay':replay}[sys.argv[1]]()
