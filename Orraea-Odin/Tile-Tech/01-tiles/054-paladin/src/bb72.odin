package paladin

import "core:math/bits"

// PALADIN-BB72 · Bivariate Bicycle qLDPC [[72, 12, 6]] (l=m=6, A=x^3+y+y^2, B=y^3+x+x^2)
// Exact 36 weight-6 sparse X-checks + 6-row meta-check matrix M (M * H_X == 0 mod 2)
// + 3-Check Surgical Ambiguity Guard closing the d_joint = 2 (72 * C(3,2) = 216) blind spot!

BB72_N :: 72
BB72_HALF :: 36
BB72_META_M :: 6
BB72_DATA_TABLE_CAP :: 8192 // Open-addressing hash table for 2,629 exact wt<=2 syndromes (0 alloc!)

Bb72_Vec :: struct {
	lo: u64, // Qubits 0..63
	hi: u8,  // Qubits 64..71
}

Bb72_Data_Entry :: struct {
	syn:  u64, // 36-bit syndrome (bit 63 == 1 marks occupied)
	slot: u16, // low 8b = q0 (0..71), high 8b = q1 (0..71 or 0xFF for single)
}

Bb72_Tables :: struct {
	hx:          [BB72_HALF]Bb72_Vec,
	col_syns:    [BB72_N]u64,              // 36-bit check support per qubit (weight == 3 exact!)
	meta_rows:   [BB72_META_M]u64,         // 6 x 36-bit meta-check rows (M * H_X == 0)
	meta_rec:    [64]u64,                  // 6-bit meta-syndrome -> 36-bit 1-check repair (or ~0)
	data_ht:     [BB72_DATA_TABLE_CAP]Bb72_Data_Entry,
}

bb72_idx :: #force_inline proc "contextless" (x: int, y: int) -> int {
	xm := x
	for xm >= 6 { xm -= 6 }
	ym := y
	for ym >= 6 { ym -= 6 }
	return xm * 6 + ym
}

bb72_vec_set :: #force_inline proc "contextless" (v: ^Bb72_Vec, q: int) {
	if q < 64 {
		v.lo |= u64(1) << u32(q)
	} else {
		v.hi |= u8(1) << u32(q - 64)
	}
}

bb72_vec_xor :: #force_inline proc "contextless" (a: Bb72_Vec, b: Bb72_Vec) -> Bb72_Vec {
	return Bb72_Vec{lo = a.lo ~ b.lo, hi = a.hi ~ b.hi}
}

bb72_parity :: #force_inline proc "contextless" (a: Bb72_Vec, b: Bb72_Vec) -> u64 {
	c := bits.count_ones(a.lo & b.lo) + u64(bits.count_ones(a.hi & b.hi))
	return c & 1
}

bb72_hash_syn :: #force_inline proc "contextless" (syn: u64) -> u32 {
	z := syn * 0x9E3779B97F4A7C15
	return u32((z >> 51) & (BB72_DATA_TABLE_CAP - 1))
}

bb72_ht_insert :: proc "contextless" (tbl: ^Bb72_Tables, syn: u64, slot: u16) {
	key := syn | (u64(1) << 63)
	h := bb72_hash_syn(syn)
	for {
		if tbl.data_ht[h].syn == 0 {
			tbl.data_ht[h].syn = key
			tbl.data_ht[h].slot = slot
			return
		}
		h = (h + 1) & (BB72_DATA_TABLE_CAP - 1)
	}
}

bb72_ht_lookup :: proc "contextless" (tbl: ^Bb72_Tables, syn: u64) -> (slot: u16, found: bool) {
	key := syn | (u64(1) << 63)
	h := bb72_hash_syn(syn)
	for {
		cur := tbl.data_ht[h].syn
		if cur == 0 {
			return 0xFFFF, false
		}
		if cur == key {
			return tbl.data_ht[h].slot, true
		}
		h = (h + 1) & (BB72_DATA_TABLE_CAP - 1)
	}
}

