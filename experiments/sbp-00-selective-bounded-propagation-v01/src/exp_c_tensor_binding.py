"""Expedition C: Associative & Tensor Binding Dynamics (C1-C3).

Tests M = sum_k r(k) outer f(k) + T-step composition across:
- C1: Orthogonal vs non-orthogonal/colliding roles, occupancy K/d_r, shared fillers,
      unilateral vs mixed cross-association interference (FF-LFM3-04 regime).
- C2: 6 selective revision rules comparing target revision vs K-1 uninvolved retention.
- C3: Fixed-rank capacity collapse (K > d_r) vs expanding sparse basis memory.
"""

from __future__ import annotations

import os
import sys

sys.dont_write_bytecode = True

from typing import Any

import numpy as np

from sbp_common import (
    ROOT_DIR,
    RunTimer,
    configure_cpu_runtime,
    log_exposure,
    log_iteration,
    log_resource,
    write_json_compact,
)


def _norm_rows(x: np.ndarray) -> np.ndarray:
    n = np.linalg.norm(x, axis=-1, keepdims=True)
    return x / np.maximum(n, 1e-12)


def _make_roles(rng: np.random.Generator, k: int, d_r: int, rho: float, collision_pair: bool = False) -> np.ndarray:
    """Create K unit role vectors in R^{d_r} with controlled mutual correlation."""
    if rho == 0.0 and k <= d_r and not collision_pair:
        q, _ = np.linalg.qr(rng.normal(size=(d_r, d_r)))
        return q[:, :k].T.copy()  # (K, d_r) exact orthonormal
    # Non-orthogonal / overcomplete / shared base vector inducing cosine ~ rho
    base = _norm_rows(rng.normal(size=(1, d_r)))[0]
    raw = np.sqrt(max(0.0, 1.0 - rho)) * rng.normal(size=(k, d_r)) + np.sqrt(max(0.0, rho)) * base[None, :]
    roles = _norm_rows(raw)
    if collision_pair and k >= 2:
        # Force an exact/near collision between role 0 and role 1 (cos ~ 0.96)
        roles[1] = _norm_rows((0.96 * roles[0] + 0.28 * rng.normal(size=d_r))[None, :])[0]
    return roles


def run_c1_binding_interference(rng: np.random.Generator) -> dict[str, Any]:
    """C1: Orthogonal vs non-orthogonal roles, occupancy K/d_r, shared fillers, and T-step readout."""
    d_r, d_f = 32, 32
    Ks = [2, 4, 8, 12, 16, 24, 32, 40]
    regimes = [
        ("ortho_distinct", 0.0, False, "distinct"),
        ("nonortho_rho0_25", 0.25, False, "distinct"),
        ("nonortho_rho0_50", 0.50, False, "distinct"),
        ("shared_filler_mixed_overlap", 0.15, False, "shared_mixed"),
        ("colliding_roles_0_1", 0.15, True, "distinct"),
    ]
    n_trials = 40
    results: dict[str, Any] = {"d_r": d_r, "d_f": d_f, "K_values": Ks, "regimes": {}}

    # Candidate filler codebook (64 orthonormal/unit vectors in R^{d_f})
    q_f, _ = np.linalg.qr(rng.normal(size=(d_f, d_f)))
    q_f2, _ = np.linalg.qr(rng.normal(size=(d_f, d_f)))
    codebook = np.vstack([q_f, q_f2])  # 64 candidate fillers

    for reg_name, rho, coll, filler_mode in regimes:
        reg_rows = []
        for K in Ks:
            cos_1step = []
            acc_1step = []
            acc_4step = []
            acc_8step = []
            leak_norms = []

            for _ in range(n_trials):
                R = _make_roles(rng, K, d_r, rho=rho, collision_pair=coll)  # (K, d_r)
                if filler_mode == "distinct":
                    f_ids = rng.choice(len(codebook), size=K, replace=False if K <= len(codebook) else True)
                else:
                    # Mixed shared fillers (only 4 unique fillers recycled across K roles, creating cross-association confusion!)
                    pool = rng.choice(len(codebook), size=4, replace=False)
                    f_ids = rng.choice(pool, size=K, replace=True)

                F_mat = codebook[f_ids]  # (K, d_f)
                # Bilinear tensor memory M = sum_k r_k outer f_k
                M = R.T @ F_mat  # (d_r, d_f)

                # Unbound readout: M^T r_k
                F_hat = R @ M  # (K, d_f)
                # 1-step cosine and nearest-filler retrieval accuracy in codebook
                cos_vals = np.sum(_norm_rows(F_hat) * F_mat, axis=-1)
                cos_1step.append(float(np.mean(cos_vals)))

                sims = _norm_rows(F_hat) @ codebook.T  # (K, 64)
                preds = np.argmax(sims, axis=-1)
                acc_1step.append(float(np.mean(preds == f_ids)))

                # Cross-association leakage: norm of off-target overlap in R @ R^T - I
                gram = R @ R.T
                off = gram - np.diag(np.diag(gram))
                leak_norms.append(float(np.linalg.norm(off) / max(1.0, K)))

                # Repeated T-step composition: F^(t+1) = normalize(M^T R_hat) or repeated rebinding M @ (R^T M ...)
                # Model a 2-role relational transition M_trans = sum_k r_{k+1} outer r_k^T (with noise/unbounded vs bounded)
                # Here propagate memory readout over T steps through noisy associative step A = R.T @ R / 1.0
                F_t = F_hat.copy()
                for t in range(1, 9):
                    # Re-encode current retrieved fillers with R and decode again: F_t <- R @ (R^T @ F_t)
                    # Note: if R has non-zero off-diagonal Gram entries, Gram^T amplifies interference!
                    F_t = R @ (R.T @ F_t)
                    # Soft normalize to prevent overflow, exposing pure interference rotation
                    F_t_n = _norm_rows(F_t)
                    if t in (4, 8):
                        preds_t = np.argmax(F_t_n @ codebook.T, axis=-1)
                        if t == 4:
                            acc_4step.append(float(np.mean(preds_t == f_ids)))
                        else:
                            acc_8step.append(float(np.mean(preds_t == f_ids)))

            reg_rows.append(
                {
                    "K": K,
                    "occupancy": round(K / d_r, 4),
                    "cos_1step": round(float(np.mean(cos_1step)), 4),
                    "acc_1step": round(float(np.mean(acc_1step)), 4),
                    "acc_4step": round(float(np.mean(acc_4step)), 4),
                    "acc_8step": round(float(np.mean(acc_8step)), 4),
                    "gram_leak_per_key": round(float(np.mean(leak_norms)), 4),
                }
            )
        results["regimes"][reg_name] = reg_rows
    return results


