package pantheon_copywheel_a002

// ============================================================================
// PANTHEON-COPYWHEEL-a002: Genuine Blind End-to-End Acquisition Arms
//   CW-01: Dense finite differences (degree <= 2)
//   CW-03: Naive per-coordinate shift + cached V^{-1}
//   CW-11: Component-resolved hierarchical group interrogation (d_j(S) vector)
//   CW-12: Complementary degree conservation (d_j(R) = d_j(P) - d_j(L))
//   CW-13: Collision-resistant dual-path randomized exponent wrapper
// Zero floats, zero do, zero hidden truth access.
// ============================================================================

import "core:time"

// Query a geometric sequence s_t = eval(x(t)) with optional coordinate subset [lo, hi) scaled by g.
// Note: caches base_pow[t][i] = ws[i]^t to eliminate redundant exponentiation!
cw2_query_group :: proc "contextless" (
	teacher  : ^Cw2_Teacher,
	ws       : []u64,
	n_dim    : int,
	L        : int,
	lo       : int,
	hi       : int,
	g        : u64,
	p        : u64,
	x_buf    : []u64,
	s_out    : []u64,
	bill     : ^Cw2_Bill,
	base_pow : []u64, // row-major L x n_dim
) {
	for t in 0 ..< L {
		row := t * n_dim
		for i in 0 ..< n_dim {
			x_buf[i] = base_pow[row + i]
		}
		for i in lo ..< hi {
			x_buf[i] = fp_mul(x_buf[i], g, p)
			bill.coord_writes += 1
			bill.arith_ops += 1
		}
		s_out[t] = cw2_teacher_eval(teacher, x_buf, bill)
	}
}

// Compute component-resolved degree vector d_j(S) for j in 0..L-1 by applying cached V^{-1}
cw2_group_degree_vec :: proc "contextless" (
	teacher  : ^Cw2_Teacher,
	ws       : []u64,
	n_dim    : int,
	vi       : ^Cw2_Vander_Inv,
	c_base   : []u64,
	c_inv    : []u64,
	lo       : int,
	hi       : int,
	g        : u64,
	p        : u64,
	max_deg  : int,
	x_buf    : []u64,
	base_pow : []u64,
	d_out    : []int,
	bill     : ^Cw2_Bill,
) -> (ok: bool) {
	L := vi.L
	s_buf: [MAX_TERMS]u64
	c_shift: [MAX_TERMS]u64
	cw2_query_group(teacher, ws, n_dim, L, lo, hi, g, p, x_buf, s_buf[:L], bill, base_pow)
	v_ops: u64 = 0
	cw2_vander_apply(vi, s_buf[:L], c_shift[:L], &v_ops)
	bill.vander_apply_ops += v_ops
	bill.arith_ops += v_ops
	for j in 0 ..< L {
		if c_base[j] == 0 {
			return false
		}
		ratio := fp_mul(c_shift[j], c_inv[j], p)
		bill.arith_ops += 1
		deg_val, dok := cw2_dlog_small(ratio, g, p, max_deg)
		if !dok {
			return false
		}
		d_out[j] = deg_val
	}
	return true
}

