"""AD-DF-02 developmental screen: histories x acquisition modes x test families, with causal controls.

    python -B sidecar/screens2/dev_screen.py <stage> <receipt.json>

stage "exposed": development seeds (may inform design before predictions are frozen).
stage "fresh":   frozen-evaluation seeds, generated only after predictions are committed.
Seeds are derived from the stage base, never from results.
"""
import copy
import json
import pathlib
import random
import sys
import time

HERE = pathlib.Path(__file__).resolve().parents[1]
sys.path.insert(0, str(HERE / "ad"))
sys.path.insert(0, str(HERE / "ad2"))

from census import Census, check  # noqa: E402
from gen2 import FAMILIES, family_population, mixed_population  # noqa: E402
from learner import (IMPROVER_DEPTH, MODES, Learner, Mode, Oracle2, develop, evaluate_frozen)  # noqa: E402
from pattern import Cost, index_rules, normalize2  # noqa: E402
from terms import fmt, size  # noqa: E402

BASES = {"exposed": 9100, "fresh": 4100}
HISTORIES = {"abs": ("abs",), "dist": ("dist",), "dem": ("dem",), "mixed": ("abs", "dist", "dem", "neutral")}
HIST_N, TEST_N = 120, 40
HIST_LO, HIST_HI = 8, 10
TEST_LO, TEST_HI = 8, 12
SNAPS = (30, 60, 120)

EXTRA = {"census6": Mode("census6", bootstrap=6), "census8": Mode("census8", bootstrap=8)}


def mode_of(name):
    return MODES.get(name) or EXTRA[name]


def history(name, base):
    fams = HISTORIES[name]
    seed = base + 10 * list(HISTORIES).index(name)
    return mixed_population(fams, seed, HIST_N, HIST_LO, HIST_HI) if len(fams) > 1 else \
        family_population(fams[0], seed, HIST_N, HIST_LO, HIST_HI)[0]


def tests(base):
    out = {}
    for i, f in enumerate(FAMILIES):
        out[f] = family_population(f, base + 500 + 10 * i, TEST_N, TEST_LO, TEST_HI)[0]
    return out


def supplied(src_laws, family="supplied"):
    L = Learner(MODES["none"])
    L.laws = [{"l": x["l"], "r": x["r"], "family": family, "lineage": {}} for x in src_laws]
    L._rebuild()
    return L


def ablated(learner, drop_prefix="experience"):
    L = Learner(MODES["none"])
    L.laws = [x for x in learner.laws if not x["family"].startswith(drop_prefix)]
    L._rebuild()
    return L


def evaluate_all(L, tset, oracle):
    res, tot_min, tot_n, tot_wrong = {}, 0, 0, 0
    for f, targets in tset.items():
        r = evaluate_frozen(L, targets, oracle)
        res[f] = {"minimal_rate": round(r["minimal_rate"], 4), "wrong": r["wrong"], "excess": round(r["mean_excess"], 3)}
        tot_min += r["minimal"]
        tot_n += r["targets"]
        tot_wrong += r["wrong"]
    res["_pooled"] = {"minimal_rate": round(tot_min / tot_n, 4), "wrong": tot_wrong, "targets": tot_n}
    return res


def firing(L, tset):
    """Counts rule applications by family over the test targets (execution-time dependency)."""
    from pattern import matches2, rewrite_root
    counts = {}
    idx = L.idx
    c = Cost()

    def norm(t):
        from terms import ATOM, NOT, binop, neg, substitute
        if t[0] == ATOM:
            return t
        t = neg(norm(t[1])) if t[0] == NOT else binop(t[0], norm(t[1]), norm(t[2]))
        for l, r in idx.get(t[0], ()):
            if size(l) > size(t):
                continue
            for env in matches2(l, t, {}):
                fam = next(x["family"] for x in L.laws if x["l"] == l and x["r"] == r)
                counts[fam] = counts.get(fam, 0) + 1
                return norm(substitute(r, env))
        return t

    for ts in tset.values():
        for t in ts:
            norm(t)
    return counts


