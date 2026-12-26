// One bank of laws worked out once, then the cheapest composition of them for each consumer of it.
// Observations come in two halves: A chooses among compositions, B alone decides whether the chosen one is let in.
package xbar_law

// Takes the median out of every value of x0, of x1 and of the context. Leftovers have a shape when, along one of the
// three, this removes a quarter of them and the removal is spread over the equivalent of eight values or more. Noise in
// four contexts and rare spikes are too concentrated. So is a law that speaks on few values: false is not "no law".
residual_has_shape_a004 :: proc "contextless" (e, xs0, xs1: []i32, ctxs: []u8) -> bool {
	n := len(e)
	if n == 0 || n > MAX_N || len(xs0) != n || len(xs1) != n || len(ctxs) != n {return false}
	tot_l1 := i64(0)
	for v in e {tot_l1 += abs64(i64(v))}
	pts: [MAX_N]Keyed
	for axis in 0 ..< 3 {
		for i in 0 ..< n {
			key := i64(ctxs[i])
			if axis == 0 {key = i64(xs0[i])} else if axis == 1 {key = i64(xs1[i])}
			pts[i] = {key, i64(e[i])}
		}
		sort_keyed(pts[:n])
		sum_s, sum_sq := i64(0), i128(0)
		for from := 0; from < n; {
			to := from
			for to < n && pts[to].key == pts[from].key {to += 1}
			median := pts[from + ((to - from) >> 1)].value
			s := i64(0)
			for p in pts[from:to] {s += abs64(p.value) - abs64(p.value - median)}
			sum_s += s
			sum_sq += i128(s) * i128(s)
			from = to
		}
		if sum_s > 0 && (sum_s << 2) >= tot_l1 && i128(sum_s) * i128(sum_s) >= (sum_sq << 3) {return true}
	}
	return false
}

l1_on :: proc "contextless" (preds, y: []i32, idx: []int) -> (sum: i64) {
	for i in idx {sum += diff32(y[i], preds[i])}
	return
}

// Whether predictions earn their place on observations that did not choose them, against predicting nothing.
holdout_verify_preds :: proc "contextless" (preds, y: []i32, idx_B: []int) -> (ok: bool, err_B: i64) {
	y_l1, p_l1, dmg, agree, disagree, n_act: i64
	for i in idx_B {
		p, v := preds[i], y[i]
		left, had := diff32(v, p), abs64(i64(v))
		err_B += left
		y_l1 += had
		if p == 0 {continue}
		n_act += 1
		p_l1 += abs64(i64(p))
		dmg += max(left - had, 0)
		if v != 0 {
			if (v > 0) == (p > 0) {agree += 1} else {disagree += 1}
		}
	}
	d1, d_sign := y_l1 - err_B, agree - disagree
	pure_tail := n_act >= 10 && disagree == 0 && dmg == 0 && d1 == p_l1
	four_sigma := n_act >= 8 && d_sign > 0 && d_sign * d_sign >= (n_act << 4)
	return (four_sigma || pure_tail) && (d1 << 2) >= p_l1 && d1 > (dmg << 1), err_B
}

// Whether dearer predictions may replace cheaper ones: judged only where the two differ, mostly by counting wins.
holdout_diff_upgrade_ok :: proc "contextless" (new_preds, old_preds, y: []i32, idx_B: []int) -> bool {
	wins, losses, gain, dmg: i64
	for i in idx_B {
		if new_preds[i] == old_preds[i] {continue}
		d := diff32(y[i], old_preds[i]) - diff32(y[i], new_preds[i])
		gain += d
		if d > 0 {wins += 1}
		if d < 0 {
			losses += 1
			dmg -= d
		}
	}
	n_d, d_s := wins + losses, wins - losses
	return n_d >= 6 && d_s > 0 && gain > (dmg << 1) && (d_s * d_s >= (n_d << 4) || losses == 0)
}

