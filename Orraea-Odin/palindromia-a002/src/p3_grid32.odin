package palindromia_a002

// Palindromia V3 Module 1: Native 32x32 (1,024-cell, 128 B state) Bit-Parallel Margolus Engine!
// Maps 1:1 cell-for-cell onto QUANTSUGI-A003 / LIQUITSUGI-A003's 32x32 board while staying L1-cache resident!
// Layout: Planes32 :: [4][4]u64 = 128 B exact:
//   - plane in 0..3 = (even/odd row, even/odd col) of each even 2x2 block
//   - stripe in 0..3 = block-rows [4*stripe .. 4*stripe + 3], 16 block-cols per block-row = 64 bits/u64!
// Supports ALL 6 rules (HPP, BBM, ROT90, CRITTERS, FEISTEL2X2, LIN2X2) + Keyed FEISTEL2X2_32
// + Independent scalar 32x32 reference + 12 B/tick 32x32 Spacetime Fault Surgery (rescuing 512-bit avalanches!).
// Zero floats, zero heap, zero division, zero `do`.

import "core:math/bits"
import pal "../../palindromia/src"

Planes32 :: [4][4]u64
#assert(size_of(Planes32) == 128)

Rule_Mode_V3 :: enum u8 {
	HPP        = 0,
	BBM        = 1,
	ROT90      = 2,
	CRITTERS   = 3,
	FEISTEL2X2 = 4,
	LIN2X2     = 5,
}

popcount32 :: #force_inline proc "contextless" (p: Planes32) -> int {
	s := 0
	for pl in 0 ..< 4 {
		for st in 0 ..< 4 {
			s += int(bits.count_ones(p[pl][st]))
		}
	}
	return s
}

distance32 :: #force_inline proc "contextless" (a, b: Planes32) -> int {
	s := 0
	for pl in 0 ..< 4 {
		for st in 0 ..< 4 {
			s += int(bits.count_ones(a[pl][st] ~ b[pl][st]))
		}
	}
	return s
}

cell_locate32 :: #force_inline proc "contextless" (row, col: int) -> (plane, stripe: int, bit: uint) {
	plane = ((row & 1) << 1) | (col & 1)
	br := (row >> 1) & 15
	bc := (col >> 1) & 15
	stripe = br >> 2
	bit = uint(((br & 3) << 4) | bc)
	return plane, stripe, bit
}

cell_mask32 :: #force_inline proc "contextless" (row, col: int) -> (p: Planes32) {
	pl, st, bit := cell_locate32(row, col)
	p[pl][st] = u64(1) << bit
	return p
}

flip_cell32 :: #force_inline proc "contextless" (p: Planes32, row, col: int) -> Planes32 {
	out := p
	pl, st, bit := cell_locate32(row, col)
	out[pl][st] ~= u64(1) << bit
	return out
}

planes32_xor :: #force_inline proc "contextless" (a, b: Planes32) -> (out: Planes32) {
	for pl in 0 ..< 4 {
		for st in 0 ..< 4 { out[pl][st] = a[pl][st] ~ b[pl][st] }
	}
	return out
}

planes32_or :: #force_inline proc "contextless" (a, b: Planes32) -> (out: Planes32) {
	for pl in 0 ..< 4 {
		for st in 0 ..< 4 { out[pl][st] = a[pl][st] | b[pl][st] }
	}
	return out
}

planes32_and :: #force_inline proc "contextless" (a, b: Planes32) -> (out: Planes32) {
	for pl in 0 ..< 4 {
		for st in 0 ..< 4 { out[pl][st] = a[pl][st] & b[pl][st] }
	}
	return out
}

planes32_andnot :: #force_inline proc "contextless" (a, b: Planes32) -> (out: Planes32) {
	for pl in 0 ..< 4 {
		for st in 0 ..< 4 { out[pl][st] = a[pl][st] & ~b[pl][st] }
	}
	return out
}

