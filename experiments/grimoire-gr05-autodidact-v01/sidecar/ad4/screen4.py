"""AD-DF-04 developmental screen (exposed only), one ambient vocabulary per process.

Same arms and scoring as the AD-DF-03 screen (sidecar/ad3/screen3.py), on the AD-DF-04 learner and execution arms
(Learner4 / Answerer: every task enters on its renaming-class canonical form). Isolation: run one vocabulary per
process, so no cache built for one vocabulary is carried into the next; the driver runs one subprocess per V.

    python -B sidecar/ad4/screen4.py <receipt.json> --V 4 [--kinds natural,gaprich] [--seeds 2] [--horizon 480]
    python -B sidecar/ad4/screen4.py <receipt.json> --all  [--kinds ...] [--seeds ...] [--horizon ...]

--all launches one child per V (4, 10, 12) and merges the child receipts into <receipt.json>. Each child writes a
partial receipt and its own peak working-set size (process statistics), so memory growth per vocabulary is visible.
Exposed stage only (base 9500). Fresh seeds are spent and this tool does not accept them.
"""
import json
import pathlib
import subprocess
import sys
import time

HERE = pathlib.Path(__file__).resolve().parents[1]
for sub in ("ad", "ad2", "ad3", "ad4"):
    p = str(HERE / sub)
    if p not in sys.path:
        sys.path.insert(0, p)

import run3  # noqa: E402
from learner3 import M3  # noqa: E402
from learner4 import Answerer, Learner4  # noqa: E402
from pattern import rebuild  # noqa: E402
from run3 import flat, paired, run_arm  # noqa: E402
import proc  # noqa: E402

EXPOSED_BASE = 9500
PER_FAMILY = 40
RESISTANT_N = 80
POINTS = (120, 480)
SNAP_POINTS = (30, 60, 120, 240, 480)
ALL_VS = (4, 10, 12)


def arm_of(learner, sup, inference=False, name=None, n_laws=None):
    lib = learner.library()
    if n_laws is not None:
        lib.laws = lib.laws[:n_laws]
        lib._rebuild()
    lib.name = name or learner.name
    return Answerer(lib, sup, inference=inference, name=lib.name)


def history_run(V, kind, hseed, horizon, tests_main, tests_res, sup, t0):
    hist = run3.make_history(kind, hseed, horizon)
    synth = run3.make_history(kind, hseed + 7777, horizon * 2)
    mt, rt = flat(tests_main), [("resistant", t) for t in tests_res]
    results = {}

    def evaluate(arm):
        return {"main": run_arm(arm, mt), "resistant": run_arm(arm, rt)}

    C0 = Learner4(M3["census"], sup, seed=hseed)
    results["census"] = evaluate(Answerer(C0.library(), sup, name="census"))
    results["inference"] = evaluate(Answerer(C0.library(), sup, inference=True, name="inference"))
    E1 = Learner4(M3["exp"], sup, seed=hseed)
    snaps = {}
    for n, t in enumerate(hist, start=1):
        E1.step(t)
        if n in SNAP_POINTS:
            snaps[n] = {"laws": len(E1.laws), "gaps": len(E1.gaps), "acq": E1.acq.as_dict(), **proc.stats(t0)}
    laws_at = {n: snaps[n]["laws"] for n in POINTS if n in snaps}
    budgets = {n: snaps[n]["acq"] for n in laws_at}
    for n in laws_at:
        results[f"exp@{n}"] = evaluate(arm_of(E1, sup, name=f"exp@{n}", n_laws=laws_at[n]))
        O = Learner4(M3["exp"], sup, seed=hseed + 1, budget={k: budgets[n][k] for k in run3.BUDGET_KEYS}, name=f"offline@{n}")
        for t in synth:
            O.step(t)
            if O.stopped_by_budget:
                break
        results[f"offline@{n}"] = evaluate(Answerer(O.library(), sup, name=f"offline@{n}"))
    for nm in ("exp-whole", "exp-raw", "exp-nocensus"):
        D = Learner4(M3[nm], sup, seed=hseed, name=nm)
        for t in hist:
            D.step(t)
        results[nm] = evaluate(Answerer(D.library(), sup, name=nm))
    Dis = Learner4(M3["exp"], sup, seed=hseed, gap_uses_learned=False, name="exp-gap-without-learned")
    for t in hist:
        Dis.step(t)
    results["exp-gap-without-learned"] = evaluate(Answerer(Dis.library(), sup, name="exp-gap-without-learned"))
    pairs = {}
    N = max(laws_at)
    for n in laws_at:
        E = results[f"exp@{n}"]
        for B in ("census", "inference", f"offline@{n}", "exp-whole", "exp-raw", "exp-nocensus", "exp-gap-without-learned"):
            if B in results:
                pairs[f"exp@{n} vs {B}"] = {"main": paired(results[B]["main"], E["main"], mt),
                                            "resistant": paired(results[B]["resistant"], E["resistant"], rt)}
    res = {"V": V, "kind": kind, "seed": hseed, "horizon": horizon, "history_seconds": round(time.perf_counter() - t0, 2),
           "arms": {k: {"main_mean": round(v["main"]["mean_size"], 4), "resistant_mean": round(v["resistant"]["mean_size"], 4),
                        "unsound": v["main"]["unsound"] + v["resistant"]["unsound"]} for k, v in results.items()},
           "paired": pairs, "snapshots": snaps, "laws_exp": len(E1.laws), "gaps_exp": len(E1.gaps), "N": N}
    return res


