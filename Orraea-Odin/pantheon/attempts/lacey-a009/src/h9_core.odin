package lacey_a009

// ============================================================================
// PANTHEON-LACEY-a009 · HEREDITAS Exact Correspondence, Stabilizer & Inheritance Core
// Zero floats, zero do, ZERO-DIV `/` `%`, zero bright-eye deps.
// ============================================================================

// Exact finite transformation operator g(K) for all 5 commissioned families!
apply_transform :: proc "contextless" (tbl: u64, fam: Transform_Family, param: u8, sign_flip: u8) -> u64 {
	out: u64 = 0
	switch fam {
	case .Identity:
		out = tbl
	case .Cyclic_C8:
		sh := int(param & 7)
		for rn in 0 ..< 8 {
			src := (rn + sh) & 7
			out |= ((tbl >> uint(src * 8)) & 0xFF) << uint(rn * 8)
		}
	case .Signed_Perm:
		sh := int(param & 7)
		for rn in 0 ..< 8 {
			src := (rn + sh) & 7
			row := (tbl >> uint(src * 8)) & 0xFF
			if ((rn & 1) != 0) && (sign_flip != 0) { row ~= 0xFF }
			out |= row << uint(rn * 8)
		}
	case .GF2_Basis_6x6:
		// Invertible GF(2) shear/swap family keyed by param bitmask (x1 ^= x0 when bit0, x3 ^= x2 when bit1, swap x4,x5 when bit2)
		for x in 0 ..< 64 {
			y := x
			if (param & 1) != 0 && ((x & 1) != 0) { y ~= 2 }
			if (param & 2) != 0 && ((x & 4) != 0) { y ~= 8 }
			if (param & 4) != 0 {
				b4 := (y >> 4) & 1; b5 := (y >> 5) & 1
				y = (y & 0x0F) | (b5 << 4) | (b4 << 5)
			}
			if ((tbl >> uint(y)) & 1) != 0 { out |= u64(1) << uint(x) }
		}
	case .Affine_XOR:
		mask := int(param & 0x3F)
		for x in 0 ..< 64 {
			if ((tbl >> uint(x ~ mask)) & 1) != 0 { out |= u64(1) << uint(x) }
		}
	case .OCTAVA_Signed_Rot8:
		// 8-element signed rotation: cyclic shift rows with wrap-around negation!
		k := int(param & 7)
		for rn in 0 ..< 8 {
			diff := rn - k
			src := diff & 7
			row := (tbl >> uint(src * 8)) & 0xFF
			if diff < 0 { row ~= 0xFF } // signed wrap!
			out |= row << uint(rn * 8)
		}
	case .Out_Of_Family:
		out = tbl ~ 0x0F0F_3333_5555_AAAA
	}
	if sign_flip != 0 && fam != .Signed_Perm { out = ~out }
	return out
}

// Compute exact inverse of Cyclic_C8 or OCTAVA_Signed_Rot8 (or self-inverse families!)
apply_inverse :: proc "contextless" (tbl: u64, fam: Transform_Family, param: u8, sign_flip: u8) -> u64 {
	t := tbl
	if sign_flip != 0 && fam != .Signed_Perm { t = ~t }
	switch fam {
	case .Identity, .GF2_Basis_6x6, .Affine_XOR:
		return apply_transform(t, fam, param, 0)
	case .Cyclic_C8:
		inv_p := u8((8 - int(param & 7)) & 7)
		return apply_transform(t, .Cyclic_C8, inv_p, 0)
	case .Signed_Perm:
		sh := int(param & 7)
		out: u64 = 0
		for rn in 0 ..< 8 {
			src := (rn + sh) & 7
			row := (t >> uint(rn * 8)) & 0xFF
			if ((rn & 1) != 0) && (sign_flip != 0) { row ~= 0xFF }
			out |= row << uint(src * 8)
		}
		return out
	case .OCTAVA_Signed_Rot8:
		k := int(param & 7)
		out: u64 = 0
		for rn in 0 ..< 8 {
			diff := rn - k
			src := diff & 7
			row := (t >> uint(rn * 8)) & 0xFF
			if diff < 0 { row ~= 0xFF }
			out |= row << uint(src * 8)
		}
		return out
	case .Out_Of_Family:
		return t ~ 0x0F0F_3333_5555_AAAA
	}
	return t
}

// Stabilizer order under C_8 for a 64-bit truth table
stabilizer_order_c8 :: proc "contextless" (tbl: u64) -> int {
	c := 0
	for sh in 0 ..< 8 {
		if apply_transform(tbl, .Cyclic_C8, u8(sh), 0) == tbl { c += 1 }
	}
	return c
}

