package tb2

import "core:math/bits"
import tb "../../tubulina/src"

// Finds and undoes flipped dimers without an undamaged copy. The running lattice notes 11 bits per tick (12 with the mark
// that the note was made). To repair, it runs back: the notes agree until the moment of a flip, and there they differ
// by exactly the place of the flipped dimer. The notes cost 2 bytes per tick, a copy of the lattice costs 104.

MAX_LOG :: 256

Log :: struct {
	note:  [MAX_LOG + 1]u16, // note[t]: after t ticks, before anything can happen to that state
	start: u64,              // fingerprint of the state at tick 0, the final word on every repair
	ticks: int,
}

// Bits 0 to 9: xor of the places p * 64 + z of all set dimers. Bit 10: parity of their number. Bit 11: always 1.
note_of :: proc "contextless" (l: ^tb.Lattice) -> u16 {
	place, whole, all := 0, 0, u64(0)
	for w, p in l {
		all ~= w
		odd := int(bits.count_ones(w) & 1)
		place ~= p << 6 & -odd
		whole ~= odd
	}
	for k in 0..<uint(6) {
		HAS_BIT := [6]u64{0xAAAA_AAAA_AAAA_AAAA, 0xCCCC_CCCC_CCCC_CCCC, 0xF0F0_F0F0_F0F0_F0F0, 0xFF00_FF00_FF00_FF00, 0xFFFF_0000_FFFF_0000, 0xFFFF_FFFF_0000_0000}
		place ~= int(bits.count_ones(all & HAS_BIT[k]) & 1) << k
	}
	return u16(place | whole << 10 | 1 << 11)
}

log_init :: proc "contextless" (l: ^tb.Lattice) -> (g: Log) {
	g.start = tb.fingerprint(l[:])
	g.note[0] = note_of(l)
	return g
}

// One tick with the best rule, noted down. False when the log is full; the lattice then stays as it is.
log_step :: proc "contextless" (g: ^Log, l: ^tb.Lattice) -> bool {
	if g.ticks < 0 || g.ticks >= MAX_LOG { return false }
	best_rule_run(l, 1)
	g.ticks += 1
	g.note[g.ticks] = note_of(l)
	return true
}

Flip :: struct {
	tick: u16,
	p, z: u8,
}

Repair :: struct {
	flip:  [16]Flip, // the latest first
	count: int,
	ok:    bool, // the start was reached with its own fingerprint
}

// Runs a damaged lattice back to tick 0 and forward again without the flips. Handles one flip per tick, up to 16 in all.
// When ok is false the lattice is left as it was.
log_repair :: proc "contextless" (g: ^Log, l: ^tb.Lattice) -> (r: Repair) {
	if g.ticks < 0 || g.ticks > MAX_LOG { return r }
	x := l^
	for t := g.ticks; t >= 0; t -= 1 {
		if t < g.ticks { best_rule_run(&x, -1) }
		differs := note_of(&x) ~ g.note[t]
		if differs == 0 { continue }
		place := int(differs & 0x3FF)
		if differs >> 10 != 1 || place >= tb.CELLS || r.count == len(r.flip) { return r } // more than one flip at once; the fingerprint below would refuse it too
		x[place >> 6] ~= 1 << uint(place & 63)
		r.flip[r.count] = {u16(t), u8(place >> 6), u8(place & 63)}
		r.count += 1
	}
	if tb.fingerprint(x[:]) != g.start { return r }
	r.ok = true
	best_rule_run(&x, g.ticks)
	l^ = x
	return r
}
