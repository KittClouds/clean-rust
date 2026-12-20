"""AD-DF-04 Family V sweeps: arms A-E and R0-R4 on held-out shapes (owner "Run the sweep", 2026-12-16).

    python -B sidecar/ad4/family_v_sweep.py <out.json> [histories=30]

Exposed seeds only (block 30000-30999). Protocol fixed in GR05-AD-DF-04-FAMILY-V-DESIGN.md section 6 before this run.
Primary: A minus C, nodes saved on held-out T3, 10 training shapes, bootstrap over histories. Held-out shapes share no D0
with training shapes of the same history. Histories whose natural background already taught P_9 are run but reported
separately. The sweep4 sham matches negated operands, which Family V contains, so a rule needing a double negation (always
removed by census7) replaces it.
"""
import json
import pathlib
import random
import sys
import time
from collections import defaultdict

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
import canon4  # noqa: E402
import chasm4 as C  # noqa: E402
import family_v as V  # noqa: E402
import sweep4 as S4  # noqa: E402
from pattern import Cost, index_rules, normalize2, shrinking  # noqa: E402
from terms import fmt, neg, size  # noqa: E402

SEEDS = {"fork": 30300, "replay": 30340, "natural_tests": 30700}
DOSES, N_TEST, N_PRE, N_FWD = (5, 10, 20), 20, 10, 10
ARMS, RARMS = "ABCDE", ("R0", "R1", "R2", "R3", "R4")
mean, ci, rng_for = S4.mean, S4.ci, S4.rng_for


def sham_rule():
    U, Vv, W, X = (C.A(i) for i in C.P9_VARS)
    return C.AND_(C.AND_(neg(neg(U)), Vv), C.AND_(C.OR_(U, W), X)), C.P9_rhs(U, Vv, X)


def find_parent(L, rng):
    """(index of P_9, True if natural background had already taught it)."""
    PL, PR = C.P9_pattern()
    for i, x in enumerate(L.laws):
        if x["family"] != "census" and S4.same_identity(x["l"], x["r"], PL, PR):
            return i, True
    return S4.acquire_parent(L, "learned", rng), False


def score(lib, sup, targets):
    """Per-target savings plus totals."""
    r = [S4.evaluate(lib, sup, [t], "x") for t in targets]
    return {"saved": mean([x["saved"] for x in r]), "helped": sum(x["saved"] > 0 for x in r), "per": [x["saved"] for x in r],
            "unsound": sum(x["unsound"] for x in r), "matches": sum(x["matches"] for x in r)}


def law_keys(L, ids):
    return {repr(canon4.canon_rule(L.laws[i]["l"], L.laws[i]["r"])[0]) for i in ids}


# ------------------------------------------------------------------------------------------------ A-E
def fork_history(sv, h, natural):
    seed = SEEDS["fork"] + h
    shapes, _ = V.generate(sv, f"{seed}:shapes", max(DOSES) + N_TEST)
    train, test = shapes[:max(DOSES)], shapes[max(DOSES):]
    own = [set(V.learnability(sv, s)["keys"]) for s in test]
    base = S4.Fork(S4.M3["exp"], sv.sup, seed=seed)
    for t in S4.background(seed, S4.BACKGROUND):
        base.step(t)
    Ls, p, known = {}, None, None
    for arm in "ABE":
        L = S4.fork(base)
        p, known = find_parent(L, rng_for(seed, S4.BACKGROUND, "tier1"))
        if p is None:
            return {"history": h, "P": "none"}
        if arm == "B":
            L.block_in_gaps([(L.laws[p]["l"], L.laws[p]["r"])])
        if arm == "E":
            L.replace_law(p, *sham_rule(), "sham")
        Ls[arm] = L
    row = {"history": h, "P": "background" if known else "tier1", "prefix_digest": base.digest(), "doses": {}}
    T3, bare = [s["T3"] for s in test], [s["T3_bare"] for s in test]
    for k, s in enumerate(train, 1):
        for L in Ls.values():
            L.step(s["T2"])
        if k not in DOSES:
            continue
        A = Ls["A"]
        D = S4.descendants(A, p)
        libs = {"A": A.library(), "B": Ls["B"].library(), "C": S4.drop_ids(A, D), "D": S4.drop_ids(A, {p}), "E": Ls["E"].library()}
        novel = [not (o & law_keys(A, D)) for o in own]
        row["doses"][k] = {"descendants": len(D), "D_sound": all(S4.sound_on_all_worlds(A.laws[i]["l"], A.laws[i]["r"]) for i in D),
                           "second_gen_B_E": [len(S4.descendants(Ls[a], p)) for a in "BE"], "novel": novel,
                           "T3": {a: score(x, sv.sup, T3) for a, x in libs.items()},
                           "T3_bare": {a: score(x, sv.sup, bare) for a, x in libs.items()},
                           "natural": {a: score(x, sv.sup, natural) for a, x in libs.items()}}
    row["census7_T3"] = score(sv.census, sv.sup, T3)["saved"]
    return row


