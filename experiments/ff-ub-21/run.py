"""Two fixed-budget fits; TRAIN-only interface scaling; final heads frozen together."""
import sys
import time

import numpy as np
import torch

from common import *
from extract import configure,isolated_features


def weighted_scale(x,counts):
    """Exposure-weighted population moments; constant TRAIN coordinates scale by1."""
    xd=np.asarray(x,dtype=np.float64); w=np.asarray(counts,dtype=np.float64)
    assert w.sum()>0 and (w>=0).all()
    mean=(xd*w[:,None]).sum(0)/w.sum()
    std=np.sqrt(((xd-mean)**2*w[:,None]).sum(0)/w.sum())
    std[std<1e-6]=1.
    return mean.astype(np.float32),std.astype(np.float32)


def head_class():
    return frozen('run',UB15).EvidenceHead


def state_digest(state):
    return canonical_sha({k:bytes_sha(v.cpu().numpy().tobytes()) for k,v in state.items()})


def fit_one(arm,raw,y,initial):
    assert not (OUT/(arm+'-head.pt')).exists()
    schedule=np.load(OUT/'TRAIN-SCHEDULE.npy')
    counts=np.bincount(schedule.ravel(),minlength=len(y))
    mean,std=weighted_scale(raw,counts)
    with (OUT/(arm+'-SCALER.npz')).open('xb') as f: np.savez(f,mean=mean,std=std)
    x=torch.as_tensor((raw-mean)/std,device='cuda'); yt=torch.as_tensor(y,device='cuda')
    torch.manual_seed(SEED)
    model=head_class()().to('cuda'); model.load_state_dict(initial,strict=True)
    assert sum(p.numel() for p in model.parameters())==98563
    opt=torch.optim.AdamW(model.parameters(),lr=.001,weight_decay=.01)
    curve=[]; updates=exposures=0
    torch.cuda.reset_peak_memory_stats(); torch.cuda.synchronize(); start=time.perf_counter()
    for epoch,order in enumerate(schedule):
        model.train(); total=0.
        for begin in range(0,448,128):
            ids=torch.as_tensor(order[begin:begin+128].astype(np.int64),device='cuda')
            opt.zero_grad(set_to_none=True)
            loss=torch.nn.functional.cross_entropy(model(x[ids]),yt[ids])
            assert torch.isfinite(loss)
            loss.backward(); opt.step(); updates+=1; exposures+=len(ids)
            total+=float(loss.detach())*len(ids)
        if epoch%25==0 or epoch==224:
            model.eval()
            with torch.inference_mode(): pred=model(x).argmax(-1)
            entry=dict(epoch=epoch+1,exposure_loss=total/448,
                train_accuracy=float((pred==yt).float().mean()),
                original_accuracy=float((pred[:448]==yt[:448]).float().mean()),
                teaching_accuracy=float((pred[448:]==yt[448:]).float().mean()))
            curve.append(entry); print(arm,entry,flush=True)
    torch.cuda.synchronize()
    assert updates==900 and exposures==100800
    state=model.cpu().state_dict(); torch.save(dict(state=state),OUT/(arm+'-head.pt'))
    write(OUT/(arm+'-FIT.json'),dict(arm=arm,parameters=98563,epochs=225,updates=updates,
        exposures=exposures,schedule_sha256=sha(OUT/'TRAIN-SCHEDULE.npy'),seed=SEED,
        initial_state_sha256=state_digest(initial),final_state_sha256=state_digest(state),
        exposure_labels_TRUE_FALSE_UNKNOWN=np.bincount(y[schedule.ravel()],minlength=3).tolist(),
        scaler_sha256=sha(OUT/(arm+'-SCALER.npz')),scaler_source='scheduled TRAIN exposures only',
        training_curve=curve,seconds=time.perf_counter()-start,
        cuda_peak_allocated_bytes=torch.cuda.max_memory_allocated(),fixed_final_epoch=True,
        protected_evaluation_opened=False))


def fit():
    configure(); check_freeze()
    for name,digest in read(OUT/'EXTRACTION.json')['feature_sha256'].items():
        assert sha(OUT/name)==digest
    context=np.load(OUT/'TRAIN-CONTEXT.npy',mmap_mode='r'); y=np.load(OUT/'TRAIN-LABELS.npy')
    train=list(rows(OUT/'TRAIN.jsonl')); q=np.load(OUT/'ISOLATED-QUESTIONS.npy')
    isolated=isolated_features(train,context,q)
    initial=torch.load(OUT/'INITIAL-head.pt',weights_only=True,map_location='cpu')['state']
    assert state_digest(initial)==read(UB15/'TEACHING-FIT.json')['initial_state_sha256']
    for arm,x in (('CONTEXT',context),('ISOLATED',isolated)): fit_one(arm,x,y,initial)
    a=np.load(OUT/'CONTEXT-SCALER.npz'); b=np.load(OUT/'ISOLATED-SCALER.npz')
    assert np.array_equal(a['mean'][768:],b['mean'][768:])
    assert np.array_equal(a['std'][768:],b['std'][768:])
    files=['INITIAL-head.pt','TRAIN-SCHEDULE.npy']
    files += [arm+suffix for arm in ('CONTEXT','ISOLATED')
              for suffix in ('-head.pt','-SCALER.npz','-FIT.json')]
    write(OUT/'MODEL-FREEZE.json',dict(identity='FF-UB-21',
        status='BOTH_HEADS_FROZEN_BEFORE_EVALUATION_HEAD_INFERENCE',
        artifacts={n:sha(OUT/n) for n in files},same_initial_state=True,same_schedule=True,
        same_evidence_features=True,same_evidence_scaling=True,selection='fixed final epoch',
        train_only_scaling=True,protected_evaluation_opened=False))
    print('BOTH_MODELS_FROZEN',flush=True)


def infer(arm,cases,features):
    configure()
    for n,d in read(OUT/'MODEL-FREEZE.json')['artifacts'].items(): assert sha(OUT/n)==d
    q=np.load(OUT/'ISOLATED-QUESTIONS.npy')
    raw=isolated_features(cases,features,q) if arm=='ISOLATED' else np.asarray(features)
    scale=np.load(OUT/(arm+'-SCALER.npz'))
    x=(raw-scale['mean'])/scale['std']
    model=head_class()().to('cuda')
    model.load_state_dict(torch.load(OUT/(arm+'-head.pt'),weights_only=True,map_location='cpu')['state'])
    model.eval(); model.requires_grad_(False)
    out=[]; torch.cuda.reset_peak_memory_stats(); torch.cuda.synchronize(); start=time.perf_counter()
    with torch.inference_mode():
        for i in range(0,len(cases),64):
            out.append(model(torch.as_tensor(x[i:i+64],device='cuda')).softmax(-1).cpu().numpy())
    torch.cuda.synchronize()
    return np.concatenate(out),dict(seconds=time.perf_counter()-start,rows=len(cases),batch_size=64,
        cuda_peak_allocated_bytes=torch.cuda.max_memory_allocated())


if __name__=='__main__': {'fit':fit}[sys.argv[1]]()
