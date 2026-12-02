"""Frozen local first-step scorer. No graph/generator/oracle imports or reads."""
import time
import numpy as np
import torch
from common import *
from extract import configure

def compute():
    configure(); ids=np.load(OUT/'LOCAL-FEATURE-IDS.npy',mmap_mode='r')
    Selector=frozen('predict',UB26).Selector; model=Selector().to('cuda')
    model.load_state_dict(torch.load(OUT/'SELECTOR-head.pt',weights_only=True,map_location='cpu')['state'])
    model.eval(); model.requires_grad_(False); scale=np.load(OUT/'SELECTOR-SCALER.npz')
    results={}; scores={}; costs={}
    for a in ARMS:
        raw=np.load(OUT/(a+'-FEATURES.npy'),mmap_mode='r'); x=(np.asarray(raw)-scale['mean'])/scale['std']
        parts=[]; torch.cuda.synchronize(); started=time.perf_counter()
        with torch.inference_mode():
            for b in range(0,len(x),64): parts.append(model(torch.as_tensor(x[b:b+64],device='cuda')).cpu().numpy())
        torch.cuda.synchronize(); candidate=np.concatenate(parts)[ids]
        values=np.concatenate((candidate,np.full((len(ids),1),float(model.stop_bias.detach().cpu()),np.float32)),1)
        native=values.argmax(1); forced=values[:,:2].argmax(1); prediction=[]
        for i in range(len(ids)):
            packet=np.ascontiguousarray(x[ids[i]])
            prediction.append(dict(world_index=i,native_choice=int(native[i]),forced_two_choice=int(forced[i]),
                ordered_feature_packet_sha256=hashlib.sha256(packet.tobytes()).hexdigest(),
                scores=values[i].tolist(),branch0_minus_branch1=float(values[i,0]-values[i,1])))
        results[a]=prediction; scores[a]=values
        costs[a]=dict(seconds=time.perf_counter()-started,worlds=len(ids),unique_local_inputs=len(x),encoder_calls=0)
    return results,scores,costs

def main():
    check_freeze()
    for n,h in read(OUT/'MODEL-FREEZE.json')['artifacts'].items(): assert sha(OUT/n)==h
    results,scores,costs=compute(); names=[]
    for a in ARMS:
        jsonl(OUT/(a+'-PREDICTIONS.jsonl'),results[a]); save_npy(OUT/(a+'-SCORES.npy'),scores[a])
        names.extend([a+'-PREDICTIONS.jsonl',a+'-SCORES.npy'])
    write(OUT/'INFERENCE-COST.json',costs); names.append('INFERENCE-COST.json')
    write(OUT/'PREDICTION-COMMIT.json',dict(status='COMMITTED_BEFORE_NEW_ORACLE_SCORING',
        files={n:sha(OUT/n) for n in names},model_freeze_sha256=sha(OUT/'MODEL-FREEZE.json'),
        graph_or_oracle_parsed=False,new_graph_module_imported=False,old_executor_run=False,
        training_updates=0,protected_evaluation_opened=False))
    print('PREDICTIONS_COMMITTED',flush=True)

if __name__=='__main__': main()
