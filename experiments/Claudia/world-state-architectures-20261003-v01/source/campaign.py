"""Runs the frozen training list (specification section 6) with at most 2 concurrent trainings. Resumable: a run directory without val-final.json is an
interrupted run and is deleted and re-run from scratch; completed runs are skipped.      python -B campaign.py [--only name,name] [--parallel 2]"""
import argparse
import json
import shutil
import subprocess
import sys
import time

from common import OUT, SOURCE

STEPS = 10000
EXTRAP_STEPS = 6000
EXTRAP_STAGES = '0,1,2,3,4,5,6,7'


def job(name, arch, cfg=None, curriculum='flat', seed=0, steps=STEPS, stages=None, **kw):
    a = ['--arch', arch, '--name', name, '--steps', str(steps), '--curriculum', curriculum, '--seed', str(seed), '--eval_every', '500']
    if cfg:
        a += ['--cfg', json.dumps(cfg)]
    if stages:
        a += ['--train_stages', stages]
    return name, a


JOBS = [
    job('ruler', 'ruler'), job('ruler-staged', 'ruler', curriculum='staged'),
    job('graph', 'graph'), job('graph-staged', 'graph', curriculum='staged'),
    job('recurrent', 'recurrent'), job('recurrent-cond', 'recurrent_cond'),
    job('tp', 'tp'), job('tp-staged', 'tp', curriculum='staged'),
    job('experts', 'experts'), job('film', 'film'),
    job('slots8', 'slots', {'slots': 8}), job('slots16', 'slots', {'slots': 16}), job('slots32', 'slots', {'slots': 32}),
    job('proof-ruler', 'proof', {'base': 'ruler'}), job('proof-graph', 'proof', {'base': 'graph'}),
    job('energy', 'energy'),
    job('ruler-deep', 'ruler_deep'), job('ruler-30k', 'ruler', steps=30000),
] + [job(f'{n}-s{s}', arch, seed=s) for s in (1, 2) for n, arch in (('ruler', 'ruler'), ('graph', 'graph'), ('recurrent', 'recurrent'), ('tp', 'tp'))] + [
    job('x-ruler', 'ruler', steps=EXTRAP_STEPS, stages=EXTRAP_STAGES), job('x-graph', 'graph', steps=EXTRAP_STEPS, stages=EXTRAP_STAGES),
    job('x-recurrent', 'recurrent', steps=EXTRAP_STEPS, stages=EXTRAP_STAGES), job('x-recurrent-cond', 'recurrent_cond', steps=EXTRAP_STEPS, stages=EXTRAP_STAGES),
    job('x-tp', 'tp', steps=EXTRAP_STEPS, stages=EXTRAP_STAGES), job('x-slots16', 'slots', {'slots': 16}, steps=EXTRAP_STEPS, stages=EXTRAP_STAGES),
    job('x-experts', 'experts', steps=EXTRAP_STEPS, stages=EXTRAP_STAGES), job('x-proof-graph', 'proof', {'base': 'graph'}, steps=EXTRAP_STEPS, stages=EXTRAP_STAGES),
    job('x-proof-ruler', 'proof', {'base': 'ruler'}, steps=EXTRAP_STEPS, stages=EXTRAP_STAGES),
]


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--only', default='')
    ap.add_argument('--parallel', type=int, default=2)
    a = ap.parse_args()
    only = set(a.only.split(',')) if a.only else None
    todo = []
    for name, args in JOBS:
        if only and name not in only:
            continue
        run = OUT / 'runs' / name
        if (run / 'val-final.json').exists():
            continue
        if run.exists():
            shutil.rmtree(run)
        todo.append((name, args))
    print('to run:', [n for n, _ in todo], flush=True)
    live = []
    while todo or live:
        while todo and len(live) < a.parallel:
            name, args = todo.pop(0)
            out = open(OUT / 'logs' / f'{name}.out', 'w') if (OUT / 'logs').exists() or (OUT / 'logs').mkdir(parents=True, exist_ok=True) is None else None
            p = subprocess.Popen([sys.executable, '-B', str(SOURCE / 'train.py')] + args, stdout=out, stderr=subprocess.STDOUT, cwd=str(SOURCE))
            live.append((name, p, out, time.time()))
            print('started', name, flush=True)
        time.sleep(10)
        for item in list(live):
            name, p, out, t0 = item
            if p.poll() is not None:
                out.close()
                live.remove(item)
                print('finished' if p.returncode == 0 else f'FAILED({p.returncode})', name, f'{time.time() - t0:.0f}s', flush=True)


if __name__ == '__main__':
    main()
