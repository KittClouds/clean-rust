package dendraclave

// DENDRACLAVE-A001 · Bare-metal integer GF(2) linear, affine, and left-kernel algebra.
// Zero floats, zero division operators, zero modulo operators, zero external imports.

// Exact shift-and-subtract unsigned 64-bit integer quotient (zero hardware div op).
u64_quot :: proc(num: u64, den: u64) -> u64 {
	if den == 0 {
		return 0
	}
	q: u64 = 0
	r: u64 = 0
	for i := 63; i >= 0; i -= 1 {
		sh := u64(i)
		r = (r << 1) | ((num >> sh) & 1)
		if r >= den {
			r -= den
			q |= (u64(1) << sh)
		}
	}
	return q
}

// Parity of an 8-bit integer over GF(2) (returns 0 or 1).
parity_u8 :: proc(v: u8) -> u8 {
	x := v
	x ~= x >> 4
	x ~= x >> 2
	x ~= x >> 1
	return x & 1
}

// State bitmask for dimension d in 1..8.
dim_mask :: proc(d: u8) -> u8 {
	if d >= 8 {
		return 0xFF
	}
	return u8((u16(1) << u16(d)) - 1)
}

// Matrix-vector product M * x over GF(2)^d.
mat_vec_mul :: proc(rows: [MAX_DIM]u8, dim: u8, x: u8, ops: ^u64) -> u8 {
	out: u8 = 0
	for r: u8 = 0; r < dim; r += 1 {
		p := parity_u8(rows[r] & x)
		if p != 0 {
			out |= u8(1) << r
		}
		if ops != nil {
			ops^ += 1
		}
	}
	return out
}

// Evaluate affine generator R(x) = M * x ^ b over GF(2)^d.
affine_apply :: proc(g: ^Affine_Gen, x: u8, ops: ^u64) -> u8 {
	m := dim_mask(g.dim)
	y := mat_vec_mul(g.rows, g.dim, x & m, ops) ~ (g.bias & m)
	if ops != nil {
		ops^ += 1
	}
	return y & m
}

// Evaluate cached inverse R^{-1}(y) = M^{-1} * y ^ (M^{-1} * b).
affine_apply_inv :: proc(g: ^Affine_Gen, y: u8, ops: ^u64) -> u8 {
	m := dim_mask(g.dim)
	x := mat_vec_mul(g.inv_rows, g.dim, y & m, ops) ~ (g.inv_bias & m)
	if ops != nil {
		ops^ += 1
	}
	return x & m
}

// Compare two affine generators for exact functional equality on GF(2)^d.
affine_equal :: proc(a: ^Affine_Gen, b: ^Affine_Gen) -> bool {
	if a.dim != b.dim || a.valid == 0 || b.valid == 0 {
		return false
	}
	m := dim_mask(a.dim)
	if (a.bias & m) != (b.bias & m) {
		return false
	}
	for r: u8 = 0; r < a.dim; r += 1 {
		if (a.rows[r] & m) != (b.rows[r] & m) {
			return false
		}
	}
	return true
}

