"""Frozen readout responses to a public completeness switch, with positive controls."""
import sys
from collections import defaultdict
import numpy as np
import heads
from common import *
from extract import check_freeze
from heads import infer, ARTIFACTS


def helper():
    verify_parent(UB10,full=True)
    sys.modules['fit']=heads
    return frozen('score',UB10)


def summary(raw,probabilities):
    h=helper()
    grouped=defaultdict(dict)
    for i,row in enumerate(raw):grouped[(row['style'],row['kind'],row['family_id'])][row['contract']]=i
    results={'conditions':{},'comparison_UB12_minus':{},'protected_evaluation_opened':False}
    for arm,probs in probabilities.items():
        condition={'by_style_kind':{},'by_region':{}}
        for style in ('direct','paraphrase'):
            condition['by_style_kind'][style]={}
            for kind in ('unlisted_holder','positive_fact_control'):
                rr=sorted((family,v) for (s,k,family),v in grouped.items() if s==style and k==kind)
                assert len(rr)==60
                pair_rows=[]
                for family,indices in rr:
                    ci,pi=indices['complete'],indices['partial']
                    pc,pp=probs[ci],probs[pi]
                    c,p=int(pc.argmax()),int(pp.argmax())
                    yc,yp=raw[ci]['label'],raw[pi]['label']
                    pair_rows.append({'family_id':family,'regions':raw[ci]['regions'],
                        'complete_prediction':c,'partial_prediction':p,
                        'complete_correct':c==yc,'partial_correct':p==yp,
                        'both_correct':int(c==yc and p==yp),'prediction_changed':int(c!=p),
                        'partial_predicted_UNKNOWN':int(p==2),
                        'delta_p_UNKNOWN':float(pp[2]-pc[2]),
                        'delta_p_TRUE':float(pp[0]-pc[0]),
                        'probability_L1_change':float(np.abs(pp-pc).sum())})
                cm=[[sum(v['complete_prediction']==i and v['partial_prediction']==j for v in pair_rows) for j in range(3)] for i in range(3)]
                ids_c=[indices['complete'] for _,indices in rr];ids_p=[indices['partial'] for _,indices in rr]
                correct=[float(v['both_correct']) for v in pair_rows]
                bootstrap=h.bootstrap(np.zeros(60),correct,SEED+1)
                stats={'pairs':60,'both_correct':sum(correct),'joint_accuracy':float(np.mean(correct)),
                    'joint_accuracy_root_bootstrap_95CI':bootstrap['paired_root_bootstrap_95CI'],
                    'arbitrary_prediction_changes':sum(v['prediction_changed'] for v in pair_rows),
                    'complete_to_partial_prediction_matrix_TRUE_FALSE_UNKNOWN':cm,
                    'complete_metrics':h.metric([raw[i] for i in ids_c],probs[ids_c]),
                    'partial_metrics':h.metric([raw[i] for i in ids_p],probs[ids_p]),
                    'mean_delta_p_UNKNOWN':float(np.mean([v['delta_p_UNKNOWN'] for v in pair_rows])),
                    'median_delta_p_UNKNOWN':float(np.median([v['delta_p_UNKNOWN'] for v in pair_rows])),
                    'mean_delta_p_TRUE':float(np.mean([v['delta_p_TRUE'] for v in pair_rows])),
                    'mean_probability_L1_change':float(np.mean([v['probability_L1_change'] for v in pair_rows])),
                    'by_family':pair_rows}
                condition['by_style_kind'][style][kind]=stats
                for region in (1,2,3):
                    selected=[v for v in pair_rows if v['regions']==region]
                    condition['by_region'][f'{style}:{kind}:regions_{region}']={
                        'pairs':len(selected),'both_correct':sum(v['both_correct'] for v in selected),
                        'prediction_changes':sum(v['prediction_changed'] for v in selected)}
        results['conditions'][arm]=condition
    for baseline in ('UB09','UB11'):
        results['comparison_UB12_minus'][baseline]={}
        for style in ('direct','paraphrase'):
            results['comparison_UB12_minus'][baseline][style]={}
            for kind in ('unlisted_holder','positive_fact_control'):
                a=results['conditions'][baseline]['by_style_kind'][style][kind]['by_family']
                b=results['conditions']['UB12']['by_style_kind'][style][kind]['by_family']
                assert [v['family_id'] for v in a]==[v['family_id'] for v in b]
                results['comparison_UB12_minus'][baseline][style][kind]=h.bootstrap(
                    [float(v['both_correct']) for v in a],[float(v['both_correct']) for v in b],SEED+2)
    return results


def main():
    verify_inputs(full=True);check_freeze()
    assert not (OUT/'METRICS.json').exists()
    raw=list(rows(OUT/'PUBLIC-CASES.jsonl'));inputs=list(rows(OUT/'CASE-INPUTS.jsonl'))
    features=np.load(OUT/'FEATURES.npy',mmap_mode='r');probs={}
    for arm in ARTIFACTS:
        ii=[r for r in inputs if r['arm']==arm]
        assert [r['case_id'] for r in ii]==[r['case_id'] for r in raw]
        positive,final=infer(arm,ii,features)
        assert np.array_equal(positive,final),'all questions are positive, compiled operator IDENTITY'
        probs[arm]=final
        save_npy(OUT/f'{arm}-PROBABILITIES.npy',final)
    predictions=[{**r,'estimates':{a:{'prediction':int(p[i].argmax()),'probabilities':p[i].tolist(),
        'confidence':float(p[i].max())} for a,p in probs.items()}} for i,r in enumerate(raw)]
    jsonl(OUT/'PREDICTIONS.jsonl',predictions)
    jsonl(OUT/'UB12-ERRORS.jsonl',[r for r in predictions if r['estimates']['UB12']['prediction']!=r['label']])
    write(OUT/'METRICS.json',summary(raw,probs))
    write(OUT/'SCORING.json',{'no_training_or_fitting':True,'protected_evaluation_opened':False,
        'head_scaler_sha256':{a:{name:sha(root/name) for name in (head,scaler)} for a,(root,head,scaler) in ARTIFACTS.items()}})
    m=read(OUT/'METRICS.json')
    print('SCORED',{a:{s:{k:v['both_correct'] for k,v in sv.items()} for s,sv in av['by_style_kind'].items()}
                    for a,av in m['conditions'].items()},flush=True)


if __name__=='__main__':main()
