"""Namespaced, hash-pinned v03 admission. No ancestor source edits or cache writes."""
import importlib.util
import threading
from common import *
NAMES=('common','schema','grammar','propositions','syntax','interpreter','support','compiler')
MODULES={};LOCK=threading.RLock()
saved={n:sys.modules.get(n) for n in NAMES}
try:
    for name in NAMES:
        path=V03_SOURCE/(name+'.py');assert sha(path)==sha(V03/'source'/(name+'.py'))
        spec=importlib.util.spec_from_file_location('frizz03_'+name,path);m=importlib.util.module_from_spec(spec)
        sys.modules[spec.name]=m;sys.modules[name]=m;spec.loader.exec_module(m);MODULES[name]=m
finally:
    for n,m in saved.items():
        if m is None:sys.modules.pop(n,None)
        else:sys.modules[n]=m

def old_compile(envelope):
    # Runtime imports inside the historical verifier also resolve only within
    # this namespace. Calls are coarse-serialized, never shared discourse state.
    with LOCK:
        saved={n:sys.modules.get(n) for n in NAMES};sys.modules.update(MODULES)
        try:return MODULES['compiler'].compile_input(envelope)
        finally:
            for n,m in saved.items():
                if m is None:sys.modules.pop(n,None)
                else:sys.modules[n]=m
