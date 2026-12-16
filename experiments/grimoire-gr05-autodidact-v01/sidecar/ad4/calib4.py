"""AD-DF-04 exposed calibration screens (brief section 6, M1-M16). Exposed generators only; no fresh seed; no freeze.

    python -B sidecar/ad4/calib4.py <out.json>

Fail-closed rule (brief section 4, t=0 gates): the M1 preflight failed (receipts4/m1-preflight-exposed-a001.json), so NO
chasm sweep is run. Blocked by M1: M3-M8, M13, M15, M16, and the chasm-tail half of M10.
Run here:
  M11 DIALECTICA joint probes vs G1/G2/G3 on D_3 and D_cond (exact truth tables, deterministic).
  M12 VINCULUM bookkeeping control on a synthetic provenance DAG (deterministic; not a learner test).
  M14 key-tie construction on planted (T_match, T_decoy) pairs with the Lossless Spine (raw trees never rewritten).
  M9/M10 router recall and billed wall-clock on NATURAL targets only (learned exp laws, natural test families).
  M2 soundness on NATURAL targets only (census7, exp, exp + inference). M3 is blocked (needs Family C).
Seed block 30000-30999 (receipts4/seed-ledger-ad4-cal.json).
"""
import itertools
import json
import pathlib
import random
import statistics
import subprocess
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
from canon4 import atoms, to_canonical  # noqa: E402
from learner3 import M3  # noqa: E402
from learner4 import Answerer, Learner4  # noqa: E402
from pattern import Cost, index_rules, matches2, normalize2  # noqa: E402
from terms import AND, ATOM, NOT, OR, STATES, binop, fmt, neg, size, substitute, truth  # noqa: E402
from terms import fmt  # noqa: E402,F811

BLOCK = (30000, 30999)
SEEDS = {"M1_chasm_generator": 30261, "M2_M9_M10_natural_history": 30100, "M2_M9_M10_natural_tests_base": 30400,
         "M14_planted_pairs": 30500}
KIDX = {NOT: 0, AND: 1, OR: 2}
HIST_STEPS, TESTS_PER_FAMILY, REPEATS = 240, 40, 5
SIZE_CAP, CNT_CAP = 16, 8


# ----------------------------------------------------------------------------------------------- shared helpers
def worlds_of(k):
    return list(itertools.product(STATES, repeat=k))


def split(L, R, k):
    valid, invalid = [], []
    for w in worlds_of(k):
        ww = list(w)
        (valid if truth(L, ww) == truth(R, ww) else invalid).append(w)
    return valid, invalid


def proj_detect(valid, invalid, subset):
    realised = {tuple(w[i] for i in subset) for w in valid}
    return sum(1 for w in invalid if tuple(w[i] for i in subset) not in realised)


def inside_rectangles(valid, k):
    vset = set(valid)
    subsets = [s for r in range(1, 5) for s in itertools.combinations(STATES, r)]
    found = {}
    for choice in itertools.product(subsets, repeat=k):
        ws = frozenset(itertools.product(*choice))
        if ws and ws <= vset:
            found.setdefault(ws, choice)
    return found


def exact_min_cover(universe, sets):
    """Branch and bound over valid-only maximal rectangles, seeded by a greedy bound."""
    universe = frozenset(universe)
    greedy, unc = [], set(universe)
    while unc:
        pick = max(sets, key=lambda s: len(s & unc))
        greedy.append(pick)
        unc -= pick
    best = [list(greedy)]

    def rec(unc_, chosen):
        if not unc_:
            if len(chosen) < len(best[0]):
                best[0] = list(chosen)
            return
        if len(chosen) + 1 >= len(best[0]):
            return
        x = min(unc_)
        for ws in sets:
            if x in ws:
                rec(unc_ - ws, chosen + [ws])

    rec(universe, [])
    return best[0]


