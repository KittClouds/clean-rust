package prismatic

// O10 EPHEMERIS. Everything still possible about a moving system: which mechanism, which state, how many faulty
// readings and environmental changes that would take, and which instrument, if any, is broken for good.
// A cell is one 64-bit set of states. No combination is ever dropped except by evidence or a stated budget.

MODELS :: 16
FAULTS :: 4 // 0..3 faulty readings
SHIFTS :: 3 // 0..2 changes
BROKEN :: 5 // 0 = none, else instrument 1..4 is permanently unreliable

Belief :: struct { cell: [MODELS][FAULTS][SHIFTS][BROKEN]u64 }

// What the environment may do on its own, at most `shifts` times per epoch.
Weather :: struct {
	faults, shifts: u8,
	anywhere:  b8,         // a change may put the state anywhere
	breakable: u8,         // bit j: instrument j+1 may break for good (once)
	patterns:  u8,         // structured changes: state xor pattern
	pad:       [3]u8,
	pattern:   [16]u8,
	switches:  [MODELS]u16, // bit m2 of entry m1: the mechanism may turn from m1 into m2
}

NO_READING :: u8(255)

belief_prior :: proc "contextless" (b: ^Belief, models: []Machine, alive: u16, start: u64) {
	b^ = {}
	for &m, i in models { if (alive >> uint(i)) & 1 != 0 && i < MODELS { b.cell[i][0][0][0] = start & ones(int(m.states)) } }
}

belief_empty :: proc "contextless" (b: ^Belief) -> bool {
	for &m in b.cell { for &f in m { for &c in f { for v in c { if v != 0 { return false } } } } }
	return true
}

// Possible states per mechanism, bookkeeping dropped.
belief_states :: proc "contextless" (b: ^Belief) -> (s: [MODELS]u64) {
	for &m, i in b.cell { for &f in m { for &c in f { for v in c { s[i] |= v } } } }
	return s
}

// The worlds in which instrument i is not broken.
belief_working :: proc "contextless" (b: ^Belief, i: int) -> (s: [MODELS]u64) {
	for &m, k in b.cell { for &f in m { for &c in f { for v, j in c { if j != i { s[k] |= v } } } } }
	return s
}

belief_size :: proc "contextless" (b: ^Belief) -> (n: int) {
	for &m in b.cell { for &f in m { for &c in f { for v in c { n += pop(v) } } } }
	return n
}

belief_retire :: proc "contextless" (b: ^Belief, model: int) { b.cell[model] = {} }

// A new epoch: the budgets start afresh, broken instruments stay broken.
belief_epoch :: proc "contextless" (b: ^Belief) {
	for &m in b.cell { for f in 0..<FAULTS { for c in 0..<SHIFTS { if f + c > 0 { for v, j in m[f][c] { m[0][0][j] |= v }; m[f][c] = {} } } } }
}

// What a set of states becomes after one unannounced change. Mechanism switches are handled by the caller.
@(private)
drift :: #force_inline proc "contextless" (v: u64, w: ^Weather, valid: u64) -> (r: u64) {
	if v == 0 { return 0 }
	if w.anywhere { return valid }
	for p in w.pattern[:min(w.patterns, 16)] { r |= word_shift(v, u64(p)) }
	return r & valid
}

belief_change :: proc "contextless" (b: ^Belief, models: []Machine, w: ^Weather) -> (work: int) {
	for c := int(w.shifts) - 1; c >= 0; c -= 1 {
		for m in 0..<len(models) { for f in 0..=int(w.faults) { for j in 0..<BROKEN {
			v := b.cell[m][f][c][j]
			if v == 0 { continue }
			work += 1
			b.cell[m][f][c + 1][j] |= drift(v, w, ones(int(models[m].states)))
			for z := w.switches[m]; z != 0; z &= z - 1 { k := low(u64(z)); if k < len(models) { b.cell[k][f][c + 1][j] |= v & ones(int(models[k].states)) } }
		} } }
	}
	return work
}

@(private)
step_set :: #force_inline proc "contextless" (next: ^[M_STATES]u8, v: u64) -> (r: u64) { for z := v; z != 0; z &= z - 1 { r |= bit(int(next[low(z)])) }; return r }

