"""Oracle-free pointwise scorer; candidate count alone changes argmax width."""
import time
import numpy as np
import torch
from common import *
from extract import configure
from runtime import executor

def compute():
    configure(); Selector=frozen('predict',UB26).Selector
    model=Selector().to('cuda'); model.load_state_dict(torch.load(OUT/'UB40-head.pt',weights_only=True,map_location='cpu')['state'])
    model.eval(); model.requires_grad_(False); assert sum(p.numel() for p in model.parameters())==98434
    raw=np.stack([np.load(OUT/(a+'-FEATURES.npy'),mmap_mode='r') for a in FORMS]); scale=np.load(OUT/'SELECTOR-SCALER.npz')
    x=(raw-scale['mean'])/scale['std']; scalar=[]; torch.cuda.synchronize(); started=time.perf_counter()
    with torch.inference_mode():
        for form in range(3):
            parts=[]
            for begin in range(0,len(x[form]),64): parts.append(model(torch.as_tensor(x[form,begin:begin+64],device='cuda')).cpu().numpy())
            scalar.append(np.concatenate(parts))
    torch.cuda.synchronize(); scalar=np.stack(scalar); stop=float(model.stop_bias.detach().cpu())
    cost=dict(cached_catalog_head_seconds=time.perf_counter()-started,stop_bias=stop,parameters=98434)
    predictions={}; logits={}
    for n in COUNTS:
        public=list(rows(OUT/('PUBLIC-'+str(n)+'.jsonl'))); index=np.load(OUT/('N'+str(n)+'-STATE-IDS.npy'),mmap_mode='r')
        uniform=scalar[:,np.maximum(index,0)]
        ff=np.array([[FORMS.index(a) for a in r['public_statement_forms']] for r in public])
        mixed=np.take_along_axis(uniform,np.broadcast_to(ff[:,None,:],index.shape)[None],0)[0]
        byform={a:uniform[i] for i,a in enumerate(FORMS)}; byform['mixed']=mixed
        for condition in CONDITIONS:
            name='N'+str(n)+'|'+condition
            values=np.concatenate((byform[condition],np.full((*index.shape[:2],1),stop,np.float32)),axis=2)
            values[index[:,:,0]<0]=0; assert np.isfinite(values).all(); choice=values.argmax(2); result=[]
            for ri,row in enumerate(public):
                def choose(current):
                    assert (index[ri,current]>=0).all(); return int(choice[ri,current])
                p=dict(case_id=row['case_id'],**executor().execute(row,choose)); assert executor().verify_proof(row,p)
                result.append(p)
            predictions[name]=result; logits[name]=values
    return predictions,logits,scalar,cost

def main():
    check_freeze()
    for n,h in read(OUT/'MODEL-FREEZE.json')['artifacts'].items(): assert sha(OUT/n)==h
    p,z,s,c=compute(); names=[]
    for name,value in p.items():
        file=name.replace('|','-'); jsonl(OUT/(file+'-PREDICTIONS.jsonl'),value); save_npy(OUT/(file+'-LOGITS.npy'),z[name])
        names += [file+'-PREDICTIONS.jsonl',file+'-LOGITS.npy']
    save_npy(OUT/'CATALOG-SCORES.npy',s); write(OUT/'INFERENCE-COST.json',c)
    names+=['CATALOG-SCORES.npy','INFERENCE-COST.json']
    write(OUT/'PREDICTION-COMMIT.json',dict(status='COMMITTED_BEFORE_EVAL_ORACLE_SCORING',
        files={n:sha(OUT/n) for n in names},model_freeze_sha256=sha(OUT/'MODEL-FREEZE.json'),
        oracle_or_generator_imported=False,oracle_opened=False,protected_evaluation_opened=False))
    print('ALL_NESTED_PREDICTIONS_COMMITTED',flush=True)

if __name__=='__main__': main()
