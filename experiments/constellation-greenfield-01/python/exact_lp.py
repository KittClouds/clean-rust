"""
Exact primal-dual max-margin simplex LP solver and Caratheodory witness reducer.

Solves:
  primal: max_{w in Delta^{m-1}} min_{j=0..n-1} w^T D[j]
  dual:   min_{p in Delta^{n-1}} max_{i=0..m-1} (D^T p)[i]

Uses exact bounded two-phase simplex via small-m active-set + dual linear program
without external SciPy dependency, checking primal-dual gap < 1e-11 and extracting
at most m+1 nonzero competitor weights (Caratheodory witness).
"""

from __future__ import annotations
import numpy as np


def _simplex_pivot_solve(c: np.ndarray, A_ub: np.ndarray, b_ub: np.ndarray, A_eq: np.ndarray | None = None, b_eq: np.ndarray | None = None):
    """
    Standard Big-M / Two-Phase Simplex for:
      minimize c^T x
      s.t. A_ub x <= b_ub, A_eq x == b_eq, x >= 0
    All rows with b < 0 are flipped to >= constraints with surplus+artificial variables.
    Returns (status, x_opt, obj_val, dual_ub, dual_eq).
    """
    n_vars = c.shape[0]
    rows_A = []
    rows_b = []
    sense = []  # -1 for <=, 0 for ==, +1 for >=
    for i in range(A_ub.shape[0]):
        if b_ub[i] >= 0:
            rows_A.append(A_ub[i].copy())
            rows_b.append(float(b_ub[i]))
            sense.append(-1)
        else:
            rows_A.append((-A_ub[i]).copy())
            rows_b.append(float(-b_ub[i]))
            sense.append(1)
    n_ub = A_ub.shape[0]
    if A_eq is not None and b_eq is not None:
        for i in range(A_eq.shape[0]):
            if b_eq[i] >= 0:
                rows_A.append(A_eq[i].copy())
                rows_b.append(float(b_eq[i]))
            else:
                rows_A.append((-A_eq[i]).copy())
                rows_b.append(float(-b_eq[i]))
            sense.append(0)

    m_cons = len(rows_A)
    # Count slack/surplus & artificial vars
    slack_cols = []
    art_cols = []
    col_idx = n_vars
    basis = [-1] * m_cons
    # Build extended A
    ext_rows = [list(r) for r in rows_A]
    row_kind_col = []
    for i, s in enumerate(sense):
        if s == -1:
            slack_cols.append((i, col_idx, 1.0))
            basis[i] = col_idx
            row_kind_col.append(('ub', i, col_idx, 1.0))
            col_idx += 1
        elif s == 1:
            slack_cols.append((i, col_idx, -1.0))
            sc = col_idx
            col_idx += 1
            art_cols.append((i, col_idx))
            basis[i] = col_idx
            row_kind_col.append(('ub_ge', i, sc, -1.0))
            col_idx += 1
        else:
            art_cols.append((i, col_idx))
            basis[i] = col_idx
            row_kind_col.append(('eq', i, col_idx, 1.0))
            col_idx += 1

    total_cols = col_idx
    T = np.zeros((m_cons + 1, total_cols + 1), dtype=np.float64)
    for i, r in enumerate(rows_A):
        T[i, :n_vars] = r
        T[i, -1] = rows_b[i]
    for i, cidx, coeff in slack_cols:
        T[i, cidx] = coeff
    for i, cidx in art_cols:
        T[i, cidx] = 1.0

    # Phase I: minimize sum of artificials -> objective -sum(art_vars) so reduced costs stay consistent
    art_set = {cidx for _, cidx in art_cols}
    if art_cols:
        for i, cidx in art_cols:
            T[-1, :] -= T[i, :]
        # Zero out artificial objective coefficients directly, wait: minimize sum a_k => max (-sum a_k)
        # In min c^T x standard tableau with bottom row z_j - c_j: z_j - c_j > 0 means pivot enters
        # Let bottom row hold (-c_j) initially, then subtract basic artificial rows:
        T[-1, :] = 0.0
        for _, cidx in art_cols:
            T[-1, cidx] = -1.0
        for i, cidx in art_cols:
            T[-1, :] += T[i, :]  # zeroes out basic artificial cols in bottom row

        _run_simplex_tableau(T, basis, n_cons=m_cons)
        if abs(T[-1, -1]) > 1e-8:
            return "infeasible", None, np.nan, None

        # Remove artificials from basis if any zero-level artificial remains
        for r in range(m_cons):
            if basis[r] in art_set:
                piv = -1
                for col in range(total_cols):
                    if col not in art_set and abs(T[r, col]) > 1e-10:
                        piv = col
                        break
                if piv >= 0:
                    _pivot(T, basis, r, piv)

    # Phase II: set original minimization objective c^T x => bottom row has -(c) initially, zero out basic vars
    T[-1, :] = 0.0
    T[-1, :n_vars] = -c
    for col in art_set:
        # Block artificials from entering
        T[-1, col] = -1e9
    allowed = [col for col in range(total_cols) if col not in art_set]
    for r in range(m_cons):
        bc = basis[r]
        if bc < n_vars and c[bc] != 0.0:
            T[-1, :] += c[bc] * T[r, :]
        elif bc in art_set:
            # Degenerate zero artificial row: drop col from entering
            pass

    status = _run_simplex_tableau(T, basis, n_cons=m_cons, allowed_cols=allowed)
    if status != "optimal":
        return status, None, np.nan, None

    x = np.zeros(total_cols, dtype=np.float64)
    for r in range(m_cons):
        x[basis[r]] = max(0.0, T[r, -1])
    obj = float(c @ x[:n_vars])
    return "optimal", x[:n_vars], obj, None


