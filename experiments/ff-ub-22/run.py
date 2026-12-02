"""Exactly one new relevant-context Q head; two sealed UB21 heads unchanged."""
import time

import numpy as np
import torch

from common import *
from extract import configure,isolated_features,relevant_features

LEGACY=frozen('run',UB21)
weighted_scale=LEGACY.weighted_scale
head_class=LEGACY.head_class
state_digest=LEGACY.state_digest


def fit():
    configure(); check_freeze(); assert not (OUT/'RELEVANT-head.pt').exists()
    for n,d in read(OUT/'EXTRACTION.json')['feature_sha256'].items(): assert sha(OUT/n)==d
    context=np.load(OUT/'TRAIN-CONTEXT.npy',mmap_mode='r'); y=np.load(OUT/'TRAIN-LABELS.npy')
    raw=relevant_features('TRAIN',context,np.load(OUT/'RELEVANT-Q.npy',mmap_mode='r'))
    schedule=np.load(OUT/'TRAIN-SCHEDULE.npy'); counts=np.bincount(schedule.ravel(),minlength=len(y))
    qm,qs=weighted_scale(raw[:,:768],counts)
    reference=np.load(UB21/'CONTEXT-SCALER.npz'); other=np.load(UB21/'ISOLATED-SCALER.npz')
    assert np.array_equal(reference['mean'][768:],other['mean'][768:])
    assert np.array_equal(reference['std'][768:],other['std'][768:])
    mean=np.concatenate((qm,reference['mean'][768:])); std=np.concatenate((qs,reference['std'][768:]))
    # Independent full-population moments must reproduce the copied evidence statistics.
    cm,cs=weighted_scale(raw,counts)
    assert np.array_equal(mean,cm) and np.array_equal(std,cs)
    with (OUT/'RELEVANT-SCALER.npz').open('xb') as f: np.savez(f,mean=mean,std=std)
    x=torch.as_tensor((raw-mean)/std,device='cuda'); yt=torch.as_tensor(y,device='cuda')
    initial=torch.load(OUT/'INITIAL-head.pt',weights_only=True,map_location='cpu')['state']
    assert state_digest(initial)==read(UB21/'CONTEXT-FIT.json')['initial_state_sha256']
    torch.manual_seed(SEED); model=head_class()().to('cuda'); model.load_state_dict(initial)
    assert sum(p.numel() for p in model.parameters())==98563
    opt=torch.optim.AdamW(model.parameters(),lr=.001,weight_decay=.01)
    curve=[]; updates=exposures=0
    torch.cuda.reset_peak_memory_stats(); torch.cuda.synchronize(); started=time.perf_counter()
    for epoch,order in enumerate(schedule):
        model.train(); total=0.
        for start in range(0,448,128):
            ids=torch.as_tensor(order[start:start+128].astype(np.int64),device='cuda')
            opt.zero_grad(set_to_none=True); loss=torch.nn.functional.cross_entropy(model(x[ids]),yt[ids])
            assert torch.isfinite(loss)
            loss.backward(); opt.step(); total+=float(loss.detach())*len(ids)
            updates+=1; exposures+=len(ids)
        if epoch%25==0 or epoch==224:
            model.eval()
            with torch.inference_mode(): pred=model(x).argmax(-1)
            entry=dict(epoch=epoch+1,exposure_loss=total/448,train_accuracy=float((pred==yt).float().mean()),
                original_accuracy=float((pred[:448]==yt[:448]).float().mean()),
                teaching_accuracy=float((pred[448:]==yt[448:]).float().mean()))
            curve.append(entry); print('RELEVANT',entry,flush=True)
    torch.cuda.synchronize(); assert updates==900 and exposures==100800
    state=model.cpu().state_dict(); torch.save(dict(state=state),OUT/'RELEVANT-head.pt')
    write(OUT/'RELEVANT-FIT.json',dict(epochs=225,updates=updates,exposures=exposures,parameters=98563,
        seconds=time.perf_counter()-started,cuda_peak_allocated_bytes=torch.cuda.max_memory_allocated(),
        initial_state_sha256=state_digest(initial),final_state_sha256=state_digest(state),
        evidence_scaler_exact_UB21=True,train_only_question_scaling=True,training_curve=curve,
        schedule_sha256=sha(OUT/'TRAIN-SCHEDULE.npy'),selection='fixed final epoch'))
    files=('INITIAL-head.pt','TRAIN-SCHEDULE.npy','RELEVANT-head.pt','RELEVANT-SCALER.npz','RELEVANT-FIT.json')
    write(OUT/'MODEL-FREEZE.json',dict(status='NEW_HEAD_FROZEN_BEFORE_EVAL_HEAD_SCORING',
        artifacts={n:sha(OUT/n) for n in files},frozen_comparator_manifest_sha256=sha(UB21/'RUN-MANIFEST.json'),
        protected_evaluation_opened=False))
    print('RELEVANT_MODEL_FROZEN',flush=True)


def infer(arm,cases,features):
    configure()
    for n,d in read(OUT/'MODEL-FREEZE.json')['artifacts'].items(): assert sha(OUT/n)==d
    if arm=='RELEVANT':
        raw=relevant_features('EVAL',features,np.load(OUT/'RELEVANT-Q.npy',mmap_mode='r')); root=OUT
    elif arm=='ISOLATED':
        raw=isolated_features(cases,features,np.load(UB21/'ISOLATED-QUESTIONS.npy')); root=UB21
    else:
        assert arm=='CONTEXT'; raw=np.asarray(features); root=UB21
    if root==UB21:
        manifest=read(UB21/'RUN-MANIFEST.json')
        for name in (arm+'-head.pt',arm+'-SCALER.npz'): assert sha(UB21/name)==manifest['files'][name]
    scale=np.load(root/(arm+'-SCALER.npz')); x=(raw-scale['mean'])/scale['std']
    model=head_class()().to('cuda')
    model.load_state_dict(torch.load(root/(arm+'-head.pt'),weights_only=True,map_location='cpu')['state'])
    model.eval(); model.requires_grad_(False); output=[]
    torch.cuda.reset_peak_memory_stats(); torch.cuda.synchronize(); started=time.perf_counter()
    with torch.inference_mode():
        for i in range(0,len(cases),64):
            output.append(model(torch.as_tensor(x[i:i+64],device='cuda')).softmax(-1).cpu().numpy())
    torch.cuda.synchronize()
    return np.concatenate(output),dict(seconds=time.perf_counter()-started,rows=len(cases),batch_size=64,
        cuda_peak_allocated_bytes=torch.cuda.max_memory_allocated(),head_sha256=sha(root/(arm+'-head.pt')),
        scaler_sha256=sha(root/(arm+'-SCALER.npz')))


if __name__=='__main__': fit()
