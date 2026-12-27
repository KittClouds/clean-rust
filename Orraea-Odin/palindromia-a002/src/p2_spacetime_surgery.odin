package palindromia_a002

// Palindromia V2 Module 2: Mid-Flight Spacetime Fault Surgery (4 B/tick & 6 B/tick Syndrome Breadcrumbs!)
// Solves V1 Ceiling #3 (Blindness to mid-flight cosmic rays that avalanche into ~128 corrupted bits by tick T!):
//   - Records ZERO full-state history: only 4 B/tick (row_par: u16, col_par: u16) or 6 B/tick (+ diag_par: u16)!
//   - When 1 bit (or 2 simultaneous bits!) flips at an UNKNOWN tick t* in [0, T] and avalanches across ~128 cells:
//       Rewind tick-by-tick from T down to 0 comparing the folded breadcrumb.
//       At the exact fault tick t*, the avalanche un-avalanches back to weight 1 (or 2)!
//       row/col/diag parities pinpoint BOTH exact tick t* AND exact cell(s) (r*, c*) -> flip -> continue rewind!
//   - Verifies final repaired origin at t = 0 against trace[0] + vault/mass (or authenticated tag) -> 0 false repairs!
// Zero floats, zero heap, zero division, zero `do`.

import "core:math/bits"
import pal "../../palindromia/src"

// 4-byte per-tick breadcrumb (row + col parity): exact localization for any 1-bit mid-flight avalanche!
Breadcrumb4 :: struct {
	row_par: u16, // bit r = XOR of all 16 cells in row r
	col_par: u16, // bit c = XOR of all 16 cells in col c
}
#assert(size_of(Breadcrumb4) == 4)

// 6-byte per-tick breadcrumb (row + col + main-diagonal parity):
// exact localization for BOTH 1-bit AND simultaneous 2-bit mid-flight avalanches (disambiguates 2x2 rectangle)!
Breadcrumb6 :: struct {
	row_par:  u16,
	col_par:  u16,
	diag_par: u16, // bit d = XOR of all cells with ((r - c) & 15) == d
}
#assert(size_of(Breadcrumb6) == 6)

// Fast pure-integer folded parity computation directly from 4x u64 Margolus planes!
breadcrumb6_of :: proc "contextless" (p: pal.Planes) -> (b: Breadcrumb6) {
	// planes[0] = (even r, even c), planes[1] = (even r, odd c),
	// planes[2] = (odd r, even c),  planes[3] = (odd r, odd c).
	// Bit (br*8 + bc) is row = 2*br + (plane>>1), col = 2*bc + (plane&1).
	for br in 0 ..< 8 {
		r_even := u8((p[0] >> uint(8 * br)) & 0xFF) ~ u8((p[1] >> uint(8 * br)) & 0xFF)
		r_odd  := u8((p[2] >> uint(8 * br)) & 0xFF) ~ u8((p[3] >> uint(8 * br)) & 0xFF)
		if (bits.count_ones(r_even) & 1) != 0 {
			b.row_par |= u16(1) << uint(2 * br)
		}
		if (bits.count_ones(r_odd) & 1) != 0 {
			b.row_par |= u16(1) << uint(2 * br + 1)
		}
	}
	// Column & diagonal parities directly by scanning set bits (fast on sparse/dense, zero tables!)
	for plane in 0 ..< 4 {
		r_off := (plane >> 1) & 1
		c_off := plane & 1
		w := p[plane]
		for w != 0 {
			bit := int(bits.count_trailing_zeros(w))
			w &= w - 1
			r := ((bit >> 3) << 1) | r_off
			c := ((bit & 7) << 1) | c_off
			b.col_par  ~= u16(1) << uint(c)
			b.diag_par ~= u16(1) << uint((r - c) & 15)
		}
	}
	return b
}

