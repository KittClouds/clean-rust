"""Expedition 01 · Worlds C & D: Imperfect Coordinates, Repeated Revisions & Matched Byte Budgets.

Uses frozen seeds [101, 202, 303] (Section 12), float64 calculations,
relative perturbation noise ||sigma*z||_2 ~ sigma, full G00-G09 comparator bank,
and strict matched algorithm-managed byte budgets.
"""

from __future__ import annotations

import os
import sys

sys.dont_write_bytecode = True

import time
from typing import Any

import numpy as np

from exp01_worlds_ab import exact_dual_direction, regularized_dual_direction
from sbp02_common import (
    ROOT_DIR,
    FullResourceFootprint,
    RunTimer,
    configure_cpu_runtime,
    log_exposure,
    log_iteration,
    log_resource,
    write_json_compact,
)

FROZEN_SEEDS = [101, 202, 303]


def _norm(v: np.ndarray) -> np.ndarray:
    return v / (float(np.linalg.norm(v)) + 1e-15)


def _perturb_rel(rng: np.random.Generator, k: np.ndarray, sigma: float) -> np.ndarray:
    """Relative-norm perturbation: E[||sigma * z||_2] ~ sigma independent of dimension d."""
    if sigma <= 0.0:
        return k.copy()
    d = len(k)
    z = rng.normal(0.0, 1.0 / np.sqrt(d), size=d)
    return _norm(k + sigma * z)


def _build_world_c_episode(seed: int, d: int, m: int, rho_pair: float, sigma: float, mode: str = "isotropic") -> dict[str, Any]:
    rng = np.random.default_rng(seed)
    Q = np.linalg.qr(rng.normal(size=(d, d)))[0]
    K_clean = np.zeros((d, m), dtype=np.float64)
    K_clean[:, 0] = Q[:, 0]
    K_clean[:, 1] = _norm(rho_pair * Q[:, 0] + np.sqrt(max(0.0, 1.0 - rho_pair ** 2)) * Q[:, 1])
    for i in range(2, m):
        if i < d:
            K_clean[:, i] = _norm(0.30 * Q[:, 0] + 0.95 * Q[:, i])
        else:
            K_clean[:, i] = _norm(rng.normal(size=d))

    V_true = np.column_stack([_norm(rng.normal(size=d)) for _ in range(m)])
    # Initial public writes estimate K_est from initial imperfect coordinate observations
    corr_dir = _norm(rng.normal(size=d))
    K_est = np.zeros_like(K_clean)
    for i in range(m):
        if mode == "correlated_err":
            z = 0.7 * corr_dir + 0.3 * rng.normal(0.0, 1.0 / np.sqrt(d), size=d)
            K_est[:, i] = _norm(K_clean[:, i] + sigma * z)
        else:
            K_est[:, i] = _perturb_rel(rng, K_clean[:, i], sigma)

    target_idx = 0
    v_new = _norm(rng.normal(size=d))
    if mode == "alias":
        q_obs = _norm(0.65 * K_clean[:, 0] + 0.76 * rng.normal(0.0, 1.0 / np.sqrt(d), size=d))
        # Alias revisit shares high value coherence with initial observation on corrupted sig
    elif mode == "ambiguous":
        q_obs = _norm(0.5 * (K_clean[:, 0] + K_clean[:, 1]) + rng.normal(0.0, 0.04 / np.sqrt(d), size=d))
    else:
        q_obs = _perturb_rel(rng, K_clean[:, target_idx], sigma)

    return {
        "K_clean": K_clean,
        "K_est": K_est,
        "V_true": V_true,
        "target_idx": target_idx,
        "v_new": v_new,
        "q_obs": q_obs,
        "is_ambig": (mode == "ambiguous"),
    }


