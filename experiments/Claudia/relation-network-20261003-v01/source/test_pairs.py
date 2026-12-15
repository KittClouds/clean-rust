import math

import numpy as np
import pytest
import torch

import pairs as P


def fake_pool_D(specs):
    """specs: list of dict(n, types, legal, sel). Only the fields root_pools reads."""
    R = len(specs)
    mask = torch.zeros(R, 171, dtype=torch.bool)
    types = torch.zeros(R, 171, dtype=torch.long)
    legal = torch.zeros(R, 171, dtype=torch.bool)
    sel = torch.zeros(R, dtype=torch.long)
    for r, s in enumerate(specs):
        n = s['n']
        mask[r, :n] = True
        types[r, :n] = torch.tensor(s['types'])
        legal[r, :n] = torch.tensor(s['legal'], dtype=torch.bool)
        sel[r] = s['sel']
    return {'R': R, 'legal': legal, 'targets': {'mask': mask, 'types': types, 'selected': sel}}


BIG = dict(n=40, types=[0] * 10 + [1] * 30, legal=[1, 1, 1, 0, 0, 0, 0, 0, 0, 0] + [1, 1] + [0] * 28, sel=0)
# selected 0 (type 0), legal-other: 1,2 (type 0 -> S1) and 10,11 (type 1), illegal: the other 35
NO_S1 = dict(n=8, types=[0, 1, 1, 1, 2, 2, 0, 0], legal=[1, 0, 1, 0, 1, 0, 0, 0], sel=0)       # legal-other 2,4 are other types
ONE = dict(n=1, types=[0], legal=[1], sel=0)
TWO = dict(n=2, types=[0, 0], legal=[1, 1], sel=0)
TWO_ILLEGAL = dict(n=2, types=[0, 1], legal=[1, 0], sel=0)


def test_pools_and_label_semantics():
    pools = P.root_pools(fake_pool_D([BIG]))
    p = pools[0]
    assert p['sel'] == 0 and sorted(p['p2'].tolist()) == [1, 2, 10, 11] and sorted(p['p2_same'].tolist()) == [1, 2]
    assert len(p['p3']) == 35 and set(p['p3']).isdisjoint(set(p['p2']) | {0})


def test_sampling_is_a_pure_function_of_seed_epoch_root_and_respects_caps():
    pool = P.root_pools(fake_pool_D([BIG]))[0]
    a, b = P.sample_root(pool, 0, 3, 17), P.sample_root(pool, 0, 3, 17)
    for s in P.STRATA:
        assert np.array_equal(a[s][0], b[s][0]) and np.array_equal(a[s][1], b[s][1])
    c = P.sample_root(pool, 0, 4, 17)                                           # another epoch resamples S3/S4 only
    assert not np.array_equal(a['S4'][1], c['S4'][1]) and np.array_equal(a['S1'][1], c['S1'][1]) and np.array_equal(a['S2'][1], c['S2'][1])
    assert len(a['S1'][0]) == 2 and len(a['S2'][0]) == 4 and len(a['S3'][0]) == P.MAX_S3 and len(a['S4'][0]) == P.MAX_S4
    assert len(set(zip(a['S3'][0].tolist(), a['S3'][1].tolist()))) == P.MAX_S3        # without replacement
    assert len(set(a['S4'][1].tolist())) == P.MAX_S4
    assert P.sample_root(pool, 1, 3, 17)['S4'][1].tolist() != a['S4'][1].tolist()   # seed matters


def test_only_determined_orders_are_labelled():
    pool = P.root_pools(fake_pool_D([BIG]))[0]
    legal = set([0, 1, 2, 10, 11])
    for epoch in range(5):
        t = P.sample_root(pool, 0, epoch, 0)
        for s in P.STRATA:
            for w, l in zip(*t[s]):
                if s in ('S1', 'S2'):
                    assert w == 0 and l in legal - {0}
                if s == 'S3':
                    assert w in legal - {0} and l not in legal                                # legal-other > illegal
                if s == 'S4':
                    assert w == 0 and l not in legal
                assert not (w in legal - {0} and l in legal - {0})                            # never legal-other vs legal-other
                assert not (w not in legal and l not in legal)                                # never illegal vs illegal


