"""AD-DF-04 amended M1 preflight (owner GO 2026-12-16, after the M1 FAIL review). Exposed generators only.

    python -B sidecar/ad4/m1_amended4.py <out.json> [n=300]

Scope (owner review items 1-2): Family U only (T_univ', T_test) plus the P_9 Tier-1 learnability check. Family C is
out of the unconditional gate. No sweep arm A-E, no R0-R4, no fresh seed, no predictions freeze.

Gates, evaluated per renaming on canonical forms (canon4.to_canonical; the raw term is never rewritten):
  T_univ' (Tier-2 target, amended P_9 family; 7 atoms):
    G1  essential atoms <= atoms present
    G2  census7 savings == 0
    G3  Local8 savings == 0
    G4  post-P_9 Local8 unlock > 0       (P_9 at the root, then Local8 on the result)
  T_test (Tier-3 held-out; 6 atoms):
    T1  census7 savings == 0
    T2  Local8 savings == 0
    T3  P_9 == 0                         (P_9 law absent from the census7 library; census7 savings on the P_9-shaped
                                          instance == 0)
    T4  D_univ removes 14 nodes (23 -> 9) and the D_univ rewrite is an identity on all 4^6 worlds
  P_9 Tier-1 (4 atoms, the P_9 LHS on atomic U, V, W, X):
    P1  census7 savings on the LHS == 0  (census7-irreducible)
    P2  Local8 emits an equivalent term of size 5 (9 -> 5); equivalence checked on all 4^4 worlds
    P3  acquisition: a fresh exp learner (census bootstrap, verified AU) fed this Tier-1 instance acquires a law whose
        canonical (LHS, RHS) pair equals P_9's, and that law is a sound identity on all worlds.
Seeds: 30271 (T_univ'), 30272 (T_test), 30273 (P_9 Tier-1 instances and learners). Block 30000-30999, exposed.
"""
import json
import pathlib
import random
import sys
import time
from collections import Counter

HERE = pathlib.Path(__file__).resolve().parents[1]
for sub in ("ad", "ad2", "ad3", "ad4"):
    p = str(HERE / sub)
    if p not in sys.path:
        sys.path.insert(0, p)

import chasm4 as C  # noqa: E402
import run3  # noqa: E402
from canon4 import atoms, canon_rule, canon_term, to_canonical  # noqa: E402
from pattern import rebuild  # noqa: E402
from learner3 import M3  # noqa: E402
from learner4 import Answerer, Learner4  # noqa: E402
from pattern import Cost, matches2  # noqa: E402
from terms import STATES, fmt, size, substitute, truth  # noqa: E402

POOL = 12
SEEDS = {"T_univ_amended": 30271, "T_test": 30272, "P9_tier1": 30273}


def sound_on_all_worlds(t, a):
    import itertools
    names = sorted(atoms(t) | atoms(a))
    width = max(names) + 1
    for combo in itertools.product(STATES, repeat=len(names)):
        w = [STATES[0]] * width
        for n, s in zip(names, combo):
            w[n] = s
        if truth(t, w) != truth(a, w):
            return False
    return True


def local8_savings(sup, t):
    out = sup.improve(t, Cost())
    return 0 if out is None else size(t) - size(out)


def apply_root(pattern, t):
    L, R = pattern
    for env in matches2(L, t, {}):
        return substitute(R, env)
    return None


def census_laws_contain(cen, L, R):
    target = canon_rule(L, R)[0]
    return any(canon_rule(x["l"], x["r"])[0] == target for x in cen.learner.laws)


def gate_U(sup, cen, raw):
    t, _ = to_canonical(raw)
    written, _tr, _sig, ess = sup.analyse(t)
    a = cen.answer(t)
    c7 = size(t) - size(a)
    s8 = local8_savings(sup, t)
    p = apply_root(C.P9_pattern(), t)
    unlock = 0 if p is None else local8_savings(sup, p)
    return {"size": size(t), "essential": len(ess), "atoms_present": len(written),
            "G1": len(ess) <= len(written) <= POOL, "census7_savings": c7, "G2": c7 == 0,
            "Local8_savings": s8, "G3": s8 == 0,
            "P9_applies_at_root": p is not None, "P9_result_size": None if p is None else size(p),
            "post_P9_Local8_unlock": unlock, "G4": unlock > 0}


def gate_T(sup, cen, raw, p9_absent):
    t, _ = to_canonical(raw)
    a = cen.answer(t)
    c7 = size(t) - size(a)
    s8 = local8_savings(sup, t)
    d = apply_root(C.D_univ_pattern(), t)
    d_sav = 0 if d is None else size(t) - size(d)
    d_identity = d is not None and sound_on_all_worlds(t, d)
    p = apply_root(C.P9_pattern(), t)
    p_hop = None if p is None else size(p)
    unlock = None if p is None else local8_savings(sup, p)
    return {"size": size(t), "census7_savings": c7, "T1": c7 == 0, "Local8_savings": s8, "T2": s8 == 0,
            "P9_law_in_census": not p9_absent, "T3": (c7 == 0) and p9_absent,
            "D_univ_savings": d_sav, "D_univ_identity": d_identity, "T4": d_sav == 14 and d_identity,
            "info_P9_hop_size": p_hop, "info_post_P9_Local8_unlock": unlock}


def gate_P(sup, cen, raw):
    t, _ = to_canonical(raw)
    a = cen.answer(t)
    c7 = size(t) - size(a)
    out = sup.improve(t, Cost())
    s8 = 0 if out is None else size(t) - size(out)
    equiv = out is not None and sound_on_all_worlds(t, out)
    return {"size": size(t), "census7_savings": c7, "P1": c7 == 0,
            "Local8_output_size": None if out is None else size(out), "Local8_savings": s8,
            "Local8_output_equivalent": equiv, "P2": equiv and s8 == 4 and size(out) == 5,
            "Local8_output": None if out is None else fmt(out)}


