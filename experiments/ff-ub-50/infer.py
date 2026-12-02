"""Frozen menu decisions and separate score-only question probes, public inputs only."""
import numpy as np
from common import *
from surfaces import pairs,key
from runtime import executor
from engine import Engine

def panels():
    p={'FRESH':list(rows(OUT/'PUBLIC.jsonl')),'HISTORY':list(rows(OUT/'HISTORICAL-PUBLIC.jsonl'))}
    for count in COUNTS:p['UB42-'+str(count)]=list(rows(OUT/(f'UB42-PUBLIC-{count}.jsonl')))
    return p

def decisions(e):
    records=[];proofs=[]
    for domain,pop in panels().items():
        surfaces=[key(c,n) for c,n in pairs()] if domain=='FRESH' else ['LEGACY']
        for surface in surfaces:
            for condition in CONDITIONS:
                for row in pop:
                    def choose(current):
                        r=e.request(row,current,surface,condition)
                        records.append(dict(domain=domain,surface=surface,condition=condition,case_id=row['case_id'],family_id=row['family_id'],
                            current=current,initial=current==row['start'],**r))
                        return r['choice']
                    p=executor().execute(row,choose);assert executor().verify_proof(row,p)
                    proofs.append(dict(domain=domain,surface=surface,condition=condition,case_id=row['case_id'],family_id=row['family_id'],**p))
            print('PREDICT',domain,surface,len(pop),flush=True)
    return records,proofs

def score_probes(e):
    public=list(rows(OUT/'PROBE-PUBLIC.jsonl'));result=[];raw=np.empty((len(public),1536),np.float32);scaled=np.empty_like(raw)
    for i,p in enumerate(public):
        score,stop,r,s=e.probe(p['feature_id'],p['head_slot']);raw[i]=r;scaled[i]=s
        result.append(dict(probe_id=p['probe_id'],feature_id=p['feature_id'],head_slot=p['head_slot'],score=score,STOP_score=stop,margin=score-stop))
    return result,raw,scaled

def main():
    check_freeze()
    for tag in ('MODEL-FREEZE','EXTRACTION'):
        p=read(OUT/(tag+'.json'))
        for n,h in p.get('artifacts',p.get('files',{})).items():assert sha(OUT/n)==h
    e=Engine();e.raw=np.load(OUT/'EVAL-FEATURES.npy',mmap_mode='r');r,p=decisions(e)
    probes,raw,scaled=score_probes(e)
    jsonl(OUT/'REQUESTS.jsonl',r);jsonl(OUT/'PROOFS.jsonl',p);jsonl(OUT/'PROBE-SCORES.jsonl',probes)
    save_npy(OUT/'PROBE-RAW-FEATURES.npy',raw);save_npy(OUT/'PROBE-SCALED-FEATURES.npy',scaled)
    names=['REQUESTS.jsonl','PROOFS.jsonl','PROBE-SCORES.jsonl','PROBE-RAW-FEATURES.npy','PROBE-SCALED-FEATURES.npy','EVAL-FEATURES.npy']
    write(OUT/'PREDICTION-COMMIT.json',dict(status='ALL_WORLD_AND_SCORE_PROBES_COMMITTED_BEFORE_EVAL_ORACLES',files={n:sha(OUT/n) for n in names},
        training_updates=0,thresholding=False,protected_evaluation_opened=False))
    write(HERE.parent/'frozen-fabrique-exposure-ledger'/(NAMESPACE+'-MODEL-CONTACT.json'),dict(experiment='FF-UB-50',
        commit_sha256=sha(OUT/'PREDICTION-COMMIT.json'),fitting=False,thresholding=False,protected_evaluation='CLOSED'))
    print('FF50_PREDICTIONS_COMMITTED',len(r),len(p),len(probes),flush=True)

if __name__=='__main__':main()