// Exact GF(2) Gauss-Jordan matrix inversion and rank computation.
// Populates g.rank, g.invertible, g.inv_rows, and g.inv_bias.
affine_compute_inverse :: proc(g: ^Affine_Gen, ops: ^u64) {
	d := g.dim
	m := dim_mask(d)
	lhs: [MAX_DIM]u8
	rhs: [MAX_DIM]u8
	for r: u8 = 0; r < d; r += 1 {
		lhs[r] = g.rows[r] & m
		rhs[r] = u8(1) << r
	}

	rank: u8 = 0
	for col: u8 = 0; col < d; col += 1 {
		bit := u8(1) << col
		piv: int = -1
		for r := int(rank); r < int(d); r += 1 {
			if (lhs[r] & bit) != 0 {
				piv = r
				break
			}
		}
		if piv < 0 {
			continue
		}
		if piv != int(rank) {
			tmp_l := lhs[rank]
			lhs[rank] = lhs[piv]
			lhs[piv] = tmp_l
			tmp_r := rhs[rank]
			rhs[rank] = rhs[piv]
			rhs[piv] = tmp_r
			if ops != nil {
				ops^ += 1
			}
		}
		for r: u8 = 0; r < d; r += 1 {
			if r != rank && (lhs[r] & bit) != 0 {
				lhs[r] ~= lhs[rank]
				rhs[r] ~= rhs[rank]
				if ops != nil {
					ops^ += 2
				}
			}
		}
		rank += 1
	}

	g.rank = rank
	if rank == d {
		g.invertible = 1
		for r: u8 = 0; r < d; r += 1 {
			g.inv_rows[r] = rhs[r] & m
		}
		g.inv_bias = mat_vec_mul(g.inv_rows, d, g.bias & m, ops) & m
	} else {
		g.invertible = 0
		for r: u8 = 0; r < MAX_DIM; r += 1 {
			g.inv_rows[r] = 0
		}
		g.inv_bias = 0
	}
}

// Construct an affine generator from matrix rows and bias, computing rank and inverse.
affine_make :: proc(dim: u8, rows: [MAX_DIM]u8, bias: u8, id: u8, epoch_id: u8, ops: ^u64) -> Affine_Gen {
	g: Affine_Gen
	g.dim = dim
	m := dim_mask(dim)
	for r: u8 = 0; r < dim; r += 1 {
		g.rows[r] = rows[r] & m
	}
	g.bias = bias & m
	g.valid = 1
	g.gen_id = id
	g.epoch_id = epoch_id
	affine_compute_inverse(&g, ops)
	return g
}

// Compose two affine generators: (outer o inner)(x) = outer(inner(x)).
// M_comp = M_outer * M_inner, b_comp = M_outer * b_inner ^ b_outer.
affine_compose :: proc(outer: ^Affine_Gen, inner: ^Affine_Gen, ops: ^u64) -> Affine_Gen {
	d := outer.dim
	m := dim_mask(d)
	res: Affine_Gen
	res.dim = d
	res.valid = 1
	for r: u8 = 0; r < d; r += 1 {
		acc: u8 = 0
		row_o := outer.rows[r] & m
		for k: u8 = 0; k < d; k += 1 {
			if (row_o & (u8(1) << k)) != 0 {
				acc ~= inner.rows[k] & m
				if ops != nil {
					ops^ += 1
				}
			}
		}
		res.rows[r] = acc & m
	}
	res.bias = (mat_vec_mul(outer.rows, d, inner.bias & m, ops) ~ outer.bias) & m
	if ops != nil {
		ops^ += 1
	}
	// If both outer and inner are known invertible, compose inverses directly in O(d^2)
	// using (outer o inner)^{-1} = inner^{-1} o outer^{-1}, avoiding full Gauss-Jordan.
	if outer.invertible != 0 && inner.invertible != 0 {
		res.rank = d
		res.invertible = 1
		for r: u8 = 0; r < d; r += 1 {
			acc: u8 = 0
			row_i := inner.inv_rows[r] & m
			for k: u8 = 0; k < d; k += 1 {
				if (row_i & (u8(1) << k)) != 0 {
					acc ~= outer.inv_rows[k] & m
					if ops != nil {
						ops^ += 1
					}
				}
			}
			res.inv_rows[r] = acc & m
		}
		res.inv_bias = (mat_vec_mul(inner.inv_rows, d, outer.inv_bias & m, ops) ~ inner.inv_bias) & m
	} else {
		affine_compute_inverse(&res, ops)
	}
	return res
}

