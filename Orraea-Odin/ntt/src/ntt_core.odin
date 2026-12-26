package ntt

import "core:math/bits"
import "core:simd"

// One set of tables serves every size up to 2^logn_max.
// Cyclic tables: entry h+j is w^j, w of order 2h. Negacyclic tables: entry k is psi^(bit-reversed k).
Plan :: struct {
	logn_max:            uint,
	w1, w1_inv:          []u64,
	w2_mont, w2_inv_mont: []u64,
	zeta, zeta_inv:      []u64,
	block:               []u64,
}

plan_make :: proc(logn_max: uint, allocator := context.allocator) -> (p: Plan, ok: bool) {
	n := 1 << logn_max
	block, err := make([]u64, 6 * n, allocator)
	if err != nil { return {}, false }
	p = {logn_max, block[0:n], block[n:2 * n], block[2 * n:3 * n], block[3 * n:4 * n], block[4 * n:5 * n], block[5 * n:6 * n], block}
	for half, level := 1, uint(1); half < n; half, level = half << 1, level + 1 {
		w1, w2 := OMEGA1_32, p2_to_mont(OMEGA2_32)
		for _ in level ..< 32 { w1, w2 = p1_mul(w1, w1), p2_mont_mul(w2, w2) }
		a, b := u64(1), R_MOD_P2
		for j in 0 ..< half {
			p.w1[half + j], p.w2_mont[half + j] = a, b
			// w^-j = -w^(half - j)
			if j == 0 { p.w1_inv[half], p.w2_inv_mont[half] = a, b } else { p.w1_inv[2 * half - j], p.w2_inv_mont[2 * half - j] = P1 - a, P2 - b }
			a, b = p1_mul(a, w1), p2_mont_mul(b, w2)
		}
	}
	// psi has order 2n. Bit reversal makes the first entries right for every smaller size too.
	psi := OMEGA1_32
	for _ in logn_max + 1 ..< 32 { psi = p1_mul(psi, psi) }
	power := u64(1)
	for e in 0 ..< n {
		k := int(bits.reverse_bits(u64(e)) >> (64 - logn_max)) if logn_max > 0 else 0
		p.zeta[k] = power
		power = p1_mul(power, psi)
	}
	p.zeta_inv[0] = 1
	// 1/psi^e = -psi^(n - e)
	for e in 1 ..< n {
		k := int(bits.reverse_bits(u64(e)) >> (64 - logn_max))
		m := int(bits.reverse_bits(u64(n - e)) >> (64 - logn_max))
		p.zeta_inv[k] = P1 - p.zeta[m]
	}
	return p, true
}

plan_destroy :: proc(p: ^Plan, allocator := context.allocator) {
	delete(p.block, allocator)
	p^ = {}
}

// ---- cyclic: natural order in, bit-reversed out, and back ----

// P is P1, or P2 with the table in Montgomery form; the values themselves are never converted.
@(private)
times :: #force_inline proc "contextless" (a, b: u64, $P: u64) -> u64 { when P == P1 { return p1_mul(a, b) } else { return p2_mont_mul(a, b) } }
@(private)
plus :: #force_inline proc "contextless" (a, b: u64, $P: u64) -> u64 { when P == P1 { return p1_add(a, b) } else { return p2_add(a, b) } }
@(private)
minus :: #force_inline proc "contextless" (a, b: u64, $P: u64) -> u64 { when P == P1 { return p1_sub(a, b) } else { return p2_sub(a, b) } }

