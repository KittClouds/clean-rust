package prismatic_gates

import pr "../src"

g29 :: proc() -> ^Gate {
	g := gate_make("G29", "Counterexample-driven mechanism synthesis")
	r := seed(29)
	// circuits: every function of 3 inputs, and random small ones of 5
	bad, asked, guessed, table, random_, rounds, several, least_wrong := 0, 0, 0, 0, 0, 0, 0, 0
	runs := 0
	for part in 0..<2 {
		n, size := 3 + 2 * part, 6 - 3 * part
		if pr.circuit_space(&W.space, n, size, 1 << 40) != .RESOLVED { must(g, false, "the circuit space does not fit"); return g }
		// each stored circuit computes its table, from its own parts
		for c in W.space.item[:W.space.count] {
			a, b := W.space.item[c.a].table, W.space.item[c.b].table
			rows := pr.ones(1 << uint(n))
			t: u64
			#partial switch c.op { case .INPUT: for x in 0..<1 << uint(n) { t |= u64((x >> c.a) & 1) << uint(x) }; case .CONST: t = rows if c.a != 0 else 0; case .NOT: t = ~a & rows; case .AND: t = a & b; case .OR: t = a | b; case .XOR: t = a ~ b }
			if t != c.table { bad += 1 }
		}
		num(g, "functions_of_3_inputs_within_6_gates__of_256" if part == 0 else "functions_of_5_inputs_within_3_gates", W.space.count)
		for t in 0..<200 {
			truth := W.space.item[pr.rng_below(&r, W.space.count)].table
			runs += 1
			table += 1 << uint(n)
			// ask where the surviving functions disagree most
			seen, val: u64
			for step := 0; ; step += 1 {
				f := pr.circuit_fit(&W.space, seen, val)
				if f.outcome == .RESOLVED { if W.space.item[f.first].table != truth { bad += 1 }; break }
				if f.outcome != .AMBIGUOUS || f.ask < 0 || step > 64 { bad += 1; break }
				if step == 1 { several += 1 }
				seen |= pr.bit(f.ask)
				val |= truth & pr.bit(f.ask)
				asked += 1
			}
			// smallest guess, corrected by counterexamples
			seen, val = 0, 0
			for at := 0; at >= 0; {
				at = pr.circuit_guess(&W.space, seen, val, at)
				if at < 0 { bad += 1; break }
				d := W.space.item[at].table ~ truth
				if d == 0 { break }
				guessed += 1
				seen |= d & (0 - d)
				val |= truth & d & (0 - d)
			}
			// random order of guesses
			seen, val = 0, 0
			for { i := pr.rng_below(&r, W.space.count); rounds += 1; c := W.space.item[i]; if (c.table ~ val) & seen != 0 { continue }; d := c.table ~ truth; if d == 0 { break }; random_ += 1; seen |= d & (0 - d); val |= truth & d & (0 - d) }
			// four examples only: the smallest function that fits is often not the right one
			if t < 200 { seen = 0; for pr.pop(seen) < 4 { seen |= pr.bit(pr.rng_below(&r, 1 << uint(n))) }; f := pr.circuit_fit(&W.space, seen, truth & seen); if W.space.item[f.first].table != truth { least_wrong += 1; if f.outcome != .AMBIGUOUS { bad += 1 } } }
		}
	}
	num(g, "circuit_targets", runs)
	num(g, "answers_needed__best_split__counterexamples_to_smallest__to_random__whole_table", [4]int{asked, guessed, random_, table})
	num(g, "smallest_fit_to_4_examples_was_wrong", least_wrong)
	// machines from one growing trace: ask until every machine within the bound that fits behaves alike
	learned, steps, faulty, stuck, machine_bad, partial := 0, 0, 0, 0, 0, 0
	for t in 0..<150 {
		n := 2 + t % 3
		faults := 1 if t % 5 == 4 && n == 2 else 0
		truth := machine_random(&r, n, 2, 2)
		tr := pr.Trace{inputs = 2, outputs = 2}
		s := 0
		lie := 2 + pr.rng_below(&r, 6) if faults > 0 else -1
		for {
			f := pr.machine_fit(&W.mach, &tr, n, faults, 1 << 22)
			if f.outcome == .RESOLVED {
				learned += 1
				steps += tr.count
				d := ref_split(&W.mach.rival, &truth, ONE[:])
				if d[f.now][s] != BIG { machine_bad += 1 }
				if faults > 0 { faulty += 1 }
				break
			}
			if f.outcome != .AMBIGUOUS { if f.outcome == .BUDGET_EXHAUSTED { stuck += 1 } else { machine_bad += 1 }; break }
			partial += 1
			if tr.count + f.length > pr.TRACE { stuck += 1; break }
			for u in W.mach.compare.path[:f.length] { o := truth.out[u][s] ~ u8(1 if tr.count == lie else 0); tr.act[tr.count], tr.out[tr.count] = u, o; tr.count += 1; s = int(truth.next[u][s]) }
		}
	}
	num(g, "machines__learned__of_which_with_one_wrong_reading__gave_up", [3]int{learned, faulty, stuck})
	num(g, "mean_trace_length", steps / max(learned, 1))
	num(g, "learned_machines_that_later_behave_differently", machine_bad)
	num(g, "refinements", partial)
	must(g, bad == 0 && machine_bad == 0, "a synthesized mechanism is wrong although the grammar contains the truth")
	must(g, asked < table && several > 100 && learned > 100 && least_wrong > 50, "a case was hardly tested")
	return g
}

