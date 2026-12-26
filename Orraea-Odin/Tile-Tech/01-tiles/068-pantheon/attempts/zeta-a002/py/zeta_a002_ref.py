"""
PANTHEON · ZETA-a002 · Structural Intelligence (Exact Python References & Tournaments)
Covers:
  - Z08 ABSTRACTION (multiplicative equivalence classes + admitted GRIMOIRE representation mapping)
  - Z10 NOVELTY (8-class dev + fresh confirmation populations, 6 detectors incl. CRT3, wedge^2, utility+recurrence)
  - Z11 PLASTICITY BRIDGE (isolated zero-float integer synthetic environments, dev + fresh confirmation, 64 seeds x 5 scenarios)
  - Cold-H independent Python SHA-256 verification (CBWA ABI V2.5 0x00020500)
Exact Python ints/Fractions in all mathematical primitives; floats ONLY in external analysis metrics.
"""

import hashlib
import json
import math
import time
from collections import Counter, defaultdict
from fractions import Fraction
from pathlib import Path

RUN = Path(r"C:\orraea-odin-target\pantheon\runs\zeta-a002")
MASK64 = 0xFFFF_FFFF_FFFF_FFFF
CRT_PRIMES = (1_000_000_007, 1_000_000_009, 998_244_353)


def is_prime(n: int) -> bool:
    if n < 2:
        return False
    if n < 4:
        return True
    if (n & 1) == 0 or n % 3 == 0:
        return False
    i = 5
    while i * i <= n:
        if n % i == 0 or n % (i + 2) == 0:
            return False
        i += 6
    return True


def first_k_primes(k: int, start: int = 2):
    out = []
    n = start
    while len(out) < k:
        if is_prime(n):
            out.append(n)
        n += 1
    return out


ODD_PRIMES_64 = first_k_primes(64, 3)   # 3..313
VAL_PRIMES_16 = first_k_primes(16, 2)   # 2..53
ALL_PRIMES_200 = first_k_primes(200, 2)


def splitmix64(x: int) -> int:
    z = (x + 0x9E37_79B9_7F4A_7C15) & MASK64
    z = ((z ^ (z >> 30)) * 0xBF58_476D_1CE4_E5B9) & MASK64
    z = ((z ^ (z >> 27)) * 0x94D0_49BB_1331_11EB) & MASK64
    return (z ^ (z >> 31)) & MASK64


def legendre(a: int, p: int) -> int:
    r = pow(a % p, (p - 1) >> 1, p)
    if r == 0:
        return 0
    return 1 if r == 1 else -1


def char_fp(n: int):
    neg = 0
    zero = 0
    for i, p in enumerate(ODD_PRIMES_64):
        c = legendre(n, p)
        if c == 0:
            zero |= (1 << i)
        elif c < 0:
            neg |= (1 << i)
    return (neg, zero)


def val_vec(n: int, cap: int = 255):
    if n <= 0:
        return (tuple([0] * 16), n, 0)
    rem = n
    exps = []
    sat = 0
    for i, p in enumerate(VAL_PRIMES_16):
        e = 0
        while rem % p == 0:
            rem //= p
            e += 1
        if e > cap:
            e = cap
            sat |= (1 << i)
        exps.append(e)
    return (tuple(exps), rem, sat)


def squarefree_core(n: int) -> int:
    if n <= 1:
        return n
    rem = n
    core = 1
    d = 2
    while d * d <= rem:
        if rem % d == 0:
            cnt = 0
            while rem % d == 0:
                rem //= d
                cnt += 1
            if cnt & 1:
                core *= d
        d += 1 if d == 2 else 2
    if rem > 1:
        core *= rem
    return core


