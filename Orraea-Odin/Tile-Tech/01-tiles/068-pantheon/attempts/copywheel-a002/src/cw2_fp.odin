package pantheon_copywheel_a002

// ============================================================================
// PANTHEON-COPYWHEEL-a002: Exact GF(p) Arithmetic, BM, Cantor-Zassenhaus,
// Reusable Vandermonde Inverse, & Bounded Discrete-Log Decoder.
// Zero floats, zero do, zero heap allocations.
// ============================================================================

fp_mul :: #force_inline proc "contextless" (a, b, p: u64) -> u64 {
	return u64((u128(a) * u128(b)) % u128(p))
}

fp_add :: #force_inline proc "contextless" (a, b, p: u64) -> u64 {
	s := a + b
	if s >= p {
		s -= p
	}
	return s
}

fp_sub :: #force_inline proc "contextless" (a, b, p: u64) -> u64 {
	if a >= b {
		return a - b
	}
	return a + p - b
}

fp_pow :: proc "contextless" (base, exp, p: u64) -> u64 {
	res: u64 = 1
	b := base % p
	e := exp
	for e > 0 {
		if (e & 1) != 0 {
			res = fp_mul(res, b, p)
		}
		b = fp_mul(b, b, p)
		e >>= 1
	}
	return res
}

fp_inv :: #force_inline proc "contextless" (a, p: u64) -> u64 {
	if a == 0 {
		return 0
	}
	return fp_pow(a, p - 2, p)
}

Cw2_Poly :: struct {
	c   : [MAX_POLY_DEG + 1]u64,
	len : int,
}

poly_trim :: #force_inline proc "contextless" (a: ^Cw2_Poly) {
	for a.len > 0 && a.c[a.len - 1] == 0 {
		a.len -= 1
	}
}

poly_rem :: proc "contextless" (a_in, b_in: Cw2_Poly, p: u64, ops: ^u64) -> Cw2_Poly {
	a := a_in
	b := b_in
	poly_trim(&a)
	poly_trim(&b)
	if b.len == 0 {
		return a
	}
	inv := fp_inv(b.c[b.len - 1], p)
	for a.len >= b.len {
		coef := fp_mul(a.c[a.len - 1], inv, p)
		k := a.len - b.len
		for j in 0 ..< b.len {
			a.c[k + j] = fp_sub(a.c[k + j], fp_mul(coef, b.c[j], p), p)
			ops^ += 2
		}
		poly_trim(&a)
	}
	return a
}

poly_quotient :: proc "contextless" (a_in, b_in: Cw2_Poly, p: u64, ops: ^u64) -> (q: Cw2_Poly, ok: bool) {
	a := a_in
	b := b_in
	poly_trim(&a)
	poly_trim(&b)
	if b.len == 0 || a.len < b.len {
		return Cw2_Poly{}, false
	}
	q.len = a.len - b.len + 1
	inv := fp_inv(b.c[b.len - 1], p)
	for a.len >= b.len {
		k := a.len - b.len
		coef := fp_mul(a.c[a.len - 1], inv, p)
		q.c[k] = coef
		for j in 0 ..< b.len {
			a.c[k + j] = fp_sub(a.c[k + j], fp_mul(coef, b.c[j], p), p)
			ops^ += 2
		}
		poly_trim(&a)
	}
	if a.len != 0 {
		return Cw2_Poly{}, false
	}
	poly_trim(&q)
	return q, true
}

poly_gcd :: proc "contextless" (a_in, b_in: Cw2_Poly, p: u64, ops: ^u64) -> Cw2_Poly {
	a := a_in
	b := b_in
	poly_trim(&a)
	poly_trim(&b)
	for b.len > 0 {
		r := poly_rem(a, b, p, ops)
		a = b
		b = r
	}
	if a.len > 0 {
		inv := fp_inv(a.c[a.len - 1], p)
		for i in 0 ..< a.len {
			a.c[i] = fp_mul(a.c[i], inv, p)
			ops^ += 1
		}
	}
	return a
}

