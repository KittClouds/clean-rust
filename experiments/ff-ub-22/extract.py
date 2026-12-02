"""Reuse frozen full-context extraction; encode input-only relevant Q contexts."""
import time

import numpy as np
import torch

from common import *

LEGACY=frozen('extract',UB21)
configure=LEGACY.configure
isolated_features=LEGACY.isolated_features


def relevant_encode(samples=None):
    configure(); texts=list(rows(OUT/'RELEVANT-TEXTS.jsonl'))
    tokenizer,encoder,_=frozen('extract',BASE).load_model()
    assert all(not p.requires_grad for p in encoder.parameters())
    lengths=[len(tokenizer(x['text'],truncation=False)['input_ids']) for x in texts]
    assert max(lengths)<=2048
    order=sorted(range(len(texts)),key=lambda i:(lengths[i],i))
    result=np.empty((len(texts),768),np.float32) if samples is None else {}
    groups=[]; torch.cuda.reset_peak_memory_stats(); torch.cuda.synchronize(); started=time.perf_counter()
    for start in range(0,len(order),4):
        ids=order[start:start+4]
        if samples is not None and not set(ids).intersection(samples): continue
        batch=tokenizer([texts[i]['text'] for i in ids],padding=True,truncation=False,
            return_offsets_mapping=True,return_special_tokens_mask=True,return_tensors='pt')
        offsets=batch.pop('offset_mapping').numpy(); special=batch.pop('special_tokens_mask').numpy().astype(bool)
        valid=batch['attention_mask'].numpy().astype(bool)&~special
        with torch.inference_mode():
            h=encoder(**{k:v.to('cuda') for k,v in batch.items()}).last_hidden_state.float()
        for slot,i in enumerate(ids):
            if samples is not None and i not in samples: continue
            qstart=len('Observation: '+texts[i]['observation_text']+'\nQuestion: ')
            mask=(offsets[slot,:,1]>qstart)&valid[slot]; assert mask.any()
            result[i]=h[slot,torch.as_tensor(mask,device='cuda')].mean(0).cpu().numpy()
        groups.append(dict(indices=ids,padded_length=int(batch['input_ids'].shape[1])))
        if samples is None and start%400==0: print('RELEVANT_Q_EXTRACT',start,'/',len(order),flush=True)
    torch.cuda.synchronize()
    return result,dict(seconds_excluding_model_load=time.perf_counter()-started,batch_groups=groups,
        unique_contexts=len(texts),token_length_min_max=[min(lengths),max(lengths)],
        peak_cuda_allocated_bytes=torch.cuda.max_memory_allocated(),
        encoder_frozen=True,FP32=True,TF32=False,no_truncation=True)


def relevant_features(partition,context,q):
    ids=read(OUT/'RELEVANT-LINKS.json')[partition]
    x=np.array(context,copy=True); x[:,:768]=q[ids]
    assert np.array_equal(x[:,768:],context[:,768:])
    return x


def main():
    check_freeze(); assert not (OUT/'EVAL-CONTEXT.npy').exists()
    context,isolated,cost=LEGACY.encode()
    q,qcost=relevant_encode()
    assert np.isfinite(context).all() and np.isfinite(q).all()
    parent_q=np.load(UB21/'ISOLATED-QUESTIONS.npy')
    assert np.max(np.abs(isolated-parent_q))<=1e-4
    save_npy(OUT/'EVAL-CONTEXT.npy',context); save_npy(OUT/'RELEVANT-Q.npy',q)
    import shutil
    for name in ('TRAIN-CONTEXT.npy','TRAIN-LABELS.npy'): shutil.copy2(UB21/name,OUT/name)
    links=read(OUT/'RELEVANT-LINKS.json')
    checks=0
    for p in rows(OUT/'TOKEN-LOCKS.jsonl'):
        a,b=links['EVAL'][p['D_index']],links['EVAL'][p['L_index']]
        assert a==b and np.array_equal(q[a],q[b]); checks+=1
    write(OUT/'EXTRACTION.json',dict(full_context=cost,relevant_question=qcost,
        D_L_relevant_feature_equality_checks=checks,isolated_parent_feature_max_abs_delta=float(np.max(np.abs(isolated-parent_q))),
        feature_sha256={n:sha(OUT/n) for n in ('EVAL-CONTEXT.npy','RELEVANT-Q.npy','TRAIN-CONTEXT.npy','TRAIN-LABELS.npy')},
        protected_evaluation_opened=False))
    print('EXTRACTION_COMPLETE',context.shape,q.shape,'D/L identical',checks,flush=True)


if __name__=='__main__': main()
