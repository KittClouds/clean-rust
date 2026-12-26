package prismatic_gates

import pr "../src"

ref_domains :: proc(o: ^pr.Observer, x: u64) -> int { // faulty domains if x is the state
	hit: [64]bool
	n := 0
	for y in o.obs[:o.count] { if y.state == .LIVE && pr.par(y.mask & x) != u64(y.parity) && !hit[y.domain] { hit[y.domain] = true; n += 1 } }
	return n
}
ref_decode :: proc(o: ^pr.Observer, q: u64, k: int) -> (a: int) {
	for x in u64(0)..<pr.bit(int(o.n)) { if ref_domains(o, x) <= k { a |= 1 << uint(pr.par(q & x)) } }
	return a
}
ref_distance :: proc(o: ^pr.Observer, q: u64) -> (best: int) {
	best = 255
	zero := o^
	for &y in zero.obs { y.parity = 0 }
	for h in u64(1)..<pr.bit(int(o.n)) { if pr.par(q & h) != 0 { best = min(best, ref_domains(&zero, h)) } }
	return best
}
same_verdict :: proc(o: pr.Outcome, value: u8, a: int) -> bool { return a == (0 if o == .INCONSISTENT else 3 if o == .AMBIGUOUS else 1 << value if o == .RESOLVED else -1) }

// n state bits, m readings, `groups` of them sharing fault domains, `faults` faulty domains.
noisy_observer :: proc(r: ^pr.Rng, n, m, share, faults: int) -> (o: pr.Observer, x, wrong: u64) {
	_ = pr.observer_init(&o, n)
	x = pick_bits(r, n)
	broken: u64
	for pr.pop(broken) < faults { broken |= pr.bit(pr.rng_below(r, max(m / share, 1))) }
	for k in 0..<m {
		v := nonzero(r, n)
		d := k / share
		e := u8(1 if (broken >> uint(d)) & 1 != 0 && (share == 1 || chance(r, 2, 3)) else 0)
		wrong |= u64(e) << uint(k)
		_, _ = pr.observe(&o, {mask = v, parity = u8(pr.par(v & x)) ~ e, domain = u8(d)})
	}
	return
}

g09 :: proc() -> ^Gate {
	g := gate_make("G09", "Contradiction certificates and repair")
	r := seed(9)
	bad, seen, unique, shared, quiet, settled, touched, wrong_blame, open := 0, 0, 0, 0, 0, 0, 0, 0, 0
	for t in 0..<1500 {
		n := 3 + pr.rng_below(&r, 5)
		k := 1 + pr.rng_below(&r, 2)
		o, x, wrong := noisy_observer(&r, n, n + 2 + pr.rng_below(&r, 8), 1 + t % 2, 1 + pr.rng_below(&r, k))
		from, found := pr.contradiction(&o)
		if !found { quiet += 1; continue }
		seen += 1
		if !pr.verify_contradiction(&o, from) { bad += 1 }
		f := pr.repair_locate(&o, k, &W.fault, 1 << 20)
		if wrong & ~f.suspects != 0 { bad += 1 } // the truth is always among the suspects
		before := o
		if f.outcome == .RESOLVED {
			unique += 1
			if f.blamed != wrong { wrong_blame += 1 }
			if !pr.repair_apply(&o, f) { bad += 1 }
			for y, i in o.obs[:o.count] { b := before.obs[i]; if y.mask != b.mask || y.parity != b.parity || (y.state == .QUARANTINED) != ((f.blamed >> uint(i)) & 1 != 0) { touched += 1 } }
			for i in 0..<n { d := pr.target_query(&o, pr.bit(i)); if d.outcome == .RESOLVED && u64(d.value) != (x >> uint(i)) & 1 { bad += 1 } }
		} else if f.outcome == .AMBIGUOUS {
			shared += 1
			if pr.repair_apply(&o, f) || o != before { bad += 1 }
			// reread the suspects with a fresh, sound instrument
			fresh := u8(24)
			for _ in 0..<2 { for z := f.suspects; z != 0 && fresh < 64; z &= z - 1 { y := o.obs[pr.low(z)]; _, _ = pr.observe(&o, {mask = y.mask, parity = u8(pr.par(y.mask & x)), domain = fresh}); fresh += 1 } }
			f = pr.repair_locate(&o, k, &W.fault, 1 << 22)
			if f.outcome == .RESOLVED && f.blamed == wrong { settled += 1 } else if f.outcome == .RESOLVED { wrong_blame += 1 } else { open += 1 }
		} else { bad += 1 }
	}
	num(g, "contradictions", seen)
	num(g, "faults_that_caused_none", quiet)
	num(g, "one_explanation__several", [2]int{unique, shared})
	num(g, "several_explanations_settled_by_rereading__still_open", [2]int{settled, open})
	num(g, "wrong_blame", wrong_blame)
	num(g, "original_readings_altered", touched)
	num(g, "invalid", bad)
	must(g, bad == 0 && wrong_blame == 0 && touched == 0, "a certificate, blame or repair is wrong")
	must(g, unique > 100 && shared > 100, "a case was hardly tested")
	return g
}

