"""Independent clean-room Python verifier for attention-omega-v2 frontier outputs."""
from decimal import Decimal, getcontext
import csv
import json
import os
import struct
import sys

getcontext().prec = 60


def check_bin(path, q_shift):
    S = 1 << q_shift
    DS = Decimal(S)
    step = 1024 if q_shift == 20 else 16384
    data = open(path, "rb").read()
    n = len(data) // 16
    assert n == 16385
    fails = 0
    w_sum = 0
    w_max = 0
    for i in range(n):
        x = -i * step
        tv = (Decimal(x) / DS).exp() * DS
        lo, hi = struct.unpack_from("<2q", data, i * 16)
        if not (Decimal(lo) <= tv <= Decimal(hi)) or lo > hi:
            fails += 1
        w = hi - lo
        w_sum += w
        if w > w_max:
            w_max = w
    return {"points": n, "fails": fails, "mean_w_ulp": round(w_sum / n, 3), "max_w_ulp": w_max}


def main():
    tdir = sys.argv[1]
    rec = json.load(open(os.path.join(tdir, "ATTN-V2-RECEIPT.json")))
    q20 = check_bin(os.path.join(tdir, "ATTN-V2-LUT16-64B-Q20.bin"), 20)
    q24 = check_bin(os.path.join(tdir, "ATTN-V2-LUT16-64B-Q24.bin"), 24)
    bench = {r["metric"]: int(r["value"]) for r in csv.DictReader(open(os.path.join(tdir, "ATTN-V2-BENCH.csv")))}

    o2 = rec["omega02_common_mode"]
    o3_4 = rec["omega03_dyadic_t4096"]
    o3_16 = rec["omega03_dyadic_t16384"]
    o4 = rec["omega04_gda2_frontier"]
    o5 = rec["omega05_multi_consumer"]
    o6 = rec["omega06_synapse_act_attn"]

    checks = {
        "omega01_q20_64b_d4_zero_fails": q20["fails"] == 0,
        "omega01_q24_64b_d4_zero_fails": q24["fails"] == 0,
        "omega02_rel_ge_indep_and_zero_err": o2["rel_certified"] > o2["indep_certified"] and o2["rel_errors"] == 0,
        "omega03_t4096_exact": o3_4["mismatches"] == 0,
        "omega03_t16384_exact": o3_16["mismatches"] == 0,
        "omega04_interval_containment_exact": o4["containment_fails"] == 0,
        "omega04_eq34_underflow_flagged": o4["eq34_gamma_inv_flag"] == -1,
        "omega04_obstruction_witness_real": o4["obstruction_ro0_diff"] == 0 and o4["obstruction_ro1_diff"] > 0,
        "omega05_shared_saves_planes_zero_err": o5["shared_planes"] < o5["indep_planes"] and o5["errs"] == 0,
        "omega06_synapse_act_attn_ok": o6["composed_ok"] is True and o6["sw_bca_mismatches"] == 0,
    }
    ok = all(checks.values())
    print(json.dumps({
        "schema": "attention-omega-v2-oracle-verify-v1",
        "overall_pass": ok,
        "passed": sum(1 for v in checks.values() if v),
        "total": len(checks),
        "checks": checks,
        "omega01_q20_64b_d4": q20,
        "omega01_q24_64b_d4": q24,
        "bench": bench,
    }, indent=2))
    sys.exit(0 if ok else 1)


if __name__ == "__main__":
    main()
