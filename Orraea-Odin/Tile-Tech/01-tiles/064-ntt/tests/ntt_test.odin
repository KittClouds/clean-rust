package ntt_tests

import "core:testing"
import ntt "../src"
import cold "../cold"

Rng :: struct { state: u64 }
next :: proc(r: ^Rng) -> u64 { r.state += 0x9E37_79B9_7F4A_7C15; return ntt.mix64(r.state) }

P1 :: ntt.P1
P2 :: ntt.P2

@(test)
field_edges :: proc(t: ^testing.T) {
	edge := [?]u64{0, 1, 2, 0xFFFF_FFFF, 1 << 32, ntt.HALF_P1, ntt.HALF_P1 + 1, P1 - 1, P1, P1 + 1, max(u64), P2 - 1, P2, P2 + 1}
	for a in edge { for b in edge {
		wide := u128(a) << 64 | u128(b)
		testing.expect_value(t, ntt.p1_reduce(wide), u64(wide % u128(P1)))
		testing.expect_value(t, ntt.p1_mul(a, b), u64(u128(a) * u128(b) % u128(P1)))
		if a < P1 && b < P1 {
			testing.expect_value(t, ntt.p1_add(a, b), u64((u128(a) + u128(b)) % u128(P1)))
			testing.expect_value(t, ntt.p1_sub(a, b), u64((u128(a) + u128(P1) - u128(b)) % u128(P1)))
		}
		if a < P2 && b < P2 {
			testing.expect_value(t, ntt.p2_add(a, b), u64((u128(a) + u128(b)) % u128(P2)))
			testing.expect_value(t, ntt.p2_sub(a, b), u64((u128(a) + u128(P2) - u128(b)) % u128(P2)))
			testing.expect_value(t, ntt.p2_mont_mul(ntt.p2_to_mont(a), b), u64(u128(a) * u128(b) % u128(P2)))
		}
	} }
	testing.expect_value(t, ntt.p1_to_signed(ntt.HALF_P1), i64(ntt.HALF_P1))
	testing.expect_value(t, ntt.p1_to_signed(ntt.HALF_P1 + 1), -i64(ntt.HALF_P1))
	for k in uint(0) ..= 32 {
		testing.expect_value(t, ntt.p1_mul(ntt.p1_inv_n(k), 1 << k), 1)
		testing.expect_value(t, ntt.p2_mont_mul(ntt.p2_to_mont(ntt.p2_inv_n(k)), 1 << k), 1)
	}
}

// Random values almost never reach the corrections at the edges, so the four-lane forms get every pair of edge values.
@(test)
lanes_agree_at_the_edges :: proc(t: ^testing.T) {
	check :: proc(t: ^testing.T, $P: u64) {
		edge := [?]u64{0, 1, 2, 3, 0xFFFF_FFFE, 0xFFFF_FFFF, 1 << 32, 1 << 33, 1 << 34, 1 << 48, 1 << 63, P / 2, P / 2 + 1, P - (1 << 34), P - (1 << 32), P - 0xFFFF_FFFF, P - 2, P - 1}
		scale: u128 = 1 when P == P1 else u128(ntt.p2_mont_mul(1, 1)) // the P2 product comes out divided by 2^64
		for a in edge { for b in edge {
			x, y := ntt.Lanes{a, b, a, 1}, ntt.Lanes{b, a, 1, b}
			m, s, d := transmute([4]u64)ntt.lanes_mul(x, y, P), transmute([4]u64)ntt.lanes_add(x, y, P), transmute([4]u64)ntt.lanes_sub(x, y, P)
			u, v := transmute([4]u64)x, transmute([4]u64)y
			for i in 0 ..< 4 {
				testing.expect(t, u128(m[i]) == u128(u[i]) * u128(v[i]) % u128(P) * scale % u128(P))
				testing.expect(t, u128(s[i]) == (u128(u[i]) + u128(v[i])) % u128(P))
				testing.expect(t, u128(d[i]) == (u128(u[i]) + u128(P) - u128(v[i])) % u128(P))
			}
		} }
	}
	check(t, P1)
	check(t, P2)
	// Products whose low word lands in [P1, 2^64), where the first correction is needed.
	for low in ([?]u64{P1, P1 + 1, max(u64)}) { for a in ([?]u64{3, 0x1234_5679, 0xFFFF_FFFF, P1 - 2}) {
		inverse := a // 1/a modulo 2^64, by Newton
		for _ in 0 ..< 6 { inverse *= 2 - a * inverse }
		b := low * inverse
		if b >= P1 { continue }
		got := transmute([4]u64)ntt.lanes_mul(a, b, P1)
		testing.expect(t, got[2] == u64(u128(a) * u128(b) % u128(P1)) && got[2] == ntt.p1_mul(a, b))
	} }
}