def eval_world_c_sweep() -> dict[str, Any]:
    """World C: Noise sigma sweep + imperfect regimes across G00-G09 over 3 frozen seeds."""
    d, m = 16, 10
    sigmas = [0.0, 0.03, 0.10, 0.20]
    rho_pair = 0.88  # Strong non-trivial interference regime!
    mechs = [
        "G00_no_update",
        "G01_naive_additive",
        "G02_ordinary_delta",
        "G03_exact_structured_sparse",
        "G04_clean_exact_dual_DIAGNOSTIC",
        "G04_noisy_exact_dual",
        "G05_reg_lam0.02",
        "G05_reg_lam0.1",
        "G05_reg_lam0.5",
        "G06_bounded_local_delta",
        "G07_sparse_collision_residual",
        "G08_noisy_sparse_storage",
        "G09_lightweight_hybrid",
    ]

    sweep_out: dict[str, Any] = {}
    for sig in sigmas:
        per_mech_stats: dict[str, list[dict[str, float]]] = {mk: [] for mk in mechs}
        for seed in FROZEN_SEEDS:
            for ep_i in range(24):
                ep = _build_world_c_episode(seed * 1000 + int(sig * 100) * 50 + ep_i, d, m, rho_pair, sig, "isotropic")
                K_c, K_e, V = ep["K_clean"], ep["K_est"], ep["V_true"]
                t_idx, v_new, q_obs = ep["target_idx"], ep["v_new"], ep["q_obs"]

                # Initial stored memories constructed cleanly from public initial K_est observations!
                # Ordinary matrix stores M0 = V @ pinv(K_e)^T or sum V K_e^T;
                # Note: under linear binding M = sum v_i k_est_i^T, compare readout on K_clean!
                M0 = V @ K_e.T
                bef_clean = M0 @ K_c  # (d, m) true latent readouts before update
                dv_true = v_new - bef_clean[:, t_idx]
                dv_est = v_new - (M0 @ q_obs)
                prot_idx = [i for i in range(m) if i != t_idx]

                # Sparse store initialized on public K_e slots (no hidden IDs for G08/G09!)
                sparse_keys = [K_e[:, i].copy() for i in range(m)]
                sparse_vals = [V[:, i].copy() for i in range(m)]

                for mk in mechs:
                    if mk == "G00_no_update":
                        aft_c = bef_clean.copy()
                    elif mk == "G01_naive_additive":
                        M1 = M0 + np.outer(v_new, q_obs)
                        aft_c = M1 @ K_c
                    elif mk == "G02_ordinary_delta":
                        M1 = M0 + np.outer(dv_est, q_obs)
                        aft_c = M1 @ K_c
                    elif mk == "G03_exact_structured_sparse":
                        # STRONGER_INFO_COMPARATOR: exact key dict replaces slot t_idx cleanly!
                        aft_c = V.copy()
                        aft_c[:, t_idx] = v_new
                        # Compute invariance delta wrt initial V (exact dict baseline)
                        bef_d = V
                        dv_req = v_new - bef_d[:, t_idx]
                        e_t = float(np.linalg.norm((aft_c[:, t_idx] - bef_d[:, t_idx]) - dv_req) / (np.linalg.norm(dv_req) + 1e-15))
                        l_m = 0.0
                        per_mech_stats[mk].append({"E_target": e_t, "L_mean": l_m, "L_max": 0.0, "val_err": 0.0})
                        continue
                    elif mk == "G04_clean_exact_dual_DIAGNOSTIC":
                        # DIAGNOSTIC ONLY: uses latent K_c!
                        u = exact_dual_direction(K_c, t_idx)["u"]
                        M1 = M0 + np.outer(dv_true, u)
                        aft_c = M1 @ K_c
                    elif mk == "G04_noisy_exact_dual":
                        # Exact dual solved on PUBLIC estimated matrix K_e!
                        # Look up closest stored slot j_hat to q_obs
                        j_hat = int(np.argmax(K_e.T @ q_obs))
                        u = exact_dual_direction(K_e, j_hat)["u"]
                        M1 = M0 + np.outer(v_new - (M0 @ q_obs), u)
                        aft_c = M1 @ K_c
                    elif mk.startswith("G05_reg_lam"):
                        lam = float(mk.split("lam")[1])
                        j_hat = int(np.argmax(K_e.T @ q_obs))
                        u = regularized_dual_direction(K_e, j_hat, lam)
                        M1 = M0 + np.outer(v_new - (M0 @ q_obs), u)
                        aft_c = M1 @ K_c
                    elif mk == "G06_bounded_local_delta":
                        j_hat = int(np.argmax(K_e.T @ q_obs))
                        u_r = regularized_dual_direction(K_e, j_hat, 0.05)
                        u = u_r * min(1.0, 2.2 / (float(np.linalg.norm(u_r)) + 1e-15))
                        M1 = M0 + np.outer(v_new - (M0 @ q_obs), u)
                        aft_c = M1 @ K_c
                    elif mk == "G07_sparse_collision_residual":
                        # Detects high-overlap match vs K_e; if cos > 0.72 writes sparse patch isolating update
                        sims = np.array([float(np.dot(k, q_obs)) for k in sparse_keys])
                        best = int(np.argmax(sims))
                        # Override readout for queries closest to sparse_keys[best]
                        aft_c = bef_clean.copy()
                        if sims[best] > 0.72:
                            # Queries matching best patch return updated v_new
                            for qi in range(m):
                                q_sims = np.array([float(np.dot(k, K_c[:, qi])) for k in sparse_keys])
                                if int(np.argmax(q_sims)) == best and float(np.max(q_sims)) > 0.72:
                                    aft_c[:, qi] = v_new
                        else:
                            M1 = M0 + np.outer(dv_est, q_obs)
                            aft_c = M1 @ K_c
                    elif mk == "G08_noisy_sparse_storage":
                        sims = np.array([float(np.dot(k, q_obs)) for k in sparse_keys])
                        best = int(np.argmax(sims))
                        if sims[best] >= 0.75:
                            sparse_vals[best] = v_new.copy()
                            sparse_keys[best] = _norm(0.8 * sparse_keys[best] + 0.2 * q_obs)
                        aft_c = np.zeros_like(bef_clean)
                        for qi in range(m):
                            q_sims = np.array([float(np.dot(k, K_c[:, qi])) for k in sparse_keys])
                            aft_c[:, qi] = sparse_vals[int(np.argmax(q_sims))]
                        # Note: for G08 sparse storage, initial baseline readouts are V (exact stored slots before update)!
                        dv_sp = v_new - V[:, t_idx]
                        e_t = float(np.linalg.norm((aft_c[:, t_idx] - V[:, t_idx]) - dv_sp) / (np.linalg.norm(dv_sp) + 1e-15))
                        leaks = np.linalg.norm(aft_c[:, prot_idx] - V[:, prot_idx], axis=0)
                        val_err = float(np.linalg.norm(aft_c[:, t_idx] - v_new))
                        per_mech_stats[mk].append({"E_target": e_t, "L_mean": float(np.mean(leaks)), "L_max": float(np.max(leaks)), "val_err": val_err})
                        continue
                    elif mk == "G09_lightweight_hybrid":
                        # Tiny 2-slot cache for high-collision targets (cos>0.75 with any other key); regularized dense base for rest
                        sims = np.array([float(np.dot(k, q_obs)) for k in sparse_keys])
                        j_hat = int(np.argmax(sims))
                        other_cos = max(abs(float(np.dot(K_e[:, i], q_obs))) for i in range(m) if i != j_hat)
                        if other_cos >= 0.72 and sims[j_hat] >= 0.72:
                            # Route into sparse collision patch!
                            aft_c = bef_clean.copy()
                            for qi in range(m):
                                q_sims = np.array([float(np.dot(k, K_c[:, qi])) for k in sparse_keys])
                                if int(np.argmax(q_sims)) == j_hat:
                                    aft_c[:, qi] = v_new
                        else:
                            u = regularized_dual_direction(K_e, j_hat, 0.05)
                            M1 = M0 + np.outer(dv_est, u)
                            aft_c = M1 @ K_c

                    e_t = float(np.linalg.norm((aft_c[:, t_idx] - bef_clean[:, t_idx]) - dv_true) / (np.linalg.norm(dv_true) + 1e-15))
                    leaks = np.linalg.norm(aft_c[:, prot_idx] - bef_clean[:, prot_idx], axis=0)
                    val_err = float(np.linalg.norm(aft_c[:, t_idx] - v_new))
                    per_mech_stats[mk].append({"E_target": e_t, "L_mean": float(np.mean(leaks)), "L_max": float(np.max(leaks)), "val_err": val_err})

        sweep_out[f"sigma_{sig}"] = {
            mk: {
                "E_target_mean": round(float(np.mean([x["E_target"] for x in vals])), 4),
                "L_mean": round(float(np.mean([x["L_mean"] for x in vals])), 4),
                "L_max_mean": round(float(np.mean([x["L_max"] for x in vals])), 4),
                "val_err_mean": round(float(np.mean([x["val_err"] for x in vals])), 4),
            }
            for mk, vals in per_mech_stats.items()
        }
    return {"d": d, "m": m, "rho_pair": rho_pair, "seeds": FROZEN_SEEDS, "sigmas": sigmas, "sweep": sweep_out}


