package prismatic

// O11 CRUCIBLE. Which experiment next, at the least worst-case cost.

// --- worlds that do not move ---

WORLDS :: 16
World_Test :: struct { reads: [WORLDS]u8, cost: u32 } // outcome of the test in each world, below 16

Static_Scratch :: struct { cost: [1 << WORLDS]u32, pick: [1 << WORLDS]u8 }

agreed :: #force_inline proc "contextless" (label: []u8, set: u32) -> bool {
	a, b := u8(255), true
	for z := set; z != 0; z &= z - 1 { l := label[low(u64(z))]; if a == 255 { a = l } else if l != a { b = false } }
	return b
}

@(private)
answers :: #force_inline proc "contextless" (t: ^World_Test, set: u32) -> (part: [16]u32) { for z := set; z != 0; z &= z - 1 { i := low(u64(z)); part[t.reads[i] & 15] |= 1 << uint(i) }; return part }

// Cheapest worst case for every subset of worlds, small subsets first. pick 255: no test helps; cost FAR: hopeless.
static_exact :: proc "contextless" (label: []u8, tests: []World_Test, s: ^Static_Scratch) -> (work: int, outcome: Outcome) {
	n := len(label)
	if n > WORLDS || len(tests) > 64 { return 0, .CAPACITY_EXCEEDED }
	for set in u32(0)..<1 << uint(n) {
		s.cost[set], s.pick[set] = 0, 255
		if agreed(label, set) { continue }
		best := FAR
		for &t, k in tests {
			if t.cost >= best { continue }
			work += 1
			part := answers(&t, set)
			worst := u32(0)
			for p in part { if p == set { worst = FAR; break }; if p != 0 { worst = max(worst, s.cost[p]) } }
			if worst != FAR && worst + t.cost < best { best, s.pick[set] = worst + t.cost, u8(k) }
		}
		s.cost[set] = best
	}
	return
}

// Pairs of worlds that still need separating.
@(private)
open_pairs :: proc "contextless" (label: []u8, set: u32) -> (n: int) { for a := set; a != 0; a &= a - 1 { for b := a & (a - 1); b != 0; b &= b - 1 { if label[low(u64(a))] != label[low(u64(b))] { n += 1 } } }; return n }

// One step ahead: most separated pairs (in the worst answer) per cost.
static_greedy :: proc "contextless" (label: []u8, tests: []World_Test, set: u32) -> (pick: int) {
	pick = -1
	all, gain := open_pairs(label, set), 0
	for &t, k in tests {
		part := answers(&t, set)
		worst := 0
		for p in part { worst = max(worst, open_pairs(label, p)) }
		if g := all - worst; g > 0 && (pick < 0 || g * int(tests[pick].cost) > gain * int(t.cost)) { pick, gain = k, g }
	}
	if pick < 0 { // no answer shrinks in the worst case, but one may still split
		for &t, k in tests { part := answers(&t, set); hit := false; for p in part { if p == set { hit = true } }; if !hit && (pick < 0 || t.cost < tests[pick].cost) { pick = k } }
	}
	return pick
}

// Looks `depth` tests ahead and prices what is left open with the greedy rule's bound (dearest single test per
// remaining pair). depth 1 + this estimate = receding horizon when called again after every answer.
static_ahead :: proc "contextless" (label: []u8, tests: []World_Test, set: u32, depth: int) -> (cost: u32, pick: int) {
	pick = -1
	if agreed(label, set) { return 0, -1 }
	if depth == 0 { p := u32(open_pairs(label, set)); return p, -1 }
	cost = FAR
	for &t, k in tests {
		if t.cost >= cost { continue }
		part := answers(&t, set)
		worst := u32(0)
		for p in part { if p == set { worst = FAR; break }; if p != 0 { c, _ := static_ahead(label, tests, p, depth - 1); worst = max(worst, c) } }
		if worst != FAR && worst + t.cost < cost { cost, pick = worst + t.cost, k }
	}
	return
}

