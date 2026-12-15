"""Feature-only readouts and public menu assembly; no teacher/truth imports."""
import time
import numpy as np
import torch
from common import *
from extract import configure

def compute():
    configure(); linear=np.load(OUT/'LINEAR-PROBE.npz'); scale=np.load(OUT/'SELECTOR-SCALER.npz')
    selector=frozen('predict',UB26).Selector()
    selector.load_state_dict(torch.load(OUT/'SELECTOR-head.pt',weights_only=True,map_location='cpu')['state'])
    selector.eval(); selector.requires_grad_(False)
    ids=np.load(OUT/'MENU-FEATURE-IDS.npy',mmap_mode='r'); predictions={}; catalog_logits={}; costs={}
    for a in ARMS:
        raw=np.load(OUT/(a+'-FEATURES.npy'),mmap_mode='r'); start=time.perf_counter()
        z=(np.asarray(raw,np.float64)-scale['mean'])/scale['std']
        logits=z@linear['weight'].T+linear['bias']; exp=np.exp(logits-logits.max(1,keepdims=True)); prob=exp/exp.sum(1,keepdims=True)
        with torch.inference_mode():
            # Match parent arithmetic: FP32 standardization followed by its exact head.
            x=(np.asarray(raw)-scale['mean'])/scale['std']
            scalar=selector(torch.from_numpy(x)).numpy()
            stop=float(selector.stop_bias)
        menu_prob=prob[ids]; roles=menu_prob.argmax(2); outgoing=menu_prob[:,:,0]
        probe_choice=np.where((roles==0).any(1),outgoing.argmax(1),12)
        production=np.concatenate((scalar[ids],np.full((len(ids),1),stop,np.float32)),1)
        predictions[a]=dict(roles=roles,probe_choice=probe_choice,unrestricted_choice=outgoing.argmax(1),
            production_choice=production.argmax(1),production_logits=production,probabilities=prob)
        catalog_logits[a]=logits
        costs[a]=dict(seconds=time.perf_counter()-start,menus=len(ids),unique_contexts=len(raw),device='CPU',new_backbone_calls=0)
    return predictions,catalog_logits,costs

def main():
    check_freeze()
    for n,h in read(OUT/'MODEL-FREEZE.json')['artifacts'].items(): assert sha(OUT/n)==h
    predictions,logits,costs=compute(); names=[]
    for a in ARMS:
        n=a+'-PREDICTIONS.npz'
        with (OUT/n).open('xb') as f: np.savez(f,**predictions[a],linear_logits=logits[a])
        names.append(n)
    write(OUT/'INFERENCE-COST.json',costs); names.append('INFERENCE-COST.json')
    write(OUT/'PREDICTION-COMMIT.json',dict(status='COMMITTED_BEFORE_EVAL_TRUTH_SCORING',files={n:sha(OUT/n) for n in names},
        model_freeze_sha256=sha(OUT/'MODEL-FREEZE.json'),teacher_or_truth_opened=False,production_updates=0,protected_evaluation_opened=False))
    print('PREDICTIONS_COMMITTED',flush=True)

if __name__=='__main__': main()
