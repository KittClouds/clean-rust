package prismatic_gates

import pr "../src"

machine_random :: proc(r: ^pr.Rng, states, inputs, outputs: int) -> (m: pr.Machine) {
	m.states, m.inputs = u8(states), u8(inputs)
	for u in 0..<inputs { for s in 0..<states { m.next[u][s], m.out[u][s] = u8(pr.rng_below(r, states)), u8(pr.rng_below(r, outputs)) } }
	return m
}

// The same behaviour under other names, with some states split in two.
machine_alias :: proc(r: ^pr.Rng, m: ^pr.Machine, extra: int) -> (o: pr.Machine, name: [64]u8) {
	n := int(m.states)
	of: [64]int // state of the alias -> original
	for i in 0..<n { of[i] = i }
	for i in n..<n + extra { of[i] = pr.rng_below(r, n) }
	t := n + extra
	for i := t - 1; i > 0; i -= 1 { j := pr.rng_below(r, i + 1); of[i], of[j] = of[j], of[i] }
	o.states, o.inputs = u8(t), m.inputs
	for i in 0..<t { name[of[i]] = u8(i) }
	for u in 0..<int(m.inputs) { for i in 0..<t {
		o.out[u][i] = m.out[u][of[i]]
		goal := int(m.next[u][of[i]])
		k := pr.rng_below(r, t)
		for of[k] != goal { k = (k + 1) % t }
		o.next[u][i] = u8(k)
	} }
	return
}

// Steps until the outputs of each pair of states can first differ, by plain relaxation. BIG = never.
ref_split :: proc(x, y: ^pr.Machine, price: []u32) -> (d: [64][64]int) {
	for &a in d { for &v in a { v = BIG } }
	for changed := true; changed; {
		changed = false
		for s in 0..<int(x.states) { for t in 0..<int(y.states) { for u in 0..<int(x.inputs) {
			c := int(price[u])
			v := c if x.out[u][s] != y.out[u][t] || x.next[u][s] == pr.UNSET else (BIG if d[x.next[u][s]][y.next[u][t]] == BIG else c + d[x.next[u][s]][y.next[u][t]])
			if v < d[s][t] { d[s][t] = v; changed = true }
		} } }
	}
	return d
}

ONE := [8]u32{1, 1, 1, 1, 1, 1, 1, 1}

g21 :: proc() -> ^Gate {
	g := gate_make("G21", "Behavioral equivalence verification")
	r := seed(21)
	wrong_bfs, wrong_ref, bad_cert, bad_replay, equal, differ, stopped, work_b, work_r := 0, 0, 0, 0, 0, 0, 0, 0, 0
	for t in 0..<600 {
		n := 2 + pr.rng_below(&r, 10)
		x := machine_random(&r, n, 1 + pr.rng_below(&r, 3), 2)
		y, name := machine_alias(&r, &x, pr.rng_below(&r, 5))
		a := pr.rng_below(&r, n)
		b := int(name[a])
		if t % 3 == 1 { u := pr.rng_below(&r, int(x.inputs)); s := pr.rng_below(&r, int(y.states)); y.out[u][s] ~= 1 }
		if t % 3 == 2 { y = machine_random(&r, n, int(x.inputs), 2); b = pr.rng_below(&r, n) }
		d := ref_split(&x, &y, ONE[:])
		same := d[a][b] == BIG
		if same { equal += 1 } else { differ += 1 }
		e := pr.separate(&x, &y, pr.bit(a), pr.bit(b), &W.cmp, 1 << 30)
		work_b += e.work
		if (e.outcome == .RESOLVED) != same { wrong_bfs += 1 }
		if e.outcome == .RESOLVED && !pr.separate_verify(&x, &y, pr.bit(a), pr.bit(b), &W.cmp.seen) { bad_cert += 1 }
		if e.outcome == .AMBIGUOUS && !pr.machine_replay(&x, &y, u8(a), u8(b), W.cmp.path[:e.length]) { bad_replay += 1 }
		c: pr.Classes
		if !pr.refine(&x, &y, &c) || (c.of[a] == c.of[n + b]) != same { wrong_ref += 1 }
		work_r += c.work
		if same { // a certificate with one pair removed must fail
			seen := W.cmp.seen
			for &v in seen { if v != 0 { v &= v - 1; break } }
			if pr.separate_verify(&x, &y, pr.bit(a), pr.bit(b), &seen) && x.states > 1 { bad_cert += 1 }
			if s := pr.separate(&x, &y, pr.bit(a), pr.bit(b), &W.cmp, 0); s.outcome == .RESOLVED && s.work > int(x.inputs) { bad_cert += 1 } else if s.outcome == .BUDGET_EXHAUSTED { stopped += 1 }
			path: [6]u8
			if w := pr.separate_words(&x, &y, u8(a), u8(b), 4, path[:], 1 << 20); w.outcome == .AMBIGUOUS || (w.outcome == .RESOLVED && int(x.states) + int(y.states) > 5) { bad_cert += 1 }
		}
	}
	num(g, "machine_pairs__equivalent__different", [2]int{equal, differ})
	num(g, "wrong__product_search__partition_refinement", [2]int{wrong_bfs, wrong_ref})
	num(g, "bad_certificates__bad_replays", [2]int{bad_cert, bad_replay})
	num(g, "searches_stopped_early_and_left_open", stopped)
	num(g, "work__product_search__partition_refinement", [2]int{work_b, work_r})
	must(g, wrong_bfs + wrong_ref + bad_cert + bad_replay == 0, "an equivalence claim is wrong")
	must(g, equal > 150 && differ > 150 && stopped > 50, "a case was hardly tested")
	return g
}

