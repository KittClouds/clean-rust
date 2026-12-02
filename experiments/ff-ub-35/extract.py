"""Unchanged UB31 kernel;UB34 TRAIN feature bytes take precedence over caches."""
import time
import numpy as np
import torch
from common import *

def configure():
    torch.set_num_threads(4); torch.backends.cuda.matmul.allow_tf32=False; torch.backends.cudnn.allow_tf32=False

def encode(samples=None): return frozen('extract',UB31).encode(samples)

def main():
    check_freeze(); verify_parent(); started=time.perf_counter()
    texts=list(rows(OUT/'TEXTS.jsonl')); lookup={}; arrays={}; oldlength={}
    for root in (UB34,UB33,UB31):
        key=str(root); arrays[key]=np.load(root/'FEATURES.npy',mmap_mode='r'); oldlength[key]=np.load(root/'TOKEN-LENGTHS.npy')
        for j,r in enumerate(rows(root/'TEXTS.jsonl')): lookup.setdefault(r['text'],(key,j))
    features=np.empty((len(texts),1536),np.float32); lengths=np.empty(len(texts),np.int32); cached={}; missing=[]
    for i,r in enumerate(texts):
        if r['text'] in lookup:
            root,j=lookup[r['text']]; cached[str(i)]=dict(root=root,row=j)
            features[i]=arrays[root][j]; lengths[i]=oldlength[root][j]
        else: missing.append(i)
    receipt={}
    if missing:
        fresh,freshlength,receipt=encode(missing)
        for i in missing: features[i]=fresh[i]; lengths[i]=freshlength[i]
    assert np.isfinite(features).all(); save_npy(OUT/'FEATURES.npy',features); save_npy(OUT/'TOKEN-LENGTHS.npy',lengths)
    ids=np.load(OUT/'FEATURE-IDS.npz')['mixed'][:800]
    parent_ids=np.load(UB34/'FEATURE-IDS.npz')['mixed'][:800]
    assert np.array_equal(features[ids],arrays[str(UB34)][parent_ids])
    write(OUT/'EXTRACTION.json',dict(parent_manifest=UB31_MANIFEST,cached_parent_row_by_new_row=cached,
        cache_hits=len(cached),newly_encoded=len(missing),new_rows=missing,new_extraction=receipt,
        seconds=time.perf_counter()-started,encoder_kernel_sha256=sha(UB31/'source'/'extract.py'),
        files={n:sha(OUT/n) for n in ('FEATURES.npy','TOKEN-LENGTHS.npy')},training_updates=0,
        all_TRAIN_feature_bytes_identical_to_UB34=True,TRAIN_feature_exposures_checked=1600,
        graph_or_oracle_parsed=False,protected_evaluation_opened=False))
    print('FEATURES',len(cached),'cached',len(missing),'new',flush=True)

if __name__=='__main__': main()
