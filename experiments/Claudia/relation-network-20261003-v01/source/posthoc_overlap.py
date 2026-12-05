"""POST-HOC refinement of one frozen diagnostic slice (written after DEV scoring; outside the frozen contract and the survival rule).

Why: the frozen 'argument overlap' slice treats two candidates as overlapping if they share ANY argument entity. Slot 0 is the AGENT, which
every action of a root shares, so the frozen slice is degenerate (all labelled pairs overlap; the no-overlap slice is empty). This script
recomputes the slice on the NON-AGENT slots (1-3), from the same epoch-12 checkpoints, for both arms, on DEV and TRAIN eligible roots,
plus paired root bootstrap Relation Network minus unary BT. It is a labelled post-hoc analysis, not a re-definition of the frozen result.

  python posthoc_overlap.py --run | --verify
"""
import argparse
import sys

import torch

from common import ALL_ARMS, OUT, SOURCE, read, receipt, run_dir, sha
import data as dd
import metrics
from score import load_eval_sets, load_model
from tournament import _overlap
from train import configure

POPS = ['labelled_all', 'labelled_overlap_nonagent', 'labelled_no_overlap_nonagent', 'S2_sel_gt_legal_other_overlap_nonagent', 'S2_sel_gt_legal_other_no_overlap_nonagent',
        'S1_sel_gt_same_type_legal_other_overlap_nonagent', 'S1_sel_gt_same_type_legal_other_no_overlap_nonagent']


@torch.no_grad()
def compute(model, D, stats, chunk=4):
    t = D['targets']
    Rn = D['R']
    wins = {p: torch.zeros(Rn) for p in POPS}
    npairs = {p: torch.zeros(Rn) for p in POPS}
    for i0 in range(0, Rn, chunk):
        idx = torch.arange(i0, min(i0 + chunk, Rn))
        x, _, _ = dd.tokens(D, idx, stats)
        R = model.relation_matrix(x).float()
        n = R.shape[1]
        m, typ = t['mask'][idx, :n], t['types'][idx, :n]
        legal, sel, ent = D['legal'][idx, :n] & m, t['selected'][idx], D['ent'][idx, :n].long()
        oh = torch.zeros_like(m)
        oh.scatter_(1, sel[:, None], True)
        P1, P2, P3 = oh, legal & ~oh, m & ~legal
        S2, S4, S3 = P1[:, :, None] & P2[:, None, :], P1[:, :, None] & P3[:, None, :], P2[:, :, None] & P3[:, None, :]
        L = S2 | S3 | S4
        S1 = S2 & (typ[:, :, None] == typ[:, None, :])
        ov = _overlap(ent[:, :, 1:])                                  # slots 1-3 only: the agent (slot 0) is excluded
        correct = (R > 0).float() + 0.5 * (R == 0).float()
        W = {'labelled_all': L, 'labelled_overlap_nonagent': L & ov, 'labelled_no_overlap_nonagent': L & ~ov,
             'S2_sel_gt_legal_other_overlap_nonagent': S2 & ov, 'S2_sel_gt_legal_other_no_overlap_nonagent': S2 & ~ov,
             'S1_sel_gt_same_type_legal_other_overlap_nonagent': S1 & ov, 'S1_sel_gt_same_type_legal_other_no_overlap_nonagent': S1 & ~ov}
        for p in POPS:
            wins[p][idx] = (correct * W[p]).sum((1, 2))
            npairs[p][idx] = W[p].sum((1, 2)).float()
    summary, vec = {}, {}
    for p in POPS:
        ok = npairs[p] > 0
        summary[p] = {'roots': int(ok.sum()), 'pairs': int(npairs[p].sum()),
                      'pooled_accuracy': float(wins[p].sum() / npairs[p].sum()) if npairs[p].sum() > 0 else None,
                      'root_mean_accuracy': float((wins[p][ok] / npairs[p][ok]).mean()) if ok.any() else None}
        vec[p] = torch.where(ok, wins[p] / npairs[p].clamp_min(1), torch.full((Rn,), float('nan')))
    return summary, vec


def run_all():
    configure()
    torch.set_num_threads(4)
    stats = torch.load(OUT / 'standardizer.pt')
    data = load_eval_sets()
    out, vecs = {'status': 'POST_HOC_REFINEMENT_OUTSIDE_CONTRACT', 'slot_semantics': 'slot 0 = agent (shared by every action of a root); slots 1-3 = other arguments',
                 'frozen_slice_degenerate': True, 'results': {}}, {}
    for arm in ALL_ARMS:
        model = load_model(arm, 12, 0)
        for split, D in data.items():
            out['results'][f'{arm}:{split}'], vecs[(arm, split)] = compute(model, D, stats)
    out['paired_bootstrap_DEV_relation_net_minus_unary_bt'] = {
        p: metrics.paired_bootstrap(vecs[('relation_net', 'DEV')][p].numpy(), vecs[('unary_bt', 'DEV')][p].numpy(), seed=20261003) for p in POPS}
    return out


def run():
    out = run_all()
    receipt(OUT / 'POSTHOC-OVERLAP.json', out)
    print('POSTHOC_OVERLAP_DONE')


def verify():
    again = run_all()
    rec = read(OUT / 'POSTHOC-OVERLAP.json')
    import json
    ok = json.loads(json.dumps(again)) == rec
    receipt(OUT / 'POSTHOC-OVERLAP-REPLAY.json', {'status': 'PASS' if ok else 'FAIL'})
    print('POSTHOC_REPLAY', 'PASS' if ok else 'FAIL')
    sys.exit(0 if ok else 1)


if __name__ == '__main__':
    ap = argparse.ArgumentParser()
    g = ap.add_mutually_exclusive_group(required=True)
    g.add_argument('--run', action='store_true')
    g.add_argument('--verify', action='store_true')
    a = ap.parse_args()
    run() if a.run else verify()
