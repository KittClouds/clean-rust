package palindromia

import "core:math/bits"

// ---- bit-parallel engine: all 64 blocks at once. T is u64, or [N]u64 for N independent worlds. ----

@(private)
shl_word :: #force_inline proc "contextless" (x: u64, $BY: uint) -> u64 { return x << BY }
@(private)
shr_word :: #force_inline proc "contextless" (x: u64, $BY: uint) -> u64 { return x >> BY }
@(private)
shl_lanes :: #force_inline proc "contextless" (x: [$N]u64, $BY: uint) -> (y: [N]u64) {
	#no_bounds_check for i in 0 ..< N { y[i] = x[i] << BY }
	return y
}
@(private)
shr_lanes :: #force_inline proc "contextless" (x: [$N]u64, $BY: uint) -> (y: [N]u64) {
	#no_bounds_check for i in 0 ..< N { y[i] = x[i] >> BY }
	return y
}
@(private)
shl :: proc{shl_word, shl_lanes}
@(private)
shr :: proc{shr_word, shr_lanes}

@(private)
row_rot_r1 :: #force_inline proc "contextless" (x: $T) -> T { return shr(x & 0xFEFE_FEFE_FEFE_FEFE, 1) | shl(x & 0x0101_0101_0101_0101, 7) }
@(private)
row_rot_l1 :: #force_inline proc "contextless" (x: $T) -> T { return shl(x & 0x7F7F_7F7F_7F7F_7F7F, 1) | shr(x & 0x8080_8080_8080_8080, 7) }
@(private)
col_rot_d1 :: #force_inline proc "contextless" (x: $T) -> T { return shr(x, 8) | shl(x, 56) }
@(private)
col_rot_u1 :: #force_inline proc "contextless" (x: $T) -> T { return shl(x, 8) | shr(x, 56) }

// The local 2x2 rule. INVERSE is ignored by the two rules that undo themselves.
local_rule :: #force_inline proc "contextless" ($MODE: Rule_Mode, $INVERSE: bool, a, b, c, d: $T) -> (T, T, T, T) {
	when MODE == .HPP {
		m2 := (a ~ b) & ~(a ~ d) & ~(b ~ c)
		return d ~ m2, c ~ m2, b ~ m2, a ~ m2
	} else when MODE == .BBM {
		ab0, cd0 := ~(a | b), ~(c | d)
		abx, cdx := a ~ b, c ~ d
		adx, bcx := a ~ d, b ~ c
		m1 := (abx & cd0) | (ab0 & cdx)
		m2 := abx & ~adx & ~bcx
		tad, tbc := (m1 & adx) ~ m2, (m1 & bcx) ~ m2
		return a ~ tad, b ~ tbc, c ~ tbc, d ~ tad
	} else when MODE == .ROT90 {
		m1 := ((a ~ b) & ~(c | d)) | (~(a | b) & (c ~ d))
		nm1 := ~m1
		when INVERSE {
			return (a & nm1) | (b & m1), (b & nm1) | (d & m1), (c & nm1) | (a & m1), (d & nm1) | (c & m1)
		} else {
			return (a & nm1) | (c & m1), (b & nm1) | (a & m1), (c & nm1) | (d & m1), (d & nm1) | (b & m1)
		}
	} else when MODE == .CRITTERS {
		all0, all1 := ~(a | b | c | d), a & b & c & d
		par := a ~ b ~ c ~ d
		flip := ~(~par & ~(all0 | all1))
		m1 := ((a ~ b) & ~(c | d)) | (~(a | b) & (c ~ d))
		when INVERSE { m_rot := m1 } else { m_rot := par & ~m1 }
		tad, tbc := m_rot & (a ~ d), m_rot & (b ~ c)
		return a ~ tad ~ flip, b ~ tbc ~ flip, c ~ tbc ~ flip, d ~ tad ~ flip
	} else {
		when INVERSE {
			d1, a1, b1, c1 := a, b, c, d
			d0 := d1 ~ b1 ~ c1
			c0 := c1 ~ (a1 & b1)
			b0 := b1 ~ (c0 | a1)
			a0 := a1 ~ (b0 & c0) ~ d0
			return a0, b0, c0, d0
		} else {
			a1 := a ~ (b & c) ~ d
			b1 := b ~ (c | a1)
			c1 := c ~ (a1 & b1)
			d1 := d ~ b1 ~ c1
			return d1, a1, b1, c1
		}
	}
}

@(private)
step_even :: #force_inline proc "contextless" ($MODE: Rule_Mode, $INVERSE: bool, p: [4]$T) -> [4]T {
	a, b, c, d := local_rule(MODE, INVERSE, p[0], p[1], p[2], p[3])
	return {a, b, c, d}
}

