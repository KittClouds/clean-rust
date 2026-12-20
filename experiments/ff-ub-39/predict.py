"""Frozen input-only logits and verified sequential rollouts;no oracle imports."""
import time
import numpy as np
import torch
from common import *
from extract import configure
from runtime import execute_world

def load_heads():
    configure(); Selector=frozen('predict',UB26).Selector; Scorer=frozen('run',UB31).Scorer
    selector=Selector().to('cuda'); pooled=Scorer().to('cuda')
    selector.load_state_dict(torch.load(OUT/'SELECTOR-head.pt',weights_only=True,map_location='cpu')['state'])
    pooled.load_state_dict(torch.load(OUT/'SCORER-head.pt',weights_only=True,map_location='cpu')['state'])
    for model in (selector,pooled): model.eval(); model.requires_grad_(False)
    assert sum(p.numel() for p in selector.parameters())==98434
    assert sum(p.numel() for p in pooled.parameters())==98433
    return selector,pooled

def score_array(model,x):
    parts=[]
    with torch.inference_mode():
        for i in range(0,len(x),64): parts.append(model(torch.as_tensor(x[i:i+64],device='cuda')).cpu().numpy())
    return np.concatenate(parts)

def compute():
    selector,pooled=load_heads(); worlds=list(rows(OUT/'PUBLIC-GRAPHS.jsonl'))
    ids=np.load(OUT/'STATE-FEATURE-IDS.npy',mmap_mode='r'); scale=np.load(OUT/'SELECTOR-SCALER.npz')
    scalar=[]; costs={}
    for a in FORMS:
        raw=np.load(OUT/(a+'-FEATURES.npy'),mmap_mode='r'); x=(np.asarray(raw)-scale['mean'])/scale['std']
        torch.cuda.synchronize(); start=time.perf_counter(); scalar.append(score_array(selector,x)); torch.cuda.synchronize()
        costs[a]=dict(cached_vector_scoring_seconds=time.perf_counter()-start,unique_inputs=len(x))
    scores=np.stack(scalar); uniform=scores[:,np.maximum(ids,0)]
    syntax=np.array([r['public_statement_forms'] for r in worlds])
    syntax_index=np.array([[FORMS.index(a) for a in row] for row in syntax])
    mixed=np.take_along_axis(uniform,np.broadcast_to(syntax_index[:,None,:],ids.shape)[None],axis=0)[0]
    local={a:uniform[i] for i,a in enumerate(FORMS)}; local['mixed']=mixed
    stop=float(selector.stop_bias.detach().cpu()); logits={}; predictions={}
    for condition in CONDITIONS:
        values=np.concatenate((local[condition],np.full((*ids.shape[:2],1),stop,np.float32)),axis=2)
        values[ids[:,:,0]<0]=0; assert np.isfinite(values).all(); choices=values.argmax(2)
        start=time.perf_counter()
        def rollout(i,row):
            def choose(current):
                assert (ids[i,current]>=0).all(),'unexpected excluded current'
                return int(choices[i,current])
            return execute_world(row,choose)
        predictions[condition]=[rollout(i,row) for i,row in enumerate(worlds)]; logits[condition]=values
        costs.setdefault(condition,{})['cached_rollout_seconds']=time.perf_counter()-start
    raw=np.load(OUT/'FEATURES.npy',mmap_mode='r'); scale=np.load(OUT/'TRAIN-SCALER.npz')
    x=(np.asarray(raw)-scale['mean'])/scale['std']; torch.cuda.synchronize(); start=time.perf_counter()
    pooled_scores=score_array(pooled,x); torch.cuda.synchronize()
    costs['pooled']=dict(cached_vector_scoring_seconds=time.perf_counter()-start,unique_inputs=len(x))
    costs['stop_bias']=stop; costs['all_costs_here_exclude_encoder']=True
    assert np.isfinite(pooled_scores).all()
    return predictions,logits,scores,pooled_scores,costs

def main():
    check_freeze()
    for n,h in read(OUT/'MODEL-FREEZE.json')['artifacts'].items(): assert sha(OUT/n)==h
    predictions,logits,scores,pooled,costs=compute(); names=[]
    for c in CONDITIONS:
        jsonl(OUT/(c+'-PREDICTIONS.jsonl'),predictions[c]); save_npy(OUT/(c+'-LOGITS.npy'),logits[c])
        names += [c+'-PREDICTIONS.jsonl',c+'-LOGITS.npy']
    for name,value in (('CATALOG-SCORES.npy',scores),('POOLED-SCORES.npy',pooled)): save_npy(OUT/name,value); names.append(name)
    write(OUT/'INFERENCE-COST.json',costs); names.append('INFERENCE-COST.json')
    write(OUT/'PREDICTION-COMMIT.json',dict(status='COMMITTED_BEFORE_EVAL_ORACLE_SCORING',
        files={n:sha(OUT/n) for n in names},model_freeze_sha256=sha(OUT/'MODEL-FREEZE.json'),
        oracle_or_generator_imported=False,oracle_files_opened=False,training_updates=0,protected_evaluation_opened=False))
    print('PREDICTIONS_COMMITTED',flush=True)

if __name__=='__main__': main()
