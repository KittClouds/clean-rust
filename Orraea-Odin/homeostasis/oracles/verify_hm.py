import csv, json, os, sys
from decimal import Decimal, getcontext
getcontext().prec = 60

tdir = sys.argv[1]
rec = json.load(open(os.path.join(tdir, "HM-A001-RECEIPT.json")))
rows = list(csv.DictReader(open(os.path.join(tdir, "HM-A001-NORM.csv"))))
by_reg = {}
for r in rows:
    by_reg.setdefault(r["regime"], []).append(r)

errs = {}
for reg, rlist in by_reg.items():
    d = Decimal(int(rlist[0]["d"]))
    xs = [Decimal(int(r["x"])) for r in rlist]
    s = sum(x * x for x in xs)
    denom = ((s / d) + Decimal(1)).sqrt()
    mo = 0; mr = 0
    for r, x in zip(rlist, xs):
        exact = (x * Decimal(256)) / denom
        eo = abs(Decimal(int(r["orig"])) - exact)
        er = abs(Decimal(int(r["rescued"])) - exact)
        if eo > mo: mo = float(eo)
        if er > mr: mr = float(er)
    errs[reg] = {"orig_max_ulp": round(mo, 3), "rescued_max_ulp": round(mr, 3)}

checks = {
    "tiny_orig_gt_10ulp_reproduced": errs["tiny"]["orig_max_ulp"] > 10,
    "tiny_rescued_le_1ulp": errs["tiny"]["rescued_max_ulp"] <= 1.0,
    "normal_rescued_le_1ulp": errs["normal"]["rescued_max_ulp"] <= 1.0,
    "large_rescued_le_1ulp": errs["large"]["rescued_max_ulp"] <= 1.0,
    "odd_pow2_d128_le_1ulp": errs["tiny_d128"]["rescued_max_ulp"] <= 1.0,
    "arbitrary_d192_le_1ulp": errs["tiny_d192"]["rescued_max_ulp"] <= 1.0,
    "spatial_0_to_64": rec["spatial"]["global_healthy"] == 0 and rec["spatial"]["dual_healthy"] == 64,
    "quota_mse_zero_distinct_384": rec["quota"]["mse_x100_max"] == 0 and rec["quota"]["distinct_min"] >= 383,
    "quota_equal_tie_obstruction": rec["quota_equal_tie"] == {"distinct": 1, "dead": 40, "stuck": 24},
    "temporal_rescued_dominates": rec["temporal"]["rescued_err"] <= 100 and rec["temporal"]["rescued_swing"] < rec["temporal"]["orig_pi_swing"],
    "zero_float_and_slots": rec["zero_float_native_core"] is True and rec["ocellus_slots_used"] == 0,
}
ok = all(checks.values())
print(json.dumps({"schema": "homeostasis-a001-oracle-verify-v1", "overall_pass": ok, "passed": sum(checks.values()), "total": len(checks), "checks": checks, "norm_errs": errs}, indent=2))
sys.exit(0 if ok else 1)
