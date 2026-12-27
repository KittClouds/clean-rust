package boxes

import mi "../src"
import al "../../act_law-a004/src"

// Tiles nobody designed, drawn at random, whose truth is known. `n` input wires, `k` output wires.
Wild_Kind :: enum u8 {ODD_EVEN, FEW_WIRES, PAIRS, ADDING_MEMORY, MACHINE, NUMBERS, SCRAMBLER}

WILD_TERMS :: 256
WILD_STATES :: 64
WILD_LETTERS :: 8

Wild :: struct {
	kind:  Wild_Kind,
	z:     u64,
	n, k:  int,
	size:  [64]int, // terms per output wire
	term:  [64][WILD_TERMS]u64,
	reads, passes, turn, feeds: [64]u64,
	memory: int,
	start: u64,
	states: int,
	next:  [WILD_STATES * WILD_LETTERS]u8,
	say:   [WILD_STATES * WILD_LETTERS]u8,
	world: al.World,
	key:   u32,
	flaw:  int, // wire 0 lies on one input of 2^flaw; 0 is never
	box:   mi.Box,
}

@(private)
wild_step :: proc "contextless" (p: rawptr, x: u64) -> (y: u64) {
	w := (^Wild)(p)
	switch w.kind {
	case .ODD_EVEN, .FEW_WIRES, .PAIRS:
		for i in 0 ..< w.k {y |= mi.formula_says(w.term[i][:w.size[i]], x) << uint(i)}
	case .ADDING_MEMORY:
		for i in 0 ..< w.k {y |= (mi.odd(w.reads[i] & w.z) ~ mi.odd(w.passes[i] & x)) << uint(i)}
		after := u64(0)
		for i in 0 ..< w.memory {if w.z >> uint(i) & 1 == 1 {after ~= w.turn[i]}}
		for i in 0 ..< w.n {if x >> uint(i) & 1 == 1 {after ~= w.feeds[i]}}
		w.z = after
	case .MACHINE:
		cell := int(w.z) * (1 << uint(w.n)) + int(x)
		y = u64(w.say[cell])
		w.z = u64(w.next[cell])
	case .NUMBERS: y = u64(al.truth_of(&w.world, mi.obs_of(x)))
	case .SCRAMBLER: // four rounds, keyed
		l, r := u32(x), u32(x >> 32) ~ w.key
		for i in u32(0) ..< 4 {
			f := (r ~ w.key + i * 0x9E37_79B9) * 0x85EB_CA6B
			f = (f ~ f >> 15) * 0xC2B2_AE35
			l, r = r, l ~ f ~ f >> 13
		}
		y = u64(l) | u64(r) << 32
	}
	if w.flaw > 0 {
		h := mi.fold(u64(w.key), x)
		y ~= u64(h & mi.low_bits(w.flaw) == 0)
	}
	return
}

@(private)
some :: proc "contextless" (d: ^mi.Dice, n, count: int) -> (x: u64) { // exactly `count` of n wires
	for c := 0; c < count; {
		b := u64(1) << uint(mi.below(d, n))
		if x & b == 0 {
			x |= b
			c += 1
		}
	}
	return
}

draw_formula :: proc "contextless" (w: ^Wild, d: ^mi.Dice, i: int, kind: Wild_Kind) {
	w.size[i] = 0
	put :: proc "contextless" (w: ^Wild, i: int, t: u64) {
		for s, at in w.term[i][:w.size[i]] { // twice the same is nothing
			if s == t {
				w.size[i] -= 1
				w.term[i][at] = w.term[i][w.size[i]]
				return
			}
		}
		w.term[i][w.size[i]] = t
		w.size[i] += 1
	}
	if mi.below(d, 2) == 1 {put(w, i, 0)}
	#partial switch kind {
	case .ODD_EVEN:
		x := mi.roll64(d) & mi.low_bits(w.n)
		for j in 0 ..< w.n {if x >> uint(j) & 1 == 1 {put(w, i, 1 << uint(j))}}
	case .FEW_WIRES: // two to six wires, any formula of them
		count := 2 + mi.below(d, 5)
		wires := some(d, w.n, count)
		for s := (wires - 1) & wires; s != 0; s = (s - 1) & wires {if mi.below(d, 2) == 1 {put(w, i, s)}}
		put(w, i, wires) // so that all of them matter
	case .PAIRS: // many products of two, so that many wires matter
		pairs := 12 + mi.below(d, 40)
		for _ in 0 ..< pairs {put(w, i, some(d, w.n, 2))}
		singles := mi.below(d, 6)
		for _ in 0 ..< singles {put(w, i, some(d, w.n, 1))}
	}
}

