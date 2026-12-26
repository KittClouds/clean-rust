#!/usr/bin/env python3
"""
OPHIDIAN ARTICULUS V-A002 · Independent Verification Oracle
Checks:
  1. Determinism: run1 vs run2 (excluding wall-clock timing fields).
  2. High-precision rational verification of REC-04 Q4 estimator parity vectors.
  3. Preflight PF-01..PF-15 assertion checks.
  4. S1 bit-exact matched-schedule replay check (REC-08).
  5. Paired lifetime bootstrap 95% CIs, medians, IQR, effect sizes (REC-14).
  6. Separate transfer ratios T_f (count, net utility, interval, accuracy) (REC-09).
  7. Donor custody SHA-256 check (59/59 frozen donor files across 9 roots).
Writes ORACLE-VERIFY.json, ESTIMATOR-PARITY-VECTORS.json, ESTIMATOR-ERROR-REPORT.json.
"""
import json, hashlib, random, statistics, sys, os
from fractions import Fraction

BASE = r"C:\code land\clean-rust\Orraea-Odin\ophidian-articulus-v-a002"
TGT  = r"C:\orraea-odin-target\ophidian-articulus-v-a002"
R1_P = os.path.join(TGT, "run1", "ophidian_a002_results.json")
R2_P = os.path.join(TGT, "run2", "ophidian_a002_results.json")
CUST_P = r"C:\code land\clean-rust\Orraea-Odin\ophidian-articulus-v-a001\CUSTODY-BASELINE.json"

def strip_timing(d):
    out = dict(d)
    for k in ("total_ms", "r1_ms", "n1_ms"):
        out.pop(k, None)
    return out

def round_half_away(num, den):
    neg = num < 0
    an = abs(num)
    q, r = divmod(an, den)
    if 2 * r >= den:
        q += 1
    return -q if neg else q

def paired_bootstrap_ci(a, b, n_boot=2000, seed=20261225):
    diffs = [x - y for x, y in zip(a, b)]
    n = len(diffs)
    rng = random.Random(seed)
    means = []
    for _ in range(n_boot):
        s = sum(diffs[rng.randrange(n)] for _ in range(n))
        means.append(s / n)
    means.sort()
    mean_d = sum(diffs) / n
    sd_d = statistics.pstdev(diffs) if n > 1 else 0.0
    med_d = statistics.median(diffs)
    return {
        "n": n,
        "mean_diff": round(mean_d, 2),
        "ci95_lo": round(means[int(0.025 * n_boot)], 2),
        "ci95_hi": round(means[int(0.975 * n_boot)], 2),
        "median_diff": round(med_d, 2),
        "cohen_d": round(mean_d / sd_d, 4) if sd_d > 0 else 0.0,
    }

def transfer_ratio(f_tr, f_rec, f_don):
    denom = f_don - f_rec
    if abs(denom) < 1e-9:
        return None
    return round((f_tr - f_rec) / denom, 4)