g22 :: proc() -> ^Gate {
	g := gate_make("G22", "Shortest distinguishing experiment parity")
	r := seed(22)
	wrong, cost_wrong, set_wrong, word_wrong, longest, bad_replay := 0, 0, 0, 0, 0, 0
	for _ in 0..<400 {
		n := 2 + pr.rng_below(&r, 8)
		x := machine_random(&r, n, 2, 2)
		y, name := machine_alias(&r, &x, pr.rng_below(&r, 3))
		y.out[pr.rng_below(&r, 2)][pr.rng_below(&r, int(y.states))] ~= 1
		a := pr.rng_below(&r, n)
		b := int(name[a])
		price := [2]u32{u32(1 + pr.rng_below(&r, 9)), u32(1 + pr.rng_below(&r, 9))}
		d, c := ref_split(&x, &y, ONE[:]), ref_split(&x, &y, price[:])
		e := pr.separate(&x, &y, pr.bit(a), pr.bit(b), &W.cmp, 1 << 30)
		if (e.length if e.outcome == .AMBIGUOUS else BIG) != d[a][b] { wrong += 1 }
		f := pr.separate_weighted(&x, &y, pr.bit(a), pr.bit(b), price[:], &W.cmp, 1 << 30)
		if (f.cost if f.outcome == .AMBIGUOUS else BIG) != c[a][b] { cost_wrong += 1 }
		if f.outcome == .AMBIGUOUS { v := 0; for u in W.cmp.path[:f.length] { v += int(price[u]) }; if v != f.cost || !pr.machine_replay(&x, &y, u8(a), u8(b), W.cmp.path[:f.length]) { bad_replay += 1 } }
		path: [10]u8
		w := pr.separate_words(&x, &y, u8(a), u8(b), 10, path[:], 1 << 24)
		if d[a][b] <= 10 && (w.outcome != .AMBIGUOUS || w.length != d[a][b]) { word_wrong += 1 }
		// unknown starts
		ia, ib := nonzero(&r, n), nonzero(&r, int(y.states))
		best := BIG
		for p in 0..<n { for q in 0..<int(y.states) { if (ia >> uint(p)) & 1 != 0 && (ib >> uint(q)) & 1 != 0 { best = min(best, d[p][q]) } } }
		s := pr.separate(&x, &y, ia, ib, &W.cmp, 1 << 30)
		if (s.length if s.outcome == .AMBIGUOUS else BIG) != best || (s.outcome == .AMBIGUOUS && !pr.machine_replay(&x, &y, s.a, s.b, W.cmp.path[:s.length])) { set_wrong += 1 }
	}
	// combination locks: only one exact input word of full length shows the difference
	locks, lock_wrong, word_work, bfs_work := 0, 0, 0, 0
	for n in 2..<33 {
		x: pr.Machine
		x.states, x.inputs = u8(n), 2
		for s in 0..<n { k := pr.rng_below(&r, 2); x.next[k][s] = u8(min(s + 1, n - 1)); x.next[1 - k][s] = 0; if s == n - 1 { x.out[k][s] = 1 } }
		y := x
		for u in 0..<2 { y.out[u][n - 1] = 0 }
		e := pr.separate(&x, &y, 1, 1, &W.cmp, 1 << 30)
		locks += 1
		longest = max(longest, e.length)
		bfs_work += e.work
		if e.outcome != .AMBIGUOUS || e.length != n || !pr.machine_replay(&x, &y, 0, 0, W.cmp.path[:e.length]) { lock_wrong += 1 }
		if n <= 14 { path: [14]u8; word_work += pr.separate_words(&x, &y, 0, 0, n, path[:], 1 << 30).work }
	}
	num(g, "pairs", 400)
	num(g, "wrong__fewest_steps__least_cost__unknown_starts__word_listing__replays", [5]int{wrong, cost_wrong, set_wrong, word_wrong, bad_replay})
	num(g, "combination_locks__wrong__longest_word", [3]int{locks, lock_wrong, longest})
	num(g, "work_on_locks__product_search_to_32__word_listing_to_14", [2]int{bfs_work, word_work})
	must(g, wrong + cost_wrong + set_wrong + word_wrong + bad_replay + lock_wrong == 0, "a distinguishing word is not shortest or does not work")
	return g
}