@(private)
dif :: proc "contextless" (table, a: []u64, $P: u64) {
	if len(a) < 4 {
		if len(a) == 2 { a[0], a[1] = plus(a[0], a[1], P), minus(a[0], a[1], P) }
		return
	}
	for half := len(a) >> 1; half >= 4; half >>= 1 {
		w := table[half:][:half]
		for start := 0; start < len(a); start += 2 * half {
			lo, hi := a[start:][:half], a[start + half:][:half]
			for j := 0; j < half; j += 4 {
				u, v := lanes_load(lo[j:]), lanes_load(hi[j:])
				lanes_store(lo[j:], lanes_add(u, v, P))
				lanes_store(hi[j:], lanes_mul(lanes_sub(u, v, P), lanes_load(w[j:]), P))
			}
		}
	}
	// The last two layers: the only factor left is a fourth root of one. Four blocks at a time, then what remains.
	root, start := table[3], 0
	for ; start + 16 <= len(a); start += 16 {
		x0, x1, x2, x3 := lanes_load_blocks(a[start:])
		s, d := lanes_add(x0, x2, P), lanes_sub(x0, x2, P)
		t, e := lanes_add(x1, x3, P), lanes_mul(lanes_sub(x1, x3, P), Lanes(root), P)
		lanes_store_blocks(a[start:], lanes_add(s, t, P), lanes_sub(s, t, P), lanes_add(d, e, P), lanes_sub(d, e, P))
	}
	for ; start < len(a); start += 4 {
		x := a[start:][:4]
		s, d := plus(x[0], x[2], P), minus(x[0], x[2], P)
		t, e := plus(x[1], x[3], P), times(minus(x[1], x[3], P), root, P)
		x[0], x[1], x[2], x[3] = plus(s, t, P), minus(s, t, P), plus(d, e, P), minus(d, e, P)
	}
}

// Leaves the result multiplied by len(a).
@(private)
dit :: proc "contextless" (table, a: []u64, $P: u64) {
	if len(a) < 4 {
		if len(a) == 2 { a[0], a[1] = plus(a[0], a[1], P), minus(a[0], a[1], P) }
		return
	}
	root, start := table[3], 0
	for ; start + 16 <= len(a); start += 16 {
		x0, x1, x2, x3 := lanes_load_blocks(a[start:])
		s, t := lanes_add(x0, x1, P), lanes_sub(x0, x1, P)
		d, e := lanes_add(x2, x3, P), lanes_mul(lanes_sub(x2, x3, P), Lanes(root), P)
		lanes_store_blocks(a[start:], lanes_add(s, d, P), lanes_add(t, e, P), lanes_sub(s, d, P), lanes_sub(t, e, P))
	}
	for ; start < len(a); start += 4 {
		x := a[start:][:4]
		s, t := plus(x[0], x[1], P), minus(x[0], x[1], P)
		d, e := plus(x[2], x[3], P), times(minus(x[2], x[3], P), root, P)
		x[0], x[1], x[2], x[3] = plus(s, d, P), plus(t, e, P), minus(s, d, P), minus(t, e, P)
	}
	for half := 4; half < len(a); half <<= 1 {
		w := table[half:][:half]
		for start = 0; start < len(a); start += 2 * half {
			lo, hi := a[start:][:half], a[start + half:][:half]
			for j := 0; j < half; j += 4 {
				u, v := lanes_load(lo[j:]), lanes_mul(lanes_load(hi[j:]), lanes_load(w[j:]), P)
				lanes_store(lo[j:], lanes_add(u, v, P))
				lanes_store(hi[j:], lanes_sub(u, v, P))
			}
		}
	}
}

dif_p1 :: proc "contextless" (p: ^Plan, a: []u64) { dif(p.w1, a, P1) }
dit_p1 :: proc "contextless" (p: ^Plan, a: []u64) { dit(p.w1_inv, a, P1) }
dif_p2 :: proc "contextless" (p: ^Plan, a: []u64) { dif(p.w2_mont, a, P2) }
dit_p2 :: proc "contextless" (p: ^Plan, a: []u64) { dit(p.w2_inv_mont, a, P2) }

// a[i] := a[i] * b[i] * scale
@(private)
pointwise :: proc "contextless" (a, b: []u64, scale: u64, $P: u64) {
	other := b[:len(a)]
	if len(a) < 4 {
		for &x, i in a { x = times(times(x, other[i], P), scale, P) }
		return
	}
	for i := 0; i < len(a); i += 4 { lanes_store(a[i:], lanes_mul(lanes_mul(lanes_load(a[i:]), lanes_load(other[i:]), P), Lanes(scale), P)) }
}

