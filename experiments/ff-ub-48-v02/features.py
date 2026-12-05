"""Separate TRAIN extraction from frozen-checkpoint EVAL extraction."""
import sys
import time
import numpy as np
from common import *
from engine import Engine

def extract(domain):
    check_freeze()
    if domain=='EVAL':
        for name,h in read(OUT/'MODEL-FREEZE.json')['artifacts'].items():assert sha(OUT/name)==h
    e=Engine(domain);started=time.perf_counter();cost,witness=e.prepare_features()
    old=np.load(UB47/'FEATURES.npy',mmap_mode='r');known=[r for r in e.catalog if r['historical']]
    exact=sum(np.array_equal(e.raw[r['feature_id']].view(np.uint32),old[r['parent_feature_id']].view(np.uint32)) for r in known)
    assert exact==len(known),'R_KNOWN_FEATURE_REPRODUCTION_FAILURE'
    save_npy(OUT/(domain+'-FEATURES.npy'),e.raw);jsonl(OUT/(domain+'-BATCH-WITNESSES.jsonl'),witness)
    if domain=='TRAIN':
        lookup=e.lookup
        for form in FORMS:
            raw=np.load(UB40/(form+'-FEATURES.npy'),mmap_mode='r')
            ids=[lookup[r['text']] for r in rows(UB40/(form+'-TEXTS.jsonl'))]
            assert np.array_equal(e.raw[ids].view(np.uint32),raw.view(np.uint32))
    names=[domain+'-FEATURES.npy',domain+'-BATCH-WITNESSES.jsonl']
    write(OUT/(domain+'-EXTRACTION.json'),dict(status='PASS',domain=domain,seconds=time.perf_counter()-started,
        source_work=cost,known_packets_reencoded=len(known),known_bit_exact_packets=exact,environment=e.environment,
        EVAL_oracle_opened=False,EVAL_encoded=domain=='EVAL',files={n:sha(OUT/n) for n in names},protected_evaluation_opened=False))
    print('FF48_FEATURES_COMMITTED',domain,len(e.raw),cost,flush=True)

if __name__=='__main__':extract(sys.argv[1])
