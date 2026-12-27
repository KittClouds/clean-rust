package mimesis

import al "../../act_law-a004/src"
import "core:math/bits"

// What Mimesis thinks of one wire of the tile.
Verdict :: enum u8 {
	CANNOT, // wrong too often to be worth anything
	GUESS, // sometimes wrong; the mask says how often
	SURE, // no mistake was found. That is not a proof: see README
}
Kind :: enum u8 {
	FORMULAS, // no memory: every wire is a sum of products of input wires
	ODD_EVEN, // memory that only ever adds bits
	MACHINE, // a table of states
	NUMBERS, // laws of act_law
}

MAX_TERMS :: 1 << 15
MAX_STATES :: 1024
MAX_CELLS :: 1 << 14
MAX_LETTERS :: 256
MAX_MEMORY :: 64

// The learned copy, in a form that depends only on what the tile does: two tiles that always answer the same get the same
// mask, however they are made. NUMBERS is the exception: there the laws may be worded differently, but `face` is the same.
Mask :: struct {
	ins, outs:  int,
	kind:       Kind,
	verdict:    [64]Verdict,
	mistakes:   [64]int, // of `doubts` fresh pokes
	doubts:     int,
	all_tried:  bool, // every possible input was tried on a tile without visible memory
	checked:    bool, // MACHINE: right if the tile has at most one state more than the mask
	learn, doubt_pokes, borrowed: int, // pokes spent, and wires taken from older masks
	// FORMULAS. Wire w is on if an odd number of its terms is on; a term is on if all its wires are. The term 0 is always on.
	from:       [65]int, // terms[from[w]:from[w + 1]], in rising order
	terms:      [MAX_TERMS]u64,
	// ODD_EVEN. State z of `memory` bits: answer = reads z + passes x, then z = turn z + feeds x.
	memory:     int,
	start:      u64,
	reads, passes: [64]u64, // per output wire: which state bits, which input wires
	turn:       [MAX_MEMORY]u64, // per state bit: where it goes
	feeds:      [64]u64, // per input wire: what it adds to the state
	// MACHINE. States in the order in which they are first reached, letters rising. cell = state * letters + letter
	states, letters: int,
	next:       [MAX_CELLS]u16,
	say:        [MAX_CELLS]u64,
	// NUMBERS. Input: x0 in wires 0..4, x1 in 5..9, both from -16, context in 10..13.
	laws:       [al.MAX_LAWS]al.Law_Atom,
	n_laws:     int,
}

odd :: #force_inline proc "contextless" (w: u64) -> u64 {return u64(bits.count_ones(w)) & 1}

formula_says :: proc "contextless" (terms: []u64, x: u64) -> (y: u64) {
	for t in terms {y ~= u64(t & x == t)}
	return
}

obs_of :: proc "contextless" (x: u64) -> al.Obs {
	return {x = {i32(x & 31) - 16, i32(x >> 5 & 31) - 16}, ctx = u8(x >> 10 & 15)}
}

// The mask starts in state `begin` and answers as the tile would.
begin :: proc "contextless" (m: ^Mask) -> u64 {return m.start if m.kind == .ODD_EVEN else 0}

answer :: proc "contextless" (m: ^Mask, z: ^u64, x_in: u64) -> (y: u64) {
	x := x_in & low_bits(m.ins)
	switch m.kind {
	case .FORMULAS:
		for w in 0 ..< m.outs {y |= formula_says(m.terms[m.from[w]:m.from[w + 1]], x) << uint(w)}
	case .ODD_EVEN:
		for w in 0 ..< m.outs {y |= (odd(m.reads[w] & z^) ~ odd(m.passes[w] & x)) << uint(w)}
		after := u64(0)
		for left := z^; left != 0; left &= left - 1 {after ~= m.turn[bits.count_trailing_zeros(left)]}
		for left := x; left != 0; left &= left - 1 {after ~= m.feeds[bits.count_trailing_zeros(left)]}
		z^ = after
	case .MACHINE:
		cell := int(z^) * m.letters + int(x)
		y = m.say[cell]
		z^ = u64(m.next[cell])
	case .NUMBERS:
		o, sum := obs_of(x), i32(0)
		for law in m.laws[:m.n_laws] {
			g, _ := al.eval_law(law, o)
			sum += g
		}
		y = u64(sum) & low_bits(m.outs)
	}
	return
}

// Wires on which the mask would stake its name.
sure_wires :: proc "contextless" (m: ^Mask) -> (w: u64) {
	for i in 0 ..< m.outs {w |= u64(m.verdict[i] == .SURE) << uint(i)}
	return
}

fold :: #force_inline proc "contextless" (h, v: u64) -> u64 {
	z := (h ~ v) * 0xBF58_476D_1CE4_E5B9
	z = (z ~ z >> 27) * 0x94D0_49BB_1331_11EB
	return z ~ z >> 31
}

// One number for what the mask does: equal for equal masks. Pokes, doubts and wires it is not sure of stay out of it.
face :: proc "contextless" (m: ^Mask) -> (h: u64) {
	sure := sure_wires(m)
	h = fold(fold(fold(0x4D49_4D45_5349_5301, u64(m.ins)), u64(m.outs)), sure)
	h = fold(h, u64(m.kind))
	switch m.kind {
	case .FORMULAS:
		for w in 0 ..< m.outs {
			if sure >> uint(w) & 1 == 0 {continue}
			h = fold(h, u64(m.from[w + 1] - m.from[w]))
			for t in m.terms[m.from[w]:m.from[w + 1]] {h = fold(h, t)}
		}
	case .ODD_EVEN:
		h = fold(fold(h, u64(m.memory)), m.start)
		for w in 0 ..< m.outs {h = fold(fold(h, m.reads[w]), m.passes[w])}
		for i in 0 ..< m.memory {h = fold(h, m.turn[i])}
		for i in 0 ..< m.ins {h = fold(h, m.feeds[i])}
	case .MACHINE:
		h = fold(h, u64(m.states))
		for i in 0 ..< m.states * m.letters {h = fold(fold(h, u64(m.next[i])), m.say[i])}
	case .NUMBERS:
		// The same numbers can be put into laws in more than one way, so all the answers count and not the wording.
		for x in 0 ..= low_bits(m.ins) {
			z := u64(0)
			h = fold(h, answer(m, &z, x) & sure)
		}
	}
	return
}
