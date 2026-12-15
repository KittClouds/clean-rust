"""Batch source-selected acquisition, retained native spools, exact engine."""
import argparse,subprocess,time
from copy import deepcopy
from common import *
from acquire import extract
from compose import composed,frame
from bridge import old,OLD,b
PROVIDERS=('legacy','leaf','nli-unique','nli-joint','hybrid','stacked')
def integrate(compiled,root):
    # Reuse sealed wrapper validation/multi-unknown handling, not its NL parser.
    it=iter(compiled);root.mkdir()
    with b.LOCK:
        previous=OLD['wrapper'].compile_input
        OLD['wrapper'].compile_input=lambda env:next(it)
        try:results=old('wrapper','integrate',[{} for r in compiled],root,False)
        finally:OLD['wrapper'].compile_input=previous
    for r in results:
        if r['decision_result'] is not None:r['authority']='SOURCE_SELECTED_PROPOSITIONS_SCHEMA_VALIDATED_EXACT_ENGINE_CONDITIONAL'
        r['semantic_fidelity_is_not_certified_by_schema']=True
    return results

def scanner(rows,root):
    jsonl(root/'SCAN-INPUTS.jsonl',(dict(id=r['id'],text=r['text'],schema=r['schema']) for r in rows))
    start=time.perf_counter();p=subprocess.run([str(SCANNER),str(root/'SCAN-INPUTS.jsonl'),str(root/'SCAN-OUTPUTS.jsonl')],capture_output=True,text=True)
    write(root/'SCANNER.json',dict(seconds=time.perf_counter()-start,exit_code=p.returncode,stderr=p.stderr,binary_sha256=sha(SCANNER)))
    if p.returncode:raise RuntimeError('NATIVE_SCANNER_FAILED:'+p.stderr)
    result=list(lines(root/'SCAN-OUTPUTS.jsonl'));assert [r['id'] for r in result]==[r['id'] for r in rows]
    return {r['id']:r for r in result}

def execute(destination,partitions,limit=None,providers=PROVIDERS):
    root=PACKAGE/destination;root.mkdir(parents=True,exist_ok=False)
    hashes={p.name:sha(p) for p in SOURCE.glob('*.py')}
    snapshot=root/'source-at-start';snapshot.mkdir()
    import shutil
    for n,h in hashes.items():shutil.copy2(SOURCE/n,snapshot/n)
    atoms=[r for r in lines(PACKAGE/'corpus/ATOMIC-INPUTS.jsonl') if r['partition'] in partitions]
    frames=[r for r in lines(PACKAGE/'corpus/FRAME-INPUTS.jsonl') if r['partition'] in partitions]
    contrasts=list(lines(CONTRASTS/'CONTRAST-INPUTS.jsonl')) if 'audit' in partitions else []
    if limit:
        atoms=[r for lane in ('planning','policy_tools') for r in [a for a in atoms if a['lane']==lane][:limit]]
        frames=[r for lane in ('planning','policy_tools') for r in [a for a in frames if a['lane']==lane][:max(1,limit//8)]]
    if 'fit' in partitions:frames.extend(lines(PACKAGE/'corpus/SMOKE-FRAME-INPUTS.jsonl'))
    jsonl(root/'ATOMIC-INPUTS.jsonl',atoms);jsonl(root/'FRAME-INPUTS.jsonl',frames);jsonl(root/'CONTRAST-INPUTS.jsonl',contrasts)
    blocks=[dict(id=r['id']+':block:'+str(i),schema=r['schema'],**v) for r in frames for i,v in enumerate(r['blocks'])]
    scans=scanner(atoms+contrasts+blocks,root);start=time.perf_counter()
    for provider in providers:
        out=root/provider;out.mkdir();ar=[];cr=[];fr=[];tick=time.perf_counter()
        for i,r in enumerate(atoms):
            ar.append(dict(id=r['id'],**extract(dict(r,scan=scans[r['id']]),provider)))
            if i%250==0:print(dict(provider=provider,atomic_progress=i,total=len(atoms)),flush=True)
        for r in contrasts:cr.append(dict(id=r['id'],**composed(dict(r,scan=scans[r['id']]),provider)))
        for i,r in enumerate(frames):
            fr.append(dict(id=r['id'],**frame(r,provider,scans)))
            if i%50==0:print(dict(provider=provider,frame_progress=i,total=len(frames)),flush=True)
        jsonl(out/'ATOMIC-RESULTS.jsonl',ar);jsonl(out/'CONTRAST-RESULTS.jsonl',cr)
        compiled=[dict(interpretation_status=r['status'],execution_status='PENDING_TYPED_VALIDATION' if r['typed_frame'] else 'BLOCKED',
            typed_frame=r['typed_frame'],issues=r['issues'],epistemics=r.get('epistemics'),semantic_ir={}) for r in fr]
        operational=integrate(compiled,out/'operational')
        jsonl(out/'FRAME-RESULTS.jsonl',(dict(id=r['id'],**o,block_results=r['blocks']) for r,o in zip(fr,operational)))
        write(out/'COST.json',dict(seconds=time.perf_counter()-tick,atomic=len(atoms),frames=len(frames),contrasts=len(contrasts),GPU_used=False))
    write(root/'PREDICTION-COMMIT.json',dict(providers=list(providers),partitions=list(partitions),
        output_hashes={str(p.relative_to(root)):sha(p) for p in root.rglob('*RESULTS.jsonl')},
        references_loaded_by_inference=False,source_selection_supplied=True,seconds=time.perf_counter()-start,
        source_hashes_at_start=hashes,sources_unchanged_during_run=all(sha(SOURCE/n)==h for n,h in hashes.items()),
        model=__import__('bridge').call('nli','model').stats()))
    print('COMMITTED',root,flush=True)
if __name__=='__main__':
    p=argparse.ArgumentParser();p.add_argument('destination');p.add_argument('--partitions',nargs='+',default=['fit','selection']);p.add_argument('--limit',type=int);p.add_argument('--providers',nargs='+',default=list(PROVIDERS));a=p.parse_args()
    execute(a.destination,a.partitions,a.limit,a.providers)