// 16-bit lane row rotations and 4-stripe column rotations on 32x32 periodic torus!
@(private)
row_rot_r1_w32 :: #force_inline proc "contextless" (x: u64) -> u64 {
	return ((x & 0xFFFE_FFFE_FFFE_FFFE) >> 1) | ((x & 0x0001_0001_0001_0001) << 15)
}
@(private)
row_rot_l1_w32 :: #force_inline proc "contextless" (x: u64) -> u64 {
	return ((x & 0x7FFF_7FFF_7FFF_7FFF) << 1) | ((x & 0x8000_8000_8000_8000) >> 15)
}
@(private)
row_rot_r1_s32 :: #force_inline proc "contextless" (w: [4]u64) -> [4]u64 {
	return {row_rot_r1_w32(w[0]), row_rot_r1_w32(w[1]), row_rot_r1_w32(w[2]), row_rot_r1_w32(w[3])}
}
@(private)
row_rot_l1_s32 :: #force_inline proc "contextless" (w: [4]u64) -> [4]u64 {
	return {row_rot_l1_w32(w[0]), row_rot_l1_w32(w[1]), row_rot_l1_w32(w[2]), row_rot_l1_w32(w[3])}
}
@(private)
col_rot_d1_s32 :: #force_inline proc "contextless" (w: [4]u64) -> [4]u64 {
	return {
		(w[0] >> 16) | (w[1] << 48),
		(w[1] >> 16) | (w[2] << 48),
		(w[2] >> 16) | (w[3] << 48),
		(w[3] >> 16) | (w[0] << 48),
	}
}
@(private)
col_rot_u1_s32 :: #force_inline proc "contextless" (w: [4]u64) -> [4]u64 {
	return {
		(w[0] << 16) | (w[3] >> 48),
		(w[1] << 16) | (w[0] >> 48),
		(w[2] << 16) | (w[1] >> 48),
		(w[3] << 16) | (w[2] >> 48),
	}
}

// Local 2x2 rule for all 6 modes on a single u64 stripe (64 blocks simultaneously!).
local_rule_v3 :: #force_inline proc "contextless" ($MODE: Rule_Mode_V3, $INVERSE: bool, a, b, c, d: u64) -> (u64, u64, u64, u64) {
	when MODE == .HPP {
		return pal.local_rule(pal.Rule_Mode.HPP, INVERSE, a, b, c, d)
	} else when MODE == .BBM {
		return pal.local_rule(pal.Rule_Mode.BBM, INVERSE, a, b, c, d)
	} else when MODE == .ROT90 {
		return pal.local_rule(pal.Rule_Mode.ROT90, INVERSE, a, b, c, d)
	} else when MODE == .CRITTERS {
		return pal.local_rule(pal.Rule_Mode.CRITTERS, INVERSE, a, b, c, d)
	} else when MODE == .FEISTEL2X2 {
		return pal.local_rule(pal.Rule_Mode.FEISTEL2X2, INVERSE, a, b, c, d)
	} else {
		return lin2x2_local(INVERSE, a, b, c, d)
	}
}

@(private)
step32_even :: #force_inline proc "contextless" ($MODE: Rule_Mode_V3, $INVERSE: bool, p: Planes32) -> (out: Planes32) {
	for s in 0 ..< 4 {
		out[0][s], out[1][s], out[2][s], out[3][s] = local_rule_v3(MODE, INVERSE, p[0][s], p[1][s], p[2][s], p[3][s])
	}
	return out
}

@(private)
step32_odd :: #force_inline proc "contextless" ($MODE: Rule_Mode_V3, $INVERSE: bool, p: Planes32) -> (out: Planes32) {
	ia := p[3]
	ib := row_rot_r1_s32(p[2])
	ic := col_rot_d1_s32(p[1])
	id := row_rot_r1_s32(col_rot_d1_s32(p[0]))
	oa, ob, oc, od: [4]u64
	for s in 0 ..< 4 {
		oa[s], ob[s], oc[s], od[s] = local_rule_v3(MODE, INVERSE, ia[s], ib[s], ic[s], id[s])
	}
	out[0] = col_rot_u1_s32(row_rot_l1_s32(od))
	out[1] = col_rot_u1_s32(oc)
	out[2] = row_rot_l1_s32(ob)
	out[3] = oa
	return out
}

@(private)
run32_fwd :: #force_inline proc "contextless" ($MODE: Rule_Mode_V3, start: Planes32, t0: u64, steps: u32) -> Planes32 {
	p, left := start, steps
	if left > 0 && (t0 & 1) == 1 { p = step32_odd(MODE, false, p); left -= 1 }
	for left >= 2 { p = step32_odd(MODE, false, step32_even(MODE, false, p)); left -= 2 }
	if left == 1 { p = step32_even(MODE, false, p) }
	return p
}

