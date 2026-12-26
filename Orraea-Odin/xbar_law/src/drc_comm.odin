// What a law gives, what range it can give, whether a pipeline may be built, and whether its order matters.
package xbar_law

eval_law :: #force_inline proc "contextless" (a: Law_Atom, x0, x1: i64, ctx: u8) -> i64 {
	x := x0 if a.var_idx == 0 else x1
	switch a.grammar {
	case GRAM_C0_HALFSPACE:
		on := x < i64(a.lo) if a.flag == 1 else x >= i64(a.lo)
		return i64(a.m) * x + i64(a.b) if on else 0
	case GRAM_C1_INTERVAL:
		return i64(a.b) if x >= i64(a.lo) && x < i64(a.hi) else 0
	case GRAM_C2_PARITY:
		return i64(a.m) * x + i64(a.b) if parity_of(ctx & a.mask) == a.flag else 0
	case GRAM_C3_BILINEAR:
		return (i64(a.m) * x0 * x1) >> uint(a.flag & 63) if x0 >= i64(a.lo) else 0
	}
	return 0
}

// The next stage of a pipeline: the wire takes the place of the variable the law reads. C3 gets it as x0.
eval_stage :: #force_inline proc "contextless" (a: Law_Atom, wire, x0, x1: i64, ctx: u8) -> i64 {
	return eval_law(a, x0, wire, ctx) if stage_reads_x1(a) else eval_law(a, wire, x1, ctx)
}
stage_reads_x1 :: #force_inline proc "contextless" (a: Law_Atom) -> bool {return a.var_idx != 0 && a.grammar != GRAM_C3_BILINEAR}

eval_chain2 :: #force_inline proc "contextless" (f, g: Law_Atom, x0, x1: i64, ctx: u8) -> i64 {
	return eval_stage(g, eval_law(f, x0, x1, ctx), x0, x1, ctx)
}
eval_chain3 :: #force_inline proc "contextless" (f, g, h: Law_Atom, x0, x1: i64, ctx: u8) -> i64 {
	return eval_stage(h, eval_chain2(f, g, x0, x1, ctx), x0, x1, ctx)
}
eval_modulate :: #force_inline proc "contextless" (gate, body: Law_Atom, x0, x1: i64, ctx: u8) -> i64 {
	return eval_law(body, x0, x1, ctx) if eval_law(gate, x0, x1, ctx) != 0 else 0
}

eval_bnd :: #force_inline proc "contextless" (b: Sub_Bnd_Atom, x0, x1: i64) -> bool {
	switch b.grammar {
	case BND_B0_AXIS:
		return (x0 if b.p0 == 0 else x1) >= i64(b.theta)
	case BND_B1_OBLIQUE:
		return i64(b.p0) * x0 + i64(b.p1) * x1 >= i64(b.theta)
	case BND_B2_OUT_BAND:
		x := x0 if b.p0 == 0 else x1
		return x >= i64(b.theta) && x < i64(b.theta) + i64(b.p1)
	case BND_B5_OUT_CIRC:
		d0, d1 := x0 - i64(b.p0), x1 - i64(b.p1)
		return d0 * d0 + d1 * d1 <= i64(b.theta)
	}
	return false
}

// The smallest interval holding every value the law can give for x0 and x1 in the two ranges and any context.
law_output_interval :: proc "contextless" (a: Law_Atom, dom_x0, dom_x1: Interval_16) -> Interval_16 {
	d := dom_x0 if a.var_idx == 0 || a.grammar == GRAM_C3_BILINEAR else dom_x1
	if d.lo > d.hi {return {}}
	on := d // the part of the range where the law speaks
	always := true // whether it speaks on the whole range
	one, two: i64
	switch a.grammar {
	case GRAM_C0_HALFSPACE:
		if a.flag == 1 {on.hi = min(d.hi, i64(a.lo) - 1)} else {on.lo = max(d.lo, i64(a.lo))}
		one, two = i64(a.m) * on.lo + i64(a.b), i64(a.m) * on.hi + i64(a.b)
	case GRAM_C1_INTERVAL:
		on = {max(d.lo, i64(a.lo)), min(d.hi, i64(a.hi) - 1)}
		one, two = i64(a.b), i64(a.b)
	case GRAM_C2_PARITY:
		if a.mask == 0 && a.flag != 0 {return {}}
		always = a.mask == 0
		one, two = i64(a.m) * d.lo + i64(a.b), i64(a.m) * d.hi + i64(a.b)
	case GRAM_C3_BILINEAR:
		if dom_x1.lo > dom_x1.hi {return {}}
		on.lo = max(d.lo, i64(a.lo))
		if on.lo > on.hi {return {}}
		s := uint(a.flag & 63)
		m := i64(a.m)
		p, q := (m * on.lo * dom_x1.lo) >> s, (m * on.lo * dom_x1.hi) >> s
		r, t := (m * on.hi * dom_x1.lo) >> s, (m * on.hi * dom_x1.hi) >> s
		one, two = min(p, q, r, t), max(p, q, r, t)
	case:
		return {}
	}
	if on.lo > on.hi {return {}}
	out := Interval_16{min(one, two), max(one, two)}
	if !always || on != d {out = {min(out.lo, 0), max(out.hi, 0)}}
	return out
}

