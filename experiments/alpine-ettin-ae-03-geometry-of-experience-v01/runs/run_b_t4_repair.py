"""Successor run for T4 (frozen noise): selectors may not repeat an input. Original rows are kept."""
from __future__ import annotations

import numpy as np

import run_b_acquisition as b
from ae03 import core, stats

spec = dict(b.specs()["T4_frozen_noise"], replay_aware=True)
res, rows = {}, []
for policy in ("A1_random", "A4_exact_eig"):
    res[policy] = [b.episode(policy, None, spec, task, None) for task in range(b.TASKS)]
    rows += [{"territory": "T4r_frozen_noise_replay_aware", "policy": policy, "seed": 0, **r} for r in res[policy]]
summary = {p: b.summarise(r) for p, r in res.items()}
saving = stats.paired_ratio_saving([r["obs"] for r in res["A4_exact_eig"]], [r["obs"] for r in res["A1_random"]])
core.save_json("b_t4_repair_summary.json", {"repair": "unseen inputs only, for the exact selector and the random control alike",
                                            "same_tasks_as_original": True, "policies": summary, "exact_saving_vs_random": saving})
core.save_raw("b_t4_repair_rows.jsonl", rows)
print({p: {k: round(v, 3) for k, v in s.items()} for p, s in summary.items()}, saving, float(np.mean([r["obs"] for r in res["A4_exact_eig"]])))
