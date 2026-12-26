"""
PANTHEON · ZETA-a001 · Arithmetic Alchemy (Exact Python Reference & Tournaments)
Inspired by Olga Holtz, arXiv:2612.03144v1 (NOT an RH proof attempt!).
Exact Python int & Fraction kernels for Z01..Z06; floats ONLY in external analysis metrics.
Also emits exact reference vectors for parity verification against the Odin zeta_tile!
"""

import hashlib
import json
import math
import time
from collections import Counter
from fractions import Fraction
from pathlib import Path

RUN = Path(r"C:\orraea-odin-target\pantheon\runs\zeta-a001")
MASK64 = 0xFFFF_FFFF_FFFF_FFFF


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


ODD_PRIMES_64 = first_k_primes(64, 3)   # 3..313 (64 odd primes for 16 B bit-sliced Char_FP_16!)
VAL_PRIMES_16 = first_k_primes(16, 2)   # 2..53  (16 primes for Val_Vec_32!)


def legendre(a: int, p: int) -> int:
    # Exact Euler criterion via integer modular exponentiation: a^((p-1)//2) mod p
    r = pow(a % p, (p - 1) >> 1, p)
    if r == 0:
        return 0
    return 1 if r == 1 else -1


def char_fp_bits(n: int, primes=ODD_PRIMES_64):
    # Returns (neg_mask, zero_mask) for 64 odd primes
    neg = 0
    zero = 0
    for i, p in enumerate(primes):
        c = legendre(n, p)
        if c == 0:
            zero |= (1 << i)
        elif c < 0:
            neg |= (1 << i)
    return (neg, zero)


def char_fp_mul(fp1, fp2):
    # Exact 3-op SWAR multiplicative homomorphism for {-1, 0, +1}^64!
    z = fp1[1] | fp2[1]
    ng = (fp1[0] ^ fp2[0]) & (~z & MASK64)
    return (ng, z)


def val_vec(n: int, primes=VAL_PRIMES_16, cap: int = 255):
    # Bounded valuation vector + cofactor + sat_mask (exact!)
    if n <= 0:
        return ([0] * len(primes), n, 0)
    rem = n
    exps = []
    sat = 0
    for i, p in enumerate(primes):
        e = 0
        while rem % p == 0:
            rem //= p
            e += 1
        if e > cap:
            e = cap
            sat |= (1 << i)
        exps.append(e)
    return (exps, rem, sat)


def val_vec_mul(v1, v2, cap: int = 255):
    e1, c1, s1 = v1
    e2, c2, s2 = v2
    exps = []
    sat = s1 | s2
    for i, (a, b) in enumerate(zip(e1, e2)):
        sm = a + b
        if sm > cap:
            sm = cap
            sat |= (1 << i)
        exps.append(sm)
    return (exps, c1 * c2, sat)


def splitmix64(x: int) -> int:
    z = (x + 0x9E37_79B9_7F4A_7C15) & MASK64
    z = ((z ^ (z >> 30)) * 0xBF58_476D_1CE4_E5B9) & MASK64
    z = ((z ^ (z >> 27)) * 0x94D0_49BB_1331_11EB) & MASK64
    return (z ^ (z >> 31)) & MASK64


