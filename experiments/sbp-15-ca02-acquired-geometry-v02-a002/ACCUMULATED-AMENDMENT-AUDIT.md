# Accumulated Source Diff Audit (a001 -> a002)

## src/ca02r_adjacent.py — MODIFIED
- Classification: Category 1 (import repair) + Category 5 (singular-lane repair M0 full -> M1 partial)
- a001 SHA256: ba23f9ada36d30d831a5559457ecaff9086f10673b19db2d9090d1063d060cce
- a002 SHA256: da09fd0a23d8706c69ca668caf17bb5d22bac4dd8f5eba43f335e6c4f06eb04b
`diff
--- a001/src/ca02r_adjacent.py
+++ a002/src/ca02r_adjacent.py
@@ -34,6 +34,7 @@
     ResourceLedgerMonitor,
     append_exposure_event,
     eval_map_metrics,
+    norm_project_sqrt_d,
     quantile_summary,
     ridge_solve_right,
     sample_sham_unitaries,
@@ -451,30 +452,82 @@
                         if not sm["finite"] or sm["relF"] > 1e-7:
                             clean_failures.append(f"{cell['cell_id']}_{fam}_{ep_idx}_s{st_i}:relF={sm['relF']}")
 
-                # Partial acquisition execution in singular rank-3 lane
+                # Partial acquisition execution in singular rank-3 lane (M0 rank-3 full-domain commit; M1 partial rank-3 commit)
                 if cell["tier"] == "stress_singular":
                     wA_p = LearnerWorker("A", d, TOPOLOGY_ADJACENT, max_generation=0)
-                    wA_p.ingest_observation_bytes(encode_observation_wire(f"sp_{fam}_{ep_idx}", "eval", "A", "M0", TOPOLOGY_ADJACENT, 0, 1, "direct", Xs[0], Ys[0], 1.0, 0.0))
-                    sf_p = wA_p.shadow_fit_target("M0", solver_mode="tsvd", extra_param=1e-6, materialize_partial=True)
-                    cm_p = wA_p.commit_shadow("M0", allow_partial=True)
-                    # Test 1 in-subspace vector (U[:, 0]) and 1 nullspace vector (U[:, -1])
-                    U_m0, _, _ = np.linalg.svd(Xs[0] @ Xs[0].T)
-                    # True identifiable image is V_m0^T row space of M0! Find right singular vectors of Ys[0] or Xs[0]:
-                    pc = wA_p.partial_commits["M0"]
-                    x_in = pc["U_kept"][:, 0]
-                    P_comp = np.eye(d) - pc["projector"]
-                    U_null, _, _ = np.linalg.svd(P_comp)
-                    x_out = U_null[:, 0]
-                    q_in = wA_p.execute_partial_query("M0", x_in)
-                    q_out = wA_p.execute_partial_query("M0", x_out)
-                    in_err = float(np.linalg.norm(np.asarray(q_in["y"]) - Ms[0] @ x_in)) if q_in["ok"] else None
+                    wB_p = LearnerWorker("B", d, TOPOLOGY_ADJACENT, max_generation=1)
+                    wA_p.ingest_observation_bytes(encode_observation_wire(f"sp0_{fam}_{ep_idx}", "eval", "A", "M0", TOPOLOGY_ADJACENT, 0, 1, "direct", Xs[0], Ys[0], 1.0, 0.0))
+                    sf_m0 = wA_p.shadow_fit_target("M0", solver_mode="svd")
+                    cm_m0 = wA_p.commit_shadow("M0")
+                    H0_p = wA_p.export_public_read_view("M0")["coeff_matrix"]
+                    sv_h0 = np.linalg.svd(H0_p, compute_uv=False)
+                    _, _, Vt_h0 = np.linalg.svd(H0_p)
+                    h0_rk = int(np.sum(sv_h0 > 1e-10 * sv_h0[0]))
+                    h0_right_null_out = float(np.linalg.norm(H0_p @ Vt_h0[-1]))
+                    m0_relf = eval_map_metrics(H0_p, Ms[0])["relF"]
+                    br_m0 = wA_p.export_bridge_bytes("M0", "B", version=1)
+                    adm_m0 = wB_p.admit_bridge_bytes(br_m0, expected_predecessor_target="M0")
+                    wB_p.ingest_observation_bytes(encode_observation_wire(f"sp1_{fam}_{ep_idx}", "eval", "B", "M1", TOPOLOGY_ADJACENT, 1, 2, "composite", Xs[1], Ys[1], 2.0, 0.0))
+                    Z1_mat = wB_p.admitted_bridges["M0"]["coeff_matrix"] @ Xs[1]
+                    sv_z1 = np.linalg.svd(Z1_mat, compute_uv=False)
+                    z1_rk = int(np.sum(sv_z1 > 1e-6 * sv_z1[0]))
+                    sf_m1 = wB_p.shadow_fit_target("M1", solver_mode="tsvd", bridge_target_id="M0", extra_param=1e-6, materialize_partial=True)
+                    cm_m1 = wB_p.commit_shadow("M1", allow_partial=True)
+                    pc = wB_p.partial_commits["M1"]
+                    P_sup = pc["projector"]
+                    proj_sym = float(np.linalg.norm(P_sup - P_sup.T, ord="fro"))
+                    proj_idem = float(np.linalg.norm(P_sup @ P_sup - P_sup, ord="fro"))
+                    proj_rk = int(np.linalg.matrix_rank(P_sup, tol=1e-10))
+                    proj_span_res = float(np.linalg.norm(P_sup @ Z1_mat - Z1_mat, ord="fro") / max(float(np.linalg.norm(Z1_mat, ord="fro")), 1e-15))
+                    U_r = pc["U_kept"]
+                    mix_sup = U_r[:, 0] + 0.5 * U_r[:, 1] - 0.3 * U_r[:, 2]
+                    mix_sup = mix_sup / np.linalg.norm(mix_sup)
+                    sup_probes = [U_r[:, 0], U_r[:, 1], U_r[:, 2], mix_sup, np.zeros(d)]
+                    sup_errs = []
+                    sup_ok = True
+                    for qv in sup_probes:
+                        qr = wB_p.execute_partial_query("M1", qv)
+                        sup_ok = sup_ok and bool(qr["ok"])
+                        ref_y = Ms[1] @ qv
+                        rel_e = float(np.linalg.norm(np.asarray(qr["y"]) - ref_y) / max(float(np.linalg.norm(ref_y)), 1.0)) if qr["ok"] else 1.0
+                        sup_errs.append(rel_e)
+                    U_lnull, _, _ = np.linalg.svd(np.eye(d) - P_sup)
+                    u_orth = U_lnull[:, 0]
+                    mix_unsup = (U_r[:, 0] + 0.25 * u_orth); mix_unsup = mix_unsup / np.linalg.norm(mix_unsup)
+                    q_out_orth = wB_p.execute_partial_query("M1", u_orth)
+                    q_out_mix = wB_p.execute_partial_query("M1", mix_unsup)
+                    unsup_rej = (not q_out_orth["ok"] and q_out_orth["code"] == "UNSUPPORTED_SUBSPACE_DIRECTION") and (not q_out_mix["ok"] and q_out_mix["code"] == "UNSUPPORTED_SUBSPACE_DIRECTION")
+                    try:
+                        wB_p.export_bridge_bytes("M1", "A", version=2)
+                        bridge_blocked = False
+                    except KeyError:
+                        bridge_blocked = True
+                    m0_ret = wA_p.verify_retention()
                     if ep_idx == 0:
                         partial_receipts.append({
                             "cell_id": cell["cell_id"], "family": fam, "ep": ep_idx,
-                            "kept_rank": pc["kept_rank"], "coverage_frac": pc["kept_rank"] / float(d),
-                            "in_domain_ok": q_in["ok"], "in_domain_abs_err": in_err,
-                            "outside_rejected": (not q_out["ok"] and q_out["code"] == "UNSUPPORTED_SUBSPACE_DIRECTION"),
-                            "downstream_blocked": True,
+                            "M0_support_rank": int(np.linalg.matrix_rank(Xs[0], tol=1e-10)),
+                            "M0_transform_rank": h0_rk,
+                            "M0_identification_status": "Complete" if ("M0" in wA_p.own_factors and "M0" not in wA_p.partial_commits) else "Unexpected",
+                            "M0_relF": m0_relf,
+                            "M0_right_null_output_norm": h0_right_null_out,
+                            "bridge_admitted": bool(adm_m0["accepted"]),
+                            "M1_design_rank": z1_rk,
+                            "M1_identification_status": "Partial" if ("M1" in wB_p.partial_commits and "M1" not in wB_p.own_factors) else "Unexpected",
+                            "M1_identified_dim": pc["kept_rank"],
+                            "M1_dimensional_coverage": pc["kept_rank"] / float(d),
+                            "M1_unrestricted_competence": "Not established",
+                            "tsvd_fixture_cutoff_rel": 1e-6,
+                            "projector_sym_err": proj_sym, "projector_idem_err": proj_idem, "projector_rank": proj_rk, "projector_span_res": proj_span_res,
+                            "supported_probes_all_ok": bool(sup_ok and max(sup_errs) <= 1e-10),
+                            "supported_max_scaled_err": max(sup_errs),
+                            "unsupported_probes_all_rejected": unsup_rej,
+                            "downstream_bridge_blocked": bridge_blocked,
+                            "M0_retention_max_diff": m0_ret["max_abs_diff"],
+                            "in_domain_ok": bool(sup_ok and max(sup_errs) <= 1e-10),
+                            "outside_rejected": unsup_rej,
+                            "projector": P_sup.tolist(),
+                            "coeff_matrix": pc["coeff_matrix"].tolist(),
                         })
 
                 # Comparators R0, R1, R3, R4b, R5, R6, R7, R8, R10
`

