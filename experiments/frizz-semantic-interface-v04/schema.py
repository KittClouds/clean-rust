"""Read-only public ABI reuse; cached validation never changes caller schemas."""
import importlib.util
from functools import lru_cache
import sys
from common import V02_SOURCE,V02,sha

def historical(name,file):
    source=V02_SOURCE/file
    if sha(source)!=sha(V02/'source'/file):raise RuntimeError('HISTORICAL_SOURCE_DRIFT:'+file)
    spec=importlib.util.spec_from_file_location(name,source);module=importlib.util.module_from_spec(spec)
    sys.modules[name]=module;spec.loader.exec_module(module);return module

old=historical('frizz02_schema','schema.py')
MAPS=old.MAPS;ROLES=old.ROLES;validate=old.validate;declare=old.declare

@lru_cache(maxsize=4096)
def _short_norm(s):return old.norm(s)

def norm(s):
    # Bounded immutable string cache; long attacker-controlled text is not retained.
    return _short_norm(s) if len(s)<=256 else old.norm(s)

def legacy_compiler():return historical('frizz02_compiler','compiler.py')