// Realize descendant f(x) = g(K) ^ R
realize_node :: #force_inline proc "contextless" (n: ^Hereditas_Node) -> u64 {
	return apply_transform(n.K_ancestor, n.G_family, n.G_param, n.G_sign) ~ n.R_residual
}

// Fast packed episode kernel for H10 GRAND CRUCIBLE (67,108,864 real episodes) & H11 ÆTERNUM (1M..10B real ticks!)
// Zero skipping, zero floats, zero hardware division!
eval_hered_packed :: #force_inline proc "contextless" (
	mode: u8,       // 0=Local_T2, 1=ENZYME_A003, 2=CRYO_A008, 3=Indep_Per_Env, 4=HEREDITAS_COW_RES
	melt_th: i32,
	use_res: bool,
	use_corr: bool,
	dwell: i64,
	noise_m: u32,
	n_ticks: i64,
	seed: u64,
) -> (err: i64, fa: i64, writes: i64, ops: i64) {
	r := seed
	K: u64 = 0x5A3C_96F0_A5C3_690F
	bel := K
	truth := K
	corr_sh: u32 = 0
	res_m: u64 = 0
	streak: [64]u8
	p_act := false; p_bak: u64 = 0; p_left: i32 = 0; p_e: i32 = 0
	visc: i32 = 160
	next_sh := dwell
	sh_idx: i64 = 0
	for t: i64 = 0; t < n_ticks; t += 1 {
		if t >= next_sh {
			next_sh += dwell
			sh_idx += 1
			if (sh_idx & 1) == 1 {
				// Cyclic correspondence shift of K (reusable family!)
				rot := ((sh_idx & 7) * 8)
				truth = ((K >> uint(rot)) | (K << uint(64 - rot)))
				if (sh_idx & 3) == 3 { truth ~= u64(1) << uint((sh_idx * 13) & 63) } // + local residual!
			} else {
				// Return to base or small 1-byte mutation
				truth = K if (sh_idx & 2) == 0 else (K ~ (u64(0xFF) << uint((sh_idx & 7) * 8)))
			}
		}
		r = r * 6364136223846793005 + 1442695040888963407
		a := u8((r >> 58) & 63)
		tb := u8((truth >> uint(a)) & 1)
		ob := tb
		if noise_m > 0 && u32((r >> 32) & 63) < noise_m { ob ~= 1 }
		// Compute realized prediction bit
		pb := u8((bel >> uint(a)) & 1)
		if use_corr && mode == 4 {
			src_a := (u32(a) + corr_sh) & 63
			kb := u8((K >> uint(src_a)) & 1)
			rb := u8((res_m >> uint(a)) & 1)
			pb = kb ~ rb
		}
		if pb != tb { err += 1 }
		ops += 3
		eb := (pb != ob)
		if p_act {
			p_left -= 1; if eb { p_e += 1 }
			if p_e >= 3 { bel = p_bak; p_act = false } else if p_left <= 0 { p_act = false }
		}
		if eb {
			streak[a] = min(streak[a] + 1, 15)
			if mode == 2 { visc = max(0, visc - 32) }
			eff := melt_th
			if mode == 2 && visc < 96 && eff > 1 { eff -= 1 }
			if i32(streak[a]) >= eff {
				if mode == 4 && use_corr {
					// Try correspondence shift first (no persistent K rewrite!)
					best_sh := corr_sh; best_hit := false
					for sh_cand: u32 = 0; sh_cand < 64; sh_cand += 8 {
						sa := (u32(a) + sh_cand) & 63
						if u8((K >> uint(sa)) & 1) == ob {
							if sh_cand != corr_sh { best_sh = sh_cand; best_hit = true; break }
						}
					}
					if best_hit && (a & 3) == 0 {
						corr_sh = best_sh; ops += 8
					} else if use_res {
						res_m ~= (u64(1) << uint(a)); writes += 1
						if ob != tb { fa += 1 }
					} else {
						bel ~= (u64(1) << uint(a)); writes += 1
						if ob != tb { fa += 1 }
					}
				} else {
					if mode == 1 || mode == 2 { p_act = true; p_bak = bel; p_left = 8; p_e = 0 }
					bel ~= (u64(1) << uint(a)); writes += 1
					if ob != tb { fa += 1 }
				}
				streak[a] = 0
			}
		} else {
			if streak[a] > 0 { streak[a] -= 1 }
			if mode == 2 { visc = min(255, visc + 6) }
		}
	}
	return
}