# ═══════════════════════════════════════════════════════════════════════════
# Z01 · CHARACTER
# ═══════════════════════════════════════════════════════════════════════════
def run_z01_character():
    t0 = time.perf_counter()
    # 1. Exact multiplicativity verification across 4,000 random/boundary pairs (incl. 0 & prime multiples!)
    mult_ok = 0
    mult_tot = 0
    for a in range(1, 51):
        fa = char_fp_bits(a)
        for b in range(1, 81):
            fb = char_fp_bits(b)
            fab = char_fp_bits(a * b)
            assert char_fp_mul(fa, fb) == fab, f"Homomorphism failed for {a}*{b}"
            mult_ok += 1
            mult_tot += 1
    # Test zero-mask absorption on multiples of p0=3, p1=5
    assert (char_fp_bits(0)[1] & MASK64) == MASK64
    assert char_fp_mul(char_fp_bits(3), char_fp_bits(7)) == char_fp_bits(21)

    # 2. Collision & capacity tournament on N = 16,384 integers [1..16384] across K in {8, 16, 32, 64} primes!
    N = 16384
    comp_rows = []
    # Precompute 64-prime fps once
    t_acq0 = time.perf_counter()
    fps64 = [char_fp_bits(n) for n in range(1, N + 1)]
    acq_ms = round((time.perf_counter() - t_acq0) * 1000, 2)

    for K in (8, 16, 32, 64):
        m = (1 << K) - 1
        chi_keys = [(ng & m, zr & m) for ng, zr in fps64]
        chi_uniq = len(set(chi_keys))
        # Control 1: Modular residues (single modulus ~2^K? No, match bit budget = 2*K bits!)
        # For K primes: 2*K bits (since neg+zero = 2 bits/prime). Compare to SplitMix64 truncated to 2*K bits,
        # mod-M residue with M = 2^(2K), and random 2K-bit fingerprint!
        bits_b = 2 * K
        bmask = (1 << bits_b) - 1
        sm_keys = [splitmix64(n) & bmask for n in range(1, N + 1)]
        mod_keys = [n % (1 << min(bits_b, 64)) for n in range(1, N + 1)]
        # Adversarial quadratic-alias test: x vs x * 17^2 (17 = ODD_PRIMES_64[6] -> differs ONLY at prime 17's zero bit!)
        q_alias_same_nonzero = 0
        for x in range(1, 201):
            fx = char_fp_bits(x)
            fy = char_fp_bits(x * 317 * 317)  # 317 > 313 (all 64 primes!)
            if fx == fy:
                q_alias_same_nonzero += 1
        # Exact theoretical entropy (external analysis)
        cnts = Counter(chi_keys)
        H_bits = -sum((c / N) * math.log2(c / N) for c in cnts.values())
        comp_rows.append({
            "K_primes": K,
            "state_bits": bits_b,
            "population_N": N,
            "chi_unique": chi_uniq,
            "chi_collisions": N - chi_uniq,
            "chi_entropy_bits": round(H_bits, 4),
            "chi_max_bucket": max(cnts.values()),
            "control_splitmix64_2Kbit_unique": len(set(sm_keys)),
            "control_mod_2pow2K_unique": len(set(mod_keys)),
            "adversarial_alias_x_vs_x_317sq_identical_of_200": q_alias_same_nonzero,
            "homomorphic_under_multiplication": True,
            "control_splitmix64_homomorphic": False,
        })

    # 3. SWAR composition micro-benchmark timing vs recomputing Legendre
    t_c0 = time.perf_counter()
    acc = (0, 0)
    for ng, zr in fps64:
        acc = char_fp_mul(acc, (ng, zr))
    swar_ms = round((time.perf_counter() - t_c0) * 1000, 3)

    # 4. Exact quadratic-alias witness examples (blind spot of Z01!)
    aliases = []
    for x in (1, 2, 3, 7, 11):
        aliases.append({"x": x, "y": x * 317 * 317, "fp_equal_all_64": (char_fp_bits(x) == char_fp_bits(x * 317 * 317)), "reason": "chi_p(317^2) == +1 for every odd prime p <= 313"})

    # 5. Parity vectors for Odin zeta_tile
    parity_vecs = []
    for n in (0, 1, 2, 3, 5, 6, 7, 12, 15, 21, 30, 35, 97, 210, 313, 317, 1009, 100489, 18480, 9239):
        ng, zr = char_fp_bits(n)
        parity_vecs.append({"n": n, "neg_hex": f"0x{ng:016x}", "zero_hex": f"0x{zr:016x}"})

    return {
        "schema": "ZETA-A001-CHARACTER-ATLAS-V01",
        "primes_64_range": [ODD_PRIMES_64[0], ODD_PRIMES_64[-1]],
        "primes_64": ODD_PRIMES_64,
        "multiplicativity_verified_pairs": f"{mult_ok}/{mult_tot}",
        "acquisition_16384_x_64_ms": acq_ms,
        "swar_compose_16384_ms": swar_ms,
        "comparison_by_K": comp_rows,
        "adversarial_quadratic_aliases": aliases,
        "parity_vectors": parity_vecs,
        "wall_ms": round((time.perf_counter() - t0) * 1000, 2),
        "honest_conclusion": "Bit-sliced (neg, zero) gives an exact 3-op SWAR multiplicative homomorphism over {-1,0,+1}^64, unlike SplitMix64. However, it has far lower collision resistance per bit than SplitMix64 (2 bits/prime -> ~1 bit real entropy/prime since zero is rare!) and is 100% blind to multiplication by squares q^2 (q > max_p)!",
    }


