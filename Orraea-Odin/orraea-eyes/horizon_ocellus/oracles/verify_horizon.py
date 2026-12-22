#!/usr/bin/env python3
"""Clean-room Python mpmath/Fraction verifier for Eye II: horizon_ocellus (HO-G1..G4)."""
from __future__ import annotations

import argparse
import json
import math
import struct
from pathlib import Path

import mpmath as mp

mp.mp.dps = 80


def hx_f64(s: str) -> float:
    return struct.unpack("<d", struct.pack("<Q", int(s, 16)))[0]


def mp_f64(s: str) -> mp.mpf:
    return mp.mpf(hx_f64(s))


def verify_saturation(g1: dict, errors: list[str]) -> dict:
    # Verify doubling sample enclosures and deficit bound 0 <= 1 - r <= 2*f
    d_checked = 0
    for idx, s in enumerate(g1["doubling_samples"]):
        a1_lo, a1_hi = mp_f64(s["a1_lo"]), mp_f64(s["a1_hi"])
        a2_lo, a2_hi = mp_f64(s["a2_lo"]), mp_f64(s["a2_hi"])
        should_refuse = (a1_lo <= 0) or (a2_lo <= a1_hi) or (a2_hi >= 4 * a1_lo)
        if s["v"] == 0:
            if should_refuse:
                errors.append(f"HO-G1 doubling[{idx}] falsely certified invalid box")
                continue
            h_lo_true = a1_hi / (2 * mp.sqrt(a1_hi / a2_lo) - 1)
            h_hi_true = a1_lo / (2 * mp.sqrt(a1_lo / a2_hi) - 1)
            r_lo_true = a2_lo / (4 * a1_hi)
            r_hi_true = a2_hi / (4 * a1_lo)
            f_max_true = a1_hi / h_lo_true
            def_max_true = 1 - r_lo_true
            got_hlo, got_hhi = mp_f64(s["h_lo"]), mp_f64(s["h_hi"])
            got_rlo, got_rhi = mp_f64(s["r_lo"]), mp_f64(s["r_hi"])
            got_def, got_f = mp_f64(s["def_hi"]), mp_f64(s["f_hi"])
            if not (got_hlo <= h_lo_true and h_hi_true <= got_hhi):
                errors.append(f"HO-G1 doubling[{idx}] H enclosure violated: got=[{got_hlo},{got_hhi}] true=[{h_lo_true},{h_hi_true}]")
            if not (got_rlo <= r_lo_true and r_hi_true <= got_rhi):
                errors.append(f"HO-G1 doubling[{idx}] r enclosure violated")
            if not (def_max_true <= got_def and got_def <= 2 * got_f):
                errors.append(f"HO-G1 doubling[{idx}] deficit bound violated: def={got_def} 2f={2*got_f} true_def={def_max_true}")
            if not (f_max_true <= got_f):
                errors.append(f"HO-G1 doubling[{idx}] f_hi violated")
            d_checked += 1
        elif not should_refuse:
            errors.append(f"HO-G1 doubling[{idx}] unexpectedly refused valid box")

    # Verify shell-lapse enclosures
    l_checked = 0
    for idx, s in enumerate(g1["lapse_samples"]):
        a_lo, a_hi = mp_f64(s["a_lo"]), mp_f64(s["a_hi"])
        z_lo, z_hi = mp_f64(s["z_lo"]), mp_f64(s["z_hi"])
        should_refuse = (a_lo <= 0) or (z_lo < 0) or (z_hi >= 1)
        if s["v"] == 0:
            if should_refuse:
                errors.append(f"HO-G1 lapse[{idx}] falsely certified invalid input")
                continue
            hl_true = a_lo / (1 - z_lo * z_lo)
            hh_true = a_hi / (1 - z_hi * z_hi)
            got_hl, got_hh = mp_f64(s["h_lo"]), mp_f64(s["h_hi"])
            if not (got_hl <= hl_true and hh_true <= got_hh):
                errors.append(f"HO-G1 lapse[{idx}] enclosure violated")
            l_checked += 1
        elif not should_refuse:
            errors.append(f"HO-G1 lapse[{idx}] unexpectedly refused valid input")

    # Verify two-radius drift enclosures
    dr_checked = 0
    for idx, s in enumerate(g1["drift_samples"]):
        c, r0, eps, t_lo = mp_f64(s["c"]), mp_f64(s["r0"]), mp_f64(s["eps"]), mp_f64(s["t_lo"])
        should_refuse = (r0 <= 0) or (t_lo <= 0) or (eps < 0)
        if s["v"] == 0:
            if should_refuse:
                errors.append(f"HO-G1 drift[{idx}] falsely certified invalid input")
                continue
            ctr = c / r0
            rad = eps / (r0 * t_lo)
            got_hl, got_hh = mp_f64(s["h_lo"]), mp_f64(s["h_hi"])
            if not (got_hl <= ctr - rad and ctr + rad <= got_hh):
                errors.append(f"HO-G1 drift[{idx}] enclosure violated")
            dr_checked += 1
        elif not should_refuse:
            errors.append(f"HO-G1 drift[{idx}] unexpectedly refused valid input")

    if g1["doubling_total"] != 4096 or g1["lapse_total"] != 3072 or g1["drift_total"] != 3072:
        errors.append("HO-G1 total sweep counts mismatch")
    return {"doubling_samples_verified": d_checked, "lapse_samples_verified": l_checked, "drift_samples_verified": dr_checked}