# ------------------------------------------------------------------------------------------------ R0-R4
def select(arm, W, PL, fold, idx_before):
    if arm == "R0":
        return [], {}
    if arm == "R1":
        return W, {}
    q = S4.gap_keys(PL)
    exact = [w for w in W if q <= w["keys"]]
    if arm == "R2":
        return exact, {}
    qk = S4.vec_k(S4.descriptor(PL))
    ranked = sorted(W, key=lambda w: (-fold.score(w["folded"], qk), w["episode"]))
    chosen = {repr(w["desc"]) for w in ranked[:len(exact)]}     # R2's wake budget, exact descriptor ties included
    woken = [w for w in W if repr(w["desc"]) in chosen]
    if arm == "R3":
        return woken, {}
    groups, out, unknown, nodes = defaultdict(list), [], 0, 0
    for w in woken:
        groups[repr(w["desc"])].append(w)
    for g in groups.values():
        if len({w["residual"] for w in g}) == 1:
            out += g
            continue
        unknown += len(g)
        for w in g:
            nodes += size(w["raw"])
            if q <= S4.gap_keys(normalize2(canon4.to_canonical(w["raw"])[0], idx_before, Cost())):
                out.append(w)
    return sorted(out, key=lambda w: w["episode"]), {"unknown": unknown, "reread_nodes": nodes}


def replay_history(sv, h):
    seed = SEEDS["replay"] + h
    shapes, _ = V.generate(sv, f"{seed}:shapes", N_PRE + N_FWD + N_TEST)
    pre, fwd, test = shapes[:N_PRE], shapes[N_PRE:N_PRE + N_FWD], shapes[N_PRE + N_FWD:]
    nat = S4.background(seed, 29)
    stream = [("tier2", s["T2"]) for s in pre] + [("decoy", s["decoy"]) for s in pre] + [("natural", t) for t in nat[:20]]
    rng_for(seed, 0, "order").shuffle(stream)
    stream += [("natural", t) for t in nat[20:]]
    L = S4.Fork(S4.M3["exp"], sv.sup, seed=seed)
    bank, fold, write, blocked = S4.Witnesses(rng_for(seed, 0, "bank")), S4.Fold(), defaultdict(float), defaultdict(int)
    for ep, (kind, raw) in enumerate(stream, 1):
        if L.step(raw) is not None:
            continue
        residual = normalize2(canon4.to_canonical(raw)[0], L.idx, Cost())
        if len(sv.sup.analyse(residual)[3]) <= sv.sup.bound:
            continue
        blocked[kind] += 1
        t0 = time.perf_counter(); keys = S4.gap_keys(residual); t1 = time.perf_counter()
        d = S4.descriptor(residual); folded = fold.write(d); t2 = time.perf_counter()
        write["R2"] += t1 - t0
        write["R3"] += t2 - t1
        bank.add({"episode": ep, "kind": kind, "raw": raw, "residual": residual, "keys": keys, "motif": tuple(sorted(keys)),
                  "desc": d, "folded": folded, "text": fmt(raw)})
    write["R4"] = write["R3"]
    W, n0 = bank.all(), len(L.laws)
    p, known = find_parent(L, rng_for(seed, 50, "tier1"))
    if p is None:
        return {"history": h, "P": "none"}
    PL = L.laws[p]["l"]
    idx_before = index_rules([(x["l"], x["r"]) for i, x in enumerate(L.laws) if i != p])
    unlock = {w["episode"] for w in W if S4.contains_match(PL, w["residual"])}
    T3, arms = [s["T3"] for s in test], {}
    for arm in RARMS[h % 5:] + RARMS[:h % 5]:
        F = S4.fork(L)
        c0 = F.acq.as_dict()
        canon4.canon_term.cache_clear()                 # no arm inherits another's canonical forms
        t0 = time.perf_counter()
        chosen, info = select(arm, W, PL, fold, idx_before)
        for w in chosen:
            F.step(w["raw"])
        wake = time.perf_counter() - t0
        c1 = F.acq.as_dict()
        eps, D = {w["episode"] for w in chosen}, S4.descendants(F, p)
        curve = [score(F.library(), sv.sup, T3)]
        for s in fwd:                                   # ordinary Tier-2 arrivals after P, new shapes, same for every arm
            F.step(s["T2"])
            curve.append(score(F.library(), sv.sup, T3))
        arms[arm] = {"woken": len(chosen), "true_wakes": len(eps & unlock), "false_wakes": len(eps - unlock), "missed": len(unlock - eps),
                     "D_at_51": len(D), "curve": [x["saved"] for x in curve], "unsound": sum(x["unsound"] for x in curve),
                     "wake_seconds": wake, "write_seconds": write[arm], "lookups": c1["lookups"] - c0["lookups"],
                     "checks": c1["checks"] - c0["checks"], "candidates": c1["candidates"] - c0["candidates"], **info}
    return {"history": h, "P": "background" if known else "tier1", "laws_before_P": n0, "bank": len(W), "blocked": dict(blocked),
            "bank_kinds": {k: sum(w["kind"] == k for w in W) for k in ("tier2", "decoy", "natural")}, "unlockable": len(unlock),
            "spine_intact": all(fmt(w["raw"]) == w["text"] for w in W), "arms": arms}


