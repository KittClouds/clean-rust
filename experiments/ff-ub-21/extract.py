"""Frozen features: preserve contextual E and encode the canonical Q alone."""
import sys
import time

import numpy as np
import torch

from common import *
from panel import LOCKS


def configure():
    torch.set_num_threads(4)
    torch.backends.cuda.matmul.allow_tf32=False
    torch.backends.cudnn.allow_tf32=False


def encode(samples=None):
    configure(); cases=list(rows(OUT/'EVAL.jsonl')); locks=list(rows(OUT/'TOKEN-LOCKS.jsonl'))
    questions=list(rows(OUT/'QUESTIONS.jsonl'))
    tokenizer,encoder,_=frozen('extract',BASE).load_model()
    assert all(not p.requires_grad for p in encoder.parameters())
    lengths=[len(tokenizer(r['text'],truncation=False)['input_ids']) for r in cases]
    assert max(lengths)<=2048
    pair_order=sorted(locks,key=lambda r:(r['length'],r['D_index']))
    locked_ids={r[k] for r in locks for k in ('D_index','L_index')}
    groups=[[i for p in pair_order[j:j+2] for i in (p['D_index'],p['L_index'])]
            for j in range(0,len(pair_order),2)]
    remaining=sorted(set(range(len(cases)))-locked_ids,key=lambda i:(lengths[i],i))
    groups.extend(remaining[j:j+4] for j in range(0,len(remaining),4))
    by_d={p['D_index']:p for p in locks}
    result=np.empty((len(cases),1536),np.float32) if samples is None else {}
    receipt=[]; lock_checks=0
    torch.cuda.reset_peak_memory_stats(); torch.cuda.synchronize(); start=time.perf_counter()
    for gi,ids in enumerate(groups):
        if samples is not None and not set(ids).intersection(samples): continue
        batch=tokenizer([cases[i]['text'] for i in ids],padding=True,truncation=False,
            return_offsets_mapping=True,return_special_tokens_mask=True,return_tensors='pt')
        raw=[{k:v[s].tolist() for k,v in batch.items()} for s in range(len(ids))]
        for s,i in enumerate(ids):
            if i in by_d:
                p=by_d[i]; assert ids[s+1]==p['L_index']
                LOCKS.assert_lock(cases[i],cases[ids[s+1]],raw[s],raw[s+1],p['changed_sentence_indices'])
                lock_checks+=1
        batch.pop('offset_mapping'); batch.pop('special_tokens_mask')
        with torch.inference_mode():
            hidden=encoder(**{k:v.to('cuda') for k,v in batch.items()}).last_hidden_state.float()
        for slot,i in enumerate(ids):
            if samples is not None and i not in samples: continue
            masks=LOCKS.components(cases[i],raw[slot])
            p={k:hidden[slot,torch.as_tensor(v,device='cuda')].mean(0) for k,v in masks.items()}
            result[i]=torch.cat((p['question'],.5*p['fact']+.5*p['closure'])).cpu().numpy()
        receipt.append(dict(indices=ids,padded_length=int(batch['input_ids'].shape[1])))
        if samples is None and gi%100==0: print('CONTEXT_EXTRACT',gi,'/',len(groups),flush=True)
    isolated=[]
    for q in questions:
        b=tokenizer(q['text'],return_special_tokens_mask=True,return_tensors='pt')
        special=b.pop('special_tokens_mask')[0].bool()
        mask=b['attention_mask'][0].bool() & ~special
        with torch.inference_mode():
            h=encoder(**{k:v.to('cuda') for k,v in b.items()}).last_hidden_state.float()
            isolated.append(h[0,mask.to('cuda')].mean(0).cpu().numpy())
    torch.cuda.synchronize()
    return result,np.stack(isolated),dict(seconds_excluding_model_load=time.perf_counter()-start,
        batch_groups=receipt,runtime_pair_locks=lock_checks,batch_size=4,
        peak_cuda_allocated_bytes=torch.cuda.max_memory_allocated(),
        peak_cuda_reserved_bytes=torch.cuda.max_memory_reserved(),
        isolated_question_encodings=len(questions),isolated_input='bare canonical positive question',
        encoder_parameters=151032576,FP32=True,TF32=False,no_truncation=True,encoder_frozen=True)


def train_raw():
    train=list(rows(OUT/'TRAIN.jsonl'))
    old=np.load(UB12/'FEATURES.npy',mmap_mode='r')
    new=np.load(UB15/'FEATURES.npy',mmap_mode='r')
    context=np.concatenate((old[[r['unique_index'] for r in train[:448]]],
                            new[[r['unique_index'] for r in train[448:]]]))
    labels=np.array([r['positive_label'] for r in train],np.int64)
    return context,labels


def isolated_features(cases,context,question_features):
    qindex={q['text']:q['index'] for q in rows(OUT/'QUESTIONS.jsonl')}
    x=np.array(context,copy=True)
    x[:,:768]=question_features[[qindex[r['canonical_question']] for r in cases]]
    assert np.array_equal(x[:,768:],context[:,768:])
    return x


def main():
    check_freeze()
    assert not (OUT/'EVAL-CONTEXT.npy').exists()
    context,question,cost=encode()
    train,y=train_raw()
    assert np.isfinite(context).all() and np.isfinite(question).all() and np.isfinite(train).all()
    save_npy(OUT/'EVAL-CONTEXT.npy',context); save_npy(OUT/'ISOLATED-QUESTIONS.npy',question)
    save_npy(OUT/'TRAIN-CONTEXT.npy',train); save_npy(OUT/'TRAIN-LABELS.npy',y)
    cost['feature_sha256']={n:sha(OUT/n) for n in ('EVAL-CONTEXT.npy','ISOLATED-QUESTIONS.npy',
                                                 'TRAIN-CONTEXT.npy','TRAIN-LABELS.npy')}
    write(OUT/'EXTRACTION.json',cost)
    print('FEATURES_READY',context.shape,question.shape,cost['seconds_excluding_model_load'],flush=True)


if __name__=='__main__': main()