@(private)
run32_rev :: #force_inline proc "contextless" ($MODE: Rule_Mode_V3, end: Planes32, t_end: u64, steps: u32) -> Planes32 {
	p, left := end, steps
	if left > 0 && (t_end & 1) == 1 { p = step32_even(MODE, true, p); left -= 1 }
	for left >= 2 { p = step32_even(MODE, true, step32_odd(MODE, true, p)); left -= 2 }
	if left == 1 { p = step32_odd(MODE, true, p) }
	return p
}

evolve_planes32 :: proc "contextless" (mode: Rule_Mode_V3, p: Planes32, t0: u64, steps: u32) -> Planes32 {
	switch mode {
	case .HPP:        return run32_fwd(.HPP, p, t0, steps)
	case .BBM:        return run32_fwd(.BBM, p, t0, steps)
	case .ROT90:      return run32_fwd(.ROT90, p, t0, steps)
	case .CRITTERS:   return run32_fwd(.CRITTERS, p, t0, steps)
	case .FEISTEL2X2: return run32_fwd(.FEISTEL2X2, p, t0, steps)
	case .LIN2X2:     return run32_fwd(.LIN2X2, p, t0, steps)
	}
	return p
}

reverse_planes32 :: proc "contextless" (mode: Rule_Mode_V3, p: Planes32, t_end: u64, steps: u32) -> Planes32 {
	switch mode {
	case .HPP:        return run32_rev(.HPP, p, t_end, steps)
	case .BBM:        return run32_rev(.BBM, p, t_end, steps)
	case .ROT90:      return run32_rev(.ROT90, p, t_end, steps)
	case .CRITTERS:   return run32_rev(.CRITTERS, p, t_end, steps)
	case .FEISTEL2X2: return run32_rev(.FEISTEL2X2, p, t_end, steps)
	case .LIN2X2:     return run32_rev(.LIN2X2, p, t_end, steps)
	}
	return p
}

// Keyed 32x32 FEISTEL2X2 (100% bijective over 1,024 bits!)
round_key32_at :: proc "contextless" (key: Key256, t: u64) -> (rk: Planes32) {
	s := pal.absorb(0x3332_5041_4C56_3301, t)
	for pl in 0 ..< 4 {
		for st in 0 ..< 4 {
			rk[pl][st] = pal.absorb(s ~ u64(pl * 4 + st + 1), key[(pl + st) & 3])
		}
	}
	return rk
}

step32_keyed_fwd :: #force_inline proc "contextless" (p: Planes32, key: Key256, t: u64) -> Planes32 {
	return evolve_planes32(.FEISTEL2X2, planes32_xor(p, round_key32_at(key, t)), t, 1)
}

step32_keyed_rev :: #force_inline proc "contextless" (p: Planes32, key: Key256, t_after: u64) -> Planes32 {
	t := t_after - 1
	return planes32_xor(reverse_planes32(.FEISTEL2X2, p, t_after, 1), round_key32_at(key, t))
}

evolve_keyed32 :: proc "contextless" (start: Planes32, key: Key256, t0: u64, steps: u32) -> Planes32 {
	p := start
	for i in u32(0) ..< steps { p = step32_keyed_fwd(p, key, t0 + u64(i)) }
	return p
}

reverse_keyed32 :: proc "contextless" (end: Planes32, key: Key256, t_end: u64, steps: u32) -> Planes32 {
	p := end
	for i in u32(0) ..< steps { p = step32_keyed_rev(p, key, t_end - u64(i)) }
	return p
}

// ---- Independent 32x32 Scalar Reference Oracle (zero bitplane math shared!) ----

Grid32 :: [32][32]u8

grid32_from_planes :: proc "contextless" (p: Planes32) -> (g: Grid32) {
	for r in 0 ..< 32 {
		for c in 0 ..< 32 {
			pl, st, bit := cell_locate32(r, c)
			g[r][c] = u8((p[pl][st] >> bit) & 1)
		}
	}
	return g
}

grid32_to_planes :: proc "contextless" (g: Grid32) -> (p: Planes32) {
	for r in 0 ..< 32 {
		for c in 0 ..< 32 {
			if g[r][c] != 0 {
				pl, st, bit := cell_locate32(r, c)
				p[pl][st] |= u64(1) << bit
			}
		}
	}
	return p
}