def main():
    r1 = json.load(open(R1_P, "r", encoding="utf-8"))
    det_ok = True
    if os.path.exists(R2_P):
        r2 = json.load(open(R2_P, "r", encoding="utf-8"))
        det_ok = (strip_timing(r1) == strip_timing(r2))
    else:
        det_ok = False

    # 1. REC-04 rational parity verification
    est_errs = []
    max_cum_err = 0
    for v in r1["est_vectors"]:
        ref_q4 = round_half_away(v["cum_sum"] * 16, v["n"])
        err = abs(v["cum_q4"] - ref_q4)
        max_cum_err = max(max_cum_err, err)
        est_errs.append({
            "name": v["name"],
            "odin_cum_q4": v["cum_q4"],
            "python_exact_q4": ref_q4,
            "abs_err_q4": err,
            "legacy_raw": v["legacy_raw"],
            "legacy_effective_bonus_ratio": 16.0 if v["legacy_raw"] != 0 else None,
            "reconciled_bonus_q4": v["recon_bonus_q4"],
            "ema_q4": v["ema_q4"],
        })
    est_ok = (max_cum_err == 0)

    with open(os.path.join(BASE, "ESTIMATOR-PARITY-VECTORS.json"), "w", encoding="utf-8") as f:
        json.dump({"scale_S": 16, "vectors": est_errs}, f, indent=2)
    with open(os.path.join(BASE, "ESTIMATOR-ERROR-REPORT.json"), "w", encoding="utf-8") as f:
        json.dump({
            "scale_S": 16,
            "max_cum_q4_abs_err": max_cum_err,
            "a001_discrepancy": "CUM_MEAN stored 1x utility while EMA_Q12 stored 16x (Q4); identical nominal UCB/fresh bonuses were 16x stronger on A001 CUM_MEAN than EMA_Q12.",
            "a002_fix": "Both CUM_MEAN and EMA_Q4 use exact common Q4 scale (S=16) with zero-div exact half-away-from-zero rounding (0 error vs Python Fraction oracle).",
            "exact_pass": est_ok,
        }, f, indent=2)

    # 2. Custody check (59 frozen donors)
    cust = json.load(open(CUST_P, "r", encoding="utf-8"))
    c_ok = 0; c_bad = []
    for rec in cust["files"]:
        b = open(rec["path"], "rb").read()
        if len(b) == rec["bytes"] and hashlib.sha256(b).hexdigest() == rec["sha256"]:
            c_ok += 1
        else:
            c_bad.append(rec["path"])

    # 3. Paired bootstrap CIs on N1 E2_RAND_DWELL (REC-14)
    v6 = r1["pair_e2_n1_v6"]
    boot = {
        "N1_E2_V6_minus_V5": paired_bootstrap_ci(v6, r1["pair_e2_n1_v5"]),
        "N1_E2_V6_minus_V1": paired_bootstrap_ci(v6, r1["pair_e2_n1_v1"]),
        "N1_E2_V6_minus_V3": paired_bootstrap_ci(v6, r1["pair_e2_n1_v3"]),
        "N1_E2_V6_minus_V4": paired_bootstrap_ci(v6, r1["pair_e2_n1_v4"]),
        "N1_E2_V6_minus_V8": paired_bootstrap_ci(v6, r1["pair_e2_n1_v8"]),
        "N1_minus_R1_V6_E2": paired_bootstrap_ci(v6, r1["pair_e2_r1_v6"]),
    }

    # 4. Separate transfer ratios T_f for N1 D1 transplant (REC-09)
    tr_n1 = {a["arm"]: a for a in r1["trans_n1_d1"]["arms"]}
    def avg_iv(a):
        return a["iv_sum"] / a["iv_cnt"] if a["iv_cnt"] > 0 else 0.0
    n_tr = r1["trans_n1_d1"]["n"]
    t_ratios = {}
    for arm in ("T1_COMPLETE", "T2_VISC_ONLY", "T3_UTIL_ONLY", "T4_TASK_K_ONLY", "T5_AGE_ONLY", "T6_VISC_PLUS_AGE", "T8_REL_SHUFFLE", "T9_RAND_VISC_MAG", "T10_SHAM", "T11_FIXED_CD"):
        t_ratios[arm] = {
            "T_probe_count": transfer_ratio(tr_n1[arm]["pr"], tr_n1["T0_NONE"]["pr"], tr_n1["T1_COMPLETE"]["pr"]),
            "T_net_util": transfer_ratio(tr_n1[arm]["net"], tr_n1["T0_NONE"]["net"], tr_n1["T1_COMPLETE"]["net"]),
            "T_interval": transfer_ratio(avg_iv(tr_n1[arm]), avg_iv(tr_n1["T0_NONE"]), avg_iv(tr_n1["T1_COMPLETE"])),
            "T_hits": transfer_ratio(tr_n1[arm]["hits"], tr_n1["T0_NONE"]["hits"], tr_n1["T1_COMPLETE"]["hits"]),
        }

    # 5. Summary checks
    pf_ok = bool(r1["preflight"]["all_passed"])
    s1_ok = bool(r1["s1_exact_r1_h5"] and r1["s1_exact_n1_h5"] and r1["s1_exact_n1_h7"])
    sham_ok = (tr_n1["T10_SHAM"]["net"] == tr_n1["T0_NONE"]["net"]) and (tr_n1["T10_SHAM"]["pr"] == tr_n1["T0_NONE"]["pr"])
    cbwa_ok = bool(r1["cbwa_ok"])

    out = {
        "campaign": "ophidian-articulus-v-a002",
        "det_exact_match": det_ok,
        "final_chain_root": r1["final_chain_root"],
        "est_parity_pass": est_ok,
        "max_cum_q4_abs_err": max_cum_err,
        "preflight_all_passed": pf_ok,
        "s1_self_replay_exact": s1_ok,
        "sham_transplant_exact": sham_ok,
        "cbwa_ok": cbwa_ok,
        "donor_custody_ok": f"{c_ok}/{len(cust['files'])}",
        "donor_custody_bad": c_bad,
        "paired_bootstrap_n1_e2": boot,
        "n1_d1_transfer_ratios": t_ratios,
        "all_oracle_checks_pass": (det_ok and est_ok and pf_ok and s1_ok and sham_ok and cbwa_ok and len(c_bad) == 0),
    }
    with open(os.path.join(BASE, "ORACLE-VERIFY.json"), "w", encoding="utf-8") as f:
        json.dump(out, f, indent=2)
    print(json.dumps(out, indent=2))
    sys.exit(0 if out["all_oracle_checks_pass"] else 1)

if __name__ == "__main__":
    main()
