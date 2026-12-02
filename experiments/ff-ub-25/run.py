"""One reusable learned selector and a direct-answer head on identical TRAIN roots."""
import time

import numpy as np
import torch
from torch import nn

from common import *
from extract import configure


class Selector(nn.Module):
    def __init__(self):
        super().__init__()
        self.net=nn.Sequential(nn.Linear(1536,64),nn.GELU(),nn.Dropout(.1),nn.Linear(64,1))
        self.stop_bias=nn.Parameter(torch.zeros(()))
    def forward(self,x): return self.net(x).squeeze(-1)


class Direct(nn.Module):
    def __init__(self):
        super().__init__()
        self.net=nn.Sequential(nn.Linear(1536,64),nn.GELU(),nn.Dropout(.1),nn.Linear(64,3))
    def forward(self,x): return self.net(x)


def digest(state): return canonical_sha({k:bytes_sha(v.cpu().numpy().tobytes()) for k,v in state.items()})


def weighted_scale(x,w):
    z=np.asarray(x,np.float64); w=np.asarray(w,np.float64)
    mean=(z*w[:,None]).sum(0)/w.sum(); std=np.sqrt(((z-mean)**2*w[:,None]).sum(0)/w.sum())
    std[std<1e-6]=1
    return mean.astype(np.float32),std.astype(np.float32)


def training_data():
    teacher=list(rows(OUT/'TRAIN-TEACHER.jsonl'))
    ids=np.load(OUT/'STATE-FEATURE-IDS.npy',mmap_mode='r')
    step_ids=[]; targets=[]; weights=[]; root_steps=[]; labels=[]
    for r in teacher:
        root=[]; labels.append(r['label'])
        for s in r['oracle_trace']:
            root.append(len(step_ids)); step_ids.append(ids[r['world_index'],s['current']])
            targets.append(s['target']); weights.append(1/len(r['oracle_trace']))
        root_steps.append(root)
    return dict(step_ids=np.asarray(step_ids,np.int64),targets=np.asarray(targets,np.int64),
        weights=np.asarray(weights,np.float32),root_steps=root_steps,labels=np.asarray(labels,np.int64))


def selector_logits(model,x,stepids):
    scores=model(x[stepids].reshape(-1,1536)).reshape(len(stepids),12)
    return torch.cat((scores,model.stop_bias.expand(len(stepids),1)),dim=1)


def fit(arm,replay=False):
    configure(); data=training_data(); schedule=np.load(OUT/'ROOT-SCHEDULE.npy')
    features=np.load(OUT/('PREMISE-FEATURES.npy' if arm=='SELECTOR' else 'DIRECT-FEATURES.npy'),mmap_mode='r')
    if arm=='SELECTOR':
        counts=np.bincount(data['step_ids'].ravel(),weights=np.repeat(data['weights']/12,12),minlength=len(features))
    else: counts=np.r_[np.ones(800),np.zeros(len(features)-800)]
    mean,std=weighted_scale(features,counts)
    if not replay:
        with (OUT/(arm+'-SCALER.npz')).open('xb') as f: np.savez(f,mean=mean,std=std)
    else:
        saved=np.load(OUT/(arm+'-SCALER.npz'))
        assert np.array_equal(mean,saved['mean']) and np.array_equal(std,saved['std'])
    x=torch.as_tensor((np.asarray(features)-mean)/std,device='cuda')
    torch.manual_seed(SEED); model=(Selector() if arm=='SELECTOR' else Direct()).to('cuda')
    initial={k:v.detach().cpu().clone() for k,v in model.state_dict().items()}
    if not replay: torch.save(dict(state=initial),OUT/(arm+'-INITIAL.pt'))
    else: assert digest(initial)==read(OUT/(arm+'-FIT.json'))['initial_state_sha256']
    opt=torch.optim.AdamW(model.parameters(),lr=.001,weight_decay=.01)
    y=torch.as_tensor(data['targets'] if arm=='SELECTOR' else data['labels'],device='cuda')
    weights=torch.as_tensor(data['weights'],device='cuda')
    sid=torch.as_tensor(data['step_ids'],device='cuda')
    curve=[]; updates=exposures=0
    torch.cuda.reset_peak_memory_stats(); torch.cuda.synchronize(); started=time.perf_counter()
    for epoch,order in enumerate(schedule):
        model.train(); loss_sum=0.
        for start in range(0,800,64):
            roots=order[start:start+64]; opt.zero_grad(set_to_none=True)
            if arm=='SELECTOR':
                steps=np.asarray([s for r in roots for s in data['root_steps'][int(r)]],np.int64)
                step=torch.as_tensor(steps,device='cuda')
                ce=nn.functional.cross_entropy(selector_logits(model,x,sid[step]),y[step],reduction='none')
                loss=(ce*weights[step]).sum()/len(roots)
            else:
                rr=torch.as_tensor(roots.astype(np.int64),device='cuda')
                loss=nn.functional.cross_entropy(model(x[rr]),y[rr])
            assert torch.isfinite(loss)
            loss.backward(); opt.step(); loss_sum+=float(loss.detach())*len(roots)
            updates+=1; exposures+=len(roots)
        if not replay and (epoch%25==0 or epoch==EPOCHS-1):
            model.eval()
            with torch.inference_mode():
                if arm=='SELECTOR':
                    raw=model(x); scores=raw[sid]
                    pred=torch.cat((scores,model.stop_bias.expand(len(scores),1)),1).argmax(1)
                else: pred=model(x[:800]).argmax(1)
            entry=dict(epoch=epoch+1,root_mean_loss=loss_sum/800,TRAIN_accuracy=float((pred==y).float().mean()))
            curve.append(entry); print(arm,entry,flush=True)
    torch.cuda.synchronize(); assert updates==EPOCHS*13 and exposures==EPOCHS*800
    state=model.cpu().state_dict()
    if replay:
        saved=torch.load(OUT/(arm+'-head.pt'),map_location='cpu',weights_only=True)['state']
        delta=max(float((saved[k]-state[k]).abs().max()) for k in saved); assert delta==0
        return dict(parameter_max_abs_delta=delta,updates=updates,root_exposures=exposures,scaler_exact=True)
    torch.save(dict(state=state),OUT/(arm+'-head.pt'))
    write(OUT/(arm+'-FIT.json'),dict(epochs=EPOCHS,updates=updates,root_exposures=exposures,
        train_teacher_decisions=len(data['targets']) if arm=='SELECTOR' else 800,
        parameters=sum(p.numel() for p in model.parameters()),initial_state_sha256=digest(initial),
        final_state_sha256=digest(state),training_curve=curve,seconds=time.perf_counter()-started,
        cuda_peak_allocated_bytes=torch.cuda.max_memory_allocated(),selection='fixed final epoch',
        teacher_files_read=['TRAIN-TEACHER.jsonl'],EVAL_oracle_opened=False))


def main():
    check_freeze()
    for n,d in read(OUT/'EXTRACTION.json')['feature_sha256'].items(): assert sha(OUT/n)==d
    for arm in ('SELECTOR','DIRECT'):
        assert not (OUT/(arm+'-head.pt')).exists(); fit(arm)
    names=[a+s for a in ('SELECTOR','DIRECT') for s in ('-head.pt','-INITIAL.pt','-SCALER.npz','-FIT.json')]
    write(OUT/'MODEL-FREEZE.json',dict(status='FINAL_HEADS_FROZEN_BEFORE_EVAL_PREDICTION',
        artifacts={n:sha(OUT/n) for n in names},selection='fixed final epoch',protected_evaluation_opened=False))
    print('MODELS_FROZEN',flush=True)


if __name__=='__main__': main()
