package yggdrasil

// The faculties below keep one value per ball in one array: the ball of depth k with prefix p sits at 2^k + p. Its
// two halves are at 2^(k+1) + p and 2^(k+1) + p + 2^k. This is the bit-reversed heap with each level
// relabelled, so no index is ever reversed and every inner loop runs over consecutive places.

// The m with 2^m values, if there is one.
levels_of :: proc(n: int) -> (m: int, ok: bool) {
	if n < 1 || n & (n - 1) != 0 { return 0, false }
	return bit_len(u64(n)) - 1, true
}

// SPECTRAL: integer Haar lifting in place, on values indexed by address. Afterwards x[0] stands for everything, and
// x[2^k + p] is the difference between the two halves of ball (k, p). Lossless for all inputs, also on wrap-around.
// Each step keeps a + floor((b - a) / 2): a rounded average. After several levels x[0] is generally not the rounded
// mean of all values; use a SUM for that.
haar_forward :: proc(x: []i64) -> bool {
	if _, ok := levels_of(len(x)); !ok { return false }
	for half := len(x) >> 1; half > 0; half >>= 1 {
		low, high := x[:half], x[half:][:half]
		for &a, j in low {
			d := high[j] - a
			a += d >> 1
			high[j] = d
		}
	}
	return true
}

haar_inverse :: proc(x: []i64) -> bool {
	if _, ok := levels_of(len(x)); !ok { return false }
	for half := 1; half < len(x); half <<= 1 {
		low, high := x[:half], x[half:][:half]
		for &s, j in low {
			d := high[j]
			s -= d >> 1
			high[j] = s + d
		}
	}
	return true
}

// Number of low address bits the values depend on, from their Haar form: everything below that depth is constant.
haar_depth :: proc(x: []i64) -> int {
	for i := len(x) - 1; i > 0; i -= 1 { if x[i] != 0 { return bit_len(u64(i)) } }
	return 0
}

// result is a digest of the transformed values, aux the resolution depth.
op_haar :: proc(c: ^Ygg_Chain, x: []i64) -> Ygg_Receipt_64 {
	if !haar_forward(x) { return refuse(c, .SPECTRAL) }
	return exact(c, .SPECTRAL, digest(x), u64(haar_depth(x)))
}

@(private)
digest :: proc(x: []i64) -> (h: u64) {
	for v in x { h = fold64(h, u64(v)) }
	return h
}

// CHORUS: g(x) = sum over y of kappa[depth(x, y)] * f(y), for all x at once. Going up, every ball gets its sum. Going
// down, each ball adds (kappa[k] - kappa[k-1]) times its sum to what its parent collected; along the way to a
// leaf this telescopes to the full answer. `space` needs 2n places; the answer is its upper half.
// Arithmetic is modulo 2^64, as in the dense sum. Returns the additions and multiplications used: 5n - 4.
chorus :: proc(f, kappa, space: []i64) -> (g: []i64, ops: int, ok: bool) {
	n := len(f)
	m, power := levels_of(n)
	if !power || len(kappa) != m + 1 || len(space) < 2 * n { return nil, 0, false }
	copy(space[n:][:n], f)
	for half := n >> 1; half > 0; half >>= 1 {
		up, low, high := space[half:][:half], space[2 * half:][:half], space[3 * half:][:half]
		for &s, p in up { s = low[p] + high[p] }
		ops += half
	}
	space[1] *= kappa[0]
	ops += 1
	for k in 1..=m {
		half := 1 << uint(k - 1)
		gain := kappa[k] - kappa[k - 1]
		up, low, high := space[half:][:half], space[2 * half:][:half], space[3 * half:][:half]
		for a, p in up {
			low[p] = a + gain * low[p]
			high[p] = a + gain * high[p]
		}
		ops += 4 * half
	}
	return space[n:][:n], ops, true
}

Kernel_Break :: struct {
	x, y, x2, y2: int, // two pairs at the same depth with different values
}

// Reads kappa off a dense n by n kernel, or shows two entries that no radial kernel can have.
radial_check :: proc(dense: []i64, n: int, kappa: []i64) -> (radial: bool, broken: Kernel_Break, ok: bool) {
	m, power := levels_of(n)
	if !power || len(dense) != n * n || len(kappa) != m + 1 { return false, {}, false }
	for d in 0..=m { kappa[d] = dense[(1 << uint(d)) & (n - 1)] } // row 0: depth(0, 2^d) = d, and depth(0, 0) = m
	for x in 0..<n {
		for y in 0..<n {
			d := depth_bin(u64(x), u64(y), m)
			if dense[x * n + y] != kappa[d] { return false, {0, (1 << uint(d)) & (n - 1), x, y}, true }
		}
	}
	return true, {}, true
}

// result is a digest of the answer.
op_chorus :: proc(c: ^Ygg_Chain, f, kappa, space: []i64) -> (g: []i64, r: Ygg_Receipt_64) {
	ops: int
	ok: bool
	g, ops, ok = chorus(f, kappa, space)
	if !ok { return nil, refuse(c, .CHORUS) }
	return g, exact(c, .CHORUS, digest(g), 0, ops)
}
