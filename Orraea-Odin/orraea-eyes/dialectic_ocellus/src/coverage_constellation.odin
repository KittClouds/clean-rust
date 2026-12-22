package dialectic_ocellus

import "core:math"
import ar "../../eye_arith"

// ============================================================================
// Blade 3 · Certified Constellation LP (Zero-Phase-I Bland's-Rule [8][33]f64),
// Weak-Duality Outward Certificate, Narcissus-First LOO delta_i,
// Exact Finite CoverageLaw vs. HasUniqueDescent (blockDiagonalAlgebra |0><2|),
// Two-Sided Principal-Angle Compatibility & Observability Gramian
// ============================================================================

LP_TAB_ROWS :: MAX_LP_PLAYERS + 1          // 8 rows
LP_TAB_COLS :: MAX_LP_CONSTR + MAX_LP_PLAYERS + 1 // 31 cols (fits inside [8][33]f64!)
LP_MAX_COLS :: 33

LP_Result :: struct {
	gamma_lo:       f64,
	gamma_hi:       f64,
	x_strategy:     [MAX_LP_PLAYERS]f64,
	y_dual:         [MAX_LP_CONSTR]f64,
	n_players:      int,
	n_scenarios:    int,
	pivots:         int,
	weak_dual_ok:   bool,
}