// Compute exact predecessor fiber F_R(y) = { x in GF(2)^d : M * x ^ b == y }.
// Handles invertible (fiber size 1), non-invertible reachable (size 2^(d-rank)),
// and unreachable outputs (size 0). Also computes canonical free columns and kernel basis.
affine_predecessor_fiber :: proc(g: ^Affine_Gen, y: u8, ops: ^u64) -> Fiber_Result {
	res: Fiber_Result
	d := g.dim
	m := dim_mask(d)
	rhs_vec := (y ~ g.bias) & m

	// Copy M rows and 1-bit RHS per row
	mat: [MAX_DIM]u8
	rhs: [MAX_DIM]u8
	for r: u8 = 0; r < d; r += 1 {
		mat[r] = g.rows[r] & m
		rhs[r] = (rhs_vec >> r) & 1
	}

	piv_col: [MAX_DIM]u8
	is_piv_col: [MAX_DIM]u8
	rank: u8 = 0

	for col: u8 = 0; col < d; col += 1 {
		bit := u8(1) << col
		piv: int = -1
		for r := int(rank); r < int(d); r += 1 {
			if (mat[r] & bit) != 0 {
				piv = r
				break
			}
		}
		if piv < 0 {
			continue
		}
		if piv != int(rank) {
			tl := mat[rank]
			mat[rank] = mat[piv]
			mat[piv] = tl
			tr := rhs[rank]
			rhs[rank] = rhs[piv]
			rhs[piv] = tr
			if ops != nil {
				ops^ += 1
			}
		}
		for r: u8 = 0; r < d; r += 1 {
			if r != rank && (mat[r] & bit) != 0 {
				mat[r] ~= mat[rank]
				rhs[r] ~= rhs[rank]
				if ops != nil {
					ops^ += 2
				}
			}
		}
		piv_col[rank] = col
		is_piv_col[col] = 1
		rank += 1
	}

	res.rank = rank

	// Check reachability on zero rows
	for r := rank; r < d; r += 1 {
		if rhs[r] != 0 {
			res.reachable = 0
			res.count = 0
			return res
		}
	}
	res.reachable = 1

	// Particular section x0 (free variables set to 0)
	x0: u8 = 0
	for r: u8 = 0; r < rank; r += 1 {
		if rhs[r] != 0 {
			x0 |= u8(1) << piv_col[r]
		}
	}
	res.section_x0 = x0

	// Canonical kernel basis vectors ordered by ascending free column index
	fcnt: u8 = 0
	for col: u8 = 0; col < d; col += 1 {
		if is_piv_col[col] == 0 {
			kv: u8 = u8(1) << col
			for r: u8 = 0; r < rank; r += 1 {
				if (mat[r] & (u8(1) << col)) != 0 {
					kv |= u8(1) << piv_col[r]
				}
			}
			res.free_cols[fcnt] = col
			res.kernel_basis[fcnt] = kv & m
			fcnt += 1
		}
	}
	res.free_count = fcnt

	// Enumerate all 2^(d - rank) fiber elements
	fiber_sz := u16(1) << u16(fcnt)
	res.count = fiber_sz
	for mask: u16 = 0; mask < fiber_sz; mask += 1 {
		v := x0
		for j: u8 = 0; j < fcnt; j += 1 {
			if ((mask >> u16(j)) & 1) != 0 {
				v ~= res.kernel_basis[j]
			}
		}
		res.elems[mask] = v & m
	}
	if fiber_sz == 1 {
		res.unique_pred = 1
		res.restored_via_inverse = 1
	}
	return res
}

// Extract the canonical (d - rank) kernel coordinate bits for a known true input x.
affine_extract_kernel_bits :: proc(g: ^Affine_Gen, x: u8, y: u8, ops: ^u64) -> (u8, u8) {
	fib := affine_predecessor_fiber(g, y, ops)
	if fib.reachable == 0 || fib.free_count == 0 {
		return 0, 0
	}
	kbits: u8 = 0
	for j: u8 = 0; j < fib.free_count; j += 1 {
		col := fib.free_cols[j]
		if ((x >> col) & 1) != 0 {
			kbits |= u8(1) << j
		}
	}
	return kbits, fib.free_count
}

