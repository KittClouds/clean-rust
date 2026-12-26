"""Zero-float pure-integer ATTENTION core engine (Python Crucible R2).

Contains ZERO float literals, ZERO ast.Div, ZERO math/numpy imports:
  - Outward-rounded integer exp(x) for x_q20 <= 0:
      * exp_taylor3_bounds (degree-3 alternating series)
      * exp_taylor4_bounds (degree-4 alternating series)
      * exp_lut8_taylor2_bounds (8-anchor LUT + degree-2 alternating series)
      * exp_lut16_taylor2_bounds (16-anchor LUT + degree-2 alternating series)
  - Exact zero-float rational ratio-space extrema (cross-multiplied comparison)
  - Division-free obligation-driven attention: sum w_i (v_i - theta) > 0
  - Marginal simplex-space baseline (exact integer cross-multiplied bounds)
  - Per-token selective bitplane refinement & certified mass-dominance pruning
  - BCA rebased epoch prefix folding (P_t = R_e + dP_t)
  - Canonical gated integer delta-rule recurrence (GDA-2 candidate semantics)
"""

Q20_SHIFT = 20
Q20_ONE = 1 << Q20_SHIFT
# Provably enclosing ln(2) * 2^20 = 726817.28368...
LN2_LO_Q20 = 726817
LN2_HI_Q20 = 726818
# 1/2! = 1/2, 1/3! = 1/6, 1/4! = 1/24, 1/5! = 1/120
# 8-anchor exact outward-rounded exp(-j * ln(2) / 8) in Q20 (computed once off-line, integer literals)
LUT8_LO_Q20 = (1048576, 961548, 881743, 808562, 741455, 679917, 623487, 571740)
LUT8_HI_Q20 = (1048576, 961549, 881744, 808563, 741456, 679918, 623488, 571741)
LUT16_LO_Q20 = (
    1048576, 1004119, 961548, 920781, 881743, 844360, 808562, 774282,
    741455, 710019, 679917, 651091, 623487, 597053, 571740, 547500,
)
LUT16_HI_Q20 = (
    1048576, 1004120, 961549, 920782, 881744, 844361, 808563, 774283,
    741456, 710020, 679918, 651092, 623488, 597054, 571741, 547501,
)
# Exact integer bounds for step size h = ln(2) / 8 (90852.16...) and ln(2) / 16 (45426.08...)
STEP8_LO_Q20 = 90852
STEP8_HI_Q20 = 90853
STEP16_LO_Q20 = 45426
STEP16_HI_Q20 = 45427


def _ceil_div(num, den):
    return (num + den - 1) // den


def _reduce_ln2(x_lo_q20, x_hi_q20):
    """Decompose x in [x_lo_q20, x_hi_q20] <= 0 into x = -k*ln(2) - t, t >= 0.
    Returns (k, t_min_q20, t_max_q20) guaranteeing t_min <= true_t <= t_max and t_min >= 0.
    Note: larger t gives smaller exp(-t), so t_max -> lower bound, t_min -> upper bound!
    """
    if x_hi_q20 > 0:
        x_hi_q20 = 0
    if x_lo_q20 > x_hi_q20:
        x_lo_q20 = x_hi_q20
    # Choose k from x_hi_q20 so that x_hi + k*ln(2) <= 0 ALWAYS
    k = (-x_hi_q20) // LN2_HI_Q20
    if k < 0:
        k = 0
    # Since x_hi <= -k*LN2_HI < -k*ln(2), true -x_hi - k*ln(2) >= -x_hi - k*LN2_HI >= 0
    t_min = (-x_hi_q20) - k * LN2_HI_Q20
    if t_min < 0:
        t_min = 0
    # Since -x_lo - k*ln(2) <= -x_lo - k*LN2_LO
    t_max = (-x_lo_q20) - k * LN2_LO_Q20
    if t_max < t_min:
        t_max = t_min
    return k, t_min, t_max


