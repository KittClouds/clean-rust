"""Paired first-step evaluation after commitment;all denominators explicit."""
from collections import Counter,defaultdict
import numpy as np
from common import *

def committed():
    p=read(OUT/'PREDICTION-COMMIT.json'); assert p['status']=='COMMITTED_BEFORE_NEW_EVAL_ORACLE_SCORING'
    for n,h in p['files'].items(): assert sha(OUT/n)==h,n

def interval(values,key):
    x=np.asarray(values,np.float64); rng=np.random.default_rng(stable([SEED,key]))
    b=x[rng.integers(0,len(x),size=(5000,len(x)))].mean(1)
    return dict(estimate=float(x.mean()),lo95=float(np.quantile(b,.025)),hi95=float(np.quantile(b,.975)),
        independent_families=len(x),replicates=5000)

def summary(truth,pred,ids,texts):
    cm=np.zeros((2,2),int); correct=[]; margins=[]; family={}; pairs=[]; syntax=defaultdict(Counter)
    for t in truth:
        i=t['world_index']; y=t['correct_candidate']; guess=int(pred['choice'][i]); cm[y,guess]+=1
        correct.append(int(y==guess)); z=pred['scores'][i]
        margin=float(z[y]-z[1-y]); margins.append(margin)
        r=texts[int(ids[i,y])]; key=r['candidate_form']+'/'+r['continuation_form']
        syntax[key]['worlds']+=1; syntax[key]['correct']+=int(y==guess)
    for offset in range(0,len(truth),2):
        a,b=truth[offset:offset+2]; i=a['world_index']; j=b['world_index']; assert a['family_id']==b['family_id']
        flags=[int(pred['choice'][i]==a['correct_candidate']),int(pred['choice'][j]==b['correct_candidate'])]
        family[a['family_id']]=sum(flags)/2
        pairs.append(dict(family_id=a['family_id'],world_indices=[i,j],both_correct=all(flags),
            choice_changed=bool(pred['choice'][i]!=pred['choice'][j]),score_max_abs_difference=float(np.max(np.abs(pred['scores'][i]-pred['scores'][j])))))
    cheap={}
    for key in ('goal_name_rule','shortest_rule','longest_rule'):
        c=sum(int(pred[key][t['world_index']]==t['correct_candidate']) for t in truth)
        cheap[key]=dict(correct=c,worlds=len(truth),accuracy=c/len(truth))
    return dict(worlds=len(truth),independent_pairs=len(pairs),correct=sum(correct),accuracy=sum(correct)/len(correct),
        both_correct_pairs=sum(p['both_correct'] for p in pairs),choice_changed_pairs=sum(p['choice_changed'] for p in pairs),
        unchanged_score_pairs=sum(p['score_max_abs_difference']==0 for p in pairs),confusion=cm.tolist(),
        margin_minimum=min(margins),margin_mean=float(np.mean(margins)),margin_quantiles=np.quantile(margins,[0,.1,.5,.9,1]).tolist(),
        positive_margin_worlds=sum(x>0 for x in margins),by_syntax={k:dict(v) for k,v in syntax.items()},
        family_accuracy=family,accuracy_family_bootstrap=interval([family[f] for f in sorted(family)],'accuracy:'+canonical_sha(family)),
        cheap_controls=cheap,pairs=pairs,full_graph_oracle_correct=len(truth))

def calculate(pred):
    truth=list(rows(OUT/'EVAL-ORACLE.jsonl')); ids=np.load(OUT/'FEATURE-IDS.npz'); texts=list(rows(OUT/'TEXTS.jsonl'))
    metrics={a:summary(truth,pred[a],ids[a],texts) for a in ARMS}
    look=metrics['LOOKAHEAD']['family_accuracy']; control=metrics['CONTROL']['family_accuracy']
    difference=interval([look[f]-control[f] for f in sorted(look)],'LOOKAHEAD_minus_CONTROL')
    errors=[]
    for arm in ARMS:
        for t in truth:
            i=t['world_index']; guess=int(pred[arm]['choice'][i])
            if guess!=t['correct_candidate']:
                errors.append(dict(arm=arm,world_index=i,world_id=t['world_id'],family_id=t['family_id'],
                    gold=t['correct_candidate'],predicted=guess,scores=pred[arm]['scores'][i].tolist(),
                    candidate_inputs=[texts[int(j)] for j in ids[arm][i]],oracle_witness=t['witness']))
    return dict(arms=metrics,paired_lookahead_minus_control=difference,task='DIRECTED-REACHABILITY-FORK-v1',
        horizon=2,old_or_new_executor_run=False,protected_evaluation_opened=False),errors

def load_predictions(): return {a:dict(np.load(OUT/(a+'-PREDICTIONS.npz'))) for a in ARMS}

def main():
    check_freeze(); committed(); m,e=calculate(load_predictions())
    write(OUT/'METRICS.json',m); jsonl(OUT/'ERRORS.jsonl',e)
    for a,r in m['arms'].items(): print(a,r['correct'],'/120',r['both_correct_pairs'],'/60 pairs',r['choice_changed_pairs'],'switches',flush=True)

if __name__=='__main__': main()
