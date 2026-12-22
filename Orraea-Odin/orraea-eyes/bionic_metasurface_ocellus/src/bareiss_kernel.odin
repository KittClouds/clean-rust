package bionic_metasurface_ocellus

import "core:math/bits"

// ============================================================================
// Blade 2: Pure-i128 Fraction-Free Bareiss-Jordan RREF, GCD Kernel Basis,
// Exact Rowspace Witness & Adversarial Mirage Exposure.
// Zero floats, zero Fraction, zero heap allocations.
// ============================================================================

@(private)
abs_i128 :: #force_inline proc "contextless" (x: i128) -> (u128, bool) {
	min_i128 := min(i128)
	if x == min_i128 {
		return 0, false
	}
	if x < 0 {
		return u128(-x), true
	}
	return u128(x), true
}

@(private)
bit_len_i128 :: proc "contextless" (x: i128) -> u16 {
	u, ok := abs_i128(x)
	if !ok {
		return 128
	}
	if u == 0 {
		return 0
	}
	hi := u64(u >> 64)
	if hi != 0 {
		return u16(128 - bits.count_leading_zeros(hi))
	}
	lo := u64(u)
	return u16(64 - bits.count_leading_zeros(lo))
}

@(private)
gcd_u128 :: proc "contextless" (a, b: u128) -> u128 {
	x := a
	y := b
	for y != 0 {
		t := x % y
		x = y
		y = t
	}
	return x
}

@(private)
mul_checked_i128 :: proc "contextless" (a, b: i128) -> (i128, bool) {
	if a == 0 || b == 0 {
		return 0, true
	}
	ua, oka := abs_i128(a)
	ub, okb := abs_i128(b)
	if !oka || !okb {
		return 0, false
	}
	max_pos := (u128(1) << 127) - 1
	if ua > max_pos / ub {
		return 0, false
	}
	prod := i128(ua * ub)
	if (a < 0) != (b < 0) {
		return -prod, true
	}
	return prod, true
}

@(private)
sub_checked_i128 :: proc "contextless" (a, b: i128) -> (i128, bool) {
	max_i := max(i128)
	min_i := min(i128)
	if b > 0 && a < min_i + b {
		return 0, false
	}
	if b < 0 && a > max_i + b {
		return 0, false
	}
	return a - b, true
}

// Writes Pure-i128 Bareiss-Jordan factorization directly into `out` (zero large stack copies).
bareiss_jordan_into :: proc "contextless" (
	a_rows:   [][MAX_BM_CHANNELS]i128,
	n_cols:   int,
	out:      ^Bareiss_Kernel,
) -> Bareiss_Status {
	out^ = {}
	k := len(a_rows)
	if k <= 0 || k > MAX_BM_ROWS || n_cols <= 0 || n_cols > MAX_BM_CHANNELS {
		out.status = .Invalid_Input
		return .Invalid_Input
	}
	out.n_rows = u8(k)
	out.n_cols = u8(n_cols)

	for r in 0 ..< k {
		for c in 0 ..< n_cols {
			out.m_rref[r][c] = a_rows[r][c]
			out.orig_a[r][c] = a_rows[r][c]
		}
		out.u_rref[r][r] = 1
	}

	det_prev: i128 = 1
	row := 0
	rank := 0
	max_bits: u16 = 0

	for col in 0 ..< n_cols {
		if row >= k {
			break
		}
		piv := -1
		for r in row ..< k {
			if out.m_rref[r][col] != 0 {
				piv = r
				break
			}
		}
		if piv == -1 {
			continue
		}
		if piv != row {
			for c in 0 ..< n_cols {
				out.m_rref[row][c], out.m_rref[piv][c] = out.m_rref[piv][c], out.m_rref[row][c]
			}
			for c in 0 ..< k {
				out.u_rref[row][c], out.u_rref[piv][c] = out.u_rref[piv][c], out.u_rref[row][c]
			}
		}
		p := out.m_rref[row][col]
		if p < 0 {
			for c in 0 ..< n_cols {
				out.m_rref[row][c] = -out.m_rref[row][c]
			}
			for c in 0 ..< k {
				out.u_rref[row][c] = -out.u_rref[row][c]
			}
			p = -p
		}

		// Jordan update BOTH above and below `row` with exact divisibility check.
		for i in 0 ..< k {
			if i == row {
				continue
			}
			factor := out.m_rref[i][col]
			for j in 0 ..< n_cols {
				t1, ok1 := mul_checked_i128(out.m_rref[i][j], p)
				t2, ok2 := mul_checked_i128(factor, out.m_rref[row][j])
				if !ok1 || !ok2 {
					out.status = .Overflow_Error
					return .Overflow_Error
				}
				num, ok3 := sub_checked_i128(t1, t2)
				if !ok3 {
					out.status = .Overflow_Error
					return .Overflow_Error
				}
				bl := bit_len_i128(num)
				if bl > max_bits {
					max_bits = bl
				}
				if num % det_prev != 0 {
					out.status = .Div_Error
					return .Div_Error
				}
				out.m_rref[i][j] = num / det_prev
			}
			for j in 0 ..< k {
				t1, ok1 := mul_checked_i128(out.u_rref[i][j], p)
				t2, ok2 := mul_checked_i128(factor, out.u_rref[row][j])
				if !ok1 || !ok2 {
					out.status = .Overflow_Error
					return .Overflow_Error
				}
				num, ok3 := sub_checked_i128(t1, t2)
				if !ok3 {
					out.status = .Overflow_Error
					return .Overflow_Error
				}
				bl := bit_len_i128(num)
				if bl > max_bits {
					max_bits = bl
				}
				if num % det_prev != 0 {
					out.status = .Div_Error
					return .Div_Error
				}
				out.u_rref[i][j] = num / det_prev
			}
		}

		det_prev = p
		out.piv_cols[rank] = u8(col)
		rank += 1
		row += 1
	}

	out.rank = u8(rank)
	out.d_final = det_prev
	out.max_pre_div_bits = max_bits

	// Identify free columns & extract GCD-reduced exact integer kernel basis.
	is_piv: [MAX_BM_CHANNELS]bool
	for r in 0 ..< rank {
		is_piv[out.piv_cols[r]] = true
	}
	nullity := 0
	for c in 0 ..< n_cols {
		if is_piv[c] {
			continue
		}
		out.free_cols[nullity] = u8(c)
		out.ker_basis[nullity][c] = det_prev
		for r in 0 ..< rank {
			pc := int(out.piv_cols[r])
			out.ker_basis[nullity][pc] = -out.m_rref[r][c]
		}
		g: u128 = 0
		for j in 0 ..< n_cols {
			uj, ok := abs_i128(out.ker_basis[nullity][j])
			if ok && uj != 0 {
				g = gcd_u128(g, uj)
			}
		}
		if g > 1 {
			gi := i128(g)
			for j in 0 ..< n_cols {
				out.ker_basis[nullity][j] /= gi
			}
		}
		nullity += 1
	}
	out.nullity = u8(nullity)
	out.status = .Ok
	return .Ok
}

