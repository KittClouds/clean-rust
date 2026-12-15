"""
FPI-00 Stage 0B.2B-III-C · Gates 01-06:
  - Gate 01: Frozen Host Custody (`K_M11_s20261204_u300`, `K_M11_s20261205_u300`)
  - Gate 02: Population Lock (`Pop_K_Canon_216`, `Pop_G_Coord_85`, `ALIGN_FIT` 584, `ALIGN_CHECK` 115, zero eval/TRAIN overlap)
  - Gate 03: Clean-H0 Rank-4 Prefix + 4-Step Suffix Continuation Bank Strictly on `TRAIN` (`ALIGN_FIT` & `ALIGN_CHECK`)
  - Gate 04: Reader-Exact Orthonormal Row-Space Basis V in R^{256x10} and Nullspace Projector N_A = I - V V^T
  - Gate 05: Developmental Observability Basis (`C-OBS`) from `M_dev = O_TRAIN @ N_A` under Common `sigma_max(O_TRAIN)` Scaling
  - Gate 06: Ordinary Comparators (`C-PCA`, `C-RND`) + `ALIGN_CHECK` Energy & Developmental Residual Diagnostics

Outputs:
  - EXP_C3_DIR / COMPRESSION-CALIBRATION-POPULATION-LOCK.json
  - EXP_C3_DIR / SHARED-COMPRESSION-BASIS-RECEIPTS.json
  - C3_CACHE_DIR / gates01_06_cache.pkl
"""
from __future__ import annotations

import json
import pickle
import sys
from pathlib import Path
from typing import Any, Dict, List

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
    H1_CACHE_DIR,
    eval_clean_p_only_query,
    extract_reader_system,
    gf3_rref_rank,
    rowmajor_F_from_R,
    rowmajor_R_from_step,
    run_continuation_trajectory_batch,
    sha256_file,
    vec_row,
)
from comp_pilot_models import CompositionalPlasticCTM  # noqa: E402
from fpi_0a3t_env import configure_cpu_process, sample_process_tree_rss_mib  # noqa: E402
from fpi_0b2a_models import model_state_sha256  # noqa: E402
from h1_core import build_observability_matrix_single  # noqa: E402
from run_h1_gates08_12_same_host import _clean_init  # noqa: E402


K_DIMS = (0, 4, 8, 16, 29, 32, 64, 246)


def _enforce_null_orthonormal(vecs: np.ndarray, V: np.ndarray, N_A: np.ndarray) -> np.ndarray:
    """Project columns into ker(A) = range(N_A) and QR-orthonormalize strictly (`246` columns)."""
    M = N_A @ vecs  # [256, >=246]
    Q_all, _ = np.linalg.qr(M, mode="reduced")
    # Also ensure zero residual drift by running two Gram-Schmidt steps against V + QR
    Q = Q_all[:, :246].copy()
    Q = Q - V @ (V.T @ Q)
    Q, _ = np.linalg.qr(Q, mode="reduced")
    assert Q.shape == (256, 246)
    assert float(np.max(np.abs(Q.T @ Q - np.eye(246)))) < 1e-11
    assert float(np.max(np.abs(V.T @ Q))) < 1e-11
    return Q


def _spectrum_stats(s: np.ndarray, *, ref_s0: float) -> Dict[str, Any]:
    s = np.asarray(s, dtype=np.float64)
    total_e = float(np.sum(s ** 2))
    eff_rank = float(np.sum(s) ** 2 / max(total_e, 1e-30))
    return {
        "dim": int(len(s)),
        "ref_sigma_max": round(float(ref_s0), 6),
        "sigma_0": round(float(s[0]), 6) if len(s) else 0.0,
        "sigma_last_nonzero_246": round(float(s[245]), 8) if len(s) >= 246 else round(float(s[-1]), 8),
        "rank_common_1e4": int(np.sum(s > 1e-4 * ref_s0)),
        "rank_common_1e8": int(np.sum(s > 1e-8 * ref_s0)),
        "rank_common_1e12": int(np.sum(s > 1e-12 * ref_s0)),
        "rank_self_1e4": int(np.sum(s > 1e-4 * s[0])) if len(s) and s[0] > 0 else 0,
        "eff_participation_rank": round(eff_rank, 4),
        "top8_sv": [round(float(x), 6) for x in s[:8]],
        "cum_energy_at_k": {
            str(k): round(float(np.sum(s[:k] ** 2) / max(total_e, 1e-30)), 6)
            for k in K_DIMS
        },
    }


