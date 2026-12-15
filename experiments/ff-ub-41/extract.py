"""Retain old raw features exactly;encode only appended pointwise contexts."""
import time
import numpy as np
import torch
from common import *

def configure():
    torch.set_num_threads(4); torch.backends.cuda.matmul.allow_tf32=False; torch.backends.cudnn.allow_tf32=False

def encode(arm,samples=None): return frozen('extract',UB26).encode(arm,samples)

def main():
    check_freeze(); verify_parent(); started=time.perf_counter(); receipt={}
    for a in FORMS:
        old=list(rows(UB40/(a+'-TEXTS.jsonl'))); new=list(rows(OUT/(a+'-TEXTS.jsonl')))
        assert new[:len(old)]==old
        prior=np.load(UB40/(a+'-FEATURES.npy'),mmap_mode='r'); raw=np.empty((len(new),1536),np.float32)
        raw[:len(old)]=prior; missing=list(range(len(old),len(new))); cost={}
        if missing:
            values,cost=encode(a,missing)
            for i in missing: raw[i]=values[i]
        assert np.isfinite(raw).all() and np.array_equal(raw[:len(old)],prior)
        save_npy(OUT/(a+'-FEATURES.npy'),raw)
        receipt[a]=dict(exact_old_prefix_rows=len(old),new_rows=missing,unique_contexts=len(raw),new_extraction=cost)
        print('FEATURES',a,len(old),'exact prefix',len(missing),'new',flush=True)
    write(OUT/'EXTRACTION.json',dict(arms=receipt,total_seconds=time.perf_counter()-started,
        feature_sha256={a+'-FEATURES.npy':sha(OUT/(a+'-FEATURES.npy')) for a in FORMS},
        original_TRAIN_inputs_exact=True,backbone_frozen=True,EVAL_oracle_opened=False,protected_evaluation_opened=False))

if __name__=='__main__': main()
