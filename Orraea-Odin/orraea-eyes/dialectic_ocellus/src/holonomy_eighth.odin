package dialectic_ocellus

import ar "../../eye_arith"

// ============================================================================
// Blade 4 · u64 Bitset Holonomy Triangle
// Blade 5 · Split Eighth Eye, Interior Bump & Lipschitz Guard,
//           Gauge-Minimized Obstruction (G0–G3), Schur Nuisance Conditioning,
//           and O(d) Unsigned Coordinate Influence Scouting
// ============================================================================

// Evaluates a total relation map g: [64]u64 (row s = bitset image of state s) on bitset y.
bitset_apply_rel :: proc "contextless" (g: [64]u64, y: u64) -> u64 {
	out := u64(0)
	rem := y
	for rem != 0 {
		lsb := rem & (-rem)
		idx := 0
		tmp := lsb
		for tmp > 1 { tmp >>= 1; idx += 1 }
		out |= g[idx]
		rem &~= lsb
	}
	return out
}

// Round-trip holonomy composition H_{ijk}(y_i) = G_{k->i}(G_{j->k}(G_{i->j}(y_i))).
// - cycle_3chain == true => Refused_Three_Chain paradox refusal
// - Disjoint / missing source elements => Broken_Contradict (Belnap .Contested)
// - Strict superset => Bloated_Lossy (returns exact ghost_alias_mask = rt &~ y_i)
// - Exact equality & !has_physical_anchor => Flat_Unanchored (Coherent Liar Guard!)
// - Exact equality & has_physical_anchor => Flat_Anchored (authorized)
holonomy_triangle_check :: proc "contextless" (
	y_i:                 u64,
	g_ij, g_jk, g_ki:    [64]u64,
	has_physical_anchor: bool,
	cycle_3chain:        bool,
) -> Holonomy_Result {
	if cycle_3chain {
		return Holonomy_Result{status = .Refused_Three_Chain, physical_allowed = false}
	}
	y_j := bitset_apply_rel(g_ij, y_i)
	y_k := bitset_apply_rel(g_jk, y_j)
	rt  := bitset_apply_rel(g_ki, y_k)

	// Missing any original bit of y_i => broken contradiction!
	if (rt & y_i) != y_i {
		return Holonomy_Result{
			status           = .Broken_Contradict,
			round_trip_mask  = rt,
			ghost_alias_mask = rt & ~y_i,
			physical_allowed = false,
		}
	}
	ghosts := rt & ~y_i
	if ghosts != 0 {
		return Holonomy_Result{
			status           = .Bloated_Lossy,
			round_trip_mask  = rt,
			ghost_alias_mask = ghosts,
			physical_allowed = false,
		}
	}
	if !has_physical_anchor {
		// Coherent Liar Guard: flat holonomy without tactile/physical anchor is REFUSED authority!
		return Holonomy_Result{
			status           = .Flat_Unanchored,
			round_trip_mask  = rt,
			ghost_alias_mask = 0,
			physical_allowed = false,
		}
	}
	return Holonomy_Result{
		status           = .Flat_Anchored,
		round_trip_mask  = rt,
		ghost_alias_mask = 0,
		physical_allowed = true,
	}
}

// ============================================================================
// Split Eighth Eye: Active_Polyopsis_Gap vs. Coverage_Doubt + Interior Bump
// ============================================================================

Eighth_Eye_Status :: enum u8 {
	Clear,
	Active_Polyopsis_Gap,
	Coverage_Doubt,
	Regularity_Contract_Violated,
}

// Separates parallax-aware dynamic disagreement across safe orbits from static parallax.
// Static parallax (view_a - view_b == const across orbits) does NOT trigger Active_Polyopsis_Gap!
classify_polyopsis_gap :: proc "contextless" (
	orbit_a: []f64,
	orbit_b: []f64,
	tol:     f64 = 1e-12,
) -> (Eighth_Eye_Status, f64) {
	if len(orbit_a) != len(orbit_b) || len(orbit_a) < 2 {
		return .Coverage_Doubt, 0.0
	}
	base_offset := orbit_a[0] - orbit_b[0]
	max_var := 0.0
	for i := 1; i < len(orbit_a); i += 1 {
		off := orbit_a[i] - orbit_b[i]
		v := abs(off - base_offset)
		if v > max_var { max_var = v }
	}
	if max_var > tol {
		return .Active_Polyopsis_Gap, max_var
	}
	return .Clear, max_var
}

// Coverage bound: sup |g| <= max |g_i| + L_g * rho(Z)
coverage_sup_bound :: proc "contextless" (max_abs_g, lip_l, fill_rho: f64) -> (f64, Dialectic_Error) {
	if !ar.f64_is_finite_bits(max_abs_g) || !ar.f64_is_finite_bits(lip_l) || !ar.f64_is_finite_bits(fill_rho) ||
	   max_abs_g < 0.0 || lip_l < 0.0 || fill_rho < 0.0 {
		return 0.0, .Non_Finite_Input
	}
	return ar.f64_next_up(max_abs_g + ar.product_interval(lip_l, fill_rho).hi), .None
}

