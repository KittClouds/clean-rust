"""Frozen input-only rollout worker, no teacher/oracle/generator imports."""
import time
import numpy as np
import torch
from common import *
from extract import configure
from executor import execute

def compute():
    configure(); public=list(rows(OUT/'PUBLIC.jsonl')); ids=np.load(OUT/'STATE-FEATURE-IDS.npy',mmap_mode='r')
    Selector=frozen('predict',UB26).Selector
    scale=np.load(OUT/'SELECTOR-SCALER.npz'); results={}; logits={}; costs={}
    for modelname in MODELS:
        model=Selector().to('cuda')
        model.load_state_dict(torch.load(OUT/(modelname+'-head.pt'),weights_only=True,map_location='cpu')['state'])
        model.eval(); model.requires_grad_(False)
        for a in ARMS:
            key=modelname+'-'+a; raw=np.load(OUT/(a+'-FEATURES.npy'),mmap_mode='r')
            x=(np.asarray(raw)-scale['mean'])/scale['std']; encoded=[]
            torch.cuda.synchronize(); started=time.perf_counter()
            with torch.inference_mode():
                for start in range(0,len(x),64): encoded.append(model(torch.as_tensor(x[start:start+64],device='cuda')).cpu().numpy())
            torch.cuda.synchronize(); scores=np.concatenate(encoded)[np.maximum(ids,0)]
            values=np.concatenate((scores,np.full((*scores.shape[:2],1),float(model.stop_bias.detach().cpu()),np.float32)),2)
            values[ids[:,:,0]<0]=0; assert np.isfinite(values).all(); choices=values.argmax(2)
            results[key]=[dict(case_id=r['case_id'],**execute(r,lambda c,wi=i:int(choices[wi,c]))) for i,r in enumerate(public)]
            logits[key]=values
            costs[key]=dict(head_and_rollout_seconds=time.perf_counter()-started,all_roots=len(public),EVAL_roots=720,
                unique_contexts=len(x),checkpoint_sha256=sha(OUT/(modelname+'-head.pt')))
    return results,logits,costs

def main():
    check_freeze()
    for n,h in read(OUT/'MODEL-FREEZE.json')['artifacts'].items(): assert sha(OUT/n)==h
    predictions,logits,costs=compute(); names=[]
    for k in predictions:
        jsonl(OUT/(k+'-PREDICTIONS.jsonl'),predictions[k]); save_npy(OUT/(k+'-LOGITS.npy'),logits[k])
        names.extend([k+'-PREDICTIONS.jsonl',k+'-LOGITS.npy'])
    write(OUT/'INFERENCE-COST.json',costs); names.append('INFERENCE-COST.json')
    write(OUT/'PREDICTION-COMMIT.json',dict(status='COMMITTED_BEFORE_NEW_EVAL_ORACLE_SCORING',
        files={n:sha(OUT/n) for n in names},model_freeze_sha256=sha(OUT/'MODEL-FREEZE.json'),
        teacher_or_oracle_parsed=False,oracle_or_generator_imported=False,protected_evaluation_opened=False))
    print('PREDICTIONS_COMMITTED',flush=True)

if __name__=='__main__': main()
