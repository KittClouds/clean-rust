"""Subprocess Worker for C12-07 Multi-Generation Foreign-Universe Continuity (Life 1 -> Life 2 -> Life 3)."""

from __future__ import annotations

import argparse
import json
import math
import os
import sys
import tracemalloc
from pathlib import Path

import numpy as np

ROOT = Path(__file__).resolve().parent.parent
if strROOT := str(ROOT):
    if strROOT not in sys.path:
        sys.path.insert(0, strROOT)

from substrates.vesper.v4_experimental.palimpsest00 import PalimpsestArchive
from substrates.vesper.v4_experimental.somnium00 import BinaryCTW


def gen_logistic_symbolic(n: int, seed: int, r: float = 3.92) -> np.ndarray:
    """Foreign external-style stream: chaotic logistic map symbolic dynamics + 2% readout jitter."""
    rng = np.random.Generator(np.random.PCG64(seed))
    x = float(rng.uniform(0.2, 0.8))
    out = np.zeros(n, dtype=np.uint8)
    for t in range(n):
        x = r * x * (1.0 - x)
        noisy_x = x + float(rng.normal(0.0, 0.02))
        out[t] = 1 if noisy_x >= 0.5 else 0
    return out


def run_gen(gen_id: int, in_archive: str, out_archive: str, seed: int) -> None:
    tracemalloc.start()
    pid = os.getpid()
    parent_sha = None
    if in_archive:
        arch, meta = PalimpsestArchive.load(Path(in_archive))
        ctw = BinaryCTW.from_compact_dict(arch.pruned_ctw)
        parent_sha = meta["file_sha256"]
    else:
        ctw = BinaryCTW(depth=6)

    y = gen_logistic_symbolic(2000, seed=seed + gen_id * 100)
    # Measure initial NLL on first 200 steps cleanly (generation continuity gain)
    init_nll = 0.0
    for t in range(6, 206):
        p1 = ctw.predict_frozen(y[t - 6 : t])
        py = p1 if y[t] == 1 else (1.0 - p1)
        init_nll -= math.log(max(1e-12, py))
    init_nll /= 200.0

    # Continue online updates (if not pruned_leaf-locked, or train fresh incremental depth-6 refinements)
    for t in range(6, len(y)):
        ctw.predict_online_and_update(y[t - 6 : t], int(y[t]))
    ctw.prune_mdl(bits_per_node=32.0)

    next_arch = PalimpsestArchive(
        generation_id=gen_id,
        birth_pid=pid,
        parent_archive_sha256=parent_sha,
        uint4_dim=256,
        comparator_mode="PALIMPSEST_00",
        contractual_bank={"thermal_C_bounds": [1.4, 8.5], "foreign_domain": "logistic_symbolic_3.92"},
        pruned_ctw=ctw.to_compact_dict(),
    )
    meta_out = next_arch.save(Path(out_archive))
    _, heap_peak = tracemalloc.get_traced_memory()
    tracemalloc.stop()
    print(json.dumps({
        "gen_id": gen_id,
        "pid": pid,
        "parent_archive_sha256": parent_sha,
        "init_200_nll": round(init_nll, 5),
        "archive_bytes": meta_out["bytes"],
        "file_sha256": meta_out["file_sha256"],
        "tracemalloc_peak_heap_bytes": int(heap_peak),
    }))


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--gen", type=int, required=True)
    ap.add_argument("--in-archive", default="")
    ap.add_argument("--out-archive", required=True)
    ap.add_argument("--seed", type=int, default=24750)
    args = ap.parse_args()
    run_gen(args.gen, args.in_archive, args.out_archive, args.seed)


if __name__ == "__main__":
    main()
