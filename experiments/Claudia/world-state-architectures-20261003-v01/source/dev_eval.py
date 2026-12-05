"""Frozen DEV evaluation of ONE trained run (specification section 5). Scores DEV exactly once per run; the result file is create-only.

  python dev_eval.py --run ruler            # DEV
  python dev_eval.py --run ruler --dry      # TRAIN-val dry run into a scratch dir (no DEV contact), used to test this script
  python dev_eval.py --run ruler --verify   # fresh-process replay: recompute and compare against the sealed result"""
import argparse
import hashlib
import json
import pickle
import sys
import time

import numpy as np
import torch

import archs
import data
import evaluate as ev
import synth
from common import CACHE, OUT, STAGES, read, receipt, sha
from oracle import CLAUSE_IDS
from train import split_families

BANDS_C = [('c<=4', 0, 4), ('c5-15', 5, 15), ('c16-40', 16, 40), ('c41+', 41, 999)]
BANDS_F = [('f<=10', 0, 10), ('f11-30', 11, 30), ('f31-50', 31, 50), ('f51+', 51, 999)]
KEY = {'clause_acc': (['clause_c'], ['clause_n']), 'cand_exact': (['cand_exact_c'], ['cand_n']), 'root_exact_clauses': (['root_exact_clauses'], ['roots']),
       'root_exact_all': (['root_exact_all'], ['roots']), 'legality_acc': (['legal_c'], ['cand_n']), 'fq_acc': (['fq_c'], ['fq_n']), 'perm_acc': (['perm_c'], ['cand_n']),
       'applicability_acc': (['app_c'], ['app_n'])}


def load_run(name, device='cuda'):
    run = OUT / 'runs' / name
    cfg = read(run / 'config.json')
    model = archs.ARCHS[cfg['args']['arch']](**cfg['cfg']).to(device)
    model.load_state_dict(torch.load(run / 'model.pt', map_location=device))
    model.eval()
    return model, cfg, run


def pred_hash(preds):
    h = hashlib.sha256()
    for p in preds:
        h.update(p['clause'].tobytes())
        h.update(p['fq'].tobytes())
        h.update(p['perm'].tobytes())
    return h.hexdigest()


def key_cis(items, M):
    out = {}
    for k, (n, d) in KEY.items():
        out[k] = ev.bootstrap(items, M, lambda S, n=n, d=d: ev.ratio(S, n, d))
    out['unknown_clause_f1'] = ev.bootstrap(items, M, lambda S: ev.f1(S, 'unk_tp', 'unk_fp', 'unk_fn')['f1'])
    return out


def slice_summaries(items, M):
    out = {}
    nc = np.array([len(it['c_type']) for it in items])
    nf = np.array([int((it['tok'][:, 0] == 0).sum()) for it in items])
    for name, lo, hi in BANDS_C:
        m = (nc >= lo) & (nc <= hi)
        if m.any():
            out[name] = ev.summarize(M[m])
    for name, lo, hi in BANDS_F:
        m = (nf >= lo) & (nf <= hi)
        if m.any():
            out[name] = ev.summarize(M[m])
    st = np.array([it['stage'] for it in items])
    out['fully_observed'] = ev.summarize(M[st != STAGES.index('uncertainty')])
    out['unknown_stage'] = ev.summarize(M[st == STAGES.index('uncertainty')])
    return out


def coherence(items, preds):
    """clause prediction vs the composition of the SAME model's fact-query prediction through the gold supporting-query pointer."""
    agree = n = fixable = wrong = 0
    for it, p in zip(items, preds):
        y, yp, sg = it['y_clause'], it['y_ptr'], it['y_sign']
        cp, fq = p['clause'].astype(int), p['fq'].astype(int)
        ok = (y >= 0) & (y != 3) & (yp >= 0)
        cs, ks = np.nonzero(ok)
        for c, k in zip(cs, ks):
            s = int(fq[yp[c, k]])
            if sg[c, k] and s in (0, 1):
                s = 1 - s
            n += 1
            agree += int(cp[c, k] == s)
            if cp[c, k] != y[c, k]:
                wrong += 1
                fixable += int(s == y[c, k])
    return {'entries': n, 'clause_fq_agreement': agree / max(n, 1), 'wrong_clauses': wrong, 'wrong_but_composition_right': fixable}


def cf_boot(R, keys, num, den, n=1000, seed=20261003):
    ci, di = ev.CF_COLS.index(num), ev.CF_COLS.index(den)
    rng = np.random.default_rng(seed)
    vals = []
    for _ in range(n):
        pick = rng.integers(0, len(R), len(R))
        d = R[pick, di].sum()
        if d > 0:
            vals.append(R[pick, ci].sum() / d)
    d = R[:, di].sum()
    return {'point': float(R[:, ci].sum() / d) if d > 0 else None, 'lo': float(np.percentile(vals, 2.5)) if vals else None, 'hi': float(np.percentile(vals, 97.5)) if vals else None}