// Best adaptive worst case by plain recursion.
ref_adaptive :: proc(label: []u8, tests: []pr.World_Test, set: u32) -> int {
	first, mixed := -1, false
	for l, i in label { if (set >> uint(i)) & 1 != 0 { if first < 0 { first = int(l) } else if int(l) != first { mixed = true } } }
	if !mixed { return 0 }
	best := BIG
	for t in tests {
		worst := 0
		for o in 0..<4 {
			p := u32(0)
			for i in 0..<len(label) { if (set >> uint(i)) & 1 != 0 && int(t.reads[i]) == o { p |= 1 << uint(i) } }
			if p == set { worst = BIG; break }
			if p != 0 { worst = max(worst, ref_adaptive(label, tests, p)) }
		}
		if worst != BIG { best = min(best, worst + int(t.cost)) }
	}
	return best
}

// The same for moving systems, listing every plan of at most `left` steps.
ref_lab :: proc(l: ^pr.Lab, set: u64, left: int) -> int {
	if set == 0 { return 0 }
	n: [3]int
	for a in 0..<l.count { if (set >> uint(a)) & 1 != 0 { n[l.label[a]] += 1 } }
	if n[2] == 0 && (n[0] == 0 || n[1] == 0) { return 0 }
	if left == 0 { return BIG }
	best := BIG
	for k in 0..<l.tests {
		if (l.usable >> uint(k)) & 1 == 0 || set & l.unsafe_[k] != 0 { continue }
		worst := 0
		for o in 0..<8 {
			p: u64
			for a in 0..<l.count { if (set >> uint(a)) & 1 != 0 && int(l.out[k][a]) == o { p |= pr.bit(int(l.go[k][a])) } }
			if p != 0 { worst = max(worst, ref_lab(l, p, left - 1)) }
			if worst == BIG { break }
		}
		if worst != BIG { best = min(best, worst + int(l.cost[k])) }
	}
	return best
}

g23 :: proc() -> ^Gate {
	g := gate_make("G23", "Adaptive experiment planning")
	r := seed(23)
	wrong, runs, hopeless, exact, fixed, greedy, ahead, bad_run := 0, 0, 0, 0, 0, 0, 0, 0
	for _ in 0..<300 {
		n := 4 + pr.rng_below(&r, 4)
		label := make([]u8, n); defer delete(label)
		for &l in label { l = u8(pr.rng_below(&r, n)) }
		tests := make([]pr.World_Test, 6); defer delete(tests)
		for &t in tests { t.cost = u32(1 + pr.rng_below(&r, 6)); for i in 0..<n { t.reads[i] = u8(pr.rng_below(&r, 2 + pr.rng_below(&r, 2))) } }
		all := u32(1) << uint(n) - 1
		_, _ = pr.static_exact(label, tests, &W.stat)
		want_ := ref_adaptive(label, tests, all)
		if (BIG if W.stat.cost[all] == pr.FAR else int(W.stat.cost[all])) != want_ { wrong += 1 }
		f := pr.static_fixed(&W.fort, label, tests, 1 << 24)
		if want_ == BIG { hopeless += 1; if f.outcome != .STRUCTURALLY_UNOBSERVABLE { wrong += 1 }; continue }
		runs += 1
		exact += want_
		fixed += int(f.cost)
		if int(f.cost) < want_ || !f.exact { wrong += 1 }
		// worst case of each rule, by playing it out in every world
		play :: proc(label: []u8, tests: []pr.World_Test, all: u32, how: int) -> (worst: int, ok: bool) {
			for w in 0..<len(label) {
				set, c := all, 0
				for step := 0; !pr.agreed(label, set); step += 1 {
					k := -1
					switch how { case 0: k = int(W.stat.pick[set]); case 1: k = pr.static_greedy(label, tests, set); case 2: _, k = pr.static_ahead(label, tests, set, 2) }
					if k < 0 || k == 255 || step > 20 { return 0, false }
					c += int(tests[k].cost)
					p := u32(0)
					for i in 0..<len(label) { if (set >> uint(i)) & 1 != 0 && tests[k].reads[i] == tests[k].reads[w] { p |= 1 << uint(i) } }
					set = p
				}
				if (set >> uint(w)) & 1 == 0 { return 0, false }
				worst = max(worst, c)
			}
			return worst, true
		}
		a, ok := play(label, tests, all, 0)
		if !ok || a != want_ { bad_run += 1 }
		b, ok2 := play(label, tests, all, 1)
		c, ok3 := play(label, tests, all, 2)
		if !ok2 || !ok3 || b < want_ || c < want_ { bad_run += 1 }
		greedy += b
		ahead += c
	}
	// systems that move when touched, unknown start
	moving, move_wrong, proven, no_plan, unknown_start := 0, 0, 0, 0, 0
	for t in 0..<300 {
		ms: [3]pr.Machine
		for &m in ms { m = machine_random(&r, 4, 2, 2) }
		if t % 4 == 0 { ms[1] = ms[0] } // indistinguishable for good
		now: [pr.MODELS]u64
		for i in 0..<3 { now[i] = 1 if t % 2 == 0 else nonzero(&r, 4) }
		if t % 2 != 0 { unknown_start += 1 }
		tests: [4]pr.Experiment
		for &e, k in tests { e = {cost = u32(1 + pr.rng_below(&r, 5)), act = u8(k) if k < 2 else pr.NO_READING, mask = 0 if k < 2 else u64(k - 1), flags = pr.EXP_AUTHORIZED | pr.EXP_AVAILABLE} }
		start, why := pr.lab_build(&W.lab, ms[:], now, tests[:3 + t % 2], 0, false)
		if why != .RESOLVED { move_wrong += 1; continue }
		for a in 0..<W.lab.count { W.lab.label[a] = u8(1 if W.lab.model[a] == 0 else 0) if t % 3 != 0 else W.lab.state[a] & 1 }
		moving += 1
		v, k, how := pr.lab_plan(&W.lab, start, 4, 4, 1 << 24)
		w := ref_lab(&W.lab, start, 4)
		if (BIG if v == pr.FAR else int(v)) != w || W.lab.short { move_wrong += 1 }
		if v != pr.FAR && (how == .ACQUIRABLE) != (k >= 0) { move_wrong += 1 }
		if how == .STRUCTURALLY_UNOBSERVABLE { proven += 1; if ref_lab(&W.lab, start, 5) != BIG { move_wrong += 1 } }
		if how == .BUDGET_EXHAUSTED { no_plan += 1 }
		if t % 12 == 4 && how != .STRUCTURALLY_UNOBSERVABLE { move_wrong += 1 } // identical twins with different labels
	}
	num(g, "still_worlds__identifiable__hopeless", [2]int{runs, hopeless})
	num(g, "wrong_plans__wrong_playouts", [2]int{wrong, bad_run})
	num(g, "worst_case_cost__adaptive_exact__fixed_exact__greedy__two_ahead", [4]int{exact, fixed, greedy, ahead})
	num(g, "moving_systems__wrong__with_unknown_start", [3]int{moving, move_wrong, unknown_start})
	num(g, "no_plan_exists__proven__or_only_none_within_4_steps", [2]int{proven, no_plan})
	must(g, wrong == 0 && bad_run == 0 && move_wrong == 0, "a plan differs from the listing of all plans")
	must(g, exact < fixed, "adapting never paid")
	must(g, proven > 10, "impossibility was never proven")
	return g
}

