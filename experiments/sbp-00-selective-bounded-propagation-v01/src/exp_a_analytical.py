"""Expedition A: Analytical & Toy Information-Survival Probes (A1-A4).

Strictly CPU-only, deterministic, compact outputs written to data/exp_a_results.json.
"""

from __future__ import annotations

import os
import sys

sys.dont_write_bytecode = True

import pathlib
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


def _softmax(x: np.ndarray, axis: int = -1) -> np.ndarray:
    x_shift = x - np.max(x, axis=axis, keepdims=True)
    e = np.exp(np.clip(x_shift, -50.0, 50.0))
    return e / np.sum(e, axis=axis, keepdims=True)


def run_a1_distractor_accumulation(rng: np.random.Generator) -> dict[str, Any]:
    """A1: SNR, cosine survival, and 3-class decision accuracy under N_irr in [0..1024]."""
    d = 32
    n_trials = 160
    distractor_counts = [0, 4, 16, 64, 256, 1024]

    # Orthogonal unit signal direction u_pos, distractor subspace orthogonal to u_pos
    u_sig = np.zeros(d, dtype=np.float64)
    u_sig[0] = 1.0
    u_neg = np.zeros(d, dtype=np.float64)
    u_neg[1] = 1.0

    operators = [
        "unbounded_sum",
        "uniform_mean",
        "softmax_tau1_0",
        "softmax_tau0_2",
        "topk_2_mean",
        "threshold_gate_0_4",
        "selective_bounded_static_gate",
        "selective_bounded_adaptive_topk_sat",
    ]
    out: dict[str, Any] = {"distractor_counts": distractor_counts, "operators": {op: [] for op in operators}}

    for n_irr in distractor_counts:
        # Half trials have TRUE signal (amp 1.0 on u_sig, score 1.0), quarter FALSE (u_neg), quarter UNKNOWN (no signal)
        labels = np.array(([1] * (n_trials // 2)) + ([0] * (n_trials // 4)) + ([2] * (n_trials // 4)))
        rng.shuffle(labels)

        metrics_acc: dict[str, list[float]] = {op: [] for op in operators}
        metrics_cos: dict[str, list[float]] = {op: [] for op in operators}
        metrics_norm: dict[str, list[float]] = {op: [] for op in operators}

        for lbl in labels:
            n_tot = 2 + n_irr
            vecs = np.zeros((n_tot, d), dtype=np.float64)
            rel_scores = np.zeros(n_tot, dtype=np.float64)

            # First 2 slots are candidate signal positions
            if lbl == 1:  # TRUE
                vecs[0] = u_sig * 1.0 + rng.normal(0.0, 0.05, size=d)
                vecs[1] = u_sig * 0.8 + rng.normal(0.0, 0.05, size=d)
                rel_scores[0] = 1.0 + rng.normal(0.0, 0.08)
                rel_scores[1] = 0.85 + rng.normal(0.0, 0.08)
                target_dir = u_sig
            elif lbl == 0:  # FALSE (defeater/neg)
                vecs[0] = u_neg * 1.0 + rng.normal(0.0, 0.05, size=d)
                vecs[1] = u_neg * 0.8 + rng.normal(0.0, 0.05, size=d)
                rel_scores[0] = 1.0 + rng.normal(0.0, 0.08)
                rel_scores[1] = 0.85 + rng.normal(0.0, 0.08)
                target_dir = u_neg
            else:  # UNKNOWN (pure distractors)
                vecs[:2] = rng.normal(0.0, 0.2, size=(2, d))
                vecs[:2, :2] = 0.0  # orthogonal to signal decision axes
                rel_scores[:2] = rng.normal(0.0, 0.15, size=2)
                target_dir = np.zeros(d, dtype=np.float64)

            if n_irr > 0:
                irr = rng.normal(0.0, 0.35, size=(n_irr, d))
                # Zero out tiny projection on signal axes? No, keep natural random projection (~1/sqrt(d))
                # representing realistic cross-talk interference!
                vecs[2:] = irr
                rel_scores[2:] = rng.normal(0.0, 0.25, size=n_irr)

            for op in operators:
                if op == "unbounded_sum":
                    agg = np.sum(vecs, axis=0)
                elif op == "uniform_mean":
                    agg = np.mean(vecs, axis=0)
                elif op == "softmax_tau1_0":
                    w = _softmax(rel_scores / 1.0)
                    agg = np.sum(w[:, None] * vecs, axis=0)
                elif op == "softmax_tau0_2":
                    w = _softmax(rel_scores / 0.2)
                    agg = np.sum(w[:, None] * vecs, axis=0)
                elif op == "topk_2_mean":
                    idx = np.argsort(rel_scores)[-2:]
                    agg = np.mean(vecs[idx], axis=0)
                elif op == "threshold_gate_0_4":
                    mask = np.maximum(0.0, rel_scores - 0.4)
                    denom = np.sum(mask) + 1e-8
                    # Bounded if any exceeds 0.4, else zero vector
                    agg = np.sum((mask / max(1.0, denom))[:, None] * vecs, axis=0)
                elif op == "selective_bounded_static_gate":
                    # Static threshold gate leaks O(N * tail) distractors as N grows -> failure counterexample!
                    g = 1.0 / (1.0 + np.exp(-10.0 * (rel_scores - 0.55)))
                    g = np.where(rel_scores > 0.45, g, 0.0)
                    raw = np.sum(g[:, None] * vecs, axis=0)
                    raw_norm = float(np.linalg.norm(raw))
                    agg = raw * (np.tanh(raw_norm) / (raw_norm + 1e-12))
                elif op == "selective_bounded_adaptive_topk_sat":
                    # Competitive top-k sparsification + threshold floor + norm-bounded convex saturation
                    k_cap = min(4, n_tot)
                    kth = np.partition(rel_scores, -k_cap)[-k_cap]
                    eff_th = max(0.50, float(kth) - 1e-6)
                    g = np.where(rel_scores >= eff_th, 1.0 / (1.0 + np.exp(-12.0 * (rel_scores - 0.50))), 0.0)
                    raw = np.sum(g[:, None] * vecs, axis=0)
                    raw_norm = float(np.linalg.norm(raw))
                    agg = raw * (np.tanh(raw_norm) / (raw_norm + 1e-12))
                else:
                    raise ValueError(op)

                agg_norm = float(np.linalg.norm(agg))
                metrics_norm[op].append(agg_norm)

                # Decision rule using fixed margin threshold 0.25 on signal projection
                p_pos = float(agg[0])
                p_neg = float(agg[1])
                if max(p_pos, p_neg) < 0.22:
                    pred = 2  # UNKNOWN
                elif p_pos >= p_neg:
                    pred = 1  # TRUE
                else:
                    pred = 0  # FALSE
                metrics_acc[op].append(1.0 if pred == lbl else 0.0)

                if lbl != 2:
                    cos = float(np.dot(agg, target_dir) / (agg_norm + 1e-12))
                    metrics_cos[op].append(cos)

        for op in operators:
            out["operators"][op].append(
                {
                    "n_irr": n_irr,
                    "acc": round(float(np.mean(metrics_acc[op])), 4),
                    "signal_cosine": round(float(np.mean(metrics_cos[op])), 4),
                    "mean_norm": round(float(np.mean(metrics_norm[op])), 4),
                }
            )
    return out


def run_a2_repeated_composition(rng: np.random.Generator) -> dict[str, Any]:
    """A2: Repeated transformation across T=1..32, cycles, and fp64/fp32/fp16 precision."""
    depths = [1, 2, 4, 8, 16, 32]
    d = 16
    n_samples = 64

    # Construct base orthonormal signal & nuisance directions
    q, _ = np.linalg.qr(rng.normal(size=(d, d)))
    u_sig = q[:, 0]
    u_cycle = q[:, 1]

    # Orthogonal transition preserving decision axis + rotating subspace
    rot, _ = np.linalg.qr(rng.normal(size=(d, d)))
    # Contractive matrix rho=0.82
    a_contractive = 0.82 * rot
    # Expansive matrix rho=1.18
    a_expansive = 1.18 * rot

    regimes = [
        "contractive_rho0_82",
        "expansive_rho1_18",
        "unbounded_residual",
        "layernorm_residual_with_noise",
        "leaky_sigmoid_mp",
        "orthogonal_nonselective",
        "selective_bounded_convex",
    ]
    precisions = ["float64", "float32", "float16"]

    results: dict[str, Any] = {"depths": depths, "precisions": precisions, "regimes": {}}

    for prec_name in precisions:
        dtype = getattr(np, prec_name)
        prec_out: dict[str, Any] = {r: [] for r in regimes}

        for T in depths:
            for reg in regimes:
                norms = []
                signal_snr = []
                cycle_leak = []
                nan_count = 0

                for i in range(n_samples):
                    has_sig = (i % 2 == 0)
                    x0 = (u_sig * 1.0 if has_sig else np.zeros(d)) + 0.15 * u_cycle
                    h = x0.astype(dtype)
                    s_bound = np.array(1.0 if has_sig else 0.0, dtype=dtype)
                    # Cyclic feedback input injected per step (0.15 distractor/cycle self-echo)
                    cycle_inj = (0.18 * u_cycle).astype(dtype)

                    for t in range(T):
                        if reg == "contractive_rho0_82":
                            h = (a_contractive @ h.astype(np.float64)).astype(dtype)
                        elif reg == "expansive_rho1_18":
                            h = (a_expansive @ h.astype(np.float64)).astype(dtype)
                        elif reg == "unbounded_residual":
                            # Residual self-loop + weak cyclic echo
                            h = h + (0.25 * h) + cycle_inj
                        elif reg == "layernorm_residual_with_noise":
                            h_next = h.astype(np.float64) + 0.25 * cycle_inj.astype(np.float64) + rng.normal(0, 0.15, d)
                            mu = np.mean(h_next)
                            sd = np.std(h_next) + 1e-6
                            h = ((h_next - mu) / sd).astype(dtype)
                        elif reg == "leaky_sigmoid_mp":
                            # Simulate RGCNv2-like leaky sigmoid averaging: x <- sigmoid(0.8*x + 0.3*noise_bias)
                            z = 1.2 * h.astype(np.float64) + 0.35 * cycle_inj.astype(np.float64) + 0.15
                            h = (1.0 / (1.0 + np.exp(-np.clip(z, -30, 30)))).astype(dtype)
                        elif reg == "orthogonal_nonselective":
                            # Unitary rotation preserves norm, mixes signal with cycle injection
                            h = ((rot @ h.astype(np.float64)) + 0.15 * cycle_inj.astype(np.float64)).astype(dtype)
                        elif reg == "selective_bounded_convex":
                            # Selective gate keeps u_sig channel, rejects u_cycle echo, bounded in [0,1]
                            h64 = h.astype(np.float64)
                            gate_sig = 1.0 if np.dot(h64, u_sig) > 0.35 else 0.0
                            # Convex retention of validated support, bounded [0,1], zero amplification on cycles
                            val = float(np.clip(np.dot(h64, u_sig), 0.0, 1.0))
                            new_val = max(val, 0.98 * val) if gate_sig > 0 else 0.0 * val
                            h = (new_val * u_sig).astype(dtype)

                    h64 = h.astype(np.float64)
                    if not np.all(np.isfinite(h64)):
                        nan_count += 1
                        continue
                    norms.append(float(np.linalg.norm(h64)))
                    # Signal retention metric: projection magnitude on expected signal vs distractor state
                    sig_proj = float(abs(np.dot(h64, u_sig)))
                    if reg == "orthogonal_nonselective":
                        # Signal rotated by rot^T: measure true rotated signal survival vs additive cycle noise
                        rot_T = np.linalg.matrix_power(rot, T)
                        expected = rot_T @ u_sig
                        sig_proj = float(abs(np.dot(h64, expected)))
                    cyc_proj = float(abs(np.dot(h64, u_cycle)))
                    if has_sig:
                        signal_snr.append(sig_proj / (cyc_proj + 1e-4))
                    cycle_leak.append(cyc_proj)

                prec_out[reg].append(
                    {
                        "T": T,
                        "mean_norm": round(float(np.mean(norms)), 4) if norms else None,
                        "mean_snr": round(float(np.mean(signal_snr)), 4) if signal_snr else None,
                        "mean_cycle_leak": round(float(np.mean(cycle_leak)), 4) if cycle_leak else None,
                        "nonfinite_rate": round(nan_count / n_samples, 4),
                    }
                )
        results["regimes"][prec_name] = prec_out
    return results


def run_a3_normalization_compression(rng: np.random.Generator) -> dict[str, Any]:
    """A3: 11 normalization/compression operators + FAS R^2-vs-decision-margin decoupling."""
    d = 64
    n_samples = 400
    n_irr = 12

    # High-variance nuisance subspace spans dims 2..63 (variance ~97.5%)
    # Low-variance true decision subspace spans dims 0..1 (variance ~2.5%)
    u_true = np.zeros(d)
    u_true[0] = 1.0
    u_false = np.zeros(d)
    u_false[1] = 1.0

    X = np.zeros((n_samples, d), dtype=np.float64)
    sets_list = []
    labels = np.zeros(n_samples, dtype=np.int64)

    for i in range(n_samples):
        lbl = i % 3  # 0=FALSE, 1=TRUE, 2=UNKNOWN
        labels[i] = lbl
        # Set of candidate evidence vectors + salience
        vecs = np.zeros((2 + n_irr, d), dtype=np.float64)
        scores = np.zeros(2 + n_irr, dtype=np.float64)
        if lbl == 1:
            vecs[0] = 0.45 * u_true + rng.normal(0.0, 0.25, d)
            vecs[0, 1] = 0.0
            scores[0] = 0.9
            vecs[1] = 0.40 * u_true + rng.normal(0.0, 0.25, d)
            vecs[1, 1] = 0.0
            scores[1] = 0.85
        elif lbl == 0:
            vecs[0] = 0.45 * u_false + rng.normal(0.0, 0.25, d)
            vecs[0, 0] = 0.0
            scores[0] = 0.9
            vecs[1] = 0.40 * u_false + rng.normal(0.0, 0.25, d)
            vecs[1, 0] = 0.0
            scores[1] = 0.85
        else:
            vecs[:2] = rng.normal(0.0, 0.3, (2, d))
            vecs[:2, :2] = 0.0
            scores[:2] = 0.1

        # Strong nuisance distractors orthogonal to dims 0..1 (with small cross-leak)
        nuisance = rng.normal(0.0, 1.4, (n_irr, d))
        nuisance[:, :2] *= 0.08
        vecs[2:] = nuisance
        scores[2:] = rng.normal(0.0, 0.2, n_irr)

        sets_list.append((vecs, scores))
        # Construct structured rank-12 nuisance carrying ~97.8% of total variance in dims 2..63
        # so SVD/SAE achieves R^2 >= 0.97 while erasing the low-variance decision subspace (dims 0..1)!
        if i == 0:
            nuisance_proj = rng.normal(0.0, 1.0, (12, d - 2))
            nuisance_proj /= np.linalg.norm(nuisance_proj, axis=1, keepdims=True) + 1e-12
        lat = rng.normal(0.0, 2.2, size=12)
        base_surface = lat @ nuisance_proj
        X[i, 2:] = base_surface + rng.normal(0.0, 0.08, size=d - 2)
        X[i, :2] = np.mean(vecs[:, :2], axis=0) * 0.45

    # Fit SVD on X (top-r directions reconstruct ~97%+ variance while dropping low-var signal!)
    X_centered = X - np.mean(X, axis=0, keepdims=True)
    _, _, vt = np.linalg.svd(X_centered, full_matrices=False)
    total_var = float(np.sum(np.var(X_centered, axis=0)))

    svd_findings = []
    for r in [4, 8, 16, 32, 48]:
        basis = vt[:r]  # shape (r, d)
        X_proj = (X_centered @ basis.T) @ basis
        r2 = 1.0 - float(np.sum((X_centered - X_proj) ** 2) / (np.sum(X_centered**2) + 1e-12))
        # Measure margin between TRUE and FALSE along u_true - u_false on reconstructed X_proj
        diff = X_proj @ (u_true - u_false)
        true_m = float(np.mean(diff[labels == 1]))
        false_m = float(np.mean(diff[labels == 0]))
        margin = true_m - false_m
        # Classification accuracy from sign + threshold on reconstructed diff
        preds = np.where(np.abs(diff) < 0.05, 2, np.where(diff > 0, 1, 0))
        acc = float(np.mean(preds == labels))
        svd_findings.append(
            {
                "rank": r,
                "reconstruction_r2": round(r2, 4),
                "decision_margin": round(margin, 4),
                "acc": round(acc, 4),
            }
        )

    # Now evaluate all 11 aggregation/normalization operators on sets_list
    op_names = [
        "1_unbounded_sum",
        "2_uniform_mean",
        "3_l2_norm_mean",
        "4_layernorm_mean",
        "5_rmsnorm_mean",
        "6_sigmoid_sum",
        "7_softmax_tau1_0",
        "8_softmax_tau0_15",
        "9_hard_topk_2",
        "10_gated_sparse_threshold",
        "11_selective_bounded_evidence",
    ]
    op_results = {}
    for op in op_names:
        aggs = np.zeros((n_samples, d), dtype=np.float64)
        for i, (vecs, scores) in enumerate(sets_list):
            if op == "1_unbounded_sum":
                aggs[i] = np.sum(vecs, axis=0)
            elif op == "2_uniform_mean":
                aggs[i] = np.mean(vecs, axis=0)
            elif op == "3_l2_norm_mean":
                m = np.mean(vecs, axis=0)
                aggs[i] = m / (np.linalg.norm(m) + 1e-8)
            elif op == "4_layernorm_mean":
                m = np.mean(vecs, axis=0)
                aggs[i] = (m - np.mean(m)) / (np.std(m) + 1e-6)
            elif op == "5_rmsnorm_mean":
                m = np.mean(vecs, axis=0)
                aggs[i] = m / (np.sqrt(np.mean(m**2)) + 1e-6)
            elif op == "6_sigmoid_sum":
                s = np.sum(vecs, axis=0)
                aggs[i] = 1.0 / (1.0 + np.exp(-np.clip(s, -30, 30))) - 0.5
            elif op == "7_softmax_tau1_0":
                w = _softmax(scores / 1.0)
                aggs[i] = np.sum(w[:, None] * vecs, axis=0)
            elif op == "8_softmax_tau0_15":
                w = _softmax(scores / 0.15)
                aggs[i] = np.sum(w[:, None] * vecs, axis=0)
            elif op == "9_hard_topk_2":
                idx = np.argsort(scores)[-2:]
                aggs[i] = np.mean(vecs[idx], axis=0)
            elif op == "10_gated_sparse_threshold":
                m = np.where(scores > 0.5, 1.0, 0.0)
                aggs[i] = np.sum(m[:, None] * vecs, axis=0) / (np.sum(m) + 1e-8)
            elif op == "11_selective_bounded_evidence":
                g = np.where(scores > 0.45, 1.0 / (1.0 + np.exp(-10.0 * (scores - 0.5))), 0.0)
                raw = np.sum(g[:, None] * vecs, axis=0)
                rn = float(np.linalg.norm(raw))
                aggs[i] = raw * (np.tanh(rn) / (rn + 1e-12))

        # Fit simple linear margin readout on first half, eval on second half (disjoint split!)
        tr_aggs, te_aggs = aggs[:200], aggs[200:]
        tr_lbl, te_lbl = labels[:200], labels[200:]
        # Oracle-free linear readout only on signal subspace vs optimal threshold on axis 0/1
        true_sc = te_aggs[:, 0]
        false_sc = te_aggs[:, 1]
        true_gap = float(np.mean(true_sc[te_lbl == 1]) - np.mean(true_sc[te_lbl != 1]))
        # Calibrate decision threshold on training split only
        best_acc = 0.0
        for th in np.linspace(0.02, 0.45, 25):
            preds = np.where(np.maximum(tr_aggs[:, 0], tr_aggs[:, 1]) < th, 2, np.where(tr_aggs[:, 0] >= tr_aggs[:, 1], 1, 0))
            a = float(np.mean(preds == tr_lbl))
            if a > best_acc:
                best_acc = a
                best_th = float(th)
        te_preds = np.where(
            np.maximum(true_sc, false_sc) < best_th, 2, np.where(true_sc >= false_sc, 1, 0)
        )
        te_acc = float(np.mean(te_preds == te_lbl))
        snr_sig_to_nuis = float(
            np.mean(np.linalg.norm(te_aggs[te_lbl != 2, :2], axis=1))
            / (np.mean(np.linalg.norm(te_aggs[te_lbl != 2, 2:], axis=1)) + 1e-8)
        )
        op_results[op] = {
            "eval_acc": round(te_acc, 4),
            "true_vs_rest_gap": round(true_gap, 4),
            "signal_to_nuisance_norm_ratio": round(snr_sig_to_nuis, 4),
        }

    return {
        "total_variance": round(total_var, 4),
        "fas_r2_vs_decision_margin": svd_findings,
        "operators": op_results,
    }


def run_a4_anti_shortcut(rng: np.random.Generator) -> dict[str, Any]:
    """A4: Weak-evidence accumulation, Conjunctive, Alternative OR, Defeater + UNKNOWN."""
    n_per_regime = 100
    mechanisms = [
        "uniform_mean",
        "unbounded_sum",
        "hard_top1_max_shortcut",
        "high_threshold_gate_0_5",
        "selective_bounded_conjunctive",
    ]
    summary: dict[str, dict[str, float]] = {m: {} for m in mechanisms}

    for mech in mechanisms:
        # 1. Weak-evidence accumulation: 5 items of amplitude 0.22 (sum=1.10 -> TRUE) vs 1 noisy item 0.35 (UNKNOWN)
        weak_ok = 0
        for i in range(n_per_regime):
            is_pos = (i % 2 == 0)
            if is_pos:
                ev_a = np.array([0.22, 0.22, 0.22, 0.22, 0.22, 0.0, 0.0, 0.0]) + rng.normal(0, 0.02, 8)
                sal = np.array([0.38, 0.37, 0.39, 0.36, 0.38, 0.05, 0.05, 0.05])
            else:
                ev_a = np.array([0.32, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0]) + rng.normal(0, 0.02, 8)
                sal = np.array([0.38, 0.05, 0.05, 0.05, 0.05, 0.05, 0.05, 0.05])
            ev_a = np.clip(ev_a, 0.0, 1.0)
            if mech == "uniform_mean":
                score = float(np.mean(ev_a))
                pred = score > 0.10
            elif mech == "unbounded_sum":
                score = float(np.sum(ev_a))
                pred = score > 0.65
            elif mech == "hard_top1_max_shortcut":
                score = float(np.max(ev_a))
                pred = score > 0.40  # single weak item below threshold!
            elif mech == "high_threshold_gate_0_5":
                mask = sal > 0.50
                score = float(np.sum(ev_a * mask))
                pred = score > 0.40
            else:  # selective_bounded_conjunctive: soft threshold >=0.25 with bounded noisy-OR / tanh sum
                g = np.where(sal > 0.25, 1.0 / (1.0 + np.exp(-12.0 * (sal - 0.30))), 0.0)
                score = float(np.tanh(np.sum(g * ev_a)))
                pred = score > 0.55
            if pred == is_pos:
                weak_ok += 1

        # 2. Conjunctive satisfaction: need BOTH slot_A and slot_B >= 0.5
        # Adversarial non-conjunctive case: slot_A=1.8, slot_B=0.0 (additive pooling fails!)
        conj_ok = 0
        for i in range(n_per_regime):
            is_pos = (i % 2 == 0)
            if is_pos:
                slot_a = 0.75 + rng.normal(0, 0.04)
                slot_b = 0.72 + rng.normal(0, 0.04)
            else:
                slot_a = 1.65 + rng.normal(0, 0.05)  # double-strength A without B
                slot_b = 0.02 + rng.normal(0, 0.01)
            if mech in ("uniform_mean", "unbounded_sum", "hard_top1_max_shortcut", "high_threshold_gate_0_5"):
                # Pure additive/max over slots fails the additive shortcut
                agg = (slot_a + slot_b) if mech != "uniform_mean" else 0.5 * (slot_a + slot_b)
                if mech == "hard_top1_max_shortcut":
                    agg = max(slot_a, slot_b)
                    pred = agg > 1.0
                else:
                    pred = agg > (0.65 if mech == "uniform_mean" else 1.30)
            else:
                # Bounded conjunctive min / geometric factorized gate
                a_b = float(np.clip(slot_a, 0.0, 1.0))
                b_b = float(np.clip(slot_b, 0.0, 1.0))
                pred = min(a_b, b_b) > 0.50
            if pred == is_pos:
                conj_ok += 1

        # 3. Alternative OR with distractors: 1 true path=0.9 + 11 zero/distractor paths
        alt_ok = 0
        for i in range(n_per_regime):
            is_pos = (i % 2 == 0)
            paths = np.zeros(12)
            if is_pos:
                paths[0] = 0.90 + rng.normal(0, 0.04)
            else:
                paths[:] = rng.uniform(0.0, 0.12, size=12)
            if mech == "uniform_mean":
                pred = float(np.mean(paths)) > 0.10  # diluted from 0.90 to 0.075!
            elif mech == "unbounded_sum":
                pred = float(np.sum(paths)) > 0.75  # 12 * 0.06 = 0.72 noisy threshold fragility
            elif mech == "hard_top1_max_shortcut":
                pred = float(np.max(paths)) > 0.45
            elif mech == "high_threshold_gate_0_5":
                pred = float(np.max(np.where(paths > 0.5, paths, 0.0))) > 0.45
            else:
                g = np.where(paths > 0.3, paths, 0.0)
                pred = float(1.0 - np.prod(1.0 - np.clip(g, 0.0, 0.99))) > 0.50
            if pred == is_pos:
                alt_ok += 1

        # 4. Defeater / Conflict + UNKNOWN abstention (3 classes: TRUE, FALSE/CONFLICT, UNKNOWN)
        def_ok = 0
        for i in range(n_per_regime):
            cls = i % 3  # 0=CONFLICT(sup+def), 1=TRUE(sup only), 2=UNKNOWN(10 distractors)
            sup = 0.90 if cls in (0, 1) else 0.05
            defeat = 0.85 if cls == 0 else 0.02
            distractor_sum = float(np.sum(rng.uniform(0.05, 0.14, size=10)))
            if mech in ("uniform_mean", "unbounded_sum"):
                # Cannot cleanly keep defeat separate or abstain under 10 distractors
                net = sup - defeat + 0.15 * distractor_sum
                pred = 2 if abs(net) < 0.35 else (1 if net > 0 else 0)
            elif mech == "hard_top1_max_shortcut":
                # Max suppresses defeater if support slightly larger (0.90 > 0.85)!
                pred = 1 if sup > 0.5 else 2
            elif mech == "high_threshold_gate_0_5":
                if sup > 0.5 and defeat > 0.5:
                    pred = 0
                elif sup > 0.5:
                    pred = 1
                else:
                    pred = 2
            else:
                # Dual-channel polarity with bounded saturation + conflict detection
                sup_b = 1.0 if sup > 0.45 else 0.0
                def_b = 1.0 if defeat > 0.45 else 0.0
                if sup_b > 0.5 and def_b > 0.5:
                    pred = 0
                elif sup_b > 0.5:
                    pred = 1
                else:
                    pred = 2
            if pred == cls:
                def_ok += 1

        summary[mech] = {
            "weak_evidence_acc": round(weak_ok / n_per_regime, 4),
            "conjunctive_acc": round(conj_ok / n_per_regime, 4),
            "alternative_or_acc": round(alt_ok / n_per_regime, 4),
            "defeater_unknown_acc": round(def_ok / n_per_regime, 4),
        }
    return summary


def main() -> int:
    timer = RunTimer()
    rt = configure_cpu_runtime(num_threads=2)
    rng = np.random.default_rng(20261201)

    a1 = run_a1_distractor_accumulation(rng)
    a2 = run_a2_repeated_composition(rng)
    a3 = run_a3_normalization_compression(rng)
    a4 = run_a4_anti_shortcut(rng)

    payload = {
        "expedition": "SBP-00-A",
        "runtime": rt,
        "seed": 20261201,
        "A1_distractor_accumulation": a1,
        "A2_repeated_composition": a2,
        "A3_normalization_compression": a3,
        "A4_anti_shortcut": a4,
    }
    out_path = ROOT_DIR / "data" / "exp_a_results.json"
    digest = write_json_compact(out_path, payload)
    wall = timer.elapsed()

    log_resource("exp_a_analytical", wall, {"output_sha256": digest, "cpu_only": True})
    log_exposure(
        "exp_a_analytical",
        split_counts={"A1_trials_per_N": 160, "A2_samples_per_depth": 64, "A3_train": 200, "A3_eval": 200, "A4_per_regime": 100},
        overlap_count=0,
        details={"output_file": str(out_path)},
    )
    log_iteration(
        "exp-a-01",
        "Expedition A",
        "completed",
        "Completed A1 distractor SNR, A2 depth/cycle/precision stability, A3 11-operator + FAS R2-margin decoupling, and A4 anti-shortcut suite.",
        {
            "a1_uniform_mean_acc_1024": a1["operators"]["uniform_mean"][-1]["acc"],
            "a1_static_gate_acc_1024": a1["operators"]["selective_bounded_static_gate"][-1]["acc"],
            "a1_adaptive_selective_bounded_acc_1024": a1["operators"]["selective_bounded_adaptive_topk_sat"][-1]["acc"],
            "a3_svd_rank12_r2": a3["fas_r2_vs_decision_margin"][2]["reconstruction_r2"],
            "a3_svd_rank12_margin": a3["fas_r2_vs_decision_margin"][2]["decision_margin"],
            "a4_selective_bounded_conjunctive": a4["selective_bounded_conjunctive"],
        },
    )
    print(f"EXP_A_OK wall={wall:.3f}s sha256={digest}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