UPGRADE_WORTH :: i64(6)

// The same question where the two differ in too few places to count wins. Half A chose the dearer one among hundreds, so
// saving a little there proves nothing: over both halves it must save at least what UPGRADE_WORTH average observations
// leave under the cheaper one. Half B need not have seen the difference, but may not speak against it.
worth_the_price :: proc "contextless" (new_preds, old_preds, y: []i32, idx_A, idx_B: []int) -> bool {
	old_A, old_B := l1_on(old_preds, y, idx_A), l1_on(old_preds, y, idx_B)
	new_A, new_B := l1_on(new_preds, y, idx_A), l1_on(new_preds, y, idx_B)
	saved := old_A + old_B - new_A - new_B
	return new_B <= old_B && saved > 0 && saved * i64(len(idx_A) + len(idx_B)) >= UPGRADE_WORTH * (old_A + old_B)
}

Shared_Pool :: struct {
	laws:        [MAX_LAWS]Law_Atom,
	bnds:        [MAX_BNDS]Sub_Bnd_Atom,
	n_laws:      int,
	n_bnds:      int,
	n:           int,
	xs0, xs1:    [MAX_N]i32,
	ctxs:        [MAX_N]u8,
	base:        [MAX_LAWS][MAX_N]i32, // every law on every observation
	chain2:      [MAX_LAWS][MAX_LAWS][MAX_N]i32, // second index: the later stage
	above:       [MAX_BNDS][MAX_N]bool,
	drc2:        [MAX_LAWS][MAX_LAWS]Drc_Result,
	downgrade:   [MAX_LAWS][MAX_LAWS]bool,
	dom:         [2]Interval_16,
	base_evals:  int,
	chain_evals: int,
	drc_checks:  int,
}

// Refuses observations outside the declared ranges, which the interval check relies on, and laws that can leave the safe range.
build_shared_pool :: proc "contextless" (p: ^Shared_Pool, laws: []Law_Atom, bnds: []Sub_Bnd_Atom, xs0, xs1: []i32, ctxs: []u8, dom_x0, dom_x1: Interval_16) -> bool {
	p.n_laws, p.n_bnds, p.n = 0, 0, 0
	p.base_evals, p.chain_evals, p.drc_checks = 0, 0, 0
	n := len(xs0)
	if n == 0 || n > MAX_N || len(xs1) != n || len(ctxs) != n || len(laws) == 0 || len(laws) > MAX_LAWS || len(bnds) > MAX_BNDS {return false}
	if !fits(dom_x0) || !fits(dom_x1) {return false}
	for i in 0 ..< n {
		if i64(xs0[i]) < dom_x0.lo || i64(xs0[i]) > dom_x0.hi || i64(xs1[i]) < dom_x1.lo || i64(xs1[i]) > dom_x1.hi {return false}
	}
	for a in laws {
		if !fits(law_output_interval(a, dom_x0, dom_x1)) {return false}
	}
	copy(p.laws[:], laws)
	copy(p.bnds[:], bnds)
	copy(p.xs0[:], xs0)
	copy(p.xs1[:], xs1)
	copy(p.ctxs[:], ctxs)
	p.n_laws, p.n_bnds, p.n, p.dom = len(laws), len(bnds), n, {dom_x0, dom_x1}
	for a, k in laws {
		for i in 0 ..< n {p.base[k][i] = i32(eval_law(a, i64(xs0[i]), i64(xs1[i]), ctxs[i]))}
		p.base_evals += n
	}
	for b, k in bnds {
		for i in 0 ..< n {p.above[k][i] = eval_bnd(b, i64(xs0[i]), i64(xs1[i]))}
	}
	for f in 0 ..< p.n_laws {
		for g in 0 ..< p.n_laws {
			if f == g {continue}
			p.downgrade[f][g] = additive_interference_audit(p.base[f][:n], p.base[g][:n]).downgrade_to_switch
			p.drc2[f][g] = drc_check_chain2(laws, f, g, dom_x0, dom_x1)
			p.drc_checks += 1
			if p.drc2[f][g].status != .DRC_OK {continue}
			for i in 0 ..< n {p.chain2[f][g][i] = i32(eval_stage(laws[g], i64(p.base[f][i]), i64(xs0[i]), i64(xs1[i]), ctxs[i]))}
			p.chain_evals += n
		}
	}
	return true
}

