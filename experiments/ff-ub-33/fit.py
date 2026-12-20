"""One fixed binary linear probe, no head/scaler/backbone repair or EVAL fit."""
import time
import numpy as np
import torch
from common import *
from extract import configure

def fit():
    configure(); records=list(rows(OUT/'TRAIN-TEACHER.jsonl'))
    assert len(records)==4320 and all(r['split']=='TRAIN' for r in records)
    raw=np.load(OUT/'FEATURES.npy',mmap_mode='r'); scale=np.load(OUT/'TRAIN-SCALER.npz')
    # Preserve production FP32 standardization, then use FP64 for convex optimization.
    scaled=(np.asarray(raw)-scale['mean'])/scale['std']
    x=torch.from_numpy(np.asarray(scaled[[r['feature_id'] for r in records]],np.float64))
    y=torch.tensor([r['label'] for r in records],dtype=torch.float64)
    weight=torch.zeros(1536,dtype=torch.float64,requires_grad=True)
    bias=torch.zeros((),dtype=torch.float64,requires_grad=True)
    opt=torch.optim.LBFGS([weight,bias],lr=1,max_iter=1000,max_eval=1250,
        tolerance_grad=1e-7,tolerance_change=1e-9,history_size=100,line_search_fn='strong_wolfe')
    curve=[]; started=time.perf_counter()
    def closure():
        opt.zero_grad(); logits=x@weight+bias
        ce=torch.nn.functional.binary_cross_entropy_with_logits(logits,y)
        loss=ce+.5*weight.square().sum()/len(y); loss.backward()
        curve.append(dict(evaluation=len(curve),loss=float(loss.detach()),BCE=float(ce.detach()),
            gradient_max=float(max(weight.grad.abs().max(),bias.grad.abs().max()))))
        return loss
    opt.step(closure); closure()
    with torch.no_grad(): accuracy=float((((x@weight+bias)>=0)==y.bool()).double().mean())
    assert len(curve)<1250 and np.isfinite(curve[-1]['loss'])
    return dict(weight=weight.detach().numpy(),bias=bias.detach().numpy()),dict(
        status='FIT_COMPLETE',TRAIN_examples=len(y),TRAIN_unique_features=len({r['feature_id'] for r in records}),
        TRAIN_families=120,parameters=1537,TRAIN_accuracy=accuracy,objective='meanBCEWithLogits+.5*||W||^2/N',
        optimizer='CPU FP64 LBFGS strong_wolfe',optimizer_iterations=int(opt.state[weight]['n_iter']),
        closure_evaluations=len(curve),curve=curve,seconds=time.perf_counter()-started,
        fixed_C=1,threshold=0,torch=torch.__version__,numpy=np.__version__,EVAL_truth_opened=False,
        backbone_updated=False,production_head_updated=False,scaler_refitted=False)

def main():
    check_freeze(); parameters,receipt=fit()
    with (OUT/'LINEAR-PROBE.npz').open('xb') as f: np.savez(f,**parameters)
    write(OUT/'FIT.json',receipt)
    write(OUT/'MODEL-FREEZE.json',dict(artifacts={n:sha(OUT/n) for n in
        ('LINEAR-PROBE.npz','SCORER-head.pt','TRAIN-SCALER.npz')},parameters=1537,
        selection='One predetermined TRAIN-only fit;no EVAL checkpoint selection',backbone_frozen=True,
        production_scorer_frozen=True,scaler_refitted=False))
    print('LINEAR_FIT',receipt['TRAIN_accuracy'],receipt['optimizer_iterations'],receipt['seconds'],flush=True)

if __name__=='__main__': main()