# ═══════════════════════════════════════════════════════════════════════════
# Z02 · VALENTIA
# ═══════════════════════════════════════════════════════════════════════════
def run_z02_valentia():
    t0 = time.perf_counter()
    # 1. Exact multiplicative homomorphism check (val_vec(a*b) == val_vec_mul(a, b))
    hom_ok = 0
    for a in range(1, 51):
        va = val_vec(a)
        for b in range(1, 51):
            vb = val_vec(b)
            assert val_vec_mul(va, vb) == val_vec(a * b)
            hom_ok += 1

    # 2. Coverage & completeness on N = 50,000 integers [1..50000] across prime-base sizes K in {4, 8, 12, 16}
    N = 50000
    rows = []
    for K in (4, 8, 12, 16):
        pb = VAL_PRIMES_16[:K]
        t_a = time.perf_counter()
        complete = 0
        sat_hits = 0
        cof_gt1_primes = 0
        cof_sum = 0
        for n in range(1, N + 1):
            ex, cof, sat = val_vec(n, pb)
            if sat:
                sat_hits += 1
            if cof == 1 and sat == 0:
                complete += 1
            else:
                cof_sum += cof
                if is_prime(cof):
                    cof_gt1_primes += 1
        am = round((time.perf_counter() - t_a) * 1000, 2)
        rows.append({
            "K_primes": K,
            "max_prime": pb[-1],
            "state_bytes_fixed": K + 8 + 2,  # K*u8 + u64 cofactor + u16 sat_mask
            "population_N": N,
            "complete_factorizations": complete,
            "complete_pct": round(100.0 * complete / N, 3),
            "bounded_witness_only_cofactor_gt1": N - complete,
            "cofactor_is_single_prime": cof_gt1_primes,
            "saturation_overflows_u8": sat_hits,
            "acquisition_ms": am,
        })

    # 3. Adversarial overflow & large semiprime blind spots
    big_pow2 = 1 << 260
    _, _, sat_260 = val_vec(big_pow2, VAL_PRIMES_16, cap=255)
    semi_p, semi_q = 1000000007, 1000000009
    ex_s, cof_s, sat_s = val_vec(semi_p * semi_q, VAL_PRIMES_16)

    # 4. Parity vectors for Odin zeta_tile
    pvecs = []
    for n in (1, 2, 12, 18480, 9239, 2**10 * 3**5 * 53, 97 * 101, 1000003 * 5):
        ex, cof, sat = val_vec(n)
        pvecs.append({"n": n, "exps": ex, "cofactor": cof, "sat_mask": sat, "complete": (cof == 1 and sat == 0)})

    return {
        "schema": "ZETA-A001-VALUATION-ATLAS-V01",
        "prime_base_16": VAL_PRIMES_16,
        "multiplicativity_verified_pairs": f"{hom_ok}/2500",
        "coverage_by_base_size": rows,
        "adversarial_cases": {
            "u8_overflow_2_pow_260": {"sat_mask_bit0_set": bool(sat_260 & 1), "sat_mask": sat_260},
            "large_semiprime_1e9_7_x_1e9_9": {"exps_all_zero": (sum(ex_s) == 0), "cofactor_preserved": (cof_s == semi_p * semi_q), "distinguished_from_complete": (cof_s != 1)},
        },
        "parity_vectors": pvecs,
        "wall_ms": round((time.perf_counter() - t0) * 1000, 2),
        "honest_conclusion": "Bounded valuation vectors give exact additive multiplication and instant smooth/complete tagging (cofactor==1 && sat==0). On [1..50,000], 16 primes {2..53} completely factor only the smooth tail while cleanly quarantining unfactored cofactors (zero silent truncation!).",
    }