Wiring :: struct {
	kind:    Comp_Kind,
	f, g, h: i8, // laws in order; h is the boundary of a switch; -1 when unused
}

Composition :: struct {
	using wiring: Wiring,
	drc:       Drc_Status,
	status:    Status,
	cost:      u8,
	has_shape: bool, // the leftovers do not look like noise
	drift:     int, // observations where composition + residual is not y: always 0 unless refused
	y_l1:      i64,
	resid_l1:  i64,
	err_B:     i64,
	ops:       int, // compositions tried
}

// One observation through a composition, from its description alone. A switch gives f below its boundary and g above.
eval_wiring :: proc "contextless" (w: Wiring, laws: []Law_Atom, bnds: []Sub_Bnd_Atom, x0, x1: i64, ctx: u8) -> i64 {
	switch w.kind {
	case .COMP_ABSTAIN, .COMP_LOCAL_SUB:
		return 0
	case .COMP_SINGLE:
		return eval_law(laws[w.f], x0, x1, ctx)
	case .COMP_ADD:
		return eval_law(laws[w.f], x0, x1, ctx) + eval_law(laws[w.g], x0, x1, ctx)
	case .COMP_CHAIN2:
		return eval_chain2(laws[w.f], laws[w.g], x0, x1, ctx)
	case .COMP_MODULATE:
		return eval_modulate(laws[w.f], laws[w.g], x0, x1, ctx)
	case .COMP_SWITCH:
		return eval_law(laws[w.g] if eval_bnd(bnds[w.h], x0, x1) else laws[w.f], x0, x1, ctx)
	case .COMP_CHAIN3:
		return eval_chain3(laws[w.f], laws[w.g], laws[w.h], x0, x1, ctx)
	}
	return 0
}

// The same from the shared tables. False: this wiring is refused.
pool_preds :: proc "contextless" (p: ^Shared_Pool, w: Wiring, out: ^[MAX_N]i32) -> bool {
	n := p.n
	switch w.kind {
	case .COMP_ABSTAIN, .COMP_LOCAL_SUB:
		return false
	case .COMP_SINGLE:
		copy(out[:n], p.base[w.f][:n])
	case .COMP_ADD:
		if p.downgrade[w.f][w.g] {return false}
		f, g := &p.base[w.f], &p.base[w.g]
		for i in 0 ..< n {out[i] = f[i] + g[i]}
	case .COMP_CHAIN2:
		if p.drc2[w.f][w.g].status != .DRC_OK {return false}
		copy(out[:n], p.chain2[w.f][w.g][:n])
	case .COMP_MODULATE:
		f, g := &p.base[w.f], &p.base[w.g]
		for i in 0 ..< n {out[i] = g[i] if f[i] != 0 else 0}
	case .COMP_SWITCH:
		f, g, above := &p.base[w.f], &p.base[w.g], &p.above[w.h]
		for i in 0 ..< n {out[i] = g[i] if above[i] else f[i]}
	case .COMP_CHAIN3:
		if p.drc2[w.f][w.g].status != .DRC_OK || drc_check_chain3(p.laws[:p.n_laws], int(w.f), int(w.g), int(w.h), p.dom[0], p.dom[1]).status != .DRC_OK {return false}
		wire := &p.chain2[w.f][w.g]
		for i in 0 ..< n {out[i] = i32(eval_stage(p.laws[w.h], i64(wire[i]), i64(p.xs0[i]), i64(p.xs1[i]), p.ctxs[i]))}
	}
	return true
}

