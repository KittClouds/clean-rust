"""Hash the scoring-relevant source + specification into FREEZE.json (create-only) BEFORE any DEV contact."""
import hashlib
import json
import sys
import time

from common import EXP, SOURCE, receipt, sha

files = ['SPECIFICATION.md'] + [f'source/{n}' for n in ['common.py', 'data.py', 'oracle.py', 'core.py', 'archs.py', 'archs2.py', 'graph.py', 'tp.py', 'evaluate.py', 'synth.py',
                                                        'dev_eval.py', 'train.py', 'campaign.py', 'test_all.py']]
name = sys.argv[1] if len(sys.argv) > 1 else 'FREEZE.json'
receipt(EXP / name, {'frozen_at': time.strftime('%Y-%m-%dT%H:%M:%S'), 'note': 'DEV is not touched before this file exists; any later change to these files must be logged in LEDGER.md',
                              'files': {f: sha(EXP / f) for f in files}, 'bank': 'bank-v3-expanded-20261003-v02'})
print('frozen')
