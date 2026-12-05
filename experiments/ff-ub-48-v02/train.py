"""Two matched2600-update fits;only terminal menus change in the teaching arm."""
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
    base=np.load(OUT/'TRAIN-STATE-IDS.npy',mmap_mode='r'); alt=np.load(OUT/'AUGMENTED-STATE-IDS.npy',mmap_mode='r')
    steps=[]; alternatives=[]; targets=[]; weights=[]; rootsteps=[]; step_roots=[]; stops=[]
    for ri,t in enumerate(teacher):
        assert t['split']=='TRAIN' and t['world_index']==ri; rr=[]
        for s in t['oracle_trace']:
            rr.append(len(steps)); steps.append(base[ri,s['current']]); alternatives.append(alt[ri,s['current']])
            targets.append(s['target']); weights.append(1/len(t['oracle_trace'])); step_roots.append(ri); stops.append(s['stop'])
        rootsteps.append(rr)
    assert len(steps)==1600
    return dict(sid=np.array(steps,np.int64),alt=np.array(alternatives,np.int64),targets=np.array(targets,np.int64),
        weights=np.array(weights,np.float32),rootsteps=rootsteps,step_roots=np.array(step_roots,np.int64),stops=np.array(stops,bool))

def fit(arm,replay=False):
    configure(); data=training_data(); order=np.load(OUT/'ROOT-SCHEDULE.npy'); renders=np.load(OUT/'RENDER-SCHEDULE.npy')
    replacement=np.load(OUT/'TERMINAL-SCHEDULE.npy'); scale=np.load(OUT/'SELECTOR-SCALER.npz')
    raw=np.stack([np.load(OUT/(a+'-FEATURES.npy')) for a in ARMS])
    x=torch.as_tensor((raw-scale['mean'])/scale['std'],device='cuda')
    torch.manual_seed(SEED); model=Selector().to('cuda')
    state=torch.load(OUT/'SELECTOR-INITIAL.pt',weights_only=True,map_location='cpu')['state']; model.load_state_dict(state)
    initial=digest(model.state_dict()); assert initial==read(UB25/'SELECTOR-FIT.json')['initial_state_sha256']
    opt=torch.optim.AdamW(model.parameters(),lr=.001,weight_decay=.01)
    y=torch.as_tensor(data['targets'],device='cuda'); weights=torch.as_tensor(data['weights'],device='cuda')
    sid=torch.as_tensor(data['sid'],device='cuda'); alt=torch.as_tensor(data['alt'],device='cuda')
    moving_raw=np.load(OUT/'TRAIN-FEATURES.npy',mmap_mode='r')
    moving_x=torch.as_tensor((moving_raw-scale['mean'])/scale['std'],device='cuda') if arm=='MOVING' else None
    moving_ids=np.load(OUT/'MOVING-STATE-IDS.npy',mmap_mode='r'); anchors=np.load(OUT/'ANCHOR-SCHEDULE.npy')
    curve=[]; updates=exposures=decision_exposures=replacements=0
    torch.cuda.reset_peak_memory_stats(); torch.cuda.synchronize(); started=time.perf_counter()
    for epoch,indices in enumerate(order):
        model.train(); loss_sum=0.
        for start in range(0,800,64):
            roots=indices[start:start+64]
            steps=np.array([s for r in roots for s in data['rootsteps'][int(r)]],np.int64)
            st=torch.as_tensor(steps,device='cuda')
            syntax=torch.as_tensor(renders[epoch,data['step_roots'][steps]].astype(np.int64),device='cuda')
            indices_for_step=sid[st]
            if True:
                mask=replacement[epoch,data['step_roots'][steps]]&data['stops'][steps]
                replacements+=int(mask.sum())
                indices_for_step=torch.where(torch.as_tensor(mask[:,None],device='cuda'),alt[st],indices_for_step)
            selected=x[syntax[:,None],indices_for_step]
            if arm=='MOVING':
                ai=anchors[epoch,data['step_roots'][steps]].astype(np.int64)
                fi=renders[epoch,data['step_roots'][steps]].astype(np.int64)
                mi=moving_ids[ai,fi,steps]
                selected=moving_x[torch.as_tensor(mi,device='cuda')]
            opt.zero_grad(set_to_none=True)
            scores=model(selected.reshape(-1,1536)).reshape(len(steps),12)
            logits=torch.cat((scores,model.stop_bias.expand(len(steps),1)),1)
            ce=nn.functional.cross_entropy(logits,y[st],reduction='none'); loss=(ce*weights[st]).sum()/len(roots)
            assert torch.isfinite(loss); loss.backward(); opt.step()
            loss_sum+=float(loss.detach())*len(roots)
            updates+=1; exposures+=len(roots); decision_exposures+=len(steps)
        if epoch%25==0 or epoch==199:
            model.eval(); base_accuracy={}; augmented_accuracy={}
            with torch.no_grad():
                for form in range(3):
                    scalar=model(x[form]).reshape(-1)
                    for inputs,result in ((sid,base_accuracy),(alt,augmented_accuracy)):
                        scores=scalar[inputs]; prediction=torch.cat((scores,model.stop_bias.expand(len(sid),1)),1).argmax(1)
                        result[ARMS[form]]=float((prediction==y).float().mean())
            entry=dict(epoch=epoch+1,root_mean_loss=loss_sum/800,TRAIN_original_accuracy=base_accuracy,
                TRAIN_derived_terminal_accuracy=augmented_accuracy)
            curve.append(entry)
            if not replay: print(arm,entry,flush=True)
    torch.cuda.synchronize(); assert (updates,exposures,decision_exposures)==(2600,160000,320000)
    assert replacements==40000
    final={k:v.detach().cpu().clone() for k,v in model.state_dict().items()}
    old_delta=None
    if arm=='CONTROL':
        old=torch.load(UB40/'TEACHING-head.pt',weights_only=True,map_location='cpu')['state']
        old_delta=max(float((old[k]-final[k]).abs().max()) for k in old)
        assert old_delta==0,('CONTROL_NOT_EXACT_UB40',old_delta)
        assert digest(final)==read(UB40/'TEACHING-FIT.json')['final_state_sha256']
    if replay:
        saved=torch.load(OUT/(arm+'-head.pt'),weights_only=True,map_location='cpu')['state']
        delta=max(float((saved[k]-final[k]).abs().max()) for k in saved); assert delta==0
        assert curve==read(OUT/(arm+'-FIT.json'))['training_curve']
        return dict(parameter_max_abs_difference=delta,training_curve_exact=True,updates=updates,
            root_exposures=exposures,decision_exposures=decision_exposures,replaced_STOP_exposures=replacements,
            initial_state_sha256=initial,control_vs_UB40_parameter_delta=old_delta)
    with (OUT/(arm+'-head.pt')).open('xb') as f: torch.save(dict(state=final),f)
    receipt=dict(updates=updates,epochs=200,root_exposures=exposures,decision_exposures=decision_exposures,
        replaced_STOP_exposures=replacements,parameters=98434,initial_state_sha256=initial,final_state_sha256=digest(final),
        training_curve=curve,seconds=time.perf_counter()-started,cuda_peak_allocated_bytes=torch.cuda.max_memory_allocated(),
        selection='fixed final epoch200',scaler_sha256=sha(OUT/'SELECTOR-SCALER.npz'),
        TRAIN_teacher_states=1600,teacher_files_parsed=['TRAIN-TEACHER.jsonl'],EVAL_oracle_parsed=False,
        control_vs_UB40_parameter_delta=old_delta,torch=torch.__version__,numpy=np.__version__)
    write(OUT/(arm+'-FIT.json'),receipt)


