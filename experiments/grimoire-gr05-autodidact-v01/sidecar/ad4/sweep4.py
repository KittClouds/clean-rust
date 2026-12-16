"""AD-DF-04 exposed sweeps: causal-fork arms A-E and ANAMNESIS arms R0-R4 (owner "Build the sweeps", 2026-12-16).

    python -B sidecar/ad4/sweep4.py <out.json> [histories=20]

Exposed seeds only (block 30000-30999), no fresh seed, no predictions freeze. The brief's M4-M7 and M13-M16 thresholds
are unfrozen proposals; they are evaluated here for calibration, not as a verdict.

Regimes
  U-learned  PRIMARY. Family U (T_univ', T_test) with the parent law the learner itself acquires from Tier-1.
  U-literal  DIAGNOSTIC. Same, with the acquired parent replaced by the literal owner-form P_9.
  K-control  POSITIVE CONTROL for the harness, not a campaign family. Same P_9 scaffold around a pair (U, X) whose
             conjunction P_9 + census7 cannot reduce but Local8 can. It cannot rescue a Family U result.
Tasks are canonicalised before learning, so all renamings of one shape are ONE task. Replication is over independent
background histories; repeated targets within a history are not independent evidence.
"""
import hashlib
import json
import pathlib
import random
import sys
import time
from collections import defaultdict

HERE = pathlib.Path(__file__).resolve().parents[1]
for sub in ("ad", "ad2", "ad3", "ad4"):
    p = str(HERE / sub)
    if p not in sys.path:
        sys.path.insert(0, p)

import chasm4 as C  # noqa: E402
import run3  # noqa: E402
from calib4 import descriptor  # noqa: E402
from canon4 import atoms, to_canonical  # noqa: E402
from learner3 import M3, normalize_traced  # noqa: E402
from learner4 import Answerer, Learner4  # noqa: E402
from m1_amended4 import same_identity, sound_on_all_worlds  # noqa: E402
from pattern import Cost, index_rules, matches2, normalize2, shrinking  # noqa: E402
from support import evaluator_equivalent  # noqa: E402
from terms import ATOM, fmt, neg, size  # noqa: E402

A, AND_, OR_ = C.A, C.AND_, C.OR_
SEEDS = {"fork_history_base": 30600, "replay_history_base": 30650, "natural_tests": 30700, "bootstrap": 30790,
         "control_search": 30299}
BACKGROUND, N_T2, N_T3 = 60, 5, 5
BANK = 32


def rng_for(seed, episode, purpose):
    """Randomness depends only on (history, episode, purpose), so forked arms see identical draws."""
    return random.Random(f"{seed}:{episode}:{purpose}")


# ------------------------------------------------------------------------------------------------ families
def names(rng, k):
    return [A(i) for i in rng.sample(range(12), k)]


def u_t2(rng):
    return C.gen_family_U_amended(rng)[0]


def u_decoy(rng):
    a, b, c, d, e, g, h = names(rng, 7)
    U, U2 = AND_(d, AND_(e, g)), AND_(e, AND_(d, g))
    return AND_(AND_(U, AND_(a, OR_(b, c))), AND_(OR_(U2, h), AND_(b, OR_(a, c))))


def u_t3(rng):
    return C.gen_T_test(rng)[0]


def k_parts(rng):
    a, b, d, e, g, i, h = names(rng, 7)
    return a, b, d, AND_(e, AND_(g, i)), h


def k_t2(rng):
    a, b, d, V, h = k_parts(rng)
    return C.P9_lhs(AND_(neg(d), AND_(a, b)), V, h, AND_(a, OR_(b, d)))


def k_decoy(rng):
    a, b, d, V, h = k_parts(rng)
    U, U2 = AND_(neg(d), AND_(a, b)), AND_(neg(a), AND_(d, b))
    return AND_(AND_(U, V), AND_(OR_(U2, h), AND_(a, OR_(b, d))))


def k_t3(rng):
    """A fresh instance of the control descendant shape a&((b&(c&d))&(c&(d|e))) with b a 3-atom disjunction."""
    a, p, q, r, c, d, e = names(rng, 7)
    return AND_(a, AND_(AND_(OR_(p, OR_(q, r)), AND_(c, d)), AND_(c, OR_(d, e))))


