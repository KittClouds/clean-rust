"""Durable build, transition allocation benchmarks, and CLI performance checks."""
import argparse
import json
from pathlib import Path
import subprocess
import sys
import time
sys.dont_write_bytecode = True
from qualification import BANK, EXE, LANES, PACKAGE, SOURCE, digest, write


def main(attempt):
    root=PACKAGE/attempt
    root.mkdir(parents=True,exist_ok=False)
    build=[]
    for stage in ('test','clippy','build'):
        cmd=['cargo',stage,'--manifest-path',str(SOURCE/'Cargo.toml'),'--target-dir','D:/cargo-targets/frizz-bank-v4-engine-v01','--locked']
        if stage=='clippy':cmd+=['--all-targets','--','-D','warnings']
        if stage=='build':cmd+=['--release']
        p=subprocess.run(cmd,capture_output=True,text=True)
        receipt=dict(command=cmd,returncode=p.returncode,stdout=p.stdout,stderr=p.stderr)
        write(root/(stage+'.json'),receipt)
        build.append(receipt)
        assert p.returncode==0, (stage,p.stderr)
    assert digest(EXE)==digest('D:/cargo-targets/frizz-bank-v4-engine-v01/release/frizz-bank-v4-engine.exe')
    rows=[]
    for lane in LANES:
        with (BANK/'corpus/DEV'/lane/'inputs.jsonl').open() as stream:
            row=json.loads(next(stream))
        path=root/(lane+'-public-row.json')
        write(path,row)
        p=subprocess.run([str(EXE),'bench',str(path),'100000'],capture_output=True,text=True)
        write(root/(lane+'-kernel.json'),dict(command=p.args,returncode=p.returncode,stdout=p.stdout,stderr=p.stderr))
        assert p.returncode==0
        kernel=json.loads(p.stdout)
        assert kernel['allocations']==kernel['allocated_bytes']==0
        times=[]
        for _ in range(5):
            start=time.perf_counter()
            p=subprocess.run([str(EXE),'row',str(path)],capture_output=True,text=True)
            times.append(time.perf_counter()-start)
            assert p.returncode==0
            result=json.loads(p.stdout)
            assert result['evidence']['source']=='PUBLIC_OBSERVATION_ONLY'
        rows.append(dict(lane=lane,kernel=kernel,cold_process_cli_seconds=times))
    write(root/'CHECKS.json',dict(status='PASS',rust_unit_tests=14,clippy='PASS',locked_release_build='PASS',
           executable_sha256=digest(EXE),kernel_benchmarks=rows,gpu_used=False))
    print(json.dumps(dict(checks='PASS',unit_tests=14,transition_allocations=0)),flush=True)


if __name__=='__main__':
    p=argparse.ArgumentParser();p.add_argument('--attempt',default='checks-v01');main(p.parse_args().attempt)
