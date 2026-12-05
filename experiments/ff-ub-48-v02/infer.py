"""Public-only two-head inference, unchanged rejecting executor, no oracle reads."""
import time
import numpy as np
import torch
from common import *
from engine import Engine
from runtime import executor

def panels():
    result={'FRESH':list(rows(OUT/'PUBLIC.jsonl')),'HISTORY':list(rows(OUT/'HISTORICAL-PUBLIC.jsonl'))}
    for n in COUNTS:result['UB42-'+str(n)]=list(rows(OUT/(f'UB42-PUBLIC-{n}.jsonl')))
    return result

def use_head(e,arm):
    state=torch.load(OUT/(arm+'-head.pt'),weights_only=True,map_location='cpu')['state']
    e.head.load_state_dict(state);e.head.eval();e.head.requires_grad_(False);e.stop=np.float32(e.head.stop_bias.detach().cpu())

def decisions(e):
    records=[];proofs=[]
    for arm in MODELS:
        use_head(e,arm)
        for domain,pop in panels().items():
            for condition in CONDITIONS:
                for row in pop:
                    anchor=row['anchor'] if domain=='FRESH' else 0
                    def choose(current):
                        r=e.request(row,current,anchor,condition)
                        records.append(dict(arm=arm,domain=domain,group=row.get('group','HISTORICAL'),anchor=anchor,
                            condition=condition,case_id=row['case_id'],family_id=row['family_id'],current=current,
                            initial=current==row['start'],**r))
                        return r['choice']
                    p=executor().execute(row,choose);assert executor().verify_proof(row,p)
                    proofs.append(dict(arm=arm,domain=domain,group=row.get('group','HISTORICAL'),condition=condition,
                        case_id=row['case_id'],family_id=row['family_id'],**p))
                print('PREDICT',arm,domain,condition,len(pop),flush=True)
    return records,proofs

def main():
    check_freeze()
    for tag in ('MODEL-FREEZE','EVAL-EXTRACTION'):
        r=read(OUT/(tag+'.json'))
        for name,h in r.get('artifacts',r.get('files',{})).items():assert sha(OUT/name)==h
    e=Engine();e.raw=np.load(OUT/'EVAL-FEATURES.npy',mmap_mode='r');started=time.perf_counter()
    records,proofs=decisions(e);jsonl(OUT/'REQUESTS.jsonl',records);jsonl(OUT/'PROOFS.jsonl',proofs)
    write(OUT/'INFERENCE-RECEIPT.json',dict(seconds=time.perf_counter()-started,requests=len(records),proofs=len(proofs),
        EVAL_oracle_opened=False,protected_evaluation_opened=False))
    names=['REQUESTS.jsonl','PROOFS.jsonl','INFERENCE-RECEIPT.json','EVAL-FEATURES.npy']
    write(OUT/'PREDICTION-COMMIT.json',dict(status='ALL_PREDICTIONS_COMMITTED_BEFORE_ORACLE_SCORING',files={n:sha(OUT/n) for n in names},
        model_freeze_sha256=sha(OUT/'MODEL-FREEZE.json'),protected_evaluation_opened=False))
    ledger=HERE.parent/'frozen-fabrique-exposure-ledger'
    write(ledger/(NAMESPACE+'-MODEL-CONTACT.json'),dict(experiment='FF-UB-48',predictions_sha256=sha(OUT/'PREDICTION-COMMIT.json'),
        EVAL_oracle_opened=False,thresholding=False,protected_evaluation='CLOSED'))
    print('FF48_PREDICTIONS_COMMITTED',flush=True)

if __name__=='__main__':main()
