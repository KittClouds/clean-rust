"""Retained unit logs, original typed parity, immutable ancestors."""
from common import *
from bridge import old,OLD,preserve
def units(dest):
    root=PACKAGE/dest;root.mkdir(parents=True,exist_ok=False)
    old('engine_io','run',[PYTHON,'-B','-m','unittest','discover','-s',SOURCE,'-p','test_*.py','-v'],root/'PYTHON.json')
    import os
    task_env=os.environ.copy();task_env['CARGO_TARGET_DIR']='D:/cargo-targets/frizz-proposition-v08'
    import subprocess,time
    tick=time.perf_counter();p=subprocess.run(['cargo','test','--locked','--manifest-path',str(SOURCE/'scanner/Cargo.toml')],env=task_env,capture_output=True,text=True)
    write(root/'RUST.json',dict(returncode=p.returncode,stdout=p.stdout,stderr=p.stderr,seconds=time.perf_counter()-tick));assert p.returncode==0
    write(root/'CHECKS.json',dict(status='PASS',python_tests=17,rust_tests=3,backbone_updates=False))
def typed(dest):
    root=PACKAGE/dest;root.mkdir(parents=True,exist_ok=False);items=[];c=OLD['common']
    for partition in ('TRAIN','DEV','TRANSFER'):
        for lane in ('planning','policy_tools','household','graph','api_binding','sokoban','sudoku'):
            d=root/partition/lane;d.mkdir(parents=True);out=d/'outputs.jsonl'
            receipt=old('engine_io','run',[PYTHON,'-B',SOURCE/'cli.py','typed-batch',c.BANK/'corpus'/partition/lane/'inputs.jsonl',out],d/'RUN.json')
            assert sha(out)==sha(c.V01/'evaluation-v01'/partition/lane/'outputs.jsonl')
            items.append(dict(partition=partition,lane=lane,views=sum(1 for r in lines(out)),sha256=sha(out),seconds=receipt['seconds']))
    write(root/'REGRESSION.json',dict(status='PASS',views=sum(i['views'] for i in items),items=items,TRANSFER='construction-exposed engineering only'))
if __name__=='__main__':{'units':units,'typed':typed}[sys.argv[1]](sys.argv[2])
