"""Train the two matched pairwise arms (unary Bradley-Terry control, antisymmetric Relation Network).

Fixed contract (frozen in SPECIFICATION.json before any DEV scoring): seed S (0 primary), 12 epochs, AdamW lr 3e-4, weight decay 0.01,
grad clip 1.0, cosine to 0 per step (no warmup), root batch 32, FP32. Training population = the endpoint-eligible TRAIN roots (1,333).
Both arms use: the same candidate-projection initial weights, the same root order, the SAME pair tables (a pure function of
(seed, epoch, root); see pairs.py), the same stratified pair loss and optimizer schedule. Epoch 12 is the scored endpoint; every epoch is
recorded (checkpoint + DEV/TRAIN monitoring) and none is used for selection.
"""
import argparse
import hashlib
import json
import math
import time

import torch

from common import ALL_ARMS, OUT, receipt, run_dir, sha
import data as dd
import pairs as P
import tournament as TN
from model import build, count_params

EPOCHS, LR, WD, CLIP, BATCH = 12, 3e-4, 0.01, 1.0, 32


def configure():
    torch.use_deterministic_algorithms(True)
    torch.backends.cudnn.deterministic = True
    torch.backends.cudnn.benchmark = False
    torch.set_float32_matmul_precision('highest')


def eligible_subset(D):
    return dd.subset(D, D['targets']['selected_eligible'].nonzero().flatten())


def to_dev(D, dev='cuda'):
    return {k: (v.to(dev) if isinstance(v, torch.Tensor) else v) for k, v in D.items()}


def tensor_hash(params):
    h = torch.cat([p.detach().flatten().cpu() for p in params])
    return hashlib.sha256(h.numpy().tobytes()).hexdigest()


def run_arm(arm, seed, Dtr, Ddev, Dtr_cpu, Ddev_cpu, pools, stats, out, epochs=EPOCHS, monitor_every=1, lr_peak=None):
    configure()
    dev = 'cuda'
    lr_peak = LR if lr_peak is None else lr_peak
    out.mkdir(parents=True, exist_ok=False)
    (out / 'checkpoints').mkdir()
    model = build(arm, seed).to(dev)
    proj_hash = tensor_hash(model.proj.parameters())
    opt = torch.optim.AdamW(model.parameters(), lr=lr_peak, weight_decay=WD)
    R = Dtr['R']
    steps_per_epoch = math.ceil(R / BATCH)
    total = steps_per_epoch * epochs
    traj, hashes = [], {}

    def record(epoch, train_loss):
        t0 = time.perf_counter()
        path = out / 'checkpoints' / f'{arm}-epoch{epoch:02d}.pt'
        torch.save({'state_dict': {k: v.cpu() for k, v in model.state_dict().items()}, 'epoch': epoch, 'arm': arm}, path)
        hashes[path.name] = sha(path)
        row = {'epoch': epoch, 'train_loss': train_loss,
               'DEV_monitor': TN.compact(TN.evaluate(model, Ddev_cpu, stats, Ddev, chunk=8)[0]),
               'TRAIN_monitor': TN.compact(TN.evaluate(model, Dtr_cpu, stats, Dtr, chunk=8)[0])}
        traj.append(row)
        d, t = row['DEV_monitor'], row['TRAIN_monitor']
        print(f'[{arm}] epoch {epoch:2d} DEV top1={d["selected_top1"]:.4f} gt-top1={d["gold_type_top1"]:.4f} S1={d["S1"]:.3f} S2={d["S2"]:.3f} S3={d["S3"]:.3f} '
              f'| TRAIN top1={t["selected_top1"]:.4f} S1={t["S1"]:.3f} S3={t["S3"]:.3f} cyc={t["cyclic_fraction"]:.3f}'
              + (f' | loss={train_loss["total"]:.4f}' if train_loss else ''), flush=True)
        return time.perf_counter() - t0

    torch.cuda.reset_peak_memory_stats()
    started = time.perf_counter()
    monitor_seconds = record(0, None)
    step = 0
    for epoch in range(1, epochs + 1):
        model.train()
        tables = P.epoch_tables(pools, seed, epoch)                      # identical for both arms
        order = torch.randperm(R, generator=torch.Generator().manual_seed(seed * 1000 + epoch))
        agg = {'total': 0.0, **{s: 0.0 for s in P.STRATA}}
        nb = 0
        for i in range(0, R, BATCH):
            idx = order[i:i + BATCH]
            x, mask, lab = dd.tokens(Dtr, idx.to(dev), stats)
            b, w, l, s = (v.to(dev) for v in P.assemble(tables, idx))
            lr = 0.5 * lr_peak * (1 + math.cos(math.pi * step / total))
            for gp in opt.param_groups:
                gp['lr'] = lr
            logits = model.pair_logits(x, b, w, l)
            loss, parts, counts = P.stratified_pair_loss(logits, b, s, len(idx))
            opt.zero_grad(set_to_none=True)
            loss.backward()
            torch.nn.utils.clip_grad_norm_(model.parameters(), CLIP)
            opt.step()
            step += 1
            nb += 1
            agg['total'] += float(loss.detach())
            for k in P.STRATA:
                agg[k] += float(parts[k])
        if epoch % monitor_every == 0 or epoch == epochs:
            monitor_seconds += record(epoch, {k: v / nb for k, v in agg.items()})
    seconds = time.perf_counter() - started
    cost = {'arm': arm, 'seed': seed, 'parameters': count_params(model), 'epochs': epochs, 'steps': step, 'projection_initial_weights_sha256': proj_hash,
            'train_seconds_including_monitoring': seconds, 'monitoring_seconds': monitor_seconds, 'pure_training_seconds': seconds - monitor_seconds,
            'peak_cuda_memory_bytes': torch.cuda.max_memory_allocated(), 'device': torch.cuda.get_device_name(0), 'batch_roots': BATCH,
            'steps_per_epoch': steps_per_epoch, 'lr_peak': lr_peak}
    receipt(out / 'trajectory.json', {'arm': arm, 'trajectory': traj, 'selection_used': False})
    receipt(out / 'cost.json', cost)
    receipt(out / 'checkpoint-hashes.json', hashes)
    return cost


