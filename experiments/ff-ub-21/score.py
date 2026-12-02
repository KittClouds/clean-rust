"""One fresh public evaluation after both heads are frozen; paired family effects."""
from collections import defaultdict

import numpy as np

from common import *
from run import infer

ARMS=('CONTEXT','ISOLATED')
V=('base','paraphrase','D','L')


def boot(values,key):
    return frozen('run',UB17).bootstrap(values,key)


def metrics(cases,p):
    classify=frozen('score',UB15).classification
    pred=p.argmax(1); out={'by_view':{},'pairs':{},'by_region':{}}
    values=defaultdict(dict)
    for view in V:
        ids=[i for i,r in enumerate(cases) if r['variant']==view and
             (view not in ('D','L') or r['locked_family_eligible'])]
        rr=[cases[i] for i in ids]
        out['by_view'][view]=classify(rr,p[ids])
        fam=defaultdict(list); pairs=defaultdict(dict)
        for i in ids:
            r=cases[i]; ok=int(r['label']==pred[i])
            fam[r['family_id']].append(ok); pairs[r['family_id'],r['kind']][r['contract']]=ok
        for f,x in fam.items():
            assert len(x)==4
            values[f][view]=float(np.mean(x))
        for kind in ('unlisted_holder','positive_fact_control'):
            x=[int(all(z.values())) for (f,k),z in sorted(pairs.items()) if k==kind]
            out['pairs'][view+':'+kind]=dict(pairs=len(x),both_correct=sum(x),CI=boot(x,view+':'+kind))
        out['by_region'][view]={}
        for n in (1,2,3):
            ii=[i for i in ids if cases[i]['regions']==n]
            out['by_region'][view][str(n)]=classify([cases[i] for i in ii],p[ii])
    for name,a,b in (('locked_loss','L','D'),('paraphrase_loss','paraphrase','base')):
        out[name]=boot([r[a]-r[b] for _,r in sorted(values.items()) if a in r and b in r],name)
    out['family_accuracy']={f:x for f,x in sorted(values.items())}
    # Keep transitions by true class for each paired observation rewrite.
    lookup={(r['family_id'],r['kind'],r['contract'],r['variant']):i for i,r in enumerate(cases)}
    out['transitions']={}
    for name,a,b in (('locked','D','L'),('paraphrase','base','paraphrase')):
        cm=np.zeros((3,3,3),int)
        for key,i in lookup.items():
            if key[-1]!=a or (name=='locked' and not cases[i]['locked_family_eligible']): continue
            j=lookup[(*key[:3],b)]; cm[cases[i]['label'],pred[i],pred[j]]+=1
        out['transitions'][name]=cm.tolist()
    return out


def comparison(results):
    a=results['ISOLATED']['family_accuracy']; b=results['CONTEXT']['family_accuracy']
    effects={}
    for view in V:
        effects['ISOLATED_minus_CONTEXT:'+view]=boot(
            [a[f][view]-b[f][view] for f in sorted(a) if view in a[f] and view in b[f]],
            'ISOLATED_minus_CONTEXT:'+view)
    for name,v,ref in (('locked_difference_in_differences','L','D'),
                        ('paraphrase_difference_in_differences','paraphrase','base')):
        effects[name]=boot([a[f][v]-a[f][ref]-b[f][v]+b[f][ref]
                           for f in sorted(a) if v in a[f] and v in b[f]],name)
    return effects


def main():
    check_freeze(); assert not (OUT/'METRICS.json').exists()
    cases=list(rows(OUT/'EVAL.jsonl')); x=np.load(OUT/'EVAL-CONTEXT.npy',mmap_mode='r')
    probabilities={}; results={}; costs={}
    for arm in ARMS:
        p,c=infer(arm,cases,x); probabilities[arm]=p; results[arm]=metrics(cases,p); costs[arm]=c
        save_npy(OUT/(arm+'-PROBABILITIES.npy'),p)
    records=[dict(**r,estimates={a:dict(prediction=int(p[i].argmax()),probabilities=p[i].tolist(),
              confidence=float(p[i].max())) for a,p in probabilities.items()}) for i,r in enumerate(cases)]
    jsonl(OUT/'PREDICTIONS.jsonl',records)
    jsonl(OUT/'ERRORS.jsonl',[r for r in records if any(x['prediction']!=r['label'] for x in r['estimates'].values())])
    write(OUT/'METRICS.json',dict(identity='FF-UB-21',arms=results,
        paired_comparisons=comparison(results),families=120,rows=len(cases),costs=costs,
        evaluation_tuning=False,protected_evaluation_opened=False))
    print('SCORED',{a:{v:r['accuracy'] for v,r in m['by_view'].items()} for a,m in results.items()},flush=True)


if __name__=='__main__': main()
