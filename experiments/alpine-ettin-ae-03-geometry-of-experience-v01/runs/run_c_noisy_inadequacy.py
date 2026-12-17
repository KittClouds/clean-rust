"""AE-03C: recognising an inadequate family when noise keeps every hypothesis alive.

Statistic: minus the log marginal likelihood per observation. The threshold is
the 99th percentile on in-family dev streams, then frozen.
"""
from __future__ import annotations

import sys
from pathlib import Path

import numpy as np

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))
from ae03 import core  # noqa: E402

EPS, K = 0.1, 3
X = core.all_inputs(3, K)
FULL = core.table_from_maps(core.all_maps(3), X)
SYM = np.array([0, 2, 3, 1])
GENERATORS = {
    "value_modifying": lambda x, t: SYM[x],
    "content_guard": lambda x, t: x[[1, 0, 2]] if x[0] == 0 else x[[2, 1, 0]],
    "stateful_alternating": lambda x, t: x[[1, 0, 2]] if t % 2 == 0 else x[[0, 2, 1]],
}


def surprise(gen, length, rng, a_inside=None):
    lp = np.zeros(len(FULL))
    for t in range(length):
        x = X[rng.integers(len(X))]
        y = np.asarray(core.apply_map(a_inside, x) if gen is None else gen(x, t))
        y = np.where(rng.random(3) < EPS, (y + rng.integers(1, K + 1, 3)) % (K + 1), y)
        lp += core.log_lik_values(FULL[:, core.input_index(x, K)], y, np.ones(3, bool), EPS, K)
    top = lp.max()
    return -(top + np.log(np.exp(lp - top).mean())) / length


def main():
    out, rows = {}, []
    for length in (4, 8, 16, 32):
        rng = np.random.default_rng(2000 + length)
        dev = [surprise(None, length, rng, core.all_maps(3)[rng.integers(64)]) for _ in range(2000)]
        threshold = float(np.quantile(dev, 0.99))
        rng = np.random.default_rng(4000 + length)
        inside = [surprise(None, length, rng, core.all_maps(3)[rng.integers(64)]) for _ in range(1000)]
        cell = {"threshold": threshold, "false_rejection_in_family": float(np.mean(np.array(inside) > threshold))}
        for name, gen in GENERATORS.items():
            s = [surprise(gen, length, rng) for _ in range(1000)]
            cell[name] = float(np.mean(np.array(s) > threshold))
            rows += [{"generator": name, "length": length, "task": i, "surprise": v} for i, v in enumerate(s)]
        out[f"obs={length}"] = cell
        print(length, cell)
    core.save_json("c_noisy_inadequacy_summary.json", out)
    core.save_raw("c_noisy_inadequacy_rows.jsonl", rows)


if __name__ == "__main__":
    main()
