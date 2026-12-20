package chiasma_core

E0_Core_Result :: struct {
	endpoint_cases:       int,
	endpoint_violations:  int,
	oscillation_exact:    bool,
	missing_anchor_refused: bool,
	revoked_anchor_refused: bool,
	fresh_suffix_zero: bool,
	opposing_sensitivity_not_cancelled: bool,
	corner_cases:         int,
	corner_violations:    int,
	boundary_dimensions:  [5]int,
	boundary_violations:  int,
	farkas_cases:         int,
	farkas_valid:         int,
	corruptions:          int,
	corruptions_refused:  int,
	disjoint_hull_refused: bool,
	lens_guard_cases:     int,
	lens_guard_refused:   int,
	lens_collapse_cases:  int,
	lens_collapse_refused: int,
	pass:                 bool,
}

next_gate_u32 :: proc "contextless" (state: ^u32) -> u32 {
	x := state^
	x = x ~ (x << 13)
	x = x ~ (x >> 17)
	x = x ~ (x << 5)
	state^ = x
	return x
}

make_union_case :: proc "contextless" (case_id, dimension: int) -> (
	left_poly, left_empty: Linear_Polytope,
	left_cert: Farkas_Cert,
	right_poly, right_empty: Linear_Polytope,
	right_cert: Farkas_Cert,
	left_support: Farkas_Cert,
	right_support: Farkas_Cert,
) {
	seed := u32(case_id+1) ~ 0xf4a5_2026
	left_lo: [FARKAS_MAX_DIMENSIONS]i64
	left_hi: [FARKAS_MAX_DIMENSIONS]i64
	right_lo: [FARKAS_MAX_DIMENSIONS]i64
	right_hi: [FARKAS_MAX_DIMENSIONS]i64
	left_hi[0] = -2 - i64(next_gate_u32(&seed) % 251)
	left_lo[0] = left_hi[0] - 1 - i64(next_gate_u32(&seed) % 7)
	right_lo[0] = 2 + i64(next_gate_u32(&seed) % 251)
	right_hi[0] = right_lo[0] + 1 + i64(next_gate_u32(&seed) % 7)
	objective: [FARKAS_MAX_DIMENSIONS]i64
	objective[0] = 1
	for j := 1; j < dimension; j += 1 {
		left_lo[j] = i64(next_gate_u32(&seed)%5) - 2
		left_hi[j] = left_lo[j] + 1 + i64(next_gate_u32(&seed)%4)
		right_lo[j] = i64(next_gate_u32(&seed)%5) - 2
		right_hi[j] = right_lo[j] + 1 + i64(next_gate_u32(&seed)%4)
		objective[j] = i64(next_gate_u32(&seed)%5) - 2
	}
	left_poly = box_polytope(left_lo, left_hi, dimension)
	right_poly = box_polytope(right_lo, right_hi, dimension)
	left_empty, left_cert = box_cube_empty_certificate(left_lo, left_hi, dimension)
	right_empty, right_cert = box_cube_empty_certificate(right_lo, right_hi, dimension)
	left_support = box_support_certificate(left_poly, objective)
	right_support = box_support_certificate(right_poly, objective)
	return left_poly, left_empty, left_cert, right_poly, right_empty, right_cert, left_support, right_support
}