def load_everything():
    full_tr = dd.load_split('TRAIN')
    sp = OUT / 'standardizer.pt'
    if sp.exists():
        stats = torch.load(sp)
    else:
        stats = dd.fit_standardizer(full_tr)                     # TRAIN-only, all 12,000 roots
        torch.save(stats, sp)
        receipt(OUT / 'standardizer.json', {'sha256': sha(sp), 'fit': 'TRAIN valid candidates only (12,000 roots)', 'dims': {k: len(v) for k, v in stats.items()}})
    Dtr_cpu = eligible_subset(full_tr)
    Ddev_cpu = eligible_subset(dd.load_split('DEV'))
    return Dtr_cpu, Ddev_cpu, stats


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--seed', type=int, default=0)
    ap.add_argument('--arms', nargs='+', default=list(ALL_ARMS))
    a = ap.parse_args()
    configure()
    Dtr_cpu, Ddev_cpu, stats = load_everything()
    stats = {k: v.to('cuda') for k, v in stats.items()}
    Dtr, Ddev = to_dev(Dtr_cpu), to_dev(Ddev_cpu)
    pools = P.root_pools(Dtr_cpu)
    print(f'training roots {Dtr_cpu["R"]} (eligible TRAIN); DEV eligible roots {Ddev_cpu["R"]}', flush=True)
    root = run_dir(a.seed) / 'arms'
    costs = {}
    for arm in a.arms:
        costs[arm] = run_arm(arm, a.seed, Dtr, Ddev, Dtr_cpu, Ddev_cpu, pools, stats, root / arm)
    print(json.dumps({k: {x: v[x] for x in ('parameters', 'pure_training_seconds', 'projection_initial_weights_sha256')} for k, v in costs.items()}, indent=1))
    assert len({v['projection_initial_weights_sha256'] for v in costs.values()}) == 1 or len(a.arms) == 1, 'arms must share the initial candidate projection'


if __name__ == '__main__':
    main()
