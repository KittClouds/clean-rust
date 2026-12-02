"""Checked phase launcher bound to the pre-contact source and input freeze."""
import runpy
import sys
from common import check_freeze

PHASES = {'features.py', 'infer.py', 'score.py', 'finish.py', 'validate.py'}

if len(sys.argv) != 2 or sys.argv[1] not in PHASES:
    raise SystemExit('phase must be one of: ' + ', '.join(sorted(PHASES)))
check_freeze()
runpy.run_path(str((__import__('pathlib').Path(__file__).resolve().parent / sys.argv[1])),
               run_name='__main__')
