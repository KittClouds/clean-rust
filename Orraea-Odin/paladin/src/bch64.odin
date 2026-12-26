package paladin

import "core:math/bits"

// PALADIN-BCH64 · Reuses exact 104-byte EBCH_MASKS ROM from exuvia/src/exuvia_dark_ebch.odin
// (pinned sha256: 1ce5cb0cea11205a4ee9ac79b9852e8132d150ab87f34b9ea040375a52439b48).
// Self-orthogonal & doubly-even check space (H*H^T == 0 mod 2, all 8,192 span weights === 0 mod 4).

BCH64_M :: 13
BCH64_N :: 64
BCH64_SYN_SPACE :: 1 << BCH64_M // 8192

BCH64_MASKS := [BCH64_M]u64{
	0x7d59bb49c5e51841,
	0x07eacdda4e2f28c2,
	0x0fd59bb49c5e5184,
	0x1fab376938bca308,
	0x3f566ed271794610,
	0x7eacdda4e2f28c20,
	0x5e1756f0bab785d5,
	0x39fb11cfd88e7ec4,
	0x34c941a64a0d3250,
	0x6f0bab785d5bc2ea,
	0x73f6239fb11cfd88,
	0x6992834c941a64a0,
	0xffffffffffffffff,
}
#assert(size_of(BCH64_MASKS) == 104)

Bch64_Tables :: struct {
	cols64:     [BCH64_N]u16,
	single_lut: [BCH64_SYN_SPACE]u8,  // 0..63 or 0xFF
	pair_lut:   [BCH64_SYN_SPACE]u16, // slot_a | (slot_b << 8), or 0xFFFF
	perm_cyc:   [BCH64_N]u8,          // GF(64) x -> alpha * x automorphism
	perm_frob:  [BCH64_N]u8,          // GF(64) x -> x^2 Frobenius automorphism
	rref_rows:  [BCH64_M]u64,
	rref_pivs:  [BCH64_M]u8,
}

gf64_mul :: #force_inline proc "contextless" (a_in: u8, b_in: u8) -> u8 {
	a := u16(a_in)
	b := u16(b_in)
	res: u16 = 0
	for b != 0 {
		if (b & 1) != 0 {
			res ~= a
		}
		a <<= 1
		if (a & 0x40) != 0 {
			a ~= 0x43
		}
		b >>= 1
	}
	return u8(res)
}

bch64_syndrome :: #force_inline proc "contextless" (word: u64) -> (syn: u16) {
	for r in 0..<BCH64_M {
		if (bits.count_ones(word & BCH64_MASKS[r]) & 1) != 0 {
			syn |= u16(1) << u32(r)
		}
	}
	return syn
}

bch64_tables_init :: proc "contextless" (tbl: ^Bch64_Tables) {
	for i in 0..<BCH64_SYN_SPACE {
		tbl.single_lut[i] = 0xFF
		tbl.pair_lut[i] = 0xFFFF
	}
	j_of_a1: [64]u8
	a1_of_j: [64]u8
	for c in 0..<BCH64_N {
		col: u16 = 0
		for r in 0..<BCH64_M {
			if ((BCH64_MASKS[r] >> u32(c)) & 1) != 0 {
				col |= u16(1) << u32(r)
			}
		}
		tbl.cols64[c] = col
		tbl.single_lut[col] = u8(c)
		a1 := u8(col & 63)
		a1_of_j[c] = a1
		j_of_a1[a1] = u8(c)
	}
	for a in 0..<BCH64_N {
		for b := a + 1; b < BCH64_N; b += 1 {
			syn := tbl.cols64[a] ~ tbl.cols64[b]
			tbl.pair_lut[syn] = u16(a) | (u16(b) << 8)
		}
	}
	for c in 0..<BCH64_N {
		a1 := a1_of_j[c]
		tbl.perm_cyc[c]  = j_of_a1[gf64_mul(a1, 2)]
		tbl.perm_frob[c] = j_of_a1[gf64_mul(a1, a1)]
	}
	// Precompute RREF of BCH64_MASKS for O(13) gauge membership test
	for r in 0..<BCH64_M {
		tbl.rref_rows[r] = BCH64_MASKS[r]
	}
	ri := 0
	for col in 0..<BCH64_N {
		p := -1
		for i := ri; i < BCH64_M; i += 1 {
			if ((tbl.rref_rows[i] >> u32(col)) & 1) != 0 {
				p = i
				break
			}
		}
		if p == -1 {
			continue
		}
		tmp := tbl.rref_rows[ri]
		tbl.rref_rows[ri] = tbl.rref_rows[p]
		tbl.rref_rows[p] = tmp
		for i in 0..<BCH64_M {
			if i != ri && ((tbl.rref_rows[i] >> u32(col)) & 1) != 0 {
				tbl.rref_rows[i] ~= tbl.rref_rows[ri]
			}
		}
		tbl.rref_pivs[ri] = u8(col)
		ri += 1
	}
}

