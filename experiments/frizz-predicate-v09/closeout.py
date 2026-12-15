"""Packaging and descriptive evidence only; no inference or scoring repairs."""
import datetime,shutil
from collections import Counter
from util import *
from release import frozen
from ancestor import preserve,old

def samples():
    frozen();root=PACKAGE/'cli-smoke';root.mkdir(exist_ok=False)
    examples=SOURCE/'examples';examples.mkdir(exist_ok=False)
    rows={r['id']:r for r in lines(PACKAGE/'development-corpus-v02/INPUTS.jsonl')}
    names={'consent-unknown':'EXTRACTED','verified-identity':'EXTRACTED',
        'ownership':'UNSUPPORTED_INPUT','unsupported-conjunct':'UNSUPPORTED_INPUT','menu':'EXTRACTED'}
    for name,status in names.items():
        row=rows['v09-dev:'+name];p=examples/(name+'.json');out=root/(name+'.json')
        write(p,{k:row[k] for k in ('schema','text','source_status','kind')})
        old('engine_io','run',[PYTHON,'-B',SOURCE/'cli.py','compile',p,out,'--provider','explicit'],root/(name+'.RUN.json'))
        got=read(out);assert got['status']==status and not got['tool_execution_performed']
    write(root/'CHECKS.json',dict(status='PASS',cases=len(names),provider='explicit',
        controls_only=True,not_independent_qualification=True))

def diagnostics():
    frozen();root=PACKAGE/'independent-v01';summary=read(root/'SUMMARY.json');inputs={r['id']:r for r in lines(root/'INPUTS.jsonl')}
    providers={}
    for provider in summary['providers']:
        outputs={r['id']:r for r in lines(root/(provider+'-RESULTS.jsonl'))}
        scores={r['id']:r for r in lines(root/(provider+'-SCORES.jsonl'))}
        failures=Counter();examples=[]
        for id,got in outputs.items():
            if not scores[id]['exact']:
                failures.update(got['issues']);r=inputs[id]
                if len(examples)<12:examples.append(dict(id=id,text=r['text'],source_status=r['source_status'],
                    status=got['status'],issues=got['issues'],propositions=got['propositions']))
        providers[provider]=dict(failure_reasons=dict(failures),failure_examples=examples)
    write(PACKAGE/'FAILURE-AND-COVERAGE.json',dict(providers=providers,descriptive_only=True,
        new_inference=False,post_input_repairs=False,summary_sha256=sha(root/'SUMMARY.json')))

def checks():
    selected=frozen();root=PACKAGE/'closeout';root.mkdir(exist_ok=False)
    units=read(PACKAGE/'units-selected-v02/CHECKS.json');typed=read(PACKAGE/'typed-selected-v01/REGRESSION.json')
    assert units['status']=='PASS' and units['python_tests']>=25 and units['rust_tests']==4
    assert typed['status']=='PASS' and typed['views']==71680
    assert read(PACKAGE/'cli-smoke/CHECKS.json')['status']=='PASS'
    replay=read(PACKAGE/'INTEGRITY-REPLAY.json');assert replay['status']=='PASS' and replay['fresh_process']
    commit=read(PACKAGE/'independent-v01/PREDICTION-COMMIT.json')
    assert commit['sources_unchanged_during_run'] and not commit['references_loaded']
    assert set(commit['providers'])==set(selected['providers']) and len(commit['output_hashes'])==6
    for name,h in commit['output_hashes'].items():
        assert sha(PACKAGE/'independent-v01'/name)==sha(PACKAGE/'independent-replay-v01'/name)==h
    summary=read(PACKAGE/'independent-v01/SUMMARY.json');assert summary['independent_agent_adjudication']
    ancestors=preserve();assert ancestors==selected['ancestry']
    write(root/'CHECKS.json',dict(status='PASS',selected_build_sha256=sha(SELECTED),
        tests=units,typed_views=71680,independent_cases=commit['cases'],exact_output_replays=6,
        independent_agent_not_human=True,training_updates=0,post_input_repairs=0,GPU_used=False,
        source_selected_fixture=True,qualified_general_language_interface=False,no_ACT_authority=True,
        protected_evaluation_contact=False,ancestors=ancestors))
    print('CLOSEOUT_CHECKS_PASS',flush=True)

def seal():
    selected=frozen();assert read(PACKAGE/'closeout/CHECKS.json')['status']=='PASS'
    assert (SOURCE/'REPORT.md').is_file();snapshot=PACKAGE/'source';snapshot.mkdir(exist_ok=False)
    for p in sorted(SOURCE.iterdir()):
        if p.is_file() and p.suffix in ('.py','.md'):shutil.copy2(p,snapshot/p.name)
    for p in sorted((SOURCE/'scanner').rglob('*')):
        if p.is_file() and p.suffix in ('.rs','.toml','.lock'):
            dst=snapshot/p.relative_to(SOURCE);dst.parent.mkdir(parents=True,exist_ok=True);shutil.copy2(p,dst)
    shutil.copytree(SOURCE/'examples',snapshot/'examples')
    (snapshot/'bin').mkdir();shutil.copy2(SCANNER,snapshot/'bin/frizz-v09-scan.exe')
    assert sha(snapshot/'bin/frizz-v09-scan.exe')==selected['scanner_sha256']
    for path,h in selected['sources'].items():assert sha(snapshot/path)==h
    for name in ('README.md','REPORT.md'):shutil.copy2(SOURCE/name,PACKAGE/name)
    members=[dict(path=p.relative_to(PACKAGE).as_posix(),bytes=p.stat().st_size,sha256=sha(p))
        for p in sorted(PACKAGE.rglob('*')) if p.is_file()]
    write(PACKAGE/'SEALED.json',dict(identity=PACKAGE.name,status='SEALED_BOUNDED_PREDICATE_EPISTEMIC_DIAGNOSTIC',
        sealed_at=datetime.datetime.now(datetime.timezone.utc).isoformat(),root_sha256=hashed(members),members=members,
        selected_build_sha256=sha(SELECTED),source_selected_fixture=True,
        independent_agent_not_human=True,qualified_general_language_interface=False,no_ACT_authority=True,
        protected_evaluation_contact=False,post_input_repairs=0,training_updates=0,GPU_used=False))
    print(dict(members=len(members),seal_sha256=sha(PACKAGE/'SEALED.json'),root_sha256=hashed(members)),flush=True)

def verify():
    s=read(PACKAGE/'SEALED.json');assert hashed(s['members'])==s['root_sha256']
    for r in s['members']:
        p=PACKAGE/r['path'];assert p.stat().st_size==r['bytes'] and sha(p)==r['sha256'],p
    actual={p.relative_to(PACKAGE).as_posix() for p in PACKAGE.rglob('*') if p.is_file() and p!=PACKAGE/'SEALED.json'}
    assert actual=={r['path'] for r in s['members']}
    selected=frozen();ancestors=preserve();assert ancestors==selected['ancestry']
    write(PACKAGE.with_name(PACKAGE.name+'.VERIFIED.json'),dict(status='PASS',fresh_process=True,
        members=len(s['members']),seal_sha256=sha(PACKAGE/'SEALED.json'),root_sha256=s['root_sha256'],ancestors=ancestors))
    print('FRESH_PROCESS_SEAL_VERIFIED',flush=True)

if __name__=='__main__':{'samples':samples,'diagnostics':diagnostics,'checks':checks,'seal':seal,'verify':verify}[sys.argv[1]]()
