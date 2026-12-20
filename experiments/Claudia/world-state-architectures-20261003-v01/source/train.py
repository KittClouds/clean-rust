"""Train one architecture on BANK-v3-expanded TRAIN (family-disjoint TRAIN-val held out; DEV is NOT touched here).

  python train.py --arch ruler --name ruler-v1 --steps 8000 [--curriculum staged|flat] [--cfg '{"d":128}'] [--lr 1e-3] [--seed 0]

Writes OUT/runs/<name>/{config.json, curve.json, val-final.json, model.pt, TRAIN-LOG.txt}.  No checkpoint selection: the final step is the model."""
import argparse
import json
import queue
import threading
import time

import numpy as np
import torch

import archs
import data
import evaluate as ev
from common import OUT, STAGES, receipt
from core import count_params, loss_fn, make_ids

GROUPS = {'grounding': [0], 'single': [1], 'multi': [2, 3, 4, 5], 'unknown': [7], 'integ': [6, 8, 9]}
GROUP_ORDER = ['grounding', 'single', 'multi', 'unknown', 'integ']
PHASE_FRAC = [0.10, 0.12, 0.18, 0.15, 0.45]
N_FAMILIES_STAGE = {0: 2000, 1: 2000, 2: 2000, 3: 2000, 4: 2000, 5: 2000, 6: 2000, 7: 2000, 8: 2000, 9: 3000}


def split_families(items, frac=0.1):
    """Deterministic family-disjoint TRAIN-fit / TRAIN-val split, stratified by stage (every 10th family in sorted order is validation)."""
    fams = sorted({(it['stage'], it['family']) for it in items})
    by = {}
    for s, f in fams:
        by.setdefault(s, []).append(f)
    val = set()
    for s, fl in by.items():
        for j, f in enumerate(sorted(fl)):
            if j % round(1 / frac) == 0:
                val.add((s, f))
    return val


def stage_weights(curriculum, step, total):
    if curriculum == 'flat':
        return {s: float(N_FAMILIES_STAGE[s]) for s in range(10)}
    frac = step / total
    edge, k = 0.0, 0
    for k, p in enumerate(PHASE_FRAC):
        edge += p
        if frac < edge:
            break
    w = {}
    if k == len(GROUP_ORDER) - 1:
        return {s: float(N_FAMILIES_STAGE[s]) for s in range(10)}                       # final phase: family-uniform over everything
    new = GROUPS[GROUP_ORDER[k]]
    old = [s for g in GROUP_ORDER[:k] for s in GROUPS[g]]
    for s in new:
        w[s] = 0.5 / len(new) if old else 1.0 / len(new)
    for s in old:
        w[s] = 0.5 / len(old)                                                           # rehearsal of earlier stages
    return w


