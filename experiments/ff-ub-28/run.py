"""Matched original-objective selectors; only rendering exposure differs."""
import time
import numpy as np
import torch
from torch import nn
from common import *
from extract import configure

Selector=frozen('predict',UB26).Selector

def digest(state):
    return canonical_sha({k:hashlib.sha256(v.detach().cpu().numpy().tobytes()).hexdigest() for k,v in state.items()})

def training_data():
    teacher=list(rows(OUT/'TRAIN-TEACHER.jsonl')); assert len(teacher)==800
    ids=np.load(OUT/'STATE-FEATURE-IDS.npy',mmap_mode='r')
    steps=[]; targets=[]; weights=[]; rootsteps=[]; step_roots=[]
    for ri,t in enumerate(teacher):
        assert t['split']=='TRAIN' and t['world_index']==ri
        rr=[]
        for s in t['oracle_trace']:
            rr.append(len(steps)); steps.append(ids[ri,s['current']]); targets.append(s['target'])
            weights.append(1/len(t['oracle_trace'])); step_roots.append(ri)
        rootsteps.append(rr)
    assert len(steps)==1600
    return dict(sid=np.array(steps,np.int64),targets=np.array(targets,np.int64),weights=np.array(weights,np.float32),
        rootsteps=rootsteps,step_roots=np.array(step_roots,np.int64))

def fit(arm,replay=False):
    configure(); data=training_data(); order=np.load(OUT/'ROOT-SCHEDULE.npy')
    renders=np.load(OUT/(arm+'-RENDER-SCHEDULE.npy')); scale=np.load(OUT/'SELECTOR-SCALER.npz')
    raw=np.stack([np.load(OUT/(a+'-FEATURES.npy')) for a in ARMS])
    x=torch.as_tensor((raw-scale['mean'])/scale['std'],device='cuda')
    torch.manual_seed(SEED); model=Selector().to('cuda')
    state=torch.load(OUT/'SELECTOR-INITIAL.pt',weights_only=True,map_location='cpu')['state']; model.load_state_dict(state)
    initial=digest(model.state_dict()); assert initial==read(UB25/'SELECTOR-FIT.json')['initial_state_sha256']
    opt=torch.optim.AdamW(model.parameters(),lr=.001,weight_decay=.01)
    y=torch.as_tensor(data['targets'],device='cuda'); weights=torch.as_tensor(data['weights'],device='cuda')
    sid=torch.as_tensor(data['sid'],device='cuda'); curve=[]; updates=exposures=decision_exposures=0
    torch.cuda.reset_peak_memory_stats(); torch.cuda.synchronize(); started=time.perf_counter()
    for epoch,indices in enumerate(order):
        model.train(); loss_sum=0.
        for start in range(0,800,64):
            roots=indices[start:start+64]
            steps=np.array([s for r in roots for s in data['rootsteps'][int(r)]],np.int64)
            st=torch.as_tensor(steps,device='cuda')
            syntax=torch.as_tensor(renders[epoch,data['step_roots'][steps]].astype(np.int64),device='cuda')
            selected=x[syntax[:,None],sid[st]]
            opt.zero_grad(set_to_none=True)
            scores=model(selected.reshape(-1,1536)).reshape(len(steps),12)
            logits=torch.cat((scores,model.stop_bias.expand(len(steps),1)),1)
            ce=nn.functional.cross_entropy(logits,y[st],reduction='none'); loss=(ce*weights[st]).sum()/len(roots)
            assert torch.isfinite(loss); loss.backward(); opt.step()
            loss_sum+=float(loss.detach())*len(roots)
            updates+=1; exposures+=len(roots); decision_exposures+=len(steps)
        if epoch%25==0 or epoch==199:
            model.eval(); accuracies={}
            with torch.inference_mode():
                for form in ([0,2] if arm=='CONTROL' else [0,2,1]):
                    scores=model(x[form]).reshape(-1)[sid]
                    prediction=torch.cat((scores,model.stop_bias.expand(len(sid),1)),1).argmax(1)
                    accuracies[ARMS[form]]=float((prediction==y).float().mean())
            entry=dict(epoch=epoch+1,root_mean_loss=loss_sum/800,TRAIN_teacher_state_accuracy=accuracies)
            curve.append(entry)
            if not replay: print(arm,entry,flush=True)
    torch.cuda.synchronize(); assert (updates,exposures,decision_exposures)==(2600,160000,320000)
    final={k:v.detach().cpu().clone() for k,v in model.state_dict().items()}
    if replay:
        saved=torch.load(OUT/(arm+'-head.pt'),weights_only=True,map_location='cpu')['state']
        delta=max(float((saved[k]-final[k]).abs().max()) for k in saved); assert delta==0,delta
        assert curve==read(OUT/(arm+'-FIT.json'))['training_curve']
        return dict(parameter_max_abs_difference=delta,training_curve_exact=True,updates=updates,
            root_exposures=exposures,decision_exposures=decision_exposures,initial_state_sha256=initial)
    torch.save(dict(state=final),OUT/(arm+'-head.pt'))
    write(OUT/(arm+'-FIT.json'),dict(updates=updates,epochs=200,root_exposures=exposures,decision_exposures=decision_exposures,
        parameters=sum(p.numel() for p in model.parameters()),initial_state_sha256=initial,final_state_sha256=digest(final),
        training_curve=curve,seconds=time.perf_counter()-started,cuda_peak_allocated_bytes=torch.cuda.max_memory_allocated(),
        selection='fixed final epoch',scaler_sha256=sha(OUT/'SELECTOR-SCALER.npz'),
        TRAIN_teacher_states=1600,teacher_files_parsed=['TRAIN-TEACHER.jsonl'],EVAL_oracle_parsed=False,
        torch=torch.__version__,numpy=np.__version__))

def main():
    check_freeze()
    for n,h in read(OUT/'EXTRACTION.json')['feature_sha256'].items(): assert sha(OUT/n)==h
    for arm in MODELS:
        assert not (OUT/(arm+'-head.pt')).exists(); fit(arm)
    assert read(OUT/'CONTROL-FIT.json')['initial_state_sha256']==read(OUT/'TEACHING-FIT.json')['initial_state_sha256']
    names=[m+s for m in MODELS for s in ('-head.pt','-FIT.json')]+['SELECTOR-SCALER.npz','SELECTOR-INITIAL.pt']
    write(OUT/'MODEL-FREEZE.json',dict(status='FINAL_HEADS_FROZEN_BEFORE_NEW_EVAL_SCORING',
        artifacts={n:sha(OUT/n) for n in names},selection='fixed epoch200',production_executor_modified=False,
        protected_evaluation_opened=False))
    print('MODELS_FROZEN',flush=True)

if __name__=='__main__': main()
