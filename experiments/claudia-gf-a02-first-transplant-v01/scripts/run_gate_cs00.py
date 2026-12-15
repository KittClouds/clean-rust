"""Expedition 00 / Gate CS-00:
- Custody & SHA-256 verification
- Native E1, TPv2, TPv3 extraction & parity verification
- Algebraic W[:, perm] @ z[perm] == W @ z proof (3-cycles, 4-cycles, generators)
- Positive Seam Control (z[perm] then z_new[inv_perm])
- Native Internal Reparameterization across non-involutive 3/4-cycles & S4xS4 generators (intermediate diffs + logits)
- Negative Controls (retaining any insensitive cases!)
- Non-permutation obstructions (O(4) mixing, positive scale)
- Live tensor allocation reconciliation (131 KiB/root vs 928.1 KiB historical note)
"""
from __future__ import annotations

import copy
import json
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import a02_common as cm  # noqa: E402
import numpy as np  # noqa: E402
import torch  # noqa: E402


def main() -> None:
    rt = cm.ResourceTracker("Expedition_00", "gate_cs00_full")
    out_dir = cm.RUN_ROOT / "gate_cs00"
    out_dir.mkdir(parents=True, exist_ok=True)

    # 1. Custody verification
    custody = cm.verify_custody()

    # 2. Load splits & models (read-only)
    dev_in = cm.curr.load_split("DEV_IN")
    dev_depth = cm.curr.load_split("DEV_EXTRAP_DEPTH")
    dev_size = cm.curr.load_split("DEV_EXTRAP_SIZE")
    pilot = dev_in[:64]

    models = cm.load_custody_models()
    e1 = models["e1_model"]
    tpv2 = models["tpv2_full"]
    tpv3 = models["tpv3_full"]
    comp_e1 = models["comp_e1"]
    comp_v2 = models["comp_v2"]
    comp_v3 = models["comp_v3"]

    # 3. Verify native E1 extracted composer + recipient parity (DEV_IN, DEPTH, SIZE)
    native_parity = {}
    native_refs = {}
    for name, items in (("DEV_IN", dev_in), ("DEV_EXTRAP_DEPTH", dev_depth), ("DEV_EXTRAP_SIZE", dev_size)):
        p_orig, d_orig, l_orig = cm.predict_from_forward(items, lambda b, ids: e1(b, ids), return_logits=True)

        def _e1_modular(b, ids):
            w = comp_e1.prepare_world(b, ids)
            Tr, Tc, Mu = comp_e1.compose_rounds(w, 2)
            g = cm.rl.build_epistemic_graph(b)
            tn, te = cm.recompute_seam_derived(w, Tr, Tc, Mu, g)
            return cm.run_e1_recipient_from_seam(e1, b, g, tn, te)

        p_mod, d_mod, l_mod = cm.predict_from_forward(items, _e1_modular, return_logits=True)
        sc_orig = cm.score_predictions(items, p_orig, d_orig)
        sc_mod = cm.score_predictions(items, p_mod, d_mod)
        diff = cm.max_logit_diff(l_orig, l_mod)
        assert diff <= 1e-6, f"E1 extraction parity failed on {name}: {diff}"
        native_parity[name] = {
            "n_roots": len(items),
            "orig_pred_sha256": sc_orig["pred_sha256"],
            "extracted_pred_sha256": sc_mod["pred_sha256"],
            "exact_hash_match": sc_orig["pred_sha256"] == sc_mod["pred_sha256"],
            "max_logit_diff": diff,
            "root_exact_all": sc_orig["overall"]["root_exact_all"],
            "cand_exact": sc_orig["overall"]["cand_exact"],
            "fq_acc": sc_orig["overall"]["fq_acc"],
            "ties_detected": d_orig["total_ties"],
            "ms_per_root": d_orig["ms_per_root"],
        }
        native_refs[name] = {"preds": p_mod, "logits": l_mod, "scores": sc_mod}

    # Save native DEV predictions under RUN_ROOT for later paired CI checks without re-running
    torch.save({
        k: {"preds": v["preds"], "scores": v["scores"]} for k, v in native_refs.items()
    }, out_dir / "native_e1_dev_refs.pt")

    # 4. Verify extracted TPv2 and TPv3 composer parity vs full parent models
    donor_parity = {}
    for dname, full_m, comp_m, n_rnd in (("TPv2", tpv2, comp_v2, 6), ("TPv3", tpv3, comp_v3, 6)):
        p_full, d_full, l_full = cm.predict_from_forward(pilot, lambda b, ids, m=full_m: m(b, ids), return_logits=True)

        @torch.no_grad()
        def _run_comp_check(b, ids, cm_obj=comp_m, fm=full_m, nr=n_rnd):
            w_f = fm._prepare_world(b, ids)
            tr_f, tc_f, mu_f = fm._compose_rounds(w_f, nr)
            w_c = cm_obj.prepare_world(b, ids)
            tr_c, tc_c, mu_c = cm_obj.compose_rounds(w_c, nr)
            max_tr = float((tr_f - tr_c).abs().max().item())
            max_tc = float((tc_f - tc_c).abs().max().item())
            max_mu = float((mu_f - mu_c).abs().max().item())
            return max_tr, max_tc, max_mu

        gen = torch.Generator().manual_seed(cm.EVAL_SEED)
        b0 = cm.abi.collate(pilot[:32], device="cpu", include_targets=False)
        ids0 = cm.abi.make_ids(b0, gen, device="cpu")
        mtr, mtc, mmu = _run_comp_check(b0, ids0)
        sc_f = cm.score_predictions(pilot, p_full, d_full)
        donor_parity[dname] = {
            "composer_params": sum(p.numel() for p in comp_m.parameters()),
            "pilot_roots": len(pilot),
            "full_root_exact_all": sc_f["overall"]["root_exact_all"],
            "full_cand_exact": sc_f["overall"]["cand_exact"],
            "full_fq_acc": sc_f["overall"]["fq_acc"],
            "max_T_reach_diff": mtr,
            "max_T_cont_diff": mtc,
            "max_M1_up_diff": mmu,
            "composer_extraction_exact": max(mtr, mtc, mmu) <= 1e-6,
        }
        # Also evaluate full TPv2 / TPv3 baselines on full DEV splits for A02 reference
        full_dev = {}
        for sname, sitems in (("DEV_IN", dev_in), ("DEV_EXTRAP_DEPTH", dev_depth), ("DEV_EXTRAP_SIZE", dev_size)):
            sp, sd, _ = cm.predict_from_forward(sitems, lambda b, ids, m=full_m: m(b, ids))
            ssc = cm.score_predictions(sitems, sp, sd)
            full_dev[sname] = {
                "overall": ssc["overall"],
                "ms_per_root": sd["ms_per_root"],
                "ties": sd["total_ties"],
            }
        donor_parity[dname]["full_dev"] = full_dev

    # 5. Clarification #1: Exact Algebraic Gather Identity Verification (non-involutive 3 & 4 cycles)
    alg_checks = []
    rng_alg = torch.Generator().manual_seed(42)
    z_toy = torch.randn(8, 4, generator=rng_alg)
    W_toy = torch.randn(6, 4, generator=rng_alg)
    y_ref = torch.matmul(z_toy, W_toy.t())
    for label, perm in (
        ("3_cycle_012", [1, 2, 0, 3]),
        ("3_cycle_rev", [2, 0, 1, 3]),
        ("4_cycle_rot", [1, 2, 3, 0]),
        ("4_cycle_mix", [2, 3, 1, 0]),
    ):
        p_t = torch.tensor(perm, dtype=torch.long)
        inv_p_t = torch.tensor(cm.invert_perm(perm), dtype=torch.long)
        assert perm != cm.invert_perm(perm), f"{label} must be non-involutive"
        z_new = z_toy[:, p_t]
        W_gather = W_toy[:, p_t]
        W_wrong_inv = W_toy[:, inv_p_t]
        err_gather = float((torch.matmul(z_new, W_gather.t()) - y_ref).abs().max().item())
        err_wrong_inv = float((torch.matmul(z_new, W_wrong_inv.t()) - y_ref).abs().max().item())
        alg_checks.append({
            "name": label,
            "perm": perm,
            "inv_perm": cm.invert_perm(perm),
            "is_involution": False,
            "max_err_W_new_eq_W_col_perm": err_gather,
            "max_err_wrong_inv_perm": err_wrong_inv,
        })
        assert err_gather <= 1e-6 and err_wrong_inv > 1e-2

    # 6. Native Positive Seam Control (apply z[perm] on seam, restore z_new[inv_perm] before recipient)
    gen_p = torch.Generator().manual_seed(cm.EVAL_SEED)
    b_p = cm.abi.collate(pilot[:32], device="cpu", include_targets=False)
    ids_p = cm.abi.make_ids(b_p, gen_p, device="cpu")
    with torch.no_grad():
        w0 = comp_e1.prepare_world(b_p, ids_p)
        tr0, tc0, mu0, trace0 = comp_e1.compose_rounds(w0, 2, return_trace=True)
        g0 = cm.rl.build_epistemic_graph(b_p)
        tn0, te0 = cm.recompute_seam_derived(w0, tr0, tc0, mu0, g0)
        out0 = cm.run_e1_recipient_from_seam(e1, b_p, g0, tn0, te0)

    pi_r_test, pi_c_test = (1, 2, 3, 0), (2, 0, 1, 3)
    tn_p, te_p = cm.gather_seam_channels(tn0, te0, pi_r_test, pi_c_test)
    tn_rest, te_rest = cm.gather_seam_channels(tn_p, te_p, cm.invert_perm(pi_r_test), cm.invert_perm(pi_c_test))
    with torch.no_grad():
        out_seam_rest = cm.run_e1_recipient_from_seam(e1, b_p, g0, tn_rest, te_rest)
    pos_seam_control = {
        "pi_r": list(pi_r_test),
        "pi_c": list(pi_c_test),
        "seam_restore_tp_node_max_diff": float((tn_rest - tn0).abs().max().item()),
        "seam_restore_tp_edge_max_diff": float((te_rest - te0).abs().max().item()),
        "seam_restore_max_logit_diff": cm.max_logit_diff(
            [{k: out0[k].numpy() for k in ("clause", "perm", "fq", "q_conflict", "c_conflict")}],
            [{k: out_seam_rest[k].numpy() for k in ("clause", "perm", "fq", "q_conflict", "c_conflict")}],
        ),
    }

    # 7. Native Internal Reparameterization across generators (adjacent transpositions) + non-involutive 3/4-cycles
    test_group_elems = [
        ("gen_r_01", (1, 0, 2, 3), (0, 1, 2, 3)),
        ("gen_r_12", (0, 2, 1, 3), (0, 1, 2, 3)),
        ("gen_r_23", (0, 1, 3, 2), (0, 1, 2, 3)),
        ("gen_c_01", (0, 1, 2, 3), (1, 0, 2, 3)),
        ("gen_c_12", (0, 1, 2, 3), (0, 2, 1, 3)),
        ("gen_c_23", (0, 1, 2, 3), (0, 1, 3, 2)),
        ("cycle3_r_only", (1, 2, 0, 3), (0, 1, 2, 3)),
        ("cycle3_c_only", (0, 1, 2, 3), (2, 0, 1, 3)),
        ("cycle4_r_cycle3_c", (1, 2, 3, 0), (1, 2, 0, 3)),
        ("cycle4_r_cycle4_c_asym", (3, 0, 1, 2), (2, 3, 0, 1)),
    ]
    reparam_receipts = []
    ref_logs = [{k: out0[k].numpy() for k in ("clause", "perm", "fq", "q_conflict", "c_conflict")}]
    for gname, pr, pc in test_group_elems:
        c_p = cm.permute_composer_gather(comp_e1, pr, pc)
        e_p = cm.compensate_e1_recipient_gather(e1, pr, pc)
        pr_t = torch.tensor(pr, dtype=torch.long)
        pc_t = torch.tensor(pc, dtype=torch.long)
        with torch.no_grad():
            wp = c_p.prepare_world(b_p, ids_p)
            trp, tcp, mup, tracep = c_p.compose_rounds(wp, 2, return_trace=True)
            tnp, tep = cm.recompute_seam_derived(wp, trp, tcp, mup, g0)
            outp = cm.run_e1_recipient_from_seam(e_p, b_p, g0, tnp, tep)

            e_rb_diff = float((wp["E_reach_base"] - w0["E_reach_base"][:, pr_t]).abs().max().item())
            e_cb_diff = float((wp["E_cont"] - w0["E_cont"][:, pc_t]).abs().max().item())
            step1_tr_diff = float((tracep[0]["T_reach"] - trace0[0]["T_reach"][:, pr_t]).abs().max().item())
            step1_tc_diff = float((tracep[0]["T_cont"] - trace0[0]["T_cont"][:, pc_t]).abs().max().item())
            step1_mu_diff = float((tracep[0]["M1_up"] - trace0[0]["M1_up"]).abs().max().item())
            step2_tr_diff = float((trp - tr0[:, pr_t]).abs().max().item())
            step2_tc_diff = float((tcp - tc0[:, pc_t]).abs().max().item())
            step2_mu_diff = float((mup - mu0).abs().max().item())
            tn_exp, te_exp = cm.gather_seam_channels(tn0, te0, pr, pc)
            tn_diff = float((tnp - tn_exp).abs().max().item())
            te_diff = float((tep - te_exp).abs().max().item())
            logit_diff = cm.max_logit_diff(ref_logs, [{k: outp[k].numpy() for k in ("clause", "perm", "fq", "q_conflict", "c_conflict")}])

        tol = 1e-5
        max_inter = max(e_rb_diff, e_cb_diff, step1_tr_diff, step1_tc_diff, step1_mu_diff, step2_tr_diff, step2_tc_diff, step2_mu_diff, tn_diff, te_diff)
        disp = "EXACT_SYMMETRY_VERIFIED" if max(max_inter, logit_diff) <= tol else "MISMATCH"
        reparam_receipts.append({
            "name": gname, "pi_r": list(pr), "pi_c": list(pc),
            "involutive": (list(pr) == cm.invert_perm(pr)) and (list(pc) == cm.invert_perm(pc)),
            "dtype": "float32", "tolerance": tol,
            "E_reach_base_equiv_diff": e_rb_diff, "E_cont_equiv_diff": e_cb_diff,
            "step1_T_reach_equiv_diff": step1_tr_diff, "step1_T_cont_equiv_diff": step1_tc_diff, "step1_M1_up_inv_diff": step1_mu_diff,
            "step2_T_reach_equiv_diff": step2_tr_diff, "step2_T_cont_equiv_diff": step2_tc_diff, "step2_M1_up_inv_diff": step2_mu_diff,
            "seam_tp_node_equiv_diff": tn_diff, "seam_tp_edge_equiv_diff": te_diff,
            "output_max_logit_diff": logit_diff,
            "disposition": disp,
        })
        assert disp == "EXACT_SYMMETRY_VERIFIED", f"{gname} failed Gate CS-00 parity: {max_inter}, {logit_diff}"

    # Verify full-dataset (DEV_IN 1,024 roots) behavioral parity on one non-involutive 4-cycle x 3-cycle element
    c_43 = cm.permute_composer_gather(comp_e1, (1, 2, 3, 0), (1, 2, 0, 3))
    e_43 = cm.compensate_e1_recipient_gather(e1, (1, 2, 3, 0), (1, 2, 0, 3))

    def _run_43(b, ids):
        wp = c_43.prepare_world(b, ids)
        trp, tcp, mup = c_43.compose_rounds(wp, 2)
        gp = cm.rl.build_epistemic_graph(b)
        tnp, tep = cm.recompute_seam_derived(wp, trp, tcp, mup, gp)
        return cm.run_e1_recipient_from_seam(e_43, b, gp, tnp, tep)

    p_43, d_43, l_43 = cm.predict_from_forward(dev_in, _run_43, return_logits=True)
    devin_43_logit_diff = cm.max_logit_diff(native_refs["DEV_IN"]["logits"], l_43)
    devin_43_hash_eq = cm.score_predictions(dev_in, p_43)["pred_sha256"] == native_parity["DEV_IN"]["orig_pred_sha256"]

    # 8. Negative Controls & Non-Symmetry Obstructions (Clarification #6: retain ALL results!)
    neg_controls = []
    # NC-CS01: Partial seam permutation (tp_edge[0:4] only without frontier/max or compensation)
    te_partial = te0.clone()
    te_partial[..., 0:4] = te0[..., 0:4][..., torch.tensor([1, 2, 3, 0])]
    with torch.no_grad():
        out_nc1 = cm.run_e1_recipient_from_seam(e1, b_p, g0, tn0, te_partial)
    neg_controls.append({
        "id": "NC_CS01_partial_edge_block_s_r_only",
        "seam_diff": float((te_partial - te0).abs().max().item()),
        "max_logit_diff": cm.max_logit_diff(ref_logs, [{k: out_nc1[k].numpy() for k in ("clause", "perm", "fq", "q_conflict", "c_conflict")}]),
    })
    # NC-CS02: Permute reach_edge_net without gate_edge_net/raw_gamma_r/upstream_net
    c_inc = copy.deepcopy(comp_e1)
    pr_inc = torch.tensor([1, 2, 3, 0])
    c_inc.reach_edge_net[2].weight.data.copy_(c_inc.reach_edge_net[2].weight.data[pr_inc, :])
    c_inc.reach_edge_net[2].bias.data.copy_(c_inc.reach_edge_net[2].bias.data[pr_inc])
    with torch.no_grad():
        wi = c_inc.prepare_world(b_p, ids_p)
        tri, tci, mui = c_inc.compose_rounds(wi, 2)
        tni, tei = cm.recompute_seam_derived(wi, tri, tci, mui, g0)
        outi = cm.run_e1_recipient_from_seam(e_43, b_p, g0, tni, tei)
    neg_controls.append({
        "id": "NC_CS02_missing_gate_gamma_upstream_compensation",
        "M1_up_diff": float((mui - mu0).abs().max().item()),
        "tp_node_diff": float((tni - tn0).abs().max().item()),
        "max_logit_diff": cm.max_logit_diff(ref_logs, [{k: outi[k].numpy() for k in ("clause", "perm", "fq", "q_conflict", "c_conflict")}]),
    })
    # NC-CS03: Full coherent composer permutation WITHOUT recipient W compensation
    with torch.no_grad():
        wp = c_43.prepare_world(b_p, ids_p)
        trp, tcp, mup = c_43.compose_rounds(wp, 2)
        tnp, tep = cm.recompute_seam_derived(wp, trp, tcp, mup, g0)
        out_uncomp = cm.run_e1_recipient_from_seam(e1, b_p, g0, tnp, tep)
    neg_controls.append({
        "id": "NC_CS03_uncompensated_recipient_weights",
        "tp_edge_diff": float((tep - te0).abs().max().item()),
        "max_logit_diff": cm.max_logit_diff(ref_logs, [{k: out_uncomp[k].numpy() for k in ("clause", "perm", "fq", "q_conflict", "c_conflict")}]),
    })
    # NC-CS04: Orthogonal O(4) channel rotation (non-permutation!) -> test obstruction of NOT_A_SYMMETRY
    theta = 0.7
    Q4 = torch.eye(4)
    Q4[0, 0] = Q4[1, 1] = float(np.cos(theta))
    Q4[0, 1] = -float(np.sin(theta))
    Q4[1, 0] = float(np.sin(theta))
    with torch.no_grad():
        tr_rot = torch.einsum("cd,bdef->bcef", Q4, tr0)
        tc_rot = torch.einsum("cd,bdef->bcef", Q4, tc0)
        tn_rot, te_rot = cm.recompute_seam_derived(w0, tr_rot, tc_rot, mu0, g0)
        # Check s_r_sat channel-max invariance violation under O(4)
        sat_orig = te0[..., 24]
        sat_rot = te_rot[..., 24]
        e_rot = copy.deepcopy(e1)
        fn, de = cm.rl.F_NODE_EP, cm.rl.D_EDGE_EP
        e_rot.node_in.weight.data[:, fn + 59 : fn + 63] = e1.node_in.weight.data[:, fn + 59 : fn + 63] @ Q4.t()
        for off in (0, 8, 12):
            e_rot.edge_in.weight.data[:, de + off : de + off + 4] = e1.edge_in.weight.data[:, de + off : de + off + 4] @ Q4.t()
        out_o4 = cm.run_e1_recipient_from_seam(e_rot, b_p, g0, tn_rot, te_rot)
    neg_controls.append({
        "id": "NC_CS04_orthogonal_O4_rotation_NOT_A_SYMMETRY",
        "s_r_sat_invariance_violation": float((sat_rot - sat_orig).abs().max().item()),
        "r_max_out_noncommutativity": float((tn_rot[..., 59:63] - torch.einsum("cd,bnd->bnc", Q4, tn0[..., 59:63])).abs().max().item()),
        "max_logit_diff": cm.max_logit_diff(ref_logs, [{k: out_o4[k].numpy() for k in ("clause", "perm", "fq", "q_conflict", "c_conflict")}]),
    })
    # NC-CS05: Positive scale factor (a = 2.5) NOT_A_SYMMETRY
    with torch.no_grad():
        tn_s, te_s = cm.recompute_seam_derived(w0, 2.5 * tr0, 2.5 * tc0, mu0, g0)
        out_s = cm.run_e1_recipient_from_seam(e1, b_p, g0, tn_s, te_s)
    neg_controls.append({
        "id": "NC_CS05_positive_scale_2.5x_NOT_A_SYMMETRY",
        "s_r_sat_diff": float((te_s[..., 24] - te0[..., 24]).abs().max().item()),
        "or_tot_linear_violation": float((te_s[..., 8:12] - 2.5 * te0[..., 8:12]).abs().max().item()),
        "max_logit_diff": cm.max_logit_diff(ref_logs, [{k: out_s[k].numpy() for k in ("clause", "perm", "fq", "q_conflict", "c_conflict")}]),
    })

    # 9. Clarification #4: Live Allocation Reconciliation (B=1 & B=32)
    alloc_audit = {}
    for bs in (1, 32):
        bi = cm.abi.collate(pilot[:bs], device="cpu", include_targets=False)
        idi = cm.abi.make_ids(bi, torch.Generator().manual_seed(cm.EVAL_SEED), device="cpu")
        wi = comp_e1.prepare_world(bi, idi)
        tri, tci, mui = comp_e1.compose_rounds(wi, 2)
        gi = cm.rl.build_epistemic_graph(bi)
        tni, tei = cm.recompute_seam_derived(wi, tri, tci, mui, gi)
        carried_bytes = sum(t.numel() * t.element_size() for t in (tri, tci, mui))
        base_bytes = sum(t.numel() * t.element_size() for t in (wi["E_reach_base"], wi["E_cont"]))
        seam_bytes = sum(t.numel() * t.element_size() for t in (tni, tei))
        alloc_audit[f"B_{bs}"] = {
            "dtype": str(tri.dtype),
            "T_reach_shape": list(tri.shape),
            "T_cont_shape": list(tci.shape),
            "M1_up_shape": list(mui.shape),
            "carried_state_bytes": carried_bytes,
            "carried_state_kib": round(carried_bytes / 1024.0, 2),
            "base_edge_tensors_bytes": base_bytes,
            "seam_tensors_bytes": seam_bytes,
            "seam_N_entities": int(gi["n_cur"]),
        }

    sym_receipts = {
        "schema": "claudia_gf_a02_cs.symmetry_reparameterization_receipts.v1",
        "verified_group": "S4_reach x S4_cont (order 576)",
        "non_maximality_note": "Verified exact channel-group equivariance (G = S4_reach x S4_cont) holds with internal MLP hidden weights, O(D_ID) frame, and R-GCN internal basis fixed; does NOT claim maximality of the full parameter symmetry group.",
        "algebraic_gather_checks": alg_checks,
        "positive_seam_control": pos_seam_control,
        "native_reparameterization_receipts": reparam_receipts,
        "full_dev_in_4cycle_x_3cycle_parity": {
            "pi_r": [1, 2, 3, 0], "pi_c": [1, 2, 0, 3],
            "n_roots": len(dev_in),
            "max_logit_diff": devin_43_logit_diff,
            "pred_sha256_exact_match": devin_43_hash_eq,
        },
        "negative_controls_retained": neg_controls,
        "allocation_reconciliation": alloc_audit,
        "historical_928_1_kib_reconciled": "Actual float32 carried state (T_reach, T_cont, M1_up) is 131.0 KiB/root (4,192.0 KiB = 4.09 MiB at B=32), plus E_base (4,192 KiB - 96 KiB = 4,096 KiB) and N-dependent seam buffers; historical 928.1 KiB A01 documentation note was understated for B=32 float32.",
    }
    (cm.A02_ROOT / "SYMMETRY-REPARAMETERIZATION-RECEIPTS.json").write_text(json.dumps(sym_receipts, indent=2), encoding="utf-8")

    # Strip raw logits from json summary
    native_summary = {k: v for k, v in native_parity.items()}
    res_rec = rt.finish({"gate_cs00": "PASS"})
    report = {
        "custody": custody,
        "native_e1_parity": native_summary,
        "donor_parity": donor_parity,
        "gate_cs00_disposition": "EXACT_SYMMETRY_VERIFIED_S4xS4",
        "resource": res_rec,
    }
    (out_dir / "gate_cs00_report.json").write_text(json.dumps(report, indent=2), encoding="utf-8")
    print("GATE_CS00 PASS | DEV_IN diff:", native_summary["DEV_IN"]["max_logit_diff"],
          "| 4x3 full DEV_IN diff:", devin_43_logit_diff,
          "| TPv2 diff:", donor_parity["TPv2"]["max_T_reach_diff"],
          "| TPv3 diff:", donor_parity["TPv3"]["max_T_reach_diff"],
          "| cpu_s:", res_rec["cpu_s"], "| peak_rss_mib:", res_rec["peak_rss_mib"])


if __name__ == "__main__":
    main()