Best :: struct {
	found:        bool,
	wiring:       Wiring,
	err_A, err_B: i64,
	preds:        [MAX_N]i32,
	tried:        int,
}

// Half A chooses. Half B only parts compositions that A cannot tell apart; after that the first one stays.
offer :: proc "contextless" (p: ^Shared_Pool, b: ^Best, w: Wiring, y: []i32, idx_A, idx_B: []int) {
	preds: [MAX_N]i32 = ---
	if !pool_preds(p, w, &preds) {return}
	b.tried += 1
	a := l1_on(preds[:p.n], y, idx_A)
	if b.found && a > b.err_A {return}
	e := l1_on(preds[:p.n], y, idx_B)
	if b.found && a == b.err_A && e >= b.err_B {return}
	b.found, b.wiring, b.err_A, b.err_B = true, w, a, e
	copy(b.preds[:p.n], preds[:p.n])
}

best_at_cost :: proc "contextless" (p: ^Shared_Pool, cost: u8, y: []i32, idx_A, idx_B: []int, b: ^Best) {
	b.found, b.tried = false, 0
	k := i8(p.n_laws)
	for f in 0 ..< k {
		if cost == 1 {offer(p, b, {.COMP_SINGLE, f, -1, -1}, y, idx_A, idx_B)}
		for g in 0 ..< k {
			if f == g {continue}
			if cost == 3 && f < g {offer(p, b, {.COMP_ADD, f, g, -1}, y, idx_A, idx_B)}
			if cost == 4 {offer(p, b, {.COMP_CHAIN2, f, g, -1}, y, idx_A, idx_B)}
			if cost == 5 {
				for h in 0 ..< i8(p.n_bnds) {offer(p, b, {.COMP_SWITCH, f, g, h}, y, idx_A, idx_B)}
			}
			if cost == 6 {
				for h in 0 ..< k {
					if h != f && h != g {offer(p, b, {.COMP_CHAIN3, f, g, h}, y, idx_A, idx_B)}
				}
			}
		}
	}
	if cost != 4 {return}
	for f in 0 ..< k {
		for g in 0 ..< k {
			if f != g {offer(p, b, {.COMP_MODULATE, f, g, -1}, y, idx_A, idx_B)}
		}
	}
}

