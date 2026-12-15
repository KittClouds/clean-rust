"""
FPI-00 Stage 0B.2B-III-H1 · Gates 08-12: Same-Checkpoint Adaptive Continuation & Gate 12 Advancement Check.
Evaluates all 8 arms (H00..H07) on BOTH frozen seeds (20261204, 20261205) across Resolving & Redundant
continuations for Pop_K_Canon (216), Pop_G_Coord_Novel (85), and separate Pop_Arb_Rank4_Diagnostic (54).
Includes Gate 09 H0 parity checks, Gate 11 First-Event Anatomy & finite differences,
and 4,000-rep dependence-aware bootstrap contrasts.
"""
from __future__ import annotations

import hashlib
import json
import pickle
import sys
from pathlib import Path
from typing import Any, Dict, List, Optional, Sequence

import numpy as np
import torch

SCRIPT_DIR = Path(__file__).resolve().parent
sys.path.insert(0, str(SCRIPT_DIR))

from h1_core import (  # noqa: E402
    CAMP3_CACHE_DIR,
    EXP_H1_DIR,
    H0_PROB_TOL,
    H1_CACHE_DIR,
    P_MAX_NORM,
    H1Watchdog,
    eval_clean_p_only_query,
    extract_reader_system,
    rowmajor_F_from_R,
    rowmajor_R_from_step,
    run_continuation_trajectory_batch,
    score_h1_boundary,
    vec_row,
)
from fpi_0a3t_env import configure_cpu_process, sample_process_tree_rss_mib  # noqa: E402
from comp_pilot_models import CompositionalPlasticCTM  # noqa: E402


def _cluster_boot(vec_a: np.ndarray, vec_b: Optional[np.ndarray], clusters: Sequence[int], *, n_rep: int = 4000, seed: int = 20263801) -> Dict[str, Any]:
    by_c: Dict[int, List[int]] = {}
    for i, c in enumerate(clusters):
        by_c.setdefault(int(c), []).append(i)
    ckeys = sorted(by_c.keys())
    ca = np.array([np.mean(vec_a[by_c[k]]) for k in ckeys], dtype=np.float64)
    vals = ca if vec_b is None else (ca - np.array([np.mean(vec_b[by_c[k]]) for k in ckeys], dtype=np.float64))
    rng = np.random.default_rng(seed)
    n_c = len(ckeys)
    boots = np.empty(n_rep, dtype=np.float64)
    for r in range(n_rep):
        boots[r] = np.mean(vals[rng.integers(0, n_c, size=n_c)])
    return {
        "n_items": len(clusters),
        "n_clusters": n_c,
        "mean": round(float(np.mean(vals)), 6),
        "ci95_low": round(float(np.percentile(boots, 2.5)), 6),
        "ci95_high": round(float(np.percentile(boots, 97.5)), 6),
    }


def _strip_vecs(d: Dict[str, Any]) -> Dict[str, Any]:
    return {k: v for k, v in d.items() if not k.endswith("_vec")}


def _tsha(x: np.ndarray) -> str:
    return hashlib.sha256(np.ascontiguousarray(x, dtype=np.float32).tobytes()).hexdigest()


