package phantomwing_a002

// ============================================================================
// C1: Exact F_2 Algebraic & Spectral Oracle
//   1. Exact bitwise Fast Mobius Transform (ANF on u32 / u64)
//   2. Exact integer Fast Walsh-Hadamard Transform (64-point)
//   3. Exact Wiener-Khinchin Partial-Mask XOR Autocorrelation:
//        R_f(a) = (WHT(WHT(s)^2)[a]) >> 6
//   4. Exact Bit-Packed GF(2) Reed-Muller RM(2, n) Solver (n <= 6, <=22 cols)
//      Solves quadratic & bent functions (e.g. w6_xor_peel) in ~22 XOR ops
//      and yields an exact consistency defect separating RM(2) from noise!
// Zero floats, zero `do`, zero `/` or `%`, zero heap allocations.
// ============================================================================

// Exact 6-variable bitwise Fast Mobius Transform (truth table <-> ANF).
pw3_mobius6 :: #force_inline proc "contextless" (tt: u64) -> u64 {
	a := tt
	a ~= (a & 0x5555_5555_5555_5555) << 1
	a ~= (a & 0x3333_3333_3333_3333) << 2
	a ~= (a & 0x0F0F_0F0F_0F0F_0F0F) << 4
	a ~= (a & 0x00FF_00FF_00FF_00FF) << 8
	a ~= (a & 0x0000_FFFF_0000_FFFF) << 16
	a ~= (a & 0x0000_0000_FFFF_FFFF) << 32
	return a
}

// Exact algebraic degree (0..6) and monomial weight of a 6-variable truth table.
pw3_anf_degree6 :: proc "contextless" (tt: u64) -> (deg: int, mono_weight: int) {
	anf := pw3_mobius6(tt)
	mono_weight = pw3_pop64(anf)
	if anf == 0 { return 0, 0 }
	m := anf
	for m != 0 {
		idx := pw3_ctz64(m)
		m &= m - 1
		d := pw3_pop32(u32(idx))
		if d > deg { deg = d }
	}
	return deg, mono_weight
}

// Exact 64-point integer Fast Walsh-Hadamard Transform on partial mask.
pw3_wht64 :: proc "contextless" (y, mask: u64, out: ^[64]i32) {
	for i in 0 ..< 64 {
		mb := i32((mask >> u64(i)) & 1)
		yb := i32((y >> u64(i)) & 1)
		out[i] = mb * (1 - 2 * yb)
	}
	h := 1
	for h < 64 {
		step := h << 1
		for i := 0; i < 64; i += step {
			for j in i ..< (i + h) {
				x := out[j]
				v := out[j + h]
				out[j] = x + v
				out[j + h] = x - v
			}
		}
		h = step
	}
}

// Exact Wiener-Khinchin partial-mask XOR autocorrelation:
// R_f(a) = sum_{x: mask[x]=mask[x^a]=1} (-1)^{y[x] ^ y[x^a]}.
pw3_autocorr64 :: proc "contextless" (y, mask: u64, out_r: ^[64]i32, out_w: ^[64]i32) {
	pw3_wht64(y, mask, out_w)
	sq: [64]i32
	for i in 0 ..< 64 {
		sq[i] = out_w[i] * out_w[i]
	}
	h := 1
	for h < 64 {
		step := h << 1
		for i := 0; i < 64; i += step {
			for j in i ..< (i + h) {
				x := sq[j]
				v := sq[j + h]
				sq[j] = x + v
				sq[j + h] = x - v
			}
		}
		h = step
	}
	for i in 0 ..< 64 {
		out_r[i] = sq[i] >> 6
	}
}

// Build RM(2, k) basis over `pins[0..<n_pins]`: {1} U {x_i} U {x_i & x_j}.
pw3_build_rm2_basis :: proc "contextless" (
	pins: []u64,
	n_pins: int,
	full_mask: u64,
	basis_out: ^[PW3_RM2_MAX_BAS]u64,
) -> int {
	k := 0
	basis_out[k] = full_mask
	k += 1
	for i in 0 ..< n_pins {
		basis_out[k] = pins[i]
		k += 1
	}
	for i in 0 ..< n_pins {
		for j in (i + 1) ..< n_pins {
			basis_out[k] = pins[i] & pins[j]
			k += 1
		}
	}
	return k
}

PW3_RM2_Result :: struct {
	tt:              u64,
	err:             int,
	inconsistent:    int,
	rank:            int,
	obs_count:       int,
	coeff_weight:    int,
	exact_unique:    bool,
	bill_ops:        u64,
}