def synth_sets(split_recs, cache=True):
    """Synthetic sets are a pure function of the roots and a fixed seed; the DEV set is cached so every model sees the identical synthetic items."""
    path = CACHE / 'synth-DEV.pkl'
    if split_recs is None:
        if path.exists():
            return pickle.load(open(path, 'rb'))
        split_recs = pickle.load(open(CACHE / 'roots-DEV.pkl', 'rb'))
    U = synth.usable(split_recs)
    swap, meta = synth.role_swap_items(U, per_root=3, seed=20261003)
    dele = synth.deletion_pairs(U, seed=20261003)
    dele_slot = synth.deletion_pairs(U, seed=20261004, drop_slot=True)
    out = {'swap': swap, 'swap_meta': meta, 'del': dele, 'del_slot': dele_slot}
    if cache and path.parent.exists() and split_recs is not None and len(split_recs) == 6900:
        pickle.dump(out, open(path, 'wb'), protocol=4)
    return out


def _deletion_block(model, pairs, device):
    pairs = pairs
    flat = [x for a, b, _ in pairs for x in (a, b)]
    pr2 = ev.predict(model, flat, device)
    M2 = ev.stack(flat, pr2)
    R, keys = ev.counterfactual(flat, pr2)
    kinds = np.array([atom[0] for _, _, atom in pairs])
    by_kind = {}
    for kd in sorted(set(kinds.tolist())):
        m = kinds == kd
        sub = ev.cf_summary(R[m], [k for k, mm in zip(keys, m) if mm])['all']
        by_kind[kd] = {'pairs': int(m.sum()), 'flip_recovered': sub['flip_recovered'], 'pair_exact': sub['pair_exact'], 'flip_detected_any': sub['flip_detected_any']}
    hist = {}
    for (a_, b_, atom), pa, pb in zip(pairs, pr2[0::2], pr2[1::2]):
        ya, yb, cb = a_['y_clause'].astype(int), b_['y_clause'].astype(int), pb['clause'].astype(int)
        ch = (ya >= 0) & (ya != yb)
        h = hist.setdefault(atom[0], {})
        for g_, p_ in zip(yb[ch], cb[ch]):
            h['gold_' + 'SVUN'[g_] + '_pred_' + 'SVUN'[p_]] = h.get('gold_' + 'SVUN'[g_] + '_pred_' + 'SVUN'[p_], 0) + 1
    return {'edited_pred_hist_gold_x_pred': hist, 'pairs': len(pairs), 'summary': ev.cf_summary(R, keys)['all'], 'orig_cand_exact': ev.ratio(M2[0::2], ['cand_exact_c'], ['cand_n']),
                            'edited_cand_exact': ev.ratio(M2[1::2], ['cand_exact_c'], ['cand_n']), 'by_deleted_predicate': by_kind,
                            'flip_recovered_ci': cf_boot(R, keys, 'changed_both_correct', 'changed_n'), 'pair_exact_ci': cf_boot(R, keys, 'pair_exact', 'pairs')}


def synthetic_eval(model, S, device):
    out = {}
    swap = S['swap']
    pr = ev.predict(model, swap, device)
    M = ev.stack(swap, pr)
    s = ev.summarize(M)
    by_swap, dom = {}, {'in_domain': [0, 0], 'undeclared_slot_unknown_gold': [0, 0]}
    for it, p, meta in zip(swap, pr, S['swap_meta']):
        y, c = it['y_clause'], p['clause']
        ok = ((c == y) | (y < 0)).all(1)
        for j, sw in enumerate(meta):
            unk = bool((y[j] == 2).any())
            key = f"{data.ACTION_TYPES[int(it['c_type'][j])]}:{sw[0]}<->{sw[1]}" + (' [UNKNOWN gold]' if unk else '')
            t = by_swap.setdefault(key, [0, 0])
            t[0] += int(ok[j])
            t[1] += 1
            d_ = dom['undeclared_slot_unknown_gold' if unk else 'in_domain']
            d_[0] += int(ok[j])
            d_[1] += 1
    out['role_swap'] = {'roots': len(swap), 'candidates': int(M[:, ev.COL['cand_n']].sum()), 'clause_acc': s['clause_acc'], 'cand_exact': s['cand_exact'],
                        'legality_acc': s['legality_acc'], 'per_type': ev.per_type(M), 'per_swap_cand_exact': {k: [v[0] / v[1], v[1]] for k, v in sorted(by_swap.items())},
                        'by_gold_domain': {k: {'cand_exact': (v[0] / v[1]) if v[1] else None, 'candidates': v[1]} for k, v in dom.items()},
                        'cand_exact_ci': ev.bootstrap(swap, M, lambda X: ev.ratio(X, ['cand_exact_c'], ['cand_n'])) if len(swap) else None}
    out['fact_deletion'] = _deletion_block(model, S['del'], device)
    out['fact_and_slot_deletion'] = _deletion_block(model, S['del_slot'], device)
    return out