def build_randomized_nullspace_batch(
    p_vis: torch.Tensor,  # [N, 256] float64/32
    p_orig: torch.Tensor, # [N, 256]
    reader: Dict[str, Any],
    seed: int = 20263901,
) -> Dict[str, Any]:
    """
    Construct H03 / X03 control:
      p_rnd = p_vis + alpha * (N_R u), where A_R n_rnd == 0 and ||n_rnd||_2 == target_null_norm,
      verified <= P_MAX_NORM = 4.0 and exact H0 reader parity.
    """
    N = int(p_vis.shape[0])
    N_null = reader["N_null"]  # [256, 256]
    A_R = reader["A"]
    p_v64 = p_vis.numpy().astype(np.float64)
    p_o64 = p_orig.numpy().astype(np.float64)
    n_orig = p_o64 @ N_null.T
    target_null_norm = np.linalg.norm(n_orig, axis=-1)

    rng = np.random.default_rng(seed)
    U = rng.normal(size=(N, 256))
    U_null = U @ N_null.T
    u_norms = np.linalg.norm(U_null, axis=-1, keepdims=True)
    scales = target_null_norm[:, None] / np.maximum(u_norms, 1e-12)
    n_rnd = U_null * scales
    # Zero any degenerate near-zero target null
    n_rnd[target_null_norm < 1e-12] = 0.0
    p_rnd = p_v64 + n_rnd
    # Verify constraints strictly
    leak_max = float(np.max(np.abs(n_rnd @ A_R.T)))
    norm_match_max_err = float(np.max(np.abs(np.linalg.norm(n_rnd, axis=-1) - target_null_norm)))
    total_norm_max = float(np.max(np.linalg.norm(p_rnd, axis=-1)))
    assert leak_max < 1e-11 and norm_match_max_err < 1e-11 and total_norm_max <= P_MAX_NORM + 1e-5
    return {
        "P_tensor": torch.from_numpy(p_rnd.astype(np.float32)).view(N, 16, 16),
        "leak_max_norm": leak_max,
        "null_norm_match_max_err": norm_match_max_err,
        "total_norm_max": total_norm_max,
        "payload_sha256": _tsha(p_rnd),
    }


def _clean_init(core_width: int, N: int, P_ctx0: torch.Tensor) -> Dict[str, torch.Tensor]:
    P_blk = torch.zeros(N, 2, 16, 16, dtype=torch.float32)
    P_blk[:, 0] = P_ctx0.to(dtype=torch.float32)
    return {
        "h": torch.zeros(N, core_width, dtype=torch.float32),
        "M_payload": torch.zeros(N, 8, 8, dtype=torch.float32),
        "M_meta": torch.full((N, 8, 4), -1.0, dtype=torch.float32),
        "P_blocks": P_blk,
    }


