package ntt

// Polynomials over P1, constant term first. Inputs may be any 64-bit words; outputs are below P1.

POLY_DIRECT_DEGREE :: 16
LEAF_POINTS :: 32

// Length without trailing zeros.
@(private)
poly_len :: proc "contextless" (a: []u64) -> int {
	n := len(a)
	for n > 0 && (a[n - 1] == 0 || a[n - 1] == P1) { n -= 1 }
	return n
}

// The first len(out) coefficients of a * b. out must not overlap the inputs.
@(private)
poly_mul :: proc "contextless" (c: ^Ctx, out, a, b: []u64) -> (muls: int) {
	x, y := a[:min(len(a), len(out))], b[:min(len(b), len(out))]
	if len(x) == 0 || len(y) == 0 {
		for &v in out { v = 0 }
		return 0
	}
	if min(len(x), len(y)) <= POLY_DIRECT_DEGREE + 1 {
		for &v in out { v = 0 }
		for u, i in x {
			row := out[i:][:min(len(y), len(out) - i)]
			for &v, j in row { v = p1_add(v, p1_mul(u, y[j])) }
			muls += len(row)
		}
		return muls
	}
	logn := log2_ceil(len(x) + len(y) - 1)
	mark := c.used
	defer c.used = mark
	f, g := take(c, 1 << logn), take(c, 1 << logn)
	load_folded(f, x)
	load_folded(g, y)
	cyclic_p1(&c.plan, f, g)
	for &v, i in out { v = f[i] if i < len(f) else 0 }
	return 3 * butterflies(1 << logn, logn) + 2 << logn
}

// a modulo x^len(f) - 1
@(private)
load_folded :: proc "contextless" (f, a: []u64) {
	n := min(len(a), len(f))
	for v, i in a[:n] { f[i] = p1_canon(v) }
	for &v in f[n:] { v = 0 }
	for v, i in a[n:] {
		k := i & (len(f) - 1)
		f[k] = p1_add(f[k], p1_canon(v))
	}
}

// 1/b modulo x^len(out), by Newton steps. b[0] must not be 0.
@(private)
poly_inv :: proc "contextless" (c: ^Ctx, out, b: []u64) -> (muls: int) {
	n := len(out)
	first := p1_inv(b[0])
	negated := p1_sub(0, first)
	out[0] = first
	small := min(n, POLY_DIRECT_DEGREE)
	for k in 1 ..< small {
		sum: u64 = 0
		for i in 1 ..= min(k, len(b) - 1) { sum = p1_add(sum, p1_mul(b[i], out[k - i])) }
		out[k] = p1_mul(sum, negated)
		muls += min(k, len(b) - 1) + 1
	}
	for m := small; m < n; m <<= 1 {
		// b * g = 1 + x^m e, so the next m coefficients are -(e g). Length 2m holds both products:
		// what wraps around lands on coefficients that are already known.
		size := 2 * m
		logn := log2_ceil(size)
		mark := c.used
		g, e := take(c, size), take(c, size)
		load_folded(g, out[:m])
		load_folded(e, b[:min(len(b), size)])
		dif_p1(&c.plan, g)
		dif_p1(&c.plan, e)
		pointwise_p1(&c.plan, e, g)
		for i in 0 ..< m { e[i], e[m + i] = e[m + i], 0 }
		dif_p1(&c.plan, e)
		pointwise_p1(&c.plan, e, g)
		for &v, i in out[m:min(n, size)] { v = p1_sub(0, e[i]) }
		c.used = mark
		muls += 5 * butterflies(size, logn) + 4 * size
	}
	return muls + 126
}

// out = 1/b modulo x^len(out)
poly_inv_checked :: proc "contextless" (c: ^Ctx, out, b: []u64) -> Ntt_Receipt_64 {
	n := len(out)
	if n == 0 || log2_ceil(n) > c.plan.logn_max { return refuse(c, .POLY_DIVMOD, .REFUSED_INVALID_SIZE, n) }
	if len(b) == 0 || p1_canon(b[0]) == 0 { return refuse(c, .POLY_DIVMOD, .REFUSED_NON_INVERTIBLE, n) }
	aux := digest(b)
	muls := poly_inv(c, out, b)
	return seal(c, {
		mode = .POLY_DIVMOD, status = .OK_DIRECT_FASTPATH if n <= POLY_DIRECT_DEGREE else .OK_MODULAR_RING,
		n_len_u32 = u32(n), field_muls_u32 = u32(muls), result_u64 = digest(out), aux_u64 = aux,
	})
}

