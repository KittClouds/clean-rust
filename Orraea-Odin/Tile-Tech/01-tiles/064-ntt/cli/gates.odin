package ntt_cli

import "core:fmt"
import "core:strings"
import ntt "../src"

P1 :: u128(ntt.P1)
P2 :: u128(ntt.P2)

// Reference answers here come from native 128-bit remainders and double loops, never from the library's own reductions.

gate_field :: proc(b: ^strings.Builder) -> bool {
	rng := Rng{0x61}
	reduce_bad, mul_bad, semi_bad := 0, 0, 0
	for _ in 0 ..< 100_000 {
		wide := u128(next(&rng)) << 64 | u128(next(&rng))
		if ntt.p1_reduce(wide) != u64(wide % P1) { reduce_bad += 1 }
		x, y := next(&rng) % ntt.P1, next(&rng) % ntt.P1
		if ntt.p1_mul(x, y) != u64(u128(x) * u128(y) % P1) { mul_bad += 1 }
	}
	for _ in 0 ..< 20_000 { // the 2^32 - 1 words that are not yet reduced
		x, y := ntt.P1 + next(&rng) % 0xFFFF_FFFF, ntt.P1 + next(&rng) % 0xFFFF_FFFF
		if ntt.p1_mul(x, y) != u64(u128(x) * u128(y) % P1) || ntt.p1_canon(x) != x - ntt.P1 { semi_bad += 1 }
	}
	c := must_ctx(8)
	defer ntt.ctx_destroy(&c)
	p2_bad := 0
	for logn in ([5]uint{0, 1, 2, 4, 8}) {
		n := 1 << logn
		x, y: [256]u64
		for i in 0 ..< n { x[i], y[i] = next(&rng) % ntt.P2, next(&rng) % ntt.P2 }
		want: [256]u64
		for i in 0 ..< n { for j in 0 ..< n { k := (i + j) % n; want[k] = u64((u128(want[k]) + u128(x[i]) * u128(y[j]) % P2) % P2) } }
		ntt.cyclic_p2(&c.plan, x[:n], y[:n])
		if x != want { p2_bad += 1 }
	}
	harvey_bad, largest := 0, u32(0)
	for trial in 0 ..< 50 {
		x, y: [64]u16
		for i in 0 ..< 64 { // the first trial is the largest input allowed, everywhere
			x[i] = 49155 if trial == 0 else u16(next(&rng) % 49156)
			y[i] = 49155 if trial == 0 else u16(next(&rng) % 49156)
		}
		want: [64]u64
		for i in 0 ..< 64 { for j in 0 ..< 64 {
			v := u64(x[i]) * u64(y[j]) % 12289
			want[(i + j) % 64] += v if i + j < 64 else 12289 - v
		} }
		largest = max(largest, ntt.negacyclic_q(&c.q, &x, &y, true))
		for i in 0 ..< 64 { if u64(x[i]) != want[i] % 12289 { harvey_bad += 1; break } }
	}
	fmt.sbprintf(b, "    \"G1\": {{\"reduce_trials\": 100000, \"reduce_bad\": %d, \"mul_bad\": %d, \"unreduced_trials\": 20000, \"unreduced_bad\": %d, \"p2_sizes\": 5, \"p2_bad\": %d, \"harvey_trials\": 50, \"harvey_bad\": %d, \"largest_u16\": %d}},\n",
		reduce_bad, mul_bad, semi_bad, p2_bad, harvey_bad, largest)
	return reduce_bad == 0 && mul_bad == 0 && semi_bad == 0 && p2_bad == 0 && harvey_bad == 0 && largest < 49156
}

schoolbook :: proc(z: []i128, x, y: []i64, negacyclic: bool) {
	n := len(x)
	for &v in z { v = 0 }
	for u, i in x { for v, j in y {
		t := i128(u) * i128(v)
		z[(i + j) % n] += -t if negacyclic && i + j >= n else t
	} }
}