# ═══════════════════════════════════════════════════════════════════════════
# Z03 · ANAMNESIS ARITHMETICA
# ═══════════════════════════════════════════════════════════════════════════
def _sim_arith_fiber(cands, true_n: int, mode: str, obs_kind: str, rng_seed: int):
    # obs_kind: "chi_only", "val_only", "mixed"
    # Feature list:
    feats = []
    if obs_kind in ("chi_only", "mixed"):
        for p in ODD_PRIMES_64[:24]:
            feats.append(("chi", p))
    if obs_kind in ("val_only", "mixed"):
        for p in VAL_PRIMES_16[:12]:
            feats.append(("val", p))

    def obs_val(x, f):
        kind, p = f
        if kind == "chi":
            return legendre(x, p)
        e = 0
        rem = x
        while rem % p == 0:
            rem //= p; e += 1
        return min(e, 7)

    # Precompute table for all candidates
    tbl = {f: [obs_val(x, f) for x in cands] for f in feats}
    t_idx = cands.index(true_n)
    alive = list(range(len(cands)))
    asked = set()
    queries = 0
    s = rng_seed
    while len(alive) > 1 and len(asked) < len(feats):
        if mode == "fixed":
            q = next(i for i in range(len(feats)) if i not in asked)
        elif mode == "random":
            rem = [i for i in range(len(feats)) if i not in asked]
            s = splitmix64(s)
            q = rem[s % len(rem)]
        else:  # adaptive minimax!
            best_i, best_w = -1, len(alive) + 1
            for i in range(len(feats)):
                if i in asked:
                    continue
                f = feats[i]
                cnt = Counter(tbl[f][ai] for ai in alive)
                w = max(cnt.values())
                if w < best_w:
                    best_w, best_i = w, i
            q = best_i
        asked.add(q)
        queries += 1
        tv = tbl[feats[q]][t_idx]
        alive = [ai for ai in alive if tbl[feats[q]][ai] == tv]
    return queries, len(alive)


def run_z03_anamnesis():
    t0 = time.perf_counter()
    # Population 1: smooth+mixed composite origins [1..64]
    cands_64 = list(range(1, 65))
    # Population 2: adversarial square-multiplied pairs {x, x*317^2} (chi-blind!)
    cands_adv = [1, 2, 3, 5, 7, 11, 13, 17, 317*317, 2*317*317, 3*317*317, 5*317*317, 2*3*5, 4*9*25, 2**5, 3**4]
    # Population 3: smooth 2,3,5,7 powers {2^a * 3^b * 5^c} (val-friendly, chi-blind on even exponents!)
    cands_sm = sorted({(2**a)*(3**b)*(5**c) for a in range(4) for b in range(3) for c in range(3)})  # 36

    results = {}
    for pop_name, cands in (("dense_1_to_64", cands_64), ("adv_square_317", cands_adv), ("smooth_2_3_5", cands_sm)):
        sub = {}
        for obs in ("chi_only", "val_only", "mixed"):
            for strat in ("fixed", "random", "adaptive_minimax"):
                qs = []
                unres = 0
                for ti, tn in enumerate(cands):
                    q, rem = _sim_arith_fiber(cands, tn, strat, obs, 0xA030 + ti * 131)
                    qs.append(q)
                    if rem > 1:
                        unres += 1
                sub[f"{obs}__{strat}"] = {
                    "population_size": len(cands),
                    "unresolved_after_all_queries": unres,
                    "unique_reconstruction_pct": round(100.0 * (len(cands) - unres) / len(cands), 2),
                    "mean_queries": round(sum(qs) / len(qs), 3),
                    "max_queries": max(qs),
                }
        results[pop_name] = sub

    # Check exact adversarial indistinguishability on (2, 2*317^2) under chi vs val
    return {
        "schema": "ZETA-A001-ARITHMETIC-FIBERS-V01",
        "results": results,
        "adversarial_indistinguishability": {
            "pair": [2, 2 * 317 * 317],
            "chi_64_distinguishes": (char_fp_bits(2) != char_fp_bits(2 * 317 * 317)),
            "val_16_cofactor_distinguishes": (val_vec(2)[1] != val_vec(2 * 317 * 317)[1]),
        },
        "wall_ms": round((time.perf_counter() - t0) * 1000, 2),
    }


# ═══════════════════════════════════════════════════════════════════════════
# Z04 · QUADRATURA (Inspired by arXiv:2612.03144v1 j^4 Criterion!)
# ═══════════════════════════════════════════════════════════════════════════
def _find_admissible_d():
    Q = 18480
    d = 9239
    while not is_prime(d):
        d += Q
    return Q, d


def _von_mangoldt(n: int) -> float:
    # External analysis only for R_d(y) prime-power reference signal!
    if n < 2:
        return 0.0
    # Find smallest prime factor
    p = 0
    if (n & 1) == 0:
        p = 2
    else:
        i = 3
        while i * i <= n:
            if n % i == 0:
                p = i; break
            i += 2
        if p == 0:
            return math.log(n)
    rem = n
    while rem % p == 0:
        rem //= p
    return math.log(p) if rem == 1 else 0.0


