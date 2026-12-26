package prismatic_gates

import pr "../src"

Family :: enum { AND, OR, XOR, THRESHOLD, CONDITIONAL, MUX, SPARSE, RANDOM }

program_make :: proc(r: ^pr.Rng, kind: Family, n: int) -> (p: pr.Program) {
	p.inputs = u8(n)
	put :: proc(p: ^pr.Program, op: pr.Op, a := 0, b := 0, c := 0, mask := u64(0)) -> int { p.line[p.count] = {mask, op, u8(a), u8(b), u8(c), {}}; p.count += 1; return int(p.count) - 1 }
	some :: proc(r: ^pr.Rng, n: int) -> u64 { for { m := pick_bits(r, n); if pr.pop(m) >= min(n, 2) { return m } } }
	switch kind {
	case .AND: m := some(r, n); _ = put(&p, .ATLEAST, a = pr.pop(m), mask = m)
	case .OR: _ = put(&p, .ATLEAST, a = 1, mask = some(r, n))
	case .XOR: _ = put(&p, .PARITY, mask = some(r, n))
	case .THRESHOLD: m := some(r, n); _ = put(&p, .ATLEAST, a = 1 + pr.rng_below(r, pr.pop(m)), mask = m)
	case .CONDITIONAL: a := put(&p, .PARITY, mask = some(r, n)); m := some(r, n); b := put(&p, .ATLEAST, a = (pr.pop(m) + 1) >> 1, mask = m); _ = put(&p, .AND, a, b)
	case .MUX: a := put(&p, .INPUT, pr.rng_below(r, n)); b := put(&p, .PARITY, mask = some(r, n)); m := some(r, n); c := put(&p, .ATLEAST, a = 1, mask = m); _ = put(&p, .MUX, a, b, c)
	case .SPARSE: // true on two states only
		last := -1
		for _ in 0..<2 {
			x := pick_bits(r, n)
			t := put(&p, .ATLEAST, a = pr.pop(x), mask = x)
			u := put(&p, .ATLEAST, a = 1, mask = ~x & pr.ones(n))
			v := put(&p, .NOT, u)
			e := put(&p, .AND, t, v)
			last = e if last < 0 else put(&p, .OR, last, e)
		}
	case .RANDOM:
		for i in 0..<n { _ = put(&p, .INPUT, i) }
		for _ in 0..<12 { k := int(p.count); ops := [4]pr.Op{.AND, .OR, .XOR, .NOT}; op := ops[pr.rng_below(r, 4)]; _ = put(&p, op, pr.rng_below(r, k), pr.rng_below(r, k)) }
	}
	return p
}

// One state at a time, written apart from the packed evaluator.
ref_eval :: proc(p: ^pr.Program, x: u64) -> bool {
	v: [pr.PROGRAM_MAX]bool
	for g, i in p.line[:p.count] {
		switch g.op {
		case .INPUT: v[i] = (x >> g.a) & 1 != 0
		case .CONST: v[i] = g.a != 0
		case .NOT: v[i] = !v[g.a]
		case .AND: v[i] = v[g.a] && v[g.b]
		case .OR: v[i] = v[g.a] || v[g.b]
		case .XOR: v[i] = v[g.a] != v[g.b]
		case .MUX: v[i] = v[g.c] if v[g.a] else v[g.b]
		case .ATLEAST: c := 0; for j in 0..<64 { if ((g.mask & x) >> uint(j)) & 1 != 0 { c += 1 } }; v[i] = c >= int(g.a)
		case .PARITY: c := 0; for j in 0..<64 { if ((g.mask & x) >> uint(j)) & 1 != 0 { c += 1 } }; v[i] = c % 2 == 1
		}
	}
	return v[p.count - 1]
}

