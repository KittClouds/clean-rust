package prismatic_gates

import pr "../src"

// Rank by plain elimination on a copy.
ref_rank :: proc(rows: []u64) -> (rank: int) {
	a := make([]u64, len(rows)); defer delete(a)
	copy(a, rows)
	for b in 0..<64 {
		p := -1
		for i in rank..<len(a) { if (a[i] >> uint(b)) & 1 != 0 { p = i; break } }
		if p < 0 { continue }
		a[p], a[rank] = a[rank], a[p]
		for i in 0..<len(a) { if i != rank && (a[i] >> uint(b)) & 1 != 0 { a[i] ~= a[rank] } }
		rank += 1
	}
	return rank
}

live_rows :: proc(o: ^pr.Observer) -> [dynamic]u64 { r := make([dynamic]u64); for x in o.obs[:o.count] { if x.state == .LIVE { append(&r, x.mask) } }; return r }

// Every way the unrestricted states can answer: 0 none, 1 always 0, 2 always 1, 3 both.
ref_answers :: proc(o: ^pr.Observer, q: u64) -> (a: int) {
	for x in u64(0)..<pr.bit(int(o.n)) {
		ok := true
		for y in o.obs[:o.count] { if y.state == .LIVE && pr.par(y.mask & x) != u64(y.parity) { ok = false; break } }
		if ok { a |= 1 << uint(pr.par(q & x)) }
	}
	return a
}

g02 :: proc() -> ^Gate {
	g := gate_make("G02", "Incremental observation parity")
	r := seed(2)
	bad_rank, bad_state, bad_retire, bad_window, admitted, redundant, retired := 0, 0, 0, 0, 0, 0, 0
	for t in 0..<4000 {
		o, fresh: pr.Observer
		n := 1 + pr.rng_below(&r, 64)
		_ = pr.observer_init(&o, n)
		x := pick_bits(&r, n)
		for k in 0..<pr.rng_below(&r, 65) {
			m := pick_bits(&r, n)
			if t % 3 == 1 { m &= pr.rng_u64(&r) & pr.rng_u64(&r) }
			if t % 4 == 2 && o.count > 1 { m = o.obs[pr.rng_below(&r, int(o.count))].mask ~ o.obs[pr.rng_below(&r, int(o.count))].mask }
			p := u8(pr.par(m & x)) ~ u8(1 if t % 5 == 3 && chance(&r, 1, 20) else 0)
			a, _ := pr.observe(&o, {mask = m, parity = p, epoch = u32(k), domain = u8(k)})
			if a == .INDEPENDENT { admitted += 1 } else { redundant += 1 }
			if chance(&r, 1, 6) { if pr.observer_retire(&o, pr.rng_below(&r, int(o.count)), .RETIRED) { retired += 1 } }
		}
		rows := live_rows(&o); defer delete(rows)
		if pr.observer_rank(&o) != ref_rank(rows[:]) { bad_rank += 1 }
		if !pr.observer_valid(&o) { bad_state += 1 }
		check :: proc(o, fresh: ^pr.Observer, r: ^pr.Rng, n: int) -> bool {
			fresh^ = o^
			pr.observer_rebuild(fresh)
			_, a := pr.contradiction(o); _, b := pr.contradiction(fresh)
			if a != b || pr.observer_rank(o) != pr.observer_rank(fresh) { return false }
			if a { return true }
			for _ in 0..<4 { q := pick_bits(r, n); d, e := pr.target_query(o, q), pr.target_query(fresh, q); if d.outcome != e.outcome || d.value != e.value { return false } }
			return true
		}
		if !check(&o, &fresh, &r, n) { bad_retire += 1 }
		_ = pr.observer_window(&o, u32(pr.rng_below(&r, 40)))
		if !check(&o, &fresh, &r, n) || !pr.observer_valid(&o) { bad_window += 1 }
	}
	num(g, "systems", 4000)
	num(g, "independent_and_redundant_observations", [2]int{admitted, redundant})
	num(g, "retired_without_rebuilding", retired)
	num(g, "differences__rank__state__against_rebuild__after_window", [4]int{bad_rank, bad_state, bad_retire, bad_window})
	must(g, bad_rank + bad_state + bad_retire + bad_window == 0, "incremental and rebuilt observations differ")
	return g
}