FAMILIES = {"U": (u_t2, u_decoy, u_t3), "K": (k_t2, k_decoy, k_t3)}
REGIMES = {"U-learned": ("U", "learned"), "U-literal": ("U", "literal"), "K-control": ("K", "learned")}


# ------------------------------------------------------------------------------------------------ learner forks
class Fork(Learner4):
    """Learner4 whose gap construction can exclude a set of laws (arm B) while the laws stay in the library."""
    gap_block = frozenset()

    def _rebuild(self):
        super()._rebuild()
        if self.gap_block:
            self._census_idx = index_rules([(x["l"], x["r"]) for x in self.laws if (x["l"], x["r"]) not in self.gap_block])

    def block_in_gaps(self, pairs):
        self.gap_block = frozenset(pairs)
        self.gap_uses_learned = False
        self._rebuild()

    def replace_law(self, i, l, r, family):
        self.laws[i] = {"l": l, "r": r, "family": family, "lineage": {}}
        self.law_ids = {}
        self._rebuild()


def fork(L):
    """Identical independent copy of the mutable learner state (the support table is shared and stateless in effect)."""
    N = Fork.__new__(Fork)
    N.__dict__.update(L.__dict__)
    N.laws = [{**x, "lineage": dict(x["lineage"])} for x in L.laws]
    N.glaws, N.gaps = list(L.glaws), [dict(g) for g in L.gaps]
    N.pool = {k: {**v, "support": set(v["support"])} for k, v in L.pool.items()}
    N.rejected, N.stats, N.law_ids = dict(L.rejected), dict(L.stats), dict(L.law_ids)
    N.acq, N.run = Cost().add(L.acq), Cost().add(L.run)
    N.rng = random.Random()
    N.rng.setstate(L.rng.getstate())
    N._rebuild()
    return N


def acquire_parent(L, form, rng):
    """Feeds one Tier-1 instance. Returns the law index of P (None if not acquired)."""
    n0 = len(L.laws)
    L.step(C.gen_P9_tier1(rng)[0])
    PL, PR = C.P9_pattern()
    hit = next((i for i in range(n0, len(L.laws)) if same_identity(L.laws[i]["l"], L.laws[i]["r"], PL, PR)), None)
    if hit is not None and form == "literal":
        L.replace_law(hit, PL, PR, "parent-literal")
    return hit


def descendants(L, p):
    """Laws whose gap normal form used P, directly or through another descendant."""
    ids = {p}
    for i, x in enumerate(L.laws):
        if i > p and ids & set(x["lineage"].get("parent_rewrites_of_gap", [])):
            ids.add(i)
    return ids - {p}


def drop_ids(L, ids):
    """Fresh execution library without the given law ids."""
    gone = {(L.laws[i]["l"], L.laws[i]["r"]) for i in ids}
    return L.library(drop=lambda x: (x["l"], x["r"]) in gone)


def sham_rule():
    """Verified, irrelevant, AND-rooted: the P_9 identity restricted to a negated shared operand. LHS 11 nodes (P_9: 9)."""
    U, V, W, X = (A(i) for i in C.P9_VARS)
    return C.P9_lhs(neg(U), V, W, X), C.P9_rhs(neg(U), V, X)


def evaluate(lib, sup, targets, name):
    """Mean nodes saved against the raw target, soundness, and the matcher calls billed."""
    arm = Answerer(lib, sup, name=name)
    saved, unsound = [], 0
    for t in targets:
        a = arm.answer(t)
        ok = evaluator_equivalent(t, a, random.Random(0), samples=64)
        unsound += not ok
        saved.append(size(t) - size(a) if ok else 0)
    return {"saved": sum(saved) / len(saved), "unsound": unsound, "matches": arm.cost.matches}


def background(seed, n):
    return run3.make_history("natural", seed, n)


