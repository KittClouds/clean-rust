import itertools

import pytest
import torch

import model as M
from data import TOKEN_DIM, make_perm

torch.use_deterministic_algorithms(True)
ARMS = ['unary_bt', 'relation_net']


def build64(arm, seed=0):
    return M.build(arm, seed).double().eval()


def batch(b=3, nmax=9, seed=0):
    g = torch.Generator().manual_seed(seed)
    n = torch.tensor([9, 6, 3][:b])
    x = torch.randn(b, nmax, TOKEN_DIM, generator=g, dtype=torch.float64)
    mask = torch.arange(nmax)[None, :] < n[:, None]
    return x * mask[..., None], mask, n


@pytest.mark.parametrize('arm', ARMS)
def test_antisymmetry_r_ji_equals_minus_r_ij_and_zero_diagonal(arm):
    m = build64(arm)
    x, mask, _ = batch()
    with torch.no_grad():
        R = m.relation_matrix(x)
    assert torch.allclose(R, -R.transpose(1, 2), atol=1e-12)
    assert torch.equal(torch.diagonal(R, dim1=1, dim2=2), torch.zeros(3, 9, dtype=torch.float64))


def test_antisymmetry_detector_catches_the_negative_control():
    leaky = M.LeakyRelationNet(0).double().eval()
    x, mask, _ = batch()
    with torch.no_grad():
        R = leaky.relation_matrix(x)
    assert (R + R.transpose(1, 2)).abs().max() > 1e-3          # the same check that passes for the real arms FAILS here
    b, i, j = torch.tensor([0, 1]), torch.tensor([2, 3]), torch.tensor([5, 4])
    assert (leaky.pair_logits(x, b, i, j) + leaky.pair_logits(x, b, j, i)).abs().max() > 1e-3


@pytest.mark.parametrize('arm', ARMS)
def test_pair_logits_equal_the_relation_matrix_entries_and_orientation_flips_sign(arm):
    m = build64(arm)
    x, mask, _ = batch()
    with torch.no_grad():
        R = m.relation_matrix(x)
        b, i, j = torch.tensor([0, 0, 1, 2]), torch.tensor([1, 4, 2, 0]), torch.tensor([3, 2, 5, 2])
        assert torch.allclose(m.pair_logits(x, b, i, j), R[b, i, j], atol=1e-12)
        assert torch.allclose(m.pair_logits(x, b, j, i), -m.pair_logits(x, b, i, j), atol=1e-12)


def test_unary_bt_relation_is_exactly_u_i_minus_u_j():
    m = build64('unary_bt')
    x, _, _ = batch()
    with torch.no_grad():
        u = m.utilities(x)
        R = m.relation_matrix(x)
    assert torch.allclose(R, u[:, :, None] - u[:, None, :], atol=1e-14)
    assert torch.allclose(R[:, 1, 4], u[:, 1] - u[:, 4], atol=1e-14)


@pytest.mark.parametrize('arm', ARMS)
def test_candidate_permutation_equivariance_of_R_and_tournament(arm):
    from tournament import tournament_scores
    m = build64(arm)
    x, mask, n = batch()
    with torch.no_grad():
        R = m.relation_matrix(x)
        T = tournament_scores(R, mask)
        for seed in range(4):
            P = make_perm(n, x.shape[1], torch.Generator().manual_seed(seed))
            xp = x[torch.arange(len(n))[:, None], P]
            Rp = m.relation_matrix(xp)
            Tp = tournament_scores(Rp, mask)
            for b in range(len(n)):
                k = int(n[b]); p = P[b, :k]
                assert torch.allclose(Rp[b, :k, :k], R[b][p][:, p], atol=1e-10)          # R -> P R P^T
                assert torch.allclose(Tp[b, :k], T[b, p], atol=1e-10)                      # T -> P T
                assert abs(float(Tp[b, :k].sum() - T[b, :k].sum())) < 1e-10            # mean score is order-free


