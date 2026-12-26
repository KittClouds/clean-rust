package zeta_tile_a002

// Z10: Exterior products, fast-path i128 Bareiss, 3-prime CRT modular witness,
// GF(2) rank, wedge^2_d4/d6 Plucker novelty, p-adic max-minor valuation, and
// combined structural+utility novelty gating. Zero floats, zero hardware div/rem.

EXT_MAX_N :: 6
CRT_PRIMES :: [3]u64{1_000_000_007, 1_000_000_009, 998_244_353}

CRT_Tables :: struct {
	barrett: [3]Barrett_Param,
}

crt_tables_init :: proc "contextless" (ct: ^CRT_Tables) {
	cp := CRT_PRIMES
	for i := 0; i < 3; i += 1 {
		ct.barrett[i] = barrett_make(cp[i])
	}
}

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

i128_mod_barrett :: proc "contextless" (x: i128, bp: Barrett_Param) -> u64 {
	if x == 0 {
		return 0
	}
	if x > 0 && x <= i128(max(u64)) {
		return barrett_mod_u64(u64(x), bp)
	}
	mag := abs_i128(x)
	_, r128 := divmod_u128(mag, u128(bp.p))
	r := u64(r128)
	if x < 0 && r != 0 {
		return bp.p - r
	}
	return r
}

det_mod_barrett :: proc "contextless" (mat: [EXT_MAX_N][EXT_MAX_N]i128, n: int, bp: Barrett_Param) -> u64 {
	if n <= 0 || n > EXT_MAX_N {
		return 0
	}
	a: [EXT_MAX_N][EXT_MAX_N]u64
	for i := 0; i < n; i += 1 {
		for j := 0; j < n; j += 1 {
			a[i][j] = i128_mod_barrett(mat[i][j], bp)
		}
	}
	det: u64 = 1
	p := bp.p
	for k := 0; k < n; k += 1 {
		piv := -1
		for r := k; r < n; r += 1 {
			if a[r][k] != 0 {
				piv = r
				break
			}
		}
		if piv < 0 {
			return 0
		}
		if piv != k {
			tmp := a[k]
			a[k] = a[piv]
			a[piv] = tmp
			if det != 0 {
				det = p - det
			}
		}
		pk := a[k][k]
		det = barrett_mod_u64(det * pk, bp)
		inv := pow_mod_barrett(pk, p - 2, bp)
		for i := k + 1; i < n; i += 1 {
			f := barrett_mod_u64(a[i][k] * inv, bp)
			for j := k + 1; j < n; j += 1 {
				sub_v := barrett_mod_u64(f * a[k][j], bp)
				v := a[i][j]
				a[i][j] = v - sub_v if v >= sub_v else (v + p - sub_v)
			}
			a[i][k] = 0
		}
	}
	return det
}

// 3-prime CRT modular determinant witness: returns residues and true iff at least one is nonzero.
det_crt3_witness :: proc "contextless" (mat: [EXT_MAX_N][EXT_MAX_N]i128, n: int, ct: ^CRT_Tables) -> (residues: [3]u64, any_nonzero: bool) {
	nz := false
	for i := 0; i < 3; i += 1 {
		r := det_mod_barrett(mat, n, ct.barrett[i])
		residues[i] = r
		if r != 0 {
			nz = true
		}
	}
	return residues, nz
}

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

// Fast-path wedge^2 in Z^4 (6 Plucker minors).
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

// a001 slow reference wedge^2 (calls divmod_u128 inside mul_checked_i128_a001) for Z07/Z10 comparison.
wedge2_d4_a001 :: proc "contextless" (u, v: [4]i128) -> (minors: [6]i128, ok: bool) {
	idx := 0
	for i := 0; i < 4; i += 1 {
		for j := i + 1; j < 4; j += 1 {
			t1, ok1 := mul_checked_i128_a001(u[i], v[j])
			t2, ok2 := mul_checked_i128_a001(u[j], v[i])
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

// Fast-path wedge^2 in Z^6 (15 Plucker minors).
wedge2_d6 :: proc "contextless" (u, v: [6]i128) -> (minors: [15]i128, ok: bool) {
	idx := 0
	for i := 0; i < 6; i += 1 {
		for j := i + 1; j < 6; j += 1 {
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

// Combined structural + utility + recurrence gate: rejects redundant, noise, and 1-shot outliers.
novelty_gate_combined :: #force_inline proc "contextless" (max_minor: u128, utility_gain, recurrence: i64, util_thresh, rec_thresh: i64) -> bool {
	return max_minor > 0 && utility_gain >= util_thresh && recurrence >= rec_thresh
}
