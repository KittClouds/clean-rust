"""Input-only R,C,K equivalence audit, with committed R results before reuse."""
import time
import platform
import subprocess
import numpy as np
import torch
from common import *
from engine import Engine,Store
from panels import public_panels
from runtime import executor

def diffs(a,b):
    d=np.abs(a.astype(np.float64)-b.astype(np.float64))
    return dict(max_abs=float(d.max()),mean_abs=float(d.mean()),p99_abs=float(np.quantile(d,.99)),
        exact_elements=int(np.count_nonzero(a.view(np.uint32)==b.view(np.uint32))),elements=int(a.size))

def audit_lane(engine,lane,public,replay=False):
    records=[]; proofs=[]; hits=[]; caches={}; costs=[]
    for domain,pop in public.items():
        for condition in CONDITIONS:
            cache=None; family=None
            for ri,row in enumerate(pop):
                if lane=='C' and row['family_id']!=family: cache=Store(); family=row['family_id']
                before=time.perf_counter(); request_records=[]
                def choose(current):
                    oldlen=len(cache.ledger) if cache else 0
                    out=engine.request(row,current,condition,lane,cache,audit=(lane in ('R','C')))
                    ref=out if lane=='R' else engine.request(row,current,condition,'R',audit=True)
                    rmargin=float(np.sort(ref['scores'])[-1])-float(np.sort(ref['scores'])[-2])
                    margin=float(np.sort(out['scores'])[-1])-float(np.sort(out['scores'])[-2])
                    numeric=diffs(out['scores'],ref['scores']); raw=diffs(out['raw'],ref['raw']); scaled=diffs(out['scaled'],ref['scaled'])
                    same_raw_head=None
                    if lane=='K':
                        h,_=engine.head_scores(ref['raw'],'K',engine.profile())
                        same_raw_head=diffs(h,ref['scores'][:-1])
                    rec=dict(lane=lane,domain=domain,condition=condition,case_id=row['case_id'],family_id=row['family_id'],
                        row_index=ri,current=current,initial=current==row['start'],menu_size=len(row['facts']),
                        scores=out['scores'].tolist(),reference_scores=ref['scores'].tolist(),choice=out['choice'],reference_choice=ref['choice'],
                        score_differences=numeric,raw_differences=raw,scaled_differences=scaled,same_reference_raw_K_head=same_raw_head,
                        winning_margin=margin,reference_winning_margin=rmargin,margin_difference=margin-rmargin)
                    records.append(rec); request_records.append(rec)
                    if cache:
                        for hit in cache.ledger[oldlen:]: hits.append(dict(domain=domain,condition=condition,case_id=row['case_id'],current=current,**hit))
                    costs.append(out['cost']); return out['choice']
                p=executor().execute(row,choose); assert executor().verify_proof(row,p)
                proofs.append(dict(lane=lane,domain=domain,condition=condition,case_id=row['case_id'],family_id=row['family_id'],**p))
                if ri%120==0: print('AUDIT',lane,domain,condition,ri,'/',len(pop),flush=True)
    return records,proofs,hits,dict(actual_encoder_batches=sum(c['encoder_batches'] for c in costs),
        actual_encoder_sequences=sum(c['encoder_sequences'] for c in costs),audit_exact_batch_hits=sum(c['audit_exact_batch_hits'] for c in costs),
        note='Equivalence instrumentation uses declared exact computational reuse;these counts and time are not serving latency',requests=len(costs))

def main():
    check_freeze(); verify_parent(); e=Engine(); e.audit_memo=True; public=public_panels()
    env=dict(Python=platform.python_version(),Torch=torch.__version__,CUDA=torch.version.cuda,GPU=torch.cuda.get_device_name(),
        TF32=False,FP32=True,model_load_seconds=e.load_seconds,
        total_runtime_setup_seconds=e.setup_seconds,concurrent_workloads='Shared workstation;unrelated workloads preserved;GPU occupancy recorded',
        hardware_start=subprocess.run(['nvidia-smi','--query-gpu=memory.used,utilization.gpu,temperature.gpu','--format=csv,noheader'],capture_output=True,text=True).stdout.strip())
    write(OUT/'ENVIRONMENT.json',env)
    write(OUT/'RUNTIME-CACHE-IDENTITY.json',dict(identity=e.identity,sha256=e.abi))
    raw,cost=e.prepare_reference(); save_npy(OUT/'REFERENCE-FEATURES.npy',raw)
    old=np.stack([np.load(UB42/(a+'-FEATURES.npy'),mmap_mode='r') for a in FORMS])
    write(OUT/'REFERENCE-REPRODUCTION.json',dict(raw=diffs(raw,old),actual_source_work=cost,model_load_seconds=e.load_seconds))
    basefiles=['REFERENCE-FEATURES.npy','REFERENCE-REPRODUCTION.json','ENVIRONMENT.json','RUNTIME-CACHE-IDENTITY.json']; names=basefiles.copy()
    for lane in ('R','C','K'):
        if lane=='K': e.capture=(OUT/'K-BATCH-FEATURES.bin').open('xb')
        start=time.perf_counter(); r,p,h,c=audit_lane(e,lane,public)
        jsonl(OUT/(lane+'-REQUESTS.jsonl'),r); jsonl(OUT/(lane+'-PROOFS.jsonl'),p)
        jsonl(OUT/(lane+'-CACHE-LEDGER.jsonl'),h)
        write(OUT/(lane+'-AUDIT-COST.json'),dict(seconds=time.perf_counter()-start,**c))
        files=[lane+'-REQUESTS.jsonl',lane+'-PROOFS.jsonl',lane+'-CACHE-LEDGER.jsonl',lane+'-AUDIT-COST.json']; names+=files
        if lane=='R': files+=basefiles
        if lane=='K':
            e.capture.close(); e.capture=None; jsonl(OUT/'K-BATCH-INDEX.jsonl',e.capture_index)
            files+=['K-BATCH-FEATURES.bin','K-BATCH-INDEX.jsonl']; names+=['K-BATCH-FEATURES.bin','K-BATCH-INDEX.jsonl']
        write(OUT/(lane+'-PREDICTION-COMMIT.json'),dict(status='COMMITTED_BEFORE_ORACLE_SCORING',files={n:sha(OUT/n) for n in files}))
        del r,p,h
    write(OUT/'PREDICTION-COMMIT.json',dict(status='ALL_LANES_COMMITTED_BEFORE_EVAL_ORACLE_SCORING',
        files={n:sha(OUT/n) for n in names},protected_evaluation_opened=False))
    print('ALL_THREE_LANES_COMMITTED',flush=True)

if __name__=='__main__': main()
