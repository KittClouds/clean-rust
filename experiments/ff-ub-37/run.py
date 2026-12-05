"""Two new matched98433parameter heads,new shared TRAIN-only scaling,1400updates."""
import time
import numpy as np
import torch
from torch import nn
from common import *
from extract import configure
from data import key

Scorer=frozen('run',UB31).Scorer

def digest(state):
    return canonical_sha({k:hashlib.sha256(v.detach().cpu().numpy().tobytes()).hexdigest() for k,v in state.items()})

def training(arm):
    assert arm in ARMS; records=list(rows(OUT/'TRAIN-TEACHER.jsonl'))
    assert len(records)==400 and all(r['split']=='TRAIN' for r in records)
    assert [r['world_index'] for r in records]==list(range(400))
    return records

def scaler():
    raw=np.load(OUT/'FEATURES.npy',mmap_mode='r'); ids=np.load(OUT/'FEATURE-IDS.npz')
    indices=np.concatenate([ids[key(a,'mixed','INPUT_ORDER')][[r['world_index'] for r in training(a)]].ravel() for a in ARMS])
    assert (indices>=0).all()
    weights=np.bincount(indices,minlength=len(raw)).astype(np.float64)
    z=np.asarray(raw,np.float64); mean=(z*weights[:,None]).sum(0)/weights.sum()
    std=np.sqrt(((z-mean)**2*weights[:,None]).sum(0)/weights.sum()); std[std<1e-6]=1
    return dict(mean=mean.astype(np.float32),std=std.astype(np.float32))

def fit(arm,replay=False):
    configure(); records=training(arm); scale=np.load(OUT/'TRAIN-SCALER.npz')
    raw=np.load(OUT/'FEATURES.npy',mmap_mode='r'); ids=np.load(OUT/'FEATURE-IDS.npz')[key(arm,'mixed','INPUT_ORDER')][[r['world_index'] for r in records]]
    assert (ids>=0).all()
    x=torch.as_tensor((np.asarray(raw[ids])-scale['mean'])/scale['std'],device='cuda')
    y=torch.tensor([r['correct_candidate'] for r in records],device='cuda')
    torch.manual_seed(SEED); model=Scorer().to('cuda')
    original=torch.load(OUT/'SCORER-INITIAL.pt',weights_only=True,map_location='cpu')['state']
    model.load_state_dict({k:v for k,v in original.items() if k.startswith('net.')})
    initial=digest(model.state_dict()); assert sum(p.numel() for p in model.parameters())==98433
    opt=torch.optim.AdamW(model.parameters(),lr=.001,weight_decay=.01)
    schedule=np.load(OUT/'FAMILY-SCHEDULE.npy'); curves=[]; updates=worlds=families=0
    torch.cuda.reset_peak_memory_stats(); torch.cuda.synchronize(); start=time.perf_counter()
    for epoch,order in enumerate(schedule):
        model.train(); total=0.
        for begin in range(0,200,32):
            fam=order[begin:begin+32]; wi=np.stack((2*fam,2*fam+1),1).ravel().astype(np.int64)
            index=torch.as_tensor(wi,device='cuda'); opt.zero_grad(set_to_none=True)
            scores=model(x[index].reshape(-1,1536)).reshape(len(wi),2)
            loss=nn.functional.cross_entropy(scores,y[index]); assert torch.isfinite(loss)
            loss.backward(); opt.step(); total+=float(loss.detach())*len(wi)
            updates+=1; worlds+=len(wi); families+=len(fam)
        if epoch%25==0 or epoch==199:
            model.eval()
            with torch.inference_mode(): scores=model(x.reshape(-1,1536)).reshape(400,2); correct=scores.argmax(1)==y
            entry=dict(epoch=epoch+1,TRAIN_loss=total/400,TRAIN_accuracy=float(correct.float().mean()),
                TRAIN_both_correct_pairs=int(correct.reshape(200,2).all(1).sum()))
            curves.append(entry)
            if not replay: print(arm,entry,flush=True)
    torch.cuda.synchronize(); assert (updates,worlds,families)==(1400,80000,40000)
    final={k:v.detach().cpu().clone() for k,v in model.state_dict().items()}
    if replay:
        saved=torch.load(OUT/(arm+'-head.pt'),weights_only=True,map_location='cpu')['state']
        delta=max(float((saved[k]-final[k]).abs().max()) for k in saved); assert delta==0
        assert curves==read(OUT/(arm+'-FIT.json'))['training_curve']
        return dict(parameter_max_abs_difference=delta,training_curves_exact=True,updates=updates,
            world_exposures=worlds,initial_state_sha256=initial)
    assert not (OUT/(arm+'-head.pt')).exists(); torch.save(dict(state=final),OUT/(arm+'-head.pt'))
    write(OUT/(arm+'-FIT.json'),dict(parameters=98433,epochs=200,updates=updates,world_exposures=worlds,
        family_exposures=families,candidate_exposures=2*worlds,initial_state_sha256=initial,final_state_sha256=digest(final),
        scaler_sha256=sha(OUT/'TRAIN-SCALER.npz'),training_curve=curves,seconds=time.perf_counter()-start,
        peak_cuda_allocated_bytes=torch.cuda.max_memory_allocated(),selection='fixed final epoch200',
        EVAL_oracle_parsed=False,backbone_updated=False,torch=torch.__version__,numpy=np.__version__))

def main():
    check_freeze()
    for n,h in read(OUT/'EXTRACTION.json')['files'].items(): assert sha(OUT/n)==h
    values=scaler()
    with (OUT/'TRAIN-SCALER.npz').open('xb') as f: np.savez(f,**values)
    for arm in ARMS: fit(arm)
    assert read(OUT/'SHARED_POOL-FIT.json')['initial_state_sha256']==read(OUT/'JOIN_ORDERED-FIT.json')['initial_state_sha256']
    names=[a+s for a in ARMS for s in ('-head.pt','-FIT.json')]+['TRAIN-SCALER.npz','SCORER-INITIAL.pt']
    write(OUT/'MODEL-FREEZE.json',dict(status='HEADS_FROZEN_BEFORE_EVAL_SCORING',artifacts={n:sha(OUT/n) for n in names},
        backbone_frozen=True,auxiliary_direction_loss=False,selection='fixed epoch200',protected_evaluation_opened=False))
    print('MODELS_FROZEN',flush=True)

if __name__=='__main__': main()