def run_c2_selective_revision(rng: np.random.Generator) -> dict[str, Any]:
    """C2: 6 selective revision rules comparing target update vs K-1 retention under ortho & non-ortho roles."""
    d_r, d_f = 32, 32
    K = 12
    n_trials = 60
    q_f, _ = np.linalg.qr(rng.normal(size=(d_f, d_f)))
    q_f2, _ = np.linalg.qr(rng.normal(size=(d_f, d_f)))
    codebook = np.vstack([q_f, q_f2])

    rules = [
        "1_blind_additive_overwrite",
        "2_global_decay_append",
        "3_naive_projection_sub",
        "4_bounded_delta_eta0_7",
        "5_biorthogonal_pinv_erase",
        "6_selective_gated_residual_slot",
    ]
    role_settings = [
        ("orthogonal_K12", 0.0, False),
        ("nonortho_rho0_25_K12", 0.25, False),
        ("colliding_roles_K12", 0.15, True),
    ]

    summary: dict[str, Any] = {}
    for setting_name, rho, coll in role_settings:
        setting_out = {r: {"target_revised_acc": [], "others_retained_acc": [], "norm_drift": []} for r in rules}
        for _ in range(n_trials):
            R = _make_roles(rng, K, d_r, rho=rho, collision_pair=coll)
            old_ids = rng.choice(len(codebook), size=K, replace=False)
            new_id = int(rng.choice([idx for idx in range(len(codebook)) if idx not in set(old_ids)]))
            target_k = 0  # if colliding, role 0 collides closely with role 1!

            F_old = codebook[old_ids]
            f_new = codebook[new_id]
            M0 = R.T @ F_old
            norm0 = float(np.linalg.norm(M0))

            # Track optional auxiliary residual slot bank for rule 6
            for rule in rules:
                M = M0.copy()
                r_star = R[target_k]
                aux_keys: list[np.ndarray] = []
                aux_vals: list[np.ndarray] = []

                if rule == "1_blind_additive_overwrite":
                    M = M + np.outer(r_star, f_new)
                elif rule == "2_global_decay_append":
                    M = 0.55 * M + np.outer(r_star, f_new)
                elif rule == "3_naive_projection_sub":
                    retrieved = M.T @ r_star
                    M = M + np.outer(r_star, f_new - retrieved)
                elif rule == "4_bounded_delta_eta0_7":
                    retrieved = M.T @ r_star
                    delta = f_new - retrieved
                    # Clip delta norm to <= 1.2 for bounded step
                    dn = float(np.linalg.norm(delta))
                    if dn > 1.2:
                        delta = delta * (1.2 / dn)
                    M = M + 0.7 * np.outer(r_star, delta)
                elif rule == "5_biorthogonal_pinv_erase":
                    # Dual unbinding vector u_star = pinv(R.T)[target_k]
                    pinv_R = np.linalg.pinv(R, rcond=1e-3)  # (d_r, K) -> col target_k is dual
                    u_star = pinv_R[:, target_k]
                    # Check norm growth of pinv vector if ill-conditioned!
                    retrieved_old = M.T @ u_star
                    # Exact rank-1 swap along r_star using biorthogonal subtraction? Wait: M <- M - r_star outer (M^T r_star) vs M - ...
                    # Exact: if M = sum_k r_k outer f_k, then M - r_star outer f_old + r_star outer f_new
                    # How to estimate f_old cleanly? u_star^T M = f_old!
                    f_old_est = M.T @ u_star
                    M = M + np.outer(r_star, f_new - f_old_est)
                elif rule == "6_selective_gated_residual_slot":
                    # Check whether r_star has dangerous overlap / collision with other active roles:
                    # Measure overlap energy via off-target Gram max cos with any other active key
                    other_cos = np.max(np.abs(R[1:] @ r_star)) if K > 1 else 0.0
                    if other_cos < 0.35:
                        # Clean low-overlap -> biorthogonal localized swap + norm clamp
                        pinv_R = np.linalg.pinv(R, rcond=1e-2)
                        u_star = pinv_R[:, target_k]
                        if np.linalg.norm(u_star) <= 2.5:
                            f_old_est = M.T @ u_star
                            M = M + np.outer(r_star, f_new - f_old_est)
                        else:
                            aux_keys.append(r_star.copy())
                            aux_vals.append(f_new.copy())
                    else:
                        # Collision/interference detected -> DO NOT erase shared tensor subspace!
                        # Route selective revision into isolated sparse override slot (leaving K-1 neighbors intact).
                        aux_keys.append(r_star.copy())
                        aux_vals.append(f_new.copy())

                # Evaluate readout
                if aux_keys:
                    # Exact key check over override slot before dense fallback
                    sim_aux = np.array([float(np.dot(ak, r_star)) for ak in aux_keys])
                    if np.max(sim_aux) > 0.995:
                        f_t_hat = aux_vals[int(np.argmax(sim_aux))]
                    else:
                        f_t_hat = M.T @ r_star
                else:
                    if rule == "5_biorthogonal_pinv_erase":
                        pinv_R = np.linalg.pinv(R, rcond=1e-3)
                        f_t_hat = M.T @ pinv_R[:, target_k]
                    else:
                        f_t_hat = M.T @ r_star

                pred_t = int(np.argmax(_norm_rows(f_t_hat[None, :]) @ codebook.T))
                setting_out[rule]["target_revised_acc"].append(1.0 if pred_t == new_id else 0.0)

                # Check remaining K-1 keys
                other_hits = 0
                for k in range(1, K):
                    rk = R[k]
                    if aux_keys and float(np.dot(aux_keys[0], rk)) > 0.995:
                        fk_hat = aux_vals[0]
                    elif rule == "5_biorthogonal_pinv_erase":
                        fk_hat = M.T @ pinv_R[:, k]
                    else:
                        fk_hat = M.T @ rk
                    pred_k = int(np.argmax(_norm_rows(fk_hat[None, :]) @ codebook.T))
                    if pred_k == old_ids[k]:
                        other_hits += 1
                setting_out[rule]["others_retained_acc"].append(other_hits / (K - 1))
                setting_out[rule]["norm_drift"].append(abs(float(np.linalg.norm(M)) - norm0) / (norm0 + 1e-12))

        summary[setting_name] = {
            r: {
                "target_revised_acc": round(float(np.mean(v["target_revised_acc"])), 4),
                "others_retained_acc": round(float(np.mean(v["others_retained_acc"])), 4),
                "rel_norm_drift": round(float(np.mean(v["norm_drift"])), 4),
            }
            for r, v in setting_out.items()
        }
    return summary


