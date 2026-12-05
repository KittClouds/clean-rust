"""Read-only v09 B0/B1 worker; all new artifacts stay under SSA identity."""
import argparse,sys,time
from common import *
from semantic import claim,graph
from development import MAP

def convert(row,view):
    cs=[];unresolved=[]
    for p in view['propositions']:
        relation=MAP.get(p['predicate'],p['predicate']);args=dict(p['arguments'])
        if 'door' in args:args['object']=args.pop('door')
        if 'parcel' in args:args['object']=args.pop('parcel')
        value='movement' if p['predicate']=='MOVEMENT_AUTHORIZED' else None
        knowledge='EXPLICIT_UNKNOWN' if p['knowledge']=='UNKNOWN' else 'KNOWN'
        scope=p['source_scope'];speech=p['speech_role'];timevalue='PAST' if scope=='HISTORICAL' else 'PRESENT'
        for span in p['evidence_intervals']:
            c=claim(relation,args,span,polarity=p['polarity'],knowledge=knowledge,scope=scope,time=timevalue,speech=speech,value=value)
            try:graph(row,[c])
            except (ValueError,KeyError):unresolved.append(dict(span=span,reason='UNRESOLVED_RELATION'))
            else:cs.append(c)
    return graph(row,cs,unresolved)

def run(corpus,destination,qualification=False):
    root=PACKAGE/destination;root.mkdir(parents=True,exist_ok=False);start=time.perf_counter()
    rows=list(lines(PACKAGE/corpus/'INPUTS.jsonl'))
    legacy=SOURCE.parent/'frizz-predicate-v09'
    # Only existing, hash-identical sealed source may participate.
    for p in legacy.glob('*.py'):assert sha(p)==sha(V09/'source'/p.name),p
    sys.path.insert(0,str(legacy))
    from input_adapter import parser_input,provenance,source_carrier
    from native import batch
    from composition import composed
    from semantic_mapping import project as legacy_project
    eligible=[]
    for r in rows:
        if 'operational_context' in r:
            eligible.append(source_carrier(dict(id=r['id'],text=r['text'],schema=r['operational_context']['schema'],
                source_span=r['source_span'],source_status='SOURCE_SELECTED',family='opaque',kind='composition')))
    scans=batch(eligible,root);indexed={r['id']:r for r in eligible};receipts=[]
    for provider,label in (('explicit','B0'),('stacked','B1')):
        predictions=[];raw=[];tick=time.perf_counter()
        for row in rows:
            r=indexed.get(row['id'])
            if r is None:
                got=dict(status='UNSUPPORTED_LEGACY_INPUT_ABI',no_ACT_authority=True)
                g=graph(row,[])
            else:
                got=provenance(r,composed(parser_input(dict(r,scan=scans[r['id']])),provider))
                view=legacy_project(r,got);got['semantic_view']=view;g=convert(row,view)
            raw.append(dict(id=row['id'],**got));predictions.append(g)
        jsonl(root/f'{label}-RAW.jsonl',raw);jsonl(root/f'{label}-PREDICTIONS.jsonl',predictions)
        receipts.append(dict(arm=label,provider=provider,seconds=time.perf_counter()-tick,
            output_sha256=sha(root/f'{label}-PREDICTIONS.jsonl')))
    write(root/'RECEIPT.json',dict(status='PASS',arms=receipts,rows=len(rows),legacy_ABI_eligible=len(eligible),
        absent_legacy_ABI_cases_count_as_misses=True,seconds=time.perf_counter()-start,
        opaque_family_and_kind_not_used_as_labels=True,kind_wrapper_constant='composition',
        legacy_public_schema_required=True,not_input_matched_to_A1_A2=True,
        historical_packages_modified=False,held_evaluation_contact=qualification,execution_authorized=False))
    print('LEGACY_REFERENCES_PASS',flush=True)

if __name__=='__main__':
    p=argparse.ArgumentParser();p.add_argument('corpus');p.add_argument('destination');p.add_argument('--qualification',action='store_true');a=p.parse_args();run(a.corpus,a.destination,a.qualification)
