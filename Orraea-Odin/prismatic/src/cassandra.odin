package prismatic

// O12 CASSANDRA. Would this course of action keep its contract in every world still possible?

DEED_STEPS :: 8
Deed :: struct { act: [DEED_STEPS]u8, steps, authorized: u8, pad: [6]u8 }

Contract :: struct {
	forbidden: u64, // states never to be entered
	goal:      u64, // states to end in
	limit:     u32, // most resource that may be used
	pad:       u32,
}

Ruling :: enum u8 { UNRESOLVED, CERTIFIED, REJECTED }

Case :: struct { model, state: u8 }

Judgment :: struct {
	ruling:  Ruling,
	outcome: Outcome, // RESOLVED for a ruling, AMBIGUOUS when worlds disagree, MODEL_MISMATCH when none is left
	keeps, breaks: Case, // a world for each side, when there is one
	has_keep, has_break: bool,
	work:    int,
}

Layers :: [MODELS][SHIFTS]u64 // possible states by mechanism and by changes already spent

belief_layers :: proc "contextless" (b: ^Belief) -> (l: Layers) {
	for &m, i in b.cell { for &f in m { for &c, k in f { for v in c { l[i][k] |= v } } } }
	return l
}

// The weather may still spend what is left of its changes, after any step.
judge :: proc "contextless" (models: []Machine, now: Layers, d: Deed, c: Contract, w: ^Weather) -> (j: Judgment) {
	Cell :: struct { lo, hi: u32, from_lo, from_hi: Case } // least and most resource used so far, and by whom
	at, to: [MODELS][SHIFTS][M_STATES]Cell = ---, ---
	shifts := int(w.shifts)
	live, live2: [MODELS][SHIFTS]u64
	if d.steps > DEED_STEPS || shifts >= SHIFTS { j.outcome = .UNSUPPORTED; return }
	any := false
	for m in 0..<len(models) { for k in 0..=shifts { for z := now[m][k]; z != 0; z &= z - 1 { s := low(z); at[m][k][s] = {from_lo = {u8(m), u8(s)}, from_hi = {u8(m), u8(s)}}; live[m][k] |= bit(s); any = true } } }
	if !any { j.outcome = .MODEL_MISMATCH; return }
	put :: #force_inline proc "contextless" (to: ^Cell, live: ^u64, s: int, x: Cell) {
		if (live^ >> uint(s)) & 1 == 0 { live^ |= bit(s); to^ = x; return }
		if x.lo < to.lo { to.lo, to.from_lo = x.lo, x.from_lo }
		if x.hi > to.hi { to.hi, to.from_hi = x.hi, x.from_hi }
	}
	fail :: #force_inline proc "contextless" (j: ^Judgment, by: Case) { if !j.has_break { j.has_break, j.breaks = true, by } }
	for i in 0..<int(d.steps) {
		u := d.act[i]
		if u >= M_INPUTS { return {outcome = .UNSUPPORTED} }
		live2 = {}
		for m in 0..<len(models) { for k in 0..=shifts { for z := live[m][k]; z != 0; z &= z - 1 {
			s := low(z)
			j.work += 1
			x := at[m][k][s]
			toll := u32(models[m].toll[u][s])
			x.lo += toll
			x.hi += toll
			t := int(models[m].next[u][s])
			if (c.forbidden >> uint(t)) & 1 != 0 { fail(&j, x.from_lo); continue }
			put(&to[m][k][t], &live2[m][k], t, x)
		} } }
		for k in 0..<shifts { for m in 0..<len(models) { for z := live2[m][k]; z != 0; z &= z - 1 {
			s := low(z)
			x := to[m][k][s]
			for y := drift(bit(s), w, ones(int(models[m].states))); y != 0; y &= y - 1 {
				t := low(y)
				if (c.forbidden >> uint(t)) & 1 != 0 { fail(&j, x.from_lo); continue }
				put(&to[m][k + 1][t], &live2[m][k + 1], t, x)
			}
			for y := w.switches[m]; y != 0; y &= y - 1 { n := low(u64(y)); if n < len(models) && s < int(models[n].states) { put(&to[n][k + 1][s], &live2[n][k + 1], s, x) } }
		} } }
		live = live2
		for m in 0..<len(models) { for k in 0..=shifts { for z := live[m][k]; z != 0; z &= z - 1 { s := low(z); at[m][k][s] = to[m][k][s] } } }
	}
	for m in 0..<len(models) { for k in 0..=shifts { for z := live[m][k]; z != 0; z &= z - 1 {
		s := low(z)
		x := at[m][k][s]
		if (c.goal >> uint(s)) & 1 == 0 { fail(&j, x.from_lo); continue }
		if x.hi > c.limit { fail(&j, x.from_hi) }
		if x.lo <= c.limit && !j.has_keep { j.has_keep, j.keeps = true, x.from_lo }
	} } }
	if j.has_keep && j.has_break { j.outcome = .AMBIGUOUS; return }
	j.ruling = .CERTIFIED if j.has_keep else .REJECTED
	return
}

// Labels each pair of the lab by what the deed would do there alone: 1 keeps, 0 breaks, 2 depends on the weather.
judge_labels :: proc "contextless" (l: ^Lab, models: []Machine, d: Deed, c: Contract, w: ^Weather, spent: int) -> (work: int) {
	for a in 0..<l.count {
		now: Layers
		now[l.model[a]][spent] = bit(int(l.state[a]))
		j := judge(models, now, d, c, w)
		work += j.work
		l.label[a] = 1 if j.ruling == .CERTIFIED else 0 if j.ruling == .REJECTED else 2
	}
	return work
}