// a = q b + r for trimmed a (length na) and b (length nb, not 0). q has max(na - nb + 1, 0) entries, r has nb - 1.
@(private)
poly_divmod :: proc "contextless" (c: ^Ctx, q, r, a, b: []u64) -> (muls: int) {
	na, nb := len(a), len(b)
	if na < nb {
		for &v, i in r { v = p1_canon(a[i]) if i < na else 0 }
		return 0
	}
	mark := c.used
	defer c.used = mark
	nq := na - nb + 1
	if min(nq, nb - 1) <= POLY_DIRECT_DEGREE {
		lead := p1_inv(b[nb - 1])
		rest := take(c, na)
		for v, i in a { rest[i] = p1_canon(v) }
		for k := nq - 1; k >= 0; k -= 1 {
			t := p1_mul(rest[k + nb - 1], lead)
			q[k] = t
			for &v, i in rest[k:][:nb - 1] { v = p1_sub(v, p1_mul(t, b[i])) }
		}
		copy(r, rest[:nb - 1])
		return nq * nb + 126
	}
	// Reversed, the quotient is a power-series quotient.
	ra, rb, inverse, rq := take(c, nq), take(c, min(nb, nq)), take(c, nq), take(c, nq)
	for &v, i in ra { v = p1_canon(a[na - 1 - i]) }
	for &v, i in rb { v = p1_canon(b[nb - 1 - i]) }
	muls = poly_inv(c, inverse, rb)
	muls += poly_mul(c, rq, ra, inverse)
	for v, i in rq { q[nq - 1 - i] = v }
	// The remainder has nb - 1 coefficients, so a - q b modulo x^n - 1 is enough for any n >= nb - 1.
	logn := log2_ceil(nb - 1)
	n := 1 << logn
	f, g, h := take(c, n), take(c, n), take(c, n)
	load_folded(f, q)
	load_folded(g, b)
	load_folded(h, a)
	cyclic_p1(&c.plan, f, g)
	for &v, i in r { v = p1_sub(h[i], f[i]) }
	return muls + 3 * butterflies(n, logn) + 2 * n
}

// a = q b + r with deg r < deg b. Needs len(q) >= max(1, len(a) - deg b) and len(r) >= max(1, deg b), and no
// overlaps. The lengths returned have no trailing zeros; the zero polynomial is [0], length 1.
poly_divmod_checked :: proc "contextless" (c: ^Ctx, q, r, a, b: []u64) -> (nq, nr: int, receipt: Ntt_Receipt_64) {
	na, nb := poly_len(a), poly_len(b)
	if nb == 0 { return 0, 0, refuse(c, .POLY_DIVMOD, .REFUSED_DIV_BY_ZERO, na) }
	count := max(na - nb + 1, 0)
	if len(q) < max(1, count) || len(r) < max(1, nb - 1) || log2_ceil(max(2 * count, nb)) > c.plan.logn_max {
		return 0, 0, refuse(c, .POLY_DIVMOD, .REFUSED_INVALID_SIZE, na)
	}
	q[0], r[0] = 0, 0
	muls := poly_divmod(c, q[:count], r[:nb - 1], a[:na], b[:nb])
	nq, nr = max(1, poly_len(q[:count])), max(1, poly_len(r[:nb - 1]))
	direct := min(count, nb - 1) <= POLY_DIRECT_DEGREE
	receipt = seal(c, {
		mode = .POLY_DIVMOD, status = .OK_DIRECT_FASTPATH if direct else .OK_MODULAR_RING, n_len_u32 = u32(na), field_muls_u32 = u32(muls),
		result_u64 = absorb(digest(q[:nq]), digest(r[:nr])), aux_u64 = absorb(digest(a[:na]), digest(b[:nb])),
	})
	return
}

horner :: proc "contextless" (f: []u64, x: u64) -> (v: u64) {
	for i := len(f) - 1; i >= 0; i -= 1 { v = p1_add(p1_mul(v, x), p1_canon(f[i])) }
	return
}