def verify_ladder_and_bits(g2: dict, errors: list[str]) -> dict:
    ladder = [hx_f64(h) for h in g2["ladder_hex"]]
    n = len(ladder)
    for k in range(n - 1):
        if not (ladder[k + 1] < ladder[k]):
            errors.append("HO-G2 ladder not strictly antitone")

    checked = 0
    for idx, s in enumerate(g2["ladder_samples"]):
        qlo, qhi = hx_f64(s["qlo"]), hx_f64(s["qhi"])
        hits = [k for k in range(n) if qlo <= ladder[k] <= qhi]
        if len(hits) == 0:
            if s["v"] != 2 or s["k"] != -1:
                errors.append(f"HO-G2 ladder[{idx}] expected Refused for 0 hits")
        elif len(hits) == 1:
            k0 = hits[0]
            cond = (k0 == 0 or qhi < ladder[k0 - 1]) and (k0 == n - 1 or ladder[k0 + 1] < qlo)
            if not cond or s["v"] != 0 or s["k"] != k0:
                errors.append(f"HO-G2 ladder[{idx}] expected Certified k={k0}, got v={s['v']} k={s['k']}")
        else:
            if s["v"] != 1 or s["slo"] != hits[0] or s["shi"] != hits[-1]:
                errors.append(f"HO-G2 ladder[{idx}] expected Unresolved [{hits[0]},{hits[-1]}]")
        checked += 1

    if g2["pow2_exact_pass"] != 63 or g2["pow2_plus1_starved"] != 63:
        errors.append(f"HO-G2 exact 2^b audit failed: {g2['pow2_exact_pass']}/{g2['pow2_plus1_starved']}")
    if g2["entropy_288012_ok_verdict"] != 0 or g2["entropy_288012_starved_verdict"] != 3:
        errors.append("HO-G2 entropy b=288012 control verdict failed")
    return {"ladder_samples_verified": checked, "pow2_boundaries_verified": 63}


