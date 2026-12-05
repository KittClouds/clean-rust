"""Counterbalanced resident inference with real work on every request."""
import random
import subprocess
import torch
from common import *
from engine import Engine

LANES=('R','S','G')

def lane_order(*args):
    order=list(LANES); random.Random(stable([NAMESPACE,'lane-order',*args])).shuffle(order); return order

def main():
    check_freeze()
    for n,h in read(OUT/'PREDICTION-COMMIT.json')['files'].items(): assert sha(OUT/n)==h
    e=Engine(); selected=read(OUT/'DESIGN-FREEZE.json')['timing']['family_ids']
    public={n:list(rows(OUT/('PUBLIC-'+str(n)+'.jsonl'))) for n in COUNTS}; result=[]
    def call(row,lane,work,repeat,variant='original',cumulative=None):
        display=None
        if variant=='reordered': display=sorted(range(len(row['facts'])),key=lambda j:stable([NAMESPACE,'display-order',row['family_id'],j]))
        torch.cuda.reset_peak_memory_stats(); out=e.request(row,row['start'],'mixed',lane,display=display,audit=False)
        r=dict(lane=lane,workload=work,repeat=repeat,variant=variant,case_id=row['case_id'],family_id=row['family_id'],
            menu_size=len(row['facts']),state_index=int(':CONTINUE:' in row['case_id']),
            scores=out['scores'].tolist(),choice=out['choice'],**out['cost'])
        if cumulative is not None:
            cumulative[lane]+=r['milliseconds']; r['cumulative_ms']=cumulative[lane]
        result.append(r)
    warm=public[36][0]
    for lane in LANES: e.request(warm,warm['start'],'mixed',lane,audit=False)
    hardware=lambda:subprocess.run(['nvidia-smi','--query-gpu=memory.used,utilization.gpu,temperature.gpu',
        '--format=csv,noheader'],capture_output=True,text=True).stdout.strip()
    start_hw=hardware()
    for fi,family in enumerate(selected):
        ri=next(i for i,r in enumerate(public[12]) if r['family_id']==family)
        for state in (0,1):
            for rep in range(3):
                for n in COUNTS:
                    for lane in lane_order(family,state,'cold',rep,n): call(public[n][ri+state],lane,'cold',rep)
                cumulative={a:0. for a in LANES}
                for n in COUNTS:
                    for lane in lane_order(family,state,'nested',rep,n): call(public[n][ri+state],lane,'nested',rep,cumulative=cumulative)
            for n in COUNTS:
                row=public[n][ri+state]
                for lane in lane_order(family,state,'repeat-preparation',0,n): call(row,lane,'repeat-preparation',-1)
                for rep in range(3):
                    for variant in ('identical','reordered'):
                        for lane in lane_order(family,state,'repeat',rep,n,variant): call(row,lane,'repeat',rep,variant)
        with (OUT/'TIMING-PROGRESS.jsonl').open('a',encoding='utf-8') as f:
            f.write(json.dumps(dict(completed_family=family,index=fi+1,rows=len(result),hardware=hardware()))+'\n')
        print('TIMING_FAMILY_COMPLETE',fi+1,'/',len(selected),'rows',len(result),flush=True)
    jsonl(OUT/'TIMING-ROWS.jsonl',result)
    write(OUT/'TIMING-METADATA.json',dict(model_load_seconds_excluded=e.load_seconds,
        replacement_setup_seconds_excluded=e.replacement_setup_seconds,families=selected,warmups_per_lane=1,
        repeats=3,audit_reuse_disabled=True,head_rows=64,encoder_rows=4,hardware_start=start_hw,hardware_end=hardware(),
        timing_scope='CUDA-synchronized local request;cached-choice executor timing separately in audit costs',
        cache_used=False,protected_evaluation_opened=False))
    write(OUT/'TIMING-PREDICTION-COMMIT.json',dict(status='COMMITTED_BEFORE_ORACLE_SCORING',
        files={n:sha(OUT/n) for n in ('TIMING-ROWS.jsonl','TIMING-METADATA.json','TIMING-PROGRESS.jsonl')}))
    print('FF44_TIMING_COMMITTED',len(result),flush=True)

if __name__=='__main__': main()