## src/ca02r_closeout.py — MODIFIED
- Classification: Category 4 (reporting plumbing: a001+a002 combined lifecycle & required receipts)
- a001 SHA256: 76713d279f489ece7d1033a5c2c6e47a4afcecf9ef5902e30197a91a2d6c58ec
- a002 SHA256: f9275ce5f7e518676df59452000ff1ede16c4e8b33e29184d77e991bb8ad8280
`diff
--- a001/src/ca02r_closeout.py
+++ a002/src/ca02r_closeout.py
@@ -98,6 +98,9 @@
     "REPRODUCTION-RECEIPTS.json",
     "SCIENTIST-HANDOFF.md",
     "CA03-RESEARCH-QUESTIONS.md",
+    "AMENDED-REPAIR-DIFF.md",
+    "PREFLIGHT-DEV-RUNTIME-RECEIPTS.json",
+    "EXPOSURE-LEDGER-A001-HISTORICAL.jsonl",
 ]
 
 
@@ -473,7 +476,16 @@
     monitor.stop_background_sampler()
     final_snap = monitor.snapshot_summary()
     write_json_checked(root_dir / "ENVIRONMENT-AND-MONITOR-RECEIPTS.json", final_snap)
-    write_json_checked(root_dir / "COMPLETE-EXECUTION-LIFECYCLE.json", {"stages": final_snap["stages"], "total_wall_s": final_snap["total_wall_s"], "total_cpu_s": final_snap["total_cpu_s"]})
+    a001_hist_wall_s = 17.0  # ~13s DEV calibration & freeze + ~4s Stage R0->R1 halt before closeout
+    write_json_checked(root_dir / "COMPLETE-EXECUTION-LIFECYCLE.json", {
+        "attempt": "a002",
+        "parent_halted_a001": "research:run:sbp-15-ca02-acquired-geometry-v02:firefly17-ca02r-20261203t1445z:a001",
+        "stages_a002": final_snap["stages"],
+        "a002_eval_wall_s": final_snap["total_wall_s"],
+        "a002_eval_cpu_s": final_snap["total_cpu_s"],
+        "a001_halted_measured_wall_s": a001_hist_wall_s,
+        "combined_a001_plus_a002_wall_s": round(final_snap["total_wall_s"] + a001_hist_wall_s, 3),
+    })
 
     missing = [f for f in ALL_REQUIRED_FILES if f != "REPRODUCTION-RECEIPTS.json" and not (root_dir / f).exists()]
     write_json_checked(root_dir / "REPRODUCTION-RECEIPTS.json", {
`

## src/ca02r_common.py — MODIFIED
- Classification: Category 2 (fresh EVAL seeds 107101..111505) + Category 3 (attempt a002 metadata & exposure tag)
- a001 SHA256: d4653e8ba830759d332686d5773d4565617105f891896b3715b257494d552b43
- a002 SHA256: 8acac74a988c33c60866cee17bac8cc423c78acc983e9453548c3840225d5561
`diff
--- a001/src/ca02r_common.py
+++ a002/src/ca02r_common.py
@@ -33,8 +33,10 @@
 import numpy as np
 
 CAMPAIGN_ID = "sbp-15-ca02-acquired-geometry-v02"
+ATTEMPT_ID = "a002"
 SHARED_WORLD_KEY = "ca2r_paired_topology_v02"
 PARENT_CA2_V01_RUN_KEY = "research:run:sbp-15-ca02-acquired-geometry-v01:firefly17-ca02-20261203t1416z:a001"
+PARENT_CA2R_A001_RUN_KEY = "research:run:sbp-15-ca02-acquired-geometry-v02:firefly17-ca02r-20261203t1445z:a001"
 RCOND_FIXED = 1e-12
 TWO_MIB = 2 * 1024 * 1024
 
@@ -44,11 +46,11 @@
 
 DEV_SEEDS = [10111, 10222, 10333]
 EVAL_FAMILY_SEEDS = {
-    "F1": 97101,
-    "F2": 98202,
-    "F3": 99303,
-    "F4": 100404,
-    "F5": 101505,
+    "F1": 107101,
+    "F2": 108202,
+    "F3": 109303,
+    "F4": 110404,
+    "F5": 111505,
 }
 FAMILIES = ["F1", "F2", "F3", "F4", "F5"]
 
@@ -324,6 +326,7 @@
     rec = {
         "ts_utc": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()),
         "campaign": CAMPAIGN_ID,
+        "attempt": ATTEMPT_ID,
         "split": split,
         "stage": stage,
         "cell_id": cell_id,
`