def overlap(hist, tset, oracle):
    """Exact-term and semantic-class overlap between a history and each test family."""
    hterms = set(hist)
    hcls = {oracle.sig(t) for t in hist}
    out = {}
    for f, ts in tset.items():
        out[f] = {"term": sum(t in hterms for t in ts) / len(ts), "class": sum(oracle.sig(t) in hcls for t in ts) / len(ts)}
    return out


def memo_answers(tset, oracle):
    """A0b: bounded exact memo (peephole on a depth-6 table) used as the answer procedure itself."""
    from learner import Improver
    imp = Improver()
    cost = Cost()
    tot = {"min": 0, "n": 0, "wrong": 0}
    for ts in tset.values():
        for t in ts:
            a = t
            while True:
                b = imp.improve(a, cost)
                if b is None:
                    break
                a = b
            ok = check(t, a, oracle.ws)
            tot["n"] += 1
            tot["wrong"] += not ok
            tot["min"] += ok and size(a) == oracle.min_size(t)
    return {"minimal_rate": round(tot["min"] / tot["n"], 4), "wrong": tot["wrong"], "cost": cost.as_dict()}


def run(stage, out_path, arms=None):
    base = BASES[stage]
    t0 = time.time()
    oracle = Oracle2()
    tset = tests(base)
    hists = {h: history(h, base) for h in HISTORIES}
    arms = arms or ["census7", "census6", "census8", "census7+whole", "whole", "au-raw", "au-shape", "au-typed",
                    "au-shape-rec2", "au-census", "au-multirep", "au-cond", "au-unverified", "none"]
    report = {"stage": stage, "base_seed": base, "oracle_depth": 12, "oracle_constructions": oracle.constructions,
              "history_size": HIST_N, "test_per_family": TEST_N, "sizes": {"history": [HIST_LO, HIST_HI], "test": [TEST_LO, TEST_HI]},
              "families": list(FAMILIES), "overlap": {h: overlap(ht, tset, oracle) for h, ht in hists.items()},
              "a0_exact_table": {"constructions": oracle.constructions, "note": "exact to depth 12 by construction; lifecycle cost reference"},
              "a0b_bounded_memo": memo_answers(tset, oracle), "arms": {}, "controls": {}}
    learners, snap_counts = {}, {}
    for h, ht in hists.items():
        for name in arms:
            L = Learner(mode_of(name), seed=base)
            recs, snaps = develop(L, ht, oracle, SNAPS)
            learners[(h, name)] = L
            snap_counts[(h, name)] = {k: v["laws"] for k, v in snaps.items()}
            ev = evaluate_all(L, tset, oracle)
            ab = evaluate_all(ablated(L), tset, oracle)["_pooled"] if any(x["family"].startswith("experience") for x in L.laws) else None
            report["arms"][f"{h}/{name}"] = {
                "history": h, "arm": name, "library": L.snapshot(), "acq": L.acq.as_dict(), "run_dev": L.run.as_dict(),
                "acq_seconds": round(L.t_acq, 3), "stats": L.stats, "trajectory": {str(k): {"laws": v["laws"], "window_minimal": v["window_minimal"]} for k, v in snaps.items()},
                "eval": ev, "eval_without_experience_laws": ab,
                "experience_gain": None if ab is None else round(ev["_pooled"]["minimal_rate"] - ab["minimal_rate"], 4)}
        print(h, "done", round(time.time() - t0, 1), flush=True)
    # causal controls on the AU learner (au-shape): reset, exchange, restore, possession, sham, random-census subset
    ctl = report["controls"]
    census_laws = learners[("abs", "census7")].laws
    rng = random.Random(base + 77)
    for h in HISTORIES:
        L = learners[(h, "au-shape")]
        n = len(L.laws)
        ctl[f"{h}/own"] = evaluate_all(L, tset, oracle)["_pooled"]
        ctl[f"{h}/reset"] = evaluate_all(Learner(MODES["none"]), tset, oracle)["_pooled"]
        ctl[f"{h}/supplied-copy"] = evaluate_all(supplied(L.laws), tset, oracle)["_pooled"]
        ctl[f"{h}/random-census-{n}"] = evaluate_all(supplied(rng.sample(census_laws, min(n, len(census_laws)))), tset, oracle)["_pooled"]
        others = [o for o in HISTORIES if o != h]
        ctl[f"{h}/exchange-from-{others[0]}"] = evaluate_all(supplied(learners[(others[0], "au-shape")].laws), tset, oracle)["_pooled"]
        ctl[f"{h}/census-laws-firing-on-tests"] = firing(supplied(census_laws, "census"), tset)
        ctl[f"{h}/own-laws-firing-on-tests"] = firing(supplied(L.laws, "supplied"), tset)
    # restored checkpoints (functionality follows accumulated experience), valid-irrelevant sham, large sizes
    from au import verify
    from census import learn as census_learn
    big = Census(3, semantic=False)
    big.extend_to(7)
    sham_pool = [(t, big.best[big.signature(t)]) for t in big.levels[7 - 1] if size(big.best[big.signature(t)]) < size(t)]
    xl = {f: [t for t in ts if size(t) >= 11] for f, ts in tset.items()}
    for h in HISTORIES:
        L = learners[(h, "au-shape")]
        for n, cnt in snap_counts[(h, "au-shape")].items():
            R = supplied(L.laws[:cnt])
            ctl[f"{h}/restore-checkpoint-{n}"] = evaluate_all(R, tset, oracle)["_pooled"]
        sham = []
        for l, r in rng.sample(sham_pool, len(sham_pool)):
            if verify(l, r, Cost())["status"] == "valid":
                sham.append({"l": l, "r": r})
            if len(sham) >= len(L.laws):
                break
        S = supplied(sham, "sham")
        ctl[f"{h}/sham-valid-irrelevant-{len(sham)}"] = evaluate_all(S, tset, oracle)["_pooled"]
        ctl[f"{h}/sham-firing"] = firing(S, tset)
        ctl[f"{h}/own-xl-sizes-11-12"] = evaluate_all(L, xl, oracle)["_pooled"]
        ctl[f"{h}/census7-xl-sizes-11-12"] = evaluate_all(learners[(h, "census7")], xl, oracle)["_pooled"]
    # history x test-family matrix for au-shape (does capability follow the history?)
    report["matrix_au_shape"] = {h: {f: v["minimal_rate"] for f, v in evaluate_all(learners[(h, "au-shape")], tset, oracle).items() if f != "_pooled"} for h in HISTORIES}
    report["matrix_none"] = {f: v["minimal_rate"] for f, v in evaluate_all(Learner(MODES["none"]), tset, oracle).items() if f != "_pooled"}
    report["elapsed_seconds"] = round(time.time() - t0, 1)
    pathlib.Path(out_path).write_text(json.dumps(report, indent=1, default=str) + "\n", encoding="utf-8", newline="\n")
    return report


def summarize(rep):
    print(f"{'arm':<28}{'laws':>5}{'acq.con':>9}{'acq.chk':>9}{'pooled':>8}{'wrong':>6}{'exp-gain':>9}")
    for k, a in rep["arms"].items():
        print(f"{k:<28}{a['library']['laws']:>5}{a['acq']['constructions']:>9}{a['acq']['checks']:>9}"
              f"{a['eval']['_pooled']['minimal_rate']:>8}{a['eval']['_pooled']['wrong']:>6}{str(a['experience_gain']):>9}")
    print("A0b bounded memo", rep["a0b_bounded_memo"]["minimal_rate"], rep["a0b_bounded_memo"]["wrong"])
    print("controls"); [print(" ", k, v) for k, v in rep["controls"].items() if "firing" not in k]


if __name__ == "__main__":
    rep = run(sys.argv[1], sys.argv[2], sys.argv[3].split(",") if len(sys.argv) > 3 else None)
    summarize(rep)
