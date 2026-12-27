package twintsugi_beam_a001

// ============================================================================
// TWINTSUGI-BEAM-A001 · Microengineered 1-Byte TwinTsugi + GMN Beamforming
//
// Two exact 1-byte (`size_of == 1`) self-healing temporal-spatial cells:
//   1. `TwinTsugi_1B` (standalone 1 byte):
//        bits 0..2 : 3-bit live payload (8 GMN beam/axis/mode states)
//        bits 3..5 : 3-bit truncated Hamming [6,3,3] spatial parity (Quantsugi)
//        bits 6..7 : 2-bit Liquitsugi melt thermostat (sits ABOVE spatial ECC!)
//                    0=FROZEN, 1=SUSPECT, 2=WARM (3rd tick welds -> 0), 3=NEIGHBOR_ARMED
//   2. `TwinTsugi_Array_Cell` (1 byte per cell in multi-cell sheet):
//        bits 0..3 : 4-bit live payload (16 GMN beam states)
//        bits 4..6 : 3-bit Hamming parity
//        bit  7    : overall even parity -> Exact [8,4,4] SEC-DED!
//                    100% 1-bit heal + 100% 2-bit CONTESTED detection (0 miscorrections!)
//
// Zero floats, zero `do`, zero hardware `/` or `%` inside src/*.odin.
// Authority: proposed · Qualification: HOLD · Review: ai_only_self_audit
// ============================================================================

import "core:math/bits"

TT1_MAGIC :: u32(0x5454_3142) // "TT1B"

// Exact 1-byte standalone TwinTsugi cell!
TwinTsugi_1B :: distinct u8
#assert(size_of(TwinTsugi_1B) == 1)

// Exact 1-byte SEC-DED [8,4,4] cell for distributed TwinTsugi arrays!
TwinTsugi_Array_Cell :: distinct u8
#assert(size_of(TwinTsugi_Array_Cell) == 1)

Tt_Heal_Status :: enum u8 {
	CLEAN          = 0,
	HEALED_1BIT    = 1,
	CONTESTED_2BIT = 2, // Detected uncorrectable 2-bit hit (zero silent miscorrection!)
}

// ============================================================================
// 1. STANDALONE 1-BYTE `TwinTsugi_1B` ([6,3,3] Spatial + 2-bit Liquid Melt)
//    Parity equations:
//      p0 (bit 3) = d0 ^ d1
//      p1 (bit 4) = d0 ^ d2
//      p2 (bit 5) = d1 ^ d2
//    Unique non-zero syndromes for all 6 bit positions:
//      bit 0 (d0) -> 0b011 = 3
//      bit 1 (d1) -> 0b101 = 5
//      bit 2 (d2) -> 0b110 = 6
//      bit 3 (p0) -> 0b001 = 1
//      bit 4 (p1) -> 0b010 = 2
//      bit 5 (p2) -> 0b100 = 4
//      syndrome 7 -> bonus 2-bit CONTESTED detection!
// ============================================================================

@(rodata)
TT1_SYN_TO_BIT := [8]i8{-1, 3, 4, 0, 5, 1, 2, -2}

tt1_encode :: #force_inline proc "contextless" (val3: u8, melt2: u8 = 0) -> TwinTsugi_1B {
	d := val3 & 7
	d0 := (d >> 0) & 1
	d1 := (d >> 1) & 1
	d2 := (d >> 2) & 1
	p0 := d0 ~ d1
	p1 := d0 ~ d2
	p2 := d1 ~ d2
	cw := d | (p0 << 3) | (p1 << 4) | (p2 << 5) | ((melt2 & 3) << 6)
	return TwinTsugi_1B(cw)
}

tt1_melt_get :: #force_inline proc "contextless" (c: TwinTsugi_1B) -> u8 {
	return (u8(c) >> 6) & 3
}

tt1_melt_set :: #force_inline proc "contextless" (c: ^TwinTsugi_1B, m: u8) {
	c^ = TwinTsugi_1B((u8(c^) & 0x3F) | ((m & 3) << 6))
}