fits :: #force_inline proc "contextless" (r: Interval_16) -> bool {return r.lo <= r.hi && r.lo >= -SAFE_VAL_CEIL && r.hi <= SAFE_VAL_CEIL}

Drc_Result :: struct {
	status: Drc_Status,
	stages: int, // stages whose range was worked out
	range:  [3]Interval_16,
}

// Looks at the laws and the input ranges only, never at data. The first fault along the wire is the one reported.
drc_check :: proc "contextless" (laws: []Law_Atom, path: []int, dom_x0, dom_x1: Interval_16) -> (r: Drc_Result) {
	for a, i in path {
		for b in path[:i] {
			if a == b { 	// a law feeding itself, straight or through others, with no delay between
				r.status = .DRC_REFUSED_CYCLE
				return
			}
		}
	}
	if !fits(dom_x0) || !fits(dom_x1) {
		r.status = .DRC_REFUSED_OVERFLOW
		return
	}
	for id, i in path {
		a := laws[id]
		out: Interval_16
		if i == 0 {
			out = law_output_interval(a, dom_x0, dom_x1)
		} else if stage_reads_x1(a) {
			out = law_output_interval(a, dom_x0, r.range[i - 1])
		} else {
			out = law_output_interval(a, r.range[i - 1], dom_x1)
		}
		r.range[i] = out
		r.stages = i + 1
		if !fits(out) {
			r.status = .DRC_REFUSED_OVERFLOW
			return
		}
		if out == {} { 	// nothing but zero can ever leave this stage
			r.status = .DRC_REFUSED_DEAD_WIRE
			return
		}
	}
	return
}
drc_check_chain2 :: proc "contextless" (laws: []Law_Atom, f, g: int, dom_x0, dom_x1: Interval_16) -> Drc_Result {
	path := [2]int{f, g}
	return drc_check(laws, path[:], dom_x0, dom_x1)
}
drc_check_chain3 :: proc "contextless" (laws: []Law_Atom, f, g, h: int, dom_x0, dom_x1: Interval_16) -> Drc_Result {
	path := [3]int{f, g, h}
	return drc_check(laws, path[:], dom_x0, dom_x1)
}

// Runs a pipeline on one observation. ok is false once a wire leaves the safe range, before the next stage can overflow.
run_path :: proc "contextless" (path: []Law_Atom, x0, x1: i64, ctx: u8) -> (v: i64, ok: bool) {
	if abs64(x0) > SAFE_VAL_CEIL || abs64(x1) > SAFE_VAL_CEIL {return 0, false}
	for a, i in path {
		v = eval_law(a, x0, x1, ctx) if i == 0 else eval_stage(a, v, x0, x1, ctx)
		if abs64(v) > SAFE_VAL_CEIL {return 0, false}
	}
	return v, true
}

// Sum of |G(F(x)) - F(G(x))| over the observations. Zero means the order does not matter on them.
commutator_defect :: proc "contextless" (f, g: Law_Atom, xs0, xs1: []i32, ctxs: []u8) -> (defect: i64, ok: bool) {
	fg, gf := [2]Law_Atom{f, g}, [2]Law_Atom{g, f}
	for i in 0 ..< len(xs0) {
		p := run_path(fg[:], i64(xs0[i]), i64(xs1[i]), ctxs[i]) or_return
		q := run_path(gf[:], i64(xs0[i]), i64(xs1[i]), ctxs[i]) or_return
		defect += abs64(p - q)
	}
	return defect, true
}