def run_vocabulary(V, kinds, seeds, horizon):
    run3.configure(V)
    sup = run3.get_support()
    base = EXPOSED_BASE
    tbase = base + 100 * V
    tests_main = run3.make_tests(tbase, PER_FAMILY)
    tests_res = run3.census_resistant(tbase + 99, RESISTANT_N, sup)
    rows = []
    t0 = time.perf_counter()
    order = ("natural", "gaprich", "mixed", "abs", "dist", "dem")
    for kind in kinds:
        for s in range(seeds):
            hseed = base + 1000 * V + 50 * order.index(kind) + s
            rows.append(history_run(V, kind, hseed, horizon, tests_main, tests_res, sup, time.perf_counter()))
            print(f"V{V} {kind} {hseed} done {rows[-1]['history_seconds']}s", flush=True)
    return {"V": V, "rows": rows, **proc.stats(t0)}


def drive(out, kinds, seeds, horizon):
    target = pathlib.Path(out)
    if target.exists():
        raise SystemExit(f"{target} exists; receipts are written once")
    parts = []
    for V in ALL_VS:
        part = target.parent / f"{target.stem}.V{V}.json"
        cmd = [sys.executable, "-I", "-B", str(pathlib.Path(__file__).resolve()), str(part), "--V", str(V),
               "--kinds", ",".join(kinds), "--seeds", str(seeds), "--horizon", str(horizon)]
        subprocess.run(cmd, check=True)
        parts.append(json.loads(part.read_text(encoding="utf-8")))
    target.write_text(json.dumps({"stage": "exposed", "base": EXPOSED_BASE, "isolation": "one process per vocabulary",
                                  "parts": [{k: v for k, v in p.items() if k != "rows"} for p in parts],
                                  "rows": [r for p in parts for r in p["rows"]]}, indent=1, default=str) + "\n",
                      encoding="utf-8", newline="\n")


if __name__ == "__main__":
    a = sys.argv
    out = a[1]

    def opt(name, default):
        return a[a.index(name) + 1] if name in a else default

    kinds = opt("--kinds", "natural,gaprich").split(",")
    seeds, horizon = int(opt("--seeds", 2)), int(opt("--horizon", 480))
    if "--all" in a:
        drive(out, kinds, seeds, horizon)
    else:
        V = int(opt("--V", 4))
        part = run_vocabulary(V, kinds, seeds, horizon)
        pathlib.Path(out).write_text(json.dumps(part, indent=1, default=str) + "\n", encoding="utf-8", newline="\n")
        print("peak_rss_bytes", part["peak_rss_bytes"], "cpu_seconds", part["cpu_seconds"], flush=True)