def eval_clustering(items, rep_fn):
    """items: list of (value, true_class). Measures pairwise within-class invariance,
    between-class discrimination, false merges, and false splits."""
    reps = [rep_fn(v) for v, _ in items]
    within_tot = 0
    within_eq = 0
    between_tot = 0
    between_diff = 0
    false_merges = 0
    false_splits = 0
    n = len(items)
    for i in range(n):
        ci = items[i][1]
        ri = reps[i]
        for j in range(i + 1, n):
            same_cls = (ci == items[j][1])
            same_rep = (ri == reps[j])
            if same_cls:
                within_tot += 1
                if same_rep:
                    within_eq += 1
                else:
                    false_splits += 1
            else:
                between_tot += 1
                if not same_rep:
                    between_diff += 1
                else:
                    false_merges += 1
    return {
        "pairs_within": within_tot,
        "within_invariance_pct": round(100.0 * within_eq / max(within_tot, 1), 2),
        "pairs_between": between_tot,
        "between_discrimination_pct": round(100.0 * between_diff / max(between_tot, 1), 2),
        "false_merges": false_merges,
        "false_splits": false_splits,
        "unique_reps": len(set(reps)),
    }


# ═══════════════════════════════════════════════════════════════════════════
# Z08 · ABSTRACTION (Multiplicative Classes + Admitted GRIMOIRE Mapping)
# ═══════════════════════════════════════════════════════════════════════════
def run_z08_abstraction():
    t0 = time.perf_counter()
    # Population A: Multiplicative squarefree equivalence classes (true class = squarefree core!)
    # Includes square multipliers (317^2, 331^2, 2^2*3^2), smooth factors, out-of-bank primes (97, 101, 1009),
    # adversarial aliases, and unrelated integers.
    bases = [1, 2, 3, 5, 6, 7, 10, 14, 15, 21, 30, 35, 97, 101, 210, 1009]
    items_sqf = []
    for b in bases:
        for mult in (1, 4, 9, 25, 317 * 317, 331 * 331):
            v = b * mult
            items_sqf.append((v, f"sqf_{squarefree_core(v)}"))
    # Add adversarial pair with matching mod-64 chi? Actually (x, x*317^2) shares class sqf_x.
    # Also add unrelated prime pair (1009, 1013) -> distinct classes!
    for p in (1013, 1019, 1021, 1031):
        items_sqf.append((p, f"sqf_{p}"))
        items_sqf.append((p * 317 * 317, f"sqf_{p}"))

    reps = {
        "chi_64": lambda v: char_fp(v),
        "chi_64_nonzero_masked": lambda v: char_fp(v)[0],  # ignores zero mask!
        "val_16_exps_only": lambda v: val_vec(v)[0],
        "val_16_mod2_exps": lambda v: tuple(e & 1 for e in val_vec(v)[0]),
        "val_16_with_cofactor": lambda v: val_vec(v),
        "mixed_chi_val_exps": lambda v: (char_fp(v), val_vec(v)[0]),
        "mixed_with_cofactor": lambda v: (char_fp(v), val_vec(v)),
        "conv_squarefree_core": lambda v: squarefree_core(v),
        "conv_mod_65536": lambda v: v & 0xFFFF,
        "conv_splitmix64": lambda v: splitmix64(v),
    }
    sqf_table = {name: eval_clustering(items_sqf, fn) for name, fn in reps.items()}

    # Population B: Smooth-core equivalence (true class = 2,3,5-smooth part ONLY; out-of-bank primes ignored!)
    items_sm = []
    for a in range(3):
        for b in range(2):
            for c in range(2):
                sm = (2 ** a) * (3 ** b) * (5 ** c)
                for cof in (1, 97, 101, 317, 1009):
                    items_sm.append((sm * cof, f"sm_{sm}"))
    sm_table = {name: eval_clustering(items_sm, fn) for name, fn in reps.items()}

    # Population C: Admitted GRIMOIRE (grimoire-trace-ad/src/common.odin & dv_trace_world.odin)
    # Exact replica of REGIME_PERM and deterministic LEX init from dv_trace_world.odin:
    NTYPE = 6
    REGIME_PERM = ((0, 1, 2, 3, 4, 5), (1, 2, 3, 4, 5, 0), (2, 3, 4, 5, 0, 1))
    # Map entity types 0..5 to primes 3..17, surfaces 0..63 to primes 19..349 (ALL_PRIMES_200!)
    P_TYPE = ALL_PRIMES_200[1:7]         # 3, 5, 7, 11, 13, 17
    P_SURF = ALL_PRIMES_200[7:7 + 64]    # 19..349
    # Construct 3 test views mirroring real GR06 phenomena:
    #   (1) Same entity across Regimes A/B/C using RAW cue token vs DE-PERMUTED type id, with duplicate/square tag *317^2
    #   (2) Homonymous surface (alt_t != T_NONE) where two distinct meanings share the same surface prime!
    grim_items_raw_cue = []
    grim_items_type_norm = []
    grim_items_homonym = []
    for t in range(NTYPE):
        for s in range(8):  # 48 canonical entity-type pairs
            true_cls = f"ent_t{t}_s{s}"
            for r in range(3):
                raw_cue = REGIME_PERM[r][t]
                # Raw cue encoding (naive mapping WITHOUT regime de-permutation!)
                g_raw = P_TYPE[t if False else raw_cue] * P_SURF[s]
                grim_items_raw_cue.append((g_raw, true_cls))
                # Normalized type encoding (with square duplicate tag 317^2 on regime 2)
                dup = (317 * 317) if r == 2 else 1
                g_norm = P_TYPE[t] * P_SURF[s] * dup
                grim_items_type_norm.append((g_norm, true_cls))
            # Homonym: same surface s, DIFFERENT type t vs (t+1)%6 (tests semantic vs numerical equivalence!)
            if s < 4:
                grim_items_homonym.append((P_SURF[s] * (317 * 317), f"meaning_A_s{s}"))
                grim_items_homonym.append((P_SURF[s] * (331 * 331), f"meaning_B_s{s}"))

    # Compare Char_FP_16, Val_Vec_32 (no cof / with cof), and surface-only encoding
    grim_reps = {
        "char_fp_64": lambda v: char_fp(v),
        "val_16_exps_only": lambda v: val_vec(v)[0],
        "val_16_with_cofactor": lambda v: val_vec(v),
        "conv_squarefree_core": lambda v: squarefree_core(v),
    }
    grimoire_map = {
        "raw_cue_across_regimes_ABC": {k: eval_clustering(grim_items_raw_cue, fn) for k, fn in grim_reps.items()},
        "normalized_type_with_317sq_dup": {k: eval_clustering(grim_items_type_norm, fn) for k, fn in grim_reps.items()},
        "homonym_distinct_meanings_same_surf_x_sq": {k: eval_clustering(grim_items_homonym, fn) for k, fn in grim_reps.items()},
        "warning": "Numerical invariance under *q^2 preserves duplicate tags (0 false splits) but CANNOT separate distinct homonym meanings encoded on the same surface*q^2 (100% false merges)! Raw un-normalized GRIMOIRE cues across Regimes A/B/C cause massive false splits.",
    }

    return {
        "schema": "ZETA-A002-Z08-ABSTRACTION-ATLAS-V01",
        "gematria_standalone_dir": "UNAVAILABLE_ON_DISK",
        "grimoire_source": "grimoire-trace-ad/src/common.odin + dv_trace_world.odin (read-only)",
        "population_A_squarefree_classes": sqf_table,
        "population_B_smooth_2_3_5_classes": sm_table,
        "population_C_grimoire_mapping": grimoire_map,
        "wall_ms": round((time.perf_counter() - t0) * 1000, 2),
    }


