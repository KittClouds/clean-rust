"""Representation reuse, latency, memory and candidate scaling (specification section 5e).  python -B bench.py --runs ruler,graph,...

For one fixed DEV root with 83 candidates: forward latency / peak GPU memory with the SAME world and C = 1, 4, 16, 64, 83 candidates (world encoded once, all
candidates scored) versus re-running the model once per candidate (batch of C single-candidate copies). Reuse exactness: candidate logits when scored inside the full
set versus scored alone, on 200 DEV roots (max abs difference)."""
import argparse
import time

import numpy as np
import torch

import data
from common import OUT, receipt
from core import make_ids
from dev_eval import load_run

CS = [1, 4, 16, 64, 83]


def restrict(item, C):
    it = dict(item)
    n = len(item['c_type'])
    idx = np.arange(C) % n
    for k in ['c_type', 'c_role', 'c_ent', 'y_clause', 'y_perm', 'y_ptr', 'y_sign']:
        it[k] = item[k][idx]
    return it


def timed(model, b, ids, reps=8):
    with torch.no_grad():
        for _ in range(3):
            model(b, ids)
        cuda = next(model.parameters()).is_cuda
        if cuda:
            torch.cuda.synchronize()
            torch.cuda.reset_peak_memory_stats()
        t = time.perf_counter()
        for _ in range(reps):
            model(b, ids)
        if cuda:
            torch.cuda.synchronize()
        return (time.perf_counter() - t) / reps * 1000, (torch.cuda.max_memory_allocated() / 2 ** 20 if cuda else 0.0)


def bench(name, device='cuda'):
    model, cfg, _ = load_run(name, device)
    if device == 'cpu':
        torch.set_num_threads(4)
    items = data.tensorize('DEV')
    big = max(items, key=lambda it: (len(it['c_type']), len(it['tok'])))
    out = {'run': name, 'arch': cfg['args']['arch'], 'params': cfg['params'], 'world': {'candidates': len(big['c_type']), 'tokens': len(big['tok']),
                                                                                         'entities': big['n_ent'], 'queries': len(big['y_q'])}, 'scaling': {}}
    gen = torch.Generator().manual_seed(0)
    for C in CS:
        it = restrict(big, C)
        b = data.collate([it], device)
        ids = make_ids(b, gen, device)
        t_set, m_set = timed(model, b, ids)
        copies = [restrict(big, 1) for _ in range(C)]
        # per-candidate: C copies each holding a different single candidate
        copies = []
        for c in range(C):
            one = dict(big)
            n = len(big['c_type'])
            for k in ['c_type', 'c_role', 'c_ent', 'y_clause', 'y_perm', 'y_ptr', 'y_sign']:
                one[k] = big[k][[c % n]]
            copies.append(one)
        b2 = data.collate(copies, device)
        ids2 = make_ids(b2, gen, device)
        try:
            t_per, m_per = timed(model, b2, ids2, reps=4)
        except torch.cuda.OutOfMemoryError:
            t_per, m_per = None, None
            torch.cuda.empty_cache()
        out['scaling'][str(C)] = {'encode_once_ms': t_set, 'encode_once_peak_mb': m_set, 'per_candidate_ms': t_per, 'per_candidate_peak_mb': m_per,
                                  'reuse_speedup': (t_per / t_set) if t_per else None}
    # reuse exactness
    diffs = []
    sub = [it for it in items if 4 <= len(it['c_type']) <= 20][:200:4]
    for it in sub:
        b = data.collate([it], device)
        ids = make_ids(b, torch.Generator().manual_seed(11), device)
        with torch.no_grad():
            full = model(b, ids)['clause']
            for c in range(min(3, len(it['c_type']))):
                one = dict(it)
                for k in ['c_type', 'c_role', 'c_ent', 'y_clause', 'y_perm', 'y_ptr', 'y_sign']:
                    one[k] = it[k][[c]]
                bo = data.collate([one], device)
                part = model(bo, ids)['clause']
                m = it['y_clause'][c] >= 0
                if not m.any():
                    continue
                diffs.append((full[0, c][torch.as_tensor(m, device=device)] - part[0, 0][torch.as_tensor(m, device=device)]).abs().max().item())
    out['reuse_max_abs_logit_diff'] = float(max(diffs)) if diffs else None
    out['reuse_mean_abs_logit_diff'] = float(np.mean(diffs)) if diffs else None
    return out


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--runs', required=True)
    ap.add_argument('--out', default='BENCH.json')
    ap.add_argument('--device', default='cuda')
    a = ap.parse_args()
    res = {r: bench(r, a.device) for r in a.runs.split(',')}
    receipt(OUT / 'results' / a.out, res)
    for r, v in res.items():
        s = v['scaling']
        print(r, 'params', v['params'], '83c encode-once %.1f ms / per-candidate %s ms, peak %.0f MB' % (s['83']['encode_once_ms'], s['83']['per_candidate_ms'] and round(s['83']['per_candidate_ms'], 1), s['83']['encode_once_peak_mb']))


if __name__ == '__main__':
    main()
