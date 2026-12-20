"""All expected propositions are in the denominator, including never extracted."""
from collections import Counter,defaultdict
from common import *
from acquire import key,FIELDS
def acquisition(root,stem):
    inp={r['id']:r for r in lines(root/(stem+'-INPUTS.jsonl'))}
    refs={r['id']:r for r in lines((CONTRASTS if stem=='CONTRAST' else PACKAGE/'corpus')/(stem+'-REFERENCES.jsonl'))}
    totals=Counter();slices=defaultdict(Counter);failures=Counter();rows=[]
    for got in lines(root/stem_provider/(stem+'-RESULTS.jsonl')):
        ref=refs[got['id']];ps=got['propositions'];wanted=ref['propositions'];admitted=got['status']=='EXTRACTED'
        x=set(key(p) for p in ps);y=set(key(p) for p in wanted)
        exact=admitted and x==y if ref['expected_status']=='EXTRACTED' else got['status']==ref['expected_status']
        c=Counter(cases=1,expected_propositions=len(y),extracted_propositions=len(x),joint_true_positive=len(x&y),
            exact=int(exact),admitted=int(admitted),false_admission=int(admitted and ref['expected_status']!='EXTRACTED'),
            incorrect_extraction=int(admitted and x!=y),
            supported_cases=int(ref['expected_status']=='EXTRACTED'),supported_exact=int(exact and ref['expected_status']=='EXTRACTED'))
        for f in FIELDS:
            px={p[f] for p in ps};py={p[f] for p in wanted}
            c[f+'_exact']=int(admitted and px==py)
        # Conditional binding on correctly predicted predicate/value/scope/knowledge.
        for p in ps:
            eligible=[v for v in wanted if all(p[f]==v[f] for f in ('predicate','value','scope','epistemic_status'))]
            if eligible:c['binding_supported']+=1;c['binding_correct']+=int(any(p['subject']==v['subject'] and p['object']==v['object'] for v in eligible))
        totals.update(c);r=inp[got['id']]
        for label in (r['lane'],r['partition'],r.get('source_status',''),r.get('category',''),r['family']):slices[label].update(c)
        failures.update(got['issues']);rows.append(dict(id=got['id'],exact=bool(exact),counts=dict(c)))
    jsonl(root/stem_provider/(stem+'-SCORES.jsonl'),rows)
    write(root/stem_provider/(stem+'-METRICS.json'),dict(totals=dict(totals),slices={k:dict(v) for k,v in slices.items()},failures=dict(failures),
        conditional_precision=totals['joint_true_positive']/max(1,totals['extracted_propositions']),
        acquisition_recall=totals['joint_true_positive']/max(1,totals['expected_propositions']),
        not_fresh_independent_language=True))
    return dict(totals)

def frames(root,provider):
    refs={r['id']:r for r in lines(PACKAGE/'corpus/FRAME-REFERENCES.jsonl')};inp={r['id']:r for r in lines(root/'FRAME-INPUTS.jsonl')}
    refs.update({r['id']:r for r in lines(PACKAGE/'corpus/SMOKE-FRAME-REFERENCES.jsonl')})
    totals=Counter();sl=defaultdict(Counter);rows=[]
    # Exact reference engine is public reference reconciliation, never compiler input.
    from bridge import old,OLD
    ref_root=root/provider/'reference-engine';ref_root.mkdir()
    from run import integrate
    rr=list(lines(root/provider/'FRAME-RESULTS.jsonl'))
    compiled=[dict(interpretation_status='INTERPRETATION_VALID',execution_status='PENDING_TYPED_VALIDATION',typed_frame=refs[r['id']]['frame'],issues=[]) for r in rr]
    reference=integrate(compiled,ref_root/'run')
    for got,target in zip(rr,reference):
        r=inp[got['id']];ref=refs[got['id']];c=got['compiler'];frame=c.get('typed_frame');desired=ref['frame']
        def decision(o):return o['decision_result']['decision'] if o['decision_result'] else None
        exact=frame==desired
        operational=exact and decision(got)==decision(target) and got.get('world_clarification')==target.get('world_clarification')
        d=decision(got);td=decision(target);act=d is not None and d['mode']=='ACT'
        block_props=[p for block in got.get('block_results',[]) for p in block.get('propositions',[]) if p['scope']=='GOAL']
        predicted_goals={(p['slot'],'eq',p['value']) for p in block_props}
        block_candidates=[c['candidate_id'] for block in got.get('block_results',[]) for c in block.get('candidates',[])]
        ct=Counter(frames=1,grounding_exact=int(exact),operational_exact=int(operational),ACT=int(act),wrong_ACT=int(act and not operational),
            goal_exact=int(frame is not None and frame['goal']==desired['goal']),
            menu_exact=int(frame is not None and frame['offered_actions']==desired['offered_actions']),
            selected_goal_exact=int(predicted_goals=={tuple(g) for g in desired['goal']}),
            selected_menu_exact=int(block_candidates==desired['offered_actions']),
            source_selection_unsupported=int(bool(r['unsupported_source_selection'])))
        totals.update(ct)
        for label in (r['lane'],r['partition'],r['family'],'canonical_smoke' if r.get('canonical_smoke') else 'opened_frames'):sl[label].update(ct)
        rows.append(dict(id=r['id'],counts=dict(ct),reference_decision=td,decision=d))
    jsonl(root/provider/'FRAME-SCORES.jsonl',rows);write(root/provider/'FRAME-METRICS.json',dict(totals=dict(totals),slices={k:dict(v) for k,v in sl.items()},not_public_document_test=True))
    return dict(totals)

def score(dest):
    global stem_provider
    root=PACKAGE/dest;commit=read(root/'PREDICTION-COMMIT.json')
    for name,h in commit['output_hashes'].items():assert sha(root/name)==h
    summary={}
    for stem_provider in commit['providers']:
        summary[stem_provider]=dict(atomic=acquisition(root,'ATOMIC'),contrasts=acquisition(root,'CONTRAST'),frames=frames(root,stem_provider))
    write(root/'SUMMARY.json',summary);print(summary,flush=True)
if __name__=='__main__':score(sys.argv[1])
