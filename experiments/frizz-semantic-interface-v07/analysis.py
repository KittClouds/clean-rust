"""Fixed diagnostic summaries; no rerouting, refits or model inference."""
from collections import Counter,defaultdict
from util import *
def opened():
    root=PACKAGE/'diagnostic-summary-v01';root.mkdir(parents=True,exist_ok=False)
    names=['matched-v06-v01','opened-selected-v05','matched-reference-final-v03'];summary={}
    for name in names:
        metrics=read(PACKAGE/name/'METRICS.json');records=list(lines(PACKAGE/name/'SCORES.jsonl'));splits=defaultdict(Counter)
        for r in records:
            p=int(hashed(r['family'])[:8],16)%5;s='audit' if p==0 else 'selection' if p==1 else 'fit'
            splits[s].update(r['counts'])
        summary[name]=dict(totals=metrics['totals'],groups=metrics['groups'],families=metrics['families'],family_all_correct=metrics['family_all_correct'],
            family_disjoint_routing_fit_selection_audit={s:dict(c) for s,c in splits.items()},
            result_sha256=sha(PACKAGE/name/'RESULTS.jsonl'))
    write(root/'MATCHED.json',dict(paths=summary,
        same_downstream='sealed v06 safe_body/offers, same NLI and .96/.35 support and explicit typed binding filters',
        reference_route='authored source roles/body boundaries/title/source ID only, no fact values, no target frame',
        not_independent_qualification=True,ceiling_caution='Diagnostic upper bound for supplied routing interface, not a mathematical capability maximum'))
    print({n:s['totals']['operational_correct'] for n,s in summary.items()},flush=True)
def contrasts(groups):
    root=PACKAGE/'chief-audit-v01';rs={r['case_id']:r for r in lines(root/'SCORES.jsonl')};out=[]
    for g in lines(groups):
        a,b=[rs[c] for c in g['members']]
        out.append(dict(**g,joint_correct=(a['operational_correct'] if a['valid'] else a['boundary_correct']) and (b['operational_correct'] if b['valid'] else b['boundary_correct'])))
    jsonl(root/'CONTRASTS.jsonl',out);write(root/'CONTRAST-METRICS.json',dict(groups=len(out),joint_correct=sum(r['joint_correct'] for r in out),dependent_mechanics=True,group_sha256=sha(groups)))
if __name__=='__main__':
    if sys.argv[1]=='opened':opened()
    else:contrasts(Path(sys.argv[2]))
