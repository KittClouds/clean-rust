"""
FPI-00 Stage 0B.2B-III-H1 · Gates 13-19:
  - Cross-seed adaptive continuation across BOTH directions (20261204 -> 20261205, 20261205 -> 20261204)
    evaluating X00..X08 plus frozen/withheld variants of X01 & X02 across Resolving & Redundant
    for Pop_K_Canon_216 and Pop_G_Coord_85.
  - Uses immutable Camp III G05 Procrustes maps fitted strictly on Pop A ALIGN_FIT (zero refitting!).
  - Audits H0 parity across joint admitted X01 == X02 == X03, explicit ||p_0|| > 4.0 rejections
    (no silent clipping), norm headroom / clipping hits, first-event X01 vs X02 vs X03 anatomy,
    exact incremental GF(3) incumbent (Gate 19), and 4,000-rep bootstraps under both rule clusterings.
"""
from __future__ import annotations

import json
import pickle
import sys
import time
from pathlib import Path
from typing import Any, Dict, List, Optional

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
    exact_gf3_public_posterior,
    extract_reader_system,
    run_continuation_trajectory_batch,
    score_h1_boundary,
    vec_row,
)
from run_h1_gates08_12_same_host import _clean_init, _cluster_boot, _strip_vecs, _tsha, build_randomized_nullspace_batch  # noqa: E402
from fpi_0a3t_env import configure_cpu_process, process_cpu_seconds, sample_process_tree_rss_mib  # noqa: E402
from comp_pilot_models import CompositionalPlasticCTM  # noqa: E402
from camp3_core import compile_hybrid_bridge_single, compile_reader_bridge_single, fit_orthogonal_procrustes, gauge_operator_T_rowmajor  # noqa: E402


