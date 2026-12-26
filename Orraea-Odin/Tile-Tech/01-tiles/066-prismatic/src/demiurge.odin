package prismatic

// O13 DEMIURGE. When no admitted mechanism fits, list every candidate of a stated small grammar that does.
// Fitting is not being right: the result says whether one behaviour is left or several, and an empty result
// means "outside this grammar" only when the enumeration was complete.

// --- circuits over up to 6 inputs: a function is its 64-row truth table ---

CIRCUITS :: 1 << 13
Circuit :: struct { table: u64, a, b: u16, op: Op, size: u8, pad: [2]u8 }
Circuit_Space :: struct {
	item:  [CIRCUITS]Circuit,
	slot:  [2 * CIRCUITS]u16,
	count: int,
	level: [10]int, // first entry of each size; level[size+1] ends it
	n, size: int,
	work:  int,
	complete: bool,
}

@(private)
circuit_add :: proc "contextless" (s: ^Circuit_Space, c: Circuit) -> bool {
	i := int(c.table * 0x9E37_79B9_7F4A_7C15 >> 50)
	for s.slot[i] != 0 { if s.item[s.slot[i] - 1].table == c.table { return true }; i = (i + 1) & (2 * CIRCUITS - 1) }
	if s.count >= CIRCUITS { return false }
	s.item[s.count] = c
	s.count += 1
	s.slot[i] = u16(s.count)
	return true
}

// All functions with at most `size` gates (NOT, AND, OR, XOR), each kept once with its smallest form.
circuit_space :: proc "contextless" (s: ^Circuit_Space, n, size: int, budget: int) -> Outcome {
	if n < 1 || n > 6 || size < 0 || size > 8 { return .UNSUPPORTED }
	for &v in s.slot { v = 0 }
	s.count, s.n, s.size, s.work, s.complete, s.level = 0, n, size, 0, false, {}
	rows := ones(1 << uint(n))
	for i in 0..<n { _ = circuit_add(s, {table = LANE[i] & rows, a = u16(i), op = .INPUT}) }
	_ = circuit_add(s, {table = 0, op = .CONST})
	_ = circuit_add(s, {table = rows, a = 1, op = .CONST})
	s.level[1] = s.count
	for z in 1..=size {
		for i in s.level[z - 1]..<s.level[z] {
			s.work += 1
			if !circuit_add(s, {table = ~s.item[i].table & rows, a = u16(i), op = .NOT, size = u8(z)}) { return .CAPACITY_EXCEEDED }
		}
		for za in 0..=(z - 1) >> 1 {
			zb := z - 1 - za
			for i in s.level[za]..<s.level[za + 1] { for j in s.level[zb]..<s.level[zb + 1] {
				a, b := s.item[i].table, s.item[j].table
				s.work += 3
				if !circuit_add(s, {a & b, u16(i), u16(j), .AND, u8(z), {}}) || !circuit_add(s, {a | b, u16(i), u16(j), .OR, u8(z), {}}) || !circuit_add(s, {a ~ b, u16(i), u16(j), .XOR, u8(z), {}}) { return .CAPACITY_EXCEEDED }
			}
			if s.work > budget { return .BUDGET_EXHAUSTED } }
		}
		s.level[z + 1] = s.count
	}
	s.complete = true
	return .RESOLVED
}

Fit :: struct {
	first:     int,     // smallest fitting entry
	survivors: int,
	ask:       int,     // the input that splits the survivors best; -1 when one function is left
	outcome:   Outcome, // RESOLVED: one function of the grammar fits; AMBIGUOUS: several; UNSUPPORTED: none
	pad:       [7]u8,
}

circuit_fit :: proc "contextless" (s: ^Circuit_Space, seen, value: u64) -> (f: Fit) {
	f.first, f.ask = -1, -1
	n: [64]int
	for c, i in s.item[:s.count] {
		if (c.table ~ value) & seen != 0 { continue }
		if f.first < 0 { f.first = i }
		f.survivors += 1
		for z := c.table; z != 0; z &= z - 1 { n[low(z)] += 1 }
	}
	if f.survivors == 0 { f.outcome = .UNSUPPORTED if s.complete else .CAPACITY_EXCEEDED; return }
	if f.survivors == 1 && s.complete { return }
	f.outcome = .AMBIGUOUS
	best := 0
	for x in 0..<1 << uint(s.n) { if m := min(n[x], f.survivors - n[x]); m > best { best, f.ask = m, x } }
	return
}

