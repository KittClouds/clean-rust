"""One menu-CE head with balanced two-negative exposure;unchanged1400update budget."""
import time
import numpy as np
import torch
from torch import nn
from common import *
from extract import configure

Scorer=frozen('run',UB31).Scorer

def digest(state):
    return canonical_sha({k:hashlib.sha256(v.detach().cpu().numpy().tobytes()).hexdigest() for k,v in state.items()})

def fit(replay=False):
    configure(); teacher=list(rows(OUT/'TRAIN-TEACHER.jsonl'))
    assert len(teacher)==800 and all(r['split']=='TRAIN' for r in teacher)
    byindex={r['world_index']:r for r in teacher}; assert sorted(byindex)==list(range(800))
    for i in range(800): assert byindex[i]['correct_candidate']==i%2
    scale=np.load(OUT/'TRAIN-SCALER.npz'); raw=np.load(OUT/'FEATURES.npy',mmap_mode='r')
    ids=np.load(OUT/'FEATURE-IDS.npz')['mixed'][:800]; assert (ids>=0).all()
    x=torch.as_tensor(((np.asarray(raw[ids])-scale['mean'])/scale['std']).reshape(200,2,2,2,1536),device='cuda')
    y=torch.tensor([0,1],device='cuda').repeat(200)
    schedule=np.load(OUT/'FAMILY-SCHEDULE.npy'); plan=np.load(OUT/'NEGATIVE-ROTATION.npy')
    torch.manual_seed(SEED); model=Scorer().to('cuda')
    original=torch.load(OUT/'SCORER-INITIAL.pt',weights_only=True,map_location='cpu')['state']
    model.load_state_dict({k:v for k,v in original.items() if k.startswith('net.')})
    initial=digest(model.state_dict()); assert initial==read(UB34/'CONTROL-FIT.json')['initial_state_sha256']
    assert sum(p.numel() for p in model.parameters())==98433
    opt=torch.optim.AdamW(model.parameters(),lr=.001,weight_decay=.01)
    curves=[]; updates=worlds=families=0; exposure=np.zeros((200,2),np.int64)
    torch.cuda.reset_peak_memory_stats(); torch.cuda.synchronize(); start=time.perf_counter()
    for epoch,order in enumerate(schedule):
        model.train(); total=0.
        for begin in range(0,200,32):
            fam=order[begin:begin+32].astype(np.int64); condition=plan[epoch,fam].astype(np.int64)
            fi=torch.as_tensor(fam,device='cuda'); ci=torch.as_tensor(condition,device='cuda')
            opt.zero_grad(set_to_none=True)
            scores=model(x[fi,ci].reshape(-1,1536)).reshape(2*len(fam),2)
            target=y[:2*len(fam)]; loss=nn.functional.cross_entropy(scores,target); assert torch.isfinite(loss)
            loss.backward(); opt.step(); total+=float(loss.detach())*2*len(fam)
            updates+=1; worlds+=2*len(fam); families+=len(fam); exposure[fam,condition]+=1
        if epoch%25==0 or epoch==199:
            model.eval(); entry=dict(epoch=epoch+1,selected_TRAIN_loss=total/400)
            with torch.inference_mode():
                for condition,name in enumerate(CONDITIONS):
                    z=model(x[:,condition].reshape(-1,1536)).reshape(400,2); correct=z.argmax(1)==y
                    entry[name]=dict(TRAIN_accuracy=float(correct.float().mean()),TRAIN_both_correct_pairs=int(correct.reshape(200,2).all(1).sum()))
            curves.append(entry)
            if not replay: print('TWO_NEGATIVE',entry,flush=True)
    torch.cuda.synchronize(); assert (updates,worlds,families)==(1400,80000,40000) and (exposure==100).all()
    final={k:v.detach().cpu().clone() for k,v in model.state_dict().items()}
    if replay:
        saved=torch.load(OUT/'TWO_NEGATIVE-head.pt',weights_only=True,map_location='cpu')['state']
        delta=max(float((saved[k]-final[k]).abs().max()) for k in saved); assert delta==0
        assert curves==read(OUT/'TWO_NEGATIVE-FIT.json')['training_curve']
        return dict(parameter_max_abs_difference=delta,training_curves_exact=True,updates=updates,
            world_exposures=worlds,per_family_construction_exposures_exact=True)
    assert not (OUT/'TWO_NEGATIVE-head.pt').exists(); torch.save(dict(state=final),OUT/'TWO_NEGATIVE-head.pt')
    write(OUT/'TWO_NEGATIVE-FIT.json',dict(parameters=98433,epochs=200,updates=updates,world_exposures=worlds,
        family_exposures=families,candidate_exposures=2*worlds,per_family_condition_exposures=100,
        per_condition_world_exposures=40000,initial_state_sha256=initial,final_state_sha256=digest(final),
        scaler_sha256=sha(OUT/'TRAIN-SCALER.npz'),schedule_sha256=sha(OUT/'FAMILY-SCHEDULE.npy'),
        rotation_sha256=sha(OUT/'NEGATIVE-ROTATION.npy'),training_curve=curves,seconds=time.perf_counter()-start,
        peak_cuda_allocated_bytes=torch.cuda.max_memory_allocated(),selection='Fixed epoch200',
        EVAL_oracle_parsed=False,backbone_updated=False,torch=torch.__version__,numpy=np.__version__))

def main():
    check_freeze()
    for n,h in read(OUT/'EXTRACTION.json')['files'].items(): assert sha(OUT/n)==h
    for n in ('TRAIN-TEACHER.jsonl','SCORER-INITIAL.pt','TRAIN-SCALER.npz','FAMILY-SCHEDULE.npy','CONTROL-head.pt','TEACHING-head.pt'):
        assert sha(OUT/n)==sha(UB34/n)
    fit()
    names=[a+'-head.pt' for a in ARMS]+['TWO_NEGATIVE-FIT.json','TRAIN-SCALER.npz','SCORER-INITIAL.pt','FAMILY-SCHEDULE.npy','NEGATIVE-ROTATION.npy']
    write(OUT/'MODEL-FREEZE.json',dict(status='HEADS_FROZEN_BEFORE_EVAL_SCORING',artifacts={n:sha(OUT/n) for n in names},
        newly_trained_heads=1,frozen_comparator_heads=2,backbone_frozen=True,auxiliary_direction_loss=False,
        selection='Fixed epoch200',protected_evaluation_opened=False))
    print('MODELS_FROZEN',flush=True)

if __name__=='__main__': main()
