"""Both frozen policies; no oracle labels opened before prediction commitment."""
import numpy as np
from common import *
from surfaces import pairs,key
from contrast import alternate,choose
from runtime import executor
from engine import Engine

def panels():
    p={'FRESH':list(rows(OUT/'PUBLIC.jsonl')),'HISTORY':list(rows(OUT/'HISTORICAL-PUBLIC.jsonl'))}
    for count in COUNTS:p['UB42-'+str(count)]=list(rows(OUT/(f'UB42-PUBLIC-{count}.jsonl')))
    return p

def decisions(e):
    records=[];proofs=[];calls=0
    for domain,pop in panels().items():
        surfaces=[key(c,n) for c,n in pairs()] if domain=='FRESH' else ['LEGACY']
        for surface in surfaces:
            for condition in CONDITIONS:
                for row in pop:
                    cache={}
                    for policy in ('R','Q'):
                        def select(current):
                            nonlocal calls
                            if current not in cache:
                                cache[current]=e.contrast_request(row,current,surface,condition);calls+=1
                            r=cache[current]
                            choice=r['choice'] if policy=='R' else r['relative_choice']
                            records.append(dict(domain=domain,surface=surface,condition=condition,case_id=row['case_id'],family_id=row['family_id'],
                                policy=policy,current=current,initial=current==row['start'],selected_action=choice,**r))
                            return choice
                        proof=executor().execute(row,select);assert executor().verify_proof(row,proof)
                        proofs.append(dict(domain=domain,surface=surface,condition=condition,case_id=row['case_id'],family_id=row['family_id'],policy=policy,**proof))
            print('PREDICT',domain,surface,len(pop),flush=True)
    return records,proofs,dict(unique_state_requests=calls,head_batches=2*calls,head_rows=128*calls,
        note='Public identical requests shared across R/Q for experiment collection,not a cold inference speedup')

def score_probes(e):
    public=list(rows(OUT/'PROBE-PUBLIC.jsonl'));result=[]
    for p in public:
        score,stop,raw,scaled=e.probe(p['feature_id'],p['head_slot']);a=alternate(p)
        fid=None if a is None else e.lookup[a['text']]
        alt=None if fid is None else e.probe(fid,p['head_slot'])[0]
        delta=None if alt is None else score-alt
        result.append(dict(probe_id=p['probe_id'],feature_id=p['feature_id'],score=score,STOP_score=stop,
            alternate_feature_id=fid,alternate_score=alt,contrast=delta,R_action=int(score<stop),Q_action=choose([delta])))
    return result

def main():
    check_freeze()
    for tag in ('MODEL-FREEZE','EXTRACTION'):
        p=read(OUT/(tag+'.json'))
        for n,h in p.get('artifacts',p.get('files',{})).items():assert sha(OUT/n)==h
    e=Engine();e.raw=np.load(OUT/'EVAL-FEATURES.npy',mmap_mode='r');r,p,c=decisions(e);probes=score_probes(e)
    jsonl(OUT/'REQUESTS.jsonl',r);jsonl(OUT/'PROOFS.jsonl',p);jsonl(OUT/'PROBE-SCORES.jsonl',probes)
    write(OUT/'INFERENCE-COST.json',c)
    names=['REQUESTS.jsonl','PROOFS.jsonl','PROBE-SCORES.jsonl','INFERENCE-COST.json','EVAL-FEATURES.npy']
    write(OUT/'PREDICTION-COMMIT.json',dict(status='ALL_R_Q_PREDICTIONS_COMMITTED_BEFORE_ORACLE_SCORING',files={n:sha(OUT/n) for n in names},
        fitting=False,threshold_search=False,protected_evaluation_opened=False))
    write(HERE.parent/'frozen-fabrique-exposure-ledger'/(NAMESPACE+'-MODEL-CONTACT.json'),dict(experiment='FF-UB-51',
        commit_sha256=sha(OUT/'PREDICTION-COMMIT.json'),fitting=False,thresholding=False,protected_evaluation='CLOSED'))
    print('FF51_PREDICTIONS_COMMITTED',len(r),len(p),len(probes),flush=True)

if __name__=='__main__':main()