// Spatial Quantsugi heal on bits 0..5 (preserves temporal melt bits 6..7)
tt1_heal :: #force_inline proc "contextless" (c: ^TwinTsugi_1B) -> (val3: u8, st: Tt_Heal_Status) {
	raw := u8(c^)
	cw := raw & 0x3F
	d0 := (cw >> 0) & 1
	d1 := (cw >> 1) & 1
	d2 := (cw >> 2) & 1
	p0 := (cw >> 3) & 1
	p1 := (cw >> 4) & 1
	p2 := (cw >> 5) & 1
	s0 := p0 ~ d0 ~ d1
	s1 := p1 ~ d0 ~ d2
	s2 := p2 ~ d1 ~ d2
	syn := s0 | (s1 << 1) | (s2 << 2)
	if syn == 0 {
		return cw & 7, .CLEAN
	}
	b := TT1_SYN_TO_BIT[syn]
	if b >= 0 {
		cw ~= (u8(1) << uint(b))
		c^ = TwinTsugi_1B((raw & 0xC0) | cw)
		return cw & 7, .HEALED_1BIT
	}
	return cw & 7, .CONTESTED_2BIT
}

// Temporal Liquitsugi observe (sits ABOVE spatial heal per Tsugi-Gauntlet stack law!)
//   - Heals any 1-bit radiation flip first.
//   - Exact match -> resets melt to 0 (crystal confirmation!).
//   - Mismatch -> climbs 0 -> 1 -> 2 -> on 3rd tick (or neighbor-armed 3) WELDS new 3-bit codeword!
tt1_observe :: #force_inline proc "contextless" (c: ^TwinTsugi_1B, target3: u8) -> (cur3: u8, st: Tt_Heal_Status, welded: bool) {
	cur3, st = tt1_heal(c)
	tgt := target3 & 7
	if st == .CONTESTED_2BIT {
		// Never silently trust a contested codeword; let sustained evidence re-weld cleanly
		m := tt1_melt_get(c^)
		if m >= 2 {
			c^ = tt1_encode(tgt, 0)
			return tgt, st, true
		}
		tt1_melt_set(c, m + 1)
		return cur3, st, false
	}
	if tgt == cur3 {
		tt1_melt_set(c, 0) // crystal confirmation clears glitch heat!
		return cur3, st, false
	}
	m := tt1_melt_get(c^)
	if m >= 2 {
		// 3rd consecutive mismatch (or neighbor-armed state 3) -> Gold-Seam Weld!
		c^ = tt1_encode(tgt, 0)
		return tgt, st, true
	}
	tt1_melt_set(c, m + 1)
	return cur3, st, false
}

// ============================================================================
// 2. MULTI-CELL 1-BYTE `TwinTsugi_Array_Cell` (Exact [8,4,4] SEC-DED!)
//    Layout:
//      bits 0..3 : d0, d1, d2, d3 (16 beam states!)
//      bit 4 (p0) = d0 ^ d1 ^ d3
//      bit 5 (p1) = d0 ^ d2 ^ d3
//      bit 6 (p2) = d1 ^ d2 ^ d3
//      bit 7 (p3) = even parity over bits 0..6 (so total weight is always even!)
//    Syndromes (s0, s1, s2):
//      d0->3, d1->5, d2->6, d3->7, p0->1, p1->2, p2->4; overall parity p_all:
//      syn==0 && p_all==0 -> CLEAN
//      syn==0 && p_all==1 -> bit 7 (p3) flipped -> HEALED_1BIT
//      syn!=0 && p_all==1 -> unique bit in 0..6 flipped -> HEALED_1BIT
//      syn!=0 && p_all==0 -> GUARANTEED EVEN (>=2) BIT FLIP -> CONTESTED_2BIT!
// ============================================================================

@(rodata)
TTA_SYN_TO_BIT := [8]i8{-1, 4, 5, 0, 6, 1, 2, 3}

tta_encode :: #force_inline proc "contextless" (val4: u8) -> TwinTsugi_Array_Cell {
	d := val4 & 15
	d0 := (d >> 0) & 1
	d1 := (d >> 1) & 1
	d2 := (d >> 2) & 1
	d3 := (d >> 3) & 1
	p0 := d0 ~ d1 ~ d3
	p1 := d0 ~ d2 ~ d3
	p2 := d1 ~ d2 ~ d3
	lo7 := d | (p0 << 4) | (p1 << 5) | (p2 << 6)
	p3 := u8(bits.count_ones(lo7) & 1)
	return TwinTsugi_Array_Cell(lo7 | (p3 << 7))
}

