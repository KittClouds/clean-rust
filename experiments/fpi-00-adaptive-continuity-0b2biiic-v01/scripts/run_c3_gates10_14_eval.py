"""
FPI-00 Stage 0B.2B-III-C · Gates 09-14 & 18:
  Full Same-Host Minimal Adaptive State Evaluation across BOTH frozen hosts
  (`20261204`, `20261205`) x BOTH populations (`Pop_K_Canon_216`, `Pop_G_Coord_85`) x
  BOTH continuation branches (`Resolving`, `Redundant`), covering:
    - Locked Gate 12 Prospective Candidate (`C-PCA_k4` + Frozen & Withheld)
    - Complete shared-basis sweep (`C-OBS`, `C-PCA`, `C-RND` across k in {0,4,8,16,29,32,64,246})
    - Ordinary matrix SVD (`LR_SVD_r{1,2,4,8}` & `LR_SVD_H0_r{1,2,4,8}`)
    - Norm-headroom controls (`c=2.5` radial attenuation crossed at Full/k0/k16/k64 & norm-matched random controls)
    - Full 4,000-rep crossed cluster-bootstrap CIs + one-sided 95% NI bounds + raw vs cluster contrasts
    - Complete Gate 13 compression economics & amortization thresholds.

Outputs:
  - EXP_C3_DIR / H0-COMPRESSION-PARITY-RESULTS.json
  - EXP_C3_DIR / ADAPTIVE-COMPRESSION-MATCHED-RESULTS.json
  - C3_CACHE_DIR / gates10_14_cache.pkl
"""
from __future__ import annotations

import json
import pickle
import sys
from pathlib import Path
from typing import Any, Dict, List, Optional, Sequence

SCRIPT_DIR = Path(__file__).resolve().parent
sys.path.insert(0, str(SCRIPT_DIR))

import c3_core  # noqa: E402 - MUST precede numpy/torch!
import numpy as np  # noqa: E402
import torch  # noqa: E402

from c3_core import (  # noqa: E402
    C3Watchdog,
    C3_CACHE_DIR,
    CAMP3_CACHE_DIR,
    EXP_C3_DIR,
    H0_PROB_TOL,
    H1_CACHE_DIR,
    eval_clean_p_only_query,
    exact_gf3_public_posterior,
    extract_reader_system,
    run_continuation_trajectory_batch,
    score_h1_boundary,
)
from run_c3_gates07_09_12_select import build_compressed_variants_for_batch  # noqa: E402
from comp_pilot_models import CompositionalPlasticCTM  # noqa: E402
from fpi_0a3t_env import configure_cpu_process, process_cpu_seconds, sample_process_tree_rss_mib  # noqa: E402
from run_h1_gates08_12_same_host import _clean_init, _strip_vecs  # noqa: E402


def _cluster_boot_ni(
    vec_a: np.ndarray,
    vec_b: Optional[np.ndarray],
    clusters: Sequence[int],
    *,
    n_rep: int = 4000,
    seed: int = 20269001,
) -> Dict[str, Any]:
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
        "onesided_low95": round(float(np.percentile(boots, 5.0)), 6),
        "onesided_high95": round(float(np.percentile(boots, 95.0)), 6),
    }