g10 :: proc() -> ^Gate {
	g := gate_make("G10", "Bounded-fault decoder parity")
	r := seed(10)
	wrong: [3]int
	kinds: [4]int
	truth_lost, wp, ws := 0, 0, 0
	for t in 0..<1500 {
		n := 2 + pr.rng_below(&r, 7)
		k := pr.rng_below(&r, 4)
		faults := pr.rng_below(&r, k + 1)
		o, x, _ := noisy_observer(&r, n, 3 + pr.rng_below(&r, 14), 1 + (t % 3) / 2, min(faults, 1))
		if t % 6 == 5 { for &y in o.obs[:o.count] { y.parity = u8(pr.rng_below(&r, 2)) }; pr.observer_rebuild(&o); k = min(k, 1) } // evidence that may fit nothing
		q := pick_bits(&r, n)
		a := ref_decode(&o, q, k)
		kinds[a] += 1
		p := pr.aegis_decide(&o, q, k, &W.fault, 1 << 22)
		s := pr.aegis_decide_states(&o, q, k, 1 << 22)
		b := pr.decide_with_faults(&o, q, k, &W.fault, 1 << 22)
		wp += p.work; ws += s.work
		if !same_verdict(p.outcome, p.value, a) { wrong[0] += 1 }
		if !same_verdict(s.outcome, s.value, a) { wrong[1] += 1 }
		if !same_verdict(b.outcome, b.value, a) { wrong[2] += 1 }
		if t % 6 != 5 && b.outcome == .RESOLVED && u64(b.value) != pr.par(q & x) { truth_lost += 1 }
	}
	// more faults than promised: wrong answers become possible and must not be claimed impossible
	outside, false_ := 0, 0
	for _ in 0..<1500 {
		o, x, _ := noisy_observer(&r, 4, 9, 1, 3)
		v := pr.decide_with_faults(&o, 5, 1, &W.fault, 1 << 22)
		if v.outcome == .RESOLVED { outside += 1; if u64(v.value) != pr.par(5 & x) { false_ += 1 } }
	}
	num(g, "systems", 1500)
	num(g, "reference__inconsistent__zero__one__open", kinds)
	num(g, "disagreements__fault_patterns__states__automatic", wrong)
	num(g, "wrong_decisions_inside_the_fault_budget", truth_lost)
	num(g, "work__fault_patterns__states", [2]int{wp, ws})
	num(g, "three_faults_under_a_budget_of_one__decided__wrongly", [2]int{outside, false_})
	must(g, wrong == {} && truth_lost == 0, "a decoder disagrees with the listing of all states")
	must(g, kinds[0] > 20 && kinds[1] > 20 && kinds[2] > 20 && kinds[3] > 20 && false_ > 0, "a case was hardly tested")
	return g
}

