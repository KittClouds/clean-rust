"""Primary scoring: initialisation + epoch-12 checkpoints of both arms, CPU / FP32 / deterministic, eligible TRAIN and DEV roots.

These CPU numbers are THE scored numbers (per-epoch GPU numbers in trajectory.json are monitoring records). The per-root vectors are
saved (they are all the bootstrap needs); replay re-derives everything from the checkpoints in a fresh process. Also records inference
latency of the full pairwise tournament for one root.
"""
import argparse
import statistics
import time

import torch

from common import ALL_ARMS, OUT, receipt, run_dir, sha
import data as dd
import tournament as TN
from model import build
from train import configure, eligible_subset

EPOCHS_SCORED = (0, 12)


def load_model(arm, epoch, seed, root=None):
    model = build(arm, seed)
    state = torch.load((root or run_dir(seed) / 'arms') / arm / 'checkpoints' / f'{arm}-epoch{epoch:02d}.pt', weights_only=True)
    model.load_state_dict(state['state_dict'])
    return model.eval()


def load_eval_sets():
    return {'TRAIN': eligible_subset(dd.load_split('TRAIN')), 'DEV': eligible_subset(dd.load_split('DEV'))}


def latency(model, D, stats, width, reps=15, device='cpu'):
    """Seconds to compute the full relation matrix + both tournament scores for ONE root with about ``width`` candidates."""
    n = D['N']
    r = int((n - width).abs().argmin())
    Dd = {k: (v.to(device) if isinstance(v, torch.Tensor) else v) for k, v in D.items()}
    st = {k: v.to(device) for k, v in stats.items()}
    m = model.to(device)
    times = []
    with torch.no_grad():
        for rep in range(reps + 3):
            x, mask, _ = dd.tokens(Dd, torch.tensor([r]).to(device), st)
            if device == 'cuda':
                torch.cuda.synchronize()
            t0 = time.perf_counter()
            R = m.relation_matrix(x)
            TN.tournament_scores(R, mask)
            if device == 'cuda':
                torch.cuda.synchronize()
            times.append(time.perf_counter() - t0)
    return {'candidates': int(n[r]), 'median_ms': 1000 * statistics.median(times[3:]), 'device': device}


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--seed', type=int, default=0)
    a = ap.parse_args()
    configure()
    torch.set_num_threads(4)
    stats = torch.load(OUT / 'standardizer.pt')
    data = load_eval_sets()
    rd = run_dir(a.seed)
    (rd / 'scores').mkdir(exist_ok=True)
    (rd / 'metrics').mkdir(exist_ok=True)
    timings, lat = {}, {}
    for arm in ALL_ARMS:
        for epoch in EPOCHS_SCORED:
            model = load_model(arm, epoch, a.seed)
            for split, D in data.items():
                t0 = time.perf_counter()
                m, vec = TN.evaluate(model, D, stats, chunk=4)
                seconds = time.perf_counter() - t0
                tag = f'{arm}-epoch{epoch:02d}-{split}'
                path = rd / 'scores' / f'{tag}.pt'
                torch.save(vec, path)
                receipt(rd / 'metrics' / f'{tag}.json', {'arm': arm, 'epoch': epoch, 'split': split, 'seed': a.seed, 'roots': D['R'], 'device': 'cpu-fp32',
                                                         'vectors_sha256': sha(path), 'metrics': m})
                timings[tag] = seconds
                print('scored', tag, f'{seconds:.1f}s top1', round(m['ranking']['unrestricted']['all']['selected']['top1'], 4), flush=True)
        model = load_model(arm, 12, a.seed)
        lat[arm] = {f'width_{w}': {'cpu': latency(model, data['DEV'], stats, w),
                                   **({'cuda': latency(load_model(arm, 12, a.seed), data['DEV'], stats, w, device='cuda')} if torch.cuda.is_available() else {})}
                    for w in (60, 150)}
    receipt(rd / 'scoring-cost.json', {'cpu_scoring_seconds': timings, 'threads': 4, 'single_root_tournament_latency': lat})


if __name__ == '__main__':
    main()
