"""Opened v04/v05 audits only. Family-disjoint engineering selection manifest."""
from common import *
from ancestor import MODULES
from evaluate import infer,score
def build():
    root=PACKAGE/'opened-corpus-v01';root.mkdir(parents=True)
    ins=[];refs=[]
    for old in (MODULES['common'].V04,V05):
        for i in lines(old/'independent-corpus/inputs.jsonl'):ins.append(i)
        for r in lines(old/'independent-corpus/references.jsonl'):refs.append(r)
    assert len({i['case_id'] for i in ins})==len(ins)
    jsonl(root/'inputs.jsonl',ins);jsonl(root/'references.jsonl',refs)
    partitions={r['case_id']:('selection' if int(hashed(r.get('family',r.get('family_id',r.get('source_world',r['case_id']))))[:8],16)%4==0 else 'development') for r in refs}
    for part in ('development','selection'):
        jsonl(root/(part+'-inputs.jsonl'),[i for i in ins if partitions[i['case_id']]==part])
        jsonl(root/(part+'-references.jsonl'),[r for r in refs if partitions[r['case_id']]==part])
    write(root/'EXPOSURE.json',dict(opened_populations=['v04','v05'],fresh=False,partition_by='stable mechanics-family hash modulo four',
        role_fit='World-independent caption training; some opened caption styles intentionally shared. Selection is family-held-out, not a fresh-language claim.',cases=len(ins),partitions=partitions))
def run(dest,part='all'):
    corpus=PACKAGE/'opened-corpus-v01';inp=corpus/('inputs.jsonl' if part=='all' else part+'-inputs.jsonl');refs=corpus/('references.jsonl' if part=='all' else part+'-references.jsonl')
    root=PACKAGE/dest;infer(inp,root);score(inp,refs,root)
    outputs=list(lines(root/'RESULTS.jsonl'));scores=list(lines(root/'SCORES.jsonl'))
    jsonl(root/'FAILURES.jsonl',(dict(score=s,compiler=o['compiler']) for s,o in zip(scores,outputs) if not (s['operational_correct'] or s['boundary_correct'])))
if __name__=='__main__':
    if sys.argv[1]=='build':build()
    else:run(sys.argv[1],sys.argv[2] if len(sys.argv)>2 else 'all')
