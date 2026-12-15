"""Frozen evaluation for the world-state campaign: prediction, exact clause / root / UNKNOWN / counterfactual / slice metrics, family-grouped bootstrap.

Legality is composed deterministically from predicted clause statuses (data.compose_legality); it is never a model output.
Per-root numerators/denominators are stacked so every aggregate (stage, slice, bootstrap resample over FAMILIES) is a ratio of sums."""
import numpy as np
import torch

from common import STAGES
from core import make_ids
from data import (ACTION_TYPES, CLAUSE_TYPE, N_CLAUSE, S_NA, S_SAT, S_UNK, S_VIO, VARIABLE_CLAUSES, collate, compose_legality)
from oracle import CLAUSE_IDS

CLAUSE_TYPE_T = torch.as_tensor(CLAUSE_TYPE)
VAR_IDX = [CLAUSE_IDS.index(c) for c in VARIABLE_CLAUSES]
EVAL_SEED = 20261003


@torch.no_grad()
def predict(model, items, device='cuda', bs=48, rounds=None, id_seed=EVAL_SEED, return_logits=False):
    """Deterministic prediction. Returns per-root dict of numpy arrays. Roots are processed in the given order with a seeded id generator."""
    model.eval()
    gen = torch.Generator().manual_seed(id_seed)
    out = []
    order = np.argsort([len(it['c_type']) + len(it['q']) for it in items], kind='stable')   # length-sort for padding efficiency (order-invariant model)
    res = [None] * len(items)
    for s in range(0, len(items), bs):
        idx = order[s:s + bs]
        b = collate([items[k] for k in idx], device)
        ids = make_ids(b, gen, device)
        o = model(b, ids, rounds=rounds) if rounds is not None else model(b, ids)
        cl = o['clause'].argmax(-1)
        cl = torch.where((CLAUSE_TYPE_T.to(device)[None, None, :] == b['c_type'][..., None]), cl, torch.full_like(cl, -1))
        pm = o['perm'].argmax(-1)
        fq = o['fq'].argmax(-1)
        cl, pm, fq = cl.cpu().numpy(), pm.cpu().numpy(), fq.cpu().numpy()
        for r, k in enumerate(idx):
            C, Q = len(items[k]['c_type']), len(items[k]['y_q'])
            res[k] = {'clause': cl[r, :C].astype(np.int8), 'perm': pm[r, :C].astype(np.int8), 'fq': fq[r, :Q].astype(np.int8)}
            if return_logits:
                res[k]['p_clause'] = torch.softmax(o['clause'][r, :C].float(), -1).cpu().numpy().astype(np.float16)
    return res


COLS = ['clause_c', 'clause_n', 'unk_tp', 'unk_fp', 'unk_fn', 'fq_c', 'fq_n', 'fqunk_tp', 'fqunk_fp', 'fqunk_fn', 'cand_exact_c', 'cand_n', 'legal_c',
        'unres_tp', 'unres_fp', 'unres_fn', 'perm_c', 'app_c', 'app_n', 'root_exact_clauses', 'root_exact_all', 'single_n', 'single_c', 'multi_n',
        'multi_c', 'roots'] + [f'cl_c:{c}' for c in CLAUSE_IDS] + [f'cl_n:{c}' for c in CLAUSE_IDS] + \
       [f'ty_c:{t}' for t in ACTION_TYPES] + [f'ty_n:{t}' for t in ACTION_TYPES]
COL = {c: i for i, c in enumerate(COLS)}