// Best fixed set of tests, chosen before any answer is seen.
static_fixed :: proc "contextless" (f: ^Fort, label: []u8, tests: []World_Test, budget: int) -> Fort_Plan {
	menu: [MENU_MAX]Probe
	for t, k in tests { menu[k] = {cost = t.cost, domain = u8(k), flags = PROBE_USABLE} }
	if r := fort_begin(f, menu[:len(tests)]); r != .RESOLVED { return {outcome = r} }
	for a in 0..<len(label) { for b in 0..<a {
		if label[a] == label[b] { continue }
		c: u64
		for i in 0..<f.m { t := tests[f.id[i]]; if t.reads[a] != t.reads[b] { c |= bit(i) } }
		f.need[f.count] = {cover = c, need = 1}
		f.count += 1
	} }
	return fort_exact(f, budget)
}

// --- systems that move when touched ---

ATOMS_MAX :: 64 // (mechanism, state) pairs under consideration
EXPERIMENTS :: 24

EXP_AUTHORIZED   :: u8(1)
EXP_IRREVERSIBLE :: u8(2)
EXP_AVAILABLE    :: u8(4)

Experiment :: struct {
	mask:       u64, // probe, when act = NO_READING
	cost:       u32,
	act:        u8,  // input to apply, or NO_READING
	instrument: u8,
	flags:      u8,
	pad:        u8,
}

Lab :: struct {
	model, state, label: [ATOMS_MAX]u8, // label 2 = not decidable by knowing this pair
	index:   [MODELS][M_STATES]u8,      // atom + 1
	count:   int,
	tests:   int,
	go:      [EXPERIMENTS][ATOMS_MAX]u8,
	out:     [EXPERIMENTS][ATOMS_MAX]u8,
	unsafe_: [EXPERIMENTS]u64,          // atoms for which the experiment enters forbidden territory
	usable:  u32,
	cost:    [EXPERIMENTS]u32,
	// memory of solved positions
	key:     [LAB_MEMO]u64,
	left:    [LAB_MEMO]u8,
	value:   [LAB_MEMO]u32,
	pick:    [LAB_MEMO]u8,
	filled:  int,
	work, budget: int,
	short:   bool,                      // ran out of work: values are then only upper bounds
	refused_unsafe: bool,
}
LAB_MEMO :: 1 << 13

@(private)
lab_atom :: proc "contextless" (l: ^Lab, m, s: int) -> int {
	if i := l.index[m][s]; i != 0 { return int(i) - 1 }
	if l.count >= ATOMS_MAX { return -1 }
	l.model[l.count], l.state[l.count] = u8(m), u8(s)
	l.count += 1
	l.index[m][s] = u8(l.count)
	return l.count - 1
}

// Collects every pair the experiments can lead to and tabulates answers and moves.
lab_build :: proc "contextless" (l: ^Lab, models: []Machine, now: [MODELS]u64, tests: []Experiment, forbidden: u64, allow_irreversible: bool) -> (start: u64, outcome: Outcome) {
	l.index, l.count, l.filled, l.work, l.short, l.usable, l.refused_unsafe = {}, 0, 0, 0, false, 0, false
	for &k in l.left { k = 255 }
	if len(tests) > EXPERIMENTS { return 0, .CAPACITY_EXCEEDED }
	l.tests = len(tests)
	for v, m in now { for z := v; z != 0; z &= z - 1 { a := lab_atom(l, m, low(z)); if a < 0 { return 0, .CAPACITY_EXCEEDED }; start |= bit(a) } }
	if start == 0 { return 0, .MODEL_MISMATCH }
	for t, k in tests {
		l.cost[k], l.unsafe_[k] = t.cost, 0
		if t.flags & (EXP_AUTHORIZED | EXP_AVAILABLE) != EXP_AUTHORIZED | EXP_AVAILABLE || (t.flags & EXP_IRREVERSIBLE != 0 && !allow_irreversible) { continue }
		l.usable |= 1 << uint(k)
	}
	for a := 0; a < l.count; a += 1 {
		m, s := int(l.model[a]), int(l.state[a])
		for t, k in tests {
			if (l.usable >> uint(k)) & 1 == 0 { continue }
			if t.act == NO_READING { l.go[k][a], l.out[k][a] = u8(a), u8(par(t.mask & u64(s))); continue }
			n := int(models[m].next[t.act][s])
			b := lab_atom(l, m, n)
			if b < 0 { return start, .CAPACITY_EXCEEDED }
			l.go[k][a], l.out[k][a] = u8(b), models[m].out[t.act][s]
			if (forbidden >> uint(n)) & 1 != 0 { l.unsafe_[k] |= bit(a) }
		}
	}
	return start, .RESOLVED
}