bb72_meta_syndrome :: #force_inline proc "contextless" (tbl: ^Bb72_Tables, syn36: u64) -> (ms: u8) {
	for i in 0..<BB72_META_M {
		if (bits.count_ones(syn36 & tbl.meta_rows[i]) & 1) != 0 {
			ms |= u8(1) << u32(i)
		}
	}
	return ms
}

bb72_tables_init :: proc "contextless" (tbl: ^Bb72_Tables) {
	// 1. Construct exact H_X = [A | B] with A = x^3 + y + y^2, B = y^3 + x + x^2
	for r in 0..<BB72_HALF {
		tbl.hx[r] = Bb72_Vec{}
	}
	for x in 0..<6 {
		for y in 0..<6 {
			r := x * 6 + y
			bb72_vec_set(&tbl.hx[r], bb72_idx(x + 3, y))
			bb72_vec_set(&tbl.hx[r], bb72_idx(x, y + 1))
			bb72_vec_set(&tbl.hx[r], bb72_idx(x, y + 2))
			bb72_vec_set(&tbl.hx[r], BB72_HALF + bb72_idx(x, y + 3))
			bb72_vec_set(&tbl.hx[r], BB72_HALF + bb72_idx(x + 1, y))
			bb72_vec_set(&tbl.hx[r], BB72_HALF + bb72_idx(x + 2, y))
		}
	}
	// 2. Column syndromes (each weight == 3 exact) & transpose for nullspace(H_X^T)
	hxt: [BB72_N]u64
	for q in 0..<BB72_N {
		cs: u64 = 0
		qv: Bb72_Vec
		bb72_vec_set(&qv, q)
		for r in 0..<BB72_HALF {
			if bb72_parity(tbl.hx[r], qv) != 0 {
				cs |= u64(1) << u32(r)
			}
		}
		tbl.col_syns[q] = cs
		hxt[q] = cs
	}
	// 3. GF(2) RREF on hxt (72 x 36) to extract exact 6-row meta-check matrix M_meta
	piv_col: [BB72_HALF]u8
	is_piv: [BB72_HALF]bool
	ri := 0
	for col in 0..<BB72_HALF {
		p := -1
		for i := ri; i < BB72_N; i += 1 {
			if ((hxt[i] >> u32(col)) & 1) != 0 {
				p = i
				break
			}
		}
		if p == -1 {
			continue
		}
		tmp := hxt[ri]
		hxt[ri] = hxt[p]
		hxt[p] = tmp
		for i in 0..<BB72_N {
			if i != ri && ((hxt[i] >> u32(col)) & 1) != 0 {
				hxt[i] ~= hxt[ri]
			}
		}
		piv_col[ri] = u8(col)
		is_piv[col] = true
		ri += 1
	}
	mi := 0
	for fc in 0..<BB72_HALF {
		if is_piv[fc] {
			continue
		}
		vec := u64(1) << u32(fc)
		for r in 0..<ri {
			if ((hxt[r] >> u32(fc)) & 1) != 0 {
				vec |= u64(1) << u32(piv_col[r])
			}
		}
		tbl.meta_rows[mi] = vec
		mi += 1
	}
	// 4. Layer-1 Meta-Syndrome table (36 unique single-check repairs + 0)
	for i in 0..<64 {
		tbl.meta_rec[i] = ~u64(0)
	}
	tbl.meta_rec[0] = 0
	for cb in 0..<BB72_HALF {
		ms := bb72_meta_syndrome(tbl, u64(1) << u32(cb))
		tbl.meta_rec[ms] = u64(1) << u32(cb)
	}
	// 5. Layer-2 Data table (2,629 exact wt<=2 syndromes)
	for i in 0..<BB72_DATA_TABLE_CAP {
		tbl.data_ht[i] = Bb72_Data_Entry{}
	}
	bb72_ht_insert(tbl, 0, 0xFFFF)
	for i in 0..<BB72_N {
		bb72_ht_insert(tbl, tbl.col_syns[i], u16(i) | (u16(0xFF) << 8))
	}
	for i in 0..<BB72_N {
		for j := i + 1; j < BB72_N; j += 1 {
			bb72_ht_insert(tbl, tbl.col_syns[i] ~ tbl.col_syns[j], u16(i) | (u16(j) << 8))
		}
	}
}

