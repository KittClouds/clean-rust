"""Root-cluster bootstrap for paired IA05 complete-record F1 diagnostics."""
from __future__ import annotations

import hashlib
import json
from pathlib import Path

import numpy as np


HEAVY = Path(r"D:\kestrel-heavy\kestrel-phase-i-perception-slope-v01")
SCORING = HEAVY / "runs/IA05/scoring"
OUT = HEAVY / "runs/IA05/scoring/IA05-ROOT-CLUSTER-BOOTSTRAP-V02.json"
SEED = 4305
REPLICATES = 5000


def sha(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for block in iter(lambda: f.read(1 << 20), b""):
            h.update(block)
    return h.hexdigest()


def load(path: Path) -> dict:
    return json.loads(path.read_text(encoding="utf-8"))


def counts(root_row: dict) -> np.ndarray:
    metric = root_row["metrics"]["complete_record"]
    return np.asarray([metric["tp"], metric["fp"], metric["fn"]], dtype=np.int64)


def exact(root_row: dict) -> int:
    return int(bool(root_row["complete_root_exact"]))


def aggregate_sample(root_counts: np.ndarray, draw: np.ndarray) -> tuple[float, float]:
    sampled = root_counts[draw].sum(axis=0)
    tp, fp, fn = map(int, sampled[:3])
    denom = 2 * tp + fp + fn
    f1 = (2 * tp / denom) if denom else float("nan")
    return f1, float(root_counts[draw, 3].sum() / len(draw))


def paired_interval(base: dict, candidate: dict, replicates: int, rng: np.random.Generator) -> dict:
    roots = sorted(set(base) & set(candidate))
    if not roots:
        raise RuntimeError("paired comparison has no shared roots")
    b = np.stack([np.r_[counts(base[r]), exact(base[r])] for r in roots])
    c = np.stack([np.r_[counts(candidate[r]), exact(candidate[r])] for r in roots])
    deltas_f1 = np.empty(replicates, dtype=np.float64)
    deltas_exact = np.empty(replicates, dtype=np.float64)
    for i in range(replicates):
        draw = rng.integers(0, len(roots), size=len(roots))
        bf1, bexact = aggregate_sample(b, draw)
        cf1, cexact = aggregate_sample(c, draw)
        deltas_f1[i] = cf1 - bf1
        deltas_exact[i] = cexact - bexact
    bsum, csum = b[:, :3].sum(axis=0), c[:, :3].sum(axis=0)
    bden = 2 * bsum[0] + bsum[1] + bsum[2]
    cden = 2 * csum[0] + csum[1] + csum[2]
    bf1 = float(2 * bsum[0] / bden) if bden else None
    cf1 = float(2 * csum[0] / cden) if cden else None
    bex = float(b[:, 3].mean())
    cex = float(c[:, 3].mean())
    return {"roots": len(roots), "baseline": {"record_f1": bf1, "complete_root_rate": bex},
        "candidate": {"record_f1": cf1, "complete_root_rate": cex},
        "paired_delta": {"record_f1": None if bf1 is None or cf1 is None else cf1-bf1,
                         "complete_root_rate": cex-bex},
        "family_cluster_bootstrap_95_interval": {
            "record_f1_delta": [float(np.nanquantile(deltas_f1, .025)), float(np.nanquantile(deltas_f1, .975))],
            "complete_root_rate_delta": [float(np.quantile(deltas_exact, .025)), float(np.quantile(deltas_exact, .975))]},
        "replicates": replicates, "bootstrap_rng_seed": SEED}


def main() -> None:
    d0_path = SCORING / "D0_NATIVE/IA05-D0-NATIVE-FULL-DEV-SCORES.json"
    d13_path = SCORING / "D1-D3/IA05-D1-D3-SCORES.json"
    d46_path = SCORING / "D4-D6/IA05-D4-D6-SCORES.json"
    d0, d13, d46 = load(d0_path), load(d13_path), load(d46_path)
    rng = np.random.default_rng(SEED)
    comparisons = {}
    for seed in ("101", "202", "303"):
        base = d0["systems"]["P2"][seed]["per_root"]
        for rung in ("D1_gold_boundaries", "D2_gold_typed_mentions", "D3_gold_resolved_partition", "D3U_gold_unresolved_candidates"):
            candidate = d13["rungs"][rung][seed]["per_root"]
            comparisons[f"P2_D0_to_{rung}_seed_{seed}"] = paired_interval(base, candidate, REPLICATES, rng)
    d3u = d13["rungs"]["D3U_gold_unresolved_candidates"]["101"]["per_root"]
    for condition, record in d46["conditions"].items():
        if condition == "D3U_gold_unresolved_candidates":
            continue
        comparisons[f"D3U_to_{condition}_seed_101_continuity_subset"] = paired_interval(
            d3u, record["roots"], REPLICATES, rng)
    result = {"schema": "kestrel.ia05.root-cluster-bootstrap.v1", "development_only": True,
        "metric": "Micro complete-record F1 and complete-root exact rate; resample whole source roots with replacement, preserving all four sibling documents per root.",
        "seed_unit": "Analyze each model seed separately; seed repetitions are not treated as independent roots.",
        "replicates": REPLICATES, "rng_seed": SEED,
        "source_hashes": {"D0": sha(d0_path), "D1_D3": sha(d13_path), "D4_D6": sha(d46_path)},
        "comparisons": comparisons}
    OUT.write_text(json.dumps(result, sort_keys=True, indent=2) + "\n", encoding="utf-8")
    print(json.dumps({"output": str(OUT), "sha256": sha(OUT), "comparisons": len(comparisons)}, sort_keys=True))


if __name__ == "__main__":
    main()
