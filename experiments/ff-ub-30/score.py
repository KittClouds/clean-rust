"""First-step endpoint and the exact deterministic input-equivalence ceiling."""
from collections import defaultdict,Counter
import numpy as np
from common import *

def committed():
    p=read(OUT/'PREDICTION-COMMIT.json'); assert p['status']=='COMMITTED_BEFORE_NEW_ORACLE_SCORING'
    for n,h in p['files'].items(): assert sha(OUT/n)==h,n

def summarize(truth,pred,scores,indices):
    native=forced=nstop=ties=0; groups=defaultdict(Counter); cm=np.zeros((2,3),int)
    for i in indices:
        y=truth[i]['correct_initial_candidate']; p=pred[i]
        native+=int(p['native_choice']==y); forced+=int(p['forced_two_choice']==y)
        nstop+=int(p['native_choice']==2); ties+=int(scores[i,0]==scores[i,1])
        cm[y,p['native_choice']]+=1; groups[p['ordered_feature_packet_sha256']][y]+=1
    pairs=[]
    for i in indices:
        if i%2: continue
        assert i+1 in indices
        p,q=pred[i:i+2]; labela=truth[i]['correct_initial_candidate']; labelb=truth[i+1]['correct_initial_candidate']
        assert labela!=labelb and p['ordered_feature_packet_sha256']==q['ordered_feature_packet_sha256']
        assert np.array_equal(scores[i],scores[i+1])
        pairs.append(dict(family_id=truth[i]['family_id'],world_indices=[i,i+1],
            native_both_correct=p['native_choice']==labela and q['native_choice']==labelb,
            forced_both_correct=p['forced_two_choice']==labela and q['forced_two_choice']==labelb,
            native_choice_changed=p['native_choice']!=q['native_choice'],forced_choice_changed=p['forced_two_choice']!=q['forced_two_choice'],
            score_max_abs_difference=float(np.max(np.abs(scores[i]-scores[i+1])))))
    assert all(c[0]==c[1] for c in groups.values())
    ceiling=sum(max(c.values()) for c in groups.values())
    return dict(worlds=len(indices),pairs=len(pairs),native_correct=native,native_accuracy=native/len(indices),
        forced_two_correct=forced,forced_two_accuracy=forced/len(indices),native_STOP=nstop,branch_score_ties=ties,
        native_both_correct_pairs=sum(p['native_both_correct'] for p in pairs),
        forced_both_correct_pairs=sum(p['forced_both_correct'] for p in pairs),
        native_choice_changed_pairs=sum(p['native_choice_changed'] for p in pairs),
        forced_choice_changed_pairs=sum(p['forced_choice_changed'] for p in pairs),
        score_changed_pairs=sum(p['score_max_abs_difference']!=0 for p in pairs),
        score_max_abs_pair_difference=max(p['score_max_abs_difference'] for p in pairs),
        confusion_gold01_by_choice01_STOP=cm.tolist(),ordered_feature_equivalence_classes=len(groups),
        identical_input_class_ceiling_correct=ceiling,identical_input_class_ceiling_accuracy=ceiling/len(indices),
        deterministic_both_correct_pair_ceiling=0,
        full_graph_oracle_correct=len(indices),pair_records=pairs)

def calculate(truth,predictions,scores):
    groups={str(d):[i for i,t in enumerate(truth) if t['depth']==d] for d in (3,4,5)}
    groups['ALL']=list(range(len(truth)))
    return dict(arms={a:{g:summarize(truth,predictions[a],scores[a],ii) for g,ii in groups.items()} for a in ARMS},
        primary='original',supported_form_controls=['contains','passive'],
        task='DIRECTED-REACHABILITY-FORK-v1',old_containment_executor_run=False,training_updates=0,
        boundary='Downstream dependency is observed in the full task but absent from the local scorer inputs. The deterministic equality/ceiling is constructed,not a measurement of information loss inside UltraBERT.',
        protected_evaluation_opened=False)

def main():
    check_freeze(); committed(); truth=list(rows(OUT/'EVAL-ORACLE.jsonl'))
    assert [t['world_index'] for t in truth]==list(range(len(truth)))
    pred={a:list(rows(OUT/(a+'-PREDICTIONS.jsonl'))) for a in ARMS}
    scores={a:np.load(OUT/(a+'-SCORES.npy'),mmap_mode='r') for a in ARMS}
    m=calculate(truth,pred,scores); write(OUT/'METRICS.json',m)
    for a in ARMS:
        r=m['arms'][a]['ALL']; print(a,'worlds',r['native_correct'],'/120','both-correct',r['native_both_correct_pairs'],'/60',
            'score_delta',r['score_max_abs_pair_difference'],'ceiling',r['identical_input_class_ceiling_accuracy'],flush=True)

if __name__=='__main__': main()
