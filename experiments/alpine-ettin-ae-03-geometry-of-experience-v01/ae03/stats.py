"""Grouped paired bootstrap (2000 replicates, fixed seed, precommitted)."""
from __future__ import annotations

import numpy as np

REPS = 2000


def ci(values, stat=np.mean, seed=7):
    v = np.asarray(values, dtype=np.float64)
    rng = np.random.default_rng(seed)
    idx = rng.integers(0, len(v), (REPS, len(v)))
    boot = v[idx].mean(1) if stat is np.mean else np.array([stat(v[i]) for i in idx])
    return {"estimate": float(stat(v)), "lo": float(np.quantile(boot, 0.025)), "hi": float(np.quantile(boot, 0.975)), "n": int(len(v))}


def paired_ratio_saving(treatment, control, seed=7):
    """1 - mean(treatment)/mean(control), resampling tasks together."""
    t, c = np.asarray(treatment, float), np.asarray(control, float)
    rng = np.random.default_rng(seed)
    idx = rng.integers(0, len(t), (REPS, len(t)))
    boot = 1 - t[idx].mean(1) / c[idx].mean(1)
    return {"saving": float(1 - t.mean() / c.mean()), "lo": float(np.quantile(boot, 0.025)), "hi": float(np.quantile(boot, 0.975))}