# ------------------------------------------------------------------------------------------------ summaries
def summarise_fork(rows):
    out = {"histories": len(rows), "doses": {}}
    for k in DOSES:
        d = [r["doses"][k] for r in rows]
        diff = lambda tier, x, y: ci([a[tier][x]["saved"] - a[tier][y]["saved"] for a in d])  # noqa: E731
        nov = [mean([a["T3"]["A"]["per"][i] - a["T3"]["C"]["per"][i] for i, n in enumerate(a["novel"]) if n]) for a in d if any(a["novel"])]
        out["doses"][k] = {
            "descendants_mean": mean([a["descendants"] for a in d]), "descendants_min_max": [min(a["descendants"] for a in d), max(a["descendants"] for a in d)],
            "second_gen_rate": {"A": mean([a["descendants"] > 0 for a in d]), "B": mean([a["second_gen_B_E"][0] > 0 for a in d]), "E": mean([a["second_gen_B_E"][1] > 0 for a in d])},
            "D_sound": all(a["D_sound"] for a in d),
            **{f"{t}_saved": {a: mean([x[t][a]["saved"] for x in d]) for a in ARMS} for t in ("T3", "T3_bare", "natural")},
            "T3_helped_rate": {a: mean([x["T3"][a]["helped"] / N_TEST for x in d]) for a in ARMS},
            "T3_matches": {a: mean([x["T3"][a]["matches"] for x in d]) for a in ARMS},
            "natural_matches": {a: mean([x["natural"][a]["matches"] for x in d]) for a in ARMS},
            "A_minus_C": diff("T3", "A", "C"), "A_minus_B": diff("T3", "A", "B"), "A_minus_E": diff("T3", "A", "E"), "A_minus_D": diff("T3", "A", "D"),
            "bare_A_minus_C": diff("T3_bare", "A", "C"), "natural_A_minus_C": diff("natural", "A", "C"),
            "histories_A_above_C": sum(a["T3"]["A"]["saved"] > a["T3"]["C"]["saved"] for a in d),
            "novel_share": mean([mean(a["novel"]) for a in d]), "novel_A_minus_C": ci(nov),
            "unsound": sum(v["unsound"] for a in d for t in ("T3", "T3_bare", "natural") for v in a[t].values())}
    out["census7_T3"] = mean([r["census7_T3"] for r in rows])
    return out


