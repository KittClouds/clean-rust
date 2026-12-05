"""Pair-stratum supports, reported BEFORE training: how many TRAIN/DEV roots and pairs contribute to every stratum.

Reads only labels (partition membership, action types) of the endpoint-eligible roots; no model, no scores. Complete populations
(what evaluation enumerates) and the per-epoch sampled TRAIN pair counts (what training sees) are both reported.
"""
import numpy as np

from common import OUT, receipt
import data as dd
import pairs as P
from train import eligible_subset


def populations(D):
    pools = P.root_pools(D)
    out = {}
    for name, f in (('S1_sel_gt_same_type_legal_other', lambda p: len(p['p2_same'])), ('S2_sel_gt_legal_other', lambda p: len(p['p2'])),
                    ('S3_legal_other_gt_illegal', lambda p: len(p['p2']) * len(p['p3'])), ('S4_sel_gt_illegal', lambda p: len(p['p3']))):
        c = np.array([f(p) for p in pools])
        out[name] = {'roots': int((c > 0).sum()), 'pairs': int(c.sum()), 'max_pairs_per_root': int(c.max())}
    return pools, out


def main():
    Dtr, Ddev = eligible_subset(dd.load_split('TRAIN')), eligible_subset(dd.load_split('DEV'))
    pools_tr, tr = populations(Dtr)
    _, dv = populations(Ddev)
    sampled = {s: {'roots': 0, 'pairs': 0} for s in P.STRATA}
    for epoch in (1, 2):
        for t in P.epoch_tables(pools_tr, 0, epoch):
            for s in P.STRATA:
                if len(t[s][0]):
                    sampled[s]['roots'] += 1
                    sampled[s]['pairs'] += len(t[s][0])
    receipt(OUT / 'PAIR-SUPPORT.json', {
        'population': 'endpoint-eligible roots only', 'TRAIN_roots': Dtr['R'], 'DEV_roots': Ddev['R'],
        'complete_populations_TRAIN': tr, 'complete_populations_DEV': dv,
        'TRAIN_sampled_per_epoch_mean_over_epochs_1_2': {s: {'roots': v['roots'] / 2, 'pairs': v['pairs'] / 2} for s, v in sampled.items()},
        'strata_weights': P.WEIGHTS, 'caps': {'S3': P.MAX_S3, 'S4': P.MAX_S4},
        'note': 'S1 is a subset of S2 by design. The primary mechanistic coordinate (S1) has only 134 DEV roots / 185 DEV pairs, so its interval is wide.'})
    print('TRAIN', {k: (v['roots'], v['pairs']) for k, v in tr.items()})
    print('DEV  ', {k: (v['roots'], v['pairs']) for k, v in dv.items()})


if __name__ == '__main__':
    main()
