"""AD-DF-03 developmental screen (exposed or fresh): ambient vocabulary x history kind x independent history seed.

    python -B sidecar/ad3/screen3.py <stage> <receipt.json> [--V 4,12] [--kinds natural,gaprich] [--seeds 6] [--horizon 480]

Stages: exposed (seeds 9500..) and fresh (seeds 5100.., generated only after the freeze commit).
Per history: arms census (C0), exp@120/480 (E1), inference (I1), offline equal-budget (O1), diagnostics (whole-pair, raw-pair,
no-census), acquisition-time causal replay (gaps built without learned rewrites), final-library deletions, supplied copy.
Main denominator: nine families of natural and planted targets (never filtered on census failure). The census-resistant
targets are reported separately.
"""
import json
import pathlib
import random
import sys
import time

HERE = pathlib.Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import run3  # noqa: E402
from learner3 import M3, Learner3  # noqa: E402
from pattern import rebuild  # noqa: E402
from run3 import Library, flat, paired, run_arm  # noqa: E402

BASES = {"exposed": 9500, "fresh": 5100}
PER_FAMILY = 40
RESISTANT_N = 80
POINTS = (120, 480)


def canon_rename(t):
    """Renaming-equivalence key: atoms renamed by first appearance."""
    order = []

    def walk(x):
        if x[0] == 0:
            if x[1] not in order:
                order.append(x[1])
        else:
            for c in x[1:]:
                walk(c)

    walk(t)
    return rebuild(t, {a: i for i, a in enumerate(order)})


def overlap(hist, tests, sup):
    th, rh, ch = set(hist), {canon_rename(t) for t in hist}, {sup.class_key(t) for t in hist}
    out = {}
    for f, ts in tests.items():
        out[f] = {"exact": sum(t in th for t in ts) / len(ts), "renaming": sum(canon_rename(t) in rh for t in ts) / len(ts),
                  "semantic": sum(sup.class_key(t) in ch for t in ts) / len(ts)}
    return out


def lib_arm(learner, sup, n_laws=None, inference=False, name=None, drop=None):
    lib = learner.library(drop=drop or (lambda x: False))
    if n_laws is not None:
        lib.laws = lib.laws[:n_laws]
        lib._rebuild()
    lib.name = name or learner.name
    return Library(lib, sup, inference=inference, name=lib.name)