gate_core :: proc(b: ^strings.Builder) -> bool {
	c := must_ctx(8)
	defer ntt.ctx_destroy(&c)
	rng := Rng{0x62}
	x, y, small: [256]i64
	z, want: [256]i128
	cyclic_bad, negacyclic_bad := 0, 0
	for n in ([6]int{1, 2, 4, 16, 64, 256}) {
		for shift in ([3]uint{34, 24, 0}) { // small values, then values for two primes, then full 64-bit
			for i in 0 ..< n { x[i], y[i] = i64(next(&rng)) >> shift, i64(next(&rng)) >> (shift + 8) }
			schoolbook(want[:n], x[:n], y[:n], false)
			r := ntt.auto_cyclic_conv_signed(&c, z[:n], x[:n], y[:n])
			if !ntt.is_ok(r.status) && shift != 0 { cyclic_bad += 1 }
			if ntt.is_ok(r.status) { for i in 0 ..< n { if z[i] != want[i] { cyclic_bad += 1 } } }
		}
		for i in 0 ..< n { x[i], y[i] = i64(next(&rng)) >> 40, i64(next(&rng)) >> 40 }
		schoolbook(want[:n], x[:n], y[:n], true)
		if !ntt.is_ok(ntt.negacyclic_conv_signed(&c, small[:n], x[:n], y[:n]).status) { negacyclic_bad += 1 }
		for i in 0 ..< n { if i128(small[i]) != want[i] { negacyclic_bad += 1 } }
	}
	// 32-bit data at 256 points: one prime is not enough.
	crt_bad, wraps: [2]int
	route_ok := true
	for positive in 0 ..< 2 {
		for i in 0 ..< 256 {
			x[i], y[i] = i64(i32(next(&rng))), i64(i32(next(&rng)))
			if positive == 1 { x[i], y[i] = i64(max(i32)) - x[i] & 0xFFFF, i64(max(i32)) - y[i] & 0xFFFF }
		}
		schoolbook(want[:], x[:], y[:], false)
		r := ntt.auto_cyclic_conv_signed(&c, z[:], x[:], y[:])
		route_ok &&= r.status == .OK_EXACT_CRT2
		for i in 0 ..< 256 {
			if z[i] != want[i] { crt_bad[positive] += 1 }
			alone := ntt.p1_to_signed(u64((want[i] % i128(P1) + i128(P1)) % i128(P1)))
			if i128(alone) != want[i] { wraps[positive] += 1 }
		}
	}
	for i in 0 ..< 256 { x[i], y[i] = i64(i % 7), i64(i % 5) - 2 }
	route_ok &&= ntt.auto_cyclic_conv_signed(&c, z[:], x[:], y[:]).status == .OK_EXACT_GOLDILOCKS
	// Real inputs whose bound is exactly HALF_P1P2, then one step more. 13 entries add up to one factor.
	x, y = {}, {}
	for i in 0 ..< 12 { x[i] = max(i64) }
	x[12], y[0] = 5225398670069192365, 1467925596632776704
	r := ntt.auto_cyclic_conv_signed(&c, z[:], x[:], y[:])
	at_limit := u128(r.bound_hi_u64) << 64 | u128(r.bound_lo_u64)
	limit_ok := r.status == .OK_EXACT_CRT2 && at_limit == ntt.HALF_P1P2
	for i in 0 ..< 256 { limit_ok &&= z[i] == i128(x[i]) * i128(y[0]) }
	y[1] = 1
	limit_ok &&= ntt.auto_cyclic_conv_signed(&c, z[:], x[:], y[:]).status == .REFUSED_OVERFLOW
	// The reconstruction itself at the edge of its range.
	half := i128(ntt.HALF_P1P2)
	sharp := ntt.garner_signed(u64(u128(half) % P1), u64(u128(half) % P2)) == half
	low := ntt.HALF_P1P2 + 1 // the residue of -half
	sharp &&= ntt.garner_signed(u64(low % P1), u64(low % P2)) == -half
	wraps_after := ntt.garner_signed(u64((u128(half) + 1) % P1), u64((u128(half) + 1) % P2)) == -half
	fmt.sbprintf(b, "    \"G2\": {{\"cyclic_bad\": %d, \"negacyclic_bad\": %d, \"i32_signed\": {{\"bad\": %d, \"one_prime_wraps\": %d}}, \"i32_positive\": {{\"bad\": %d, \"one_prime_wraps\": %d}}, \"routes_ok\": %v, \"input_limit_ok\": %v, \"exact_at_half\": %v, \"wraps_one_past_half\": %v}},\n",
		cyclic_bad, negacyclic_bad, crt_bad[0], wraps[0], crt_bad[1], wraps[1], route_ok, limit_ok, sharp, wraps_after)
	return cyclic_bad == 0 && negacyclic_bad == 0 && crt_bad == {} && wraps[0] > 0 && wraps[1] == 256 && route_ok && limit_ok && sharp && wraps_after
}

