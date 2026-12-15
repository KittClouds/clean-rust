"""Pre-declared SECONDARY dose-sensitivity diagnostic (frozen in SPECIFICATION.json; outside the survival rule).

Why it is declared up front: the preceding experiment in this directory (partitioned PL) showed that a fixed 12-epoch dose can leave an
objective under-fitted on TRAIN, which made "TRAIN strong, DEV weak" unassessable, and the overfit check of this experiment showed the
Relation Network needs far more than 300 epochs to memorise a small set. So ONE extra dose is declared before any training and run
regardless of the primary result: both arms, lr 3e-3 (10x) and 60 epochs (5x), everything else identical. It answers only whether TRAIN
pair accuracy can become high and whether DEV follows ("relational memorisation / generalisation wall"); it never changes the disposition.

  python dose_diagnostic.py --plan | --run | --verify
"""
import argparse
import json
import sys

import torch

from common import ALL_ARMS, OUT, SOURCE, read, receipt, sha
import data as dd
import metrics
import pairs as P
import tournament as TN
from model import build
from train import configure, eligible_subset, load_everything, run_arm, to_dev

DOSE_LR, DOSE_EPOCHS, SEED, MONITOR_EVERY = 3e-3, 60, 0, 10
ROOT_DIR = OUT / 'dose-diagnostic'


def plan():
    receipt(OUT / 'DOSE-DIAGNOSTIC-PLAN.json', {
        'status': 'DECLARED_BEFORE_RUN', 'kind': 'PRE_DECLARED_SECONDARY_DIAGNOSTIC_OUTSIDE_SURVIVAL_RULE',
        'dose': {'lr': DOSE_LR, 'epochs': DOSE_EPOCHS, 'monitor_every': MONITOR_EVERY, 'everything_else': 'identical to the frozen primary run'},
        'no_tuning': 'a single pre-declared dose; no search, no DEV-based choice; epoch 60 is the only scored endpoint',
        'does_not_change': ['survival-rule disposition', 'strata, weights and sampling', 'architectures', 'the primary seed-0 numbers'],
        'script_sha256': sha(SOURCE / 'dose_diagnostic.py'), 'frozen_specification_sha256': sha(OUT / 'SPECIFICATION.json')})
    print('PLAN_DECLARED')


def run():
    configure()
    Dtr_cpu, Ddev_cpu, stats = load_everything()
    stats_g = {k: v.to('cuda') for k, v in stats.items()}
    Dtr, Ddev = to_dev(Dtr_cpu), to_dev(Ddev_cpu)
    pools = P.root_pools(Dtr_cpu)
    costs = {arm: run_arm(arm, SEED, Dtr, Ddev, Dtr_cpu, Ddev_cpu, pools, stats_g, ROOT_DIR / 'arms' / arm, epochs=DOSE_EPOCHS,
                          monitor_every=MONITOR_EVERY, lr_peak=DOSE_LR) for arm in ALL_ARMS}
    final, vecs = {}, {}
    (ROOT_DIR / 'scores').mkdir(exist_ok=True)
    for arm in ALL_ARMS:
        state = torch.load(ROOT_DIR / 'arms' / arm / 'checkpoints' / f'{arm}-epoch{DOSE_EPOCHS:02d}.pt', weights_only=True)
        model = build(arm, SEED)
        model.load_state_dict(state['state_dict'])
        for split, D in (('TRAIN', Dtr_cpu), ('DEV', Ddev_cpu)):
            m, vec = TN.evaluate(model.eval(), D, stats, chunk=4)
            torch.save(vec, ROOT_DIR / 'scores' / f'{arm}-{split}.pt')
            final[f'{arm}:{split}'] = {'metrics': m}
            vecs[(arm, split)] = vec
    from compare import bootstrap
    boot = bootstrap({a: vecs[(a, 'DEV')] for a in ALL_ARMS}, 'relation_net', 'unary_bt')
    traj = {arm: read(ROOT_DIR / 'arms' / arm / 'trajectory.json')['trajectory'] for arm in ALL_ARMS}
    receipt(OUT / 'DOSE-DIAGNOSTIC.json', {'status': 'SECONDARY_DIAGNOSTIC_COMPLETE', 'dose': {'lr': DOSE_LR, 'epochs': DOSE_EPOCHS}, 'costs': costs,
                                          'final_epoch_metrics': final, 'paired_bootstrap_DEV': boot, 'trajectory': traj})
    print('DOSE_DIAGNOSTIC_COMPLETE')


def verify():
    configure()
    torch.set_num_threads(4)
    Dtr_cpu, Ddev_cpu, stats = load_everything()
    rec = read(OUT / 'DOSE-DIAGNOSTIC.json')
    worst, bad = 0.0, []
    for arm in ALL_ARMS:
        for name, digest in read(ROOT_DIR / 'arms' / arm / 'checkpoint-hashes.json').items():
            if sha(ROOT_DIR / 'arms' / arm / 'checkpoints' / name) != digest:
                raise ValueError('checkpoint drift ' + name)
        state = torch.load(ROOT_DIR / 'arms' / arm / 'checkpoints' / f'{arm}-epoch{DOSE_EPOCHS:02d}.pt', weights_only=True)
        model = build(arm, SEED)
        model.load_state_dict(state['state_dict'])
        for split, D in (('TRAIN', Dtr_cpu), ('DEV', Ddev_cpu)):
            m, vec = TN.evaluate(model.eval(), D, stats, chunk=4)
            saved = torch.load(ROOT_DIR / 'scores' / f'{arm}-{split}.pt')
            for k in vec:
                worst = max(worst, float(torch.nan_to_num(vec[k].double() - saved[k].double(), nan=0.0).abs().max()))
            if json.loads(json.dumps(m)) != rec['final_epoch_metrics'][f'{arm}:{split}']['metrics']:
                bad.append(f'{arm}:{split}')
    ok = worst <= 1e-6 and not bad
    receipt(OUT / 'DOSE-DIAGNOSTIC-REPLAY.json', {'status': 'PASS' if ok else 'FAIL', 'max_abs_vector_difference': worst, 'metric_mismatches': bad})
    print('DOSE_REPLAY', 'PASS' if ok else 'FAIL')
    sys.exit(0 if ok else 1)


if __name__ == '__main__':
    ap = argparse.ArgumentParser()
    g = ap.add_mutually_exclusive_group(required=True)
    g.add_argument('--plan', action='store_true')
    g.add_argument('--run', action='store_true')
    g.add_argument('--verify', action='store_true')
    a = ap.parse_args()
    plan() if a.plan else run() if a.run else verify()