// Smallest fitting function first, with a teacher that answers "wrong at x" (counterexample-guided). A round is
// one candidate; `next` starts behind the last one, because a refuted function never fits again.
circuit_guess :: proc "contextless" (s: ^Circuit_Space, seen, value: u64, from: int) -> int {
	for i in from..<s.count { if (s.item[i].table ~ value) & seen == 0 { return i } }
	return -1
}

// --- the smallest machine behind a trace ---

TRACE :: 96
Trace :: struct { act, out: [TRACE]u8, count: int, inputs, outputs: u8, pad: [6]u8 }

Machine_Search :: struct {
	m:      Machine,          // the candidate being filled in
	rival:  Machine,
	target: [TRACE]u16,       // choice made at each step, goal + 256 * output variant; UNSET when the step met a filled entry
	from:   [TRACE + 1]u8,    // state before each step
	used:   [TRACE + 1]u8,    // states in use before each step
	bad:    [TRACE + 1]u8,    // readings called faulty so far
	compare: Compare,
	work:   int,
}

Machine_Fit :: struct {
	outcome: Outcome, // RESOLVED: everything that fits behaves alike from here; AMBIGUOUS: compare.path tells two apart
	states:  int,
	now:     u8,      // state of m after the trace
	length:  int,     // of the separating input sequence
	found:   int,
}

// Machines with exactly `states` states or fewer, states named in order of first use, that explain the trace with
// at most `faults` wrong outputs. The search ends with one behaviour, two different ones, or none.
machine_fit :: proc "contextless" (s: ^Machine_Search, t: ^Trace, states, faults, budget: int) -> (r: Machine_Fit) {
	if states < 1 || states > M_STATES || t.count > TRACE || t.inputs == 0 || t.inputs > M_INPUTS || t.outputs == 0 || states * int(t.outputs) >= 255 { r.outcome = .UNSUPPORTED; return }
	for x in t.act[:t.count] { if x >= t.inputs { r.outcome = .UNSUPPORTED; return } }
	blank :: proc "contextless" (m: ^Machine, n: int, inputs: u8) { m^ = {states = u8(n), inputs = inputs}; for &a in m.next { for &v in a { v = UNSET } } }
	s.work = 0
	for n in 1..=states { // fewest states first
		blank(&s.m, n, t.inputs)
		s.from[0], s.used[0], s.bad[0] = 0, 1, 0
		i := 0
		choice := 0 // first untried choice at step i
		for {
			if i == t.count {
				if int(s.used[i]) == n {
					if r.found == 0 {
						s.rival, r.now, r.states = s.m, s.from[i], n
						r.found = 1
						// two entries of the first find already open? then it is not one behaviour
						if e := separate(&s.rival, &s.rival, bit(int(r.now)), bit(int(r.now)), &s.compare, max(int)); e.outcome == .AMBIGUOUS { r.outcome, r.length = .AMBIGUOUS, e.length; return }
					} else {
						e := separate(&s.rival, &s.m, bit(int(r.now)), bit(int(s.from[i])), &s.compare, max(int))
						r.found += 1
						if e.outcome == .AMBIGUOUS { r.outcome, r.length = .AMBIGUOUS, e.length; return }
					}
				}
				choice = -1
			}
			if choice >= 0 {
				s.work += 1
				if s.work > budget { r.outcome = .BUDGET_EXHAUSTED; return }
				u, q, o := t.act[i], s.from[i], t.out[i]
				if s.m.next[u][q] != UNSET {
					wrong := u8(0 if s.m.out[u][q] == o else 1)
					if choice == 0 && int(s.bad[i] + wrong) <= faults {
						s.target[i], s.from[i + 1], s.used[i + 1], s.bad[i + 1] = u16(UNSET), s.m.next[u][q], s.used[i], s.bad[i] + wrong
						i += 1
						choice = 0
						continue
					}
				} else {
					room := min(int(s.used[i]) + 1, n)
					outs := int(t.outputs) if int(s.bad[i]) < faults else 1
					to, alt := choice & 255, choice >> 8 // stored in two fields, because a remainder loop compiles to a divide
					if to == room { to = 0; alt += 1 }
					if alt < outs {
						// alt 0 = the output as read, then the other outputs as "that reading was wrong"
						real := o if alt == 0 else u8(alt - 1) if u8(alt - 1) < o else u8(alt)
						s.m.next[u][q], s.m.out[u][q] = u8(to), real
						s.target[i], s.from[i + 1], s.used[i + 1], s.bad[i + 1] = u16(alt << 8 | to), u8(to), max(s.used[i], u8(to + 1)), s.bad[i] + u8(1 if alt > 0 else 0)
						i += 1
						choice = 0
						continue
					}
				}
			}
			// back up to the latest step that made a choice
			i -= 1
			for i >= 0 && s.target[i] == u16(UNSET) { i -= 1 }
			if i < 0 { break }
			s.m.next[t.act[i]][s.from[i]] = UNSET
			choice = int(s.target[i]) + 1
		}
	}
	if r.found == 0 { r.outcome = .UNSUPPORTED }
	return
}

