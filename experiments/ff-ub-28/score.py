"""Paired family-scoped transfer, STOP and certificate scoring after commitment."""
import numpy as np
from common import *

def committed():
    p=read(OUT/'PREDICTION-COMMIT.json'); assert p['status']=='COMMITTED_BEFORE_NEW_EVAL_ORACLE_SCORING'
    for n,h in p['files'].items(): assert sha(OUT/n)==h,n

def calculate(public,truth,preds,logits):
    summary=frozen('score',UB26).summary; interval=frozen('score',UB26).interval
    groups={str(d):[t['world_index'] for t in truth[800:] if t['depth']==d] for d in (3,4,5)}
    groups['ALL']=list(range(800,len(public))); metrics={}; errors=[]; comparisons={}
    for key,pred in preds.items():
        metrics[key]={g:summary(public,truth,pred,logits[key],ii) for g,ii in groups.items()}
        for t in truth[800:]:
            wi=t['world_index']; p=pred[wi]
            if p['label']!=t['label']:
                errors.append(dict(arm=key,world_index=wi,case_id=t['case_id'],family_id=t['family_id'],depth=t['depth'],
                    kind=t['kind'],contract=t['contract'],gold=t['label'],prediction=p,public_world=public[wi],gold_trace=t['oracle_trace']))
    for a in ARMS:
        comparisons[a]={}
        for g in groups:
            teaching=metrics['TEACHING-'+a][g]['family_accuracy']; control=metrics['CONTROL-'+a][g]['family_accuracy']
            comparisons[a][g]=interval([teaching[f]-control[f] for f in sorted(teaching)],'TEACHING_minus_CONTROL:'+a+':'+g)
    return dict(arms=metrics,paired_teaching_minus_control=comparisons,
        labels=['TRUE','FALSE','UNKNOWN','INVALID'],EVAL_roots=720,EVAL_families=180,
        fixed_final_epoch=200,all_syntax_taught_to_teaching=True,oracle_ceiling_correct=720,
        programmed_transitivity_and_epistemic_logic=True,protected_evaluation_opened=False),errors

def main():
    check_freeze(); committed(); public=list(rows(OUT/'PUBLIC.jsonl'))
    truth=list(rows(OUT/'TRAIN-TEACHER.jsonl'))+list(rows(OUT/'EVAL-ORACLE.jsonl'))
    assert [t['world_index'] for t in truth]==list(range(len(public)))
    keys=[m+'-'+a for m in MODELS for a in ARMS]
    preds={k:list(rows(OUT/(k+'-PREDICTIONS.jsonl'))) for k in keys}
    logits={k:np.load(OUT/(k+'-LOGITS.npy'),mmap_mode='r') for k in keys}
    metrics,errors=calculate(public,truth,preds,logits)
    write(OUT/'METRICS.json',metrics); jsonl(OUT/'ERRORS.jsonl',errors)
    for k,r in metrics['arms'].items():
        a=r['ALL']; print(k,a['correct'],'/',a['roots'],a['teacher_forced_nextsteps'],flush=True)

if __name__=='__main__': main()