def prefetch(sampler, curriculum, total, n_fam, steps, q, allowed=frozenset(range(10))):
    for step in range(steps):
        w = {s: v for s, v in stage_weights(curriculum, step, total).items() if s in allowed}
        idx = sampler.draw(w, n_fam)
        q.put(data.collate([sampler.items[k] for k in idx], 'cpu'))
    q.put(None)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--arch', required=True)
    ap.add_argument('--name', required=True)
    ap.add_argument('--steps', type=int, default=8000)
    ap.add_argument('--families', type=int, default=16)
    ap.add_argument('--curriculum', default='staged')
    ap.add_argument('--cfg', default='{}')
    ap.add_argument('--lr', type=float, default=1e-3)
    ap.add_argument('--warmup', type=int, default=400)
    ap.add_argument('--seed', type=int, default=0)
    ap.add_argument('--eval_every', type=int, default=1000)
    ap.add_argument('--w_fq', type=float, default=0.5)
    ap.add_argument('--unk_weight', type=float, default=1.0)
    ap.add_argument('--train_stages', default='')
    ap.add_argument('--device', default='cuda')
    a = ap.parse_args()
    run = OUT / 'runs' / a.name
    run.mkdir(parents=True, exist_ok=False)
    torch.manual_seed(a.seed)
    torch.backends.cuda.matmul.allow_tf32 = True
    cfg = json.loads(a.cfg)
    model = archs.ARCHS[a.arch](**cfg).to(a.device)
    n_par = count_params(model)
    items = data.tensorize('TRAIN')
    val_f = split_families(items)
    fit_idx = [k for k, it in enumerate(items) if (it['stage'], it['family']) not in val_f]
    val_items = [it for it in items if (it['stage'], it['family']) in val_f]
    fit_items = [items[k] for k in fit_idx]
    allowed = {int(x) for x in a.train_stages.split(',')} if a.train_stages else set(range(10))
    receipt(run / 'config.json', {'train_stages': sorted(allowed), 'args': vars(a), 'cfg': cfg, 'params': n_par, 'fit_roots': len(fit_items), 'val_roots': len(val_items),
                                  'val_families': len(val_f), 'phase_frac': PHASE_FRAC, 'groups': GROUPS})
    sampler = data.FamilySampler(fit_items, seed=a.seed)
    opt = torch.optim.AdamW(model.parameters(), lr=a.lr, weight_decay=0.01)
    sched = lambda s: min(1.0, (s + 1) / a.warmup) * (0.05 + 0.95 * 0.5 * (1 + np.cos(np.pi * min(1.0, s / a.steps))))
    q = queue.Queue(maxsize=8)
    th = threading.Thread(target=prefetch, args=(sampler, a.curriculum, a.steps, a.families, a.steps, q, allowed), daemon=True)
    th.start()
    gen = torch.Generator().manual_seed(a.seed + 17)
    cw = torch.tensor([1.0, 1.0, a.unk_weight, 1.0], device=a.device)
    curve, t0, step = [], time.time(), 0
    log = open(run / 'TRAIN-LOG.txt', 'w')
    val_sub = val_items[::3]                                                                 # curve checks on a third of TRAIN-val; final uses all
    run_loss = {}
    while True:
        b = q.get()
        if b is None:
            break
        b = {k: v.to(a.device, non_blocking=True) for k, v in b.items()}
        model.train()
        for g_ in opt.param_groups:
            g_['lr'] = a.lr * sched(step)
        out = model(b, make_ids(b, gen, a.device))
        loss, parts = loss_fn(out, b, w_fq=a.w_fq, class_weight=cw)
        opt.zero_grad(set_to_none=True)
        loss.backward()
        torch.nn.utils.clip_grad_norm_(model.parameters(), 1.0)
        opt.step()
        step += 1
        for k, v in parts.items():
            run_loss[k] = run_loss.get(k, 0) + v
        if step % 100 == 0 or step == a.steps:
            msg = f'step {step} loss {loss.item():.4f} ' + ' '.join(f'{k} {v / 100:.4f}' for k, v in run_loss.items()) + f' lr {a.lr * sched(step):.2e} t {time.time() - t0:.0f}s'
            print(msg, flush=True)
            log.write(msg + '\n')
            log.flush()
            run_loss = {}
        if step % a.eval_every == 0 or step == a.steps:
            preds = ev.predict(model, val_sub, a.device)
            M = ev.stack(val_sub, preds)
            s = ev.summarize(M)
            curve.append({'step': step, 'time_s': time.time() - t0, 'val': s, 'val_by_stage': ev.by_stage(val_sub, M)})
            msg = f'  VAL step {step}: clause {s["clause_acc"]:.4f} cand_exact {s["cand_exact"]:.4f} root_exact {s["root_exact_all"]:.4f} fq {s["fq_acc"]:.4f} unkF1 {s["unknown_clause"]["f1"]}'
            print(msg, flush=True)
            log.write(msg + '\n')
            log.flush()
    th.join()
    preds = ev.predict(model, val_items, a.device)
    M = ev.stack(val_items, preds)
    rec = {'val_summary': ev.summarize(M), 'val_by_stage': ev.by_stage(val_items, M), 'per_clause': ev.per_clause(M), 'per_type': ev.per_type(M)}
    R, keys = ev.counterfactual(val_items, preds)
    rec['val_counterfactual'] = ev.cf_summary(R, keys)
    receipt(run / 'val-final.json', rec)
    receipt(run / 'curve.json', curve)
    torch.save(model.state_dict(), run / 'model.pt')
    print('DONE', a.name, 'params', n_par, 'time', round(time.time() - t0), 's')


if __name__ == '__main__':
    main()