def main() -> None:
    configure_cpu_process(threads=2)
    base_rss = sample_process_tree_rss_mib()["total_rss_mib"]
    wd = C3Watchdog(stage_name="Gates10_14_Eval_And_Economics", base_rss_mib=base_rss)
    wd.start()
    try:
        with open(C3_CACHE_DIR / "gates01_06_cache.pkl", "rb") as fh:
            g06 = pickle.load(fh)
        with open(CAMP3_CACHE_DIR / "preflight_cache.pkl", "rb") as fh:
            pre = pickle.load(fh)
        with open(H1_CACHE_DIR / "pops_h1_cache.pkl", "rb") as fh:
            h1_pc = pickle.load(fh)
        with open(H1_CACHE_DIR / "same_ckpt_cache.pkl", "rb") as fh:
            sc = pickle.load(fh)
        prosp = json.loads((EXP_C3_DIR / "PROSPECTIVE-CANDIDATE-LOCK.json").read_text(encoding="utf-8"))
        locked_name = prosp["locked_candidate"]["candidate"]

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

        # Exact GF(3) Reference timing
        gf3_ref: Dict[str, Any] = {}
        for cname, eps_list in (("Pop_K_Canon_216", pop_K), ("Pop_G_Coord_85", pop_G)):
            c0 = process_cpu_seconds()
            unr_res = []
            for e in eps_list:
                pr = exact_gf3_public_posterior(e["prefix_xy"] + e["res_suffix_xy"], np.array(e["qry_pts"], dtype=np.int64))
                unr_res.append(np.mean(np.argmax(pr["probs"][8:], axis=-1) == np.array(e["qry_tgts"], dtype=np.int64)[8:]))
            c1 = process_cpu_seconds()
            gf3_ref[cname] = {"resolving_unr_acc": round(float(np.mean(unr_res)), 6), "cpu_s": round(max(0.0, c1 - c0), 6), "payload_bytes": 30}

        h0_parity_out: Dict[str, Any] = {}
        matched_results: Dict[str, Any] = {}
        raw_eval_cache: Dict[str, Any] = {}

        # Define exact roster to evaluate across every (seed, pop)
        eval_variant_names = [
            "Full_Native_P",
            "Empty_SuffixOnly",
            "Vis_Only_k0",
            "C-OBS_k4", "C-OBS_k8", "C-OBS_k16", "C-OBS_k29", "C-OBS_k32", "C-OBS_k64", "C-OBS_k246",
            "C-PCA_k4", "C-PCA_k8", "C-PCA_k16", "C-PCA_k29", "C-PCA_k32", "C-PCA_k64", "C-PCA_k246",
            "C-RND_k4", "C-RND_k8", "C-RND_k16", "C-RND_k29", "C-RND_k32", "C-RND_k64",
            "LR_SVD_r1", "LR_SVD_r2", "LR_SVD_r4", "LR_SVD_r8",
            "LR_SVD_H0_r1", "LR_SVD_H0_r2", "LR_SVD_H0_r4", "LR_SVD_H0_r8",
            "Full_Radial_c2.5", "Vis_Only_k0_c2.5",
            "C-OBS_k16_c2.5", "C-PCA_k16_c2.5", "C-RND_k16_c2.5",
            "C-OBS_k64_c2.5", "C-PCA_k64_c2.5", "C-RND_k64_c2.5",
            "RndNormMatch_C-OBS_k16", "RndNormMatch_C-PCA_k16", "RndNormMatch_C-OBS_k64", "RndNormMatch_Full_Radial_c2.5",
        ]

        for sd in ("20261204", "20261205"):
            mod = mods[sd]
            rd = readers[sd]
            bases = g06["bases_by_seed"][sd]
            h0_parity_out[sd] = {}
            matched_results[sd] = {}
            raw_eval_cache[sd] = {}

            for cname, eps_list in (("Pop_K_Canon_216", pop_K), ("Pop_G_Coord_85", pop_G)):
                N = len(eps_list)
                qx_t = torch.from_numpy(np.array([e["qry_pts"] for e in eps_list], dtype=np.int64))
                res_seq = [e["res_suffix_xy"] for e in eps_list]
                red_seq = [e["red_suffix_xy"] for e in eps_list]
                r_idxs = [int(e["rule_idx"]) for e in eps_list]
                orig_r_idxs = [int(e["orig_rule_idx"]) for e in eps_list]
                has_g1 = (cname == "Pop_G_Coord_85")

                P_pref = raw_same[sd][cname]["P_pref"].astype(np.float32)
                variants = build_compressed_variants_for_batch(
                    P_pref, sd, bases, rd,
                    rnd_seed_offset=20269500 + int(sd[-2:]) + (0 if not has_g1 else 500),
                    has_g1_frame=has_g1,
                )

                # H0 parity check across ALL variants relative to Full_Native_P (checking ties & max diff)
                _, _, qp_full = eval_clean_p_only_query(mod, torch.from_numpy(P_pref), qx_t)
                pred_full_h0 = torch.argmax(qp_full, dim=-1)
                h0_audit_pop: Dict[str, Any] = {}
                for aname in eval_variant_names:
                    vinfo = variants[aname]
                    adm = vinfo["adm_mask"]
                    adm_idx = np.where(adm)[0]
                    _, _, qpa = eval_clean_p_only_query(mod, torch.from_numpy(vinfo["P"]), qx_t)
                    pred_a_h0 = torch.argmax(qpa, dim=-1)
                    max_diff = float(torch.max(torch.abs(qpa[adm_idx] - qp_full[adm_idx])).item())
                    tie_rate = float((pred_a_h0[adm_idx] == pred_full_h0[adm_idx]).float().mean().item())
                    h0_ok_expected = aname not in ("Empty_SuffixOnly", "LR_SVD_r1", "LR_SVD_r2", "LR_SVD_r4", "LR_SVD_r8")
                    if h0_ok_expected:
                        assert max_diff <= H0_PROB_TOL, f"{sd} {cname} {aname} H0 diff={max_diff}"
                    h0_audit_pop[aname] = {
                        "n_admitted": int(len(adm_idx)),
                        "n_total": N,
                        "h0_max_prob_diff": max_diff,
                        "h0_pred_agreement": round(tie_rate, 6),
                        "coeff_bytes": vinfo["coeff_bytes"],
                        "total_bytes_with_header": vinfo["total_bytes"],
                        "basis_bytes": vinfo["basis_bytes"],
                        "p_installed_norm_mean": round(float(np.mean(np.linalg.norm(vinfo["P"].reshape(N, 256), axis=-1))), 6),
                    }
                h0_parity_out[sd][cname] = h0_audit_pop

                # Build arm execution configs (all variants + Frozen/Withheld controls on Full, Vis_Only_k0, Locked C-PCA_k4, C-OBS_k4)
                arm_exec: Dict[str, Any] = {}
                for aname in eval_variant_names:
                    arm_exec[aname] = (variants[aname]["P"], False, False)
                arm_exec["Full_Frozen"] = (variants["Full_Native_P"]["P"], False, True)
                arm_exec["Full_Withheld"] = (variants["Full_Native_P"]["P"], True, False)
                arm_exec["Vis_Only_k0_Frozen"] = (variants["Vis_Only_k0"]["P"], False, True)
                arm_exec["Vis_Only_k0_Withheld"] = (variants["Vis_Only_k0"]["P"], True, False)
                arm_exec[f"{locked_name}_Frozen"] = (variants[locked_name]["P"], False, True)
                arm_exec[f"{locked_name}_Withheld"] = (variants[locked_name]["P"], True, False)
                arm_exec["C-OBS_k4_Frozen"] = (variants["C-OBS_k4"]["P"], False, True)
                arm_exec["C-OBS_k4_Withheld"] = (variants["C-OBS_k4"]["P"], True, False)

                branch_res: Dict[str, Any] = {}
                branch_raw: Dict[str, Any] = {}
                for br_name, suff_seq, ex_key in (("Resolving", res_seq, "res_steps"), ("Redundant", red_seq, "red_steps")):
                    br_arms: Dict[str, Any] = {}
                    br_raw: Dict[str, Any] = {}
                    for aname, (P_arr, w_fb, frz_p) in arm_exec.items():
                        tr_run = run_continuation_trajectory_batch(
                            mod, suff_seq, qx_t, rd, init_state=_clean_init(64, N, torch.from_numpy(P_arr)), withhold_labels=w_fb, freeze_P=frz_p, capture_step_tensors=False
                        )
                        b_out: Dict[str, Any] = {}
                        for bi in range(5):
                            ex_k = "H0_prefix" if bi == 0 else ex_key
                            ex_idx = None if bi == 0 else bi - 1
                            sc_b = score_h1_boundary(tr_run["boundaries"][bi]["qry_probs"], tr_run["boundaries"][bi]["omega_probs"], eps_list, tr_run["boundaries"][0]["qry_probs"], exact_step_key=ex_k, step_idx_in_branch=ex_idx)
                            b_out[f"B{bi}"] = _strip_vecs(sc_b)
                            if bi == 4:
                                br_raw[aname] = {
                                    "unr_acc": sc_b["episode_unr_acc_vec"],
                                    "unr_cll": sc_b["episode_unr_cll_vec"],
                                    "det_cll": sc_b["episode_det_cll_vec"],
                                    "B4_probs": tr_run["boundaries"][4]["qry_probs"],
                                }
                        br_arms[aname] = {
                            "boundaries": b_out,
                            "step0_clips": int(tr_run["steps"][0]["clipped_hits"]),
                            "total_clips": int(sum(s["clipped_hits"] for s in tr_run["steps"])),
                            "step0_mean_alpha": tr_run["steps"][0]["mean_alpha"],
                            "step0_mean_dP": tr_run["steps"][0]["mean_dP_frob"],
                            "p_norm_B0": round(tr_run["boundaries"][0]["p_norm_mean"], 6),
                            "p_norm_B4": round(tr_run["boundaries"][4]["p_norm_mean"], 6),
                            "headroom_B0": round(4.0 - tr_run["boundaries"][0]["p_norm_mean"], 6),
                            "vis_norm_B4": round(tr_run["boundaries"][4]["vis_norm_mean"], 6),
                            "null_norm_B4": round(tr_run["boundaries"][4]["null_norm_mean"], 6),
                        }

                    # Reference check against III-H1 H01 & H05
                    br_arms["III_H1_H01_Ref"] = same_res[sd][cname]["branches"][br_name]["arms"]["H01_Clean_Own_P"]["boundaries"]["B4"]
                    br_arms["III_H1_H05_FullReplay_Ref"] = same_res[sd][cname]["branches"][br_name]["arms"]["H05_Full_History_Replay"]
                    # Verify Full_Native_P reproduces III-H1 H01 cleanly
                    assert abs(br_arms["Full_Native_P"]["boundaries"]["B4"]["initially_unresolved_8q"]["cll"] - br_arms["III_H1_H01_Ref"]["initially_unresolved_8q"]["cll"]) < 1e-5

                    # Gate 11 & 18 4,000-rep Crossed Contrasts (against Full_Native_P, Empty, Frozen, Withheld, & Comparators)
                    boots: Dict[str, Any] = {}
                    pairs_to_test = [
                        (locked_name, "Full_Native_P"),
                        (locked_name, f"{locked_name}_Frozen"),
                        (locked_name, f"{locked_name}_Withheld"),
                        (locked_name, "Empty_SuffixOnly"),
                        (locked_name, "Vis_Only_k0"),
                        (locked_name, "C-OBS_k4"),
                        (locked_name, "C-RND_k4"),
                        ("C-OBS_k4", "Full_Native_P"),
                        ("C-OBS_k4", "C-OBS_k4_Frozen"),
                        ("Vis_Only_k0", "Full_Native_P"),
                        ("Vis_Only_k0", "Vis_Only_k0_Frozen"),
                        ("C-OBS_k16", "Full_Native_P"),
                        ("C-OBS_k16", "C-PCA_k16"),
                        ("C-OBS_k16", "C-RND_k16"),
                        ("C-OBS_k16", "RndNormMatch_C-OBS_k16"),
                        ("C-PCA_k16", "RndNormMatch_C-PCA_k16"),
                        ("C-OBS_k64", "Full_Native_P"),
                        ("C-OBS_k64", "RndNormMatch_C-OBS_k64"),
                        ("LR_SVD_H0_r1", "Full_Native_P"),
                        ("LR_SVD_H0_r2", "Full_Native_P"),
                        ("Full_Radial_c2.5", "Full_Native_P"),
                        ("Full_Radial_c2.5", "RndNormMatch_Full_Radial_c2.5"),
                        ("C-PCA_k16_c2.5", "C-PCA_k16"),
                        ("C-OBS_k16_c2.5", "C-OBS_k16"),
                    ]
                    for a1, a2 in pairs_to_test:
                        for met in ("unr_acc", "unr_cll", "det_cll"):
                            v1, v2 = br_raw[a1][met], br_raw[a2][met]
                            tag = f"{a1}_minus_{a2}__{met}"
                            boots[tag] = {
                                "raw_diff": round(float(np.mean(v1 - v2)), 6),
                                "cluster": _cluster_boot_ni(v1, v2, r_idxs),
                            }
                            if has_g1:
                                boots[tag]["cluster_orig_rule"] = _cluster_boot_ni(v1, v2, orig_r_idxs)

                    branch_res[br_name] = {"arms": br_arms, "contrasts_4000": boots}
                    branch_raw[br_name] = br_raw

                matched_results[sd][cname] = branch_res
                raw_eval_cache[sd][cname] = {"variants": variants, "branch_raw": branch_raw}

        # Gate 13 Compression Economics & Amortization Table
        econ_rows = []
        for k in (0, 4, 8, 16, 29, 32, 64, 246):
            cb = 40 + 4 * k
            bb = 1024 * k
            sav_coeff = 1024 - cb
            n_amort_coeff_only = round(bb / sav_coeff, 2) if sav_coeff > 0 else None
            # With 28B header (K) or 64B header (G1) vs 1024 + 28 / 1024 + 64
            econ_rows.append({
                "k": k,
                "coeff_bytes": cb,
                "packet_bytes_canon": cb + 28,
                "packet_bytes_g1": cb + 64,
                "coeff_reduction_pct": round(100.0 * sav_coeff / 1024.0, 2),
                "dev_basis_bytes": bb,
                "reader_basis_V_bytes": 10240,
                "amortize_n_episodes_dev_basis_only": n_amort_coeff_only,
                "amortize_n_episodes_dev_plus_V": round((bb + 10240) / sav_coeff, 2) if sav_coeff > 0 else None,
                "runtime_full_P_bytes": 1024,
                "runtime_resident_approx_bytes": 193088,
            })
        for r in (1, 2, 4, 8):
            cb_h0 = 40 + 128 * r
            econ_rows.append({
                "LR_SVD_H0_r": r,
                "coeff_bytes": cb_h0,
                "packet_bytes_canon": cb_h0 + 28,
                "coeff_reduction_pct": round(100.0 * (1024 - cb_h0) / 1024.0, 2),
                "dev_basis_bytes": 0,
                "amortize_n_episodes_dev_basis_only": (1 if cb_h0 < 1024 else None),
            })

        led = wd.finish(status="succeeded")

        (EXP_C3_DIR / "H0-COMPRESSION-PARITY-RESULTS.json").write_text(json.dumps({
            "run_id": "FPI-00-0B2BIII-C-MINADAPT-V01",
            "h0_prob_tol": H0_PROB_TOL,
            "by_seed_and_population": h0_parity_out,
            "ledger_entry": led,
        }, indent=2), encoding="utf-8")

        (EXP_C3_DIR / "ADAPTIVE-COMPRESSION-MATCHED-RESULTS.json").write_text(json.dumps({
            "run_id": "FPI-00-0B2BIII-C-MINADAPT-V01",
            "locked_prospective_candidate": locked_name,
            "gf3_exact_incumbent": gf3_ref,
            "gate13_economics_table": econ_rows,
            "results": matched_results,
            "ledger_entry": led,
        }, indent=2), encoding="utf-8")

        with open(C3_CACHE_DIR / "gates10_14_cache.pkl", "wb") as fh:
            pickle.dump({"raw_eval_cache": raw_eval_cache, "econ_rows": econ_rows, "gf3_ref": gf3_ref, "matched_results": matched_results}, fh, protocol=pickle.HIGHEST_PROTOCOL)

        # Print concise headline table for locked C-PCA_k4 vs comparators
        headline = {}
        for sd in ("20261204", "20261205"):
            headline[sd] = {}
            for cn in ("Pop_K_Canon_216", "Pop_G_Coord_85"):
                ar = matched_results[sd][cn]["Resolving"]["arms"]
                headline[sd][cn] = {
                    ak: {
                        "unr_acc": ar[ak]["boundaries"]["B4"]["initially_unresolved_8q"]["acc"],
                        "unr_cll": ar[ak]["boundaries"]["B4"]["initially_unresolved_8q"]["cll"],
                        "det_dH0": ar[ak]["boundaries"]["B4"]["initially_determined_8q"]["cll_delta_vs_H0"],
                        "p_norm_B0": ar[ak]["p_norm_B0"],
                        "clips": ar[ak]["total_clips"],
                    }
                    for ak in ("Full_Native_P", "Empty_SuffixOnly", "Vis_Only_k0", "C-PCA_k4", "C-OBS_k4", "C-RND_k4", "C-PCA_k16", "C-OBS_k16", "C-RND_k16", "RndNormMatch_C-OBS_k16", "LR_SVD_H0_r1", "LR_SVD_H0_r2", "Full_Radial_c2.5", "C-PCA_k4_Frozen")
                }
        print("III-C GATES 10-14 PASS:", json.dumps({"locked": locked_name, "headline_resolving": headline, "cum_cpu_s": led["cum_cpu_s"]}, indent=2))
    except Exception as exc:
        wd.finish(status="failed", error_msg=str(exc))
        raise


if __name__ == "__main__":
    main()
