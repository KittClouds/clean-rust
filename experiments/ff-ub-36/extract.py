"""Frozen final-layer query and all-three-statement pooling,new ABI fixed width1536."""
import time
import numpy as np
import torch
from common import *

def configure():
    torch.set_num_threads(4); torch.backends.cuda.matmul.allow_tf32=False; torch.backends.cudnn.allow_tf32=False

def encode(samples=None):
    configure(); texts=list(rows(OUT/'TEXTS.jsonl')); tokenizer,encoder,_=frozen('extract',BASE).load_model()
    assert not any(p.requires_grad for p in encoder.parameters())
    lengths=[len(tokenizer(r['text'],truncation=False)['input_ids']) for r in texts]; assert max(lengths)<=2048
    order=sorted(range(len(texts)),key=lambda i:(lengths[i],i)); requested=set(samples) if samples is not None else None
    values=np.empty((len(texts),1536),np.float32) if requested is None else {}; groups=[]
    torch.cuda.reset_peak_memory_stats(); torch.cuda.synchronize(); start=time.perf_counter()
    for begin in range(0,len(order),4):
        ids=order[begin:begin+4]
        if requested is not None and not requested.intersection(ids): continue
        batch=tokenizer([texts[i]['text'] for i in ids],padding=True,truncation=False,
            return_offsets_mapping=True,return_special_tokens_mask=True,return_tensors='pt')
        offsets=batch.pop('offset_mapping').numpy(); special=batch.pop('special_tokens_mask').numpy().astype(bool)
        valid=batch['attention_mask'].numpy().astype(bool)&~special
        with torch.inference_mode(): hidden=encoder(**{k:v.to('cuda') for k,v in batch.items()}).last_hidden_state.float()
        for slot,i in enumerate(ids):
            if requested is not None and i not in requested: continue
            r=texts[i]; assert len(r['evidence_spans'])==3
            qm=(offsets[slot,:,1]>r['question_start'])&valid[slot]; evidence=np.zeros_like(qm)
            for a,b in r['evidence_spans']: evidence|=(offsets[slot,:,1]>a)&(offsets[slot,:,0]<b)&valid[slot]
            assert qm.any() and evidence.any() and not (qm&evidence).any()
            q=hidden[slot,torch.as_tensor(qm,device='cuda')].mean(0)
            e=hidden[slot,torch.as_tensor(evidence,device='cuda')].mean(0)
            values[i]=torch.cat((q,e)).cpu().numpy()
        groups.append(dict(indices=ids,padded_length=int(batch['input_ids'].shape[1])))
        if requested is None and begin%800==0: print('ENCODE',begin,'/',len(order),flush=True)
    torch.cuda.synchronize()
    return values,np.array(lengths,np.int32),dict(seconds_excluding_load=time.perf_counter()-start,batch_groups=groups,batch_size=4,
        token_length_min_max=[min(lengths),max(lengths)],peak_cuda_allocated_bytes=torch.cuda.max_memory_allocated(),
        encoder_parameters=151032576,FP32=True,TF32=False,encoder_frozen=True,no_truncation=True,
        evidence_pool_includes_all_three_statements=True,graph_or_teacher_parsed=False)

def main():
    from data import key
    check_freeze(); verify_parent(); started=time.perf_counter(); features,lengths,r=encode()
    assert np.isfinite(features).all(); ids=np.load(OUT/'FEATURE-IDS.npz')
    for view in VIEWS:
        for order in ORDERS:
            a=ids[key('SHARED_POOL',view,order)]; b=ids[key('MATCH_FIRST',view,order)]; mask=(a>=0)&(b>=0)
            assert np.array_equal(lengths[a[mask]],lengths[b[mask]])
    save_npy(OUT/'FEATURES.npy',features); save_npy(OUT/'TOKEN-LENGTHS.npy',lengths)
    r.update(seconds=time.perf_counter()-started,unique_texts=len(features),all_arm_token_budgets_matched=True,
        files={n:sha(OUT/n) for n in ('FEATURES.npy','TOKEN-LENGTHS.npy')})
    write(OUT/'EXTRACTION.json',r); print('FEATURES_COMPLETE',features.shape,flush=True)

if __name__=='__main__': main()
