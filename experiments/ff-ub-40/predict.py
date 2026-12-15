"""Input-only scores and unchanged fresh/historical execution;no oracle imports."""
import time
import numpy as np
import torch
from common import *
from extract import configure
from runtime import execute_world,executor

def compute():
    configure(); Selector=frozen('predict',UB26).Selector
    fresh=list(rows(OUT/'PUBLIC-GRAPHS.jsonl')); history=list(rows(OUT/'HISTORICAL-PUBLIC.jsonl'))
    syntax=dict(FRESH=[r['public_statement_forms'] for r in fresh],HISTORY=list(rows(OUT/'HISTORICAL-SYNTAX.jsonl')))
    ids={domain:np.load(OUT/(domain+'-STATE-IDS.npy'),mmap_mode='r') for domain in ('FRESH','HISTORY')}
    raw=np.stack([np.load(OUT/(a+'-FEATURES.npy'),mmap_mode='r') for a in FORMS]); scale=np.load(OUT/'SELECTOR-SCALER.npz')
    x=(raw-scale['mean'])/scale['std']; predictions={}; logits={}; scores={}; costs={}
    for arm in MODELS:
        model=Selector().to('cuda'); model.load_state_dict(torch.load(OUT/(arm+'-head.pt'),weights_only=True,map_location='cpu')['state'])
        model.eval(); model.requires_grad_(False); parts=[]; torch.cuda.synchronize(); start=time.perf_counter()
        with torch.inference_mode():
            for form in range(3):
                z=[]
                for begin in range(0,len(x[form]),64): z.append(model(torch.as_tensor(x[form,begin:begin+64],device='cuda')).cpu().numpy())
                parts.append(np.concatenate(z))
        torch.cuda.synchronize(); scalar=np.stack(parts); scores[arm]=scalar
        costs[arm]=dict(cached_head_seconds=time.perf_counter()-start,stop_bias=float(model.stop_bias.detach().cpu()))
        for domain,public in (('FRESH',fresh),('HISTORY',history)):
            index=ids[domain]; uniform=scalar[:,np.maximum(index,0)]
            ff=np.array([[FORMS.index(a) for a in row] for row in syntax[domain]])
            mixed=np.take_along_axis(uniform,np.broadcast_to(ff[:,None,:],index.shape)[None],0)[0]
            candidates={a:uniform[i] for i,a in enumerate(FORMS)}; candidates['mixed']=mixed
            for condition in CONDITIONS:
                name=arm+'|'+domain+'|'+condition
                values=np.concatenate((candidates[condition],np.full((*index.shape[:2],1),costs[arm]['stop_bias'],np.float32)),axis=2)
                values[index[:,:,0]<0]=0; assert np.isfinite(values).all(); choices=values.argmax(2); result=[]
                for wi,row in enumerate(public):
                    def choose(current):
                        assert (index[wi,current]>=0).all(); return int(choices[wi,current])
                    if domain=='FRESH': p=execute_world(row,choose)
                    else:
                        p=dict(case_id=row['case_id'],**executor().execute(row,choose)); assert executor().verify_proof(row,p)
                    result.append(p)
                predictions[name]=result; logits[name]=values
    return predictions,logits,scores,costs

def main():
    check_freeze()
    for n,h in read(OUT/'MODEL-FREEZE.json')['artifacts'].items(): assert sha(OUT/n)==h
    predictions,logits,scores,costs=compute(); names=[]
    for name,p in predictions.items():
        file=name.replace('|','-'); jsonl(OUT/(file+'-PREDICTIONS.jsonl'),p); save_npy(OUT/(file+'-LOGITS.npy'),logits[name])
        names += [file+'-PREDICTIONS.jsonl',file+'-LOGITS.npy']
    with (OUT/'CATALOG-SCORES.npz').open('xb') as f: np.savez(f,**scores)
    write(OUT/'INFERENCE-COST.json',costs); names+=['CATALOG-SCORES.npz','INFERENCE-COST.json']
    write(OUT/'PREDICTION-COMMIT.json',dict(status='COMMITTED_BEFORE_EVAL_ORACLE_SCORING',
        files={n:sha(OUT/n) for n in names},model_freeze_sha256=sha(OUT/'MODEL-FREEZE.json'),
        oracle_or_generator_imported=False,oracle_files_opened=False,protected_evaluation_opened=False))
    print('PREDICTIONS_COMMITTED',flush=True)

if __name__=='__main__': main()