lab_done :: proc "contextless" (l: ^Lab, set: u64) -> bool {
	first := l.label[low(set)]
	if first > 1 { return false }
	for z := set; z != 0; z &= z - 1 { if l.label[low(z)] != first { return false } }
	return true
}

// The parts of `set` after experiment k, one per answer. Returns false when the experiment is not safe here.
@(private)
lab_split :: proc "contextless" (l: ^Lab, set: u64, k: int, part: ^[16]u64) -> (n: int, ok: bool) {
	if set & l.unsafe_[k] != 0 { l.refused_unsafe = true; return 0, false }
	tag: [16]u8
	for z := set; z != 0; z &= z - 1 {
		a := low(z)
		i := 0
		for i < n && tag[i] != l.out[k][a] { i += 1 }
		if i == n { if n == 16 { return 0, false }; tag[n], part[n] = l.out[k][a], 0; n += 1 }
		part[i] |= bit(int(l.go[k][a]))
	}
	return n, true
}

// Least worst-case cost to reach agreement within `left` more experiments, no more than `cap`; FAR when there is no
// such plan. Exact unless l.short.
lab_solve :: proc "contextless" (l: ^Lab, set: u64, left: int, cap: u32) -> (value: u32, pick: int) {
	if lab_done(l, set) { return 0, -1 }
	if left == 0 { return FAR, -1 }
	h := int((set ~ u64(left) * 0xC2B2_AE3D_27D4_EB4F) * 0x9E37_79B9_7F4A_7C15 >> 51)
	for l.left[h] != 255 {
		if l.key[h] == set && int(l.left[h]) == left { return l.value[h], int(l.pick[h]) if l.pick[h] != 255 else -1 }
		h = (h + 1) & (LAB_MEMO - 1)
	}
	value, pick = FAR, -1
	for k in 0..<l.tests {
		if (l.usable >> uint(k)) & 1 == 0 || l.cost[k] >= value { continue }
		l.work += 1
		if l.work > l.budget { l.short = true; break }
		part: [16]u64
		n, ok := lab_split(l, set, k, &part)
		if !ok || (n == 1 && part[0] == set) { continue }
		worst := u32(0)
		for p in part[:n] {
			v, _ := lab_solve(l, p, left - 1, FAR)
			worst = max(worst, v)
			if worst == FAR || worst + l.cost[k] >= value { worst = FAR; break }
		}
		if worst != FAR { value, pick = worst + l.cost[k], k }
	}
	if !l.short && l.filled < LAB_MEMO - LAB_MEMO >> 2 {
		h = int((set ~ u64(left) * 0xC2B2_AE3D_27D4_EB4F) * 0x9E37_79B9_7F4A_7C15 >> 51)
		for l.left[h] != 255 { h = (h + 1) & (LAB_MEMO - 1) }
		l.key[h], l.left[h], l.value[h], l.pick[h] = set, u8(left), value, u8(pick) if pick >= 0 else 255
		l.filled += 1
	}
	if value > cap { return FAR, pick }
	return value, pick
}