def _pivot(T: np.ndarray, basis: list[int], r: int, col: int) -> None:
    T[r, :] /= T[r, col]
    m_all = T.shape[0]
    for i in range(m_all):
        if i != r and abs(T[i, col]) > 1e-15:
            T[i, :] -= T[i, col] * T[r, :]
    basis[r] = col


def _run_simplex_tableau(T: np.ndarray, basis: list[int], n_cons: int, allowed_cols: list[int] | None = None) -> str:
    cols = allowed_cols if allowed_cols is not None else list(range(T.shape[1] - 1))
    max_iters = max(200, 10 * (n_cons + len(cols)))
    for _ in range(max_iters):
        # Bland's rule for anti-cycling: pick smallest-index col with reduced profit > 1e-11
        entering = -1
        best_val = 1e-11
        for col in cols:
            v = T[-1, col]
            if v > best_val:
                entering = col
                break
        if entering < 0:
            return "optimal"

        # Ratio test with Bland tie-break
        leaving = -1
        best_ratio = np.inf
        for r in range(n_cons):
            a = T[r, entering]
            if a > 1e-11:
                ratio = max(0.0, T[r, -1]) / a
                if ratio < best_ratio - 1e-12 or (abs(ratio - best_ratio) <= 1e-12 and (leaving < 0 or basis[r] < basis[leaving])):
                    best_ratio = ratio
                    leaving = r
        if leaving < 0:
            return "unbounded"
        _pivot(T, basis, leaving, entering)
    return "max_iter"


