"""Input-only pointwise scores, mixed competition and unchanged execution."""
import time
import numpy as np
import torch
from common import *
from extract import configure
from executor import execute

def compute():
    configure(); public=list(rows(OUT/'PUBLIC.jsonl'))
    ids=np.load(OUT/'STATE-FEATURE-IDS.npy',mmap_mode='r'); syntax=np.load(OUT/'SYNTAX-ASSIGNMENTS.npy',mmap_mode='r')
    Selector=frozen('predict',UB26).Selector; model=Selector().to('cuda')
    model.load_state_dict(torch.load(OUT/'SELECTOR-head.pt',weights_only=True,map_location='cpu')['state'])
    model.eval(); model.requires_grad_(False); scale=np.load(OUT/'SELECTOR-SCALER.npz')
    scalar=[]; costs={}
    for a in ARMS:
        raw=np.load(OUT/(a+'-FEATURES.npy'),mmap_mode='r'); x=(np.asarray(raw)-scale['mean'])/scale['std']
        parts=[]; torch.cuda.synchronize(); start=time.perf_counter()
        with torch.inference_mode():
            for b in range(0,len(x),64): parts.append(model(torch.as_tensor(x[b:b+64],device='cuda')).cpu().numpy())
        torch.cuda.synchronize(); scalar.append(np.concatenate(parts))
        costs[a]=dict(head_seconds=time.perf_counter()-start,unique_contexts=len(x),new_encoder_calls=0)
    catalog_scores=np.stack(scalar); uniform=catalog_scores[:,np.maximum(ids,0)]
    choiceforms=np.broadcast_to(syntax[:,None,:],ids.shape)
    mixed=np.take_along_axis(uniform,choiceforms[None],axis=0)[0]
    allscores={a:uniform[i] for i,a in enumerate(ARMS)}; allscores['mixed']=mixed
    predictions={}; logits={}; stop=float(model.stop_bias.detach().cpu())
    for condition in CONDITIONS:
        start=time.perf_counter(); scores=allscores[condition]
        values=np.concatenate((scores,np.full((*scores.shape[:2],1),stop,np.float32)),2)
        values[ids[:,:,0]<0]=0; assert np.isfinite(values).all(); choices=values.argmax(2)
        predictions[condition]=[dict(case_id=r['case_id'],**execute(r,lambda c,wi=i:int(choices[wi,c]))) for i,r in enumerate(public)]
        logits[condition]=values
        costs.setdefault(condition,{})['logit_assembly_and_rollout_seconds']=time.perf_counter()-start
    return predictions,logits,catalog_scores,costs

def main():
    check_freeze()
    for n,h in read(OUT/'MODEL-FREEZE.json')['artifacts'].items(): assert sha(OUT/n)==h
    predictions,logits,scores,costs=compute(); names=[]
    for condition in CONDITIONS:
        jsonl(OUT/(condition+'-PREDICTIONS.jsonl'),predictions[condition])
        save_npy(OUT/(condition+'-LOGITS.npy'),logits[condition]); names.extend([condition+'-PREDICTIONS.jsonl',condition+'-LOGITS.npy'])
    save_npy(OUT/'CATALOG-SCORES.npy',scores); write(OUT/'INFERENCE-COST.json',costs)
    names.extend(['CATALOG-SCORES.npy','INFERENCE-COST.json'])
    write(OUT/'PREDICTION-COMMIT.json',dict(status='COMMITTED_BEFORE_NEW_ORACLE_SCORING',
        files={n:sha(OUT/n) for n in names},model_freeze_sha256=sha(OUT/'MODEL-FREEZE.json'),
        training_updates=0,teacher_or_oracle_parsed=False,oracle_or_generator_imported=False,protected_evaluation_opened=False))
    print('PREDICTIONS_COMMITTED',flush=True)

if __name__=='__main__': main()
