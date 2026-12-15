"""Atomic interface fidelity and final configuration receipts, derived from saved runs."""
import collections
import sys
sys.dont_write_bytecode=True
from common import PACKAGE,SOURCE,read,write,loads,sha
from qualify import corpus
from schema import MAPS

def run():
    inputs,refs=corpus();results=[loads(l) for l in (PACKAGE/'nl-final-v04/RESULTS.jsonl').read_text().splitlines()]
    counts=collections.Counter();predicates=collections.defaultdict(collections.Counter)
    for inp,ref,result in zip(inputs,refs,results):
        if ref['frame'] is None:continue
        frame=ref['frame'];schema=inp['envelope']['schema'];metadata=result['compiler']['metadata']
        by_slot={a['slot']:a for a in metadata['assertions']}
        for item in ref['ledger']:
            slot=frame['slots'][item['slot']];predicate,kind=MAPS[frame['lane']][slot]
            a=by_slot[item['slot']]
            owner=schema['primary_agent'] if kind=='agent' else next(e['id'] for e in schema['entities'] if e['type']==kind)
            good=a['predicate']==predicate and a['subject']==owner and a['value']==item['value'] and a['knowledge']==item['knowledge'] and a['complete']==(item['value'] is not None)
            counts['assertions']+=1;counts['assertions_exact']+=good
            predicates[predicate]['support']+=1;predicates[predicate]['exact']+=good
            assert good
            if a['value'] is None:counts['explicit_unknown']+=1
            elif a['value']==0:counts['known_zero']+=1
        candidates={c['id']:c for c in schema['candidates']}
        for binding in metadata['candidates']:
            c=candidates[binding['candidate_id']];good=binding['type']==c['type'] and binding['roles']==c['roles']
            counts['candidate_bindings']+=1;counts['candidate_bindings_exact']+=good;assert good
        counts['goal_clauses']+=len(frame['goal']);counts['omitted_slots']+=len(metadata['omitted_slots'])
    write(PACKAGE/'INTERFACE-FIDELITY.json',dict(status='PASS',counts=dict(counts),predicates={k:dict(v) for k,v in predicates.items()},
        input_source='public-only corpus-v02',reference='literal ledgers and declared entity/candidate roles, not model outputs',
        limitation='Independent literal/binding checks within a synthetic controlled language, not natural-language population evidence'))
    write(PACKAGE/'BEST-KNOWN-v03.json',dict(status='QUALIFIED_CONTROLLED_LANGUAGE',lanes=['planning','policy_tools'],
        source_hashes={p.name:sha(p) for p in sorted(SOURCE.glob('*.py'))},engine_sha256=read(PACKAGE/'nl-final-v04/EVALUATION.json')['engine_sha256'],
        validator_sha256=read(PACKAGE/'VALIDATOR-v02.json')['sha256'],configuration='deterministic controlled-English + typed Rust validation + sealed exact engine',
        model_route=False,model_training=False,evaluation='nl-final-v04/EVALUATION.json',replay='nl-replay-v04/RESULTS.jsonl',
        receipts='final-checks-v03',performance='performance-v02',coverage='everyday-coverage-v01'))
    print(dict(counts),flush=True)

if __name__=='__main__':run()