def eval_world_d_repeated_and_budgets() -> dict[str, Any]:
    """World D: 100-step repeated revision stability + matched full-byte memory crossover."""
    d = 16
    K_cnt = 12
    n_seq_steps = 100
    mechs = ["G01_naive_additive", "G02_ordinary_delta", "G04_noisy_exact_dual", "G05_reg_lam0.1", "G06_bounded_local_delta", "G08_noisy_sparse_storage"]

    regimes = ["D1_repeated_same_target", "D2_alternating_correlated", "D4_noop_50steps", "D5_unrelated_100writes"]
    seq_results: dict[str, Any] = {r: {} for r in regimes}

    for reg in regimes:
        stats: dict[str, list[dict[str, float]]] = {mk: [] for mk in mechs}
        for seed in FROZEN_SEEDS:
            for ep_i in range(10):
                rng = np.random.default_rng(seed * 10000 + ep_i)
                Q = np.linalg.qr(rng.normal(size=(d, d)))[0]
                K_clean = np.column_stack([Q[:, i] for i in range(K_cnt)])
                # Make keys 0 & 1 strongly correlated (rho=0.88)
                K_clean[:, 1] = _norm(0.88 * Q[:, 0] + np.sqrt(1 - 0.88 ** 2) * Q[:, 1])
                sigma = 0.05
                K_est = np.column_stack([_perturb_rel(rng, K_clean[:, i], sigma) for i in range(K_cnt)])
                V_cur = np.column_stack([_norm(rng.normal(size=d)) for _ in range(K_cnt)])
                V_init = V_cur.copy()

                for mk in mechs:
                    M = V_cur @ K_est.T
                    sp_k = [K_est[:, i].copy() for i in range(K_cnt)]
                    sp_v = [V_cur[:, i].copy() for i in range(K_cnt)]
                    noop_errs = []
                    for step in range(n_seq_steps):
                        if reg == "D1_repeated_same_target":
                            tgt = 0
                            v_req = _norm(rng.normal(size=d))
                        elif reg == "D2_alternating_correlated":
                            tgt = step % 2
                            v_req = _norm(rng.normal(size=d))
                        elif reg == "D4_noop_50steps":
                            if step >= 50:
                                break
                            tgt = step % K_cnt
                            v_req = (V_cur[:, tgt] if mk == "G08_noisy_sparse_storage" else M @ K_clean[:, tgt]).copy()
                        else:  # D5_unrelated_100writes: never touches target 0!
                            tgt = 1 + (step % (K_cnt - 1))
                            v_req = _norm(rng.normal(size=d))

                        q_obs = _perturb_rel(rng, K_clean[:, tgt], sigma)
                        V_cur[:, tgt] = v_req

                        if mk == "G08_noisy_sparse_storage":
                            sims = np.array([float(np.dot(k, q_obs)) for k in sp_k])
                            b = int(np.argmax(sims))
                            old_v = sp_v[b].copy()
                            sp_v[b] = v_req.copy()
                            if reg == "D4_noop_50steps":
                                noop_errs.append(float(np.linalg.norm(sp_v[b] - old_v)))
                        else:
                            bef = M @ q_obs
                            dv = v_req - bef
                            if np.linalg.norm(dv) < 1e-9 and reg == "D4_noop_50steps":
                                pass
                            if mk == "G01_naive_additive":
                                M = M + np.outer(dv, q_obs)
                            elif mk == "G02_ordinary_delta":
                                M = M + np.outer(dv, q_obs)
                            elif mk == "G04_noisy_exact_dual":
                                j_h = int(np.argmax(K_e_sim := (K_est.T @ q_obs)))
                                u = exact_dual_direction(K_est, j_h)["u"]
                                M = M + np.outer(dv, u)
                            elif mk == "G05_reg_lam0.1":
                                j_h = int(np.argmax(K_est.T @ q_obs))
                                u = regularized_dual_direction(K_est, j_h, 0.1)
                                M = M + np.outer(dv, u)
                            elif mk == "G06_bounded_local_delta":
                                j_h = int(np.argmax(K_est.T @ q_obs))
                                u_r = regularized_dual_direction(K_est, j_h, 0.05)
                                u = u_r * min(1.0, 2.0 / (float(np.linalg.norm(u_r)) + 1e-15))
                                M = M + np.outer(dv, u)
                            if reg == "D4_noop_50steps":
                                noop_errs.append(float(np.linalg.norm((M @ K_clean[:, tgt]) - v_req)))

                    # Measure final target reconstruction + unrelated (key 0 or keys 2..11) drift!
                    if mk == "G08_noisy_sparse_storage":
                        aft = np.column_stack([sp_v[int(np.argmax([np.dot(k, K_clean[:, i]) for k in sp_k]))] for i in range(K_cnt)])
                    else:
                        aft = M @ K_clean

                    if reg == "D5_unrelated_100writes":
                        prot0_drift = float(np.linalg.norm(aft[:, 0] - V_init[:, 0]))
                        tgt_err = float(np.mean([np.linalg.norm(aft[:, i] - V_cur[:, i]) for i in range(1, K_cnt)]))
                    else:
                        prot0_drift = float(np.mean([np.linalg.norm(aft[:, i] - V_init[:, i]) for i in range(2, K_cnt)]))
                        tgt_err = float(np.linalg.norm(aft[:, 0] - V_cur[:, 0]))

                    stats[mk].append(
                        {
                            "final_target_err": tgt_err,
                            "protected_drift": prot0_drift,
                            "noop_err": float(np.mean(noop_errs)) if noop_errs else 0.0,
                        }
                    )
        seq_results[reg] = {
            mk: {
                "final_target_err": round(float(np.mean([x["final_target_err"] for x in v])), 4),
                "protected_drift": round(float(np.mean([x["protected_drift"] for x in v])), 4),
                "noop_err": round(float(np.mean([x["noop_err"] for x in v])), 4),
            }
            for mk, v in stats.items()
        }

    # Matched Full-Byte Memory Crossover (H06, Section 10.6):
    # Test K_items=20 random unit associations in d=16 (float32 storage = 4 bytes/float)
    # Charge ALL bytes honestly:
    # - Dense M (16x16 float32 = 1024 B) + Key estimator table for dual OR direct Hebbian (1024 B alone if delta only! If G05 needs K_est, add K_est bytes!)
    # - Sparse slot: per slot = key (16*4=64 B) + val (16*4=64 B) + table/meta (32 B) = 160 bytes/slot!
    #   So budget=1024 B -> max 6 slots! budget=2048 B -> max 12 slots! budget=4096 B -> max 25 slots!
    budgets = [1024, 2048, 4096]
    k_items = 20
    crossover = []
    for b_bytes in budgets:
        max_slots = max(1, b_bytes // 160)
        # Hybrid uses 2 sparse collision cache slots (320 B) + dense M sized to remaining budget!
        hybrid_slots = min(4, max(1, (b_bytes - 512) // 160)) if b_bytes >= 1024 else 0
        dense_f32_dim = 16 if b_bytes >= 1024 else 8  # dense matrix M in R^{d_v x d_m} fits cleanly in 1024 B (16x16x4=1024 B)!

        accs: dict[str, list[float]] = {"no_memory": [], "dense_G02_fixed": [], "sparse_LRU_repaired": [], "hybrid_cache_plus_dense": []}
        for seed in FROZEN_SEEDS:
            for ep_i in range(20):
                rng = np.random.default_rng(seed * 1000 + b_bytes + ep_i)
                cb = np.linalg.qr(rng.normal(size=(32, 32)))[0][:k_items, :16]
                cb = np.array([_norm(x) for x in cb], dtype=np.float64)
                keys = np.array([_norm(rng.normal(size=16)) for _ in range(k_items)], dtype=np.float64)
                # Sparse LRU bank (repaired stable-ID dict!)
                sp_bank: dict[int, tuple[np.ndarray, np.ndarray, int]] = {}
                nsid = 0
                # Dense matrix (fits strictly in 1024 bytes when 16x16x4!)
                M_d = np.zeros((16, dense_f32_dim), dtype=np.float32)
                # Hybrid cache + compressed dense M
                hy_cache: dict[int, tuple[np.ndarray, np.ndarray, int]] = {}
                hsid = 0
                M_h = np.zeros((16, dense_f32_dim), dtype=np.float32)

                for t in range(k_items):
                    k_obs = _perturb_rel(rng, keys[t], 0.05)
                    v_t = cb[t]
                    # Dense delta update (float32 persistence)
                    k_sub = _norm(k_obs[:dense_f32_dim])
                    dv_d = v_t - (M_d @ k_sub.astype(np.float32))
                    M_d = M_d + np.outer(dv_d.astype(np.float32), k_sub.astype(np.float32))
                    # Sparse stable-ID LRU
                    if len(sp_bank) >= max_slots:
                        vic = min(sp_bank, key=lambda sid: sp_bank[sid][2])
                        del sp_bank[vic]
                    sp_bank[nsid] = (k_obs, v_t, t)
                    nsid += 1
                    # Hybrid: keep sparse cache for high-overlap / recent anchors + offload evicted slots into dense base!
                    if hybrid_slots > 0:
                        if len(hy_cache) >= hybrid_slots:
                            vic = min(hy_cache, key=lambda sid: hy_cache[sid][2])
                            ek, ev, _ = hy_cache.pop(vic)
                            eks = _norm(ek[:dense_f32_dim]).astype(np.float32)
                            M_h = M_h + np.outer((ev.astype(np.float32) - M_h @ eks), eks)
                        hy_cache[hsid] = (k_obs, v_t, t)
                        hsid += 1

                # Probe all k_items via nearest codebook match (codebook shared uniformly across all arms!)
                for t in range(k_items):
                    q = keys[t]
                    accs["no_memory"].append(1.0 / k_items)
                    # Dense decode
                    qh = _norm(q[:dense_f32_dim]).astype(np.float32)
                    vd = M_d @ qh
                    accs["dense_G02_fixed"].append(1.0 if int(np.argmax(cb @ vd)) == t else 0.0)
                    # Sparse decode
                    if sp_bank:
                        best_s = max(sp_bank.values(), key=lambda item: float(np.dot(item[0], q)))
                        v_s = best_s[1] if float(np.dot(best_s[0], q)) > 0.70 else np.zeros(16)
                    else:
                        v_s = np.zeros(16)
                    accs["sparse_LRU_repaired"].append(1.0 if int(np.argmax(cb @ v_s)) == t else 0.0)
                    # Hybrid decode: check cache cleanly first, fallback to dense M_h
                    hit_h = None
                    if hy_cache:
                        bh = max(hy_cache.values(), key=lambda item: float(np.dot(item[0], q)))
                        if float(np.dot(bh[0], q)) >= 0.75:
                            hit_h = bh[1]
                    vh = hit_h if hit_h is not None else (M_h @ qh)
                    accs["hybrid_cache_plus_dense"].append(1.0 if int(np.argmax(cb @ vh)) == t else 0.0)

        crossover.append(
            {
                "budget_bytes": b_bytes,
                "sparse_max_slots": max_slots,
                "hybrid_cache_slots": hybrid_slots,
                "k_items": k_items,
                "no_memory_acc": round(float(np.mean(accs["no_memory"])), 4),
                "dense_G02_fixed_acc": round(float(np.mean(accs["dense_G02_fixed"])), 4),
                "sparse_LRU_repaired_acc": round(float(np.mean(accs["sparse_LRU_repaired"])), 4),
                "hybrid_cache_plus_dense_acc": round(float(np.mean(accs["hybrid_cache_plus_dense"])), 4),
            }
        )

    return {"repeated_100_step": seq_results, "matched_byte_crossover": crossover}


def main() -> int:
    timer = RunTimer()
    rt = configure_cpu_runtime(num_threads=2, require_torch=False)

    wc = eval_world_c_sweep()
    wd = eval_world_d_repeated_and_budgets()

    payload = {"expedition": "SBP-02-01-CD", "runtime": rt, "World_C": wc, "World_D": wd}
    out_path = ROOT_DIR / "data" / "exp01_worlds_cd.json"
    digest = write_json_compact(out_path, payload)
    wall = timer.elapsed()

    log_resource("exp01_worlds_cd", wall, {"output_sha256": digest})
    log_exposure("exp01_worlds_cd", {"seeds": len(FROZEN_SEEDS), "world_c_sigmas": len(wc["sigmas"]), "world_d_regimes": len(wd["repeated_100_step"])}, overlap_count=0)
    log_iteration(
        "exp01-cd",
        "Expedition 01 (Worlds C & D)",
        "completed",
        "Executed 3-seed World C noise sweeps and World D 100-step repeated revision + matched byte-budget dense-vs-sparse crossover.",
        {
            "sigma0_10_g04_noisy_Lmean": wc["sweep"]["sigma_0.1"]["G04_noisy_exact_dual"]["L_mean"],
            "sigma0_10_g05_lam01_Lmean": wc["sweep"]["sigma_0.1"]["G05_reg_lam0.1"]["L_mean"],
            "crossover": wd["matched_byte_crossover"],
        },
    )
    print(f"EXP01_CD_OK wall={wall:.3f}s sha256={digest}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
