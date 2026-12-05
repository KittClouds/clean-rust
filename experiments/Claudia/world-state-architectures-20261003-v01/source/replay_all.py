"""Fresh-process replay of DEV results: recompute predictions from the checkpoint and compare prediction hash + key metrics with the sealed result."""
import subprocess
import sys

from common import SOURCE

for n in ['ruler', 'ruler-deep', 'energy', 'experts', 'slots16', 'graph', 'recurrent', 'recurrent-cond', 'tp', 'proof-ruler', 'proof-graph', 'x-tp', 'x-graph']:
    r = subprocess.run([sys.executable, '-B', str(SOURCE / 'dev_eval.py'), '--run', n, '--verify'], cwd=str(SOURCE), capture_output=True, text=True)
    print((r.stdout.strip().splitlines() or ['no output'])[-1], 'rc', r.returncode, flush=True)