scalar_block_v3 :: proc "contextless" (mode: Rule_Mode_V3, s: [4]u8) -> [4]u8 {
	if mode == .LIN2X2 {
		a := s[0] ~ s[1]
		b := s[1] ~ s[2]
		c := s[2] ~ s[3]
		d := s[3] ~ a
		return {d, a, b, c}
	}
	return pal.scalar_block(pal.Rule_Mode(mode), s)
}

scalar_step32 :: proc "contextless" (mode: Rule_Mode_V3, g: Grid32, phase: int) -> (out: Grid32) {
	for i := phase; i < 32 + phase; i += 2 {
		for j := phase; j < 32 + phase; j += 2 {
			r0, r1, c0, c1 := i & 31, (i + 1) & 31, j & 31, (j + 1) & 31
			s := scalar_block_v3(mode, {g[r0][c0], g[r0][c1], g[r1][c0], g[r1][c1]})
			out[r0][c0], out[r0][c1], out[r1][c0], out[r1][c1] = s[0], s[1], s[2], s[3]
		}
	}
	return out
}

// ---- 12 B/tick 32x32 Spacetime Breadcrumbs & Fault Surgery (rescues 512-bit avalanches!) ----

Breadcrumb12_32 :: struct {
	row_par:  u32,
	col_par:  u32,
	diag_par: u32, // ((r - c) & 31)
}
#assert(size_of(Breadcrumb12_32) == 12)

breadcrumb12_of :: proc "contextless" (p: Planes32) -> (b: Breadcrumb12_32) {
	for pl in 0 ..< 4 {
		r_off := (pl >> 1) & 1
		c_off := pl & 1
		for st in 0 ..< 4 {
			w := p[pl][st]
			for w != 0 {
				bit := int(bits.count_trailing_zeros(w))
				w &= w - 1
				br := (st << 2) | (bit >> 4)
				bc := bit & 15
				r := (br << 1) | r_off
				c := (bc << 1) | c_off
				b.row_par  ~= u32(1) << uint(r)
				b.col_par  ~= u32(1) << uint(c)
				b.diag_par ~= u32(1) << uint((r - c) & 31)
			}
		}
	}
	return b
}

evolve32_with_breadcrumbs :: proc "contextless" (
	start:   Planes32,
	mode:    Rule_Mode_V3,
	use_key: bool,
	key:     Key256,
	horizon: u32,
	trace:   []Breadcrumb12_32,
) -> Planes32 {
	cur := start
	if len(trace) > 0 { trace[0] = breadcrumb12_of(cur) }
	for t in u32(0) ..< horizon {
		cur = step32_keyed_fwd(cur, key, u64(t)) if use_key else evolve_planes32(mode, cur, u64(t), 1)
		if int(t + 1) < len(trace) { trace[t + 1] = breadcrumb12_of(cur) }
	}
	return cur
}

Surgery32_Result :: struct {
	status:        Surgery_Status,
	fault_tick:    u32,
	fault_count:   u8,
	fault_r:       [2]u8,
	fault_c:       [2]u8,
	origin:        Planes32,
	final_clean:   Planes32,
	final_hamming: u16,
}

@(private)
verify_repaired_rewind32 :: proc "contextless" (
	state_at_t: Planes32,
	t:          u32,
	mode:       Rule_Mode_V3,
	use_key:    bool,
	key:        Key256,
	trace:      []Breadcrumb12_32,
	check_vault: bool,
	vault_mask:  Planes32,
) -> (origin: Planes32, ok: bool) {
	cur := state_at_t
	for k := t; k > 0; k -= 1 {
		cur = step32_keyed_rev(cur, key, u64(k)) if use_key else reverse_planes32(mode, cur, u64(k), 1)
		if breadcrumb12_of(cur) != trace[k - 1] {
			return {}, false
		}
	}
	if check_vault && popcount32(planes32_andnot(cur, vault_mask)) != 0 {
		return {}, false
	}
	return cur, true
}