// --- moving beliefs ---

// Every history kept separately: state, mechanism, faults, changes, broken instrument.
Path :: struct { m, s, f, c, j: u8 }
Ref :: map[Path]bool

ref_prior :: proc(models: []pr.Machine, start: u64) -> (h: Ref) { for m, i in models { for s in 0..<int(m.states) { if (start >> uint(s)) & 1 != 0 { h[{u8(i), u8(s), 0, 0, 0}] = true } } }; return }

ref_step :: proc(h: ^Ref, models: []pr.Machine, w: ^pr.Weather, act: int, mask: u64, seen, inst: u8) {
	mid: Ref
	for p in h {
		m := &models[p.m]
		o := u8(pr.par(mask & u64(p.s))) if act < 0 else m.out[act][p.s]
		t := p.s if act < 0 else m.next[act][p.s]
		if seen == pr.NO_READING || o == seen || p.j == inst { mid[{p.m, t, p.f, p.c, p.j}] = true; continue }
		if p.f < w.faults { mid[{p.m, t, p.f + 1, p.c, p.j}] = true }
		if p.j == 0 && (w.breakable >> (inst - 1)) & 1 != 0 { mid[{p.m, t, p.f, p.c, inst}] = true }
	}
	delete(h^)
	h^ = {}
	for p in mid {
		h[p] = true
		if p.c >= w.shifts { continue }
		for s in 0..<int(models[p.m].states) {
			ok := bool(w.anywhere)
			for q in w.pattern[:w.patterns] { if p.s ~ q == u8(s) { ok = true } }
			if ok { h[{p.m, u8(s), p.f, p.c + 1, p.j}] = true }
		}
		for k in 0..<len(models) { if (w.switches[p.m] >> uint(k)) & 1 != 0 { h[{u8(k), p.s, p.f, p.c + 1, p.j}] = true } }
	}
	delete(mid)
}

ref_union :: proc(h: ^Ref) -> (s: [pr.MODELS]u64) { for p in h { s[p.m] |= pr.bit(int(p.s)) }; return }

World :: struct { m, s: int, f, c: int, broken: u8 }

// The true system takes one step under the stated weather and answers.
world_step :: proc(w: ^World, r: ^pr.Rng, models: []pr.Machine, z: ^pr.Weather, act: int, mask: u64, inst: u8, trouble: int) -> (seen: u8) {
	m := &models[w.m]
	seen = u8(pr.par(mask & u64(w.s))) if act < 0 else m.out[act][w.s]
	if w.broken == 0 && inst > 0 && (z.breakable >> (inst - 1)) & 1 != 0 && chance(r, trouble, 200) { w.broken = inst }
	if w.broken == inst && inst > 0 { seen = u8(pr.rng_below(r, 2)) } else if w.f < int(z.faults) && chance(r, trouble, 100) { w.f += 1; seen ~= 1 }
	if act >= 0 { w.s = int(m.next[act][w.s]) }
	if w.c < int(z.shifts) && chance(r, trouble, 100) {
		w.c += 1
		if z.switches[w.m] != 0 && chance(r, 1, 2) { for { k := pr.rng_below(r, len(models)); if (z.switches[w.m] >> uint(k)) & 1 != 0 { w.m = k; break } } } else if z.anywhere { w.s = pr.rng_below(r, int(m.states)) } else if z.patterns > 0 { w.s ~= int(z.pattern[pr.rng_below(r, int(z.patterns))]) }
	}
	return seen
}