// Recursive CW-11 (both children queried) OR CW-12 (complementary degree conservation: query L only, R = P - L!)
cw2_hier_recurse :: proc "contextless" (
	teacher      : ^Cw2_Teacher,
	ws           : []u64,
	n_dim        : int,
	vi           : ^Cw2_Vander_Inv,
	c_base       : []u64,
	c_inv        : []u64,
	lo           : int,
	hi           : int,
	d_parent     : []int, // length L
	g            : u64,
	p            : u64,
	max_deg      : int,
	budget       : u64,
	conservation : bool,  // false = CW-11, true = CW-12
	x_buf        : []u64,
	base_pow     : []u64,
	terms_out    : []Cw2_Term,
	bill         : ^Cw2_Bill,
) -> (ok: bool, budget_hit: bool) {
	L := vi.L
	// Prune if every component has degree 0 in [lo, hi)
	any_nz := false
	for j in 0 ..< L {
		if d_parent[j] != 0 {
			any_nz = true
			break
		}
	}
	if !any_nz {
		return true, false
	}
	if hi - lo == 1 {
		for j in 0 ..< L {
			for _ in 0 ..< d_parent[j] {
				if terms_out[j].deg >= MAX_EXP_DEG {
					return false, false
				}
				terms_out[j].vars[terms_out[j].deg] = u16(lo)
				terms_out[j].deg += 1
			}
		}
		return true, false
	}
	if bill.teacher_calls + u64(L) > budget {
		return false, true
	}
	mid := (lo + hi) >> 1
	d_left: [MAX_TERMS]int
	ok_l := cw2_group_degree_vec(teacher, ws, n_dim, vi, c_base, c_inv, lo, mid, g, p, max_deg, x_buf, base_pow, d_left[:L], bill)
	if !ok_l {
		return false, false
	}
	d_right: [MAX_TERMS]int
	if conservation {
		// CW-12: Complementary degree conservation — ZERO teacher calls for right child!
		for j in 0 ..< L {
			dr := d_parent[j] - d_left[j]
			if dr < 0 || dr > max_deg {
				return false, false // conservation violation => collision / corruption!
			}
			d_right[j] = dr
		}
	} else {
		if bill.teacher_calls + u64(L) > budget {
			return false, true
		}
		ok_r := cw2_group_degree_vec(teacher, ws, n_dim, vi, c_base, c_inv, mid, hi, g, p, max_deg, x_buf, base_pow, d_right[:L], bill)
		if !ok_r {
			return false, false
		}
		// Consistency check: d_left + d_right must equal d_parent!
		for j in 0 ..< L {
			if d_left[j] + d_right[j] != d_parent[j] {
				return false, false
			}
		}
	}
	ok1, bh1 := cw2_hier_recurse(teacher, ws, n_dim, vi, c_base, c_inv, lo, mid, d_left[:L], g, p, max_deg, budget, conservation, x_buf, base_pow, terms_out, bill)
	if !ok1 {
		return false, bh1
	}
	ok2, bh2 := cw2_hier_recurse(teacher, ws, n_dim, vi, c_base, c_inv, mid, hi, d_right[:L], g, p, max_deg, budget, conservation, x_buf, base_pow, terms_out, bill)
	if !ok2 {
		return false, bh2
	}
	return true, false
}

// Independent randomized dense audit against the live blind teacher
cw2_audit_model :: proc "contextless" (
	teacher : ^Cw2_Teacher,
	m       : ^Cw2_Poly_Model,
	probes  : int,
	rng     : ^Cw2_Rng,
	x_buf   : []u64,
	bill    : ^Cw2_Bill,
) -> bool {
	for _ in 0 ..< probes {
		for i in 0 ..< m.n_dim {
			x_buf[i] = cw2_rng_range(rng, m.p)
		}
		yt := cw2_teacher_eval(teacher, x_buf, bill)
		bill.audit_calls += 1
		ym := cw2_model_eval(m, x_buf)
		if yt != ym {
			return false
		}
	}
	return true
}

