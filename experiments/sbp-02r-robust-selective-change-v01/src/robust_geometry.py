"""Core float64 linear/robust geometry directions, bounds, and exact Lorentz-cone SOCP solver."""

from __future__ import annotations

from typing import Any

import numpy as np


def normalize(v: np.ndarray) -> np.ndarray:
    n = float(np.linalg.norm(v))
    return v / (n + 1e-15)


def exact_dual_direction(K: np.ndarray, target_idx: int, zero_tol: float = 1e-12) -> dict[str, Any]:
    """Min-norm exact dual u = r_j / ||r_j||^2 where r_j = (I - P_{-j}) k_j."""
    d, m = K.shape
    kj = K[:, target_idx]
    K_prot = np.delete(K, target_idx, axis=1)
    if K_prot.shape[1] == 0:
        r_j = kj.copy()
        prot_rank = 0
    else:
        U, s, _ = np.linalg.svd(K_prot, full_matrices=False)
        tol = max(d, m) * np.finfo(np.float64).eps * (s[0] if len(s) > 0 else 1.0)
        keep = s > max(tol, 1e-13)
        prot_rank = int(np.sum(keep))
        U_eff = U[:, keep]
        r_j = kj - U_eff @ (U_eff.T @ kj)
    r_norm = float(np.linalg.norm(r_j))
    feasible = r_norm > zero_tol
    if feasible:
        u = r_j / (r_norm**2)
        u_norm = float(np.linalg.norm(u))
        e_j = np.zeros(m, dtype=np.float64)
        e_j[target_idx] = 1.0
        solver_res = float(np.linalg.norm(K.T @ u - e_j))
    else:
        u = np.zeros(d, dtype=np.float64)
        u_norm = float("inf")
        solver_res = 1.0
    return {
        "feasible": feasible,
        "r_j": r_j,
        "r_norm": r_norm,
        "u": u,
        "u_norm": u_norm,
        "prot_rank": prot_rank,
        "solver_residual": solver_res,
    }


def regularized_dual_direction(K: np.ndarray, target_idx: int, beta: float) -> np.ndarray:
    """u_beta = (K K^T + beta I)^{-1} k_j."""
    d = K.shape[0]
    A = K @ K.T + beta * np.eye(d, dtype=np.float64)
    return np.linalg.solve(A, K[:, target_idx])


def target_constrained_ridge(K: np.ndarray, target_idx: int, beta: float) -> dict[str, Any]:
    """u_c = Q^{-1} k_j / (k_j^T Q^{-1} k_j) where Q = K_- K_-^T + beta I."""
    d = K.shape[0]
    K_prot = np.delete(K, target_idx, axis=1)
    Q = K_prot @ K_prot.T + beta * np.eye(d, dtype=np.float64)
    kj = K[:, target_idx]
    qinv_k = np.linalg.solve(Q, kj)
    denom = float(kj @ qinv_k)
    u_c = qinv_k / denom
    u_beta = regularized_dual_direction(K, target_idx, beta)
    u_beta_normed = u_beta / float(kj @ u_beta)
    max_diff = float(np.max(np.abs(u_c - u_beta_normed)))
    l2_diff = float(np.linalg.norm(u_c - u_beta_normed))
    return {
        "u_c": u_c,
        "u_beta": u_beta,
        "u_beta_normalized": u_beta_normed,
        "gain_beta": float(kj @ u_beta),
        "sm_max_abs_diff": max_diff,
        "sm_l2_diff": l2_diff,
    }


def necessary_norm_bound(K: np.ndarray, target_idx: int, tau: float, ell: np.ndarray | float) -> dict[str, Any]:
    """Compute exact decomposition k_j = K_- c + r_j (min-norm c if K_- redundant) and lower bound."""
    d, m = K.shape
    kj = K[:, target_idx]
    K_prot = np.delete(K, target_idx, axis=1)
    ell_arr = np.full(m - 1, float(ell), dtype=np.float64) if np.isscalar(ell) else np.asarray(ell, dtype=np.float64)
    if K_prot.shape[1] == 0:
        c = np.zeros(0, dtype=np.float64)
        r_j = kj.copy()
    else:
        c, _, _, _ = np.linalg.lstsq(K_prot, kj, rcond=1e-13)
        r_j = kj - K_prot @ c
    r_norm = float(np.linalg.norm(r_j))
    slack_sum = float(np.sum(np.abs(c) * ell_arr)) if len(c) > 0 else 0.0
    numerator = max(0.0, 1.0 - tau - slack_sum)
    if r_norm > 1e-12:
        lb = numerator / r_norm
        span_feasible_cond = True
    else:
        span_feasible_cond = (1.0 - tau) <= (slack_sum + 1e-12)
        lb = 0.0 if span_feasible_cond else float("inf")
    return {
        "c": c,
        "r_norm": r_norm,
        "slack_sum": slack_sum,
        "numerator": numerator,
        "norm_lower_bound": lb,
        "in_span_slack_ok": span_feasible_cond,
    }