gate_stream :: proc(b: ^strings.Builder) -> bool {
	c := must_ctx(10)
	defer ntt.ctx_destroy(&c)
	rng := Rng{0x63}
	x, y, want: [2048]i64
	for &v in x { v = i64(next(&rng)) >> 44 }
	ok := true
	fmt.sbprint(b, "    \"G3\": {\"fir_samples\": 2048, \"fir\": [")
	for k, row in ([6]int{8, 16, 32, 64, 128, 256}) {
		kernel: [256]i64
		for &v in kernel[:k] { v = i64(next(&rng)) >> 44 }
		for &v, n in want { v = 0; for j in 0 ..= min(k - 1, n) { v += kernel[j] * x[n - j] } }
		bad: [ntt.Fir_Path]int
		status: ntt.Status
		for path in ntt.Fir_Path {
			f, made := ntt.fir_make(&c, kernel[:k], path)
			ok &&= made
			for at := 0; at < 2048; at += 256 { // eight pushes: the history must carry over
				r := ntt.fir_push(&c, &f, y[at:][:256], x[at:][:256])
				if path == .AUTO { status = r.status }
			}
			for v, n in y { if v != want[n] { bad[path] += 1 } }
			ntt.fir_destroy(&f)
		}
		ok &&= bad == {} && status == (.OK_DIRECT_FASTPATH if k <= 64 else .OK_EXACT_GOLDILOCKS)
		fmt.sbprintf(b, "%s{{\"k\": %d, \"auto\": \"%v\", \"auto_bad\": %d, \"direct_bad\": %d, \"transform_bad\": %d}}", ", " if row > 0 else "", k, status, bad[.AUTO], bad[.DIRECT], bad[.SPECTRAL])
	}

	// Delays: exact means the right delay with the full energy of the signal at the peak.
	SIGNALS :: 100
	cyclic, xor, xor_lucky := 0, 0, 0
	xor_everywhere: [64]int
	for _ in 0 ..< SIGNALS {
		s, d, w: [64]i64
		z: [64]i128
		energy: i64 = 0
		for &v in s { v = i64(next(&rng) % 2001) - 1000; energy += v * v }
		for tau in 0 ..< 64 {
			for v, n in s { d[(n + tau) % 64] = v }
			r := ntt.delay_correlation(&c, z[:], d[:], s[:])
			if r.result_u64 == u64(tau) && r.aux_u64 == u64(energy) && r.flags == 0 { cyclic += 1 }
			ntt.xor_correlation(w[:], d[:], s[:])
			best := 0
			for v, t in w { if v > w[best] { best = t } }
			if best == tau { xor_lucky += 1; if w[best] == energy { xor += 1; xor_everywhere[tau] += 1 } }
		}
	}
	ok &&= cyclic == 64 * SIGNALS && xor == 2 * SIGNALS && xor_everywhere[0] == SIGNALS && xor_everywhere[32] == SIGNALS
	hankel_bad := 0
	for n in ([2]int{64, 256}) {
		h: [511]i64
		v: [256]i64
		z: [256]i128
		for &e in h { e = i64(next(&rng)) >> 20 }
		for &e in v { e = i64(next(&rng)) >> 20 }
		if !ntt.is_ok(ntt.hankel_matvec(&c, z[:n], h[:2 * n - 1], v[:n]).status) { hankel_bad += 1 }
		for i in 0 ..< n {
			sum: i128 = 0
			for j in 0 ..< n { sum += i128(h[i + j]) * i128(v[j]) }
			if z[i] != sum { hankel_bad += 1 }
		}
	}
	fmt.sbprintf(b, "], \"signals\": %d, \"delays_each\": 64, \"cyclic_exact\": %d, \"xor_exact\": %d, \"xor_exact_at_0\": %d, \"xor_exact_at_32\": %d, \"xor_right_position_only\": %d, \"hankel_bad\": %d}},\n",
		SIGNALS, cyclic, xor, xor_everywhere[0], xor_everywhere[32], xor_lucky, hankel_bad)
	return ok && hankel_bad == 0
}

