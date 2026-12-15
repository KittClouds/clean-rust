"""Public synthetic oracle contact only after all inference has been committed."""
from collections import Counter,defaultdict
import numpy as np
from common import *
from executor import verify_proof

def committed():
    commit=read(OUT/'PREDICTION-COMMIT.json')
    assert commit['status']=='COMMITTED_BEFORE_ORACLE_SCORING'
    for n,h in commit['files'].items(): assert sha(OUT/n)==h,n

def interval(v,key):
    v=np.asarray(v,np.float64); rng=np.random.default_rng(stable([SEED,key]))
    draws=v[rng.integers(0,len(v),size=(5000,len(v)))].mean(1)
    return dict(estimate=float(v.mean()),lo95=float(np.quantile(draws,.025)),hi95=float(np.quantile(draws,.975)),
                families=len(v),replicates=5000)

def summary(public,truth,pred,logits,indices):
    cm=np.zeros((3,4),int); family=defaultdict(list); pairs=defaultdict(dict)
    steps=Counter(); reasons=Counter(); first=Counter(); directions=Counter(); valid=0
    margins=[]; steppositions=defaultdict(lambda:Counter())
    for i in indices:
        r=truth[i]; p=pred[i]; row=public[i]; gold=r['label']; guess=p['label']
        cm[gold,guess]+=1; ok=int(gold==guess); family[r['family_id']].append(ok)
        pairs[r['family_id']][(r['kind'],r['contract'])]=ok
        assert p['case_id']==row['case_id'] and verify_proof(row,p)
        if p['valid']: valid+=1; assert ok
        else:
            reasons[p['reason']]+=1
            failed=p['steps'][-1]; first[str(len(p['steps']))]+=1
            if failed['choice']==12: directions['premature_STOP']+=1
            else:
                fact=row['facts'][failed['choice']]
                directions['incoming_edge_reversal' if fact['parent']==failed['current'] else 'other_wrong_subject']+=1
        for si,s in enumerate(r['oracle_trace']):
            k='STOP' if s['stop'] else 'edge'; z=logits[i,s['current']]; choice=int(z.argmax())
            steps[k+'_support']+=1; steps[k+'_correct']+=int(choice==s['target'])
            steppositions[str(si+1)][k+'_support']+=1
            steppositions[str(si+1)][k+'_correct']+=int(choice==s['target'])
            other=np.delete(z,s['target']); margins.append(float(z[s['target']]-other.max()))
    famacc={f:float(np.mean(v)) for f,v in family.items()}
    out=dict(roots=len(indices),families=len(family),correct=int(np.trace(cm[:,:3])),accuracy=float(np.trace(cm[:,:3])/cm.sum()),
        confusion_TFU_by_TFU_INVALID=cm.tolist(),family_accuracy=famacc,
        all_four_cases_correct=sum(all(v) for v in family.values()),
        completeness_pairs_both_correct=sum(v[('unreachable_goal','complete')] and v[('unreachable_goal','partial')] for v in pairs.values()),
        positive_controls_both_correct=sum(v[('positive_control','complete')] and v[('positive_control','partial')] for v in pairs.values()),
        paired_family_denominator=len(pairs),teacher_forced_nextsteps=dict(steps),
        teacher_forced_by_decision_position={k:dict(v) for k,v in steppositions.items()},
        valid_proof_coverage=dict(valid=valid,total=len(indices),fraction=valid/len(indices)),
        proof_soundness_given_valid=1.0 if valid else None,
        rollout_failure_reasons=dict(reasons),first_failure_decision_position=dict(first),
        first_failure_type=dict(directions),gold_step_margin_quantiles=np.quantile(margins,[0,.1,.5,.9,1]).tolist())
    out['accuracy_family_bootstrap']=interval([famacc[f] for f in sorted(famacc)],'accuracy:'+canonical_sha(famacc))
    return out

def calculate(public,truth,preds,logits):
    metrics={}; comparisons={}; errors=[]
    groups={str(d):[i for i,t in enumerate(truth) if t['depth']==d] for d in (3,4,5)}
    groups['ALL'] = list(range(len(public)))
    for arm in ARMS:
        metrics[arm]={g:summary(public,truth,preds[arm],logits[arm],ids) for g,ids in groups.items()}
        for i,t in enumerate(truth):
            p=preds[arm][i]
            if p['label']!=t['label']:
                errors.append(dict(arm=arm,world_index=i,case_id=t['case_id'],family_id=t['family_id'],
                    depth=t['depth'],kind=t['kind'],contract=t['contract'],gold=t['label'],prediction=p,
                    public_world=public[i],gold_trace=t['oracle_trace']))
    for arm in ARMS[1:]:
        comparisons[arm]={}
        for g,ids in groups.items():
            a=metrics[arm][g]['family_accuracy']; b=metrics['original'][g]['family_accuracy']
            diffs=[a[f]-b[f] for f in sorted(a)]
            comparisons[arm][g]=dict(accuracy_difference=interval(diffs,arm+':'+g),
                original_correct_rewrite_wrong=sum(preds['original'][i]['label']==truth[i]['label'] and preds[arm][i]['label']!=truth[i]['label'] for i in ids),
                original_wrong_rewrite_correct=sum(preds['original'][i]['label']!=truth[i]['label'] and preds[arm][i]['label']==truth[i]['label'] for i in ids),
                final_prediction_changes=sum(preds['original'][i]['label']!=preds[arm][i]['label'] for i in ids))
    return dict(arms=metrics,paired_comparisons=comparisons,
        labels=['TRUE','FALSE','UNKNOWN','INVALID'],oracle_ceiling=dict(roots=len(public),correct=len(public)),
        inference_only=True,protected_evaluation_opened=False),errors

def main():
    check_freeze(); committed()
    public=list(rows(OUT/'PUBLIC.jsonl')); truth=list(rows(OUT/'EVAL-ORACLE.jsonl'))
    assert [r['world_index'] for r in truth]==list(range(len(public)))
    preds={a:list(rows(OUT/(a+'-PREDICTIONS.jsonl'))) for a in ARMS}
    logits={a:np.load(OUT/(a+'-LOGITS.npy'),mmap_mode='r') for a in ARMS}
    metrics,errors=calculate(public,truth,preds,logits)
    write(OUT/'METRICS.json',metrics); jsonl(OUT/'ERRORS.jsonl',errors)
    # Separate textual novelty on the actual gold local operations after scoring contact.
    oldtexts=list(rows(UB25/'PREMISE-TEXTS.jsonl')); oldids=np.load(UB25/'STATE-FEATURE-IDS.npy',mmap_mode='r')
    used=set()
    for t in rows(UB25/'TRAIN-TEACHER.jsonl'):
        for s in t['oracle_trace']: used.update(map(int,oldids[t['world_index'],s['current']]))
    train={oldtexts[i]['text'] for i in used}; ids=np.load(OUT/'STATE-FEATURE-IDS.npy',mmap_mode='r'); local=set()
    for t in truth:
        for s in t['oracle_trace']: local.update(map(int,ids[t['world_index'],s['current']]))
    write(OUT/'ON-PATH-NOVELTY.json', {a:dict(unique_teacher_state_candidate_contexts=len(local),
        exact_TRAIN_matches=sum(list(rows(OUT/(a+'-TEXTS.jsonl')))[i]['text'] in train for i in local)) for a in ARMS})
    for arm in ARMS: print(arm,metrics['arms'][arm]['ALL'],flush=True)

if __name__=='__main__': main()