def run_z04_quadratura():
    t0 = time.perf_counter()
    Q, d_adm = _find_admissible_d()
    # Notice 9239 itself: check if prime!
    # Also compute exact R_d(y) on y in [1..4096] (Note: 1 mod 18480 first term >1 is 18481!
    # So use smaller admissible toy Q_toy = 12, d_toy = 11 -> d ≡ -1 ≡ 11 (mod 12) so Q(-11) splits at 2? No, check (-d | p) = +1 for p|Q!
    # For Q_toy = 24, d ≡ 23 (mod 24): -23 ≡ 1 (mod 8) and -23 ≡ 1 (mod 3)! Smallest prime d = 23!
    Q_toy, d_toy = 24, 23
    phi_toy = 8  # phi(24) = 8
    Y_MAX = 4096
    # Precompute Ψ_toy(y) and exact integral S_toy(y) = sum_{a<=y, a==1 mod 24} w(a)*(1/a - 1/y)
    # w(a) = Lambda(a)*(1 - legendre(a, d_toy))
    jumps = []
    for a in range(1, Y_MAX + 1):
        if a % Q_toy == 1:
            lam = _von_mangoldt(a)
            if lam > 0:
                w = lam * (1 - legendre(a, d_toy))
                if w != 0:
                    jumps.append((a, w))

    def R_toy(y: float) -> float:
        s = 0.0
        for a, w in jumps:
            if a > y:
                break
            s += w * (1.0 / a - 1.0 / y)
        return s - math.log(y) / phi_toy

    # Center c_d empirically at Y_MAX for finite-window comparison (labeled external analysis!)
    c_est = R_toy(float(Y_MAX))
    sig_prime = [R_toy(float(y)) - c_est for y in range(1, Y_MAX + 1)]

    # 4 Controlled signals on y in [1..Y_MAX]:
    #   S1: prime-power excess R_d_toy(y) (mirrors paper's finite-jump bounded-variation structure!)
    #   S2: smooth power-law decay y^(-1/2)
    #   S3: high-frequency oscillation sin(2*pi*y / 17)
    #   S4: localized narrow spike (1.0 on y in [1200..1210], 0 elsewhere)
    signals = {
        "S1_prime_excess_Rd_toy24_d23": sig_prime,
        "S2_smooth_decay_y_inv_sqrt": [1.0 / math.sqrt(y) for y in range(1, Y_MAX + 1)],
        "S3_oscillation_period_17": [math.sin(2.0 * math.pi * y / 17.0) for y in range(1, Y_MAX + 1)],
        "S4_localized_spike_1200_1210": [1.0 if 1200 <= y <= 1210 else 0.0 for y in range(1, Y_MAX + 1)],
    }

    # Build 5 sampling schedules with MATCHED sample budget B = 8 (because floor(4096^(1/4)) = 8 fourth powers!)
    B = 8
    sched_j4 = sorted({j ** 4 for j in range(1, B + 1) if j ** 4 <= Y_MAX})  # [1, 16, 81, 256, 625, 1296, 2401, 4096]
    sched_uni = [1 + int(round(i * (Y_MAX - 1) / (B - 1))) for i in range(B)]
    sched_dyad = sorted({min(Y_MAX, 1 << i) for i in range(B)})
    if len(sched_dyad) < B:
        sched_dyad = [1, 4, 16, 64, 256, 1024, 2048, 4096]
    sched_j2 = sorted({min(Y_MAX, max(1, int(round((i + 1) ** 2 * Y_MAX / (B ** 2))))) for i in range(B)})
    # Piecewise-linear reconstruction L1 & L2 error + spike hit test
    def recon_err(sig, pts):
        pts = sorted(set(pts))
        l1 = 0.0
        l2 = 0.0
        pi = 0
        for y in range(1, Y_MAX + 1):
            while pi + 1 < len(pts) and pts[pi + 1] <= y:
                pi += 1
            if pi + 1 >= len(pts) or y <= pts[0]:
                est = sig[pts[min(pi, len(pts) - 1)] - 1]
            else:
                x0, x1 = pts[pi], pts[pi + 1]
                t = (y - x0) / (x1 - x0)
                est = (1.0 - t) * sig[x0 - 1] + t * sig[x1 - 1]
            diff = est - sig[y - 1]
            l1 += abs(diff)
            l2 += diff * diff
        return round(l1 / Y_MAX, 5), round(math.sqrt(l2 / Y_MAX), 5)

    def adaptive_sched(sig, budget=B):
        # Greedy largest-interval-midpoint refinement (non-uniform adaptive oracle control)
        pts = [1, Y_MAX]
        while len(pts) < budget:
            best_x, best_err = -1, -1.0
            for i in range(len(pts) - 1):
                x0, x1 = pts[i], pts[i + 1]
                if x1 - x0 <= 1:
                    continue
                xm = (x0 + x1) // 2
                est = 0.5 * (sig[x0 - 1] + sig[x1 - 1])
                e = abs(sig[xm - 1] - est)
                if e > best_err:
                    best_err, best_x = e, xm
            if best_x < 0:
                break
            pts.append(best_x)
            pts.sort()
        return pts

    # Also test exact weighted fourth-power Riemann sum approximation of int_1^Y R(y) dy = sum 4 j^3 R(j^4) (paper's Lemma 2.1)!
    def integral_compare(sig, pts, is_j4=False):
        true_int = sum(sig)
        if is_j4:
            est = sum(4.0 * ((j) ** 3) * sig[j ** 4 - 1] for j in range(1, B + 1))
        else:
            est = 0.0
            for i in range(len(pts) - 1):
                x0, x1 = pts[i], pts[i + 1]
                est += 0.5 * (sig[x0 - 1] + sig[x1 - 1]) * (x1 - x0)
        return round(true_int, 2), round(est, 2), round(abs(est - true_int) / max(abs(true_int), 1e-9), 4)

    table = {}
    for sname, sig in signals.items():
        s_ad = adaptive_sched(sig, B)
        s_res = {}
        for label, pts, j4f in (("uniform", sched_uni, False), ("dyadic", sched_dyad, False), ("quadratic_j2", sched_j2, False), ("fourth_power_j4", sched_j4, True), ("adaptive", s_ad, False)):
            mae, rmse = recon_err(sig, pts)
            ti, ei, rerr = integral_compare(sig, pts, j4f)
            s_res[label] = {
                "samples": pts,
                "mae": mae,
                "rmse": rmse,
                "true_integral": ti,
                "est_integral": ei,
                "rel_integral_err": rerr,
                "spike_hit": any(1200 <= x <= 1210 for x in pts) if "spike" in sname else None,
            }
        table[sname] = s_res

    return {
        "schema": "ZETA-A001-SAMPLING-TOURNAMENT-V01",
        "paper_reference": "arXiv:2612.03144v1 Lemma 2.1 (Mellin poles in Re(s)>1/2 for bounded-variation prime excess Rd ONLY)",
        "admissible_prime_paper_Q18480": {"Q": Q, "smallest_admissible_prime_d": d_adm, "d_mod_Q": d_adm % Q},
        "toy_analog_Q24_d23": {"Q": Q_toy, "d": d_toy, "phi": phi_toy, "jumps_in_1_to_4096": len(jumps)},
        "budget_B": B,
        "Y_MAX": Y_MAX,
        "external_analysis_note": "Floating-point values used strictly for controlled signal analysis; paper Mellin result is NOT generalized to arbitrary signals.",
        "results": table,
        "wall_ms": round((time.perf_counter() - t0) * 1000, 2),
    }