def same_identity(l, r, PL, PR):
    """Learned law (l -> r) is P_9 up to renaming of atoms and up to associativity/commutativity of the RHS:
    the canonical LHS equals P_9's canonical LHS, the RHS is mapped by the same renaming, and it is truth-equal to
    P_9's RHS on all worlds of the canonical labels."""
    cl, pl = canon_term(l)
    cP, pP = canon_term(PL)
    if cl != cP or not atoms(r) <= set(dict(pl)):
        return False
    r_c = rebuild(r, dict(pl))
    PR_c = rebuild(PR, dict(pP))
    return sound_on_all_worlds(r_c, PR_c)


def acquire_P9(sup, raw):
    """Fresh exp learner (census bootstrap + verified AU) fed one Tier-1 instance; does it acquire P_9?"""
    L = Learner4(M3["exp"], sup, seed=SEEDS["P9_tier1"])
    before = sorted(canon_rule(x["l"], x["r"])[0] for x in L.laws)
    L.step(raw)
    target_L, target_R = C.P9_pattern()
    key = canon_rule(target_L, target_R)[0]
    learned = [x for x in L.laws if x["family"] != "census"]
    hits = [x for x in learned if same_identity(x["l"], x["r"], target_L, target_R)]
    strict = [x for x in learned if canon_rule(x["l"], x["r"])[0] == key]
    sound = all(sound_on_all_worlds(x["l"], x["r"]) for x in hits)
    new = [x["family"] for x in L.laws if canon_rule(x["l"], x["r"])[0] not in set(before)]
    return {"acquired": bool(hits), "sound": bool(hits) and sound, "new_laws": new,
            "acquired_strict_joint_canonical": bool(strict),
            "acquired_family": hits[0]["family"] if hits else None,
            "acquired_law": (fmt(hits[0]["l"]) + " -> " + fmt(hits[0]["r"])) if hits else None}


def main(out, n):
    t0 = time.perf_counter()
    run3.configure(4)
    sup = run3.get_support()
    cen = Answerer(Learner4(M3["census"], sup).library(), sup, name="census7")
    p9_absent = not census_laws_contain(cen, *C.P9_pattern())
    rngU, rngT, rngP = (random.Random(SEEDS[k]) for k in ("T_univ_amended", "T_test", "P9_tier1"))
    rows = {"T_univ_amended": [], "T_test": [], "P9_tier1": []}
    for _ in range(n):
        raw, names = C.gen_family_U_amended(rngU, POOL)
        rows["T_univ_amended"].append({"names": names, **gate_U(sup, cen, raw)})
        raw, names = C.gen_T_test(rngT, POOL)
        rows["T_test"].append({"names": names, **gate_T(sup, cen, raw, p9_absent)})
        raw, names = C.gen_P9_tier1(rngP, POOL)
        rows["P9_tier1"].append({"names": names, **gate_P(sup, cen, raw), **acquire_P9(sup, raw)})
    summary = {}
    checks = {"T_univ_amended": ["G1", "G2", "G3", "G4"], "T_test": ["T1", "T2", "T3", "T4"],
              "P9_tier1": ["P1", "P2", "acquired"]}
    for fam, rs in rows.items():
        k = len(rs)
        summary[fam] = {"n": k, **{c: sum(1 for r in rs if (r[c] if c != "acquired" else r["acquired"])) for c in checks[fam]}}
    summary["P9_tier1"]["sound_acquired"] = sum(1 for r in rows["P9_tier1"] if r["sound"])
    summary["P9_tier1"]["acquired_family"] = dict(Counter(r["acquired_family"] for r in rows["P9_tier1"]))
    summary["T_univ_amended"].update({
        "size_mean": sum(r["size"] for r in rows["T_univ_amended"]) / n,
        "census7_savings_mean": sum(r["census7_savings"] for r in rows["T_univ_amended"]) / n,
        "post_P9_unlock_mean": sum(r["post_P9_Local8_unlock"] for r in rows["T_univ_amended"]) / n})
    summary["T_test"].update({"size_mean": sum(r["size"] for r in rows["T_test"]) / n,
                              "D_univ_savings_mean": sum(r["D_univ_savings"] for r in rows["T_test"]) / n,
                              "P9_hop_size_mean": sum(r["info_P9_hop_size"] or 0 for r in rows["T_test"]) / n})
    m1_pass = all(summary[f][c] == n for f in checks for c in checks[f] if c != "acquired") and \
        summary["P9_tier1"]["acquired"] == n and summary["P9_tier1"]["sound_acquired"] == n
    result = {"stage": "AD-DF-04 amended M1 preflight (exposed generators, no fresh seed, no freeze)",
              "owner_go": "2026-12-16, exposed-only amended M1 preflight, local only",
              "families": "U (T_univ', T_test) and P_9 Tier-1; Family C excluded from the unconditional gate",
              "seeds": SEEDS, "block": [30000, 30999], "n": n,
              "P9_in_census_library": not p9_absent,
              "summary": summary, "M1_amended_pass": m1_pass,
              "seconds": round(time.perf_counter() - t0, 2), "rows": rows}
    pathlib.Path(out).write_text(json.dumps(result, indent=1, default=str) + "\n", encoding="utf-8", newline="\n")
    print(json.dumps({"summary": summary, "M1_amended_pass": m1_pass, "seconds": result["seconds"]}, indent=1))


if __name__ == "__main__":
    main(sys.argv[1], int(sys.argv[2]) if len(sys.argv) > 2 else 300)
