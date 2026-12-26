package pantheon_r4

// ============================================================================
// Systematic 51-bit BCH64 Encoder/Extractor over frozen paladin.Bch64_Tables
// Packs 256-bit palindromia.Planes into [6]u64 (5*51 + 1 + 50 zero-pad bits).
// Zero binary-real, zero loop-control keyword, zero division or remainder.
// ============================================================================

import "core:math/bits"
import pld "../../../../paladin/src"
import pal "../../../../palindromia/src"

R4_BCH_DATA_BITS :: 51
R4_BCH_BLOCKS    :: 6
R4_DATA_MASK51   :: (u64(1) << R4_BCH_DATA_BITS) - 1

R4_Bch_Codec :: struct {
	tables:    pld.Bch64_Tables,
	data_cols: [R4_BCH_DATA_BITS]u8,
	piv_mask:  u64,
}

r4_bch_codec_init :: proc "contextless" (c: ^R4_Bch_Codec) {
	pld.bch64_tables_init(&c.tables)
	c.piv_mask = 0
	for i in 0 ..< pld.BCH64_M {
		c.piv_mask |= u64(1) << u32(c.tables.rref_pivs[i])
	}
	di := 0
	for col in 0 ..< pld.BCH64_N {
		if (c.piv_mask & (u64(1) << u32(col))) == 0 {
			c.data_cols[di] = u8(col)
			di += 1
		}
	}
}

r4_bch64_encode51 :: proc "contextless" (c: ^R4_Bch_Codec, msg51: u64) -> u64 {
	m := msg51 & R4_DATA_MASK51
	word: u64 = 0
	for k in 0 ..< R4_BCH_DATA_BITS {
		if ((m >> uint(k)) & 1) != 0 {
			word |= u64(1) << u32(c.data_cols[k])
		}
	}
	for r in 0 ..< pld.BCH64_M {
		pc := u32(c.tables.rref_pivs[r])
		row_wo_piv := c.tables.rref_rows[r] & ~(u64(1) << pc)
		if (bits.count_ones(word & row_wo_piv) & 1) != 0 {
			word |= u64(1) << pc
		}
	}
	return word
}

r4_bch64_extract51 :: proc "contextless" (c: ^R4_Bch_Codec, word: u64) -> u64 {
	out: u64 = 0
	for k in 0 ..< R4_BCH_DATA_BITS {
		if ((word >> u32(c.data_cols[k])) & 1) != 0 {
			out |= u64(1) << uint(k)
		}
	}
	return out
}

// Get bit idx (0..255) from palindromia.Planes (plane = idx >> 6, bit = idx & 63)
r4_planes_get_bit :: #force_inline proc "contextless" (p: pal.Planes, idx: int) -> u64 {
	return (p[idx >> 6] >> uint(idx & 63)) & 1
}

r4_planes_set_bit :: #force_inline proc "contextless" (p: ^pal.Planes, idx: int, val: u64) {
	if val != 0 {
		p[idx >> 6] |= u64(1) << uint(idx & 63)
	}
}

// Pack 256-bit Planes into [6]u64 BCH64 codewords (5x51 + 1b + 50 zero-pad check bits).
r4_pack_pal_bch :: proc "contextless" (c: ^R4_Bch_Codec, p: pal.Planes) -> [R4_BCH_BLOCKS]u64 {
	out: [R4_BCH_BLOCKS]u64
	bi := 0
	for blk in 0 ..< 5 {
		msg: u64 = 0
		for k in 0 ..< R4_BCH_DATA_BITS {
			if r4_planes_get_bit(p, bi) != 0 {
				msg |= u64(1) << uint(k)
			}
			bi += 1
		}
		out[blk] = r4_bch64_encode51(c, msg)
	}
	// Block 5: 1 data bit (idx 255) + 50 zero-padding check bits
	last_bit := r4_planes_get_bit(p, 255)
	out[5] = r4_bch64_encode51(c, last_bit)
	return out
}

// Unpack [6]u64 BCH64 codewords back to Planes with optional Tier-1 repair_blind per block.
r4_unpack_pal_bch :: proc "contextless" (
	c: ^R4_Bch_Codec,
	blocks: [R4_BCH_BLOCKS]u64,
	do_repair: bool,
) -> (p: pal.Planes, repaired_bits: u16, rejected: bool, pad50_bad: bool) {
	bi := 0
	for blk in 0 ..< R4_BCH_BLOCKS {
		w := blocks[blk]
		if do_repair {
			rw, rc := pld.bch64_repair_blind(&c.tables, w)
			w = rw
			if rc.status == .REPAIRED_WITHIN_RADIUS {
				repaired_bits += u16(rc.repaired_weight)
			} else if rc.status == .REJECTED_OUT_OF_RADIUS {
				rejected = true
			}
		}
		msg := r4_bch64_extract51(c, w)
		if blk < 5 {
			for k in 0 ..< R4_BCH_DATA_BITS {
				if ((msg >> uint(k)) & 1) != 0 {
					r4_planes_set_bit(&p, bi, 1)
				}
				bi += 1
			}
		} else {
			if (msg & ~u64(1)) != 0 {
				pad50_bad = true
			}
			if (msg & 1) != 0 {
				r4_planes_set_bit(&p, 255, 1)
			}
		}
	}
	return p, repaired_bits, rejected, pad50_bad
}

// Deterministically find a real weight-6 BCH64 codeword (bch64_syndrome == 0 && popcnt == 6).
r4_find_wt6_codeword :: proc "contextless" (c: ^R4_Bch_Codec, rng: ^R4_Rng) -> u64 {
	for _ in 0 ..< 4096 {
		a := r4_rng_below(rng, 64)
		b := r4_rng_below(rng, 64)
		if b == a { continue }
		d := r4_rng_below(rng, 64)
		if d == a || d == b { continue }
		e := r4_rng_below(rng, 64)
		if e == a || e == b || e == d { continue }
		syn := c.tables.cols64[a] ~ c.tables.cols64[b] ~ c.tables.cols64[d] ~ c.tables.cols64[e]
		s2 := c.tables.pair_lut[syn]
		if s2 == 0xFFFF { continue }
		f := u32(s2 & 0xFF)
		g := u32(s2 >> 8)
		if f == a || f == b || f == d || f == e { continue }
		if g == a || g == b || g == d || g == e || g == f { continue }
		cw := (u64(1) << a) | (u64(1) << b) | (u64(1) << d) | (u64(1) << e) | (u64(1) << f) | (u64(1) << g)
		if pld.bch64_syndrome(cw) == 0 && bits.count_ones(cw) == 6 {
			return cw
		}
	}
	return 0
}

// Construct a weight-4 error guaranteed to miscorrect via bch64_repair_blind into a wt-6 silent codeword.
r4_find_wt4_miscorrect :: proc "contextless" (c: ^R4_Bch_Codec, rng: ^R4_Rng) -> u64 {
	cw := r4_find_wt6_codeword(c, rng)
	if cw == 0 { return 0 }
	// Drop any 2 set bits from cw -> weight-4 word at Hamming distance 2 from valid nonzero codeword cw
	m := cw
	b0 := bits.count_trailing_zeros(m); m &= m - 1
	b1 := bits.count_trailing_zeros(m)
	return cw & ~((u64(1) << b0) | (u64(1) << b1))
}
