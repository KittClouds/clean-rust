"""Pinned v08 components retained as proposals/baselines, never edited."""
import importlib.util,sys,threading
from util import SOURCE,V08,V08_SOURCE,sha,read
LOCK=threading.RLock();MODULES={}
NAMES=('common','bridge','corpus','acquire','compose')
saved={n:sys.modules.get(n) for n in NAMES}
try:
    for n in NAMES:
        p=V08_SOURCE/(n+'.py');assert sha(p)==sha(V08/'source'/(n+'.py')),p
        spec=importlib.util.spec_from_file_location('frizz08_'+n,p)
        m=importlib.util.module_from_spec(spec);sys.modules[n]=m;spec.loader.exec_module(m);MODULES[n]=m
finally:
    for n,m in saved.items():
        if m is None:sys.modules.pop(n,None)
        else:sys.modules[n]=m
def call(n,method,*args,**kwargs):
    with LOCK:
        previous={n:sys.modules.get(n) for n in NAMES};sys.modules.update(MODULES)
        try:return getattr(MODULES[n],method)(*args,**kwargs)
        finally:
            for k,m in previous.items():
                if m is None:sys.modules.pop(k,None)
                else:sys.modules[k]=m
old=MODULES['bridge'].old;Boundary=MODULES['bridge'].Boundary
MAPS=MODULES['bridge'].MAPS;FIELDS=MODULES['acquire'].FIELDS
def nli():return MODULES['bridge'].call('nli','model')
def preserve():
    result=MODULES['bridge'].preserve();s=read(V08/'SEALED.json')
    for r in s['members']:
        p=V08/r['path'];assert p.stat().st_size==r['bytes'] and sha(p)==r['sha256'],p
    return result+[dict(package=str(V08),members=len(s['members']),seal_sha256=sha(V08/'SEALED.json'))]