@pytest.mark.parametrize('arm', ARMS)
def test_padding_and_batch_packing_invariance(arm):
    from tournament import tournament_scores
    m = build64(arm)
    x, mask, n = batch()
    with torch.no_grad():
        R = m.relation_matrix(x)
        T = tournament_scores(R, mask)
        for b in range(len(n)):
            k = int(n[b])
            Rb = m.relation_matrix(x[b:b + 1, :k])                                       # alone, tight
            assert torch.allclose(Rb[0], R[b, :k, :k], atol=1e-10)
            assert torch.allclose(tournament_scores(Rb, mask[b:b + 1, :k])[0], T[b, :k], atol=1e-10)
        junk = x.clone(); junk[~mask] = 77.0                                              # garbage in padded slots
        Rj = m.relation_matrix(junk)
        for b in range(len(n)):
            k = int(n[b]); assert torch.allclose(Rj[b, :k, :k], R[b, :k, :k], atol=1e-10)
        order = [2, 0, 1]                                                                  # different packing order
        Rr = m.relation_matrix(x[order])
        for pos, b in enumerate(order):
            k = int(n[b]); assert torch.allclose(Rr[pos, :k, :k], R[b, :k, :k], atol=1e-10)


@pytest.mark.parametrize('arm', ARMS)
def test_gradient_is_nonzero_through_both_pair_arguments(arm):
    m = M.build(arm, 0)
    g = torch.Generator().manual_seed(1)
    x = torch.randn(2, 5, TOKEN_DIM, generator=g, requires_grad=True)
    b, i, j = torch.tensor([0]), torch.tensor([1]), torch.tensor([3])
    m.pair_logits(x, b, i, j).sum().backward()
    assert x.grad[0, 1].abs().sum() > 0 and x.grad[0, 3].abs().sum() > 0           # winner AND loser arguments
    assert x.grad[0, 0].abs().sum() == 0 and x.grad[1].abs().sum() == 0            # nobody else


def test_arms_share_the_initial_candidate_projection_and_parameter_counts_match():
    a, b = M.build('unary_bt', 0), M.build('relation_net', 0)
    for pa, pb in zip(a.proj.parameters(), b.proj.parameters()):
        assert torch.equal(pa, pb)
    pa, pb = M.count_params(a), M.count_params(b)
    assert abs(pa - pb) / pb < 0.005, (pa, pb)
    assert M.count_params(a.proj) == 365 * 128 + 128 + 128 * 96 + 96


def test_relation_matrix_is_N_independent_of_other_candidates_content():
    """Pairwise only: r_ij depends on (x_i, x_j) alone, never on the rest of the set (no attention)."""
    m = build64('relation_net')
    x, _, _ = batch()
    with torch.no_grad():
        R = m.relation_matrix(x)
        x2 = x.clone(); x2[0, 5] += 3.0
        R2 = m.relation_matrix(x2)
    assert torch.allclose(R2[0, 1, 2], R[0, 1, 2], atol=1e-12) and torch.allclose(R2[0, 2, 7], R[0, 2, 7], atol=1e-12)
    assert (R2[0, 1, 5] - R[0, 1, 5]).abs() > 1e-6


def _tiny_data(n_roots=24, n=6, seed=0, dtype=torch.float32):
    """Synthetic memorisation task: random tokens, one 'selected' candidate, a few 'legal-other', rest illegal."""
    g = torch.Generator().manual_seed(seed)
    x = torch.randn(n_roots, n, TOKEN_DIM, generator=g, dtype=dtype)
    lab = torch.randint(0, n, (n_roots, 2), generator=g)
    return x, lab


@pytest.mark.parametrize('arm', ARMS)
def test_tiny_overfit_both_arms_fit_a_small_pair_set(arm):
    """Each arm can memorise a tiny TRAIN subset of winner>loser pairs (instrument sanity before interpreting anything)."""
    import torch.nn.functional as F
    m = M.build(arm, 0)
    opt = torch.optim.AdamW(m.parameters(), lr=3e-3)
    x, lab = _tiny_data()
    wins = lab[:, 0]
    loses = (lab[:, 0] + 1 + lab[:, 1] % 4) % x.shape[1]
    b = torch.arange(len(x))
    for _ in range(400):
        loss = F.softplus(-m.pair_logits(x, b, wins, loses)).mean()
        opt.zero_grad(); loss.backward(); opt.step()
    with torch.no_grad():
        acc = (m.pair_logits(x, b, wins, loses) > 0).float().mean()
    assert float(acc) == 1.0, (arm, float(acc))