PERM3 := [6][3]int{{0, 1, 2}, {0, 2, 1}, {1, 0, 2}, {1, 2, 0}, {2, 0, 1}, {2, 1, 0}}

Perm3_Audit :: struct {
	max_defect: i64,
	defect:     [6]i64, // against the given order, PERM3[0]
	tag:        [6]u8, // TRUE: the same values as the given order. FALSE: other values. UNKNOWN: left the safe range.
	ok:         bool, // every order stayed in the safe range
}

perm3_commutator_audit :: proc "contextless" (f, g, h: Law_Atom, xs0, xs1: []i32, ctxs: []u8) -> (r: Perm3_Audit) {
	given := [3]Law_Atom{f, g, h}
	r.ok = true
	for perm, k in PERM3 {
		path := [3]Law_Atom{given[perm[0]], given[perm[1]], given[perm[2]]}
		for i in 0 ..< len(xs0) {
			p, p_ok := run_path(given[:], i64(xs0[i]), i64(xs1[i]), ctxs[i])
			q, q_ok := run_path(path[:], i64(xs0[i]), i64(xs1[i]), ctxs[i])
			if !p_ok || !q_ok {
				r.ok = false
				r.defect[k] = 0
				r.tag[k] = BELNAP_UNKNOWN
				break
			}
			r.defect[k] += abs64(p - q)
			r.tag[k] = BELNAP_TRUE if r.defect[k] == 0 else BELNAP_FALSE
		}
		r.max_defect = max(r.max_defect, r.defect[k])
	}
	return
}

Interference :: struct {
	abs_sum:             i64,
	net_sum:             i64,
	overlap:             int, // observations where both laws speak
	downgrade_to_switch: bool,
}

// Where both laws speak: how much they say, and how much is left once they are added.
additive_interference_audit :: proc "contextless" (f_vals, g_vals: []i32) -> (r: Interference) {
	for f, i in f_vals {
		g := g_vals[i]
		if f == 0 || g == 0 {continue}
		r.overlap += 1
		r.abs_sum += abs64(i64(f)) + abs64(i64(g))
		r.net_sum += abs64(i64(f) + i64(g))
	}
	r.downgrade_to_switch = r.abs_sum > (r.net_sum << 1) && r.abs_sum > 0
	return
}

drc_receipt :: proc "contextless" (l: ^Ledger, r: Drc_Result, kind: Comp_Kind) -> Xbar_Law_Receipt_64 {
	last := r.range[max(r.stages - 1, 0)]
	return seal(l, {
		result_u64 = u64(last.hi), aux_u64 = u64(last.lo), comp_kind_u8 = kind, drc_status_u8 = r.status, cost_u8 = COST_OF[kind],
		organ = .INTERVAL_DRC, status = .OK_EXACT if r.status == .DRC_OK else .REFUSED_DRC, ops_u32 = u32(r.stages),
	})
}
commutator_receipt :: proc "contextless" (l: ^Ledger, defect: i64, ok: bool, orders, n: int) -> Xbar_Law_Receipt_64 {
	return seal(l, {
		result_u64 = u64(orders), aux_u64 = u64(defect), organ = .COMMUTATOR, status = .OK_EXACT if ok else .REFUSED_DRC,
		drc_status_u8 = .DRC_OK if ok else .DRC_REFUSED_OVERFLOW, flags_u16 = FLAG_SPIDER_SAFE if ok && defect == 0 else 0, ops_u32 = u32(orders * n),
	})
}
interference_receipt :: proc "contextless" (l: ^Ledger, r: Interference, n: int) -> Xbar_Law_Receipt_64 {
	down := r.downgrade_to_switch
	return seal(l, {
		result_u64 = u64(r.abs_sum), aux_u64 = u64(r.net_sum), delta_l1_i64 = r.abs_sum - r.net_sum, organ = .INTERFERENCE,
		status = .OK_DOWNGRADED if down else .OK_EXACT, drc_status_u8 = .DRC_DOWNGRADE_SWITCH if down else .DRC_OK, flags_u16 = FLAG_DOWNGRADE if down else 0, ops_u32 = u32(n),
	})
}
