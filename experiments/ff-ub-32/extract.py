"""Unchanged UB31 encoder kernel;exact-text cache reuse only."""
import time
import numpy as np
import torch
from common import *

def configure():
    torch.set_num_threads(4); torch.backends.cuda.matmul.allow_tf32=False; torch.backends.cudnn.allow_tf32=False

def encode(samples=None): return frozen('extract',UB31).encode(samples)

def main():
    check_freeze(); verify_parent(); started=time.perf_counter()
    texts=list(rows(OUT/'TEXTS.jsonl')); prior=list(rows(UB31/'TEXTS.jsonl')); lookup={r['text']:i for i,r in enumerate(prior)}
    old=np.load(UB31/'FEATURES.npy',mmap_mode='r'); oldlength=np.load(UB31/'TOKEN-LENGTHS.npy')
    features=np.empty((len(texts),1536),np.float32); lengths=np.empty(len(texts),np.int32); cached={}; missing=[]
    for i,r in enumerate(texts):
        if r['text'] in lookup:
            j=lookup[r['text']]; cached[str(i)]=j; features[i]=old[j]; lengths[i]=oldlength[j]
        else: missing.append(i)
    receipt={}
    if missing:
        fresh,freshlength,receipt=encode(missing)
        for i in missing: features[i]=fresh[i]; lengths[i]=freshlength[i]
    assert np.isfinite(features).all(); save_npy(OUT/'FEATURES.npy',features); save_npy(OUT/'TOKEN-LENGTHS.npy',lengths)
    write(OUT/'EXTRACTION.json',dict(parent_manifest=UB31_MANIFEST,cached_parent_row_by_new_row=cached,
        cache_hits=len(cached),newly_encoded=len(missing),new_rows=missing,new_extraction=receipt,
        seconds=time.perf_counter()-started,encoder_kernel_sha256=sha(UB31/'source'/'extract.py'),
        files={n:sha(OUT/n) for n in ('FEATURES.npy','TOKEN-LENGTHS.npy')},training_updates=0,
        graph_or_oracle_parsed=False,protected_evaluation_opened=False))
    print('FEATURES',len(cached),'cached',len(missing),'new',flush=True)

if __name__=='__main__': main()
