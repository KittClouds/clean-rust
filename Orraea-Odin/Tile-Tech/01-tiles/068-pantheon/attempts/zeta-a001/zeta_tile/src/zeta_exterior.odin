package zeta_tile

// Exact small-matrix (n <= 6) fraction-free Bareiss determinant over i128 with strict
// overflow guard, GF(2) rank over u64 bitmasks, and exact wedge^2 Plucker novelty + p-adic
// max-minor valuation for 4D vectors. Zero floats, zero hardware div or rem.

EXT_MAX_N :: 6

Bareiss_Result :: struct {
	det:      i128,
	max_abs:  u128,
	ok:       bool,
	overflow: bool,
}

bareiss_det_i128 :: proc "contextless" (mat: [EXT_MAX_N][EXT_MAX_N]i128, n: int) -> Bareiss_Result {
	if n <= 0 || n > EXT_MAX_N {
		return Bareiss_Result{ok = false, overflow = false}
	}
	a := mat
	sign: i128 = 1
	prev: i128 = 1
	max_abs: u128 = 0

	for k := 0; k < n; k += 1 {
		piv := -1
		for r := k; r < n; r += 1 {
			if a[r][k] != 0 {
				piv = r
				break
			}
		}
		if piv < 0 {
			return Bareiss_Result{det = 0, max_abs = max_abs, ok = true, overflow = false}
		}
		if piv != k {
			tmp := a[k]
			a[k] = a[piv]
			a[piv] = tmp
			sign = -sign
		}
		pk := a[k][k]
		ap := abs_i128(pk)
		if ap > max_abs {
			max_abs = ap
		}
		for i := k + 1; i < n; i += 1 {
			for j := k + 1; j < n; j += 1 {
				t1, ok1 := mul_checked_i128(a[i][j], pk)
				t2, ok2 := mul_checked_i128(a[i][k], a[k][j])
				if !ok1 || !ok2 {
					return Bareiss_Result{det = 0, max_abs = max_abs, ok = false, overflow = true}
				}
				num, ok3 := sub_checked_i128(t1, t2)
				if !ok3 {
					return Bareiss_Result{det = 0, max_abs = max_abs, ok = false, overflow = true}
				}
				qv, ok4, zden := div_exact_i128(num, prev)
				if zden || !ok4 {
					return Bareiss_Result{det = 0, max_abs = max_abs, ok = false, overflow = !zden}
				}
				a[i][j] = qv
				av := abs_i128(qv)
				if av > max_abs {
					max_abs = av
				}
			}
			a[i][k] = 0
		}
		prev = pk
	}
	final_det, okf := mul_checked_i128(sign, a[n - 1][n - 1])
	if !okf {
		return Bareiss_Result{det = 0, max_abs = max_abs, ok = false, overflow = true}
	}
	return Bareiss_Result{det = final_det, max_abs = max_abs, ok = true, overflow = false}
}

// Exact GF(2) rank via Gaussian elimination on u64 row masks (n, cols <= 6).
gf2_rank_mat :: proc "contextless" (mat: [EXT_MAX_N][EXT_MAX_N]i128, rows, cols: int) -> u8 {
	if rows <= 0 || cols <= 0 || rows > EXT_MAX_N || cols > EXT_MAX_N {
		return 0
	}
	pivots: [EXT_MAX_N]u64
	rank: u8 = 0
	for r := 0; r < rows; r += 1 {
		mask: u64 = 0
		for c := 0; c < cols; c += 1 {
			if (abs_i128(mat[r][c]) & 1) != 0 {
				mask |= (u64(1) << uint(c))
			}
		}
		for mask != 0 {
			p := -1
			for bit := cols - 1; bit >= 0; bit -= 1 {
				if (mask & (u64(1) << uint(bit))) != 0 {
					p = bit
					break
				}
			}
			if p < 0 {
				break
			}
			if pivots[p] != 0 {
				mask ~= pivots[p]
			} else {
				pivots[p] = mask
				rank += 1
				break
			}
		}
	}
	return rank
}

// Exact Plucker coordinates of u ^ v in Z^4 (all 6 ordered 2x2 minors: (0,1),(0,2),(0,3),(1,2),(1,3),(2,3)).
wedge2_d4 :: proc "contextless" (u, v: [4]i128) -> (minors: [6]i128, ok: bool) {
	idx := 0
	for i := 0; i < 4; i += 1 {
		for j := i + 1; j < 4; j += 1 {
			t1, ok1 := mul_checked_i128(u[i], v[j])
			t2, ok2 := mul_checked_i128(u[j], v[i])
			if !ok1 || !ok2 {
				return minors, false
			}
			diff, ok3 := sub_checked_i128(t1, t2)
			if !ok3 {
				return minors, false
			}
			minors[idx] = diff
			idx += 1
		}
	}
	return minors, true
}

wedge2_max_abs :: proc "contextless" (minors: [6]i128) -> u128 {
	m: u128 = 0
	for i := 0; i < 6; i += 1 {
		av := abs_i128(minors[i])
		if av > m {
			m = av
		}
	}
	return m
}

wedge2_is_zero :: proc "contextless" (minors: [6]i128) -> bool {
	for i := 0; i < 6; i += 1 {
		if minors[i] != 0 {
			return false
		}
	}
	return true
}

// Exact p-adic valuation of the largest absolute 2x2 minor (returns -1 when collinear).
wedge2_vp_max_minor :: proc "contextless" (minors: [6]i128, p: u64) -> i16 {
	m := wedge2_max_abs(minors)
	if m == 0 {
		return -1
	}
	if p < 2 {
		return 0
	}
	pd := u128(p)
	v: i16 = 0
	for {
		q, r := divmod_u128(m, pd)
		if r != 0 {
			break
		}
		m = q
		v += 1
	}
	return v
}

// Pack a compact 64 B Zeta_Receipt_64 combining Z01, Z02, and Z05 witnesses.
pack_zeta_receipt :: proc "contextless" (
	chi: Char_FP_16,
	val: Val_Vec_32,
	gf2_r: u8,
	br: Bareiss_Result,
	max_minor: u128,
	vp_minor: i16,
	cof_overflow: bool,
) -> Zeta_Receipt_64 {
	flags: u8 = 0
	if br.ok {
		flags |= 1
	}
	if br.overflow {
		flags |= 2
	}
	if max_minor != 0 {
		flags |= 4
	}
	if cof_overflow {
		flags |= 8
	}
	return Zeta_Receipt_64{
		chi          = chi,
		cofactor     = val.cofactor,
		sat_mask     = val.sat_mask,
		chi_complete = 1 if chi.zero_mask == 0 else 0,
		val_complete = 1 if val_vec_is_complete(val) else 0,
		gf2_rank     = gf2_r,
		status_flags = flags,
		vp_max_minor = vp_minor,
		det_lo       = i64(br.det),
		max_minor_lo = u64(max_minor),
		reserved     = 0,
	}
}