g15 :: proc() -> ^Gate {
	g := gate_make("G15", "Nonlinear observability")
	r := seed(15)
	cases, wrong, resolved, false_cert, bad_pair, unlike_linear := 0, 0, 0, 0, 0, 0
	words, blocks := 0, 0
	per: [Family]int
	for t in 0..<2400 {
		kind := Family(t % len(Family))
		n := 3 + pr.rng_below(&r, 8)
		p := program_make(&r, kind, n)
		if pr.program_table(&p, &W.f) != .RESOLVED { wrong += 1; continue }
		_ = pr.pop_init(&W.s, n, t % 3 != 0)
		x := pick_bits(&r, n)
		if t % 3 == 0 { for _ in 0..<1 << uint(n - 1) { pr.pop_put(&W.s, pick_bits(&r, n)) }; pr.pop_put(&W.s, x) } // only some states can occur
		possible := make([]bool, 1 << uint(n)); defer delete(possible)
		for &v, i in possible { v = pr.pop_has(&W.s, u64(i)) }
		pr.bdd_init(&W.bdd)
		sb := u16(1)
		if t % 3 == 0 { sb = 0; for v, i in possible { if v { e := u16(1); for j := n - 1; j >= 0; j -= 1 { e = pr.bdd_ite(&W.bdd, pr.bdd_parity(&W.bdd, pr.bit(j), u8((i >> uint(j)) & 1)), e, 0) }; sb = pr.bdd_ite(&W.bdd, e, 1, sb) } } }
		for _ in 0..<pr.rng_below(&r, n + 2) {
			m := nonzero(&r, n)
			q := u8(pr.par(m & x))
			pr.pop_observe(&W.s, m, q)
			for &v, i in possible { if pr.par(m & u64(i)) != u64(q) { v = false } }
			sb = pr.bdd_ite(&W.bdd, sb, pr.bdd_parity(&W.bdd, m, q), 0)
		}
		a := 0
		for v, i in possible { if v { a |= 2 if ref_eval(&p, u64(i)) else 1 } }
		cases += 1
		d := pr.decide(&W.s, &W.f)
		e, work := pr.decide_program(&W.s, &p)
		fb, ok := pr.bdd_program(&W.bdd, &p)
		b := pr.bdd_decide(&W.bdd, sb, fb)
		words += int(W.s.words); blocks += work
		if !same_verdict(d.outcome, d.value, a) || !same_verdict(e.outcome, e.value, a) || (ok && !same_verdict(b.outcome, b.value, a)) { wrong += 1 }
		if d.outcome == .RESOLVED { resolved += 1; per[kind] += 1; if (d.value != 0) != ref_eval(&p, x) { false_cert += 1 } }
		if d.outcome == .AMBIGUOUS { for z in ([3]pr.Split{d, e, b}) { if !possible[z.u] || !possible[z.v] || ref_eval(&p, z.u) || !ref_eval(&p, z.v) { bad_pair += 1 } } }
		if d.outcome == .RESOLVED && kind != .XOR { for j in 0..<n { if v := pr.decide(&W.s, pop_of_bit(j, n)); v.outcome == .AMBIGUOUS { unlike_linear += 1; break } } }
	}
	// wrong readings as well
	cloud_wrong := 0
	for t in 0..<400 {
		n := 3 + pr.rng_below(&r, 4)
		k := pr.rng_below(&r, 4)
		p := program_make(&r, Family(t % len(Family)), n)
		_ = pr.program_table(&p, &W.f)
		_ = pr.pop_init(&W.s, n, true)
		_ = pr.cloud_init(&W.cloud, &W.s, k)
		x := pick_bits(&r, n)
		miss := make([]int, 1 << uint(n)); defer delete(miss)
		for _ in 0..<4 + pr.rng_below(&r, 10) { m := nonzero(&r, n); q := u8(pr.par(m & x)) ~ u8(1 if chance(&r, 1, 9) else 0); pr.cloud_observe(&W.cloud, m, q); for &v, i in miss { if pr.par(m & u64(i)) != u64(q) { v += 1 } } }
		a := 0
		for v, i in miss { if v <= k { a |= 2 if ref_eval(&p, u64(i)) else 1 } }
		pr.cloud_all(&W.cloud, &W.t)
		if d := pr.decide(&W.t, &W.f); !same_verdict(d.outcome, d.value, a) { cloud_wrong += 1 }
	}
	// 40 inputs: far too many states to list, still decided through a diagram; random functions do not stay small
	wide, wide_bad := 0, 0
	smooth := [4]Family{.AND, .THRESHOLD, .MUX, .CONDITIONAL}
	for t in 0..<60 {
		n := 40
		p := program_make(&r, smooth[t % 4], n)
		x := pr.rng_u64(&r) & pr.ones(n)
		pr.bdd_init(&W.bdd)
		s := u16(1)
		for j in 0..<n { if j % 5 != 4 || t % 2 == 0 { s = pr.bdd_ite(&W.bdd, s, pr.bdd_parity(&W.bdd, pr.bit(j), u8((x >> uint(j)) & 1)), 0) } }
		f, ok := pr.bdd_program(&W.bdd, &p)
		d := pr.bdd_decide(&W.bdd, s, f)
		if !ok || d.outcome == .CAPACITY_EXCEEDED { wide_bad += 1; continue }
		wide += 1
		if d.outcome == .RESOLVED && (d.value != 0) != ref_eval(&p, x) { wide_bad += 1 }
		if d.outcome == .AMBIGUOUS && (ref_eval(&p, d.u) || !ref_eval(&p, d.v)) { wide_bad += 1 }
	}
	nodes: [2]int
	for k in 0..<2 { // a random function of 12 inputs against a threshold of the same width
		pr.bdd_init(&W.bdd)
		if k == 0 { p := program_make(&r, .THRESHOLD, 12); _, _ = pr.bdd_program(&W.bdd, &p); nodes[0] = W.bdd.count; continue }
		f: [4096]u16
		for &v in f { v = u16(pr.rng_u64(&r) & 1) }
		for j := 11; j >= 0; j -= 1 { for i in 0..<1 << uint(j) { f[i] = pr.bdd_ite(&W.bdd, pr.bdd_parity(&W.bdd, pr.bit(j), 1), f[2 * i + 1], f[2 * i]) } }
		nodes[1] = W.bdd.count
	}
	num(g, "decisions", cases)
	num(g, "disagreements_with_listing", wrong)
	num(g, "resolved", resolved)
	num(g, "resolved_by_family__and__or__xor__threshold__conditional__mux__sparse__random", ints(per[.AND], per[.OR], per[.XOR], per[.THRESHOLD], per[.CONDITIONAL], per[.MUX], per[.SPARSE], per[.RANDOM]))
	num(g, "false_certifications", false_cert)
	num(g, "invalid_witness_pairs", bad_pair)
	num(g, "resolved_while_some_state_bit_was_still_open", unlike_linear)
	num(g, "with_wrong_readings__cases__disagreements", [2]int{400, cloud_wrong})
	num(g, "forty_input_decisions_through_diagrams__wrong", [2]int{wide, wide_bad})
	num(g, "diagram_nodes__12_input_threshold__12_input_random_function", nodes)
	num(g, "64_state_blocks__stored_table__evaluated_on_demand", [2]int{words, blocks})
	must(g, wrong == 0 && false_cert == 0 && bad_pair == 0 && cloud_wrong == 0 && wide_bad == 0, "a nonlinear decision is wrong")
	must(g, resolved > 400 && unlike_linear > 50, "too few resolved cases")
	return g
}