// a := a * b as polynomials modulo x^n - 1. Destroys b. Lengths equal and a power of two.
cyclic_p1 :: proc "contextless" (p: ^Plan, a, b: []u64) {
	dif_p1(p, a)
	dif_p1(p, b)
	pointwise_p1(p, a, b)
}

// The second half of cyclic_p1, for spectra already computed.
pointwise_p1 :: proc "contextless" (p: ^Plan, a, b: []u64) {
	pointwise(a, b, p1_inv_n(uint(bits.count_trailing_zeros(len(a)))), P1)
	dit_p1(p, a)
}

cyclic_p2 :: proc "contextless" (p: ^Plan, a, b: []u64) {
	dif_p2(p, a)
	dif_p2(p, b)
	// The pointwise product comes out divided by 2^64, so the scale carries 2^64 twice.
	pointwise(a, b, p2_to_mont(p2_to_mont(p2_inv_n(uint(bits.count_trailing_zeros(len(a)))))), P2)
	dit_p2(p, a)
}

// ---- negacyclic, P1: the twist is folded into the block roots ----

negacyclic_forward_p1 :: proc "contextless" (p: ^Plan, a: []u64) {
	butterfly :: #force_inline proc "contextless" (u, v, z: u64) -> (u64, u64) { t := p1_mul(v, z); return p1_add(u, t), p1_sub(u, t) }
	n := len(a)
	if n < 4 {
		if n == 2 { a[0], a[1] = butterfly(a[0], a[1], p.zeta[1]) }
		return
	}
	blocks := 1
	for half := n >> 1; half >= 4; half, blocks = half >> 1, blocks << 1 {
		for z, b in p.zeta[blocks:][:blocks] {
			lo, hi := a[2 * half * b:][:half], a[2 * half * b + half:][:half]
			for j := 0; j < half; j += 4 {
				u, v := lanes_load(lo[j:]), lanes_mul(lanes_load(hi[j:]), Lanes(z), P1)
				lanes_store(lo[j:], lanes_add(u, v, P1))
				lanes_store(hi[j:], lanes_sub(u, v, P1))
			}
		}
	}
	outer, inner := p.zeta[n >> 2:][:n >> 2], p.zeta[n >> 1:][:n >> 1]
	first := 0 // block
	for ; first + 4 <= len(outer); first += 4 {
		x0, x1, x2, x3 := lanes_load_blocks(a[4 * first:])
		z, y, y2 := lanes_load(outer[first:]), lanes_load(inner[2 * first:]), lanes_load(inner[2 * first + 4:])
		even, odd := simd.shuffle(y, y2, 0, 2, 4, 6), simd.shuffle(y, y2, 1, 3, 5, 7)
		x2, x3 = lanes_mul(x2, z, P1), lanes_mul(x3, z, P1)
		s, d := lanes_add(x0, x2, P1), lanes_sub(x0, x2, P1)
		t, e := lanes_mul(lanes_add(x1, x3, P1), even, P1), lanes_mul(lanes_sub(x1, x3, P1), odd, P1)
		lanes_store_blocks(a[4 * first:], lanes_add(s, t, P1), lanes_sub(s, t, P1), lanes_add(d, e, P1), lanes_sub(d, e, P1))
	}
	for z, i in outer[first:] {
		x, y := a[4 * (first + i):][:4], inner[2 * (first + i):][:2]
		s, d := butterfly(x[0], x[2], z)
		t, e := butterfly(x[1], x[3], z)
		x[0], x[1] = butterfly(s, t, y[0])
		x[2], x[3] = butterfly(d, e, y[1])
	}
}

