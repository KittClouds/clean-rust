"""Shared helpers for FF-LFM3-03, reusing FF-LFM3-00 extractor and FF-LFM3-02/01/00 modules read-only."""
import sys
from pathlib import Path

import numpy as np

HERE = Path(__file__).resolve().parent
FF00_DIR = HERE.parent / "ff-lfm3-00"
FF01_DIR = HERE.parent / "ff-lfm3-01"
FF02_DIR = HERE.parent / "ff-lfm3-02"
ARTIFACTS_DIR = HERE / "artifacts"

for p in (str(FF02_DIR), str(FF01_DIR), str(FF00_DIR)):
    if p not in sys.path:
        sys.path.append(p)

from common import (  # noqa: E402
    canonical_json,
    classification_metrics,
    eval_linear_probe,
    fit_linear_probe,
    read_json,
    sha256_bytes,
    stable_seed,
    write_json,
)
from common01 import unknown_precision_recall  # noqa: E402
from extractor import CHECKPOINT_NAMES, LFM3Extractor  # noqa: E402


def ensure_03_dirs():
    ARTIFACTS_DIR.mkdir(parents=True, exist_ok=True)


def paired_family_bootstrap(vec_a: list[int], vec_b: list[int], seed: int = 20261117, n_boot: int = 10000) -> dict:
    """Paired family-level difference (A - B), discordance counts, and 95% bootstrap CI."""
    a = np.asarray(vec_a, dtype=np.int64)
    b = np.asarray(vec_b, dtype=np.int64)
    assert len(a) == len(b) and len(a) > 0
    diff = a - b
    a_only = int(np.sum((a == 1) & (b == 0)))
    b_only = int(np.sum((a == 0) & (b == 1)))
    both_ok = int(np.sum((a == 1) & (b == 1)))
    both_fail = int(np.sum((a == 0) & (b == 0)))
    rng = np.random.default_rng(seed)
    idx = rng.integers(0, len(a), size=(n_boot, len(a)))
    boot = diff[idx].mean(axis=1)
    return {
        "n_families": int(len(a)),
        "a_pass": int(a.sum()),
        "b_pass": int(b.sum()),
        "diff_prop": float(diff.mean()),
        "ci95_diff": [float(np.quantile(boot, 0.025)), float(np.quantile(boot, 0.975))],
        "a_only": a_only,
        "b_only": b_only,
        "both_ok": both_ok,
        "both_fail": both_fail,
    }