def root_counts(it, pr):
    y = it['y_clause'].astype(np.int64)
    p = pr['clause'].astype(np.int64)
    valid = y >= 0
    right = (p == y) & valid
    row = np.zeros(len(COLS))
    row[COL['clause_c']], row[COL['clause_n']] = right.sum(), valid.sum()
    # applicability / unknown at clause level (valid entries only)
    row[COL['unk_tp']] = ((p == S_UNK) & (y == S_UNK)).sum()
    row[COL['unk_fp']] = ((p == S_UNK) & (y != S_UNK) & valid).sum()
    row[COL['unk_fn']] = ((p != S_UNK) & (y == S_UNK)).sum()
    var = np.zeros(N_CLAUSE, bool)
    var[VAR_IDX] = True
    vm = valid & var[None, :]
    row[COL['app_n']], row[COL['app_c']] = vm.sum(), ((p == y) & vm).sum()
    yq, pq = it['y_q'].astype(np.int64), pr['fq'].astype(np.int64)
    row[COL['fq_c']], row[COL['fq_n']] = (yq == pq).sum(), len(yq)
    row[COL['fqunk_tp']], row[COL['fqunk_fp']], row[COL['fqunk_fn']] = ((pq == 2) & (yq == 2)).sum(), ((pq == 2) & (yq != 2)).sum(), ((pq != 2) & (yq == 2)).sum()
    cand_ok = ((p == y) | ~valid).all(1)
    row[COL['cand_exact_c']], row[COL['cand_n']] = cand_ok.sum(), len(cand_ok)
    gl = compose_legality(torch.as_tensor(y)).numpy()
    pl = compose_legality(torch.as_tensor(p)).numpy()
    row[COL['legal_c']] = (gl == pl).sum()
    row[COL['unres_tp']], row[COL['unres_fp']], row[COL['unres_fn']] = ((pl == 2) & (gl == 2)).sum(), ((pl == 2) & (gl != 2)).sum(), ((pl != 2) & (gl == 2)).sum()
    row[COL['perm_c']] = (pr['perm'].astype(np.int64) == it['y_perm'].astype(np.int64)).sum()
    ncl = (y >= 0).sum(1) - ((y == S_NA).sum(1))                                   # applicable clauses per candidate
    one, many = ncl <= 1, ncl >= 2
    row[COL['single_n']], row[COL['single_c']] = one.sum(), (cand_ok & one).sum()
    row[COL['multi_n']], row[COL['multi_c']] = many.sum(), (cand_ok & many).sum()
    row[COL['root_exact_clauses']] = float(cand_ok.all())
    row[COL['root_exact_all']] = float(cand_ok.all() and (yq == pq).all() and (pr['perm'] == it['y_perm']).all())
    row[COL['roots']] = 1
    for k, cid in enumerate(CLAUSE_IDS):
        row[COL[f'cl_n:{cid}']] = valid[:, k].sum()
        row[COL[f'cl_c:{cid}']] = right[:, k].sum()
    ct = it['c_type']
    for t, name in enumerate(ACTION_TYPES):
        m = ct == t
        row[COL[f'ty_n:{name}']], row[COL[f'ty_c:{name}']] = m.sum(), (cand_ok & m).sum()
    return row


def stack(items, preds):
    return np.stack([root_counts(it, pr) for it, pr in zip(items, preds)])


def ratio(M, num, den):
    d = M[:, [COL[c] for c in den]].sum()
    return float(M[:, [COL[c] for c in num]].sum() / d) if d > 0 else None


def f1(M, tp, fp, fn):
    t, p, n = M[:, COL[tp]].sum(), M[:, COL[fp]].sum(), M[:, COL[fn]].sum()
    prec = t / (t + p) if t + p > 0 else None
    rec = t / (t + n) if t + n > 0 else None
    f = 2 * t / (2 * t + p + n) if 2 * t + p + n > 0 else None
    return {'precision': prec, 'recall': rec, 'f1': f, 'support': float(t + n)}


def summarize(M):
    s = {'roots': int(M[:, COL['roots']].sum()), 'clause_acc': ratio(M, ['clause_c'], ['clause_n']), 'cand_exact': ratio(M, ['cand_exact_c'], ['cand_n']),
         'root_exact_clauses': ratio(M, ['root_exact_clauses'], ['roots']), 'root_exact_all': ratio(M, ['root_exact_all'], ['roots']),
         'legality_acc': ratio(M, ['legal_c'], ['cand_n']), 'fq_acc': ratio(M, ['fq_c'], ['fq_n']), 'perm_acc': ratio(M, ['perm_c'], ['cand_n']),
         'applicability_acc': ratio(M, ['app_c'], ['app_n']), 'single_clause_cand_exact': ratio(M, ['single_c'], ['single_n']),
         'multi_clause_cand_exact': ratio(M, ['multi_c'], ['multi_n'])}
    s['unknown_clause'] = f1(M, 'unk_tp', 'unk_fp', 'unk_fn')
    s['unknown_fact_query'] = f1(M, 'fqunk_tp', 'fqunk_fp', 'fqunk_fn')
    s['unresolved_candidate'] = f1(M, 'unres_tp', 'unres_fp', 'unres_fn')
    return s