draw_wild :: proc "contextless" (w: ^Wild, kind: Wild_Kind, seed: u32) {
	r := mi.dice_from(seed)
	d := &r
	w^ = {}
	w.kind = kind
	switch kind {
	case .ODD_EVEN, .FEW_WIRES, .PAIRS:
		w.n, w.k = 12 + mi.below(d, 53), 1 + mi.below(d, 64)
		if kind != .ODD_EVEN {w.k = 1 + mi.below(d, 16)}
		for i in 0 ..< w.k {draw_formula(w, d, i, kind)}
	case .ADDING_MEMORY:
		w.n, w.k, w.memory = 1 + mi.below(d, 16), 1 + mi.below(d, 16), 1 + mi.below(d, 24)
		w.start = mi.roll64(d) & mi.low_bits(w.memory)
		for i in 0 ..< w.k {w.reads[i], w.passes[i] = mi.roll64(d) & mi.low_bits(w.memory), mi.roll64(d) & mi.low_bits(w.n)}
		for i in 0 ..< w.memory {w.turn[i] = mi.roll64(d) & mi.low_bits(w.memory)}
		for i in 0 ..< w.n {w.feeds[i] = mi.roll64(d) & mi.low_bits(w.memory)}
	case .MACHINE:
		w.n, w.k, w.states = 1 + mi.below(d, 3), 1 + mi.below(d, 3), 2 + mi.below(d, WILD_STATES - 1)
		for i in 0 ..< w.states << uint(w.n) {w.next[i], w.say[i] = u8(mi.below(d, w.states)), u8(mi.below(d, 1 << uint(w.k)))}
	case .NUMBERS:
		w.n, w.k = 14, 16
		r64 := al.Rng{u64(seed) << 32 | 0x4D49}
		w.world.n_law = 1 + int(seed & 1)
		for i in 0 ..< w.world.n_law {w.world.laws[i] = al.drawn_law(&r64, mi.below(d, 4))}
	case .SCRAMBLER:
		w.n, w.k, w.key = 64, 64, mi.roll(d)
	}
	box_up(w)
}

@(private)
box_up :: proc "contextless" (w: ^Wild) {
	w.box = {ins = w.n, outs = w.k, inside = w, step = wild_step, wake = proc "contextless" (p: rawptr) {
		w := (^Wild)(p)
		w.z = w.start
	}}
}

// ---- planted families ----

LISTENERS :: 24 // wires in and out of a tile that is only made of formulas

// A parent with 16 wires that say something, four that only add, and four bare ones.
draw_parent :: proc "contextless" (w: ^Wild, seed: u32) {
	r := mi.dice_from(seed)
	d := &r
	w^ = {kind = .FEW_WIRES, n = LISTENERS, k = LISTENERS}
	for i in 0 ..< 16 {draw_formula(w, d, i, .FEW_WIRES)}
	for i in 16 ..< 20 {draw_formula(w, d, i, .ODD_EVEN)}
	for i in 20 ..< 24 {w.size[i], w.term[i][0] = 1, 1 << uint(mi.below(d, LISTENERS))}
	box_up(w)
}
// A child: `changed` of the 16 are its own, and all wires come out in another order.
draw_child :: proc "contextless" (w, parent: ^Wild, changed: int, seed: u32) {
	r := mi.dice_from(seed)
	d := &r
	w^ = parent^
	for i in 0 ..< changed {draw_formula(w, d, i, .FEW_WIRES)}
	for i := LISTENERS - 1; i > 0; i -= 1 {
		j := mi.below(d, i + 1)
		w.size[i], w.size[j] = w.size[j], w.size[i]
		w.term[i], w.term[j] = w.term[j], w.term[i]
	}
	box_up(w)
}

SPEAKERS :: 48 // wires out of a tile whose answers obey laws

// Answers are sums of the words in `book`; a relative uses the same words, mixed, and up to eight of its own.
draw_speaker :: proc "contextless" (w: ^Wild, book: ^[12]u64, own: int, seed: u32) {
	r := mi.dice_from(seed)
	d := &r
	w^ = {kind = .ODD_EVEN, n = 12 + own, k = SPEAKERS}
	for j in 0 ..< w.n {
		word := mi.roll64(d) & mi.low_bits(SPEAKERS)
		if j < 12 {
			word = book[j]
			for l in j + 1 ..< 12 {if mi.below(d, 2) == 1 {word ~= book[l]}}
		}
		for i in 0 ..< SPEAKERS {
			if word >> uint(i) & 1 == 1 {
				w.term[i][w.size[i]] = 1 << uint(j)
				w.size[i] += 1
			}
		}
	}
	box_up(w)
}

// ---- the plainest things with a given number of wires, as a yardstick for kinship ----

PLAINS :: 6

draw_plain :: proc "contextless" (w: ^Wild, which, ins, outs: int) {
	w^ = {kind = .ODD_EVEN, n = ins, k = outs}
	for i in 0 ..< outs {
		on := u64(0)
		switch which {
		case 0: on = 1 << uint(i) if i < ins else 0 // straight through
		case 1: on = 1 << uint(i % ins) // copies
		case 2: on = 1 << uint(i % ins) ~ 1 << uint((i + 1) % ins) // neighbours added
		case 3: on = 1 << uint(min(i, outs >> 1, ins - 1)) // a small number with its sign
		case 4: on = mi.low_bits(ins) if i == 0 else 1 << uint(i % ins) // all added, and copies
		case 5: on = 1 << uint(i * ins / outs) // stretched
		}
		for j in 0 ..< ins {
			if on >> uint(j) & 1 == 1 {
				w.term[i][w.size[i]] = 1 << uint(j)
				w.size[i] += 1
			}
		}
	}
	box_up(w)
}