# ----------------------------------------------------------------------------------------------- M11
def m11():
    L3, R3 = C.D3_pair()
    v3, i3 = split(L3, R3, 3)
    rect = inside_rectangles(v3, 3)
    maximal = [ws for ws in rect if not any(ws < o for o in rect)]
    cover = exact_min_cover(v3, maximal)
    union = frozenset().union(*cover)
    d3 = {
        "worlds": 64, "valid": len(v3), "invalid": len(i3),
        "G1_single_atom_probe_detections": {str(i): proj_detect(v3, i3, (i,)) for i in range(3)},
        "G3_pairwise_projection_detections": {str(s): proj_detect(v3, i3, s) for s in itertools.combinations(range(3), 2)},
        "G1_largest_valid_only_rectangle": max(len(ws) for ws in rect),
        "G2_CEGIS_cover_size_exact": len(cover),
        "DIALECTICA_5rect_cover_detections": sum(1 for w in i3 if w not in union),
        "DIALECTICA_valid_rejected_by_guard": sum(1 for w in v3 if w not in union),
        "maximal_valid_rectangles": len(maximal),
    }
    Ld, Rd = C.Dcond_pair()
    vd, idd = split(Ld, Rd, 4)
    dc = {
        "worlds": 256, "valid": len(vd), "invalid": len(idd),
        "G3_pairwise_projection_detections": {str(s): proj_detect(vd, idd, s) for s in itertools.combinations(range(4), 2)},
        "triple_projection_detections": {str(s): proj_detect(vd, idd, s) for s in itertools.combinations(range(4), 3)},
        "DIALECTICA_4literal_probe_detections": proj_detect(vd, idd, (0, 1, 2, 3)),
        "DIALECTICA_valid_rejected_by_guard": 0,
        "note": "guard = the 16 exact invalid literal assignments (one probe each); no cover search on 4 atoms",
    }
    return {"D3": d3, "Dcond": dc}


# ----------------------------------------------------------------------------------------------- M12
def m12():
    """Synthetic provenance DAG (bookkeeping control, not a learner test). B is one unguarded bad parent with five
    syntactic children (IS_DERIVED=1); I1-I3 are independent IS_DERIVED=0 laws."""
    parent = {f"C{i}": "B" for i in range(1, 6)}
    children_of = {"B": list(parent)}
    indep = ["I1", "I2", "I3"]

    def root(n):
        while n in parent:
            n = parent[n]
        return n

    fam = ["B"] + list(parent)
    unguarded_before = 1
    unguarded_after = len(fam)                       # every syntactic child counted as one corroboration
    vinc_roots = {root(n) for n in fam}              # VINCULUM: independent evidential roots of the family
    retracted, stack = set(), ["B"]                  # counterexample to B: cascade over the DAG
    while stack:
        n = stack.pop()
        if n in retracted:
            continue
        retracted.add(n)
        stack.extend(children_of.get(n, []))
    collateral = sorted(set(indep) & retracted)
    return {"unguarded_corroboration_before": unguarded_before, "unguarded_corroboration_after": unguarded_after,
            "VINCULUM_independent_roots": len(vinc_roots), "children": 5,
            "children_retracted_on_one_counterexample": len(retracted - {"B"}),
            "collateral_loss_IS_DERIVED0": len(collateral)}


# ----------------------------------------------------------------------------------------------- M1 mechanism
def m1_mechanism(sup):
    """Why M1's census7 gate fails: census7 already reproduces the parent law P (up to renaming), so P is not census7-blind."""
    from m1_preflight import apply_P_at_root, sound_on_all_worlds
    from canon4 import to_canonical as canon
    cen = Answerer(Learner4(M3["census"], sup).library(), sup, name="census7")
    L, R = C.P_pattern()
    ans = cen.answer(L)
    out = {"census7_of_P_LHS": fmt(ans), "census7_of_P_LHS_sound_all_worlds": sound_on_all_worlds(L, ans),
           "census7_of_P_LHS_equals_P_RHS_up_to_renaming": canon(ans)[0] == canon(R)[0], "P_RHS": fmt(R)}
    for name, t in (("T_univ", C.T_univ(*(C.A(i) for i in range(6)))), ("T_cond", C.T_cond(*(C.A(i) for i in range(6))))):
        ct = canon(t)[0]
        a, p = cen.answer(ct), apply_P_at_root(ct)
        out[name] = {"size_raw": size(t), "census7_size": size(a), "P_result_size": size(p),
                     "census7_equals_P_result_up_to_renaming": canon(a)[0] == canon(p)[0]}
    d = C.Dcond_pair()[0]
    out["D_cond_LHS_local8_savings"] = size(d) - (size(sup.improve(d, Cost())) if sup.improve(d, Cost()) is not None else size(d))
    return out


# ----------------------------------------------------------------------------------------------- M14
def feat(t):
    cnt = [0, 0, 0]

    def walk(x, d):
        if x[0] == ATOM:
            return 1, d
        cnt[KIDX[x[0]]] += 1
        s, dm = 1, d
        for c in x[1:]:
            cs, cd = walk(c, d + 1)
            s += cs
            dm = max(dm, cd)
        return s, dm

    s, depth = walk(t, 0)
    return s, depth, tuple(cnt)


def leaf_histogram(t):
    c = Counter()

    def walk(x):
        if x[0] == ATOM:
            c[x[1]] += 1
            return
        for y in x[1:]:
            walk(y)

    walk(t)
    return tuple(sorted(c.values()))


