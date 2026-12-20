"""Re-run the three ES-00B noisy ladders stopped by host headroom (not by the mechanism), under a reduced 2048 MiB cap."""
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

journal("ES-00B-supplement", "started", "cap from ES00_B_CAP_MIB (default 2048) MiB; reruns of headroom-stopped ladders only")
out = []
ns = [4, 16, 64, 128]
for pol, seed, pts, explicit in (("A7_learned_plus_exact", 32, ns, False), ("A7_learned_plus_exact", 33, ns, False),
                                 ("A4_exact_eig", 0, [4, 8, 12], True)):
    out.append(run_ladder(f"B:eps0.1:{pol}:s{seed}", pts, "es00.cells_fn", "acquisition",
                          lambda n, pol=pol, seed=seed, explicit=explicit: dict(n=n, K=3, eps=0.1, policy=pol, seed=seed, tasks=60,
                                                                                tmax=48, explicit_pool=explicit, block=650000),
                          mem_cap_mib=int(__import__("os").environ.get("ES00_B_CAP_MIB", "2048"))))
(paths.RAW / "B_arity_supplement.json").write_text(json.dumps(out, default=str), encoding="utf-8")
journal("ES-00B-supplement", "done", str([(r["ladder"], r["first_stop"]) for r in out]))