// --- a known mechanism with one input's law replaced ---

Law :: enum u8 { XOR, ADD, AND, ROTATE, SET }
Edit :: struct { base, input: u8, law: Law, value, mask, flip: u8 } // next state = law(s, value); output = parity(mask & s) xor flip

EDITS_KEPT :: MODELS

law_table :: proc "contextless" (e: Edit, bits: int, m: ^Machine) {
	valid := u8(ones(bits))
	for s in 0..<int(m.states) {
		x := u8(s)
		r: u8
		switch e.law {
		case .XOR: r = x ~ e.value
		case .ADD: r = x + e.value
		case .AND: r = x & e.value
		case .ROTATE: r = x << e.value | (x & valid) >> (u8(bits) - e.value)
		case .SET: r = e.value
		}
		m.next[e.input][s] = r & valid
		m.out[e.input][s] = u8(par(u64(e.mask & x))) ~ e.flip
	}
}

Edit_Search :: struct {
	kept:  [EDITS_KEPT]Machine,
	edit:  [EDITS_KEPT]Edit,
	trial: Machine,
	cell:  One,
	fits:  int, // distinct tables are not counted apart beyond EDITS_KEPT
	tried, work: int,
}

// Every single-input replacement of every base mechanism, replayed over the history. Kept candidates have
// different tables. AMBIGUOUS is the normal good answer: all `kept` fit. With CAPACITY_EXCEEDED more fit than there
// is room for, and the kept ones are only a sample: none may be believed, because the missing ones could be true.
edits_fit :: proc "contextless" (x: ^Edit_Search, base: []Machine, bits: int, w: ^Weather, h: ^History, start: u64, budget: int) -> (kept: int, outcome: Outcome) {
	x.tried, x.work, x.fits = 0, 0, 0
	r := rng_make(u64(h.count))
	calm := w^
	calm.switches = {} // a replaced mechanism does not turn into another
	top := int(ones(bits))
	n := int(h.count)
	agree: [EVENTS]u64
	for &m, i in base { for u in 0..<int(m.inputs) {
		// the part of the history before input u was used is the same for every law put in its place
		x.trial = m
		first := n
		for k := n - 1; k >= 0; k -= 1 { if int(h.event[k].act) == u { first = k } else { agree[k] = event_agree(&m, h.event[k]) } }
		common: One
		one_prior(&common, &m, &calm, h, start)
		if !replay_run(&common, &m, &agree, &calm, h, 0, first, &x.work) { continue }
		for law in Law { for value in 0..=top {
			if (law == .ROTATE && (value == 0 || value >= bits)) || (law == .ADD && value == 0) { continue }
			law_table({u8(i), u8(u), law, u8(value), 0, 0}, bits, &x.trial)
			for mask in 0..=top { for flip in 0..<2 {
				x.tried += 1
				if x.work > budget { return kept, .BUDGET_EXHAUSTED }
				odd := lanes_low(u64(mask)) ~ (max(u64) if flip != 0 else 0)
				for k in first..<n { if e := h.event[k]; int(e.act) == u { agree[k] = max(u64) if e.value == NO_READING else odd if e.value == 1 else ~odd if e.value == 0 else 0 } }
				cell := common
				if !replay_run(&cell, &x.trial, &agree, &calm, h, first, n, &x.work) { continue }
				one := x.trial
				law_table({u8(i), u8(u), law, u8(value), u8(mask), u8(flip)}, bits, &one)
				twin := false
				for &k in x.kept[:kept] { if machine_same(&k, &one) { twin = true; break } }
				if twin { continue }
				x.fits += 1
				at := kept
				if kept == EDITS_KEPT { at = rng_below(&r, x.fits); if at >= EDITS_KEPT { continue } } else { kept += 1 }
				x.kept[at] = one
				x.edit[at] = {u8(i), u8(u), law, u8(value), u8(mask), u8(flip)}
			} }
		} }
	} }
	if x.fits > EDITS_KEPT { return kept, .CAPACITY_EXCEEDED }
	return kept, .UNSUPPORTED if kept == 0 else .RESOLVED if kept == 1 else .AMBIGUOUS
}