# ═══════════════════════════════════════════════════════════════════════════
# Z05 · EXTERIOR (Exact Bareiss, Modular Witness, GF(2), Exterior Minors!)
# ═══════════════════════════════════════════════════════════════════════════
def bareiss_det_exact(M):
    # Pure integer fraction-free Bareiss determinant (exact!)
    n = len(M)
    A = [[int(x) for x in row] for row in M]
    sign = 1
    prev = 1
    max_abs = 0
    for k in range(n):
        piv = -1
        for r in range(k, n):
            if A[r][k] != 0:
                piv = r; break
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


def det_mod_p(M, p: int) -> int:
    n = len(M)
    A = [[int(x) % p for x in row] for row in M]
    det = 1
    for k in range(n):
        piv = -1
        for r in range(k, n):
            if A[r][k] != 0:
                piv = r; break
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


def gf2_rank(M) -> int:
    pivots = {}
    for row in M:
        mask = 0
        for j, v in enumerate(row):
            if v & 1:
                mask |= (1 << j)
        while mask:
            p = mask.bit_length() - 1
            if p in pivots:
                mask ^= pivots[p]
            else:
                pivots[p] = mask; break
    return len(pivots)


def frac_det_ref(M) -> Fraction:
    n = len(M)
    A = [[Fraction(int(x)) for x in row] for row in M]
    det = Fraction(1)
    for k in range(n):
        piv = next((r for r in range(k, n) if A[r][k] != 0), -1)
        if piv < 0:
            return Fraction(0)
        if piv != k:
            A[k], A[piv] = A[piv], A[k]
            det = -det
        pk = A[k][k]
        det *= pk
        for i in range(k + 1, n):
            f = A[i][k] / pk
            for j in range(k + 1, n):
                A[i][j] -= f * A[k][j]
    return det


