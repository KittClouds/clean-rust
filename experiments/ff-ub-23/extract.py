"""One selected-context encoder forward yields both Q and fact/closure E."""
import time

import numpy as np
import torch

from common import *
from panel import LOCKS

LEGACY=frozen('extract',UB21)
configure=LEGACY.configure
isolated_features=LEGACY.isolated_features


def local_features(partition,table):
    return np.asarray(table[read(OUT/'RELEVANT-LINKS.json')[partition]])


def local_encode(samples=None):
    configure(); texts=list(rows(OUT/'RELEVANT-TEXTS.jsonl'))
    tokenizer,encoder,_=frozen('extract',BASE).load_model()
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
        raw=[{k:v[s].tolist() for k,v in batch.items()} for s in range(len(ids))]
        batch.pop('offset_mapping'); batch.pop('special_tokens_mask')
        with torch.inference_mode():
            hidden=encoder(**{k:v.to('cuda') for k,v in batch.items()}).last_hidden_state.float()
        for slot,i in enumerate(ids):
            if samples is not None and i not in samples: continue
            item={**texts[i],'selection_trace':texts[i]['local_trace']}
            # Fact-free original TRAIN cases use closure-only evidence, unchanged ABI.
            offsets=np.asarray(raw[slot]['offset_mapping'])
            valid=np.asarray(raw[slot]['attention_mask'],bool)&~np.asarray(raw[slot]['special_tokens_mask'],bool)
            qstart=len('Observation: '+item['observation_text']+'\nQuestion: ')
            qmask=(offsets[:,1]>qstart)&valid; assert qmask.any()
            kernel=frozen('extract',UB12).span_mask
            fm=kernel(offsets,~valid,np.asarray(raw[slot]['attention_mask'],bool),item['local_trace']['candidate_fact_spans'])
            cm=kernel(offsets,~valid,np.asarray(raw[slot]['attention_mask'],bool),item['local_trace']['closure_spans'])
            assert cm.any() and not (qmask&cm).any() and not (fm&cm).any()
            q=hidden[slot,torch.as_tensor(qmask,device='cuda')].mean(0)
            closure=hidden[slot,torch.as_tensor(cm,device='cuda')].mean(0)
            e=.5*hidden[slot,torch.as_tensor(fm,device='cuda')].mean(0)+.5*closure if fm.any() else closure
            result[i]=torch.cat((q,e)).cpu().numpy()
        groups.append(dict(indices=ids,padded_length=int(batch['input_ids'].shape[1])))
        if samples is None and start%400==0: print('LOCAL_QE_EXTRACT',start,'/',len(order),flush=True)
    torch.cuda.synchronize()
    return result,dict(seconds_excluding_model_load=time.perf_counter()-started,batch_groups=groups,
        unique_contexts=len(texts),token_length_min_max=[min(lengths),max(lengths)],
        peak_cuda_allocated_bytes=torch.cuda.max_memory_allocated(),encoder_frozen=True,
        FP32=True,TF32=False,no_truncation=True,both_halves_same_forward=True)


def main():
    check_freeze(); assert not (OUT/'LOCAL-QE.npy').exists()
    # Full observation encoding is used only for the frozen UB22 comparator.
    full,_,fcost=LEGACY.encode()
    local,lcost=local_encode()
    assert np.isfinite(full).all() and np.isfinite(local).all()
    prior=np.load(UB22/'RELEVANT-Q.npy',mmap_mode='r')
    oldlinks=read(UB22/'RELEVANT-LINKS.json')['TRAIN']
    qdelta=float(np.max(np.abs(local_features('TRAIN',local)[:,:768]-prior[oldlinks])))
    assert qdelta<=1e-4,('unchanged Q encoding tolerance',qdelta)
    save_npy(OUT/'EVAL-CONTEXT.npy',full); save_npy(OUT/'LOCAL-QE.npy',local)
    import shutil
    shutil.copy2(UB22/'TRAIN-LABELS.npy',OUT/'TRAIN-LABELS.npy')
    links=read(OUT/'RELEVANT-LINKS.json'); checks=0
    for p in rows(OUT/'TOKEN-LOCKS.jsonl'):
        a,b=links['EVAL'][p['D_index']],links['EVAL'][p['L_index']]
        assert a==b and np.array_equal(local[a],local[b]); checks+=1
    write(OUT/'EXTRACTION.json',dict(full_context_comparator_only=fcost,local_candidate=lcost,
        D_L_local_feature_exact_checks=checks,TRAIN_Q_max_abs_delta_from_UB22=qdelta,
        feature_sha256={n:sha(OUT/n) for n in ('EVAL-CONTEXT.npy','LOCAL-QE.npy','TRAIN-LABELS.npy')},
        protected_evaluation_opened=False))
    print('FEATURES_READY',full.shape,local.shape,'TRAIN Q delta',qdelta,flush=True)


if __name__=='__main__': main()