g03 :: proc() -> ^Gate {
	g := gate_make("G03", "Provenance certificate validity")
	r := seed(3)
	wrong, invalid := 0, 0
	kinds: [4]int
	for _ in 0..<2000 {
		o: pr.Observer
		n := 1 + pr.rng_below(&r, 10)
		_ = pr.observer_init(&o, n)
		x := pick_bits(&r, n)
		noisy := chance(&r, 1, 3)
		for k in 0..<pr.rng_below(&r, 16) { m := pick_bits(&r, n); _, _ = pr.observe(&o, {mask = m, parity = u8(pr.par(m & x)) ~ u8(1 if noisy && chance(&r, 1, 8) else 0), domain = u8(k)}) }
		for _ in 0..<2 {
			q := pick_bits(&r, n)
			d := pr.target_query(&o, q)
			a := ref_answers(&o, q)
			kinds[a] += 1
			#partial switch d.outcome {
			case .RESOLVED: if a != 1 << d.value { wrong += 1 }; if !pr.verify_support(&o, q, d.support, d.value) { invalid += 1 }
			case .AMBIGUOUS: if a != 3 { wrong += 1 }; if !pr.verify_witness(&o, q, d.witness) { invalid += 1 }
			case .INCONSISTENT: if a != 0 { wrong += 1 }; if !pr.verify_contradiction(&o, d.support) { invalid += 1 }
			case: wrong += 1
			}
		}
	}
	num(g, "systems", 2000)
	num(g, "decisions__inconsistent__zero__one__open", kinds)
	num(g, "wrong_classifications", wrong)
	num(g, "invalid_certificates", invalid)
	must(g, wrong == 0 && invalid == 0, "a certificate or classification is wrong")
	must(g, kinds[0] > 50 && kinds[1] > 50 && kinds[2] > 50 && kinds[3] > 50, "a case was hardly tested")
	return g
}

g04 :: proc() -> ^Gate {
	g := gate_make("G04", "Nullspace witness validity")
	r := seed(4)
	bad, dims, unreal, settled := 0, 0, 0, 0
	for _ in 0..<4000 {
		o: pr.Observer
		n := 1 + pr.rng_below(&r, 64)
		_ = pr.observer_init(&o, n)
		x := pick_bits(&r, n)
		for k in 0..<pr.rng_below(&r, n + 1) { m := pick_bits(&r, n); _, _ = pr.observe(&o, {mask = m, parity = u8(pr.par(m & x)), domain = u8(k)}) }
		h: [64]u64
		d := pr.nullspace(&o, &h)
		dims += d
		if d != n - pr.observer_rank(&o) || ref_rank(h[:d]) != d { bad += 1 }
		for v in h[:d] { for y in o.obs[:o.count] { if pr.par(y.mask & v) != 0 { bad += 1 } } }
	}
	// over a restricted population a linear witness may lead to a state that cannot occur
	for _ in 0..<500 {
		n := 4 + pr.rng_below(&r, 5)
		o: pr.Observer
		_ = pr.observer_init(&o, n)
		_ = pr.pop_init(&W.s, n, false)
		for _ in 0..<6 { pr.pop_put(&W.s, pick_bits(&r, n)) }
		x := u64(0)
		for { x = pick_bits(&r, n); if pr.pop_has(&W.s, x) { break } }
		q := nonzero(&r, n)
		_ = pr.pop_init(&W.f, n, false)
		for y in u64(0)..<pr.bit(n) { if pr.par(q & y) != 0 { pr.pop_put(&W.f, y) } }
		for k in 0..<2 { m := pick_bits(&r, n); p := u8(pr.par(m & x)); _, _ = pr.observe(&o, {mask = m, parity = p, domain = u8(k)}); pr.pop_observe(&W.s, m, p) }
		d, e := pr.target_query(&o, q), pr.decide(&W.s, &W.f)
		if d.outcome == .AMBIGUOUS && !pr.pop_has(&W.s, x ~ d.witness) { unreal += 1 }
		if d.outcome == .AMBIGUOUS && e.outcome == .RESOLVED { settled += 1; if u64(e.value) != pr.par(q & x) { bad += 1 } }
		if e.outcome == .AMBIGUOUS && (!pr.pop_has(&W.s, e.u) || !pr.pop_has(&W.s, e.v) || pr.par(q & e.u) == pr.par(q & e.v)) { bad += 1 }
	}
	num(g, "systems", 4000)
	num(g, "unresolved_dimensions_checked", dims)
	num(g, "invalid", bad)
	num(g, "linear_witnesses_leading_outside_a_restricted_population__of_500", unreal)
	num(g, "decisions_the_population_settles_although_the_linear_view_cannot", settled)
	must(g, bad == 0, "a witness is invalid")
	must(g, unreal > 0 && settled > 0, "the restricted-population case was not exercised")
	return g
}