@(private)
machine_same :: proc "contextless" (a, b: ^Machine) -> bool {
	for u in 0..<a.inputs { for s in 0..<a.states { if a.next[u][s] != b.next[u][s] || a.out[u][s] != b.out[u][s] { return false } } }
	return true
}

// What one machine leaves possible after a history, for the search below: a belief about a single mechanism.
One :: [FAULTS][SHIFTS][BROKEN]u64

// States of m whose answer to event e is the one recorded.
@(private)
event_agree :: proc "contextless" (m: ^Machine, e: Event) -> (agree: u64) {
	if e.act == NO_READING { return lanes_low(e.mask) ~ (0 if e.value != 0 else max(u64)) }
	if e.value == NO_READING { return max(u64) }
	for s in 0..<int(m.states) { if m.out[e.act][s] == e.value { agree |= bit(s) } }
	return agree
}

// Runs events from..<to over the cell. Stops at the first contradiction.
@(private)
replay_run :: proc "contextless" (cell: ^One, m: ^Machine, agree: ^[EVENTS]u64, w: ^Weather, h: ^History, from, to: int, work: ^int) -> bool {
	valid := ones(int(m.states))
	for i in from..<to {
		e := &h.event[i]
		work^ += weigh(cell, agree[i], w, e.instrument, nil if e.act == NO_READING else &m.next[e.act])
		for c := int(w.shifts) - 1; c >= 0; c -= 1 { for f in 0..=int(w.faults) { for j in 0..<BROKEN {
			if v := cell[f][c][j]; v != 0 { work^ += 1; cell[f][c + 1][j] |= drift(v, w, valid) }
		} } }
		any: u64
		for &f in cell { for &c in f { for v in c { any |= v } } }
		if any == 0 { return false }
	}
	return true
}

@(private)
one_prior :: proc "contextless" (cell: ^One, m: ^Machine, w: ^Weather, h: ^History, start: u64) {
	cell^ = {}
	cell[0][0][0] = (start if h.dropped == 0 else max(u64)) & ones(int(m.states))
	if h.dropped > 0 { for j in 1..<BROKEN { if (w.breakable >> uint(j - 1)) & 1 != 0 { cell[0][0][j] = cell[0][0][0] } } }
}

// Does m explain the whole history? On return `cell` holds what stays possible.
machine_explains :: proc "contextless" (cell: ^One, m: ^Machine, w: ^Weather, h: ^History, start: u64, work: ^int) -> bool {
	agree: [EVENTS]u64
	for i in 0..<int(h.count) { agree[i] = event_agree(m, h.event[i]) }
	one_prior(cell, m, w, h, start)
	return replay_run(cell, m, &agree, w, h, 0, int(h.count), work)
}