def summarise_replay(rows):
    out = {"histories": len(rows), "bank_mean": mean([r["bank"] for r in rows]), "unlockable_mean": mean([r["unlockable"] for r in rows]),
           "bank_kinds": {k: mean([r["bank_kinds"][k] for r in rows]) for k in ("tier2", "decoy", "natural")},
           "blocked_mean": mean([sum(r["blocked"].values()) for r in rows]), "spine_intact": all(r["spine_intact"] for r in rows), "arms": {}}
    for a in RARMS:
        v = [r["arms"][a] for r in rows]
        s = {k: mean([x[k] for x in v]) for k in ("woken", "true_wakes", "false_wakes", "missed", "D_at_51", "wake_seconds", "write_seconds", "lookups", "checks", "candidates")}
        s["curve"] = [mean([x["curve"][i] for x in v]) for i in range(N_FWD + 1)]
        s["gain_over_R0"] = [ci([r["arms"][a]["curve"][i] - r["arms"]["R0"]["curve"][i] for r in rows]) for i in range(N_FWD + 1)]
        s["unsound"], s["reread_nodes"] = sum(x["unsound"] for x in v), mean([x.get("reread_nodes", 0) for x in v])
        s["minus_R2_at_51"] = ci([r["arms"][a]["curve"][0] - r["arms"]["R2"]["curve"][0] for r in rows])
        s["seconds_minus_R2"] = ci([r["arms"][a]["wake_seconds"] + r["arms"][a]["write_seconds"] - r["arms"]["R2"]["wake_seconds"] - r["arms"]["R2"]["write_seconds"] for r in rows])
        out["arms"][a] = s
    target = out["arms"]["R2"]["curve"][0]
    out["R0_arrivals_to_match_R2_at_51"] = next((i for i, x in enumerate(out["arms"]["R0"]["curve"]) if x >= target), None)
    return out


def main(out, n):
    t0 = time.perf_counter()
    sv = V.Solver()
    sv.census = S4.Learner4(S4.M3["census"], sv.sup).library()
    sl, sr = sham_rule()
    assert shrinking(sl, sr) and S4.sound_on_all_worlds(sl, sr)
    probe, _ = V.generate(sv, 30800, 60)
    assert not any(S4.contains_match(sl, s[t]) for s in probe for t in ("T2", "T3", "T3_bare", "decoy"))
    natural = [t for _f, t in S4.run3.flat(S4.run3.make_tests(SEEDS["natural_tests"], 10, S4.run3.NATURAL_FAMILIES))]
    F, R = [], []
    for h in range(n):
        F.append(fork_history(sv, h, natural))
        R.append(replay_history(sv, h))
        print(h, round(time.perf_counter() - t0), flush=True)
    part = lambda rows, p: [r for r in rows if r["P"] == p]  # noqa: E731
    res = {"stage": "AD-DF-04 Family V sweeps (exposed, no fresh seed, no freeze)", "seeds": SEEDS, "histories": n,
           "protocol": {"background": S4.BACKGROUND, "doses": DOSES, "held_out": N_TEST, "pre_P_shapes": N_PRE, "forward_shapes": N_FWD, "bank": S4.BANK},
           "sham": fmt(sl) + " -> " + fmt(sr),
           "P_source": {"fork": {p: len(part(F, p)) for p in ("tier1", "background", "none")}, "replay": {p: len(part(R, p)) for p in ("tier1", "background", "none")}},
           "fork": summarise_fork(part(F, "tier1")), "replay": summarise_replay(part(R, "tier1")),
           "fork_P_from_background": summarise_fork(part(F, "background")) if part(F, "background") else None,
           "replay_P_from_background": summarise_replay(part(R, "background")) if part(R, "background") else None,
           "seconds": round(time.perf_counter() - t0, 1), "fork_rows": F, "replay_rows": R}
    pathlib.Path(out).write_text(json.dumps(res) + "\n", encoding="utf-8", newline="\n")
    print(json.dumps({k: res[k] for k in ("P_source", "fork", "seconds")}, indent=None))
    r = res["replay"]
    print({k: v for k, v in r.items() if k != "arms"})
    for a, x in r["arms"].items():
        print(a, json.dumps(x))


if __name__ == "__main__":
    main(sys.argv[1], int(sys.argv[2]) if len(sys.argv) > 2 else 30)