// States of the cell that agree with the reading stay; the others need one more fault, or the broken instrument.
// `on` splits a set of states into agreeing and disagreeing.
@(private)
weigh :: #force_inline proc "contextless" (cell: ^[FAULTS][SHIFTS][BROKEN]u64, agree: u64, w: ^Weather, instrument: u8, go: ^[M_STATES]u8) -> (work: int) {
	new: [FAULTS][SHIFTS][BROKEN]u64
	for f in 0..=int(w.faults) { for c in 0..=int(w.shifts) { for j in 0..<BROKEN {
		v := cell[f][c][j]
		if v == 0 { continue }
		work += 1
		yes, no := v & agree, v & ~agree
		if go != nil { yes, no = step_set(go, yes), step_set(go, no) }
		if j != 0 && int(instrument) == j { new[f][c][j] |= yes | no; continue }
		new[f][c][j] |= yes
		if no == 0 { continue }
		if f < int(w.faults) { new[f + 1][c][j] |= no }
		if j == 0 && instrument > 0 && instrument < BROKEN && (w.breakable >> (instrument - 1)) & 1 != 0 { new[f][c][instrument] |= no }
	} } }
	// an instrument that breaks but happens to read right is covered: the unbroken history explains the same
	// readings now, and it may still break later
	cell^ = new
	return work
}

// The system takes input u; `seen` is the output, or NO_READING.
belief_act :: proc "contextless" (b: ^Belief, models: []Machine, w: ^Weather, u: int, seen: u8, instrument: u8) -> (work: int) {
	for &m, i in models {
		agree := max(u64)
		if seen != NO_READING { agree = 0; for s in 0..<int(m.states) { if m.out[u][s] == seen { agree |= bit(s) } } }
		work += weigh(&b.cell[i], agree, w, instrument, &m.next[u])
	}
	return work + belief_change(b, models, w)
}

// A parity probe on the state bits. Reading does not move the system, but time passes.
belief_read :: proc "contextless" (b: ^Belief, models: []Machine, w: ^Weather, mask: u64, parity: u8, instrument: u8, still := false) -> (work: int) {
	agree := lanes_low(mask) ~ (0 if parity != 0 else max(u64))
	for i in 0..<len(models) { work += weigh(&b.cell[i], agree, w, instrument, nil) }
	return work if still else work + belief_change(b, models, w)
}

// Is a fact about (mechanism, state) settled? truth[m] = states of m where it holds.
belief_decide :: proc "contextless" (b: ^Belief, truth: [MODELS]u64) -> (outcome: Outcome, value: u8) {
	s := belief_states(b)
	yes, no := false, false
	for v, i in s { if v & truth[i] != 0 { yes = true }; if v & ~truth[i] != 0 { no = true } }
	if yes && no { return .AMBIGUOUS, 0 }
	if !yes && !no { return .MODEL_MISMATCH, 0 }
	return .RESOLVED, 1 if yes else 0
}

// The last few events, so that a belief can be rebuilt when old evidence expires.
HALF   :: 32
EVENTS :: 2 * HALF
Event :: struct { mask: u64, act, value, instrument: u8, pad: [5]u8 } // act = NO_READING: a probe
History :: struct { event: [EVENTS]Event, count: u32, dropped: u32 }

history_add :: proc "contextless" (h: ^History, e: Event) {
	if h.count == EVENTS { // forget the older half
		for i in 0..<HALF { h.event[i] = h.event[i + HALF]; h.event[i + HALF] = {} }
		h.count = HALF
		h.dropped += HALF
	}
	h.event[h.count] = e
	h.count += 1
}

// Belief from the last `keep` events alone. The start is "anywhere" as soon as anything was forgotten.
belief_replay :: proc "contextless" (b: ^Belief, models: []Machine, alive: u16, w: ^Weather, h: ^History, keep: int, start: u64) -> (work: int) {
	from := max(int(h.count) - keep, 0)
	belief_prior(b, models, alive, start if from == 0 && h.dropped == 0 else max(u64))
	if from > 0 || h.dropped > 0 { // an instrument may have broken in the forgotten part
		for &m in b.cell { for j in 1..<BROKEN { if (w.breakable >> uint(j - 1)) & 1 != 0 { m[0][0][j] = m[0][0][0] } } }
	}
	for e in h.event[from:h.count] {
		if e.act == NO_READING { work += belief_read(b, models, w, e.mask, e.value, e.instrument) } else { work += belief_act(b, models, w, int(e.act), e.value, e.instrument) }
	}
	return work
}