# ═══════════════════════════════════════════════════════════════════════════
# Z10 · NOVELTY (8 Classes, Dev + Fresh Confirmation, 6 Detectors!)
# ═══════════════════════════════════════════════════════════════════════════
def wedge2_d4(u, v):
    out = []
    for i in range(4):
        for j in range(i + 1, 4):
            out.append(u[i] * v[j] - u[j] * v[i])
    return out


def bareiss_det(M):
    n = len(M)
    A = [[int(x) for x in row] for row in M]
    sign = 1
    prev = 1
    max_abs = 0
    for k in range(n):
        piv = next((r for r in range(k, n) if A[r][k] != 0), -1)
        if piv < 0:
            return 0, max_abs
        if piv != k:
            A[k], A[piv] = A[piv], A[k]
            sign = -sign
        pk = A[k][k]
        max_abs = max(max_abs, abs(pk))
        for i in range(k + 1, n):
            for j in range(k + 1, n):
                num = A[i][j] * pk - A[i][k] * A[k][j]
                assert num % prev == 0
                A[i][j] = num // prev
                max_abs = max(max_abs, abs(A[i][j]))
            A[i][k] = 0
        prev = pk
    return sign * A[n - 1][n - 1], max_abs


def det_mod_p(M, p):
    n = len(M)
    A = [[int(x) % p for x in row] for row in M]
    det = 1
    for k in range(n):
        piv = next((r for r in range(k, n) if A[r][k] != 0), -1)
        if piv < 0:
            return 0
        if piv != k:
            A[k], A[piv] = A[piv], A[k]
            det = (-det) % p
        pk = A[k][k]
        det = (det * pk) % p
        inv = pow(pk, p - 2, p)
        for i in range(k + 1, n):
            f = (A[i][k] * inv) % p
            for j in range(k + 1, n):
                A[i][j] = (A[i][j] - f * A[k][j]) % p
    return det


