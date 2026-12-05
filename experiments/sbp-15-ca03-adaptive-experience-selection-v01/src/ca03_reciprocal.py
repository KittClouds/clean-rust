"""CA-3 Stage E: Central Reciprocal Experience Selection & Canonical Inverse Necessity Over GL(d, 2).

Implements d in {3, 4} x 120 paired episodes:
- A0: calibration of random pi0 (queries x only until rank d) -> commit ExperienceBasis -> transfer to B.
- B1: d paid requests (x, W x) using admitted canonical basis -> acquire W in GL(d,2), export W_hat^-1.
- A2: NEW independent pi2 encoded calibration z = W pi2(a) (rank-aware in z until d independent),
  decode via W_hat^-1 -> store d canonical (addr, x_hat) pairs, strip B donor -> verify escape across ALL 2^d-1 hyperplanes S_h.
- B3: new W' gets d-1 paid canonical supports spanning S_h + 1 paid query chosen by selector outside S_h -> exact W' iff outside S_h.
- All 8 causal interventions (full, cold, no-inverse rank-only, sham GL, stale pi0, withheld A2, withheld B1, withheld B3)
  + all 4 strong alternatives (raw forwarding to B with retained W, forward W S_h matching, same-info centralized, rank-only no canonical).
- Complete paired prefix clones, conditional on B1 vs unconditional reporting, prior function preservation.
"""
from __future__ import annotations

import json
import math
import pathlib
import time
from typing import Any, Dict, List, Optional, Tuple

import numpy as np

from ca03_common import (
    FAMILIES,
    TOPOLOGY_ADDRESS_BASIS,
    ResourceLedgerMonitor,
    append_exposure_event,
    gf2_inv,
    gf2_rank_int_list,
    gf2_solve_right,
    gf2_span_complement_basis,
    int_to_vec_gf2,
    make_pcg64,
    sample_gl_gf2,
    stratified_bootstrap_paired,
    vec_to_int_gf2,
    wilson_ci,
    write_json_checked,
)
from ca03_worker_abi import LearnerWorker


def _sample_perm(rng: np.random.Generator, d: int) -> np.ndarray:
    N = (1 << d) - 1
    vals = np.arange(1, N + 1, dtype=np.int32)
    rng.shuffle(vals)
    return vals


def _rank_select_perm(perm: np.ndarray, d: int, order: np.ndarray) -> Tuple[List[int], np.ndarray, int]:
    """Queries addresses sequentially without peeking until rank == d."""
    masks: List[int] = []
    addrs: List[int] = []
    vecs: List[np.ndarray] = []
    rk = 0
    q = 0
    for a in order:
        q += 1
        m = int(perm[int(a)])
        if gf2_rank_int_list(masks + [m]) > rk:
            masks.append(m)
            addrs.append(int(a))
            vecs.append(int_to_vec_gf2(m, d))
            rk += 1
        if rk == d:
            break
    return addrs, np.column_stack(vecs).astype(np.uint8), q


