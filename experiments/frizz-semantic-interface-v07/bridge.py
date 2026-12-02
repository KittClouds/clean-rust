"""Hash-checked sealed v06 imports in a reversible namespace."""
import importlib.util,threading,sys
from util import V06,V06_SOURCE,sha,read,hashed
NAMES=('common','ancestor','nli','probe','role_head','semantic','document_state','compiler','wrapper','evaluate','source_audit','regression')
MODULES={};LOCK=threading.RLock()
saved={n:sys.modules.get(n) for n in NAMES}
try:
    for n in NAMES:
        p=V06_SOURCE/(n+'.py');assert sha(p)==sha(V06/'source'/p.name),p
        spec=importlib.util.spec_from_file_location('frizz06_'+n,p);m=importlib.util.module_from_spec(spec)
        sys.modules[spec.name]=m;sys.modules[n]=m;spec.loader.exec_module(m);MODULES[n]=m
finally:
    for n,m in saved.items():
        if m is None:sys.modules.pop(n,None)
        else:sys.modules[n]=m
OLD=MODULES['ancestor'].MODULES
def call(n,method,*args,**kwargs):
    with LOCK:
        saved={n:sys.modules.get(n) for n in NAMES};sys.modules.update(MODULES)
        try:return getattr(MODULES[n],method)(*args,**kwargs)
        finally:
            for n,m in saved.items():
                if m is None:sys.modules.pop(n,None)
                else:sys.modules[n]=m
def old(n,method,*args,**kwargs):return call('ancestor','call',n,method,*args,**kwargs)
def preserve():
    receipts=call('ancestor','preserve');s=read(V06/'SEALED.json');assert hashed(s['members'])==s['root_sha256']
    for r in s['members']:
        p=V06/r['path'];assert p.stat().st_size==r['bytes'] and sha(p)==r['sha256'],p
    return receipts+[dict(package=str(V06),members=len(s['members']),seal_sha256=sha(V06/'SEALED.json'))]