# ------------------------------------------------------------------------------------------------ preflight
def structure(sup, cen, regime):
    """t=0 structural audit the M1 gates did not contain: is the gap still open after P, and is D independent of P?"""
    fam, form = REGIMES[regime]
    t2, dec, t3 = FAMILIES[fam]
    L = Fork(M3["exp"], sup)
    p = acquire_parent(L, form, rng_for(0, 0, "tier1"))
    out = {"P": fmt(L.laws[p]["l"]) + " -> " + fmt(L.laws[p]["r"])}
    for name, g in (("T2", t2), ("T3", t3), ("decoy", dec)):
        t = to_canonical(g(rng_for(0, 0, name)))[0]
        c = normalize2(t, cen.idx, Cost())
        a = normalize2(t, L.idx, Cost())
        l8, gap = sup.improve(t), sup.improve(a)
        out[name] = {"size": size(t), "after_census7": size(c), "after_Local8": size(l8) if l8 else size(t),
                     "after_census7_plus_P": size(a), "then_Local8": size(gap) if gap else size(a),
                     "gap_open_after_P": gap is not None}
    if fam == "U":
        dl, dr = C.D_univ_pair()
        fired = []
        nf = normalize_traced(dl, L.idx, L.law_ids, Cost(), fired)
        out["D_univ_under_census7_plus_P"] = {
            "lhs_size": size(dl), "normal_form": fmt(nf), "rhs_size": size(dr), "derived_without_D": size(nf) <= size(dr),
            "laws_used": [fmt(L.laws[i]["l"]) + " -> " + fmt(L.laws[i]["r"]) for i in fired]}
    m1, m2 = (to_canonical(g(rng_for(0, 0, "tie")))[0] for g in (t2, dec))
    out["R3_descriptor_tie"] = descriptor(m1) == descriptor(m2)
    return out


# ------------------------------------------------------------------------------------------------ arms A-E
def fork_history(sup, cen, regime, h, natural):
    fam, form = REGIMES[regime]
    t2, _dec, t3 = FAMILIES[fam]
    seed = SEEDS["fork_history_base"] + h
    base = Fork(M3["exp"], sup, seed=seed)
    for t in background(seed, BACKGROUND):
        base.step(t)
    row = {"history": h, "prefix_digest": base.digest(), "prefix_laws": len(base.laws)}

    sham = sham_rule()
    learners, pid = {}, {}
    for arm in ("A", "B", "E"):                         # C and D differ from A only at invocation
        L = fork(base)
        assert L.digest() == row["prefix_digest"]
        p = acquire_parent(L, form, rng_for(seed, BACKGROUND, "tier1"))
        if p is None:
            return {**row, "P_acquired": False}
        if arm == "B":
            L.block_in_gaps([(L.laws[p]["l"], L.laws[p]["r"])])
        if arm == "E":
            L.replace_law(p, *sham, "sham")
        learners[arm], pid[arm] = L, p
        L.n_tier1 = len(L.laws)
    for k in range(N_T2):
        t = t2(rng_for(seed, BACKGROUND + 1 + k, "tier2"))
        for L in learners.values():
            L.step(t)
    LA, p = learners["A"], pid["A"]
    D = descendants(LA, p)
    libs = {"A": LA.library(), "B": learners["B"].library(), "C": drop_ids(LA, D), "D": drop_ids(LA, {p}),
            "E": learners["E"].library(), "census7": cen, "prefix": base.library(), "P_and_D_removed": drop_ids(LA, D | {p})}
    if fam == "U":                                      # what an injected, certified D_univ would be worth
        dl, dr = C.D_univ_pattern()
        for name, src in (("A+D_injected", LA.library()), ("D_injected_no_P", drop_ids(LA, {p}))):
            src.laws.append({"l": dl, "r": dr, "family": "injected-D", "lineage": {}})
            src._rebuild()
            libs[name] = src
    T3 = [t3(rng_for(seed, 100 + k, "tier3")) for k in range(N_T3)]
    T2 = [t2(rng_for(seed, 200 + k, "tier2-eval")) for k in range(N_T3)]
    row.update({
        "P_acquired": True,
        "second_gen": {arm: len(descendants(learners[arm], pid[arm])) for arm in learners},
        "new_laws_after_tier1": {arm: len(L.laws) - L.n_tier1 for arm, L in learners.items()},
        "D_laws": [fmt(LA.laws[i]["l"]) + " -> " + fmt(LA.laws[i]["r"]) for i in sorted(D)],
        "D_sound_all_worlds": all(sound_on_all_worlds(LA.laws[i]["l"], LA.laws[i]["r"]) for i in D),
        "tier3": {a: evaluate(x, sup, T3, a) for a, x in libs.items()},
        "tier2": {a: evaluate(x, sup, T2, a) for a, x in libs.items()},
        "natural": {a: evaluate(x, sup, natural, a) for a, x in libs.items() if a in "ABCDE" or a == "census7"}})
    return row