@(private)
step_odd :: #force_inline proc "contextless" ($MODE: Rule_Mode, $INVERSE: bool, p: [4]$T) -> [4]T {
	a, b, c, d := local_rule(MODE, INVERSE, p[3], row_rot_r1(p[2]), col_rot_d1(p[1]), row_rot_r1(col_rot_d1(p[0])))
	return {col_rot_u1(row_rot_l1(d)), col_rot_u1(c), row_rot_l1(b), a}
}

// From tick t0 to t0+steps.
run_forward :: #force_inline proc "contextless" ($MODE: Rule_Mode, start: [4]$T, t0: u64, steps: u32) -> [4]T {
	p, left := start, steps
	if left > 0 && t0 & 1 == 1 { p = step_odd(MODE, false, p); left -= 1 }
	for ; left >= 2; left -= 2 { p = step_odd(MODE, false, step_even(MODE, false, p)) }
	if left == 1 { p = step_even(MODE, false, p) }
	return p
}

// From tick t_end back to t_end-steps. No history is kept or needed.
run_reverse :: #force_inline proc "contextless" ($MODE: Rule_Mode, end: [4]$T, t_end: u64, steps: u32) -> [4]T {
	p, left := end, steps
	if left > 0 && t_end & 1 == 1 { p = step_even(MODE, true, p); left -= 1 }
	for ; left >= 2; left -= 2 { p = step_even(MODE, true, step_odd(MODE, true, p)) }
	if left == 1 { p = step_odd(MODE, true, p) }
	return p
}

evolve_planes :: proc "contextless" (mode: Rule_Mode, p: [4]$T, t0: u64, steps: u32) -> [4]T {
	switch mode {
	case .HPP:        return run_forward(Rule_Mode.HPP, p, t0, steps)
	case .BBM:        return run_forward(Rule_Mode.BBM, p, t0, steps)
	case .ROT90:      return run_forward(Rule_Mode.ROT90, p, t0, steps)
	case .CRITTERS:   return run_forward(Rule_Mode.CRITTERS, p, t0, steps)
	case .FEISTEL2X2: return run_forward(Rule_Mode.FEISTEL2X2, p, t0, steps)
	}
	return p
}

reverse_planes :: proc "contextless" (mode: Rule_Mode, p: [4]$T, t_end: u64, steps: u32) -> [4]T {
	switch mode {
	case .HPP:        return run_reverse(Rule_Mode.HPP, p, t_end, steps)
	case .BBM:        return run_reverse(Rule_Mode.BBM, p, t_end, steps)
	case .ROT90:      return run_reverse(Rule_Mode.ROT90, p, t_end, steps)
	case .CRITTERS:   return run_reverse(Rule_Mode.CRITTERS, p, t_end, steps)
	case .FEISTEL2X2: return run_reverse(Rule_Mode.FEISTEL2X2, p, t_end, steps)
	}
	return p
}

// ---- measured quantities ----

// Parity of the live cells whose row + column is even.
even_sublattice_parity :: proc "contextless" (p: Planes) -> u8 { return u8((bits.count_ones(p[0]) + bits.count_ones(p[3])) & 1) }

// A particle heads for the opposite corner of the block it is about to be updated in: right is +x, down is +y.
// The odd partition turns every corner into the opposite one, so the sign flips with the phase.
momentum :: proc "contextless" (p: Planes, phase: u8) -> (px, py: int) {
	a, b, c, d := int(bits.count_ones(p[0])), int(bits.count_ones(p[1])), int(bits.count_ones(p[2])), int(bits.count_ones(p[3]))
	px, py = a + c - b - d, a + b - c - d
	if phase & 1 == 1 { px, py = -px, -py }
	return px, py
}

// ---- the 128-byte cell ----

// The receipt chain starts from the vault's digest, so the vault cannot be swapped later without breaking it.
cell_init :: proc "contextless" (cell: ^Palindromia_Cell_128, planes, vault_mask: Planes, mode: Rule_Mode, tick: u64 = 0) {
	cell.planes = planes
	cell.vault_mask = vault_mask
	cell_finish(cell, planes, mode, tick, 0, .OK_EVOLVED, planes_digest(vault_mask))
}

cell_evolve :: proc "contextless" (cell: ^Palindromia_Cell_128, steps: u32) -> Palindromia_Receipt_64 {
	if cell.last.status == .UNSET || cell.last.tick_u64 > max(u64) - u64(steps) { return {} }
	given, t := cell.planes, cell.last.tick_u64
	cell.planes = evolve_planes(cell.last.rule_mode, given, t, steps)
	cell_finish(cell, given, cell.last.rule_mode, t + u64(steps), steps, .OK_EVOLVED, cell.last.origin_root)
	return cell.last
}

