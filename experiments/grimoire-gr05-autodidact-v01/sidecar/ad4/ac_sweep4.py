"""Family V rerun with the bracketing-independent learner, on the histories and shapes of family-v-sweep-exposed-a001.

    python -B sidecar/ad4/ac_sweep4.py <out.json> [histories=30]

Arms B-E and R0-R4 fork on the acquisition of P_9. If Tier-1 leaves no gap, P_9 is never acquired and those arms do not
exist; this is checked in every history. What can be measured on the same targets:
  census   AC census7 bootstrap, no experience
  exp      AC learner: 60 background tasks, Tier-1, then 5 / 10 / 20 training shapes
  blocked  as exp, but gaps are built with census7 laws only (general form of arm B)
  L8       exp at 20 shapes plus Local8 over regions at inference (reference, not a library arm)
  old_A    arm A of the earlier sweep, per-target savings read from its receipt
"""
import json
import pathlib
import random
import sys
import time

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
import ac4 as X  # noqa: E402
import chasm4 as C  # noqa: E402
import family_v as V  # noqa: E402
import family_v_sweep as FS  # noqa: E402
import sweep4 as S4  # noqa: E402
from support import evaluator_equivalent  # noqa: E402
from terms import fmt, size  # noqa: E402

OLD = pathlib.Path(__file__).resolve().parents[2] / "receipts4/family-v-sweep-exposed-a001.json"
mean, ci, TIERS = S4.mean, S4.ci, ("T3", "T3_bare", "natural")


def score(fn, targets):
    cost, t0 = X.Cost(), time.perf_counter()
    ans = [fn(t, cost) for t in targets]
    sec = time.perf_counter() - t0
    ok = [evaluator_equivalent(t, a, random.Random(0), samples=64) for t, a in zip(targets, ans)]
    per = [size(t) - size(a) if o else 0 for t, a, o in zip(targets, ans, ok)]
    return {"saved": mean(per), "per": per, "unsound": ok.count(False), "seconds": sec, "matches": cost.matches}


def lib(rules, sup=None):
    return lambda t, c: X.answer(rules, t, c, sup)


def history(sv, h, natural, old):
    seed = FS.SEEDS["fork"] + h
    shapes, _ = V.generate(sv, f"{seed}:shapes", max(FS.DOSES) + FS.N_TEST)
    train, test = shapes[:max(FS.DOSES)], shapes[max(FS.DOSES):]
    targets = {"T3": [s["T3"] for s in test], "T3_bare": [s["T3_bare"] for s in test], "natural": natural}
    E, B = X.ACLearner(sv.sup, seed=seed), X.ACLearner(sv.sup, seed=seed, gap_uses_learned=False)
    n_census = len(E.laws)
    for t in S4.background(seed, S4.BACKGROUND):
        E.step(t), B.step(t)
    bg = len(E.laws) - n_census
    t1 = C.gen_P9_tier1(S4.rng_for(seed, S4.BACKGROUND, "tier1"))[0]
    tier1_gap = E.step(t1) is not None
    B.step(t1)
    cen = E.census_rules
    T2 = [s["T2"] for s in shapes]
    c2 = score(lib(cen), T2)
    row = {"history": h, "old_P": old["P"], "background_laws": bg, "tier1_gap": tier1_gap,
           "T2": {"n": len(T2), "shrunk_by_census": sum(x > 0 for x in c2["per"]), "census_saved": c2["saved"],
                  "Local8_region_before_any_law": sum(X.improve(sv.sup, X.flat(t), X.Cost()) is not None for t in T2)},
           "census": {k: score(lib(cen), v) for k, v in targets.items()},
           "old_census7": {k: score(lambda t, c: S4.Answerer(sv.census, sv.sup).answer(t), v) for k, v in targets.items()},
           "prefix": {k: score(lib(E.rules), v) for k, v in targets.items()}, "doses": {}}
    gaps = 0
    for k, s in enumerate(train, 1):
        gaps += E.step(s["T2"]) is not None
        B.step(s["T2"])
        if k in FS.DOSES:
            learned = range(n_census, len(E.laws))
            row["doses"][k] = {
                "T2_gaps": gaps, "laws": len(learned), "laws_from_shapes": len(learned) - bg, "blocked_laws": len(B.laws) - n_census,
                "lineage_uses_learned": sum(any(p >= n_census for p in E.laws[i]["lineage"]["parent_rewrites_of_gap"]) for i in learned),
                "sound": all(S4.sound_on_all_worlds(E.laws[i]["l"], E.laws[i]["r"]) for i in learned),
                "exp": {t: score(lib(E.rules), v) for t, v in targets.items()},
                "blocked": {t: score(lib(B.rules), v) for t, v in targets.items()},
                "old_A": {t: {"saved": old["doses"][str(k)][t]["A"]["saved"], "per": old["doses"][str(k)][t]["A"]["per"]} for t in TIERS}}
    row["L8"] = {t: score(lib(E.rules, sv.sup), v) for t, v in targets.items()}
    row["law_text"] = [fmt(E.laws[i]["l"]) + " -> " + fmt(E.laws[i]["r"]) for i in range(n_census, len(E.laws))]
    return row


