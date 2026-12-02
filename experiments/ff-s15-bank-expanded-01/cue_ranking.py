"""Expose how much nuisance/type priors buy in named choice, not candidate BA."""
from campaign import *
from cue_audit import features
import numpy as np

def run():
    result={}
    for stage in STAGES:
        path=OUT/'cue-models'/f'{stage}-optimal_membership.npz'
        if not path.exists():continue
        with np.load(path) as a:mu,std,w=a['mean'],a['std'],a['weights']
        full=[];same=[];optimal=[];support=0
        for p in sorted((OUT/'targets/DEV').glob(stage+'-*.jsonl.gz')):
            for r in rows(p):
                t=r['teacher'];obs=r['observation'];cs=t['candidates'];by={a['id']:a for a in obs['actions']}
                x=np.asarray([features(obs,by[c['candidate_id']],j) for j,c in enumerate(cs)])
                scores=((x-mu)/std@w);score=scores[:,1]-scores[:,0]
                order=sorted(range(len(cs)),key=lambda j:(-score[j],cs[j]['candidate_id']))
                if t['optimal_set_available']:
                    ids=set(t['optimal_action_ids']);optimal.append(int(cs[order[0]]['candidate_id'] in ids))
                if not t['selected_action_eligible']:continue
                support+=1;selected=t['selected_action_id'];idx=next(j for j,c in enumerate(cs) if c['candidate_id']==selected)
                rank=order.index(idx)+1;full.append(rank)
                allowed=[j for j in order if cs[j]['action_type']==cs[idx]['action_type'] and cs[j]['canonical']['legal']]
                if len(allowed)>=2:same.append(allowed.index(idx)+1)
        def metric(ranks):return {'roots':len(ranks),'top1':sum(r==1 for r in ranks)/len(ranks) if ranks else None,'MRR':sum(1/r for r in ranks)/len(ranks) if ranks else None}
        result[stage]={'unrestricted_named_choice':metric(full),'oracle_type_and_legality_restricted_choice':metric(same),'nonempty_optimal_hit':sum(optimal)/len(optimal) if optimal else None,'optimal_roots':len(optimal)}
    write(OUT/'CUE-RANKING-AUDIT.json',{'status':'COMPLETED','source':'Frozen TRAIN-fit cue-models; DEV used once to report, no selection or weights changed','oracle_restriction':'Diagnostic gold selected type and legality only; never deployment inputs','stages':result,'claim':'Candidate-level BA is not named-candidate choice. Explicit semantic reading/planning is still required in hard comparison cells.'})

if __name__=='__main__':run()
