import itertools

import pytest
import torch

import tournament as TN


def fake_D(roots):
    """roots: list of dict(n, types, legal, sel, ent=None). Complete enough for tokens() + evaluate()."""
    R = len(roots)
    mask = torch.zeros(R, 171, dtype=torch.bool)
    types = torch.zeros(R, 171, dtype=torch.long)
    legal = torch.zeros(R, 171, dtype=torch.bool)
    ent = torch.full((R, 171, 4), -1, dtype=torch.int32)
    sel = torch.zeros(R, dtype=torch.long)
    sel_pos = torch.zeros(R, 171, dtype=torch.bool)
    for r, s in enumerate(roots):
        n = s['n']
        mask[r, :n] = True
        types[r, :n] = torch.tensor(s['types'])
        legal[r, :n] = torch.tensor(s['legal'], dtype=torch.bool)
        sel[r] = s['sel']
        sel_pos[r, s['sel']] = True
        for k, v in (s.get('ent') or {}).items():
            ent[r, k, :len(v)] = torch.tensor(v, dtype=torch.int32)
    tg = {'mask': mask, 'types': types, 'selected': sel, 'selected_positive': sel_pos, 'selected_eligible': torch.ones(R, dtype=torch.bool),
          'optimal': sel_pos.clone(), 'optimal_eligible': torch.ones(R, dtype=torch.bool), 'first_action_type': types.gather(1, sel[:, None]).squeeze(1)}
    return {'R': R, 'mask': mask, 'N': mask.sum(1), 'c': torch.zeros(R, 171, 256, dtype=torch.float16), 's': torch.zeros(R, 64, dtype=torch.float16),
            'e': torch.zeros(R, 171, 32, dtype=torch.float16), 'type': types, 'pres': torch.zeros(R, 171, 4, dtype=torch.bool), 'legal': legal,
            'sel_pos': sel_pos, 'eligible': torch.ones(R, dtype=torch.bool), 'ent': ent, 'targets': tg}


STATS = {'c_mu': torch.zeros(256), 'c_sd': torch.ones(256), 's_mu': torch.zeros(64), 's_sd': torch.ones(64), 'e_mu': torch.zeros(32), 'e_sd': torch.ones(32)}


class Stub:
    """Model whose relation matrices are prescribed (consumed one root at a time; use chunk=1)."""
    def __init__(self, mats):
        self.mats = list(mats)

    def eval(self):
        return self

    def relation_matrix(self, x):
        return self.mats.pop(0)[None]


def antisym(entries, n):
    R = torch.zeros(n, n)
    for (i, j), v in entries.items():
        R[i, j], R[j, i] = v, -v
    return R


ROOT = {'n': 4, 'types': [0, 0, 1, 0], 'legal': [1, 1, 0, 1], 'sel': 0, 'ent': {0: [5], 2: [5]}}
R0 = antisym({(0, 1): 1.0, (0, 2): 2.0, (0, 3): -1.0, (1, 2): 1.0, (1, 3): 0.5, (2, 3): 1.0}, 4)


def run_hand():
    m, vec = TN.evaluate(Stub([R0]), fake_D([ROOT]), STATS, chunk=1)
    return m, vec


