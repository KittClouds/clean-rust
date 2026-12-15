from collections import Counter
import numpy as np
from common import *

def main():
    examples=list(rows(OUT/'TRAIN.jsonl'))+list(rows(OUT/'DEV.jsonl'))
    old=np.load(PARENT/'neural-probabilities.npy');new=np.load(OUT/'neural-probabilities.npy')
    lex=np.load(BASE/'lexical-probabilities.npy');y=np.array([e['label'] for e in examples])
    r=read(OUT/'RESULT.json');tools=frozen('analyze',PARENT);rng=np.random.default_rng(SEED);views={}
    for view in VIEWS:
        idx=np.array([i for i,e in enumerate(examples) if e['split']=='DEV' and e['variant']==view])
        a=(old[idx].argmax(1)==y[idx]).astype(float);b=(new[idx].argmax(1)==y[idx]).astype(float)
        sampled=rng.integers(0,len(idx),(2000,len(idx)))
        cm=r['neural'][view]['confusion'];known=sum(r['neural'][view]['support'][:2])
        views[view]={'UB02':r['UB02_neural'][view],'UB04':r['neural'][view],
            'accuracy_gain':float((b-a).mean()),
            'paired_accuracy_gain_95CI':np.quantile((b-a)[sampled].mean(1),[.025,.975]).tolist(),
            'known_truth_accuracy':(cm[0][0]+cm[1][1])/max(1,known),
            'majority_reference':max(r['neural'][view]['support'])/len(idx),
            'calibration':{'UB02':tools.calibration(y[idx],old[idx]),'UB04':tools.calibration(y[idx],new[idx])}}
    sensitivities={name:tools.sensitivity(examples,p) for name,p in [('UB02',old),('UB04',new)]}
    dev=np.array([i for i,e in enumerate(examples) if e['split']=='DEV']);complement={}
    for name,p in [('UB02',old),('UB04',new)]:
        bad=p[dev].argmax(1)!=y[dev]
        complement[name]={'errors':int(bad.sum()),'lexical_correct_on_neural_error':int((bad&(lex[dev].argmax(1)==y[dev])).sum()),
            'calibration_all_paired_DEV_views':tools.calibration(y[dev],p[dev])}
    write(OUT/'COMPARISON.json',{'views':views,'sensitivity':sensitivities,'lexical_complement':complement,
        'bootstrap':'2000 paired root/seed-family resamples per view; 306 independent DEV families',
        'normalization':'all augmented TRAIN renderings, no DEV statistics; part of training-language intervention'})
    errors=list(rows(OUT/'errors.jsonl'))
    write(OUT/'ERROR-AUDIT.json',{'errors':len(errors),'by_view':dict(Counter(e['variant'] for e in errors)),
        'by_predicate':dict(Counter(e['predicate'] for e in errors)),
        'by_confusion':dict(Counter(LABELS[e['label']]+'_as_'+LABELS[e['neural_prediction']] for e in errors))})
    representatives=[]
    for view in VIEWS:
        for label in range(3):
            candidates=[e for e in errors if e['variant']==view and e['label']==label]
            if candidates:representatives.append(candidates[0])
    jsonl(OUT/'representative-errors.jsonl',representatives)
    print('COMPARISON_COMPLETE',sensitivities,flush=True)

if __name__=='__main__':main()