gate_poly :: proc(b: ^strings.Builder) -> bool {
	c := must_ctx(9)
	defer ntt.ctx_destroy(&c)
	rng := Rng{0x64}
	f, g, q, r, points, back: [256]u64
	random :: proc(rng: ^Rng, a: []u64) { for &v in a { v = next(rng) % ntt.P1 } }
	edge: [9]bool
	random(&rng, f[:])
	random(&rng, g[:])
	nq, nr, rc := ntt.poly_divmod_checked(&c, q[:], r[:], f[:9], {0, 0})
	edge[0] = rc.status == .REFUSED_DIV_BY_ZERO
	edge[1] = ntt.poly_inv_checked(&c, q[:32], {0, 1, 2}).status == .REFUSED_NON_INVERTIBLE
	nq, nr, rc = ntt.poly_divmod_checked(&c, q[:], r[:], {0, 0, 0}, {5, 1}) // 0 / b
	edge[2] = ntt.is_ok(rc.status) && nq == 1 && nr == 1 && q[0] == 0 && r[0] == 0
	nq, nr, rc = ntt.poly_divmod_checked(&c, q[:], r[:], {7, 8}, {1, 2, 3}) // shorter than the divisor
	edge[3] = ntt.is_ok(rc.status) && nq == 1 && q[0] == 0 && nr == 2 && r[0] == 7 && r[1] == 8
	nq, nr, rc = ntt.poly_divmod_checked(&c, q[:], r[:], {10, 20, 30}, {10}) // constant divisor
	edge[4] = ntt.is_ok(rc.status) && nq == 3 && q[0] == 1 && q[1] == 2 && q[2] == 3 && nr == 1 && r[0] == 0
	nq, nr, rc = ntt.poly_divmod_checked(&c, q[:], r[:], {6, 5, 1, 0, 0}, {2, 1, 0}) // trailing zeros: (x+2)(x+3)
	edge[5] = ntt.is_ok(rc.status) && nq == 2 && q[0] == 3 && q[1] == 1 && nr == 1 && r[0] == 0
	back = {} // an exact multiple, large enough for the transform path
	for i in 0 ..< 65 { for j in 0 ..< 64 { back[i + j] = u64((u128(back[i + j]) + u128(f[i]) * u128(g[j]) % P1) % P1) } }
	nq, nr, rc = ntt.poly_divmod_checked(&c, q[:], r[:], back[:128], g[:64])
	edge[6] = rc.status == .OK_MODULAR_RING && nq == 65 && nr == 1 && r[0] == 0
	for i in 0 ..< nq { edge[6] &&= q[i] == f[i] }
	nq, nr, rc = ntt.poly_divmod_checked(&c, q[:], r[:], f[:40], f[:40]) // by itself
	edge[7] = ntt.is_ok(rc.status) && nq == 1 && q[0] == 1 && nr == 1 && r[0] == 0
	edge[8] = ntt.poly_multipoint_eval(&c, r[:3], nil, {1, 2, 3}).status == .OK_DIRECT_FASTPATH && r[0] == 0 && r[2] == 0

	good := 0
	for _ in 0 ..< 20 {
		random(&rng, f[:128])
		random(&rng, g[:64])
		nq, nr, rc = ntt.poly_divmod_checked(&c, q[:], r[:], f[:128], g[:64])
		back = {}
		for i in 0 ..< nq { for j in 0 ..< 64 { back[i + j] = u64((u128(back[i + j]) + u128(q[i]) * u128(g[j]) % P1) % P1) } }
		for i in 0 ..< nr { back[i] = u64((u128(back[i]) + u128(r[i])) % P1) }
		same := rc.status == .OK_MODULAR_RING && nq == 65 && nr <= 63
		for i in 0 ..< 128 { same &&= back[i] == f[i] }
		if same { good += 1 }
	}
	random(&rng, points[:128])
	evaluated := ntt.poly_multipoint_eval(&c, r[:128], f[:128], points[:128])
	match := 0
	for x, i in points[:128] {
		v: u128 = 0
		for k := 127; k >= 0; k -= 1 { v = (v * u128(x) % P1 + u128(f[k])) % P1 }
		if r[i] == u64(v) { match += 1 }
	}
	edges := 0
	for e in edge { if e { edges += 1 } }
	fmt.sbprintf(b, "    \"G4\": {{\"edge_cases\": %d, \"edge_good\": %d, \"divmod_trials\": 20, \"divmod_good\": %d, \"points\": 128, \"points_good\": %d}},\n", len(edge), edges, good, match)
	return edges == len(edge) && good == 20 && match == 128 && evaluated.status == .OK_MODULAR_RING
}