// Solves: max_{x >= 0, sum x = 1} min_{s in 0..D-1} (A x)_s
// via zero-Phase-I shifted dual: max 1^T y s.t. B^T y + s = 1, y >= 0, s >= 0
// with Bland's anti-cycling pivot rule on a stack [8][33]f64 tableau.
// Certifies [gamma_lo, gamma_hi] directly via Weak Duality (zero pivot trust!).
constellation_lp_solve :: proc "contextless" (
	payoff:      [][MAX_LP_PLAYERS]f64, // D rows x m active columns (0..m-1)
	n_players:   int,
) -> (LP_Result, Dialectic_Error) {
	d := len(payoff)
	m := n_players
	if m <= 0 || m > MAX_LP_PLAYERS || d <= 0 || d > MAX_LP_CONSTR {
		return {}, .Invalid_Parameter
	}

	// Shift B[s, j] = A[s, j] + shift so B > 0 strictly (guarantees zero Phase I!).
	min_a := payoff[0][0]
	for s := 0; s < d; s += 1 {
		for j := 0; j < m; j += 1 {
			v := payoff[s][j]
			if !ar.f64_is_finite_bits(v) {
				return {}, .Non_Finite_Input
			}
			if v < min_a { min_a = v }
		}
	}
	shift := 1.0 - min_a
	if shift < 1.0 { shift = 1.0 }

	// Build stack [8][33]f64 simplex tableau:
	//   rows 0..m-1: B^T y + I_m s = 1  (initially basic: s_0..s_{m-1} = 1, y = 0!)
	//   row m: objective row for max 1^T y  -> z - 1^T y = 0
	tab: [LP_TAB_ROWS][LP_MAX_COLS]f64
	basis: [MAX_LP_PLAYERS]int
	rhs_col := d + m

	for j := 0; j < m; j += 1 {
		for s := 0; s < d; s += 1 {
			tab[j][s] = payoff[s][j] + shift
		}
		tab[j][d + j] = 1.0
		tab[j][rhs_col] = 1.0
		basis[j] = d + j
	}
	for s := 0; s < d; s += 1 {
		tab[m][s] = -1.0
	}

	// Bland's rule pivot loop (anti-cycling, capped at 512 iterations).
	pivots := 0
	max_pivots := 512
	for pivots < max_pivots {
		// Entering column: smallest index with strictly negative reduced cost (< -1e-12).
		enter := -1
		for c := 0; c < rhs_col; c += 1 {
			if tab[m][c] < -1e-12 {
				enter = c
				break
			}
		}
		if enter < 0 {
			break
		}
		// Leaving row: minimum positive ratio, breaking ties by smallest basis variable index (Bland).
		leave := -1
		best_ratio := 0.0
		for r := 0; r < m; r += 1 {
			a := tab[r][enter]
			if a > 1e-12 {
				ratio := tab[r][rhs_col] / a
				if ratio < 0.0 { ratio = 0.0 }
				if leave < 0 || ratio < best_ratio - 1e-14 ||
				   (abs(ratio - best_ratio) <= 1e-14 && basis[r] < basis[leave]) {
					leave = r
					best_ratio = ratio
				}
			}
		}
		if leave < 0 {
			return {}, .Infeasible_LP
		}
		// Pivot (leave, enter)
		piv := tab[leave][enter]
		inv_p := 1.0 / piv
		for c := 0; c <= rhs_col; c += 1 {
			tab[leave][c] *= inv_p
		}
		tab[leave][enter] = 1.0
		for r := 0; r <= m; r += 1 {
			if r == leave { continue }
			f := tab[r][enter]
			if f == 0.0 { continue }
			for c := 0; c <= rhs_col; c += 1 {
				tab[r][c] -= f * tab[leave][c]
			}
			tab[r][enter] = 0.0
		}
		basis[leave] = enter
		pivots += 1
	}
	if pivots >= max_pivots {
		return {}, .LP_Iteration_Limit
	}

	res := LP_Result{n_players = m, n_scenarios = d, pivots = pivots}

	// Extract dual-problem feasible y >= 0 (which is upper-bound certificate for gamma*)
	for r := 0; r < m; r += 1 {
		bcol := basis[r]
		if bcol < d {
			v := tab[r][rhs_col]
			if v < 0.0 { v = 0.0 }
			res.y_dual[bcol] = v
		}
	}
	// Extract primal z >= 0 from reduced costs of slack columns (d..d+m-1) in objective row m
	z_sum := 0.0
	z_raw: [MAX_LP_PLAYERS]f64
	for j := 0; j < m; j += 1 {
		v := tab[m][d + j]
		if v < 0.0 { v = 0.0 }
		z_raw[j] = v
		z_sum += v
	}
	if z_sum <= 0.0 || !ar.f64_is_finite_bits(z_sum) {
		return {}, .Infeasible_LP
	}
	for j := 0; j < m; j += 1 {
		res.x_strategy[j] = z_raw[j] / z_sum
	}
	// Renormalize strictly to sum_j x_j == 1.0 (compensate rounding conservatively via worst scenario!)
	x_sum_hi := 0.0
	for j := 0; j < m; j += 1 {
		x_sum_hi = ar.f64_next_up(x_sum_hi + res.x_strategy[j])
	}
	for j := 0; j < m; j += 1 {
		res.x_strategy[j] /= x_sum_hi
	}

	// ---- ZERO-PIVOT-TRUST WEAK-DUALITY CERTIFICATION ----
	// 1) Lower bound gamma_lo <= gamma* from strictly feasible x (sum_j x_j == 1, x_j >= 0).
	//    Account for exact residual sum discrepancy 1 - sum_lo(x) using min_a!
	x_sum_lo := 0.0
	for j := 0; j < m; j += 1 {
		x_sum_lo = ar.f64_next_down(x_sum_lo + res.x_strategy[j])
	}
	rem_mass := max(0.0, ar.f64_next_up(1.0 - x_sum_lo))
	best_lo := 0.0
	for s := 0; s < d; s += 1 {
		dot_lo := 0.0
		for j := 0; j < m; j += 1 {
			prod := ar.product_interval(payoff[s][j], res.x_strategy[j])
			dot_lo = ar.f64_next_down(dot_lo + prod.lo)
		}
		// Account conservatively for unallocated probability mass rem_mass at minimum payoff.
		if min_a < 0.0 {
			dot_lo = ar.f64_next_down(dot_lo + ar.product_interval(min_a, rem_mass).lo)
		}
		if s == 0 || dot_lo < best_lo {
			best_lo = dot_lo
		}
	}

	// 2) Upper bound gamma_hi >= gamma* from strictly feasible y >= 0 with B^T y <= 1.0 (outward!).
	max_bt_y_hi := 0.0
	for j := 0; j < m; j += 1 {
		bt_hi := 0.0
		for s := 0; s < d; s += 1 {
			b_hi := ar.f64_next_up(payoff[s][j] + shift)
			prod := ar.product_interval(b_hi, res.y_dual[s])
			bt_hi = ar.f64_next_up(bt_hi + prod.hi)
		}
		if bt_hi > max_bt_y_hi {
			max_bt_y_hi = bt_hi
		}
	}
	scale_y := 1.0
	if max_bt_y_hi > 1.0 {
		scale_y = ar.f64_next_down(1.0 / max_bt_y_hi)
	}
	y_sum_lo := 0.0
	for s := 0; s < d; s += 1 {
		ys := ar.product_interval(res.y_dual[s], scale_y).lo
		res.y_dual[s] = ys
		y_sum_lo = ar.f64_next_down(y_sum_lo + ys)
	}
	if y_sum_lo <= 0.0 {
		return {}, .Infeasible_LP
	}
	inv_y_hi := ar.f64_next_up(1.0 / y_sum_lo)
	gamma_hi := ar.f64_next_up(inv_y_hi - shift)

	res.gamma_lo = best_lo
	res.gamma_hi = gamma_hi
	res.weak_dual_ok = ar.f64_is_finite_bits(best_lo) && ar.f64_is_finite_bits(gamma_hi) && best_lo <= gamma_hi
	if !res.weak_dual_ok {
		return res, .Infeasible_LP
	}
	return res, .None
}

