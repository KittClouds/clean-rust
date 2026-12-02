"""Frozen joint encoding of the initial edge,one observed fact,and goal query."""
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
    order=sorted(range(len(texts)),key=lambda i:(lengths[i],i))
    values=np.empty((len(texts),1536),np.float32) if samples is None else {}
    groups=[]; torch.cuda.reset_peak_memory_stats(); torch.cuda.synchronize(); started=time.perf_counter()
    for begin in range(0,len(order),4):
        ids=order[begin:begin+4]
        if samples is not None and not set(ids)&set(samples): continue
        batch=tokenizer([texts[i]['text'] for i in ids],padding=True,truncation=False,
            return_offsets_mapping=True,return_special_tokens_mask=True,return_tensors='pt')
        offsets=batch.pop('offset_mapping').numpy(); special=batch.pop('special_tokens_mask').numpy().astype(bool)
        valid=batch['attention_mask'].numpy().astype(bool)&~special
        with torch.inference_mode(): hidden=encoder(**{k:v.to('cuda') for k,v in batch.items()}).last_hidden_state.float()
        for slot,i in enumerate(ids):
            if samples is not None and i not in samples: continue
            r=texts[i]; qm=(offsets[slot,:,1]>r['question_start'])&valid[slot]; evidence=np.zeros_like(qm)
            for a,b in (r['candidate_span'],r['continuation_span']):
                evidence|=(offsets[slot,:,1]>a)&(offsets[slot,:,0]<b)&valid[slot]
            assert qm.any() and evidence.any() and not (qm&evidence).any()
            q=hidden[slot,torch.as_tensor(qm,device='cuda')].mean(0)
            e=hidden[slot,torch.as_tensor(evidence,device='cuda')].mean(0)
            values[i]=torch.cat((q,e)).cpu().numpy()
        groups.append(dict(indices=ids,padded_length=int(batch['input_ids'].shape[1])))
        if samples is None and begin%400==0: print('ENCODE',begin,'/',len(order),flush=True)
    torch.cuda.synchronize()
    return values,np.array(lengths,np.int32),dict(seconds_excluding_load=time.perf_counter()-started,
        batch_groups=groups,batch_size=4,token_length_min_max=[min(lengths),max(lengths)],
        peak_cuda_allocated_bytes=torch.cuda.max_memory_allocated(),encoder_parameters=151032576,
        FP32=True,TF32=False,encoder_frozen=True,no_truncation=True,graph_or_teacher_parsed=False)

def main():
    check_freeze(); features,lengths,receipt=encode(); assert np.isfinite(features).all()
    save_npy(OUT/'FEATURES.npy',features); save_npy(OUT/'TOKEN-LENGTHS.npy',lengths)
    receipt['files']={n:sha(OUT/n) for n in ('FEATURES.npy','TOKEN-LENGTHS.npy')}
    write(OUT/'EXTRACTION.json',receipt); print('FEATURES_COMPLETE',features.shape,flush=True)

if __name__=='__main__': main()
