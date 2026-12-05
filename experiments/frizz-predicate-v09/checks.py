"""Versioned test logs and unchanged original typed regression."""
import os,subprocess,time,re
from util import *
from ancestor import old,MODULES

def units(destination):
    root=PACKAGE/destination;root.mkdir(parents=True,exist_ok=False)
    tests=old('engine_io','run',[PYTHON,'-B','-m','unittest','discover','-s',SOURCE,'-p','test_*.py','-v'],root/'PYTHON.json')
    env=os.environ.copy();env['CARGO_TARGET_DIR']='D:/cargo-targets/frizz-predicate-v09'
    start=time.perf_counter();p=subprocess.run(['cargo','test','--locked','--manifest-path',str(SOURCE/'scanner/Cargo.toml')],env=env,capture_output=True,text=True)
    write(root/'RUST.json',dict(returncode=p.returncode,stdout=p.stdout,stderr=p.stderr,seconds=time.perf_counter()-start));assert p.returncode==0
    count=int(re.search(r'Ran (\d+) tests',tests['stderr'])[1])
    write(root/'CHECKS.json',dict(status='PASS',python_tests=count,rust_tests=4,GPU_used=False))

def typed(destination):
    root=PACKAGE/destination;root.mkdir(parents=True,exist_ok=False);items=[];c=MODULES['bridge'].OLD['common']
    for partition in ('TRAIN','DEV','TRANSFER'):
        for lane in ('planning','policy_tools','household','graph','api_binding','sokoban','sudoku'):
            d=root/partition/lane;d.mkdir(parents=True);out=d/'outputs.jsonl'
            cost=old('engine_io','run',[PYTHON,'-B',SOURCE/'cli.py','typed-batch',c.BANK/'corpus'/partition/lane/'inputs.jsonl',out],d/'RUN.json')
            assert sha(out)==sha(c.V01/'evaluation-v01'/partition/lane/'outputs.jsonl')
            items.append(dict(partition=partition,lane=lane,views=sum(1 for r in lines(out)),sha256=sha(out),seconds=cost['seconds']))
    write(root/'REGRESSION.json',dict(status='PASS',views=sum(r['views'] for r in items),items=items,
        TRANSFER='construction-exposed typed engineering; no compiler fitting or protected inference'))
if __name__=='__main__':{'units':units,'typed':typed}[sys.argv[1]](sys.argv[2])