// Narcissus-first leave-one-out delta_i = gamma* - gamma*_{-i}.
// Deduplicates identical columns / shared origin_root BEFORE solving LP so clones cannot
// drive the original lane's dual/LOO value to 0 (prevents clone-pruning bug!).
LOO_Report :: struct {
	full_gamma_lo:   f64,
	full_gamma_hi:   f64,
	unique_count:    int,
	unique_orig_idx: [MAX_LP_PLAYERS]int,
	clone_dropped:   [MAX_LP_PLAYERS]bool,
	delta_lo:        [MAX_LP_PLAYERS]f64, // indexed by original lane id
	delta_hi:        [MAX_LP_PLAYERS]f64,
}

constellation_loo_narcissus :: proc "contextless" (
	payoff:    [][MAX_LP_PLAYERS]f64,
	origins:   []u64,
	n_players: int,
) -> (LOO_Report, Dialectic_Error) {
	d := len(payoff)
	if n_players <= 0 || n_players > MAX_LP_PLAYERS || d <= 0 || d > MAX_LP_CONSTR || len(origins) != n_players {
		return {}, .Invalid_Parameter
	}
	rep := LOO_Report{}

	// Step 1: Narcissus deduplication (collapse identical origin_root OR identical payoff column).
	dedup_mat: [MAX_LP_CONSTR][MAX_LP_PLAYERS]f64
	u := 0
	for j := 0; j < n_players; j += 1 {
		dup := false
		for k := 0; k < u; k += 1 {
			orig_k := rep.unique_orig_idx[k]
			same_origin := (origins[j] == origins[orig_k])
			same_col := true
			for s := 0; s < d; s += 1 {
				if payoff[s][j] != payoff[s][orig_k] {
					same_col = false
					break
				}
			}
			if same_origin || same_col {
				dup = true
				break
			}
		}
		if dup {
			rep.clone_dropped[j] = true
		} else {
			rep.unique_orig_idx[u] = j
			for s := 0; s < d; s += 1 {
				dedup_mat[s][u] = payoff[s][j]
			}
			u += 1
		}
	}
	rep.unique_count = u

	full, err := constellation_lp_solve(dedup_mat[:d], u)
	if err != .None { return rep, err }
	rep.full_gamma_lo = full.gamma_lo
	rep.full_gamma_hi = full.gamma_hi

	// Step 2: Leave-one-out over deduplicated lanes only.
	if u <= 1 {
		return rep, .None
	}
	sub_mat: [MAX_LP_CONSTR][MAX_LP_PLAYERS]f64
	for omit := 0; omit < u; omit += 1 {
		col := 0
		for k := 0; k < u; k += 1 {
			if k == omit { continue }
			for s := 0; s < d; s += 1 {
				sub_mat[s][col] = dedup_mat[s][k]
			}
			col += 1
		}
		sub, serr := constellation_lp_solve(sub_mat[:d], u - 1)
		if serr != .None { return rep, serr }
		orig_j := rep.unique_orig_idx[omit]
		rep.delta_lo[orig_j] = ar.f64_next_down(full.gamma_lo - sub.gamma_hi)
		rep.delta_hi[orig_j] = ar.f64_next_up(full.gamma_hi - sub.gamma_lo)
	}
	return rep, .None
}

