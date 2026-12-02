"""Frozen public-text extraction. No teacher or oracle inputs are read."""
import time

import numpy as np
import torch

from common import *


def configure():
    torch.set_num_threads(4)
    torch.backends.cuda.matmul.allow_tf32=False
    torch.backends.cudnn.allow_tf32=False


def encode(kind,samples=None):
    configure()
    name='PREMISE-TEXTS.jsonl' if kind=='premise' else 'DIRECT-TEXTS.jsonl'
    texts=list(rows(OUT/name)); tokenizer,encoder,_=frozen('extract',BASE).load_model()
    assert all(not p.requires_grad for p in encoder.parameters())
    lengths=[len(tokenizer(r['text'],truncation=False)['input_ids']) for r in texts]
    assert max(lengths)<=2048
    order=sorted(range(len(texts)),key=lambda i:(lengths[i],i))
    result=np.empty((len(texts),1536),np.float32) if samples is None else {}
    groups=[]; torch.cuda.reset_peak_memory_stats(); torch.cuda.synchronize(); started=time.perf_counter()
    for start in range(0,len(order),4):
        ids=order[start:start+4]
        if samples is not None and not set(ids).intersection(samples): continue
        batch=tokenizer([texts[i]['text'] for i in ids],padding=True,truncation=False,
            return_offsets_mapping=True,return_special_tokens_mask=True,return_tensors='pt')
        offsets=batch.pop('offset_mapping').numpy()
        special=batch.pop('special_tokens_mask').numpy().astype(bool)
        valid=batch['attention_mask'].numpy().astype(bool)&~special
        with torch.inference_mode():
            hidden=encoder(**{k:v.to('cuda') for k,v in batch.items()}).last_hidden_state.float()
        for slot,i in enumerate(ids):
            if samples is not None and i not in samples: continue
            r=texts[i]
            if kind=='premise':
                a=len('Premise: '); b=a+len(r['fact']); qstart=len('Premise: '+r['fact']+'\nQuestion: ')
            else: a,b,qstart=r['evidence_start'],r['evidence_end'],r['question_start']
            qm=(offsets[slot,:,1]>qstart)&valid[slot]
            em=(offsets[slot,:,1]>a)&(offsets[slot,:,0]<b)&valid[slot]
            assert qm.any() and em.any() and not (qm&em).any()
            q=hidden[slot,torch.as_tensor(qm,device='cuda')].mean(0)
            e=hidden[slot,torch.as_tensor(em,device='cuda')].mean(0)
            result[i]=torch.cat((q,e)).cpu().numpy()
        groups.append(dict(indices=ids,padded_length=int(batch['input_ids'].shape[1])))
        if samples is None and start%400==0: print('EXTRACT',kind,start,'/',len(order),flush=True)
    torch.cuda.synchronize()
    return result,dict(kind=kind,seconds_excluding_model_load=time.perf_counter()-started,
        batch_groups=groups,batch_size=4,token_length_min_max=[min(lengths),max(lengths)],
        peak_cuda_allocated_bytes=torch.cuda.max_memory_allocated(),
        encoder_parameters=151032576,encoder_frozen=True,FP32=True,TF32=False,no_truncation=True)


def main():
    check_freeze(); costs={}
    for kind in ('premise','direct'):
        assert not (OUT/(kind.upper()+'-FEATURES.npy')).exists()
        features,cost=encode(kind); assert np.isfinite(features).all()
        save_npy(OUT/(kind.upper()+'-FEATURES.npy'),features); costs[kind]=cost
    costs['feature_sha256']={n:sha(OUT/n) for n in ('PREMISE-FEATURES.npy','DIRECT-FEATURES.npy')}
    costs['teacher_or_oracle_opened']=False; write(OUT/'EXTRACTION.json',costs)
    print('FEATURES_COMPLETE',flush=True)


if __name__=='__main__': main()