g05 :: proc() -> ^Gate {
	g := gate_make("G05", "Decision-specific identification")
	r := seed(5)
	wrong, resolved, open_dims, full := 0, 0, 0, 0
	for _ in 0..<2000 {
		o: pr.Observer
		n := 16 + pr.rng_below(&r, 49)
		_ = pr.observer_init(&o, n)
		x := pick_bits(&r, n)
		m := 2 + pr.rng_below(&r, 8)
		q: u64
		for k in 0..<m { v := pick_bits(&r, n); _, _ = pr.observe(&o, {mask = v, parity = u8(pr.par(v & x)), domain = u8(k)}); if chance(&r, 1, 2) { q ~= v } }
		d := pr.target_query(&o, q, 1)
		if d.outcome != .RESOLVED || u64(d.value) != pr.par(q & x) ~ 1 { wrong += 1; continue }
		resolved += 1
		open_dims += n - pr.observer_rank(&o)
		all := true
		for i in 0..<n { if pr.target_query(&o, pr.bit(i)).outcome != .RESOLVED { all = false; break } }
		if all { full += 1 }
	}
	o: pr.Observer
	_ = pr.observer_init(&o, 8)
	zero := pr.target_query(&o, 0, 1)
	num(g, "decisions_resolved", resolved)
	num(g, "wrong", wrong)
	num(g, "mean_state_dimensions_still_open_when_resolved", open_dims / max(resolved, 1))
	num(g, "cases_where_the_whole_state_was_known", full)
	must(g, wrong == 0 && resolved == 2000, "a decision in the observed span was not resolved correctly")
	must(g, zero.outcome == .RESOLVED && zero.value == 1, "a constant decision needs no evidence")
	return g
}

random_menu :: proc(r: ^pr.Rng, n, m: int, sparse := false) -> []pr.Probe {
	p := make([]pr.Probe, m)
	for &x, i in p {
		v := nonzero(r, n)
		if sparse { v &= pr.rng_u64(r); if v == 0 { v = pr.bit(pr.rng_below(r, n)) } }
		x = {mask = v, cost = u32(1 + pr.rng_below(r, 20)), instrument = u16(i), domain = u8(i), flags = pr.PROBE_USABLE}
	}
	return p
}

// Cheapest subset by trying all of them.
ref_plan :: proc(o: ^pr.Observer, q: u64, menu: []pr.Probe) -> int {
	rows := live_rows(o); defer delete(rows)
	base := len(rows)
	best := BIG
	for s in 0..<1 << uint(len(menu)) {
		c := 0
		for x, i in menu { if (s >> uint(i)) & 1 != 0 { c += int(x.cost) } }
		if c >= best { continue }
		resize(&rows, base)
		for x, i in menu { if (s >> uint(i)) & 1 != 0 { append(&rows, x.mask) } }
		a := ref_rank(rows[:])
		append(&rows, q)
		if ref_rank(rows[:]) == a { best = c }
	}
	return best
}

plan_settles :: proc(o: ^pr.Observer, q: u64, menu: []pr.Probe, chosen: u64) -> bool {
	t := o^
	for x, i in menu { if (chosen >> uint(i)) & 1 != 0 { _, _ = pr.observe(&t, {mask = x.mask, domain = u8(i)}) } }
	pr.observer_rebuild(&t)
	rest, _, _ := pr.basis_reduce(&t, q)
	return rest == 0
}

random_observer :: proc(r: ^pr.Rng, n, m: int) -> (o: pr.Observer, x: u64) {
	_ = pr.observer_init(&o, n)
	x = pick_bits(r, n)
	for k in 0..<m { v := pick_bits(r, n); _, _ = pr.observe(&o, {mask = v, parity = u8(pr.par(v & x)), domain = u8(k)}) }
	return
}

