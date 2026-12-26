package ak

import "core:math/bits"

// Reversible cellular automaton on an 8 by 8 torus, one bit per cell, cell (row, column) in bit 8*row + column.
// Step t works on 2 by 2 blocks that start at even cells when t is even and at odd cells when t is odd.
// All 16 blocks are done at once on masked words.

LATTICE_MAX_STEPS :: 64
VAULT_MASK        :: u64(0x0F0F) // cells 0-3 and 8-11 hold the origin, all others start at 0
ORIGINS           :: 256
CORNER            :: u64(0x0055_0055_0055_0055)

@(private)
roll_in :: #force_inline proc "contextless" (s: u64) -> u64 { // cell (1, 1) moves to (0, 0)
	r := s >> 8 | s << 56
	return (r >> 1) & 0x7F7F_7F7F_7F7F_7F7F | (r & 0x0101_0101_0101_0101) << 7
}

@(private)
roll_out :: #force_inline proc "contextless" (s: u64) -> u64 {
	r := (s << 1) & 0xFEFE_FEFE_FEFE_FEFE | (s >> 7) & 0x0101_0101_0101_0101
	return r << 8 | r >> 56
}

@(private)
blocks_forward :: #force_inline proc "contextless" (s: u64) -> u64 {
	a, b, c, d := s & CORNER, s >> 1 & CORNER, s >> 8 & CORNER, s >> 9 & CORNER
	a1 := a ~ (b & c) ~ d
	b1 := b ~ (c | a1)
	c1 := c ~ (a1 & b1)
	d1 := d ~ b1 ~ c1
	return d1 | a1 << 1 | b1 << 8 | c1 << 9
}

@(private)
blocks_backward :: #force_inline proc "contextless" (s: u64) -> u64 {
	d1, a1, b1, c1 := s & CORNER, s >> 1 & CORNER, s >> 8 & CORNER, s >> 9 & CORNER
	d := d1 ~ b1 ~ c1
	c := c1 ~ (a1 & b1)
	b := b1 ~ (c | a1)
	a := a1 ~ (b & c) ~ d
	return a | b << 1 | c << 8 | d << 9
}

// steps outside 0 to LATTICE_MAX_STEPS: the caller has to refuse, see steps_ok.
lattice_forward :: proc "contextless" (s: u64, steps: int) -> u64 {
	x := s
	for t in 0..<steps {
		x = blocks_forward(x) if t & 1 == 0 else roll_out(blocks_forward(roll_in(x)))
	}
	return x
}

lattice_backward :: proc "contextless" (s: u64, steps: int) -> u64 {
	x := s
	for t := steps - 1; t >= 0; t -= 1 {
		x = blocks_backward(x) if t & 1 == 0 else roll_out(blocks_backward(roll_in(x)))
	}
	return x
}

steps_ok :: #force_inline proc "contextless" (steps: int) -> bool {
	return steps >= 0 && steps <= LATTICE_MAX_STEPS
}

origin_embed :: #force_inline proc "contextless" (origin: int) -> u64 {
	return u64(origin & 0x0F) | u64(origin & 0xF0) << 4
}

origin_extract :: #force_inline proc "contextless" (s: u64) -> (origin: int, clean: bool) {
	return int(s & 0x0F | s >> 4 & 0xF0), s & ~VAULT_MASK == 0
}

Codebook :: [ORIGINS]u64

codebook_fill :: proc "contextless" (book: ^Codebook, steps: int) -> Status {
	if !steps_ok(steps) { return .REFUSED_OVERFLOW }
	for &w, o in book { w = lattice_forward(origin_embed(o), steps) }
	return .OK_EXACT
}

Census :: struct {
	d_min:           int,
	radius:          int,    // (d_min - 1) over 2, rounded down
	pair:            [2]int, // first pair at d_min
	pairs_at_min:    int,
	pairs:           int,
	reversal_errors: int,
	status:          Status,
}

census_run :: proc "contextless" (book: ^Codebook, steps: int) -> (c: Census) {
	if c.status = codebook_fill(book, steps); c.status != .OK_EXACT { return c }
	c.d_min = 65
	for i in 0..<ORIGINS {
		back, clean := origin_extract(lattice_backward(book[i], steps))
		c.reversal_errors += 0 if clean && back == i else 1
		for j in i + 1..<ORIGINS {
			d := int(bits.count_ones(book[i] ~ book[j]))
			c.pairs += 1
			if d < c.d_min { c.d_min, c.pair, c.pairs_at_min = d, {i, j}, 0 }
			c.pairs_at_min += 1 if d == c.d_min else 0
		}
	}
	c.radius = (c.d_min - 1) >> 1
	return c
}

Decoded :: struct {
	origin:   int,
	distance: int,
	ties:     int, // codewords at that distance
	status:   Status,
}

// Nearest codeword. Up to radius flips the answer is always right. Beyond that it can be a refusal or the wrong origin:
// a word that has come within radius of another codeword is repaired to that one, and nothing here can tell.
codebook_decode :: proc "contextless" (book: ^Codebook, received: u64, radius: int) -> (r: Decoded) {
	r.distance = 65
	for w, o in book {
		d := int(bits.count_ones(w ~ received))
		if d < r.distance { r.origin, r.distance, r.ties = o, d, 0 }
		r.ties += 1 if d == r.distance else 0
	}
	switch {
	case r.ties > 1:           r.status = .REFUSED_AMBIGUOUS_TIE
	case r.distance == 0:      r.status = .OK_EXACT
	case r.distance <= radius: r.status = .OK_REPAIRED
	case:                      r.status = .REFUSED_CORRUPTED
	}
	return r
}

// Run backwards once and look whether the cells outside the vault are empty. Cheap, but a word that was changed into
// another codeword passes: this finds accidents, not forgeries.
tier1_origin :: proc "contextless" (received: u64, steps: int) -> (origin: int, status: Status) {
	if !steps_ok(steps) { return 0, .REFUSED_OVERFLOW }
	o, clean := origin_extract(lattice_backward(received, steps))
	return o if clean else 0, .OK_UNIQUE_ORIGIN if clean else .REFUSED_CORRUPTED
}

ERASED_MAX :: 12

Past_Fiber :: struct {
	origins: [4]u64, // one bit per origin that fits
	count:   int,
	tried:   int,
	status:  Status, // OK_UNIQUE_ORIGIN or REFUSED_FIBER_OPEN; REFUSED_CORRUPTED when nothing fits
}

// All ways to fill the erased cells are run backwards; those that start with an empty rest are kept.
past_fiber :: proc "contextless" (final, erased: u64, steps: int) -> (f: Past_Fiber) {
	if !steps_ok(steps) || int(bits.count_ones(erased)) > ERASED_MAX { f.status = .REFUSED_OVERFLOW; return f }
	fill := u64(0)
	for {
		f.tried += 1
		o, clean := origin_extract(lattice_backward(final & ~erased | fill, steps))
		if clean {
			f.origins[o >> 6] |= 1 << uint(o & 63)
			f.count += 1
		}
		fill = (fill - erased) & erased // next subset of the erased cells
		if fill == 0 { break }
	}
	f.status = .OK_UNIQUE_ORIGIN if f.count == 1 else .REFUSED_FIBER_OPEN if f.count > 1 else .REFUSED_CORRUPTED
	return f
}

fiber_has :: #force_inline proc "contextless" (f: ^Past_Fiber, origin: int) -> bool {
	return f.origins[origin >> 6 & 3] >> uint(origin & 63) & 1 != 0
}
