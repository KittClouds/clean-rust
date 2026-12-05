"""Commit frozen head outputs before opening the independent EVAL oracle."""
import time
import numpy as np
import torch
from common import *
from extract import configure

def compute():
    configure(); Scorer=frozen('run',UB31).Scorer
    raw=np.load(OUT/'FEATURES.npy',mmap_mode='r'); scale=np.load(OUT/'TRAIN-SCALER.npz')
    x=(np.asarray(raw)-scale['mean'])/scale['std']; predictions={}; costs={}
    for arm in ARMS:
        model=Scorer().to('cuda'); model.load_state_dict(torch.load(OUT/(arm+'-head.pt'),weights_only=True,map_location='cpu')['state'])
        model.eval(); model.requires_grad_(False); assert sum(p.numel() for p in model.parameters())==98433
        torch.cuda.synchronize(); start=time.perf_counter(); parts=[]
        with torch.inference_mode():
            for begin in range(0,len(x),64): parts.append(model(torch.as_tensor(x[begin:begin+64],device='cuda')).cpu().numpy())
        torch.cuda.synchronize(); predictions[arm]=np.concatenate(parts); assert np.isfinite(predictions[arm]).all()
        costs[arm]=dict(seconds=time.perf_counter()-start,unique_inputs=len(x),parameters=98433)
    return predictions,dict(arms=costs,graph_or_oracle_parsed=False,no_new_encoder_calls=True)

def main():
    check_freeze(); freeze=read(OUT/'MODEL-FREEZE.json')
    assert freeze['status']=='HEADS_FROZEN_BEFORE_EVAL_SCORING'
    for n,h in freeze['artifacts'].items(): assert sha(OUT/n)==h
    pred,cost=compute()
    with (OUT/'PREDICTIONS.npz').open('xb') as f: np.savez(f,**pred)
    write(OUT/'INFERENCE-COST.json',cost)
    write(OUT/'PREDICTION-COMMIT.json',dict(status='COMMITTED_BEFORE_EVAL_ORACLE_SCORING',
        files={n:sha(OUT/n) for n in ('PREDICTIONS.npz','INFERENCE-COST.json')},model_freeze_sha256=sha(OUT/'MODEL-FREEZE.json'),
        EVAL_truth_opened=False,protected_evaluation_opened=False))
    print('PREDICTIONS_COMMITTED',flush=True)

if __name__=='__main__': main()