g06 :: proc() -> ^Gate {
	g := gate_make("G06", "Structural impossibility versus incomplete search")
	r := seed(6)
	bad, proven, denied, missing, early, sound := 0, 0, 0, 0, 0, 0
	for _ in 0..<800 {
		n := 3 + pr.rng_below(&r, 10)
		o, _ := random_observer(&r, n, pr.rng_below(&r, n))
		menu := random_menu(&r, n, 1 + pr.rng_below(&r, 8), true); defer delete(menu)
		for &x in menu { if chance(&r, 1, 5) { x.flags &= ~pr.PROBE_AVAILABLE }; if chance(&r, 1, 5) { x.flags &= ~pr.PROBE_AUTHORIZED } }
		q := nonzero(&r, n)
		p := pr.budget_plan(&o, q, menu, 1 << 40, &W.plan, 1 << 24)
		with :: proc(o: ^pr.Observer, q: u64, menu: []pr.Probe, need: u8) -> bool { c: u64; for x, i in menu { if x.flags & need == need { c |= pr.bit(i) } }; return plan_settles(o, q, menu, c) }
		usable, there, any := with(&o, q, menu, pr.PROBE_USABLE), with(&o, q, menu, pr.PROBE_AVAILABLE), with(&o, q, menu, 0)
		#partial switch p.outcome {
		case .STRUCTURALLY_UNOBSERVABLE:
			proven += 1
			if any || pr.par(q & p.witness) != 1 { bad += 1 }
			for x in menu { if pr.par(x.mask & p.witness) != 0 { bad += 1 } }
			if !pr.verify_witness(&o, q, p.witness) { bad += 1 }
		case .INSTRUMENT_UNAVAILABLE: missing += 1; if there || !any { bad += 1 }
		case .AUTHORITY_DENIED: denied += 1; if usable || !there { bad += 1 }
		case: if !usable { bad += 1 }
		}
		if usable && p.outcome == .ACQUIRABLE { // the same with almost no work allowed
			for m in ([]pr.Method{.SWEEP, .DIJKSTRA, .MEET}) {
				e := pr.budget_plan(&o, q, menu, 1 << 40, &W.plan, 3, m)
				if e.outcome != .ACQUIRABLE || e.low > p.cost || e.cost < p.cost || !plan_settles(&o, q, menu, e.chosen) { bad += 1 }
				if e.exact { if e.cost != p.cost { bad += 1 } } else { early += 1 }
				sound += 1
			}
		}
	}
	num(g, "problems", 800)
	num(g, "proven_impossible__instrument_missing__authority_missing", [3]int{proven, missing, denied})
	num(g, "searches_stopped_early_and_reported_as_bounds", [2]int{early, sound})
	num(g, "wrong_statements", bad)
	must(g, bad == 0, "an impossibility or bound is wrong")
	must(g, proven > 20 && missing > 10 && denied > 10 && early > 50, "a case was hardly tested")
	return g
}

g07 :: proc() -> ^Gate {
	g := gate_make("G07", "Minimum-cost acquisition parity")
	r := seed(7)
	wrong: [4]int
	exact, greedy := 0, 0
	for _ in 0..<600 {
		n := 3 + pr.rng_below(&r, 8)
		o, _ := random_observer(&r, n, pr.rng_below(&r, n >> 1 + 1))
		menu := random_menu(&r, n, 4 + pr.rng_below(&r, 7)); defer delete(menu)
		q := nonzero(&r, n)
		want_ := ref_plan(&o, q, menu)
		for m, k in ([4]pr.Method{.SWEEP, .DIJKSTRA, .MEET, .AUTO}) {
			p := pr.budget_plan(&o, q, menu, 1 << 40, &W.plan, 1 << 24, m)
			if want_ == BIG { if p.outcome != .STRUCTURALLY_UNOBSERVABLE { wrong[k] += 1 } } else if (p.outcome != .ACQUIRABLE && p.outcome != .RESOLVED) || int(p.cost) != want_ || !p.exact || !plan_settles(&o, q, menu, p.chosen) { wrong[k] += 1 }
		}
		if want_ != BIG { exact += want_; greedy += int(pr.budget_plan(&o, q, menu, 1 << 40, &W.plan, 1 << 24, .GREEDY).cost) }
	}
	// one probe at a time until the decision is settled, by rule
	spent: [pr.Policy]int
	taken: [pr.Policy]int
	runs, stuck := 0, 0
	for t in 0..<400 {
		n := 6 + pr.rng_below(&r, 7)
		o, x := random_observer(&r, n, 2)
		menu := random_menu(&r, n, 20, t % 2 == 0); defer delete(menu)
		q := nonzero(&r, n)
		if pr.budget_plan(&o, q, menu, 1 << 40, &W.plan, 1 << 24).outcome != .ACQUIRABLE { continue }
		runs += 1
		for how in pr.Policy {
			w := o
			used: u64
			for {
				k, why := pr.probe_pick(&w, q, menu, used, how, &r, &W.plan, 1 << 24)
				if k < 0 { if why != .RESOLVED { stuck += 1 }; break }
				used |= pr.bit(k)
				spent[how] += int(menu[k].cost)
				taken[how] += 1
				_, _ = pr.observe(&w, {mask = menu[k].mask, parity = u8(pr.par(menu[k].mask & x)), domain = u8(k)})
			}
			if d := pr.target_query(&w, q); d.outcome != .RESOLVED || u64(d.value) != pr.par(q & x) { stuck += 1 }
		}
	}
	num(g, "menus_against_all_subsets", 600)
	num(g, "differences__sweep__dijkstra__meet__automatic", wrong)
	num(g, "total_cost__exact__cheapest_basis", [2]int{exact, greedy})
	num(g, "acquisition_runs", runs)
	num(g, "spent_by_rule__random__cheapest__rank__witness__plan", [5]int{spent[.RANDOM], spent[.CHEAPEST], spent[.RANK], spent[.WITNESS], spent[.PLAN]})
	num(g, "probes_by_rule__random__cheapest__rank__witness__plan", [5]int{taken[.RANDOM], taken[.CHEAPEST], taken[.RANK], taken[.WITNESS], taken[.PLAN]})
	must(g, wrong == {} && stuck == 0, "a planner missed the optimum or a run did not settle")
	must(g, spent[.PLAN] < spent[.WITNESS] && spent[.PLAN] < spent[.RANK], "planning ahead did not pay")
	return g
}

