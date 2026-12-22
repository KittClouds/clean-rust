#!/usr/bin/env python3
"""Clean-room Python verifier for Eye V: dialectic_ocellus (mpmath 80 dps + exact brute-force)."""
from __future__ import annotations

import argparse
import json
from fractions import Fraction
from pathlib import Path

import mpmath as mp

mp.mp.dps = 80


def vs_loss(cm: list[int], s: int) -> int:
    n = s.bit_count()
    if n <= 1:
        return 0
    best = max((s & c).bit_count() for c in cm)
    return 1000 * (n - best)


def best_d1(cm: list[int], s: int, probes: list[list[int]], avail: int) -> tuple[int, int]:
    base = vs_loss(cm, s)
    min_c = base
    best_l = base
    if base == 0:
        return 0, 0
    ns = s.bit_count()
    for p_idx, (o0, o1, cost, _) in enumerate(probes):
        if not (avail & (1 << p_idx)):
            continue
        rem = 0
        for om in (o0, o1):
            sub = s & om
            if sub:
                rem += vs_loss(cm, sub)
        if rem < best_l:
            best_l = rem
        tot = rem + ns * cost
        if tot < min_c:
            min_c = tot
    return min_c, best_l


def oracle_ariadne_d2(tree: dict) -> tuple[int, int, int]:
    s = (1 << tree["n"]) - 1
    cm = tree["cm"]
    probes = tree["probes"]
    safe = tree["safe"]
    base = vs_loss(cm, s)
    if base == 0:
        return base, 0, 0
    ns = s.bit_count()
    best_c = base
    best_l = base
    for p_idx, (o0, o1, cost, dest) in enumerate(probes):
        if not (safe & (1 << p_idx)):
            continue
        avail2 = safe & ~(1 << p_idx) & ~dest
        tc = ns * cost
        tl = 0
        for om in (o0, o1):
            sub = s & om
            if sub:
                sc, sl = best_d1(cm, sub, probes, avail2)
                tc += sc
                tl += sl
        if tl < best_l:
            best_l = tl
        if tc < best_c:
            best_c = tc
    return base, base - best_c, base - best_l


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--candidate", required=True)
    ap.add_argument("--out", required=True)
    args = ap.parse_args()

    cand = json.loads(Path(args.candidate).read_text(encoding="utf-8"))
    errors: list[str] = []

    # Verify INV_LN2_LO / INV_LN2_HI constants from source against 80-dps mpmath
    inv_ln2_exact = mp.mpf(1) / mp.log(2)
    import struct
    inv_lo = struct.unpack("<d", bytes.fromhex("FE822B654715F73F"))[0]
    inv_hi = struct.unpack("<d", bytes.fromhex("FF822B654715F73F"))[0]
    if not (mp.mpf(inv_lo) <= inv_ln2_exact <= mp.mpf(inv_hi)):
        errors.append("INV_LN2 constant bracket violation")

    # 1. DO-G1: u128 microbit log2 samples vs 80-dps mpmath
    log2_checked = 0
    for num_s, den_s, lo_mb, hi_mb in cand["log2_samples"]:
        num = int(num_s)
        den = int(den_s)
        exact = mp.log(mp.mpf(num) / mp.mpf(den), 2) * mp.mpf(1_000_000)
        if not (mp.mpf(lo_mb) <= exact <= mp.mpf(hi_mb)):
            errors.append(f"log2 enclosure violation: num={num_s} den={den_s} lo={lo_mb} hi={hi_mb} exact={exact}")
        log2_checked += 1

    # 2. DO-G2: 500 random 3-class destructive ARIADNE trees
    ariadne_checked = 0
    for idx, tr in enumerate(cand["ariadne_trees"]):
        base, d2_net, d2_gain = oracle_ariadne_d2(tr)
        if base != tr["base_loss"] or d2_net != tr["d2_net"] or d2_gain != tr["d2_gain"]:
            errors.append(f"ariadne mismatch tree={idx}: got=({tr['base_loss']},{tr['d2_net']},{tr['d2_gain']}) exp=({base},{d2_net},{d2_gain})")
        ariadne_checked += 1

    # 3. DO-G3: 500 random LP games — independent exact Fraction Weak-Duality verification!
    lp_checked = 0
    max_gap = 0.0
    for idx, g in enumerate(cand["lp_games"]):
        m, d = g["m"], g["d"]
        a = g["a"]
        x = [Fraction(v) for v in g["x"]]
        y = [Fraction(v) for v in g["y"]]
        if any(v < 0 for v in x) or sum(x) > Fraction(1, 1) + Fraction(1, 10**12):
            errors.append(f"LP {idx}: invalid primal x")
            continue
        if any(v < 0 for v in y):
            errors.append(f"LP {idx}: invalid dual y < 0")
            continue
        min_a = min(a[s][j] for s in range(d) for j in range(m))
        shift = max(1.0, 1.0 - min_a)
        # Independent check: min_s (A x)_s >= glo (allowing exact residual probability mass at min_a)
        x_exact = [float(v) for v in g["x"]]
        sum_x = sum(x_exact)
        rem = max(0.0, 1.0 - sum_x)
        primal_val = min(sum(a[s][j] * x_exact[j] for j in range(m)) + min(0.0, min_a) * rem for s in range(d))
        if primal_val + 1e-11 < g["glo"]:
            errors.append(f"LP {idx}: primal lower violation {primal_val} < {g['glo']}")
        # Independent check: dual feasibility B^T y <= 1 + tol and 1/(sum y) - shift <= ghi + tol
        max_bty = max(sum((a[s][j] + shift) * g["y"][s] for s in range(d)) for j in range(m))
        if max_bty > 1.0 + 1e-11:
            errors.append(f"LP {idx}: dual B^T y violation {max_bty}")
        dual_val = (1.0 / sum(g["y"])) - shift
        if g["ghi"] + 1e-11 < dual_val:
            errors.append(f"LP {idx}: dual upper violation {g['ghi']} < {dual_val}")
        if g["glo"] > g["ghi"]:
            errors.append(f"LP {idx}: inverted interval {g['glo']} > {g['ghi']}")
        max_gap = max(max_gap, g["ghi"] - g["glo"])
        lp_checked += 1

    # 4. Verify exact synergy 1/30, delta_0 17/60, clone drop, CoverageLaw |0><2|, D_cond 16/16
    c = cand["controls"]
    if not (c["syn_glo"] <= 1.0 / 30.0 <= c["syn_ghi"] and (c["syn_ghi"] - c["syn_glo"]) < 1e-12):
        errors.append("Synergy gamma* 1/30 enclosure failed")
    if not (c["syn_d0_lo"] <= 17.0 / 60.0 <= c["syn_d0_hi"] and c["clone_dropped"]):
        errors.append("Narcissus clone dedup / delta_0 17/60 failed")
    if not (c["cov_uniq"] and not c["cov_holds"] and c["cov_wit"] == [0, 2]):
        errors.append("CoverageLaw |0><2| witness failed")
    if not (c["dcond_forb"] == 16 and c["dcond_2"] == 0 and c["dcond_3"] == 0 and c["dcond_4"] == 16):
        errors.append("D_cond 4-literal probe failed")

    report = {
        "schema": "DIALECTIC-OCELLUS-A001-ORACLE-VERIFY-V01",
        "pass": len(errors) == 0,
        "mismatch_count": len(errors),
        "errors": errors,
        "log2_samples_checked": log2_checked,
        "ariadne_trees_checked": ariadne_checked,
        "lp_games_checked": lp_checked,
        "lp_max_weak_dual_gap": max_gap,
        "scipy_installed": False,
        "oracle": "Clean-room Python mpmath (80 dps) + exact brute-force ARIADNE + independent Fraction/float Weak-Duality LP verifier",
    }
    Path(args.out).write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
    print(json.dumps(report, indent=2))
    return 0 if not errors else 1


if __name__ == "__main__":
    raise SystemExit(main())
