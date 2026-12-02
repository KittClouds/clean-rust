"""Real cold, nested and repeated requests; no equivalence-audit reuse."""
import time
import math
import random
import subprocess
import numpy as np
import torch
from common import *
from engine import Store
from timing_engine_v02 import Engine

def lane_order(*args):
    order=['R','C','K']; random.Random(stable([NAMESPACE,'lane-order',*args])).shuffle(order); return order

def main():
    check_freeze(); commit=read(OUT/'PREDICTION-COMMIT.json')
    for n,h in commit['files'].items(): assert sha(OUT/n)==h
    e=Engine(); e.audit_memo=False; write(OUT/'TIMING-RUNTIME-CACHE-IDENTITY.json',dict(identity=e.identity,sha256=e.abi)); selected=read(OUT/'DESIGN-FREEZE.json')['timing']['family_ids']
    public={n:list(rows(OUT/('PUBLIC-'+str(n)+'.jsonl'))) for n in COUNTS}
    results=[]; ledger=[]; progress=OUT/'TIMING-PROGRESS.jsonl'
    def call(row,lane,cache,profile,repeat,variant='original',cumulative=None):
        display=None
        if variant=='reordered': display=sorted(range(len(row['facts'])),key=lambda j:stable([NAMESPACE,'display-order',row['family_id'],j]))
        if cache: cache.ledger.clear()
        torch.cuda.reset_peak_memory_stats(); out=e.request(row,row['start'],'mixed',lane,cache,display,audit=False)
        cost=out['cost']; record=dict(lane=lane,workload=profile,repeat=repeat,variant=variant,family_id=row['family_id'],
            case_id=row['case_id'],menu_size=len(row['facts']),state_index=0 if ':STOP:' in row['case_id'] else 1,
            choice=out['choice'],scores=out['scores'].tolist(),**cost)
        if cumulative is not None:
            cumulative[lane]+=cost['milliseconds']; record['cumulative_ms']=cumulative[lane]
        results.append(record)
        if cache:
            ledger.extend(dict(workload=profile,repeat=repeat,variant=variant,case_id=row['case_id'],**r) for r in cache.ledger)
        return record
    warm=public[36][0]
    for lane in ('R','C','K'): e.request(warm,warm['start'],'mixed',lane,Store() if lane=='C' else None,audit=False)
    hardware_start=subprocess.run(['nvidia-smi','--query-gpu=memory.used,utilization.gpu,temperature.gpu','--format=csv,noheader'],capture_output=True,text=True).stdout.strip()
    for fi,family in enumerate(selected):
        ri=next(i for i,r in enumerate(public[12]) if r['family_id']==family)
        for state in (0,1):
            for repeat in range(3):
                for n in COUNTS:
                    row=public[n][ri+state]
                    for lane in lane_order(family,state,'cold',repeat,n):
                        call(row,lane,Store() if lane=='C' else None,'cold',repeat)
                cache=Store(); cumulative={a:0. for a in ('R','C','K')}
                for n in COUNTS:
                    for lane in lane_order(family,state,'nested',repeat,n):
                        call(public[n][ri+state],lane,cache if lane=='C' else None,'nested',repeat,cumulative=cumulative)
            for n in COUNTS:
                row=public[n][ri+state]; cache=Store()
                for lane in lane_order(family,state,'repeat-preparation',0,n):
                    call(row,lane,cache if lane=='C' else None,'repeat-preparation',-1)
                for repeat in range(3):
                    for variant in ('identical','reordered'):
                        for lane in lane_order(family,state,'repeat',repeat,n,variant):
                            call(row,lane,cache if lane=='C' else None,'repeat',repeat,variant)
        # Journal only complete family blocks; never log inside a measured request.
        with progress.open('a',encoding='utf-8') as f:
            f.write(json.dumps(dict(completed_family=family,index=fi+1,total=len(selected),timed_rows=len(results)))+'\n')
        print('TIMING_FAMILY_COMPLETE',fi+1,'/',len(selected),'rows',len(results),flush=True)
    jsonl(OUT/'TIMING-ROWS.jsonl',results); jsonl(OUT/'TIMING-CACHE-LEDGER.jsonl',ledger)
    write(OUT/'TIMING-METADATA.json',dict(model_load_seconds_excluded=e.load_seconds,families=selected,
        warmups_per_lane=1,conditions=['mixed'],repeats=3,audit_reuse_disabled=True,encoder_microbatch_K=12,
        timing_scope='Synchronized local selector request;unchanged executor assessed separately in equivalence audit',
        hardware_start=hardware_start,hardware_end=subprocess.run(['nvidia-smi','--query-gpu=memory.used,utilization.gpu,temperature.gpu','--format=csv,noheader'],capture_output=True,text=True).stdout.strip(),
        CPU_cache_size='Exact retained identity+array payload bytes;Python allocator overhead excluded',
        protected_evaluation_opened=False))
    print('TIMING_COMMITTED',len(results),flush=True)

if __name__=='__main__': main()