def _barrier_eval_phase1(
    z: np.ndarray, A_lin: np.ndarray, b_lin: np.ndarray, t_bar: float, d: int
) -> tuple[float, np.ndarray, np.ndarray] | None:
    """Barrier objective for Phase I over z = [u (d), t (1), gamma (1)].
    Linear constraints: A_lin @ [u, t] - b_lin - gamma <= 0  and  t - Umax - gamma <= 0 (bundled in A_lin/b_lin)
    Plus Lorentz cone: t^2 - ||u||^2 > 0, and t_ub - t > 0 (safety bound so domain bounded).
    """
    u = z[:d]
    t = float(z[d])
    gamma = float(z[d + 1])

    cone_s = t * t - float(u @ u)
    if cone_s <= 0.0 or t <= 0.0:
        return None

    x = z[: d + 1]
    slacks = gamma - (A_lin @ x - b_lin)
    if np.any(slacks <= 0.0):
        return None

    inv_s = 1.0 / slacks
    inv_sq = inv_s * inv_s

    # Objective: t_bar * gamma - sum(log(slacks)) - log(cone_s) + 1e-12 * ||u||^2
    val = t_bar * gamma - float(np.sum(np.log(slacks))) - float(np.log(cone_s)) + 1e-10 * float(u @ u) + 1e-10 * t * t

    grad = np.zeros(d + 2, dtype=np.float64)
    # d(-log(gamma - (a^T x - b))) / dx = a / slack ; d / dgamma = -1 / slack
    grad[: d + 1] = A_lin.T @ inv_s
    grad[d + 1] = t_bar - float(np.sum(inv_s))

    # Cone gradient
    grad[:d] += (2.0 / cone_s) * u + 2e-10 * u
    grad[d] += -(2.0 * t / cone_s) + 2e-10 * t

    # Hessian (exact positive definite)
    # Linear rows: [A_lin, -1]
    M = np.empty((A_lin.shape[0], d + 2), dtype=np.float64)
    M[:, : d + 1] = A_lin
    M[:, d + 1] = -1.0
    H = (M * inv_sq[:, None]).T @ M

    # Cone Hessian block (d+1 x d+1)
    inv_cs = 1.0 / cone_s
    H[:d, :d] += (2.0 * inv_cs + 2e-10) * np.eye(d, dtype=np.float64)
    H[d, d] += -(2.0 * inv_cs) + 2e-10
    v_c = np.empty(d + 1, dtype=np.float64)
    v_c[:d] = u
    v_c[d] = -t
    H[: d + 1, : d + 1] += (4.0 * inv_cs * inv_cs) * np.outer(v_c, v_c)

    # Small numerical ridge on H for float64 stability at tight centering
    H[np.diag_indices(d + 2)] += 1e-12
    return val, grad, H