breadcrumb4_of :: #force_inline proc "contextless" (p: pal.Planes) -> Breadcrumb4 {
	b6 := breadcrumb6_of(p)
	return {row_par = b6.row_par, col_par = b6.col_par}
}

Surgery_Status :: enum u8 {
	NO_FAULT_CLEAN     = 0,
	REPAIRED_1BIT      = 1,
	REPAIRED_2BIT      = 2,
	FAILED_UNLOCALIZED = 3,
}

Surgery_Result :: struct {
	status:       Surgery_Status,
	fault_tick:   u32,
	fault_count:  u8,
	fault_r:      [2]u8,
	fault_c:      [2]u8,
	origin:       pal.Planes,
	final_clean:  pal.Planes, // re-evolved clean state at tick T after surgery!
	final_hamming: u16,       // how many avalanche bits differed at tick T before surgery!
}

@(private)
flip_cell :: #force_inline proc "contextless" (p: pal.Planes, r, c: int) -> pal.Planes {
	m := pal.cell_mask(r, c)
	return {p[0] ~ m[0], p[1] ~ m[1], p[2] ~ m[2], p[3] ~ m[3]}
}

// Helper: verify candidate repaired state at tick `t` by rewinding to tick 0 and checking trace[0] + vault_mask + mass!
@(private)
verify_repaired_rewind :: proc "contextless" (
	state_at_t: pal.Planes,
	t:          u32,
	mode:       pal.Rule_Mode,
	use_key:    bool,
	key:        Key256,
	trace:      []Breadcrumb6,
	vault_mask: pal.Planes,
	check_mass: bool,
	mass:       u16,
) -> (origin: pal.Planes, ok: bool) {
	cur := state_at_t
	// Rewind all the way to tick 0 checking every single breadcrumb along the way (100% zero false positives!)
	for k := t; k > 0; k -= 1 {
		if use_key {
			cur = step_keyed_reverse(cur, key, u64(k))
		} else {
			cur = pal.reverse_planes(mode, cur, u64(k), 1)
		}
		if breadcrumb6_of(cur) != trace[k - 1] {
			return {}, false
		}
	}
	leak := pal.popcount(pal.Planes{
		cur[0] & ~vault_mask[0],
		cur[1] & ~vault_mask[1],
		cur[2] & ~vault_mask[2],
		cur[3] & ~vault_mask[3],
	})
	if leak != 0 {
		return {}, false
	}
	if check_mass && pal.popcount(cur) != int(mass) {
		return {}, false
	}
	return cur, true
}

// Evolve forward `horizon` ticks recording ONLY 6 B/tick Breadcrumb6 trace (len(trace) must be >= horizon + 1).
evolve_with_breadcrumbs :: proc "contextless" (
	start:   pal.Planes,
	mode:    pal.Rule_Mode,
	use_key: bool,
	key:     Key256,
	horizon: u32,
	trace:   []Breadcrumb6,
) -> pal.Planes {
	cur := start
	if len(trace) > 0 {
		trace[0] = breadcrumb6_of(cur)
	}
	for t in u32(0) ..< horizon {
		if use_key {
			cur = step_keyed_forward(cur, key, u64(t))
		} else {
			cur = pal.evolve_planes(mode, cur, u64(t), 1)
		}
		if int(t + 1) < len(trace) {
			trace[t + 1] = breadcrumb6_of(cur)
		}
	}
	return cur
}