poly_mul_mod :: proc "contextless" (a, b, f: Cw2_Poly, p: u64, ops: ^u64) -> Cw2_Poly {
	if a.len == 0 || b.len == 0 {
		return Cw2_Poly{}
	}
	prod: [2 * MAX_POLY_DEG + 2]u64
	plen := a.len + b.len - 1
	for i in 0 ..< a.len {
		if a.c[i] == 0 {
			continue
		}
		for j in 0 ..< b.len {
			prod[i + j] = fp_add(prod[i + j], fp_mul(a.c[i], b.c[j], p), p)
			ops^ += 2
		}
	}
	fb := f
	poly_trim(&fb)
	for plen > 0 && prod[plen - 1] == 0 {
		plen -= 1
	}
	if fb.len == 0 {
		out: Cw2_Poly
		out.len = min(plen, MAX_POLY_DEG + 1)
		for i in 0 ..< out.len {
			out.c[i] = prod[i]
		}
		return out
	}
	inv := fp_inv(fb.c[fb.len - 1], p)
	for plen >= fb.len {
		coef := fp_mul(prod[plen - 1], inv, p)
		k := plen - fb.len
		for j in 0 ..< fb.len {
			prod[k + j] = fp_sub(prod[k + j], fp_mul(coef, fb.c[j], p), p)
			ops^ += 2
		}
		for plen > 0 && prod[plen - 1] == 0 {
			plen -= 1
		}
	}
	out: Cw2_Poly
	out.len = plen
	for i in 0 ..< plen {
		out.c[i] = prod[i]
	}
	return out
}

poly_pow_mod :: proc "contextless" (base_in: Cw2_Poly, exp: u64, f: Cw2_Poly, p: u64, ops: ^u64) -> Cw2_Poly {
	res: Cw2_Poly
	res.c[0] = 1
	res.len = 1
	base := poly_rem(base_in, f, p, ops)
	e := exp
	for e > 0 {
		if (e & 1) != 0 {
			res = poly_mul_mod(res, base, f, p, ops)
		}
		base = poly_mul_mod(base, base, f, p, ops)
		e >>= 1
	}
	return res
}

// Dictionary-free Cantor-Zassenhaus root splitting over GF(p).
cz_split_roots :: proc "contextless" (
	f_in      : Cw2_Poly,
	p         : u64,
	rng       : ^Cw2_Rng,
	roots_out : []u64,
	ops       : ^u64,
	split_ops : ^u64,
	depth     : int = 0,
) -> (count: int, ok: bool) {
	f := f_in
	poly_trim(&f)
	if f.len <= 1 {
		return 0, true
	}
	if f.len == 2 {
		if len(roots_out) < 1 {
			return 0, false
		}
		r := fp_mul(fp_sub(0, f.c[0], p), fp_inv(f.c[1], p), p)
		roots_out[0] = r
		ops^ += 2
		return 1, true
	}
	if depth > 48 {
		return 0, false
	}
	exp := (p - 1) >> 1
	for _ in 0 ..< 96 {
		split_ops^ += 1
		a: Cw2_Poly
		a.c[0] = cw2_rng_range(rng, p)
		a.c[1] = 1
		a.len = 2
		g := poly_pow_mod(a, exp, f, p, ops)
		if g.len == 0 {
			g.len = 1
			g.c[0] = fp_sub(0, 1, p)
		} else {
			g.c[0] = fp_sub(g.c[0], 1, p)
			poly_trim(&g)
		}
		h := poly_gcd(f, g, p, ops)
		if h.len > 1 && h.len < f.len {
			q, qok := poly_quotient(f, h, p, ops)
			if !qok {
				return 0, false
			}
			c1, ok1 := cz_split_roots(h, p, rng, roots_out, ops, split_ops, depth + 1)
			if !ok1 {
				return 0, false
			}
			c2, ok2 := cz_split_roots(q, p, rng, roots_out[c1:], ops, split_ops, depth + 1)
			if !ok2 {
				return 0, false
			}
			return c1 + c2, true
		}
	}
	return 0, false
}

