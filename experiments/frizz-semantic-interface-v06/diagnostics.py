"""Fixed diagnostic accounting; no post-audit fit, selection or inference."""
from common import *
from collections import Counter,defaultdict
def analyze(root,groups=None):
    rows=list(lines(root/'SCORES.jsonl'));outs={r['case_id']:r for r in lines(root/'RESULTS.jsonl')};totals=Counter();reasons=Counter();details=[]
    for s in rows:
        c=outs[s['case_id']]['compiler'];good=s['operational_correct'] or s['boundary_correct']
        totals['correct_cases']+=good;totals['learned_admissions']+=c.get('semantic_ir',{}).get('route')=='LEARNED_SOURCE_STATE_V06'
        if not good:
            reasons.update(s['issues'][:1] or ['INCORRECT_ADMITTED_MEANING'])
            details.append(dict(score=s,compiler=c))
        for node in c.get('document',{}).get('nodes',[]):
            totals['retained_source_nodes']+=1;totals['learned_classified_headers']+='role_prediction' in node
            totals['nonoperative_retained']+=node.get('disposition') in ('CONTEXT_ONLY','SUPERSEDED')
        for p in c.get('semantic_ir',{}).get('propositions',[]):
            totals['learned_propositions']+=p.get('derivation',{}).get('rule')=='FROZEN_NLI_COMPACT_CHOICE_V06'
    pair=[]
    if groups:
        by_id={r['case_id']:r for r in rows}
        for g in lines(groups):
            ids=g.get('case_ids',g.get('members',g.get('cases',[])))
            if isinstance(ids,dict):ids=list(ids.values())
            ids=[v['case_id'] if isinstance(v,dict) else v for v in ids]
            assert ids and all(i in by_id for i in ids),('GROUP_ABI',g)
            pair.append(dict(group=g,all_correct=all(by_id[i]['operational_correct'] if by_id[i]['valid'] else by_id[i]['boundary_correct'] for i in ids)))
    jsonl(root/'DIAGNOSTIC-FAILURES.jsonl',details)
    write(root/'DIAGNOSTICS.json',dict(totals=dict(totals),first_failure_counts=dict(reasons),contrast_groups=len(pair),contrast_all_correct=sum(p['all_correct'] for p in pair),pair_details=pair,
        inference_repeated=False,tuning=False,role_proposal_accuracy='Reference source certificates supplement whole-frame fidelity; inherited roles alone are not independently certified.'))
    print(dict(totals=dict(totals),first_failure_counts=dict(reasons),pairs=len(pair),all_correct=sum(p['all_correct'] for p in pair)),flush=True)
if __name__=='__main__':analyze(PACKAGE/sys.argv[1],Path(sys.argv[2]) if len(sys.argv)>2 else None)
