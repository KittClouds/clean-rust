"""All-procedure inference, input-only, immutable prediction commitment."""
import argparse,time,shutil
from util import *
from native import batch
from composition import composed
from review import PROVIDERS
from ancestor import nli
from input_adapter import parser_input,provenance,source_carrier
from semantic_mapping import project,evidence_valid

def execute(input_path,destination,providers=PROVIDERS):
    root=PACKAGE/destination;root.mkdir(parents=True,exist_ok=False)
    rows=[source_carrier(r) for r in lines(input_path)];assert len({r['id'] for r in rows})==len(rows)
    for r in rows:
        assert not {'frame','propositions','decision','target','slot','value','predicate','interpretation_text','inherited_subject'}&r.keys()
        assert r['source_span']['quote']==r['text'] and r['source_span']['end']-r['source_span']['start']==len(r['text'])
    hashes={p.name:sha(p) for p in SOURCE.glob('*.py')};snapshot=root/'source-at-start';snapshot.mkdir()
    for name in hashes:shutil.copy2(SOURCE/name,snapshot/name)
    shutil.copy2(input_path,root/'INPUTS.jsonl');assert sha(root/'INPUTS.jsonl')==sha(input_path)
    scans=batch(rows,root);tick=time.perf_counter();costs={}
    for provider in providers:
        got=[];start=time.perf_counter()
        for i,r in enumerate(rows):
            result=provenance(r,composed(parser_input(dict(r,scan=scans[r['id']])),provider))
            result['semantic_view']=project(r,result);result['evidence_valid']=evidence_valid(r,result)
            got.append(dict(id=r['id'],**result))
            if i%100==0:print(dict(provider=provider,progress=i,total=len(rows)),flush=True)
        jsonl(root/(provider+'-RESULTS.jsonl'),got);costs[provider]=time.perf_counter()-start
    write(root/'PREDICTION-COMMIT.json',dict(input_path=str(input_path),input_sha256=sha(input_path),ordered_ids=[r['id'] for r in rows],
        cases=len(rows),providers=list(providers),references_loaded=False,GPU_used=False,
        output_hashes={p.name:sha(p) for p in root.glob('*-RESULTS.jsonl')},
        source_at_start=hashes,sources_unchanged_during_run=all(sha(SOURCE/name)==h for name,h in hashes.items()),
        cost_seconds=costs,total_seconds=time.perf_counter()-tick,NLI=nli().stats()))
    print('COMMITTED',root,flush=True)
if __name__=='__main__':
    p=argparse.ArgumentParser();p.add_argument('inputs');p.add_argument('destination');p.add_argument('--providers',nargs='+',default=list(PROVIDERS));a=p.parse_args();execute(a.inputs,a.destination,a.providers)

