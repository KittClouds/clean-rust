"""Scoped namespace for the untouched sealed v05 executable interface."""
import importlib.util,threading
from common import *
NAMES=('common','schema','grammar','propositions','syntax','discourse','clauses','semantics','interpreter','support',
       'predecessor','compatibility','document','source_state','compiler','engine_io','wrapper','oracle','ir_audit','regression')
MODULES={};LOCK=threading.RLock()
saved={n:sys.modules.get(n) for n in NAMES}
try:
    for name in NAMES:
        p=V05_SOURCE/(name+'.py');assert sha(p)==sha(V05/'source'/p.name),p
        spec=importlib.util.spec_from_file_location('frizz05_'+name,p);m=importlib.util.module_from_spec(spec)
        sys.modules[spec.name]=m;sys.modules[name]=m;spec.loader.exec_module(m);MODULES[name]=m
finally:
    for n,m in saved.items():
        if m is None:sys.modules.pop(n,None)
        else:sys.modules[n]=m
def call(module,method,*args,**kwargs):
    with LOCK:
        saved={n:sys.modules.get(n) for n in NAMES};sys.modules.update(MODULES)
        try:return getattr(MODULES[module],method)(*args,**kwargs)
        finally:
            for n,m in saved.items():
                if m is None:sys.modules.pop(n,None)
                else:sys.modules[n]=m
def compile_old(e):return call('compiler','compile_input',e)
def preserve():
    records=call('common','verify_seals');s=read(V05/'SEALED.json')
    assert hashed(s['members'])==s['root_sha256']
    for r in s['members']:
        p=V05/r['path'];assert p.stat().st_size==r['bytes'] and sha(p)==r['sha256'],p
    return records+[dict(package=str(V05),members=len(s['members']),seal_sha256=sha(V05/'SEALED.json'))]