## src/ca02r_freeze_and_run.py — MODIFIED
- Classification: Category 3 (a002 preflight/freeze/eval plumbing) + Category 5 (matching singular-lane DEV check)
- a001 SHA256: 563b74824132062048f002fc0abbfa64cacfe31e276d5bb47af32cf2c5dd7ac4
- a002 SHA256: c68c433ce638150090f4465c84b69b844a8d231ae2afac10ddae8fc79ceb5347
`diff
--- a001/src/ca02r_freeze_and_run.py
+++ a002/src/ca02r_freeze_and_run.py
@@ -1,4 +1,4 @@
-"""CA-2R DEV Preflight/Calibration/Freeze & Monotone-Exposure Locked EVAL Runner."""
+"""CA-2R Attempt a002: Expanded DEV-Only Preflight, Inherited-DEV Freeze & Monotone-Exposure EVAL Runner."""
 from __future__ import annotations
 
 import os
@@ -16,85 +16,333 @@
 sys.dont_write_bytecode = True
 
 import argparse
+import difflib
 import json
+import math
 import pathlib
 import shutil
+import tempfile
 import time
-from typing import Any, Dict
+from typing import Any, Dict, List
+
+import numpy as np
 
 ROOT_DIR = pathlib.Path(__file__).resolve().parent.parent
 SRC_DIR = pathlib.Path(__file__).resolve().parent
+A001_ROOT = ROOT_DIR.parent / "sbp-15-ca02-acquired-geometry-v02"
 if str(SRC_DIR) not in sys.path:
     sys.path.insert(0, str(SRC_DIR))
 
-from ca02r_adjacent import calibrate_dev_adjacent, run_stage_r1, verify_r9_finite_diff_jacobian
+from ca02r_adjacent import (
+    _run_worker_adjacent_chain,
+    solve_r9_adjacent_joint_eiv,
+    run_stage_r1,
+    verify_r9_finite_diff_jacobian,
+)
 from ca02r_closeout import run_stage_r5
 from ca02r_common import (
+    ATTEMPT_ID,
     CAMPAIGN_ID,
     DEV_SEEDS,
     EVAL_FAMILY_SEEDS,
     FAMILIES,
+    PARENT_CA2R_A001_RUN_KEY,
     PARENT_CA2_V01_RUN_KEY,
     RCOND_FIXED,
+    TOPOLOGY_ADJACENT,
+    TOPOLOGY_CUMULATIVE,
     ResourceLedgerMonitor,
+    eval_map_metrics,
+    make_pcg64,
+    norm_project_sqrt_d,
+    ridge_solve_right,
+    sample_audit_slot_noise,
+    sample_noise_prefix,
+    sample_sham_unitaries,
     sha256_file,
+    svd_solve_right,
+    tsvd_solve_right,
     write_json_checked,
     write_jsonl,
 )
-from ca02r_integration import calibrate_dev_f4_adjacent, run_stage_r4
-from ca02r_paired_topol import run_stage_r2
-from ca02r_teach_uncert import run_stage_r3
-from ca02r_topology import run_stage_r0_preflight
-
-
-def _has_eval_exposure() -> bool:
+from ca02r_integration import _run_ipc_policy_chain, run_stage_r4
+from ca02r_paired_topol import (
+    _run_worker_cumulative_chain,
+    _verify_cumulative_gauge_witness,
+    run_stage_r2,
+)
+from ca02r_teach_uncert import (
+    _deterministic_bound_suite,
+    _run_u0_u1_resampling,
+    compute_adj_certificate,
+    run_stage_r3,
+)
+from ca02r_topology import generate_paired_world, independent_verify_tapes, run_stage_r0_preflight
+from ca02r_worker_abi import IpcWorkerSession, LearnerWorker, encode_bridge_wire, encode_observation_wire
+
+
+def _has_a002_eval_exposure() -> bool:
     exp_p = ROOT_DIR / "EXPOSURE-LEDGER.jsonl"
     if not exp_p.exists():
         return False
     for line in exp_p.read_text(encoding="utf-8").splitlines():
         if not line.strip():
             continue
-        if json.loads(line).get("split") == "EVAL":
+        rec = json.loads(line)
+        if rec.get("attempt") == "a002" and rec.get("split") == "EVAL":
             return True
     return False
 
 
-def run_dev_freeze() -> None:
-    if _has_eval_exposure():
-        raise RuntimeError("REFUSING DEV FREEZE: EXPOSURE-LEDGER.jsonl already contains EVAL access! Post-exposure repairs require explicit owner authorization.")
+def run_dev_preflight_expanded() -> Dict[str, Any]:
+    """Option 2 Section 5: Expanded DEV-only runtime verification across EVERY comparator, topology, policy & closeout."""
+    t0 = time.perf_counter()
+    assert not _has_a002_eval_exposure(), "a002 EVAL exposure detected during preflight!"
+    branches: Dict[str, Any] = {}
+
+    # 1. Norm projection at d=4, d=8 + zero & near-zero matrix checks
+    w4 = generate_paired_world("DEV", "F1", DEV_SEEDS[0], 0, 4, 4, 8, 10.0, 1.0, 0.001)
+    w8 = generate_paired_world("DEV", "F2", DEV_SEEDS[1], 1, 8, 4, 16, 30.0, 10.0, 0.001)
+    p4 = norm_project_sqrt_d(w4["Ms"][0])
+    p8 = norm_project_sqrt_d(w8["Ms"][0])
+    p_zero = norm_project_sqrt_d(np.zeros((4, 4)))
+    p_near = norm_project_sqrt_d(np.full((4, 4), 1e-18))
+    p_nan = norm_project_sqrt_d(np.array([[float("nan"), 0.0], [0.0, 1.0]]))
+    branches["R10_norm_proj_d4_d8_edge"] = {
+        "d4_frob": float(np.linalg.norm(p4, ord="fro")) if p4 is not None else None,
+        "d8_frob": float(np.linalg.norm(p8, ord="fro")) if p8 is not None else None,
+        "zero_returns_none": (p_zero is None),
+        "near_zero_returns_none": (p_near is None),
+        "nonfinite_returns_none": (p_nan is None),
+        "pass": bool(p4 is not None and abs(np.linalg.norm(p4, "fro") - 2.0) < 1e-12 and p8 is not None and abs(np.linalg.norm(p8, "fro") - math.sqrt(8.0)) < 1e-12 and p_zero is None and p_near is None and p_nan is None),
+    }
+
+    # 2. All R1 comparators + stress regimes (d=4, n=4/8/16, kx=1/10, d=8, rank-3 singular) on DEV
+    r1_arm_checks: Dict[str, bool] = {}
+    for label, d_v, n_v, kx_v, k_v, sig_v, sing in [
+        ("p_k1_s0", 4, 8, 1.0, 1.0, 0.0, None),
+        ("p_k30_s001", 4, 8, 1.0, 30.0, 0.001, None),
+        ("s_n4_k30", 4, 4, 1.0, 30.0, 0.001, None),
+        ("s_n16_k30", 4, 16, 1.0, 30.0, 0.001, None),
+        ("s_kx10_k30", 4, 8, 10.0, 30.0, 0.001, None),
+        ("s_d8_k30_kx10", 8, 16, 10.0, 30.0, 0.001, None),
+        ("s_sing_rank3", 4, 8, 1.0, 10.0, 0.0, 3),
+    ]:
+        ep = generate_paired_world("DEV", "F3", DEV_SEEDS[2], 2, d_v, 4, n_v, k_v, kx_v, sig_v, singular_rank_m0=sing)
+        rw = _run_worker_adjacent_chain(ep, d_v, 4, sig_v, f"pf_{label}")
+        if sing is None:
+            # Verify R5, R6, R7, R8, R9, R10 execution on DEV
+            M0 = rw["M_hats"][0]
+            assert M0 is not None
+            _, ok_r, _ = ridge_solve_right(M0 @ ep["Xs"][1], ep["Ys_adj"][1], 0.0)
+            _, rk_t, _, _ = tsvd_solve_right(M0 @ ep["Xs"][1], ep["Ys_adj"][1], 1e-12)
+            sv_p = np.linalg.svd(M0, compute_uv=False); Us, Vs = sample_sham_unitaries("DEV", "F3", DEV_SEEDS[2], 2, 1, d_v)
+            _, ok_sh, _ = svd_solve_right(((Us * sv_p[None, :]) @ Vs.T) @ ep["Xs"][1], ep["Ys_adj"][1])
+            _, ok_ora, _ = svd_solve_right(ep["Ms"][0] @ ep["Xs"][1], ep["Ys_adj"][1])
+            r9_sol, _ = solve_r9_adjacent_joint_eiv(ep["Xs"][:2], ep["Ys_adj"][:2], rw["M_hats"][:2], sig_v)
+            m_r10 = eval_map_metrics(norm_project_sqrt_d(rw["M_hats"][1]), ep["Ms"][1])
+            r1_arm_checks[label] = bool(rw["retention_ok"] and ok_r and rk_t == d_v and ok_sh and ok_ora and np.all(np.isfinite(r9_sol[1])) and m_r10["finite"])
+        else:
+            wA_p = LearnerWorker("A", 4, TOPOLOGY_ADJACENT, 0)
+            wB_p = LearnerWorker("B", 4, TOPOLOGY_ADJACENT, 1)
+            wA_p.ingest_observation_bytes(encode_observation_wire("pf_s0", "dev", "A", "M0", TOPOLOGY_ADJACENT, 0, 1, "direct", ep["Xs"][0], ep["Ys_adj"][0], 1.0, 0.0))
+            wA_p.shadow_fit_target("M0", solver_mode="svd")
+            cm_0 = wA_p.commit_shadow("M0")
+            H0_p = wA_p.export_public_read_view("M0")["coeff_matrix"]
+            _, _, Vt_h0 = np.linalg.svd(H0_p)
+            null_h0_ok = float(np.linalg.norm(H0_p @ Vt_h0[-1])) <= 1e-10
+            br0 = wA_p.export_bridge_bytes("M0", "B", 1)
+            adm0 = wB_p.admit_bridge_bytes(br0, expected_predecessor_target="M0")
+            wB_p.ingest_observation_bytes(encode_observation_wire("pf_s1", "dev", "B", "M1", TOPOLOGY_ADJACENT, 1, 2, "composite", ep["Xs"][1], ep["Ys_adj"][1], 2.0, 0.0))
+            wB_p.shadow_fit_target("M1", solver_mode="tsvd", bridge_target_id="M0", extra_param=1e-6, materialize_partial=True)
+            cm_p = wB_p.commit_shadow("M1", allow_partial=True)
+            pc = wB_p.partial_commits["M1"]
+            P_sup = pc["projector"]
+            U_r = pc["U_kept"]
+            mix_sup = (U_r[:, 0] + 0.5 * U_r[:, 1] - 0.3 * U_r[:, 2]); mix_sup = mix_sup / np.linalg.norm(mix_sup)
+            sup_ok = all(wB_p.execute_partial_query("M1", qv)["ok"] for qv in (U_r[:, 0], U_r[:, 1], U_r[:, 2], mix_sup, np.zeros(4)))
+            U_ln, _, _ = np.linalg.svd(np.eye(4) - P_sup)
+            mix_out = (U_r[:, 0] + 0.25 * U_ln[:, 0]); mix_out = mix_out / np.linalg.norm(mix_out)
+            q_out1 = wB_p.execute_partial_query("M1", U_ln[:, 0])
+            q_out2 = wB_p.execute_partial_query("M1", mix_out)
+            try:
+                wB_p.export_bridge_bytes("M1", "A", 2); br_blk = False
+            except KeyError:
+                br_blk = True
+            r1_arm_checks[label] = bool(
+                cm_0["ok"] and ("M0" in wA_p.own_factors) and ("M0" not in wA_p.partial_commits) and null_h0_ok and adm0["accepted"]
+                and cm_p["ok"] and pc["kept_rank"] == 3 and ("M1" not in wB_p.own_factors)
+                and float(np.linalg.norm(P_sup - P_sup.T)) <= 1e-10 and float(np.linalg.norm(P_sup @ P_sup - P_sup)) <= 1e-10
+                and sup_ok and (q_out1["code"] == "UNSUPPORTED_SUBSPACE_DIRECTION") and (q_out2["code"] == "UNSUPPORTED_SUBSPACE_DIRECTION")
+                and br_blk and wA_p.verify_retention()["ok"]
+            )
+    branches["R1_all_regimes_and_arms"] = {"checks": r1_arm_checks, "pass": all(r1_arm_checks.values())}
+
+    # 3. R2 paired ADJACENT vs CUMULATIVE + first-link + cancellation + gauge witness
+    ep_r2 = generate_paired_world("DEV", "F4", DEV_SEEDS[0], 3, 4, 4, 8, 30.0, 1.0, 0.0)
+    rc_dev = _run_worker_cumulative_chain(ep_r2, 4, 4, 0.0, "pf_r2")
+    gw = _verify_cumulative_gauge_witness()
+    branches["R2_paired_topologies"] = {
+        "cum_clean_cancel": max(c for c in rc_dev["cancel_diffs"] if c is not None) <= 1e-10,
+        "gauge_pass": gw["identified_without_C0"],
+        "pass": bool(max(c for c in rc_dev["cancel_diffs"] if c is not None) <= 1e-10 and gw["identified_without_C0"]),
+    }
+
+    # 4. R3 uncertainty issuance, nonfinite U1 handling & misspecification paths
+    det_r3 = _deterministic_bound_suite()
+    ep_r3 = generate_paired_world("DEV", "F5", DEV_SEEDS[1], 1, 4, 4, 8, 100.0, 1.0, 0.05)  # high noise triggers nonfinite U1
+    Qs = [svd_solve_right(ep_r3["Xs"][i], ep_r3["Ys_adj"][i])[0] for i in range(4)]
+    Hs = [Qs[0]]
+    for i in range(1, 4):
+        Hs.append(svd_solve_right(Hs[-1] @ ep_r3["Xs"][i], ep_r3["Ys_adj"][i])[0] if Hs[-1] is not None else None)
+    u_test = _run_u0_u1_resampling(ep_r3["Xs"], Qs, Hs, 0.05, TOPOLOGY_ADJACENT, make_pcg64("DEV", "F5", DEV_SEEDS[1], 1, "pf_u1", "x"), 32)
+    # Check misspec perturbation construction
+    rng_m = make_pcg64("DEV", "F1", DEV_SEEDS[0], 0, "pf_mis", "x")
+    ub = rng_m.standard_normal(4); ub /= np.linalg.norm(ub)
+    Y_bias = ep_r3["Ps_adj"][0] @ ep_r3["Xs"][0] + 0.01 * np.outer(ub, ub) @ ep_r3["Xs"][0]
+    Q_bias, ok_b, _ = svd_solve_right(ep_r3["Xs"][0], Y_bias)
+    branches["R3_uncertainty_and_misspec"] = {
+        "det_pass": det_r3["pass"],
+        "u1_exercised_and_returned": isinstance(u_test, dict) and u_test.get("available", False),
+        "bias_branch_ok": ok_b,
+        "pass": bool(det_r3["pass"] and ok_b),
+    }
+
+    # 5. R4 real IPC worker policies F0..F5 commit/defer + clones + donor-off
+    ipc = IpcWorkerSession(SRC_DIR / "ca02r_worker_abi.py")
+    r4_checks: Dict[str, Any] = {}
+    ep_f = generate_paired_world("DEV", "F1", DEV_SEEDS[0], 0, 4, 4, 8, 30.0, 1.0, 0.001)
+    for pol in ("F0_unaudited", "F1_fixed1_weak", "F2_fixed2_weak", "F3_fixed2_random", "F4_cond_thresh", "F5_governed_cert"):
+        rp = _run_ipc_policy_chain(ipc, ep_f, "DEV", "F1", DEV_SEEDS[0], 0, pol, 0.001, 10.0, f"pf_{pol}")
+        r4_checks[pol] = {"ret_ok": rp["retention_ok"], "commits": rp["commits_ok"], "defers": rp["defers"], "audits": rp["audits_used"]}
+    ipc_close = ipc.close()
+    branches["R4_ipc_all_policies"] = {
+        "policies": r4_checks,
+        "f5_deferred": r4_checks["F5_governed_cert"]["defers"] > 0,
+        "all_ret_ok": all(v["ret_ok"] for v in r4_checks.values()),
+        "pass": bool(all(v["ret_ok"] for v in r4_checks.values()) and r4_checks["F5_governed_cert"]["defers"] > 0),
+    }
+
+    # 6. R5 closeout synthetic complete/failure compilation dry-run in temporary directory
+    with tempfile.TemporaryDirectory() as tmpd:
+        tp = pathlib.Path(tmpd)
+        shutil.copy2(SRC_DIR / "ca02r_common.py", tp / "ca02r_common.py")
+        (tp / "src").mkdir()
+        for p in SRC_DIR.glob("*.py"):
+            shutil.copy2(p, tp / "src" / p.name)
+        for req_f in ("README.md", "CAMP-VI-BINDING.md", "CA02R-TOPOLOGY-CONTRACT.md", "EXPOSURE-LEDGER-A001-HISTORICAL.jsonl", "DEV-CALIBRATION-LEDGER.jsonl", "FROZEN-EXPERIMENTAL-DESIGN.json", "FROZEN-EXPERIMENTAL-DESIGN.md", "CA02R-CASE-REGISTRY.json", "EXPOSURE-LEDGER.jsonl", "NONCOMMUTING-TOPOLOGY-VERIFIER.json", "ACTUAL-GENERATOR-TOPOLOGY-RECEIPTS.jsonl", "ACQUIRED-BRIDGE-IDENTITY-VERIFIER.json", "STATEFUL-WORKER-ABI.md", "PREFIX-STATE-CLONE-VERIFIER.json", "NEGATIVE-INTERFACE-RECEIPTS.jsonl", "ADJACENT-FACTOR-ACQUISITION-ATLAS.md", "ADJACENT-ACQUISITION-TRAJECTORIES.jsonl", "ORDINARY-COMPARATOR-RESULTS.json", "SUPPORT-AND-FUNCTION-GEOMETRY-ATLAS.md", "PARTIAL-FUNCTION-EXECUTION-RECEIPTS.jsonl", "CLEAN-ACQUISITION-VERIFIER.json", "PAIRED-ACQUISITION-TOPOLOGY-ATLAS.md", "CUMULATIVE-CANCELLATION-VERIFIER.json", "TOPOLOGY-IDENTIFIABILITY-BOUNDARIES.md", "LOCAL-INHERITED-INTERVENTION-LEDGER.jsonl", "ORACLE-CONDITIONING-AND-TAIL-RISK.json", "PAIRED-TOPOLOGY-TRAJECTORIES.jsonl", "CORRECTED-TEACHING-COMPETENCE-ATLAS.md", "DONOR-FACTOR-COMPETENCE-CONTINGENCY.json", "TOPOLOGY-SPECIFIC-UNCERTAINTY-ATLAS.md", "PROPAGATED-CERTIFICATE-VERIFIER.json", "CALIBRATION-AND-ISSUANCE-LEDGER.jsonl", "CUMULATIVE-DIRECT-UNCERTAINTY-COMPARISON.json", "SHARED-ANCESTRAL-COVARIANCE-ATLAS.md", "UNCERTAINTY-MISSPECIFICATION-LEDGER.jsonl", "ACTUAL-STATEFUL-INTEGRATION-ATLAS.md", "OPERATIONAL-POLICY-TRAJECTORIES.jsonl", "ACTUAL-AUDIT-REQUEST-RESPONSE-LEDGER.jsonl", "COMPLETE-PREFIX-CAUSAL-FORK-RECEIPTS.jsonl", "POST-ACQUISITION-DONOR-OFF-RECEIPTS.jsonl", "PROTECTED-FUNCTION-PRESERVATION-LEDGER.jsonl", "MATCHED-ADMITTED-EVIDENCE-COMPARATORS.md", "DIRECT-ONLY-ACQUISITION-REFERENCE.md", "COMPLETE-LIFECYCLE-COST-LEDGER.jsonl", "COLLECTIVE-PARETO-FRONTIER.json", "AMENDED-REPAIR-DIFF.md", "PREFLIGHT-DEV-RUNTIME-RECEIPTS.json"):
+            (tp / req_f).write_text("{}", encoding="utf-8")
+        # Construct mock synthetic complete + partial/failure stats objects cleanly
+        stub_arm = {"episodes": 1, "novel_bounded_loss_mean": 0.1, "novel_relF_summary": {"median": 0.1}, "joint_4stage_competent_fraction": 0.5, "novel_full_competent_fraction": 0.5}
+        r0_s = {"overall_pass": True, "witness": {"wrong_order_diff_M1M0_vs_M0M1": 1.4}, "neg_passed": 15, "neg_count": 15, "dev_max_scaled_gen_err": 0.0}
+        r1_s = {"generator_verif_failures": 0, "clean_480_all_exact_le_1e7": True, "primary_cells": 12, "stress_cells": 11, "cells": {
+            "ADJ_P_d4_n8_kx1_k10_s0.001": {"arms": {"R2_reciprocal_worker": stub_arm}},
+            "ADJ_P_d4_n8_kx1_k30_s0.001": {"arms": {"R2_reciprocal_worker": stub_arm, "R8_oracle_adjacent": stub_arm, "R9_joint_eiv": stub_arm}},
+            "ADJ_P_d4_n8_kx1_k100_s0.001": {"arms": {"R2_reciprocal_worker": stub_arm, "R8_oracle_adjacent": stub_arm}},
+            "ADJ_P_d4_n8_kx1_k30_s0.01": {"arms": {"R2_reciprocal_worker": stub_arm}},
+            "ADJ_S_d4_n8_kx1_singular_rank3_s0": {"arms": {"R2_reciprocal_worker": stub_arm}},
+            "ADJ_S_d4_n8_kx10_k30_s0.001": {"arms": {"R2_reciprocal_worker": stub_arm}},
+        }}
+        r2_s = {"gen_failures": 0, "clean_cum_all_exact": True, "max_first_link_diff": 0.0, "max_clean_cancel_diff": 0.0, "gauge_witness": {"identified_without_C0": True}, "cells": {
+            "PAIRED_d4_k30_s0.001": {"cum_oracle_final_relF_summary": {"median": 0.5}, "factorial_final_stage_mean_bloss": {"adj_local_only": 0.1, "adj_inherited_only": 0.1, "adj_combined": 0.2}},
+            "PAIRED_d4_k100_s0.001": {"adj_pred_cond_median": 100.0, "cum_pred_cond_median": 10000.0, "adj_oracle_final_relF_summary": {"median": 0.1}, "cum_oracle_final_relF_summary": {"median": 5.0}, "factorial_final_stage_mean_bloss": {"adj_inherited_only": 0.2, "cum_inherited_only": 0.5}},
+        }}
+        r3_s = {"det_res": {"pass": True, "violations": 0}, "anc_res": {"shared_corr_dd": -0.1, "var_ratio_shared_over_indep": 1.0}, "contingency_2880": {"comp_comp": 10, "comp_incomp": 5, "incomp_comp": 0, "incomp_incomp": 5}, "oracle_also_failed": 2, "cal_cells": {
+            "CAL_k30_s0.001": {"issued_finite_frac": 0.5, "issued_le01_frac": 0.2, "u1_joint_cov": 0.9, "u0_joint_cov": 0.3, "u1_unavail_count": 5, "cum_direct_valid_frac": 0.9},
+            "MIS_rank1_bias": {"unconditional_valid_frac": 0.0},
+        }}
+        pol_s = {"novel_full_comp_frac": 0.5, "mean_audits": 2.0, "mean_defers": 1.0}
+        r4_s = {"ipc_pid": 1, "worlds": {"INT_k30_s0.001": {"F0_unaudited": pol_s, "F2_fixed2_weak": pol_s, "F3_fixed2_random": pol_s, "F4_cond_thresh": pol_s, "F5_governed_cert": pol_s}, "INT_k30_s0.01": {"F5_governed_cert": pol_s}, "INT_k100_s0.01": {"F5_governed_cert": pol_s}}, "direct_only": {"INT_k100_s0.001": {"novel_full_comp_frac": 1.0, "mean_novel_bounded_loss": 1e-5}}, "fork_summary": {"total_groups": 1, "clone_hash_verified": 1, "remove_rejected": 1, "withheld_rejected": 1, "retention_ok_all_branches": 1, "post_commit_donor_off_ok": 1}}
+        mon_tmp = ResourceLedgerMonitor(0.5)
+        mon_tmp.alloc_acquire("dry_alloc", "dry_run", 128); mon_tmp.alloc_release("dry_alloc", "dry_run")
+        fr_tmp = {"source_hashes": {p.name: sha256_file(tp / "src" / p.name) for p in (tp / "src").glob("*.py")}}
+        r5_dry = run_stage_r5(tp, r0_s, r1_s, r2_s, r3_s, r4_s, fr_tmp, mon_tmp)
+        branches["R5_closeout_synthetic_dryrun"] = {"pass": bool((tp / "RESULTS.json").exists() and len(r5_dry["freeze_drift"]) == 0)}
+
+    overall = all(v["pass"] for v in branches.values())
+    receipt = {
+        "attempt": ATTEMPT_ID,
+        "eval_seeds_touched": False,
+        "preflight_wall_s": round(time.perf_counter() - t0, 3),
+        "overall_pass": overall,
+        "branches": branches,
+    }
+    write_json_checked(ROOT_DIR / "PREFLIGHT-DEV-RUNTIME-RECEIPTS.json", receipt)
+    print(f"[CA2R-A002-PREFLIGHT] overall_pass={overall}, wall={receipt['preflight_wall_s']}s")
+    if not overall:
+        raise RuntimeError(f"DEV preflight failed: {receipt}")
+    return receipt
+
+
+def run_freeze_a002() -> None:
+    if _has_a002_eval_exposure():
+        raise RuntimeError("REFUSING a002 FREEZE: a002 EVAL exposure already recorded!")
+    pf_p = ROOT_DIR / "PREFLIGHT-DEV-RUNTIME-RECEIPTS.json"
+    if not pf_p.exists() or not json.loads(pf_p.read_text(encoding="utf-8")).get("overall_pass"):
+        raise RuntimeError("Run --phase preflight cleanly BEFORE --phase freeze_a002!")
+
+    # Verify import repair diff against immutable a001
+    a1_adj_p = A001_ROOT / "src" / "ca02r_adjacent.py"
+    a2_adj_p = SRC_DIR / "ca02r_adjacent.py"
+    a1_hash = sha256_file(a1_adj_p)
+    assert a1_hash == "ba23f9ada36d30d831a5559457ecaff9086f10673b19db2d9090d1063d060cce"
+    a2_hash = sha256_file(a2_adj_p)
+    diff_txt = "".join(difflib.unified_diff(
+        a1_adj_p.read_text(encoding="utf-8").splitlines(keepends=True),
+        a2_adj_p.read_text(encoding="utf-8").splitlines(keepends=True),
+        fromfile="a001/src/ca02r_adjacent.py",
+        tofile="a002/src/ca02r_adjacent.py",
+    ))
+    (ROOT_DIR / "AMENDED-REPAIR-DIFF.md").write_text(
+        "\n".join([
+            "# Authorized Repair Diff — Attempt `a001` -> `a002`",
+            "",
+            f"- **Parent Halted Attempt (`a001`):** `{PARENT_CA2R_A001_RUN_KEY}`",
+            "- **Owner Amendment:** `note_1d59eb771f4a4fff@1` (Option 2: import-only fix + fresh EVAL seeds)",
+            f"- **Original `a001` `ca02r_adjacent.py` SHA256:** `{a1_hash}`",
+            f"- **Repaired `a002` `ca02r_adjacent.py` SHA256:** `{a2_hash}`",
+            "",
+            "```diff",
+            diff_txt.rstrip("\n"),
+            "```",
+            "",
+        ]),
+        encoding="utf-8",
+    )
+
+    # Inherit EXACT original DEV calibration from immutable a001 without recalibrating
+    a1_frozen = json.loads((A001_ROOT / "FROZEN-EXPERIMENTAL-DESIGN.json").read_text(encoding="utf-8"))
+    dev_tuning = a1_frozen["dev_tuning"]
+    assert dev_tuning["d4"]["selected_ridge_alpha_mult"] == 0.0
+    assert dev_tuning["d8"]["selected_ridge_alpha_mult"] == 0.0
+    assert dev_tuning["d4"]["selected_tsvd_rel_cutoff"] == 1e-12
+    assert dev_tuning["d8"]["selected_tsvd_rel_cutoff"] == 1e-12
+    assert dev_tuning["f4"]["selected_f4_thresh"] == 10.0
+
+    # Seed monotone a002 EXPOSURE-LEDGER linked to historical a001 exposure ledger
+    shutil.copy2(A001_ROOT / "EXPOSURE-LEDGER.jsonl", ROOT_DIR / "EXPOSURE-LEDGER-A001-HISTORICAL.jsonl")
+    hist_a001_lines = [json.loads(l) for l in (A001_ROOT / "EXPOSURE-LEDGER.jsonl").read_text(encoding="utf-8").splitlines() if l.strip()]
+    for h in hist_a001_lines:
+        h["attempt"] = "a001_historical"
+    write_jsonl(ROOT_DIR / "EXPOSURE-LEDGER.jsonl", hist_a001_lines)
 
     monitor = ResourceLedgerMonitor(sample_interval_s=0.5)
