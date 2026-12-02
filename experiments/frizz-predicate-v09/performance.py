"""Bounded CPU/RSS sampling around released, frozen independent inference."""
import subprocess,time,psutil
from util import *
def measure(inputs):
    command=[str(PYTHON),'-B',str(SOURCE/'release.py'),'inference',str(inputs),'independent-v01']
    tick=time.perf_counter();p=subprocess.Popen(command,stdout=subprocess.PIPE,stderr=subprocess.PIPE,text=True);process=psutil.Process(p.pid);peak=0;samples=0
    while p.poll() is None:
        try:
            rss=0
            for child in [process]+process.children(recursive=True):
                try:rss+=child.memory_info().rss
                except psutil.Error:pass
            peak=max(peak,rss);samples+=1
        except psutil.Error:pass
        time.sleep(.02)
    stdout,stderr=p.communicate();print(stdout,flush=True)
    write(PACKAGE/'INDEPENDENT-COST.json',dict(command=command,returncode=p.returncode,seconds=time.perf_counter()-tick,
        sampled_process_tree_peak_rss=peak,samples=samples,interval_seconds=.02,stdout=stdout,stderr=stderr,
        GPU_used=False,not_allocation_profile=True))
    assert p.returncode==0,stderr
if __name__=='__main__':measure(sys.argv[1])
