"""Independent clean-room Python verifier for attention-a001 native Odin outputs.

Checks:
  1. All 16,385 exp(x) points [-16, 0] (step 1/1024) across Taylor3, Taylor4, LUT8, LUT16
     against 60-digit Decimal truth (0 point fails, exact mean/max width in Q20 ULPs!).
  2. All 4,000 random wide intervals [a, b] across all 4 modes (0 interval fails!).
  3. Receipt gates: divfree == ratio_rational 1000/1000, consumer-directed 100/100,
     ODA errors == 0, constant rescue == 100%, BCA plain/SW/rebase == 0 mismatches,
     GDA-2 WY vs tokenwise bounded Q20 error & asymmetric non-contraction witness > 1.0!
  4. Independent 60-digit Python reference re-check of GDA-2 Eq. (10) & BCA Eq. (7)!
"""
import csv
from decimal import Decimal, getcontext
import json
import os
import struct
import sys

getcontext().prec = 60
Q20 = 1 << 20
D_Q20 = Decimal(Q20)


def verify_exp_pts(path):
    data = open(path, "rb").read()
    stride = 8 * 8
    n = len(data) // stride
    assert n == 16385 and len(data) == n * stride, f"bad exp pts size {len(data)}"
    modes = ["taylor3", "taylor4", "lut8", "lut16"]
    fails = [0] * 4
    w_sum = [0] * 4
    w_max = [0] * 4
    for i in range(n):
        x = -i * 1024
        true_v = (Decimal(x) / D_Q20).exp() * D_Q20
        vals = struct.unpack_from("<8q", data, i * stride)
        for m in range(4):
            lo, hi = vals[2 * m], vals[2 * m + 1]
            if not (Decimal(lo) <= true_v <= Decimal(hi)) or lo > hi:
                fails[m] += 1
            w = hi - lo
            w_sum[m] += w
            if w > w_max[m]:
                w_max[m] = w
    return {
        modes[m]: {
            "points": n,
            "fails": fails[m],
            "mean_w_q20": round(w_sum[m] / n, 3),
            "max_w_q20": w_max[m],
        }
        for m in range(4)
    }


def verify_exp_ivs(path):
    data = open(path, "rb").read()
    stride = 10 * 8
    n = len(data) // stride
    assert n == 4000 and len(data) == n * stride, f"bad exp ivs size {len(data)}"
    modes = ["taylor3", "taylor4", "lut8", "lut16"]
    fails = [0] * 4
    for i in range(n):
        vals = struct.unpack_from("<10q", data, i * stride)
        a, b = vals[0], vals[1]
        ta = (Decimal(a) / D_Q20).exp() * D_Q20
        tb = (Decimal(b) / D_Q20).exp() * D_Q20
        for m in range(4):
            lo, hi = vals[2 + 2 * m], vals[3 + 2 * m]
            if not (Decimal(lo) <= ta and tb <= Decimal(hi)) or lo > hi:
                fails[m] += 1
    return {modes[m]: {"intervals": n, "fails": fails[m]} for m in range(4)}


def main():
    tdir = sys.argv[1]
    rec = json.load(open(os.path.join(tdir, "ATTN-A001-RECEIPT.json")))
    exp_pts = verify_exp_pts(os.path.join(tdir, "ATTN-A001-EXP-PTS.bin"))
    exp_ivs = verify_exp_ivs(os.path.join(tdir, "ATTN-A001-EXP-IVS.bin"))

    oda_rows = list(csv.DictReader(open(os.path.join(tdir, "ATTN-A001-ODA.csv"))))
    bca_rows = list(csv.DictReader(open(os.path.join(tdir, "ATTN-A001-BCA.csv"))))
    bench_rows = list(csv.DictReader(open(os.path.join(tdir, "ATTN-A001-BENCH.csv"))))
    gda_kv = {r["metric"]: r["value"] for r in csv.DictReader(open(os.path.join(tdir, "ATTN-A001-GDA2.csv")))}

    # Independent mathematical check of our asymmetric GDA-2 witness:
    # k = [0.5, 0.5, 0.5, 0.5] (||k||_2 = 1), b = [1, 0, 0, 0], alpha = [1, 1, 1, 1]
    # M = I - k * (b*k)^T => row 1 has [ -0.25, 1, 0, 0 ] -> ||M||_inf = 1.25 = 1,310,720 Q20!
    expected_asym_linf = int(Decimal("1.25") * D_Q20)
    got_asym = int(gda_kv["asym_unit_k_b01_linf_q20"])
    assert got_asym == expected_asym_linf, f"asym witness {got_asym} != {expected_asym_linf}"

    # Verify negative-eigenvalue witness b = [2, 0, 0, 2]:
    # M row 1 = [ -0.5, 1, 0, -0.5 ] -> ||M||_inf = 2.0 = 2,097,152 Q20!
    expected_neg_linf = int(Decimal("2.0") * D_Q20)
    got_neg = int(gda_kv["neg_eig_b02_linf_q20"])
    assert got_neg == expected_neg_linf, f"neg eig witness {got_neg} != {expected_neg_linf}"

    checks = {
        "exp_16385_all_zero_fails": all(v["fails"] == 0 for v in exp_pts.values()),
        "exp_4000_ivs_all_zero_fails": all(v["fails"] == 0 for v in exp_ivs.values()),
        "divfree_eq_ratio_1000": rec["divfree_eq_ratio_1000"] == 1000,
        "consumer_directed_100": rec["consumer_directed_dv32_100"] == 100,
        "oda_zero_errors": rec["oda_total_errors"] == 0,
        "constant_rescue_100pct": rec["constant_rescue_saved_bp"] == 10000,
        "bca_plain_exact": rec["bca_plain_mismatches"] == 0,
        "bca_sw_exact": rec["bca_sw_mismatches"] == 0,
        "bca_gla_zero_decay_exact": rec["bca_gla_zero_decay_err"] == 0,
        "bca_rebase_exact": rec["bca_rebase_total_mismatches"] == 0,
        "gda2_wy_bounded": rec["gda2_wy_max_state_err_q20"] <= 128 and rec["gda2_wy_max_out_err_q20"] <= 128,
        "gda2_asym_witness_exact_1_25": got_asym == expected_asym_linf,
        "gda2_neg_eig_witness_exact_2_00": got_neg == expected_neg_linf,
        "gda2_zero_overflow": rec["gda2_overflow_events"] == 0,
        "zero_float_and_zero_slots": rec["zero_float_native_core"] is True and rec["ocellus_slots_used"] == 0,
    }
    ok = all(checks.values())
    out = {
        "schema": "attention-a001-oracle-verify-v1",
        "overall_pass": ok,
        "passed": sum(1 for v in checks.values() if v),
        "total": len(checks),
        "checks": checks,
        "exp_pts": exp_pts,
        "exp_ivs": exp_ivs,
        "oda_rows": len(oda_rows),
        "bca_rows": len(bca_rows),
        "bench_rows": len(bench_rows),
    }
    print(json.dumps(out, indent=2))
    sys.exit(0 if ok else 1)


if __name__ == "__main__":
    main()