g30 :: proc() -> ^Gate {
	g := gate_make("G30", "Out-of-grammar refusal")
	r := seed(30)
	_ = pr.circuit_space(&W.space, 4, 3, 1 << 40)
	refused, inside, wrong, admitted := 0, 0, 0, 0
	for i in 0..<400 {
		t := pr.rng_u64(&r) & 0xFFFF if i % 2 == 0 else W.space.item[pr.rng_below(&r, W.space.count)].table
		has := false
		for c in W.space.item[:W.space.count] { if c.table == t { has = true } }
		if has { inside += 1 }
		seen: u64
		for step := 0; step < 17; step += 1 {
			f := pr.circuit_fit(&W.space, seen, t & seen)
			if f.outcome == .UNSUPPORTED { refused += 1; if has { wrong += 1 }; break }
			if f.outcome == .RESOLVED { // one function left: check it on the rest before believing it
				if W.space.item[f.first].table != t { admitted += 1; if has { wrong += 1 }; if pr.circuit_fit(&W.space, 0xFFFF, t).outcome != .UNSUPPORTED { wrong += 1 } else { refused += 1 } }
				break
			}
			if f.ask < 0 { wrong += 1; break }
			seen |= pr.bit(f.ask)
		}
	}
	short := pr.circuit_space(&W.space, 5, 4, 500)
	open := pr.circuit_fit(&W.space, 0xFFFF_FFFF, 0x9669_6996)
	// machines that need more states than allowed
	big, big_ok, stopped, checked := 0, 0, 0, 0
	for _ in 0..<80 {
		truth := machine_random(&r, 5, 2, 2)
		c: pr.Classes
		_ = pr.refine(&truth, &truth, &c)
		if c.count < 4 { continue }
		tr := pr.Trace{inputs = 2, outputs = 2}
		s := 0
		for i in 0..<60 { u := u8(pr.rng_below(&r, 2)); tr.act[i], tr.out[i] = u, truth.out[u][s]; s = int(truth.next[u][s]); tr.count += 1 }
		f := pr.machine_fit(&W.mach, &tr, 2, 0, 1 << 24)
		big += 1
		if f.outcome == .UNSUPPORTED { big_ok += 1 } else if f.outcome == .RESOLVED { // the one candidate left still has to survive a comparison with the machine itself
			small := W.mach.rival
			e := pr.separate(&small, &truth, pr.bit(int(f.now)), pr.bit(s), &W.cmp, 1 << 20)
			if e.outcome == .RESOLVED { big -= 1 } else if pr.machine_replay(&small, &truth, f.now, u8(s), W.cmp.path[:e.length]) { checked += 1 }
		}
		if pr.machine_fit(&W.mach, &tr, 4, 0, 20).outcome == .BUDGET_EXHAUSTED { stopped += 1 }
	}
	num(g, "circuits_within_3_gates_or_not", [2]int{inside, 400 - inside})
	num(g, "refused_as_outside__of_which_after_checking_a_last_candidate", [2]int{refused, admitted})
	num(g, "wrong_statements", wrong)
	num(g, "unfinished_space_with_no_fit_reported_as", "CAPACITY_EXCEEDED" if open.outcome == .CAPACITY_EXCEEDED else "OTHER")
	num(g, "machines_too_big_for_the_grammar__refused__refused_after_comparison", [3]int{big, big_ok, checked})
	num(g, "stopped_searches_that_did_not_claim_exhaustion", stopped)
	must(g, wrong == 0 && refused == 400 - inside && refused > 100, "a refusal or admission is wrong")
	must(g, short == .BUDGET_EXHAUSTED && open.outcome == .CAPACITY_EXCEEDED, "an unfinished search claimed the grammar was exhausted")
	must(g, big > 30 && big_ok + checked == big && stopped > 30, "a machine outside the grammar was admitted")
	return g
}

