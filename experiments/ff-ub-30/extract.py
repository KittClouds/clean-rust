"""Frozen local feature reuse; full graph observations are never read here."""
import time
import numpy as np
import torch
from common import *

def configure():
    torch.set_num_threads(4); torch.backends.cuda.matmul.allow_tf32=False; torch.backends.cudnn.allow_tf32=False

def encode(arm,samples=None): return frozen('extract',UB26).encode(arm,samples)

def main():
    check_freeze(); verify_parent(); started=time.perf_counter(); receipts={}
    for a in ARMS:
        old=np.load(UB28/(a+'-FEATURES.npy'),mmap_mode='r')
        lookup={r['text']:i for i,r in enumerate(rows(UB28/(a+'-TEXTS.jsonl')))}
        texts=list(rows(OUT/(a+'-TEXTS.jsonl'))); result=np.empty((len(texts),1536),np.float32); copied={}
        for i,r in enumerate(texts): copied[str(i)]=lookup[r['text']]; result[i]=old[copied[str(i)]]
        assert np.isfinite(result).all(); save_npy(OUT/(a+'-FEATURES.npy'),result)
        receipts[a]=dict(cached_parent_row_by_new_row=copied,cache_hits=len(copied),newly_encoded=0,parent=UB28_MANIFEST)
    write(OUT/'EXTRACTION.json',dict(arms=receipts,seconds=time.perf_counter()-started,
        feature_sha256={a+'-FEATURES.npy':sha(OUT/(a+'-FEATURES.npy')) for a in ARMS},
        graph_or_target_parsed=False,encoder_frozen=True,training_updates=0,protected_evaluation_opened=False))
    print('LOCAL_FEATURES_CACHED',flush=True)

if __name__=='__main__': main()