bch64_in_gauge :: #force_inline proc "contextless" (tbl: ^Bch64_Tables, word: u64) -> bool {
	rem := word
	for i in 0..<BCH64_M {
		pc := u32(tbl.rref_pivs[i])
		if ((rem >> pc) & 1) != 0 {
			rem ~= tbl.rref_rows[i]
		}
	}
	return rem == 0
}

bch64_repair_blind :: proc "contextless" (
	tbl: ^Bch64_Tables,
	word: u64,
) -> (repaired: u64, rcpt: Paladin_Receipt_64) {
	syn := bch64_syndrome(word)
	rcpt = receipt_init(.BCH64, .CERTIFIED_CLEAN, 1)
	rcpt.syndrome_u64 = u64(syn)
	rcpt.probe_cost = BCH64_M
	if syn == 0 {
		return word, rcpt
	}
	s1 := tbl.single_lut[syn]
	if s1 != 0xFF {
		err := u64(1) << u32(s1)
		rcpt.status = .REPAIRED_WITHIN_RADIUS
		rcpt.error_witness_u64 = err
		rcpt.repaired_weight = 1
		return word ~ err, rcpt
	}
	s2 := tbl.pair_lut[syn]
	if s2 != 0xFFFF {
		a := u32(s2 & 0xFF)
		b := u32(s2 >> 8)
		err := (u64(1) << a) | (u64(1) << b)
		rcpt.status = .REPAIRED_WITHIN_RADIUS
		rcpt.error_witness_u64 = err
		rcpt.repaired_weight = 2
		return word ~ err, rcpt
	}
	rcpt.status = .REJECTED_OUT_OF_RADIUS
	return word, rcpt
}

bch64_apply_perm :: #force_inline proc "contextless" (perm: ^[BCH64_N]u8, word: u64) -> (out: u64) {
	m := word
	for m != 0 {
		j := bits.count_trailing_zeros(m)
		out |= u64(1) << u32(perm[j])
		m &= m - 1
	}
	return out
}

// Non-automorphism lawful weight-2 lift T = (I + P_cyc) + Delta_G (alpha_G(T, 1) == 2 <= t_out=2)
bch64_apply_lift_i_plus_cyc_gauge :: proc "contextless" (tbl: ^Bch64_Tables, word: u64) -> (out: u64) {
	m := word
	for m != 0 {
		j := bits.count_trailing_zeros(m)
		g_idx := j
		for g_idx >= 12 {
			g_idx -= 12
		}
		col := (u64(1) << u32(j)) ~ (u64(1) << u32(tbl.perm_cyc[j])) ~ BCH64_MASKS[g_idx]
		out ~= col
		m &= m - 1
	}
	return out
}

// Negative control weight-3 lift T = I + P_cyc + P_frob (alpha_G == 3 > t_out=2)
bch64_apply_lift_w3_neg :: proc "contextless" (tbl: ^Bch64_Tables, word: u64) -> (out: u64) {
	m := word
	for m != 0 {
		j := bits.count_trailing_zeros(m)
		col := (u64(1) << u32(j)) ~ (u64(1) << u32(tbl.perm_cyc[j])) ~ (u64(1) << u32(tbl.perm_frob[j]))
		out ~= col
		m &= m - 1
	}
	return out
}
