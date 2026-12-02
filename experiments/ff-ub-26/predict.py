"""Input-only frozen scorer; no oracle, generation, semantic parser or fitting."""
import time
import numpy as np
import torch
from torch import nn
from common import *
from extract import configure
from executor import execute

class Selector(nn.Module):
    def __init__(self):
        super().__init__()
        self.net=nn.Sequential(nn.Linear(1536,64),nn.GELU(),nn.Dropout(.1),nn.Linear(64,1))
        self.stop_bias=nn.Parameter(torch.zeros(()))
    def forward(self,x): return self.net(x).squeeze(-1)

def compute():
    configure(); public=list(rows(OUT/'PUBLIC.jsonl'))
    ids=np.load(OUT/'STATE-FEATURE-IDS.npy',mmap_mode='r')
    model=Selector().to('cuda')
    model.load_state_dict(torch.load(OUT/'SELECTOR-head.pt',weights_only=True,map_location='cpu')['state'])
    model.eval(); model.requires_grad_(False)
    assert sum(p.numel() for p in model.parameters())==98434
    scale=np.load(OUT/'SELECTOR-SCALER.npz'); results={}; logits={}; costs={}
    for arm in ARMS:
        raw=np.load(OUT/(arm+'-FEATURES.npy'),mmap_mode='r')
        x=(np.asarray(raw)-scale['mean'])/scale['std']; parts=[]
        torch.cuda.synchronize(); start=time.perf_counter()
        with torch.inference_mode():
            for begin in range(0,len(x),64):
                parts.append(model(torch.as_tensor(x[begin:begin+64],device='cuda')).cpu().numpy())
        torch.cuda.synchronize(); encoded=np.concatenate(parts)
        scores=encoded[np.maximum(ids,0)]
        values=np.concatenate((scores,np.full((*scores.shape[:2],1),float(model.stop_bias.detach().cpu()),np.float32)),2)
        values[ids[:,:,0]<0]=0; assert np.isfinite(values).all()
        choices=values.argmax(2)
        pred=[dict(case_id=r['case_id'],**execute(r,lambda c,wi=i:int(choices[wi,c]))) for i,r in enumerate(public)]
        results[arm]=pred; logits[arm]=values
        costs[arm]=dict(head_and_rollout_seconds=time.perf_counter()-start,roots=len(public),
            unique_contexts=len(x),all_public_candidate_states=int((ids>=0).sum()))
    return results,logits,costs

def main():
    check_freeze()
    for n,h in read(OUT/'MODEL-FREEZE.json')['artifacts'].items(): assert sha(OUT/n)==h
    results,logits,costs=compute()
    for arm in ARMS:
        jsonl(OUT/(arm+'-PREDICTIONS.jsonl'),results[arm]); save_npy(OUT/(arm+'-LOGITS.npy'),logits[arm])
    write(OUT/'INFERENCE-COST.json',costs)
    names=[a+s for a in ARMS for s in ('-PREDICTIONS.jsonl','-LOGITS.npy')]+['INFERENCE-COST.json']
    write(OUT/'PREDICTION-COMMIT.json',dict(status='COMMITTED_BEFORE_ORACLE_SCORING',
        files={n:sha(OUT/n) for n in names},model_freeze_sha256=sha(OUT/'MODEL-FREEZE.json'),
        oracle_or_generator_imported=False,oracle_files_opened=False,training_updates=0,
        protected_evaluation_opened=False))
    print('PREDICTIONS_COMMITTED',flush=True)

if __name__=='__main__': main()