tta_heal :: #force_inline proc "contextless" (c: ^TwinTsugi_Array_Cell) -> (val4: u8, st: Tt_Heal_Status) {
	raw := u8(c^)
	d0 := (raw >> 0) & 1
	d1 := (raw >> 1) & 1
	d2 := (raw >> 2) & 1
	d3 := (raw >> 3) & 1
	p0 := (raw >> 4) & 1
	p1 := (raw >> 5) & 1
	p2 := (raw >> 6) & 1
	s0 := p0 ~ d0 ~ d1 ~ d3
	s1 := p1 ~ d0 ~ d2 ~ d3
	s2 := p2 ~ d1 ~ d2 ~ d3
	syn := s0 | (s1 << 1) | (s2 << 2)
	p_all := u8(bits.count_ones(raw) & 1)

	if syn == 0 {
		if p_all == 0 {
			return raw & 15, .CLEAN
		}
		// Only overall parity bit 7 flipped!
		raw ~= 0x80
		c^ = TwinTsugi_Array_Cell(raw)
		return raw & 15, .HEALED_1BIT
	}
	if p_all == 1 {
		b := TTA_SYN_TO_BIT[syn]
		raw ~= (u8(1) << uint(b))
		c^ = TwinTsugi_Array_Cell(raw)
		return raw & 15, .HEALED_1BIT
	}
	// syn != 0 && p_all == 0 -> exact 2-bit error detected! NEVER miscorrect!
	return raw & 15, .CONTESTED_2BIT
}

// 8-cell (8-byte!) distributed TwinTsugi Array with neighbor majority & quorum melt!
TwinTsugi_Sheet_8 :: struct {
	cells: [8]TwinTsugi_Array_Cell, // 8 bytes total!
	melt:  u8,                      // shared 2-bit sheet quorum thermostat
}

tt_sheet_init :: proc "contextless" (s: ^TwinTsugi_Sheet_8, val4: u8) {
	cw := tta_encode(val4)
	for i := 0; i < 8; i += 1 { s.cells[i] = cw }
	s.melt = 0
}

// Heal all 8 cells, exclude any 2-bit CONTESTED cells from vote, repair contested cells from clean majority!
tt_sheet_read_and_mend :: proc "contextless" (s: ^TwinTsugi_Sheet_8) -> (
	consensus: u8,
	healed_1b: u32,
	caught_2b: u32,
	mended_from_neighbors: u32,
) {
	votes: [16]u8
	vals: [8]u8
	st_arr: [8]Tt_Heal_Status
	for i := 0; i < 8; i += 1 {
		v, st := tta_heal(&s.cells[i])
		vals[i] = v
		st_arr[i] = st
		switch st {
		case .CLEAN:
			votes[v] += 1
		case .HEALED_1BIT:
			healed_1b += 1
			votes[v] += 1
		case .CONTESTED_2BIT:
			caught_2b += 1
		}
	}
	best_v: u8 = 0
	best_c: u8 = 0
	for v in u8(0) ..< 16 {
		if votes[v] > best_c { best_c = votes[v]; best_v = v }
	}
	consensus = best_v
	// Neighbor consensus mends any 2-bit CONTESTED cells back into clean [8,4,4] codewords!
	if best_c >= 3 {
		cw := tta_encode(best_v)
		for i := 0; i < 8; i += 1 {
			if st_arr[i] == .CONTESTED_2BIT {
				s.cells[i] = cw
				mended_from_neighbors += 1
			}
		}
	}
	return consensus, healed_1b, caught_2b, mended_from_neighbors
}

tt_sheet_observe :: proc "contextless" (s: ^TwinTsugi_Sheet_8, target4: u8) -> (
	cur4: u8, healed_1b, caught_2b, mended_nbr: u32, welded: bool,
) {
	cur4, healed_1b, caught_2b, mended_nbr = tt_sheet_read_and_mend(s)
	tgt := target4 & 15
	if tgt == cur4 {
		s.melt = 0
		return cur4, healed_1b, caught_2b, mended_nbr, false
	}
	if s.melt >= 2 {
		cw := tta_encode(tgt)
		for i := 0; i < 8; i += 1 { s.cells[i] = cw }
		s.melt = 0
		return tgt, healed_1b, caught_2b, mended_nbr, true
	}
	s.melt += 1
	return cur4, healed_1b, caught_2b, mended_nbr, false
}
