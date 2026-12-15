"""Joint, one-to-one acquisition accounting. No action labels or target repair."""
from collections import Counter
from common import digest
from semantic import validate_graph,meaning,InvalidGraph

COORDINATES=('relation','arguments','polarity','knowledge','scope','time','speech','modality','value')

def counts(expected,predicted):
    a=Counter(expected);b=Counter(predicted);tp=sum((a&b).values())
    n=sum(a.values());m=sum(b.values())
    return dict(correct=tp,expected=n,extracted=m,missed=n-tp,incorrect=m-tp,
        recall=tp/n if n else None,precision=tp/m if m else None,
        f1=2*tp/(n+m) if n+m else None)

def case(row,reference,prediction):
    # Reference errors are fatal, never silently scored as model failures.
    validate_graph(row,reference)
    invalid=None
    try:validate_graph(row,prediction)
    except (InvalidGraph,KeyError,TypeError,ValueError) as e:invalid=str(e)
    truth=reference['claims'];proposed=prediction['claims'] if invalid is None else []
    joint=counts(map(meaning,truth),map(meaning,proposed))
    exact=invalid is None and joint['missed']==0 and joint['incorrect']==0
    # Coordinate marginals are diagnostic, not joint-semantic correctness.
    coordinates={k:counts((digest(c[k]) for c in truth),(digest(c[k]) for c in proposed)) for k in COORDINATES}
    evidence=counts((digest((meaning(c),c['evidence_intervals'])) for c in truth),
                    (digest((meaning(c),c['evidence_intervals'])) for c in proposed))
    def constituent_keys(g):
        byid={c['id']:c for c in g['claims']}
        return [digest(dict(span=r['span'],status=r['status'],reason=r['reason'],
            meanings=sorted(meaning(byid[i]) for i in r['claim_ids']))) for r in g['constituents']]
    constituent=counts(constituent_keys(reference),constituent_keys(prediction) if invalid is None else [])
    # Confusions only after the OTHER coordinates jointly match. No cross-conjunct
    # Cartesian products that blame correctly extracted neighboring predicates.
    confusions=[];remaining=list(proposed);unmatched_truth=[]
    for t in truth:
        full=next((i for i,p in enumerate(remaining) if meaning(t)==meaning(p)),None)
        if full is not None:remaining.pop(full)
        else:unmatched_truth.append(t)
    for t in unmatched_truth:
        key=lambda c:digest({k:c[k] for k in COORDINATES if k!='relation'})
        candidates=[(i,p) for i,p in enumerate(remaining) if key(p)==key(t) and p['relation']!=t['relation']]
        if len(candidates)==1:
            i,p=candidates[0];remaining.pop(i)
            confusions.append(dict(expected=t['relation'],predicted=p['relation'],arguments=t['arguments']))
    return dict(id=row['id'],joint=joint,coordinates=coordinates,meaning_exact=exact,
        evidence=evidence,constituents=constituent,graph_exact=exact and evidence['missed']==0 and evidence['incorrect']==0 and constituent['missed']==0 and constituent['incorrect']==0,
        invalid_prediction=invalid,predicate_confusions=confusions,
        refusal_is_acquisition_success=False)

def aggregate(records):
    records=list(records);n=len(records)
    totals={k:sum(r['joint'][k] for r in records) for k in ('correct','expected','extracted','missed','incorrect')}
    t=totals
    totals.update(recall=t['correct']/t['expected'] if t['expected'] else None,
        precision=t['correct']/t['extracted'] if t['extracted'] else None,
        f1=2*t['correct']/(t['expected']+t['extracted']) if t['expected']+t['extracted'] else None)
    return dict(cases=n,joint=totals,meaning_exact_cases=sum(r['meaning_exact'] for r in records),
        graph_exact_cases=sum(r['graph_exact'] for r in records),
        invalid_cases=sum(r['invalid_prediction'] is not None for r in records),
        cases_are_not_iid=True,precision_without_recall_is_not_coverage=True)

