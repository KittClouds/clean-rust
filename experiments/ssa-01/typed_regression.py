"""Unmodified exact engine regression; no semantic-model or protected-truth input."""
import argparse,subprocess,time
from common import *

BANK=Path('C:/phoenix-data/banks/BANK-v4-20261003-v01')

def run(destination):
    root=PACKAGE/destination;root.mkdir(parents=True,exist_ok=False);items=[]
    baseline=read(V09/'typed-selected-v01/REGRESSION.json')
    for expected in baseline['items']:
        partition=expected['partition'];lane=expected['lane'];out=root/partition/lane/'outputs.jsonl'
        out.parent.mkdir(parents=True);inp=BANK/'corpus'/partition/lane/'inputs.jsonl'
        start=time.perf_counter();p=subprocess.run([str(ENGINE),'batch',str(inp),str(out)],capture_output=True,text=True)
        receipt=dict(returncode=p.returncode,stdout=p.stdout,stderr=p.stderr,seconds=time.perf_counter()-start,
            input_sha256=sha(inp),engine_sha256=sha(ENGINE))
        write(out.parent/'RUN.json',receipt);assert p.returncode==0,receipt
        count=sum(1 for _ in lines(out));actual=sha(out)
        assert count==expected['views'] and actual==expected['sha256'],(partition,lane,count,actual)
        items.append(dict(partition=partition,lane=lane,views=count,sha256=actual,seconds=receipt['seconds']))
        print('TYPED_PASS',partition,lane,count,flush=True)
    assert sum(i['views'] for i in items)==71680
    write(root/'REGRESSION.json',dict(status='PASS',views=71680,items=items,
        historical_receipt_sha256=sha(V09/'typed-selected-v01/REGRESSION.json'),
        unchanged_engine_sha256=sha(ENGINE),semantic_model_contact=False,protected_truth_contact=False,
        TRANSFER='construction-exposed typed engineering regression, not pristine scientific confirmation'))

if __name__=='__main__':
    p=argparse.ArgumentParser();p.add_argument('destination');run(p.parse_args().destination)