bb72_decode_2layer_guarded :: proc "contextless" (
	tbl: ^Bb72_Tables,
	syn36_tilde: u64,
	guard_joint_wt2: bool,
) -> (err_out: Bb72_Vec, rcpt: Paladin_Receipt_64) {
	rcpt = receipt_init(.BB72, .CERTIFIED_CLEAN, 2)
	rcpt.syndrome_u64 = syn36_tilde
	rcpt.probe_cost = BB72_HALF + BB72_META_M
	ms := bb72_meta_syndrome(tbl, syn36_tilde)
	rcpt.meta_syndrome_u16 = u16(ms)
	eta_hat := tbl.meta_rec[ms]
	if eta_hat == ~u64(0) {
		rcpt.status = .REJECTED_OUT_OF_RADIUS
		return Bb72_Vec{}, rcpt
	}
	syn_clean := syn36_tilde ~ eta_hat
	rcpt.recheck_mask_u64 = eta_hat
	slot, found := bb72_ht_lookup(tbl, syn_clean)
	if !found {
		rcpt.status = .REJECTED_OUT_OF_RADIUS
		rcpt.recheck_mask_u64 = 0
		return Bb72_Vec{}, rcpt
	}
	if slot == 0xFFFF {
		if eta_hat != 0 {
			rcpt.status = .REPAIRED_WITHIN_RADIUS
			rcpt.repaired_weight = 1
		}
		return Bb72_Vec{}, rcpt
	}
	q0 := int(slot & 0xFF)
	q1 := int(slot >> 8)
	bb72_vec_set(&err_out, q0)
	wt: u16 = 1
	if q1 != 0xFF {
		bb72_vec_set(&err_out, q1)
		wt = 2
	}
	rcpt.error_witness_u64 = err_out.lo
	rcpt.auxiliary_bits_u16 = u16(err_out.hi)
	rcpt.repaired_weight = wt
	// 3-Check Surgical Ambiguity Guard: catches ALL 216 joint-wt-2 collisions!
	if guard_joint_wt2 && eta_hat != 0 && q1 == 0xFF {
		if (tbl.col_syns[q0] & eta_hat) != 0 {
			rcpt.status = .AMBIGUOUS_3CHECK_REQUIRED
			rcpt.recheck_mask_u64 = tbl.col_syns[q0]
			return err_out, rcpt
		}
	}
	rcpt.status = .REPAIRED_WITHIN_RADIUS
	return err_out, rcpt
}

// Second step after bb72_decode_2layer_guarded. `reread` holds fresh readings of the checks in
// first.recheck_mask_u64 (other bits are ignored). Those readings are trusted.
// - Three checks settle a tie between one data error and two check errors.
// - One check tests the decoder's own claim that this check was misread. If it reads the same again the claim
//   was wrong, and the word is refused instead of being "repaired" with the wrong error.
bb72_resolve_recheck :: proc "contextless" (
	tbl: ^Bb72_Tables,
	first: Paladin_Receipt_64,
	reread: u64,
) -> (err_out: Bb72_Vec, rcpt: Paladin_Receipt_64) {
	mask := first.recheck_mask_u64
	syn := (first.syndrome_u64 & ~mask) | (reread & mask)
	err_out, rcpt = bb72_decode_2layer_guarded(tbl, syn, true)
	if first.status == .REJECTED_OUT_OF_RADIUS || rcpt.recheck_mask_u64 != 0 {
		// Still a misread check left after reading again: beyond what one round can settle.
		err_out = Bb72_Vec{}
		rcpt.status = .REJECTED_OUT_OF_RADIUS
		rcpt.error_witness_u64 = 0
		rcpt.auxiliary_bits_u16 = 0
		rcpt.repaired_weight = 0
	}
	rcpt.recheck_mask_u64 = mask
	rcpt.probe_cost = first.probe_cost + u32(bits.count_ones(mask))
	if mask != 0 {
		rcpt.flags |= PALADIN_FLAG_RECHECKED
	}
	return err_out, rcpt
}