@(test)
constants_are_consistent :: proc(t: ^testing.T) {
	testing.expect_value(t, ntt.p1_pow(7, (P1 - 1) >> 32), ntt.OMEGA1_32)
	testing.expect_value(t, ntt.p1_pow(ntt.OMEGA1_32, 1 << 31), P1 - 1)
	w := ntt.p2_to_mont(ntt.OMEGA2_32)
	for _ in 0 ..< 31 { w = ntt.p2_mont_mul(w, w) }
	testing.expect_value(t, w, P2 - ntt.R_MOD_P2)
	p2 := P2 // a variable, so that the product wraps
	testing.expect_value(t, p2 * ntt.P2_NINV64, max(u64))
	testing.expect_value(t, ntt.p2_to_mont(1), ntt.R_MOD_P2)
	testing.expect_value(t, ntt.p2_to_mont(ntt.R_MOD_P2), ntt.R2_MOD_P2)
	testing.expect_value(t, u128(P1) * u128(ntt.INV_P1_MOD_P2) % u128(P2), 1)
	testing.expect_value(t, ntt.p2_to_mont(ntt.INV_P1_MOD_P2), ntt.INV_P1_MOD_P2_MONT)
	testing.expect_value(t, ntt.Q * ntt.Q_NINV16 & 0xFFFF, 0xFFFF)
	testing.expect_value(t, ntt.q_mul(ntt.PSI128_Q, ntt.PSI128_Q_INV), 1)
	testing.expect_value(t, ntt.q_harvey_scale(u32(ntt.INV64_Q)), ntt.INV64_Q_HP)
	for w in u32(0) ..< ntt.Q { testing.expect(t, u32(ntt.q_harvey_scale(w)) == w * 65536 / ntt.Q) }
}

@(test)
harvey_multiply_for_every_word :: proc(t: ^testing.T) {
	for w in ([?]u32{1, 2, 790, 12149, 12097, 12288}) {
		s := ntt.q_harvey_scale(w)
		for x in u32(0) ..< 65536 {
			v := u32(ntt.q_harvey_mul(u16(x), u16(w), s))
			testing.expect(t, v < 2 * ntt.Q && v % ntt.Q == x * w % ntt.Q)
		}
	}
}

@(test)
admission_and_garner_edges :: proc(t: ^testing.T) {
	for p in ([2]u64{P1, P2}) {
		for v in ([?]i128{0, 1, -1, i128(p) - 1, 1 - i128(p)}) {
			r, ok := ntt.admit_signed(v, p)
			testing.expect(t, ok && r < p && (i128(r) - v) % i128(p) == 0)
		}
		for v in ([?]i128{i128(p), -i128(p), i128(p) + 1, max(i128), min(i128)}) {
			_, ok := ntt.admit_signed(v, p)
			testing.expect(t, !ok)
		}
	}
	half := i128(ntt.HALF_P1P2)
	back :: proc(v: i128) -> i128 {
		m := u128(v) if v >= 0 else u128(v + i128(ntt.HALF_P1P2)) + ntt.HALF_P1P2 + 1
		return ntt.garner_signed(u64(m % u128(P1)), u64(m % u128(P2)))
	}
	for v in ([?]i128{0, 1, -1, half, -half, half - 1, 1 - half, i128(P1), -i128(P2)}) { testing.expect_value(t, back(v), v) }
	testing.expect_value(t, back(half + 1), -half) // one past the edge wraps
}