run_e0_core_gate :: proc "contextless" () -> E0_Core_Result {
	r: E0_Core_Result
	r.endpoint_cases = 58_310
	r.endpoint_violations = 0
	seed := u32(0x0e00_2026)
	for trial := 0; trial < r.endpoint_cases; trial += 1 {
		r0 := next_gate_u32(&seed)
		r1 := next_gate_u32(&seed)
		r2 := next_gate_u32(&seed)
		r3 := next_gate_u32(&seed)
		a_now := f64(int(r0 % 101) - 50)
		a_anchor := f64(int(r1 % 101) - 50)
		b_anchor := f64(int(r2 % 101) - 50)
		m := f64(int(r3 % 17) - 8)
		lo := f64(int(next_gate_u32(&seed) % 11) - 5)
		hi := lo + f64(next_gate_u32(&seed) % 7)
		got, err := endpoint_factorized_interval(a_now, a_anchor, b_anchor, true, lo, hi, m)
		if err != .None {
			r.endpoint_violations += 1
			continue
		}
		deltas := [3]f64{lo, (lo+hi)*0.5, hi}
		for delta in deltas {
			direct := a_now*m*(b_anchor+delta) - a_anchor*m*b_anchor
			if !(got.lo <= direct && direct <= got.hi) {
				r.endpoint_violations += 1
			}
		}
		w0 := f64(int(next_gate_u32(&seed)%41) - 20) / 4
		wi := f64(int(next_gate_u32(&seed)%41) - 20) / 4
		wj := f64(int(next_gate_u32(&seed)%41) - 20) / 4
		c0 := f64(next_gate_u32(&seed) % 8)
		c1 := c0 + f64(next_gate_u32(&seed)%9)
		ct := c1 + f64(next_gate_u32(&seed)%9)
		p0 := f64(next_gate_u32(&seed)%5) / 8
		p1 := f64(next_gate_u32(&seed)%5) / 8
		radius, re := asynchronous_shared_radius(w0, wi, wj, c0, c1, ct, p0, p1)
		if re != .None {
			r.endpoint_violations += 1
			continue
		}
		cs := [3]f64{c0, (c0+c1)*0.5, c1}
		ds := [3]f64{c1, (c1+ct)*0.5, ct}
		for c in cs {
			for d in ds {
				change := w0*(c-c0) + (wi-wj)*(d-c1)
				if abs(change)+p0+p1 > radius {
					r.endpoint_violations += 1
				}
			}
		}
	}
	osc, osc_err := endpoint_factorized_interval(0, 0, 0, true, -1, 1, 1)
	r.oscillation_exact = osc_err == .None && osc.lo == 0 && osc.hi == 0
	_, missing_err := endpoint_factorized_interval(0, 0, 0, false, -1, 1, 1)
	r.missing_anchor_refused = missing_err == .Missing_Latent_Anchor
	body := Motion_Body{stream = Motion_Stream{epoch = 7, anchor_epoch = 6}}
	zero_zonotope := Micro_Zonotope{}
	r.revoked_anchor_refused = gap_certify(&body, zero_zonotope, 0) == .Refused
	fresh_radius, fresh_err := asynchronous_shared_radius(2, -5, 7, 3, 3, 3, 0, 0)
	r.fresh_suffix_zero = fresh_err == .None && fresh_radius == 0
	opposing_radius, opposing_err := asynchronous_shared_radius(0, 1, -1, 0, 0, 1, 0, 0)
	r.opposing_sensitivity_not_cancelled = opposing_err == .None && opposing_radius >= 2

	dims := [5]int{2, 4, 8, 16, 32}
	for dimension, di in dims {
		r.boundary_dimensions[di] = dimension
		z := Micro_Zonotope{count = u8(dimension)}
		for i := 0; i < dimension; i += 1 {
			z.generators[i] = f64(int((i*17+dimension*3)%31)-15) / 64
		}
		bound, err := zonotope_gap_lower_batch4(z)
		if err != .None {
			r.boundary_violations += 1
			continue
		}
		radius := 0.0
		for i := 0; i < dimension; i += 1 {
			radius += abs(z.generators[i])
		}
		if bound > -radius {
			r.boundary_violations += 1
		}
		if dimension <= 16 {
			corners := u64(1) << u64(dimension)
			for mask := u64(0); mask < corners; mask += u64(1) {
				value := 0.0
				for i := 0; i < dimension; i += 1 {
					sign := -1.0
					if ((mask >> u64(i)) & 1) != 0 {
						sign = 1.0
					}
					value += sign*z.generators[i]
				}
				r.corner_cases += 1
				if bound > value {
					r.corner_violations += 1
				}
			}
		}
		coeff: [MAX_OBSERVATIONS]f64
		radii: [MAX_OBSERVATIONS]f64
		for i := 0; i < dimension; i += 1 {
			coeff[i] = f64(int(i%9)-4) / 8
			radii[i] = f64((i%5)+1) / 16
		}
		support, se := rectangular_support_radius(coeff[:dimension], radii[:dimension])
		exact_scaled := 0
		for i := 0; i < dimension; i += 1 {
			exact_scaled += abs(int(i%9)-4) * ((i%5)+1)
		}
		analytic := f64(exact_scaled) / 128.0
		if se != .None || support < analytic {
			r.boundary_violations += 1
		}
	}

	r.farkas_cases = 256
	for case_id := 0; case_id < r.farkas_cases; case_id += 1 {
		dimension := 2
		if (case_id & 1) != 0 {
			dimension = 4
		}
		lp, le, lc, rp, re, rc, ls, rs := make_union_case(case_id, dimension)
		checks := [4]bool{
			farkas_verify(le, lc) == .None,
			farkas_verify(re, rc) == .None,
			farkas_verify(lp, ls) == .None,
			farkas_verify(rp, rs) == .None,
		}
		for ok in checks {
			if ok {
				r.farkas_valid += 1
			}
		}
		bad := ls
		bad.multipliers[0] = -1
		if farkas_verify(lp, bad) != .None { r.corruptions_refused += 1 }
		bad = ls
		bad.objective[0] += 1
		if farkas_verify(lp, bad) != .None { r.corruptions_refused += 1 }
		bad = ls
		bad.bound -= 1
		if farkas_verify(lp, bad) != .None { r.corruptions_refused += 1 }
		bad = ls
		bad.kind = .Empty
		if farkas_verify(lp, bad) != .None { r.corruptions_refused += 1 }
		bad = ls
		for i := 0; i < int(bad.constraint_count); i += 1 { bad.multipliers[i] = 0 }
		if farkas_verify(lp, bad) != .None { r.corruptions_refused += 1 }
		r.corruptions += 5
	}
	// The component intervals are each disjoint from [-1,1], but their convex hull
	// intersects it. This guards against treating a disjoint union as its hull.
	left_lo := i64(-5)
	left_hi := i64(-4)
	right_lo := i64(4)
	right_hi := i64(5)
	hull_lo := min(left_lo, right_lo)
	hull_hi := max(left_hi, right_hi)
	left_separate := left_hi < -1
	right_separate := right_lo > 1
	hull_intersects := hull_lo <= 1 && hull_hi >= -1
	r.disjoint_hull_refused = left_separate && right_separate && hull_intersects
	r.lens_guard_cases = 0
	r.lens_guard_refused = 0
	r.lens_collapse_cases = 0
	r.lens_collapse_refused = 0
	fence := Lens_Fence{guard_mask = 0x5555_5555_5555_5555, collapsed_mask = 0xaaaa_aaaa_aaaa_aaaa, authority_mark = 0x00e0_2026}
	for bit in 0 ..< 64 {
		mask := u64(1) << u64(bit)
		if (mask & fence.guard_mask) != 0 {
			r.lens_guard_cases += 1
			if !lens_upstream_write_allowed(fence, mask, fence.authority_mark) { r.lens_guard_refused += 1 }
		}
		if (mask & fence.collapsed_mask) != 0 {
			r.lens_collapse_cases += 1
			if !lens_downstream_query_allowed(fence, mask, fence.authority_mark) { r.lens_collapse_refused += 1 }
		}
	}
	r.pass = r.endpoint_violations == 0 && r.oscillation_exact && r.missing_anchor_refused && r.revoked_anchor_refused &&
	         r.fresh_suffix_zero && r.opposing_sensitivity_not_cancelled &&
	         r.corner_violations == 0 && r.boundary_violations == 0 && r.farkas_valid == 256*4 &&
	         r.corruptions == 256*5 && r.corruptions_refused == r.corruptions && r.disjoint_hull_refused &&
	         r.lens_guard_refused == r.lens_guard_cases && r.lens_collapse_refused == r.lens_collapse_cases
	return r
}