def by_stage(items, M):
    st = np.array([it['stage'] for it in items])
    return {STAGES[s]: summarize(M[st == s]) for s in range(len(STAGES)) if (st == s).any()}


def per_clause(M):
    return {cid: ratio(M, [f'cl_c:{cid}'], [f'cl_n:{cid}']) for cid in CLAUSE_IDS}


def per_type(M):
    return {t: ratio(M, [f'ty_c:{t}'], [f'ty_n:{t}']) for t in ACTION_TYPES}


def bootstrap(items, M, fn, n=1000, seed=20261003):
    """Family-grouped bootstrap of fn(M_subset) -> float. Siblings in a family are resampled together."""
    fams = {}
    for k, it in enumerate(items):
        fams.setdefault((it['stage'], it['family']), []).append(k)
    groups = [np.array(v) for v in fams.values()]
    sums = np.stack([M[g].sum(0) for g in groups])
    rng = np.random.default_rng(seed)
    vals = []
    for _ in range(n):
        pick = rng.integers(0, len(groups), len(groups))
        v = fn(sums[pick])
        if v is not None:
            vals.append(v)
    vals = np.array(vals)
    return {'point': fn(sums), 'lo': float(np.percentile(vals, 2.5)), 'hi': float(np.percentile(vals, 97.5))}


def counterfactual(items, preds):
    """Sibling-pair behaviour. For each family with two roots sharing candidate ids: entries whose gold status flips between siblings should flip in the
    prediction (flip recovered), entries gold-stable should stay stable and correct (unrelated stable), plus whole-pair exactness."""
    fams = {}
    for k, it in enumerate(items):
        fams.setdefault((it['stage'], it['family']), []).append(k)
    rows, keys = [], []
    for key, ks in fams.items():
        if len(ks) != 2:
            continue
        a, b = ks
        ia = {c: j for j, c in enumerate(items[a]['cand_ids'])}
        ib = {c: j for j, c in enumerate(items[b]['cand_ids'])}
        sh = sorted(set(ia) & set(ib))
        if not sh:
            continue
        ja, jb = [ia[c] for c in sh], [ib[c] for c in sh]
        ya, yb = items[a]['y_clause'][ja].astype(int), items[b]['y_clause'][jb].astype(int)
        pa, pb = preds[a]['clause'][ja].astype(int), preds[b]['clause'][jb].astype(int)
        valid = (ya >= 0) & (yb >= 0)
        ch = valid & (ya != yb)
        st = valid & (ya == yb)
        both_ok = (pa == ya) & (pb == yb)
        rows.append([ch.sum(), (ch & both_ok).sum(), ((pa != pb) & ch).sum(), st.sum(), (st & both_ok).sum(), ((pa == pb) & st).sum(),
                     float((both_ok | ~valid).all()), 1.0, len(set(map(tuple, items[a]['tok'].tolist())) ^ set(map(tuple, items[b]['tok'].tolist())))])
        keys.append(key)
    return np.array(rows), keys


CF_COLS = ['changed_n', 'changed_both_correct', 'changed_pred_flips', 'stable_n', 'stable_both_correct', 'stable_pred_same', 'pair_exact', 'pairs', 'tok_symdiff']


def cf_summary(R, keys):
    st = np.array([k[0] for k in keys])
    def agg(m):
        S = R[m].sum(0)
        c = dict(zip(CF_COLS, S))
        return {'pairs': int(c['pairs']), 'flip_recovered': c['changed_both_correct'] / c['changed_n'] if c['changed_n'] else None,
                'flip_detected_any': c['changed_pred_flips'] / c['changed_n'] if c['changed_n'] else None,
                'unrelated_stable_correct': c['stable_both_correct'] / c['stable_n'] if c['stable_n'] else None,
                'unrelated_unchanged_pred': c['stable_pred_same'] / c['stable_n'] if c['stable_n'] else None,
                'pair_exact': c['pair_exact'] / c['pairs'], 'changed_entries': int(c['changed_n']), 'mean_token_symdiff': c['tok_symdiff'] / c['pairs']}
    out = {'all': agg(np.ones(len(R), bool))}
    for s in sorted(set(st.tolist())):
        out[STAGES[s]] = agg(st == s)
    return out