// Pinpoint and surgically undo 1-bit OR simultaneous 2-bit mid-flight cosmic rays on 32x32 (1,024 cells)!
// Uses ONLY 12 B/tick breadcrumbs (10.7x smaller than 128 B/tick full state snapshots!).
spacetime_surgery32 :: proc "contextless" (
	y_T:         Planes32,
	mode:        Rule_Mode_V3,
	use_key:     bool,
	key:         Key256,
	horizon:     u32,
	trace:       []Breadcrumb12_32,
	check_vault: bool     = false,
	vault_mask:  Planes32 = {},
) -> (res: Surgery32_Result) {
	if len(trace) <= int(horizon) {
		res.status = .FAILED_UNLOCALIZED
		return res
	}
	if breadcrumb12_of(y_T) == trace[horizon] {
		orig, ok := verify_repaired_rewind32(y_T, horizon, mode, use_key, key, trace, check_vault, vault_mask)
		if ok {
			res.status = .NO_FAULT_CLEAN
			res.origin = orig
			res.final_clean = y_T
			return res
		}
	}

	// Pass 1: First (latest) 1-bit collapse!
	cur := y_T
	for step_i in u32(0) ..= horizon {
		t := horizon - step_i
		b := breadcrumb12_of(cur)
		dr := b.row_par ~ trace[t].row_par
		dc := b.col_par ~ trace[t].col_par
		dd := b.diag_par ~ trace[t].diag_par
		if int(bits.count_ones(dr)) == 1 && int(bits.count_ones(dc)) == 1 && int(bits.count_ones(dd)) == 1 {
			r0 := int(bits.count_trailing_zeros(dr))
			c0 := int(bits.count_trailing_zeros(dc))
			d0 := int(bits.count_trailing_zeros(dd))
			if ((r0 - c0) & 31) == d0 {
				cand := flip_cell32(cur, r0, c0)
				orig, ok := verify_repaired_rewind32(cand, t, mode, use_key, key, trace, check_vault, vault_mask)
				if ok {
					res.status = .REPAIRED_1BIT
					res.fault_tick = t
					res.fault_count = 1
					res.fault_r[0] = u8(r0)
					res.fault_c[0] = u8(c0)
					res.origin = orig
					res.final_clean = evolve_keyed32(orig, key, 0, horizon) if use_key else evolve_planes32(mode, orig, 0, horizon)
					res.final_hamming = u16(distance32(y_T, res.final_clean))
					return res
				}
			}
		}
		if t > 0 {
			cur = step32_keyed_rev(cur, key, u64(t)) if use_key else reverse_planes32(mode, cur, u64(t), 1)
		}
	}

	// Pass 2: First (latest) simultaneous 2-bit collapse!
	cur = y_T
	for step_i in u32(0) ..= horizon {
		t := horizon - step_i
		b := breadcrumb12_of(cur)
		dr := b.row_par ~ trace[t].row_par
		dc := b.col_par ~ trace[t].col_par
		dd := b.diag_par ~ trace[t].diag_par
		pr := int(bits.count_ones(dr))
		pc := int(bits.count_ones(dc))
		pd := int(bits.count_ones(dd))

		if pr == 2 && pc == 2 && (pd == 2 || pd == 0) {
			r0 := int(bits.count_trailing_zeros(dr))
			r1 := int(bits.count_trailing_zeros(dr & (dr - 1)))
			c0 := int(bits.count_trailing_zeros(dc))
			c1 := int(bits.count_trailing_zeros(dc & (dc - 1)))
			pairs := [2][4]int{{r0, c0, r1, c1}, {r0, c1, r1, c0}}
			for pi in 0 ..< 2 {
				ar, ac, br, bc := pairs[pi][0], pairs[pi][1], pairs[pi][2], pairs[pi][3]
				exp_dd := (u32(1) << uint((ar - ac) & 31)) ~ (u32(1) << uint((br - bc) & 31))
				if exp_dd != dd { continue }
				cand := flip_cell32(flip_cell32(cur, ar, ac), br, bc)
				orig, ok := verify_repaired_rewind32(cand, t, mode, use_key, key, trace, check_vault, vault_mask)
				if ok {
					res.status = .REPAIRED_2BIT
					res.fault_tick = t
					res.fault_count = 2
					res.fault_r = {u8(ar), u8(br)}
					res.fault_c = {u8(ac), u8(bc)}
					res.origin = orig
					res.final_clean = evolve_keyed32(orig, key, 0, horizon) if use_key else evolve_planes32(mode, orig, 0, horizon)
					res.final_hamming = u16(distance32(y_T, res.final_clean))
					return res
				}
			}
		}
		if pr == 0 && pc == 2 && pd == 2 {
			c0 := int(bits.count_trailing_zeros(dc))
			c1 := int(bits.count_trailing_zeros(dc & (dc - 1)))
			d0 := int(bits.count_trailing_zeros(dd))
			d1 := int(bits.count_trailing_zeros(dd & (dd - 1)))
			cand_r := [2]int{(d0 + c0) & 31, (d1 + c0) & 31}
			for ri in 0 ..< 2 {
				r := cand_r[ri]
				exp_dd := (u32(1) << uint((r - c0) & 31)) ~ (u32(1) << uint((r - c1) & 31))
				if exp_dd != dd { continue }
				cand := flip_cell32(flip_cell32(cur, r, c0), r, c1)
				orig, ok := verify_repaired_rewind32(cand, t, mode, use_key, key, trace, check_vault, vault_mask)
				if ok {
					res.status = .REPAIRED_2BIT
					res.fault_tick = t
					res.fault_count = 2
					res.fault_r = {u8(r), u8(r)}
					res.fault_c = {u8(c0), u8(c1)}
					res.origin = orig
					res.final_clean = evolve_keyed32(orig, key, 0, horizon) if use_key else evolve_planes32(mode, orig, 0, horizon)
					res.final_hamming = u16(distance32(y_T, res.final_clean))
					return res
				}
			}
		}
		if pr == 2 && pc == 0 && pd == 2 {
			r0 := int(bits.count_trailing_zeros(dr))
			r1 := int(bits.count_trailing_zeros(dr & (dr - 1)))
			d0 := int(bits.count_trailing_zeros(dd))
			d1 := int(bits.count_trailing_zeros(dd & (dd - 1)))
			cand_c := [2]int{(r0 - d0) & 31, (r0 - d1) & 31}
			for ci in 0 ..< 2 {
				c := cand_c[ci]
				exp_dd := (u32(1) << uint((r0 - c) & 31)) ~ (u32(1) << uint((r1 - c) & 31))
				if exp_dd != dd { continue }
				cand := flip_cell32(flip_cell32(cur, r0, c), r1, c)
				orig, ok := verify_repaired_rewind32(cand, t, mode, use_key, key, trace, check_vault, vault_mask)
				if ok {
					res.status = .REPAIRED_2BIT
					res.fault_tick = t
					res.fault_count = 2
					res.fault_r = {u8(r0), u8(r1)}
					res.fault_c = {u8(c), u8(c)}
					res.origin = orig
					res.final_clean = evolve_keyed32(orig, key, 0, horizon) if use_key else evolve_planes32(mode, orig, 0, horizon)
					res.final_hamming = u16(distance32(y_T, res.final_clean))
					return res
				}
			}
		}
		if t > 0 {
			cur = step32_keyed_rev(cur, key, u64(t)) if use_key else reverse_planes32(mode, cur, u64(t), 1)
		}
	}

	res.status = .FAILED_UNLOCALIZED
	return res
}

