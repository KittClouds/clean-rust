"""Real-data qualification of both arms at initialisation and epoch 12 (the engineering gate before any interpretation).

On eligible TRAIN and DEV roots, FP32 and FP64:
  * antisymmetry r_ij + r_ji = 0 and r_ii = 0 (exact in construction; checked numerically)
  * pair orientation: pair_logits(i,j) == R[i,j] == -pair_logits(j,i)
  * candidate permutation: R -> P R P^T and tournament scores T -> P T
  * padding invariance and different batch packings (root alone == root in a padded batch; garbage in padded slots inert; shuffled batch order)
NEGATIVE CONTROL: the same antisymmetry detector is run on LeakyRelationNet (r_ij = q_ij - 0.8 q_ji) and must FAIL, proving the test can fail.
"""
import argparse

import torch

from common import ALL_ARMS, OUT, receipt, run_dir
import data as dd
import model as M
import tournament as TN
from score import load_eval_sets, load_model
from train import configure

REL_TOL = {torch.float32: 3e-5, torch.float64: 1e-10}


@torch.no_grad()
def check(model, D, stats, dtype, seed=5, n_roots=60):
    model = model.to(dtype).eval()
    st = {k: v.to(dtype) for k, v in stats.items()}
    g = torch.Generator().manual_seed(seed)
    roots = torch.randperm(D['R'], generator=g)[:n_roots]
    x, mask, _ = dd.tokens(D, roots, st)
    x = x.to(dtype)
    R = model.relation_matrix(x)
    scale = max(1.0, float(R.abs().max()))
    tol = REL_TOL[dtype] * scale
    pair = mask[:, :, None] & mask[:, None, :]
    anti = float(((R + R.transpose(1, 2)) * pair).abs().max())
    diag = float(torch.diagonal(R, dim1=1, dim2=2).abs().max())
    T = TN.tournament_scores(R, mask)
    perm = dd.make_perm(D['N'][roots], x.shape[1], g)
    Rp = model.relation_matrix(x[torch.arange(len(roots))[:, None], perm])
    Tp = TN.tournament_scores(Rp, mask)
    perm_R = perm_T = 0.0
    for b in range(len(roots)):
        k = int(D['N'][roots[b]]); p = perm[b, :k]
        perm_R = max(perm_R, float((Rp[b, :k, :k] - R[b][p][:, p]).abs().max()))
        perm_T = max(perm_T, float((Tp[b, :k] - T[b, p]).abs().max()))
    alone = 0.0
    for b in range(0, len(roots), 5):
        k = int(D['N'][roots[b]])
        alone = max(alone, float((model.relation_matrix(x[b:b + 1, :k])[0] - R[b, :k, :k]).abs().max()))
    junk = x.clone()
    junk[~mask] = 55.0
    garbage = float(((model.relation_matrix(junk) - R) * pair).abs().max())
    order = torch.randperm(len(roots), generator=g)
    packed = model.relation_matrix(x[order])
    pack = max(float(((packed[i] - R[int(o)]) * pair[int(o)]).abs().max()) for i, o in enumerate(order[:10]))
    bi = torch.arange(len(roots))
    i = torch.randint(0, 6, (len(roots),), generator=g)
    j = (i + 1 + torch.randint(0, 4, (len(roots),), generator=g)) % 6
    ok_pair = (D['N'][roots] > 6)
    pl = model.pair_logits(x, bi, i, j)
    orient = float(((pl - R[bi, i, j]).abs() + (pl + model.pair_logits(x, bi, j, i)).abs())[ok_pair].max())
    worst = max(anti, diag, perm_R, perm_T, alone, garbage, pack, orient)
    return {'roots': len(roots), 'tolerance': tol, 'antisymmetry_max': anti, 'diagonal_max': diag, 'orientation_max': orient,
            'candidate_permutation_R_max': perm_R, 'candidate_permutation_T_max': perm_T, 'alone_vs_padded_max': alone,
            'padded_garbage_max': garbage, 'batch_packing_max': pack, 'pass': bool(worst < tol)}


def negative_control(D, stats):
    leaky = M.LeakyRelationNet(0)
    r = check(leaky, D, stats, torch.float64, n_roots=20)
    return {'antisymmetry_max': r['antisymmetry_max'], 'detected_as_violating': bool(r['antisymmetry_max'] > 1e-6 and not r['pass'])}


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--seed', type=int, default=0)
    a = ap.parse_args()
    configure()
    stats = torch.load(OUT / 'standardizer.pt')
    data = load_eval_sets()
    result = {'tolerances_relative_to_max_abs_logit': {'fp32': REL_TOL[torch.float32], 'fp64': REL_TOL[torch.float64]}, 'results': {}, 'pass': True}
    for arm in ALL_ARMS:
        for epoch in (0, 12):
            for split, D in data.items():
                for dtype in (torch.float32, torch.float64):
                    r = check(load_model(arm, epoch, a.seed), D, stats, dtype)
                    result['results'][f'{arm}:epoch{epoch:02d}:{split}:{str(dtype).split(".")[-1]}'] = r
                    result['pass'] &= r['pass']
    result['negative_control'] = negative_control(data['DEV'], stats)
    result['pass'] &= result['negative_control']['detected_as_violating']
    receipt(run_dir(a.seed) / 'INVARIANCE-QUALIFICATION.json', result)
    print('QUALIFICATION', 'PASS' if result['pass'] else 'FAIL', '| negative control detected:', result['negative_control']['detected_as_violating'])


if __name__ == '__main__':
    main()