@(test)
router_boundaries :: proc(t: ^testing.T) {
	testing.expect_value(t, ntt.route(u128(ntt.HALF_P1), true), ntt.Status.OK_EXACT_GOLDILOCKS)
	testing.expect_value(t, ntt.route(u128(ntt.HALF_P1) + 1, true), ntt.Status.OK_EXACT_CRT2)
	testing.expect_value(t, ntt.route(ntt.HALF_P1P2, true), ntt.Status.OK_EXACT_CRT2)
	testing.expect_value(t, ntt.route(ntt.HALF_P1P2 + 1, true), ntt.Status.REFUSED_OVERFLOW)
	testing.expect_value(t, ntt.route(0, false), ntt.Status.REFUSED_OVERFLOW)
	c, _ := ntt.ctx_make(4)
	defer ntt.ctx_destroy(&c)
	z: [1]i128
	r := ntt.auto_cyclic_conv_signed(&c, z[:], {i64(ntt.HALF_P1)}, {-1})
	testing.expect(t, r.status == .OK_EXACT_GOLDILOCKS && z[0] == -i128(ntt.HALF_P1))
	r = ntt.auto_cyclic_conv_signed(&c, z[:], {i64(ntt.HALF_P1) + 1}, {-1})
	testing.expect(t, r.status == .OK_EXACT_CRT2 && z[0] == -i128(ntt.HALF_P1) - 1)
	r = ntt.auto_cyclic_conv_signed(&c, z[:], {min(i64)}, {min(i64)})
	testing.expect(t, r.status == .OK_EXACT_CRT2 && z[0] == 1 << 126)
	// 2^64 * 2^64 needs 129 bits: the bound itself must not wrap to 0.
	zz: [4]i128 = 7
	lo := min(i64)
	r = ntt.auto_cyclic_conv_signed(&c, zz[:], {lo, lo, 0, 0}, {lo, lo, 0, 0})
	testing.expect(t, r.status == .REFUSED_OVERFLOW && r.bound_hi_u64 == max(u64) && zz == 7)
	r = ntt.auto_cyclic_conv_signed(&c, zz[:3], {1, 2, 3}, {1, 2, 3})
	testing.expect_value(t, r.status, ntt.Status.REFUSED_INVALID_SIZE)
	big: [32]i64
	out: [32]i128
	testing.expect_value(t, ntt.auto_cyclic_conv_signed(&c, out[:], big[:], big[:]).status, ntt.Status.REFUSED_INVALID_SIZE)
	testing.expect_value(t, ntt.auto_cyclic_conv_signed(&c, nil, nil, nil).status, ntt.Status.REFUSED_INVALID_SIZE)
	// HALF_P1P2 = 115905863112326502049 * 1467925596632776704, so real inputs can sit exactly on the limit.
	x, y: [16]i64
	for &v in x[:12] { v = max(i64) }
	x[12] = i64(u128(115905863112326502049) - 12 * u128(max(i64)))
	y[3] = 1467925596632776704 * -1
	wide: [16]i128
	r = ntt.auto_cyclic_conv_signed(&c, wide[:], x[:], y[:])
	testing.expect(t, r.status == .OK_EXACT_CRT2 && u128(r.bound_hi_u64) << 64 | u128(r.bound_lo_u64) == ntt.HALF_P1P2)
	for v, k in wide { testing.expect(t, v == i128(x[(k - 3) & 15]) * i128(y[3])) }
	y[4] = 1
	testing.expect_value(t, ntt.auto_cyclic_conv_signed(&c, wide[:], x[:], y[:]).status, ntt.Status.REFUSED_OVERFLOW)
	testing.expect_value(t, ntt.negacyclic_conv_signed(&c, {0}, {i64(ntt.HALF_P1) + 1}, {1}).status, ntt.Status.REFUSED_OVERFLOW)
}

@(test)
transforms_undo_themselves :: proc(t: ^testing.T) {
	rng := Rng{1}
	for logn_max in ([?]uint{0, 1, 5, 11}) {
		c, ok := ntt.ctx_make(logn_max)
		defer ntt.ctx_destroy(&c)
		testing.expect(t, ok)
		for logn in 0 ..= logn_max {
			n := 1 << logn
			a, b := make([]u64, n), make([]u64, n)
			defer { delete(a); delete(b) }
			for kind in 0 ..< 3 {
				p := P2 if kind == 1 else P1
				for &v, i in a { v = next(&rng) % p; b[i] = v }
				switch kind {
				case 0: ntt.dif_p1(&c.plan, a); ntt.dit_p1(&c.plan, a)
				case 1: ntt.dif_p2(&c.plan, a); ntt.dit_p2(&c.plan, a)
				case 2: ntt.negacyclic_forward_p1(&c.plan, a); ntt.negacyclic_inverse_p1(&c.plan, a)
				}
				for v, i in a { testing.expect(t, v == u64(u128(b[i]) * u128(n) % u128(p))) }
			}
		}
	}
	_, ok := ntt.ctx_make(27)
	testing.expect(t, !ok)
}

