package theseus

Rng :: struct {
	s: u64,
}

next :: #force_inline proc(r: ^Rng) -> u64 {
	r.s += 0x9E3779B97F4A7C15
	z := r.s
	z = (z ~ (z >> 30)) * 0xBF58476D1CE4E5B9
	z = (z ~ (z >> 27)) * 0x94D049BB133111EB
	return z ~ (z >> 31)
}

CHANCE_BITS :: 16

// 64 cells, each set with chance p / 65536, independently.
chance :: #force_inline proc(r: ^Rng, p: u32) -> u64 {
	if p == 0 do return 0
	if p >= 1 << CHANCE_BITS do return ~u64(0)
	out := u64(0)
	for i in 0 ..< uint(CHANCE_BITS) {
		if out == 0 && p >> i & 1 == 0 do continue // still nothing: and-ing gives nothing
		out = out | next(r) if p >> i & 1 == 1 else out & next(r)
	}
	return out
}

Harm :: enum {
	Noise, // a failed cell writes random bits
	Dark, // a failed cell writes 0
	Liar, // a failed cell writes the true answer with every bit wrong: all failed cells agree on the same wrong answer
}

// After a tick: every cell fails with chance p. truth is what a perfect computer would hold; only the liar uses it.
// failed, if given, gets the failed cells (places * h rows).
harm :: proc(s: ^Sheaf, r: ^Rng, kind: Harm, p: u32, truth: []u8, failed: []u64 = nil) {
	for x in 0 ..< s.places do for y in 0 ..< s.h {
		hit := chance(r, p) & s.mask
		if failed != nil do failed[x * s.h + y] = hit
		if hit == 0 do continue
		strike(s, r, kind, x, y, hit, truth)
	}
}

strike :: proc(s: ^Sheaf, r: ^Rng, kind: Harm, x, y: int, hit: u64, truth: []u8) {
	for b in 0 ..< s.bits {
		c := &s.cells[row_of(s, x, b, y)]
		new: u64
		switch kind {
		case .Noise: new = next(r)
		case .Dark: new = 0
		case .Liar: new = 0 if truth[x] >> uint(b) & 1 == 1 else ~u64(0)
		}
		c^ = c^ &~ hit | new & hit
	}
}

// Cells of place x, row y whose value is not the true one.
wrong_row :: proc(s: ^Sheaf, x, y: int, truth: []u8) -> u64 {
	out := u64(0)
	for b in 0 ..< s.bits {
		out |= s.cells[row_of(s, x, b, y)] ~ (s.mask if truth[x] >> uint(b) & 1 == 1 else 0)
	}
	return out
}