def test_empty_strata_and_degenerate_roots_produce_no_pairs():
    pools = P.root_pools(fake_pool_D([NO_S1, ONE, TWO, TWO_ILLEGAL]))
    t = P.epoch_tables(pools, 0, 0)
    assert len(t[0]['S1'][0]) == 0 and len(t[0]['S2'][0]) == 2                       # NO_S1: S1 absent, S2 present
    assert all(len(t[1][s][0]) == 0 for s in P.STRATA)                                # single candidate: nothing
    assert len(t[2]['S2'][0]) == 1 and len(t[2]['S3'][0]) == 0 and len(t[2]['S4'][0]) == 0    # two legal candidates
    assert len(t[3]['S4'][0]) == 1 and len(t[3]['S2'][0]) == 0 and len(t[3]['S3'][0]) == 0    # one legal + one illegal
    b, w, l, s = P.assemble(t, torch.tensor([1]))
    assert len(b) == 0


def test_assemble_flattens_with_root_index_and_stratum():
    pools = P.root_pools(fake_pool_D([BIG, TWO]))
    t = P.epoch_tables(pools, 0, 0)
    b, w, l, s = P.assemble(t, torch.tensor([1, 0]))                                  # batch position 0 is root 1
    assert set(b.tolist()) == {0, 1} and int((b == 0).sum()) == 2                    # TWO: its one legal-other is same-type, so the pair is in S1 AND S2 (S1 subset of S2)
    assert int(((b == 1) & (s == 0)).sum()) == 2 and int(((b == 1) & (s == 2)).sum()) == P.MAX_S3


def test_pair_logistic_loss_against_hand_calculation():
    logits = torch.tensor([0.0, 2.0, -1.0], dtype=torch.float64)
    b = torch.zeros(3, dtype=torch.long); s = torch.zeros(3, dtype=torch.long)             # one root, one stratum (S1)
    total, parts, counts = P.stratified_pair_loss(logits, b, s, 1)
    hand = (math.log(2) + math.log1p(math.exp(-2)) + math.log1p(math.exp(1))) / 3
    assert abs(float(parts['S1']) - hand) < 1e-12 and abs(float(total) - 1.0 * hand) < 1e-12 and counts['S1'] == 1


def brute_force_loss(logits, b, s, n_roots):
    tot = 0.0
    for sid, name in enumerate(P.STRATA):
        per_root = []
        for r in range(n_roots):
            ls = [math.log1p(math.exp(-float(x))) for x, bb, ss in zip(logits, b, s) if int(bb) == r and int(ss) == sid]
            if ls:
                per_root.append(sum(ls) / len(ls))
        if per_root:
            tot += P.WEIGHTS[name] * sum(per_root) / len(per_root)
    return tot


def test_root_stratum_weighting_against_brute_force():
    g = torch.Generator().manual_seed(0)
    n_roots, K = 5, 40
    logits = torch.randn(K, generator=g, dtype=torch.float64)
    b = torch.randint(0, n_roots, (K,), generator=g)
    s = torch.randint(0, 4, (K,), generator=g)
    s[b == 4] = 1                                                                           # root 4 has only S2 -> S1/S3/S4 absent for it
    s[b == 3] = 3                                                                           # root 3 has only S4
    total, parts, counts = P.stratified_pair_loss(logits, b, s, n_roots)
    assert abs(float(total) - brute_force_loss(logits, b, s, n_roots)) < 1e-12


def test_roots_with_many_pairs_do_not_swamp_roots_with_few():
    """Root 0 has 50 easy pairs, root 1 has 1 hard pair in the same stratum: the root-mean must weight them equally."""
    logits = torch.cat([torch.full((50,), 5.0), torch.tensor([-5.0])]).double()
    b = torch.cat([torch.zeros(50, dtype=torch.long), torch.ones(1, dtype=torch.long)])
    s = torch.zeros(51, dtype=torch.long)
    _, parts, _ = P.stratified_pair_loss(logits, b, s, 2)
    easy, hard = math.log1p(math.exp(-5)), math.log1p(math.exp(5))
    assert abs(float(parts['S1']) - (easy + hard) / 2) < 1e-12


def test_empty_stratum_is_absent_not_substituted_and_empty_batch_is_safe():
    logits = torch.tensor([1.0, -1.0], dtype=torch.float64, requires_grad=True)
    b = torch.tensor([0, 1]); s = torch.tensor([1, 1])                                        # only S2 present anywhere
    total, parts, counts = P.stratified_pair_loss(logits, b, s, 2)
    assert float(parts['S1']) == 0 and float(parts['S3']) == 0 and float(parts['S4']) == 0
    assert counts == {'S1': 0, 'S2': 2, 'S3': 0, 'S4': 0}
    total.backward()
    assert torch.isfinite(logits.grad).all() and logits.grad.abs().sum() > 0
    empty = torch.zeros(0, dtype=torch.long)
    t0, _, c0 = P.stratified_pair_loss(torch.zeros(0, dtype=torch.float64), empty, empty, 3)
    assert float(t0) == 0.0 and all(v == 0 for v in c0.values())