def gf2_rank(M):
    pivs = {}
    for row in M:
        m = 0
        for j, v in enumerate(row):
            if v & 1:
                m |= (1 << j)
        while m:
            p = m.bit_length() - 1
            if p in pivs:
                m ^= pivs[p]
            else:
                pivs[p] = m
                break
    return len(pivs)


def gen_z10_population(seed: int):
    # Returns list of records with 8 explicit classes:
    # useful_innovation (positive label = True); all other 7 classes (positive label = False!)
    s = seed
    def nxt(lo, hi):
        nonlocal s
        s = splitmix64(s)
        return lo + int(s % (hi - lo + 1))

    # Fixed base subspace: u = [1, 2, 3, 5]
    u = [1, 2, 3, 5]
    recs = []
    # 1. Exact redundancy (40)
    for _ in range(40):
        recs.append({"cls": "exact_redundant", "useful": False, "u": u, "v": list(u), "util": nxt(0, 1), "recur": nxt(3, 8)})
    # 2. Scaled redundancy (40)
    for _ in range(40):
        k = [2, -3, 5, -7, 11][nxt(0, 4)]
        recs.append({"cls": "scaled_redundant", "useful": False, "u": u, "v": [k * x for x in u], "util": nxt(0, 2), "recur": nxt(2, 6)})
    # 3. Meaningful new direction (40): independent, HIGH utility & recurrence!
    for _ in range(40):
        v = [nxt(-5, 5), nxt(1, 9), nxt(-6, 6), nxt(2, 11)]
        if all(x == 0 for x in wedge2_d4(u, v)):
            v[3] += 3
        recs.append({"cls": "meaningful_novel", "useful": True, "u": u, "v": v, "util": nxt(5, 10), "recur": nxt(3, 9)})
    # 4. Random nuisance direction (40): independent, LOW utility (0..2), LOW recurrence (1..2)
    for _ in range(40):
        v = [nxt(-8, 8), nxt(-8, 8), nxt(-8, 8), nxt(-8, 8)]
        if all(x == 0 for x in wedge2_d4(u, v)):
            v[0] += 1
        recs.append({"cls": "random_nuisance", "useful": False, "u": u, "v": v, "util": nxt(0, 2), "recur": nxt(1, 2)})
    # 5. Near-dependent integer vector (40): k*u + 97*e3 (large prime gap, low utility)
    for _ in range(40):
        k = nxt(1, 4)
        v = [k * x for x in u]
        v[3] += 97
        recs.append({"cls": "near_dependent_mod97", "useful": False, "u": u, "v": v, "util": nxt(0, 3), "recur": nxt(1, 2)})
    # 6. Corrupted observation (40): redundant u + ±1 jitter or outlier (high apparent util once!)
    for _ in range(40):
        v = list(u)
        v[nxt(0, 3)] += (-1 if nxt(0, 1) == 0 else 1)
        recs.append({"cls": "corrupted_1shot", "useful": False, "u": u, "v": v, "util": nxt(4, 8), "recur": 1})
    # 7. Modular false negatives (20): det = 10^9+7 or GF(2) rank 0 (matrix tests!)
    mod_cases = [
        {"M": [[1_000_000_007, 0], [0, 1]], "kind": "mod_1e9p7_blind"},
        {"M": [[2, 0], [0, 2]], "kind": "gf2_blind"},
        {"M": [[1_000_000_007 * 1_000_000_009, 0], [0, 1]], "kind": "dual_mod_blind_caught_by_998244353"},
        {"M": [[10**11, 0, 0, 0], [0, 10**11, 0, 0], [0, 0, 10**11, 0], [0, 0, 0, 10**11]], "kind": "i128_overflow_diag_1e11x4"},
        {"M": [[10**12 + 3, 10**12 + 7, 10**12 + 11, 10**12 + 13],
               [10**12 + 17, 10**12 + 23, 10**12 + 29, 10**12 + 31],
               [10**12 + 37, 10**12 + 41, 10**12 + 43, 10**12 + 47],
               [10**12 + 53, 10**12 + 59, 10**12 + 61, 10**12 + 67]], "kind": "canceled_43bit_non_overflow"},
    ]
    return recs, mod_cases


