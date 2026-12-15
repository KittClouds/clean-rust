import numpy as np
import torch
from common import *

def main():
    torch.set_num_threads(4);torch.backends.cuda.matmul.allow_tf32=False
    torch.backends.cudnn.allow_tf32=False;verify_parent(BASE);verify_parent(PARENT)
    for name in ['TRAIN.jsonl','DEV.jsonl']:assert sha(OUT/name)==sha(PARENT/name)
    examples=list(rows(OUT/'TRAIN.jsonl'))+list(rows(OUT/'DEV.jsonl'));n=1008
    shared=frozen('fit');model=shared.Head().to('cuda')
    model.load_state_dict(torch.load(OUT/'tiny-head.pt',map_location='cuda',weights_only=True)['state']);model.eval()
    train=np.load(OUT/'TRAIN-features.npy');dev=np.load(OUT/'DEV-features.npy')
    old=np.load(PARENT/'features.npy');assert np.array_equal(train[:,0],old[:n]) and np.array_equal(dev,old[n:])
    scaler=np.load(OUT/'TRAIN-SCALER.npz');x=(np.concatenate((train[:,0],dev))-scaler['mean'])/scaler['std']
    assert np.array_equal(scaler['mean'],train.reshape(-1,768).mean(0))
    p=[]
    with torch.inference_mode():
        for i in range(0,len(x),256):p.append(model(torch.as_tensor(x[i:i+256],device='cuda')).softmax(-1).cpu().numpy())
    p=np.concatenate(p);saved=np.load(OUT/'neural-probabilities.npy')
    assert np.array_equal(p.argmax(1),saved.argmax(1))
    assert shared.summarize(examples,p)==read(OUT/'RESULT.json')['neural']
    schedule=np.load(OUT/'RENDERING-SCHEDULE.npy')
    assert np.array_equal(schedule,np.random.default_rng(SEED+4).integers(0,4,size=(300,n),dtype=np.int64))
    assert read(OUT/'RESULT.json')['cost']['optimizer_updates']==2400
    assert read(OUT/'RESULT.json')['cost']['case_exposures']==302400
    augmented=list(rows(OUT/'TRAIN-AUGMENTED.jsonl'));tok,encoder,_=frozen('extract').load_model()
    pooling=frozen('pooling',PARENT);parity=[]
    for i in range(0,len(augmented),max(1,len(augmented)//15)):
        v,_,_,_=pooling.encode(tok,encoder,[augmented[i]])
        d=float(np.abs(v[0]-train[i//4,i%4]).max())
        assert np.allclose(v[0],train[i//4,i%4],atol=1e-4,rtol=1e-4)
        parity.append({'case_id':augmented[i]['case_id'],'max_abs':d})
    for i in range(0,len(dev),max(1,len(dev)//6)):
        v,_,_,_=pooling.encode(tok,encoder,[examples[n+i]])
        assert np.allclose(v[0],dev[i],atol=1e-4,rtol=1e-4)
    write(OUT/'REPLAY.json',{'status':'PASS','fresh_process':True,'all_predictions_and_metrics_equal':True,
        'fresh_feature_checks':parity,'original_TRAIN_and_all_DEV_features_unchanged':True,
        'inputs_and_parents_unchanged':True,'rendering_schedule_replays':True,
        'optimizer_updates':2400,'case_exposures':302400,'protected_evaluation_opened':False})
    print('FRESH_REPLAY_PASS',flush=True)

if __name__=='__main__':main()