def main() -> None:
    configure_cpu_process(threads=2)
    base_rss = sample_process_tree_rss_mib()["total_rss_mib"]
    with open(H1_CACHE_DIR / "pops_h1_cache.pkl", "rb") as fh:
        pc = pickle.load(fh)
    with open(CAMP3_CACHE_DIR / "preflight_cache.pkl", "rb") as fh:
        pre = pickle.load(fh)
    prior_cpu = float(pc["pop_lock"]["watchdog_phase"]["cum_cpu_s"])
    wd = H1Watchdog(base_rss_mib=base_rss, prior_cpu_s=prior_cpu, poll_interval_s=0.25)
    wd.start_phase("Gates08_12_SameCheckpoint_Continuation")

    pop_K = pc["pop_K"]
    pop_G = pc["pop_G"]
    pop_arb = pc["pop_arb"]

    mods: Dict[str, CompositionalPlasticCTM] = {}
    readers: Dict[str, Any] = {}
    for sd in ("20261204", "20261205"):
        fk = f"K_M11_s{sd}_u300"
        m = CompositionalPlasticCTM("M11", seed=int(sd))
        m.load_state_dict(torch.load(pre["principal_ckpts"][fk]["path"], map_location="cpu", weights_only=True))
        m.eval()
        mods[sd] = m
        readers[sd] = extract_reader_system(m)

    h0_integrity_receipts: Dict[str, Any] = {}
    same_ckpt_results: Dict[str, Any] = {}
    raw_same_cache: Dict[str, Any] = {}
    trajectories_compact: List[Dict[str, Any]] = []
    gate12_pass_all_principal = True

    for sd in ("20261204", "20261205"):
        mod = mods[sd]
        rd = readers[sd]
        P_row_t = torch.from_numpy(rd["P_row_proj"]).to(dtype=torch.float64)
        N_null_t = torch.from_numpy(rd["N_null"]).to(dtype=torch.float64)

        h0_integrity_receipts[sd] = {}
        same_ckpt_results[sd] = {}
        raw_same_cache[sd] = {}

        for cname, eps_list, is_principal in (
            ("Pop_K_Canon_216", pop_K, True),
            ("Pop_G_Coord_85", pop_G, True),
            ("Pop_Arb_Rank4_54", pop_arb, False),
        ):
            N = len(eps_list)
            qx_t = torch.from_numpy(np.array([e["qry_pts"] for e in eps_list], dtype=np.int64))
            pre_seq = [e["prefix_xy"] for e in eps_list]
            res_seq = [e["res_suffix_xy"] for e in eps_list]
            red_seq = [e["red_suffix_xy"] for e in eps_list]
            r_idxs = [int(e["rule_idx"]) for e in eps_list]
            orig_r_idxs = [int(e["orig_rule_idx"]) for e in eps_list]

            # Step 1: Run prefix (t=0..4) from contracted empty reset
            pre_run = run_continuation_trajectory_batch(mod, pre_seq, qx_t, rd, init_state=None, capture_step_tensors=False)
            native_pref_state = pre_run["final_state"]
            P_pref = native_pref_state["P_blocks"][:, 0].clone()  # [N, 16, 16]
            p_pref_flat = P_pref.reshape(N, 256).to(dtype=torch.float64)
            p_vis_flat = p_pref_flat @ P_row_t.T
            P_vis = p_vis_flat.to(dtype=torch.float32).view(N, 16, 16)
            rnd_info = build_randomized_nullspace_batch(p_vis_flat, p_pref_flat, rd, seed=20263901 + int(sd[-2:]))
            P_rnd = rnd_info["P_tensor"]
            P_empty = torch.zeros_like(P_pref)

            # Verify Gate 09 Clean State Reset & Exact H0 Equivalence (H01 vs H02 vs H03)
            _, om_1, qp_1 = eval_clean_p_only_query(mod, P_pref, qx_t)
            _, om_2, qp_2 = eval_clean_p_only_query(mod, P_vis, qx_t)
            _, om_3, qp_3 = eval_clean_p_only_query(mod, P_rnd, qx_t)
            h0_diff_12 = float(torch.max(torch.abs(qp_1 - qp_2)).item())
            h0_diff_13 = float(torch.max(torch.abs(qp_1 - qp_3)).item())
            assert h0_diff_12 <= H0_PROB_TOL and h0_diff_13 <= H0_PROB_TOL, f"H0 equivalence failed: {h0_diff_12}, {h0_diff_13}"

            h0_integrity_receipts[sd][cname] = {
                "n_episodes": N,
                "H01_prefix_P_norm_mean": round(float(torch.linalg.norm(p_pref_flat, dim=-1).mean().item()), 6),
                "H02_vis_P_norm_mean": round(float(torch.linalg.norm(p_vis_flat, dim=-1).mean().item()), 6),
                "H03_rnd_null_leak_max": rnd_info["leak_max_norm"],
                "H03_rnd_null_norm_match_err": rnd_info["null_norm_match_max_err"],
                "H01_vs_H02_H0_max_prob_diff": h0_diff_12,
                "H01_vs_H03_H0_max_prob_diff": h0_diff_13,
                "H0_equivalence_verified": True,
                "prefix_P_sha256": _tsha(P_pref.numpy()),
                "vis_P_sha256": _tsha(P_vis.numpy()),
                "rnd_P_sha256": rnd_info["payload_sha256"],
            }

            # Run matched Resolving & Redundant across H00..H07
            arm_inits = {
                "H00_Intact_Native": (native_pref_state, False, False),
                "H01_Clean_Own_P": (_clean_init(64, N, P_pref), False, False),
                "H02_Visible_Only": (_clean_init(64, N, P_vis), False, False),
                "H03_Vis_Plus_Rnd_Null": (_clean_init(64, N, P_rnd), False, False),
                "H04_Empty_Suffix_Only": (_clean_init(64, N, P_empty), False, False),
                "H06_Frozen_Own_P": (_clean_init(64, N, P_pref), False, True),
                "H07_Withheld_FB": (_clean_init(64, N, P_pref), True, False),
            }

            branch_results: Dict[str, Any] = {}
            branch_raw: Dict[str, Any] = {}
            for br_name, suff_seq, ex_key in (
                ("Resolving", res_seq, ("res_steps" if not cname.startswith("Pop_Arb") else None)),
                ("Redundant", red_seq, ("red_steps" if not cname.startswith("Pop_Arb") else None)),
            ):
                br_arms: Dict[str, Any] = {}
                br_raw_arms: Dict[str, Any] = {}
                ref_h0_for_branch = None

                # Run H00..H04, H06, H07 on suffix
                for aname, (st_init, w_fb, frz_p) in arm_inits.items():
                    cap = (br_name == "Resolving") and (aname in ("H01_Clean_Own_P", "H02_Visible_Only", "H03_Vis_Plus_Rnd_Null")) and (cname != "Pop_Arb_Rank4_54")
                    tr_run = run_continuation_trajectory_batch(
                        mod, suff_seq, qx_t, rd, init_state=st_init, withhold_labels=w_fb, freeze_P=frz_p, capture_step_tensors=cap
                    )
                    if aname == "H01_Clean_Own_P":
                        ref_h0_for_branch = tr_run["boundaries"][0]["qry_probs"]
                    b_scores = {}
                    for bi_step, bd in enumerate(tr_run["boundaries"]):
                        ex_k = ("H0_prefix" if bi_step == 0 else ex_key)
                        ex_idx = (None if bi_step == 0 else bi_step - 1)
                        sc = score_h1_boundary(
                            bd["qry_probs"], bd["omega_probs"], eps_list,
                            tr_run["boundaries"][0]["qry_probs"],
                            exact_step_key=ex_k, step_idx_in_branch=ex_idx,
                        )
                        b_scores[f"B{bi_step}"] = _strip_vecs(sc)
                        if bi_step == 4:
                            br_raw_arms[aname] = {
                                "B4_probs": bd["qry_probs"],
                                "B0_probs": tr_run["boundaries"][0]["qry_probs"],
                                "B4_omega": bd["omega_probs"],
                                "unr_acc_vec": sc["episode_unr_acc_vec"],
                                "unr_cll_vec": sc["episode_unr_cll_vec"],
                                "det_cll_vec": sc["episode_det_cll_vec"],
                                "P_final": tr_run["final_state"]["P_blocks"][:, 0].numpy(),
                            }
                    br_arms[aname] = {
                        "boundaries": b_scores,
                        "step_telemetry": [{k: v for k, v in s.items() if isinstance(v, (int, float))} for s in tr_run["steps"]],
                        "final_norms": {
                            "p_norm_mean": round(tr_run["boundaries"][-1]["p_norm_mean"], 6),
                            "headroom_mean": round(tr_run["boundaries"][-1]["headroom_mean"], 6),
                            "vis_norm_mean": round(tr_run["boundaries"][-1]["vis_norm_mean"], 6),
                            "null_norm_mean": round(tr_run["boundaries"][-1]["null_norm_mean"], 6),
                        },
                    }
                    if cap:
                        br_raw_arms[aname + "_step0"] = tr_run["steps"][0]

                # H05_Full_History_Replay: run complete prefix + suffix (8 steps) from fresh None state
                full_seq = [p + s for p, s in zip(pre_seq, suff_seq)]
                h05_run = run_continuation_trajectory_batch(mod, full_seq, qx_t, rd, init_state=None)
                # Verify deterministic parity with H00!
                h05_vs_h00_diff = float(np.max(np.abs(h05_run["boundaries"][-1]["qry_probs"] - br_raw_arms["H00_Intact_Native"]["B4_probs"])))
                assert h05_vs_h00_diff <= 1e-6, f"H05 full replay diverged from H00: {h05_vs_h00_diff}"
                sc_h05_0 = score_h1_boundary(h05_run["boundaries"][4]["qry_probs"], h05_run["boundaries"][4]["omega_probs"], eps_list, h05_run["boundaries"][4]["qry_probs"], exact_step_key=("H0_prefix" if not cname.startswith("Pop_Arb") else None))
                sc_h05_4 = score_h1_boundary(h05_run["boundaries"][8]["qry_probs"], h05_run["boundaries"][8]["omega_probs"], eps_list, h05_run["boundaries"][4]["qry_probs"], exact_step_key=ex_key, step_idx_in_branch=3)
                br_arms["H05_Full_History_Replay"] = {
                    "B0": _strip_vecs(sc_h05_0),
                    "B4": _strip_vecs(sc_h05_4),
                    "max_prob_diff_vs_H00": h05_vs_h00_diff,
                }
                br_raw_arms["H05_Full_History_Replay"] = {
                    "B4_probs": h05_run["boundaries"][8]["qry_probs"],
                    "unr_acc_vec": sc_h05_4["episode_unr_acc_vec"],
                    "unr_cll_vec": sc_h05_4["episode_unr_cll_vec"],
                    "det_cll_vec": sc_h05_4["episode_det_cll_vec"],
                }

                # Gate 18 Bootstraps & Gate 12 Screens (principal cohorts & Resolving branch)
                boots = {}
                for cname_b, a1, a2, key_v in (
                    ("H01_vs_H06_unr_acc", "H01_Clean_Own_P", "H06_Frozen_Own_P", "unr_acc_vec"),
                    ("H01_vs_H06_unr_cll", "H01_Clean_Own_P", "H06_Frozen_Own_P", "unr_cll_vec"),
                    ("H01_vs_H04_unr_acc", "H01_Clean_Own_P", "H04_Empty_Suffix_Only", "unr_acc_vec"),
                    ("H01_vs_H04_unr_cll", "H01_Clean_Own_P", "H04_Empty_Suffix_Only", "unr_cll_vec"),
                    ("H01_vs_H02_unr_acc", "H01_Clean_Own_P", "H02_Visible_Only", "unr_acc_vec"),
                    ("H01_vs_H02_unr_cll", "H01_Clean_Own_P", "H02_Visible_Only", "unr_cll_vec"),
                    ("H01_vs_H03_unr_acc", "H01_Clean_Own_P", "H03_Vis_Plus_Rnd_Null", "unr_acc_vec"),
                    ("H01_vs_H03_unr_cll", "H01_Clean_Own_P", "H03_Vis_Plus_Rnd_Null", "unr_cll_vec"),
                    ("H00_vs_H06_unr_acc", "H00_Intact_Native", "H06_Frozen_Own_P", "unr_acc_vec"),
                    ("H00_vs_H01_unr_acc", "H00_Intact_Native", "H01_Clean_Own_P", "unr_acc_vec"),
                ):
                    boots[cname_b] = _cluster_boot(br_raw_arms[a1][key_v], br_raw_arms[a2][key_v], r_idxs)
                    if is_principal and cname == "Pop_G_Coord_85":
                        boots[cname_b + "_orig_rule_clust"] = _cluster_boot(br_raw_arms[a1][key_v], br_raw_arms[a2][key_v], orig_r_idxs)

                # Gate 11 First-Event Anatomy on Resolving branch (`H01` vs `H02` vs `H03`)
                first_event_anatomy = {}
                if br_name == "Resolving" and cname != "Pop_Arb_Rank4_54":
                    s1 = br_raw_arms["H01_Clean_Own_P_step0"]
                    s2 = br_raw_arms["H02_Visible_Only_step0"]
                    s3 = br_raw_arms["H03_Vis_Plus_Rnd_Null_step0"]
                    # Forced common-transition (fixed H01 z, e, alpha) vs actual closed-loop reader displacement!
                    A_mat = rd["A"]
                    c_vec = rd["c"]
                    forced_disp_12 = []
                    closed_disp_12 = []
                    closed_disp_13 = []
                    for i_ep in range(N):
                        R_t, d_t = rowmajor_R_from_step(s1["z"][i_ep], float(s1["alpha"][i_ep]))
                        F_t = rowmajor_F_from_R(R_t)
                        dn12 = vec_row(s1["P_before"][i_ep] - s2["P_before"][i_ep])
                        forced_r_diff = np.linalg.norm(A_mat @ (F_t @ dn12))
                        forced_disp_12.append(float(forced_r_diff))
                        r_cl_1 = A_mat @ vec_row(s1["P_after"][i_ep]) + c_vec
                        r_cl_2 = A_mat @ vec_row(s2["P_after"][i_ep]) + c_vec
                        r_cl_3 = A_mat @ vec_row(s3["P_after"][i_ep]) + c_vec
                        closed_disp_12.append(float(np.linalg.norm(r_cl_1 - r_cl_2)))
                        closed_disp_13.append(float(np.linalg.norm(r_cl_1 - r_cl_3)))

                    # Local closed-loop directional finite difference at t=0 (eps=1e-3 along random null dir) on 16 eps
                    fd_diffs = []
                    eps_fd = 1e-3
                    rng_fd = np.random.default_rng(20264111)
                    u_dir = rd["N_null"] @ rng_fd.normal(size=256)
                    u_dir = u_dir / np.linalg.norm(u_dir)
                    P_pert = torch.from_numpy((p_pref_flat[:16].numpy() + eps_fd * u_dir[None, :]).astype(np.float32)).view(16, 16, 16)
                    pert_run = run_continuation_trajectory_batch(mod, [seq[:1] for seq in suff_seq[:16]], qx_t[:16], rd, init_state=_clean_init(64, 16, P_pert), capture_step_tensors=False)
                    base_c1 = np.array([A_mat @ vec_row(s1["P_after"][i]) + c_vec for i in range(16)])
                    pert_c1 = pert_run["boundaries"][1]["contrast_10"]
                    sens_norms = np.linalg.norm((pert_c1 - base_c1) / eps_fd, axis=-1)

                    first_event_anatomy = {
                        "z_src_diff_H01_vs_H02_mean": round(float(np.mean(np.linalg.norm(s1["z"] - s2["z"], axis=-1))), 6),
                        "e_post_diff_H01_vs_H02_mean": round(float(np.mean(np.linalg.norm(s1["e_post"] - s2["e_post"], axis=-1))), 6),
                        "alpha_diff_H01_vs_H02_mean": round(float(np.mean(np.abs(s1["alpha"] - s2["alpha"]))), 6),
                        "p_src_tv_H01_vs_H02_mean": round(float(np.mean(0.5 * np.sum(np.abs(s1["p_src"] - s2["p_src"]), axis=-1))), 6),
                        "forced_fixed_transition_reader_disp_H01_vs_H02_mean": round(float(np.mean(forced_disp_12)), 6),
                        "closed_loop_actual_reader_disp_H01_vs_H02_mean": round(float(np.mean(closed_disp_12)), 6),
                        "closed_loop_actual_reader_disp_H01_vs_H03_mean": round(float(np.mean(closed_disp_13)), 6),
                        "local_closed_loop_fd_sensitivity_mean_16": round(float(np.mean(sens_norms)), 6),
                        "local_closed_loop_fd_sensitivity_max_16": round(float(np.max(sens_norms)), 6),
                    }

                # Log compact trajectory summary to JSONL list
                if cname == "Pop_K_Canon_216" or cname == "Pop_G_Coord_85":
                    for aname_s in ("H00_Intact_Native", "H01_Clean_Own_P", "H02_Visible_Only", "H03_Vis_Plus_Rnd_Null", "H04_Empty_Suffix_Only", "H06_Frozen_Own_P"):
                        trajectories_compact.append({
                            "scope": "same_checkpoint",
                            "seed": sd,
                            "cohort": cname,
                            "branch": br_name,
                            "arm": aname_s,
                            "B0_unr_acc": br_arms[aname_s]["boundaries"]["B0"]["initially_unresolved_8q"]["acc"],
                            "B1_unr_acc": br_arms[aname_s]["boundaries"]["B1"]["initially_unresolved_8q"]["acc"],
                            "B4_unr_acc": br_arms[aname_s]["boundaries"]["B4"]["initially_unresolved_8q"]["acc"],
                            "B4_det_acc": br_arms[aname_s]["boundaries"]["B4"]["initially_determined_8q"]["acc"],
                            "B4_det_cll_delta": br_arms[aname_s]["boundaries"]["B4"]["initially_determined_8q"]["cll_delta_vs_H0"],
                        })

                branch_results[br_name] = {
                    "arms": br_arms,
                    "bootstraps": boots,
                    "first_event_anatomy_t0": first_event_anatomy,
                }
                branch_raw[br_name] = br_raw_arms

            # Gate 12 Advancement Check on Resolving branch
            res_arms = branch_results["Resolving"]["arms"]
            h01_b0 = res_arms["H01_Clean_Own_P"]["boundaries"]["B0"]
            h01_b4 = res_arms["H01_Clean_Own_P"]["boundaries"]["B4"]
            h06_b4 = res_arms["H06_Frozen_Own_P"]["boundaries"]["B4"]
            h04_b4 = res_arms["H04_Empty_Suffix_Only"]["boundaries"]["B4"]
            h00_b0 = res_arms["H00_Intact_Native"]["boundaries"]["B0"]
            h00_b4 = res_arms["H00_Intact_Native"]["boundaries"]["B4"]

            d_acc_h06 = round(h01_b4["initially_unresolved_8q"]["acc"] - h06_b4["initially_unresolved_8q"]["acc"], 6)
            d_cll_h06 = round(h06_b4["initially_unresolved_8q"]["cll"] - h01_b4["initially_unresolved_8q"]["cll"], 6)  # positive = H01 lower loss
            d_acc_h04 = round(h01_b4["initially_unresolved_8q"]["acc"] - h04_b4["initially_unresolved_8q"]["acc"], 6)
            d_cll_h04 = round(h04_b4["initially_unresolved_8q"]["cll"] - h01_b4["initially_unresolved_8q"]["cll"], 6)
            det_deter_cll = round(h01_b4["initially_determined_8q"]["cll"] - h01_b0["initially_determined_8q"]["cll"], 6)

            g12_screen = {
                "H01_minus_H06_unr_acc": d_acc_h06,
                "H01_cll_gain_vs_H06": d_cll_h06,
                "H01_minus_H04_unr_acc": d_acc_h04,
                "H01_cll_gain_vs_H04": d_cll_h04,
                "H01_det_cll_deterioration": det_deter_cll,
                "H00_native_gain_vs_H0": round(h00_b4["initially_unresolved_8q"]["acc"] - h00_b0["initially_unresolved_8q"]["acc"], 6),
                "pass_ADVANCE": bool(d_acc_h06 >= 0.05 and d_cll_h06 >= 0.02 and d_acc_h04 >= 0.05 and d_cll_h04 >= 0.02 and det_deter_cll <= 0.05),
            }
            if is_principal and not g12_screen["pass_ADVANCE"]:
                gate12_pass_all_principal = False

            same_ckpt_results[sd][cname] = {
                "branches": branch_results,
                "gate12_advancement_screen": g12_screen,
            }
            raw_same_cache[sd][cname] = {
                "P_pref": P_pref.numpy(),
                "P_vis": P_vis.numpy(),
                "P_rnd": P_rnd.numpy(),
                "branches": branch_raw,
            }

    end_wd = wd.stop_phase("Gates08_12_SameCheckpoint_Continuation")
    gate12_disposition = "ADVANCE" if gate12_pass_all_principal else "HOLD_AT_GATE12_NON_ADVANCEMENT"

    with open(EXP_H1_DIR / "H0-EQUIVALENCE-AND-PAYLOAD-INTEGRITY.json", "w", encoding="utf-8") as fh:
        json.dump({"run_id": "FPI-00-0B2BIII-H1-CONTINUATION-V01", "same_checkpoint_h0": h0_integrity_receipts}, fh, indent=2)

    out_same = {
        "run_id": "FPI-00-0B2BIII-H1-CONTINUATION-V01",
        "gate12_disposition": gate12_disposition,
        "results": same_ckpt_results,
        "watchdog_phase": end_wd,
    }
    with open(EXP_H1_DIR / "SAME-CHECKPOINT-CONTINUATION-RESULTS.json", "w", encoding="utf-8") as fh:
        json.dump(out_same, fh, indent=2)
    with open(H1_CACHE_DIR / "same_ckpt_cache.pkl", "wb") as fh:
        pickle.dump({"raw_same_cache": raw_same_cache, "same_ckpt_results": out_same, "trajectories_compact": trajectories_compact}, fh)

    print("GATES 08-12 DONE:", json.dumps({
        "gate12_disposition": gate12_disposition,
        "cum_cpu_s": end_wd["cum_cpu_s"],
        "screens": {
            f"{sd}/{cn}": same_ckpt_results[sd][cn]["gate12_advancement_screen"]
            for sd in ("20261204", "20261205") for cn in ("Pop_K_Canon_216", "Pop_G_Coord_85")
        },
    }, indent=2))


if __name__ == "__main__":
    main()
