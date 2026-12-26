"""Independent Python 3 stdlib oracle for synaptogenesis-frozen (no CAP/ALKAHEST)."""
import json, sys

with open(sys.argv[1], encoding="ascii") as f:
    d = json.load(f)

checks = {}
checks["schema_frozen"] = (d["schema"] == "synaptogenesis-frozen-v1")
checks["no_cap_or_residual_section"] = ("residual_arms" not in d)
checks["receipt_64B"] = (d["receipt_bytes"] == 64)
checks["physical_sparse_sizes"] = (d["dense_bytes"] == 4096 and d["sp32_bytes"] == 360 and d["sp64_bytes"] == 712)
checks["catch1_sparse_parity_zero"] = (d["sparse_parity_mismatches"] == 0)
checks["catch3_decay_nonzero_pin_zero"] = (d["cryo_decay_drift_100"] > 0 and d["cryo_pinned_drift_1000"] == 0)

tri = {a["arm"]: a for a in d["tri_arms"]}
def acc(a, k):
    return a[k][0] / a[k][1] if a[k][1] else 0.0

checks["ctx_shelter_wakes_and_beats_qst_ret"] = (
    tri["GDA2_CTX_SHELTER"]["wakes"] > 0
    and acc(tri["GDA2_CTX_SHELTER"], "ret1") > acc(tri["GDA2_QST_PINNED"], "ret1")
)
checks["tri_plastic_beats_qst_pinned_ret_and_fixed_noise"] = (
    acc(tri["GDA2_TRI_PLASTIC"], "ret1") > acc(tri["GDA2_QST_PINNED"], "ret1")
    and acc(tri["GDA2_TRI_PLASTIC"], "b1") > acc(tri["GDA2_FIXED"], "b1")
)

all_ok = all(checks.values())
rep = {
    "schema": "synaptogenesis-frozen-oracle-v1",
    "all_ok": all_ok,
    "checks": checks,
    "tri_summary": {k: {m: round(100*acc(v, m), 2) for m in ("a1","b1","ret1","b2","ret2")} for k, v in tri.items()},
}
with open(sys.argv[2], "w", encoding="ascii", newline="\n") as f:
    json.dump(rep, f, indent=2)
    f.write("\n")
failed = [k for k, v in checks.items() if not v]
print(f"SG_FROZEN_ORACLE_OK={all_ok} failed={failed}")
raise SystemExit(0 if all_ok else 1)