rent :: proc() -> ^Gate {
	g := gate_make("S8", "Economic dispatch and fallback")
	r := seed(80)
	// three regimes for the acquisition planner: small space, few probes in a wide space, both large
	regimes := [3][2]int{{8, 40}, {40, 22}, {16, 60}}
	titles := [3]string{"small_space", "few_probes_wide_space", "large_space_many_probes"}
	auto_, ideal := 0, 0
	for z, k in regimes {
		cost: [4]int
		used: [pr.Method]int
		for _ in 0..<40 {
			o, _ := random_observer(&r, z[0], 0)
			menu := random_menu(&r, z[0], z[1]); defer delete(menu)
			q: u64
			for i in 0..<5 { q ~= menu[i * 3].mask }
			if q == 0 { continue }
			for m, i in ([4]pr.Method{.SWEEP, .DIJKSTRA, .MEET, .AUTO}) { p := pr.budget_plan(&o, q, menu, 1 << 40, &W.plan, 1 << 26, m); if p.exact { cost[i] += p.work } else { cost[i] += 1 << 26 }; if i == 3 { used[p.method] += 1; if !p.exact { must(g, false, "automatic planning gave up although a method fits") } } }
		}
		num(g, titles[k], [7]int{cost[0], cost[1], cost[2], cost[3], used[.SWEEP], used[.DIJKSTRA], used[.MEET]})
		auto_ += cost[3]; ideal += min(cost[0], cost[1], cost[2])
	}
	num(g, "columns", "work of sweep, dijkstra, meet, automatic; then how often automatic took each")
	num(g, "automatic_against_the_best_single_choice_per_regime__per_thousand", milli(auto_, ideal))
	// fault patterns against states
	p_work, s_work, a_work := 0, 0, 0
	for t in 0..<300 {
		n := 3 + (t % 3) * 5
		o, _, _ := noisy_observer(&r, n, n + 8, 1, 1)
		q := nonzero(&r, n)
		k := 1 + t % 2
		a, b, c := pr.aegis_decide(&o, q, k, &W.fault, 1 << 24), pr.aegis_decide_states(&o, q, k, 1 << 24), pr.decide_with_faults(&o, q, k, &W.fault, 1 << 24)
		p_work += a.work; s_work += b.work; a_work += c.work
		if a.outcome != b.outcome || b.outcome != c.outcome { must(g, false, "routes disagree") }
	}
	num(g, "decoder_work__fault_patterns__states__automatic", [3]int{p_work, s_work, a_work})
	// the fault table is kept while the checks stay the same, and rebuilt when they change
	o, _, _ := noisy_observer(&r, 30, 44, 1, 0)
	W.fault.builds, W.fault.reuses = 0, 0
	for i in 0..<20 { _ = pr.aegis_decide(&o, pr.bit(i), 2, &W.fault, 1 << 24) }
	kept := [2]u32{W.fault.builds, W.fault.reuses}
	_ = pr.observer_retire(&o, 3, .RETIRED)
	_ = pr.aegis_decide(&o, 1, 2, &W.fault, 1 << 24)
	after := W.fault.builds
	num(g, "fault_table__built__reused__built_after_a_change", [3]u32{kept[0], kept[1], after})
	// refused route, then the other one: 40 unknowns never fit state listing
	wide, _, _ := noisy_observer(&r, 40, 60, 1, 0)
	x := pr.aegis_decide_states(&wide, 1, 1, 1 << 30)
	y := pr.decide_with_faults(&wide, 1, 1, &W.fault, 1 << 24)
	must(g, x.outcome == .CAPACITY_EXCEEDED && (y.outcome == .RESOLVED || y.outcome == .AMBIGUOUS), "no fallback when states cannot be listed")
	must(g, kept[0] <= 1 && kept[1] >= 19 && after == kept[0] + 1, "the fault table is not reused or not refreshed")
	// work units are not alike: a sweep step costs about a third of a shortest-path step (receipts/TOURNAMENT-ROUND1.json)
	want(g, milli(auto_, ideal) <= 1250, "automatic planning works more than a quarter above the best single choice")
	want(g, a_work * 10 <= 11 * min(p_work, s_work), "automatic decoding is not the cheapest route")
	return g
}
