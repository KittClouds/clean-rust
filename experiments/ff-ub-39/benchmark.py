"""Fixed uncached online cost sample;unchanged pointwise/pool masks and heads."""
import time
import numpy as np
import torch
from common import *
from predict import load_heads
from runtime import local_records,execute_world

def encode_records(records,tokenizer,encoder):
    lengths=[len(tokenizer(r['text'],truncation=False)['input_ids']) for r in records]
    assert max(lengths)<=2048
    order=sorted(range(len(records)),key=lambda i:(lengths[i],i))
    values=np.empty((len(records),1536),np.float32); tokens=batches=0
    for begin in range(0,len(order),4):
        selected=order[begin:begin+4]
        batch=tokenizer([records[i]['text'] for i in selected],padding=True,truncation=False,
            return_offsets_mapping=True,return_special_tokens_mask=True,return_tensors='pt')
        offsets=batch.pop('offset_mapping').numpy(); special=batch.pop('special_tokens_mask').numpy().astype(bool)
        valid=batch['attention_mask'].numpy().astype(bool)&~special
        with torch.inference_mode(): hidden=encoder(**{k:v.to('cuda') for k,v in batch.items()}).last_hidden_state.float()
        for slot,i in enumerate(selected):
            r=records[i]
            if 'fact' in r:
                a=len('Premise: '); b=a+len(r['fact']); spans=[(a,b)]
                qstart=len('Premise: '+r['fact']+'\nQuestion: ')
            else: spans=r['evidence_spans']; qstart=r['question_start']
            qm=(offsets[slot,:,1]>qstart)&valid[slot]; em=np.zeros_like(qm)
            for a,b in spans: em|=(offsets[slot,:,1]>a)&(offsets[slot,:,0]<b)&valid[slot]
            assert qm.any() and em.any() and not (qm&em).any()
            q=hidden[slot,torch.as_tensor(qm,device='cuda')].mean(0)
            e=hidden[slot,torch.as_tensor(em,device='cuda')].mean(0)
            values[i]=torch.cat((q,e)).cpu().numpy()
        batches+=1; tokens+=int(batch['input_ids'].numel())
    return values,dict(encoder_batches=batches,encoded_sequences=len(records),padded_tokens=tokens)

def net(model,features,scale):
    x=(features-scale['mean'])/scale['std']
    with torch.inference_mode(): return model(torch.as_tensor(x,device='cuda')).cpu().numpy()

def main():
    check_freeze(); assert read(OUT/'PREDICTION-COMMIT.json')['status']=='COMMITTED_BEFORE_EVAL_ORACLE_SCORING'
    worlds=list(rows(OUT/'PUBLIC-GRAPHS.jsonl')); texts=list(rows(OUT/'TEXTS.jsonl')); ids=np.load(OUT/'FEATURE-IDS.npz')
    saved={c:list(rows(OUT/(c+'-PREDICTIONS.jsonl'))) for c in CONDITIONS}; pooled_saved=np.load(OUT/'POOLED-SCORES.npy')
    local_scale=np.load(OUT/'SELECTOR-SCALER.npz'); pooled_scale=np.load(OUT/'TRAIN-SCALER.npz')
    selector,pooled=load_heads(); start=time.perf_counter(); tokenizer,encoder,_=frozen('extract',BASE).load_model()
    torch.cuda.synchronize(); load_seconds=time.perf_counter()-start
    assert not any(p.requires_grad for p in encoder.parameters())
    # Input-only warmup;no labels and no graph traversal to select warmup material.
    warm=local_records(worlds[0],worlds[0]['edges'][0]['destination'],'mixed')
    raw,_=encode_records(warm,tokenizer,encoder); net(selector,raw,local_scale)
    warm=[texts[int(i)] for i in ids['SHARED_POOL|mixed|INPUT_ORDER'][0]]
    raw,_=encode_records(warm,tokenizer,encoder); net(pooled,raw,pooled_scale)
    stop=float(selector.stop_bias.detach().cpu()); measurements=[]
    for condition in CONDITIONS:
        view='mixed' if condition=='mixed' else condition+'__'+condition
        for wi,world in enumerate(worlds[:12]):
            counts=dict(encoder_batches=0,encoded_sequences=0,padded_tokens=0); observed=[]
            torch.cuda.synchronize(); start=time.perf_counter()
            def choose(current):
                records=local_records(world,current,condition); raw,cost=encode_records(records,tokenizer,encoder)
                z=np.r_[net(selector,raw,local_scale),np.float32(stop)]
                for n,v in cost.items(): counts[n]+=v
                observed.append(dict(current=current,choice=int(z.argmax())))
                return int(z.argmax())
            result=execute_world(world,choose); torch.cuda.synchronize(); seq_seconds=time.perf_counter()-start
            consistent=result==saved[condition][wi]
            assert consistent,'Live uncached rollout diverged from committed cache rollout'
            index=ids['SHARED_POOL|'+view+'|INPUT_ORDER'][wi]
            records=[texts[int(i)] for i in index]; torch.cuda.synchronize(); start=time.perf_counter()
            raw,pcost=encode_records(records,tokenizer,encoder); z=net(pooled,raw,pooled_scale)
            torch.cuda.synchronize(); pooled_seconds=time.perf_counter()-start
            same_choice=int(z.argmax())==int(pooled_saved[index].argmax())
            assert same_choice,'Live pooled choice diverged from committed choice'
            measurements.append(dict(world_index=wi,world_id=world['world_id'],family_id=world['family_id'],condition=condition,
                sequential=dict(seconds=seq_seconds,**counts,decision_calls=result['decision_calls'],valid=result['valid']),
                pooled=dict(seconds=pooled_seconds,**pcost),committed_choices_reproduced=True,local_choices=observed))
        print('ONLINE_BENCH',condition,flush=True)
    summary={}
    for condition in CONDITIONS:
        cells=[r for r in measurements if r['condition']==condition]; summary[condition]={}
        for system in ('sequential','pooled'):
            values=np.array([r[system]['seconds'] for r in cells])
            summary[condition][system]=dict(worlds=len(cells),median_seconds=float(np.median(values)),p95_seconds=float(np.quantile(values,.95)),
                total_seconds=float(values.sum()),encoder_batches=sum(r[system]['encoder_batches'] for r in cells),
                encoded_sequences=sum(r[system]['encoded_sequences'] for r in cells),padded_tokens=sum(r[system]['padded_tokens'] for r in cells))
    write(OUT/'ONLINE-COST.json',dict(status='PASS',model_load_seconds=load_seconds,cache_reuse=False,batch_size=4,
        independent_families=6,worlds=12,conditions=list(CONDITIONS),measurements=measurements,summary=summary,
        inference_only=True,oracle_files_opened=False,TF32=False,FP32=True,
        caveat='Warmed local run with other workloads present;fixed six-family sample,not a general serving benchmark'))
    print('ONLINE_COST_COMPLETE',summary,flush=True)

if __name__=='__main__': main()
