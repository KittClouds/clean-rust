"""Fresh-process contract generation, input, numerical and paired metric replay."""
from collections import defaultdict
import numpy as np
from common import *
from extract import check_freeze
from prepare import build_family,arm_input,check_pair_inputs,ARMS
from heads import infer
from score import summary


def main():
    before=verify_inputs(full=True);freeze=check_freeze()
    worlds=list(rows(OUT/'CONTRACT-FAMILIES.jsonl'));raw=list(rows(OUT/'PUBLIC-CASES.jsonl'))
    inputs=list(rows(OUT/'CASE-INPUTS.jsonl'))
    for i,old in enumerate(worlds):
        fresh,renderings=build_family(old['job'])
        assert fresh==old and renderings==raw[8*i:8*(i+1)]
    lookup={(r['arm'],r['case_id']):r for r in inputs}
    for row in raw:
        for arm in ARMS:
            inp=arm_input(row,arm);saved=lookup[(arm,row['case_id'])]
            assert all(saved[k]==v for k,v in inp.items())
            q=inp['compiled'];public=public_clause().public_observation(inp['observation_text'])
            assert public_clause().hols_truth(public,q['subject'],q['object_or_state'])==row['label']
    pair_inputs=defaultdict(dict)
    for r in inputs:pair_inputs[(r['arm'],r['pair_id'])][r['contract']]=r
    for v in pair_inputs.values():check_pair_inputs(v['complete'],v['partial'])
    features=np.load(OUT/'FEATURES.npy',mmap_mode='r')
    assert sha(OUT/'FEATURES.npy')==read(OUT/'EXTRACTION.json')['features_sha256']
    predictions={};deltas={}
    for arm in ARMS:
        _,p=infer(arm,[r for r in inputs if r['arm']==arm],features)
        saved=np.load(OUT/f'{arm}-PROBABILITIES.npy')
        deltas[arm]=float(np.max(np.abs(p-saved)))
        assert deltas[arm]<=1e-6 and np.array_equal(p.argmax(1),saved.argmax(1))
        predictions[arm]=p
    metrics=read(OUT/'METRICS.json');assert summary(raw,predictions)==metrics
    independent_checks=0
    for arm in ARMS:
        for style in ('direct','paraphrase'):
            for kind in ('unlisted_holder','positive_fact_control'):
                pairs=defaultdict(dict)
                for i,r in enumerate(raw):
                    if r['style']==style and r['kind']==kind:pairs[r['family_id']][r['contract']]=i
                correct=[];matrix=[[0]*3 for _ in range(3)]
                for fid,pair in sorted(pairs.items()):
                    c,p=pair['complete'],pair['partial']
                    pc,pp=int(predictions[arm][c].argmax()),int(predictions[arm][p].argmax())
                    matrix[pc][pp]+=1
                    correct.append(int(pc==raw[c]['label'] and pp==raw[p]['label']))
                item=metrics['conditions'][arm]['by_style_kind'][style][kind]
                assert sum(correct)==item['both_correct']
                assert matrix==item['complete_to_partial_prediction_matrix_TRUE_FALSE_UNKNOWN']
                sample=np.random.default_rng(SEED+1).integers(0,60,size=(2000,60))
                ci=np.quantile(np.asarray(correct)[sample].mean(1),[.025,.975]).tolist()
                assert ci==item['joint_accuracy_root_bootstrap_95CI']
                independent_checks+=1
    unique=list(rows(OUT/'UNIQUE-TEXTS.jsonl'))
    sample_ids=sorted(set(np.linspace(0,len(unique)-1,12,dtype=int).tolist()))
    actual,_=frozen('extract',UB12).encode(unique,samples=sample_ids)
    fd={str(i):float(np.max(np.abs(actual[i]-features[i]))) for i in sample_ids}
    assert max(fd.values())<=1e-4
    assert verify_inputs(full=True)==before and check_freeze()==freeze
    write(OUT/'REPLAY.json',{'status':'PASS','fresh_process':True,'families_replayed':60,
        'renderings_replayed':480,'input_semantic_replays':1440,'canonical_pair_checks':len(pair_inputs),
        'independent_pair_matrix_and_bootstrap_checks':independent_checks,
        'probability_max_deltas':deltas,'sampled_feature_max_deltas':fd,
        'parent_artifacts_unchanged':True,'no_training_or_fitting':True,'protected_evaluation_opened':False})
    print('REPLAY_PASS',deltas,'features',max(fd.values()),flush=True)


if __name__=='__main__':main()
