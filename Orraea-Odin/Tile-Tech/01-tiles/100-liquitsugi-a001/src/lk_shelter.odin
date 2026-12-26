package liquitsugi

import "core:math/bits"
import qk1 "../../quantsugi-a001/src"
import lst "../../liquid_transducer-a003/src"

// Shelter Bank + Live PALADIN E_8(16) Lattice Latch Armor + Exact O(1) MDS Cell Paint.
//
// Every shelter slot (0..7) is paired with an E_8(16) lattice latch (+/-128 when occupied,
// 0 when empty) protected by live lst.lst_armor -> pal.lattice_stabilize_8d(.E8_L2, 3).

// Exact O(1) Cauchy GF(16) [7, 3, 5] MDS incremental cell paint.
// When a locally melted cell re-crystallizes into a GOLD_SEAM, updates its 3 systematic
// colour bytes AND applies the exact GF(16) linear delta to the 4 distant parity notes of
// each of its 3 colour families — keeping qk_fano_sound == true in O(1) without a full redraw!
lk_paint_mds_cell :: proc "contextless" (
	code: ^qk1.Gf16_Code,
	s: ^qk1.Qk_Fano_Sheet,
	cell: int,
	new_rgb: [COLOURS]u8,
) {
	for col in 0 ..< COLOURS {
		old_byte := s[cell].v[col]
		new_byte := new_rgb[col]
		if old_byte == new_byte && ((s[cell].gone >> uint(col)) & 1 == 0) {
			continue
		}
		delta_lo := (old_byte ~ new_byte) & 0x0F
		delta_hi := (old_byte ~ new_byte) >> 4
		s[cell].v[col] = new_byte
		s[cell].gone &~= u8(1) << uint(col)

		f := qk1.fano_family_of(cell, col)
		for m in COLOURS ..< MEMBERS {
			g := code.gen[m][col]
			dlo := code.mul[g][delta_lo]
			dhi := code.mul[g][delta_hi]
			pcell := qk1.fano_cell_of(f, m)
			s[pcell].v[m] ~= dlo | (dhi << 4)
		}
	}
}

lk_extract_picture :: proc "contextless" (s: ^qk1.Qk_Fano_Sheet, out: ^qk1.Qk_Fano_Picture) {
	for i in 0 ..< CELLS {
		out[i] = {s[i].v[0], s[i].v[1], s[i].v[2]}
	}
}

// Writes shelter latch lane (0..7) to +128 (occupied) or 0 (empty), keeping E_8(16) invariant.
lk_latch_set_occupied :: #force_inline proc "contextless" (
	latch: ^[8]i16,
	latch_held: ^u8,
	slot: u8,
	parity_pos: bool,
) {
	if slot >= LK_SLOTS {
		return
	}
	latch[slot] = i16(LK_LATCH_ON if parity_pos else -LK_LATCH_ON)
	latch_held^ |= u8(1) << slot
}

// Live PALADIN E_8(16) lattice stabilization via frozen lst.lst_armor!
// Rejects out-of-radius corruption AND illegal non-latch lattice points (e.g. (16, 16) displacement).
lk_armor_latches :: proc "contextless" (
	latch: ^[8]i16,
	latch_held: u8,
	metrics: ^Lk_Metrics,
) -> (status: Lk_Status, event: Lk_Event) {
	x: [8]i32
	for v, i in latch {
		x[i] = i32(v)
	}
	fixed, lst_st := lst.lst_armor(x)
	if lst_st != .LATTICE_REJECTED {
		for v, i in fixed {
			held := (latch_held >> uint(i)) & 1 != 0
			if !held {
				if v != 0 {
					lst_st = .LATTICE_REJECTED
					break
				}
			} else {
				if v != LK_LATCH_ON && v != -LK_LATCH_ON {
					lst_st = .LATTICE_REJECTED
					break
				}
			}
		}
	}
	#partial switch lst_st {
	case .LATTICE_CLEAN:
		return .LATTICE_CLEAN, .NONE
	case .LATTICE_REPAIRED:
		for v, i in fixed {
			latch[i] = i16(v)
		}
		if metrics != nil {
			metrics.lattice_repairs += 1
		}
		return .LATTICE_REPAIRED, .LATTICE_REPAIRED
	case:
		if metrics != nil {
			metrics.lattice_rejects += 1
		}
		return .LATTICE_REJECTED, .LATTICE_REJECTED
	}
}

// Adds a crystallized picture to the bounded 8-slot Shelter Bank.
// Never overwrites an existing distinct picture: returns (slot_idx, true) if stored or already
// present, or (LK_NO_SLOT, false) when all 8 slots hold other pictures!
lk_shelter_add :: proc "contextless" (
	shelter: ^[LK_SLOTS]Lk_Shelter_Slot,
	shelter_len: ^u8,
	latch: ^[8]i16,
	latch_held: ^u8,
	rgb: ^qk1.Qk_Fano_Picture,
	known: ^[WORDS]u64,
	tick: u64,
) -> (slot: u8, kept: bool) {
	dig := lk_picture_digest(rgb)
	n := int(shelter_len^)
	for i in 0 ..< n {
		if shelter[i].occupied && shelter[i].digest == dig && shelter[i].rgb == rgb^ {
			return u8(i), true
		}
	}
	if n >= LK_SLOTS {
		return LK_NO_SLOT, false
	}
	shelter[n] = {
		rgb       = rgb^,
		known     = known^,
		digest    = dig,
		born_tick = tick,
		occupied  = true,
	}
	// Encode low bit of digest as latch sign (+/-128) on E_8(16) lattice!
	lk_latch_set_occupied(latch, latch_held, u8(n), (dig & 1) == 0)
	shelter_len^ = u8(n + 1)
	return u8(n), true
}

lk_mask_popcount :: #force_inline proc "contextless" (m: ^[WORDS]u64) -> (cnt: int) {
	for w in m {
		cnt += int(bits.count_ones(w))
	}
	return
}