def _barrier_eval_phase2(
    x: np.ndarray,
    A_lin: np.ndarray,
    b_lin: np.ndarray,
    Q_quad: np.ndarray | None,
    t_bar: float,
    d: int,
) -> tuple[float, np.ndarray, np.ndarray] | None:
    """Barrier objective for Phase II over x = [u (d), t (1)] with fixed objective min t + u^T Q_quad u."""
    u = x[:d]
    t = float(x[d])
    cone_s = t * t - float(u @ u)
    if cone_s <= 0.0 or t <= 0.0:
        return None
    slacks = b_lin - (A_lin @ x)
    if np.any(slacks <= 0.0):
        return None

    inv_s = 1.0 / slacks
    inv_sq = inv_s * inv_s

    quad_term = float(u @ (Q_quad @ u)) if Q_quad is not None else 0.0
    val = t_bar * (t + quad_term) - float(np.sum(np.log(slacks))) - float(np.log(cone_s)) + 1e-10 * float(u @ u)

    grad = np.zeros(d + 1, dtype=np.float64)
    grad[: d + 1] = A_lin.T @ inv_s
    grad[d] += t_bar
    if Q_quad is not None:
        grad[:d] += t_bar * (2.0 * (Q_quad @ u))
    grad[:d] += (2.0 / cone_s) * u + 2e-10 * u
    grad[d] += -(2.0 * t / cone_s)

    H = (A_lin * inv_sq[:, None]).T @ A_lin
    inv_cs = 1.0 / cone_s
    H[:d, :d] += (2.0 * inv_cs + 2e-10) * np.eye(d, dtype=np.float64)
    if Q_quad is not None:
        H[:d, :d] += t_bar * 2.0 * Q_quad
    H[d, d] += -(2.0 * inv_cs)
    v_c = np.empty(d + 1, dtype=np.float64)
    v_c[:d] = u
    v_c[d] = -t
    H += (4.0 * inv_cs * inv_cs) * np.outer(v_c, v_c)
    H[np.diag_indices(d + 1)] += 1e-12
    return val, grad, H


def _newton_center(eval_fn, z0: np.ndarray, max_iters: int = 45, tol: float = 1e-9) -> np.ndarray:
    z = z0.copy()
    for _ in range(max_iters):
        res = eval_fn(z)
        if res is None:
            break
        val, grad, H = res
        try:
            step = -np.linalg.solve(H, grad)
        except np.linalg.LinAlgError:
            step = -np.linalg.lstsq(H, grad, rcond=1e-12)[0]
        lam_sq = float(-grad @ step)
        if lam_sq <= 2.0 * tol:
            break
        alpha = 1.0
        while alpha > 1e-10:
            z_try = z + alpha * step
            res_try = eval_fn(z_try)
            if res_try is not None and res_try[0] <= val + 0.01 * alpha * (-lam_sq):
                z = z_try
                break
            alpha *= 0.5
        if alpha <= 1e-10:
            break
    return z


