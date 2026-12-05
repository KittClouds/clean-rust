"""Cold process-tree resource benchmark on opened documents, never audit input."""
import subprocess,time
from util import *
from bridge import old
def run():
    root=PACKAGE/'performance-v01';root.mkdir(parents=True,exist_ok=False)
    metrics=old('schema','historical','frizz07_winmetrics','winmetrics.py')
    cmd=[str(PYTHON),'-B',str(SOURCE/'diagnostic.py'),'learned-first','performance-v01/inference','--limit','16','--retain']
    t=time.perf_counter();p=subprocess.Popen(cmd,stdout=subprocess.PIPE,stderr=subprocess.PIPE,text=True,creationflags=subprocess.CREATE_NO_WINDOW);peak=0
    while p.poll() is None:
        peak=max(peak,sum(metrics.rss(pid) for pid in metrics.process_tree(p.pid)));time.sleep(.05)
    out,err=p.communicate();write(root/'PROCESS.json',dict(command=cmd,returncode=p.returncode,stdout=out,stderr=err,seconds=time.perf_counter()-t,peak_tree_rss_bytes=peak))
    assert p.returncode==0,err
    inf=read(root/'inference/INFERENCE.json');m=read(root/'inference/METRICS.json')['totals']
    write(root/'PERFORMANCE.json',dict(cases=16,cold_wall_seconds=time.perf_counter()-t,inference_seconds=inf['seconds'],peak_tree_rss_bytes=peak,
        GPU_used=False,correct_operational_cases=m['operational_correct'],seconds_per_correct_case=inf['seconds']/m['operational_correct'] if m['operational_correct'] else None,
        caution='Rejection throughput is not operational success throughput; fixed opened population, CPU only.'))
    print(read(root/'PERFORMANCE.json'),flush=True)
if __name__=='__main__':run()