def pair(rows,references,predictions,referent_map):
    """Teacher-side explicit referent correspondence; no action-answer alignment.

    Every measured coordinate exists in the ABI. An invariant must be preserved,
    not merely ignored when a purported mutation fails to appear.
    """
    if len(rows)!=2 or len(references)!=2 or len(predictions)!=2:raise ValueError('PAIR_CARDINALITY')
    entities=[{e['id']:e['type'] for e in r['entities']} for r in rows]
    if set(referent_map)!=set(entities[1]) or set(referent_map.values())!=set(entities[0]) or len(set(referent_map.values()))!=len(referent_map):raise ValueError('PAIR_REFERENT_BIJECTION')
    if any(entities[1][b]!=entities[0][a] for b,a in referent_map.items()):raise ValueError('PAIR_REFERENT_TYPE')
    scored=[case(r,g,p) for r,g,p in zip(rows,references,predictions)]
    def signature(g,k,index):
        result=[]
        for c in g['claims']:
            v=c[k]
            if k=='arguments' and index==1:v={role:referent_map[entity] for role,entity in v.items()}
            result.append(digest(v))
        return Counter(result)
    fields={}
    valid=all(s['invalid_prediction'] is None for s in scored)
    for k in COORDINATES:
        a,b=(signature(g,k,i) for i,g in enumerate(references))
        required='INVARIANT' if a==b else 'CHANGE'
        actual=None
        if valid:
            x,y=(signature(g,k,i) for i,g in enumerate(predictions))
            actual='INVARIANT' if x==y else 'CHANGE'
        fields[k]=dict(required=required,observed=actual,correct=required==actual)
    both=all(s['meaning_exact'] for s in scored)
    strict=all(s['graph_exact'] for s in scored)
    def canonical(c,index):
        fields={k:c[k] for k in COORDINATES}
        if index==1:fields['arguments']={role:referent_map[e] for role,e in c['arguments'].items()}
        return fields
    def joints(g,index):
        result=[]
        for c in g['claims']:
            result.append(digest(canonical(c,index)))
        return Counter(result)
    def envelope(g,index):
        claims={c['id']:digest(canonical(c,index)) for c in g['claims']}
        evidence=[digest(dict(meaning=claims[c['id']],intervals=c['evidence_intervals'])) for c in g['claims']]
        constituents=[digest(dict(span=r['span'],status=r['status'],reason=r['reason'],
            claims=sorted(claims[cid] for cid in r['claim_ids']))) for r in g['constituents']]
        return Counter(evidence+constituents+[digest(g['acquisition_status'])])
    def delta(a,b):return dict(removed=dict(sorted((a-b).items())),added=dict(sorted((b-a).items())))
    expected_delta=delta(joints(references[0],0),joints(references[1],1))
    predicted_delta=delta(joints(predictions[0],0),joints(predictions[1],1)) if valid else None
    expected_envelope=delta(envelope(references[0],0),envelope(references[1],1))
    predicted_envelope=delta(envelope(predictions[0],0),envelope(predictions[1],1)) if valid else None
    expected_joint_change=joints(references[0],0)!=joints(references[1],1)
    predicted_joint_change=(joints(predictions[0],0)!=joints(predictions[1],1)) if valid else None
    return dict(ids=[r['id'] for r in rows],both_meanings_exact=both,coordinates=fields,
        coordinate_marginals_are_diagnostic_not_claim_correspondence=True,
        joint_delta=dict(required=expected_delta,observed=predicted_delta,correct=expected_delta==predicted_delta),
        evidence_constituent_delta=dict(required=expected_envelope,observed=predicted_envelope,correct=expected_envelope==predicted_envelope),
        both_graphs_evidence_constituents_exact=strict,
        joint_claim_change=dict(required=expected_joint_change,observed=predicted_joint_change,
            correct=expected_joint_change==predicted_joint_change),
        changed_coordinates_correct=all(v['correct'] for v in fields.values() if v['required']=='CHANGE'),
        invariant_coordinates_correct=all(v['correct'] for v in fields.values() if v['required']=='INVARIANT'),
        pair_exact=strict and expected_delta==predicted_delta and expected_envelope==predicted_envelope,
        action_change_not_assumed=True)