negacyclic_inverse_p1 :: proc "contextless" (p: ^Plan, a: []u64) {
	butterfly :: #force_inline proc "contextless" (u, v, z: u64) -> (u64, u64) { return p1_add(u, v), p1_mul(p1_sub(u, v), z) }
	n := len(a)
	if n < 4 {
		if n == 2 { a[0], a[1] = butterfly(a[0], a[1], p.zeta_inv[1]) }
		return
	}
	outer, inner := p.zeta_inv[n >> 2:][:n >> 2], p.zeta_inv[n >> 1:][:n >> 1]
	first := 0 // block
	for ; first + 4 <= len(outer); first += 4 {
		x0, x1, x2, x3 := lanes_load_blocks(a[4 * first:])
		z, y, y2 := lanes_load(outer[first:]), lanes_load(inner[2 * first:]), lanes_load(inner[2 * first + 4:])
		even, odd := simd.shuffle(y, y2, 0, 2, 4, 6), simd.shuffle(y, y2, 1, 3, 5, 7)
		s, t := lanes_add(x0, x1, P1), lanes_mul(lanes_sub(x0, x1, P1), even, P1)
		d, e := lanes_add(x2, x3, P1), lanes_mul(lanes_sub(x2, x3, P1), odd, P1)
		lanes_store_blocks(a[4 * first:], lanes_add(s, d, P1), lanes_add(t, e, P1), lanes_mul(lanes_sub(s, d, P1), z, P1), lanes_mul(lanes_sub(t, e, P1), z, P1))
	}
	for z, i in outer[first:] {
		x, y := a[4 * (first + i):][:4], inner[2 * (first + i):][:2]
		s, t := butterfly(x[0], x[1], y[0])
		d, e := butterfly(x[2], x[3], y[1])
		x[0], x[2] = butterfly(s, d, z)
		x[1], x[3] = butterfly(t, e, z)
	}
	blocks := n >> 3
	for half := 4; half < n; half, blocks = half << 1, blocks >> 1 {
		for z, b in p.zeta_inv[blocks:][:blocks] {
			lo, hi := a[2 * half * b:][:half], a[2 * half * b + half:][:half]
			for j := 0; j < half; j += 4 {
				u, v := lanes_load(lo[j:]), lanes_load(hi[j:])
				lanes_store(lo[j:], lanes_add(u, v, P1))
				lanes_store(hi[j:], lanes_mul(lanes_sub(u, v, P1), Lanes(z), P1))
			}
		}
	}
}

// a := a * b modulo x^n + 1. Destroys b.
negacyclic_p1 :: proc "contextless" (p: ^Plan, a, b: []u64) {
	negacyclic_forward_p1(p, a)
	negacyclic_forward_p1(p, b)
	pointwise(a, b, p1_inv_n(uint(bits.count_trailing_zeros(len(a)))), P1)
	negacyclic_inverse_p1(p, a)
}

// ---- negacyclic, 64 points modulo 12289, 16-bit words ----

// Every stage pairs entry j with entry j + 32 and writes the results side by side, so all six stages have the same
// shape and vectorise. Six such steps bring each entry back to the place the ordinary in-place transform gives it.
// Stage s has 2^s blocks, and the low s bits of j are the block number b: the factor is zeta[2^s + b].
Q_Plan :: struct {
	zeta, zeta_scaled, inv, inv_scaled: [6][32]u16,
	key_mont:                           [SWIFFT_MAX_BLOCKS][64]u16, // transformed SWIFFT keys, times 2^16
}

@(private)
q_tables :: proc "contextless" (q: ^Q_Plan) {
	zeta, inv: [64]u32
	f, g := u32(1), u32(1)
	for e in u64(0) ..< 64 {
		k := bits.reverse_bits(e) >> 58
		zeta[k], inv[k] = f, g
		f, g = q_mul(f, PSI128_Q), q_mul(g, PSI128_Q_INV)
	}
	for s in uint(0) ..< 6 { for j in 0 ..< 32 {
		k := 1 << s + j & (1 << s - 1)
		q.zeta[s][j], q.zeta_scaled[s][j] = u16(zeta[k]), q_harvey_scale(zeta[k])
		q.inv[s][j], q.inv_scaled[s][j] = u16(inv[k]), q_harvey_scale(inv[k])
	} }
}

