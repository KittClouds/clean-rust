"""Score every finished run on DEV exactly once, one fresh process per run (create-only results; a run with an existing result is skipped).  python -B dev_all.py"""
import subprocess
import sys

from common import OUT, SOURCE

names = sorted(p.name for p in (OUT / 'runs').iterdir() if (p / 'val-final.json').exists())
order = [n for n in names if not n.startswith('x-')] + [n for n in names if n.startswith('x-')]
for n in order:
    if (OUT / 'results' / f'DEV-{n}.json').exists():
        continue
    r = subprocess.run([sys.executable, '-B', str(SOURCE / 'dev_eval.py'), '--run', n], cwd=str(SOURCE))
    print('rc', r.returncode, n, flush=True)
