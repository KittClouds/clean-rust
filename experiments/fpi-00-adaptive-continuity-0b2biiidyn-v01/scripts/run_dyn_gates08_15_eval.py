"""
FPI-00 Stage 0B.2B-III-DYN · Gates 08-15:
  Bidirectional Cross-Seed Adaptive Continuation Evaluation (`20261204 <-> 20261205`)
  across `Pop_K_Canon_216` and `Pop_G_Coord_85` (Resolving & Redundant), full 14-arm roster
  `D00..D13` + Frozen/Withheld + `Gamma0` min-norm sensitivity + Exact GF(3) benchmark.

  Includes:
    - Exact H0 parity audit (`<= 1e-6`) across D01, D02, D04, D05, D06, D07, D08 on joint admitted items
    - Norm-matched randomized nullspace D07 matched to D05_Dual_Core's exact nullspace norm
    - Norm rejections (never clipping infeasible ||p_0|| > 4.0) + FP32 boundary audit + runtime clip tracking
    - First-event (step t=0) causal & mechanistic localization (`Pz`, `W_{R,P} Pz`, `h_1`, `p_src`, `e_post`, `alpha`, `dP`, `B1`)
    - Raw episode means AND 4,000-rep crossed rule-cluster bootstrap 95% CIs (`orig_rule_idx` & `rule_idx`)

Outputs:
  - DYN_CACHE_DIR / gates08_15_cache.pkl
  - EXP_DYN_DIR / H0-PARITY-AND-PAYLOAD-INTEGRITY.json
  - EXP_DYN_DIR / DYNAMICAL-BRIDGE-MATCHED-RESULTS.json
  - EXP_DYN_DIR / STEPWISE-CONTINUATION-TRAJECTORIES.jsonl
"""
from __future__ import annotations

import json
import pickle
import sys
from pathlib import Path
from typing import Any, Dict, List

import dyn_core  # noqa: F401 - MUST precede numpy/torch!
import numpy as np
import torch

SCRIPT_DIR = Path(__file__).resolve().parent
sys.path.insert(0, str(SCRIPT_DIR))

from dyn_core import (  # noqa: E402
    CAMP3_CACHE_DIR,
    DYN_CACHE_DIR,
    EXP_DYN_DIR,
    H0_PROB_TOL,
    H1_CACHE_DIR,
    P_MAX_NORM,
    DynWatchdog,
    eval_clean_p_only_query,
    extract_reader_system,
    run_continuation_trajectory_batch,
    score_h1_boundary,
)
from run_dyn_gates06_07_qualify import _first_step_hidden_probe, compile_dual_arm_batch  # noqa: E402
from comp_pilot_models import CompositionalPlasticCTM  # noqa: E402
from fpi_0a3t_env import configure_cpu_process, process_cpu_seconds, sample_process_tree_rss_mib  # noqa: E402
from h1_core import exact_gf3_public_posterior  # noqa: E402
from run_h1_gates08_12_same_host import (  # noqa: E402
    _clean_init,
    _cluster_boot,
    _strip_vecs,
    _tsha,
    build_randomized_nullspace_batch,
)


def _deranged_sham_indices(orig_rules: List[int]) -> List[int]:
    """Deterministic sham permutation mapping every episode to an episode with a DIFFERENT orig_rule_idx."""
    N = len(orig_rules)
    perm = list(range(N))
    for i in range(N):
        j = (i + 1) % N
        while orig_rules[j] == orig_rules[i]:
            j = (j + 1) % N
            if j == i:
                break
        perm[i] = j
    return perm


