import subprocess,sys,os,resource,json,time,platform
from pathlib import Path
import numpy as np
os.environ.update(OPENBLAS_NUM_THREADS='1',PYTHONHASHSEED='0')
records={}
def cpu():
    j=resource.getrusage(resource.RUSAGE_CHILDREN)
    return j.ru_utime+j.ru_stime
for n,out in zip(['exp_ch26_bifocal_and_throne_seed','exp_ch26_price_of_tomorrow_v2','second','compass','hinge','voice','throne','corpus'],['seed','arena','second','compass','hinge','voice','throne','corpus']):
    start=time.time();before=cpu()
    with open(out+'.txt','w') as f:subprocess.run([sys.executable,n+'.py'],stdout=f,check=True)
    records[n]={'child_cpu_s':cpu()-before,'elapsed_s':time.time()-start}
print(records)
Path('receipt.json').write_text(json.dumps(dict(python=sys.version,numpy=np.__version__,system=platform.platform(),replay=records,child_cpu_s=cpu(),max_child_rss_linux_KiB=resource.getrusage(resource.RUSAGE_CHILDREN).ru_maxrss),indent=2))
