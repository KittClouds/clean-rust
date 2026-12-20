"""Input-only learned and cheap-rule predictions; no graph or truth import."""
import time
import numpy as np
import torch
from common import *
from extract import configure
from run import Scorer
from interface import goal_mention

def compute():
    configure(); raw=np.load(OUT/'FEATURES.npy',mmap_mode='r'); scale=np.load(OUT/'TRAIN-SCALER.npz')
    x=(np.asarray(raw)-scale['mean'])/scale['std']; ids=np.load(OUT/'FEATURE-IDS.npz')
    texts=list(rows(OUT/'TEXTS.jsonl')); mention=np.array([goal_mention(t) for t in texts],np.int8)
    lengths=np.load(OUT/'TOKEN-LENGTHS.npy'); predictions={}; costs={}
    for arm in ARMS:
        model=Scorer().to('cuda'); model.load_state_dict(torch.load(OUT/(arm+'-head.pt'),weights_only=True,map_location='cpu')['state'])
        model.eval(); model.requires_grad_(False); parts=[]; torch.cuda.synchronize(); start=time.perf_counter()
        with torch.inference_mode():
            for begin in range(0,len(x),64): parts.append(model(torch.as_tensor(x[begin:begin+64],device='cuda')).cpu().numpy())
        torch.cuda.synchronize(); scores=np.concatenate(parts)[ids[arm]]
        predictions[arm]=dict(scores=scores,choice=scores.argmax(1),
            goal_name_rule=mention[ids[arm]].argmax(1),shortest_rule=lengths[ids[arm]].argmin(1),
            longest_rule=lengths[ids[arm]].argmax(1))
        costs[arm]=dict(seconds=time.perf_counter()-start,worlds=len(scores),unique_input_texts=len(raw),new_encoder_calls=0)
    return predictions,costs

def main():
    check_freeze()
    for n,h in read(OUT/'MODEL-FREEZE.json')['artifacts'].items(): assert sha(OUT/n)==h
    predictions,costs=compute(); names=[]
    for arm in ARMS:
        n=arm+'-PREDICTIONS.npz'
        with (OUT/n).open('xb') as f: np.savez(f,**predictions[arm])
        names.append(n)
    write(OUT/'INFERENCE-COST.json',costs); names.append('INFERENCE-COST.json')
    write(OUT/'PREDICTION-COMMIT.json',dict(status='COMMITTED_BEFORE_NEW_EVAL_ORACLE_SCORING',
        files={n:sha(OUT/n) for n in names},model_freeze_sha256=sha(OUT/'MODEL-FREEZE.json'),
        graph_or_oracle_parsed=False,full_graph_oracle_used_for_selection=False,protected_evaluation_opened=False))
    print('PREDICTIONS_COMMITTED',flush=True)

if __name__=='__main__': main()
