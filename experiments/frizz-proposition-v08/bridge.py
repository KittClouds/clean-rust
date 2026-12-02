"""Pinned sealed imports; no writes or bytecode in ancestor workspaces."""
import importlib.util,sys
from common import SOURCE,V07,sha,read
root=SOURCE.parent/'frizz-semantic-interface-v07'
saved={n:sys.modules.get(n) for n in ('util','bridge')}
try:
    p=root/'util.py';assert sha(p)==sha(V07/'source/util.py')
    spec=importlib.util.spec_from_file_location('frizz07_util',p)
    u=importlib.util.module_from_spec(spec);sys.modules['util']=u;spec.loader.exec_module(u)
    p=root/'bridge.py';assert sha(p)==sha(V07/'source/bridge.py')
    spec=importlib.util.spec_from_file_location('frizz07_bridge',p)
    b=importlib.util.module_from_spec(spec);sys.modules['bridge']=b;spec.loader.exec_module(b)
finally:
    for n,m in saved.items():
        if m is None:sys.modules.pop(n,None)
        else:sys.modules[n]=m
call,old,OLD=b.call,b.old,b.OLD
MAPS=OLD['schema'].MAPS
Boundary=OLD['propositions'].Boundary
def preserve():
    receipts=b.preserve();s=read(V07/'SEALED.json')
    for r in s['members']:
        p=V07/r['path'];assert p.stat().st_size==r['bytes'] and sha(p)==r['sha256'],p
    return receipts+[dict(package=str(V07),members=len(s['members']),seal_sha256=sha(V07/'SEALED.json'))]