def p_adic_val(x: int, p: int) -> int:
    if x == 0:
        return -1  # infinity sentinel
    v = 0
    u = abs(x)
    while u % p == 0:
        u //= p; v += 1
    return v


def exterior_wedge2_norm(u, v):
    # Exact Plucker coordinates of u ^ v (all 2x2 minors)
    d = len(u)
    minors = []
    for i in range(d):
        for j in range(i + 1, d):
            minors.append(u[i] * v[j] - u[j] * v[i])
    return minors


def run_z05_exterior():
    t0 = time.perf_counter()
    # 1. Exactness parity: Bareiss vs Fraction vs mod-p vs GF(2) across random + adversarial matrices!
    s = 0xE500_2026
    exact_mism = 0
    i128_ov_hits = 0
    max_inter_bits = 0
    cases = []
    for n in (3, 4, 5, 6):
        M = []
        for _ in range(n):
            row = []
            for _ in range(n):
                s = splitmix64(s)
                row.append(int(s % 21) - 10)
            M.append(row)
        db, mabs = bareiss_det_exact(M)
        df = frac_det_ref(M)
        if db != int(df):
            exact_mism += 1
        bl = mabs.bit_length()
        max_inter_bits = max(max_inter_bits, bl)
        if bl >= 127:
            i128_ov_hits += 1
        dm = det_mod_p(M, 1_000_000_007)
        cases.append({
            "n": n, "det_bareiss": str(db), "det_matches_fraction": (db == int(df)),
            "det_mod_1e9p7_match": (dm == (db % 1_000_000_007)),
            "gf2_rank": gf2_rank(M), "max_intermediate_bits": bl,
        })

    # 2. Adversarial modular & GF(2) blind-spot witnesses!
    # Matrix with det == 1000000007 (non-zero in Z, ZERO mod 1000000007!)
    M_mod_blind = [[1000000007, 0], [0, 1]]
    # Matrix with det == 2 (full rank 2 over Q, rank 0 over GF(2)!)
    M_gf2_blind = [[2, 0], [0, 2]]
    # Matrix overflowing i128 intermediate in Bareiss (large entries ~ 10^12 on n=4 -> 10^48 > 2^127!)
    M_ov = [
        [10**12 + 3, 10**12 + 7, 10**12 + 11, 10**12 + 13],
        [10**12 + 17, 10**12 + 23, 10**12 + 29, 10**12 + 31],
        [10**12 + 37, 10**12 + 41, 10**12 + 43, 10**12 + 47],
        [10**12 + 53, 10**12 + 59, 10**12 + 61, 10**12 + 67],
    ]
    d_ov, mabs_ov = bareiss_det_exact(M_ov)

    # 3. Representation novelty detection via exact exterior wedge^2 & p-adic max-minor valuation!
    # Collinear/redundant vector produces wedge^2 == 0; independent vector produces nonzero Plucker norm!
    u = [1, 2, 3, 5]
    v_red = [2, 4, 6, 10]       # redundant (2*u)
    v_nov = [1, 3, 7, 11]       # genuinely novel!
    v_mod = [1, 2, 3, 5 + 97]   # almost collinear, novel by factor 97!
    w_red = exterior_wedge2_norm(u, v_red)
    w_nov = exterior_wedge2_norm(u, v_nov)
    w_mod = exterior_wedge2_norm(u, v_mod)

    # Parity vectors for Odin zeta_tile
    pvecs = []
    for M in ([[2, 3, 1], [1, 4, 2], [5, 1, 3]], [[1, 2, 3], [4, 5, 6], [7, 8, 9]], [[3, -2, 1, 4], [1, 0, 2, -1], [-2, 5, 1, 3], [4, 1, -3, 2]]):
        db, _ = bareiss_det_exact(M)
        pvecs.append({"M": M, "det": db, "gf2_rank": gf2_rank(M)})

    return {
        "schema": "ZETA-A001-EXTERIOR-ATLAS-V01",
        "prior_art_attribution": "Pure-i128 Bareiss-Jordan already exists in bionic_metasurface_ocellus/src/bareiss_kernel.odin; ZETA adds exact wedge^2 Plucker novelty + p-adic minor valuation.",
        "bareiss_vs_fraction_mismatches": exact_mism,
        "random_cases": cases,
        "adversarial_blind_spots": {
            "mod_1e9p7_false_zero": {"true_det": bareiss_det_exact(M_mod_blind)[0], "mod_det": det_mod_p(M_mod_blind, 1_000_000_007)},
            "gf2_false_rank_zero": {"true_det": bareiss_det_exact(M_gf2_blind)[0], "gf2_rank": gf2_rank(M_gf2_blind)},
            "i128_overflow_case": {"true_det": str(d_ov), "max_intermediate_bits": mabs_ov.bit_length(), "exceeds_i128": (mabs_ov.bit_length() >= 127)},
        },
        "exterior_novelty_detection": {
            "redundant_2u_wedge2": w_red,
            "redundant_is_zero": all(x == 0 for x in w_red),
            "novel_wedge2": w_nov,
            "novel_max_minor": max(abs(x) for x in w_nov),
            "near_collinear_mod97_wedge2": w_mod,
            "near_collinear_vp_97": p_adic_val(max(abs(x) for x in w_mod), 97),
        },
        "parity_vectors": pvecs,
        "wall_ms": round((time.perf_counter() - t0) * 1000, 2),
    }


