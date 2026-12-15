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
        views[view]={'UB02':r['UB02_neural'][view],'UB03':r['neural'][view],
            'accuracy_gain':float((b-a).mean()),
            'paired_accuracy_gain_95CI':np.quantile((b-a)[sampled].mean(1),[.025,.975]).tolist(),
            'known_truth_accuracy':(cm[0][0]+cm[1][1])/max(1,known),
            'majority_reference':max(r['neural'][view]['support'])/len(idx),
            'calibration':{'UB02':tools.calibration(y[idx],old[idx]),'UB03':tools.calibration(y[idx],new[idx])}}
    sensitivity={name:tools.sensitivity(examples,p) for name,p in [('UB02',old),('UB03',new)]}
    by_pred={}
    for pred in ['AT','HOLDS','STATE']:
        indices=[i for i,e in enumerate(examples) if e['predicate']==pred]
        subset=[examples[i] for i in indices]
        by_pred[pred]={name:tools.sensitivity(subset,p[indices]) for name,p in [('UB02',old),('UB03',new)]}
    dev=np.array([i for i,e in enumerate(examples) if e['split']=='DEV']);complements={}
    for name,p in [('UB02',old),('UB03',new)]:
        bad=p[dev].argmax(1)!=y[dev]
        complements[name]={'neural_errors':int(bad.sum()),
            'lexical_correct_on_neural_errors':int((bad&(lex[dev].argmax(1)==y[dev])).sum()),
            'calibration_all_paired_DEV_views':tools.calibration(y[dev],p[dev])}
    write(OUT/'COMPARISON.json',{'views':views,'sensitivity':sensitivity,
        'sensitivity_by_predicate':by_pred,'lexical_complement':complements,
        'bootstrap':'2000 paired independent-root/seed-family resamples within each view',
        'capacity_caveat':'role presentation and first-layer capacity change together; no capacity-matched control'})
    errors=list(rows(OUT/'errors.jsonl'))
    write(OUT/'ERROR-AUDIT.json',{'errors':len(errors),'by_view':dict(Counter(e['variant'] for e in errors)),
        'by_predicate':dict(Counter(e['predicate'] for e in errors)),
        'by_confusion':dict(Counter(LABELS[e['label']]+'_as_'+LABELS[e['neural_prediction']] for e in errors))})
    representatives=[]
    for view in VIEWS:
        for label in range(3):
            cases=[e for e in errors if e['variant']==view and e['label']==label]
            if cases:representatives.append(cases[0])
    jsonl(OUT/'representative-errors.jsonl',representatives)
    print('SENSITIVITY',sensitivity,flush=True)

if __name__=='__main__':main()