def eval_run(name, dry=False, device='cuda'):
    t0 = time.time()
    model, cfg, run = load_run(name, device)
    if dry:
        items = data.tensorize('TRAIN')
        val = split_families(items)
        items = [it for it in items if (it['stage'], it['family']) in val]
        recs = None
    else:
        items = data.tensorize('DEV')
    res = {'run': name, 'split': 'TRAIN-val(dry)' if dry else 'DEV', 'arch': cfg['args']['arch'], 'cfg': cfg['cfg'], 'params': cfg['params'],
           'train_stages': cfg['train_stages'], 'steps': cfg['args']['steps'], 'seed': cfg['args']['seed'], 'curriculum': cfg['args']['curriculum'],
           'checkpoint_sha256': sha(run / 'model.pt')}
    preds = ev.predict(model, items, device)
    res['pred_sha256'] = pred_hash(preds)
    M = ev.stack(items, preds)
    res['summary'] = ev.summarize(M)
    res['ci'] = key_cis(items, M)
    res['by_stage'] = ev.by_stage(items, M)
    res['per_clause'] = ev.per_clause(M)
    res['per_type'] = ev.per_type(M)
    res['slices'] = slice_summaries(items, M)
    st = np.array([it['stage'] for it in items])
    small, big = st <= 7, st >= 8
    res['size_groups'] = {'stages_0_7': ev.summarize(M[small]), 'stages_8_9': ev.summarize(M[big])}
    R, keys = ev.counterfactual(items, preds)
    res['counterfactual'] = ev.cf_summary(R, keys)
    res['counterfactual_ci'] = {'flip_recovered': cf_boot(R, keys, 'changed_both_correct', 'changed_n'), 'pair_exact': cf_boot(R, keys, 'pair_exact', 'pairs'),
                                'unrelated_stable_correct': cf_boot(R, keys, 'stable_both_correct', 'stable_n')}
    res['coherence'] = coherence(items, preds)
    p2 = ev.predict(model, items, device, id_seed=ev.EVAL_SEED + 1)
    flips = tot = fqf = fqt = 0
    for it, a, b in zip(items, preds, p2):
        v = it['y_clause'] >= 0
        flips += int(((a['clause'] != b['clause']) & v).sum())
        tot += int(v.sum())
        fqf += int((a['fq'] != b['fq']).sum())
        fqt += len(a['fq'])
    res['id_invariance'] = {'clause_flip_rate': flips / tot, 'fq_flip_rate': fqf / fqt}
    if res['arch'] in ('recurrent', 'recurrent_cond'):
        depth = {}
        for r in range(1, 9):
            pr = ev.predict(model, items, device, rounds=r)
            Mr = ev.stack(items, pr)
            s = ev.summarize(Mr)
            depth[str(r)] = {'clause_acc': s['clause_acc'], 'cand_exact': s['cand_exact'], 'root_exact_all': s['root_exact_all'], 'fq_acc': s['fq_acc'],
                             'gate_clause_acc': ev.per_clause(Mr)['MOVE:positive:STATE:0'],
                             'stage_cand_exact': {k: v['cand_exact'] for k, v in ev.by_stage(items, Mr).items()}}
        res['depth_scaling'] = depth
    if not dry:
        res['synthetic'] = synthetic_eval(model, synth_sets(None), device)
    else:
        recs = pickle.load(open(CACHE / 'roots-TRAIN.pkl', 'rb'))
        val_keys = split_families(data.tensorize('TRAIN'))
        rv = [r for r in recs if (STAGES.index(r['stage']), r['family']) in val_keys][:600]
        res['synthetic'] = synthetic_eval(model, synth_sets(rv, cache=False), device)
    res['eval_seconds'] = time.time() - t0
    return res


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--run', required=True)
    ap.add_argument('--dry', action='store_true')
    ap.add_argument('--verify', action='store_true')
    a = ap.parse_args()
    d = OUT / ('dry' if a.dry else 'results')
    if a.verify:
        sealed = read(d / f'DEV-{a.run}.json')
        again = eval_run(a.run, a.dry)
        same_pred = again['pred_sha256'] == sealed['pred_sha256']
        same_key = all(abs(again['summary'][k] - sealed['summary'][k]) < 1e-12 for k in ('clause_acc', 'cand_exact', 'root_exact_all', 'fq_acc'))
        receipt(d / f'REPLAY-{a.run}.json', {'run': a.run, 'status': 'PASS' if same_pred and same_key else 'FAIL', 'pred_sha256_equal': same_pred, 'key_metrics_equal': same_key})
        print('REPLAY', a.run, 'PASS' if same_pred and same_key else 'FAIL')
        sys.exit(0 if same_pred and same_key else 1)
    res = eval_run(a.run, a.dry)
    receipt(d / f'DEV-{a.run}.json', res)
    s = res['summary']
    print(a.run, res['split'], f"clause {s['clause_acc']:.4f} cand {s['cand_exact']:.4f} root_all {s['root_exact_all']:.4f} unkF1 {s['unknown_clause']['f1']} {res['eval_seconds']:.0f}s")


if __name__ == '__main__':
    main()