// Rewind a transition using stored Chronicle kernel bits when the map is non-invertible.
// Explicitly credits Chronicle storage rather than matrix inversion.
affine_rewind_with_chronicle_bits :: proc(g: ^Affine_Gen, y: u8, kernel_bits: u8, bit_count: u8, ops: ^u64) -> Fiber_Result {
	fib := affine_predecessor_fiber(g, y, ops)
	if fib.reachable == 0 {
		return fib
	}
	if fib.free_count == 0 {
		// Map was already invertible; no Chronicle bits needed
		fib.restored_via_inverse = 1
		fib.restored_via_chronicle_bit = 0
		fib.chronicle_bits_used = 0
		return fib
	}
	if bit_count < fib.free_count {
		// Insufficient Chronicle bits: preserve full ambiguity, zero fabrication
		return fib
	}
	v := fib.section_x0
	for j: u8 = 0; j < fib.free_count; j += 1 {
		if ((kernel_bits >> j) & 1) != 0 {
			v ~= fib.kernel_basis[j]
		}
	}
	fib.elems[0] = v & dim_mask(g.dim)
	fib.count = 1
	fib.unique_pred = 1
	fib.restored_via_inverse = 0
	fib.restored_via_chronicle_bit = 1
	fib.chronicle_bits_used = fib.free_count
	return fib
}

// Helper: insert a 64-bit row vector into a GF(2) subspace basis (lowest-set-bit pivot).
// Returns true if the vector was linearly independent and inserted.
subspace_u64_insert :: proc(basis: ^[MAX_CLASS_OBS]u64, count: ^u8, vec: u64) -> bool {
	v := vec
	for i: u8 = 0; i < count^; i += 1 {
		b := basis[i]
		if b == 0 {
			continue
		}
		// Find lowest set bit of b
		lsb := b & (~b + 1)
		if (v & lsb) != 0 {
			v ~= b
		}
	}
	if v == 0 {
		return false
	}
	// Reduce existing basis vectors against v so basis stays canonical RREF
	lsb := v & (~v + 1)
	for i: u8 = 0; i < count^; i += 1 {
		if (basis[i] & lsb) != 0 {
			basis[i] ~= v
		}
	}
	if int(count^) < MAX_CLASS_OBS {
		basis[count^] = v
		count^ += 1
	}
	return true
}

// Helper: check if a 64-bit vector lies in a canonical GF(2) subspace basis.
subspace_u64_contains :: proc(basis: ^[MAX_CLASS_OBS]u64, count: u8, vec: u64) -> bool {
	v := vec
	for i: u8 = 0; i < count; i += 1 {
		b := basis[i]
		lsb := b & (~b + 1)
		if (v & lsb) != 0 {
			v ~= b
		}
	}
	return v == 0
}

// Compute exact left kernel basis ker_L(A) for an m-row matrix A (entries in u8, m <= 63).
// Each returned basis vector in ker_basis[0..ker_dim-1] is a bitmask over rows 0..m-1.
compute_left_kernel :: proc(
	rows: ^[MAX_CLASS_OBS]u8,
	m: u8,
	dim: u8,
	piv_val: ^[MAX_DIM]u8,
	piv_mask: ^[MAX_DIM]u64,
	piv_used: ^[MAX_DIM]u8,
	ker_basis: ^[MAX_CLASS_OBS]u64,
	ops: ^u64,
) -> (rank: u8, ker_dim: u8) {
	for c: u8 = 0; c < MAX_DIM; c += 1 {
		piv_val[c] = 0
		piv_mask[c] = 0
		piv_used[c] = 0
	}
	for i: u8 = 0; i < MAX_CLASS_OBS; i += 1 {
		ker_basis[i] = 0
	}
	rank = 0
	ker_dim = 0
	mask_d := dim_mask(dim)

	for r: u8 = 0; r < m; r += 1 {
		v := rows[r] & mask_d
		cmask := u64(1) << u64(r)
		inserted_piv := false
		for bit: u8 = 0; bit < dim; bit += 1 {
			if (v & (u8(1) << bit)) != 0 {
				if piv_used[bit] != 0 {
					v ~= piv_val[bit]
					cmask ~= piv_mask[bit]
					if ops != nil {
						ops^ += 1
					}
				} else {
					piv_val[bit] = v
					piv_mask[bit] = cmask
					piv_used[bit] = 1
					rank += 1
					inserted_piv = true
					break
				}
			}
		}
		if !inserted_piv && v == 0 && cmask != 0 {
			subspace_u64_insert(ker_basis, &ker_dim, cmask)
		}
	}
	return rank, ker_dim
}