// ============================================================================
// Exact Finite CoverageLaw vs. HasUniqueDescent (blockDiagonalAlgebra)
// Exhibits the missing |0><2| cross-term witness where diagonal projections
// certify unique local descent while the full algebra fails CoverageLaw.
// ============================================================================

Coverage_Report :: struct {
	has_unique_descent: bool,
	coverage_law_holds: bool,
	witness_row:        u8,
	witness_col:        u8,
}

// Checks a 3x3 algebra support mask (bit (r*3 + c) = entry |r><c| is covered by observations).
// Diagonal descent requires bits (0,0), (1,1), (2,2) covered; full CoverageLaw requires all 9 bits
// (or symmetric target algebra mask) covered.
check_coverage_vs_unique_descent :: proc "contextless" (obs_mask, target_alg_mask: u16) -> Coverage_Report {
	diag_mask := u16((1 << 0) | (1 << 4) | (1 << 8))
	uniq := (obs_mask & diag_mask) == diag_mask
	missing := target_alg_mask & ~obs_mask
	if missing == 0 {
		return Coverage_Report{
			has_unique_descent = uniq,
			coverage_law_holds = true,
			witness_row        = 255,
			witness_col        = 255,
		}
	}
	// Find lowest missing entry |r><c| as concrete obstruction witness
	for r := u8(0); r < 3; r += 1 {
		for c := u8(0); c < 3; c += 1 {
			bit := u16(1) << u16(r*3 + c)
			if (missing & bit) != 0 {
				return Coverage_Report{
					has_unique_descent = uniq,
					coverage_law_holds = false,
					witness_row        = r,
					witness_col        = c,
				}
			}
		}
	}
	return Coverage_Report{has_unique_descent = uniq, coverage_law_holds = false}
}

// ============================================================================
// Pure-Odin Stack Symmetric Jacobi Eigensolver (n <= 8) for
// Observability Gramian (rank, lambda_min_pos, trace) & Two-Sided Transit
// Principal-Angle Compatibility (im(T^T) vs. im(T)).
// ============================================================================

Eigen_Result :: struct {
	vals: [MAX_GRAM_DIM]f64,
	vecs: [MAX_GRAM_DIM][MAX_GRAM_DIM]f64, // column j is eigenvector j
}

jacobi_sym_eigen :: proc "contextless" (mat: [MAX_GRAM_DIM][MAX_GRAM_DIM]f64, n: int) -> Eigen_Result {
	a := mat
	v: [MAX_GRAM_DIM][MAX_GRAM_DIM]f64
	for i := 0; i < n; i += 1 {
		v[i][i] = 1.0
	}
	for _ in 0 ..< 128 {
		// Find largest off-diagonal magnitude
		p, q := 0, 1
		max_off := 0.0
		for i := 0; i < n; i += 1 {
			for j := i + 1; j < n; j += 1 {
				av := abs(a[i][j])
				if av > max_off {
					max_off = av
					p = i; q = j
				}
			}
		}
		if max_off < 1e-14 {
			break
		}
		app, aqq, apq := a[p][p], a[q][q], a[p][q]
		tau := (aqq - app) / (2.0 * apq)
		t := (1.0 / (abs(tau) + math.sqrt_f64(1.0 + tau*tau)))
		if tau < 0.0 { t = -t }
		c := 1.0 / math.sqrt_f64(1.0 + t*t)
		s := t * c
		for k := 0; k < n; k += 1 {
			if k == p || k == q { continue }
			akp, akq := a[k][p], a[k][q]
			a[k][p] = c*akp - s*akq
			a[p][k] = a[k][p]
			a[k][q] = s*akp + c*akq
			a[q][k] = a[k][q]
		}
		a[p][p] = c*c*app - 2.0*s*c*apq + s*s*aqq
		a[q][q] = s*s*app + 2.0*s*c*apq + c*c*aqq
		a[p][q] = 0.0
		a[q][p] = 0.0
		for k := 0; k < n; k += 1 {
			vkp, vkq := v[k][p], v[k][q]
			v[k][p] = c*vkp - s*vkq
			v[k][q] = s*vkp + c*vkq
		}
	}
	res: Eigen_Result
	for i := 0; i < n; i += 1 {
		res.vals[i] = a[i][i]
		for k := 0; k < n; k += 1 {
			res.vecs[k][i] = v[k][i]
		}
	}
	return res
}