g11 :: proc() -> ^Gate {
	g := gate_make("G11", "Target-specific distance guarantees")
	r := seed(11)
	bad_exact, bad_bound, bad_witness := 0, 0, 0
	for t in 0..<800 {
		n := 2 + pr.rng_below(&r, 7)
		o, _, _ := noisy_observer(&r, n, 3 + pr.rng_below(&r, 14), 1 + t % 2, 0)
		q: [4]u64
		for &v, i in q { v = 0 if i == 3 else pick_bits(&r, n) }
		d: [4]pr.Distance
		if pr.spectrum(&o, q[:], d[:], 1 << 20) != .RESOLVED { bad_exact += 1 }
		for v, i in q {
			w := ref_distance(&o, v)
			if int(d[i].low) != w || int(d[i].high) != w { bad_exact += 1 }
			b := pr.distance_bound(&o, v, 3, &W.fault, 1 << 20)
			if int(b.low) > w || int(b.high) < w || (w <= 3 && int(b.low) != w) { bad_bound += 1 }
			if w == 255 { continue }
			zero := o
			for &y in zero.obs { y.parity = 0 }
			if pr.par(d[i].witness & v) != 1 || ref_domains(&zero, d[i].witness) != w { bad_witness += 1 }
			if pr.par(b.witness & v) != 1 || ref_domains(&zero, b.witness) != int(b.high) { bad_witness += 1 }
		}
	}
	// every state, every fault pattern up to the budget
	tests, wrong, loose, guard := 0, 0, 0, 0
	for t in 0..<400 {
		n, m := 3, 6 + t % 2
		o, _, _ := noisy_observer(&r, n, m, 1, 0)
		q := nonzero(&r, n)
		dist := ref_distance(&o, q)
		k := 1 + t % 2
		if dist >= 2 * k + 1 { guard += 1 }
		confused := false
		for x in u64(0)..<8 { for e in u64(0)..<pr.bit(m) {
			if pr.pop(e) > k { continue }
			w := o
			for &y, i in w.obs[:m] { y.parity = u8(pr.par(y.mask & x)) ~ u8((e >> uint(i)) & 1) }
			pr.observer_rebuild(&w)
			v := pr.decide_with_faults(&w, q, k, &W.fault, 1 << 20)
			tests += 1
			if v.outcome == .RESOLVED { if u64(v.value) != pr.par(q & x) { wrong += 1 } } else { confused = true }
		} }
		if confused != (dist < 2 * k + 1) { loose += 1 }
	}
	// what it takes to protect one decision against protecting the state (k = 1, all masks of 4 bits at price 1)
	menu: [45]pr.Probe
	for &p, i in menu { p = {mask = u64(i % 15 + 1), cost = 1, domain = u8(i), flags = 3} }
	blank: pr.Observer
	_ = pr.observer_init(&blank, 4)
	_ = pr.fort_linear(&W.fort, &blank, {0b0110}, menu[:], 1)
	one := pr.fort_exact(&W.fort, 1 << 26)
	_ = pr.fort_linear(&W.fort, &blank, {1, 2, 4, 8}, menu[:], 1)
	all := pr.fort_greedy(&W.fort)
	_ = pr.fort_linear(&W.fort, &blank, {0b0110, 0b1100}, menu[:], 1)
	two := pr.fort_greedy(&W.fort)
	num(g, "distances_against_listing", 3200)
	num(g, "wrong__exact__bounds__witnesses", [3]int{bad_exact, bad_bound, bad_witness})
	num(g, "exhaustive_decodings", tests)
	num(g, "incorrect_decisions", wrong)
	num(g, "systems_meeting_2k_plus_1__of_400", guard)
	num(g, "systems_where_the_rule_and_the_outcome_differ", loose)
	num(g, "readings_for_one_fault__one_decision__two_decisions__whole_4_bit_state__each_bit_three_times", [4]u64{one.cost, two.cost, all.cost, 12})
	must(g, bad_exact + bad_bound + bad_witness == 0, "a distance is wrong")
	must(g, wrong == 0 && loose == 0 && guard > 20, "the 2k+1 rule does not match the decoder")
	must(g, one.cost == 3 && all.cost < 12, "target protection should need three readings, and a code fewer than repetition")
	return g
}