// Exact invertible extension count: prod_{j=t}^{d-1} (2^d - 2^j).
// Verified overflow-free in u64 for all 1 <= d <= 8, 0 <= t <= d.
invertible_extension_count :: proc(d: u8, t: u8) -> u64 {
	if t >= d {
		return 1
	}
	two_d := u64(1) << u64(d)
	prod: u64 = 1
	for j := u64(t); j < u64(d); j += 1 {
		prod *= (two_d - (u64(1) << j))
	}
	return prod
}

// Exact affine & invertible extendability analysis for a class of observations (x_i, y_i).
// Enforces DENDRACLAVE-PREFLIGHT-V01 Theorem:
//   - Unrestricted affine exists iff rank[Z | Y] == rank(Z), count = 2^(d*(d+1-r)).
//   - Invertible affine exists iff ker_L(dX) == ker_L(dY) (NOT equal ranks alone!),
//     count = prod_{j=t}^{d-1} (2^d - 2^j) where t = r - 1.
//   - Recovers unique affine generator whenever r == d + 1.
analyze_class_extendability :: proc(
	dim: u8,
	obs: []Obs_Pair,
	scratch: ^GF2_Scratch,
	ops: ^u64,
) -> Extend_Analysis {
	res: Extend_Analysis
	res.dim = dim
	n := len(obs)
	if n > MAX_CLASS_OBS {
		n = MAX_CLASS_OBS
	}
	res.obs_count = u8(n)
	if n == 0 || dim == 0 || dim > MAX_DIM {
		return res
	}

	m := dim_mask(dim)
	aug_bits := dim + 1
	const_bit := u16(1) << u16(dim)

	// Clear basis scratch
	for p: u8 = 0; p < MAX_DIM + 1; p += 1 {
		scratch.basis_z[p] = 0
		scratch.basis_y[p] = 0
		scratch.basis_used[p] = 0
	}

	// Pass 1: Incremental augmented reduction on z_i = (x_i, 1) -> y_i
	affine_ok: u8 = 1
	aug_rank: u8 = 0
	for i := 0; i < n; i += 1 {
		z := u16(obs[i].x & m) | const_bit
		y := obs[i].y & m
		for p: u8 = 0; p < aug_bits; p += 1 {
			if (z & (u16(1) << u16(p))) != 0 {
				if scratch.basis_used[p] != 0 {
					z ~= scratch.basis_z[p]
					y ~= scratch.basis_y[p]
					if ops != nil {
						ops^ += 2
					}
				} else {
					scratch.basis_z[p] = z
					scratch.basis_y[p] = y
					scratch.basis_used[p] = 1
					aug_rank += 1
					z = 0
					y = 0
					break
				}
			}
		}
		if z == 0 && y != 0 {
			affine_ok = 0
		}
	}

	res.aug_rank = aug_rank
	res.affine_ok = affine_ok
	if affine_ok != 0 {
		exp := dim * (dim + 1 - aug_rank)
		res.unrestricted_exp = exp
		if exp < 64 {
			res.unrestricted_count = u64(1) << u64(exp)
		} else {
			res.unrestricted_count = 0
		}
	}

	// Pass 2: Explicit difference matrices dX and dY (subtracting reference pair obs[0] via XOR)
	diff_n := u8(n - 1)
	x0 := obs[0].x & m
	y0 := obs[0].y & m
	for k: u8 = 0; k < diff_n; k += 1 {
		scratch.dx[k] = (obs[int(k) + 1].x & m) ~ x0
		scratch.dy[k] = (obs[int(k) + 1].y & m) ~ y0
		if ops != nil {
			ops^ += 2
		}
	}

	rank_x, ker_dim_x := compute_left_kernel(
		&scratch.dx,
		diff_n,
		dim,
		&scratch.piv_x_val,
		&scratch.piv_x_mask,
		&scratch.piv_x_used,
		&scratch.ker_x_basis,
		ops,
	)
	rank_y, ker_dim_y := compute_left_kernel(
		&scratch.dy,
		diff_n,
		dim,
		&scratch.piv_y_val,
		&scratch.piv_y_mask,
		&scratch.piv_y_used,
		&scratch.ker_y_basis,
		ops,
	)

	res.diff_rank_x = rank_x
	res.diff_rank_y = rank_y

	// Exact subspace equality test: ker_L(dX) == ker_L(dY)
	ker_eq: u8 = 1
	if ker_dim_x != ker_dim_y {
		ker_eq = 0
	} else {
		for i: u8 = 0; i < ker_dim_x; i += 1 {
			if !subspace_u64_contains(&scratch.ker_y_basis, ker_dim_y, scratch.ker_x_basis[i]) {
				ker_eq = 0
				break
			}
		}
		if ker_eq != 0 {
			for i: u8 = 0; i < ker_dim_y; i += 1 {
				if !subspace_u64_contains(&scratch.ker_x_basis, ker_dim_x, scratch.ker_y_basis[i]) {
					ker_eq = 0
					break
				}
			}
		}
	}

	res.ker_l_equal = ker_eq
	if affine_ok != 0 && ker_eq != 0 {
		res.invertible_ok = 1
		res.invertible_count = invertible_extension_count(dim, rank_x)
	} else {
		res.invertible_ok = 0
		res.invertible_count = 0
	}

	// Pass 3: If full affine frame (aug_rank == dim + 1) and consistent, back-substitute to recover unique R(x) = Mx ^ b.
	if affine_ok != 0 && aug_rank == aug_bits {
		// Eliminate upper bits so basis_z[p] == (1 << p) for every p in 0..dim
		for p := int(aug_bits) - 1; p >= 0; p -= 1 {
			bit := u16(1) << u16(p)
			for q := 0; q < p; q += 1 {
				if (scratch.basis_z[q] & bit) != 0 {
					scratch.basis_z[q] ~= scratch.basis_z[p]
					scratch.basis_y[q] ~= scratch.basis_y[p]
					if ops != nil {
						ops^ += 2
					}
				}
			}
		}
		// Column j of M is scratch.basis_y[j]; bias b is scratch.basis_y[dim].
		rows: [MAX_DIM]u8
		for col: u8 = 0; col < dim; col += 1 {
			col_vec := scratch.basis_y[col] & m
			for r: u8 = 0; r < dim; r += 1 {
				if ((col_vec >> r) & 1) != 0 {
					rows[r] |= u8(1) << col
				}
			}
		}
		bias := scratch.basis_y[dim] & m
		res.recovered = affine_make(dim, rows, bias, 0, 0, ops)
		res.unique_recovered = 1
	} else if res.invertible_ok != 0 && dim == 1 && aug_rank == 1 {
		// Special exact case d = 1, t = 0: unique bijection M = [1], b = x0 ^ y0
		rows: [MAX_DIM]u8
		rows[0] = 1
		bias := (obs[0].x ~ obs[0].y) & 1
		res.recovered = affine_make(1, rows, bias, 0, 0, ops)
		res.unique_recovered = 1
	}

	return res
}