// Any 16-bit values below 4Q in, below 4Q out. No full reduction in between.
// With TRACK, returns the largest value any butterfly produced, computed in 32 bits so an overflow would show.
negacyclic_forward_q :: proc "contextless" (q: ^Q_Plan, a: ^[64]u16, $TRACK: bool) -> (largest: u32) {
	TWO_Q :: u16(2 * Q)
	for s in 0 ..< 6 {
		z, zs := &q.zeta[s], &q.zeta_scaled[s]
		from := a^
		for j in 0 ..< 32 {
			u, v := from[j], q_harvey_mul(from[j + 32], z[j], zs[j])
			u = min(u, u - TWO_Q) // takes away 2Q if that does not go below zero
			when TRACK { largest = max(largest, u32(u) + u32(v), u32(u) + 2 * Q - u32(v)) }
			a[2 * j], a[2 * j + 1] = u + v, u + TWO_Q - v
		}
	}
	return
}

// Values below 2Q in, below 2Q out, multiplied by 64.
negacyclic_inverse_q :: proc "contextless" (q: ^Q_Plan, a: ^[64]u16, $TRACK: bool) -> (largest: u32) {
	TWO_Q :: u16(2 * Q)
	for s := 5; s >= 0; s -= 1 {
		z, zs := &q.inv[s], &q.inv_scaled[s]
		from := a^
		for j in 0 ..< 32 {
			u, v := from[2 * j], from[2 * j + 1]
			sum := u + v
			when TRACK { largest = max(largest, u32(u) + u32(v), u32(u) + 2 * Q - u32(v)) }
			a[j], a[j + 32] = min(sum, sum - TWO_Q), q_harvey_mul(u + TWO_Q - v, z[j], zs[j])
		}
	}
	return
}

// Divides by 64 and reduces to [0, Q).
@(private)
q_finish :: proc "contextless" (a: ^[64]u16) {
	for &x in a {
		x = q_harvey_mul(x, INV64_Q, INV64_Q_HP)
		x = min(x, x - u16(Q))
	}
}

// a := a * b modulo (x^64 + 1, 12289). Destroys b. Inputs below 4Q.
negacyclic_q :: proc "contextless" (q: ^Q_Plan, a, b: ^[64]u16, $TRACK: bool) -> (largest: u32) {
	l1 := negacyclic_forward_q(q, a, TRACK)
	l2 := negacyclic_forward_q(q, b, TRACK)
	for &x, i in a { x = u16(q_mont_red(q_mont_red(u32(x) * R2_Q16) * u32(b[i] - u16(2 * Q) if b[i] >= u16(2 * Q) else b[i]))) }
	l3 := negacyclic_inverse_q(q, a, TRACK)
	q_finish(a)
	return max(l1, l2, l3)
}

// ---- exact signed convolution, choosing one or two primes ----

@(private)
l1_norm :: proc "contextless" (x: []i64) -> (sum: u128) {
	for v in x { sum += u128(0 - u64(v) if v < 0 else u64(v)) }
	return
}

// Exact, or ok = false with every bit set when the product needs more than 128 bits.
@(private)
bound_mul :: proc "contextless" (a, b: u128) -> (bound: u128, ok: bool) {
	if a != 0 && b != 0 && (128 - bits.count_leading_zeros(a)) + (128 - bits.count_leading_zeros(b)) > 128 { return max(u128), false }
	return a * b, true
}

// Decides from the bound alone, before any transform.
route :: proc "contextless" (bound: u128, fits: bool) -> Status {
	if !fits || bound > HALF_P1P2 { return .REFUSED_OVERFLOW }
	return .OK_EXACT_GOLDILOCKS if bound <= u128(HALF_P1) else .OK_EXACT_CRT2
}

@(private)
butterflies :: proc "contextless" (n: int, logn: uint) -> int { return (n >> 1) * int(logn) }