ints :: proc(v: ..int) -> [8]int { r: [8]int; for x, i in v { r[i] = x }; return r }

pop_of_bit :: proc(j, n: int) -> ^pr.Population { _ = pr.pop_init(&W.t, n, true); pr.pop_observe(&W.t, pr.bit(j), 1); return &W.t }

g16 :: proc() -> ^Gate {
	g := gate_make("G16", "Instrument synthesis validity")
	r := seed(16)
	taken, spent: [pr.Build]int
	bad, worlds, optimum, off := 0, 0, 0, 0
	rig := pr.Rig{reach = 0x3FF, granted = 0x3FF, base = 2, per = 1, weight = 10}
	for t in 0..<500 {
		n := 5 + pr.rng_below(&r, 4)
		p := program_make(&r, Family(t % len(Family)), n)
		_ = pr.program_table(&p, &W.f)
		x := pick_bits(&r, n)
		worlds += 1
		for how in pr.Build {
			_ = pr.pop_init(&W.s, n, true)
			for step := 0; ; step += 1 {
				d := pr.decide(&W.s, &W.f)
				if d.outcome == .RESOLVED { if (d.value != 0) != ref_eval(&p, x) { bad += 1 }; break }
				if d.outcome != .AMBIGUOUS || step > 2 * n { bad += 1; break }
				i, _ := pr.genesis_best(&W.s, &W.f, rig, how, d.u, d.v, &W.wave)
				if i.outcome != .ACQUIRABLE || (how != .GLOBAL && pr.par(i.mask & (d.u ~ d.v)) != 1) { bad += 1; break }
				if step == 0 && t < 60 && how == .GLOBAL { // the transform against counting pairs by hand
					best := 0.0
					mine := 0.0
					for m in u64(1)..<pr.bit(n) {
						z := [2][2]int{}
						for y in u64(0)..<pr.bit(n) { z[1 if ref_eval(&p, y) else 0][pr.par(m & y)] += 1 }
						v := f64(z[0][0] * z[1][1] + z[0][1] * z[1][0]) / f64(2 + pr.pop(m))
						best = max(best, v)
						if m == i.mask { mine = v }
					}
					optimum += 1
					if mine < best { off += 1 }
				}
				taken[how] += 1
				spent[how] += int(i.cost)
				pr.pop_observe(&W.s, i.mask, u8(pr.par(i.mask & x)))
			}
		}
	}
	num(g, "worlds", worlds)
	num(g, "invalid_or_wrong", bad)
	num(g, "probes__one_bit__witness__global", [3]int{taken[.BIT], taken[.WITNESS], taken[.GLOBAL]})
	num(g, "cost__one_bit__witness__global", [3]int{spent[.BIT], spent[.WITNESS], spent[.GLOBAL]})
	num(g, "global_choices_checked_by_counting__not_best", [2]int{optimum, off})
	must(g, bad == 0 && off == 0, "a constructed probe is invalid")
	want(g, spent[.GLOBAL] <= spent[.BIT] || spent[.WITNESS] <= spent[.BIT], "designed probes cost more than single-bit probes")
	return g
}