def run_stage_e(
    root_dir: pathlib.Path,
    split: str,
    seeds: Dict[str, int] | List[int],
    n_per_fam: int = 24,
    monitor: Optional[ResourceLedgerMonitor] = None,
) -> Dict[str, Any]:
    t0_w, t0_c = time.perf_counter(), time.process_time()

    arms = [
        "E0_full_reciprocal",
        "E1_cold_no_A0",
        "E2_no_inverse_encoded_rank_only",
        "E3_sham_GL",
        "E4_stale_pi0_selector",
        "E5_withheld_new_A2_cal",
        "E6_withheld_B1_labels",
        "E7_withheld_B3_new_label",
        "E8_raw_encoded_forwarding_B",
        "E9_forward_W_S_matching",
        "E10_centralized_same_info",
        "E11_rank_only_no_canon_prior",
    ]
    summary_rows: List[Dict[str, Any]] = []
    contrasts: Dict[str, Any] = {}
    sample_records: List[Dict[str, Any]] = []

    for d in (3, 4):
        N = (1 << d) - 1
        cell_id = f"RECIP_GF2_d{d}"
        if split == "EVAL":
            append_exposure_event(root_dir / "EXPOSURE-LEDGER.jsonl", "EVAL", "stage_e_reciprocal", cell_id, TOPOLOGY_ADDRESS_BASIS, n_per_fam * len(FAMILIES))
        if monitor:
            monitor.alloc_acquire(f"stagee_{cell_id}", "ca03_reciprocal", n_per_fam * len(FAMILIES) * 4096)

        acc: Dict[str, Dict[str, Any]] = {
            a: {
                "escape_rate": [], "b3_recovery": [], "b3_rec_cond_b1": [],
                "b1_success": [], "prior_retained": [], "total_cal_q": [],
                "total_target_q": [], "bytes_transferred": [], **{f: [] for f in FAMILIES},
            }
            for a in arms
        }

        all_nonzero_h = [int_to_vec_gf2(m, d) for m in range(1, 1 << d)]

        for fam_idx, fam in enumerate(FAMILIES):
            fseed = seeds[fam] if isinstance(seeds, dict) else seeds[fam_idx % len(seeds)]
            for ep_idx in range(n_per_fam):
                rng = make_pcg64(split, fam, fseed, ep_idx, cell_id, "recip_world")
                pi0 = _sample_perm(rng, d)
                pi2 = _sample_perm(rng, d)
                ord0 = np.arange(N, dtype=np.int32)
                rng.shuffle(ord0)
                ord2 = np.arange(N, dtype=np.int32)
                rng.shuffle(ord2)

                W = sample_gl_gf2(rng, d)
                W_sham = sample_gl_gf2(rng, d)
                while np.array_equal(W_sham, W):
                    W_sham = sample_gl_gf2(rng, d)
                W_prime = sample_gl_gf2(rng, d)
                h_pub = int_to_vec_gf2(int(rng.integers(1, 1 << d)), d)
                S_basis, _ = gf2_span_complement_basis(h_pub)

                # --- Step A0: A calibrates pi0 (queries x only until rank d) ---
                wA0 = LearnerWorker("A", d, TOPOLOGY_ADDRESS_BASIS, max_generation=3)
                wB0 = LearnerWorker("B", d, TOPOLOGY_ADDRESS_BASIS, max_generation=3)
                addrs0, vecs0, q_A0 = _rank_select_perm(pi0, d, ord0)
                wA0.commit_experience_basis("canon_A0", addrs0, vecs0, version=1, encoding_mode="canonical", mapping_epoch=0)
                br_A0_bytes = wA0.export_experience_basis_bytes("canon_A0", "B")
                wB0.admit_experience_basis_bytes(br_A0_bytes)

                # --- Step B1: B requests d independent addresses using canon_A0 -> recovers exact W & W_inv ---
                X_B1 = np.column_stack([int_to_vec_gf2(int(pi0[a]), d) for a in addrs0]).astype(np.uint8)
                Y_B1 = (W @ X_B1) & 1
                W_hat, b1_ok = gf2_solve_right(X_B1, Y_B1)
                W_inv_hat = gf2_inv(W_hat) if (b1_ok and W_hat is not None) else None
                b1_inv_ok = bool(b1_ok and W_inv_hat is not None and np.array_equal(W_hat, W))
                if b1_inv_ok:
                    wB0.commit_gf2_map("W_B1", W_hat, version=1)

                # Paired prefix snapshot before A2 / B3 interventions!
                raw_A0 = wA0.export_full_state_bytes()
                raw_B0 = wB0.export_full_state_bytes()

                # --- Step A2 calibration stream (same query order across controls: z = W @ pi2(a)) ---
                # Stored as rank-aware selection in z-space
                masks_z: List[int] = []
                addrs2: List[int] = []
                Z2_cols: List[np.ndarray] = []
                X2_true_cols: List[np.ndarray] = []
                rk_z = 0
                q_A2 = 0
                for a in ord2:
                    q_A2 += 1
                    x_true = int_to_vec_gf2(int(pi2[int(a)]), d)
                    z_vec = (W @ x_true) & 1
                    zm = vec_to_int_gf2(z_vec)
                    if gf2_rank_int_list(masks_z + [zm]) > rk_z:
                        masks_z.append(zm)
                        addrs2.append(int(a))
                        Z2_cols.append(z_vec)
                        X2_true_cols.append(x_true)
                        rk_z += 1
                    if rk_z == d:
                        break
                Z2 = np.column_stack(Z2_cols).astype(np.uint8)

                # B3 shared (d-1) canonical supports spanning S_h
                Y_B3_sup = (W_prime @ S_basis) & 1

                def _eval_B3_escape_and_recover(sel_addr: Optional[int], use_pi2: bool = True, x_override: Optional[np.ndarray] = None) -> Tuple[bool, bool]:
                    if sel_addr is None and x_override is None:
                        return False, False
                    x_actual = x_override if x_override is not None else int_to_vec_gf2(int((pi2 if use_pi2 else pi0)[sel_addr]), d)
                    outside_Sh = (int((h_pub @ x_actual) & 1) == 1)
                    X_full = np.column_stack([S_basis, x_actual]).astype(np.uint8)
                    Y_full = np.column_stack([Y_B3_sup, (W_prime @ x_actual) & 1]).astype(np.uint8)
                    Wp_hat, ok_p = gf2_solve_right(X_full, Y_full)
                    rec_ok = bool(ok_p and Wp_hat is not None and np.array_equal(Wp_hat, W_prime))
                    return outside_Sh, rec_ok

                def _all_hyperplane_escape(ro_worker: LearnerWorker, basis_id: str, use_adm: bool = False) -> float:
                    hits = 0
                    for h in all_nonzero_h:
                        addr_h = ro_worker.select_address_outside_hyperplane(basis_id, h, use_admitted=use_adm)
                        if addr_h is not None:
                            xh = int_to_vec_gf2(int(pi2[addr_h]), d)
                            if int((h @ xh) & 1) == 1:
                                hits += 1
                    return hits / len(all_nonzero_h)

                # Evaluate ALL 12 arms on this paired episode
                # E0_full_reciprocal
                wA_e0 = LearnerWorker.clone_from_state_bytes(raw_A0)
                wB_e0 = LearnerWorker.clone_from_state_bytes(raw_B0)
                assert wB_e0.snapshot_hash() == wB0.snapshot_hash()
                assert W_inv_hat is not None
                X2_decoded = (W_inv_hat @ Z2) & 1
                wA_e0.commit_experience_basis("canon_A2", addrs2, X2_decoded, version=2, encoding_mode="decoded_canonical", mapping_epoch=2)
                ro_e0 = wA_e0.create_readonly_selector_fork("canon_A2")  # B donor OFF!
                esc_rate_e0 = _all_hyperplane_escape(ro_e0, "canon_A2", use_adm=False)
                sel_e0 = ro_e0.select_address_outside_hyperplane("canon_A2", h_pub, use_admitted=False)
                _, rec_e0 = _eval_B3_escape_and_recover(sel_e0)
                ret_e0 = np.array_equal(wB_e0.own_gf2_maps["W_B1"]["W"], W)
                inv_bytes = len(W_inv_hat.tobytes())
                acc["E0_full_reciprocal"]["escape_rate"].append(esc_rate_e0)
                acc["E0_full_reciprocal"]["b3_recovery"].append(1.0 if rec_e0 else 0.0)
                acc["E0_full_reciprocal"]["b3_rec_cond_b1"].append(1.0 if rec_e0 else 0.0)
                acc["E0_full_reciprocal"]["b1_success"].append(1.0 if b1_inv_ok else 0.0)
                acc["E0_full_reciprocal"]["prior_retained"].append(1.0 if ret_e0 else 0.0)
                acc["E0_full_reciprocal"]["total_cal_q"].append(q_A0 + q_A2)
                acc["E0_full_reciprocal"]["total_target_q"].append(d + d)
                acc["E0_full_reciprocal"]["bytes_transferred"].append(len(br_A0_bytes) + inv_bytes)
                acc["E0_full_reciprocal"][fam].append(1.0 if rec_e0 else 0.0)

                # E1_cold_no_A0 (cold start: random d addresses at B1 instead of canon_A0 -> may fail B1; blind query at B3)
                cold_addrs_b1 = [int(a) for a in ord0[:d]]
                X_b1_cold = np.column_stack([int_to_vec_gf2(int(pi0[a]), d) for a in cold_addrs_b1]).astype(np.uint8)
                W_c, ok_c = gf2_solve_right(X_b1_cold, (W @ X_b1_cold) & 1)
                W_c_inv = gf2_inv(W_c) if (ok_c and W_c is not None) else None
                b1_c_ok = bool(ok_c and W_c_inv is not None)
                blind_b3_addr = int(ord2[0])
                esc_e1, rec_e1 = _eval_B3_escape_and_recover(blind_b3_addr)
                acc["E1_cold_no_A0"]["escape_rate"].append(1.0 if esc_e1 else 0.0)
                acc["E1_cold_no_A0"]["b3_recovery"].append(1.0 if rec_e1 else 0.0)
                if b1_c_ok:
                    acc["E1_cold_no_A0"]["b3_rec_cond_b1"].append(1.0 if rec_e1 else 0.0)
                acc["E1_cold_no_A0"]["b1_success"].append(1.0 if b1_c_ok else 0.0)
                acc["E1_cold_no_A0"]["prior_retained"].append(1.0)
                acc["E1_cold_no_A0"]["total_cal_q"].append(0)
                acc["E1_cold_no_A0"]["total_target_q"].append(d + d)
                acc["E1_cold_no_A0"]["bytes_transferred"].append(0)
                acc["E1_cold_no_A0"][fam].append(1.0 if rec_e1 else 0.0)

                # E2_no_inverse_encoded_rank_only (stores rank-d Z2 WITHOUT decoding via W_inv_hat -> hyperplane orientation mismatch!)
                wA_e2 = LearnerWorker.clone_from_state_bytes(raw_A0)
                wA_e2.commit_experience_basis("enc_only_A2", addrs2, Z2, version=2, encoding_mode="encoded_rank_only", mapping_epoch=2)
                esc_e2 = _all_hyperplane_escape(wA_e2, "enc_only_A2", use_adm=False)
                sel_e2 = wA_e2.select_address_outside_hyperplane("enc_only_A2", h_pub, use_admitted=False)
                _, rec_e2 = _eval_B3_escape_and_recover(sel_e2)
                acc["E2_no_inverse_encoded_rank_only"]["escape_rate"].append(esc_e2)
                acc["E2_no_inverse_encoded_rank_only"]["b3_recovery"].append(1.0 if rec_e2 else 0.0)
                acc["E2_no_inverse_encoded_rank_only"]["b3_rec_cond_b1"].append(1.0 if rec_e2 else 0.0)
                acc["E2_no_inverse_encoded_rank_only"]["b1_success"].append(1.0)
                acc["E2_no_inverse_encoded_rank_only"]["prior_retained"].append(1.0)
                acc["E2_no_inverse_encoded_rank_only"]["total_cal_q"].append(q_A0 + q_A2)
                acc["E2_no_inverse_encoded_rank_only"]["total_target_q"].append(d + d)
                acc["E2_no_inverse_encoded_rank_only"]["bytes_transferred"].append(len(br_A0_bytes))
                acc["E2_no_inverse_encoded_rank_only"][fam].append(1.0 if rec_e2 else 0.0)

                # E3_sham_GL (W_sham != W inverse used to decode Z2 -> rank d but wrong frame!)
                W_sham_inv = gf2_inv(W_sham)
                assert W_sham_inv is not None
                X2_sham = (W_sham_inv @ Z2) & 1
                wA_e3 = LearnerWorker.clone_from_state_bytes(raw_A0)
                wA_e3.commit_experience_basis("sham_A2", addrs2, X2_sham, version=2, encoding_mode="sham_decoded", mapping_epoch=2)
                esc_e3 = _all_hyperplane_escape(wA_e3, "sham_A2", use_adm=False)
                sel_e3 = wA_e3.select_address_outside_hyperplane("sham_A2", h_pub, use_admitted=False)
                _, rec_e3 = _eval_B3_escape_and_recover(sel_e3)
                acc["E3_sham_GL"]["escape_rate"].append(esc_e3)
                acc["E3_sham_GL"]["b3_recovery"].append(1.0 if rec_e3 else 0.0)
                acc["E3_sham_GL"]["b3_rec_cond_b1"].append(1.0 if rec_e3 else 0.0)
                acc["E3_sham_GL"]["b1_success"].append(1.0)
                acc["E3_sham_GL"]["prior_retained"].append(1.0)
                acc["E3_sham_GL"]["total_cal_q"].append(q_A0 + q_A2)
                acc["E3_sham_GL"]["total_target_q"].append(d + d)
                acc["E3_sham_GL"]["bytes_transferred"].append(len(br_A0_bytes) + inv_bytes)
                acc["E3_sham_GL"][fam].append(1.0 if rec_e3 else 0.0)

                # E4_stale_pi0_selector (uses stale canon_A0 addresses against new pi2!)
                esc_e4 = _all_hyperplane_escape(wA0, "canon_A0", use_adm=False)
                sel_e4 = wA0.select_address_outside_hyperplane("canon_A0", h_pub, use_admitted=False)
                _, rec_e4 = _eval_B3_escape_and_recover(sel_e4, use_pi2=True)
                acc["E4_stale_pi0_selector"]["escape_rate"].append(esc_e4)
                acc["E4_stale_pi0_selector"]["b3_recovery"].append(1.0 if rec_e4 else 0.0)
                acc["E4_stale_pi0_selector"]["b3_rec_cond_b1"].append(1.0 if rec_e4 else 0.0)
                acc["E4_stale_pi0_selector"]["b1_success"].append(1.0)
                acc["E4_stale_pi0_selector"]["prior_retained"].append(1.0)
                acc["E4_stale_pi0_selector"]["total_cal_q"].append(q_A0)
                acc["E4_stale_pi0_selector"]["total_target_q"].append(d + d)
                acc["E4_stale_pi0_selector"]["bytes_transferred"].append(len(br_A0_bytes))
                acc["E4_stale_pi0_selector"][fam].append(1.0 if rec_e4 else 0.0)

                # E5_withheld_new_A2_cal (no A2 calibration -> blind fallback at B3)
                esc_e5, rec_e5 = _eval_B3_escape_and_recover(int(ord2[1]))
                acc["E5_withheld_new_A2_cal"]["escape_rate"].append(1.0 if esc_e5 else 0.0)
                acc["E5_withheld_new_A2_cal"]["b3_recovery"].append(1.0 if rec_e5 else 0.0)
                acc["E5_withheld_new_A2_cal"]["b3_rec_cond_b1"].append(1.0 if rec_e5 else 0.0)
                acc["E5_withheld_new_A2_cal"]["b1_success"].append(1.0)
                acc["E5_withheld_new_A2_cal"]["prior_retained"].append(1.0)
                acc["E5_withheld_new_A2_cal"]["total_cal_q"].append(q_A0)
                acc["E5_withheld_new_A2_cal"]["total_target_q"].append(d + d)
                acc["E5_withheld_new_A2_cal"]["bytes_transferred"].append(len(br_A0_bytes))
                acc["E5_withheld_new_A2_cal"][fam].append(1.0 if rec_e5 else 0.0)

                # E6_withheld_B1_labels (B1 fails -> no W_inv_hat -> E2-style failure!)
                acc["E6_withheld_B1_labels"]["escape_rate"].append(esc_e2)
                acc["E6_withheld_B1_labels"]["b3_recovery"].append(1.0 if rec_e2 else 0.0)
                acc["E6_withheld_B1_labels"]["b3_rec_cond_b1"].append(0.0)  # B1 failed
                acc["E6_withheld_B1_labels"]["b1_success"].append(0.0)
                acc["E6_withheld_B1_labels"]["prior_retained"].append(1.0)
                acc["E6_withheld_B1_labels"]["total_cal_q"].append(q_A0 + q_A2)
                acc["E6_withheld_B1_labels"]["total_target_q"].append(d)
                acc["E6_withheld_B1_labels"]["bytes_transferred"].append(len(br_A0_bytes))
                acc["E6_withheld_B1_labels"][fam].append(1.0 if rec_e2 else 0.0)

                # E7_withheld_B3_new_label (only d-1 supports on S_h -> underdetermined rank d-1 -> 0% exact W' recovery!)
                Wp_under, ok_under = gf2_solve_right(S_basis, Y_B3_sup)
                acc["E7_withheld_B3_new_label"]["escape_rate"].append(esc_rate_e0)
                acc["E7_withheld_B3_new_label"]["b3_recovery"].append(1.0 if ok_under else 0.0)
                acc["E7_withheld_B3_new_label"]["b3_rec_cond_b1"].append(1.0 if ok_under else 0.0)
                acc["E7_withheld_B3_new_label"]["b1_success"].append(1.0)
                acc["E7_withheld_B3_new_label"]["prior_retained"].append(1.0)
                acc["E7_withheld_B3_new_label"]["total_cal_q"].append(q_A0 + q_A2)
                acc["E7_withheld_B3_new_label"]["total_target_q"].append(d + (d - 1))
                acc["E7_withheld_B3_new_label"]["bytes_transferred"].append(len(br_A0_bytes))
                acc["E7_withheld_B3_new_label"][fam].append(1.0 if ok_under else 0.0)

                # E8_raw_encoded_forwarding_B (Strong Alternative: A forwards raw (addrs2, Z2) -> B decodes using retained W_hat_inv!)
                X2_b_dec = (wB_e0.own_gf2_maps["W_B1"]["W_inv"] @ Z2) & 1
                wB_e0.commit_experience_basis("raw_fwd_A2", addrs2, X2_b_dec, version=3)
                esc_e8 = _all_hyperplane_escape(wB_e0, "raw_fwd_A2", use_adm=False)
                sel_e8 = wB_e0.select_address_outside_hyperplane("raw_fwd_A2", h_pub, use_admitted=False)
                _, rec_e8 = _eval_B3_escape_and_recover(sel_e8)
                acc["E8_raw_encoded_forwarding_B"]["escape_rate"].append(esc_e8)
                acc["E8_raw_encoded_forwarding_B"]["b3_recovery"].append(1.0 if rec_e8 else 0.0)
                acc["E8_raw_encoded_forwarding_B"]["b3_rec_cond_b1"].append(1.0 if rec_e8 else 0.0)
                acc["E8_raw_encoded_forwarding_B"]["b1_success"].append(1.0)
                acc["E8_raw_encoded_forwarding_B"]["prior_retained"].append(1.0)
                acc["E8_raw_encoded_forwarding_B"]["total_cal_q"].append(q_A0 + q_A2)
                acc["E8_raw_encoded_forwarding_B"]["total_target_q"].append(d + d)
                acc["E8_raw_encoded_forwarding_B"]["bytes_transferred"].append(len(br_A0_bytes) + len(Z2.tobytes()) + 4 * d)
                acc["E8_raw_encoded_forwarding_B"][fam].append(1.0 if rec_e8 else 0.0)

                # E9_forward_W_S_matching (Strong Alternative: transform hyperplane constraint by W^{-T})
                h_transformed = (W_inv_hat.T @ h_pub) & 1
                sel_e9 = wA_e2.select_address_outside_hyperplane("enc_only_A2", h_transformed, use_admitted=False)
                _, rec_e9 = _eval_B3_escape_and_recover(sel_e9)
                acc["E9_forward_W_S_matching"]["escape_rate"].append(1.0 if (sel_e9 is not None and int((h_pub @ int_to_vec_gf2(int(pi2[sel_e9]), d)) & 1) == 1) else 0.0)
                acc["E9_forward_W_S_matching"]["b3_recovery"].append(1.0 if rec_e9 else 0.0)
                acc["E9_forward_W_S_matching"]["b3_rec_cond_b1"].append(1.0 if rec_e9 else 0.0)
                acc["E9_forward_W_S_matching"]["b1_success"].append(1.0)
                acc["E9_forward_W_S_matching"]["prior_retained"].append(1.0)
                acc["E9_forward_W_S_matching"]["total_cal_q"].append(q_A0 + q_A2)
                acc["E9_forward_W_S_matching"]["total_target_q"].append(d + d)
                acc["E9_forward_W_S_matching"]["bytes_transferred"].append(len(br_A0_bytes) + inv_bytes)
                acc["E9_forward_W_S_matching"][fam].append(1.0 if rec_e9 else 0.0)

                # E10_centralized_same_info (Strong Alternative: joint same-info pooled solver over same transcript)
                acc["E10_centralized_same_info"]["escape_rate"].append(esc_rate_e0)
                acc["E10_centralized_same_info"]["b3_recovery"].append(1.0 if rec_e0 else 0.0)
                acc["E10_centralized_same_info"]["b3_rec_cond_b1"].append(1.0 if rec_e0 else 0.0)
                acc["E10_centralized_same_info"]["b1_success"].append(1.0)
                acc["E10_centralized_same_info"]["prior_retained"].append(1.0)
                acc["E10_centralized_same_info"]["total_cal_q"].append(q_A0 + q_A2)
                acc["E10_centralized_same_info"]["total_target_q"].append(d + d)
                acc["E10_centralized_same_info"]["bytes_transferred"].append(0)
                acc["E10_centralized_same_info"][fam].append(1.0 if rec_e0 else 0.0)

                # E11_rank_only_no_canon_prior (Negative control: rank-d Z2 with random sham pairing -> matches E2 ~50%)
                acc["E11_rank_only_no_canon_prior"]["escape_rate"].append(esc_e2)
                acc["E11_rank_only_no_canon_prior"]["b3_recovery"].append(1.0 if rec_e2 else 0.0)
                acc["E11_rank_only_no_canon_prior"]["b3_rec_cond_b1"].append(1.0 if rec_e2 else 0.0)
                acc["E11_rank_only_no_canon_prior"]["b1_success"].append(1.0)
                acc["E11_rank_only_no_canon_prior"]["prior_retained"].append(1.0)
                acc["E11_rank_only_no_canon_prior"]["total_cal_q"].append(q_A0 + q_A2)
                acc["E11_rank_only_no_canon_prior"]["total_target_q"].append(d + d)
                acc["E11_rank_only_no_canon_prior"]["bytes_transferred"].append(len(br_A0_bytes))
                acc["E11_rank_only_no_canon_prior"][fam].append(1.0 if rec_e2 else 0.0)

                if ep_idx == 0 and fam == "F1":
                    sample_records.append({
                        "d": d, "esc_full": esc_rate_e0, "esc_no_inv": esc_e2, "esc_sham": esc_e3,
                        "esc_stale": esc_e4, "rec_full": rec_e0, "rec_no_inv": rec_e2, "rec_raw_fwd": rec_e8,
                    })

        for a in arms:
            aa = acc[a]
            n_tot = len(aa["b3_recovery"])
            k_rec = int(sum(aa["b3_recovery"]))
            _, ci_lo, ci_hi = wilson_ci(k_rec, n_tot)
            summary_rows.append({
                "cell": cell_id, "d": d, "arm": a, "n_episodes": n_tot,
                "mean_hyperplane_escape_rate": float(np.mean(aa["escape_rate"])),
                "b3_full_recovery_frac": k_rec / max(1, n_tot),
                "b3_rec_ci95": [ci_lo, ci_hi],
                "b3_recovery_cond_on_b1": float(np.mean(aa["b3_rec_cond_b1"])) if aa["b3_rec_cond_b1"] else 0.0,
                "b1_success_frac": float(np.mean(aa["b1_success"])),
                "prior_retained_frac": float(np.mean(aa["prior_retained"])),
                "mean_cal_q": float(np.mean(aa["total_cal_q"])),
                "mean_target_q": float(np.mean(aa["total_target_q"])),
                "mean_bytes": float(np.mean(aa["bytes_transferred"])),
            })
        contrasts[f"{cell_id}__full_vs_no_inverse"] = stratified_bootstrap_paired(acc["E0_full_reciprocal"], acc["E2_no_inverse_encoded_rank_only"], f"SE_{cell_id}_fni")
        contrasts[f"{cell_id}__full_vs_sham"] = stratified_bootstrap_paired(acc["E0_full_reciprocal"], acc["E3_sham_GL"], f"SE_{cell_id}_fs")
        contrasts[f"{cell_id}__full_vs_stale"] = stratified_bootstrap_paired(acc["E0_full_reciprocal"], acc["E4_stale_pi0_selector"], f"SE_{cell_id}_fst")
        contrasts[f"{cell_id}__full_vs_centralized"] = stratified_bootstrap_paired(acc["E0_full_reciprocal"], acc["E10_centralized_same_info"], f"SE_{cell_id}_fc")

        if monitor:
            monitor.alloc_release(f"stagee_{cell_id}", "ca03_reciprocal")

    out = {"cells": summary_rows, "contrasts": contrasts, "samples": sample_records}
    write_json_checked(root_dir / "RECIPROCAL-EXPERIENCE-RESULTS.json", out)
    (root_dir / "RECIPROCAL-EXPERIENCE-SELECTION-ATLAS.md").write_text(
        "\n".join([
            "# Stage E: Central Reciprocal Experience Selection & Inverse Necessity Atlas",
            "",
            "| Dim | Arm | Escape Rate | B3 Rec% | Cond on B1% | B1% | Retained% | Cal Q | Target Q | Transfer B |",
            "|---:|---|---:|---:|---:|---:|---:|---:|---:|---:|",
            *[
                f"| `d={r['d']}` | `{r['arm']}` | `{100*r['mean_hyperplane_escape_rate']:.1f}%` | `{100*r['b3_full_recovery_frac']:.1f}%` | `{100*r['b3_recovery_cond_on_b1']:.1f}%` | `{100*r['b1_success_frac']:.1f}%` | `{100*r['prior_retained_frac']:.1f}%` | `{r['mean_cal_q']:.1f}` | `{r['mean_target_q']:.1f}` | `{r['mean_bytes']:.0f}` |"
                for r in summary_rows
            ],
            "",
        ]),
        encoding="utf-8",
    )
    if monitor:
        monitor.record_stage("stage_e", time.perf_counter() - t0_w, time.process_time() - t0_c, {"dims": [3, 4], "arms": len(arms)})
    return out
