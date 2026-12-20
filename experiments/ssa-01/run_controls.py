"""Bounded six-checkpoint development controls, no ref-driven inference."""
import argparse,subprocess,time
from common import *

def run(controls,matched,destination):
    root=PACKAGE/destination;root.mkdir(parents=True,exist_ok=False);records=[]
    for seed in (101,211):
        for arm in ('A1','A2','LEXICAL'):
            name=f'{arm}-seed-{seed}';start=time.perf_counter()
            path=f'{destination}/{name}'
            command=[str(PYTHON),'-B',str(SOURCE/'infer.py'),str(PACKAGE/controls/'INPUTS.jsonl'),
                str(PACKAGE/matched/name),arm,path]
            p=subprocess.run(command,capture_output=True,text=True)
            record=dict(arm=name,command=command,returncode=p.returncode,stdout=p.stdout,stderr=p.stderr,
                seconds=time.perf_counter()-start)
            write(root/f'{name}-RUN.json',record);assert p.returncode==0,record
            records.append(record);print('CONTROL_INFERENCE_PASS',name,flush=True)
    write(root/'RECEIPT.json',dict(status='PASS',runs=records,held_evaluation_contact=False))

if __name__=='__main__':
    p=argparse.ArgumentParser();p.add_argument('controls');p.add_argument('matched');p.add_argument('destination');a=p.parse_args();run(a.controls,a.matched,a.destination)
