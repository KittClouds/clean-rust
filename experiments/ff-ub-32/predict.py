"""Frozen UB31 head and separately recorded visible-text controls."""
import time
import numpy as np
import torch
from common import *
from extract import configure
from interface import goal_mention,direction_rule

def compute():
    configure(); Scorer=frozen('run',UB31).Scorer; model=Scorer().to('cuda')
    model.load_state_dict(torch.load(OUT/'SCORER-head.pt',weights_only=True,map_location='cpu')['state'])
    model.eval(); model.requires_grad_(False); assert sum(p.numel() for p in model.parameters())==98433
    raw=np.load(OUT/'FEATURES.npy',mmap_mode='r'); scale=np.load(OUT/'TRAIN-SCALER.npz')
    x=(np.asarray(raw)-scale['mean'])/scale['std']; ids=np.load(OUT/'FEATURE-IDS.npz')
    records=list(rows(OUT/'TEXTS.jsonl')); mentions=np.array([goal_mention(r) for r in records],np.int8)
    directions=np.array([direction_rule(r) for r in records],np.int8); lengths=np.load(OUT/'TOKEN-LENGTHS.npy')
    torch.cuda.synchronize(); start=time.perf_counter(); parts=[]
    with torch.inference_mode():
        for begin in range(0,len(x),64): parts.append(model(torch.as_tensor(x[begin:begin+64],device='cuda')).cpu().numpy())
    torch.cuda.synchronize(); scalar=np.concatenate(parts); scoring=time.perf_counter()-start
    predictions={}
    for view in VIEWS:
        index=ids[view]; scores=scalar[index]; good=directions[index]
        assert (good.sum(1)==1).all()
        predictions[view]=dict(scores=scores,choice=scores.argmax(1),goal_name_rule=mentions[index].argmax(1),
            goal_name_flags=mentions[index],direction_rule=good.argmax(1),shortest_rule=lengths[index].argmin(1),
            longest_rule=lengths[index].argmax(1))
    return predictions,dict(frozen_head_scoring_seconds=scoring,unique_inputs=len(raw),views=len(VIEWS),
        worlds_per_view=len(ids['mixed']),graph_or_oracle_parsed=False,new_encoder_calls=0)

def main():
    check_freeze()
    for n,h in read(OUT/'MODEL-FREEZE.json')['artifacts'].items(): assert sha(OUT/n)==h
    pred,cost=compute(); names=[]
    for v in VIEWS:
        name=v+'-PREDICTIONS.npz'
        with (OUT/name).open('xb') as f: np.savez(f,**pred[v])
        names.append(name)
    write(OUT/'INFERENCE-COST.json',cost); names.append('INFERENCE-COST.json')
    write(OUT/'PREDICTION-COMMIT.json',dict(status='COMMITTED_BEFORE_NEW_EVAL_ORACLE_SCORING',
        files={n:sha(OUT/n) for n in names},model_freeze_sha256=sha(OUT/'MODEL-FREEZE.json'),
        training_updates=0,graph_or_oracle_parsed=False,full_graph_oracle_used_for_selection=False,
        direction_checker_is_separate_baseline=True,protected_evaluation_opened=False))
    print('PREDICTIONS_COMMITTED',flush=True)

if __name__=='__main__': main()
