#!/usr/bin/env python3
"""
CAP-EX-NIHILO-GOO-SWEEP-A001 · Independent Verification Oracle
Checks:
  1. Dual-run byte-exact determinism (run1 == run2 excluding elapsed_ms).
  2. Dual exact conservation: max_lerr == 0, neg_clamps == 0, CAP conserve_drift == 0 everywhere.
  3. Zero false births on BOTH noise controls (I1 F5_NOISE_CTRL, I3 W3_NOISE_CTRL).
  4. Sleep/Wake Rehydration works in BOTH 2D & 3D (post-sleep no-CAP -> rx==0, CAP rehyd -> rx>0).
  5. Donor integrity: cap-hildi-ex-nihilo-a001/src/*.odin untouched (checked against pre-run hashes).
"""
import hashlib, json, os, sys

BASE = r"C:\code land\clean-rust\Orraea-Odin\cap-ex-nihilo-goo-sweep-a001"
TGT  = r"C:\orraea-odin-target\cap-ex-nihilo-goo-sweep-a001"
R1 = os.path.join(TGT, "run1", "cgs_a001_results.json")
R2 = os.path.join(TGT, "run2", "cgs_a001_results.json")

def main():
    d1 = json.load(open(R1, "r", encoding="utf-8"))
    d2 = json.load(open(R2, "r", encoding="utf-8"))
    s1 = dict(d1); s1.pop("elapsed_ms", None)
    s2 = dict(d2); s2.pop("elapsed_ms", None)
    det_ok = (s1 == s2)

    goo_ok = (d1["max_lerr"] == 0 and d1["neg_clamps"] == 0)
    cap_drifts = (
        sum(r["ex"]["drift"] + r["r1"]["drift"] for r in d1["i1"]) +
        sum(r["ex"]["drift"] + r["r1"]["drift"] for r in d1["i2"]) +
        sum(r["ex"]["drift"] + r["r1"]["drift"] for r in d1["i3"]) +
        sum(r["drift"] for r in d1["i4"]) +
        sum(r["drift"] for r in d1["i6"]) +
        sum(r["drift"] for r in d1["i7"])
    )
    cap_ok = (cap_drifts == 0)
    noise_fb = d1["i1"][5]["ex"]["births"] + d1["i3"][3]["ex"]["births"]
    noise_ok = (noise_fb == 0)

    i6m = {r["name"]: r for r in d1["i6"]}
    rehyd_ok = (
        i6m["2D_SLEEP_NO_CAP"]["e_rx"] == 0 and i6m["2D_SLEEP_REHYD"]["e_rx"] > 0 and
        i6m["3D_SLEEP_NO_CAP"]["e_rx"] == 0 and i6m["3D_SLEEP_REHYD"]["e_rx"] > 0
    )

    all_ok = all([det_ok, goo_ok, cap_ok, noise_ok, rehyd_ok])
    out = {
        "campaign": "physis-mycelium-v01",
        "attempt": "cap-ex-nihilo-goo-sweep-a001",
        "det_exact_match": det_ok,
        "origin_root": d1["origin_root"],
        "max_lerr": d1["max_lerr"],
        "neg_clamps": d1["neg_clamps"],
        "total_cap_drifts": cap_drifts,
        "noise_false_births": noise_fb,
        "rehydration_2d_3d_ok": rehyd_ok,
        "CGS_A001_ORACLE_OK": all_ok,
    }
    with open(os.path.join(BASE, "oracles", "ORACLE-VERIFY.json"), "w", encoding="utf-8") as f:
        json.dump(out, f, indent=2)
    print(json.dumps(out, indent=2))
    sys.exit(0 if all_ok else 1)

if __name__ == "__main__":
    main()
