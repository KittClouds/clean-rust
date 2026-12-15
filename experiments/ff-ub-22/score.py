"""Fresh matched scoring against both frozen UB21 heads; family paired effects."""
import numpy as np

from common import *
from run import infer

ARMS=('CONTEXT','ISOLATED','RELEVANT')
VIEWS22=('base','paraphrase','D','L')


def boot(v,key): return frozen('score',UB21).boot(v,key)


def comparisons(results):
    a=results['RELEVANT']['family_accuracy']; out={}
    for other in ('CONTEXT','ISOLATED'):
        b=results[other]['family_accuracy']; effects={}
        for view in VIEWS22:
            key='RELEVANT_minus_'+other+':'+view
            effects[key]=boot([a[f][view]-b[f][view] for f in sorted(a) if view in a[f] and view in b[f]],key)
        for name,v,ref in (('locked_difference_in_differences','L','D'),
                           ('paraphrase_difference_in_differences','paraphrase','base')):
            key='RELEVANT_minus_'+other+':'+name
            effects[key]=boot([a[f][v]-a[f][ref]-b[f][v]+b[f][ref]
                              for f in sorted(a) if v in a[f] and v in b[f]],key)
        out[other]=effects
    return out


def main():
    check_freeze(); assert not (OUT/'METRICS.json').exists()
    for n,d in read(OUT/'EXTRACTION.json')['feature_sha256'].items(): assert sha(OUT/n)==d
    cases=list(rows(OUT/'EVAL.jsonl')); x=np.load(OUT/'EVAL-CONTEXT.npy',mmap_mode='r')
    measures=frozen('score',UB21).metrics; classify=frozen('score',UB15).classification
    results={}; costs={}; probabilities={}
    for arm in ARMS:
        p,cost=infer(arm,cases,x); probabilities[arm]=p; costs[arm]=cost; results[arm]=measures(cases,p)
        novelty={}
        for view in VIEWS22:
            novelty[view]={}
            for seen in (False,True):
                ids=[i for i,r in enumerate(cases) if r['variant']==view and r['relevant_context_seen_in_train']==seen
                     and (view not in ('D','L') or r['locked_family_eligible'])]
                name='seen_relevant_context' if seen else 'novel_relevant_context'
                novelty[view][name]=classify([cases[i] for i in ids],p[ids]) if ids else dict(rows=0)
        results[arm]['filtered_context_novelty']=novelty
        save_npy(OUT/(arm+'-PROBABILITIES.npy'),p)
    records=[dict(**r,estimates={a:dict(prediction=int(p[i].argmax()),probabilities=p[i].tolist(),
        confidence=float(p[i].max())) for a,p in probabilities.items()}) for i,r in enumerate(cases)]
    jsonl(OUT/'PREDICTIONS.jsonl',records)
    jsonl(OUT/'ERRORS.jsonl',[r for r in records if any(e['prediction']!=r['label'] for e in r['estimates'].values())])
    write(OUT/'METRICS.json',dict(identity='FF-UB-22',arms=results,paired_comparisons=comparisons(results),
        costs=costs,families=120,rows=len(cases),protected_evaluation_opened=False))
    print('SCORED',{a:{v:r['accuracy'] for v,r in x['by_view'].items()} for a,x in results.items()},flush=True)


if __name__=='__main__': main()