// Goes up the prices. What is let in stays until something dearer clearly beats it, or it is within tolerance on each half.
// A law that was itself refused is no rival to beat clearly; the dearer one must only leave less than it does.
compile_from_pool :: proc "contextless" (p: ^Shared_Pool, y: []i32, idx_A, idx_B: []int, max_cost_budget: u8, tol_l1: i64, resid: []i32) -> (c: Composition) {
	c.wiring = {.COMP_ABSTAIN, -1, -1, -1}
	c.status = .OK_ABSTAIN
	n := p.n
	if n == 0 || len(y) != n || len(resid) != n {
		c.status = .REFUSED_CONSERVATION
		return
	}
	safe := true
	for v, i in y {
		resid[i] = v
		c.y_l1 += abs64(i64(v))
		safe &&= abs64(i64(v)) <= SAFE_VAL_CEIL
	}
	c.resid_l1 = c.y_l1
	if !safe {
		c.drc, c.status = .DRC_REFUSED_OVERFLOW, .REFUSED_DRC
		return
	}
	for i in idx_B {c.err_B += abs64(i64(y[i]))}

	kept, next: Best
	single_err := max(i64)
	PRICES := [5]u8{1, 3, 4, 5, 6}
	for price in PRICES {
		if price > max_cost_budget {break}
		best_at_cost(p, price, y, idx_A, idx_B, &next)
		c.ops += next.tried
		if !next.found {continue}
		if price == 1 {single_err = next.err_B}
		ok, _ := holdout_verify_preds(next.preds[:n], y, idx_B)
		if !ok {continue}
		if kept.found {
			new, old := next.preds[:n], kept.preds[:n]
			if !holdout_diff_upgrade_ok(new, old, y, idx_B) && !worth_the_price(new, old, y, idx_A, idx_B) {continue}
		} else if price > 1 && next.err_B >= single_err {continue}
		kept = next
		c.cost = price
		if kept.err_A <= tol_l1 && kept.err_B <= tol_l1 {break}
	}

	if kept.found {
		// The residual comes from the shared tables, the composition from its description: the two must meet in y.
		for i in 0 ..< n {
			e := i64(y[i]) - i64(kept.preds[i])
			c.drift += int(eval_wiring(kept.wiring, p.laws[:p.n_laws], p.bnds[:p.n_bnds], i64(p.xs0[i]), i64(p.xs1[i]), p.ctxs[i]) + e != i64(y[i]))
		}
		if c.drift != 0 {
			c.status, c.cost = .REFUSED_CONSERVATION, 0
			return
		}
		c.wiring, c.err_B, c.resid_l1 = kept.wiring, kept.err_B, 0
		for i in 0 ..< n {
			resid[i] = y[i] - kept.preds[i]
			c.resid_l1 += abs64(i64(resid[i]))
		}
		c.status = .OK_EXACT if c.resid_l1 == 0 else .OK_WITH_RESIDUAL
		if c.kind == .COMP_SWITCH && p.downgrade[c.f][c.g] {c.drc, c.status = .DRC_DOWNGRADE_SWITCH, .OK_DOWNGRADED}
	}
	c.has_shape = residual_has_shape_a004(resid, p.xs0[:n], p.xs1[:n], p.ctxs[:n])
	return
}

pack_wiring :: proc "contextless" (w: Wiring) -> u64 {return u64(w.kind) | u64(u8(w.f)) << 8 | u64(u8(w.g)) << 16 | u64(u8(w.h)) << 24}

composition_receipt :: proc "contextless" (l: ^Ledger, p: ^Shared_Pool, c: Composition) -> Xbar_Law_Receipt_64 {
	abstained := c.kind == .COMP_ABSTAIN
	return seal(l, {
		result_u64 = pack_wiring(c.wiring), aux_u64 = transmute(u64)p.bnds[c.h] if c.kind == .COMP_SWITCH else u64(c.err_B),
		delta_l1_i64 = c.y_l1 - c.resid_l1, resid_l1_i64 = c.resid_l1, comp_kind_u8 = c.kind, drc_status_u8 = c.drc, cost_u8 = c.cost,
		organ = .BOUNDARY_ABSTAIN if abstained else .POOL_COMPILE, status = c.status, ops_u32 = u32(c.ops),
		flags_u16 = (FLAG_RESIDUAL_HAS_SHAPE if c.has_shape else 0) | (FLAG_DOWNGRADE if c.drc == .DRC_DOWNGRADE_SWITCH else 0),
	})
}
// One pool serving several consumers: how many law evaluations it made, and how many they would have made alone.
pool_receipt :: proc "contextless" (l: ^Ledger, p: ^Shared_Pool, consumers: int) -> Xbar_Law_Receipt_64 {
	return seal(l, {result_u64 = u64(p.base_evals), aux_u64 = u64(consumers), delta_l1_i64 = i64(p.base_evals * (consumers - 1)), organ = .POOL_COMPILE, ops_u32 = u32(p.drc_checks)})
}
// trials pure-noise draws of which false_comps were taken for a composition.
noise_receipt :: proc "contextless" (l: ^Ledger, family, trials, false_comps, found: int) -> Xbar_Law_Receipt_64 {
	return seal(l, {result_u64 = u64(family), aux_u64 = u64(found), delta_l1_i64 = i64(false_comps), organ = .NOISE_AUDIT, status = .OK_ABSTAIN if false_comps == 0 else .OK_WITH_RESIDUAL, ops_u32 = u32(trials)})
}
