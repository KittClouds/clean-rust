"""ES-00B (arity), ES-00C (hypothesis space), ES-00D (experiment space): one-axis ladders under the supervisor.

Population: 60 tasks per acquisition cell (seed block 600000 arity, 620000 experiment space), 20 tasks per hypothesis cell
(610000). Each ladder stops at the first non-OK point. Raw cell records go to raw/cells.jsonl; per-ladder results to raw/*.json.
"""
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

LEARNED = (31, 32, 33)


def save(name, obj):
    (paths.RAW / f"{name}.json").write_text(json.dumps(obj, default=str), encoding="utf-8")


def arity():
    out = []
    for eps, ns, tmax in ((0.0, (4, 8, 16, 32, 64, 128), 24), (0.1, (4, 16, 64, 128), 48)):
        arms = [("A1_random", 0), ("A2_canonical", 0), ("R32_random_plus_exact", 0), ("CA_coordinate_ascent", 0)] + \
               [("A6_learned", s) for s in LEARNED] + [("A7_learned_plus_exact", s) for s in LEARNED]
        for pol, seed in arms:
            out.append(run_ladder(f"B:eps{eps}:{pol}:s{seed}", list(ns), "es00.cells_fn", "acquisition",
                                  lambda n, pol=pol, seed=seed, eps=eps, tmax=tmax: dict(
                                      n=n, K=3, eps=eps, policy=pol, seed=seed, tasks=60, tmax=tmax, explicit_pool=False,
                                      block=600000 + (0 if eps == 0 else 50000))))
        # exhaustive EIG needs the explicit pool: 3^n inputs
        out.append(run_ladder(f"B:eps{eps}:A4_exact_eig:s0", [n for n in (4, 8, 12) if n in ns or n == 12], "es00.cells_fn",
                              "acquisition", lambda n, eps=eps, tmax=tmax: dict(
                                  n=n, K=3, eps=eps, policy="A4_exact_eig", seed=0, tasks=60, tmax=tmax, explicit_pool=True,
                                  block=600000 + (0 if eps == 0 else 50000))))
    save("B_arity", out)
    return out


def hypothesis():
    out = []
    for fam, ns in (("unrestricted", (3, 4, 5, 6, 7)), ("permutation", (5, 6, 7, 8, 9, 10))):
        for eps, obs in ((0.0, 6), (0.1, 12)):
            out.append(run_ladder(f"C:{fam}:eps{eps}", list(ns), "es00.cells_fn", "hypothesis_scale",
                                  lambda n, fam=fam, eps=eps, obs=obs: dict(fam=fam, n=n, K=3, eps=eps, tasks=20, max_obs=obs,
                                                                             bank_fracs=[0.01, 0.1], block=610000)))
    save("C_hypothesis", out)
    return out


def experiment_space():
    out = []
    # K = 2 pools: 2^7=128, 2^10=1024, 2^14=16384, 2^17=131072, 2^20=1048576
    ns = [7, 10, 14, 17, 20]
    out.append(run_ladder("D:scoring_cost", ns, "es00.cells_fn", "eig_scoring_cost",
                          lambda n: dict(n=n, K=2, eps=0.0, reps=5, block=620000)))
    arms = [("A4_exact_eig", 0, True), ("A1_random", 0, False), ("A2_canonical", 0, False), ("R32_random_plus_exact", 0, False),
            ("CA_coordinate_ascent", 0, False)] + [("A6_learned", s, False) for s in LEARNED] + \
           [("A7_learned_plus_exact", s, False) for s in LEARNED]
    for pol, seed, explicit in arms:
        out.append(run_ladder(f"D:{pol}:s{seed}", ns, "es00.cells_fn", "acquisition",
                              lambda n, pol=pol, seed=seed, explicit=explicit: dict(
                                  n=n, K=2, eps=0.0, policy=pol, seed=seed, tasks=30, tmax=24, explicit_pool=explicit,
                                  block=620000)))
    save("D_experiment_space", out)
    return out


def main():
    which = sys.argv[1:] or ["C", "D", "B"]
    for w in which:
        journal(f"ES-00{w}", "started")
        res = {"B": arity, "C": hypothesis, "D": experiment_space}[w]()
        stops = [(r["ladder"], r["first_stop"]["point"], r["first_stop"]["outcome"]) for r in res if r["first_stop"]]
        journal(f"ES-00{w}", "done", f"ladders {len(res)}; stops {stops}")


if __name__ == "__main__":
    main()