def main() -> None:
    configure_cpu_process(threads=2)
    base_rss = sample_process_tree_rss_mib()["total_rss_mib"]
    with open(DYN_CACHE_DIR / "gates01_05_cache.pkl", "rb") as fh:
        g05c = pickle.load(fh)
    q07 = json.loads((DYN_CACHE_DIR / "gates06_07_qualify.json").read_text(encoding="utf-8"))
    with open(CAMP3_CACHE_DIR / "preflight_cache.pkl", "rb") as fh:
        pre = pickle.load(fh)
    with open(H1_CACHE_DIR / "pops_h1_cache.pkl", "rb") as fh:
        h1_pc = pickle.load(fh)
    with open(H1_CACHE_DIR / "same_ckpt_cache.pkl", "rb") as fh:
        sc = pickle.load(fh)

    prior_cpu = float(q07["watchdog_phase"]["max_cum_cpu_s"])
    wd = DynWatchdog(base_rss_mib=base_rss, prior_cpu_s=prior_cpu, poll_interval_s=0.25)
    wd.start_phase("Gates08_15_CrossSeed_Dual_Eval")

    mods: Dict[str, CompositionalPlasticCTM] = {}
    readers: Dict[str, Any] = {}
    for sd in ("20261204", "20261205"):
        m = CompositionalPlasticCTM("M11", seed=int(sd))
        m.load_state_dict(torch.load(pre["principal_ckpts"][f"K_M11_s{sd}_u300"]["path"], map_location="cpu", weights_only=True))
        m.eval()
        mods[sd] = m
        readers[sd] = extract_reader_system(m)

    pop_K = h1_pc["pop_K"]
    pop_G = h1_pc["pop_G"]
    raw_same = sc["raw_same_cache"]
    same_res = sc["same_ckpt_results"]["results"]

    # Gate 15 Exact Incremental GF(3) Reference on Pop_K (216) & Pop_G (85)
    gf3_ref: Dict[str, Any] = {}
    for cname, eps_list in (("Pop_K_Canon_216", pop_K), ("Pop_G_Coord_85", pop_G)):
        c0 = process_cpu_seconds()
        unr_res, det_res, unr_red = [], [], []
        for e in eps_list:
            q_pts = np.array(e["qry_pts"], dtype=np.int64)
            q_y = np.array(e["qry_tgts"], dtype=np.int64)
            pr = exact_gf3_public_posterior(e["prefix_xy"] + e["res_suffix_xy"], q_pts)
            pd = exact_gf3_public_posterior(e["prefix_xy"] + e["red_suffix_xy"], q_pts)
            det_res.append(np.mean(np.argmax(pr["probs"][:8], axis=-1) == q_y[:8]))
            unr_res.append(np.mean(np.argmax(pr["probs"][8:], axis=-1) == q_y[8:]))
            unr_red.append(np.mean(np.max(pd["probs"][8:], axis=-1)))
        c1 = process_cpu_seconds()
        gf3_ref[cname] = {
            "n_episodes": len(eps_list),
            "resolving_det_acc": round(float(np.mean(det_res)), 6),
            "resolving_unr_acc": round(float(np.mean(unr_res)), 6),
            "resolving_regret_kl": 0.0,
            "redundant_expected_chance_bayes_acc": round(float(np.mean(unr_red)), 6),
            "redundant_regret_kl": 0.0,
            "cpu_seconds": round(max(0.0, c1 - c0), 6),
        }

    h0_integrity: Dict[str, Any] = {}
    matched_results: Dict[str, Any] = {}
    raw_eval_cache: Dict[str, Any] = {}
    traj_jsonl_rows: List[str] = []

    for sd_D, sd_R in (("20261204", "20261205"), ("20261205", "20261204")):
        dk = f"{sd_D}_to_{sd_R}"
        cal = g05c["calib_by_dir"][dk]
        rd_D, rd_R = readers[sd_D], readers[sd_R]
        mod_R = mods[sd_R]

        h0_integrity[dk] = {}
        matched_results[dk] = {}
        raw_eval_cache[dk] = {}

        for cname, eps_list in (("Pop_K_Canon_216", pop_K), ("Pop_G_Coord_85", pop_G)):
            N = len(eps_list)
            qx_t = torch.from_numpy(np.array([e["qry_pts"] for e in eps_list], dtype=np.int64))
            pre_seq = [e["prefix_xy"] for e in eps_list]
            res_seq = [e["res_suffix_xy"] for e in eps_list]
            red_seq = [e["red_suffix_xy"] for e in eps_list]
            r_idxs = [int(e["rule_idx"]) for e in eps_list]
            orig_r_idxs = [int(e["orig_rule_idx"]) for e in eps_list]

            P_pref_D = raw_same[sd_D][cname]["P_pref"].astype(np.float64)  # [N, 16, 16]
            P_pref_R = raw_same[sd_R][cname]["P_pref"].astype(np.float32)  # reference D11

            # Compile all algorithmic arms deterministically
            c01 = compile_dual_arm_batch(P_pref_D, rd_D, rd_R, cal, "D01_G09")
            c02 = compile_dual_arm_batch(P_pref_D, rd_D, rd_R, cal, "D02_G10")
            c03 = compile_dual_arm_batch(P_pref_D, rd_D, rd_R, cal, "D03_G05")
            c04 = compile_dual_arm_batch(P_pref_D, rd_D, rd_R, cal, "D04_Dual_Raw")
            c04g0 = compile_dual_arm_batch(P_pref_D, rd_D, rd_R, cal, "D04_Dual_Raw_Gamma0")
            c05 = compile_dual_arm_batch(P_pref_D, rd_D, rd_R, cal, "D05_Dual_Core")
            c05g0 = compile_dual_arm_batch(P_pref_D, rd_D, rd_R, cal, "D05_Dual_Core_Gamma0")
            c06 = compile_dual_arm_batch(P_pref_D, rd_D, rd_R, cal, "D06_Core_Hybrid")
            c08 = compile_dual_arm_batch(P_pref_D, rd_D, rd_R, cal, "D08_Direct_Ridge")

            # D09 Compiled Empty Donor through D05_Dual_Core & D10 Sham Donor through D05_Dual_Core
            c09_single = compile_dual_arm_batch(np.zeros((1, 16, 16), dtype=np.float64), rd_D, rd_R, cal, "D05_Dual_Core")
            P_D09 = np.broadcast_to(c09_single["P"], (N, 16, 16)).copy()
            sham_perm = _deranged_sham_indices(orig_r_idxs)
            c10 = compile_dual_arm_batch(P_pref_D[sham_perm], rd_D, rd_R, cal, "D05_Dual_Core")

            adm = c01["adm_mask"]
            for cx in (c02, c04, c04g0, c05, c05g0, c06, c08):
                assert np.array_equal(cx["adm_mask"], adm)
            adm_idx = np.where(adm)[0]
            rej_idx = np.where(~adm)[0]

            # D07: Exact H0 p_0 + random nullspace matched to D05_Dual_Core's null norm!
            d07_info = build_randomized_nullspace_batch(
                torch.from_numpy(c01["P"].reshape(N, 256)),
                torch.from_numpy(c05["P"].reshape(N, 256)),
                rd_R,
                seed=20266101 + int(sd_R[-2:]) + (0 if cname == "Pop_K_Canon_216" else 100),
            )
            P_D07 = d07_info["P_tensor"].numpy()

            # Verify H0 reader parity across ALL H0-compatible arms on joint admitted subset (`adm_idx`)
            _, _, qp01 = eval_clean_p_only_query(mod_R, torch.from_numpy(c01["P"]), qx_t)
            h0_diffs: Dict[str, float] = {}
            for tag, P_cand in (
                ("D02_G10", c02["P"]),
                ("D04_Dual_Raw", c04["P"]),
                ("D04_Gamma0", c04g0["P"]),
                ("D05_Dual_Core", c05["P"]),
                ("D05_Gamma0", c05g0["P"]),
                ("D06_Core_Hybrid", c06["P"]),
                ("D07_Rnd_Null_D05Norm", P_D07),
                ("D08_Direct_Ridge", c08["P"]),
            ):
                _, _, qpa = eval_clean_p_only_query(mod_R, torch.from_numpy(P_cand), qx_t)
                df = float(torch.max(torch.abs(qpa[adm_idx] - qp01[adm_idx])).item())
                assert df <= H0_PROB_TOL, f"{dk} {cname} {tag} H0 diff={df}"
                h0_diffs[tag] = df

            h0_integrity[dk][cname] = {
                "n_total": N,
                "n_admitted": int(len(adm_idx)),
                "n_rejected_norm_gt_4": int(len(rej_idx)),
                "coverage": round(float(np.mean(adm)), 6),
                "rejected_p0_norms": [round(float(c01["p0_norms"][ii]), 6) for ii in rej_idx],
                "max_h0_prob_diff_vs_D01_joint_admitted": h0_diffs,
                "arm_norm_audit_admitted": {
                    ak: {
                        "mean_norm": round(float(np.mean(cc["p_out_norms"][adm_idx])), 6),
                        "mean_null_norm": round(float(np.mean(cc["n_norms"][adm_idx])), 6),
                        "boundary_hits": cc["boundary_hits"],
                        "fp32_guard_hits": cc["fp32_guard_hits"],
                        "mean_mu_kkt": round(float(np.mean(cc["mu_kkts"][adm_idx])), 6),
                    }
                    for ak, cc in (
                        ("D01_G09", c01),
                        ("D02_G10", c02),
                        ("D04_Dual_Raw", c04),
                        ("D05_Dual_Core", c05),
                        ("D06_Core_Hybrid", c06),
                        ("D08_Direct_Ridge", c08),
                    )
                },
                "D07_rnd_null_leak_max": d07_info["leak_max_norm"],
                "D07_rnd_null_match_err": d07_info["null_norm_match_max_err"],
                "D09_compiled_empty_norm": round(float(c09_single["p_out_norms"][0]), 6),
                "payload_sha256": {
                    "D01": _tsha(c01["P"]),
                    "D02": _tsha(c02["P"]),
                    "D04": _tsha(c04["P"]),
                    "D05": _tsha(c05["P"]),
                    "D06": _tsha(c06["P"]),
                    "D07": d07_info["payload_sha256"],
                    "D08": _tsha(c08["P"]),
                },
            }

            # Full Evaluation Arm Roster (`D00..D11` + Frozen/Withheld + Gamma0 Diagnostics)
            arm_configs = {
                "D00_Empty_Recip": (_clean_init(64, N, torch.zeros(N, 16, 16)), False, False),
                "D01_G09_Reader_Bridge": (_clean_init(64, N, torch.from_numpy(c01["P"])), False, False),
                "D01_Frozen": (_clean_init(64, N, torch.from_numpy(c01["P"])), False, True),
                "D01_Withheld": (_clean_init(64, N, torch.from_numpy(c01["P"])), True, False),
                "D02_G10_Hybrid_Bridge": (_clean_init(64, N, torch.from_numpy(c02["P"])), False, False),
                "D02_Frozen": (_clean_init(64, N, torch.from_numpy(c02["P"])), False, True),
                "D02_Withheld": (_clean_init(64, N, torch.from_numpy(c02["P"])), True, False),
                "D03_G05_Gauge_Bridge": (_clean_init(64, N, torch.from_numpy(c03["P"])), False, False),
                "D04_Dual_Raw_Action": (_clean_init(64, N, torch.from_numpy(c04["P"])), False, False),
                "D04_Frozen": (_clean_init(64, N, torch.from_numpy(c04["P"])), False, True),
                "D04_Withheld": (_clean_init(64, N, torch.from_numpy(c04["P"])), True, False),
                "D04_Gamma0_Diag": (_clean_init(64, N, torch.from_numpy(c04g0["P"])), False, False),
                "D05_Dual_Core_Proj": (_clean_init(64, N, torch.from_numpy(c05["P"])), False, False),
                "D05_Frozen": (_clean_init(64, N, torch.from_numpy(c05["P"])), False, True),
                "D05_Withheld": (_clean_init(64, N, torch.from_numpy(c05["P"])), True, False),
                "D05_Gamma0_Diag": (_clean_init(64, N, torch.from_numpy(c05g0["P"])), False, False),
                "D06_Core_Coupled_Hybrid": (_clean_init(64, N, torch.from_numpy(c06["P"])), False, False),
                "D06_Frozen": (_clean_init(64, N, torch.from_numpy(c06["P"])), False, True),
                "D06_Withheld": (_clean_init(64, N, torch.from_numpy(c06["P"])), True, False),
                "D07_Reader_Plus_Rnd_Null": (_clean_init(64, N, torch.from_numpy(P_D07)), False, False),
                "D08_Direct_TRAIN_Ridge": (_clean_init(64, N, torch.from_numpy(c08["P"])), False, False),
                "D09_Compiled_Empty_Donor": (_clean_init(64, N, torch.from_numpy(P_D09)), False, False),
                "D10_Compiled_Sham_Donor": (_clean_init(64, N, torch.from_numpy(c10["P"])), False, False),
                "D11_Recip_Clean_P": (_clean_init(64, N, torch.from_numpy(P_pref_R)), False, False),
            }

            branch_res: Dict[str, Any] = {}
            branch_raw: Dict[str, Any] = {}

            for br_name, suff_seq, ex_key in (("Resolving", res_seq, "res_steps"), ("Redundant", red_seq, "red_steps")):
                br_arms: Dict[str, Any] = {}
                br_raw: Dict[str, Any] = {}
                for aname, (st_init, w_fb, frz_p) in arm_configs.items():
                    cap = (br_name == "Resolving") and (
                        aname in (
                            "D01_G09_Reader_Bridge",
                            "D02_G10_Hybrid_Bridge",
                            "D03_G05_Gauge_Bridge",
                            "D04_Dual_Raw_Action",
                            "D05_Dual_Core_Proj",
                            "D06_Core_Coupled_Hybrid",
                            "D07_Reader_Plus_Rnd_Null",
                            "D08_Direct_TRAIN_Ridge",
                            "D11_Recip_Clean_P",
                        )
                    )
                    tr_run = run_continuation_trajectory_batch(
                        mod_R, suff_seq, qx_t, rd_R, init_state=st_init, withhold_labels=w_fb, freeze_P=frz_p, capture_step_tensors=cap
                    )
                    b_uncond: Dict[str, Any] = {}
                    b_adm: Dict[str, Any] = {}
                    for bi_step, bd in enumerate(tr_run["boundaries"]):
                        ex_k = "H0_prefix" if bi_step == 0 else ex_key
                        ex_idx = None if bi_step == 0 else bi_step - 1
                        sc_b = score_h1_boundary(bd["qry_probs"], bd["omega_probs"], eps_list, tr_run["boundaries"][0]["qry_probs"], exact_step_key=ex_k, step_idx_in_branch=ex_idx)
                        b_uncond[f"B{bi_step}"] = _strip_vecs(sc_b)
                        if bi_step in (1, 4):
                            adm_eps = [eps_list[ii] for ii in adm_idx]
                            sc_a = score_h1_boundary(bd["qry_probs"][adm_idx], bd["omega_probs"][adm_idx], adm_eps, tr_run["boundaries"][0]["qry_probs"][adm_idx], exact_step_key=ex_k, step_idx_in_branch=ex_idx)
                            b_adm[f"B{bi_step}"] = _strip_vecs(sc_a)
                            if bi_step == 4:
                                br_raw[aname] = {
                                    "B4_probs": bd["qry_probs"],
                                    "unr_acc_vec": sc_b["episode_unr_acc_vec"],
                                    "unr_cll_vec": sc_b["episode_unr_cll_vec"],
                                    "det_cll_vec": sc_b["episode_det_cll_vec"],
                                }

                    br_arms[aname] = {
                        "unconditional_intent": b_uncond,
                        "joint_admitted": b_adm,
                        "step_telemetry": [{k: v for k, v in s.items() if isinstance(v, (int, float))} for s in tr_run["steps"]],
                        "final_norms": {
                            "p_norm_mean": round(tr_run["boundaries"][-1]["p_norm_mean"], 6),
                            "headroom_mean": round(tr_run["boundaries"][-1]["headroom_mean"], 6),
                            "vis_norm_mean": round(tr_run["boundaries"][-1]["vis_norm_mean"], 6),
                            "null_norm_mean": round(tr_run["boundaries"][-1]["null_norm_mean"], 6),
                        },
                    }
                    if cap:
                        br_raw[aname + "_step0"] = tr_run["steps"][0]
                        br_raw[aname + "_B1_probs"] = tr_run["boundaries"][1]["qry_probs"]
                    if aname in ("D00_Empty_Recip", "D01_G09_Reader_Bridge", "D02_G10_Hybrid_Bridge", "D04_Dual_Raw_Action", "D05_Dual_Core_Proj", "D06_Core_Coupled_Hybrid", "D07_Reader_Plus_Rnd_Null", "D08_Direct_TRAIN_Ridge", "D11_Recip_Clean_P"):
                        for bi_step in range(5):
                            traj_jsonl_rows.append(json.dumps({
                                "direction": dk,
                                "population": cname,
                                "branch": br_name,
                                "arm": aname,
                                "step": bi_step,
                                "unr_acc": b_uncond[f"B{bi_step}"]["initially_unresolved_8q"]["acc"],
                                "unr_cll": b_uncond[f"B{bi_step}"]["initially_unresolved_8q"]["cll"],
                                "det_acc": b_uncond[f"B{bi_step}"]["initially_determined_8q"]["acc"],
                                "det_cll": b_uncond[f"B{bi_step}"]["initially_determined_8q"]["cll"],
                                "overall_16_acc": b_uncond[f"B{bi_step}"]["overall_16_acc"],
                                "joint_u_exact": b_uncond[f"B{bi_step}"]["joint_omega_u_exact"],
                            }))

                # Exact references from H1 Stage
                br_arms["D12_Recip_Full_Replay_Ref"] = same_res[sd_R][cname]["branches"][br_name]["arms"]["H05_Full_History_Replay"]
                br_arms["D13_Native_Donor_Clean_P_Ref"] = {
                    "B0": same_res[sd_D][cname]["branches"][br_name]["arms"]["H01_Clean_Own_P"]["boundaries"]["B0"],
                    "B4": same_res[sd_D][cname]["branches"][br_name]["arms"]["H01_Clean_Own_P"]["boundaries"]["B4"],
                }

                # 4,000-rep crossed cluster bootstrap contrasts + Raw episode diffs
                r_idxs_adm = [r_idxs[ii] for ii in adm_idx]
                orig_r_idxs_adm = [orig_r_idxs[ii] for ii in adm_idx]
                boots: Dict[str, Any] = {}
                contrast_specs = [
                    ("D05_minus_D02_unr_acc", "D05_Dual_Core_Proj", "D02_G10_Hybrid_Bridge", "unr_acc_vec"),
                    ("D05_minus_D02_unr_cll", "D05_Dual_Core_Proj", "D02_G10_Hybrid_Bridge", "unr_cll_vec"),
                    ("D05_minus_D07_unr_acc", "D05_Dual_Core_Proj", "D07_Reader_Plus_Rnd_Null", "unr_acc_vec"),
                    ("D05_minus_D07_unr_cll", "D05_Dual_Core_Proj", "D07_Reader_Plus_Rnd_Null", "unr_cll_vec"),
                    ("D05_minus_D01_unr_acc", "D05_Dual_Core_Proj", "D01_G09_Reader_Bridge", "unr_acc_vec"),
                    ("D05_minus_D01_unr_cll", "D05_Dual_Core_Proj", "D01_G09_Reader_Bridge", "unr_cll_vec"),
                    ("D05_minus_D05Frozen_unr_acc", "D05_Dual_Core_Proj", "D05_Frozen", "unr_acc_vec"),
                    ("D05_minus_D05Frozen_unr_cll", "D05_Dual_Core_Proj", "D05_Frozen", "unr_cll_vec"),
                    ("D05_minus_D00Empty_unr_acc", "D05_Dual_Core_Proj", "D00_Empty_Recip", "unr_acc_vec"),
                    ("D05_minus_D00Empty_unr_cll", "D05_Dual_Core_Proj", "D00_Empty_Recip", "unr_cll_vec"),
                    ("D05_minus_D04_unr_acc", "D05_Dual_Core_Proj", "D04_Dual_Raw_Action", "unr_acc_vec"),
                    ("D05_minus_D04_unr_cll", "D05_Dual_Core_Proj", "D04_Dual_Raw_Action", "unr_cll_vec"),
                    ("D06_minus_D02_unr_acc", "D06_Core_Coupled_Hybrid", "D02_G10_Hybrid_Bridge", "unr_acc_vec"),
                    ("D06_minus_D02_unr_cll", "D06_Core_Coupled_Hybrid", "D02_G10_Hybrid_Bridge", "unr_cll_vec"),
                    ("D08_minus_D02_unr_acc", "D08_Direct_TRAIN_Ridge", "D02_G10_Hybrid_Bridge", "unr_acc_vec"),
                    ("D08_minus_D02_unr_cll", "D08_Direct_TRAIN_Ridge", "D02_G10_Hybrid_Bridge", "unr_cll_vec"),
                    ("D05_minus_D10Sham_unr_acc", "D05_Dual_Core_Proj", "D10_Compiled_Sham_Donor", "unr_acc_vec"),
                    ("D05_minus_D10Sham_unr_cll", "D05_Dual_Core_Proj", "D10_Compiled_Sham_Donor", "unr_cll_vec"),
                ]
                for btag, a1, a2, kv in contrast_specs:
                    v1, v2 = br_raw[a1][kv], br_raw[a2][kv]
                    boots[btag + "_raw_adm_diff"] = round(float(np.mean(v1[adm_idx] - v2[adm_idx])), 6)
                    boots[btag + "_raw_uncond_diff"] = round(float(np.mean(v1 - v2)), 6)
                    boots[btag + "_joint_adm"] = _cluster_boot(v1[adm_idx], v2[adm_idx], r_idxs_adm)
                    boots[btag + "_uncond"] = _cluster_boot(v1, v2, r_idxs)
                    if cname == "Pop_G_Coord_85":
                        boots[btag + "_joint_adm_orig_rule"] = _cluster_boot(v1[adm_idx], v2[adm_idx], orig_r_idxs_adm)

                # First-Event Causal Localization on Resolving (step t=0 of suffix)
                first_event = {}
                if br_name == "Resolving":
                    s11 = br_raw["D11_Recip_Clean_P_step0"]
                    p11_B1 = br_raw["D11_Recip_Clean_P_B1_probs"]
                    W_RP = cal["W_RP"]
                    # Closed-loop actual h_1 via single-step gru_obs
                    from e2op_pilot_env import encode_e2op_event, public_addr_idx  # noqa: E402
                    X_res0 = torch.from_numpy(np.stack([encode_e2op_event(sq[0][0], is_query=False, ctx_id=0) for sq in res_seq], axis=0))
                    A_res0 = torch.from_numpy(np.array([public_addr_idx(sq[0][0]) for sq in res_seq], dtype=np.int64))
                    def _step0_h(P_arr: np.ndarray) -> np.ndarray:
                        st0 = _clean_init(64, N, torch.from_numpy(P_arr.astype(np.float32)))
                        core = mod_R.core
                        with torch.no_grad():
                            ov = core.m_write_obs(torch.cat([st0["h"], X_res0], dim=-1))
                            mp, _ = core.write_M_slot(st0["M_payload"], st0["M_meta"], A_res0, torch.ones(N, dtype=torch.bool), ov, is_fb=False)
                            _, h1, _, _, _ = core.infer_step(X_res0, A_res0, torch.zeros(N, dtype=torch.long), st0["h"], mp, st0["P_blocks"])
                        return h1.numpy().astype(np.float64)

                    h1_11 = _step0_h(P_pref_R)
                    u11_pz = np.einsum("njk,nk->nj", s11["P_before"], s11["z"])
                    u11_core = u11_pz @ W_RP.T

                    for ak in (
                        "D01_G09_Reader_Bridge",
                        "D02_G10_Hybrid_Bridge",
                        "D03_G05_Gauge_Bridge",
                        "D04_Dual_Raw_Action",
                        "D05_Dual_Core_Proj",
                        "D06_Core_Coupled_Hybrid",
                        "D07_Reader_Plus_Rnd_Null",
                        "D08_Direct_TRAIN_Ridge",
                    ):
                        sa = br_raw[ak + "_step0"]
                        pa_B1 = br_raw[ak + "_B1_probs"]
                        ua_pz = np.einsum("njk,nk->nj", sa["P_before"], sa["z"])
                        ua_core = ua_pz @ W_RP.T
                        ha = _step0_h(sa["P_before"])
                        # Closed-loop reader B1 displacement (TV on 81? Here TV across 16 queries vs H0)
                        h0_p = tr_run["boundaries"][0]["qry_probs"]
                        first_event[ak] = {
                            "rms_Pz_vs_D11_adm": round(float(np.sqrt(np.mean(np.sum((ua_pz[adm_idx] - u11_pz[adm_idx]) ** 2, axis=-1)))), 6),
                            "rms_core_WRP_Pz_vs_D11_adm": round(float(np.sqrt(np.mean(np.sum((ua_core[adm_idx] - u11_core[adm_idx]) ** 2, axis=-1)))), 6),
                            "rms_h1_vs_D11_adm": round(float(np.sqrt(np.mean(np.sum((ha[adm_idx] - h1_11[adm_idx]) ** 2, axis=-1)))), 6),
                            "mean_psrc_tv_vs_D11_adm": round(float(np.mean(0.5 * np.sum(np.abs(sa["p_src"][adm_idx] - s11["p_src"][adm_idx]), axis=-1))), 6),
                            "mean_epost_l2_vs_D11_adm": round(float(np.mean(np.linalg.norm(sa["e_post"][adm_idx] - s11["e_post"][adm_idx], axis=-1))), 6),
                            "mean_alpha_absdiff_vs_D11_adm": round(float(np.mean(np.abs(sa["alpha"][adm_idx] - s11["alpha"][adm_idx]))), 6),
                            "mean_dP_frob_step0_adm": round(float(np.mean(np.linalg.norm((sa["P_after"] - sa["P_before"])[adm_idx].reshape(-1, 256), axis=-1))), 6),
                            "mean_B1_tv_vs_D11_adm": round(float(np.mean(0.5 * np.sum(np.abs(pa_B1[adm_idx] - p11_B1[adm_idx]), axis=-1))), 6),
                            "mean_z_cos_vs_D11_adm": round(float(np.mean(np.sum(sa["z"][adm_idx] * s11["z"][adm_idx], axis=-1) / np.maximum(np.linalg.norm(sa["z"][adm_idx], axis=-1) * np.linalg.norm(s11["z"][adm_idx], axis=-1), 1e-12))), 6),
                        }

                branch_res[br_name] = {
                    "arms": br_arms,
                    "contrasts_and_bootstraps_4000": boots,
                    "first_event_localization": first_event,
                }
                branch_raw[br_name] = {
                    k: v for k, v in br_raw.items() if not k.endswith("_step0") and not k.endswith("_B1_probs")
                }

            matched_results[dk][cname] = branch_res
            raw_eval_cache[dk][cname] = {
                "adm_mask": adm,
                "arms_B4": branch_raw,
                "P_installed": {"D01": c01["P"], "D02": c02["P"], "D04": c04["P"], "D05": c05["P"], "D06": c06["P"], "D07": P_D07, "D08": c08["P"]},
            }

    wd.stop_phase("Gates08_15_CrossSeed_Dual_Eval")

    h0_out = {
        "run_id": "FPI-00-0B2BIII-DYNBRIDGE-V01",
        "h0_prob_tol": H0_PROB_TOL,
        "p_max_norm": P_MAX_NORM,
        "by_direction": h0_integrity,
        "watchdog_phase": wd.summary(),
    }
    (EXP_DYN_DIR / "H0-PARITY-AND-PAYLOAD-INTEGRITY.json").write_text(json.dumps(h0_out, indent=2), encoding="utf-8")

    res_out = {
        "run_id": "FPI-00-0B2BIII-DYNBRIDGE-V01",
        "gf3_exact_incumbent": gf3_ref,
        "h0_coverage_summary": {
            dk: {cn: {"n_admitted": v["n_admitted"], "n_total": v["n_total"], "coverage": v["coverage"]} for cn, v in dv.items()}
            for dk, dv in h0_integrity.items()
        },
        "results": matched_results,
        "watchdog_phase": wd.summary(),
    }
    (EXP_DYN_DIR / "DYNAMICAL-BRIDGE-MATCHED-RESULTS.json").write_text(json.dumps(res_out, indent=2), encoding="utf-8")
    (EXP_DYN_DIR / "STEPWISE-CONTINUATION-TRAJECTORIES.jsonl").write_text("\n".join(traj_jsonl_rows) + "\n", encoding="utf-8")

    with open(DYN_CACHE_DIR / "gates08_15_cache.pkl", "wb") as fh:
        pickle.dump(
            {
                "h0_out": h0_out,
                "res_out": res_out,
                "raw_eval_cache": raw_eval_cache,
                "wd_summary": wd.summary(),
            },
            fh,
            protocol=pickle.HIGHEST_PROTOCOL,
        )

    # Compact headline printout
    headline = {}
    for dk in ("20261204_to_20261205", "20261205_to_20261204"):
        headline[dk] = {}
        for cn in ("Pop_K_Canon_216", "Pop_G_Coord_85"):
            arms = matched_results[dk][cn]["Resolving"]["arms"]
            headline[dk][cn] = {
                ak: {
                    "adm_B4_unr_acc": arms[ak]["joint_admitted"]["B4"]["initially_unresolved_8q"]["acc"],
                    "adm_B4_unr_cll": arms[ak]["joint_admitted"]["B4"]["initially_unresolved_8q"]["cll"],
                    "adm_B4_det_cll": arms[ak]["joint_admitted"]["B4"]["initially_determined_8q"]["cll"],
                    "uncond_B4_unr_cll": arms[ak]["unconditional_intent"]["B4"]["initially_unresolved_8q"]["cll"],
                }
                for ak in (
                    "D00_Empty_Recip",
                    "D01_G09_Reader_Bridge",
                    "D02_G10_Hybrid_Bridge",
                    "D03_G05_Gauge_Bridge",
                    "D04_Dual_Raw_Action",
                    "D05_Dual_Core_Proj",
                    "D05_Frozen",
                    "D06_Core_Coupled_Hybrid",
                    "D07_Reader_Plus_Rnd_Null",
                    "D08_Direct_TRAIN_Ridge",
                    "D11_Recip_Clean_P",
                )
            }
    print("III-DYN GATES 08-15 PASS:", json.dumps({
        "headline_resolving": headline,
        "cum_cpu_s": wd.summary()["max_cum_cpu_s"],
    }, indent=2))


if __name__ == "__main__":
    main()