def main() -> None:
    configure_cpu_process(threads=2)
    base_rss = sample_process_tree_rss_mib()["total_rss_mib"]
    wd = C3Watchdog(stage_name="Gates01_06_Hosts_Populations_And_Bases", base_rss_mib=base_rss)
    wd.start()
    try:
        with open(CAMP3_CACHE_DIR / "preflight_cache.pkl", "rb") as fh:
            pre = pickle.load(fh)
        with open(CAMP3_CACHE_DIR / "pops_and_traces.pkl", "rb") as fh:
            pat3 = pickle.load(fh)
        with open(H1_CACHE_DIR / "pops_h1_cache.pkl", "rb") as fh:
            h1_pc = pickle.load(fh)

        # Gate 01: Frozen host verification + Gate 04 reader basis V in R^{256 x 10}
        mods: Dict[str, CompositionalPlasticCTM] = {}
        readers: Dict[str, Dict[str, Any]] = {}
        V_bases: Dict[str, np.ndarray] = {}
        host_custody: Dict[str, Any] = {}

        for sd in ("20261204", "20261205"):
            fk = f"K_M11_s{sd}_u300"
            info = pre["principal_ckpts"][fk]
            p = Path(info["path"])
            f_sha = sha256_file(p)
            assert f_sha == info["file_sha256"]
            m = CompositionalPlasticCTM("M11", seed=int(sd))
            m.load_state_dict(torch.load(p, map_location="cpu", weights_only=True))
            m.eval()
            m_sha = model_state_sha256(m)
            assert m_sha == info["model_state_sha256"]
            rd = extract_reader_system(m)
            assert rd["rank"] == 10 and rd["nullity"] == 246
            V = rd["Vt"][:10].T.copy()  # [256, 10]
            orth_v = float(np.max(np.abs(V.T @ V - np.eye(10))))
            null_leak = float(np.max(np.abs(rd["A"] @ rd["N_null"])))
            pi_err = float(np.max(np.abs(V @ V.T - rd["P_row_proj"])))
            assert orth_v < 1e-12 and null_leak < 1e-11 and pi_err < 1e-11
            mods[sd] = m
            readers[sd] = rd
            V_bases[sd] = V
            host_custody[sd] = {
                "ckpt_key": fk,
                "path": str(p),
                "file_sha256": f_sha,
                "model_state_sha256": m_sha,
                "reader_rank": 10,
                "reader_nullity": 246,
                "reader_cond": round(float(rd["cond"]), 4),
                "V_orth_err": orth_v,
                "A_N_leak_err": null_leak,
                "Pi_vis_parity_err": pi_err,
            }

        # Gate 02 & 03: Disjoint Population Lock + Rank-4 Clean Prefix Suffix Trajectories (`TRAIN`)
        pop_K = h1_pc["pop_K"]
        pop_G = h1_pc["pop_G"]
        fit_all = pat3["pop_A_fit"]
        chk_all = pat3["pop_A_check"]

        fit_rules = {int(e["orig_rule_idx"]) for e in fit_all}
        chk_rules = {int(e["orig_rule_idx"]) for e in chk_all}
        k_rules = {int(e["orig_rule_idx"]) for e in pop_K}
        g_orig_rules = {int(e["orig_rule_idx"]) for e in pop_G}
        g_tr_rules = {int(e["rule_idx"]) for e in pop_G}
        assert len(fit_rules & chk_rules) == 0
        assert len((fit_rules | chk_rules) & (k_rules | g_orig_rules | g_tr_rules)) == 0

        def _prepare_train_rank4(eps: List[Dict[str, Any]], tr04: Dict[str, Any], tr05: Dict[str, Any]) -> Dict[str, Any]:
            idx_r4 = [i for i, e in enumerate(eps) if gf3_rref_rank(np.array([list(x) + [1] for x, _ in e["supp_xy"][:4]])) == 4]
            sub = [eps[i] for i in idx_r4]
            P4_04 = tr04["P_before"][idx_r4, 4].astype(np.float32)
            P4_05 = tr05["P_before"][idx_r4, 4].astype(np.float32)
            # Audit continuation suffix rank (steps 4..7) & clean-H0 rollout
            suff_seq = [e["supp_xy"][4:8] for e in sub]
            suff_ranks = [gf3_rref_rank(np.array([list(x) + [1] for x, _ in sq])) for sq in suff_seq]
            qx = torch.from_numpy(np.array([e["qry_pts"] for e in sub], dtype=np.int64))
            N_sub = len(sub)

            tr_c04 = run_continuation_trajectory_batch(mods["20261204"], suff_seq, qx, readers["20261204"], init_state=_clean_init(64, N_sub, torch.from_numpy(P4_04)), capture_step_tensors=True)
            tr_c05 = run_continuation_trajectory_batch(mods["20261205"], suff_seq, qx, readers["20261205"], init_state=_clean_init(64, N_sub, torch.from_numpy(P4_05)), capture_step_tensors=True)

            return {
                "indices": idx_r4,
                "n_episodes": N_sub,
                "n_unique_rules": len({int(e["orig_rule_idx"]) for e in sub}),
                "suff_rank_min_max": [int(min(suff_ranks)), int(max(suff_ranks))],
                "eps": sub,
                "qx": qx,
                "P_pref": {"20261204": P4_04, "20261205": P4_05},
                "tr_clean": {"20261204": tr_c04, "20261205": tr_c05},
            }

        train_fit = _prepare_train_rank4(fit_all, pat3["tr_fit_04"], pat3["tr_fit_05"])
        train_chk = _prepare_train_rank4(chk_all, pat3["tr_chk_04"], pat3["tr_chk_05"])

        # Gates 05 & 06: Construct C-OBS, C-PCA, C-RND per seed strictly from ALIGN_FIT (zero Check/TUNE leak!)
        bases_by_seed: Dict[str, Any] = {}
        basis_receipts: Dict[str, Any] = {}

        for sd in ("20261204", "20261205"):
            rd = readers[sd]
            A_s = rd["A"]       # [10, 256]
            V = V_bases[sd]     # [256, 10]
            N_A = rd["N_null"]  # [256, 256]

            # 1) Build exact finite-horizon forced observability stack O_TRAIN on all 584 ALIGN_FIT trajectories
            # Wait: stacking [A; A F_1; A F_2 F_1; A F_3 F_2 F_1; A F_4 F_3 F_2 F_1] per trajectory -> (50*584, 256)
            tr_fit_s = train_fit["tr_clean"][sd]
            N_fit = train_fit["n_episodes"]
            O_fit_blocks = np.empty((N_fit * 50, 256), dtype=np.float64)
            for i in range(N_fit):
                F_seq = []
                for t in range(4):
                    z_t = tr_fit_s["steps"][t]["z"][i]
                    al_t = float(tr_fit_s["steps"][t]["alpha"][i])
                    R_t, _ = rowmajor_R_from_step(z_t, al_t)
                    F_seq.append(rowmajor_F_from_R(R_t))
                O_map = build_observability_matrix_single(A_s, F_seq)
                O_fit_blocks[50 * i : 50 * (i + 1)] = O_map[4]

            M_dev_fit = O_fit_blocks @ N_A  # [29200, 256]
            _, s_O_fit, _ = np.linalg.svd(O_fit_blocks, full_matrices=False)
            _, s_M_fit, Vt_M_fit = np.linalg.svd(M_dev_fit, full_matrices=False)
            sigma_max_O = float(s_O_fit[0])
            U_obs = _enforce_null_orthonormal(Vt_M_fit[:246].T, V, N_A)

            # Build O_CHECK stack strictly for Gate 05 developmental-residual validation (not basis fitting!)
            tr_chk_s = train_chk["tr_clean"][sd]
            N_chk = train_chk["n_episodes"]
            O_chk_blocks = np.empty((N_chk * 50, 256), dtype=np.float64)
            for i in range(N_chk):
                F_seq = []
                for t in range(4):
                    z_t = tr_chk_s["steps"][t]["z"][i]
                    al_t = float(tr_chk_s["steps"][t]["alpha"][i])
                    R_t, _ = rowmajor_R_from_step(z_t, al_t)
                    F_seq.append(rowmajor_F_from_R(R_t))
                O_chk_blocks[50 * i : 50 * (i + 1)] = build_observability_matrix_single(A_s, F_seq)[4]
            M_dev_chk = O_chk_blocks @ N_A  # [5750, 256]

            # 2) C-PCA: Uncentered SVD of acquired TRAIN-FIT nullspace vectors p_null = N_A p
            P_fit_vecs = vec_row(train_fit["P_pref"][sd].astype(np.float64))  # [584, 256]
            P_fit_null = P_fit_vecs @ N_A.T
            _, s_pca_fit, Vt_pca_fit = np.linalg.svd(P_fit_null, full_matrices=False)
            U_pca = _enforce_null_orthonormal(Vt_pca_fit[:246].T, V, N_A)

            # 3) C-RND: Prospectively seeded random orthonormal basis in ker(A)
            rng = np.random.default_rng(20267001 + int(sd[-2:]))
            G_rnd = rng.standard_normal((256, 246))
            U_rnd = _enforce_null_orthonormal(G_rnd, V, N_A)

            # 4) Verify ALIGN_FIT & ALIGN_CHECK energy & developmental residual across k in K_DIMS
            P_chk_vecs = vec_row(train_chk["P_pref"][sd].astype(np.float64))  # [115, 256]
            P_chk_null = P_chk_vecs @ N_A.T
            norm_sq_chk_null = float(np.sum(P_chk_null ** 2))
            dev_chk_all_e = float(np.sum((P_chk_null @ M_dev_chk.T) ** 2))

            # Verify Gate 04 clean FP32 p_vis parity on ALIGN_CHECK
            p_vis_chk = (P_chk_vecs @ (V @ V.T)).reshape(N_chk, 16, 16).astype(np.float32)
            _, _, qp_full_chk = eval_clean_p_only_query(mods[sd], torch.from_numpy(train_chk["P_pref"][sd]), train_chk["qx"])
            _, _, qp_vis_chk = eval_clean_p_only_query(mods[sd], torch.from_numpy(p_vis_chk), train_chk["qx"])
            vis_h0_err = float(torch.max(torch.abs(qp_full_chk - qp_vis_chk)).item())
            assert vis_h0_err < 1e-6

            chk_sweep: Dict[str, Any] = {}
            for bname, U_mat in (("C-OBS", U_obs), ("C-PCA", U_pca), ("C-RND", U_rnd)):
                chk_sweep[bname] = {}
                for k in K_DIMS:
                    Uk = U_mat[:, :k]
                    # Residual null vector (I - Uk Uk^T) p_null
                    proj_null = (P_chk_null @ Uk) @ Uk.T if k > 0 else np.zeros_like(P_chk_null)
                    res_null = P_chk_null - proj_null
                    captured_energy = float(np.sum(proj_null ** 2) / max(norm_sq_chk_null, 1e-30))
                    # Developmental residual on TRAIN-CHECK M_dev_chk
                    dev_res_ratio = float(np.sqrt(np.sum((res_null @ M_dev_chk.T) ** 2) / max(dev_chk_all_e, 1e-30)))
                    chk_sweep[bname][str(k)] = {
                        "null_energy_captured": round(captured_energy, 6),
                        "chk_dev_observability_rel_residual": round(dev_res_ratio, 6),
                    }

            bases_by_seed[sd] = {
                "V": V,
                "N_A": N_A,
                "U_obs": U_obs,
                "U_pca": U_pca,
                "U_rnd": U_rnd,
                "sigma_max_O": sigma_max_O,
            }
            basis_receipts[sd] = {
                "O_TRAIN_spectrum": _spectrum_stats(s_O_fit, ref_s0=sigma_max_O),
                "M_dev_null_spectrum": _spectrum_stats(s_M_fit, ref_s0=sigma_max_O),
                "PCA_null_fit_spectrum": _spectrum_stats(s_pca_fit, ref_s0=float(s_pca_fit[0])),
                "p_vis_ALIGN_CHECK_H0_max_prob_diff": vis_h0_err,
                "ALIGN_CHECK_null_and_dev_sweep": chk_sweep,
                "basis_sha256": {
                    "V": sha256_file(Path(host_custody[sd]["path"])),  # also hash matrix bytes cleanly below
                    "V_bytes_sha256": __import__("hashlib").sha256(np.ascontiguousarray(V, dtype=np.float32).tobytes()).hexdigest(),
                    "U_obs_bytes_sha256": __import__("hashlib").sha256(np.ascontiguousarray(U_obs, dtype=np.float32).tobytes()).hexdigest(),
                    "U_pca_bytes_sha256": __import__("hashlib").sha256(np.ascontiguousarray(U_pca, dtype=np.float32).tobytes()).hexdigest(),
                    "U_rnd_bytes_sha256": __import__("hashlib").sha256(np.ascontiguousarray(U_rnd, dtype=np.float32).tobytes()).hexdigest(),
                },
            }

        led = wd.finish(status="succeeded")

        pop_lock = {
            "run_id": "FPI-00-0B2BIII-C-MINADAPT-V01",
            "host_custody": host_custody,
            "population_lock": {
                "eval_Pop_K_Canon_216": len(pop_K),
                "eval_Pop_G_Coord_85": len(pop_G),
                "train_align_fit_rank4": train_fit["n_episodes"],
                "train_align_fit_rules": train_fit["n_unique_rules"],
                "train_align_fit_suff_rank_min_max": train_fit["suff_rank_min_max"],
                "train_align_check_rank4": train_chk["n_episodes"],
                "train_align_check_rules": train_chk["n_unique_rules"],
                "train_align_check_suff_rank_min_max": train_chk["suff_rank_min_max"],
                "train_vs_eval_rule_overlap": 0,
                "dev_confirm_54_sealed_untouched": True,
                "cross_seed_transport_disabled": True,
            },
            "ledger_entry": led,
        }
        (EXP_C3_DIR / "COMPRESSION-CALIBRATION-POPULATION-LOCK.json").write_text(json.dumps(pop_lock, indent=2), encoding="utf-8")

        basis_out = {
            "run_id": "FPI-00-0B2BIII-C-MINADAPT-V01",
            "k_grid": list(K_DIMS),
            "common_scaling_note": "O_TRAIN and M_dev=O_TRAIN @ N_A share sigma_max(O_TRAIN) denominator (`rank_common_1e4`); self-relative ranks shown separately (`rank_self_1e4`).",
            "by_seed": basis_receipts,
            "ledger_entry": led,
        }
        (EXP_C3_DIR / "SHARED-COMPRESSION-BASIS-RECEIPTS.json").write_text(json.dumps(basis_out, indent=2), encoding="utf-8")

        with open(C3_CACHE_DIR / "gates01_06_cache.pkl", "wb") as fh:
            pickle.dump(
                {
                    "host_custody": host_custody,
                    "train_fit": train_fit,
                    "train_chk": train_chk,
                    "bases_by_seed": bases_by_seed,
                    "basis_receipts": basis_receipts,
                },
                fh,
                protocol=pickle.HIGHEST_PROTOCOL,
            )

        print("III-C GATES 01-06 PASS:", json.dumps({
            "rank_common_1e4": {
                sd: {
                    "O": basis_receipts[sd]["O_TRAIN_spectrum"]["rank_common_1e4"],
                    "M_dev_common": basis_receipts[sd]["M_dev_null_spectrum"]["rank_common_1e4"],
                    "M_dev_eff_rank": basis_receipts[sd]["M_dev_null_spectrum"]["eff_participation_rank"],
                    "PCA_eff_rank": basis_receipts[sd]["PCA_null_fit_spectrum"]["eff_participation_rank"],
                }
                for sd in ("20261204", "20261205")
            },
            "ALIGN_CHECK_sweep_04": {
                b: {str(k): basis_receipts["20261204"]["ALIGN_CHECK_null_and_dev_sweep"][b][str(k)] for k in (0, 4, 8, 16, 29, 32, 64)}
                for b in ("C-OBS", "C-PCA", "C-RND")
            },
            "cum_cpu_s": led["cum_cpu_s"],
        }, indent=2))
    except Exception as exc:
        wd.finish(status="failed", error_msg=str(exc))
        raise


if __name__ == "__main__":
    main()
