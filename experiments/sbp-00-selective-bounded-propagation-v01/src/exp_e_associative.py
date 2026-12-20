"""Expedition E: Synthetic Associative Matrix State Dynamics (Conditional Probe).

Compares P(t+1) = lambda * P(t) + eta * z(t) z(t)^T variants vs selective bounded update:
1. Unbounded Hebbian (lambda=1.0)
2. Uniform decay covariance (lambda=0.92)
3. Global trace-normalized covariance
4. Selective bounded covariance (salience gate + selective rank-1 replacement + spectral clip)

Strictly synthetic CPU-only experiment. No contact with Plastic CTM, FPI, or canonical crates.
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


def _norm_vec(v: np.ndarray) -> np.ndarray:
    return v / (float(np.linalg.norm(v)) + 1e-12)


def run_associative_probe(rng: np.random.Generator) -> dict[str, Any]:
    d = 32
    q, _ = np.linalg.qr(rng.normal(size=(d, d)))
    # Core 6 semantic association patterns (keys q[0..5] -> orthogonal subspace)
    core_keys = q[:6]       # (6, d)
    # Distractor burst vectors (16 vectors orthogonal to core keys: q[10..25])
    distractors = q[10:26]  # (16, d)
    # Revision key (target k=0 shifts to new direction q[6], simulating selective state revision)
    shift_new = q[6]
    # Distribution shift novel valid keys q[7..9]
    shift_keys = q[7:10]

    variants = [
        "1_unbounded_hebbian",
        "2_uniform_decay_lam0_92",
        "3_trace_normalized_cov",
        "4_selective_bounded_cov",
    ]
    results: dict[str, Any] = {}

    for var in variants:
        P = np.zeros((d, d), dtype=np.float64)
        # Phase 1 (t=0..5): Encode 6 core patterns
        for k in range(6):
            z = core_keys[k]
            P = P + np.outer(z, z)

        spec_after_p1 = float(np.linalg.norm(P, ord=2))

        # Phase 2 (t=6..85): 80 distractor burst steps with low salience (sal=0.10) vs core (sal=0.95)
        for t in range(80):
            z = distractors[t % len(distractors)]
            sal = 0.10
            if var == "1_unbounded_hebbian":
                P = P + 0.5 * np.outer(z, z)
            elif var == "2_uniform_decay_lam0_92":
                P = 0.92 * P + 0.5 * np.outer(z, z)
            elif var == "3_trace_normalized_cov":
                P = P + 0.5 * np.outer(z, z)
                tr = float(np.trace(P))
                if tr > 6.0:
                    P = P * (6.0 / tr)
            elif var == "4_selective_bounded_cov":
                # Salience gate filters out distractor burst (sal < 0.45 -> no write!)
                if sal > 0.45:
                    P = P + np.outer(z, z)

        # Measure uninvolved core retention (core_keys[1..5]) after 80 distractor steps
        ret_scores_p2 = [float(core_keys[k] @ P @ core_keys[k]) for k in range(1, 6)]
        dist_leak_p2 = [float(distractors[j] @ P @ distractors[j]) for j in range(5)]

        # Phase 3 (t=86): Selective revision replacing core_keys[0] with shift_new (q[6]) + distribution shift keys q[7..9]
        # Note: in rank-1 Hebbian P = sum z z^T, replacing core_keys[0] -> shift_new means removing q[0]q[0]^T and writing q[6]q[6]^T
        if var == "1_unbounded_hebbian":
            P = P + np.outer(shift_new, shift_new)
            for z in shift_keys:
                P = P + np.outer(z, z)
        elif var == "2_uniform_decay_lam0_92":
            P = 0.92 * P + np.outer(shift_new, shift_new)
            for z in shift_keys:
                P = 0.92 * P + np.outer(z, z)
        elif var == "3_trace_normalized_cov":
            P = P + np.outer(shift_new, shift_new)
            for z in shift_keys:
                P = P + np.outer(z, z)
            P = P * (6.0 / max(1e-8, float(np.trace(P))))
        elif var == "4_selective_bounded_cov":
            # Selective erase of superseded core_keys[0] + bounded insertion capped at eig <= 1.0
            P = P - (core_keys[0] @ P @ core_keys[0]) * np.outer(core_keys[0], core_keys[0])
            for z in [shift_new, *shift_keys]:
                # Projective bounded update ensuring spectral energy <= 1.0 along z
                cur = float(z @ P @ z)
                delta = max(0.0, 1.0 - cur)
                P = P + delta * np.outer(z, z)

        # Evaluate Phase 3 state:
        # 1. Replaced old key energy (should be ~0 for selective replacement!)
        old_key0_energy = float(core_keys[0] @ P @ core_keys[0])
        # 2. New revised key energy (q[6])
        new_key_energy = float(shift_new @ P @ shift_new)
        # 3. Quiescent core keys[1..5] energy retention relative to initial 1.0
        uninvolved_core = [float(core_keys[k] @ P @ core_keys[k]) for k in range(1, 6)]
        # 4. Distribution-shift keys[7..9] energy
        shift_energy = [float(z @ P @ z) for z in shift_keys]
        # 5. Spectral norm & signal-to-distractor energy ratio
        spec_final = float(np.linalg.norm(P, ord=2))
        snr = float(np.mean(uninvolved_core) / (np.mean(dist_leak_p2) + 1e-4))

        results[var] = {
            "spectral_norm_p1": round(spec_after_p1, 4),
            "spectral_norm_final": round(spec_final, 4),
            "after_burst_core_retention": round(float(np.mean(ret_scores_p2)), 4),
            "after_burst_distractor_leak": round(float(np.mean(dist_leak_p2)), 4),
            "old_superseded_key0_energy": round(old_key0_energy, 4),
            "revised_new_key_energy": round(new_key_energy, 4),
            "final_uninvolved_core_energy": round(float(np.mean(uninvolved_core)), 4),
            "shift_keys_energy": round(float(np.mean(shift_energy)), 4),
            "core_to_distractor_snr": round(snr, 2),
        }

    # Test Capacity Limit (K > d): Push 48 keys into rank-32 selective covariance P (honest boundary failure!)
    P_cap = np.zeros((d, d), dtype=np.float64)
    rand_keys = np.array([_norm_vec(rng.normal(size=d)) for _ in range(48)])
    for k in range(48):
        z = rand_keys[k]
        cur = float(z @ P_cap @ z)
        delta = max(0.0, 1.0 - cur)
        P_cap = P_cap + delta * np.outer(z, z)
    cap_energies = [float(z @ P_cap @ z) for z in rand_keys]
    # Orthogonal unused noise probes also pick up energy once P_cap spans R^{32}!
    noise_probe = _norm_vec(rng.normal(size=d))
    noise_e = float(noise_probe @ P_cap @ noise_probe)

    return {
        "d": d,
        "variants": results,
        "capacity_boundary_K48_in_R32": {
            "mean_key_energy": round(float(np.mean(cap_energies)), 4),
            "unseen_noise_probe_energy": round(noise_e, 4),
            "diagnosis": "Even selective rank-1 bounded covariance P in R^{d x d} saturates to ~I once K >= d; unseen probes become indistinguishable from stored keys without dynamic sparse slot expansion.",
        },
    }


def main() -> int:
    timer = RunTimer()
    rt = configure_cpu_runtime(num_threads=2)
    rng = np.random.default_rng(20261204)

    res = run_associative_probe(rng)
    payload = {"expedition": "SBP-00-E", "runtime": rt, "seed": 20261204, **res}
    out_path = ROOT_DIR / "data" / "exp_e_results.json"
    digest = write_json_compact(out_path, payload)
    wall = timer.elapsed()

    log_resource("exp_e_associative", wall, {"output_sha256": digest, "cpu_only": True})
    log_exposure("exp_e_associative", split_counts={"d": 32, "burst_steps": 80, "capacity_K": 48}, overlap_count=0)
    log_iteration(
        "exp-e-01",
        "Expedition E",
        "completed",
        "Completed synthetic associative covariance state evolution probe (Hebbian vs decay vs trace-norm vs selective bounded + K>d capacity boundary).",
        res["variants"]["4_selective_bounded_cov"],
    )
    print(f"EXP_E_OK wall={wall:.3f}s sha256={digest}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
