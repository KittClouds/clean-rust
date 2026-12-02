"""Paired contract-transfer results and same-candidate direction response."""
from collections import defaultdict,Counter
import numpy as np
from common import *

def committed():
    p=read(OUT/'PREDICTION-COMMIT.json'); assert p['status']=='COMMITTED_BEFORE_NEW_EVAL_ORACLE_SCORING'
    for n,h in p['files'].items(): assert sha(OUT/n)==h,n

def interval(x,key):
    x=np.asarray(x,np.float64); rng=np.random.default_rng(stable([SEED,key]))
    draws=x[rng.integers(0,len(x),size=(5000,len(x)))].mean(1)
    return dict(estimate=float(x.mean()),lo95=float(np.quantile(draws,.025)),hi95=float(np.quantile(draws,.975)),families=len(x),replicates=5000)

def distribution(values):
    x=np.asarray(values,np.float64)
    return dict(support=len(x),mean=float(x.mean()),minimum=float(x.min()),maximum=float(x.max()),
        quantiles_0_10_50_90_100=np.quantile(x,[0,.1,.5,.9,1]).tolist(),
        positive_fraction=float((x>0).mean()),negative_fraction=float((x<0).mean()),zero_fraction=float((x==0).mean()))

def summary(truth,pred,ids,texts):
    correct=0; margins=[]; cm=np.zeros((2,2),int); syntax=defaultdict(lambda:dict(correct=0,support=0,margins=[]))
    for t in truth:
        i=t['world_index']; y=t['correct_candidate']; p=int(pred['choice'][i]); correct+=int(p==y); cm[y,p]+=1
        z=pred['scores'][i]; margin=float(z[y]-z[1-y]); margins.append(margin)
        r=texts[int(ids[i,y])]; key=r['candidate_form']+'/'+r['continuation_form']
        syntax[key]['correct']+=int(p==y); syntax[key]['support']+=1; syntax[key]['margins'].append(margin)
    pairs=[]; family={}; directional=defaultdict(list)
    for j in range(0,len(truth),2):
        a,b=truth[j:j+2]; assert a['family_id']==b['family_id']
        i,k=a['world_index'],b['world_index']; x,y=int(pred['choice'][i]),int(pred['choice'][k])
        flags=[x==a['correct_candidate'],y==b['correct_candidate']]; family[a['family_id']]=sum(flags)/2
        pairs.append(dict(family_id=a['family_id'],world_indices=[i,k],both_correct=all(flags),
            both_wrong=not any(flags),choice_changed=x!=y,score_max_abs_difference=float(np.max(np.abs(pred['scores'][i]-pred['scores'][k])))))
        if a['condition']=='INCIDENT':
            for candidate in (0,1):
                fwd=i if a['correct_candidate']==candidate else k; back=k if fwd==i else i
                delta=float(pred['scores'][fwd,candidate]-pred['scores'][back,candidate])
                form=texts[int(ids[fwd,candidate])]['continuation_form']; directional[form].append(delta)
    baselines={}
    for name in ('goal_name_rule','direction_rule','shortest_rule','longest_rule'):
        n=sum(int(pred[name][t['world_index']]==t['correct_candidate']) for t in truth)
        both=sum(all(int(pred[name][t['world_index']])==t['correct_candidate'] for t in truth[j:j+2]) for j in range(0,len(truth),2))
        baselines[name]=dict(correct=n,worlds=len(truth),accuracy=n/len(truth),both_correct_pairs=both)
    return dict(worlds=len(truth),independent_families=len(pairs),correct=correct,accuracy=correct/len(truth),confusion=cm.tolist(),
        both_correct_pairs=sum(p['both_correct'] for p in pairs),both_wrong_pairs=sum(p['both_wrong'] for p in pairs),
        choice_changed_pairs=sum(p['choice_changed'] for p in pairs),margins=distribution(margins),
        family_accuracy=family,accuracy_family_bootstrap=interval([family[f] for f in sorted(family)],'accuracy:'+canonical_sha(family)),
        by_syntax={s:dict(correct=r['correct'],support=r['support'],margins=distribution(r['margins'])) for s,r in syntax.items()},
        forward_minus_backward_score_by_continuation_form={f:distribution(v) for f,v in directional.items()},
        goal_name_tied_worlds=sum(int(pred['goal_name_flags'][t['world_index'],0]==pred['goal_name_flags'][t['world_index'],1]) for t in truth),
        baselines=baselines,pairs=pairs,full_graph_oracle_correct=len(truth))

def calculate(pred):
    truth=list(rows(OUT/'EVAL-ORACLE.jsonl')); ids=np.load(OUT/'FEATURE-IDS.npz'); texts=list(rows(OUT/'TEXTS.jsonl'))
    results={}; comparisons={}; baseline_comparisons={}; errors=[]
    for view in VIEWS:
        results[view]={c:summary([t for t in truth if t['condition']==c],pred[view],ids[view],texts) for c in CONDITIONS}
        ref=results[view]['REFERENCE']['family_accuracy']; inc=results[view]['INCIDENT']['family_accuracy']
        comparisons[view]=interval([inc[f]-ref[f] for f in sorted(ref)],'INCIDENT_minus_REFERENCE:'+view)
        baseline_comparisons[view]=interval([inc[f]-.5 for f in sorted(inc)],'INCIDENT_minus_goal_name:'+view)
        for t in truth:
            i=t['world_index']; p=int(pred[view]['choice'][i])
            if p!=t['correct_candidate']:
                errors.append(dict(view=view,**t,predicted=p,scores=pred[view]['scores'][i].tolist(),
                    candidate_inputs=[texts[int(j)] for j in ids[view][i]]))
    return dict(views=results,paired_incident_minus_reference=comparisons,
        paired_incident_minus_goal_name=baseline_comparisons,primary_view='mixed',
        independent_families=60,training_updates=0,
        interpretation_boundary='Transfer under a new incident-edge retrieval contract. Direction is supplied in text;failed frozen scoring does not establish inaccessible encoded direction or a unique shortcut mechanism.',
        protected_evaluation_opened=False),errors

def load_predictions(): return {v:dict(np.load(OUT/(v+'-PREDICTIONS.npz'))) for v in VIEWS}

def main():
    check_freeze(); committed(); m,e=calculate(load_predictions())
    write(OUT/'METRICS.json',m); jsonl(OUT/'ERRORS.jsonl',e)
    for v in VIEWS:
        print(v,{c:dict(correct=m['views'][v][c]['correct'],both=m['views'][v][c]['both_correct_pairs'],switched=m['views'][v][c]['choice_changed_pairs']) for c in CONDITIONS},flush=True)

if __name__=='__main__': main()