Gramian_Summary :: struct {
	rank:           int,
	lambda_min_pos: f64,
	trace:          f64,
}

observability_gramian_summary :: proc "contextless" (
	g:   [MAX_GRAM_DIM][MAX_GRAM_DIM]f64,
	n:   int,
	tol: f64 = 1e-10,
) -> Gramian_Summary {
	eig := jacobi_sym_eigen(g, n)
	sum := Gramian_Summary{}
	for i := 0; i < n; i += 1 {
		lam := eig.vals[i]
		sum.trace += lam
		if lam > tol {
			sum.rank += 1
			if sum.lambda_min_pos == 0.0 || lam < sum.lambda_min_pos {
				sum.lambda_min_pos = lam
			}
		}
	}
	return sum
}

// Two-Sided Input/Output Principal-Angle Compatibility:
// Computes largest principal-angle cosine sigma_max between im(T^T) (row space of T)
// and im(T) (column space of T) via Gramians G_in = T^T T and G_out = T T^T.
two_sided_transit_cosines :: proc "contextless" (
	t_mat: [MAX_GRAM_DIM][MAX_GRAM_DIM]f64,
	n:     int,
	tol:   f64 = 1e-10,
) -> (min_cos, max_cos: f64, rank_in, rank_out: int) {
	g_in:  [MAX_GRAM_DIM][MAX_GRAM_DIM]f64
	g_out: [MAX_GRAM_DIM][MAX_GRAM_DIM]f64
	for i := 0; i < n; i += 1 {
		for j := 0; j < n; j += 1 {
			si, so := 0.0, 0.0
			for k := 0; k < n; k += 1 {
				si += t_mat[k][i] * t_mat[k][j]
				so += t_mat[i][k] * t_mat[j][k]
			}
			g_in[i][j]  = si
			g_out[i][j] = so
		}
	}
	ei := jacobi_sym_eigen(g_in, n)
	eo := jacobi_sym_eigen(g_out, n)

	ui: [MAX_GRAM_DIM][MAX_GRAM_DIM]f64 // columns = orthonormal basis of im(T^T)
	uo: [MAX_GRAM_DIM][MAX_GRAM_DIM]f64 // columns = orthonormal basis of im(T)
	ri, ro := 0, 0
	for j := 0; j < n; j += 1 {
		if ei.vals[j] > tol {
			for k := 0; k < n; k += 1 { ui[k][ri] = ei.vecs[k][j] }
			ri += 1
		}
		if eo.vals[j] > tol {
			for k := 0; k < n; k += 1 { uo[k][ro] = eo.vecs[k][j] }
			ro += 1
		}
	}
	rank_in = ri; rank_out = ro
	if ri == 0 || ro == 0 {
		return 0.0, 0.0, ri, ro
	}
	// M = U_in^T U_out (ri x ro); singular values are sqrt(eig(M M^T))!
	mm: [MAX_GRAM_DIM][MAX_GRAM_DIM]f64
	for a := 0; a < ri; a += 1 {
		for b := 0; b < ro; b += 1 {
			d := 0.0
			for k := 0; k < n; k += 1 { d += ui[k][a] * uo[k][b] }
			mm[a][b] = d
		}
	}
	gram_m: [MAX_GRAM_DIM][MAX_GRAM_DIM]f64
	for a := 0; a < ri; a += 1 {
		for b := 0; b < ri; b += 1 {
			s := 0.0
			for c := 0; c < ro; c += 1 { s += mm[a][c] * mm[b][c] }
			gram_m[a][b] = s
		}
	}
	em := jacobi_sym_eigen(gram_m, ri)
	rmin := min(ri, ro)
	// Sort singular values descending via simple insertion (rmin <= 8)
	sv: [MAX_GRAM_DIM]f64
	for i := 0; i < ri; i += 1 {
		v := max(0.0, em.vals[i])
		if v > 1.0 { v = 1.0 }
		sv[i] = math.sqrt_f64(v)
	}
	for i := 0; i < ri; i += 1 {
		for j := i + 1; j < ri; j += 1 {
			if sv[j] > sv[i] { sv[i], sv[j] = sv[j], sv[i] }
		}
	}
	return sv[rmin - 1], sv[0], ri, ro
}