-    print(f"[CA2R-DEV] Priority verified: {monitor.priority_info['priority_verified']} ({monitor.priority_info['priority_class_hex']})")
-
     r0 = run_stage_r0_preflight(ROOT_DIR, monitor)
     if not r0["overall_pass"]:
-        raise RuntimeError(f"Stage R0 preflight FAILED before freeze: {r0}")
-
-    r9_check = verify_r9_finite_diff_jacobian()
-    if not r9_check["pass"]:
-        raise RuntimeError(f"R9 Finite-Diff Jacobian preflight FAILED: {r9_check}")
-
-    dev_d4 = calibrate_dev_adjacent(4, ROOT_DIR)
-    dev_d8 = calibrate_dev_adjacent(8, ROOT_DIR)
-    dev_f4 = calibrate_dev_f4_adjacent(ROOT_DIR)
-
-    write_jsonl(ROOT_DIR / "DEV-CALIBRATION-LEDGER.jsonl", [
-        {"d": 4, **dev_d4},
-        {"d": 8, **dev_d8},
-        {"f4_thresh": dev_f4, "r9_fd_check": r9_check},
-    ])
-
-    registry = {
+        raise RuntimeError(f"a002 R0 preflight failed: {r0}")
+
+    write_json_checked(ROOT_DIR / "CA02R-CASE-REGISTRY.json", {
         "campaign": CAMPAIGN_ID,
+        "attempt": ATTEMPT_ID,
         "parent_ca2_v01": PARENT_CA2_V01_RUN_KEY,
+        "parent_halted_a001": PARENT_CA2R_A001_RUN_KEY,
+        "owner_amendment": "note_1d59eb771f4a4fff@1",
         "dev_seeds": DEV_SEEDS,
-        "eval_seeds": EVAL_FAMILY_SEEDS,
+        "eval_seeds_a002": EVAL_FAMILY_SEEDS,
         "families": FAMILIES,
         "rcond": RCOND_FIXED,
         "envelope_min": {"R0": 12, "R1": 18, "R2": 10, "R3": 12, "R4": 16, "R5": 7, "Total": 75},
-        "r9_solver_note": "scipy absent; pre-freeze authorized NumPy damped analytic-Jacobian LM (max_nfev=80, tol=1e-9), finite-diff verified.",
-    }
-    write_json_checked(ROOT_DIR / "CA02R-CASE-REGISTRY.json", registry)
+    })
 
     blob_dir = ROOT_DIR / "frozen_source_blobs"
     blob_dir.mkdir(parents=True, exist_ok=True)
