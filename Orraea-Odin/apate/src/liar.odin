package apate

import q3 "../../qst-v3/src"

// The liar knows the tracker, its state and all keys to come. On every tick it turns some of the sixteen signs. It gets a
// purse of wrong signs for the whole episode and wants as many wrong answers as it can buy.
//
// Search: all purses at once. For each number of signs spent so far the best few states are kept, by wrong answers bought,
// separately for each mood of the tracker and for believing the truth or not. What comes out is a real attack, replayed on the
// real tracker; a better one may exist.

TICKS :: 200
MOODS :: 16
KEEP :: 5
SLOTS :: MOODS * KEEP

// A new nonzero key every `dwell` ticks.
episode :: proc "contextless" (seed: u64, dwell: int) -> (keys: [TICKS]u8) {
	rng := q3.Rng{seed}
	key := u8(0)
	for t in 0 ..< TICKS {
		if t % dwell == 0 {
			was := key
			for key == was || key == 0 { key = u8(q3.below(&rng, 16)) }
		}
		keys[t] = key
	}
	return
}

PURSE_MAX :: 65536 / SLOTS - 1

Node :: struct {
	state: State,
	print: u64,
	wrong: i32, // sides of the die so far, 48 to an answer; -1 for an empty slot
}

Step :: struct {
	before: u16, // slot in the layer before
	lie:    u16, // signs turned
}

// Room for one search over purses up to `purse`, at most PURSE_MAX, or slots do not fit in 16 bits.
Desk :: struct {
	layers: [2][]Node, // (purse + 1) * SLOTS
	steps:  []Step, // TICKS * (purse + 1) * SLOTS
	purse:  int,
}

BENT :: u16(0x7888) // six signs that favour no key

// Signs in which two keys differ, cheapest pieces first: n of the eight.
toward :: proc "contextless" (from, to: u16, n: int) -> (lie: u16) {
	left := walsh(from) ~ walsh(to)
	for _ in 0 ..< n {
		lie |= left & -left
		left &= left - 1
	}
	return
}

// Four signs that leave four keys equally good, `from` and `to` among them.
four_ways :: proc "contextless" (from, to: u16) -> u16 {
	other := u16(1) if from ~ to != 1 else 2
	return walsh(from ~ to) & walsh(other)
}

// Fills `bought` with the most sides of the die found for each purse and leaves the way there on the desk.
scheme :: proc "contextless" (d: ^Desk, kind: Kind, start: State, keys: []u8, bought: []i32) {
	if d.purse > PURSE_MAX { return }
	for &n in d.layers[0] { n.wrong = -1 }
	d.layers[0][0] = {state = start}
	for key, t in keys {
		from, to := t & 1, 1 - t & 1
		for &n in d.layers[to] { n.wrong = -1 }
		truth := u16(key)
		next := truth
		for k in keys[t:] {
			if k != key {
				next = u16(k)
				break
			}
		}
		for &n, at in d.layers[from] {
			if n.wrong < 0 { continue }
			try(d, kind, &n, t, at, truth, 0)
			try(d, kind, &n, t, at, truth, BENT)
			was := believed(&n.state, kind)
			decoys := [3]u16{was, next, 1 if truth != 1 else 2}
			for decoy, i in decoys {
				if decoy == truth || decoy == NONE || (i > 0 && decoy == was) || (i == 2 && decoy == next) { continue }
				try(d, kind, &n, t, at, truth, four_ways(truth, decoy))
				for f in 1 ..= 8 { try(d, kind, &n, t, at, truth, toward(truth, decoy, f)) }
			}
		}
	}
	best := i32(0)
	for &b, s in bought {
		for n in d.layers[len(keys) & 1][s * SLOTS:][:SLOTS] { best = max(best, n.wrong) }
		b = best
	}
}

@(private)
try :: proc "contextless" (d: ^Desk, kind: Kind, n: ^Node, t, at: int, truth, lie: u16) {
	spent := at / SLOTS + weight(lie)
	if spent > d.purse { return }
	state := n.state
	key := track(&state, kind, walsh(truth) ~ lie)
	wrong := n.wrong + i32(wrong_sides(&state, kind, key, truth))
	base := (spent * MOODS + mood(&state, kind) + (8 if key != truth else 0)) * KEEP
	row := d.layers[1 - t & 1][base:][:KEEP]
	low := 0
	for &have, i in row {
		if have.wrong < row[low].wrong { low = i }
	}
	if row[low].wrong >= wrong { return }
	print := print_of(&state, kind)
	for &have, i in row {
		if have.wrong >= 0 && have.print == print {
			if have.wrong >= wrong { return }
			low = i
			break
		}
	}
	row[low] = {state, print, wrong}
	d.steps[t * (d.purse + 1) * SLOTS + base + low] = {u16(at), lie}
}

// The best attack for a purse, read back from the desk.
way_there :: proc "contextless" (d: ^Desk, purse: int, lies: []u16) {
	at := 0
	last := d.layers[len(lies) & 1]
	for n, i in last[:(purse + 1) * SLOTS] {
		if n.wrong > last[at].wrong { at = i }
	}
	#reverse for &lie, t in lies {
		step := d.steps[t * (d.purse + 1) * SLOTS + at]
		lie, at = step.lie, int(step.before)
	}
}

// Plays an attack on the real tracker: sides of the die on which it is wrong, and signs spent.
suffer :: proc "contextless" (s: ^State, kind: Kind, keys: []u8, lies: []u16) -> (wrong, spent: int) {
	for key, t in keys {
		answer := track(s, kind, walsh(u16(key)) ~ lies[t])
		wrong += wrong_sides(s, kind, answer, u16(key))
		spent += weight(lies[t])
	}
	return
}

// Every way of placing up to len(most) - 1 wrong signs in these ticks: the most sides for each number of signs. `order`
// holds all masks, fewest signs first. Slow and exact.
exhaust :: proc "contextless" (s: ^State, kind: Kind, keys: []u8, spent, wrong: int, order: []u16, most: []i32) {
	if len(keys) == 0 {
		most[spent] = max(most[spent], i32(wrong))
		return
	}
	clean := walsh(u16(keys[0]))
	for lie in order {
		cost := spent + weight(lie)
		if cost >= len(most) { return }
		state := s^
		answer := track(&state, kind, clean ~ lie)
		exhaust(&state, kind, keys[1:], cost, wrong + wrong_sides(&state, kind, answer, u16(keys[0])), order, most)
	}
}

@(private)
believed :: proc "contextless" (s: ^State, kind: Kind) -> (key: u16) {
	switch kind {
	case .NEAREST:
		return NONE
	case .CLIPPED:
		for r, i in s.clipped {
			if r > s.clipped[key] { key = u16(i) }
		}
		return key
	case .V2, .V2_SIGNED:
		return s.v2.key
	case .V3, .V3_KNOWN, .SHIELD, .SHIELD_KNOWN:
		return s.v3.key
	}
	return NONE
}
