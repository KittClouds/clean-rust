"""Single fresh comparison; engineered D/L stability separate from competence."""
import numpy as np

from common import *
from run import infer

ARMS=('UB22','LOCAL')
VIEWS23=('base','paraphrase','D','L')


def boot(v,key): return frozen('score',UB21).boot(v,key)


def comparisons(results):
    a=results['LOCAL']['family_accuracy']; b=results['UB22']['family_accuracy']; out={}
    for view in VIEWS23:
        key='LOCAL_minus_UB22:'+view
        out[key]=boot([a[f][view]-b[f][view] for f in sorted(a) if view in a[f] and view in b[f]],key)
    for name,v,ref in (('locked_difference_in_differences','L','D'),
                       ('paraphrase_difference_in_differences','paraphrase','base')):
        key='LOCAL_minus_UB22:'+name
        out[key]=boot([a[f][v]-a[f][ref]-b[f][v]+b[f][ref]
                      for f in sorted(a) if v in a[f] and v in b[f]],key)
    return out


def stability(cases,p):
    lookup={(r['family_id'],r['kind'],r['contract'],r['variant']):i for i,r in enumerate(cases)}
    pairs=[]
    for key,i in lookup.items():
        if key[-1]!='D' or not cases[i]['locked_family_eligible']: continue
        pairs.append((i,lookup[(*key[:3],'L')]))
    return dict(pairs=len(pairs),changed_predictions=sum(int(p[i].argmax()!=p[j].argmax()) for i,j in pairs),
        exact_probability_pairs=sum(int(np.array_equal(p[i],p[j])) for i,j in pairs),
        max_probability_delta=max(float(np.max(np.abs(p[i]-p[j]))) for i,j in pairs))


def main():
    check_freeze(); assert not (OUT/'METRICS.json').exists()
    for n,d in read(OUT/'EXTRACTION.json')['feature_sha256'].items(): assert sha(OUT/n)==d
    cases=list(rows(OUT/'EVAL.jsonl')); context=np.load(OUT/'EVAL-CONTEXT.npy',mmap_mode='r')
    measures=frozen('score',UB21).metrics; classify=frozen('score',UB15).classification
    results={}; costs={}; probabilities={}
    for arm in ARMS:
        p,cost=infer(arm,cases,context); probabilities[arm]=p; costs[arm]=cost; results[arm]=measures(cases,p)
        results[arm]['D_L_stability']=stability(cases,p); novelty={}
        for v in VIEWS23:
            novelty[v]={}
            for seen in (False,True):
                ids=[i for i,r in enumerate(cases) if r['variant']==v and r['relevant_context_seen_in_train']==seen
                     and (v not in ('D','L') or r['locked_family_eligible'])]
                name='seen_relevant_context' if seen else 'novel_relevant_context'
                novelty[v][name]=classify([cases[i] for i in ids],p[ids]) if ids else dict(rows=0)
        results[arm]['filtered_context_novelty']=novelty
        save_npy(OUT/(arm+'-PROBABILITIES.npy'),p)
    assert results['LOCAL']['D_L_stability']['changed_predictions']==0
    # Small GEMM batch-placement rounding is reported, never confused with semantic variation.
    assert results['LOCAL']['D_L_stability']['max_probability_delta']<=1e-6
    records=[dict(**r,estimates={a:dict(prediction=int(p[i].argmax()),probabilities=p[i].tolist(),
        confidence=float(p[i].max())) for a,p in probabilities.items()}) for i,r in enumerate(cases)]
    jsonl(OUT/'PREDICTIONS.jsonl',records)
    jsonl(OUT/'ERRORS.jsonl',[r for r in records if any(e['prediction']!=r['label'] for e in r['estimates'].values())])
    write(OUT/'METRICS.json',dict(identity='FF-UB-23',arms=results,paired_comparisons=comparisons(results),
        costs=costs,families=120,rows=len(cases),protected_evaluation_opened=False))
    print('SCORED',{a:{v:r['accuracy'] for v,r in x['by_view'].items()} for a,x in results.items()},flush=True)


if __name__=='__main__': main()