g17 :: proc() -> ^Gate {
	g := gate_make("G17", "Instrument authority and capability refusal")
	r := seed(17)
	bad, unreachable, unauthorized, fine := 0, 0, 0, 0
	for _ in 0..<3000 {
		rig := pr.Rig{reach = pick_bits(&r, 8), base = 1, per = 1, weight = u8(pr.rng_below(&r, 4))}
		rig.granted = rig.reach & pr.rng_u64(&r)
		u, v := pick_bits(&r, 8), pick_bits(&r, 8)
		if u == v { continue }
		_ = pr.pop_init(&W.s, 8, false); _ = pr.pop_init(&W.f, 8, false)
		pr.pop_put(&W.s, u); pr.pop_put(&W.s, v); pr.pop_put(&W.f, v)
		h := u ~ v
		can, may := false, false
		for m in u64(1)..<256 { if m & ~rig.reach == 0 && pr.pop(m) <= int(rig.weight) && pr.par(m & h) == 1 { can = true; if m & ~rig.granted == 0 { may = true } } }
		for how in pr.Build {
			i, _ := pr.genesis_best(&W.s, &W.f, rig, how, u, v, &W.wave)
			if (i.outcome == .ACQUIRABLE) != may { bad += 1; continue }
			if i.outcome == .ACQUIRABLE { fine += 1; if i.mask & ~rig.granted != 0 || pr.pop(i.mask) > int(rig.weight) || pr.par(i.mask & h) != 1 { bad += 1 } } else if i.outcome == .AUTHORITY_DENIED { unauthorized += 1; if how == .BIT && !can { bad += 1 } } else if i.outcome == .INSTRUMENT_UNAVAILABLE { unreachable += 1; if how == .BIT && can { bad += 1 } } else { bad += 1 }
		}
	}
	num(g, "requests__granted__not_buildable__not_authorized", [3]int{fine, unreachable, unauthorized})
	num(g, "wrong_answers", bad)
	must(g, bad == 0 && unreachable > 100 && unauthorized > 100, "the workshop granted or refused wrongly")
	return g
}

