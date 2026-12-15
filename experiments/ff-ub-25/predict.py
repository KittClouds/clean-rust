"""Input-only rollout worker. Does not read EVAL-ORACLE or import the oracle/generator."""
import time

import numpy as np
import torch

from common import *
from run import Selector,Direct
from extract import configure
from executor import execute


def compute():
    configure(); public=list(rows(OUT/'PUBLIC.jsonl'))
    ids=np.load(OUT/'STATE-FEATURE-IDS.npy',mmap_mode='r')
    results={}; cost={}; logits={}
    for arm in ('SELECTOR','UNTRAINED','DIRECT'):
        selector=arm!='DIRECT'; name='SELECTOR' if selector else 'DIRECT'
        model=(Selector() if selector else Direct()).to('cuda')
        checkpoint=name+('-INITIAL.pt' if arm=='UNTRAINED' else '-head.pt')
        model.load_state_dict(torch.load(OUT/checkpoint,weights_only=True,map_location='cpu')['state'])
        model.eval(); model.requires_grad_(False)
        scale=np.load(OUT/(name+'-SCALER.npz'))
        raw=np.load(OUT/('PREMISE-FEATURES.npy' if selector else 'DIRECT-FEATURES.npy'),mmap_mode='r')
        x=(np.asarray(raw)-scale['mean'])/scale['std']; outputs=[]
        torch.cuda.synchronize(); started=time.perf_counter()
        with torch.inference_mode():
            for begin in range(0,len(x),64): outputs.append(model(torch.as_tensor(x[begin:begin+64],device='cuda')).cpu().numpy())
        torch.cuda.synchronize(); encoded=np.concatenate(outputs)
        if selector:
            # Every public state scored without oracle paths. Goal state is never queried.
            scores=encoded[np.maximum(ids,0)]
            all_logits=np.concatenate((scores,np.full((*scores.shape[:2],1),float(model.stop_bias.detach().cpu()),np.float32)),2)
            all_logits[ids[:,:,0]<0]=0
            logits[arm]=all_logits
            pred=all_logits.argmax(2)
            results[arm]=[dict(case_id=r['case_id'],**execute(r,lambda c,wi=i:int(pred[wi,c]))) for i,r in enumerate(public)]
        else:
            logits[arm]=encoded
            results[arm]=[dict(case_id=r['case_id'],label=int(encoded[i].argmax())) for i,r in enumerate(public)]
        cost[arm]=dict(head_and_rollout_seconds=time.perf_counter()-started,rows=len(public),
                       checkpoint_sha256=sha(OUT/checkpoint))
    # Input-only uniform choice control; the same executor cannot repair its decisions.
    results['RANDOM']=[dict(case_id=r['case_id'],**execute(r,lambda c,wi=i:stable([SEED,'uniform',wi,c])%13))
                       for i,r in enumerate(public)]
    return results,logits,cost


def main():
    check_freeze()
    for n,d in read(OUT/'MODEL-FREEZE.json')['artifacts'].items(): assert sha(OUT/n)==d
    results,logits,cost=compute()
    for arm,values in results.items(): jsonl(OUT/(arm+'-PREDICTIONS.jsonl'),values)
    for arm,value in logits.items(): save_npy(OUT/(arm+'-LOGITS.npy'),value)
    write(OUT/'INFERENCE-COST.json',cost)
    names=[a+'-PREDICTIONS.jsonl' for a in results]+[a+'-LOGITS.npy' for a in logits]+['INFERENCE-COST.json']
    write(OUT/'PREDICTION-COMMIT.json',dict(status='PREDICTIONS_COMMITTED_BEFORE_SCORING',
        files={n:sha(OUT/n) for n in names},model_freeze_sha256=sha(OUT/'MODEL-FREEZE.json'),
        oracle_or_generator_imported=False,oracle_files_opened=False,protected_evaluation_opened=False))
    print('PREDICTIONS_COMMITTED',flush=True)


if __name__=='__main__': main()