// Cyclic convolution at length 2^logn of x and y padded with zeros; writes out[k] = z[first + k].
@(private)
conv_signed :: proc "contextless" (c: ^Ctx, out: []i128, x, y: []i64, logn: uint, first: int, mode: Mode) -> Ntt_Receipt_64 {
	n := 1 << logn
	bound, fits := bound_mul(l1_norm(x), l1_norm(y))
	status := route(bound, fits)
	if status == .REFUSED_OVERFLOW { return refuse(c, mode, status, n, bound) }
	mark := c.used
	defer c.used = mark
	aux := absorb(digest(as_words(x)), digest(as_words(y))) // before writing: out may be reused memory
	a, b := take(c, n), take(c, n)
	load_signed(a, x, P1)
	load_signed(b, y, P1)
	cyclic_p1(&c.plan, a, b)
	muls := 3 * butterflies(n, logn) + 2 * n
	if status == .OK_EXACT_GOLDILOCKS {
		for &v, k in out { v = i128(p1_to_signed(a[first + k])) }
	} else {
		d := take(c, n)
		load_signed(d, x, P2)
		load_signed(b, y, P2)
		cyclic_p2(&c.plan, d, b)
		for &v, k in out { v = garner_signed(a[first + k], d[first + k]) }
		muls = 2 * muls + len(out)
	}
	return seal(c, {
		mode = mode, status = status, n_len_u32 = u32(n), field_muls_u32 = u32(muls),
		result_u64 = digest(as_words(out)), aux_u64 = aux, bound_lo_u64 = u64(bound), bound_hi_u64 = u64(bound >> 64),
	})
}

@(private)
load_signed :: proc "contextless" (a: []u64, x: []i64, p: u64) {
	for v, i in x { a[i] = from_i64(v, p) }
	for &v in a[len(x):] { v = 0 }
}

// out[k] = sum of x[i] y[j] over i + j = k modulo n. Exact whatever the inputs, or refused.
auto_cyclic_conv_signed :: proc "contextless" (c: ^Ctx, out: []i128, x, y: []i64) -> Ntt_Receipt_64 {
	n := len(x)
	if !size_ok(c, n) || len(y) != n || len(out) != n { return refuse(c, .CYCLIC, .REFUSED_INVALID_SIZE, n) }
	return conv_signed(c, out, x, y, uint(bits.count_trailing_zeros(n)), 0, .CYCLIC)
}

// The ordinary product: len(out) = len(x) + len(y) - 1, any lengths.
auto_linear_conv_signed :: proc "contextless" (c: ^Ctx, out: []i128, x, y: []i64) -> Ntt_Receipt_64 {
	n := len(x) + len(y) - 1
	logn := log2_ceil(n)
	if len(x) == 0 || len(y) == 0 || len(out) != n || logn > c.plan.logn_max { return refuse(c, .CYCLIC, .REFUSED_INVALID_SIZE, max(n, 0)) }
	return conv_signed(c, out, x, y, logn, 0, .CYCLIC)
}

// Modulo x^n + 1, exact in the integers, one prime only.
negacyclic_conv_signed :: proc "contextless" (c: ^Ctx, out: []i64, x, y: []i64) -> Ntt_Receipt_64 {
	n := len(x)
	if !size_ok(c, n) || len(y) != n || len(out) != n { return refuse(c, .NEGACYCLIC, .REFUSED_INVALID_SIZE, n) }
	bound, fits := bound_mul(l1_norm(x), l1_norm(y))
	if !fits || bound > u128(HALF_P1) { return refuse(c, .NEGACYCLIC, .REFUSED_OVERFLOW, n, bound) }
	mark := c.used
	defer c.used = mark
	aux := absorb(digest(as_words(x)), digest(as_words(y)))
	a, b := take(c, n), take(c, n)
	load_signed(a, x, P1)
	load_signed(b, y, P1)
	negacyclic_p1(&c.plan, a, b)
	for &v, k in out { v = p1_to_signed(a[k]) }
	return seal(c, {
		mode = .NEGACYCLIC, status = .OK_EXACT_GOLDILOCKS, n_len_u32 = u32(n),
		field_muls_u32 = u32(3 * butterflies(n, uint(bits.count_trailing_zeros(n))) + 2 * n),
		result_u64 = digest(as_words(out)), aux_u64 = aux, bound_lo_u64 = u64(bound),
	})
}

@(private)
size_ok :: proc "contextless" (c: ^Ctx, n: int) -> bool { return n > 0 && n & (n - 1) == 0 && n <= 1 << c.plan.logn_max }
