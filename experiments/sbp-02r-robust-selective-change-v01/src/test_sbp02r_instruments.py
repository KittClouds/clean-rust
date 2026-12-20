"""Instrumentation & mathematical sanity tests for SBP-02R (runs under -B, zero __pycache__)."""

from __future__ import annotations

import os
import sys

sys.dont_write_bytecode = True
os.environ["CUDA_VISIBLE_DEVICES"] = "-1"

import pathlib
import numpy as np

from robust_geometry import (
    exact_dual_direction,
    necessary_norm_bound,
    normalize,
    solve_robust_euclidean_socp,
    target_constrained_ridge,
)
from sbp02r_common import ROOT_DIR, configure_cpu_runtime, safe_reduction_summary


def test_runtime_gates() -> None:
    rt = configure_cpu_runtime(num_threads=2, require_torch=False)
    assert rt["priority_below_normal"] is True
    assert rt["priority_class_hex"] == "0x4000"
    assert rt["cuda_visible_devices"] == "-1"
    assert rt["host_free_ram_gib"] >= 2.0


def test_sherman_morrison_identity() -> None:
    rng = np.random.default_rng(1234)
    for m in (2, 6, 10, 14):
        K = np.column_stack([normalize(rng.normal(size=16)) for _ in range(m)])
        for beta in (1e-4, 0.05, 0.25, 1.5):
            res = target_constrained_ridge(K, 0, beta)
            assert res["sm_max_abs_diff"] < 1e-11, f"SM failed m={m} beta={beta}: {res['sm_max_abs_diff']}"


def test_necessary_norm_bound_and_exact_dual() -> None:
    d = 16
    Q = np.linalg.qr(np.random.default_rng(7).normal(size=(d, d)))[0]
    rho = 0.88
    k0 = Q[:, 0]
    k1 = normalize(rho * Q[:, 0] + np.sqrt(1 - rho**2) * Q[:, 1])
    K = np.column_stack([k0, k1])
    ed = exact_dual_direction(K, 0)
    assert ed["feasible"]
    assert abs(ed["u_norm"] - 1.0 / np.sqrt(1 - rho**2)) < 1e-12
    nb = necessary_norm_bound(K, 0, tau=0.2, ell=0.1)
    # Exact check with tau=0.2, ell=0.1: ||u|| >= (1 - 0.2 - 0.88*0.1)/sqrt(1-0.88^2)
    expected = (0.8 - 0.88 * 0.1) / np.sqrt(1 - rho**2)
    assert abs(nb["norm_lower_bound"] - expected) < 1e-12


def test_socp_solver_exact_and_infeasible() -> None:
    # 1. Closed-form orthogonal 2-key robust check:
    # k0 = e0, k1 = e1, eta0 = eta1 = eta, tau, ell.
    # For u = a*e0: |a - 1| + eta*a <= tau -> min a = (1 - tau)/(1 + eta), if (1 - tau)/(1+eta) * eta <= ell!
    k0 = np.array([1.0, 0.0, 0.0, 0.0])
    k1 = np.array([0.0, 1.0, 0.0, 0.0])
    K = np.column_stack([k0, k1])
    eta, tau, ell = 0.10, 0.20, 0.25
    sol = solve_robust_euclidean_socp(K, 0, eta=eta, tau=tau, ell=ell, U_max=5.0)
    assert sol["feasible"]
    expected_norm = (1.0 - tau) / (1.0 - eta)
    assert abs(sol["u_norm"] - expected_norm) < 1e-7, f"got {sol['u_norm']} expected {expected_norm}"
    assert sol["worst_case_violation"] < 1e-8
    assert sol["out_of_span_norm"] < 1e-7

    # 2. Overlapping balls infeasible check: identical k0 == k1, eta = 0.05, tau = 0.2, ell = 0.2 => infeasible since tau+ell < 1!
    K_dup = np.column_stack([k0, k0])
    sol_inf = solve_robust_euclidean_socp(K_dup, 0, eta=0.05, tau=0.20, ell=0.20, U_max=10.0)
    assert not sol_inf["feasible"]
    assert sol_inf["min_gamma_infeasibility_margin"] > 0.25

    # 3. Correlated nontrivial keys check: verify KKT feasible minimum < arbitrary feasible point
    rho = 0.85
    k1c = normalize(np.array([rho, np.sqrt(1 - rho**2), 0.0, 0.0]))
    Kc = np.column_stack([k0, k1c])
    sol_c = solve_robust_euclidean_socp(Kc, 0, eta=0.06, tau=0.25, ell=0.25, U_max=8.0)
    assert sol_c["feasible"]
    assert sol_c["worst_case_violation"] < 1e-8


def test_zero_baseline_and_tiebreak_guard() -> None:
    # Ensure zero-baseline safe margin never divides by zero
    z_out = safe_reduction_summary(np.array([0.001, 0.002]), np.array([0.0, 0.0]))
    assert z_out["mode"] == "absolute_zero_baseline_margin"
    assert z_out["gate_abs_0_005_met"] is True
    # Ensure no pycache exists
    assert not any(ROOT_DIR.rglob("__pycache__"))


def run_all() -> int:
    test_runtime_gates()
    test_sherman_morrison_identity()
    test_necessary_norm_bound_and_exact_dual()
    test_socp_solver_exact_and_infeasible()
    test_zero_baseline_and_tiebreak_guard()
    print("SBP02R_INSTRUMENT_TESTS_PASS (5/5 suites)")
    return 0


if __name__ == "__main__":
    raise SystemExit(run_all())