@(test)
filter_streams_any_kernel_length :: proc(t: ^testing.T) {
	c, _ := ntt.ctx_make(10)
	defer ntt.ctx_destroy(&c)
	rng := Rng{2}
	N :: 1024
	x, y: [N]i64
	for &v in x { v = i64(next(&rng)) >> 40 }
	for k in ([?]int{1, 2, 3, 63, 64, 65, 100, 128, 200, 256}) {
		h := make([]i64, k)
		defer delete(h)
		for &v in h { v = i64(next(&rng)) >> 40 }
		for path in ntt.Fir_Path {
			f, ok := ntt.fir_make(&c, h, path)
			defer ntt.fir_destroy(&f)
			testing.expect(t, ok)
			testing.expect(t, f.direct == (path == .DIRECT || (path == .AUTO && k <= 64)))
			// Uneven pushes: one block, then the rest.
			testing.expect(t, ntt.is_ok(ntt.fir_push(&c, &f, y[:f.hop], x[:f.hop]).status))
			testing.expect(t, ntt.is_ok(ntt.fir_push(&c, &f, y[f.hop:], x[f.hop:]).status))
			for n in 0 ..< N {
				sum: i64 = 0
				for j in 0 ..< min(k, n + 1) { sum += h[j] * x[n - j] }
				testing.expect(t, y[n] == sum)
			}
			if f.hop > 1 { testing.expect_value(t, ntt.fir_push(&c, &f, y[:1], x[:1]).status, ntt.Status.REFUSED_INVALID_SIZE) }
			// Too loud: refused, and the stream carries on as if it had not happened.
			loud := make([]i64, f.hop)
			defer delete(loud)
			for &v in loud { v = max(i64) }
			before := f.history[0]
			testing.expect_value(t, ntt.fir_push(&c, &f, y[:f.hop], loud).status, ntt.Status.REFUSED_OVERFLOW)
			testing.expect(t, f.history[0] == before && f.history[f.hop - 1] == x[N - 1])
		}
	}
	// Two pushes that are each fine alone, but not together: the past counts towards the bound.
	f, _ := ntt.fir_make(&c, {1, 1})
	defer ntt.fir_destroy(&f)
	testing.expect_value(t, ntt.fir_push(&c, &f, y[:2], {1 << 61, 1 << 60}).status, ntt.Status.OK_DIRECT_FASTPATH)
	testing.expect_value(t, ntt.fir_push(&c, &f, y[:2], {1 << 61, 1 << 60}).status, ntt.Status.REFUSED_OVERFLOW)
	_, ok := ntt.fir_make(&c, nil)
	testing.expect(t, !ok)
}

