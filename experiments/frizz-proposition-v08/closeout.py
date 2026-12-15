"""Packaging only. Never changes inference, corpus, selection or scoring."""
import datetime,shutil
from collections import Counter,defaultdict
from common import *
from bridge import preserve
from release import frozen

def diagnostics():
    """Descriptive aggregation of already scored/committed cases only."""
    selected=frozen();root=PACKAGE/'audit-v01'
    refs={r['id']:r for r in lines(PACKAGE/'corpus/FRAME-REFERENCES.jsonl')}
    inputs={r['id']:r for r in lines(root/'FRAME-INPUTS.jsonl')}
    groups={};failures={};examples={}
    for provider in selected['providers']:
        slices=defaultdict(Counter)
        for r in lines(root/provider/'FRAME-SCORES.jsonl'):
            frame=refs[r['id']]['frame']
            full=len(frame['observation'])==len(inputs[r['id']]['schema']['world']['slots']) and all(v is not None for v in frame['observation'].values())
            slices['full' if full else 'partial'].update(r['counts'])
        groups[provider]={k:dict(v) for k,v in slices.items()}
        failures[provider]=dict(Counter(issue for r in lines(root/provider/'FRAME-RESULTS.jsonl') for b in r['block_results'] for issue in b['issues']))
        scores={r['id']:r['exact'] for r in lines(root/provider/'CONTRAST-SCORES.jsonl')}
        examples[provider]=[dict(id=r['id'],status=r['status'],issues=r['issues'],propositions=r['propositions'])
            for r in lines(root/provider/'CONTRAST-RESULTS.jsonl') if not scores[r['id']]]
    quote=next(r for r in lines(CONTRASTS/'CONTRAST-INPUTS.jsonl') if r['id']=='contrast:quote')
    write(PACKAGE/'FAILURE-AND-COVERAGE.json',dict(full_partial=groups,block_failures=failures,
        contrast_failures=examples,quote_control_codepoints=[hex(ord(c)) for c in quote['text'] if ord(c)>127],
        descriptive_only=True,new_inference=False,post_audit_repairs=False))
    print(groups['stacked'],flush=True)

def samples():
    """Public CLI smoke examples from existing controls, not new qualification."""
    frozen();root=PACKAGE/'cli-smoke';root.mkdir(exist_ok=False)
    examples=SOURCE/'examples';examples.mkdir(exist_ok=False)
    rows={r['id']:r for r in lines(CONTRASTS/'CONTRAST-INPUTS.jsonl')}
    for name in ('literal-direct','literal-negative'):
        r=rows['contrast:'+name];p=examples/(name+'.json')
        write(p,{k:r[k] for k in ('schema','text','source_status')})
        out=root/(name+'.json')
        old_run=[PYTHON,'-B',SOURCE/'cli.py','assertion',p,out,'--provider','leaf']
        from bridge import old
        old('engine_io','run',old_run,root/(name+'.RUN.json'))
        assert read(out)['status']=='EXTRACTED'
    for r in lines(PACKAGE/'corpus/SMOKE-FRAME-INPUTS.jsonl'):
        lane=r['lane'];p=examples/(lane+'-frame.json');out=root/(lane+'-frame.json')
        write(p,{k:r[k] for k in ('schema','blocks')})
        old('engine_io','run',[PYTHON,'-B',SOURCE/'cli.py','frame',p,out,'--provider','leaf'],root/(lane+'.RUN.json'))
        assert read(out)['compiler']['interpretation_status']=='INTERPRETATION_VALID'
        assert read(out)['tool_execution_performed'] is False
    write(root/'CHECKS.json',dict(status='PASS',assertion_smokes=2,frame_smokes=2,
        provider='leaf',canonical_controls_only=True,not_unfamiliar_language=True))