def replay_premise(sv, h):
    """Same pre-P stream as R0-R4: is any Tier-2 task still waiting for a later key?"""
    seed = FS.SEEDS["replay"] + h
    shapes, _ = V.generate(sv, f"{seed}:shapes", FS.N_PRE + FS.N_FWD + FS.N_TEST)
    nat = S4.background(seed, 29)
    E = X.ACLearner(sv.sup, seed=seed)
    for t in nat[:20]:
        E.step(t)
    shrunk = sum(size(X.answer(E.rules, s["T2"], X.Cost())) < size(s["T2"]) for s in shapes[:FS.N_PRE])
    for s in shapes[:FS.N_PRE]:
        E.step(s["T2"])
    return {"history": h, "pre_T2": FS.N_PRE, "pre_T2_shrunk_on_arrival": shrunk,
            "tier1_gap": E.step(C.gen_P9_tier1(S4.rng_for(seed, 50, "tier1"))[0]) is not None}


def main(out, n):
    t0 = time.perf_counter()
    sv = V.Solver()
    sv.census = S4.Learner4(S4.M3["census"], sv.sup).library()
    natural = [t for _f, t in S4.run3.flat(S4.run3.make_tests(FS.SEEDS["natural_tests"], 10, S4.run3.NATURAL_FAMILIES))]
    old = json.loads(OLD.read_text(encoding="utf-8"))["fork_rows"]
    rows, prem = [], []
    for h in range(n):
        rows.append(history(sv, h, natural, old[h]))
        prem.append(replay_premise(sv, h))
        print(h, round(time.perf_counter() - t0), flush=True)
    d = lambda f: ci([f(r) for r in rows])  # noqa: E731
    S = {"histories": n, "tier1_gap": sum(r["tier1_gap"] for r in rows), "T2_total": sum(r["T2"]["n"] for r in rows),
         "T2_shrunk_by_census": sum(r["T2"]["shrunk_by_census"] for r in rows), "T2_census_saved": mean([r["T2"]["census_saved"] for r in rows]),
         "T2_Local8_region_before_any_law": sum(r["T2"]["Local8_region_before_any_law"] for r in rows),
         "replay": {"pre_T2": sum(p["pre_T2"] for p in prem), "shrunk_on_arrival": sum(p["pre_T2_shrunk_on_arrival"] for p in prem), "tier1_gap": sum(p["tier1_gap"] for p in prem)},
         "saved": {t: {"old_census7": mean([r["old_census7"][t]["saved"] for r in rows]), "census": mean([r["census"][t]["saved"] for r in rows]),
                       "prefix": mean([r["prefix"][t]["saved"] for r in rows]),
                       **{f"exp_{k}": mean([r["doses"][k]["exp"][t]["saved"] for r in rows]) for k in FS.DOSES},
                       **{f"blocked_{k}": mean([r["doses"][k]["blocked"][t]["saved"] for r in rows]) for k in FS.DOSES},
                       **{f"old_A_{k}": mean([r["doses"][k]["old_A"][t]["saved"] for r in rows]) for k in FS.DOSES},
                       "L8": mean([r["L8"][t]["saved"] for r in rows])} for t in TIERS},
         "contrasts": {t: {**{f"exp_minus_census_{k}": d(lambda r: r["doses"][k]["exp"][t]["saved"] - r["census"][t]["saved"]) for k in FS.DOSES},
                           **{f"exp_minus_prefix_{k}": d(lambda r: r["doses"][k]["exp"][t]["saved"] - r["prefix"][t]["saved"]) for k in FS.DOSES},
                           **{f"exp_minus_blocked_{k}": d(lambda r: r["doses"][k]["exp"][t]["saved"] - r["doses"][k]["blocked"][t]["saved"]) for k in FS.DOSES},
                           **{f"census_minus_old_A_{k}": d(lambda r: r["census"][t]["saved"] - r["doses"][k]["old_A"][t]["saved"]) for k in FS.DOSES}} for t in TIERS},
         "targets_where_old_A20_beats_census": sum(a > b for r in rows for a, b in zip(r["doses"][20]["old_A"]["T3"]["per"], r["census"]["T3"]["per"])),
         "targets_where_exp20_beats_census": {t: sum(a > b for r in rows for a, b in zip(r["doses"][20]["exp"][t]["per"], r["census"][t]["per"])) for t in TIERS},
         "targets_where_exp20_loses_to_census": {t: sum(a < b for r in rows for a, b in zip(r["doses"][20]["exp"][t]["per"], r["census"][t]["per"])) for t in TIERS},
         "laws": {k: {q: mean([r["doses"][k][q] for r in rows]) for q in ("T2_gaps", "laws", "laws_from_shapes", "blocked_laws", "lineage_uses_learned")} for k in FS.DOSES},
         "laws_sound": all(r["doses"][k]["sound"] for r in rows for k in FS.DOSES),
         "unsound": sum(x[t]["unsound"] for r in rows for x in [r["census"], r["prefix"], r["L8"], r["old_census7"]] + [r["doses"][k][a] for k in FS.DOSES for a in ("exp", "blocked")] for t in TIERS),
         "ms_per_target": {t: {a: 1000 * mean([r[a][t]["seconds"] / len(r[a][t]["per"]) for r in rows]) for a in ("old_census7", "census", "L8")} for t in TIERS},
         "seconds": round(time.perf_counter() - t0, 1)}
    res = {"stage": "AD-DF-04 Family V rerun, bracketing-independent learner (exposed, no fresh seed, no freeze)", "summary": S, "rows": rows, "replay_premise": prem}
    pathlib.Path(out).write_text(json.dumps(res) + "\n", encoding="utf-8", newline="\n")
    print(json.dumps(S, indent=1))


if __name__ == "__main__":
    main(sys.argv[1], int(sys.argv[2]) if len(sys.argv) > 2 else 30)
