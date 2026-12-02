"""TRAIN comparison labels: ordered-partition semantics, deterministic bounded sampling, stratified root-normalised loss.

Per endpoint-eligible root:  P1 = selected,  P2 = other legal candidates,  P3 = illegal candidates (gold legality builds TRAIN labels only).
Labelled relations (winner > loser) exist ONLY where the partition order determines them:
    selected > legal-other,   selected > illegal,   legal-other > illegal.
No label for legal-other vs legal-other or illegal vs illegal (their order is unspecified); no ties are turned into wins.

Strata and FROZEN weights (S1 is the primary supervision stratum and S1 is a subset of S2 by design):
    S1  selected > SAME-TYPE legal-other   all pairs        1.00
    S2  selected > any legal-other         all pairs        0.50
    S3  legal-other > illegal              <= 8 pairs/root  0.25
    S4  selected > illegal                 <= 8 pairs/root  0.25
Sampling (S3, S4 only) is a pure function of (seed, epoch, root): ``numpy.random.default_rng([seed, epoch, root])``, S3 drawn first,
without replacement. Both arms consume the identical tables. DEV/TRAIN EVALUATION enumerates the complete pair populations.
A stratum a root does not have is simply absent for that root (never substituted). Root-normalised: within a stratum each root's pair
losses are averaged first, then roots are averaged, then strata are combined with the frozen weights.
"""
import numpy as np
import torch
import torch.nn.functional as F

STRATA = ('S1', 'S2', 'S3', 'S4')
WEIGHTS = {'S1': 1.0, 'S2': 0.5, 'S3': 0.25, 'S4': 0.25}
MAX_S3, MAX_S4 = 8, 8


def root_pools(D):
    """Per root: selected index, legal-other, same-type legal-other, illegal (numpy int arrays)."""
    t = D['targets']
    mask, typ, sel = t['mask'], t['types'], t['selected']
    pools = []
    for r in range(D['R']):
        n = int(mask[r].sum())
        s = int(sel[r])
        legal = D['legal'][r, :n].numpy()
        others = np.arange(n) != s
        types = typ[r, :n].numpy()
        p2 = np.nonzero(legal & others)[0]
        p3 = np.nonzero(~legal)[0]
        pools.append({'sel': s, 'p2': p2, 'p2_same': p2[types[p2] == types[s]], 'p3': p3})
    return pools


def sample_root(pool, seed, epoch, root):
    """Pairs (winner, loser) per stratum for one root. Deterministic in (seed, epoch, root)."""
    rng = np.random.default_rng([seed, epoch, root])
    s, p2, p3 = pool['sel'], pool['p2'], pool['p3']
    out = {'S1': (np.full(len(pool['p2_same']), s), pool['p2_same']), 'S2': (np.full(len(p2), s), p2)}
    if len(p2) and len(p3):
        k = min(MAX_S3, len(p2) * len(p3))
        flat = rng.choice(len(p2) * len(p3), size=k, replace=False)
        out['S3'] = (p2[flat // len(p3)], p3[flat % len(p3)])
    else:
        out['S3'] = (np.zeros(0, dtype=np.int64), np.zeros(0, dtype=np.int64))
    if len(p3):
        k = min(MAX_S4, len(p3))
        out['S4'] = (np.full(k, s), rng.choice(p3, size=k, replace=False))
    else:
        out['S4'] = (np.zeros(0, dtype=np.int64), np.zeros(0, dtype=np.int64))
    return out


def epoch_tables(pools, seed, epoch):
    return [sample_root(p, seed, epoch, r) for r, p in enumerate(pools)]


def assemble(tables, roots):
    """Flatten the pairs of the roots in a batch -> (b, winner, loser, stratum id) long tensors."""
    b, w, l, s = [], [], [], []
    for k, r in enumerate(roots.tolist()):
        for sid, name in enumerate(STRATA):
            ww, ll = tables[r][name]
            if len(ww):
                b.append(np.full(len(ww), k)); w.append(ww); l.append(ll); s.append(np.full(len(ww), sid))
    if not b:
        z = torch.zeros(0, dtype=torch.long)
        return z, z, z, z
    cat = lambda xs: torch.from_numpy(np.concatenate(xs)).long()
    return cat(b), cat(w), cat(l), cat(s)


def stratified_pair_loss(logits, b, stratum, n_roots, weights=WEIGHTS):
    """-log sigmoid(r) per winner>loser pair, root-mean within stratum, root-mean over roots that HAVE the stratum, weighted sum."""
    loss = F.softplus(-logits)                                        # = -log sigmoid(logit), numerically stable
    onehot = (b[:, None] == torch.arange(n_roots, device=b.device)[None, :]).to(loss.dtype)      # (K, B)
    total = logits.new_zeros(())
    parts, counts = {}, {}
    for sid, name in enumerate(STRATA):
        m = (stratum == sid).to(loss.dtype)
        root_sum = (onehot * (loss * m)[:, None]).sum(0)
        root_cnt = (onehot * m[:, None]).sum(0)
        has = root_cnt > 0
        value = (root_sum[has] / root_cnt[has]).mean() if bool(has.any()) else logits.new_zeros(())
        total = total + weights[name] * value
        parts[name], counts[name] = value.detach(), int(has.sum())
    return total, parts, counts