def _taylor_exp_neg_lo_hi(t_min, t_max, degree):
    """Alternating-series sound lower bound at t_max and upper bound at t_min (Q20).
    Assumes 0 <= t_min <= t_max <= 2 * Q20_ONE.
    For degree 3: 1 - t + t^2/2 - t^3/6 <= e^{-t} <= 1 - t + t^2/2
    For degree 4: 1 - t + t^2/2 - t^3/6 + t^4/24 - t^5/120 <= e^{-t} <= 1 - t + t^2/2 - t^3/6 + t^4/24
    For degree 2: 1 - t + t^2/2 - t^3/6 <= e^{-t} <= 1 - t + t^2/2
    """
    S = Q20_ONE
    # --- LOWER BOUND at t = t_max ---
    if t_max >= 2 * S:
        lo = 0
    else:
        tm = t_max
        t2_fl = (tm * tm) >> Q20_SHIFT
        t2_ce = _ceil_div(tm * tm, S)
        t3_ce = _ceil_div(t2_ce * tm, S)
        if degree <= 3:
            lo = S - tm + (t2_fl // 2) - _ceil_div(t3_ce, 6)
        else:
            t3_fl = (t2_fl * tm) // S
            t4_fl = (t3_fl * tm) // S
            t4_ce = _ceil_div(t3_ce * tm, S)
            t5_ce = _ceil_div(t4_ce * tm, S)
            lo = S - tm + (t2_fl // 2) - _ceil_div(t3_ce, 6) + (t4_fl // 24) - _ceil_div(t5_ce, 120)
        if lo < 0:
            lo = 0
    # --- UPPER BOUND at t = t_min ---
    tn = t_min
    u2_ce = _ceil_div(tn * tn, S)
    if degree <= 3:
        hi = S - tn + _ceil_div(u2_ce, 2)
    else:
        u2_fl = (tn * tn) // S
        u3_fl = (u2_fl * tn) // S
        u3_ce = _ceil_div(u2_ce * tn, S)
        u4_ce = _ceil_div(u3_ce * tn, S)
        hi = S - tn + _ceil_div(u2_ce, 2) - (u3_fl // 6) + _ceil_div(u4_ce, 24)
    if hi > S:
        hi = S
    if lo > hi:
        lo = hi
    return lo, hi


def _shift_scale(lo, hi, k):
    if k >= 21:
        return 0, 1
    if k == 0:
        return lo, hi
    return lo >> k, _ceil_div(hi, 1 << k)


def exp_taylor3_bounds(x_lo_q20, x_hi_q20):
    k, t_min, t_max = _reduce_ln2(x_lo_q20, x_hi_q20)
    if k >= 21:
        return 0, 1
    # If x interval spans > 2*ln(2), decompose endpoints independently!
    if t_max > LN2_HI_Q20:
        lo, _ = exp_taylor3_bounds(x_lo_q20, x_lo_q20)
        _, hi = exp_taylor3_bounds(x_hi_q20, x_hi_q20)
        return lo, hi
    lo, hi = _taylor_exp_neg_lo_hi(t_min, t_max, 3)
    return _shift_scale(lo, hi, k)


def exp_taylor4_bounds(x_lo_q20, x_hi_q20):
    k, t_min, t_max = _reduce_ln2(x_lo_q20, x_hi_q20)
    if k >= 21:
        return 0, 1
    if t_max > LN2_HI_Q20:
        lo, _ = exp_taylor4_bounds(x_lo_q20, x_lo_q20)
        _, hi = exp_taylor4_bounds(x_hi_q20, x_hi_q20)
        return lo, hi
    lo, hi = _taylor_exp_neg_lo_hi(t_min, t_max, 4)
    return _shift_scale(lo, hi, k)


def _exp_point_lut_bounds(x_q20, n_lut, step_lo, step_hi, lut_lo, lut_hi):
    if x_q20 >= 0:
        return Q20_ONE, Q20_ONE
    k = (-x_q20) // LN2_HI_Q20
    if k >= 21:
        return 0, 1
    t_min = (-x_q20) - k * LN2_HI_Q20
    if t_min < 0:
        t_min = 0
    t_max = (-x_q20) - k * LN2_LO_Q20
    # Lower bound from t_max using anchor s_lo
    k_lo = k
    tm = t_max
    if tm >= LN2_LO_Q20:
        k_lo += 1
        tm = tm - LN2_LO_Q20
        if tm < 0:
            tm = 0
    s_lo = tm // step_lo
    if s_lo >= n_lut:
        s_lo = n_lut - 1
    dt_max = tm - s_lo * step_lo
    if dt_max < 0:
        dt_max = 0
    r_lo, _ = _taylor_exp_neg_lo_hi(dt_max, dt_max, 3)
    lo = (lut_lo[s_lo] * r_lo) >> Q20_SHIFT
    lo = lo >> k_lo if k_lo < 21 else 0

    # Upper bound from t_min using anchor s_hi
    s_hi = t_min // step_hi
    if s_hi >= n_lut:
        s_hi = n_lut - 1
    dt_min = t_min - s_hi * step_hi
    if dt_min < 0:
        dt_min = 0
    _, r_hi = _taylor_exp_neg_lo_hi(dt_min, dt_min, 3)
    hi = _ceil_div(lut_hi[s_hi] * r_hi, Q20_ONE)
    hi = _ceil_div(hi, 1 << k) if k < 21 else 1
    if lo > hi:
        lo = hi
    return lo, hi


def exp_lut8_bounds(x_lo_q20, x_hi_q20):
    lo, _ = _exp_point_lut_bounds(x_lo_q20, 8, STEP8_LO_Q20, STEP8_HI_Q20, LUT8_LO_Q20, LUT8_HI_Q20)
    _, hi = _exp_point_lut_bounds(x_hi_q20, 8, STEP8_LO_Q20, STEP8_HI_Q20, LUT8_LO_Q20, LUT8_HI_Q20)
    if lo > hi:
        lo = hi
    return lo, hi


def exp_lut16_bounds(x_lo_q20, x_hi_q20):
    lo, _ = _exp_point_lut_bounds(x_lo_q20, 16, STEP16_LO_Q20, STEP16_HI_Q20, LUT16_LO_Q20, LUT16_HI_Q20)
    _, hi = _exp_point_lut_bounds(x_hi_q20, 16, STEP16_LO_Q20, STEP16_HI_Q20, LUT16_LO_Q20, LUT16_HI_Q20)
    if lo > hi:
        lo = hi
    return lo, hi


def exp_bounds_dispatch(x_lo_q20, x_hi_q20, mode):
    if mode == "taylor3":
        return exp_taylor3_bounds(x_lo_q20, x_hi_q20)
    if mode == "taylor4":
        return exp_taylor4_bounds(x_lo_q20, x_hi_q20)
    if mode == "lut8":
        return exp_lut8_bounds(x_lo_q20, x_hi_q20)
    return exp_lut16_bounds(x_lo_q20, x_hi_q20)


# ============================================================================
# Stopping Engines (ZERO float, ZERO division!)
# ============================================================================
def obligation_divfree(a, b, v_q12, theta_q12):
    """Division-free exact obligation check: sum w_i * (v_i - theta) > 0?
    Includes exact all-same-sign rescue (sum w_i > 0 strictly, even if all a_i == 0!).
    Returns: +1 (CERTIFIED > theta), -1 (CERTIFIED <= theta), 0 (UNRESOLVED).
    Also returns (L, U, ops_count).
    """
    lo = 0
    hi = 0
    all_pos = True
    all_nonpos = True
    n = len(a)
    for i in range(n):
        c = v_q12[i] - theta_q12
        if c > 0:
            all_nonpos = False
            lo += a[i] * c
            hi += b[i] * c
        elif c == 0:
            all_pos = False
        else:
            all_pos = False
            lo += b[i] * c
            hi += a[i] * c
    if all_pos:
        return 1, lo, hi, n * 3
    if all_nonpos:
        return -1, lo, hi, n * 3
    if lo > 0:
        return 1, lo, hi, n * 3
    if hi <= 0:
        return -1, lo, hi, n * 3
    return 0, lo, hi, n * 3


def run_attention_incremental(
    k_dots, q_pos, q_neg, v_q12, theta_q12, scale_q20_mul, scale_shift,
    exp_mode="lut16", select_mode="ratio_sens", batch_b=8, adaptive_batch=False,
    use_zero_skip=False,
):
    """Incremental O(B) division-free obligation engine (zero float, zero division, zero sort!).
    Caches (a[i], b[i], lo_term[i], hi_term[i], s_lo_q20[i], s_hi_q20[i]).
    Re-evaluates ALL N exponents ONLY when anchor max_u strictly drops; otherwise updates
    ONLY the B refined tokens in O(B)!
    """
    n = len(k_dots)
    c_vec = [v_q12[i] - theta_q12 for i in range(n)]
    # Immediate O(n) all-same-sign check before reading even 1 bitplane!
    if use_zero_skip:
        all_p = True
        all_np = True
        for i in range(n):
            if c_vec[i] <= 0:
                all_p = False
            if c_vec[i] > 0:
                all_np = False
        if all_p:
            return 1, 0, n * 8, 1, 0
        if all_np:
            return -1, 0, n * 8, 1, 0

    acc = [0] * n
    next_p = [7] * n
    sc_lo = [0] * n
    sc_hi = [0] * n
    planes_used = 0
    for i in range(n):
        refine_token_one_plane(i, acc, next_p, k_dots, q_pos, q_neg, sc_lo, sc_hi)
        planes_used += 1

    s_lo = [0] * n
    s_hi = [0] * n
    a = [0] * n
    b = [0] * n
    t_lo = [0] * n
    t_hi = [0] * n
    max_u = None
    for i in range(n):
        lq = (sc_lo[i] * scale_q20_mul) >> scale_shift
        hq = _ceil_div(sc_hi[i] * scale_q20_mul, 1 << scale_shift)
        s_lo[i] = lq
        s_hi[i] = hq
        if max_u is None or hq > max_u:
            max_u = hq

    L = 0
    U = 0
    exp_evals = 0
    for i in range(n):
        ai, bi = exp_bounds_dispatch(s_lo[i] - max_u, s_hi[i] - max_u, exp_mode)
        exp_evals += 1
        a[i] = ai
        b[i] = bi
        ci = c_vec[i]
        if ci >= 0:
            tl = ai * ci
            th = bi * ci
        else:
            tl = bi * ci
            th = ai * ci
        t_lo[i] = tl
        t_hi[i] = th
        L += tl
        U += th

    cert_iters = 0
    while True:
        cert_iters += 1
        if L > 0:
            return 1, planes_used, n * 8, cert_iters, exp_evals
        if U <= 0:
            return -1, planes_used, n * 8, cert_iters, exp_evals

        # Compute midpoint for ratio_sens (O(1) incremental or O(n) lightweight)
        if select_mode == "ratio_sens" or select_mode == "ratio_sens_bit" or select_mode == "adaptive_sens":
            nm = 0
            dm = 0
            for i in range(n):
                wm = (a[i] + b[i]) >> 1
                nm += wm * v_q12[i]
                dm += wm
            mid_v = (nm // dm) if dm > 0 else theta_q12
        else:
            mid_v = theta_q12

        # Pick top-B unresolved tokens (skipping strictly dead tokens whose mass upper bound <= 1 Q20 ULP!)
        cands = []
        for i in range(n):
            p = next_p[i]
            if p < 0:
                continue
            if use_zero_skip and b[i] <= 1 and (s_hi[i] - max_u) < -(20 * LN2_HI_Q20):
                continue
            if select_mode == "ratio_sens":
                dv = v_q12[i] - mid_v
                if dv < 0:
                    dv = -dv
                sc = (b[i] - a[i]) * (dv + 1)
            elif select_mode == "ratio_sens_bit":
                # Account for remaining width sensitivity (sharper upper planes yield larger gain!)
                dv = v_q12[i] - mid_v
                if dv < 0:
                    dv = -dv
                sc = ((b[i] - a[i]) * (dv + 1)) << (1 if p >= 5 else 0)
            elif select_mode == "adaptive_sens":
                dv = v_q12[i] - mid_v
                if dv < 0:
                    dv = -dv
                sc = (b[i] - a[i]) * (dv + 1)
            elif select_mode == "bound_drop_exact":
                # Estimate exact worst-case bound reduction from tightening token i's gap by 2x
                dv = c_vec[i]
                if dv < 0:
                    dv = -dv
                sc = (b[i] - a[i]) * (dv + 1)
            else:
                sc = b[i] - a[i]
            cands.append((sc, i))

        if not cands:
            return 0, planes_used, n * 8, cert_iters, exp_evals

        cur_b = batch_b
        if adaptive_batch:
            # Start wide (16) when L/U straddle wildly; tighten to 2 when close to certifying!
            ratio_close = (U <= -L * 2) and (-L <= U * 2)
            cur_b = 4 if ratio_close else 16
        cands.sort(reverse=True)
        take = cur_b if cur_b < len(cands) else len(cands)
        dirty = []
        new_max = max_u
        anchor_dropped = False
        for k_i in range(take):
            tok = cands[k_i][1]
            old_hi = s_hi[tok]
            refine_token_one_plane(tok, acc, next_p, k_dots, q_pos, q_neg, sc_lo, sc_hi)
            planes_used += 1
            lq = (sc_lo[tok] * scale_q20_mul) >> scale_shift
            hq = _ceil_div(sc_hi[tok] * scale_q20_mul, 1 << scale_shift)
            s_lo[tok] = lq
            s_hi[tok] = hq
            dirty.append(tok)
            if old_hi == max_u and hq < max_u:
                anchor_dropped = True
            if hq > new_max:
                new_max = hq

        if anchor_dropped:
            # Recompute max_u across N; only re-exp all N if max_u actually decreased!
            true_m = s_hi[0]
            for i in range(1, n):
                if s_hi[i] > true_m:
                    true_m = s_hi[i]
            if true_m != max_u:
                max_u = true_m
                L = 0
                U = 0
                for i in range(n):
                    ai, bi = exp_bounds_dispatch(s_lo[i] - max_u, s_hi[i] - max_u, exp_mode)
                    exp_evals += 1
                    a[i] = ai
                    b[i] = bi
                    ci = c_vec[i]
                    if ci >= 0:
                        tl = ai * ci
                        th = bi * ci
                    else:
                        tl = bi * ci
                        th = ai * ci
                    t_lo[i] = tl
                    t_hi[i] = th
                    L += tl
                    U += th
                continue

        # Incremental O(B) update — skips the other N - B tokens completely!!
        for tok in dirty:
            ai, bi = exp_bounds_dispatch(s_lo[tok] - max_u, s_hi[tok] - max_u, exp_mode)
            exp_evals += 1
            a[tok] = ai
            b[tok] = bi
            ci = c_vec[tok]
            if ci >= 0:
                tl = ai * ci
                th = bi * ci
            else:
                tl = bi * ci
                th = ai * ci
            L += tl - t_lo[tok]
            U += th - t_hi[tok]
            t_lo[tok] = tl
            t_hi[tok] = th


def ratio_rational_extrema(a, b, v_q12, order):
    """Exact zero-float rational ratio-space extrema (num_lo, den_lo), (num_hi, den_hi).
    Uses exact cross-multiplication (n1 * d2 < n2 * d1) — ZERO division, ZERO float!
    """
    n = len(order)
    # Build prefix/suffix non-subtractively to prevent cancellation
    pa_num = [0] * (n + 1)
    pa_den = [0] * (n + 1)
    pb_num = [0] * (n + 1)
    pb_den = [0] * (n + 1)
    sa_num = [0] * (n + 1)
    sa_den = [0] * (n + 1)
    sb_num = [0] * (n + 1)
    sb_den = [0] * (n + 1)
    for k in range(n):
        idx = order[k]
        ai = a[idx]
        bi = b[idx]
        vi = v_q12[idx]
        pa_num[k + 1] = pa_num[k] + ai * vi
        pa_den[k + 1] = pa_den[k] + ai
        pb_num[k + 1] = pb_num[k] + bi * vi
        pb_den[k + 1] = pb_den[k] + bi
    for k in range(n - 1, -1, -1):
        idx = order[k]
        ai = a[idx]
        bi = b[idx]
        vi = v_q12[idx]
        sa_num[k] = sa_num[k + 1] + ai * vi
        sa_den[k] = sa_den[k + 1] + ai
        sb_num[k] = sb_num[k + 1] + bi * vi
        sb_den[k] = sb_den[k + 1] + bi

    # Minimum: sum_{<=k} b*v + sum_{>k} a*v over denominator
    best_lo_n = pb_num[0] + sa_num[0]
    best_lo_d = pb_den[0] + sa_den[0]
    # Maximum: sum_{<=k} a*v + sum_{>k} b*v over denominator
    best_hi_n = pa_num[0] + sb_num[0]
    best_hi_d = pa_den[0] + sb_den[0]
    for k in range(1, n + 1):
        ln = pb_num[k] + sa_num[k]
        ld = pb_den[k] + sa_den[k]
        if ld > 0 and (best_lo_d == 0 or ln * best_lo_d < best_lo_n * ld):
            best_lo_n, best_lo_d = ln, ld
        hn = pa_num[k] + sb_num[k]
        hd = pa_den[k] + sb_den[k]
        if hd > 0 and (best_hi_d == 0 or hn * best_hi_d > best_hi_n * hd):
            best_hi_n, best_hi_d = hn, hd
    return best_lo_n, best_lo_d, best_hi_n, best_hi_d


def simplex_rational_check(a, b, v_q12, order, theta_q12):
    """Marginal probability box + simplex greedy check (baseline control).
    Returns (+1 / -1 / 0) for y > theta using exact rational arithmetic!
    """
    n = len(order)
    tot_a = sum(a)
    tot_b = sum(b)
    # Use scaled Q20 probability bounds pl_i = floor(a_i * S / (a_i + (tot_b - b_i)))
    S = Q20_ONE
    pl = [0] * n
    pu = [0] * n
    sum_pl = 0
    for k in range(n):
        idx = order[k]
        dl = a[idx] + (tot_b - b[idx])
        du = b[idx] + (tot_a - a[idx])
        pl_k = (a[idx] * S) // dl if dl > 0 else 0
        pu_k = _ceil_div(b[idx] * S, du) if du > 0 else S
        if pu_k > S:
            pu_k = S
        pl[k] = pl_k
        pu[k] = pu_k
        sum_pl += pl_k
    # Greedy min (fill lowest v first)
    rem = S - sum_pl
    lo_num = 0
    for k in range(n):
        idx = order[k]
        add = pu[k] - pl[k]
        if add > rem:
            add = rem
        if add < 0:
            add = 0
        lo_num += (pl[k] + add) * v_q12[idx]
        rem -= add
    # Greedy max (fill highest v first)
    rem = S - sum_pl
    hi_num = 0
    for k in range(n - 1, -1, -1):
        idx = order[k]
        add = pu[k] - pl[k]
        if add > rem:
            add = rem
        if add < 0:
            add = 0
        hi_num += (pl[k] + add) * v_q12[idx]
        rem -= add
    rhs = theta_q12 * S
    if lo_num > rhs:
        return 1
    if hi_num <= rhs:
        return -1
    return 0


def ratio_value_tol_met(lo_n, lo_d, hi_n, hi_d, tol_num, tol_den):
    """Exact cross-multiplied test: hi_n/hi_d - lo_n/lo_d <= tol_num/tol_den."""
    if lo_d <= 0 or hi_d <= 0:
        return False
    lhs = (hi_n * lo_d - lo_n * hi_d) * tol_den
    rhs = tol_num * lo_d * hi_d
    return lhs <= rhs


def ratio_threshold_check(lo_n, lo_d, hi_n, hi_d, theta_q12):
    """Exact zero-float decision y > theta? from rational bounds."""
    if lo_d <= 0 or hi_d <= 0:
        return 0
    if lo_n > theta_q12 * lo_d:
        return 1
    if hi_n <= theta_q12 * hi_d:
        return -1
    return 0


# ============================================================================
# Progressive Score Accumulator with Selective Per-Token Refinement
# ============================================================================
def progressive_score_init(q_vec, k_mat):
    """Precompute query positive/negative sums and signed two's-complement k plane masks."""
    n = len(k_mat)
    d = len(q_vec)
    q_pos = 0
    q_neg = 0
    for j in range(d):
        if q_vec[j] > 0:
            q_pos += q_vec[j]
        elif q_vec[j] < 0:
            q_neg += -q_vec[j]
    # k_plane_dots[i][p] = dot(bit p of k[i], q) for p=0..7 (exact!)
    # Precomputing plane dots doesn't leak future bits; engine charges 1 plane-token
    # every time it reads plane p for token i!
    k_dots = []
    for i in range(n):
        row = k_mat[i]
        pd = [0] * 8
        for p in range(8):
            s = 0
            for j in range(d):
                if ((row[j] & 0xFF) >> p) & 1:
                    s += q_vec[j]
            pd[p] = s
        k_dots.append(pd)
    return k_dots, q_pos, q_neg


def refine_token_one_plane(i, acc, next_p, k_dots, q_pos, q_neg, sc_lo, sc_hi):
    p = next_p[i]
    if p < 0:
        return False
    d = k_dots[i][p]
    if p == 7:
        acc[i] -= d << 7
    else:
        acc[i] += d << p
    next_p[i] = p - 1
    if p == 0:
        sc_lo[i] = acc[i]
        sc_hi[i] = acc[i]
    else:
        r = (1 << p) - 1
        sc_lo[i] = acc[i] - r * q_neg
        sc_hi[i] = acc[i] + r * q_pos
    return True


def run_attention_obligation(
    k_dots, q_pos, q_neg, v_q12, theta_q12, scale_q20_mul, scale_shift,
    exp_mode="lut8", stop_mode="obligation_divfree", select_mode="uniform", batch_b=16,
    value_tol_q12=0, order=None,
):
    """Run progressive zero-float attention and return:
    (decision_or_0, planes_used, max_planes, cert_iters, selector_ops, final_a, final_b, sc_lo, sc_hi).
    score_q20 = (raw_score * scale_q20_mul) >> scale_shift (outward rounded!).
    """
    n = len(k_dots)
    if order is None:
        order = sorted(range(n), key=lambda idx: v_q12[idx])
    acc = [0] * n
    next_p = [7] * n
    sc_lo = [-(128 * q_neg + 127 * q_neg)] * n
    sc_hi = [128 * q_pos] * n
    # Always process sign plane 7 for all tokens first
    planes_used = 0
    for i in range(n):
        refine_token_one_plane(i, acc, next_p, k_dots, q_pos, q_neg, sc_lo, sc_hi)
        planes_used += 1

    max_planes = n * 8
    cert_iters = 0
    selector_ops = 0
    a = [0] * n
    b = [Q20_ONE] * n
    max_u = 0

    while True:
        cert_iters += 1
        # Convert raw integer bounds [sc_lo, sc_hi] -> Q20 outward-rounded, shift-anchored at max_u
        s_lo_q20 = [0] * n
        s_hi_q20 = [0] * n
        m_u = None
        for i in range(n):
            lv = sc_lo[i] * scale_q20_mul
            hv = sc_hi[i] * scale_q20_mul
            lq = lv >> scale_shift
            hq = _ceil_div(hv, 1 << scale_shift)
            s_lo_q20[i] = lq
            s_hi_q20[i] = hq
            if m_u is None or hq > m_u:
                m_u = hq
        max_u = m_u
        for i in range(n):
            ai, bi = exp_bounds_dispatch(s_lo_q20[i] - max_u, s_hi_q20[i] - max_u, exp_mode)
            a[i] = ai
            b[i] = bi

        dec = 0
        if value_tol_q12 > 0:
            ln, ld, hn, hd = ratio_rational_extrema(a, b, v_q12, order)
            if ratio_value_tol_met(ln, ld, hn, hd, value_tol_q12, 4096):
                dec = 1
        elif stop_mode == "obligation_divfree":
            dec, _, _, _ = obligation_divfree(a, b, v_q12, theta_q12)
        elif stop_mode == "ratio_rational":
            ln, ld, hn, hd = ratio_rational_extrema(a, b, v_q12, order)
            dec = ratio_threshold_check(ln, ld, hn, hd, theta_q12)
        elif stop_mode == "simplex":
            dec = simplex_rational_check(a, b, v_q12, order, theta_q12)

        if dec != 0:
            return dec, planes_used, max_planes, cert_iters, selector_ops, a, b, sc_lo, sc_hi

        # Check if any unrefined token remains
        if select_mode == "uniform":
            progressed = False
            for i in range(n):
                if refine_token_one_plane(i, acc, next_p, k_dots, q_pos, q_neg, sc_lo, sc_hi):
                    planes_used += 1
                    progressed = True
            if not progressed:
                break
        else:
            # Selective ODA token refinement! Score each unrefined token i
            cands = []
            # Compute midpoint estimate for ratio_sensitivity mode
            if select_mode == "ratio_sens":
                num_m = 0
                den_m = 0
                for i in range(n):
                    wm = (a[i] + b[i]) >> 1
                    num_m += wm * v_q12[i]
                    den_m += wm
                mid_v = (num_m // den_m) if den_m > 0 else theta_q12
            else:
                mid_v = theta_q12
            for i in range(n):
                if next_p[i] < 0:
                    continue
                selector_ops += 3
                if select_mode == "score_gap":
                    sc = sc_hi[i] - sc_lo[i]
                elif select_mode == "weight_gap":
                    sc = b[i] - a[i]
                elif select_mode == "obligation_impact":
                    dv = v_q12[i] - theta_q12
                    if dv < 0:
                        dv = -dv
                    sc = (b[i] - a[i]) * (dv + 1)
                elif select_mode == "ratio_sens":
                    dv = v_q12[i] - mid_v
                    if dv < 0:
                        dv = -dv
                    sc = (b[i] - a[i]) * (dv + 1)
                else:
                    # mass_dominance_hybrid: weight upper bound * |v - theta| scaled by unresolved bit width
                    dv = v_q12[i] - theta_q12
                    if dv < 0:
                        dv = -dv
                    sc = ((b[i] - a[i]) * (dv + 1)) + (b[i] >> 4)
                cands.append((sc, i))
            if not cands:
                break
            cands.sort(reverse=True)
            take = batch_b if batch_b < len(cands) else len(cands)
            for idx_k in range(take):
                tok = cands[idx_k][1]
                refine_token_one_plane(tok, acc, next_p, k_dots, q_pos, q_neg, sc_lo, sc_hi)
                planes_used += 1

    # Exhausted all planes — final exact answer!
    return dec, planes_used, max_planes, cert_iters, selector_ops, a, b, sc_lo, sc_hi


# ============================================================================
# T5: Exact Integer BCA Folding & Rebased Epoch Prefix (P_t = R_e + dP_t)
# ============================================================================
def _mat_vec(mat, vec):
    out = [0] * len(mat)
    for r in range(len(mat)):
        s = 0
        row = mat[r]
        for c in range(len(vec)):
            s += row[c] * vec[c]
        out[r] = s
    return out


def _vec_dot(x, y):
    s = 0
    for i in range(len(x)):
        s += x[i] * y[i]
    return s


def bca_check_rebased(seq_len, d, r, epoch_len, q, k, a, b, c):
    """Compare direct vs naive prefix vs rebased P_t = R_e + dP_t (within & across epochs).
    Returns (direct_vs_rebased_mismatches, naive_max_abs, rebased_same_max_abs, rebased_cross_max_abs).
    """
    # Build true prefix P[t] = sum_{idx<=t} a[idx] b[idx]^T (r x d)
    P_cur = [[0] * d for _ in range(r)]
    P_hist = []
    anchors = []
    dp_hist = []
    naive_max = 0
    reb_same_max = 0
    reb_cross_max = 0
    for t in range(seq_len):
        for ri in range(r):
            av = a[t][ri]
            for di in range(d):
                P_cur[ri][di] += av * b[t][di]
                val = P_cur[ri][di]
                av_v = -val if val < 0 else val
                if av_v > naive_max:
                    naive_max = av_v
        if (t % epoch_len) == 0:
            anc = [row[:] for row in P_cur]
            anchors.append(anc)
        e = t // epoch_len
        anc = anchors[e]
        dP = [[P_cur[ri][di] - anc[ri][di] for di in range(d)] for ri in range(r)]
        for ri in range(r):
            for di in range(d):
                dv = dP[ri][di]
                adv = -dv if dv < 0 else dv
                if adv > reb_same_max:
                    reb_same_max = adv
        P_hist.append([row[:] for row in P_cur])
        dp_hist.append(dP)

    # Verify short-segment queries (t - j <= 16) both same-epoch and cross-epoch!
    mm = 0
    checks = 0
    start_t = max(0, seq_len - 32)
    for t in range(start_t, seq_len):
        et = t // epoch_len
        for j in range(max(0, t - 15), t + 1):
            ej = j // epoch_len
            # Direct ground truth
            diff = [[P_hist[t][ri][di] - P_hist[j][ri][di] for di in range(d)] for ri in range(r)]
            direct = _vec_dot(q[t], [k[j][di] + sum(c[j][ri] * diff[ri][di] for ri in range(r)) for di in range(d)])
            if et == ej:
                # Rebased same-epoch: anchor cancels algebraically! P_t - P_j = dP_t - dP_j
                pq = _mat_vec(dp_hist[t], q[t])
                cp = [sum(c[j][ri] * dp_hist[j][ri][di] for ri in range(r)) for di in range(d)]
                folded_reb = _vec_dot(q[t], [k[j][di] - cp[di] for di in range(d)]) + _vec_dot(pq, c[j])
            else:
                # Cross-epoch: explicit delta anchor (R_{et} - R_{ej}) + dP_t - dP_j!
                dR = [[anchors[et][ri][di] - anchors[ej][ri][di] for di in range(d)] for ri in range(r)]
                for ri in range(r):
                    for di in range(d):
                        av_d = dR[ri][di]
                        if av_d < 0:
                            av_d = -av_d
                        if av_d > reb_cross_max:
                            reb_cross_max = av_d
                d_eff = [[dR[ri][di] + dp_hist[t][ri][di] - dp_hist[j][ri][di] for di in range(d)] for ri in range(r)]
                pq = _mat_vec(d_eff, q[t])
                folded_reb = _vec_dot(q[t], k[j]) + _vec_dot(pq, c[j])
            if direct != folded_reb:
                mm += 1
            checks += 1
    return mm, checks, naive_max, reb_same_max, reb_cross_max


# ============================================================================
# T6: Canonical Gated Integer Delta-Rule State (GDA-2 candidate semantic test!)
#   S_t = ((alpha_q8 * S_{t-1}) >> 8) + ((beta_q8 * (v_t - (S_{t-1} k_t >> k_shift)) k_t^T) >> 8)
# ============================================================================
def gda2_step(state, k_vec, v_vec, alpha_q8, beta_q8, shift_out):
    d = len(k_vec)
    dv = len(v_vec)
    # Readout y = (S * k) >> shift_out
    y = [0] * dv
    for r in range(dv):
        s = 0
        row = state[r]
        for c in range(d):
            s += row[c] * k_vec[c]
        y[r] = s >> shift_out
    # Delta update: S_next = ((alpha * S) >> 8) + ((beta * (v - y) k^T) >> 8)
    nxt = [[0] * d for _ in range(dv)]
    for r in range(dv):
        err = v_vec[r] - y[r]
        for c in range(d):
            decayed = (state[r][c] * alpha_q8) >> 8
            upd = (err * k_vec[c] * beta_q8) >> 8
            nxt[r][c] = decayed + upd
    return y, nxt