// Exact bit-packed GF(2) Gaussian elimination on <= 22 basis vectors.
// Each row is a u32 bitmask: bits 0..<k = basis coefficients, bit k = rhs y[x].
pw3_solve_rm2 :: proc "contextless" (
	y: u64,
	mask: u64,
	basis: []u64,
	k: int,
) -> (res: PW3_RM2_Result) {
	piv_row: [PW3_RM2_MAX_BAS]u32
	piv_has: [PW3_RM2_MAX_BAS]u8
	coeff_mask := (u32(1) << u32(k)) - 1
	rhs_bit := u32(1) << u32(k)

	m := mask
	for m != 0 {
		lsb := m & (~m + 1)
		m &= m - 1
		res.obs_count += 1

		row: u32 = 0
		for bi in 0 ..< k {
			if (basis[bi] & lsb) != 0 {
				row |= u32(1) << u32(bi)
			}
		}
		if (y & lsb) != 0 {
			row |= rhs_bit
		}

		// Forward elimination by existing pivots (ascending column order).
		cur := row
		for c in 0 ..< k {
			if piv_has[c] != 0 && ((cur >> u32(c)) & 1) != 0 {
				cur ~= piv_row[c]
				res.bill_ops += 1
			}
		}
		coeff := cur & coeff_mask
		if coeff == 0 {
			if (cur & rhs_bit) != 0 {
				res.inconsistent += 1
			}
		} else {
			p := pw3_ctz32(coeff)
			piv_row[p] = cur
			piv_has[p] = 1
			res.rank += 1
			res.bill_ops += 1
		}
	}

	// Back-substitution (free variables = 0 gives minimal-support solution).
	sol: u32 = 0
	for c := k - 1; c >= 0; c -= 1 {
		if piv_has[c] == 0 { continue }
		row := piv_row[c]
		rhs := (row >> u32(k)) & 1
		above := (row & coeff_mask) ~ (u32(1) << u32(c))
		parity := u32(pw3_pop32(above & sol) & 1)
		if (rhs ~ parity) != 0 {
			sol |= u32(1) << u32(c)
		}
		res.bill_ops += 1
	}

	tt: u64 = 0
	for bi in 0 ..< k {
		if ((sol >> u32(bi)) & 1) != 0 {
			tt ~= basis[bi]
		}
	}
	res.tt = tt
	res.err = pw3_err64(tt, y, mask)
	res.coeff_weight = pw3_pop32(sol)
	res.exact_unique = (res.err == 0 && res.inconsistent == 0 && res.rank == k && res.obs_count >= k + 2)
	return res
}

// Joint Algebraic-Spectral Structure Diagnostics (fixes v2 flat-Walsh blind spot!).
PW3_Spectral_Profile :: struct {
	max_abs_w:       int,
	max_abs_ac:      int,
	rm2_inconsistent:int,
	rm2_exact:       bool,
	has_guard_1pin:  bool,
	has_guard_2pin:  bool,
	v2_naive_ghost:  bool, // Legacy broken check: max|W| < 16
	v3_ghost_noise:  bool, // Repaired joint algebraic-spectral noise screen!
}

pw3_profile_law6 :: proc "contextless" (y_obs, mask: u64) -> (prof: PW3_Spectral_Profile) {
	y := y_obs & mask
	w, ac: [64]i32
	pw3_autocorr64(y, mask, &ac, &w)
	for i in 0 ..< 64 {
		aw := int(w[i] if w[i] >= 0 else -w[i])
		if aw > prof.max_abs_w { prof.max_abs_w = aw }
		if i > 0 {
			aa := int(ac[i] if ac[i] >= 0 else -ac[i])
			if aa > prof.max_abs_ac { prof.max_abs_ac = aa }
		}
	}

	// Exact RM(2,6) check — immediately sees quadratic & bent laws!
	basis: [PW3_RM2_MAX_BAS]u64
	k := pw3_build_rm2_basis(PW3_PINS6[:], 6, ~u64(0), &basis)
	rm := pw3_solve_rm2(y, mask, basis[:k], k)
	prof.rm2_inconsistent = rm.inconsistent
	prof.rm2_exact = rm.exact_unique

	// 1-pin signed guard screen
	for pi in 0 ..< 6 {
		p := PW3_PINS6[pi]
		if pw3_pop64(y & ~p) <= 1 || pw3_pop64((mask ~ y) & p) <= 1 ||
		   pw3_pop64(y & p) <= 1  || pw3_pop64((mask ~ y) & ~p) <= 1 {
			prof.has_guard_1pin = true
			break
		}
	}
	// 2-pin guard screen (only exact 0-exception to avoid random false hits)
	if !prof.has_guard_1pin {
		outer: for i in 0 ..< 6 {
			for j in (i + 1) ..< 6 {
				gs := [3]u64{PW3_PINS6[i] & PW3_PINS6[j], PW3_PINS6[i] | PW3_PINS6[j], PW3_PINS6[i] ~ PW3_PINS6[j]}
				for g in gs {
					if (y != 0 && (y & ~g) == 0) || ((mask ~ y) != 0 && ((mask ~ y) & g) == 0) {
						prof.has_guard_2pin = true
						break outer
					}
				}
			}
		}
	}

	prof.v2_naive_ghost = (prof.max_abs_w < 16)
	// Repaired V3 noise screen:
	// A law looks like unstructured random noise ONLY if:
	//   - NOT exact RM(2,6) (rules out ALL bent & quadratic laws!)
	//   - NO 1-pin or 2-pin guard
	//   - Low 1st-order Walsh AND low 1st-order autocorrelation AND high RM(2) inconsistency
	prof.v3_ghost_noise = (!prof.rm2_exact && !prof.has_guard_1pin && !prof.has_guard_2pin &&
		prof.rm2_inconsistent >= 9 && prof.max_abs_w <= 20 && prof.max_abs_ac <= 22)
	return prof
}
