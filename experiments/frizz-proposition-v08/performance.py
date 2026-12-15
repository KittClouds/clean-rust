"""Read-only process-tree sampling around the actual frozen audit."""
import subprocess,time,psutil
from common import *
def audit_cost():
    command=[str(PYTHON),'-B',str(SOURCE/'release.py'),'audit'];tick=time.perf_counter()
    p=subprocess.Popen(command,stdout=subprocess.PIPE,stderr=subprocess.PIPE,text=True)
    process=psutil.Process(p.pid);peak=0;samples=0
    while p.poll() is None:
        try:
            rss=0
            for c in [process]+process.children(recursive=True):
                try:rss+=c.memory_info().rss
                except psutil.Error:pass
            peak=max(peak,rss);samples+=1
        except psutil.Error:pass
        time.sleep(.02)
    stdout,stderr=p.communicate();print(stdout,flush=True)
    write(PACKAGE/'AUDIT-COST.json',dict(command=command,exit_code=p.returncode,seconds=time.perf_counter()-tick,
        stdout=stdout,stderr=stderr,sampled_peak_process_tree_rss_bytes=peak,samples=samples,
        sampling_interval_seconds=.02,not_allocation_profile=True,GPU_used=False))
    assert p.returncode==0,stderr
if __name__=='__main__':audit_cost()