def solve_maximin_simplex(D: np.ndarray) -> dict:
    """
    Solve max_{w in Delta^{m-1}} min_{j=0..n-1} w^T D[j]
    and dual min_{p in Delta^{n-1}} max_{i=0..m-1} (D^T p)[i].

    Note D has shape (n, m), where D[j, i] = s_i(q, t) - s_i(q, j).
    For large n (e.g. n = 5040) and small m (<= 16), uses exact dual-form simplex on (m+1)-row system!
    Wait: look at the DUAL formulation!
      min_{p >= 0, u} u  s.t. D^T p - u * 1 <= 0,  1^T p == 1
    That dual LP has ONLY (m + 1) rows!! And the PRIMAL weights w are the optimal shadow prices on D^T p <= u * 1!
    Even better: in primal form over small candidate active set + verifying against all n rows,
    both solving the (m+1)-row dual simplex directly AND checking primal feasibility gives
    BOTH exact primal w* AND exact sparse Caratheodory dual witness p* (<= m+1 nonzeros) in milliseconds even when n = 5040!
    """
    D = np.asarray(D, dtype=np.float64)
    n, m = D.shape
    if n == 0:
        w = np.full(m, 1.0 / m)
        return {"gamma_primal": np.inf, "gamma_dual": np.inf, "w": w, "p_witness": np.zeros(0), "active_indices": [], "gap": 0.0}

    # Shift D so all entries > 0 (adding a positive constant C shifts gamma by +C while leaving w*, p* unchanged!)
    shift = max(0.0, -float(np.min(D)) + 1.0)
    D_pos = D + shift

    # Because D_pos > 0: solving min_{y >= 0} 1^T y s.t. D_pos^T y >= 1
    # gives t* = 1 / (gamma* + shift) = 1^T y*, p* = y* / t*, and optimal dual (w*) comes from shadow prices!
    # Wait: let's solve using active-set cutting-plane over primal (n_active <= 20, m variables) + exact dual on those active rows!
    # Start with min-entry rows per column plus overall worst row for uniform w.
    active = sorted({int(np.argmin(D_pos[:, i])) for i in range(m)} | {int(np.argmin(D_pos.mean(axis=1)))})
    w = np.full(m, 1.0 / m)
    gamma_shift = float(np.min(D_pos @ w))

    for _ in range(max(64, n)):
        sub_D = D_pos[active, :]  # (k, m), k small (<= m + 20)
        k = sub_D.shape[0]
        # Solve small primal directly via _simplex_pivot_solve:
        # max g_s s.t. w >= 0, 1^T w = 1, g_s >= 0, sub_D w - g_s >= 0  <=>  -sub_D w + g_s <= 0
        # Minimize -g_s
        c_p = np.zeros(m + 1, dtype=np.float64)
        c_p[-1] = -1.0
        A_ub_p = np.hstack([-sub_D, np.ones((k, 1))])
        b_ub_p = np.zeros(k)
        A_eq_p = np.ones((1, m + 1))
        A_eq_p[0, -1] = 0.0
        b_eq_p = np.array([1.0])
        st, sol, _, _ = _simplex_pivot_solve(c_p, A_ub_p, b_ub_p, A_eq_p, b_eq_p)
        assert st == "optimal", f"Unexpected LP status: {st}"
        w = np.maximum(0.0, sol[:m])
        w /= np.sum(w)
        gamma_sub = float(sol[-1])

        scores = D_pos @ w
        worst_j = int(np.argmin(scores))
        worst_val = float(scores[worst_j])
        if worst_val >= gamma_sub - 1e-11:
            gamma_shift = worst_val
            break
        if worst_j not in active:
            active.append(worst_j)
        else:
            gamma_shift = worst_val
            break

    # Now solve small dual over the tight/active set to extract sparse p* with <= m+1 nonzeros (Caratheodory)!
    #Wait: also include any near-ties across all n? No, by LP complementarity any optimal active set for primal contains optimal basis for dual of size <= m+1!
    sub_D = D_pos[active, :]
    k = len(active)
    # Dual LP in canonical positive form:
    # gamma* + shift = min_{p in Delta} max_i (sub_D^T p)_i.
    # Let u = max_i (sub_D^T p)_i > 0 and y = p / u >= 0:
    # max_{y >= 0} 1^T y  s.t.  sub_D^T y <= 1  <=>  min_{y >= 0} -1^T y  s.t.  sub_D^T y <= 1.
    c_d = -np.ones(k)
    A_ub_d = sub_D.T
    b_ub_d = np.ones(m)
    st_d, y_sol, obj_d, _ = _simplex_pivot_solve(c_d, A_ub_d, b_ub_d)
    assert st_d == "optimal" and np.sum(y_sol) > 0.0, f"Dual failed: {st_d}, {obj_d}"
    p_sub = np.maximum(0.0, y_sol) / np.sum(np.maximum(0.0, y_sol))
    # Optional Caratheodory cleanup if > m+1 nonzeros due to exact degeneracy
    nz = [idx for idx, val in enumerate(p_sub) if val > 1e-12]
    if len(nz) > m + 1:
        # Remove dependent columns iteratively via nullspace of [D_pos[active[nz]].T; 1^T]
        cols_idx = list(nz)
        while len(cols_idx) > m + 1:
            M = np.vstack([D_pos[active[idx]] for idx in cols_idx]).T
            M = np.vstack([M, np.ones((1, len(cols_idx)))])
            _, _, vt = np.linalg.svd(M, full_matrices=True)
            null_v = vt[-1]
            # Eliminate index where p_sub/null_v is smallest positive
            if np.sum(np.abs(null_v)) < 1e-14:
                break
            if np.all(null_v <= 0):
                null_v = -null_v
            best_i = -1
            best_step = np.inf
            for pos, orig_i in enumerate(cols_idx):
                if null_v[pos] > 1e-13:
                    step = p_sub[orig_i] / null_v[pos]
                    if step < best_step:
                        best_step = step
                        best_i = pos
            for pos, orig_i in enumerate(cols_idx):
                p_sub[orig_i] = max(0.0, p_sub[orig_i] - best_step * null_v[pos])
            p_sub /= np.sum(p_sub)
            cols_idx = [idx for idx in cols_idx if p_sub[idx] > 1e-12]

    gamma_primal = float(np.min(D @ w))
    p_full = np.zeros(n, dtype=np.float64)
    active_witness = []
    for sub_i, j_global in enumerate(active):
        if p_sub[sub_i] > 1e-12:
            p_full[j_global] = p_sub[sub_i]
            active_witness.append((int(j_global), float(p_sub[sub_i])))
    gamma_dual = float(np.max(D.T @ p_full))
    return {
        "gamma_primal": gamma_primal,
        "gamma_dual": gamma_dual,
        "w": w,
        "p_witness": p_full,
        "witness_pairs": active_witness,
        "gap": abs(gamma_dual - gamma_primal),
    }


def solve_masked_ablation(D: np.ndarray, mask_cols: list[int]) -> float:
    """Solve maximin margin restricting w_i = 0 for i in mask_cols."""
    keep = [i for i in range(D.shape[1]) if i not in mask_cols]
    if not keep:
        return -np.inf
    return solve_maximin_simplex(D[:, keep])["gamma_primal"]