gate_bigint :: proc(b: ^strings.Builder) -> bool {
	c := must_ctx(13)
	defer ntt.ctx_destroy(&c)
	rng := Rng{0x65}
	x, y: [512]u64
	z, w: [1024]u64
	ok := true
	fmt.sbprint(b, "    \"G5\": [")
	for bits, row in ([4]int{1024, 4096, 16384, 32768}) {
		n := bits / 64
		bad := 0
		status: ntt.Status
		for trial in 0 ..< 9 {
			for i in 0 ..< n { x[i], y[i] = next(&rng), next(&rng) }
			if trial == 0 { for i in 0 ..< n { x[i], y[i] = max(u64), max(u64) } }
			s, t := trial & 1 == 1, trial & 2 == 2
			p, _ := ntt.big_mul(&c, z[:], {s, x[:n]}, {t, y[:n]}, .SPECTRAL)
			q, _ := ntt.big_mul(&c, w[:], {s, x[:n]}, {t, y[:n]}, .DIRECT)
			if z != w || p.negative != (s != t) || p.negative != q.negative { bad += 1 }
			if trial == 0 { // (2^B - 1)^2 = 2^2B - 2^(B+1) + 1
				same := z[0] == 1 && z[n] == max(u64) - 1
				for i in 1 ..< n { same &&= z[i] == 0 && z[n + i] == max(u64) }
				if !same { bad += 1 }
			}
			_, r := ntt.big_mul(&c, z[:], {s, x[:n]}, {t, y[:n]})
			status = r.status
			z = {}
			w = {}
		}
		ok &&= bad == 0 && status == (.OK_EXACT_GOLDILOCKS if bits >= 32768 else .OK_DIRECT_FASTPATH)
		fmt.sbprintf(b, "%s{{\"bits\": %d, \"trials\": 9, \"bad\": %d, \"auto\": \"%v\"}}", ", " if row > 0 else "", bits, bad, status)
	}
	fmt.sbprint(b, "],\n")
	return ok
}

gate_swifft :: proc(b: ^strings.Builder) -> bool {
	c := must_ctx(0)
	defer ntt.ctx_destroy(&c)
	rng := Rng{0x66}
	additive_bad, forgery_bad := 0, 0
	least_changed, same_difference := 64, 0
	for _ in 0 ..< 32 {
		x, y, sum: [4][64]u16
		for i in 0 ..< 4 { for j in 0 ..< 64 {
			x[i][j], y[i][j] = u16(next(&rng) % 12289), u16(next(&rng) % 12289)
			sum[i][j] = x[i][j] + y[i][j]
		} }
		hx, hy, hs: ntt.Swifft_Digest
		_ = ntt.swifft_ring(&c, &hx, x[:])
		_ = ntt.swifft_ring(&c, &hy, y[:])
		_ = ntt.swifft_ring(&c, &hs, sum[:])
		added := ntt.swifft_add(hx, hy)
		for v, i in hs { if v != added[i] { additive_bad += 1 } }

		// The forgery: from the hashes of two messages without a common bit, the hash of a third.
		m, mask, both: [4]u64
		for &v in m { v = next(&rng) }
		for &v, i in mask { v = next(&rng) & ~m[i]; both[i] = m[i] | v }
		_ = ntt.swifft_hash(&c, &hx, m[:])
		_ = ntt.swifft_hash(&c, &hy, mask[:])
		_ = ntt.swifft_hash(&c, &hs, both[:])
		if hs != ntt.swifft_add(hx, hy) { forgery_bad += 1 }
	}
	// One flipped bit, all 256 positions.
	m := [4]u64{next(&rng), next(&rng), next(&rng), next(&rng)}
	base, zero, unit: ntt.Swifft_Digest
	_ = ntt.swifft_hash(&c, &base, m[:])
	for bit in 0 ..< 256 {
		flipped := m
		flipped[bit / 64] ~= 1 << uint(bit % 64)
		alone: [4]u64
		alone[bit / 64] = 1 << uint(bit % 64)
		h: ntt.Swifft_Digest
		_ = ntt.swifft_hash(&c, &h, flipped[:])
		_ = ntt.swifft_hash(&c, &unit, alone[:])
		changed := 0
		for v, i in h { if v != base[i] { changed += 1 } }
		least_changed = min(least_changed, changed)
		// The change does not depend on the message: it is the hash of the single bit.
		if m[bit / 64] >> uint(bit % 64) & 1 == 0 {
			if h == ntt.swifft_add(base, unit) { same_difference += 1 }
		} else if base == ntt.swifft_add(h, unit) { same_difference += 1 }
	}
	_ = ntt.swifft_hash(&c, &zero, []u64{0, 0, 0, 0})
	fmt.sbprintf(b, "    \"G6\": {{\"additive_trials\": 32, \"additive_bad\": %d, \"forgery_trials\": 32, \"forgery_failed\": %d, \"flips\": 256, \"fewest_outputs_changed\": %d, \"flip_effect_predictable\": %d, \"zero_hashes_to_zero\": %v, \"bits_in\": 256, \"bits_out\": 896}},\n",
		additive_bad, forgery_bad, least_changed, same_difference, zero == {})
	return additive_bad == 0 && forgery_bad == 0 && least_changed == 64 && same_difference == 256
}