g08 :: proc() -> ^Gate {
	g := gate_make("G08", "Budget and capacity refusal")
	r := seed(8)
	bad := 0
	o: pr.Observer
	must(g, pr.observer_init(&o, 65) == .CAPACITY_EXCEEDED && pr.observer_init(&o, 0) == .CAPACITY_EXCEEDED, "state sizes outside 1..64 must be refused")
	_ = pr.observer_init(&o, 40)
	for _ in 0..<64 { _, _ = pr.observe(&o, {mask = pick_bits(&r, 40)}) }
	keep := o
	a, _ := pr.observe(&o, {mask = 1})
	must(g, a == .REFUSED_CAPACITY && o == keep, "observation 65 must be refused and change nothing")
	_ = pr.observer_init(&o, 8)
	a, _ = pr.observe(&o, {mask = 256}); b, _ := pr.observe(&o, {mask = 1, parity = 2})
	must(g, a == .REFUSED_INPUT && b == .REFUSED_INPUT && o.count == 0, "out-of-range observations must be refused")
	limits := 0
	for _ in 0..<300 {
		w, _ := random_observer(&r, 10, 2)
		menu := random_menu(&r, 10, 14); defer delete(menu)
		q := nonzero(&r, 10)
		p := pr.budget_plan(&w, q, menu, 1 << 40, &W.plan, 1 << 24)
		if p.outcome != .ACQUIRABLE { continue }
		limits += 1
		if pr.budget_plan(&w, q, menu, p.cost, &W.plan, 1 << 24).outcome != .ACQUIRABLE { bad += 1 }
		e := pr.budget_plan(&w, q, menu, p.cost - 1, &W.plan, 1 << 24)
		if e.outcome != .BUDGET_EXHAUSTED || e.low != p.cost { bad += 1 }
	}
	// large menus: no exact method fits, so only bounds may come back
	big, _ := random_observer(&r, 60, 4)
	menu := random_menu(&r, 60, 64); defer delete(menu)
	p := pr.budget_plan(&big, 1, menu, 1 << 40, &W.plan, 1 << 24)
	must(g, !p.exact && p.low <= p.cost && (p.outcome == .ACQUIRABLE || p.outcome == .STRUCTURALLY_UNOBSERVABLE), "an oversized plan must be marked inexact")
	huge := pr.aegis_decide_states(&big, 1, 1, 100)
	must(g, huge.outcome == .RESOLVED || huge.outcome == .AMBIGUOUS || huge.outcome == .BUDGET_EXHAUSTED, "unexpected status")
	costly := []pr.Probe{{mask = 1, cost = 1 << 25, flags = 3}}
	must(g, pr.budget_plan(&big, 1, costly, 1 << 40, &W.plan, 100).outcome == .UNSUPPORTED, "costs that could overflow must be refused")
	must(g, pr.circuit_space(&W.space, 6, 6, 1 << 40) == .CAPACITY_EXCEEDED && !W.space.complete, "an overfull circuit space must say so")
	num(g, "exact_limits_tested", limits)
	num(g, "wrong_at_the_limit", bad)
	num(g, "oversized_plan__cost__proven_lower_bound", [2]u64{p.cost, p.low})
	must(g, bad == 0, "a budget limit was misjudged")
	return g
}
