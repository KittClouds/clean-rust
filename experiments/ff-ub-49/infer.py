"""Two actual entry routes, no forced step and no oracle reads."""
import copy
import numpy as np
from common import *
from engine import Engine
from runtime import executor

def panels():
    p={'FRESH':list(rows(OUT/'PUBLIC.jsonl')),'INSPECTED':list(rows(OUT/'INSPECTED-PUBLIC.jsonl')),
       'HISTORY':list(rows(OUT/'HISTORICAL-PUBLIC.jsonl'))}
    for n in COUNTS:p['UB42-'+str(n)]=list(rows(OUT/(f'UB42-PUBLIC-{n}.jsonl')))
    return p

def decisions(e):
    records=[];proofs=[]
    for domain,pop in panels().items():
        for anchor in (ANCHORS if domain in ('FRESH','INSPECTED') else (0,)):
            for condition in CONDITIONS:
                for row in pop:
                    for route in (('DIRECT','ROLLOUT') if domain in ('FRESH','INSPECTED') else ('REGRESSION',)):
                        entry=copy.deepcopy(row)
                        if route=='DIRECT':entry['start']=row['terminal_entry']
                        def choose(current):
                            value=e.request(entry,current,anchor,condition)
                            phase='TERMINAL' if domain in ('FRESH','INSPECTED') and current==row['terminal_entry'] else 'INITIAL' if current==row['start'] else 'OTHER'
                            records.append(dict(domain=domain,case_id=row['case_id'],family_id=row['family_id'],anchor=anchor,
                                condition=condition,route=route,current=current,phase=phase,**value))
                            return value['choice']
                        result=executor().execute(entry,choose);assert executor().verify_proof(entry,result)
                        proofs.append(dict(domain=domain,case_id=row['case_id'],family_id=row['family_id'],anchor=anchor,
                            condition=condition,route=route,**result))
                print('PREDICT',domain,anchor,condition,len(pop),flush=True)
    return records,proofs

def main():
    check_freeze()
    for tag in ('MODEL-FREEZE','EXTRACTION'):
        r=read(OUT/(tag+'.json'))
        for name,h in r.get('artifacts',r.get('files',{})).items():assert sha(OUT/name)==h
    e=Engine();e.raw=np.load(OUT/'EVAL-FEATURES.npy',mmap_mode='r');r,p=decisions(e)
    jsonl(OUT/'REQUESTS.jsonl',r);jsonl(OUT/'PROOFS.jsonl',p)
    write(OUT/'PREDICTION-COMMIT.json',dict(status='ALL_ENTRY_SCORES_AND_UNCORRECTED_TRACES_COMMITTED_BEFORE_ORACLE',
        files={name:sha(OUT/name) for name in ('REQUESTS.jsonl','PROOFS.jsonl','EVAL-FEATURES.npy')},
        EVAL_oracle_opened=False,training_updates=0,protected_evaluation_opened=False))
    write(HERE.parent/'frozen-fabrique-exposure-ledger'/(NAMESPACE+'-MODEL-CONTACT.json'),dict(experiment='FF-UB-49',
        commit_sha256=sha(OUT/'PREDICTION-COMMIT.json'),fitting=False,thresholding=False,protected_evaluation='CLOSED'))
    print('FF49_PREDICTIONS_COMMITTED',len(r),len(p),flush=True)

if __name__=='__main__':main()