// ---- V3 Rolling Checkpointed Self-Healing (survives arbitrarily many sequential cosmic rays!) ----
// Runs `windows` consecutive windows of `win_ticks` ticks (e.g. 8 windows x 16 ticks = 128 ticks!).
// At the end of each window, compares breadcrumb against clean reference; if corrupted by 1-bit or 2-bit
// mid-flight cosmic ray inside that window, rewinds ONLY that window (`win_ticks` ticks), repairs bit-exact,
// re-evolves to window end, and proceeds cleanly to the next window!
Rolling_Heal_Result :: struct {
	final_state:     Planes32,
	windows_total:   u32,
	windows_healed:  u32,
	windows_failed:  u32,
	max_avalanche:   u16,
	sum_avalanche:   u32,
	exact_end_match: bool,
	exact_rewind_t0: bool,
}

rolling_checkpointed_run32 :: proc "contextless" (
	start:         Planes32,
	mode:          Rule_Mode_V3,
	use_key:       bool,
	key:           Key256,
	windows:       u32,
	win_ticks:     u32, // must be <= 32
	fault_offset:  []u32, // per-window fault tick offset in [0, win_ticks-1]
	fault_cnt:     []u8,  // 0, 1, or 2 bits flipped in that window
	fr0, fc0:      []u8,
	fr1, fc1:      []u8,
) -> (res: Rolling_Heal_Result) {
	res.windows_total = windows
	if win_ticks == 0 || win_ticks > 32 {
		res.windows_failed = windows
		return res
	}
	cur_clean := start
	cur_live  := start
	trace: [33]Breadcrumb12_32

	for wi in u32(0) ..< windows {
		t_base := u64(wi * win_ticks)
		// Compute clean window breadcrumbs (12 B/tick)
		trace[0] = breadcrumb12_of(cur_clean)
		next_clean := cur_clean
		for s in u32(0) ..< win_ticks {
			next_clean = step32_keyed_fwd(next_clean, key, t_base + u64(s)) if use_key else evolve_planes32(mode, next_clean, t_base + u64(s), 1)
			trace[s + 1] = breadcrumb12_of(next_clean)
		}

		// Simulate live window with injected cosmic ray at fault_offset[wi]
		fc := fault_cnt[wi] if int(wi) < len(fault_cnt) else 0
		fo := fault_offset[wi] if int(wi) < len(fault_offset) else 0
		live := cur_live
		for s in u32(0) ..< win_ticks {
			if fc >= 1 && s == fo {
				live = flip_cell32(live, int(fr0[wi]), int(fc0[wi]))
				if fc >= 2 {
					live = flip_cell32(live, int(fr1[wi]), int(fc1[wi]))
				}
			}
			live = step32_keyed_fwd(live, key, t_base + u64(s)) if use_key else evolve_planes32(mode, live, t_base + u64(s), 1)
		}

		// Window-end checkpoint: if breadcrumb mismatches, run local window surgery!
		if breadcrumb12_of(live) != trace[win_ticks] {
			av := u16(distance32(live, next_clean))
			if av > res.max_avalanche { res.max_avalanche = av }
			res.sum_avalanche += u32(av)
			// Rewind window [t_base .. t_base + win_ticks] via local shifted key/phase helper
			repaired, ok := window_surgery32(live, mode, use_key, key, t_base, win_ticks, trace[:win_ticks + 1])
			if ok {
				live = repaired
				res.windows_healed += 1
			} else {
				res.windows_failed += 1
			}
		}

		cur_clean = next_clean
		cur_live = live
	}

	res.final_state = cur_live
	res.exact_end_match = (cur_live == cur_clean)
	total_steps := windows * win_ticks
	rev0 := reverse_keyed32(cur_live, key, u64(total_steps), total_steps) if use_key else reverse_planes32(mode, cur_live, u64(total_steps), total_steps)
	res.exact_rewind_t0 = (rev0 == start)
	return res
}

