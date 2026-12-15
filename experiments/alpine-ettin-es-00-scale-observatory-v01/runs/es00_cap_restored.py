"""ES-00 cap-restored follow-up: re-measure only the points stopped by the *reduced* per-cell cap (attempt 3: 1024 MiB E-I,
1536 MiB B supplement) at the contracted 4096 MiB cap, once host headroom permitted it. Labels carry the suffix ':cap4096' so
attempt-3 stops remain in the record unchanged. Each ladder starts at its attempt-3 first stop and continues upward under the
ordinary first-stop rule. Writes raw/CAP4096_followup.json."""
from __future__ import annotations

import sys

sys.dont_write_bytecode = True

import json  # noqa: E402
from pathlib import Path  # noqa: E402

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))
from es00 import paths  # noqa: E402
from es00.ladder import run_ladder  # noqa: E402
from es00.ledger import journal  # noqa: E402

CAP = 4096
journal("ES-00-cap-restored", "started", "points stopped only by the reduced cap; contracted cap 4096 MiB; headroom re-checked per cell")
out = []
for obj_lab, meth, B, pts in (("C1xC2", "factored_shared", 2, [64]), ("C1xC2", "factored_shared", 3, [16, 32, 64]),
                              ("C1xC2", "joint_shared", 2, [8, 16, 32, 64]), ("C1xC2", "joint_shared", 3, [8, 16, 32, 64])):
    out.append(run_ladder(f"F:{obj_lab}:{meth}:B{B}:cap4096", pts, "es00.cells_comp", "comp",
                          lambda m, meth=meth, B=B: dict(method=meth, m=m, B=B, objective="mult", block=640000),
                          deadline_s=120.0, mem_cap_mib=CAP))
out.append(run_ladder("E:A16:P4:cap4096", [8, 16], "es00.cells_plan", "plan",
                      lambda h: dict(planner="P4", M=8, A=16, h=h, instances=5, block=630000), deadline_s=120.0, mem_cap_mib=CAP))
out.append(run_ladder("H:inventory:cap4096", [16384], "es00.cells_inv", "inventory",
                      lambda R: dict(R=R, Q=2000, restore_sample=64, serialise=R <= 4096, block=660000), deadline_s=600.0, mem_cap_mib=CAP))
out.append(run_ladder("B:eps0.1:A4_exact_eig:s0:cap4096", [12], "es00.cells_fn", "acquisition",
                      lambda n: dict(n=n, K=3, eps=0.1, policy="A4_exact_eig", seed=0, tasks=60, tmax=48, explicit_pool=True, block=650000),
                      mem_cap_mib=CAP))
(paths.RAW / "CAP4096_followup.json").write_text(json.dumps(out, default=str), encoding="utf-8")
journal("ES-00-cap-restored", "done", str([(r["ladder"], r["last_ok"], r["first_stop"] and r["first_stop"]["outcome"]) for r in out]))