def skeleton(t, plies=3):
    """Name-free root skeleton, e.g. NOT(_ OR _) OR NOT(_ OR _). Children are sorted: binop orders operands by atom id,
    so an unsorted shape would depend on names rather than on structure."""
    if t[0] == ATOM:
        return "_"
    if plies == 1:
        return "_"
    if t[0] == NOT:
        return "NOT(" + skeleton(t[1], plies - 1) + ")"
    kids = sorted([skeleton(t[1], plies - 1), skeleton(t[2], plies - 1)])
    return "(" + kids[0] + " " + fmt_op(t[0]) + " " + kids[1] + ")"


def fmt_op(op):
    return {NOT: "!", AND: "&", OR: "|"}[op]


def descriptor(t):
    s, depth, cnt = feat(t)
    return {"size": s, "depth_edges": depth, "NOT_AND_OR": cnt, "leaf_hist": leaf_histogram(t), "skeleton": skeleton(t)}


def motif_key(t):
    """Gap-coded structural posting key: proper subterms (non-atoms) that occur at least twice."""
    counts = Counter()

    def walk(x, top):
        if x[0] == ATOM:
            return
        if not top:
            counts[x] += 1
        for c in x[1:]:
            walk(c, False)

    walk(t, True)
    return frozenset(k for k, v in counts.items() if v >= 2)


def m14(n_pairs=200):
    rng = random.Random(SEEDS["M14_planted_pairs"])
    variants = {"struct": "X2 = e&(d&g) (same shape and atom multiset as X)", "alt": "X2 = d&(e&h) (brief alternative)"}
    rows = {v: [] for v in variants}
    for _ in range(n_pairs):
        a, b, c, d, e, g, h = rng.sample(range(12), 7)
        X = binop(AND, C.A(d), binop(AND, C.A(e), C.A(g)))
        Va = binop(AND, C.A(a), binop(OR, C.A(b), C.A(c)))
        Vb = binop(AND, C.A(b), binop(OR, C.A(a), C.A(c)))
        T_match = binop(OR, neg(binop(OR, X, Va)), neg(binop(OR, X, Vb)))
        spine = {"T_match": T_match}
        P_L = C.P_pattern()[0]
        p_match = any(True for _ in matches2(P_L, T_match, {}))
        for v in variants:
            X2 = binop(AND, C.A(e), binop(AND, C.A(d), C.A(g))) if v == "struct" else binop(AND, C.A(d), binop(AND, C.A(e), C.A(h)))
            T_decoy = binop(OR, neg(binop(OR, X, Va)), neg(binop(OR, X2, Vb)))
            spine["T_decoy"] = T_decoy
            p_decoy = any(True for _ in matches2(P_L, T_decoy, {}))
            tie = descriptor(T_match) == descriptor(T_decoy)
            key_tie = motif_key(T_match) == motif_key(T_decoy)
            # R4: on a descriptor tie emit UNKNOWN, reread the raw Spine entries (billed in nodes) and compare keys
            reread = size(spine["T_match"]) + size(spine["T_decoy"])
            r4_sep = motif_key(spine["T_match"]) != motif_key(spine["T_decoy"])
            rows[v].append({"P_unlocks_match": p_match, "P_unlocks_decoy": p_decoy, "R3_tie": tie,
                            "R2_key_tie_false_wake": key_tie, "R4_separates_after_reread": r4_sep,
                            "R4_reread_nodes": reread if tie else 0})
    out = {}
    for v, rs in rows.items():
        k = len(rs)
        out[v] = {"variant": variants[v], "pairs": k,
                  "P_unlocks_match_rate": sum(r["P_unlocks_match"] for r in rs) / k,
                  "P_unlocks_decoy_rate": sum(r["P_unlocks_decoy"] for r in rs) / k,
                  "R3_tie_rate": sum(r["R3_tie"] for r in rs) / k,
                  "R2_false_wake_rate": sum(r["R2_key_tie_false_wake"] for r in rs) / k,
                  "R2_separation_rate": 1 - sum(r["R2_key_tie_false_wake"] for r in rs) / k,
                  "R4_separation_rate": sum(r["R4_separates_after_reread"] for r in rs) / k,
                  "R4_mean_reread_nodes_on_tie": statistics.mean(r["R4_reread_nodes"] for r in rs if r["R3_tie"]) if any(r["R3_tie"] for r in rs) else None}
    out["raw_spine"] = "terms are immutable tuples; canonical forms are never written back (derived index only)"
    return out


