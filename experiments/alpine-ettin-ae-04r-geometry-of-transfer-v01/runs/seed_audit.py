"""Seed-block audit for AE-04R, run before any AE-04R principal population is generated.

The predecessor (AE-04) generated instances with seed = base + 1000*ti + i, base 5000 (dev) or
6000 (held-out), ti in 0..4. The count N per cluster is not fixed in the audit, so the predecessor
set is taken as a conservative superset (i < 200). Any AE-04R block whose seeds fall inside that
superset would regenerate predecessor instances, which the AE-04R precommitment classes as protected.
"""
from __future__ import annotations

import json
import sys
from pathlib import Path

sys.dont_write_bytecode = True
ROOT = Path(__file__).resolve().parents[1]
MAN = ROOT / "manifests"

PRED_BASES = {"dev": 5000, "heldout": 6000}
N_TI = 5
PRED_I_SUPERSET = 200
AE04R_N = 12  # instances per territory used by the AE-04R blocks below

pred: dict = {}
for split, base in PRED_BASES.items():
    for ti in range(N_TI):
        for i in range(PRED_I_SUPERSET):
            pred.setdefault(base + 1000 * ti + i, set()).add(split)

PLANS = {
    "precommitted_dev_7000": 7000,
    "precommitted_heldout_8000": 8000,
    "component_library_7500": 7500,
    "amended_dev_30000": 30000,
    "amended_heldout_40000": 40000,
}


def seeds(block):
    return [block + 1000 * ti + i for ti in range(N_TI) for i in range(AE04R_N)]


report = {"schema": "ae04r.seed_block_audit/1", "predecessor_rule": "base + 1000*ti + i",
          "predecessor_bases": PRED_BASES, "predecessor_i_superset": PRED_I_SUPERSET, "plans": {}}
for name, block in PLANS.items():
    s = seeds(block)
    hits = sorted({x for x in s if x in pred})
    report["plans"][name] = {"block": block, "seeds": len(s), "overlap_with_predecessor": len(hits),
                             "overlapping_predecessor_splits": sorted({sp for x in hits for sp in pred[x]}),
                             "first_overlaps": hits[:8]}

# pairwise overlap among AE-04R plans
names = list(PLANS)
pairs = {}
for a in names:
    for b in names:
        if a < b:
            pairs[f"{a}|{b}"] = len(set(seeds(PLANS[a])) & set(seeds(PLANS[b])))
report["pairwise_overlap_among_plans"] = pairs
report["clean_blocks"] = [n for n in names if report["plans"][n]["overlap_with_predecessor"] == 0]
(MAN / "SEED-BLOCK-AUDIT.json").write_text(json.dumps(report, indent=1), encoding="utf-8")
print(json.dumps({k: {kk: vv for kk, vv in v.items() if kk != 'first_overlaps'} for k, v in report["plans"].items()}, indent=1))
print("pairwise", pairs)
print("clean", report["clean_blocks"])
