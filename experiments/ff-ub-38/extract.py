"""Reuse the exact pinned UB37 final-layer feature kernel, with no caching."""
import time
import numpy as np
import torch
from common import *

def configure():
    torch.set_num_threads(4); torch.backends.cuda.matmul.allow_tf32=False; torch.backends.cudnn.allow_tf32=False

def encode(samples=None):
    return frozen('extract',UB37).encode(samples)

def main():
    check_freeze(); verify_parent(); start=time.perf_counter()
    features,lengths,r=encode(); assert features.shape[1]==1536 and np.isfinite(features).all()
    save_npy(OUT/'FEATURES.npy',features); save_npy(OUT/'TOKEN-LENGTHS.npy',lengths)
    r.update(seconds=time.perf_counter()-start,unique_texts=len(features),raw_feature_cache_reused=False,
        kernel_source_sha256=sha(UB37/'source/extract.py'),
        files={n:sha(OUT/n) for n in ('FEATURES.npy','TOKEN-LENGTHS.npy')})
    write(OUT/'EXTRACTION.json',r); print('FEATURES_COMPLETE',features.shape,flush=True)

if __name__=='__main__': main()
