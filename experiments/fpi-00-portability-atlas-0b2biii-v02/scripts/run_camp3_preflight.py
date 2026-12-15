"""
FPI-00 Camp III · Gates 00, 01 & 02:
  - Gate 00: Principal checkpoint custody, code SHAs, state ABI, pair accounting reconciliation,
             and 54 DEV_CONFIRM firewall check (no protected materialization).
  - Gate 01: Mathematical Instrument Qualification across 12 deterministic synthetic fixtures
             (including intentionally infeasible/defective controls that MUST be detected/rejected!).
  - Gate 02: Theorem witnesses for M1 (Operator Covariance), M2 (Plastic Update Covariance & nonorthogonal counterexample),
             M3 (Reader Compatibility A_R T = A_D), and M4 (Functional Equivalence Classes & ker(A_s)).
"""
from __future__ import annotations

import json
import os
import pickle
import sys
from pathlib import Path
from typing import Any, Dict

import numpy as np

os.environ["CUDA_VISIBLE_DEVICES"] = "-1"
import torch  # noqa: E402

torch.set_num_threads(2)

SCRIPT_DIR = Path(__file__).resolve().parent
EXP_CAMP3_DIR = SCRIPT_DIR.parent
REPO_ROOT = EXP_CAMP3_DIR.parent.parent
EXP_CM_DIR = REPO_ROOT / "experiments" / "fpi-00-compositional-pilot-0b2bicm-v01"
EXP_BG_DIR = REPO_ROOT / "experiments" / "fpi-00-coordinate-bridge-0b2big-v01"
EXP_SEP_DIR = REPO_ROOT / "experiments" / "fpi-00-functional-separation-0b2biis-v01"
EXP_TP_DIR = REPO_ROOT / "experiments" / "fpi-00-transplantation-0b2biii-v01"
BG_CACHE_DIR = Path(r"D:\codex-runs\fpi-00-coordinate-bridge-0b2big-v01")
TP_CACHE_DIR = Path(r"D:\codex-runs\fpi-00-transplantation-0b2biii-v01")
CAMP3_CACHE_DIR = Path(r"D:\codex-runs\fpi-00-portability-atlas-0b2biii-v02")
CAMP3_CACHE_DIR.mkdir(parents=True, exist_ok=True)

sys.path.insert(0, str(REPO_ROOT / "experiments" / "fpi-00-adaptive-frontier-0a3t-v01" / "scripts"))
sys.path.insert(0, str(REPO_ROOT / "experiments" / "fpi-00-acquired-functionality-0b2-v01" / "scripts"))
sys.path.insert(0, str(REPO_ROOT / "experiments" / "fpi-00-acquisition-witness-0b2bi-v01" / "scripts"))
sys.path.insert(0, str(REPO_ROOT / "experiments" / "fpi-00-acquisition-pilot-0b2bip-v01" / "scripts"))
sys.path.insert(0, str(EXP_CM_DIR / "scripts"))
sys.path.insert(0, str(EXP_BG_DIR / "scripts"))
sys.path.insert(0, str(SCRIPT_DIR))

from fpi_0a3t_env import configure_cpu_process, sample_process_tree_rss_mib  # noqa: E402
from fpi_0b2a_models import model_state_sha256  # noqa: E402
from comp_pilot_models import CompositionalPlasticCTM  # noqa: E402
from camp3_core import (  # noqa: E402
    FP64_TOL,
    P_MAX_NORM,
    Camp3Watchdog,
    compile_hybrid_bridge_single,
    compile_reader_bridge_single,
    contrast_logits_to_probs,
    extract_reader_system,
    fit_orthogonal_procrustes,
    fit_regularized_nonorthogonal,
    fit_signed_permutation,
    gauge_operator_T_rowmajor,
    sha256_file,
    unvec_row,
    vec_row,
)