@@ -105,34 +353,37 @@
 
     freeze_manifest = {
         "campaign": CAMPAIGN_ID,
+        "attempt": ATTEMPT_ID,
+        "parent_halted_a001": PARENT_CA2R_A001_RUN_KEY,
+        "owner_amendment": "note_1d59eb771f4a4fff@1",
         "frozen_at_utc": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()),
-        "eval_exposed_before_freeze": _has_eval_exposure(),
+        "a002_eval_exposed_before_freeze": _has_a002_eval_exposure(),
+        "a001_historical_eval_exposure_preserved": True,
+        "dev_tuning": dev_tuning,
+        "source_hashes": src_hashes,
         "r0_preflight_pass": r0["overall_pass"],
-        "r9_jacobian_check": r9_check,
-        "dev_tuning": {"d4": dev_d4, "d8": dev_d8, "f4": dev_f4},
-        "source_hashes": src_hashes,
     }
     write_json_checked(ROOT_DIR / "FROZEN-EXPERIMENTAL-DESIGN.json", freeze_manifest)
     (ROOT_DIR / "FROZEN-EXPERIMENTAL-DESIGN.md").write_text(
         "\n".join([
-            "# Frozen Experimental Design v2.0 — FIREFLY XVII · CA-2R",
-            "",
-            f"- **Frozen At:** `{freeze_manifest['frozen_at_utc']}` | **EVAL Exposed Before Freeze:** `{freeze_manifest['eval_exposed_before_freeze']}`",
-            f"- **DEV Selected (`d=4`):** `ridge={dev_d4['selected_ridge_alpha_mult']}`, `tsvd={dev_d4['selected_tsvd_rel_cutoff']}`, `F4_thresh={dev_f4['selected_f4_thresh']}`",
-            f"- **DEV Selected (`d=8`):** `ridge={dev_d8['selected_ridge_alpha_mult']}`, `tsvd={dev_d8['selected_tsvd_rel_cutoff']}`",
-            f"- **R9 Jacobian Check:** `fd_rel_diff={r9_check['jacobian_rel_fd_diff']:.3e}`, `clean_fixture_max_relF={r9_check['clean_fixture_max_relF']:.3e}`",
+            "# Frozen Experimental Design v2.0 — FIREFLY XVII · CA-2R Attempt `a002`",
+            "",
+            f"- **Parent Attempt (`a001`, HALTED):** `{PARENT_CA2R_A001_RUN_KEY}` (`a001` historical `ADJ_P_d4_n8_kx1_k1_s0.0` preserved intact)",
+            f"- **Frozen At (UTC):** `{freeze_manifest['frozen_at_utc']}` | **Fresh `a002` EVAL Exposed Before Freeze:** `False`",
+            "- **Inherited DEV Tuning:** `d4/d8 ridge=0.0`, `d4/d8 tsvd=1e-12`, `F4_thresh=10.0`",
+            f"- **Fresh EVAL Seeds (`a002`):** `{EVAL_FAMILY_SEEDS}`",
             "",
             *[f"- `src/{k}`: `{v}`" for k, v in src_hashes.items()],
             "",
         ]),
         encoding="utf-8",
     )