def main() -> None:
    configure_cpu_process(threads=2)
    base_rss = sample_process_tree_rss_mib()["total_rss_mib"]
    with open(H1_CACHE_DIR / "same_ckpt_cache.pkl", "rb") as fh:
        sc = pickle.load(fh)
    with open(H1_CACHE_DIR / "pops_h1_cache.pkl", "rb") as fh:
        pc = pickle.load(fh)
    with open(CAMP3_CACHE_DIR / "preflight_cache.pkl", "rb") as fh:
        pre = pickle.load(fh)
    with open(CAMP3_CACHE_DIR / "pops_and_traces.pkl", "rb") as fh:
        pat3 = pickle.load(fh)

    prior_cpu = float(sc["same_ckpt_results"]["watchdog_phase"]["cum_cpu_s"])
    wd = H1Watchdog(base_rss_mib=base_rss, prior_cpu_s=prior_cpu, poll_interval_s=0.25)
    wd.start_phase("Gates13_19_CrossSeed_Continuation")

    raw_same = sc["raw_same_cache"]
    same_res = sc["same_ckpt_results"]["results"]
    trajectories_compact = list(sc["trajectories_compact"])
    pop_K = pc["pop_K"]
    pop_G = pc["pop_G"]

    mods: Dict[str, CompositionalPlasticCTM] = {}
    readers: Dict[str, Any] = {}
    for sd in ("20261204", "20261205"):
        fk = f"K_M11_s{sd}_u300"
        m = CompositionalPlasticCTM("M11", seed=int(sd))
        m.load_state_dict(torch.load(pre["principal_ckpts"][fk]["path"], map_location="cpu", weights_only=True))
        m.eval()
        mods[sd] = m
        readers[sd] = extract_reader_system(m)

    # Reconstruct immutable Camp III G05 orthogonal Procrustes maps on Pop A ALIGN_FIT (zero TUNE/H1 data)
    tr_fit = {"20261204": pat3["tr_fit_04"], "20261205": pat3["tr_fit_05"]}
    g05_maps: Dict[str, Any] = {}
    for sd_D, sd_R in (("20261204", "20261205"), ("20261205", "20261204")):
        dk = f"{sd_D}_to_{sd_R}"
        g_in = fit_orthogonal_procrustes(tr_fit[sd_D]["Z"].reshape(-1, 16), tr_fit[sd_R]["Z"].reshape(-1, 16))
        g_out = fit_orthogonal_procrustes(tr_fit[sd_D]["E_post"].reshape(-1, 16), tr_fit[sd_R]["E_post"].reshape(-1, 16))
        T_g05 = gauge_operator_T_rowmajor(g_out["G"], g_in["G"])
        g05_maps[dk] = {"G_in": g_in["G"], "G_out": g_out["G"], "T": T_g05}

    # Gate 19 Exact Incremental GF(3) Benchmark on Pop_K (216) & Pop_G (85)
    gf3_incumbent: Dict[str, Any] = {}
    for cname, eps_list in (("Pop_K_Canon_216", pop_K), ("Pop_G_Coord_85", pop_G)):
        c0 = process_cpu_seconds()
        unr_res_acc, det_res_acc, unr_red_acc = [], [], []
        for e in eps_list:
            q_pts = np.array(e["qry_pts"], dtype=np.int64)
            q_y = np.array(e["qry_tgts"], dtype=np.int64)
            p_res = exact_gf3_public_posterior(e["prefix_xy"] + e["res_suffix_xy"], q_pts)
            p_red = exact_gf3_public_posterior(e["prefix_xy"] + e["red_suffix_xy"], q_pts)
            det_res_acc.append(np.mean(np.argmax(p_res["probs"][:8], axis=-1) == q_y[:8]))
            unr_res_acc.append(np.mean(np.argmax(p_res["probs"][8:], axis=-1) == q_y[8:]))
            # On redundant, 1/3 deterministic guessing accuracy matches exact posterior uncertainty (expected 0.3333, 0 regret)
            unr_red_acc.append(np.mean(np.max(p_red["probs"][8:], axis=-1)))
        c1 = process_cpu_seconds()
        gf3_incumbent[cname] = {
            "n_episodes": len(eps_list),
            "resolving_det_acc": round(float(np.mean(det_res_acc)), 6),
            "resolving_unr_acc": round(float(np.mean(unr_res_acc)), 6),
            "resolving_regret_kl": 0.0,
            "redundant_expected_chance_bayes_acc": round(float(np.mean(unr_red_acc)), 6),
            "redundant_regret_kl": 0.0,
            "cpu_seconds": round(max(0.0, c1 - c0), 6),
            "rref_payload_bytes": 30,
        }

    cross_seed_h0_receipts: Dict[str, Any] = {}
    cross_seed_results: Dict[str, Any] = {}
    raw_cross_cache: Dict[str, Any] = {}

    for sd_D, sd_R in (("20261204", "20261205"), ("20261205", "20261204")):
        dk = f"{sd_D}_to_{sd_R}"
        mod_R = mods[sd_R]
        rd_D, rd_R = readers[sd_D], readers[sd_R]
        T_g05 = g05_maps[dk]["T"]

        cross_seed_h0_receipts[dk] = {}
        cross_seed_results[dk] = {}
        raw_cross_cache[dk] = {}

        for cname, eps_list in (("Pop_K_Canon_216", pop_K), ("Pop_G_Coord_85", pop_G)):
            N = len(eps_list)
            qx_t = torch.from_numpy(np.array([e["qry_pts"] for e in eps_list], dtype=np.int64))
            pre_seq = [e["prefix_xy"] for e in eps_list]
            res_seq = [e["res_suffix_xy"] for e in eps_list]
            red_seq = [e["red_suffix_xy"] for e in eps_list]
            r_idxs = [int(e["rule_idx"]) for e in eps_list]
            orig_r_idxs = [int(e["orig_rule_idx"]) for e in eps_list]

            # Prefix matrices strictly from donor & recipient prefix ends (zero suffix leakage!)
            P_pref_D = raw_same[sd_D][cname]["P_pref"]  # [N, 16, 16]
            P_pref_R = raw_same[sd_R][cname]["P_pref"]  # reference only!

            P_X01 = np.zeros((N, 16, 16), dtype=np.float32)
            P_X02 = np.zeros((N, 16, 16), dtype=np.float32)
            P_X04 = np.zeros((N, 16, 16), dtype=np.float32)
            adm_mask = np.zeros(N, dtype=bool)
            rej_norms = []
            null_kept_list = []

            for i in range(N):
                pD_flat = P_pref_D[i].reshape(256).astype(np.float64)
                pG_flat = T_g05 @ pD_flat
                P_X04[i] = pG_flat.reshape(16, 16).astype(np.float32)

                rb = compile_reader_bridge_single(pD_flat, rd_D, rd_R, p_max=P_MAX_NORM)
                hb = compile_hybrid_bridge_single(pD_flat, pG_flat, rd_D, rd_R, p_max=P_MAX_NORM)
                assert rb["admissible"] == hb["admissible"]
                adm_mask[i] = bool(rb["admissible"])
                if rb["admissible"]:
                    P_X01[i] = rb["p_0"].reshape(16, 16)
                    P_X02[i] = hb["p_hybrid"].reshape(16, 16)
                    null_kept_list.append(hb["null_norm_kept"])
                else:
                    rej_norms.append(round(float(rb["p_0_norm"]), 6))
                    # Infeasible stays zero empty fallback (never clipped!)

            # Empty donor bias compiled X05: p_0 = A_R^+ (c_D - c_R)
            rb_empty = compile_reader_bridge_single(np.zeros(256), rd_D, rd_R, p_max=P_MAX_NORM)
            P_X05_single = rb_empty["p_0"].reshape(16, 16) if rb_empty["admissible"] else np.zeros((16, 16), dtype=np.float32)
            P_X05 = np.broadcast_to(P_X05_single[None, :, :], (N, 16, 16)).copy()

            # X03: X01 p_0 + random nullspace matching X02's kept null norm (zero on rejected!)
            p0_t = torch.from_numpy(P_X01.reshape(N, 256))
            p2_t = torch.from_numpy(P_X02.reshape(N, 256))
            x03_info = build_randomized_nullspace_batch(p0_t, p2_t, rd_R, seed=20265101 + int(sd_R[-2:]))
            P_X03 = x03_info["P_tensor"].numpy()

            # Verify H0 parity strictly on jointly admitted population (`adm_mask`)
            _, _, qp_x01 = eval_clean_p_only_query(mod_R, torch.from_numpy(P_X01), qx_t)
            _, _, qp_x02 = eval_clean_p_only_query(mod_R, torch.from_numpy(P_X02), qx_t)
            _, _, qp_x03 = eval_clean_p_only_query(mod_R, torch.from_numpy(P_X03), qx_t)
            adm_idx = np.where(adm_mask)[0]
            h0_diff_12 = float(torch.max(torch.abs(qp_x01[adm_idx] - qp_x02[adm_idx])).item())
            h0_diff_13 = float(torch.max(torch.abs(qp_x01[adm_idx] - qp_x03[adm_idx])).item())
            assert h0_diff_12 <= H0_PROB_TOL and h0_diff_13 <= H0_PROB_TOL

            cross_seed_h0_receipts[dk][cname] = {
                "n_total": N,
                "n_admitted": int(np.sum(adm_mask)),
                "n_rejected_norm_gt_4": int(N - np.sum(adm_mask)),
                "coverage": round(float(np.mean(adm_mask)), 6),
                "rejected_p0_norms": rej_norms,
                "X02_null_norm_kept_mean": round(float(np.mean(null_kept_list)), 6),
                "X03_rnd_null_leak_max": x03_info["leak_max_norm"],
                "X03_rnd_null_norm_match_err": x03_info["null_norm_match_max_err"],
                "joint_admitted_H0_X01_vs_X02_max_prob_diff": h0_diff_12,
                "joint_admitted_H0_X01_vs_X03_max_prob_diff": h0_diff_13,
                "X05_empty_donor_compiled_norm": round(float(rb_empty["p_0_norm"]), 6),
                "X01_payload_sha256": _tsha(P_X01),
                "X02_payload_sha256": _tsha(P_X02),
                "X03_payload_sha256": x03_info["payload_sha256"],
            }

            arm_configs = {
                "X00_Empty_Recip": (_clean_init(64, N, torch.zeros(N, 16, 16)), False, False),
                "X01_G09_Reader_Bridge": (_clean_init(64, N, torch.from_numpy(P_X01)), False, False),
                "X01_Frozen": (_clean_init(64, N, torch.from_numpy(P_X01)), False, True),
                "X01_Withheld": (_clean_init(64, N, torch.from_numpy(P_X01)), True, False),
                "X02_G10_Hybrid_Bridge": (_clean_init(64, N, torch.from_numpy(P_X02)), False, False),
                "X02_Frozen": (_clean_init(64, N, torch.from_numpy(P_X02)), False, True),
                "X02_Withheld": (_clean_init(64, N, torch.from_numpy(P_X02)), True, False),
                "X03_Reader_Plus_Rnd_Null": (_clean_init(64, N, torch.from_numpy(P_X03)), False, False),
                "X04_G05_Gauge_Bridge": (_clean_init(64, N, torch.from_numpy(P_X04)), False, False),
                "X05_Compiled_Empty_Donor": (_clean_init(64, N, torch.from_numpy(P_X05)), False, False),
                "X06_Recip_Clean_P": (_clean_init(64, N, torch.from_numpy(P_pref_R)), False, False),
            }

            branch_res: Dict[str, Any] = {}
            branch_raw: Dict[str, Any] = {}
            for br_name, suff_seq, ex_key in (("Resolving", res_seq, "res_steps"), ("Redundant", red_seq, "red_steps")):
                br_arms: Dict[str, Any] = {}
                br_raw: Dict[str, Any] = {}

                for aname, (st_init, w_fb, frz_p) in arm_configs.items():
                    cap = (br_name == "Resolving") and (aname in ("X01_G09_Reader_Bridge", "X02_G10_Hybrid_Bridge", "X03_Reader_Plus_Rnd_Null"))
                    tr_run = run_continuation_trajectory_batch(
                        mod_R, suff_seq, qx_t, rd_R, init_state=st_init, withhold_labels=w_fb, freeze_P=frz_p, capture_step_tensors=cap
                    )
                    # Unconditional intent-to-transfer B0..B4 + Joint Admitted subset B4!
                    b_uncond = {}
                    for bi_step, bd in enumerate(tr_run["boundaries"]):
                        ex_k = ("H0_prefix" if bi_step == 0 else ex_key)
                        ex_idx = (None if bi_step == 0 else bi_step - 1)
                        sc_b = score_h1_boundary(bd["qry_probs"], bd["omega_probs"], eps_list, tr_run["boundaries"][0]["qry_probs"], exact_step_key=ex_k, step_idx_in_branch=ex_idx)
                        b_uncond[f"B{bi_step}"] = _strip_vecs(sc_b)
                        if bi_step == 4:
                            # Joint admitted score on adm_mask only
                            adm_eps = [eps_list[ii] for ii in adm_idx]
                            sc_adm = score_h1_boundary(bd["qry_probs"][adm_idx], bd["omega_probs"][adm_idx], adm_eps, tr_run["boundaries"][0]["qry_probs"][adm_idx], exact_step_key=ex_k, step_idx_in_branch=ex_idx)
                            br_raw[aname] = {
                                "B4_probs": bd["qry_probs"],
                                "unr_acc_vec": sc_b["episode_unr_acc_vec"],
                                "unr_cll_vec": sc_b["episode_unr_cll_vec"],
                                "det_cll_vec": sc_b["episode_det_cll_vec"],
                            }
                            b_adm = _strip_vecs(sc_adm)

                    br_arms[aname] = {
                        "unconditional_intent": b_uncond,
                        "joint_admitted_B4": b_adm,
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

                # Add X07_Recip_Full_Replay & X08_Donor_Clean_P_Native references directly from Gate 08-12!
                br_arms["X07_Recip_Full_Replay_Ref"] = same_res[sd_R][cname]["branches"][br_name]["arms"]["H05_Full_History_Replay"]
                br_arms["X08_Donor_Clean_P_Native_Ref"] = {
                    "B0": same_res[sd_D][cname]["branches"][br_name]["arms"]["H01_Clean_Own_P"]["boundaries"]["B0"],
                    "B4": same_res[sd_D][cname]["branches"][br_name]["arms"]["H01_Clean_Own_P"]["boundaries"]["B4"],
                }

                # Principal Gate 14-15 & Gate 18 Bootstraps on BOTH Joint Admitted AND Full Intent-to-Transfer!
                r_idxs_adm = [r_idxs[ii] for ii in adm_idx]
                orig_r_idxs_adm = [orig_r_idxs[ii] for ii in adm_idx]
                boots = {}
                for btag, a1, a2, kv in (
                    ("X02_minus_X01_unr_acc", "X02_G10_Hybrid_Bridge", "X01_G09_Reader_Bridge", "unr_acc_vec"),
                    ("X02_minus_X01_unr_cll", "X02_G10_Hybrid_Bridge", "X01_G09_Reader_Bridge", "unr_cll_vec"),
                    ("X02_minus_X03_unr_acc", "X02_G10_Hybrid_Bridge", "X03_Reader_Plus_Rnd_Null", "unr_acc_vec"),
                    ("X02_minus_X03_unr_cll", "X02_G10_Hybrid_Bridge", "X03_Reader_Plus_Rnd_Null", "unr_cll_vec"),
                    ("X01_minus_X01Frozen_unr_acc", "X01_G09_Reader_Bridge", "X01_Frozen", "unr_acc_vec"),
                    ("X01_minus_X01Frozen_unr_cll", "X01_G09_Reader_Bridge", "X01_Frozen", "unr_cll_vec"),
                    ("X01_minus_X00Empty_unr_acc", "X01_G09_Reader_Bridge", "X00_Empty_Recip", "unr_acc_vec"),
                    ("X01_minus_X00Empty_unr_cll", "X01_G09_Reader_Bridge", "X00_Empty_Recip", "unr_cll_vec"),
                    ("X02_minus_X02Frozen_unr_acc", "X02_G10_Hybrid_Bridge", "X02_Frozen", "unr_acc_vec"),
                    ("X02_minus_X00Empty_unr_acc", "X02_G10_Hybrid_Bridge", "X00_Empty_Recip", "unr_acc_vec"),
                ):
                    boots[btag + "_joint_adm"] = _cluster_boot(br_raw[a1][kv][adm_idx], br_raw[a2][kv][adm_idx], r_idxs_adm)
                    boots[btag + "_uncond"] = _cluster_boot(br_raw[a1][kv], br_raw[a2][kv], r_idxs)
                    if cname == "Pop_G_Coord_85":
                        boots[btag + "_joint_adm_orig_rule"] = _cluster_boot(br_raw[a1][kv][adm_idx], br_raw[a2][kv][adm_idx], orig_r_idxs_adm)

                # Cross-Seed First-Event Anatomy (`X01 vs X02 vs X03`) on admitted episodes
                x_first_ev = {}
                if br_name == "Resolving":
                    sx1 = br_raw["X01_G09_Reader_Bridge_step0"]
                    sx2 = br_raw["X02_G10_Hybrid_Bridge_step0"]
                    sx3 = br_raw["X03_Reader_Plus_Rnd_Null_step0"]
                    r1_a = vec_row(sx1["P_after"][adm_idx]) @ rd_R["A"].T + rd_R["c"]
                    r2_a = vec_row(sx2["P_after"][adm_idx]) @ rd_R["A"].T + rd_R["c"]
                    r3_a = vec_row(sx3["P_after"][adm_idx]) @ rd_R["A"].T + rd_R["c"]
                    x_first_ev = {
                        "z_src_diff_X02_vs_X01_mean": round(float(np.mean(np.linalg.norm(sx2["z"][adm_idx] - sx1["z"][adm_idx], axis=-1))), 6),
                        "e_post_diff_X02_vs_X01_mean": round(float(np.mean(np.linalg.norm(sx2["e_post"][adm_idx] - sx1["e_post"][adm_idx], axis=-1))), 6),
                        "p_src_tv_X02_vs_X01_mean": round(float(np.mean(0.5 * np.sum(np.abs(sx2["p_src"][adm_idx] - sx1["p_src"][adm_idx]), axis=-1))), 6),
                        "closed_loop_reader_disp_X02_vs_X01_mean": round(float(np.mean(np.linalg.norm(r2_a - r1_a, axis=-1))), 6),
                        "closed_loop_reader_disp_X02_vs_X03_mean": round(float(np.mean(np.linalg.norm(r2_a - r3_a, axis=-1))), 6),
                    }

                for aname_s in ("X00_Empty_Recip", "X01_G09_Reader_Bridge", "X02_G10_Hybrid_Bridge", "X03_Reader_Plus_Rnd_Null", "X04_G05_Gauge_Bridge", "X01_Frozen", "X06_Recip_Clean_P"):
                    trajectories_compact.append({
                        "scope": "cross_seed",
                        "direction": dk,
                        "cohort": cname,
                        "branch": br_name,
                        "arm": aname_s,
                        "B0_unr_acc": br_arms[aname_s]["unconditional_intent"]["B0"]["initially_unresolved_8q"]["acc"],
                        "B4_unr_acc": br_arms[aname_s]["unconditional_intent"]["B4"]["initially_unresolved_8q"]["acc"],
                        "B4_adm_unr_acc": br_arms[aname_s]["joint_admitted_B4"]["initially_unresolved_8q"]["acc"],
                        "B4_adm_det_acc": br_arms[aname_s]["joint_admitted_B4"]["initially_determined_8q"]["acc"],
                        "B4_adm_det_cll_delta": br_arms[aname_s]["joint_admitted_B4"]["initially_determined_8q"]["cll_delta_vs_H0"],
                    })

                branch_res[br_name] = {"arms": br_arms, "bootstraps": boots, "first_event_anatomy_t0": x_first_ev}
                branch_raw[br_name] = br_raw

            cross_seed_results[dk][cname] = {
                "adm_mask": adm_mask.tolist(),
                "branches": branch_res,
            }
            raw_cross_cache[dk][cname] = {"adm_mask": adm_mask, "P_X01": P_X01, "P_X02": P_X02, "P_X03": P_X03, "branches": branch_raw}

    end_wd = wd.stop_phase("Gates13_19_CrossSeed_Continuation")

    # Update #7 H0-EQUIVALENCE-AND-PAYLOAD-INTEGRITY.json with cross-seed H0 receipts cleanly
    with open(EXP_H1_DIR / "H0-EQUIVALENCE-AND-PAYLOAD-INTEGRITY.json", "r", encoding="utf-8") as fh:
        h0_full = json.load(fh)
    h0_full["cross_seed_h0"] = cross_seed_h0_receipts
    with open(EXP_H1_DIR / "H0-EQUIVALENCE-AND-PAYLOAD-INTEGRITY.json", "w", encoding="utf-8") as fh:
        json.dump(h0_full, fh, indent=2)

    out_cross = {
        "run_id": "FPI-00-0B2BIII-H1-CONTINUATION-V01",
        "exact_incremental_gf3_incumbent": gf3_incumbent,
        "cross_seed_h0_coverage": cross_seed_h0_receipts,
        "results": cross_seed_results,
        "watchdog_phase": end_wd,
    }
    with open(EXP_H1_DIR / "CROSS-SEED-CONTINUATION-RESULTS.json", "w", encoding="utf-8") as fh:
        json.dump(out_cross, fh, indent=2)

    with open(EXP_H1_DIR / "STEPWISE-ADAPTIVE-TRAJECTORIES.jsonl", "w", encoding="utf-8") as fh:
        for row in trajectories_compact:
            fh.write(json.dumps(row) + "\n")

    with open(H1_CACHE_DIR / "cross_seed_cache.pkl", "wb") as fh:
        pickle.dump({"raw_cross_cache": raw_cross_cache, "cross_seed_results": out_cross}, fh)

    print("GATES 13-19 DONE:", json.dumps({"cum_cpu_s": end_wd["cum_cpu_s"], "gf3_incumbent": gf3_incumbent}, indent=2))


if __name__ == "__main__":
    main()
