from collections import Counter,defaultdict
import numpy as np
from common import *

def calibration(y,p):
    confidence=p.max(1);correct=p.argmax(1)==y;bins=np.minimum((confidence*15).astype(int),14)
    ece=0.;detail=[]
    for k in range(15):
        selected=bins==k
        if selected.any():
            acc=float(correct[selected].mean());conf=float(confidence[selected].mean())
            ece+=float(selected.mean())*abs(acc-conf)
            detail.append({'bin':k,'n':int(selected.sum()),'accuracy':acc,'mean_confidence':conf})
    target=np.eye(3)[y]
    return {'cases':len(y),'ECE_15_equal_width_bins':ece,'bins':detail,
        'NLL':float(-np.log(np.maximum(p[np.arange(len(y)),y],1e-12)).mean()),
        'multiclass_Brier_sum':float(((p-target)**2).sum(1).mean()),
        'errors':int((~correct).sum()),'errors_with_confidence_over_99pct':int(((~correct)&(confidence>.99)).sum())}

def sensitivity(examples,prob):
    groups=defaultdict(dict);p=prob.argmax(1)
    for i,e in enumerate(examples):
        if e['split']=='DEV':groups[e['root_id']][e['variant']]=i
    result={}
    for view in ['negated','entity_swap']:
        pairs=[(v['base'],v[view]) for v in groups.values()
               if examples[v['base']]['label']!=examples[v[view]]['label']]
        result[view]={'truth_changing_pairs':len(pairs),
            'unchanged_predictions':sum(p[a]==p[b] for a,b in pairs),
            'both_correct':sum(p[a]==examples[a]['label'] and p[b]==examples[b]['label'] for a,b in pairs)}
        result[view]={k:int(v) for k,v in result[view].items()}
    return result

def main():
    examples=list(rows(OUT/'TRAIN.jsonl'))+list(rows(OUT/'DEV.jsonl'))
    old=np.load(BASE/'neural-probabilities.npy');new=np.load(OUT/'neural-probabilities.npy')
    lex=np.load(BASE/'lexical-probabilities.npy');y=np.array([e['label'] for e in examples])
    r=read(OUT/'RESULT.json');rng=np.random.default_rng(SEED);views={}
    for view in VIEWS:
        idx=np.array([i for i,e in enumerate(examples) if e['split']=='DEV' and e['variant']==view])
        a=(old[idx].argmax(1)==y[idx]).astype(float);b=(new[idx].argmax(1)==y[idx]).astype(float)
        sampled=rng.integers(0,len(idx),(2000,len(idx)))
        cm=r['neural'][view]['confusion'];known=sum(r['neural'][view]['support'][:2])
        old_cm=r['FF_UB_01_neural'][view]['confusion']
        views[view]={'baseline':r['FF_UB_01_neural'][view],'query_pool':r['neural'][view],
            'paired_accuracy_gain_95CI':np.quantile((b-a)[sampled].mean(1),[.025,.975]).tolist(),
            'accuracy_gain':float((b-a).mean()),
            'known_truth_accuracy':(cm[0][0]+cm[1][1])/max(1,known),
            'baseline_known_truth_accuracy':(old_cm[0][0]+old_cm[1][1])/max(1,known),
            'majority_reference':max(r['neural'][view]['support'])/len(idx),
            'calibration':{'FF_UB_01':calibration(y[idx],old[idx]),'FF_UB_02':calibration(y[idx],new[idx])}}
    dev=np.array([i for i,e in enumerate(examples) if e['split']=='DEV'])
    complements={}
    for name,p in [('FF_UB_01',old),('FF_UB_02',new)]:
        incorrect=p[dev].argmax(1)!=y[dev]
        complements[name]={'neural_errors':int(incorrect.sum()),
            'lexical_correct_on_neural_error':int((incorrect&(lex[dev].argmax(1)==y[dev])).sum()),
            'calibration_all_paired_DEV_views':calibration(y[dev],p[dev])}
    write(OUT/'COMPARISON.json',{'views':views,'sensitivity':{'FF_UB_01':sensitivity(examples,old),
        'FF_UB_02':sensitivity(examples,new)},'lexical_complement':complements,
        'bootstrap':'2000 paired independent-root/seed-family resamples per view; shifts not extra independent worlds',
        'calibration':'descriptive only; all correct and incorrect predictions included; no calibration fitting'})
    errors=list(rows(OUT/'errors.jsonl'))
    write(OUT/'ERROR-AUDIT.json',{'error_count':len(errors),
        'by_view':dict(Counter(e['variant'] for e in errors)),
        'by_predicate':dict(Counter(e['predicate'] for e in errors)),
        'by_confusion':dict(Counter(LABELS[e['label']]+'_as_'+LABELS[e['neural_prediction']] for e in errors))})
    selected=[]
    for view in VIEWS:
        for label in range(3):
            group=[e for e in errors if e['variant']==view and e['label']==label]
            if group:selected.append(group[0])
    jsonl(OUT/'representative-errors.jsonl',selected)
    print('COMPARISON_COMPLETE',read(OUT/'COMPARISON.json')['sensitivity'],flush=True)

if __name__=='__main__':main()