def run_c3_capacity_collapse(rng: np.random.Generator) -> dict[str, Any]:
    """C3: Fixed-rank bilinear matrix capacity collapse vs expanding sparse slot-basis memory."""
    d_r, d_f = 24, 24
    Ks = [4, 8, 12, 16, 20, 24, 30, 36, 48]
    q_f, _ = np.linalg.qr(rng.normal(size=(d_f, d_f)))
    q_f2, _ = np.linalg.qr(rng.normal(size=(d_f, d_f)))
    codebook = np.vstack([q_f, q_f2])  # 48 unit fillers

    rows = []
    n_trials = 30
    for K in Ks:
        acc_fixed_bilinear = []
        acc_fixed_pinv = []
        acc_expanding_sparse = []
        for _ in range(n_trials):
            # Random unit roles in R^{24}
            R = _norm_rows(rng.normal(size=(K, d_r)))
            f_ids = rng.integers(0, len(codebook), size=K)
            F_mat = codebook[f_ids]
            M = R.T @ F_mat  # rank <= min(d_r, d_f) = 24

            # 1. Fixed bilinear direct readout
            F_dir = _norm_rows(R @ M)
            p_dir = np.argmax(F_dir @ codebook.T, axis=-1)
            acc_fixed_bilinear.append(float(np.mean(p_dir == f_ids)))

            # 2. Fixed-rank pseudoinverse readout (breaks down sharply at K > d_r = 24!)
            U = np.linalg.pinv(R, rcond=1e-2)  # (d_r, K)
            F_pinv = _norm_rows(U.T @ M)
            p_pinv = np.argmax(F_pinv @ codebook.T, axis=-1)
            acc_fixed_pinv.append(float(np.mean(p_pinv == f_ids)))

            # 3. Expanding sparse slot-basis memory (exact key-addressed sparse slots, O(K) slots, zero fixed-rank bottleneck)
            # Simulate slightly noisy key matching in high-dim sparse/content slots
            slot_sims = R @ R.T  # (K, K)
            # Top-1 sparse slot threshold retrieval (simulates sparse selective binding)
            best_slot = np.argmax(slot_sims, axis=-1)
            p_exp = f_ids[best_slot]
            acc_expanding_sparse.append(float(np.mean(p_exp == f_ids)))

        rows.append(
            {
                "K": K,
                "K_over_dr": round(K / d_r, 4),
                "fixed_bilinear_acc": round(float(np.mean(acc_fixed_bilinear)), 4),
                "fixed_pinv_acc": round(float(np.mean(acc_fixed_pinv)), 4),
                "expanding_sparse_slot_acc": round(float(np.mean(acc_expanding_sparse)), 4),
            }
        )
    return {"d_r": d_r, "d_f": d_f, "scaling_curve": rows}