# ----------------------------------------------------------------------------------------------- M9 / M10
def bits_from(s, cnt):
    b = 0
    for j in range(min(s, SIZE_CAP)):
        b |= 1 << j
    for k in range(3):
        for j in range(min(cnt[k], CNT_CAP)):
            b |= 1 << (SIZE_CAP + k * CNT_CAP + j)
    return b


def avail_of(t):
    s, _d, cnt = feat(t)
    return bits_from(s, cnt)


def build_router(rules):
    shards = {}
    for i, (l, r) in enumerate(rules):
        if l[0] == ATOM:
            raise ValueError("atom-rooted rule")
        s, _d, cnt = feat(l)
        shards.setdefault(l[0], []).append((i, bits_from(s, cnt), l, r))
    return shards


def router_candidates(shards, kind, avail):
    return [(i, l, r) for (i, req, l, r) in shards.get(kind, ()) if req & ~avail == 0]


def norm_always(t, rules, st):
    if t[0] == ATOM:
        return t
    t = neg(norm_always(t[1], rules, st)) if t[0] == NOT else binop(t[0], norm_always(t[1], rules, st), norm_always(t[2], rules, st))
    for l, r in rules:
        if size(l) > size(t):
            continue
        st["matches2"] += 1
        for env in matches2(l, t, {}):
            return norm_always(substitute(r, env), rules, st)
    return t


def norm_routed(t, shards, st):
    """Returns (normal form, (size, depth, counts)) for the visited node; the signature is built bottom-up."""
    if t[0] == ATOM:
        return t, (1, 0, (0, 0, 0))
    if t[0] == NOT:
        a, fa = norm_routed(t[1], shards, st)
        u = neg(a)
        cnt = list(fa[2])
        cnt[0] += 1
        f = (1 + fa[0], 0, tuple(cnt))
    else:
        a, fa = norm_routed(t[1], shards, st)
        b, fb = norm_routed(t[2], shards, st)
        u = binop(t[0], a, b)
        cnt = [fa[2][k] + fb[2][k] for k in range(3)]
        cnt[KIDX[t[0]]] += 1
        f = (1 + fa[0] + fb[0], 0, tuple(cnt))
    avail = bits_from(f[0], f[2])
    for i, l, r in router_candidates(shards, u[0], avail):
        if size(l) > size(u):
            continue
        st["matches2"] += 1
        for env in matches2(l, u, {}):
            return norm_routed(substitute(r, env), shards, st)
    return u, f


def subterms(t, out=None):
    out = [] if out is None else out
    out.append(t)
    if t[0] != ATOM:
        for c in t[1:]:
            subterms(c, out)
    return out


def m9_m10(sup, hist_laws, targets):
    rules = [(x["l"], x["r"]) for x in hist_laws]
    shards = build_router(rules)
    # M9 recall: every (subterm, rule) that matches under the always-on scan must be a router candidate
    total = found = 0
    for t in targets:
        for s in subterms(t):
            avail = avail_of(s)
            cand = {i for i, _l, _r in router_candidates(shards, s[0], avail)} if s[0] != ATOM else set()
            for i, (l, _r) in enumerate(rules):
                if size(l) > size(s):
                    continue
                if any(True for _ in matches2(l, s, {})):
                    total += 1
                    found += i in cand
    # M10 billed wall-clock, three repeats, median; each strategy on the same targets
    strategies = {}
    results = {}

    def run_all(name, fn):
        walls, counts = [], None
        for _rep in range(REPEATS):
            st = {"matches2": 0}
            t0 = time.perf_counter()
            out = [fn(t, st) for t in targets]
            walls.append(time.perf_counter() - t0)
            counts = st["matches2"]
        strategies[name] = {"median_s": round(statistics.median(walls), 4), "repeats_s": [round(w, 4) for w in walls],
                            "matches2_invocations": counts}
        results[name] = out

    idx = index_rules(rules)

    def f_always(t, st):
        return norm_always(t, rules, st)

    def f_routed(t, st):
        return norm_routed(t, shards, st)[0]

    def f_index(t, st):
        c = Cost()
        r = normalize2(t, idx, c)
        st["matches2"] += c.matches
        return r

    run_all("always_on_scan", f_always)
    run_all("router_two_stage", f_routed)
    run_all("indexed_normalize2_reference", f_index)
    agree = all(a == b == c for a, b, c in zip(results["always_on_scan"], results["router_two_stage"],
                                               results["indexed_normalize2_reference"]))
    # signature pass alone (feature build + bit test for every node of every target), for billing
    t0 = time.perf_counter()
    for t in targets:
        for s in subterms(t):
            avail_of(s)
    sig_only = time.perf_counter() - t0
    return {"laws": len(rules), "targets": len(targets), "subterm_rule_matches": total, "router_found": found,
            "M9_recall": (found / total) if total else None, "strategies": strategies,
            "signature_pass_only_s": round(sig_only, 4), "routed_equals_always_on_equals_normalize2": agree,
            "M10_kill_rule_router_slower_than_always_on": strategies["router_two_stage"]["median_s"]
            > strategies["always_on_scan"]["median_s"]}


