# Authorized Repair Diff — Attempt `a001` -> `a002`

- **Parent Halted Attempt (`a001`):** `research:run:sbp-15-ca02-acquired-geometry-v02:firefly17-ca02r-20261203t1445z:a001`
- **Owner Amendments:** `note_1d59eb771f4a4fff@1` (import-only + fresh EVAL seeds), `note_249b7aa445134361@1` (supplementary singular-bridge partial M1 fix)
- **Original `a001` `ca02r_adjacent.py` SHA256:** `ba23f9ada36d30d831a5559457ecaff9086f10673b19db2d9090d1063d060cce`
- **Repaired `a002` `ca02r_adjacent.py` SHA256:** `da09fd0a23d8706c69ca668caf17bb5d22bac4dd8f5eba43f335e6c4f06eb04b`

```diff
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
```