g12 :: proc() -> ^Gate {
	g := gate_make("G12", "Correlated-fault negative controls")
	r := seed(12)
	naive_false, naive, aware_false, aware, two_sources := 0, 0, 0, 0, 0
	for _ in 0..<2000 {
		x := pick_bits(&r, 4)
		q := nonzero(&r, 4)
		bad := chance(&r, 1, 2) // the one instrument lies every time
		a, b, c: pr.Observer
		_ = pr.observer_init(&a, 4); _ = pr.observer_init(&b, 4); _ = pr.observer_init(&c, 4)
		p := u8(pr.par(q & x)) ~ u8(1 if bad else 0)
		for i in 0..<3 {
			_, _ = pr.observe(&a, {mask = q, parity = p, domain = u8(i)})      // believed independent
			_, _ = pr.observe(&b, {mask = q, parity = p, domain = 0})          // known to share one instrument
			_, _ = pr.observe(&c, {mask = q, parity = p if i == 0 else u8(pr.par(q & x)), domain = u8(i)}) // three instruments
		}
		v := pr.decide_with_faults(&a, q, 1, &W.fault, 1 << 16)
		if v.outcome == .RESOLVED { naive += 1; if u64(v.value) != pr.par(q & x) { naive_false += 1 } }
		w := pr.decide_with_faults(&b, q, 1, &W.fault, 1 << 16)
		if w.outcome == .RESOLVED { aware += 1; if u64(w.value) != pr.par(q & x) { aware_false += 1 } }
		u := pr.decide_with_faults(&c, q, 1, &W.fault, 1 << 16)
		if u.outcome == .RESOLVED && u64(u.value) == pr.par(q & x) { two_sources += 1 }
	}
	o: pr.Observer
	_ = pr.observer_init(&o, 4)
	for _ in 0..<9 { _, _ = pr.observe(&o, {mask = 5, domain = 7}) }
	d: [1]pr.Distance
	_ = pr.spectrum(&o, {5}, d[:], 100)
	num(g, "runs", 2000)
	num(g, "three_repeats_taken_as_independent__decided__wrongly", [2]int{naive, naive_false})
	num(g, "three_repeats_with_the_shared_fault_declared__decided__wrongly", [2]int{aware, aware_false})
	num(g, "three_instruments__decided_correctly", two_sources)
	num(g, "distance_of_nine_repeats_on_one_instrument", d[0].low)
	must(g, naive_false > 0, "the control shows nothing: wrong independence did no harm")
	must(g, aware_false == 0 && aware == 0 && two_sources == 2000 && d[0].low == 1, "repetition was counted as independent protection")
	return g
}

ref_cover :: proc(o: ^pr.Observer, q: u64, menu: []pr.Probe, k: int) -> int {
	best := BIG
	for s in 0..<1 << uint(len(menu)) {
		c := 0
		for p, i in menu { if (s >> uint(i)) & 1 != 0 { c += int(p.cost) } }
		if c >= best { continue }
		w := o^
		for p, i in menu { if (s >> uint(i)) & 1 != 0 { w.obs[w.count] = {mask = p.mask, domain = p.domain, state = .LIVE}; w.count += 1 } }
		if ref_distance(&w, q) >= 2 * k + 1 { best = c }
	}
	return best
}