@(private)
window_verify_rewind32 :: proc "contextless" (
	st:      Planes32,
	s_idx:   u32,
	mode:    Rule_Mode_V3,
	use_key: bool,
	key:     Key256,
	t_base:  u64,
	trace:   []Breadcrumb12_32,
) -> (win_start: Planes32, ok: bool) {
	cur := st
	for k := s_idx; k > 0; k -= 1 {
		cur = step32_keyed_rev(cur, key, t_base + u64(k)) if use_key else reverse_planes32(mode, cur, t_base + u64(k), 1)
		if breadcrumb12_of(cur) != trace[k - 1] {
			return {}, false
		}
	}
	return cur, true
}

@(private)
window_surgery32 :: proc "contextless" (
	y_end:     Planes32,
	mode:      Rule_Mode_V3,
	use_key:   bool,
	key:       Key256,
	t_base:    u64,
	win_ticks: u32,
	trace:     []Breadcrumb12_32,
) -> (clean_end: Planes32, ok: bool) {
	// Pass 1: 1-bit collapse inside [t_base .. t_base + win_ticks]
	cur := y_end
	for si in u32(0) ..= win_ticks {
		s := win_ticks - si
		b := breadcrumb12_of(cur)
		dr := b.row_par ~ trace[s].row_par
		dc := b.col_par ~ trace[s].col_par
		dd := b.diag_par ~ trace[s].diag_par
		if int(bits.count_ones(dr)) == 1 && int(bits.count_ones(dc)) == 1 && int(bits.count_ones(dd)) == 1 {
			r0 := int(bits.count_trailing_zeros(dr))
			c0 := int(bits.count_trailing_zeros(dc))
			d0 := int(bits.count_trailing_zeros(dd))
			if ((r0 - c0) & 31) == d0 {
				cand := flip_cell32(cur, r0, c0)
				ws, vok := window_verify_rewind32(cand, s, mode, use_key, key, t_base, trace)
				if vok {
					ce := evolve_keyed32(ws, key, t_base, win_ticks) if use_key else evolve_planes32(mode, ws, t_base, win_ticks)
					return ce, true
				}
			}
		}
		if s > 0 {
			cur = step32_keyed_rev(cur, key, t_base + u64(s)) if use_key else reverse_planes32(mode, cur, t_base + u64(s), 1)
		}
	}
	// Pass 2: simultaneous 2-bit collapse inside [t_base .. t_base + win_ticks]
	cur = y_end
	for si in u32(0) ..= win_ticks {
		s := win_ticks - si
		b := breadcrumb12_of(cur)
		dr := b.row_par ~ trace[s].row_par
		dc := b.col_par ~ trace[s].col_par
		dd := b.diag_par ~ trace[s].diag_par
		pr, pc, pd := int(bits.count_ones(dr)), int(bits.count_ones(dc)), int(bits.count_ones(dd))
		if pr == 2 && pc == 2 && (pd == 2 || pd == 0) {
			r0 := int(bits.count_trailing_zeros(dr))
			r1 := int(bits.count_trailing_zeros(dr & (dr - 1)))
			c0 := int(bits.count_trailing_zeros(dc))
			c1 := int(bits.count_trailing_zeros(dc & (dc - 1)))
			pairs := [2][4]int{{r0, c0, r1, c1}, {r0, c1, r1, c0}}
			for pi in 0 ..< 2 {
				ar, ac, br, bc := pairs[pi][0], pairs[pi][1], pairs[pi][2], pairs[pi][3]
				if ((u32(1) << uint((ar - ac) & 31)) ~ (u32(1) << uint((br - bc) & 31))) != dd { continue }
				cand := flip_cell32(flip_cell32(cur, ar, ac), br, bc)
				ws, vok := window_verify_rewind32(cand, s, mode, use_key, key, t_base, trace)
				if vok {
					ce := evolve_keyed32(ws, key, t_base, win_ticks) if use_key else evolve_planes32(mode, ws, t_base, win_ticks)
					return ce, true
				}
			}
		}
		if pr == 0 && pc == 2 && pd == 2 {
			c0 := int(bits.count_trailing_zeros(dc))
			c1 := int(bits.count_trailing_zeros(dc & (dc - 1)))
			d0 := int(bits.count_trailing_zeros(dd))
			d1 := int(bits.count_trailing_zeros(dd & (dd - 1)))
			cand_r := [2]int{(d0 + c0) & 31, (d1 + c0) & 31}
			for ri in 0 ..< 2 {
				r := cand_r[ri]
				if ((u32(1) << uint((r - c0) & 31)) ~ (u32(1) << uint((r - c1) & 31))) != dd { continue }
				cand := flip_cell32(flip_cell32(cur, r, c0), r, c1)
				ws, vok := window_verify_rewind32(cand, s, mode, use_key, key, t_base, trace)
				if vok {
					ce := evolve_keyed32(ws, key, t_base, win_ticks) if use_key else evolve_planes32(mode, ws, t_base, win_ticks)
					return ce, true
				}
			}
		}
		if pr == 2 && pc == 0 && pd == 2 {
			r0 := int(bits.count_trailing_zeros(dr))
			r1 := int(bits.count_trailing_zeros(dr & (dr - 1)))
			d0 := int(bits.count_trailing_zeros(dd))
			d1 := int(bits.count_trailing_zeros(dd & (dd - 1)))
			cand_c := [2]int{(r0 - d0) & 31, (r0 - d1) & 31}
			for ci in 0 ..< 2 {
				c := cand_c[ci]
				if ((u32(1) << uint((r0 - c) & 31)) ~ (u32(1) << uint((r1 - c) & 31))) != dd { continue }
				cand := flip_cell32(flip_cell32(cur, r0, c), r1, c)
				ws, vok := window_verify_rewind32(cand, s, mode, use_key, key, t_base, trace)
				if vok {
					ce := evolve_keyed32(ws, key, t_base, win_ticks) if use_key else evolve_planes32(mode, ws, t_base, win_ticks)
					return ce, true
				}
			}
		}
		if s > 0 {
			cur = step32_keyed_rev(cur, key, t_base + u64(s)) if use_key else reverse_planes32(mode, cur, t_base + u64(s), 1)
		}
	}
	return {}, false
}
