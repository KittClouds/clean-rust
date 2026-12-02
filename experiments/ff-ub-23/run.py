"""One local Q/E head; Q scaling frozen, E scaling fitted on TRAIN only."""
import time

import numpy as np
import torch

from common import *
from extract import configure,isolated_features,local_features

LEGACY=frozen('run',UB21)
weighted_scale=LEGACY.weighted_scale
head_class=LEGACY.head_class
state_digest=LEGACY.state_digest


def fit():
    configure(); check_freeze(); assert not (OUT/'LOCAL-head.pt').exists()
    for n,d in read(OUT/'EXTRACTION.json')['feature_sha256'].items(): assert sha(OUT/n)==d
    raw=local_features('TRAIN',np.load(OUT/'LOCAL-QE.npy',mmap_mode='r'))
    y=np.load(OUT/'TRAIN-LABELS.npy'); schedule=np.load(OUT/'TRAIN-SCHEDULE.npy')
    counts=np.bincount(schedule.ravel(),minlength=len(y)); em,es=weighted_scale(raw[:,768:],counts)
    reference=np.load(UB22/'RELEVANT-SCALER.npz')
    mean=np.concatenate((reference['mean'][:768],em)); std=np.concatenate((reference['std'][:768],es))
    with (OUT/'LOCAL-SCALER.npz').open('xb') as f: np.savez(f,mean=mean,std=std)
    x=torch.as_tensor((raw-mean)/std,device='cuda'); yt=torch.as_tensor(y,device='cuda')
    initial=torch.load(OUT/'INITIAL-head.pt',weights_only=True,map_location='cpu')['state']
    assert state_digest(initial)==read(UB22/'RELEVANT-FIT.json')['initial_state_sha256']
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
            curve.append(entry); print('LOCAL',entry,flush=True)
    torch.cuda.synchronize(); assert updates==900 and exposures==100800
    state=model.cpu().state_dict(); torch.save(dict(state=state),OUT/'LOCAL-head.pt')
    write(OUT/'LOCAL-FIT.json',dict(epochs=225,updates=updates,exposures=exposures,parameters=98563,
        seconds=time.perf_counter()-started,cuda_peak_allocated_bytes=torch.cuda.max_memory_allocated(),
        initial_state_sha256=state_digest(initial),final_state_sha256=state_digest(state),
        question_scaler_exact_UB22=True,evidence_scaling='scheduled TRAIN only',training_curve=curve,
        schedule_sha256=sha(OUT/'TRAIN-SCHEDULE.npy'),selection='fixed final epoch'))
    files=('INITIAL-head.pt','TRAIN-SCHEDULE.npy','LOCAL-head.pt','LOCAL-SCALER.npz','LOCAL-FIT.json')
    write(OUT/'MODEL-FREEZE.json',dict(status='NEW_HEAD_FROZEN_BEFORE_EVAL_HEAD_SCORING',
        artifacts={n:sha(OUT/n) for n in files},frozen_comparator_manifest_sha256=sha(UB22/'RUN-MANIFEST.json'),
        protected_evaluation_opened=False))
    print('LOCAL_MODEL_FROZEN',flush=True)


def infer(arm,cases,context):
    configure()
    for n,d in read(OUT/'MODEL-FREEZE.json')['artifacts'].items(): assert sha(OUT/n)==d
    local=local_features('EVAL',np.load(OUT/'LOCAL-QE.npy',mmap_mode='r'))
    if arm=='LOCAL': raw=local; root=OUT; name='LOCAL'
    else:
        assert arm=='UB22'; raw=np.array(context,copy=True); raw[:,:768]=local[:,:768]
        root=UB22; name='RELEVANT'
        manifest=read(UB22/'RUN-MANIFEST.json')
        for n in (name+'-head.pt',name+'-SCALER.npz'): assert sha(root/n)==manifest['files'][n]
    scale=np.load(root/(name+'-SCALER.npz')); x=(raw-scale['mean'])/scale['std']
    model=head_class()().to('cuda')
    model.load_state_dict(torch.load(root/(name+'-head.pt'),weights_only=True,map_location='cpu')['state'])
    model.eval(); model.requires_grad_(False); output=[]
    torch.cuda.reset_peak_memory_stats(); torch.cuda.synchronize(); started=time.perf_counter()
    with torch.inference_mode():
        for i in range(0,len(cases),64):
            output.append(model(torch.as_tensor(x[i:i+64],device='cuda')).softmax(-1).cpu().numpy())
    torch.cuda.synchronize()
    return np.concatenate(output),dict(seconds=time.perf_counter()-started,rows=len(cases),batch_size=64,
        cuda_peak_allocated_bytes=torch.cuda.max_memory_allocated(),head_sha256=sha(root/(name+'-head.pt')),
        scaler_sha256=sha(root/(name+'-SCALER.npz')))


if __name__=='__main__': fit()
