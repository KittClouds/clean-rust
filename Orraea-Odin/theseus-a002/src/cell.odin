// Theseus without its cheats. A line of places, each held by a square sheet of cells. No clock: cells wake at random moments,
// some more often than others. The program is not built in: every cell carries it as data. Every question a cell asks travels
// over a wire of its own that can lie. Cells, wires, programs, step counts and the start can all be damaged.
package theseus

import "base:intrinsics"

MAX_ASK :: 31
STEPS :: 64 // a cell counts its steps modulo this. One that slept through 56 steps would be taken for one that is ahead
KEEP :: 8 // values a cell remembers, the present one included

// 64 bytes: six truth tables of 64 bits (the program), then what the cell holds.
Cell :: struct #align (64) {
	program: [6]u64, // bit j of the next value is bit (symbol + 16 * lane of the place before) of table j
	held:    u64, // eight bytes: the value after step `step` in the lowest, then the ones before it. Symbol in bits 0-3, lane in
	// bits 4-5, and bit 6 says that the cell does know this value
	step:    u8, // modulo STEPS
	pad:     [7]u8,
}

Ask :: struct {
	dx, dy: int,
}

Vote :: struct {
	n:   int,
	ask: [MAX_ASK]Ask,
}

Healer :: enum {
	Alone,
	Block, // fair: all nine cells of the window
	Classic, // Toom's three
	Tee, // five cells
	Great, // 31 cells, from theseus-a001
}

PATTERNS := [Healer]string {
	.Alone   = "#",
	.Block   = "###/###/###",
	.Classic = "##/#.",
	.Tee     = "###/.#./.#.",
	.Great   = "###.....#/##.....##/###...###/..#######/....#..../...#...../..#.#..../...##..../#.###....",
}

vote_from :: proc(pattern: string) -> (v: Vote) {
	side := 0
	for side < len(pattern) && pattern[side] != '/' do side += 1
	x, y := 0, 0
	for c in pattern {
		if c == '/' {
			x, y = 0, y + 1
			continue
		}
		if c == '#' {
			v.ask[v.n] = {x - (side - 1) / 2, y - (side - 1) / 2}
			v.n += 1
		}
		x += 1
	}
	return
}

// Counts bits column by column: how many of the words added have each bit set.
Tally :: struct {
	c: [5]#simd[8]u64,
}

tally_start :: proc(n: int) -> (t: Tally) {
	start := 16 - uint(n / 2 + 1)
	for k in uint(0) ..< 4 do if start >> k & 1 == 1 do t.c[k] = max(u64)
	return
}

tally_add :: #force_inline proc(t: ^Tally, w: #simd[8]u64) {
	w := w
	for k in 0 ..< 5 {
		old := t.c[k]
		t.c[k] = old ~ w
		w &= old
	}
}

ONES :: 0x0101010101010101
KNOWN :: 64

// Bytes counted side by side: how many knew each of eight values, and how many of those had each bit lit.
Poll :: struct {
	known: u64,
	lit:   [6]u64,
}

// Takes what a cell holds, `late` steps after the values wanted. Values it never held or no longer remembers are left out.
poll_add :: #force_inline proc(p: ^Poll, held: u64, late: int) {
	if late >= KEEP || late <= -KEEP do return
	held, known := held, held >> 6 & ONES
	if late >= 0 {
		held >>= uint(8 * late)
		known >>= uint(8 * late)
	} else {
		held <<= uint(-8 * late)
		known <<= uint(-8 * late)
	}
	p.known += known
	for &c, b in p.lit do c += held >> uint(b) & known
}

// Each bit of each value by the majority of those who knew it, marked as known if anyone did.
poll_values :: proc(p: ^Poll) -> (held: u64) {
	// 128 + known - 2 * lit has its top bit clear exactly when 2 * lit > known (counts are at most 31)
	for c, b in p.lit do held |= (~(128 * ONES + p.known - 2 * c) >> 7 & ONES) << uint(b)
	held |= (127 * ONES + p.known) >> 1 & (KNOWN * ONES)
	return
}

// The lowest bit of each byte whose value has at least `need` votes behind every one of its bits.
poll_solid :: proc(p: ^Poll, need: int) -> u64 {
	short := u64(128 - need) * ONES
	all := u64(128 * ONES)
	for c in p.lit do all &= (c + short) | (p.known - c + short)
	return all >> 7 & ONES
}

// What the program makes of a value and the one that comes from the place before.
apply :: #force_inline proc(program: ^[6]u64, value, before: u8) -> (v: u8) {
	at := uint(value & 15 | (before >> 4 & 3) << 4)
	for t, j in program do v |= u8(t >> at & 1) << uint(j)
	return
}

// ---- programs

BLANK :: 15 // a place of the queue
SINK :: 14 // swallows what reaches it

// Multiplies the decimal number on the line by m (2 or 3) for each token that passes. A token is lane 1 to 3: one more than the
// carry it brings. Digits pass it on with their own carry, blank places pass it on unchanged, the sink swallows it. When the
// last token has passed, nothing changes any more: the machine halts by itself with the answer standing on the line.
multiply_program :: proc(m: int) -> (p: [6]u64) {
	for at in 0 ..< 64 {
		symbol, token := at & 15, at >> 4
		out := symbol
		switch {
		case symbol == BLANK: out |= token << 4
		case symbol == SINK || token == 0 || symbol > 9:
		case:
			whole := m * symbol + token - 1
			out = whole % 10 | (whole / 10 + 1) << 4
		}
		for j in uint(0) ..< 6 do p[j] |= u64(out >> j & 1) << uint(at)
	}
	return
}

// The start of m ^ n: an empty place, n tokens, the number 1 with room for `digits` digits, a sink.
start_line :: proc(n, digits: int, allocator := context.allocator) -> []u8 {
	line := make([]u8, n + digits + 2, allocator)
	line[0] = BLANK
	for i in 1 ..= n do line[i] = BLANK | 1 << 4
	line[n + 1] = 1
	line[n + digits + 1] = SINK
	return line
}

// One step of a perfect line. The first place has nobody before it and asks itself; it is empty and stays empty.
perfect_step :: proc(program: ^[6]u64, now, next: []u8) {
	for v, x in now do next[x] = apply(program, v, now[max(x - 1, 0)])
}

load_cell :: #force_inline proc(c: ^Cell) -> #simd[8]u64 { return intrinsics.unaligned_load((^#simd[8]u64)(c)) }
