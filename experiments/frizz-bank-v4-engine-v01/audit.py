"""Public-only metamorphic checks and corpus-wide authority/structure audit."""
import argparse
import collections
import copy
import itertools
import json
import sys
sys.dont_write_bytecode = True
from qualification import BANK, LANES, PACKAGE, batch, digest, write


def canonical(result):
    result=copy.deepcopy(result)
    order=result['evidence'].pop('producer_order')
    for field in ('grounding','consequences','partial_consequence_cases'):
        if result[field] is not None:
            result[field].sort(key=lambda v:v['candidate_id'])
    for case in result['evidence']['completion_evidence']:
        case['policy_action_values']=sorted(zip(order,case['policy_action_values']))
    return result


def metamorphic(root):
    inputs=[]
    expected=[]
    for lane in LANES:
        directory=BANK/'corpus/DEV'/lane
        with (directory/'inputs.jsonl').open() as public, (PACKAGE/'evaluation-v01/DEV'/lane/'outputs.jsonl').open() as outputs:
            for j in range(8):
                row=json.loads(next(public))
                predicted=json.loads(next(outputs))
                if row['view']!=0:continue
                frame=json.loads(row['input_text'])
                for variant in ('catalogue_reverse','offered_reverse','predicate_order_reverse','opaque_candidate_ids'):
                    f=copy.deepcopy(frame)
                    result=copy.deepcopy(predicted['result'])
                    if variant=='catalogue_reverse':f['actions'].reverse()
                    elif variant=='offered_reverse':f['offered_actions'].reverse()
                    elif variant=='predicate_order_reverse':
                        # Clauses are conjunctions; assignments and scheduled events are NOT reordered.
                        for a in f['actions']:
                            a['preconditions'].reverse();a['permission'].reverse()
                        by_id={a['id']:a for a in frame['actions']}
                        for g in result['grounding']:
                            g['clauses'].reverse();g['permission_clauses'].reverse()
                    else:
                        mapping={a['id']:f'opaque_{i}' for i,a in enumerate(f['actions'])}
                        for a in f['actions']:a['id']=mapping[a['id']]
                        f['offered_actions']=[mapping[k] for k in f['offered_actions']]
                        result['evidence']['producer_order']=[mapping[k] for k in result['evidence']['producer_order']]
                        for field in ('grounding','consequences','partial_consequence_cases'):
                            for candidate in result[field] or []:
                                candidate['candidate_id']=mapping[candidate['candidate_id']]
                                for v in candidate.get('variants',[]):v['candidate_id']=candidate['candidate_id']
                        d=result['decision'];d['optimal_actions']=sorted(mapping[k] for k in d['optimal_actions'])
                        if d['selected_action'] is not None:d['selected_action']=mapping[d['selected_action']]
                        for c in result['evidence']['completion_evidence']:
                            c['optimal_actions']=sorted(mapping[k] for k in c['optimal_actions'])
                    inputs.append(dict(root_id=row['root_id']+':'+variant,view=0,input_text=json.dumps(f,separators=(',',':'))))
                    expected.append((variant,canonical(result)))
    path=root/'metamorphic-inputs.jsonl'
    with path.open('x',encoding='utf-8',newline='\n') as stream:
        for row in inputs:stream.write(json.dumps(row,separators=(',',':'))+'\n')
    out=root/'metamorphic-outputs.jsonl'
    batch(path,out,root/'metamorphic-run.json')
    checks=collections.Counter()
    with out.open() as stream:
        for (variant,expected_result),line in zip(expected,stream,strict=True):
            got=canonical(json.loads(line)['result'])
            assert got==expected_result,(variant,got,expected_result)
            checks[variant]+=1
    return dict(status='PASS',checks=dict(checks),views=len(inputs),public_only=True)