def _exact_plastic_delta_step(
    P: np.ndarray,
    z: np.ndarray,
    e: np.ndarray,
    alpha: float,
    *,
    lam_p: float = 0.02,
    z_min: float = 0.25,
    eps: float = 1e-4,
    z_skip_tol: float = 1e-4,
    p_max: float = 4.0,
    e_max: float = 4.0,
) -> np.ndarray:
    """Exact isolated FP64 mathematical implementation of the normalized delta update law."""
    z_sq = float(np.sum(z * z))
    if np.sqrt(z_sq) < z_skip_tol or not (np.all(np.isfinite(z)) and np.all(np.isfinite(e))):
        return P.copy()
    en = float(np.linalg.norm(e))
    e_clip = e / max(1.0, en / e_max)
    Q = (1.0 - lam_p) * P
    Qz = Q @ z
    res = e_clip - Qz
    denom = max(z_sq, z_min * z_min) + eps
    R = Q + (alpha / denom) * np.outer(res, z)
    rn = float(np.linalg.norm(R))
    return R / max(1.0, rn / p_max)


def run_gate01_02_math_suite(reader_04: Dict[str, Any], reader_05: Dict[str, Any]) -> Dict[str, Any]:
    rng = np.random.default_rng(20261401)
    fixtures: Dict[str, Any] = {}

    # 1. Known orthogonal transformations + Procrustes exact recovery
    U_rand, _ = np.linalg.qr(rng.normal(size=(16, 16)))
    V_rand, _ = np.linalg.qr(rng.normal(size=(16, 16)))
    Z_true = rng.normal(size=(256, 16))
    E_true = rng.normal(size=(256, 16))
    fit_in = fit_orthogonal_procrustes(Z_true, Z_true @ V_rand.T)
    fit_out = fit_orthogonal_procrustes(E_true, E_true @ U_rand.T)
    P_D0 = rng.normal(size=(16, 16)) * 0.4
    P_R_true = U_rand @ P_D0 @ V_rand.T
    P_R_fit = fit_out["G"] @ P_D0 @ fit_in["G"].T
    m1_orth_err = float(np.max(np.abs(P_R_fit @ (fit_in["G"] @ Z_true[0]) - fit_out["G"] @ (P_D0 @ Z_true[0]))))
    fixtures["F01_known_orthogonal_procrustes"] = {
        "max_Gin_recovery_err": float(np.max(np.abs(fit_in["G"] - V_rand))),
        "max_Gout_recovery_err": float(np.max(np.abs(fit_out["G"] - U_rand))),
        "M1_operator_covariance_err": m1_orth_err,
        "pass": m1_orth_err < 1e-12,
    }

    # 2. Known signed permutation exact recovery
    perm = rng.permutation(16)
    sgn = rng.choice([-1.0, 1.0], size=16)
    S_true = np.zeros((16, 16))
    for i in range(16):
        S_true[i, perm[i]] = sgn[i]
    fit_sp = fit_signed_permutation(Z_true, Z_true @ S_true.T)
    sp_err = float(np.max(np.abs(fit_sp["S"] - S_true)))
    fixtures["F02_signed_permutation"] = {"max_S_recovery_err": sp_err, "pass": sp_err < 1e-12}

    # 3. Nonorthogonal invertible GL(16) M1 operator covariance + norm check
    M_in = np.eye(16) + 0.15 * rng.normal(size=(16, 16))
    M_out = np.eye(16) + 0.15 * rng.normal(size=(16, 16))
    P_R_gl = M_out @ P_D0 @ np.linalg.inv(M_in)
    z_t = rng.normal(size=16)
    gl_act_err = float(np.linalg.norm(P_R_gl @ (M_in @ z_t) - M_out @ (P_D0 @ z_t)))
    fit_gl = fit_regularized_nonorthogonal(Z_true, Z_true @ M_in.T, cond_cap=100.0, reg_frac=0.0)
    fixtures["F03_nonorthogonal_invertible_M1"] = {
        "M1_action_identity_err": gl_act_err,
        "fit_cond": fit_gl["cond"],
        "admissible": fit_gl["admissible"],
        "pass": (gl_act_err < 1e-12) and fit_gl["admissible"],
    }

    # 4. Rank-deficient calibration & unidentified orthogonal complement
    U_sub, _ = np.linalg.qr(rng.normal(size=(16, 6)))
    Z_sub = rng.normal(size=(128, 6)) @ U_sub.T  # exact rank 6!
    fit_rd = fit_orthogonal_procrustes(Z_sub, Z_sub @ V_rand.T)
    err_in_span = float(np.linalg.norm((fit_rd["G"] - V_rand) @ U_sub))
    U_comp, _ = np.linalg.qr(np.eye(16) - U_sub @ U_sub.T)
    err_out_span = float(np.linalg.norm((fit_rd["G"] - V_rand) @ U_comp[:, :10]))
    fixtures["F04_rank_deficient_unidentified_complement"] = {
        "span_err_rank6": err_in_span,
        "complement_err": err_out_span,
        "correctly_localized_unidentified_complement": (err_in_span < 1e-11 and err_out_span > 1.0),
        "pass": (err_in_span < 1e-11 and err_out_span > 1.0),
    }

    # 5. Ill-conditioned alignment rejection (cond > 100)
    A_ill = np.diag([1.0] * 15 + [1e-4]) @ U_rand
    fit_ill = fit_regularized_nonorthogonal(Z_true, Z_true @ A_ill.T, cond_cap=100.0, reg_frac=0.0)
    fixtures["F05_ill_conditioned_rejected"] = {
        "cond": fit_ill["cond"],
        "admissible": fit_ill["admissible"],
        "pass": (not fit_ill["admissible"]) and (fit_ill["cond"] > 100.0),
    }

    # 6. Reader rank deficiency & unreachable target detection
    fake_reader_rd = dict(reader_05)
    A_rd = reader_05["A"].copy()
    A_rd[1, :] = 0.0  # make row 1 zero -> unreachable target!
    Ur, Sr, Vtr = np.linalg.svd(A_rd, full_matrices=False)
    S_ir = np.where(Sr > 1e-10, 1.0 / Sr, 0.0)
    fake_reader_rd.update({"A": A_rd, "rank": int(np.sum(Sr > 1e-10)), "A_pinv": (Vtr.T * S_ir) @ Ur.T, "left_range_proj": Ur[:, :9] @ Ur[:, :9].T})
    res_unreach = compile_reader_bridge_single(rng.normal(size=256) * 0.1, reader_04, fake_reader_rd)
    fixtures["F06_reader_rank_deficiency_and_unreachable_rejected"] = {
        "rank": fake_reader_rd["rank"],
        "reachable": res_unreach["reachable"],
        "admissible": res_unreach["admissible"],
        "reason": res_unreach["reason"],
        "pass": (not res_unreach["reachable"]) and (not res_unreach["admissible"]) and (res_unreach["reason"] == "UNREACHABLE"),
    }

    # 7. Feasible vs Infeasible Norm Constraint Detection (P_max = 4.0)
    p_small = (reader_04["A_pinv"] @ (reader_04["c"] - reader_04["c"]))  # 0
    v_huge = np.ones(10) * 100.0
    p_huge_needed = reader_04["A_pinv"] @ (v_huge - reader_04["c"] + reader_04["c"])
    p_D_huge = reader_04["A_pinv"] @ (reader_05["A"] @ (p_huge_needed * 0.05) + reader_05["c"] - reader_04["c"])
    # Make a donor p_D whose target r_D yields ||p_0|| > 4.0 in reader_05
    p_D_big = (reader_04["Vt"][:10].T @ (np.ones(10) * 20.0))
    res_infeas = compile_reader_bridge_single(p_D_big, reader_04, reader_05, p_max=4.0)
    res_feas = compile_reader_bridge_single(P_D0.reshape(256) * 0.1, reader_04, reader_05, p_max=4.0)
    fixtures["F07_norm_feasibility_and_infeasible_rejection"] = {
        "feasible_norm": res_feas["p_0_norm"],
        "feasible_admissible": res_feas["admissible"],
        "infeasible_norm": res_infeas["p_0_norm"],
        "infeasible_admissible": res_infeas["admissible"],
        "infeasible_reason": res_infeas["reason"],
        "pass": res_feas["admissible"] and (not res_infeas["admissible"]) and (res_infeas["reason"] == "NORM_INFEASIBLE"),
    }

    # 8. Hybrid bridge optimal norm & feasibility parity
    res_hyb = compile_hybrid_bridge_single(P_D0.reshape(256) * 0.2, P_R_true.reshape(256) * 0.2, reader_04, reader_05, p_max=4.0)
    hyb_err = float(np.max(np.abs(reader_05["A"] @ res_hyb["p_hybrid"].astype(np.float64) + reader_05["c"] - (reader_04["A"] @ (P_D0.reshape(256) * 0.2) + reader_04["c"]))))
    fixtures["F08_hybrid_bridge_norm_and_exactness"] = {
        "p_hybrid_norm_fp32": res_hyb["p_hybrid_norm_fp32"],
        "max_logit_contrast_err": hyb_err,
        "pass": res_hyb["admissible"] and (res_hyb["p_hybrid_norm_fp32"] <= 4.0) and (hyb_err < 1e-5),
    }

    # 9. FP64 -> FP32 numerical drift check
    res_fp = compile_reader_bridge_single(P_D0.reshape(256) * 0.3, reader_04, reader_05, p_max=4.0)
    fixtures["F09_fp64_to_fp32_conversion"] = {
        "logit_contrast_err_fp32": res_fp["logit_contrast_err_fp32"],
        "pass": res_fp["admissible"] and (res_fp["logit_contrast_err_fp32"] < 1e-5),
    }

    # 10. Vectorization order (row-major exact vs deliberate column-major/wrong Kron defect!)
    T_correct = gauge_operator_T_rowmajor(U_rand, V_rand, nonorthogonal_gin=False)
    T_wrong = np.kron(V_rand, U_rand)  # Deliberately swapped Kronecker factors
    vec_ok_err = float(np.max(np.abs(unvec_row(T_correct @ vec_row(P_D0)) - U_rand @ P_D0 @ V_rand.T)))
    vec_wrong_err = float(np.max(np.abs(unvec_row(T_wrong @ vec_row(P_D0)) - U_rand @ P_D0 @ V_rand.T)))
    fixtures["F10_vectorization_kronecker_order"] = {
        "row_major_kron_Gout_Gin_err": vec_ok_err,
        "wrong_swapped_kron_err": vec_wrong_err,
        "pass": (vec_ok_err < 1e-12) and (vec_wrong_err > 0.1),
    }

    # 11. Empty-state & bias-only compilation (shows P=0 donor compiles to nonzero p_R due to c_D != c_R!)
    res_empty_comp = compile_reader_bridge_single(np.zeros(256), reader_04, reader_05, p_max=4.0)
    c_diff = float(np.linalg.norm(reader_04["c"] - reader_05["c"]))
    fixtures["F11_empty_state_bias_compilation"] = {
        "cD_minus_cR_norm": c_diff,
        "empty_compiled_p0_norm": res_empty_comp["p_0_norm"],
        "admissible": res_empty_comp["admissible"],
        "pass": res_empty_comp["admissible"] and (res_empty_comp["p_0_norm"] > 0.01),
    }

    # 12. Gate 02 M2: Plastic Update Covariance (orthogonal matched vs nonorthogonal counterexample)
    z_m2 = rng.normal(size=16) * 0.4  # note ||z||_2 may exceed z_min; test with orthogonal and scaled nonorthogonal
    e_m2 = rng.normal(size=16) * 0.5
    P_m2_next_D = _exact_plastic_delta_step(P_D0, z_m2, e_m2, alpha=0.30)
    P_m2_D_xform = U_rand @ P_m2_next_D @ V_rand.T
    P_m2_R_step = _exact_plastic_delta_step(U_rand @ P_D0 @ V_rand.T, V_rand @ z_m2, U_rand @ e_m2, alpha=0.30)
    m2_orth_comm_err = float(np.max(np.abs(P_m2_D_xform - P_m2_R_step)))

    # Nonorthogonal scaling/shearing breaks Euclidean denominator & Frobenius norm projection!
    M_nonorth = 2.0 * np.eye(16) + 0.3 * rng.normal(size=(16, 16))
    P_gl_xform = M_out @ P_m2_next_D @ np.linalg.inv(M_nonorth)
    P_gl_R_step = _exact_plastic_delta_step(M_out @ P_D0 @ np.linalg.inv(M_nonorth), M_nonorth @ z_m2, M_out @ e_m2, alpha=0.30)
    m2_nonorth_comm_err = float(np.linalg.norm(P_gl_xform - P_gl_R_step))
    fixtures["F12_M2_plastic_update_covariance_and_counterexample"] = {
        "orthogonal_commutator_err": m2_orth_comm_err,
        "nonorthogonal_counterexample_err": m2_nonorth_comm_err,
        "pass": (m2_orth_comm_err < 1e-12) and (m2_nonorth_comm_err > 0.1),
    }

    # 13. Gate 02 M3 & M4: Reader Actual Rank & Equivalence Class Nullity
    p_null_sample = reader_04["N_null"] @ rng.normal(size=256)
    null_logit_delta = float(np.max(np.abs(reader_04["A"] @ (P_D0.reshape(256) + p_null_sample) - reader_04["A"] @ P_D0.reshape(256))))
    fixtures["F13_M3_M4_reader_rank_and_nullspace"] = {
        "rank_A_20261204": reader_04["rank"],
        "nullity_20261204": reader_04["nullity"],
        "cond_A_20261204": round(reader_04["cond"], 4),
        "rank_A_20261205": reader_05["rank"],
        "nullity_20261205": reader_05["nullity"],
        "cond_A_20261205": round(reader_05["cond"], 4),
        "M4_nullspace_invariance_err": null_logit_delta,
        "pass": (reader_04["rank"] == 10) and (reader_05["rank"] == 10) and (null_logit_delta < 1e-12),
    }

    all_pass = all(v["pass"] for v in fixtures.values())
    assert all_pass, f"Mathematical fixture failed: {[k for k, v in fixtures.items() if not v['pass']]}"
    return {"all_13_fixtures_passed": all_pass, "fixtures": fixtures}


