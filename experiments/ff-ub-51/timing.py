"""Fixed resident canonical-R cold replay and explicit feature-cache timings."""
import subprocess
import time
import numpy as np
import torch
from common import *
from engine import Engine
from surfaces import packets
from contrast import alternate,choose

def summarize(records):
    result={}
    for workload in ('COLD_R_SOURCE_REPLAY','FEATURE_CACHE'):
        for policy in ('R','Q'):
            values=[r for r in records if r['workload']==workload and r['policy']==policy]
            latency=np.array([r['milliseconds'] for r in values])
            result[workload+'|'+policy]=dict(requests=len(values),median_ms=float(np.median(latency)),p95_ms=float(np.percentile(latency,95)),
                actual_encoder_batches=sum(r['batches'] for r in values),actual_sequences=sum(r['sequences'] for r in values),
                actual_padded_tokens=sum(r['padded_tokens'] for r in values),max_peak_allocated_bytes=max(r['peak_allocated_bytes'] for r in values))
    return result

def run_request(e,row,policy,workload):
    torch.cuda.synchronize();torch.cuda.reset_peak_memory_stats();start=time.perf_counter()
    ps=packets(row,row['start'],'C18_N96','mixed');base=[e.lookup[p['text']] for p in ps]
    alternatives=[alternate(p) for p in ps];alt=[None if p is None else e.lookup[p['text']] for p in alternatives]
    wanted=base+([v for v in alt if v is not None] if policy=='Q' else [])
    group_ids=sorted({e.catalog[fid]['source_group'] for fid in wanted});values={};tokens=0
    if workload=='COLD_R_SOURCE_REPLAY':
        for gid in group_ids:
            group=e.groups[gid];v=e.batch(group);tokens+=4*group['length']
            for target in group['targets']:values[target['feature_id']]=v[target['slot']]
    else:
        values={fid:e.raw[fid] for fid in wanted}
    def head(ids):
        block=np.zeros((64,1536),np.float32)
        for i,fid in enumerate(ids):
            if fid is not None:block[i]=(values[fid]-e.mean)/e.std
        with torch.inference_mode():return e.head(torch.as_tensor(block,device='cuda')).cpu().numpy()[:len(ids)]
    score=head(base);other=head(alt) if policy=='Q' else None
    choice=int(np.concatenate((score,np.array([e.stop],np.float32))).argmax()) if policy=='R' else choose([None if fid is None else float(score[i])-float(other[i]) for i,fid in enumerate(alt)])
    torch.cuda.synchronize();elapsed=(time.perf_counter()-start)*1000
    batches=len(group_ids) if workload=='COLD_R_SOURCE_REPLAY' else 0
    return dict(policy=policy,workload=workload,milliseconds=elapsed,batches=batches,sequences=4*batches,padded_tokens=tokens,
        requested_packets=len(set(wanted)),companion_rows=4*batches-len(set(wanted)) if batches else 0,
        base_scores=score.tolist(),alternate_scores=None if other is None else [None if fid is None else float(other[i]) for i,fid in enumerate(alt)],
        choice=choice,head_batches=1 if policy=='R' else 2,peak_allocated_bytes=torch.cuda.max_memory_allocated())

def main():
    check_freeze();assert (OUT/'PREDICTION-COMMIT.json').exists()
    e=Engine();e.raw=np.load(OUT/'EVAL-FEATURES.npy',mmap_mode='r');ids=set(read(OUT/'TIMING-SELECTION.json')['family_ids'])
    public=[r for r in rows(OUT/'PUBLIC.jsonl') if r['family_id'] in ids]
    expected={(r['case_id'],r['policy']):r for r in rows(OUT/'REQUESTS.jsonl') if r['domain']=='FRESH' and r['initial'] and r['surface']=='C18_N96' and r['condition']=='mixed'}
    before=subprocess.run(['nvidia-smi'],capture_output=True,text=True,check=True).stdout
    for workload in ('COLD_R_SOURCE_REPLAY','FEATURE_CACHE'):
        for policy in ('R','Q'):run_request(e,public[0],policy,workload)
    raw=[]
    for workload in ('COLD_R_SOURCE_REPLAY','FEATURE_CACHE'):
        for repeat in range(3):
            for i,row in enumerate(public):
                order=('R','Q') if (repeat+i)%2==0 else ('Q','R')
                for policy in order:
                    r=run_request(e,row,policy,workload);target=expected[row['case_id'],policy]
                    assert r['choice']==target['selected_action'] and r['base_scores']==target['scores'][:-1]
                    if policy=='Q':assert r['alternate_scores']==target['alternate_scores']
                    raw.append(dict(case_id=row['case_id'],family_id=row['family_id'],repeat=repeat,**r))
            print('TIMING',workload,repeat,flush=True)
    jsonl(OUT/'TIMING-ROWS.jsonl',raw)
    write(OUT/'TIMING.json',dict(status='PASS',summary=summarize(raw),model_loading_seconds=e.load_seconds,environment=e.environment,
        nvidia_smi_before=before,nvidia_smi_after=subprocess.run(['nvidia-smi'],capture_output=True,text=True,check=True).stdout,
        caveat='Cold timings replay canonical companion batches with resident weights and tokenizer. Feature-cache timings exclude extraction/population. No end-to-end cache speedup or optimized architecture lower bound is claimed.'))

if __name__=='__main__':main()
