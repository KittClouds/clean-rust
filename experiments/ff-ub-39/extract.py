"""Pinned old feature kernels; exact-text local cache reuse only."""
import time
import numpy as np
import torch
from common import *

def configure():
    torch.set_num_threads(4); torch.backends.cuda.matmul.allow_tf32=False; torch.backends.cudnn.allow_tf32=False

def encode(arm,samples=None): return frozen('extract',UB26).encode(arm,samples)
def encode_pooled(samples=None): return frozen('extract',UB37).encode(samples)

def main():
    check_freeze(); verify_parent(); start=time.perf_counter(); receipt={}
    for a in FORMS:
        previous=list(rows(UB28/(a+'-TEXTS.jsonl'))); lookup={r['text']:i for i,r in enumerate(previous)}
        source=np.load(UB28/(a+'-FEATURES.npy'),mmap_mode='r')
        texts=list(rows(OUT/(a+'-TEXTS.jsonl'))); values=np.empty((len(texts),1536),np.float32)
        reused={}; missing=[]
        for i,r in enumerate(texts):
            if r['text'] in lookup:
                j=lookup[r['text']]; assert r==previous[j]; values[i]=source[j]; reused[str(i)]=j
            else: missing.append(i)
        new={}
        if missing:
            fresh,new=encode(a,missing)
            for i in missing: values[i]=fresh[i]
        assert np.isfinite(values).all(); save_npy(OUT/(a+'-FEATURES.npy'),values)
        receipt[a]=dict(unique_texts=len(texts),cache_hits=len(reused),cache_rows=reused,newly_encoded=len(missing),new_extraction=new)
        print('LOCAL_FEATURES',a,len(reused),'cached',len(missing),'encoded',flush=True)
    pooled,lengths,cost=encode_pooled(); assert np.isfinite(pooled).all()
    save_npy(OUT/'FEATURES.npy',pooled); save_npy(OUT/'TOKEN-LENGTHS.npy',lengths)
    write(OUT/'EXTRACTION.json',dict(local=receipt,pooled=cost,total_seconds=time.perf_counter()-start,
        feature_sha256={p.name:sha(p) for p in OUT.glob('*FEATURES.npy')},training_updates=0,
        oracle_or_teacher_opened=False,backbone_frozen=True,protected_evaluation_opened=False))
    print('FEATURES_COMPLETE',flush=True)

if __name__=='__main__': main()