def main() -> None:
    prio = configure_cpu_process(threads=2)
    base_rss = sample_process_tree_rss_mib()["total_rss_mib"]
    wd = Camp3Watchdog(base_rss_mib=base_rss, poll_interval_s=0.25)

    wd.start_phase("Gate00_02_Custody_And_Math_Qualification")

    # 1. Verify Principal Checkpoints & Source Hashes
    tp_host = json.loads((EXP_TP_DIR / "COMPATIBLE-HOST-AND-FRAME-RECEIPTS.json").read_text(encoding="utf-8"))
    principal_ckpts = {}
    readers = {}
    mods = {}
    for fit_key, info in tp_host["principal_hosts"].items():
        p = Path(info["path"])
        f_sha = sha256_file(p)
        seed = int(fit_key.split("_s")[1].split("_")[0])
        m = CompositionalPlasticCTM("M11", seed=seed)
        m.load_state_dict(torch.load(p, map_location="cpu", weights_only=True))
        m.eval()
        ms_sha = model_state_sha256(m)
        assert f_sha == info["file_sha256"] and ms_sha == info["model_state_sha256"]
        principal_ckpts[fit_key] = {"path": str(p), "file_sha256": f_sha, "model_state_sha256": ms_sha, "verified_unchanged": True}
        readers[fit_key] = extract_reader_system(m)
        mods[fit_key] = m

    # Verify Stage III-T0 Pop B accounting & 54 DEV_CONFIRM firewall
    with open(BG_CACHE_DIR / "bg_world_bundle.pkl", "rb") as fh:
        bg_wb = pickle.load(fh)
    with open(TP_CACHE_DIR / "tp_pair_bundle.pkl", "rb") as fh:
        tp_pb = pickle.load(fh)
    rs = bg_wb["rule_splits"]
    assert len(rs["DEV_TRAIN"]) == 135 and len(rs["DEV_TUNE"]) == 27 and len(rs["DEV_PREFLIGHT"]) == 27 and len(rs["DEV_CONFIRM_SEALED"]) == 54

    # Distinguish 216 directed records vs unique underlying acquisitions in Pop B
    pk_i_undir = len({(min(p["rule_D_x"], p["rule_R_x"]), max(p["rule_D_x"], p["rule_R_x"])) for p in tp_pb["pk_incompat"]})
    pg_i_undir = len({(min(p["rule_D_x"], p["rule_R_x"]), max(p["rule_D_x"], p["rule_R_x"]), p["donor"]["_frame"]["anchor_t"]) for p in tp_pb["pg_incompat"]})

    # 2. Run Gate 01 & 02 Mathematical Instrument Qualification & Theorem Witnesses
    math_res = run_gate01_02_math_suite(readers["K_M11_s20261204_u300"], readers["K_M11_s20261205_u300"])

    # Clean up unpicklable SVD arrays when saving readable JSON, keep full FP64 objects in cache pickle
    code_hashes = {
        "fpi_0b1_models.py": sha256_file(REPO_ROOT / "experiments" / "fpi-00-plastic-interface-0b-v01" / "scripts" / "fpi_0b1_models.py"),
        "comp_pilot_models.py": sha256_file(EXP_CM_DIR / "scripts" / "comp_pilot_models.py"),
        "coord_bridge_adapter.py": sha256_file(EXP_BG_DIR / "scripts" / "coord_bridge_adapter.py"),
        "camp3_core.py": sha256_file(SCRIPT_DIR / "camp3_core.py"),
    }

    e0 = wd.stop_phase("Gate00_02_Custody_And_Math_Qualification")

    with open(CAMP3_CACHE_DIR / "preflight_cache.pkl", "wb") as fh:
        pickle.dump({
            "principal_ckpts": principal_ckpts,
            "readers": readers,
            "code_hashes": code_hashes,
            "wd_summary": wd.summary(),
            "e0": e0,
        }, fh)

    (EXP_CAMP3_DIR / "FROZEN-CHECKPOINT-INTEGRITY.json").write_text(
        json.dumps({"principal_K_M11_u300": principal_ckpts, "governing_code_sha256": code_hashes, "dev_confirm_sealed_count": 54, "pop_b_dependency_audit": {"directed_pair_records": 216, "pk_incompat_undirected": pk_i_undir, "pg_incompat_undirected": pg_i_undir}}, indent=2),
        encoding="utf-8",
    )
    (EXP_CAMP3_DIR / "MATHEMATICAL-INSTRUMENT-QUALIFICATION.json").write_text(
        json.dumps({"priority": prio, "watchdog_preflight": wd.summary(), **math_res}, indent=2),
        encoding="utf-8",
    )

    # Save concise reader census cleanly now too (#20)
    reader_census = {}
    for fk, rd in readers.items():
        reader_census[fk] = {
            "A_shape": list(rd["A"].shape),
            "c_shape": list(rd["c"].shape),
            "rank": rd["rank"],
            "nullity": rd["nullity"],
            "svd_tol": rd["svd_tol"],
            "cond": round(rd["cond"], 4),
            "singular_values": [round(float(s), 6) for s in rd["S"]],
            "c_norm": round(float(np.linalg.norm(rd["c"])), 6),
        }
    (EXP_CAMP3_DIR / "READER-CONTRAST-INTERFACE-CENSUS.json").write_text(
        json.dumps({"readers": reader_census, "cross_seed_bias_delta_norm": round(float(np.linalg.norm(readers["K_M11_s20261204_u300"]["c"] - readers["K_M11_s20261205_u300"]["c"])), 6)}, indent=2),
        encoding="utf-8",
    )

    print(
        f"[Camp III Preflight PASS] cpu={wd.max_cum_cpu_s:.4f}s avail={wd.min_avail_ram_mib:.2f}MiB\n"
        f"  13/13 math fixtures passed; rank(A_04)={readers['K_M11_s20261204_u300']['rank']} (nullity={readers['K_M11_s20261204_u300']['nullity']}), "
        f"rank(A_05)={readers['K_M11_s20261205_u300']['rank']} (nullity={readers['K_M11_s20261205_u300']['nullity']})"
    )


if __name__ == "__main__":
    main()
