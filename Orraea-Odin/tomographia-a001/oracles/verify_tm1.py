import json, sys

def main():
    d = json.load(open(sys.argv[1]))
    assert d["determinism_ok"] is True
    assert d["neg_clamps"] == 0, f"Non-monotone clamp: {d['neg_clamps']}"

    # T0: Exact second-difference spectroscopy identity h(n) = M(n-1) - 2M(n) + M(n+1)
    for r in d["t0_spectroscopy"]:
        assert r["l0_det"] == r["l0_exp"], f"T0 L0 mismatch: {r}"
        assert r["hist_l1_err"] == 0, f"T0 exact histogram recovery failed: {r}"

    # T1: Indistinguishable memories under aggregate spectroscopy, separated by boundary tomography
    for r in d["t1_indistinguishable"]:
        assert r["hist_diff"] == 0, f"T1 hist not identical: {r}"
        assert r["m_curve_diff"] == 0, f"T1 M(n) not identical: {r}"
        assert r["spatial_l1"] > 0, f"T1 not spatially distinct: {r}"
        assert r["boundary_l1"] > 0, f"T1 boundary tomography failed to break nullspace: {r}"

    # T2: Boundary tomography (Frozen vs Living measurement-disturbance collapse)
    f2, l2 = d["t2_frozen"], d["t2_living"]
    assert f2["mean_disturb"] == 0 and f2["max_disturb"] == 0
    assert l2["mean_disturb"] > 0, "Living probe produced zero disturbance!"
    assert f2["l0"] >= 50 and f2["l2_quad"] > l2["l2_quad"] + 20, f"T2 disturbance contrast missing: F={f2} L={l2}"

    # T3: Adaptive boundary observer must beat BOTH Fixed and Random under matched budget B=4
    t3 = {r["policy"]: r for r in d["t3_observer"]}
    assert t3["ADAPTIVE"]["f_joint"] == 96, f"T3 Adaptive frozen not 96/96: {t3}"
    assert t3["ADAPTIVE"]["f_joint"] > t3["RANDOM"]["f_joint"] > t3["FIXED"]["f_joint"]
    assert t3["ADAPTIVE"]["l_joint"] > t3["RANDOM"]["l_joint"] > t3["FIXED"]["l_joint"]
    assert t3["ADAPTIVE"]["l_joint"] < t3["ADAPTIVE"]["f_joint"], "Expected living-probe disturbance drop!"

    # T4: Both PHYSIS and TERO preserve exact transpose symmetry & Tero shows cold-start + sharper anisotropy
    p4, t4 = d["t4_physis"], d["t4_tero"]
    assert p4["sym_def"] == 0 and t4["sym_def"] == 0
    assert t4["g1_cold"] < p4["g1_cold"] and t4["plane_a"] < t4["plane_b"]
    assert t4["diag_ab"] < t4["diag_cold"] and t4["lt_ab"] < t4["lt_cold"]

    print("TOMOGRAPHIA_A001_ORACLE_OK=True")

if __name__ == "__main__":
    main()