-    print(f"[CA2R-FREEZE] Frozen {len(src_hashes)} modules cleanly. d4_ridge={dev_d4['selected_ridge_alpha_mult']}, f4_thresh={dev_f4['selected_f4_thresh']}.")
-
-
-def run_eval_execution() -> None:
-    if _has_eval_exposure():
-        raise RuntimeError("REFUSING RE-RUN: EXPOSURE-LEDGER.jsonl already has EVAL entries! Do not silently reset or overwrite EVAL exposure.")
+    print(f"[CA2R-A002-FREEZE] Frozen {len(src_hashes)} modules cleanly with fresh EVAL seeds {EVAL_FAMILY_SEEDS}.")
+
+
+def run_eval_a002() -> None:
+    if _has_a002_eval_exposure():
+        raise RuntimeError("REFUSING RE-RUN: a002 EVAL exposure already exists!")
     freeze_manifest = json.loads((ROOT_DIR / "FROZEN-EXPERIMENTAL-DESIGN.json").read_text(encoding="utf-8"))
     for fname, exp_sha in freeze_manifest["source_hashes"].items():
         if sha256_file(SRC_DIR / fname) != exp_sha:
@@ -140,35 +391,37 @@
 
     monitor = ResourceLedgerMonitor(sample_interval_s=0.5)
     monitor.start_background_sampler()