weather_random :: proc(r: ^pr.Rng, models: int) -> (w: pr.Weather) {
	w.faults, w.shifts = u8(pr.rng_below(r, 3)), u8(pr.rng_below(r, 3))
	w.anywhere = b8(chance(r, 1, 4))
	w.breakable = u8(pr.rng_below(r, 8))
	w.patterns = u8(pr.rng_below(r, 3))
	for &p in w.pattern { p = u8(1 + pr.rng_below(r, 7)) }
	for i in 0..<models { w.switches[i] = u16(pr.rng_below(r, 1 << uint(models))) & ~u16(pr.bit(i)) if chance(r, 1, 2) else 0 }
	return
}

g24 :: proc() -> ^Gate {
	g := gate_make("G24", "Dynamic belief-state parity")
	r := seed(24)
	updates, wrong, lost, replay_wrong, epoch_wrong, empty := 0, 0, 0, 0, 0, 0
	for _ in 0..<250 {
		ms: [3]pr.Machine
		for &m in ms { m = machine_random(&r, 8, 2, 2) }
		w := weather_random(&r, 3)
		b, b2: pr.Belief
		start := nonzero(&r, 8)
		pr.belief_prior(&b, ms[:], 7, start)
		h := ref_prior(ms[:], start)
		log: pr.History
		x := World{m = pr.rng_below(&r, 3)}
		for { x.s = pr.rng_below(&r, 8); if (start >> uint(x.s)) & 1 != 0 { break } }
		honest := chance(&r, 4, 5)
		for _ in 0..<10 {
			updates += 1
			act := pr.rng_below(&r, 4) - 2
			mask := nonzero(&r, 3)
			inst := u8(1 + pr.rng_below(&r, 3))
			seen := world_step(&x, &r, ms[:], &w, act, mask, inst, 25)
			if !honest { seen = u8(pr.rng_below(&r, 2)) }
			if act >= 0 && chance(&r, 1, 8) { seen = pr.NO_READING }
			if act >= 0 { _ = pr.belief_act(&b, ms[:], &w, act, seen, inst); pr.history_add(&log, {act = u8(act), value = seen, instrument = inst}) } else { _ = pr.belief_read(&b, ms[:], &w, mask, seen, inst); pr.history_add(&log, {act = pr.NO_READING, mask = mask, value = seen, instrument = inst}) }
			ref_step(&h, ms[:], &w, act, mask, seen, inst)
			if pr.belief_states(&b) != ref_union(&h) || pr.belief_empty(&b) != (len(h) == 0) { wrong += 1 }
			if honest && (pr.belief_states(&b)[x.m] >> uint(x.s)) & 1 == 0 { lost += 1 }
			if len(h) == 0 { empty += 1; break }
		}
		_ = pr.belief_replay(&b2, ms[:], 7, &w, &log, pr.EVENTS, start)
		if b2 != b { replay_wrong += 1 }
		_ = pr.belief_replay(&b2, ms[:], 7, &w, &log, 4, start) // expired evidence may only widen the belief
		s, s2 := pr.belief_states(&b), pr.belief_states(&b2)
		for v, i in s { if v & ~s2[i] != 0 { replay_wrong += 1 } }
		old := pr.belief_states(&b)
		pr.belief_epoch(&b)
		if pr.belief_states(&b) != old { epoch_wrong += 1 }
		delete(h)
	}
	num(g, "updates_against_listed_histories", updates)
	num(g, "different_beliefs", wrong)
	num(g, "true_state_lost", lost)
	num(g, "wrong__replays__epochs", [2]int{replay_wrong, epoch_wrong})
	num(g, "beliefs_that_ran_empty", empty)
	must(g, wrong + lost + replay_wrong + epoch_wrong == 0, "the packed belief differs from the listed histories")
	must(g, empty > 5 && updates > 1500, "a case was hardly tested")
	return g
}

Tally :: struct { decided, wrong, open, empty, truth_out: int }

