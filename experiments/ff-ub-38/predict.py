"""Only frozen feature matrices and checkpoints enter prediction, never graphs/oracle."""
import time
import numpy as np
import torch
from common import *
from extract import configure

def compute():
    configure(); raw=np.load(OUT/'FEATURES.npy',mmap_mode='r'); scale=np.load(OUT/'TRAIN-SCALER.npz')
    x=(np.asarray(raw)-scale['mean'])/scale['std']
    p=np.load(OUT/'LINEAR-PROBE.npz'); start=time.perf_counter()
    linear=np.asarray(x,np.float64)@p['weight']+p['bias']; linear_seconds=time.perf_counter()-start
    Scorer=frozen('run',UB31).Scorer; model=Scorer().to('cuda')
    model.load_state_dict(torch.load(OUT/'SCORER-head.pt',weights_only=True,map_location='cpu')['state'])
    model.eval(); model.requires_grad_(False)
    assert sum(q.numel() for q in model.parameters())==98433
    torch.cuda.synchronize(); start=time.perf_counter(); parts=[]
    with torch.inference_mode():
        for begin in range(0,len(x),64): parts.append(model(torch.as_tensor(x[begin:begin+64],device='cuda')).cpu().numpy())
    torch.cuda.synchronize(); old=np.concatenate(parts)
    assert np.isfinite(linear).all() and np.isfinite(old).all()
    return dict(probe=linear,production=old),dict(unique_inputs=len(x),probe_CPU_seconds=linear_seconds,
        frozen_production_GPU_seconds=time.perf_counter()-start,probe_parameters=1537,production_parameters=98433,
        training_graphs_or_EVAL_oracle_parsed=False,threshold=0,probe_menu_rule='Unrestricted argmax of two logits')

def main():
    check_freeze()
    for n,h in read(OUT/'MODEL-FREEZE.json')['artifacts'].items(): assert sha(OUT/n)==h
    p,cost=compute()
    with (OUT/'PREDICTIONS.npz').open('xb') as f: np.savez(f,**p)
    write(OUT/'INFERENCE-COST.json',cost)
    write(OUT/'PREDICTION-COMMIT.json',dict(status='COMMITTED_BEFORE_EVAL_ORACLE_SCORING',
        files={n:sha(OUT/n) for n in ('PREDICTIONS.npz','INFERENCE-COST.json')},
        model_freeze_sha256=sha(OUT/'MODEL-FREEZE.json'),EVAL_truth_opened=False,protected_evaluation_opened=False))
    print('PREDICTIONS_COMMITTED',flush=True)

if __name__=='__main__': main()