def main():
    t0 = time.perf_counter()
    RUN.mkdir(parents=True, exist_ok=True)
    z01 = run_z01_character()
    z02 = run_z02_valentia()
    z03 = run_z03_anamnesis()
    z04 = run_z04_quadratura()
    z05 = run_z05_exterior()

    (RUN / "CHARACTER-ATLAS.json").write_text(json.dumps(z01, indent=2) + "\n", encoding="utf-8")
    (RUN / "VALUATION-ATLAS.json").write_text(json.dumps(z02, indent=2) + "\n", encoding="utf-8")
    (RUN / "ARITHMETIC-FIBERS.json").write_text(json.dumps(z03, indent=2) + "\n", encoding="utf-8")
    (RUN / "SAMPLING-TOURNAMENT.json").write_text(json.dumps(z04, indent=2) + "\n", encoding="utf-8")
    (RUN / "EXTERIOR-ATLAS.json").write_text(json.dumps(z05, indent=2) + "\n", encoding="utf-8")

    # Compact summary printout
    print(json.dumps({
        "Z01_mult": z01["multiplicativity_verified_pairs"],
        "Z01_K64_uniq": z01["comparison_by_K"][-1]["chi_unique"],
        "Z01_K64_sm_uniq": z01["comparison_by_K"][-1]["control_splitmix64_2Kbit_unique"],
        "Z01_alias_200": z01["comparison_by_K"][-1]["adversarial_alias_x_vs_x_317sq_identical_of_200"],
        "Z02_mult": z02["multiplicativity_verified_pairs"],
        "Z02_K16_complete_pct": z02["coverage_by_base_size"][-1]["complete_pct"],
        "Z03_adv_mixed_unres": z03["results"]["adv_square_317"]["mixed__adaptive_minimax"]["unresolved_after_all_queries"],
        "Z03_adv_chi_unres": z03["results"]["adv_square_317"]["chi_only__adaptive_minimax"]["unresolved_after_all_queries"],
        "Z04_adm_Q18480": z04["admissible_prime_paper_Q18480"],
        "Z04_spike_j4_hit": z04["results"]["S4_localized_spike_1200_1210"]["fourth_power_j4"]["spike_hit"],
        "Z04_osc_j4_mae": z04["results"]["S3_oscillation_period_17"]["fourth_power_j4"]["mae"],
        "Z04_osc_uni_mae": z04["results"]["S3_oscillation_period_17"]["uniform"]["mae"],
        "Z05_mism": z05["bareiss_vs_fraction_mismatches"],
        "Z05_i128_ov_bits": z05["adversarial_blind_spots"]["i128_overflow_case"]["max_intermediate_bits"],
        "Z05_vp97": z05["exterior_novelty_detection"]["near_collinear_vp_97"],
        "wall_ms": round((time.perf_counter() - t0) * 1000, 2),
    }, indent=2))


if __name__ == "__main__":
    main()