def verify_ood_beta(g3: dict, errors: list[str]) -> dict:
    m, d = g3["m"], g3["d"]
    a, b = mp.mpf(m) / 2, mp.mpf(d - m) / 2
    mu_true = mp.mpf(m) / d
    var_true = mp.mpf(2 * m * (d - m)) / (d * d * (d + 2))
    if not (mp_f64(g3["mu_lo"]) <= mu_true <= mp_f64(g3["mu_hi"])):
        errors.append("HO-G3 mu enclosure violated")
    if not (mp_f64(g3["var_lo"]) <= var_true <= mp_f64(g3["var_hi"])):
        errors.append("HO-G3 var enclosure violated")

    tightness = []
    for row in g3["quantiles"]:
        al = mp_f64(row["alpha"])
        q_lo, q_hi = mp_f64(row["q_lo"]), mp_f64(row["q_hi"])
        cant_hi = mp_f64(row["cant_hi"])
        p_at_lo = 1 - mp.betainc(a, b, 0, q_lo, regularized=True)
        p_at_hi = 1 - mp.betainc(a, b, 0, q_hi, regularized=True)
        if not (p_at_lo >= al >= p_at_hi):
            errors.append(f"HO-G3 quantile enclosure violated at alpha={al}: p(lo)={p_at_lo} p(hi)={p_at_hi}")
        cant_true = mu_true + mp.sqrt(var_true * (1 - al) / al)
        if not (cant_hi >= min(cant_true, mp.mpf(1))):
            errors.append(f"HO-G3 Cantelli upper bound violated at alpha={al}")
        tightness.append({
            "alpha": float(al),
            "beta_q_hi": float(q_hi),
            "beta_q_width": float(q_hi - q_lo),
            "cantelli_q_hi": float(cant_hi),
            "excess_tightness_ratio": round(float((cant_hi - mu_true) / (q_hi - mu_true)), 3),
        })

    # Verify exact tail enclosures (even m + odd m, even d + odd d)
    checks = [
        (16, 768, mp.mpf("0.025"), g3["p_025_lo"], g3["p_025_hi"], "p_025"),
        (15, 768, mp.mpf("0.04"), g3["p_odd_15_768_lo"], g3["p_odd_15_768_hi"], "p_odd_15_768"),
        (15, 767, mp.mpf("0.04"), g3["p_odd_15_767_lo"], g3["p_odd_15_767_hi"], "p_odd_15_767"),
    ]
    tail_widths = {}
    for mc, dc, xc, lo_s, hi_s, lbl in checks:
        p_true = 1 - mp.betainc(mp.mpf(mc) / 2, mp.mpf(dc - mc) / 2, 0, xc, regularized=True)
        plo, phi = mp_f64(lo_s), mp_f64(hi_s)
        if not (plo <= p_true <= phi):
            errors.append(f"HO-G3 {lbl} enclosure violated: got=[{plo},{phi}] true={p_true}")
        tail_widths[lbl] = {
            "true": float(p_true),
            "width": float(phi - plo),
            "rel_width": float((phi - plo) / p_true) if p_true > 0 else 0.0,
        }

    if g3["random_vecs"] != 2000 or g3["naive_gate_refused"] != 2000:
        errors.append(f"HO-G3 naive bulk gate did not refuse all 2000 random vectors: {g3['naive_gate_refused']}")
    # Compare naive <0.025 excess rate against theoretical P(Beta(8,376)>=0.025) (~25.76%)
    if g3["naive_025_exceed"] < 350 or g3["naive_025_exceed"] > 700:
        errors.append(f"HO-G3 unexpected naive_025_exceed count: {g3['naive_025_exceed']}")
    # Calibrated alpha=0.01 false positives should be well controlled (~20 expected out of 2000)
    if g3["calib_a01_accepted"] > 60:
        errors.append(f"HO-G3 calibrated alpha=0.01 false positives too high: {g3['calib_a01_accepted']}")
    # Verify vector sample stats are sane
    for idx, vs in enumerate(g3["vec_samples"]):
        pr, pt = hx_f64(vs["proj"]), hx_f64(vs["part"])
        if not (0.0 <= pr <= 1.0 and 1.0 <= pt <= d):
            errors.append(f"HO-G3 vec_sample[{idx}] out of bounds")

    return {
        "quantiles": tightness,
        "tail_widths": tail_widths,
        "random_vecs": g3["random_vecs"],
        "naive_025_exceed": g3["naive_025_exceed"],
        "naive_025_rate": round(g3["naive_025_exceed"] / 2000.0, 4),
        "calib_a01_accepted": g3["calib_a01_accepted"],
        "calib_a01_rate": round(g3["calib_a01_accepted"] / 2000.0, 4),
    }


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--candidate", required=True)
    ap.add_argument("--out", required=True)
    args = ap.parse_args()

    cand = json.loads(Path(args.candidate).read_text(encoding="utf-8"))
    errors: list[str] = []

    if cand["saturation_ceiling_bytes"] != 64 or cand["ladder_pin_bytes"] != 64 or cand["bit_audit_bytes"] != 64:
        errors.append("Struct size regression (expected 64 B)")
    if cand["ood_calib_bytes"] != 128 or cand["ocellus_receipt_bytes"] != 64:
        errors.append("OOD_Calib / Ocellus_Receipt size mismatch")
    if cand["center_record_bits_source_verified"] is not False:
        errors.append("centerRecordBits must remain explicitly marked unverified external constant")

    r1 = verify_saturation(cand["ho_g1_saturation"], errors)
    r2 = verify_ladder_and_bits(cand["ho_g2_ladder_and_bits"], errors)
    r3 = verify_ood_beta(cand["ho_g3_ood_beta"], errors)

    g4 = cand["ho_g4_dialect"]
    if not (
        g4["ocellus_kind"] == "Horizon_Scale"
        and g4["sat_emit_ok"]
        and g4["sat_probe_cost"] == 2
        and g4["contradiction_ok"]
        and g4["contradiction_belnap"] == "Contested"
        and g4["inf_refused"]
    ):
        errors.append("HO-G4 dialect assertions failed")

    report = {
        "schema": "HORIZON-OCELLUS-A001-ORACLE-VERIFY-V01",
        "pass": len(errors) == 0,
        "mismatch_count": len(errors),
        "errors": errors,
        "ho_g1": r1,
        "ho_g2": r2,
        "ho_g3": r3,
        "oracle": "Clean-room Python mpmath (80 dps) exact Beta incomplete regularized & outward-rounded interval verification",
    }
    Path(args.out).write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
    print(json.dumps(report, indent=2))
    return 0 if not errors else 1


if __name__ == "__main__":
    raise SystemExit(main())