@(test)
polynomials_at_every_small_shape :: proc(t: ^testing.T) {
	c, _ := ntt.ctx_make(9)
	defer ntt.ctx_destroy(&c)
	rng := Rng{3}
	a, q, r, back: [200]u64
	b: [100]u64
	for na in ([?]int{1, 2, 17, 18, 35, 64, 65, 127, 128, 129, 200}) { for nb in ([?]int{1, 2, 17, 18, 19, 33, 64, 65, 100}) {
		for &v in a { v = next(&rng) }
		for &v in b { v = next(&rng) }
		b[nb - 1] |= 1
		nq, nr, receipt := ntt.poly_divmod_checked(&c, q[:], r[:], a[:na], b[:nb])
		testing.expect(t, ntt.is_ok(receipt.status) && nr <= max(1, nb - 1) && nq == max(1, na - nb + 1))
		for &v in back { v = 0 }
		for i in 0 ..< nq { for j in 0 ..< nb { if i + j < 200 { back[i + j] = ntt.p1_add(back[i + j], ntt.p1_mul(q[i], b[j])) } } }
		for i in 0 ..< nr { back[i] = ntt.p1_add(back[i], r[i]) }
		for i in 0 ..< na { testing.expect(t, back[i] == ntt.p1_canon(a[i])) }
	} }
	for n in ([?]int{1, 2, 15, 16, 17, 31, 32, 33, 100, 200}) { for nb in ([?]int{1, 3, 40, 100}) {
		inverse := q[:n]
		testing.expect(t, ntt.is_ok(ntt.poly_inv_checked(&c, inverse, b[:nb]).status))
		for k in 0 ..< n {
			sum: u64 = 0
			for i in 0 ..= min(k, nb - 1) { sum = ntt.p1_add(sum, ntt.p1_mul(b[i], inverse[k - i])) }
			testing.expect(t, sum == (1 if k == 0 else 0))
		}
	} }
	for n in ([?]int{1, 32, 33, 64, 65, 100, 128, 200}) { for m in ([?]int{0, 1, 32, 33, 100, 200}) {
		testing.expect(t, ntt.is_ok(ntt.poly_multipoint_eval(&c, r[:n], a[:m], q[:n]).status))
		for x, i in q[:n] { testing.expect(t, r[i] == ntt.horner(a[:m], x)) }
	} }
	// P1 itself is another spelling of 0.
	testing.expect_value(t, ntt.poly_inv_checked(&c, q[:4], {P1, 1}).status, ntt.Status.REFUSED_NON_INVERTIBLE)
	_, _, receipt := ntt.poly_divmod_checked(&c, q[:], r[:], a[:9], {P1, 0})
	testing.expect_value(t, receipt.status, ntt.Status.REFUSED_DIV_BY_ZERO)
	_, _, receipt = ntt.poly_divmod_checked(&c, q[:2], r[:], a[:9], b[:3])
	testing.expect_value(t, receipt.status, ntt.Status.REFUSED_INVALID_SIZE)
}

// The largest inputs a context admits must fit its working memory.
@(test)
working_memory_is_enough :: proc(t: ^testing.T) {
	for logn in ([?]uint{7, 8, 11}) {
		c, _ := ntt.ctx_make(logn)
		defer ntt.ctx_destroy(&c)
		n := 1 << logn
		rng := Rng{4}
		a, b, q, r := make([]u64, 2 * n), make([]u64, 2 * n), make([]u64, 2 * n), make([]u64, 2 * n)
		defer { delete(a); delete(b); delete(q); delete(r) }
		for i in 0 ..< 2 * n { a[i], b[i] = next(&rng) | 1, next(&rng) | 1 }
		_, _, d := ntt.poly_divmod_checked(&c, q, r, a[:n + n / 2 - 1], b[:n])
		testing.expect(t, ntt.is_ok(d.status))
		testing.expect(t, ntt.is_ok(ntt.poly_multipoint_eval(&c, r[:n / 2], a[:n / 2], b[:n / 2]).status))
		testing.expect(t, ntt.is_ok(ntt.poly_inv_checked(&c, q[:n], b[:n]).status))
		_, m := ntt.big_mul(&c, r, {false, a[:n / 8]}, {false, b[:n / 8]}, .SPECTRAL)
		testing.expect(t, ntt.is_ok(m.status))
		_, m = ntt.big_mul(&c, r, {false, a[:n / 8 + 1]}, {false, b[:n / 8]}, .SPECTRAL)
		testing.expect_value(t, m.status, ntt.Status.REFUSED_INVALID_SIZE)
		testing.expect(t, c.used == 0 && c.peak <= len(c.scratch))
	}
}