// Common spectral acquisition core supporting mode:
//   0 = CW-03 (naive per-coordinate shift)
//   1 = CW-11 (component-resolved hierarchical, both children queried)
//   2 = CW-12 (component-resolved hierarchical + complementary degree conservation)
cw2_acquire_spectral :: proc(
	teacher      : ^Cw2_Teacher,
	n_dim        : int,
	p            : u64,
	g            : u64,
	max_deg      : int,
	seq_len      : int,
	budget       : u64,
	audit_probes : int,
	mode         : int,
	path_seed    : u64,
	bill         : ^Cw2_Bill,
) -> Cw2_Poly_Model {
	t0 := time.tick_now()
	defer {
		bill.elapsed_ns += u64(time.duration_nanoseconds(time.tick_since(t0)))
	}
	model := Cw2_Poly_Model{p = p, n_dim = n_dim, verdict = .Refused_Out_Of_Family}
	if u64(seq_len) > budget {
		model.verdict = .Refused_Budget
		return model
	}

	rng := cw2_rng_init(path_seed)
	ws := make([]u64, n_dim)
	x_buf := make([]u64, n_dim)
	base_pow := make([]u64, max(seq_len, 1) * n_dim)
	defer delete(ws)
	defer delete(x_buf)
	defer delete(base_pow)

	// Random non-zero exponents in [1, p-2] for spectral path independence
	for i in 0 ..< n_dim {
		e_i := 1 + cw2_rng_range(&rng, p - 2)
		ws[i] = fp_pow(g, e_i, p)
	}
	// Precompute base_pow[t][i] = ws[i]^t
	for i in 0 ..< n_dim {
		base_pow[i] = 1
	}
	for t in 1 ..< seq_len {
		prev := (t - 1) * n_dim
		cur := t * n_dim
		for i in 0 ..< n_dim {
			base_pow[cur + i] = fp_mul(base_pow[prev + i], ws[i], p)
			bill.arith_ops += 1
		}
	}

	// Collect base geometric observation sequence s_0 .. s_{seq_len-1}
	s_base: [MAX_POLY_DEG]u64
	for t in 0 ..< seq_len {
		row := t * n_dim
		for i in 0 ..< n_dim {
			x_buf[i] = base_pow[row + i]
		}
		s_base[t] = cw2_teacher_eval(teacher, x_buf, bill)
	}

	// Berlekamp-Massey
	c_poly: [MAX_POLY_DEG + 1]u64
	L := cw2_bm_fp(s_base[:seq_len], p, c_poly[:], &bill.arith_ops)
	if L == 0 {
		// Verify truly zero polynomial with audit probes!
		model.len = 0
		model.verdict = .Exact_Recovered
		if !cw2_audit_model(teacher, &model, audit_probes, &rng, x_buf, bill) {
			model.verdict = .Corrupted_Detected
		}
		return model
	}
	if 2 * L >= seq_len - 1 {
		model.verdict = .Refused_Out_Of_Family
		return model
	}

	// Cantor-Zassenhaus root splitting on reversed connection polynomial
	char_poly: Cw2_Poly
	char_poly.len = L + 1
	for i in 0 ..= L {
		char_poly.c[i] = c_poly[L - i]
	}
	poly_trim(&char_poly)
	roots: [MAX_TERMS]u64
	rcnt, rok := cz_split_roots(char_poly, p, &rng, roots[:], &bill.arith_ops, &bill.split_ops)
	if !rok || rcnt != L {
		model.verdict = .Collision_Detected
		return model
	}
	// Check root distinctness
	for i in 0 ..< L {
		for j := i + 1; j < L; j += 1 {
			if roots[i] == roots[j] {
				model.verdict = .Collision_Detected
				return model
			}
		}
	}

	// Invert Vandermonde matrix ONCE and cache!
	vi: Cw2_Vander_Inv
	inv_ops: u64 = 0
	if !cw2_invert_vandermonde(roots[:L], p, &vi, &inv_ops) {
		model.verdict = .Collision_Detected
		return model
	}
	bill.vander_inv_ops += inv_ops
	bill.arith_ops += inv_ops

	c_base: [MAX_TERMS]u64
	c_inv: [MAX_TERMS]u64
	v_ops: u64 = 0
	cw2_vander_apply(&vi, s_base[:L], c_base[:L], &v_ops)
	bill.vander_apply_ops += v_ops
	bill.arith_ops += v_ops
	for j in 0 ..< L {
		if c_base[j] == 0 {
			model.verdict = .Collision_Detected
			return model
		}
		c_inv[j] = fp_inv(c_base[j], p)
		model.terms[j].coeff = c_base[j]
		model.terms[j].deg = 0
	}

	if mode == 0 {
		// CW-03: naive per-coordinate shift
		for j in 0 ..< n_dim {
			if bill.teacher_calls + u64(L) > budget {
				model.verdict = .Refused_Budget
				return model
			}
			d_col: [MAX_TERMS]int
			if !cw2_group_degree_vec(teacher, ws, n_dim, &vi, c_base[:L], c_inv[:L], j, j + 1, g, p, max_deg, x_buf, base_pow, d_col[:L], bill) {
				model.verdict = .Collision_Detected
				return model
			}
			for m in 0 ..< L {
				for _ in 0 ..< d_col[m] {
					if model.terms[m].deg >= MAX_EXP_DEG {
						model.verdict = .Refused_Out_Of_Family
						return model
					}
					model.terms[m].vars[model.terms[m].deg] = u16(j)
					model.terms[m].deg += 1
				}
			}
		}
	} else {
		// CW-11 (conservation=false) or CW-12 (conservation=true)
		// First query root group [0, n_dim) to obtain total degree vector d_root[j]
		if bill.teacher_calls + u64(L) > budget {
			model.verdict = .Refused_Budget
			return model
		}
		d_root: [MAX_TERMS]int
		if !cw2_group_degree_vec(teacher, ws, n_dim, &vi, c_base[:L], c_inv[:L], 0, n_dim, g, p, max_deg, x_buf, base_pow, d_root[:L], bill) {
			model.verdict = .Collision_Detected
			return model
		}
		conservation := (mode == 2)
		ok_h, bh := cw2_hier_recurse(teacher, ws, n_dim, &vi, c_base[:L], c_inv[:L], 0, n_dim, d_root[:L], g, p, max_deg, budget, conservation, x_buf, base_pow, model.terms[:L], bill)
		if !ok_h {
			model.verdict = .Refused_Budget if bh else .Collision_Detected
			return model
		}
	}

	model.len = cw2_terms_normalize(model.terms[:L], p)
	model.verdict = .Exact_Recovered
	if audit_probes > 0 {
		if !cw2_audit_model(teacher, &model, audit_probes, &rng, x_buf, bill) {
			model.verdict = .Corrupted_Detected
		}
	}
	return model
}