# ----------------------------------------------------------------------------------------------- M2 (natural only)
def m2_natural(sup, learner, tests):
    arms = {"census7": Answerer(Learner4(M3["census"], sup).library(), sup, name="census7"),
            "exp": Answerer(learner.library(), sup, name="exp"),
            "exp+inference": Answerer(learner.library(), sup, inference=True, name="exp+inference")}
    out = {}
    for name, arm in arms.items():
        r = run3.run_arm(arm, tests)
        out[name] = {"targets": r["targets"], "sound": r["sound"], "unsound": r["unsound"],
                     "mean_size": round(r["mean_size"], 4), "run_cost": r["run_cost"], "run_cpu": r["run_cpu"]}
    return out


# ----------------------------------------------------------------------------------------------- ledger
def seed_ledger():
    out_path = HERE.parent / "receipts4" / "seed-ledger-ad3.json"
    subprocess.run([sys.executable, "-B", str(HERE.parent / "analysis3" / "seed_ledger.py"), str(out_path)],
                   check=True, stdout=subprocess.DEVNULL)
    d = json.loads(out_path.read_text(encoding="utf-8"))

    def flat(x, acc):
        if isinstance(x, dict):
            for v in x.values():
                flat(v, acc)
        elif isinstance(x, list):
            for v in x:
                if isinstance(v, int):
                    acc.add(v)
                else:
                    flat(v, acc)
        return acc

    prior = flat(d["exposed"], set()) | flat(d["fresh"], set())
    ad4_envelope = range(9400, 21701)    # AD-DF-04 renaming control (9410-9609) and exposed screen (base 9500, V 4-12)
    lo, hi = BLOCK
    ledger = {"block": [lo, hi], "seeds": SEEDS, "block_contains_all_seeds": all(lo <= s <= hi for s in SEEDS.values()),
              "prior_AD_DF_03_seeds": len(prior),
              "block_overlaps_prior_AD_DF_03": sorted(set(range(lo, hi + 1)) & prior),
              "block_overlaps_AD_DF_04_envelope": not (hi < ad4_envelope.start or lo > ad4_envelope.stop - 1),
              "fresh_seed_generated": False}
    (HERE.parent / "receipts4" / "seed-ledger-ad4-cal.json").write_text(
        json.dumps(ledger, indent=1) + "\n", encoding="utf-8", newline="\n")
    return ledger


def main(out):
    t0 = time.perf_counter()
    result = {"stage": "AD-DF-04 exposed calibration (no fresh seed, no freeze)",
              "M1": "FAIL (see receipts4/m1-preflight-exposed-a001.json); chasm sweeps blocked (fail-closed)",
              "blocked_by_M1": ["M3", "M4", "M5", "M6", "M7", "M8", "M13", "M15", "M16", "M10 chasm-tail half"]}
    result["seed_ledger"] = seed_ledger()
    result["M11"] = m11()
    result["M12"] = m12()
    result["M14"] = m14()
    run3.configure(4)
    sup = run3.get_support()
    result["M1_mechanism"] = m1_mechanism(sup)
    learner = Learner4(M3["exp"], sup, seed=SEEDS["M2_M9_M10_natural_history"])
    hist = run3.make_history("natural", SEEDS["M2_M9_M10_natural_history"], HIST_STEPS)
    hist = hist[0] if isinstance(hist, tuple) else hist      # mixed_population returns (list, duplicates removed)
    for t in hist:
        learner.step(t)
    tests = run3.flat(run3.make_tests(SEEDS["M2_M9_M10_natural_tests_base"], per_family=TESTS_PER_FAMILY))
    result["natural_history"] = {"steps": HIST_STEPS, "laws": len(learner.laws), "families": dict(Counter(x["family"] for x in learner.laws))}
    result["M2_natural"] = m2_natural(sup, learner, tests)
    targets = [t for _f, t in tests]
    result["M9_M10_natural"] = m9_m10(sup, learner.laws, targets)
    result["seconds"] = round(time.perf_counter() - t0, 2)
    pathlib.Path(out).write_text(json.dumps(result, indent=1, default=str) + "\n", encoding="utf-8", newline="\n")
    print("written", out, "seconds", result["seconds"], flush=True)


if __name__ == "__main__":
    main(sys.argv[1])