def test_hand_computed_tournament_pairs_slices_and_coherence():
    m, vec = run_hand()
    pa = m['pair_accuracy']
    assert pa['S1_sel_gt_same_type_legal_other'] == {'roots': 1, 'pairs': 2, 'pooled_accuracy': 0.5, 'root_mean_accuracy': 0.5}
    assert pa['S2_sel_gt_legal_other']['pairs'] == 2 and pa['S2_sel_gt_legal_other']['pooled_accuracy'] == 0.5
    assert pa['S3_legal_other_gt_illegal']['pairs'] == 2 and pa['S3_legal_other_gt_illegal']['pooled_accuracy'] == 0.5
    assert pa['S4_sel_gt_illegal']['pairs'] == 1 and pa['S4_sel_gt_illegal']['pooled_accuracy'] == 1.0
    assert pa['sel_gt_any_same_type_alternative']['pairs'] == 2 and pa['sel_gt_any_same_type_alternative']['pooled_accuracy'] == 0.5
    # labelled pairs: (0,1)ok (0,3)x (1,2)ok (3,2)x (0,2)ok
    assert (pa['slice_same_type']['pairs'], pa['slice_same_type']['pooled_accuracy']) == (2, 0.5)
    assert pa['slice_different_type']['pairs'] == 3 and abs(pa['slice_different_type']['pooled_accuracy'] - 2 / 3) < 1e-6
    assert pa['slice_both_legal']['pairs'] == 2 and pa['slice_one_illegal']['pairs'] == 3 and abs(pa['slice_one_illegal']['pooled_accuracy'] - 2 / 3) < 1e-6
    assert (pa['slice_argument_overlap']['pairs'], pa['slice_argument_overlap']['pooled_accuracy']) == (1, 1.0)     # only (0,2) share entity 5
    assert (pa['slice_no_argument_overlap']['pairs'], pa['slice_no_argument_overlap']['pooled_accuracy']) == (4, 0.5)
    c = m['coherence']
    assert c['cyclic_fraction']['mean'] == 0.5 and c['condorcet_winner']['mean'] == 0.0 and c['selected_is_condorcet_winner']['mean'] == 0.0
    assert c['tied_pairs']['mean'] == 0.0 and abs(c['selected_T']['mean'] - 2 / 3) < 1e-6 and abs(c['margin_vs_runner_up']['mean'] - 0.5) < 1e-6


def test_primary_gold_type_only_tournament_differs_from_full_universe_then_restrict():
    m, _ = run_hand()
    rk = m['ranking']
    # full universe T = [.667, .167, -.667, -.167] -> selected ranked 1st; restricted to type 0 {0,1,3} still 1st
    assert rk['unrestricted']['all']['selected']['top1'] == 1.0
    assert rk['gold_type_full_universe_then_restrict']['all']['selected']['top1'] == 1.0
    # in-type tournament over {0,1,3}: T0=(1-1)/2=0, T1=(-1+.5)/2=-.25, T3=(1-.5)/2=.25 -> selected is 2nd
    assert rk['gold_type']['all']['selected']['top1'] == 0.0 and rk['gold_type']['all']['selected']['MRR'] == 0.5
    # Copeland (win fraction, ties broken by Borda): full universe wins = [2,2,1,1]/3 -> 0 and 1 tie, Borda puts 0 first -> top1
    assert rk['copeland_unrestricted']['all']['selected']['top1'] == 1.0
    # in-type {0,1,3}: each wins exactly once -> three-way tie, broken by in-type Borda [0, -.25, .25] -> selected 2nd
    assert rk['copeland_gold_type']['all']['selected']['top1'] == 0.0 and rk['copeland_gold_type']['all']['selected']['MRR'] == 0.5


def brute_cycles(R):
    n = R.shape[0]
    A = R > 0
    tri = cyc = 0
    for i, j, k in itertools.combinations(range(n), 3):
        tri += 1
        cyc += (A[i, j] and A[j, k] and A[k, i]) or (A[j, i] and A[k, j] and A[i, k])
    num = den = 0
    for i, j, k in itertools.permutations(range(n), 3):
        if A[i, j] and A[j, k]:
            den += 1
            num += bool(A[i, k])
    return cyc / tri, num / den


@pytest.mark.parametrize('seed', range(5))
def test_cycle_fraction_and_transitivity_match_brute_force(seed):
    g = torch.Generator().manual_seed(seed)
    n = 7
    M = torch.randn(n, n, generator=g)
    R = M - M.T                                                                  # random antisymmetric: a random tournament
    root = {'n': n, 'types': [0] * n, 'legal': [1] + [0] * (n - 1), 'sel': 0}
    m, vec = TN.evaluate(Stub([R]), fake_D([root]), STATS, chunk=1)
    cyc, trans = brute_cycles(R)
    assert abs(m['coherence']['cyclic_fraction']['mean'] - cyc) < 1e-6
    assert abs(m['coherence']['transitivity']['mean'] - trans) < 1e-6