def checks():
    selected=frozen();root=PACKAGE/'closeout';root.mkdir(exist_ok=False)
    units=read(PACKAGE/'units-selected-v01/CHECKS.json')
    assert units['status']=='PASS' and units['python_tests']==17 and units['rust_tests']==3
    assert read(PACKAGE/'cli-smoke/CHECKS.json')['status']=='PASS'
    typed=read(PACKAGE/'typed-v01/REGRESSION.json')
    assert typed['status']=='PASS' and typed['views']==71680
    replay=read(PACKAGE/'INTEGRITY-REPLAY.json')
    assert replay['status']=='PASS' and replay['fresh_process']
    commit=read(PACKAGE/'audit-v01/PREDICTION-COMMIT.json')
    assert commit['sources_unchanged_during_run'] and not commit['references_loaded_by_inference']
    assert len(commit['output_hashes'])==18
    for path,h in commit['output_hashes'].items():
        assert sha(PACKAGE/'audit-v01'/path)==sha(PACKAGE/'audit-replay-v01'/path)==h
    assert len(list(lines(PACKAGE/'audit-v01/ATOMIC-INPUTS.jsonl')))==330
    assert len(list(lines(PACKAGE/'audit-v01/FRAME-INPUTS.jsonl')))==61
    assert len(list(lines(PACKAGE/'audit-v01/CONTRAST-INPUTS.jsonl')))==29
    summary=read(PACKAGE/'MEASURED-SUMMARY.json')
    assert set(summary['providers'])==set(selected['providers'])
    ancestors=preserve();assert ancestors==selected['ancestry']
    write(root/'CHECKS.json',dict(status='PASS',selected_build_sha256=sha(PACKAGE/'SELECTED-BUILD.json'),
        tests=units,typed_views=71680,atomic_cases=330,frames=61,self_authored_controls=29,
        exact_output_replays=18,training_updates=0,post_audit_repairs=0,
        source_selected_fixture=True,qualified_general_language_interface=False,
        protected_evaluation_contact=False,GPU_used=False,ancestors=ancestors))
    print('CLOSEOUT_CHECKS_PASS',flush=True)

def seal():
    selected=frozen();assert read(PACKAGE/'closeout/CHECKS.json')['status']=='PASS'
    assert (SOURCE/'REPORT.md').is_file()
    snapshot=PACKAGE/'source';snapshot.mkdir(exist_ok=False)
    # Explicit allowlist: never recursively follow the C-to-D serving junction.
    for p in sorted(SOURCE.iterdir()):
        if p.is_file() and p.suffix in ('.py','.md'):shutil.copy2(p,snapshot/p.name)
    for p in sorted((SOURCE/'scanner').rglob('*')):
        if p.is_file() and p.suffix in ('.rs','.toml','.lock'):
            dst=snapshot/p.relative_to(SOURCE);dst.parent.mkdir(parents=True,exist_ok=True);shutil.copy2(p,dst)
    shutil.copytree(SOURCE/'examples',snapshot/'examples')
    (snapshot/'bin').mkdir();shutil.copy2(SCANNER,snapshot/'bin/frizz-v08-scan.exe')
    assert sha(snapshot/'bin/frizz-v08-scan.exe')==selected['scanner_sha256']
    for path,h in selected['sources'].items():assert sha(snapshot/path)==h
    for n in ('README.md','REPORT.md'):shutil.copy2(SOURCE/n,PACKAGE/n)
    members=[dict(path=p.relative_to(PACKAGE).as_posix(),bytes=p.stat().st_size,sha256=sha(p))
        for p in sorted(PACKAGE.rglob('*')) if p.is_file()]
    write(PACKAGE/'SEALED.json',dict(identity=PACKAGE.name,status='SEALED_BOUNDED_ACQUISITION_DIAGNOSTIC',
        sealed_at=datetime.datetime.now(datetime.timezone.utc).isoformat(),root_sha256=digest(members),members=members,
        selected_build_sha256=sha(PACKAGE/'SELECTED-BUILD.json'),
        source_selected_fixture=True,not_independent_fresh_language=True,
        qualified_general_language_interface=False,protected_evaluation_contact=False,
        post_audit_repairs=0,training_updates=0,GPU_used=False))
    print(dict(members=len(members),seal_sha256=sha(PACKAGE/'SEALED.json'),root_sha256=digest(members)),flush=True)

def verify():
    s=read(PACKAGE/'SEALED.json');assert digest(s['members'])==s['root_sha256']
    for r in s['members']:
        p=PACKAGE/r['path'];assert p.stat().st_size==r['bytes'] and sha(p)==r['sha256'],p
    actual={p.relative_to(PACKAGE).as_posix() for p in PACKAGE.rglob('*') if p.is_file() and p!=PACKAGE/'SEALED.json'}
    assert actual=={r['path'] for r in s['members']}
    selected=frozen();ancestors=preserve();assert ancestors==selected['ancestry']
    write(PACKAGE.with_name(PACKAGE.name+'.VERIFIED.json'),dict(status='PASS',fresh_process=True,
        members=len(s['members']),seal_sha256=sha(PACKAGE/'SEALED.json'),root_sha256=s['root_sha256'],ancestors=ancestors))
    print('FRESH_PROCESS_SEAL_VERIFIED',flush=True)

if __name__=='__main__':{'diagnostics':diagnostics,'samples':samples,'checks':checks,'seal':seal,'verify':verify}[sys.argv[1]]()