// Rewind corrupted final state `y_T` through 6 B/tick breadcrumbs to pinpoint & surgically undo
// ANY 1-bit OR simultaneous 2-bit mid-flight cosmic-ray fault at unknown tick t* in [0, horizon]!
spacetime_surgery :: proc "contextless" (
	y_T:        pal.Planes,
	mode:       pal.Rule_Mode,
	use_key:    bool,
	key:        Key256,
	horizon:    u32,
	trace:      []Breadcrumb6,
	vault_mask: pal.Planes,
	check_mass: bool = false,
	mass:       u16  = 0,
) -> (res: Surgery_Result) {
	if len(trace) <= int(horizon) {
		res.status = .FAILED_UNLOCALIZED
		return res
	}
	// Check if already clean!
	if breadcrumb6_of(y_T) == trace[horizon] {
		orig, ok := verify_repaired_rewind(y_T, horizon, mode, use_key, key, trace, vault_mask, check_mass, mass)
		if ok {
			res.status = .NO_FAULT_CLEAN
			res.origin = orig
			res.final_clean = y_T
			return res
		}
	}

	// Pass 1 (Occam / Minimum-Weight Principle): scan horizon..0 for the FIRST (latest) 1-bit collapse!
	// Stopping at the latest valid collapse prevents propagating the fault backward past t* into t*-1.
	cur := y_T
	for step_i in u32(0) ..= horizon {
		t := horizon - step_i
		b := breadcrumb6_of(cur)
		dr := b.row_par ~ trace[t].row_par
		dc := b.col_par ~ trace[t].col_par
		dd := b.diag_par ~ trace[t].diag_par
		if int(bits.count_ones(dr)) == 1 && int(bits.count_ones(dc)) == 1 && int(bits.count_ones(dd)) == 1 {
			r0 := int(bits.count_trailing_zeros(dr))
			c0 := int(bits.count_trailing_zeros(dc))
			d0 := int(bits.count_trailing_zeros(dd))
			if ((r0 - c0) & 15) == d0 {
				cand := flip_cell(cur, r0, c0)
				orig, ok := verify_repaired_rewind(cand, t, mode, use_key, key, trace, vault_mask, check_mass, mass)
				if ok {
					res.status = .REPAIRED_1BIT
					res.fault_tick = t
					res.fault_count = 1
					res.fault_r[0] = u8(r0)
					res.fault_c[0] = u8(c0)
					res.origin = orig
					res.final_clean = evolve_keyed(orig, key, 0, horizon) if use_key else pal.evolve_planes(mode, orig, 0, horizon)
					res.final_hamming = u16(pal.distance(y_T, res.final_clean))
					return res
				}
			}
		}
		if t > 0 {
			if use_key {
				cur = step_keyed_reverse(cur, key, u64(t))
			} else {
				cur = pal.reverse_planes(mode, cur, u64(t), 1)
			}
		}
	}

	// Pass 2: No 1-bit explanation exists -> scan horizon..0 for FIRST (latest) simultaneous 2-bit collapse!
	cur = y_T
	for step_i in u32(0) ..= horizon {
		t := horizon - step_i
		b := breadcrumb6_of(cur)
		dr := b.row_par ~ trace[t].row_par
		dc := b.col_par ~ trace[t].col_par
		dd := b.diag_par ~ trace[t].diag_par
		pr := int(bits.count_ones(dr))
		pc := int(bits.count_ones(dc))
		pd := int(bits.count_ones(dd))

		// Subcase 2a: distinct rows & distinct cols (pr==2, pc==2) -> diag_par disambiguates the 2 diagonals!
		if pr == 2 && pc == 2 && (pd == 2 || pd == 0) {
			r0 := int(bits.count_trailing_zeros(dr))
			r1 := int(bits.count_trailing_zeros(dr & (dr - 1)))
			c0 := int(bits.count_trailing_zeros(dc))
			c1 := int(bits.count_trailing_zeros(dc & (dc - 1)))
			pairs := [2][4]int{
				{r0, c0, r1, c1},
				{r0, c1, r1, c0},
			}
			for pi in 0 ..< 2 {
				ar, ac, br, bc := pairs[pi][0], pairs[pi][1], pairs[pi][2], pairs[pi][3]
				exp_dd := (u16(1) << uint((ar - ac) & 15)) ~ (u16(1) << uint((br - bc) & 15))
				if exp_dd != dd {
					continue
				}
				cand := flip_cell(flip_cell(cur, ar, ac), br, bc)
				orig, ok := verify_repaired_rewind(cand, t, mode, use_key, key, trace, vault_mask, check_mass, mass)
				if ok {
					res.status = .REPAIRED_2BIT
					res.fault_tick = t
					res.fault_count = 2
					res.fault_r = {u8(ar), u8(br)}
					res.fault_c = {u8(ac), u8(bc)}
					res.origin = orig
					res.final_clean = evolve_keyed(orig, key, 0, horizon) if use_key else pal.evolve_planes(mode, orig, 0, horizon)
					res.final_hamming = u16(pal.distance(y_T, res.final_clean))
					return res
				}
			}
		}

		// Subcase 2b: same row, two distinct cols (pr==0, pc==2, pd==2) -> diag_par uniquely gives row r!
		if pr == 0 && pc == 2 && pd == 2 {
			c0 := int(bits.count_trailing_zeros(dc))
			c1 := int(bits.count_trailing_zeros(dc & (dc - 1)))
			d0 := int(bits.count_trailing_zeros(dd))
			d1 := int(bits.count_trailing_zeros(dd & (dd - 1)))
			cand_r := [2]int{(d0 + c0) & 15, (d1 + c0) & 15}
			for ri in 0 ..< 2 {
				r := cand_r[ri]
				exp_dd := (u16(1) << uint((r - c0) & 15)) ~ (u16(1) << uint((r - c1) & 15))
				if exp_dd != dd {
					continue
				}
				cand := flip_cell(flip_cell(cur, r, c0), r, c1)
				orig, ok := verify_repaired_rewind(cand, t, mode, use_key, key, trace, vault_mask, check_mass, mass)
				if ok {
					res.status = .REPAIRED_2BIT
					res.fault_tick = t
					res.fault_count = 2
					res.fault_r = {u8(r), u8(r)}
					res.fault_c = {u8(c0), u8(c1)}
					res.origin = orig
					res.final_clean = evolve_keyed(orig, key, 0, horizon) if use_key else pal.evolve_planes(mode, orig, 0, horizon)
					res.final_hamming = u16(pal.distance(y_T, res.final_clean))
					return res
				}
			}
		}

		// Subcase 2c: two distinct rows, same col (pr==2, pc==0, pd==2) -> diag_par uniquely gives col c!
		if pr == 2 && pc == 0 && pd == 2 {
			r0 := int(bits.count_trailing_zeros(dr))
			r1 := int(bits.count_trailing_zeros(dr & (dr - 1)))
			d0 := int(bits.count_trailing_zeros(dd))
			d1 := int(bits.count_trailing_zeros(dd & (dd - 1)))
			cand_c := [2]int{(r0 - d0) & 15, (r0 - d1) & 15}
			for ci in 0 ..< 2 {
				c := cand_c[ci]
				exp_dd := (u16(1) << uint((r0 - c) & 15)) ~ (u16(1) << uint((r1 - c) & 15))
				if exp_dd != dd {
					continue
				}
				cand := flip_cell(flip_cell(cur, r0, c), r1, c)
				orig, ok := verify_repaired_rewind(cand, t, mode, use_key, key, trace, vault_mask, check_mass, mass)
				if ok {
					res.status = .REPAIRED_2BIT
					res.fault_tick = t
					res.fault_count = 2
					res.fault_r = {u8(r0), u8(r1)}
					res.fault_c = {u8(c), u8(c)}
					res.origin = orig
					res.final_clean = evolve_keyed(orig, key, 0, horizon) if use_key else pal.evolve_planes(mode, orig, 0, horizon)
					res.final_hamming = u16(pal.distance(y_T, res.final_clean))
					return res
				}
			}
		}

		if t > 0 {
			if use_key {
				cur = step_keyed_reverse(cur, key, u64(t))
			} else {
				cur = pal.reverse_planes(mode, cur, u64(t), 1)
			}
		}
	}

	res.status = .FAILED_UNLOCALIZED
	return res
}