def solve_robust_euclidean_socp(
    K_hat: np.ndarray,
    target_idx: int,
    eta: np.ndarray | float,
    tau: float,
    ell: np.ndarray | float,
    U_max: float = 10.0,
    objective: str = "min_norm",
    leak_reg_weight: float = 0.0,
) -> dict[str, Any]:
    """Solve convex robust constraint problem on float64 via exact Lorentz-cone log-barrier SOCP:
       min  f(u, t)
       s.t. |u^T khat_j - 1| + eta_j * t <= tau
            |u^T khat_i|     + eta_i * t <= ell_i   (i != j)
            t <= U_max,   ||u||_2 <= t
    where t models ||u||_2 smoothly. Returns status ('FEASIBLE' / 'INFEASIBLE'), u, diagnostics.
    """
    d, m = K_hat.shape
    eta_arr = np.full(m, float(eta), dtype=np.float64) if np.isscalar(eta) else np.asarray(eta, dtype=np.float64)
    ell_arr = np.full(m, float(ell), dtype=np.float64) if np.isscalar(ell) else np.asarray(ell, dtype=np.float64)

    # Assemble linear half-space constraints on x = [u, t]
    # Constraint i: a^T x <= b
    rows_A = []
    rows_b = []
    for i in range(m):
        ki = K_hat[:, i]
        ei = float(eta_arr[i])
        if i == target_idx:
            # +u^T k + eta t <= 1 + tau
            rows_A.append(np.append(ki, ei))
            rows_b.append(1.0 + tau)
            # -u^T k + eta t <= tau - 1
            rows_A.append(np.append(-ki, ei))
            rows_b.append(tau - 1.0)
        else:
            rows_A.append(np.append(ki, ei))
            rows_b.append(float(ell_arr[i]))
            rows_A.append(np.append(-ki, ei))
            rows_b.append(float(ell_arr[i]))

    # Effort cap t <= U_max
    cap_row = np.zeros(d + 1, dtype=np.float64)
    cap_row[d] = 1.0
    rows_A.append(cap_row)
    rows_b.append(float(U_max))

    # Auxiliary safety upper bound on t in Phase I/II so barrier domain stays strictly bounded even for large U_max
    A_lin = np.vstack(rows_A)
    b_lin = np.asarray(rows_b, dtype=np.float64)

    # Phase I strictly interior start
    t0 = min(0.05, 0.25 * float(U_max))
    u0 = np.zeros(d, dtype=np.float64)
    x0 = np.append(u0, t0)
    gamma0 = float(np.max(A_lin @ x0 - b_lin)) + 1.0
    z = np.append(x0, gamma0)

    t_bar = 2.0
    for _ in range(18):
        z = _newton_center(lambda zz: _barrier_eval_phase1(zz, A_lin, b_lin, t_bar, d), z, max_iters=35, tol=1e-9)
        if z[d + 1] < -1e-4 and float(np.max(A_lin @ z[: d + 1] - b_lin)) < -1e-4:
            # Strictly interior feasible point found for Phase II!
            if objective != "phase1_only":
                break
        if t_bar > 1e8:
            break
        t_bar *= 3.5

    x_feas = z[: d + 1]
    u_feas = x_feas[:d]
    max_viol_phase1 = float(np.max(A_lin @ x_feas - b_lin))

    def _exact_worst_case_res(u_vec: np.ndarray) -> float:
        un = float(np.linalg.norm(u_vec))
        errs = [abs(float(u_vec @ K_hat[:, target_idx]) - 1.0) + float(eta_arr[target_idx]) * un - tau]
        for i in range(m):
            if i != target_idx:
                errs.append(abs(float(u_vec @ K_hat[:, i])) + float(eta_arr[i]) * un - float(ell_arr[i]))
        errs.append(un - float(U_max))
        return float(max(errs))

    if max_viol_phase1 > 1e-7 or float(np.linalg.norm(u_feas)) > float(U_max) + 1e-6:
        # Finish converging Phase I for exact minimax margin certificate
        while t_bar < 1e8:
            t_bar *= 3.5
            z = _newton_center(lambda zz: _barrier_eval_phase1(zz, A_lin, b_lin, t_bar, d), z, max_iters=35, tol=1e-10)
        u_best = z[:d]
        return {
            "status": "INFEASIBLE",
            "feasible": False,
            "u": u_best,
            "u_norm": float(np.linalg.norm(u_best)),
            "min_gamma_infeasibility_margin": float(z[d + 1]),
            "worst_case_violation": _exact_worst_case_res(u_best),
            "target_gain_obs": float(u_best @ K_hat[:, target_idx]),
        }

    # Phase II: optimize exact robust norm (+ optional protected quadratic term)
    Q_quad = None
    if objective == "min_norm_plus_leak" or leak_reg_weight > 0.0:
        K_prot = np.delete(K_hat, target_idx, axis=1)
        w = float(leak_reg_weight) if leak_reg_weight > 0.0 else 0.05
        Q_quad = w * (K_prot @ K_prot.T)

    x = x_feas.copy()
    # Ensure strictly interior t > ||u|| and A x < b
    u_n = float(np.linalg.norm(x[:d]))
    if x[d] <= u_n + 1e-9:
        x[d] = min(float(U_max) - 1e-7, u_n + 1e-4)

    t_bar2 = 2.0
    for _ in range(18):
        x = _newton_center(lambda xx: _barrier_eval_phase2(xx, A_lin, b_lin, Q_quad, t_bar2, d), x, max_iters=35, tol=1e-10)
        if (m * 2 + 2) / t_bar2 < 1e-9:
            break
        t_bar2 *= 3.5

    u_opt = x[:d]
    wc_res = _exact_worst_case_res(u_opt)
    # Exact projection residual outside span(K_hat) check (should be ~0 for min-norm!)
    Q_k, _ = np.linalg.qr(K_hat, mode="reduced")
    u_perp = u_opt - Q_k @ (Q_k.T @ u_opt)

    return {
        "status": "FEASIBLE",
        "feasible": True,
        "u": u_opt,
        "u_norm": float(np.linalg.norm(u_opt)),
        "t_epigraph": float(x[d]),
        "worst_case_violation": wc_res,
        "target_gain_obs": float(u_opt @ K_hat[:, target_idx]),
        "out_of_span_norm": float(np.linalg.norm(u_perp)),
    }