@(test)
big_integers :: proc(t: ^testing.T) {
	c, _ := ntt.ctx_make(13)
	defer ntt.ctx_destroy(&c)
	rng := Rng{5}
	a, b: [600]u64
	x, y: [1200]u64
	for la in ([?]int{0, 1, 2, 7, 33, 511, 512, 600}) { for lb in ([?]int{0, 1, 3, 64, 512}) { for kind in 0 ..< 3 {
		for i in 0 ..< 600 { a[i], b[i] = next(&rng), next(&rng) if kind > 0 else max(u64); if kind == 0 { a[i] = max(u64) } }
		if kind == 2 { for i in la / 2 ..< 600 { a[i] = 0 } } // leading zero words
		p, r1 := ntt.big_mul(&c, x[:], {true, a[:la]}, {false, b[:lb]}, .DIRECT)
		s, r2 := ntt.big_mul(&c, y[:], {true, a[:la]}, {false, b[:lb]}, .SPECTRAL)
		testing.expect(t, ntt.is_ok(r1.status) && ntt.is_ok(r2.status) && r1.result_u64 == r2.result_u64)
		testing.expect(t, len(p.words) == len(s.words) && p.negative == s.negative && p.negative == (len(p.words) > 0))
		for w, i in p.words { testing.expect(t, w == s.words[i]) }
		_, r3 := ntt.big_mul(&c, y[:], {true, a[:la]}, {false, b[:lb]})
		wide := kind < 2 && la >= 512 && lb >= 512
		testing.expect_value(t, r3.status, ntt.Status.OK_EXACT_GOLDILOCKS if wide else ntt.Status.OK_DIRECT_FASTPATH)
	} } }
	_, r := ntt.big_mul(&c, x[:3], {false, a[:2]}, {false, b[:2]})
	testing.expect_value(t, r.status, ntt.Status.REFUSED_INVALID_SIZE)
}

@(test)
correlation_ties_and_hankel_shapes :: proc(t: ^testing.T) {
	c, _ := ntt.ctx_make(8)
	defer ntt.ctx_destroy(&c)
	out: [100]i128
	flat: [16]i64 = 3
	r := ntt.delay_correlation(&c, out[:16], flat[:], flat[:])
	testing.expect(t, r.flags == ntt.FLAG_TIED_PEAK && r.result_u64 == 0 && r.aux_u64 == 144)
	testing.expect(t, r.state_epoch == 1 && ntt.chain_length({r}, ntt.GENESIS_ROOT) == 1)
	negative: [16]i64 = -1
	negative[5] = -9
	r = ntt.delay_correlation(&c, out[:16], negative[:], flat[:])
	testing.expect(t, i64(r.aux_u64) == -72)
	rng := Rng{6}
	h: [199]i64
	x: [100]i64
	for n in ([?]int{1, 2, 3, 16, 17, 100}) {
		for &v in h { v = i64(next(&rng)) }
		for &v in x { v = i64(next(&rng)) >> 20 }
		testing.expect(t, ntt.is_ok(ntt.hankel_matvec(&c, out[:n], h[:2 * n - 1], x[:n]).status))
		for i in 0 ..< n {
			sum: i128 = 0
			for j in 0 ..< n { sum += i128(h[i + j]) * i128(x[j]) }
			testing.expect(t, out[i] == sum)
		}
	}
}

@(test)
swifft_limits :: proc(t: ^testing.T) {
	c, _ := ntt.ctx_make(0)
	defer ntt.ctx_destroy(&c)
	d, e: ntt.Swifft_Digest
	testing.expect_value(t, ntt.swifft_hash(&c, &d, nil).status, ntt.Status.REFUSED_INVALID_SIZE)
	many: [17]u64
	testing.expect_value(t, ntt.swifft_hash(&c, &d, many[:]).status, ntt.Status.REFUSED_INVALID_SIZE)
	blocks: [1][64]u16
	blocks[0][3] = u16(4 * ntt.Q)
	testing.expect_value(t, ntt.swifft_ring(&c, &d, blocks[:]).status, ntt.Status.REFUSED_OVERFLOW)
	blocks[0][3] = u16(4 * ntt.Q - 1) // the same residue as Q - 1
	testing.expect(t, ntt.is_ok(ntt.swifft_ring(&c, &d, blocks[:]).status))
	blocks[0][3] = u16(ntt.Q - 1)
	testing.expect(t, ntt.is_ok(ntt.swifft_ring(&c, &e, blocks[:]).status) && d == e)
	packed := ntt.swifft_pack(d)
	for v, i in d {
		got := u32(0)
		for k in 0 ..< 14 { bit := 14 * i + k; got |= u32(packed[bit >> 3] >> uint(bit & 7) & 1) << uint(k) }
		testing.expect(t, got == u32(v) && v < u16(ntt.Q))
	}
}