def history_run(V, kind, hseed, horizon, tests_main, tests_res, sup, test_base, snap_dir):
    t0 = time.perf_counter()
    tag = f"V{V}-{kind}-{hseed}"
    hist = run3.make_history(kind, hseed, horizon)
    synth_seed = hseed + 7777
    synth = run3.make_history(kind, synth_seed, horizon * 2)
    ov = overlap(hist, {**tests_main, "resistant": tests_res}, sup)
    mt, rt = flat(tests_main), [("resistant", t) for t in tests_res]
    res = {"V": V, "kind": kind, "seed": hseed, "arms": {}, "overlap_mean": {}}
    res["overlap_mean"] = {k: round(sum(v[k] for v in ov.values()) / len(ov), 4) for k in ("exact", "renaming", "semantic")}

    def evaluate(arm, key):
        m, r = run_arm(arm, mt), run_arm(arm, rt)
        return {"main": m, "resistant": r}

    results = {}
    C0 = Learner3(M3["census"], sup, seed=hseed)
    results["census"] = evaluate(Library(C0, sup, name="census"), "census")
    results["inference"] = evaluate(Library(C0, sup, inference=True, name="inference"), "inference")
    E1 = Learner3(M3["exp"], sup, seed=hseed)
    snaps = run3.develop(E1, hist, points=run3.SNAP_POINTS, t_start=t0, snap_dir=snap_dir, tag=f"{tag}-exp", extra={"V": V, "kind": kind, "seed": hseed})
    laws_at = {n: snaps[n]["laws"] for n in POINTS if n in snaps}
    budgets = {n: dict(snaps[n]["acq"]) for n in laws_at}
    for n in laws_at:
        results[f"exp@{n}"] = evaluate(lib_arm(E1, sup, laws_at[n], name=f"exp@{n}"), "exp")
        # offline discovery with the same proposal/check budget on independent synthetic inputs (same machinery)
        O = Learner3(M3["exp"], sup, seed=hseed + 1, budget={k: budgets[n][k] for k in run3.BUDGET_KEYS}, name=f"offline@{n}")
        for t in synth:
            O.step(t)
            if O.stopped_by_budget:
                break
        O.save(snap_dir / f"{tag}-offline{n}-final.pkl", extra={"V": V, "kind": kind, "seed": hseed})
        results[f"offline@{n}"] = evaluate(Library(O, sup, name=f"offline@{n}"), "offline")
        results[f"offline@{n}"]["learning"] = {"laws": len(O.laws), "gaps": len(O.gaps), "stopped_by_budget": O.stopped_by_budget,
                                             "stream_used": O.tasks_seen, "acq": O.acq.as_dict()}
    N = max(laws_at)
    bud = {k: budgets[N][k] for k in run3.BUDGET_KEYS}
    # diagnostics (full horizon)
    for nm in ("exp-whole", "exp-raw", "exp-nocensus"):
        D = Learner3(M3[nm], sup, seed=hseed, name=nm)
        run3.develop(D, hist, points=(), t_start=t0)
        D.save(snap_dir / f"{tag}-{nm}-final.pkl", extra={"V": V, "kind": kind, "seed": hseed})
        results[nm] = evaluate(Library(D, sup, name=nm), nm)
        results[nm]["learning"] = {"laws": len(D.laws), "gaps": len(D.gaps), "acq": D.acq.as_dict()}
    # acquisition-time causality: later gaps built without learned rewrites; same budget; final libraries used at evaluation
    Dis = Learner3(M3["exp"], sup, seed=hseed, gap_uses_learned=False, budget=bud, name="exp-gap-without-learned")
    run3.develop(Dis, hist, points=(), t_start=t0)
    Dis.save(snap_dir / f"{tag}-exp-gap-without-learned-final.pkl", extra={"V": V, "kind": kind, "seed": hseed})
    results["exp-gap-without-learned"] = evaluate(Library(Dis, sup, name="exp-gap-without-learned"), "dis")
    sec = run3.second_generation(E1)
    dis_keys = {(x["l"], x["r"]) for x in Dis.laws}
    second_ids = [i for i, g in sec.items() if g]
    res["causal"] = {"laws_exp": len(E1.laws) - len(E1.census_laws()), "second_generation": len(second_ids),
                     "laws_gap_without_learned": len(Dis.laws) - len(Dis.census_laws()),
                     "gaps_exp": len(E1.gaps), "gaps_gap_without_learned": len(Dis.gaps),
                     "second_gen_rediscovered_without_learned_parents": sum((E1.laws[i]["l"], E1.laws[i]["r"]) in dis_keys for i in second_ids),
                     "all_exp_laws_rediscovered": sum((x["l"], x["r"]) in dis_keys for x in E1.laws if x["family"] != "census")}
    # deletions and restore on the final library
    results["exp-minus-second-generation"] = evaluate(
        lib_arm(E1, sup, name="exp-minus-second-generation", drop=lambda x: x["family"] != "census" and sec.get(E1.law_ids.get((x["l"], x["r"])), False)), "del")
    results["exp-minus-experience (= census)"] = evaluate(lib_arm(E1, sup, name="exp-minus-experience", drop=lambda x: x["family"] != "census"), "del")
    results["exp-supplied-copy"] = evaluate(lib_arm(E1, sup, name="exp-supplied-copy"), "copy")
    # paired scoring against the declared comparators
    mt_t, rt_t = mt, rt
    base_for = {n: f"exp@{n}" for n in laws_at}
    pairs = {}
    for n in laws_at:
        E = results[f"exp@{n}"]
        for B in ("census", "inference", f"offline@{n}", "exp-whole", "exp-raw", "exp-nocensus", "exp-gap-without-learned"):
            if B not in results:
                continue
            pairs[f"exp@{n} vs {B}"] = {"main": paired(results[B]["main"], E["main"], mt_t), "resistant": paired(results[B]["resistant"], E["resistant"], rt_t)}
    res["paired"] = pairs
    res["snapshots"] = snaps
    for k, v in results.items():
        res["arms"][k] = {"main_mean": round(v["main"]["mean_size"], 4), "resistant_mean": round(v["resistant"]["mean_size"], 4),
                          "unsound": v["main"]["unsound"] + v["resistant"]["unsound"],
                          "main_per_family": v["main"]["per_family"], "run_cost_main": v["main"]["run_cost"],
                          "run_cpu_main": v["main"]["run_cpu"], **({"learning": v["learning"]} if "learning" in v else {})}
    res["acq_exp"] = {"acq": E1.acq.as_dict(), "cpu": round(E1.cpu_acq, 3), "census_bootstrap_constructions": 5360}
    res["history_seconds"] = round(time.perf_counter() - t0, 2)
    return res


