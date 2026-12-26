"""Independent Python 3 stdlib oracle for synaptogenesis-a001."""
import json, sys

raw = sys.argv[1]
out = sys.argv[2]
with open(raw, encoding="ascii") as f:
    d = json.load(f)

checks = {}
checks["bilinear_zero_mismatch"] = (d["bilinear_mismatches"] == 0)
checks["bilinear_180_vs_65536"] = (d["bilinear_sparse_edges"] == 180 and d["bilinear_dense_edges"] == 65536)
checks["receipt_64B"] = (d["receipt_bytes"] == 64)
checks["all_13_arms_present"] = (len(d["arms"]) == 13)

by_arm = {a["arm"]: a for a in d["arms"]}
def acc(a, k):
    ok, tot = a[k]
    return ok / tot if tot else 0.0

checks["sparse_raw_beats_static_h3"] = acc(by_arm["SYN_SPARSE_RAW"], "h3") > acc(by_arm["NBA_STATIC_RAND"], "h3") + 0.4
checks["gda2_fixed_learns_h3"] = acc(by_arm["GDA2_FIXED"], "h3") > 0.70
checks["gda2_qst_beats_fixed_h4_b"] = acc(by_arm["GDA2_QST"], "h4_b") > acc(by_arm["GDA2_FIXED"], "h4_b")

all_ok = all(checks.values())
rep = {
    "schema": "synaptogenesis-a001-oracle-v1",
    "all_ok": all_ok,
    "reduction_factor": round(d["bilinear_dense_edges"] / d["bilinear_sparse_edges"], 2),
    "checks": checks,
    "headline": {
        name: {k: round(100.0 * acc(by_arm[name], k), 2) for k in ("h1", "h2", "h3", "h4_a", "h4_b", "h4_ret", "h4_end")}
        for name in by_arm
    },
}
with open(out, "w", encoding="ascii", newline="\n") as f:
    json.dump(rep, f, indent=2)
    f.write("\n")
failed = [k for k, v in checks.items() if not v]
print(f"SG_ORACLE_OK={all_ok} failed={failed}")
raise SystemExit(0 if all_ok else 1)