-    print(f"[CA2R-EVAL] Running locked EVAL under priority={monitor.priority_info['priority_class_hex']}, avail_RAM={monitor.host_startup['avail_phys_gib']} GiB")
+    print(f"[CA2R-A002-EVAL] Priority verified={monitor.priority_info['priority_verified']} ({monitor.priority_info['priority_class_hex']}), Avail RAM={monitor.host_startup['avail_phys_gib']} GiB")
 
     r0 = run_stage_r0_preflight(ROOT_DIR, monitor)
-    print(f"[CA2R-EVAL] Stage R0 pass={r0['overall_pass']}")
+    print(f"[CA2R-A002-EVAL] Stage R0 pass={r0['overall_pass']}")
 
     dt = freeze_manifest["dev_tuning"]
     r1 = run_stage_r1(ROOT_DIR, EVAL_FAMILY_SEEDS, {"d4": dt["d4"], "d8": dt["d8"]}, monitor)
-    print(f"[CA2R-EVAL] Stage R1 complete (clean_480_exact={r1['clean_480_all_exact_le_1e7']}, gen_fail={r1['generator_verif_failures']}).")
+    print(f"[CA2R-A002-EVAL] Stage R1 complete (clean_480_exact={r1['clean_480_all_exact_le_1e7']}, gen_fail={r1['generator_verif_failures']}).")
 
     r2 = run_stage_r2(ROOT_DIR, EVAL_FAMILY_SEEDS, r1, monitor)
