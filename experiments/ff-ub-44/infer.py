"""Public-only exhaustive shaped execution and committed score/proof ledgers."""
import time
import subprocess
import numpy as np
from common import *
from engine import Engine
from panels import public_panels
from runtime import executor

def diffs(a,b):
    d=np.abs(a.astype(np.float64)-b.astype(np.float64))
    return dict(max_abs=float(d.max()),mean_abs=float(d.mean()),p99_abs=float(np.quantile(d,.99)),
        exact_elements=int(np.count_nonzero(a.view(np.uint32)==b.view(np.uint32))),elements=int(a.size))

def audit_lane(e,lane,public):
    records=[]; proofs=[]; costs=[]; execution=[]
    for domain,pop in public.items():
        for condition in CONDITIONS:
            for ri,row in enumerate(pop):
                decisions={}
                def choose(current):
                    out=e.request(row,current,condition,lane,audit=True)
                    ref=out if lane=='R' else e.request(row,current,condition,'R',audit=True)
                    margin=float(np.sort(out['scores'])[-1])-float(np.sort(out['scores'])[-2])
                    rm=float(np.sort(ref['scores'])[-1])-float(np.sort(ref['scores'])[-2])
                    records.append(dict(lane=lane,domain=domain,condition=condition,case_id=row['case_id'],
                        family_id=row['family_id'],current=current,initial=current==row['start'],menu_size=len(row['facts']),
                        scores=out['scores'].tolist(),reference_scores=ref['scores'].tolist(),choice=out['choice'],reference_choice=ref['choice'],
                        score_differences=diffs(out['scores'],ref['scores']),raw_differences=diffs(out['raw'],ref['raw']),
                        scaled_differences=diffs(out['scaled'],ref['scaled']),winning_margin=margin,
                        reference_winning_margin=rm,margin_difference=margin-rm))
                    costs.append(out['cost']); decisions[current]=out['choice']; return out['choice']
                p=executor().execute(row,choose)
                assert executor().verify_proof(row,p)
                proofs.append(dict(lane=lane,domain=domain,condition=condition,case_id=row['case_id'],family_id=row['family_id'],**p))
                begin=time.perf_counter()
                for _ in range(10): assert executor().execute(row,lambda c:decisions[c])==p
                execution.append(1000*(time.perf_counter()-begin)/10)
                if ri%120==0: print('AUDIT',lane,domain,condition,ri,'/',len(pop),flush=True)
    return records,proofs,dict(requests=len(costs),actual_encoder_batches=sum(c['encoder_batches'] for c in costs),
        actual_encoder_sequences=sum(c['encoder_sequences'] for c in costs),
        audit_exact_batch_hits=sum(c['audit_exact_batch_hits'] for c in costs),
        executor_cached_decision_only_ms_median=float(np.median(execution)),
        executor_cached_decision_only_ms_p95=float(np.quantile(execution,.95)),
        note='Audit reuse and cached-choice executor microbenchmark are not neural serving latency')

def main():
    check_freeze(); verify_parent(); e=Engine(); public=public_panels()
    write(OUT/'ENVIRONMENT.json',dict(identity=e.identity,ABI=e.abi,model_load_seconds=e.load_seconds,
        model_runtime_setup_seconds=e.setup_seconds,replacement_setup_seconds=e.replacement_setup_seconds,
        hardware_start=subprocess.run(['nvidia-smi','--query-gpu=name,memory.used,utilization.gpu,temperature.gpu',
            '--format=csv,noheader'],capture_output=True,text=True).stdout.strip(),
        concurrent_workloads='Shared workstation;unrelated processes preserved',protected_evaluation_opened=False))
    raw,cost=e.prepare_reference(); save_npy(OUT/'REFERENCE-FEATURES.npy',raw)
    old=np.load(UB43/'REFERENCE-FEATURES.npy',mmap_mode='r')
    write(OUT/'REFERENCE-REPRODUCTION.json',dict(raw=diffs(raw,old),actual_source_work=cost))
    names=['ENVIRONMENT.json','REFERENCE-FEATURES.npy','REFERENCE-REPRODUCTION.json']
    for lane in ('R','S','G'):
        start=time.perf_counter(); e.witnesses={}; e.capture_index=[]
        if lane!='R': e.capture=(OUT/(lane+'-BATCH-FEATURES.bin')).open('xb')
        r,p,c=audit_lane(e,lane,public)
        jsonl(OUT/(lane+'-REQUESTS.jsonl'),r); jsonl(OUT/(lane+'-PROOFS.jsonl'),p)
        write(OUT/(lane+'-AUDIT-COST.json'),dict(seconds=time.perf_counter()-start,**c))
        fs=[lane+'-REQUESTS.jsonl',lane+'-PROOFS.jsonl',lane+'-AUDIT-COST.json']
        if lane!='R':
            e.capture.close(); e.capture=None
            jsonl(OUT/(lane+'-BATCH-INDEX.jsonl'),e.capture_index)
            jsonl(OUT/(lane+'-SHAPE-WITNESSES.jsonl'),[dict(key=k,**v) for k,v in sorted(e.witnesses.items())])
            fs += [lane+'-BATCH-FEATURES.bin',lane+'-BATCH-INDEX.jsonl',lane+'-SHAPE-WITNESSES.jsonl']
        names+=fs
        write(OUT/(lane+'-PREDICTION-COMMIT.json'),dict(status='COMMITTED_BEFORE_ORACLE_SCORING',files={n:sha(OUT/n) for n in fs}))
        del r,p
    write(OUT/'PREDICTION-COMMIT.json',dict(status='ALL_LANES_COMMITTED_BEFORE_ORACLE_SCORING',
        files={n:sha(OUT/n) for n in names},protected_evaluation_opened=False))
    print('FF44_ALL_LANES_COMMITTED',flush=True)

if __name__=='__main__': main()