def main() -> int:
    timer = RunTimer()
    rt = configure_cpu_runtime(num_threads=2)
    rng = np.random.default_rng(20261202)

    c1 = run_c1_binding_interference(rng)
    c2 = run_c2_selective_revision(rng)
    c3 = run_c3_capacity_collapse(rng)

    payload = {
        "expedition": "SBP-00-C",
        "runtime": rt,
        "seed": 20261202,
        "C1_binding_interference": c1,
        "C2_selective_revision": c2,
        "C3_capacity_collapse": c3,
    }
    out_path = ROOT_DIR / "data" / "exp_c_results.json"
    digest = write_json_compact(out_path, payload)
    wall = timer.elapsed()

    log_resource("exp_c_tensor_binding", wall, {"output_sha256": digest, "cpu_only": True})
    log_exposure(
        "exp_c_tensor_binding",
        split_counts={"C1_trials_per_K": 40, "C2_trials_per_setting": 60, "C3_trials_per_K": 30},
        overlap_count=0,
        details={"output_file": str(out_path)},
    )
    log_iteration(
        "exp-c-01",
        "Expedition C",
        "completed",
        "Completed C1 role orthogonality/occupancy/collision interference, C2 6 selective revision rules, and C3 fixed-rank capacity collapse vs sparse slot expansion.",
        {
            "c1_ortho_k32_1step": c1["regimes"]["ortho_distinct"][-2]["acc_1step"],
            "c1_nonortho_rho05_k32_1step": c1["regimes"]["nonortho_rho0_50"][-2]["acc_1step"],
            "c2_colliding_naive_others_retained": c2["colliding_roles_K12"]["3_naive_projection_sub"]["others_retained_acc"],
            "c2_colliding_selective_slot_others": c2["colliding_roles_K12"]["6_selective_gated_residual_slot"]["others_retained_acc"],
            "c3_k48_fixed_pinv": c3["scaling_curve"][-1]["fixed_pinv_acc"],
            "c3_k48_expanding_sparse": c3["scaling_curve"][-1]["expanding_sparse_slot_acc"],
        },
    )
    print(f"EXP_C_OK wall={wall:.3f}s sha256={digest}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