g13 :: proc() -> ^Gate {
	g := gate_make("G13", "Exact fortification parity")
	r := seed(13)
	wrong, feasible, impossible, invalid := 0, 0, 0, 0
	for t in 0..<300 {
		n := 2 + pr.rng_below(&r, 3)
		o, _, _ := noisy_observer(&r, n, pr.rng_below(&r, 4), 1, 0)
		for &y in o.obs { y.domain += 32 }
		menu := random_menu(&r, n, 5 + pr.rng_below(&r, 6)); defer delete(menu)
		if t % 3 == 0 { for &p in menu { p.domain = p.domain >> 1 } } // pairs share a fault
		if t % 5 == 0 && o.count > 0 { menu[0].domain = 32 }          // one shares it with what is already there
		q := nonzero(&r, n)
		k := 1 if t % 4 != 3 else 0
		want_ := ref_cover(&o, q, menu, k)
		why := pr.fort_linear(&W.fort, &o, {q}, menu, k)
		p: pr.Fort_Plan = {outcome = why}
		if why == .RESOLVED { p = pr.fort_exact(&W.fort, 1 << 26) }
		if want_ == BIG { impossible += 1; if p.outcome != .STRUCTURALLY_UNOBSERVABLE { wrong += 1 }; continue }
		feasible += 1
		if p.outcome != .ACQUIRABLE || !p.exact || int(p.cost) != want_ { wrong += 1; continue }
		w := o
		for z := p.chosen; z != 0; z &= z - 1 { i := pr.low(z); w.obs[w.count] = {mask = menu[i].mask, domain = menu[i].domain, state = .LIVE}; w.count += 1 }
		pr.observer_rebuild(&w)
		d: [1]pr.Distance
		_ = pr.spectrum(&w, {q}, d[:], 1 << 20)
		if int(d[0].low) < 2 * k + 1 { invalid += 1 }
	}
	num(g, "problems_against_all_subsets", 300)
	num(g, "feasible__impossible", [2]int{feasible, impossible})
	num(g, "wrong_cost", wrong)
	num(g, "plans_whose_recomputed_distance_is_too_small", invalid)
	must(g, wrong == 0 && invalid == 0 && feasible > 100 && impossible > 20, "exact fortification differs from the listing")
	return g
}

g14 :: proc() -> ^Gate {
	g := gate_make("G14", "Approximate fortification economics")
	r := seed(14)
	raw, fixed, exact, work_g, work_e, runs, cut, bad := 0, 0, 0, 0, 0, 0, 0, 0
	for _ in 0..<150 {
		n := 5
		o: pr.Observer
		_ = pr.observer_init(&o, n)
		menu := random_menu(&r, n, 18); defer delete(menu)
		if pr.fort_linear(&W.fort, &o, {nonzero(&r, n)}, menu, 1) != .RESOLVED { continue }
		a := pr.fort_greedy(&W.fort, false)
		if a.outcome != .ACQUIRABLE { continue }
		b := pr.fort_greedy(&W.fort)
		c := pr.fort_exact(&W.fort, 1 << 26)
		s := pr.fort_exact(&W.fort, 200)
		runs += 1
		raw += int(a.cost); fixed += int(b.cost); exact += int(c.cost)
		work_g += b.work; work_e += c.work
		if !c.exact || c.cost > b.cost || b.cost > a.cost { bad += 1 }
		if !s.exact { cut += 1 }
		if s.low > c.cost || s.cost < c.cost { bad += 1 }
	}
	num(g, "problems", runs)
	num(g, "total_cost__greedy__greedy_with_repair__exact", [3]int{raw, fixed, exact})
	num(g, "work__greedy_with_repair__exact", [2]int{work_g, work_e})
	num(g, "searches_cut_short__bounds_held", [2]int{cut, cut if bad == 0 else -1})
	must(g, bad == 0 && runs > 100, "costs are out of order or a bound failed")
	must(g, exact < raw, "exact planning never beat the greedy rule")
	return g
}
