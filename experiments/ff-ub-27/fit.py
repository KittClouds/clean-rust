"""One convex linear multiclass probe, TRAIN-only, no production changes."""
import time
import numpy as np
import torch
from common import *
from extract import configure

def fit():
    configure(); records=list(rows(OUT/'TRAIN-PROBE-TEACHER.jsonl'))
    assert all(r['split']=='TRAIN' for r in records)
    ids=np.load(OUT/'MENU-FEATURE-IDS.npy',mmap_mode='r'); scale=np.load(OUT/'SELECTOR-SCALER.npz')
    features=[]; labels=[]
    for a in ARMS:
        x=np.load(OUT/(a+'-FEATURES.npy'),mmap_mode='r')
        features.extend(np.asarray(x[ids[r['menu_index'],r['candidate']]],np.float64) for r in records)
        labels.extend(r['label'] for r in records)
    x=torch.from_numpy((np.asarray(features)-scale['mean'])/scale['std'])
    y=torch.tensor(labels,dtype=torch.long); assert len(y)==1080
    weight=torch.zeros((3,1536),dtype=torch.float64,requires_grad=True)
    bias=torch.zeros(3,dtype=torch.float64,requires_grad=True)
    opt=torch.optim.LBFGS([weight,bias],lr=1,max_iter=1000,max_eval=1250,
        tolerance_grad=1e-7,tolerance_change=1e-9,history_size=100,line_search_fn='strong_wolfe')
    curve=[]; started=time.perf_counter()
    def closure():
        opt.zero_grad(); logits=x@weight.T+bias
        ce=torch.nn.functional.cross_entropy(logits,y)
        loss=ce+.5*weight.square().sum()/len(y); loss.backward()
        curve.append(dict(evaluation=len(curve),loss=float(loss.detach()),CE=float(ce.detach()),
            gradient_max=float(max(weight.grad.abs().max(),bias.grad.abs().max()))))
        return loss
    opt.step(closure); closure()
    with torch.no_grad(): accuracy=float(((x@weight.T+bias).argmax(1)==y).double().mean())
    assert len(curve)<1250 and np.isfinite(curve[-1]['loss'])
    return dict(weight=weight.detach().numpy(),bias=bias.detach().numpy()),dict(
        status='FIT_COMPLETE',TRAIN_examples=len(y),parameters=4611,TRAIN_accuracy=accuracy,
        objective='meanCE+.5*||W||^2/N',optimizer='CPU FP64 LBFGS strong_wolfe',
        optimizer_iterations=int(opt.state[weight]['n_iter']),closure_evaluations=len(curve),
        curve=curve,seconds=time.perf_counter()-started,fixed_C=1,
        torch=torch.__version__,numpy=np.__version__,EVAL_truth_opened=False,backbone_updated=False)

def main():
    check_freeze(); parameters,receipt=fit()
    with (OUT/'LINEAR-PROBE.npz').open('xb') as f: np.savez(f,**parameters)
    write(OUT/'FIT.json',receipt)
    write(OUT/'MODEL-FREEZE.json',dict(artifacts={n:sha(OUT/n) for n in ('LINEAR-PROBE.npz','SELECTOR-head.pt','SELECTOR-SCALER.npz')},
        selection='One fixed TRAIN-only fit',backbone_frozen=True,production_selector_frozen=True,
        executor_sha256=sha(UB25/'source'/'executor.py'),parameters=4611))
    print('LINEAR_FIT',receipt['TRAIN_accuracy'],receipt['optimizer_iterations'],receipt['seconds'],flush=True)

if __name__=='__main__': main()
