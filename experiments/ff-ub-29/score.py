"""Full-chain and syntax-stratified ranking diagnostics after commitment."""
from collections import Counter,defaultdict
import numpy as np
from common import *

def committed():
    p=read(OUT/'PREDICTION-COMMIT.json'); assert p['status']=='COMMITTED_BEFORE_NEW_ORACLE_SCORING'
    for n,h in p['files'].items(): assert sha(OUT/n)==h,n

def describe(values):
    x=np.asarray(values,np.float64)
    if not len(x): return dict(support=0)
    return dict(support=len(x),mean=float(x.mean()),minimum=float(x.min()),maximum=float(x.max()),
        quantiles_0_10_50_90_100=np.quantile(x,[0,.1,.5,.9,1]).tolist(),
        strictly_positive_fraction=float((x>0).mean()))

def ranking(public,truth,logits,syntax):
    groups=defaultdict(lambda:defaultdict(list)); scores=defaultdict(list); shifts=defaultdict(list)
    confusion=np.zeros((4,4),int); steps=Counter(); per_root=[]
    for t in truth:
        wi=t['world_index']; row=public[wi]
        for si,s in enumerate(t['oracle_trace']):
            current=s['current']; target=s['target']; z=logits['mixed'][wi,current]
            choice=int(z.argmax()); form=3 if target==12 else int(syntax[wi,target]); winner=3 if choice==12 else int(syntax[wi,choice])
            confusion[form,winner]+=1; name='STOP' if form==3 else ARMS[form]
            g=groups[name]; g['gold_minus_best_competitor'].append(float(z[target]-np.delete(z,target).max()))
            order=np.argsort(-z,kind='stable'); rank=int(np.where(order==target)[0][0])+1
            g['rank'].append(rank); g['correct'].append(int(choice==target)); g['gold_score'].append(float(z[target]))
            if target!=12: g['gold_minus_STOP'].append(float(z[target]-z[12]))
            for fi,a in enumerate(ARMS):
                alternatives=[j for j in range(12) if int(syntax[wi,j])==fi and j!=target]
                assert alternatives
                g['gold_minus_best_'+a].append(float(z[target]-z[alternatives].max()))
            for j,fact in enumerate(row['facts']):
                role='OUTGOING' if fact['child']==current else 'INCOMING' if fact['parent']==current else 'UNRELATED'
                values=[float(logits[a][wi,current,j]) for a in ARMS]
                for a,value in zip(ARMS,values): scores[a+':'+role].append(value)
                for ai,bi in ((0,1),(0,2),(1,2)):
                    shifts[ARMS[bi]+'_minus_'+ARMS[ai]+':'+role].append(values[bi]-values[ai])
            steps[name+'_support']+=1; steps[name+'_correct']+=int(choice==target)
            if choice!=target:
                per_root.append(dict(world_index=wi,case_id=row['case_id'],decision_position=si+1,current=current,
                    gold=target,chosen=choice,gold_form=name,chosen_form='STOP' if winner==3 else ARMS[winner],
                    margin=float(z[target]-np.delete(z,target).max())))
    return dict(gold_by_chosen_form_confusion=confusion.tolist(),form_order=list(ARMS)+['STOP'],
        teacher_forced_decisions=dict(steps),by_gold_form={a:{k:describe(v) for k,v in g.items()} for a,g in groups.items()},
        score_by_syntax_and_semantic_role={k:describe(v) for k,v in scores.items()},
        matched_candidate_form_score_shifts={k:describe(v) for k,v in shifts.items()},
        limitations='Repeated teacher states,candidates and closure/goal siblings are dependent. Score distributions are descriptive,not independent-sample confidence intervals. Form-score shifts compare the same canonical candidate/state under each supported syntax.'),per_root

def calculate(public,truth,preds,logits,syntax):
    helper=frozen('score',UB26); groups={str(d):[i for i,t in enumerate(truth) if t['depth']==d] for d in (3,4,5)}
    groups['ALL']=list(range(len(public))); arms={}; errors=[]
    for a in CONDITIONS:
        arms[a]={g:helper.summary(public,truth,preds[a],logits[a],ii) for g,ii in groups.items()}
        for i,t in enumerate(truth):
            p=preds[a][i]
            if p['label']!=t['label']:
                errors.append(dict(condition=a,world_index=i,case_id=t['case_id'],depth=t['depth'],family_id=t['family_id'],
                    kind=t['kind'],contract=t['contract'],gold=t['label'],prediction=p,public_world=public[i],
                    gold_trace=t['oracle_trace'],mixed_assignment=syntax[i].tolist()))
    comparisons={}
    for a in ARMS:
        comparisons[a]={}
        for g in groups:
            mix=arms['mixed'][g]['family_accuracy']; uniform=arms[a][g]['family_accuracy']
            comparisons[a][g]=helper.interval([mix[f]-uniform[f] for f in sorted(mix)],'mixed_minus_'+a+':'+g)
    rank,decision_errors=ranking(public,truth,logits,syntax)
    metrics=dict(arms=arms,paired_mixed_minus_uniform=comparisons,ranking=rank,
        EVAL_roots=720,EVAL_families=180,labels=['TRUE','FALSE','UNKNOWN','INVALID'],
        training_updates=0,programmed_transitivity_and_epistemic_logic=True,protected_evaluation_opened=False)
    return metrics,errors,decision_errors

def main():
    check_freeze(); committed(); public=list(rows(OUT/'PUBLIC.jsonl')); truth=list(rows(OUT/'EVAL-ORACLE.jsonl'))
    assert [t['world_index'] for t in truth]==list(range(len(public)))
    syntax=np.load(OUT/'SYNTAX-ASSIGNMENTS.npy',mmap_mode='r')
    preds={a:list(rows(OUT/(a+'-PREDICTIONS.jsonl'))) for a in CONDITIONS}
    logits={a:np.load(OUT/(a+'-LOGITS.npy'),mmap_mode='r') for a in CONDITIONS}
    m,e,de=calculate(public,truth,preds,logits,syntax)
    write(OUT/'METRICS.json',m); jsonl(OUT/'ERRORS.jsonl',e); jsonl(OUT/'DECISION-ERRORS.jsonl',de)
    for a in CONDITIONS: print(a,m['arms'][a]['ALL']['correct'],'/720',m['arms'][a]['ALL']['teacher_forced_nextsteps'],flush=True)

if __name__=='__main__': main()