// Words for the products of (x - point) at every node: the node's own polynomial, then its two halves.
@(private)
tree_words :: proc "contextless" (n: int) -> int {
	if n <= LEAF_POINTS { return n + 1 }
	half := n >> 1
	return n + 1 + tree_words(half) + tree_words(n - half)
}

@(private)
tree_build :: proc "contextless" (c: ^Ctx, tree, points: []u64) -> (muls: int) {
	n := len(points)
	node := tree[:n + 1]
	if n <= LEAF_POINTS {
		node[0] = 1
		for x, k in points { // times (t - x)
			node[k + 1] = node[k]
			for i := k; i > 0; i -= 1 { node[i] = p1_sub(node[i - 1], p1_mul(node[i], x)) }
			node[0] = p1_sub(0, p1_mul(node[0], x))
		}
		return n * (n + 1) >> 1
	}
	half := n >> 1
	left, right := tree[n + 1:][:tree_words(half)], tree[n + 1 + tree_words(half):]
	muls = tree_build(c, left, points[:half]) + tree_build(c, right, points[half:])
	// The product is monic of degree n, so its top coefficient is known and may wrap around.
	logn := log2_ceil(n)
	size := 1 << logn
	mark := c.used
	defer c.used = mark
	f, g := take(c, size), take(c, size)
	load_folded(f, left[:half + 1])
	load_folded(g, right[:n - half + 1])
	cyclic_p1(&c.plan, f, g)
	if size == n { f[0] = p1_sub(f[0], 1) }
	copy(node, f[:min(size, n + 1)])
	node[n] = 1
	return muls + 3 * butterflies(size, logn) + 2 * size
}

// f has at most len(points) coefficients.
@(private)
tree_eval :: proc "contextless" (c: ^Ctx, out, tree, points, f: []u64) -> (muls: int) {
	n := len(points)
	if n <= LEAF_POINTS {
		for x, i in points { out[i] = horner(f, x) }
		return n * len(f)
	}
	half := n >> 1
	left, right := tree[n + 1:][:tree_words(half)], tree[n + 1 + tree_words(half):]
	mark := c.used
	defer c.used = mark
	q, r := take(c, n), take(c, n)
	for side in 0 ..< 2 {
		sub, at, m := left, points[:half], half
		part := out[:half]
		if side == 1 { sub, at, m, part = right, points[half:], n - half, out[half:] }
		muls += poly_divmod(c, q[:max(len(f) - m, 0)], r[:m], f, sub[:m + 1])
		muls += tree_eval(c, part, sub, at, r[:m])
	}
	return muls
}

// out[i] = f(points[i]). Few points or a short f go straight to Horner.
poly_multipoint_eval :: proc "contextless" (c: ^Ctx, out, f, points: []u64) -> Ntt_Receipt_64 {
	n, m := len(points), poly_len(f)
	if n == 0 || len(out) != n || log2_ceil(max(2 * m, 2 * n)) > c.plan.logn_max { return refuse(c, .POLY_MULTIPOINT, .REFUSED_INVALID_SIZE, n) }
	mark := c.used
	defer c.used = mark
	aux := absorb(digest(f[:m]), digest(points))
	x := take(c, n)
	for v, i in points { x[i] = p1_canon(v) }
	direct := min(n, m) <= LEAF_POINTS
	muls := n * m
	if direct {
		for v, i in x { out[i] = horner(f[:m], v) }
	} else {
		tree := take(c, tree_words(n))
		muls = tree_build(c, tree, x)
		rest := take(c, n)
		if m > n {
			muls += poly_divmod(c, take(c, m - n), rest, f[:m], tree[:n + 1])
		} else {
			copy_canon(rest, f[:m])
		}
		muls += tree_eval(c, out, tree, x, rest)
	}
	return seal(c, {
		mode = .POLY_MULTIPOINT, status = .OK_DIRECT_FASTPATH if direct else .OK_MODULAR_RING, n_len_u32 = u32(n), field_muls_u32 = u32(muls),
		result_u64 = digest(out), aux_u64 = aux,
	})
}

@(private)
copy_canon :: proc "contextless" (dst, a: []u64) {
	for &v, i in dst { v = p1_canon(a[i]) if i < len(a) else 0 }
}
