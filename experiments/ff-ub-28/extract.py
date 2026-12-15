"""Reuse exact hash-verified raw caches, encoding only absent local contexts."""
import time
import numpy as np
import torch
from common import *

def configure():
    torch.set_num_threads(4); torch.backends.cuda.matmul.allow_tf32=False; torch.backends.cudnn.allow_tf32=False

def encode(arm,samples=None): return frozen('extract',UB26).encode(arm,samples)

def main():
    check_freeze(); verify_parent(); start=time.perf_counter(); costs={}
    for a in ARMS:
        lookup={}; arrays={}
        for root in (UB26,UB27,UB25):
            if root==UB25 and a!='original': continue
            tn='PREMISE-TEXTS.jsonl' if root==UB25 else a+'-TEXTS.jsonl'
            fn='PREMISE-FEATURES.npy' if root==UB25 else a+'-FEATURES.npy'
            arrays[str(root)]=np.load(root/fn,mmap_mode='r')
            for i,r in enumerate(rows(root/tn)): lookup.setdefault(r['text'],(str(root),i))
        texts=list(rows(OUT/(a+'-TEXTS.jsonl'))); raw=np.empty((len(texts),1536),np.float32)
        reused={}; missing=[]
        for i,r in enumerate(texts):
            if r['text'] in lookup:
                root,j=lookup[r['text']]; reused[str(i)]=[root,j]; raw[i]=arrays[root][j]
            else: missing.append(i)
        receipt={}
        if missing:
            new,receipt=encode(a,missing)
            for i in missing: raw[i]=new[i]
        assert np.isfinite(raw).all(); save_npy(OUT/(a+'-FEATURES.npy'),raw)
        costs[a]=dict(unique_contexts=len(raw),cache_hits=len(reused),newly_encoded=len(missing),
            cache_rows=reused,new_rows=missing,new_extraction=receipt)
        print('RAW_FEATURES',a,len(reused),'cached',len(missing),'encoded',flush=True)
    write(OUT/'EXTRACTION.json',dict(arms=costs,total_seconds=time.perf_counter()-start,
        feature_sha256={a+'-FEATURES.npy':sha(OUT/(a+'-FEATURES.npy')) for a in ARMS},
        encoder_parameters=151032576,encoder_frozen=True,teacher_or_truth_opened=False,protected_evaluation_opened=False))

if __name__=='__main__': main()