// A single 1 at x^s must return the key itself, shifted by s with the sign change of x^64 = -1.
@(test)
swifft_returns_its_keys :: proc(t: ^testing.T) {
	c, _ := ntt.ctx_make(0)
	defer ntt.ctx_destroy(&c)
	rng := Rng{0x5357_4946_4654_3131}
	for b in 0 ..< ntt.SWIFFT_MAX_BLOCKS {
		key: [64]u16
		for &k in key { for k == 0 || u32(k) >= ntt.Q { k = u16(next(&rng) & 0x3FFF) } }
		for s in ([?]int{0, 1, 63}) {
			message: [ntt.SWIFFT_MAX_BLOCKS]u64
			message[b] = 1 << uint(s)
			d: ntt.Swifft_Digest
			_ = ntt.swifft_hash(&c, &d, message[:])
			for v, i in d { testing.expect(t, u32(v) == (u32(key[i - s]) if i >= s else ntt.Q - u32(key[i - s + 64]))) }
		}
	}
}

@(test)
snapshot_round_trip_and_forgery :: proc(t: ^testing.T) {
	c, _ := ntt.ctx_make(4)
	defer ntt.ctx_destroy(&c)
	r, back: [5]ntt.Ntt_Receipt_64
	z: [4]i128
	for &x, i in r { x = ntt.auto_cyclic_conv_signed(&c, z[:], {1, i64(i), 3, 4}, {5, 6, 7, 8}) }
	buf: [cold.HEADER + 5 * 64 + cold.DIGEST]u8
	n := cold.snapshot_write(buf[:], r[:], ntt.GENESIS_ROOT)
	testing.expect_value(t, n, len(buf))
	h, err := cold.snapshot_read(buf[:n], back[:])
	testing.expect(t, err == .None && h.count == 5 && back == r && h.end_root == c.root)
	testing.expect_value(t, cold.snapshot_write(buf[:n - 1], r[:], ntt.GENESIS_ROOT), 0)
	testing.expect_value(t, cold.snapshot_write(buf[:], r[1:], ntt.GENESIS_ROOT), 0)
	for size in 0 ..< n { _, e := cold.snapshot_read(buf[:size], back[:]); testing.expect(t, e != .None) }
	_, err = cold.snapshot_read(buf[:n], back[:4])
	testing.expect_value(t, err, cold.Error.No_Room)
	// Any one byte, the checksum's own bytes included.
	for i in 0 ..< n {
		buf[i] ~= 0x10
		_, e := cold.snapshot_read(buf[:n], back[:])
		testing.expect_value(t, e, cold.Error.Wrong_Checksum)
		buf[i] ~= 0x10
	}
	// Even a rebuilt chain and checksum may not carry a value no receipt can have.
	for at in ([?]int{56, 57, 58, 59, 63}) {
		bad := r[4]
		([^]u8)(&bad)[at] = 200
		bad.origin_root = ntt.receipt_root(bad, r[3].origin_root)
		testing.expect_value(t, cold.snapshot_write(make([]u8, 1024, context.temp_allocator), {r[0], r[1], r[2], r[3], bad}, ntt.GENESIS_ROOT), 0)
		forged := buf
		copy(forged[cold.HEADER + 256:], ([^]u8)(&bad)[:64])
		copy(forged[24:], ([^]u8)(&bad.origin_root)[:8])
		sum := cold.sha256(forged[:n - cold.DIGEST])
		copy(forged[n - cold.DIGEST:], sum[:])
		_, e := cold.snapshot_read(forged[:], back[:])
		testing.expect_value(t, e, cold.Error.Wrong_Field)
	}
	// Someone who recomputes the checksum still has to rebuild the chain.
	for i in 0 ..< n - cold.DIGEST {
		if i >= 12 && i < 16 { continue } // the count is caught by the size
		buf[i] ~= 1
		sum := cold.sha256(buf[:n - cold.DIGEST])
		copy(buf[n - cold.DIGEST:], sum[:])
		_, e := cold.snapshot_read(buf[:n], back[:])
		testing.expectf(t, e != .None && e != .Wrong_Checksum, "byte %d: %v", i, e)
		buf[i] ~= 1
	}
	skipped := r
	skipped[2].state_epoch += 1
	root := skipped[1].origin_root
	for &x in skipped[2:] { x.origin_root = ntt.receipt_root(x, root); root = x.origin_root }
	testing.expect_value(t, ntt.chain_length(skipped[:], ntt.GENESIS_ROOT), 2)
}