def test_unary_style_relation_is_perfectly_coherent():
    u = torch.tensor([3.0, 1.0, -2.0, 0.5, 2.0])
    R = u[:, None] - u[None, :]
    root = {'n': 5, 'types': [0] * 5, 'legal': [1, 0, 0, 0, 0], 'sel': 0}
    m, _ = TN.evaluate(Stub([R]), fake_D([root]), STATS, chunk=1)
    c = m['coherence']
    assert c['cyclic_fraction']['mean'] == 0 and c['transitivity']['mean'] == 1.0
    assert c['condorcet_winner']['mean'] == 1.0 and c['selected_is_condorcet_winner']['mean'] == 1.0
    assert m['ranking']['unrestricted']['all']['selected']['top1'] == 1.0


def test_tournament_mean_scores_and_degenerate_universes():
    R = antisym({(0, 1): 2.0, (0, 2): 4.0, (1, 2): 1.0}, 3)
    univ = torch.tensor([[True, True, True]])
    T = TN.tournament_scores(R[None], univ)
    assert torch.allclose(T[0], torch.tensor([3.0, -0.5, -2.5]))                      # means, not sums: (2+4)/2, (-2+1)/2, (-4-1)/2
    assert torch.allclose(TN.tournament_scores(R[None], torch.tensor([[True, False, False]]))[0], torch.zeros(3))      # single candidate -> 0
    two = TN.tournament_scores(R[None], torch.tensor([[True, True, False]]))[0]
    assert torch.allclose(two, torch.tensor([2.0, -2.0, 0.0]))                         # two-candidate universe


def test_single_and_two_candidate_roots_evaluate_without_error():
    roots = [{'n': 1, 'types': [0], 'legal': [1], 'sel': 0}, {'n': 2, 'types': [0, 0], 'legal': [1, 1], 'sel': 0}]
    mats = [torch.zeros(1, 1), antisym({(0, 1): 1.0}, 2)]
    m, vec = TN.evaluate(Stub(mats), fake_D(roots), STATS, chunk=1)
    assert m['pair_accuracy']['S2_sel_gt_legal_other'] == {'roots': 1, 'pairs': 1, 'pooled_accuracy': 1.0, 'root_mean_accuracy': 1.0}
    assert m['ranking']['unrestricted']['all']['selected']['top1'] == 1.0


def test_real_models_evaluate_end_to_end_with_antisymmetric_matrices():
    import model as M
    g = torch.Generator().manual_seed(0)
    roots = [{'n': 12, 'types': [0, 0, 1, 1, 0, 2, 2, 1, 0, 0, 1, 2], 'legal': [1, 1, 0, 0, 1, 0, 0, 0, 0, 1, 0, 0], 'sel': 0}] * 3
    D = fake_D(roots)
    D['c'] = torch.randn(3, 171, 256, generator=g).half()
    for arm in ('unary_bt', 'relation_net'):
        m, _ = TN.evaluate(M.build(arm, 0), D, STATS, chunk=2)
        assert m['pair_accuracy']['S2_sel_gt_legal_other']['pairs'] == 9
        if arm == 'unary_bt':
            assert m['coherence']['cyclic_fraction']['mean'] == 0.0


def test_borda_mean_logit_can_miss_a_candidate_that_wins_every_labelled_pair_but_copeland_cannot():
    """The failure seen in the overfit check: huge UNLABELLED margins (illegal vs illegal) hijack the mean-logit tournament."""
    n = 6
    R = torch.zeros(n, n)
    for j in range(1, n):
        R[0, j], R[j, 0] = 1.0, -1.0                       # candidate 0 (selected) beats everyone, by a small margin
    R[1, 2], R[2, 1] = 50.0, -50.0                         # unlabelled illegal-vs-illegal pairs with enormous margins
    R[1, 3], R[3, 1] = 50.0, -50.0
    R[1, 4], R[4, 1] = 50.0, -50.0
    R[1, 5], R[5, 1] = 50.0, -50.0
    root = {'n': n, 'types': [0] * n, 'legal': [1] + [0] * (n - 1), 'sel': 0}
    m, _ = TN.evaluate(Stub([R]), fake_D([root]), STATS, chunk=1)
    assert m['pair_accuracy']['S4_sel_gt_illegal']['pooled_accuracy'] == 1.0                 # every labelled pair correct ...
    assert m['ranking']['unrestricted']['all']['selected']['top1'] == 0.0                      # ... yet Borda ranks candidate 1 first
    assert m['ranking']['copeland_unrestricted']['all']['selected']['top1'] == 1.0            # Copeland ignores magnitude: selected wins 5/5