// CW-13: Collision-resistant multi-path wrapper around CW-12
cw2_acquire_cw13 :: proc(
	teacher      : ^Cw2_Teacher,
	n_dim        : int,
	p            : u64,
	g            : u64,
	max_deg      : int,
	seq_len      : int,
	budget       : u64,
	audit_probes : int,
	max_paths    : int,
	base_seed    : u64,
	bill         : ^Cw2_Bill,
) -> Cw2_Poly_Model {
	last := Cw2_Poly_Model{p = p, n_dim = n_dim, verdict = .Ambiguous}
	for path in 0 ..< max_paths {
		if path > 0 {
			bill.retries += 1
		}
		m := cw2_acquire_spectral(
			teacher, n_dim, p, g, max_deg, seq_len, budget, audit_probes, 2,
			base_seed + u64(path) * 0x9E37_79B9_7F4A_7C15, bill,
		)
		if m.verdict == .Exact_Recovered {
			return m
		}
		last = m
		if m.verdict == .Refused_Budget || m.verdict == .Refused_Out_Of_Family {
			return m
		}
	}
	if last.verdict == .Collision_Detected {
		last.verdict = .Ambiguous
	}
	return last
}

// CW-01: Genuine executed dense finite-difference reconstruction for degree <= 2 (square-free + const + affine)
cw2_acquire_cw01_dense :: proc(
	teacher : ^Cw2_Teacher,
	n_dim   : int,
	p       : u64,
	budget  : u64,
	bill    : ^Cw2_Bill,
) -> Cw2_Poly_Model {
	t0 := time.tick_now()
	defer {
		bill.elapsed_ns += u64(time.duration_nanoseconds(time.tick_since(t0)))
	}
	model := Cw2_Poly_Model{p = p, n_dim = n_dim, verdict = .Refused_Budget}
	need := u64(1 + n_dim + (n_dim * (n_dim - 1)) / 2)
	if need > budget {
		return model
	}
	x_buf := make([]u64, n_dim)
	lin := make([]u64, n_dim)
	defer delete(x_buf)
	defer delete(lin)

	c0 := cw2_teacher_eval(teacher, x_buf, bill)
	tlen := 0
	if c0 != 0 && tlen < MAX_TERMS {
		model.terms[tlen] = Cw2_Term{deg = 0, coeff = c0}
		tlen += 1
	}
	for i in 0 ..< n_dim {
		x_buf[i] = 1
		yi := cw2_teacher_eval(teacher, x_buf, bill)
		x_buf[i] = 0
		li := fp_sub(yi, c0, p)
		lin[i] = li
		bill.arith_ops += 1
		if li != 0 && tlen < MAX_TERMS {
			tm := Cw2_Term{deg = 1, coeff = li}
			tm.vars[0] = u16(i)
			model.terms[tlen] = tm
			tlen += 1
		}
	}
	for i in 0 ..< n_dim {
		x_buf[i] = 1
		for j := i + 1; j < n_dim; j += 1 {
			x_buf[j] = 1
			yij := cw2_teacher_eval(teacher, x_buf, bill)
			x_buf[j] = 0
			qij := fp_sub(fp_sub(fp_sub(yij, c0, p), lin[i], p), lin[j], p)
			bill.arith_ops += 3
			if qij != 0 && tlen < MAX_TERMS {
				tm := Cw2_Term{deg = 2, coeff = qij}
				tm.vars[0] = u16(i)
				tm.vars[1] = u16(j)
				model.terms[tlen] = tm
				tlen += 1
			}
		}
		x_buf[i] = 0
	}
	model.len = cw2_terms_normalize(model.terms[:tlen], p)
	model.verdict = .Exact_Recovered
	return model
}