// Interior bump function: f(x, u) = 16 * x * u * (1 - x) * (1 - u)
// Identically 0 on the entire boundary of [0, 1]^2, peaks at (0.5, 0.5) = 1.0,
// giving empirical Lipschitz L_hat >= |1.0 - 0.0| / 0.5 = 2.0 > 1.0!
interior_bump_fn :: #force_inline proc "contextless" (x, u: f64) -> f64 {
	return 16.0 * x * u * (1.0 - x) * (1.0 - u)
}

check_lipschitz_contract :: proc "contextless" (
	val_a, val_b: f64,
	dist_ab:      f64,
	claimed_l:    f64,
) -> (l_hat: f64, err: Dialectic_Error) {
	if dist_ab <= 0.0 || !ar.f64_is_finite_bits(dist_ab) || !ar.f64_is_finite_bits(claimed_l) {
		return 0.0, .Invalid_Parameter
	}
	l_hat = abs(val_a - val_b) / dist_ab
	if l_hat > claimed_l {
		return l_hat, .Regularity_Contract_Violated
	}
	return l_hat, .None
}

// ============================================================================
// Pure-Odin Stack 3x3 Linear Solver (Gaussian elimination + partial pivoting)
// and Gauge-Minimized Obstruction Classifier (G0–G3) + Mixed Finite Difference
// ============================================================================

solve_3x3 :: proc "contextless" (a_in: [3][3]f64, b_in: [3]f64) -> ([3]f64, Dialectic_Error) {
	a := a_in
	b := b_in
	for col := 0; col < 3; col += 1 {
		piv_row := col
		best := abs(a[col][col])
		for r := col + 1; r < 3; r += 1 {
			av := abs(a[r][col])
			if av > best { best = av; piv_row = r }
		}
		if best < 1e-14 {
			return {}, .Singular_System
		}
		if piv_row != col {
			a[col], a[piv_row] = a[piv_row], a[col]
			b[col], b[piv_row] = b[piv_row], b[col]
		}
		for r := col + 1; r < 3; r += 1 {
			f := a[r][col] / a[col][col]
			for c := col; c < 3; c += 1 { a[r][c] -= f * a[col][c] }
			b[r] -= f * b[col]
		}
	}
	x: [3]f64
	for r := 2; r >= 0; r -= 1 {
		s := b[r]
		for c := r + 1; c < 3; c += 1 { s -= a[r][c] * x[c] }
		x[r] = s / a[r][r]
	}
	return x, .None
}

// Mixed finite difference: D_{xu} f = f(x, u) - f(x, 0) - f(0, u) + f(0, 0).
mixed_finite_diff :: #force_inline proc "contextless" (fxu, fx0, f0u, f00: f64) -> f64 {
	return fxu - fx0 - f0u + f00
}

// Classifies gauge-minimized obstruction across G0/G1/G2/G3:
//   G0: y_after = a * y_before + b with a == expected_a (pure coordinate/unit shift)
//   G1: affine mismatch (a != expected_a, context-independent, zero mixed diff)
//   G2: LACUNA sleeping context (nonzero context_gap when context_active == true)
//   G3: irreducible bilinear/interior obstruction (|mixed_diff| > tol)
classify_epicycle_obstruction :: proc "contextless" (
	pts_x:          [4]f64,
	pts_y:          [4]f64,
	expected_a:     f64,
	context_active: bool,
	context_gap:    f64,
	mixed_diff:     f64,
	tol:            f64 = 1e-9,
) -> Epicycle_State {
	st := Epicycle_State{mixed_diff = mixed_diff, affine_mult_a = expected_a}
	if abs(mixed_diff) > tol {
		st.kind = .G3_Bilinear_Interior
		st.residual_norm = abs(mixed_diff)
		return st
	}
	if context_active && abs(context_gap) > tol {
		st.kind = .G2_Lacuna_Context
		st.residual_norm = abs(context_gap)
		return st
	}
	// Fit affine model y = a*x + b via normal equations (2x2 embedded in stack 3x3 solver with dummy z=1)
	sxx, sx, sxy, sy := 0.0, 0.0, 0.0, 0.0
	for i := 0; i < 4; i += 1 {
		sxx += pts_x[i] * pts_x[i]
		sx  += pts_x[i]
		sxy += pts_x[i] * pts_y[i]
		sy  += pts_y[i]
	}
	m := [3][3]f64{
		{sxx, sx, 0.0},
		{sx,  4.0, 0.0},
		{0.0, 0.0, 1.0},
	}
	sol, err := solve_3x3(m, [3]f64{sxy, sy, 0.0})
	if err != .None {
		st.kind = .G1_Parameter_Shift
		return st
	}
	a_fit, b_fit := sol[0], sol[1]
	st.affine_mult_a = a_fit
	max_res := 0.0
	for i := 0; i < 4; i += 1 {
		r := abs(pts_y[i] - (a_fit*pts_x[i] + b_fit))
		if r > max_res { max_res = r }
	}
	st.residual_norm = max_res
	if max_res > tol {
		st.kind = .G3_Bilinear_Interior
	} else if abs(a_fit - expected_a) > tol {
		st.kind = .G1_Parameter_Shift
	} else {
		st.kind = .G0_Coordinate_Shift
	}
	return st
}

