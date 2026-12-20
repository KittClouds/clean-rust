"""Reuse exact raw frozen features; encode missing texts only, never targets."""
import time
import numpy as np
from common import *

def configure():
    import torch
    torch.set_num_threads(4)
    torch.backends.cuda.matmul.allow_tf32=False; torch.backends.cudnn.allow_tf32=False

def encode(arm,samples=None):
    return frozen('extract',UB26).encode(arm,samples)

def main():
    check_freeze(); verify_parent(); costs={}; start=time.perf_counter()
    for a in ARMS:
        texts=list(rows(OUT/(a+'-TEXTS.jsonl')))
        oldtexts=list(rows(UB26/(a+'-TEXTS.jsonl'))); lookup={r['text']:i for i,r in enumerate(oldtexts)}
        old=np.load(UB26/(a+'-FEATURES.npy'),mmap_mode='r')
        raw=np.empty((len(texts),1536),np.float32); reused={}; missing=[]
        for i,t in enumerate(texts):
            if t['text'] in lookup: reused[i]=lookup[t['text']]; raw[i]=old[reused[i]]
            else: missing.append(i)
        receipt={}
        if missing:
            new,receipt=encode(a,missing)
            for i in missing: raw[i]=new[i]
        assert np.isfinite(raw).all(); save_npy(OUT/(a+'-FEATURES.npy'),raw)
        costs[a]=dict(unique_contexts=len(texts),cache_hits=len(reused),newly_encoded=len(missing),
            cache_parent_manifest=UB26_MANIFEST,parent_row_by_new_row=reused,new_rows=missing,new_extraction=receipt)
        print('RAW_FEATURES',a,len(reused),'cached',len(missing),'encoded',flush=True)
    write(OUT/'EXTRACTION.json',dict(arms=costs,total_seconds=time.perf_counter()-start,
        encoder_parameters=151032576,encoder_frozen=True,teacher_or_truth_opened=False,protected_evaluation_opened=False))

if __name__=='__main__': main()