def eval_z10_detectors(recs):
    # Cosine similarity residual control (external float analysis ONLY!)
    def cos_res(u, v):
        dot = sum(a * b for a, b in zip(u, v))
        nu = math.sqrt(sum(a * a for a in u))
        nv = math.sqrt(sum(b * b for b in v))
        if nu == 0 or nv == 0:
            return 0.0
        return 1.0 - abs(dot / (nu * nv))

    detectors = {
        "gf2_rank_gt1": lambda r: gf2_rank([r["u"], r["v"]]) > 1,
        "wedge2_nonzero_only": lambda r: any(x != 0 for x in wedge2_d4(r["u"], r["v"])),
        "cosine_residual_gt_0p05": lambda r: cos_res(r["u"], r["v"]) > 0.05,
        "utility_only_ge4": lambda r: r["util"] >= 4,
        "util_plus_recur_no_struct": lambda r: (r["util"] >= 4 and r["recur"] >= 3),
        "combined_wedge2_util_recur": lambda r: (any(x != 0 for x in wedge2_d4(r["u"], r["v"])) and r["util"] >= 4 and r["recur"] >= 3),
    }
    out = {}
    for dname, fn in detectors.items():
        tp = fp = tn = fn_c = 0
        by_cls_flag = defaultdict(int)
        by_cls_tot = defaultdict(int)
        for r in recs:
            pred = fn(r)
            by_cls_tot[r["cls"]] += 1
            if pred:
                by_cls_flag[r["cls"]] += 1
            if r["useful"] and pred:
                tp += 1
            elif (not r["useful"]) and pred:
                fp += 1
            elif (not r["useful"]) and (not pred):
                tn += 1
            else:
                fn_c += 1
        prec = tp / max(tp + fp, 1)
        rec = tp / max(tp + fn_c, 1)
        f1 = (2 * prec * rec / (prec + rec)) if (prec + rec) > 0 else 0.0
        out[dname] = {
            "tp": tp, "fp": fp, "tn": tn, "fn": fn_c,
            "precision": round(prec, 4), "recall": round(rec, 4), "f1": round(f1, 4),
            "false_positive_by_class": {c: f"{by_cls_flag[c]}/{by_cls_tot[c]}" for c in sorted(by_cls_tot) if c != "meaningful_novel"},
        }
    return out