// Berlekamp-Massey over GF(p).
cw2_bm_fp :: proc "contextless" (s: []u64, p: u64, c_out: []u64, ops: ^u64) -> int {
	n := len(s)
	if n == 0 || n > MAX_POLY_DEG {
		c_out[0] = 1
		return 0
	}
	c_arr: [MAX_POLY_DEG + 2]u64
	b_arr: [MAX_POLY_DEG + 2]u64
	t_arr: [MAX_POLY_DEG + 2]u64
	c_arr[0] = 1
	b_arr[0] = 1
	L := 0
	m := 1
	b_val: u64 = 1

	for idx in 0 ..< n {
		d := s[idx] % p
		for i := 1; i <= L; i += 1 {
			d = fp_add(d, fp_mul(c_arr[i], s[idx - i] % p, p), p)
			ops^ += 2
		}
		if d == 0 {
			m += 1
		} else {
			for i := 0; i <= L; i += 1 {
				t_arr[i] = c_arr[i]
			}
			coef := fp_mul(d, fp_inv(b_val, p), p)
			ops^ += 1
			for i := 0; i <= n - m; i += 1 {
				if b_arr[i] != 0 && (i + m) <= MAX_POLY_DEG {
					c_arr[i + m] = fp_sub(c_arr[i + m], fp_mul(coef, b_arr[i], p), p)
					ops^ += 2
				}
			}
			if 2 * L <= idx {
				L = idx + 1 - L
				for i := 0; i <= L; i += 1 {
					b_arr[i] = t_arr[i]
				}
				b_val = d
				m = 1
			} else {
				m += 1
			}
		}
	}
	for i := 0; i <= L; i += 1 {
		c_out[i] = c_arr[i]
	}
	return L
}

// Reusable Vandermonde inverse matrix V(roots)^{-1} over GF(p).
Cw2_Vander_Inv :: struct {
	inv : [MAX_TERMS * MAX_TERMS]u64,
	L   : int,
	p   : u64,
}

cw2_invert_vandermonde :: proc "contextless" (roots: []u64, p: u64, out: ^Cw2_Vander_Inv, ops: ^u64) -> bool {
	L := len(roots)
	out.L = L
	out.p = p
	if L == 0 {
		return true
	}
	if L > MAX_TERMS {
		return false
	}
	// Augmented [V | I] of width 2*L
	aug: [MAX_TERMS * (2 * MAX_TERMS)]u64
	stride := 2 * L
	for j in 0 ..< L {
		pw: u64 = 1
		for t in 0 ..< L {
			aug[t * stride + j] = pw
			pw = fp_mul(pw, roots[j], p)
			ops^ += 1
		}
	}
	for i in 0 ..< L {
		aug[i * stride + (L + i)] = 1
	}
	for col in 0 ..< L {
		pivot := -1
		for row := col; row < L; row += 1 {
			if aug[row * stride + col] != 0 {
				pivot = row
				break
			}
		}
		if pivot < 0 {
			return false
		}
		if pivot != col {
			for j := col; j < stride; j += 1 {
				tmp := aug[col * stride + j]
				aug[col * stride + j] = aug[pivot * stride + j]
				aug[pivot * stride + j] = tmp
			}
		}
		inv := fp_inv(aug[col * stride + col], p)
		for j := col; j < stride; j += 1 {
			aug[col * stride + j] = fp_mul(aug[col * stride + j], inv, p)
			ops^ += 1
		}
		for row in 0 ..< L {
			if row == col {
				continue
			}
			factor := aug[row * stride + col]
			if factor == 0 {
				continue
			}
			for j := col; j < stride; j += 1 {
				aug[row * stride + j] = fp_sub(aug[row * stride + j], fp_mul(factor, aug[col * stride + j], p), p)
				ops^ += 2
			}
		}
	}
	for i in 0 ..< L {
		for j in 0 ..< L {
			out.inv[i * L + j] = aug[i * stride + (L + j)]
		}
	}
	return true
}

// Fast O(L^2) application of cached Vandermonde inverse: x = V^{-1} * rhs.
cw2_vander_apply :: #force_inline proc "contextless" (vi: ^Cw2_Vander_Inv, rhs: []u64, x_out: []u64, ops: ^u64) {
	L := vi.L
	p := vi.p
	for i in 0 ..< L {
		acc: u64 = 0
		row_off := i * L
		for j in 0 ..< L {
			acc = fp_add(acc, fp_mul(vi.inv[row_off + j], rhs[j] % p, p), p)
			ops^ += 2
		}
		x_out[i] = acc
	}
}

// Exact bounded discrete log: find d in [0, max_d] such that g^d == ratio (mod p).
cw2_dlog_small :: #force_inline proc "contextless" (ratio, g, p: u64, max_d: int) -> (d: int, ok: bool) {
	cur: u64 = 1
	for e in 0 ..= max_d {
		if cur == ratio {
			return e, true
		}
		cur = fp_mul(cur, g, p)
	}
	return 0, false
}
