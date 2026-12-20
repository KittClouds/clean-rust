"""Relation Network minus matched unary Bradley-Terry on the identical eligible DEV roots (canonical root = bootstrap unit, 2,000 paired resamples).

Survival rule (frozen before DEV scoring), on relation_net minus unary_bt, primary views = GOLD-TYPE-ONLY Borda tournament for gold-type metrics:
  ranking route      gold-type top1 delta >= +0.05 with paired 95% lower bound > 0,  OR  gold-type MRR delta >= +0.03 with lower bound > 0
  guard              unrestricted selected top1 delta >= -0.02 (point estimate)
  mechanism          S1 (selected > same-type legal-other) root-mean pair accuracy delta >= +0.10 with paired 95% lower bound > 0
  SURVIVES                                       ranking route AND guard AND mechanism
  RANKING_IMPROVED_MECHANISM_NOT_SUPPORTED       ranking route AND guard, mechanism not met (result preserved; relational hypothesis NOT called supported)
  DOES_NOT_SURVIVE                               otherwise (seal; no widening, attention, loss redesign or pair-sampling rescue)
Everything else (Copeland views, other strata, slices, coherence) is secondary / descriptive.
"""
import argparse

import torch

from common import ALL_ARMS, BANDS, OUT, read, receipt, run_dir
import metrics

SEED = 20261003
SCALARS = {'selected_top1': 'unrestricted_top1', 'selected_MRR': 'unrestricted_mrr', 'gold_type_top1': 'gold_type_top1', 'gold_type_MRR': 'gold_type_mrr',
           'gold_type_top1_full_universe_then_restrict': 'gold_type_full_restrict_top1', 'gold_type_MRR_full_universe_then_restrict': 'gold_type_full_restrict_mrr',
           'copeland_selected_top1': 'copeland_unrestricted_top1', 'copeland_selected_MRR': 'copeland_unrestricted_mrr',
           'copeland_gold_type_top1': 'copeland_gold_type_top1', 'copeland_gold_type_MRR': 'copeland_gold_type_mrr'}
PAIRS = ['S1_sel_gt_same_type_legal_other', 'S2_sel_gt_legal_other', 'S3_legal_other_gt_illegal', 'S4_sel_gt_illegal', 'sel_gt_any_same_type_alternative',
         'slice_same_type', 'slice_different_type', 'slice_both_legal', 'slice_one_illegal', 'slice_argument_overlap', 'slice_no_argument_overlap']
COH = ['cyclic_fraction', 'transitivity', 'selected_is_condorcet_winner', 'condorcet_winner']


def disposition(b):
    top1, mrr, sel, s1 = b['gold_type_top1'], b['gold_type_MRR'], b['selected_top1'], b['pair:S1_sel_gt_same_type_legal_other']
    route = (top1['delta'] >= 0.05 and top1['ci95'][0] > 0) or (mrr['delta'] >= 0.03 and mrr['ci95'][0] > 0)
    guard = sel['delta'] >= -0.02
    mech = s1['delta'] >= 0.10 and s1['ci95'][0] > 0
    out = 'SURVIVES' if route and guard and mech else 'RANKING_IMPROVED_MECHANISM_NOT_SUPPORTED' if route and guard else 'DOES_NOT_SURVIVE'
    return {'gold_type_top1_route': bool(top1['delta'] >= 0.05 and top1['ci95'][0] > 0), 'gold_type_MRR_route': bool(mrr['delta'] >= 0.03 and mrr['ci95'][0] > 0),
            'ranking_route': bool(route), 'selected_top1_not_materially_degraded': bool(guard), 'S1_mechanism_moved': bool(mech), 'output': out}


def bootstrap(ex, x, y):
    b = {n: metrics.paired_bootstrap(ex[x][k].numpy(), ex[y][k].numpy(), seed=SEED) for n, k in SCALARS.items()}
    for p in PAIRS:
        b['pair:' + p] = metrics.paired_bootstrap(ex[x]['pair:' + p].numpy(), ex[y]['pair:' + p].numpy(), seed=SEED)
    for c in COH:
        b['coh:' + c] = metrics.paired_bootstrap(ex[x]['coh:' + c].numpy(), ex[y]['coh:' + c].numpy(), seed=SEED)
    return b


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--seed', type=int, default=0)
    a = ap.parse_args()
    rd = run_dir(a.seed)
    ex = {arm: torch.load(rd / 'scores' / f'{arm}-epoch12-DEV.pt') for arm in ALL_ARMS}
    boot = bootstrap(ex, 'relation_net', 'unary_bt')
    out = {'seed': a.seed, 'estimand': 'relation_net minus unary_bt, epoch 12, eligible DEV roots, canonical-root paired bootstrap', 'bootstrap': boot,
           'survival_rule': disposition(boot), 'candidate_count_bands': {}}
    for arm in ALL_ARMS:
        out['candidate_count_bands'][arm] = read(rd / 'metrics' / f'{arm}-epoch12-DEV.json')['metrics']['candidate_count_bands']
    receipt(rd / 'COMPARISON.json', out)
    print('survival rule:', out['survival_rule'])
    for k in ('selected_top1', 'gold_type_top1', 'gold_type_MRR', 'pair:S1_sel_gt_same_type_legal_other', 'pair:S3_legal_other_gt_illegal', 'copeland_gold_type_top1'):
        b = boot[k]
        print(f'  {k}: RN {b["a_mean"]:.4f} BT {b["b_mean"]:.4f} delta {b["delta"]:+.4f} CI [{b["ci95"][0]:+.4f}, {b["ci95"][1]:+.4f}] roots {b["roots"]}')


if __name__ == '__main__':
    main()