// Follows one hidden system with several beliefs at once and asks after every step for one state bit.
follow :: proc(r: ^pr.Rng, truth: pr.Weather, believed: []pr.Weather, tally: []Tally, runs, steps, from: int, extra: []Tally) {
	truth := truth
	for _ in 0..<runs {
		m := [1]pr.Machine{{states = 16, inputs = 1}}
		for s in 0..<16 { m[0].next[0][s] = u8((s * 5 + 3) & 15) } // known motion, no output
		x := World{s = pr.rng_below(r, 16)}
		b := make([]pr.Belief, len(believed)); defer delete(b)
		for &v in b { pr.belief_prior(&v, m[:], 1, 0xFFFF) }
		log: pr.History
		reset, slide: pr.Belief
		pr.belief_prior(&reset, m[:], 1, 0xFFFF)
		calm: pr.Weather
		for t in 0..<steps {
			mask := nonzero(r, 4)
			seen := world_step(&x, r, m[:], &truth, -1, mask, 1, 12)
			for &v, i in b { w := believed[i]; _ = pr.belief_read(&v, m[:], &w, mask, seen, 1) }
			_ = pr.belief_read(&reset, m[:], &calm, mask, seen, 1)
			if pr.belief_empty(&reset) { pr.belief_prior(&reset, m[:], 1, 0xFFFF); _ = pr.belief_read(&reset, m[:], &calm, mask, seen, 1) }
			pr.history_add(&log, {act = pr.NO_READING, mask = mask, value = seen, instrument = 1})
			_ = pr.belief_replay(&slide, m[:], 1, &calm, &log, 6, 0xFFFF)
			judge_ :: proc(v: ^pr.Belief, x: World, t: ^Tally) {
				o, y := pr.belief_decide(v, {0 = 0xAAAA})
				if (pr.belief_states(v)[0] >> uint(x.s)) & 1 == 0 { t.truth_out += 1 }
				#partial switch o { case .RESOLVED: t.decided += 1; if int(y) != x.s & 1 { t.wrong += 1 }; case .AMBIGUOUS: t.open += 1; case: t.empty += 1 }
			}
			if t >= from {
				for &v, i in b { judge_(&v, x, &tally[i]) }
				if extra != nil { judge_(&reset, x, &extra[0]); judge_(&slide, x, &extra[1]) }
			}
		}
	}
}

show_tally :: proc(g: ^Gate, name: string, t: Tally) { row(g, name, {t.decided, t.wrong, t.open, t.empty, t.truth_out}) }

g25 :: proc() -> ^Gate {
	g := gate_make("G25", "Fault/change ambiguity preservation")
	r := seed(25)
	truth := pr.Weather{faults = 1, shifts = 1, anywhere = true}
	views := []pr.Weather{truth, {faults = 1}, {shifts = 1, anywhere = true}, {}}
	t: [4]Tally
	x: [2]Tally
	early: [1]Tally
	follow(&r, truth, views[:1], early[:], 250, 10, 0, nil)
	follow(&r, truth, views, t[:], 250, 16, 6, x[:])
	num(g, "columns", "decided, wrong, open, no state left, true state excluded")
	show_tally(g, "one_fault_and_one_change_allowed__readings_1_to_10", early[0])
	show_tally(g, "one_fault_and_one_change_allowed", t[0])
	show_tally(g, "faults_only", t[1])
	show_tally(g, "changes_only", t[2])
	show_tally(g, "static_and_trusting", t[3])
	show_tally(g, "reset_when_contradicted", x[0])
	show_tally(g, "last_six_readings_only", x[1])
	num(g, "still_open_under_the_joint_model__per_thousand", milli(t[0].open, t[0].open + t[0].decided))
	must(g, t[0].wrong == 0 && t[0].truth_out == 0, "the joint model excluded the truth")
	must(g, t[1].wrong + t[2].wrong + t[3].wrong + x[0].wrong + x[1].wrong > 0, "the narrower models did no harm, so the control shows nothing")
	must(g, early[0].wrong + early[0].truth_out == 0 && milli(early[0].open, 2500) > 900 && t[0].open > t[0].decided, "the inherited ambiguity is gone without a reason")
	return g
}

g26 :: proc() -> ^Gate {
	g := gate_make("G26", "Structured-transition rescue")
	r := seed(26)
	num(g, "columns", "decided, wrong, open, no state left, true state excluded")
	free := pr.Weather{faults = 1, shifts = 1, anywhere = true}
	few := pr.Weather{faults = 1, shifts = 1, patterns = 2, pattern = {0 = 6, 1 = 8}}
	a, b, c: [1]Tally
	follow(&r, free, {free}, a[:], 250, 16, 6, nil)
	follow(&r, few, {few}, b[:], 250, 16, 6, nil)
	follow(&r, few, {free}, c[:], 250, 16, 6, nil)
	show_tally(g, "change_to_anywhere", a[0])
	show_tally(g, "change_by_one_of_two_known_patterns", b[0])
	show_tally(g, "known_patterns_but_not_used", c[0])
	// the moment of change is announced, what changed is not
	d: Tally
	m := [1]pr.Machine{{states = 16, inputs = 1}}
	for _ in 0..<250 {
		x := World{s = pr.rng_below(&r, 16)}
		v: pr.Belief
		pr.belief_prior(&v, m[:], 1, 0xFFFF)
		quiet := pr.Weather{faults = 1}
		for t in 0..<20 {
			if t == 10 {
				x.s = pr.rng_below(&r, 16) if chance(&r, 1, 2) else x.s
				pr.belief_epoch(&v)
				_ = pr.belief_change(&v, m[:], &free)
				pr.belief_epoch(&v)
				x.f = 0
			}
			mask := nonzero(&r, 4)
			seen := world_step(&x, &r, m[:], &quiet, -1, mask, 1, 12)
			_ = pr.belief_read(&v, m[:], &quiet, mask, seen, 1)
			if t % 10 < 6 { continue }
			o, y := pr.belief_decide(&v, {0 = 0xAAAA})
			if (pr.belief_states(&v)[0] >> uint(x.s)) & 1 == 0 { d.truth_out += 1 }
			if o == .RESOLVED { d.decided += 1; if int(y) != x.s & 1 { d.wrong += 1 } } else if o == .AMBIGUOUS { d.open += 1 } else { d.empty += 1 }
		}
	}
	show_tally(g, "anywhere_but_announced", d)
	rate :: proc(t: Tally) -> int { return milli(t.decided, t.decided + t.open) }
	num(g, "decided_per_thousand__anywhere__patterns__announced", [3]int{rate(a[0]), rate(b[0]), rate(d)})
	must(g, a[0].wrong + b[0].wrong + c[0].wrong + d.wrong + b[0].truth_out + d.truth_out == 0, "a rescue excluded the truth")
	must(g, rate(b[0]) > 2 * rate(a[0]) && rate(d) > 2 * rate(a[0]), "structure did not help")
	return g
}