g18 :: proc() -> ^Gate {
	g := gate_make("G18", "Unified distinction calculus")
	r := seed(18)
	bad_set, bad_cover, bad_cost, listed, made, rounds, runs, walk := 0, 0, 0, 0, 0, 0, 0, 0
	for t in 0..<400 {
		n := 3 + pr.rng_below(&r, 5)
		p := program_make(&r, Family(t % len(Family)), n)
		_ = pr.program_table(&p, &W.f)
		_ = pr.pop_init(&W.s, n, t % 2 == 0)
		if t % 2 != 0 { for _ in 0..<12 { pr.pop_put(&W.s, pick_bits(&r, n)) } }
		walk += pr.distinctions(&W.s, &W.f, &W.d)
		want_ := make([]bool, 1 << uint(n)); defer delete(want_)
		for u in u64(0)..<pr.bit(n) { for v in u64(0)..<u { if pr.pop_has(&W.s, u) && pr.pop_has(&W.s, v) && ref_eval(&p, u) != ref_eval(&p, v) { want_[u ~ v] = true } } }
		for w, h in want_ { if w != pr.pop_has(&W.d, u64(h)) { bad_set += 1 } }
		menu := random_menu(&r, n, 10, true); defer delete(menu)
		masks: [10]u64
		for m, i in menu { masks[i] = m.mask }
		// a set of probes settles the decision for every state exactly when every distinction is seen
		k := 1 + pr.rng_below(&r, 9)
		_, open := pr.distinction_uncovered(&W.d, masks[:k])
		tw := pr.twins(&W.s, &W.f, menu, pr.ones(k), &W.lazy)
		if open != (tw.outcome == .AMBIGUOUS) { bad_cover += 1 }
		if tw.outcome == .AMBIGUOUS { if ref_eval(&p, tw.u) || !ref_eval(&p, tw.v) { bad_cover += 1 }; for m in masks[:k] { if pr.par(m & (tw.u ~ tw.v)) != 0 { bad_cover += 1 } } }
		if pr.fort_distinctions(&W.fort, &W.d, menu, 0) != .RESOLVED { bad_cost += 1; continue }
		full := pr.fort_exact(&W.fort, 1 << 26)
		listed += W.fort.count
		lazy, z := pr.fort_lazy(&W.fort, &W.s, &W.f, menu, &W.lazy, 1 << 26)
		rounds += z
		made += W.fort.count
		runs += 1
		if full.outcome != lazy.outcome || (full.outcome == .ACQUIRABLE && (full.cost != lazy.cost || !full.exact || !lazy.exact)) { bad_cost += 1 }
	}
	num(g, "distinction_sets_against_pairs", 400)
	num(g, "wrong__sets__coverage__plan_cost", [3]int{bad_set, bad_cover, bad_cost})
	num(g, "distinctions__listed_in_full__made_on_demand", [2]int{listed, made})
	num(g, "planning_rounds_on_demand", rounds)
	must(g, bad_set + bad_cover + bad_cost == 0, "the distinction calculus disagrees with the state pairs")
	must(g, made < listed, "on-demand witnesses saved nothing")
	return g
}