// Deepens one experiment at a time and stops at the first horizon that has a plan, then tries `extra` more steps
// for a cheaper one.
lab_plan :: proc "contextless" (l: ^Lab, start: u64, horizon, extra, budget: int) -> (value: u32, pick: int, outcome: Outcome) {
	l.budget = budget
	value, pick = FAR, -1
	stop := horizon
	for h in 0..=horizon {
		if h > stop { break }
		v, k := lab_solve(l, start, h, FAR)
		if v < value { if value == FAR { stop = min(horizon, h + extra) }; value, pick = v, k }
		if l.short { break }
	}
	if value != FAR { return value, pick, .ACQUIRABLE if pick >= 0 else .RESOLVED }
	// a proof that some pair can never be told apart rules out a plan that works in every world, not every success
	if lab_hopeless(l, start) { return FAR, -1, .STRUCTURALLY_UNOBSERVABLE }
	return FAR, -1, .BUDGET_EXHAUSTED // no plan of this length; says nothing about longer ones
}

// Proof that no plan of any length exists: two possible pairs whose answers never differ and whose labels never
// agree, whatever is done. Or a pair that is undecidable wherever it goes.
lab_hopeless :: proc "contextless" (l: ^Lab, start: u64) -> bool {
	same: [ATOMS_MAX]u64
	for a in 0..<l.count { for b in 0..<l.count { if l.label[a] != l.label[b] || l.label[a] > 1 { same[a] |= bit(b) } } }
	for changed := true; changed; {
		changed = false
		for a in 0..<l.count { for z := same[a]; z != 0; z &= z - 1 {
			b := low(z)
			for k in 0..<l.tests {
				if (l.usable >> uint(k)) & 1 == 0 { continue }
				if l.out[k][a] == l.out[k][b] && (same[l.go[k][a]] >> l.go[k][b]) & 1 != 0 { continue }
				same[a] &= ~bit(b)
				changed = true
				break
			}
		} }
	}
	for z := start; z != 0; z &= z - 1 { if same[low(z)] & start != 0 { return true } }
	return false
}

// One step ahead, for when the exact planner does not fit: most opposing pairs separated in the worst answer.
lab_greedy :: proc "contextless" (l: ^Lab, set: u64) -> (pick: int) {
	pick = -1
	pairs :: proc "contextless" (l: ^Lab, set: u64) -> int { n: [3]int; for z := set; z != 0; z &= z - 1 { n[min(l.label[low(z)], 2)] += 1 }; return n[0] * n[1] + n[2] * (n[0] + n[1] + n[2]) }
	all, gain := pairs(l, set), 0
	for k in 0..<l.tests {
		if (l.usable >> uint(k)) & 1 == 0 { continue }
		part: [16]u64
		n, ok := lab_split(l, set, k, &part)
		if !ok { continue }
		worst := 0
		for p in part[:n] { worst = max(worst, pairs(l, p)) }
		if g := all - worst; g > 0 && (pick < 0 || g * int(l.cost[pick]) > gain * int(l.cost[k])) { pick, gain = k, g }
	}
	if pick >= 0 { return pick }
	for k in 0..<l.tests { // nothing separates opposing pairs at once: at least leave fewer worlds
		if (l.usable >> uint(k)) & 1 == 0 { continue }
		part: [16]u64
		n, ok := lab_split(l, set, k, &part)
		if !ok { continue }
		worst := 0
		for p in part[:n] { worst = max(worst, pop(p)) }
		if g := pop(set) - worst; g > 0 && (pick < 0 || g * int(l.cost[pick]) > gain * int(l.cost[k])) { pick, gain = k, g }
	}
	return pick
}

// First step of a shortest safe sequence, at most `depth` long, after which the worlds stop answering alike or
// become fewer. For when no single experiment does that. -1 if there is none.
lab_towards :: proc "contextless" (l: ^Lab, set: u64, depth: int) -> (pick: int) {
	reach :: proc "contextless" (l: ^Lab, set: u64, left: int) -> int {
		for k in 0..<l.tests {
			if (l.usable >> uint(k)) & 1 == 0 { continue }
			l.work += 1
			part: [16]u64
			n, ok := lab_split(l, set, k, &part)
			if !ok { continue }
			if n > 1 || pop(part[0]) < pop(set) { return k }
			if left > 1 && l.work < l.budget && part[0] != set && reach(l, part[0], left - 1) >= 0 { return k }
		}
		return -1
	}
	l.work = 0
	for d in 1..=depth { if pick = reach(l, set, d); pick >= 0 { return pick } }
	return -1
}