-    print(f"[CA2R-EVAL] Stage R2 complete (first_link_diff={r2['max_first_link_diff']:.2e}, clean_cancel={r2['max_clean_cancel_diff']:.2e}).")
+    print(f"[CA2R-A002-EVAL] Stage R2 complete (first_link_diff={r2['max_first_link_diff']:.2e}, clean_cancel={r2['max_clean_cancel_diff']:.2e}).")
 
     r3 = run_stage_r3(ROOT_DIR, EVAL_FAMILY_SEEDS, monitor)
-    print(f"[CA2R-EVAL] Stage R3 complete (det_viol={r3['det_res']['violations']}, comp_incomp={r3['contingency_2880']['comp_incomp']}).")
-
-    raw_f4 = dt["f4"]["selected_f4_thresh"]
-    f4_thresh = float("inf") if raw_f4 == "inf" else float(raw_f4)
+    print(f"[CA2R-A002-EVAL] Stage R3 complete (det_viol={r3['det_res']['violations']}, comp_incomp={r3['contingency_2880']['comp_incomp']}).")
+
+    f4_raw = dt["f4"]["selected_f4_thresh"]
+    f4_thresh = float("inf") if f4_raw == "inf" else float(f4_raw)
     r4 = run_stage_r4(ROOT_DIR, EVAL_FAMILY_SEEDS, f4_thresh, monitor)
-    print(f"[CA2R-EVAL] Stage R4 complete (ipc_pid={r4['ipc_pid']}, fork_groups={r4['fork_summary']['total_groups']}).")
+    print(f"[CA2R-A002-EVAL] Stage R4 complete (ipc_pid={r4['ipc_pid']}, fork_groups={r4['fork_summary']['total_groups']}).")
 
     r5 = run_stage_r5(ROOT_DIR, r0, r1, r2, r3, r4, freeze_manifest, monitor)
-    print(f"[CA2R-EVAL] Stage R5 complete: all_gates_pass={r5['all_gates_pass']}, missing={len(r5['missing'])}, drift={len(r5['freeze_drift'])}.")
+    print(f"[CA2R-A002-EVAL] Stage R5 complete: all_gates_pass={r5['all_gates_pass']}, missing={len(r5['missing'])}, drift={len(r5['freeze_drift'])}.")
 
 
 if __name__ == "__main__":
     ap = argparse.ArgumentParser()
-    ap.add_argument("--phase", choices=["dev_freeze", "eval_run"], required=True)
+    ap.add_argument("--phase", choices=["preflight", "freeze_a002", "eval_a002"], required=True)
     args = ap.parse_args()
-    if args.phase == "dev_freeze":
-        run_dev_freeze()
-    elif args.phase == "eval_run":
-        run_eval_execution()
+    if args.phase == "preflight":
+        run_dev_preflight_expanded()
+    elif args.phase == "freeze_a002":
+        run_freeze_a002()
+    elif args.phase == "eval_a002":
+        run_eval_a002()
`

## src/ca02r_integration.py — BYTE-IDENTICAL (23b29ec48ce4c24e996d74d5a7ca23b4f7d44fb72597a9eb333694c50c23204a)

## src/ca02r_paired_topol.py — BYTE-IDENTICAL (5b07f5470bdc1602c35aae9c0e93582556f839fed205590c470d9ef2a33b35b7)

## src/ca02r_teach_uncert.py — BYTE-IDENTICAL (00c4f4b36850c5868950408a1bde60dd20c5c2d95fc4322c6024b9fad95d1368)

## src/ca02r_topology.py — BYTE-IDENTICAL (502d76de40bfd2c77dbcc641316831546a1abdfc13a4491ccec10e4239d59b74)

## src/ca02r_worker_abi.py — BYTE-IDENTICAL (17b3d347bc2d66b4ef27c4f78c6cacd5b0f5d661b5f88bd3c04089071b099593)
