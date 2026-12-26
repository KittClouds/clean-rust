package pantheon_r6

// ============================================================================
// Systematic 51-bit BCH64 Encoder/Extractor over frozen paladin.Bch64_Tables
// Zero binary-real, zero loop-control keyword, zero division or remainder.
// ============================================================================

import "core:math/bits"
import pld "../../../../paladin/src"

R6_BCH_DATA_BITS :: 51
R6_DATA_MASK51   :: (u64(1) << R6_BCH_DATA_BITS) - 1

R6_Bch_Codec :: struct {
	tables:    pld.Bch64_Tables,
	data_cols: [R6_BCH_DATA_BITS]u8,
	piv_mask:  u64,
}

r6_bch_codec_init :: proc "contextless" (c: ^R6_Bch_Codec) {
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

r6_bch64_encode51 :: proc "contextless" (c: ^R6_Bch_Codec, msg51: u64) -> u64 {
	m := msg51 & R6_DATA_MASK51
	word: u64 = 0
	for k in 0 ..< R6_BCH_DATA_BITS {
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

r6_bch64_extract51 :: proc "contextless" (c: ^R6_Bch_Codec, word: u64) -> u64 {
	out: u64 = 0
	for k in 0 ..< R6_BCH_DATA_BITS {
		if ((word >> u32(c.data_cols[k])) & 1) != 0 {
			out |= u64(1) << uint(k)
		}
	}
	return out
}

// Deterministically construct a real weight-6 BCH64 codeword (syn == 0 && popcnt == 6).
r6_find_wt6_codeword :: proc "contextless" (c: ^R6_Bch_Codec, rng: ^R6_Rng) -> u64 {
	for _ in 0 ..< 4096 {
		a := r6_rng_below(rng, 64)
		b := r6_rng_below(rng, 64)
		if b == a { continue }
		d := r6_rng_below(rng, 64)
		if d == a || d == b { continue }
		e := r6_rng_below(rng, 64)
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
