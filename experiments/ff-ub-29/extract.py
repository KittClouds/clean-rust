"""Exact-text frozen feature reuse; no new fitting or target inputs."""
import time
import numpy as np
import torch
from common import *

def configure():
    torch.set_num_threads(4); torch.backends.cuda.matmul.allow_tf32=False; torch.backends.cudnn.allow_tf32=False

def encode(arm,samples=None): return frozen('extract',UB26).encode(arm,samples)

def main():
    check_freeze(); verify_parent(); start=time.perf_counter(); receipt={}
    for a in ARMS:
        oldtexts=list(rows(UB28/(a+'-TEXTS.jsonl'))); lookup={r['text']:i for i,r in enumerate(oldtexts)}
        old=np.load(UB28/(a+'-FEATURES.npy'),mmap_mode='r'); texts=list(rows(OUT/(a+'-TEXTS.jsonl')))
        cached={}; missing=[]; raw=np.empty((len(texts),1536),np.float32)
        for i,r in enumerate(texts):
            if r['text'] in lookup: cached[str(i)]=lookup[r['text']]; raw[i]=old[lookup[r['text']]]
            else: missing.append(i)
        extra={}
        if missing:
            fresh,extra=encode(a,missing)
            for i in missing: raw[i]=fresh[i]
        assert np.isfinite(raw).all(); save_npy(OUT/(a+'-FEATURES.npy'),raw)
        receipt[a]=dict(cache_hits=len(cached),newly_encoded=len(missing),parent=UB28_MANIFEST,
            cached_parent_row_by_new_row=cached,new_rows=missing,new_extraction=extra)
        print('FEATURES',a,len(cached),'cached',len(missing),'new',flush=True)
    write(OUT/'EXTRACTION.json',dict(arms=receipt,seconds=time.perf_counter()-start,
        feature_sha256={a+'-FEATURES.npy':sha(OUT/(a+'-FEATURES.npy')) for a in ARMS},
        encoder_parameters=151032576,encoder_frozen=True,training_updates=0,teacher_or_oracle_parsed=False,
        protected_evaluation_opened=False))

if __name__=='__main__': main()
