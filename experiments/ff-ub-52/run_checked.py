"""Versioned dependency binding only; no inference, label or numerical changes."""
import runpy,sys
from common import *
assert len(sys.argv)==2 and sys.argv[1] in ('features.py','infer.py','score.py','finish.py','validate.py')
check_freeze();receipt=read(OUT/'ENGINEERING-DEPENDENCY-CORRECTION-v01.json')
assert sha(OUT/'DESIGN-FREEZE.json')==receipt['original_freeze_sha256']
for name,h in receipt['added_source_sha256'].items():assert sha(HERE/name)==sha(OUT/'source'/name)==h
assert sha(HERE/'executor.py')==sha(UB25/'source/executor.py')
runpy.run_path(str(HERE/sys.argv[1]),run_name='__main__')
