"""Frozen-score descriptive denominators, binding contrasts, annotation limits."""
from collections import Counter,defaultdict
from common import *
from acquire import symbols,FIELDS
def summarize():
    root=PACKAGE/'audit-v01';result={}
    refs={r['id']:r for r in lines(PACKAGE/'corpus/ATOMIC-REFERENCES.jsonl')}
    corpus=list(lines(PACKAGE/'corpus/ATOMIC-INPUTS.jsonl'));audit={r['id']:r for r in lines(root/'ATOMIC-INPUTS.jsonl')}
    patterns=defaultdict(set)
    for r in corpus:
        try:norm,ids,names=symbols(r['schema'],r['text']);patterns[r['partition']].add(norm.casefold())
        except Exception:continue
    selection=read(PACKAGE/'SELECTED-BUILD.json')
    for p in selection['providers']:
        metrics=read(root/p/'ATOMIC-METRICS.json');frames=read(root/p/'FRAME-METRICS.json');contrasts=read(root/p/'CONTRAST-METRICS.json')
        confusions=Counter();failure_props=Counter();grouped=defaultdict(list)
        for got in lines(root/p/'ATOMIC-RESULTS.jsonl'):
            r=audit[got['id']];wanted=refs[got['id']]['propositions'][0];ps=got['propositions']
            if not ps:failure_props[wanted['predicate']]+=1
            for pred in ps:
                if pred['predicate']!=wanted['predicate']:confusions[(wanted['predicate'],pred['predicate'])]+=1
            grouped[r['family']].append(got['status']=='EXTRACTED' and len(ps)==1 and all(ps[0].get(f)==wanted[f] for f in FIELDS))
        scores={r['id']:r['exact'] for r in lines(root/p/'CONTRAST-SCORES.jsonl')}
        pairs=read(CONTRASTS/'CONTRAST-SPEC.json')['paired']
        result[p]=dict(atomic=metrics['totals'],conditional_precision=metrics['conditional_precision'],acquisition_recall=metrics['acquisition_recall'],
            lane_slices={k:metrics['slices'].get(k,{}) for k in ('planning','policy_tools')},frames=frames['totals'],
            frame_lane_slices={k:frames['slices'].get(k,{}) for k in ('planning','policy_tools')},
            contrasts=contrasts['totals'],contrast_slices={k:contrasts['slices'].get(k,{}) for k in ('binding','composition','policy_distinction','knowledge','source_status','quote')},
            joint_pairs=sum(all(scores[c] for c in pair) for pair in pairs),pairs=len(pairs),
            families=len(grouped),all_atomic_exact_families=sum(all(v) for v in grouped.values()),
            predicate_confusions=[dict(expected=a,predicted=b,count=n) for (a,b),n in confusions.items()],
            never_extracted_by_predicate=dict(failure_props))
    disagreements=sum(r.get('origin_claim',{}).get('subject') not in (None,r['propositions'][0]['subject']) for r in refs.values())
    write(PACKAGE/'MEASURED-SUMMARY.json',dict(providers=result,source_selected_fixture=True,
        no_gold_propositions_or_bindings_supplied=True,not_fresh_language=True,
        normalized_audit_patterns=len(patterns['audit']),normalized_audit_patterns_also_in_fit=len(patterns['audit']&patterns['fit']),
        reference_subject_template_disagreements=disagreements,
        target_rule='New fixture canonicalizes typed predicate/owner from reference slot/value plus public ABI; original references unchanged',
        source_status_supplied_not_learned=True,unknown_is_a_value_choice_not_false=True,
        TP='Inspected BANK-v3 tensor memory implementation: expects already typed facts and action roles, not raw text. No weights loaded/adapted; no training justified here.',
        R_GCN='deferred'))
    print({p:dict(atomic=v['atomic']['exact'],expected=v['atomic']['expected_propositions'],frames=v['frames']['operational_exact'],contrasts=v['contrasts']['exact']) for p,v in result.items()},flush=True)
if __name__=='__main__':summarize()