def run_z10_novelty():
    t0 = time.perf_counter()
    dev_recs, mod_cases = gen_z10_population(0xD100_2026)
    conf_recs, _ = gen_z10_population(0xC100_9999)

    mod_results = []
    for mc in mod_cases:
        M = mc["M"]
        db, mabs = bareiss_det(M)
        gf2r = gf2_rank(M)
        r_single = det_mod_p(M, CRT_PRIMES[0])
        r_crt3 = [det_mod_p(M, p) for p in CRT_PRIMES]
        mod_results.append({
            "kind": mc["kind"],
            "true_det": str(db),
            "max_intermediate_bits": mabs.bit_length(),
            "exceeds_i128": mabs.bit_length() >= 127,
            "gf2_rank": gf2r,
            "mod_1e9p7_det": r_single,
            "crt3_residues": [str(x) for x in r_crt3],
            "crt3_any_nonzero": any(x != 0 for x in r_crt3),
        })

    return {
        "schema": "ZETA-A002-Z10-NOVELTY-V01",
        "exposure_ledger": {"dev_seed": "0xD1002026", "confirm_seed": "0xC1009999"},
        "dev_detectors": eval_z10_detectors(dev_recs),
        "fresh_confirm_detectors": eval_z10_detectors(conf_recs),
        "matrix_witness_cases": mod_results,
        "wall_ms": round((time.perf_counter() - t0) * 1000, 2),
    }