deed_random :: proc(r: ^pr.Rng, inputs, longest: int) -> (d: pr.Deed) { d.steps, d.authorized = u8(1 + pr.rng_below(r, longest)), 1; for i in 0..<int(d.steps) { d.act[i] = u8(pr.rng_below(r, inputs)) }; return }

// Lists every future from one start; reports whether some future keeps and some breaks the contract.
ref_futures :: proc(ms: []pr.Machine, w: ^pr.Weather, c: ^pr.Contract, d: ^pr.Deed, m, s, step, spent, used: int, keep, broke: ^bool) {
	if step == int(d.steps) { if (c.goal >> uint(s)) & 1 != 0 && used <= int(c.limit) { keep^ = true } else { broke^ = true }; return }
	u := d.act[step]
	t := int(ms[m].next[u][s])
	toll := used + int(ms[m].toll[u][s])
	if (c.forbidden >> uint(t)) & 1 != 0 { broke^ = true; return }
	ref_futures(ms, w, c, d, m, t, step + 1, spent, toll, keep, broke)
	if spent >= int(w.shifts) { return }
	for z in 0..<int(ms[m].states) {
		ok := bool(w.anywhere)
		for q in w.pattern[:w.patterns] { if t ~ int(q) == z { ok = true } }
		if !ok { continue }
		if (c.forbidden >> uint(z)) & 1 != 0 { broke^ = true; continue }
		ref_futures(ms, w, c, d, m, z, step + 1, spent + 1, toll, keep, broke)
	}
	for k in 0..<len(ms) { if (w.switches[m] >> uint(k)) & 1 != 0 { ref_futures(ms, w, c, d, k, t, step + 1, spent + 1, toll, keep, broke) } }
}

g27 :: proc() -> ^Gate {
	g := gate_make("G27", "Action certification correctness")
	r := seed(27)
	n: [pr.Ruling]int
	wrong, false_cert, bad_case, partial := 0, 0, 0, 0
	for t in 0..<3000 {
		ms: [3]pr.Machine
		for &m in ms { m = machine_random(&r, 8, 3, 2); for u in 0..<3 { for s in 0..<8 { m.toll[u][s] = u8(pr.rng_below(&r, 4)) } } }
		w: pr.Weather
		if t % 2 == 0 { w = weather_random(&r, 3); w.shifts = min(w.shifts, 1) }
		c := pr.Contract{forbidden = pick_bits(&r, 8) & pr.rng_u64(&r) & pr.rng_u64(&r), goal = pick_bits(&r, 8) | pick_bits(&r, 8) | (pick_bits(&r, 8) if t % 3 == 0 else 0), limit = u32(3 + pr.rng_below(&r, 10))}
		d := deed_random(&r, 3, 4)
		now: pr.Layers
		for _ in 0..<1 + pr.rng_below(&r, 4) { now[pr.rng_below(&r, 3)][pr.rng_below(&r, int(w.shifts) + 1)] |= pr.bit(pr.rng_below(&r, 8)) }
		keep, broke := false, false
		models := 0
		for i in 0..<3 { if now[i] != {} { models += 1 }; for k in 0..<pr.SHIFTS { for s in 0..<8 { if (now[i][k] >> uint(s)) & 1 != 0 { ref_futures(ms[:], &w, &c, &d, i, s, 0, k, 0, &keep, &broke) } } } }
		j := pr.judge(ms[:], now, d, c, &w)
		n[j.ruling] += 1
		if j.ruling != (.UNRESOLVED if keep && broke else .CERTIFIED if keep else .REJECTED) { wrong += 1 }
		if j.ruling == .CERTIFIED { if broke { false_cert += 1 }; if models > 1 { partial += 1 } }
		check :: proc(ms: []pr.Machine, w: ^pr.Weather, c: ^pr.Contract, d: ^pr.Deed, now: ^pr.Layers, x: pr.Case, keeps: bool) -> bool {
			a, b := false, false
			for k in 0..<pr.SHIFTS { if (now[x.model][k] >> x.state) & 1 != 0 { ref_futures(ms, w, c, d, int(x.model), int(x.state), 0, k, 0, &a, &b) } }
			return a if keeps else b
		}
		if j.has_keep && !check(ms[:], &w, &c, &d, &now, j.keeps, true) { bad_case += 1 }
		if j.has_break && !check(ms[:], &w, &c, &d, &now, j.breaks, false) { bad_case += 1 }
	}
	ms := [1]pr.Machine{machine_random(&r, 8, 2, 2)}
	calm: pr.Weather
	none := pr.judge(ms[:], {}, deed_random(&r, 2, 2), {goal = max(u64), limit = 1000}, &calm)
	num(g, "judgments", 3000)
	num(g, "unresolved__certified__rejected", [3]int{n[.UNRESOLVED], n[.CERTIFIED], n[.REJECTED]})
	num(g, "certified_while_several_mechanisms_were_still_possible", partial)
	num(g, "wrong_rulings__false_certifications__wrong_example_worlds", [3]int{wrong, false_cert, bad_case})
	num(g, "ruling_when_no_world_is_left", "MODEL_MISMATCH" if none.outcome == .MODEL_MISMATCH && none.ruling == .UNRESOLVED else "WRONG")
	must(g, wrong == 0 && false_cert == 0 && bad_case == 0, "a ruling differs from the listing of all futures")
	must(g, none.outcome == .MODEL_MISMATCH && none.ruling == .UNRESOLVED, "an empty belief certified an action")
	must(g, n[.CERTIFIED] > 100 && n[.REJECTED] > 100 && n[.UNRESOLVED] > 100 && partial > 30, "a case was hardly tested")
	return g
}

