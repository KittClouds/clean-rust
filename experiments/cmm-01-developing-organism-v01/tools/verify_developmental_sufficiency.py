"""Small deterministic CPU fixtures for the restricted RLS derivation.

This is an exact-mathematics instrument, not a CMM model or neural result.
It compares full RLS against the (e, K) projected recurrence on a fixed
orthonormal subspace and records boundary/twin counterexamples.
"""

from __future__ import annotations

import json
import time
from pathlib import Path

import numpy as np


def projected_update(e: np.ndarray, k: np.ndarray, a: np.ndarray, y: float):
    residual = y - float(a @ e)
    denom = 1.0 + float(a @ k @ a)
    e_next = e + (k @ a) * (residual / denom)
    k_next = k - np.outer(k @ a, k @ a) / denom
    return e_next, k_next


def run() -> dict:
    started = time.perf_counter()
    rng = np.random.default_rng(20261212)
    d, s, events = 8, 3, 32

    raw = rng.normal(size=(d, s))
    u, _ = np.linalg.qr(raw, mode="reduced")
    a0 = rng.normal(size=(d, d))
    h = a0.T @ a0 + 0.5 * np.eye(d)
    w = rng.normal(size=d) * 0.1
    b = h @ w

    e = u.T @ w
    k = u.T @ np.linalg.solve(h, u)
    initial_h = h.copy()
    initial_b = b.copy()
    max_e_error = 0.0
    max_k_error = 0.0
    max_prediction_error = 0.0

    for _ in range(events):
        a = rng.normal(size=s)
        y = float(rng.normal())
        x = u @ a

        h = h + np.outer(x, x)
        b = b + x * y
        w = np.linalg.solve(h, b)
        e, k = projected_update(e, k, a, y)

        k_full = u.T @ np.linalg.solve(h, u)
        max_e_error = max(max_e_error, float(np.max(np.abs(e - u.T @ w))))
        max_k_error = max(max_k_error, float(np.max(np.abs(k - k_full))))
        for _probe in range(3):
            c = rng.normal(size=s)
            max_prediction_error = max(
                max_prediction_error,
                abs(float(c @ e) - float((u @ c) @ w)),
            )

    # Same present execution e=0, distinct K, one identical teaching event.
    u_twin = np.array([[1.0], [0.0], [0.0]])
    h1 = np.diag([1.0, 2.0, 3.0])
    h2 = np.diag([2.0, 2.0, 3.0])
    e1 = e2 = np.zeros(1)
    k1 = u_twin.T @ np.linalg.solve(h1, u_twin)
    k2 = u_twin.T @ np.linalg.solve(h2, u_twin)
    e1_after, _ = projected_update(e1, k1, np.ones(1), 1.0)
    e2_after, _ = projected_update(e2, k2, np.ones(1), 1.0)

    # An event outside U is intentionally outside the theorem's contract.
    h_out = np.eye(3)
    w_out = np.zeros(3)
    x_out = np.array([0.0, 1.0, 0.0])
    h_out += np.outer(x_out, x_out)
    w_after_out = np.linalg.solve(h_out, x_out)
    out_of_subspace_probe_change = float(np.array([0.0, 1.0, 0.0]) @ w_after_out)

    # Verify the scalar CMM alpha/beta recurrence identity independently.
    retention = 0.95
    denominator_cases = {}
    for n in (2, 20):
        alpha = beta = 0.0
        for _ in range(n):
            alpha = retention * alpha + 1.0
            beta = retention * beta + 1.0
        moment = alpha / beta
        beta_before = beta
        alpha = retention * alpha + 0.0
        beta = retention * beta + 1.0
        observed = alpha / beta
        predicted = moment + (0.0 - moment) / (retention * beta_before + 1.0)
        denominator_cases[str(n)] = {
            "moment_before": moment,
            "beta_before": beta_before,
            "moment_after_zero_input": observed,
            "recurrence_prediction": predicted,
            "absolute_error": abs(observed - predicted),
        }

    result = {
        "schema": "cmm-01-developmental-sufficiency-fixture-v1",
        "instrument": "numpy float64; deterministic CPU; no learned model",
        "seed": 20261212,
        "dimensions": {"ambient": d, "subspace": s, "teaching_events": events},
        "full_vs_projected": {
            "max_execution_state_abs_error": max_e_error,
            "max_developmental_geometry_abs_error": max_k_error,
            "max_allowed_probe_prediction_abs_error": max_prediction_error,
            "pass_tolerance": 1e-11,
            "pass": max(max_e_error, max_k_error, max_prediction_error) < 1e-11,
        },
        "continuation_twins": {
            "same_current_execution": True,
            "K1": float(k1[0, 0]),
            "K2": float(k2[0, 0]),
            "after_same_event_e1": float(e1_after[0]),
            "after_same_event_e2": float(e2_after[0]),
            "post_event_prediction_difference": abs(float(e1_after[0] - e2_after[0])),
        },
        "scope_boundary": {
            "out_of_subspace_event": x_out.tolist(),
            "full_model_out_of_subspace_probe_change": out_of_subspace_probe_change,
            "interpretation": "The theorem makes no parity claim for this event/probe outside U.",
        },
        "cmm_denominator_scalar_fixture": {
            "retention": retention,
            "cases": denominator_cases,
            "interpretation": "Checks the pre-RMSNorm scalar recurrence only; not complete-network causal evidence.",
        },
        "runtime_seconds": time.perf_counter() - started,
        "initial_state_trace": {
            "initial_h_sha256": __import__("hashlib").sha256(initial_h.tobytes()).hexdigest(),
            "initial_b_sha256": __import__("hashlib").sha256(initial_b.tobytes()).hexdigest(),
        },
    }
    if not result["full_vs_projected"]["pass"]:
        raise AssertionError(result["full_vs_projected"])
    if result["continuation_twins"]["post_event_prediction_difference"] <= 0:
        raise AssertionError(result["continuation_twins"])
    return result


if __name__ == "__main__":
    output = run()
    path = Path(__file__).parents[1] / "artifacts" / "math-reference" / "developmental-sufficiency.json"
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(output, indent=2) + "\n", encoding="utf-8")
    print(json.dumps(output, indent=2))
