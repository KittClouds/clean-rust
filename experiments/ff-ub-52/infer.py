"""Pointwise frozen logits only; no labels, contrasts, policy fitting or actions."""
import time
import numpy as np
from common import *
from engine import Engine

def predict(e):
    result=[];scores={}
    for i,r in enumerate(e.catalog):
        value,stop,_,_=e.probe(r['feature_id'],0);scores[r['feature_id']]=dict(feature_id=r['feature_id'],score=value,STOP_score=stop)
        if i%2000==0:print('POINTWISE_SCORE',i,'/',len(e.catalog),flush=True)
    for name,id_name in [('PROBE-PUBLIC.jsonl','probe_id'),('REGRESSION-PUBLIC.jsonl','regression_id')]:
        result.append([dict(**{id_name:p[id_name]},**scores[p['feature_id']]) for p in rows(OUT/name)])
    return list(scores.values()),*result

def main():
    check_freeze()
    for name,h in read(OUT/'EXTRACTION.json')['files'].items():assert sha(OUT/name)==h
    e=Engine();e.raw=np.load(OUT/'EVAL-FEATURES.npy',mmap_mode='r');started=time.perf_counter();all_scores,probes,reg=predict(e)
    for name,value in [('CATALOG-SCORES.jsonl',all_scores),('PROBE-SCORES.jsonl',probes),('REGRESSION-SCORES.jsonl',reg)]:jsonl(OUT/name,value)
    write(OUT/'INFERENCE-COST.json',dict(unique_head_calls=len(all_scores),head_rows=64*len(all_scores),score_occurrences=len(probes),
        seconds=time.perf_counter()-started,model_loading_seconds=e.load_seconds,operational_latency_benchmark=False))
    names=['CATALOG-SCORES.jsonl','PROBE-SCORES.jsonl','REGRESSION-SCORES.jsonl','INFERENCE-COST.json','EVAL-FEATURES.npy']
    write(OUT/'PREDICTION-COMMIT.json',dict(status='ALL_POINTWISE_LOGITS_COMMITTED_BEFORE_FRESH_ORACLE_SCORING',files={n:sha(OUT/n) for n in names},
        no_policy_change=True,training_updates=0,protected_evaluation_opened=False))
    write(HERE.parent/'frozen-fabrique-exposure-ledger'/(NAMESPACE+'-MODEL-CONTACT.json'),dict(experiment='FF-UB-52',
        prediction_commit_sha256=sha(OUT/'PREDICTION-COMMIT.json'),fitting=False,thresholding=False,protected_evaluation='CLOSED'))
    print('FF52_PREDICTIONS_COMMITTED',len(all_scores),len(probes),len(reg),flush=True)

if __name__=='__main__':main()