def census(evaluation):
    counts=collections.Counter()
    structure=collections.defaultdict(collections.Counter)
    modes=collections.Counter()
    examples={}
    family_split={}
    comparisons=collections.Counter()
    for out in sorted((PACKAGE/evaluation).glob('*/*/outputs.jsonl')):
        split,lane=out.parent.parent.name,out.parent.name
        metas=[json.loads(v) for v in (BANK/'corpus'/split/lane/'metadata.jsonl').read_text().splitlines()]
        families={m['family_id'] for m in metas}
        for family in families:
            assert family not in family_split,(family,split)
            family_split[family]=split
        with out.open() as stream, (BANK/'corpus'/split/lane/'inputs.jsonl').open() as public:
            for i,(line,input_line) in enumerate(zip(stream,public,strict=True)):
                if i%2:continue
                row=json.loads(line);m=metas[i//2];r=row['result']
                frame=json.loads(json.loads(input_line)['input_text'])
                count=structure[f'{split}/{lane}/{m["observation"]}/slots={m["strata"]["slots"]}/reachable={m["strata"]["reachable_states"]}']
                count['roots']+=1
                counts['roots']+=1
                counts['candidate_roots']+=len(r['grounding'])
                if m['observation']=='full':counts['full_roots']+=1
                else:counts['partial_roots']+=1
                modes[r['decision']['mode']]+=1
                if r['decision']['mode']=='ACT' and len(r['decision']['optimal_actions'])>1:counts['tied_act_roots']+=1
                if m['observation']=='partial' and r['decision']['mode']=='ACT':counts['robust_partial_act_roots']+=1
                assert r['evidence']['source']=='PUBLIC_OBSERVATION_ONLY' and r['evidence']['no_hidden_truth']
                counts['admissible_completion_states']+=len(r['evidence']['completion_evidence'])
                counts['physical_edges_computed']+=r['evidence']['physical_edges']
                counts['max_reachable_states']=max(counts['max_reachable_states'],r['evidence']['reachable_states'])
                counts['max_completion_states']=max(counts['max_completion_states'],len(r['evidence']['completion_evidence']))
                for case in r['evidence']['completion_evidence']:
                    costs=dict(zip(frame['offered_actions'],case['policy_action_values']))
                    available=[v for v in costs.values() if v is not None]
                    for aid in r['decision']['optimal_actions']:
                        assert aid in case['optimal_actions'] and costs[aid] is not None
                        regret=costs[aid]-min(available)
                        counts['max_public_completion_policy_regret']=max(counts['max_public_completion_policy_regret'],regret)
                        assert regret==0
                by_id={a['id']:a for a in frame['actions']}
                if r['consequences'] is not None:
                    counts['full_candidate_consequences']+=len(r['consequences'])
                    for a,b in itertools.combinations(r['consequences'],2):
                        if by_id[a['candidate_id']]['type']==by_id[b['candidate_id']]['type']:
                            comparisons['same_type_pairs']+=1
                        if (by_id[a['candidate_id']]['type']=='WAIT')!=(by_id[b['candidate_id']]['type']=='WAIT'):
                            comparisons['wait_vs_other_pairs']+=1
                    for c in r['consequences']:
                        counts['nonempty_actual_candidates']+=bool(c['actual_effects'])
                        counts['scheduled_change_candidates']+=bool(c['scheduled_effects'])
                        if by_id[c['candidate_id']]['type']=='WAIT':
                            counts['full_wait_candidates']+=1
                            counts['nonempty_wait_candidates']+=bool(c['actual_effects'])
                k=f'{lane}/{m["observation"]}/{r["decision"]["mode"]}'
                if k not in examples:
                    examples[k]=dict(root_id=row['root_id'],family_id=m['family_id'],split=split,lane=lane,
                        observation=m['observation'],decision=r['decision'],completion_count=len(r['evidence']['completion_evidence']),
                        output_file=str(out),view=0)
    counts['families']=len(family_split)
    return dict(counts=dict(counts),policy_mix=dict(modes),comparison_supports=dict(comparisons),
                structure_strata={k:dict(v) for k,v in structure.items()},examples=examples,
                family_disjoint_partitions=True,independence_unit='family, not view or sibling root',
                construction_truth_used_in_inference=False,masked_partial_canonical_labels_scored=False)


if __name__=='__main__':
    p=argparse.ArgumentParser();p.add_argument('--attempt',default='audit-v01');p.add_argument('--evaluation',default='evaluation-v01');args=p.parse_args()
    root=PACKAGE/args.attempt;root.mkdir(parents=True,exist_ok=False)
    result=dict(status='PASS',metamorphic=metamorphic(root),census=census(args.evaluation))
    write(root/'AUDIT.json',result)
    print(json.dumps(dict(audit='PASS',counts=result['census']['counts'],metamorphic=result['metamorphic'])),flush=True)
