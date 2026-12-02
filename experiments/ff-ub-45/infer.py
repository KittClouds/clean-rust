"""Input-only inference. No EVAL oracle or preparation-worker imports."""
import subprocess
import time
import numpy as np
from common import *
from engine import Engine
from runtime import executor

def panels():
    result={'FRESH':list(rows(OUT/'PUBLIC.jsonl'))}
    for n in COUNTS: result['UB42-'+str(n)]=list(rows(OUT/(f'UB42-PUBLIC-{n}.jsonl')))
    result['HISTORY']=list(rows(OUT/'HISTORICAL-PUBLIC.jsonl'))
    return result

def decisions(e):
    records=[]; proofs=[]
    for domain,pop in panels().items():
        for surface in (('A','B','C') if domain=='FRESH' else ('A',)):
            for condition in CONDITIONS:
                for ri,row in enumerate(pop):
                    def choose(current):
                        r=e.request(row,current,surface,condition)
                        records.append(dict(domain=domain,surface=surface,condition=condition,
                            case_id=row['case_id'],family_id=row['family_id'],current=current,
                            initial=current==row['start'],**r))
                        return r['choice']
                    p=executor().execute(row,choose)
                    assert executor().verify_proof(row,p)
                    proofs.append(dict(domain=domain,surface=surface,condition=condition,
                        case_id=row['case_id'],family_id=row['family_id'],**p))
                print('PREDICT',domain,surface,condition,len(pop),flush=True)
    return records,proofs

def main():
    check_freeze(); e=Engine(); started=time.perf_counter()
    write(OUT/'ENVIRONMENT.json',dict(runtime=e.environment,model_load_seconds=e.load_seconds,
        shared_workstation=True,unrelated_work_preserved=True,hardware=subprocess.run(['nvidia-smi',
        '--query-gpu=name,memory.used,utilization.gpu,temperature.gpu','--format=csv,noheader'],
        capture_output=True,text=True).stdout.strip()))
    cost,witness=e.prepare_features(); save_npy(OUT/'FEATURES.npy',e.raw)
    jsonl(OUT/'BATCH-WITNESSES.jsonl',witness)
    # Numerical preservation comparison contains no graph labels.
    prior=np.load(UB44/'REFERENCE-FEATURES.npy',mmap_mode='r'); old={}
    for fi,form in enumerate(FORMS):
        for j,r in enumerate(rows(UB44/(form+'-TEXTS.jsonl'))): old[r['text']]=prior[fi,j]
    exact=sum(np.array_equal(e.raw[r['feature_id']].view(np.uint32),old[r['text']].view(np.uint32))
        for r in e.catalog if r['historical'])
    drift=max(float(np.max(np.abs(e.raw[r['feature_id']].astype(np.float64)-old[r['text']])))
        for r in e.catalog if r['historical'])
    write(OUT/'R-REPRODUCTION.json',dict(historical_packets=len(old),bit_exact_packets=exact,max_raw_abs=drift,
        source_work=cost,all_C_new_features_reencoded=True))
    assert exact==len(old) and drift==0,'CANONICAL_R_REPRODUCTION_FAILURE'
    r,p=decisions(e); jsonl(OUT/'REQUESTS.jsonl',r); jsonl(OUT/'PROOFS.jsonl',p)
    write(OUT/'INFERENCE-RECEIPT.json',dict(seconds=time.perf_counter()-started,requests=len(r),proofs=len(p),
        training_updates=0,backbone_updates=0,EVAL_oracle_opened=False,protected_evaluation_opened=False))
    files=['ENVIRONMENT.json','FEATURES.npy','BATCH-WITNESSES.jsonl','R-REPRODUCTION.json','REQUESTS.jsonl','PROOFS.jsonl','INFERENCE-RECEIPT.json']
    write(OUT/'PREDICTION-COMMIT.json',dict(status='COMMITTED_BEFORE_ORACLE_SCORING',files={n:sha(OUT/n) for n in files},
        protected_evaluation_opened=False))
    print('FF45_PREDICTIONS_COMMITTED',flush=True)

if __name__=='__main__': main()