def main(stage, out, Vs, kinds, nseeds, horizon):
    base = BASES[stage]
    rows = []
    t_all = time.perf_counter()
    target = pathlib.Path(out)
    snap_dir = target.parent / (target.stem + ".snapshots")
    partial = target.parent / (target.stem + ".partial.jsonl")
    if target.exists():
        raise SystemExit(f"{target} exists; receipts are written once")
    snap_dir.mkdir()  # fails if an earlier attempt left one
    open(partial, "x").close()
    for V in Vs:
        run3.configure(V)
        sup = run3.get_support()
        tbase = base + 100 * V
        tests_main = run3.make_tests(tbase, PER_FAMILY)
        tests_res = run3.census_resistant(tbase + 99, RESISTANT_N, sup)
        for kind in kinds:
            for s in range(nseeds):
                hseed = base + 1000 * V + 50 * list(("natural", "gaprich", "mixed", "abs", "dist", "dem")).index(kind) + s
                r = history_run(V, kind, hseed, horizon, tests_main, tests_res, sup, tbase, snap_dir)
                rows.append(r)
                run3.append_row(partial, r)
                p = r["paired"][f"exp@{horizon} vs census"]["main"]["mean"], r["paired"][f"exp@{horizon} vs inference"]["main"]["mean"], r["paired"][f"exp@{horizon} vs offline@{horizon}"]["main"]["mean"]
                pr = r["paired"][f"exp@{horizon} vs census"]["resistant"]["mean"], r["paired"][f"exp@{horizon} vs inference"]["resistant"]["mean"], r["paired"][f"exp@{horizon} vs offline@{horizon}"]["resistant"]["mean"]
                print(f"V{V} {kind} {hseed} main(vs census, inference, offline)={tuple(round(x,3) for x in p)} resistant={tuple(round(x,3) for x in pr)} "
                      f"gaps {len(r['snapshots'][horizon]['acq'])and r['causal']['gaps_exp']} {r['history_seconds']}s", flush=True)
    pathlib.Path(out).write_text(json.dumps({"stage": stage, "base": base, "Vs": Vs, "kinds": kinds, "seeds": nseeds, "horizon": horizon,
                                              "per_family_tests": PER_FAMILY, "resistant_tests": RESISTANT_N,
                                              "elapsed_seconds": round(time.perf_counter() - t_all, 1), "rows": rows},
                                             indent=1, default=str) + "\n", encoding="utf-8", newline="\n")


if __name__ == "__main__":
    a = sys.argv

    def opt(name, default):
        return a[a.index(name) + 1] if name in a else default

    main(a[1], a[2], [int(x) for x in opt("--V", "4,12").split(",")], opt("--kinds", "natural,gaprich").split(","),
         int(opt("--seeds", 6)), int(opt("--horizon", 480)))