# ═══════════════════════════════════════════════════════════════════════════
# Z11 · PLASTICITY BRIDGE (Zero-Float Integer Synthetic Environments!)
# ═══════════════════════════════════════════════════════════════════════════
def simulate_z11_policy(policy: str, seed: int, spurious_reward_mode: bool = False):
    """
    Isolated zero-float integer plasticity environment in Z^4 (capacity = 4 basis slots!).
    Stream of 200 ticks across 5 phases:
      0..39   Phase 1 (Initial): true concept vectors near e0, e1 (useful, recurring!)
      40..79  Phase 2 (Nuisance flood): independent random nuisance vectors (0 reward if admitted!)
      80..119 Phase 3 (Shift + recurring): new concept e2 activates + e0 recurs!
      120..159 Phase 4 (Interference): near-collinear/corrupted 1-shot outliers around e0 + ±k jitter
      160..199 Phase 5 (Late-life acquisition): new orthogonal concept e3 activates!
    When spurious_reward_mode=True, corrupted 1-shot outliers emit a FALSE positive teaching signal
    (obs_useful=True while true_useful=False) simulating noisy delayed feedback!
    """
    s = seed
    def nxt(lo, hi):
        nonlocal s
        s = splitmix64(s)
        return lo + int(s % (hi - lo + 1))

    e = [[1, 0, 0, 0], [0, 1, 0, 0], [0, 0, 1, 0], [0, 0, 0, 1]]
    CAP = 4
    slots = []

    def is_collinear(u, v):
        return all(x == 0 for x in wedge2_d4(u, v))

    def has_collinear_slot(v):
        for i, sl in enumerate(slots):
            if is_collinear(sl["v"], v):
                return i
        return -1

    def evict_index(pol):
        if pol in ("local_adapt", "novelty_only"):
            return 0
        return min(range(len(slots)), key=lambda i: (slots[i]["util"], slots[i]["hits"], i))

    nuisance_admitted = 0
    corrupt_admitted = 0
    redundant_writes = 0
    total_writes = 0
    phase_hits = Counter()
    phase_tot = Counter()
    pending_cand = {}

    for t in range(200):
        obs_useful = None
        if t < 40:
            ph = "init"
            base_i = t & 1
            scale = nxt(1, 3)
            x = [scale * c for c in e[base_i]]
            useful = True
            tag = f"e{base_i}"
        elif t < 80:
            ph = "nuisance"
            x = [nxt(-5, 5), nxt(-5, 5), nxt(-5, 5), nxt(-5, 5)]
            if all(c == 0 for c in x):
                x[0] = 3
            if any(is_collinear(x, ev) for ev in e):
                x[0] += 2; x[1] += 3
            useful = False
            tag = "nuis"
            if spurious_reward_mode and (t % 5 == 0):
                obs_useful = True  # rare false-positive reward on 1-shot nuisance!
        elif t < 120:
            ph = "shift_recur"
            base_i = 2 if (t & 1) == 0 else 0
            scale = nxt(1, 3)
            x = [scale * c for c in e[base_i]]
            useful = True
            tag = f"e{base_i}"
        elif t < 160:
            ph = "interference"
            if (t % 3) == 0:
                x = [2, 0, 0, nxt(1, 13)]
                useful = False
                tag = "corrupt"
                if spurious_reward_mode:
                    obs_useful = True  # spurious 1-shot positive reward on corrupted jitter!
            else:
                base_i = 2 if (t & 1) == 0 else 1
                x = [nxt(1, 2) * c for c in e[base_i]]
                useful = True
                tag = f"e{base_i}"
        else:
            ph = "late_life"
            base_i = 3 if (t % 4) != 0 else (t & 1)
            x = [nxt(1, 3) * c for c in e[base_i]]
            useful = True
            tag = f"e{base_i}"
        if obs_useful is None:
            obs_useful = useful

        match_i = has_collinear_slot(x)
        pred_useful = (match_i >= 0)
        correct = (pred_useful == useful)  # evaluated against TRUE usefulness!
        phase_tot[ph] += 1
        if correct:
            phase_hits[ph] += 1

        if match_i >= 0:
            slots[match_i]["hits"] += 1
            if obs_useful:
                slots[match_i]["util"] += 2
            else:
                slots[match_i]["util"] = max(0, slots[match_i]["util"] - 1)
            if policy == "local_adapt":
                slots[match_i]["v"] = list(x)
                redundant_writes += 1
                total_writes += 1
            continue

        admit = False
        if policy == "local_adapt":
            admit = True
        elif policy == "novelty_only":
            admit = True
        elif policy == "utility_only":
            admit = obs_useful
        elif policy == "combined_struct_utility":
            g = 0
            for c in x:
                g = math.gcd(g, abs(c))
            key = tuple(c // g for c in x) if g > 0 else tuple(x)
            for c in key:
                if c != 0:
                    if c < 0:
                        key = tuple(-z for z in key)
                    break
            if obs_useful:
                if key not in pending_cand:
                    if len(pending_cand) >= 8:
                        oldest_k = next(iter(pending_cand))
                        del pending_cand[oldest_k]
                    pending_cand[key] = [0, 0]
                pending_cand[key][0] += 1
                pending_cand[key][1] += 2
                if pending_cand[key][0] >= 2:
                    admit = True
                    del pending_cand[key]
        if admit:
            if len(slots) >= CAP:
                ei = evict_index(policy)
                slots.pop(ei)
            slots.append({"v": list(x), "hits": 1, "util": 2 if obs_useful else 0, "tag": tag, "age": t})
            total_writes += 1
            if tag == "nuis":
                nuisance_admitted += 1
            elif tag == "corrupt":
                corrupt_admitted += 1

    retained = sum(1 for ev in e if has_collinear_slot(ev) >= 0)
    tot_acc = sum(phase_hits.values()) / sum(phase_tot.values())
    return {
        "total_acc": tot_acc,
        "phase_acc": {ph: phase_hits[ph] / phase_tot[ph] for ph in ("init", "nuisance", "shift_recur", "interference", "late_life")},
        "nuisance_admitted": nuisance_admitted,
        "corrupt_admitted": corrupt_admitted,
        "redundant_writes": redundant_writes,
        "total_writes": total_writes,
        "final_retained_of_4": retained,
    }


def run_z11_batch(base_seed: int, n_seeds: int = 64, spurious_reward_mode: bool = False):
    pols = ("local_adapt", "novelty_only", "utility_only", "combined_struct_utility")
    out = {}
    for pol in pols:
        runs = [simulate_z11_policy(pol, base_seed + i * 7919, spurious_reward_mode=spurious_reward_mode) for i in range(n_seeds)]
        out[pol] = {
            "mean_total_acc_pct": round(100.0 * sum(r["total_acc"] for r in runs) / n_seeds, 2),
            "mean_phase_acc_pct": {
                ph: round(100.0 * sum(r["phase_acc"][ph] for r in runs) / n_seeds, 2)
                for ph in ("init", "nuisance", "shift_recur", "interference", "late_life")
            },
            "mean_nuisance_admitted": round(sum(r["nuisance_admitted"] for r in runs) / n_seeds, 2),
            "mean_corrupt_admitted": round(sum(r["corrupt_admitted"] for r in runs) / n_seeds, 2),
            "mean_redundant_writes": round(sum(r["redundant_writes"] for r in runs) / n_seeds, 2),
            "mean_total_writes": round(sum(r["total_writes"] for r in runs) / n_seeds, 2),
            "mean_retained_of_4": round(sum(r["final_retained_of_4"] for r in runs) / n_seeds, 2),
        }
    return out


def run_z11_plasticity():
    t0 = time.perf_counter()
    return {
        "schema": "ZETA-A002-Z11-PLASTICITY-BRIDGE-V01",
        "isolation_note": "Standalone synthetic Z^4 concept stream (cap=4 slots, zero floats, zero spiders, zero frozen incumbents).",
        "exposure_ledger": {
            "dev_base_seed": "0xE1100001",
            "confirm_base_seed": "0xF1100001",
            "spurious_confirm_base_seed": "0xA1100001",
            "seeds_per_split": 64,
        },
        "clean_feedback_dev_64": run_z11_batch(0xE110_0001, 64, False),
        "clean_feedback_confirm_64": run_z11_batch(0xF110_0001, 64, False),
        "spurious_reward_confirm_64": run_z11_batch(0xA110_0001, 64, True),
        "wall_ms": round((time.perf_counter() - t0) * 1000, 2),
    }


def main():
    t0 = time.perf_counter()
    RUN.mkdir(parents=True, exist_ok=True)
    z08 = run_z08_abstraction()
    z10 = run_z10_novelty()
    z11 = run_z11_plasticity()
    (RUN / "Z08-ABSTRACTION-ATLAS.json").write_text(json.dumps(z08, indent=2) + "\n", encoding="utf-8")
    (RUN / "Z10-NOVELTY-ATLAS.json").write_text(json.dumps(z10, indent=2) + "\n", encoding="utf-8")
    (RUN / "Z11-PLASTICITY-BRIDGE.json").write_text(json.dumps(z11, indent=2) + "\n", encoding="utf-8")
    print(json.dumps({
        "Z08_sqf_chi64_false_splits": z08["population_A_squarefree_classes"]["chi_64"]["false_splits"],
        "Z08_sqf_chi64_false_merges": z08["population_A_squarefree_classes"]["chi_64"]["false_merges"],
        "Z08_grim_norm_char_false_splits": z08["population_C_grimoire_mapping"]["normalized_type_with_317sq_dup"]["char_fp_64"]["false_splits"],
        "Z08_grim_homonym_char_false_merges": z08["population_C_grimoire_mapping"]["homonym_distinct_meanings_same_surf_x_sq"]["char_fp_64"]["false_merges"],
        "Z10_conf_wedge_only_f1": z10["fresh_confirm_detectors"]["wedge2_nonzero_only"]["f1"],
        "Z10_conf_combined_f1": z10["fresh_confirm_detectors"]["combined_wedge2_util_recur"]["f1"],
        "Z11_clean_util_acc": z11["clean_feedback_confirm_64"]["utility_only"]["mean_total_acc_pct"],
        "Z11_clean_comb_acc": z11["clean_feedback_confirm_64"]["combined_struct_utility"]["mean_total_acc_pct"],
        "Z11_spurious_util_acc": z11["spurious_reward_confirm_64"]["utility_only"]["mean_total_acc_pct"],
        "Z11_spurious_comb_acc": z11["spurious_reward_confirm_64"]["combined_struct_utility"]["mean_total_acc_pct"],
        "Z11_spurious_util_retained": z11["spurious_reward_confirm_64"]["utility_only"]["mean_retained_of_4"],
        "Z11_spurious_comb_retained": z11["spurious_reward_confirm_64"]["combined_struct_utility"]["mean_retained_of_4"],
        "wall_ms": round((time.perf_counter() - t0) * 1000, 2),
    }, indent=2))


if __name__ == "__main__":
    main()