g19 :: proc() -> ^Gate {
	g := gate_make("G19", "Affine instrument calibration")
	r := seed(19)
	exact, over, faulted, partial, partial_bad, drift_seen, drift_fixed, drifts := 0, 0, 0, 0, 0, 0, 0, 0
	for _ in 0..<1000 {
		n := 1 + pr.rng_below(&r, 24)
		a, b := pick_bits(&r, n), u8(pr.rng_below(&r, 2))
		read :: proc(a: u64, b: u8, x: u64) -> u8 { return u8(pr.par(a & x)) ~ b }
		o: pr.Observer
		_ = pr.cal_init(&o, n)
		for i in 0..=n { x := pr.bit(i) if i < n else 0; _ = pr.cal_feed(&o, x, read(a, b, x), u32(i), u8(i)) }
		if c := pr.cal_solve(&o, 0, &W.fault, 1 << 20); c.outcome == .RESOLVED && c.mask == a && c.offset == b { exact += 1 }
		for i in 0..<10 { x := pick_bits(&r, n); _ = pr.cal_feed(&o, x, read(a, b, x), 30, u8(30 + i)) }
		if c := pr.cal_solve(&o, 0, &W.fault, 1 << 20); c.outcome == .RESOLVED && c.mask == a && c.offset == b { over += 1 }
		// half the inputs: some coefficients, none of them wrong
		_ = pr.cal_init(&o, n)
		for i in 0..<(n + 2) >> 1 { x := pick_bits(&r, n); _ = pr.cal_feed(&o, x, read(a, b, x), 0, u8(i)) }
		c := pr.cal_solve(&o, 0, &W.fault, 1 << 20)
		if c.outcome == .AMBIGUOUS { partial += 1 }
		if (c.mask ~ a) & c.known & pr.ones(n) != 0 || ((c.known >> uint(n)) & 1 != 0 && c.offset != b) { partial_bad += 1 }
	}
	for _ in 0..<300 { // one wrong reading, inputs chosen for it
		n := 4
		a, b := pick_bits(&r, n), u8(pr.rng_below(&r, 2))
		o: pr.Observer
		_ = pr.cal_init(&o, n)
		menu: [16]pr.Probe
		for &p, i in menu { p = {mask = u64(i) | 16, cost = 1, domain = u8(i), flags = 3} }
		_ = pr.fort_linear(&W.fort, &o, {1, 2, 4, 8, 16}, menu[:], 1)
		p := pr.fort_greedy(&W.fort)
		lie := pr.rng_below(&r, pr.pop(p.chosen))
		k := 0
		for z := p.chosen; z != 0; z &= z - 1 { x := u64(pr.low(z)); _ = pr.cal_feed(&o, x, u8(pr.par(a & x)) ~ b ~ u8(1 if k == lie else 0), 0, u8(k)); k += 1 }
		if c := pr.cal_solve(&o, 1, &W.fault, 1 << 20); c.outcome == .RESOLVED && c.mask == a && c.offset == b { faulted += 1 }
	}
	for _ in 0..<300 { // the instrument changes half way
		n := 8
		a, b := nonzero(&r, n), u8(0)
		o: pr.Observer
		_ = pr.cal_init(&o, n)
		a2 := a ~ pr.bit(pr.rng_below(&r, n))
		for i in 0..<20 { x := pick_bits(&r, n); _ = pr.cal_feed(&o, x, u8(pr.par(a & x)) ~ b, u32(i), u8(i)) }
		for i in 20..<50 { x := pick_bits(&r, n); _ = pr.cal_feed(&o, x, u8(pr.par(a2 & x)) ~ b, u32(i), u8(i)) }
		drifts += 1
		if pr.cal_solve(&o, 0, &W.fault, 1 << 20).outcome == .INCONSISTENT { drift_seen += 1 }
		_ = pr.observer_window(&o, 20)
		if c := pr.cal_solve(&o, 0, &W.fault, 1 << 20); c.outcome == .RESOLVED && c.mask == a2 { drift_fixed += 1 }
	}
	alien, caught := 0, 0
	for t in 0..<300 { // not affine at all
		n := 6
		o: pr.Observer
		_ = pr.cal_init(&o, n)
		m := u64(3) if t % 2 == 0 else 3 | pick_bits(&r, n) // the more bits, the rarer the departure
		at: [40]u64
		got: [40]u8
		for i in 0..<40 { at[i] = pick_bits(&r, n); got[i] = 1 if at[i] & m == m else u8(pr.par(at[i] & 12)); _ = pr.cal_feed(&o, at[i], got[i], 0, u8(i)) }
		best := 40 // fewest readings any affine instrument would have to call wrong
		for a in u64(0)..<64 { for b in u8(0)..<2 { miss := 0; for x, i in at { if u8(pr.par(a & x)) ~ b != got[i] { miss += 1 } }; best = min(best, miss) } }
		if best > 1 { alien += 1 }
		if (pr.cal_solve(&o, 1, &W.fault, 1 << 22).outcome == .INCONSISTENT) != (best > 1) { caught += 1 }
	}
	num(g, "instruments", 1000)
	num(g, "recovered_from_n_plus_1_inputs__and_with_10_more", [2]int{exact, over})
	num(g, "too_few_inputs__reported_partial__wrong_coefficients", [2]int{partial, partial_bad})
	num(g, "recovered_despite_one_wrong_reading__of_300__inputs_used_for_4_bits", [2]int{faulted, pr.pop(pr.fort_greedy(&W.fort).chosen)})
	num(g, "drifts__noticed__recovered_after_dropping_old_readings", [3]int{drifts, drift_seen, drift_fixed})
	num(g, "instruments_no_affine_law_explains_within_one_fault__misjudged", [2]int{alien, caught})
	must(g, exact == 1000 && over == 1000 && faulted == 300 && partial_bad == 0, "calibration failed")
	must(g, drift_seen == drifts && drift_fixed >= drifts * 99 / 100, "drift was missed")
	must(g, caught == 0 && alien > 100, "an instrument outside the model was misjudged")
	return g
}

