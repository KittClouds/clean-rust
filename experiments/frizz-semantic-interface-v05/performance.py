"""CPU profiling, fresh-process mixed batches, request latency and output parity."""
import cProfile
import io
import pstats
import statistics
import subprocess
import time
from common import *
from compiler import compile_input
from schema import historical

def timed(command):
    metrics=historical('frizz02_winmetrics','winmetrics.py');start=time.perf_counter();peak=0
    p=subprocess.Popen([str(c) for c in command],stdout=subprocess.PIPE,stderr=subprocess.PIPE,text=True,creationflags=subprocess.CREATE_NO_WINDOW)
    while p.poll() is None:
        peak=max(peak,sum(metrics.rss(pid) for pid in metrics.process_tree(p.pid)));time.sleep(.01)
    stdout,stderr=p.communicate();seconds=time.perf_counter()-start
    if p.returncode:raise RuntimeError(stderr)
    return dict(command=list(map(str,command)),seconds=seconds,sampled_tree_peak_rss_bytes=peak,returncode=p.returncode,stdout=stdout,stderr=stderr,sampling_ms=10)

def run(destination):
    root=PACKAGE/destination;root.mkdir(parents=True,exist_ok=False)
    inputs=[r['envelope'] for r in lines(V03/'language-corpus-v02/selection/inputs.jsonl')]
    inputs=inputs[:60]+[r['envelope'] for r in list(lines(V04/'independent-corpus/inputs.jsonl'))[:60]]
    profile=cProfile.Profile();start=time.process_time();profile.enable()
    for _ in range(5):
        for e in inputs:compile_input(e)
    profile.disable();cpu=time.process_time()-start
    buffer=io.StringIO();pstats.Stats(profile,stream=buffer).strip_dirs().sort_stats('cumulative').print_stats(30)
    write(root/'PROFILE.json',dict(front_end_cpu_seconds=cpu,cases=len(inputs)*5,stats=buffer.getvalue(),no_native_cpu_in_profile=True))
    batch=root/'inputs.jsonl';jsonl(batch,inputs);times=[];parities=[]
    for repeat in range(3):
        detail=root/f'detailed-{repeat}.jsonl';compact=root/f'compact-{repeat}.jsonl'
        for path,args in ((detail,[]),(compact,['--compact'])):
            receipt=timed([sys.executable,SOURCE/'wrapper.py','nl-batch',batch,path,*args]);receipt.update(mode='compact' if args else 'detailed',cases=len(inputs),output_bytes=path.stat().st_size)
            write(root/(path.stem+'.BENCH.json'),receipt);times.append(receipt)
        ds=list(lines(detail));cs=list(lines(compact))
        projected=[dict(interpretation_status=d['compiler']['interpretation_status'],execution_status=d['compiler']['execution_status'],decision=d['decision_result']['decision'] if d['decision_result'] else None,
            unresolved_slots=d['world_clarification']['unresolved_slots'] if d['world_clarification'] else [],authority=d['authority']) for d in ds]
        assert projected==cs;parities.append(dict(repeat=repeat,cases=len(cs),exact=True))
    individual=[]
    for i in range(24):
        env=inputs[i*5];inp=root/f'one-{i}.json';out=root/f'one-{i}-out.json';write(inp,env)
        r=timed([sys.executable,SOURCE/'wrapper.py','nl',inp,out,'--compact']);individual.append(r);write(root/f'one-{i}.BENCH.json',r)
    report=dict(batch={mode:dict(median_seconds=statistics.median(r['seconds'] for r in times if r['mode']==mode),
        cases_per_second=len(inputs)/statistics.median(r['seconds'] for r in times if r['mode']==mode),
        median_output_bytes=statistics.median(r['output_bytes'] for r in times if r['mode']==mode),
        sampled_tree_peak_rss_bytes=max(r['sampled_tree_peak_rss_bytes'] for r in times if r['mode']==mode)) for mode in ('detailed','compact')},
        single=dict(requests=len(individual),median_ms=statistics.median(r['seconds'] for r in individual)*1000,p95_ms=sorted(r['seconds'] for r in individual)[22]*1000,
            includes_fresh_python_and_native_startup=True),compact_detailed_parity=parities,GPU_required=False,
        interpretation='compact reduces serialization, not exact computation; samples are opened development mixed cases, not independent language qualification')
    write(root/'PERFORMANCE.json',report);print(report,flush=True)

if __name__=='__main__':run(sys.argv[1])
