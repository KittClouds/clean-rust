"""Fresh-process engineering parity, distinct from Chief qualification allowance."""
import argparse,subprocess,time
from common import *

def run(destination):
    root=PACKAGE/destination;root.mkdir(parents=True,exist_ok=False);records=[]
    for seed in (101,211):
        for arm in ('A1','A2','LEXICAL'):
            name=f'{arm}-seed-{seed}';checkpoint=PACKAGE/'matched-cpu-v01'/name
            child=f'{destination}/{name}';start=time.perf_counter()
            p=subprocess.run([str(PYTHON),'-B',str(SOURCE/'infer.py'),str(PACKAGE/'development-v02/INPUTS.jsonl'),str(checkpoint),arm,child],capture_output=True,text=True)
            same=p.returncode==0 and sha(PACKAGE/child/'PREDICTIONS.jsonl')==sha(checkpoint/'PREDICTIONS.jsonl')
            rec=dict(arm=name,returncode=p.returncode,byte_exact=same,stdout=p.stdout,stderr=p.stderr,seconds=time.perf_counter()-start)
            write(root/f'{name}-RUN.json',rec);records.append(rec);assert same,rec
            print('DEVELOPMENT_REPLAY_PASS',name,flush=True)
    write(root/'RECEIPT.json',dict(status='PASS',arms=records,independent_qualification_replay_consumed=False,held_reference_contact=False))

if __name__=='__main__':
    p=argparse.ArgumentParser();p.add_argument('destination');run(p.parse_args().destination)