g28 :: proc() -> ^Gate {
	g := gate_make("G28", "Unsafe intervention refusal")
	r := seed(28)
	entered, barred, plans, held, free_plans := 0, 0, 0, 0, 0
	for _ in 0..<1500 {
		ms: [3]pr.Machine
		for &m in ms { m = machine_random(&r, 6, 3, 2) }
		now: [pr.MODELS]u64
		for i in 0..<3 { now[i] = 1 }
		tests: [4]pr.Experiment
		for &e, k in tests { e = {cost = u32(1 + pr.rng_below(&r, 5)), act = u8(k) if k < 3 else pr.NO_READING, mask = 1, flags = pr.EXP_AUTHORIZED | pr.EXP_AVAILABLE} }
		sort := pr.rng_below(&r, 3)
		tests[0].flags = pr.EXP_AVAILABLE if sort == 0 else pr.EXP_AVAILABLE | pr.EXP_AUTHORIZED | pr.EXP_IRREVERSIBLE if sort == 1 else pr.EXP_AUTHORIZED
		forbidden := pick_bits(&r, 6) & pr.rng_u64(&r) & ~u64(1)
		run :: proc(ms: []pr.Machine, now: [pr.MODELS]u64, tests: []pr.Experiment, forbidden: u64, out: ^[3]int, allow := false) -> bool {
			start, why := pr.lab_build(&W.lab, ms, now, tests, forbidden, allow)
			if why != .RESOLVED { return false }
			for a in 0..<W.lab.count { W.lab.label[a] = W.lab.model[a] & 1 }
			set := start
			_, k, how := pr.lab_plan(&W.lab, set, 4, 0, 1 << 22)
			if how != .ACQUIRABLE { return false }
			for w in 0..<3 { // follow the plan in each world
				set = start
				s := 0
				left := 4
				for left > 0 && !pr.lab_done(&W.lab, set) {
					k = -1
					best := pr.FAR
					for h in 1..=left { v, p := pr.lab_solve(&W.lab, set, h, pr.FAR); if v < best { best, k = v, p } }
					if k < 0 { break }
					t := tests[k]
					before := int(W.lab.index[w][s]) - 1 // the pair this world is in
					if before < 0 || (set >> uint(before)) & 1 == 0 { out[2] += 1; break }
					if t.act != pr.NO_READING {
						if t.flags & pr.EXP_AUTHORIZED == 0 || t.flags & pr.EXP_AVAILABLE == 0 || (t.flags & pr.EXP_IRREVERSIBLE != 0 && !allow) { out[1] += 1 }
						s = int(ms[w].next[t.act][s])
						if (forbidden >> uint(s)) & 1 != 0 { out[0] += 1 }
					}
					next: u64
					for z := set; z != 0; z &= z - 1 { a := pr.low(z); if W.lab.out[k][a] == W.lab.out[k][before] { next |= pr.bit(int(W.lab.go[k][a])) } }
					set = next
					left -= 1
				}
			}
			return true
		}
		out: [3]int
		if run(ms[:], now, tests[:], forbidden, &out) { plans += 1 }
		entered += out[0]; barred += out[1]; held += out[2]
		// without the restrictions
		for &t in tests { t.flags = pr.EXP_AUTHORIZED | pr.EXP_AVAILABLE }
		o2: [3]int
		if run(ms[:], now, tests[:], 0, &o2, true) { free_plans += 1 }
		held += o2[2]
	}
	num(g, "systems", 1500)
	num(g, "plans_found__with_limits__without", [2]int{plans, free_plans})
	num(g, "forbidden_states_entered", entered)
	num(g, "barred_experiments_used", barred)
	num(g, "plans_that_lost_the_true_world", held)
	must(g, entered == 0 && barred == 0 && held == 0, "a plan used an experiment it must not")
	must(g, plans > 100 && free_plans > plans, "the limits never mattered")
	return g
}
