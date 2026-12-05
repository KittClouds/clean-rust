"""Measured compiler latency and fresh-process end-to-end memory, including children."""
import argparse
import json
import statistics
import subprocess
import sys
import time
sys.dont_write_bytecode=True
from common import PACKAGE,SOURCE,write,read
from qualify import corpus
from compiler import compile_input
from wrapper import integrate

def child(root):
    inputs,_=corpus();times=[]
    for _ in range(3):
        for row in inputs:
            t=time.perf_counter_ns();compile_input(row['envelope']);times.append((time.perf_counter_ns()-t)/1e6)
    times.sort();directory=root/'pipeline';directory.mkdir()
    start=time.perf_counter();results=integrate([row['envelope'] for row in inputs],directory);elapsed=time.perf_counter()-start
    write(root/'TIMING.json',dict(cases=len(inputs),operational_cases=sum(r['decision_result'] is not None for r in results),
        compiler_samples=len(times),compiler_median_ms=statistics.median(times),compiler_p95_ms=times[int(.95*len(times))],
        compiler_p99_ms=times[int(.99*len(times))],compiler_max_ms=max(times),end_to_end_batch_seconds=elapsed,
        batch_ms_per_case=elapsed*1000/len(inputs),batch_cases_per_second=len(inputs)/elapsed,
        gpu_dependency=False,method='Cold subprocess batch, JSON spooling and validation included; individual compiler timings three passes.'))

def parent(attempt):
    from winmetrics import process_tree,rss
    root=PACKAGE/attempt;root.mkdir(parents=True,exist_ok=False)
    p=subprocess.Popen([sys.executable,str(SOURCE/'performance.py'),'--child','--attempt',attempt],stdout=subprocess.PIPE,stderr=subprocess.PIPE)
    peak=0;peak_child=0;ids=set();start=time.perf_counter()
    while p.poll() is None:
        children=process_tree(p.pid)-{p.pid};current=rss(p.pid)
        crss=sum(rss(i) for i in children);ids.update(children)
        peak=max(peak,current+crss);peak_child=max(peak_child,crss)
        time.sleep(.01)
    stdout,stderr=p.communicate()
    write(root/'PROCESS.json',dict(returncode=p.returncode,stdout=stdout.decode(),stderr=stderr.decode(),
        peak_tree_rss_mib=peak/2**20,peak_children_rss_mib=peak_child/2**20,child_process_count=len(ids),
        seconds=time.perf_counter()-start,sample_interval_ms=10,
        memory_note='Sampled summed resident pages; shared pages may be counted twice. Not an exact allocation profile.'))
    assert p.returncode==0,stderr
    print(json.dumps(read(root/'TIMING.json')),flush=True)

if __name__=='__main__':
    p=argparse.ArgumentParser();p.add_argument('--attempt',required=True);p.add_argument('--child',action='store_true');args=p.parse_args()
    if args.child:child(PACKAGE/args.attempt)
    else:parent(args.attempt)