def main():
    check_freeze()
    for name,h in read(OUT/'TRAIN-EXTRACTION.json')['files'].items():assert sha(OUT/name)==h
    for arm in MODELS:fit(arm)
    assert read(OUT/'CONTROL-FIT.json')['training_curve']==read(UB40/'TEACHING-FIT.json')['training_curve']
    names=[m+s for m in MODELS for s in ('-head.pt','-FIT.json')]+['SELECTOR-SCALER.npz','SELECTOR-INITIAL.pt']
    write(OUT/'MODEL-FREEZE.json',dict(status='BOTH_FINAL_HEADS_COMMITTED_BEFORE_EVAL_ENCODING',
        artifacts={n:sha(OUT/n) for n in names},control_exact_UB40=True,selection='fixed epoch200',protected_evaluation_opened=False))
    ledger=HERE.parent/'frozen-fabrique-exposure-ledger'
    write(ledger/(NAMESPACE+'-FITTING.json'),dict(experiment='FF-UB-48',updates_per_arm=2600,heads_only=True,
        model_freeze_sha256=sha(OUT/'MODEL-FREEZE.json'),EVAL_inputs_encoded_during_fitting=False,protected_evaluation='CLOSED'))
    print('FF48_BOTH_HEADS_FROZEN',flush=True)

if __name__=='__main__':main()