// Refuses (UNSET receipt, cell untouched) to go back past tick 0.
cell_reverse :: proc "contextless" (cell: ^Palindromia_Cell_128, steps: u32) -> Palindromia_Receipt_64 {
	if cell.last.status == .UNSET || cell.last.tick_u64 < u64(steps) { return {} }
	given, t := cell.planes, cell.last.tick_u64
	cell.planes = reverse_planes(cell.last.rule_mode, given, t, steps)
	cell_finish(cell, given, cell.last.rule_mode, t - u64(steps), steps, .OK_REVERSED, cell.last.origin_root)
	return cell.last
}

@(private)
cell_finish :: proc "contextless" (cell: ^Palindromia_Cell_128, given: Planes, mode: Rule_Mode, tick: u64, cost: u32, status: Palindromia_Status, previous_root: u64) {
	r := receipt_describe(cell.planes, given, mode, tick)
	r.status = status
	r.vault_leak = u16(popcount(cell.planes & ~cell.vault_mask))
	r.eval_cost = cost
	receipt_seal(&r, previous_root)
	cell.last = r
}

// ---- independent scalar reference: one byte per cell, rules stated in words, no bitplanes ----

Grid :: [16][16]u8

grid_from_planes :: proc "contextless" (p: Planes) -> (g: Grid) {
	for r in 0 ..< 16 { for c in 0 ..< 16 {
		plane, bit := cell_locate(r, c)
		g[r][c] = u8((p[plane] >> bit) & 1)
	} }
	return g
}

grid_to_planes :: proc "contextless" (g: Grid) -> (p: Planes) {
	for r in 0 ..< 16 { for c in 0 ..< 16 {
		plane, bit := cell_locate(r, c)
		p[plane] |= u64(g[r][c]) << bit
	} }
	return p
}

// One 2x2 block, in order top-left, top-right, bottom-left, bottom-right.
scalar_block :: proc "contextless" (mode: Rule_Mode, s: [4]u8) -> [4]u8 {
	live := s[0] + s[1] + s[2] + s[3]
	diagonal := live == 2 && s[0] == s[3]
	half_turn := [4]u8{s[3], s[2], s[1], s[0]}
	negative := [4]u8{1 - s[0], 1 - s[1], 1 - s[2], 1 - s[3]}
	switch mode {
	case .HPP: // everything crosses, but a head-on pair leaves along the other diagonal
		return negative if diagonal else half_turn
	case .BBM: // a lone particle crosses, a head-on pair turns, anything else stands still
		if live == 1 { return half_turn }
		return negative if diagonal else s
	case .ROT90: // a lone particle moves one corner clockwise
		return {s[2], s[0], s[3], s[1]} if live == 1 else s
	case .CRITTERS: // two live: nothing; otherwise negate, and three live also turn half way
		if live == 2 { return s }
		return {1 - s[3], 1 - s[2], 1 - s[1], 1 - s[0]} if live == 3 else negative
	case .FEISTEL2X2:
		a := (s[0] != 0) != (s[1] != 0 && s[2] != 0) != (s[3] != 0)
		b := (s[1] != 0) != (s[2] != 0 || a)
		c := (s[2] != 0) != (a && b)
		d := (s[3] != 0) != b != c
		return {u8(d), u8(a), u8(b), u8(c)}
	}
	return s
}

// The inverse is found by trying all 16 states, so it shares nothing with the inverse kernels.
scalar_block_inverse :: proc "contextless" (mode: Rule_Mode, s: [4]u8) -> [4]u8 {
	for v in u8(0) ..< 16 {
		t := [4]u8{v & 1, (v >> 1) & 1, (v >> 2) & 1, v >> 3}
		if scalar_block(mode, t) == s { return t }
	}
	return s
}

scalar_step :: proc "contextless" (mode: Rule_Mode, g: Grid, phase: int, inverse: bool) -> (out: Grid) {
	for i := phase; i < 16 + phase; i += 2 { for j := phase; j < 16 + phase; j += 2 {
		r0, r1, c0, c1 := i & 15, (i + 1) & 15, j & 15, (j + 1) & 15
		s := [4]u8{g[r0][c0], g[r0][c1], g[r1][c0], g[r1][c1]}
		s = scalar_block_inverse(mode, s) if inverse else scalar_block(mode, s)
		out[r0][c0], out[r0][c1], out[r1][c0], out[r1][c1] = s[0], s[1], s[2], s[3]
	} }
	return out
}