// ============================================================================
// Schur-Complement Nuisance Conditioning:
//   I_eff = I_tt - I_tn * I_nn^-1 * I_nt   (scalar target + nuisance block <= 8)
// and Constellation coupling PD check: G_h - C^T G_s^-1 C > 0
// ============================================================================

schur_i_eff :: proc "contextless" (i_tt, i_tn, i_nn: f64) -> (f64, Dialectic_Error) {
	if i_nn <= 0.0 || !ar.f64_is_finite_bits(i_nn) || !ar.f64_is_finite_bits(i_tt) || !ar.f64_is_finite_bits(i_tn) {
		return 0.0, .Singular_System
	}
	return i_tt - (i_tn*i_tn)/i_nn, .None
}

// Checks symmetric positive definiteness of S = G_h - C^T G_s^-1 C via stack Jacobi eigenvalues.
schur_coupling_pd_check :: proc "contextless" (
	g_h: [MAX_GRAM_DIM][MAX_GRAM_DIM]f64,
	g_s: [MAX_GRAM_DIM][MAX_GRAM_DIM]f64,
	c_m: [MAX_GRAM_DIM][MAX_GRAM_DIM]f64,
	n:   int,
	tol: f64 = 1e-10,
) -> (pd_ok: bool, min_eig: f64) {
	// Invert symmetric PD g_s via eigendecomposition (stack, zero heap allocs).
	es := jacobi_sym_eigen(g_s, n)
	inv_gs: [MAX_GRAM_DIM][MAX_GRAM_DIM]f64
	for k := 0; k < n; k += 1 {
		if es.vals[k] <= tol { return false, 0.0 }
		inv_l := 1.0 / es.vals[k]
		for i := 0; i < n; i += 1 {
			for j := 0; j < n; j += 1 {
				inv_gs[i][j] += inv_l * es.vecs[i][k] * es.vecs[j][k]
			}
		}
	}
	// tmp = inv_gs * C, schur = G_h - C^T * tmp
	tmp: [MAX_GRAM_DIM][MAX_GRAM_DIM]f64
	for i := 0; i < n; i += 1 {
		for j := 0; j < n; j += 1 {
			s := 0.0
			for k := 0; k < n; k += 1 { s += inv_gs[i][k] * c_m[k][j] }
			tmp[i][j] = s
		}
	}
	schur: [MAX_GRAM_DIM][MAX_GRAM_DIM]f64
	for i := 0; i < n; i += 1 {
		for j := 0; j < n; j += 1 {
			s := 0.0
			for k := 0; k < n; k += 1 { s += c_m[k][i] * tmp[k][j] }
			schur[i][j] = g_h[i][j] - s
		}
	}
	esch := jacobi_sym_eigen(schur, n)
	min_eig = esch.vals[0]
	for i := 1; i < n; i += 1 {
		if esch.vals[i] < min_eig { min_eig = esch.vals[i] }
	}
	return min_eig > tol, min_eig
}

// ============================================================================
// O(d) Unsigned Coordinate Influence Scouting with Randomized-Mask
// Coupled-Flip Immunity (64-var noisy parity vs. paired correlated flips).
// ============================================================================

Scout_Report :: struct {
	top_idx:       u8,
	top_influence: f64,
	coupled_hits:  u32,
}

// Evaluates influence of each coordinate j via randomized Rademacher mask flips
// (detects paired coupled flips that cancel under single-variable fixed-base probes!).
unsigned_influence_scout :: proc "contextless" (
	d:         int,
	n_masks:   int,
	target_fn: proc "contextless" (mask: u64, ctx: rawptr) -> f64,
	ctx:       rawptr,
	seed_in:   u64,
) -> Scout_Report {
	s := seed_in
	next_r := proc "contextless" (st: ^u64) -> u64 {
		x := st^; x ~= x << 13; x ~= x >> 7; x ~= x << 17; st^ = x; return x
	}
	sum_abs: [MAX_SCOUT_DIM]f64
	for _ in 0 ..< n_masks {
		base_mask := next_r(&s)
		f0 := target_fn(base_mask, ctx)
		for j := 0; j < d; j += 1 {
			flipped := base_mask ~ (u64(1) << u64(j))
			fj := target_fn(flipped, ctx)
			sum_abs[j] += abs(fj - f0)
		}
	}
	rep := Scout_Report{}
	for j := 0; j < d; j += 1 {
		avg := sum_abs[j] / f64(max(n_masks, 1))
		if avg > rep.top_influence {
			rep.top_influence = avg
			rep.top_idx = u8(j)
		}
		if avg > 0.25 {
			rep.coupled_hits += 1
		}
	}
	return rep
}