g20 :: proc() -> ^Gate {
	g := gate_make("G20", "Blind-calibration gauge obstruction")
	r := seed(20)
	unequal, claimed, anchored, coeff := 0, 0, 0, 0
	for _ in 0..<1000 {
		n := 8
		a, b, x0 := nonzero(&r, n), u8(pr.rng_below(&r, 2)), pick_bits(&r, n)
		h := pick_bits(&r, n)
		b2 := pr.gauge_shift(a, b, h)
		o: pr.Observer
		_ = pr.cal_init(&o, n)
		for i in 0..<64 {
			d := pick_bits(&r, n)
			if u8(pr.par(a & d)) ~ b != u8(pr.par(a & (d ~ h))) ~ b2 { unequal += 1 }
			if i < 32 { _ = pr.cal_feed(&o, d, u8(pr.par(a & (x0 ~ d))) ~ b, 0, u8(i)) } // only d is known, not x0
		}
		c := pr.cal_solve(&o, 0, &W.fault, 1 << 20)
		if c.outcome != .RESOLVED { continue }
		if c.mask == a { coeff += 1 }
		if _, why := pr.cal_anchor(c, false, 0); why != .AMBIGUOUS { claimed += 1 }
		if v, why := pr.cal_anchor(c, true, x0); why == .RESOLVED && v == b { anchored += 1 }
	}
	num(g, "equal_readings_checked__unequal", [2]int{64000, unequal})
	num(g, "coefficients_recovered_from_relative_inputs__of_1000", coeff)
	num(g, "absolute_offsets_claimed_without_an_anchor", claimed)
	num(g, "offsets_recovered_with_one_anchor__of_1000", anchored)
	must(g, unequal == 0 && claimed == 0, "a gauge-equivalent description was told apart")
	must(g, coeff >= 995 && anchored == coeff, "anchored calibration failed")
	return g
}