# ------------------------------------------------------------------------------------------------ witness keys (R2)
def gap_keys(t):
    """For every pair of equal subterms: (operator at their lowest common ancestor, sorted operator paths below it).
    If a rule matches anywhere inside t, each repeated rule variable yields the same key in t, so the subset test is a
    necessary condition (no false negatives on the stored term)."""
    occ = defaultdict(list)

    def walk(x, path):
        occ[x].append(path)
        for j, c in enumerate(x[1:] if x[0] != ATOM else ()):
            walk(c, path + ((x[0], j),))

    walk(t, ())
    keys = set()
    for paths in occ.values():
        for i, p in enumerate(paths):
            for q in paths[i + 1:]:
                n = 0
                while n < min(len(p), len(q)) and p[n] == q[n]:
                    n += 1
                ends = sorted([tuple(o for o, _ in p[n + 1:]), tuple(o for o, _ in q[n + 1:])])
                keys.add((p[n][0], ends[0], ends[1]))
    return frozenset(keys)


# ------------------------------------------------------------------------------------------------ folded attention (R3)
DK, DA = 16, 6


def vec_a(d):
    return [1.0, d["size"] / 30, d["depth_edges"] / 8, *(x / 8 for x in d["NOT_AND_OR"])]


def vec_k(d):
    h = hashlib.sha256(repr((d["skeleton"], d["leaf_hist"])).encode()).digest()
    return [1.0 if (h[i // 8] >> (i % 8)) & 1 else -1.0 for i in range(DK)]


class Fold:
    """Implementation reading of the brief's R3 key [k_i - S_i^T a_i, a_i] and query [q_t, S_t q_t]: S is an online
    least-mean-squares map from shallow descriptor a to content key k; S_i is its value at write time, S_t at query."""

    def __init__(self):
        self.S = [[0.0] * DK for _ in range(DA)]

    def write(self, d):
        a, k = vec_a(d), vec_k(d)
        res = [k[j] - sum(self.S[i][j] * a[i] for i in range(DA)) for j in range(DK)]
        for i in range(DA):
            for j in range(DK):
                self.S[i][j] += 0.2 * a[i] * res[j]
        return res, a

    def score(self, key, q):
        res, a = key
        return sum(r * x for r, x in zip(res, q)) + sum(a[i] * sum(self.S[i][j] * q[j] for j in range(DK)) for i in range(DA))


class Witnesses:
    """Bounded two-stratum bank of blocked tasks: half one-per-motif, half uniform reservoir. The raw term is the spine
    and is never rewritten; the residual at write time is a derived index."""

    def __init__(self, rng):
        self.rng, self.diverse, self.reservoir, self.seen, self.motifs = rng, [], [], 0, set()

    def add(self, w):
        motif = w["motif"]
        if motif not in self.motifs and len(self.diverse) < BANK // 2:
            self.motifs.add(motif)
            self.diverse.append(w)
            return
        self.seen += 1
        if len(self.reservoir) < BANK // 2:
            self.reservoir.append(w)
        else:
            j = self.rng.randrange(self.seen)
            if j < BANK // 2:
                self.reservoir[j] = w

    def all(self):
        return sorted(self.diverse + self.reservoir, key=lambda w: w["episode"])


def contains_match(l, t):
    stack = [t]
    while stack:
        x = stack.pop()
        if next(iter(matches2(l, x, {})), None) is not None:
            return True
        stack.extend(x[1:] if x[0] != ATOM else ())
    return False


# ------------------------------------------------------------------------------------------------ arms R0-R4
def replay_history(sup, regime, h):
    fam, form = REGIMES[regime]
    t2, dec, t3 = FAMILIES[fam]
    seed = SEEDS["replay_history_base"] + h
    L = Fork(M3["exp"], sup, seed=seed)
    kinds = ["tier2"] * 16 + ["decoy"] * 8 + ["natural"] * 16
    rng_for(seed, 0, "order").shuffle(kinds)
    kinds += ["natural"] * 9                            # episodes 41-49
    nat = iter(background(seed, kinds.count("natural")))
    bank, fold, write = Witnesses(rng_for(seed, 0, "bank")), Fold(), defaultdict(float)
    for ep, kind in enumerate(kinds, 1):
        raw = next(nat) if kind == "natural" else (t2 if kind == "tier2" else dec)(rng_for(seed, ep, kind))
        if L.step(raw) is not None:
            continue
        residual = normalize2(to_canonical(raw)[0], L.idx, Cost())
        ess = len(sup.analyse(residual)[3])
        if ess <= sup.bound:                            # Local8 decided it exactly; nothing is blocked
            continue
        t0 = time.perf_counter(); keys = gap_keys(residual); t1 = time.perf_counter()
        d = descriptor(residual); folded = fold.write(d); t3_ = time.perf_counter()
        write["R2"] += t1 - t0
        write["R3"] += t3_ - t1
        bank.add({"episode": ep, "kind": kind, "raw": raw, "spine_sha": hashlib.sha256(fmt(raw).encode()).hexdigest(),
                  "failure": "essential>4", "residual": residual, "keys": keys, "motif": tuple(sorted(keys)),
                  "desc": d, "folded": folded})
    W = bank.all()
    p = acquire_parent(L, form, rng_for(seed, 50, "tier1"))
    if p is None:
        return {"history": h, "P_acquired": False}
    PL = L.laws[p]["l"]
    truth_set = {w["episode"] for w in W if contains_match(PL, w["residual"])}

    def select(arm):
        """Returns (witnesses to replay, info). Read-only with respect to the bank."""
        if arm == "R0":
            return [], {}
        if arm == "R1":
            return W, {}
        q = gap_keys(PL)
        r2 = [w for w in W if q <= w["keys"]]
        if arm == "R2":
            return r2, {}
        qk = vec_k(descriptor(PL))
        scored = sorted(((fold.score(w["folded"], qk), w) for w in W), key=lambda x: (-x[0], x[1]["episode"]))
        m = len(r2)                                     # same wake budget as R2; every exact descriptor tie is included
        chosen = {repr(w["desc"]) for _s, w in scored[:m]}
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
            unknown += len(g)                           # BACKFILL_REQUIRED: reread the raw spine and compute exact keys
            for w in g:
                nodes += size(w["raw"])
                if q <= gap_keys(normalize2(to_canonical(w["raw"])[0], L.idx_before, Cost())):
                    out.append(w)
        return out, {"unknown_tombstones": unknown, "reread_nodes": nodes}

    L.idx_before = index_rules([(x["l"], x["r"]) for i, x in enumerate(L.laws) if i != p])
    T3 = [t3(rng_for(seed, 51 + k, "tier3")) for k in range(N_T3)]
    forward = t2(rng_for(seed, 60, "tier2"))
    arms = {}
    order = ["R0", "R1", "R2", "R3", "R4"]
    for arm in order[h % 5:] + order[:h % 5]:           # rotated, so warm caches do not favour a fixed arm
        F = fork(L)
        F.idx_before = L.idx_before
        c0 = F.acq.as_dict()
        t0 = time.perf_counter()
        chosen, info = select(arm)
        for w in chosen:
            F.step(w["raw"])
        wake = time.perf_counter() - t0
        c1 = F.acq.as_dict()
        D50 = descendants(F, p)
        at50 = evaluate(F.library(), sup, T3, arm)
        F.step(forward)                                 # one ordinary Tier-2 arrival after P, at episode 60
        D60 = descendants(F, p)
        eps = {w["episode"] for w in chosen}
        arms[arm] = {"woken": len(chosen), "true_wakes": len(eps & truth_set), "false_wakes": len(eps - truth_set),
                     "missed": len(truth_set - eps), "D_at_50": len(D50), "D_at_60": len(D60),
                     "tier3_saved_at_51": at50["saved"], "unsound": at50["unsound"],
                     "tier3_saved_at_61": evaluate(F.library(), sup, T3, arm)["saved"],
                     "wake_seconds": wake, "write_seconds": write["R2"] if arm == "R2" else write["R3"] if arm in ("R3", "R4") else 0.0,
                     "billed": {k: c1[k] - c0[k] for k in c1}, **info}
    intact = all(hashlib.sha256(fmt(w["raw"]).encode()).hexdigest() == w["spine_sha"] for w in W)
    direct = [size(t) - size(sup.improve(to_canonical(t)[0]) or t) for t in T3]
    return {"history": h, "P_acquired": True, "bank": len(W), "bank_kinds": {k: sum(w["kind"] == k for w in W) for k in ("tier2", "decoy", "natural")},
            "unlockable": len(truth_set), "spine_intact": intact, "direct_Local8_tier3_saved": sum(direct) / len(direct), "arms": arms}


# ------------------------------------------------------------------------------------------------ summaries
def mean(xs):
    return sum(xs) / len(xs) if xs else None


def ci(xs):
    """Percentile bootstrap over histories (the replication unit)."""
    if not xs:
        return None
    rng = random.Random(SEEDS["bootstrap"])
    bs = sorted(mean([rng.choice(xs) for _ in xs]) for _ in range(4000))
    return {"mean": mean(xs), "lo95": bs[100], "hi95": bs[3899], "n": len(xs)}


def summarise_fork(rows):
    ok = [r for r in rows if r["P_acquired"]]
    d3 = lambda x, y: ci([r["tier3"][x]["saved"] - r["tier3"][y]["saved"] for r in ok])  # noqa: E731
    return {"histories": len(rows), "P_acquired": len(ok),
            "second_gen_rate": {a: mean([r["second_gen"][a] > 0 for r in ok]) for a in ("A", "B", "E")},
            "tier3_saved": {a: mean([r["tier3"][a]["saved"] for r in ok]) for a in ok[0]["tier3"]},
            "tier2_saved": {a: mean([r["tier2"][a]["saved"] for r in ok]) for a in ok[0]["tier2"]},
            "natural_saved": {a: mean([r["natural"][a]["saved"] for r in ok]) for a in ok[0]["natural"]},
            "tier3_matches": {a: mean([r["tier3"][a]["matches"] for r in ok]) for a in "ABCDE"},
            "unsound": sum(v["unsound"] for r in ok for s in ("tier3", "tier2", "natural") for v in r[s].values()),
            "A_minus_B": d3("A", "B"), "A_minus_C": d3("A", "C"), "A_minus_D": d3("A", "D"), "A_minus_E": d3("A", "E"),
            "D_laws": sorted({x for r in ok for x in r["D_laws"]}), "D_sound": all(r["D_sound_all_worlds"] for r in ok)}


def summarise_replay(rows):
    ok = [r for r in rows if r["P_acquired"]]
    out = {"histories": len(rows), "P_acquired": len(ok), "unlockable_mean": mean([r["unlockable"] for r in ok]),
           "bank_mean": mean([r["bank"] for r in ok]), "spine_intact": all(r["spine_intact"] for r in ok),
           "direct_Local8_tier3_saved": mean([r["direct_Local8_tier3_saved"] for r in ok]), "arms": {}}
    for a in ("R0", "R1", "R2", "R3", "R4"):
        v = [r["arms"][a] for r in ok]
        s = {k: mean([x[k] for x in v]) for k in ("woken", "true_wakes", "false_wakes", "missed", "tier3_saved_at_51",
                                                "tier3_saved_at_61", "wake_seconds", "write_seconds")}
        s["D_rate_at_50"], s["D_rate_at_60"] = mean([x["D_at_50"] > 0 for x in v]), mean([x["D_at_60"] > 0 for x in v])
        s["unsound"] = sum(x["unsound"] for x in v)
        s["checks"], s["lookups"] = mean([x["billed"]["checks"] for x in v]), mean([x["billed"]["lookups"] for x in v])
        s["reread_nodes"] = mean([x.get("reread_nodes", 0) for x in v])
        s["tier3_gain_over_R0"] = ci([r["arms"][a]["tier3_saved_at_51"] - r["arms"]["R0"]["tier3_saved_at_51"] for r in ok])
        s["D_laws_per_second"] = sum(x["D_at_50"] for x in v) / max(1e-12, sum(x["wake_seconds"] + x["write_seconds"] for x in v))
        out["arms"][a] = s
    return out


def screens(f, r):
    """Brief thresholds (proposed, unfrozen) applied to the exposed numbers."""
    R, t3 = r["arms"], f["tier3_saved"]
    has_d = f["second_gen_rate"]["A"] > 0
    return {"M2_zero_unsound": f["unsound"] == 0 and all(v["unsound"] == 0 for v in R.values()),
            "M4_second_generation": f["second_gen_rate"]["A"] >= 0.8 and f["second_gen_rate"]["B"] == 0,
            "M5_descendant_utility": f["A_minus_C"]["lo95"] > 0.5,
            "M6_orphan_universal_survival": (t3["D"] >= 0.95 * t3["A"]) if has_d else "not testable: no descendant acquired",
            "M7_beats_sham": f["A_minus_E"]["lo95"] > 0 and f["second_gen_rate"]["A"] > f["second_gen_rate"]["E"],
            "M13_value_before_key": all(R[a]["D_rate_at_50"] == 1 and R[a]["tier3_gain_over_R0"]["lo95"] > 0 for a in ("R1", "R2")),
            "M14_R2_no_false_wake": R["R2"]["false_wakes"] == 0 and R["R2"]["missed"] == 0,
            "M16_replay_beats_forward": any(R[a]["tier3_gain_over_R0"]["lo95"] > 0 for a in ("R1", "R2")),
            "M16_R3_beats_R2": R["R3"]["D_laws_per_second"] > R["R2"]["D_laws_per_second"]}


def main(out, n):
    t0 = time.perf_counter()
    run3.configure(4)
    sup = run3.get_support()
    cen = Learner4(M3["census"], sup).library()
    sl, sr = sham_rule()
    assert shrinking(sl, sr) and sound_on_all_worlds(sl, sr)
    assert all(30000 <= s <= 30999 for s in SEEDS.values())
    natural = [t for _f, t in run3.flat(run3.make_tests(SEEDS["natural_tests"], 10, run3.NATURAL_FAMILIES))]
    res = {"stage": "AD-DF-04 exposed sweeps A-E and R0-R4 (no fresh seed, no freeze)", "seeds": SEEDS, "histories": n,
           "protocol": {"background": BACKGROUND, "tier2_per_history": N_T2, "tier3_per_history": N_T3, "bank": BANK,
                        "natural_tests": len(natural)},
           "sham": fmt(sl) + " -> " + fmt(sr), "regimes": {}}
    for regime in REGIMES:
        st = structure(sup, cen, regime)
        fam = FAMILIES[REGIMES[regime][0]]
        sham_hits = sum(contains_match(sl, to_canonical(g(rng_for(1, k, "sham")))[0]) for g in fam for k in range(10))
        F = [fork_history(sup, cen, regime, h, natural) for h in range(n)]
        R = [replay_history(sup, regime, h) for h in range(n)]
        sf, sr_ = summarise_fork(F), summarise_replay(R)
        res["regimes"][regime] = {"structure": st, "sham_matches_on_family": sham_hits, "fork": sf, "replay": sr_,
                                  "screens": screens(sf, sr_), "fork_rows": F, "replay_rows": R}
        print(json.dumps({regime: {"structure": st, "sham_hits": sham_hits, "fork": sf, "replay": sr_, "screens": screens(sf, sr_)}}, indent=1), flush=True)
    res["seconds"] = round(time.perf_counter() - t0, 1)
    pathlib.Path(out).write_text(json.dumps(res, indent=1, default=str) + "\n", encoding="utf-8", newline="\n")
    print("seconds", res["seconds"])


if __name__ == "__main__":
    main(sys.argv[1], int(sys.argv[2]) if len(sys.argv) > 2 else 20)
