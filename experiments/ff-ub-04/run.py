import time
import numpy as np
import torch
from common import *

def extract(aug):
    torch.set_num_threads(4);torch.backends.cuda.matmul.allow_tf32=False
    torch.backends.cudnn.allow_tf32=False
    start=time.perf_counter();tok,model,_=frozen('extract').load_model();loaded=time.perf_counter()
    n=len(aug)//4;features=np.empty((n,4,768),np.float32)
    old=np.load(PARENT/'features.npy',mmap_mode='r');features[:,0]=old[:n]
    ids=[i for i,e in enumerate(aug) if e['rendering_index']!=0]
    lengths={i:len(tok(aug[i]['text'])['input_ids']) for i in ids};ids.sort(key=lengths.get)
    assert max(lengths.values())<=2048
    pooling=frozen('pooling',PARENT);times=[];index=[];torch.cuda.reset_peak_memory_stats()
    for pos in range(0,len(ids),4):
        batch=ids[pos:pos+4];t=time.perf_counter()
        v,_,counts,lens=pooling.encode(tok,model,[aug[i] for i in batch]);times.append(time.perf_counter()-t)
        for j,i in enumerate(batch):
            features[i//4,i%4]=v[j]
            index.append({'case_id':aug[i]['case_id'],'base_case_index':i//4,'rendering_index':i%4,
                          'tokens':lens[j],'question_tokens':counts[j]})
        if pos%400==0:print('EXTRACT',pos,'/',len(ids),flush=True)
    assert np.isfinite(features).all() and np.array_equal(features[:,0],old[:n])
    np.save(OUT/'TRAIN-features.npy',features);np.save(OUT/'DEV-features.npy',old[n:])
    write(OUT/'FEATURES-INDEX.json',index)
    write(OUT/'EXTRACTION.json',{'model_revision':REVISION,'surface':'unchanged UB-02 question-span mean',
        'frozen_parameters':151032576,'new_texts_encoded':len(ids),'original_TRAIN_features_reused':n,
        'DEV_features_reused':len(old)-n,'original_and_DEV_cache_identity':True,
        'new_text_token_min':min(lengths.values()),'new_text_token_max':max(lengths.values()),
        'load_seconds':loaded-start,'extraction_seconds':sum(times),'batch_size':4,
        'CUDA_peak_allocated_bytes':torch.cuda.max_memory_allocated(),
        'TRAIN_features_sha256':sha(OUT/'TRAIN-features.npy'),'DEV_features_sha256':sha(OUT/'DEV-features.npy')})
    del model;torch.cuda.empty_cache()

def fit(examples):
    shared=frozen('fit');torch.manual_seed(SEED);n=sum(e['split']=='TRAIN' for e in examples)
    f=np.load(OUT/'TRAIN-features.npy');dev=np.load(OUT/'DEV-features.npy')
    mean=f.reshape(-1,768).mean(0);std=np.maximum(f.reshape(-1,768).std(0),1e-5)
    np.savez(OUT/'TRAIN-SCALER.npz',mean=mean,std=std)
    schedule=np.random.default_rng(SEED+4).integers(0,4,size=(300,n),dtype=np.int64)
    np.save(OUT/'RENDERING-SCHEDULE.npy',schedule)
    x=torch.as_tensor((f-mean)/std,device='cuda');y=torch.tensor([e['label'] for e in examples[:n]],device='cuda')
    choices=torch.as_tensor(schedule,device='cuda');model=shared.Head().to('cuda')
    assert sum(p.numel() for p in model.parameters())==49411
    optimizer=torch.optim.AdamW(model.parameters(),lr=.001,weight_decay=.01)
    g=torch.Generator().manual_seed(SEED);curve=[];updates=0;start=time.perf_counter()
    for epoch in range(300):
        model.train();order=torch.randperm(n,generator=g);losses=[]
        for ids in order.split(128):
            optimizer.zero_grad(set_to_none=True)
            logits=model(x[ids,choices[epoch,ids]]);loss=torch.nn.functional.cross_entropy(logits,y[ids])
            loss.backward();optimizer.step();updates+=1;losses.append(float(loss.detach()))
        if epoch%25==0 or epoch==299:
            model.eval()
            with torch.inference_mode():
                p=model(x.reshape(-1,768)).argmax(-1).reshape(n,4)
                item={'epoch':epoch+1,'loss':sum(losses)/len(losses),'TRAIN_base_accuracy':float((p[:,0]==y).float().mean()),
                      'TRAIN_all_renderings_accuracy':float((p==y[:,None]).float().mean())}
            curve.append(item);print('TRAIN',item,flush=True)
    assert updates==2400
    model.eval();eval_raw=np.concatenate((f[:,0],dev));eval_x=(eval_raw-mean)/std;probs=[]
    with torch.inference_mode():
        for i in range(0,len(eval_x),256):probs.append(model(torch.as_tensor(eval_x[i:i+256],device='cuda')).softmax(-1).cpu().numpy())
        augp=model(x.reshape(-1,768)).softmax(-1).cpu().numpy().reshape(n,4,3)
    probs=np.concatenate(probs)
    torch.save({'state':model.cpu().state_dict(),'epochs':300,'seed':SEED,'identity':'FF-UB-04'},OUT/'tiny-head.pt')
    np.save(OUT/'neural-probabilities.npy',probs);np.save(OUT/'TRAIN-augmentation-probabilities.npy',augp)
    summary=shared.summarize(examples,probs)
    write(OUT/'RESULT.json',{'neural':summary,'UB02_neural':read(PARENT/'RESULT.json')['neural'],
        'lexical':read(BASE/'RESULT.json')['lexical'],'cost':{'seconds':time.perf_counter()-start,'parameters':49411,
        'epochs':300,'optimizer_updates':updates,'case_exposures':300*n,'curve':curve},
        'rendering_draw_counts':np.bincount(schedule.ravel(),minlength=4).tolist(),
        'schedule_sha256':sha(OUT/'RENDERING-SCHEDULE.npy')})
    lex=np.load(BASE/'lexical-probabilities.npy')
    jsonl(OUT/'predictions.jsonl',({**e,'neural_prediction':int(probs[i].argmax()),'neural_probabilities':probs[i].tolist(),
           'lexical_prediction':int(lex[i].argmax()),'lexical_probabilities':lex[i].tolist()} for i,e in enumerate(examples)))
    jsonl(OUT/'errors.jsonl',(e for e in rows(OUT/'predictions.jsonl') if e['split']=='DEV' and e['neural_prediction']!=e['label']))
    print('FIT_COMPLETE',{v:summary[v]['accuracy'] for v in VIEWS},flush=True)

if __name__=='__main__':
    aug=list(rows(OUT/'TRAIN-AUGMENTED.jsonl'));assert len(aug)==4032
    for i,e in enumerate(aug):assert e['rendering_index']==i%4
    extract(aug);fit(list(rows(OUT/'TRAIN.jsonl'))+list(rows(OUT/'DEV.jsonl')))
