"""Independent Python 3 stdlib oracle for synaptogenesis-a002."""
import json, sys

with open(sys.argv[1], encoding="ascii") as f:
    d = json.load(f)

checks = {}
checks["receipt_64B"] = (d["receipt_bytes"] == 64)
checks["physical_sparse_sizes"] = (d["dense_bytes"] == 4096 and d["sp32_bytes"] == 360 and d["sp64_bytes"] == 712)
checks["catch1_sparse_parity_zero"] = (d["sparse_parity_mismatches"] == 0)
checks["catch3_decay_nonzero_pin_zero"] = (d["cryo_decay_drift_100"] > 0 and d["cryo_pinned_drift_1000"] == 0)

tri = {a["arm"]: a for a in d["tri_arms"]}
def acc(a, k):
    return a[k][0] / a[k][1] if a[k][1] else 0.0

res = {a["arm"]: a for a in d["residual_arms"]}
def mae(a, k):
    return a[k][0] / a[k][1] if a[k][1] else 0.0

checks["ctx_shelter_wakes_and_beats_qst_ret"] = (
    tri["GDA2_CTX_SHELTER"]["wakes"] > 0
    and acc(tri["GDA2_CTX_SHELTER"], "ret1") > acc(tri["GDA2_QST_PINNED"], "ret1")
)
checks["crystallize_beats_sparse_unseen"] = (
    mae(res["RES_CRYSTALLIZE"], "unseen") < mae(res["RES_DIRECT_SPARSE_ONLY"], "unseen")
)
checks["crystallize_beats_factorized_exc"] = (
    mae(res["RES_CRYSTALLIZE"], "exc") < mae(res["RES_FACTORIZED_ONLY"], "exc")
)
checks["crystallize_drops_l1"] = (res["RES_CRYSTALLIZE"]["l1_drop"] > 0)

all_ok = all(checks.values())
rep = {
    "schema": "synaptogenesis-a002-oracle-v1",
    "all_ok": all_ok,
    "checks": checks,
    "tri_summary": {k: {m: round(100*acc(v, m), 2) for m in ("a1","b1","ret1","b2","ret2")} for k, v in tri.items()},
    "res_summary": {k: {m: round(mae(v, m), 3) for m in ("train","unseen","exc")} for k, v in res.items()},
}
with open(sys.argv[2], "w", encoding="ascii", newline="\n") as f:
    json.dump(rep, f, indent=2)
    f.write("\n")
failed = [k for k, v in checks.items() if not v]
print(f"SG2_ORACLE_OK={all_ok} failed={failed}")
raise SystemExit(0 if all_ok else 1)
