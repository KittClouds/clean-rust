"""Scoring opens the new synthetic oracle only AFTER prediction commitment."""
from collections import Counter,defaultdict

import numpy as np

from common import *
from executor import verify_proof

ARMS=('SELECTOR','DIRECT','UNTRAINED','RANDOM','ORACLE')


def boot(values,key):
    v=np.asarray(values,np.float64); rng=np.random.default_rng(stable([SEED,key]))
    draws=v[rng.integers(0,len(v),size=(5000,len(v)))].mean(1)
    return dict(estimate=float(v.mean()),lo95=float(np.quantile(draws,.025)),
                hi95=float(np.quantile(draws,.975)),families=len(v))


def summary(public,oracle,predictions,logits):
    out={'arms':{},'paired_comparisons':{}}
    groups={str(d):[r for r in oracle if r['depth']==d] for d in (1,2,3,4,5)}
    groups['OOD_3_5']=[r for r in oracle if r['depth']>=3]
    for arm in ARMS:
        output={}
        for group,rr in groups.items():
            cm=np.zeros((3,4),int); family=defaultdict(list); contract=defaultdict(dict)
            proof_count=0; errors=Counter(); failed_at=Counter(); nextsteps=Counter()
            for gold in rr:
                wi=gold['world_index']; row=public[wi]; target=gold['label']
                p=predictions[arm][wi] if arm!='ORACLE' else dict(label=target,valid=True)
                guess=p['label']; cm[target,guess]+=1
                family[gold['family_id']].append(int(guess==target))
                contract[gold['family_id'],gold['kind']][gold['contract']]=int(guess==target)
                if arm in ('SELECTOR','UNTRAINED','RANDOM'):
                    assert verify_proof(row,p)
                    proof_count+=int(p['valid'])
                    if p['valid']: assert guess==target, 'sound certificate contradicted oracle'
                    else:
                        errors[p['reason']]+=1
                        failed_at[str(len(p['steps']))]+=1
                if arm in logits and arm!='DIRECT':
                    scores=logits[arm][wi]
                    for s in gold['oracle_trace']:
                        name='STOP' if s['stop'] else 'edge'
                        nextsteps[name+'_support']+=1
                        nextsteps[name+'_correct']+=int(scores[s['current']].argmax()==s['target'])
            total=int(cm.sum()); correct=int(cm.trace())
            v=[sum(x)/len(x) for _,x in sorted(family.items())]
            output[group]=dict(roots=total,families=len(family),accuracy=correct/total,
                correct_roots=correct,confusion_TFU_by_TFU_INVALID=cm.tolist(),
                recall=[float(cm[i,i]/cm[i].sum()) for i in range(3)],
                family_paired_accuracy_CI=boot(v,arm+':'+group),
                all_four_cases_correct=sum(all(x) for x in family.values()),
                completeness_pairs=sum(all(x.values()) for (f,k),x in contract.items() if k=='unreachable_goal'),
                positive_controls=sum(all(x.values()) for (f,k),x in contract.items() if k=='positive_control'),
                valid_proof_roots=proof_count if arm in ('SELECTOR','UNTRAINED','RANDOM') else None,
                valid_proof_coverage=proof_count/total if arm in ('SELECTOR','UNTRAINED','RANDOM') else None,
                first_failure_reason=dict(errors),first_failure_decision=dict(failed_at),
                teacher_forced_nextsteps=dict(nextsteps),
                family_accuracy={f:sum(x)/len(x) for f,x in sorted(family.items())})
        out['arms'][arm]=output
    for group in groups:
        a=out['arms']['SELECTOR'][group]['family_accuracy']; b=out['arms']['DIRECT'][group]['family_accuracy']
        out['paired_comparisons'][group]=boot([a[f]-b[f] for f in sorted(a)],'SELECTOR_minus_DIRECT:'+group)
    return out


def main():
    check_freeze(); commit=read(OUT/'PREDICTION-COMMIT.json')
    for n,d in commit['files'].items(): assert sha(OUT/n)==d,n
    assert commit['model_freeze_sha256']==sha(OUT/'MODEL-FREEZE.json')
    # This is the first scoring contact with the newly generated public synthetic oracle.
    oracle=list(rows(OUT/'EVAL-ORACLE.jsonl')); public=list(rows(OUT/'PUBLIC.jsonl'))
    predictions={a:list(rows(OUT/(a+'-PREDICTIONS.jsonl'))) for a in ARMS if a!='ORACLE'}
    logits={a:np.load(OUT/(a+'-LOGITS.npy'),mmap_mode='r') for a in ('SELECTOR','DIRECT','UNTRAINED')}
    for arm,rr in predictions.items(): assert [r['case_id'] for r in rr]==[r['case_id'] for r in public]
    result=summary(public,oracle,predictions,logits)
    ids=np.load(OUT/'STATE-FEATURE-IDS.npy',mmap_mode='r')
    train=set()
    for r in rows(OUT/'TRAIN-TEACHER.jsonl'):
        for s in r['oracle_trace']: train.update(ids[r['world_index'],s['current']].tolist())
    eval_contexts=set()
    for r in oracle:
        for s in r['oracle_trace']: eval_contexts.update(ids[r['world_index'],s['current']].tolist())
    result.update(identity='FF-UB-25',public_synthetic_scoring_after_commit=True,
        query_depth_definition='number of supported containment transitions; terminal STOP counted separately',
        local_candidate_contexts=dict(TRAIN_unique=len(train),EVAL_unique=len(eval_contexts),
            overlap=len(train&eval_contexts),interpretation='Repeated operations intentionally reuse local feature patterns; whole families and long queried paths are novel'),
        protected_evaluation_opened=False)
    write(OUT/'METRICS.json',result)
    errors=[]
    for gold in oracle:
        wi=gold['world_index']
        if any(predictions[a][wi]['label']!=gold['label'] for a in ('SELECTOR','DIRECT')):
            errors.append(dict(truth=gold,public=public[wi],selector=predictions['SELECTOR'][wi],direct=predictions['DIRECT'][wi]))
    jsonl(OUT/'ERRORS.jsonl',errors)
    print('SCORED',{a:{d:r['accuracy'] for d,r in x.items()} for a,x in result['arms'].items()},flush=True)


if __name__=='__main__': main()