// Helper: populate Bareiss_Kernel straight from a Compiled_Aperture.
bareiss_from_aperture_into :: proc "contextless" (ap: ^Compiled_Aperture, out: ^Bareiss_Kernel) -> Bareiss_Status {
	if ap == nil || ap.n_rows == 0 || ap.n_channels == 0 {
		out.status = .Invalid_Input
		return .Invalid_Input
	}
	rows: [MAX_BM_ROWS][MAX_BM_CHANNELS]i128
	for r in 0 ..< int(ap.n_rows) {
		ternary_row_to_dense(ap.rows[r], int(ap.n_channels), rows[r][:int(ap.n_channels)])
	}
	return bareiss_jordan_into(rows[:int(ap.n_rows)], int(ap.n_channels), out)
}

// Self-verifies A * ker_basis[ki] == 0 for every kernel basis vector.
bareiss_verify_kernel :: proc "contextless" (bk: ^Bareiss_Kernel) -> bool {
	if bk == nil || bk.status != .Ok {
		return false
	}
	if int(bk.rank) + int(bk.nullity) != int(bk.n_cols) {
		return false
	}
	for ki in 0 ..< int(bk.nullity) {
		for r in 0 ..< int(bk.n_rows) {
			dot: i128 = 0
			for c in 0 ..< int(bk.n_cols) {
				dot += bk.orig_a[r][c] * bk.ker_basis[ki][c]
			}
			if dot != 0 {
				return false
			}
		}
	}
	return true
}

// Exact Blind-Spot Oracle & Rowspace Reconstruction Witness:
//   - If K * q != 0: exposes exact mirage delta in ker(A) with A*delta == 0, q.delta != 0.
//   - If K * q == 0: emits exact integer weights w_num satisfying w_num^T A == D_final * q^T.
rowspace_query_exact_into :: proc "contextless" (bk: ^Bareiss_Kernel, q: []i128, out: ^Rowspace_Result) -> Rowspace_Status {
	out^ = {}
	if bk == nil || bk.status != .Ok || len(q) < int(bk.n_cols) {
		out.status = .Invalid_Query
		return .Invalid_Query
	}
	n_cols := int(bk.n_cols)
	n_rows := int(bk.n_rows)

	for ki in 0 ..< int(bk.nullity) {
		dot: i128 = 0
		for c in 0 ..< n_cols {
			dot += bk.ker_basis[ki][c] * q[c]
		}
		if dot != 0 {
			out.status = .Aperture_Blind_Spot_Exposed
			out.mirage_dot_q = dot
			mask: u64 = 0
			for c in 0 ..< n_cols {
				v := bk.ker_basis[ki][c]
				out.mirage_delta[c] = v
				if v != 0 && c < 64 {
					mask |= u64(1) << u64(c)
				}
			}
			out.collapsed_mask = mask
			return .Aperture_Blind_Spot_Exposed
		}
	}

	// Reconstruct w_num[j] = sum_r q[piv_cols[r]] * u_rref[r][j] and self-verify!
	for j in 0 ..< n_rows {
		s: i128 = 0
		for r in 0 ..< int(bk.rank) {
			s += q[int(bk.piv_cols[r])] * bk.u_rref[r][j]
		}
		out.weights_num[j] = s
	}
	for c in 0 ..< n_cols {
		lhs: i128 = 0
		for j in 0 ..< n_rows {
			lhs += out.weights_num[j] * bk.orig_a[j][c]
		}
		if lhs != bk.d_final * q[c] {
			out.status = .Invalid_Query
			return .Invalid_Query
		}
	}
	out.status = .Aperture_Exact_Witness
	out.d_final = bk.d_final
	return .Aperture_Exact_Witness
}

// Tests whether candidate integer vector `v` lies strictly inside rowspace(bk) (zero mirage).
bareiss_in_rowspace :: proc "contextless" (bk: ^Bareiss_Kernel, v: []i128) -> bool {
	if bk == nil || bk.status != .Ok || len(v) < int(bk.n_cols) {
		return false
	}
	for ki in 0 ..< int(bk.nullity) {
		dot: i128 = 0
		for c in 0 ..< int(bk.n_cols) {
			dot += bk.ker_basis[ki][c] * v[c]
		}
		if dot != 0 {
			return false
		}
	}
	return true
}
