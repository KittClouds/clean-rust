package ntt

// Sign and magnitude, least significant word first. Zero is never negative after big_mul.
Big :: struct { negative: bool, words: []u64 }

BIG_NTT_BITS :: 32_768

Big_Path :: enum u8 { AUTO, DIRECT, SPECTRAL }

// Exact product into `out`, which needs len(a) + len(b) words and must not overlap them.
// Below BIG_NTT_BITS (the narrower factor decides) it multiplies word by word; from there on by transform.
big_mul :: proc "contextless" (c: ^Ctx, out: []u64, a, b: Big, path := Big_Path.AUTO) -> (product: Big, r: Ntt_Receipt_64) {
	x, y := trim(a.words), trim(b.words)
	total := len(x) + len(y)
	if len(out) < total { return {}, refuse(c, .BIGINT_MUL, .REFUSED_INVALID_SIZE, total) }
	direct := path == .DIRECT || (path == .AUTO && min(len(x), len(y)) << 6 < BIG_NTT_BITS) || total == 0
	z := out[:total]
	muls, n: int
	bound: u128 = 0
	if direct {
		for &w in z { w = 0 }
		at := 0
		for ; at + 1 < len(x) && len(y) > 0; at += 2 { // two rows in one pass: two carry chains keep the multiplier busy
			first, second := u128(x[at]), u128(x[at + 1])
			row := z[at:][:len(y) + 2]
			above := row[1:][:len(y)]
			held := row[0]
			carry0, carry1: u64
			for v, j in y {
				t1 := second * u128(v) + u128(above[j]) + u128(carry1)
				t0 := first * u128(v) + u128(held) + u128(carry0)
				row[j], carry0 = u64(t0), u64(t0 >> 64)
				held, carry1 = u64(t1), u64(t1 >> 64)
			}
			t := u128(held) + u128(carry0)
			row[len(y)], row[len(y) + 1] = u64(t), carry1 + u64(t >> 64)
		}
		for u, i in x[at:] {
			carry: u64 = 0
			row := z[at + i:][:len(y)]
			for v, j in y {
				t := u128(u) * u128(v) + u128(row[j]) + u128(carry)
				row[j], carry = u64(t), u64(t >> 64)
			}
			if len(y) > 0 { z[at + i + len(y)] = carry }
		}
		muls, n = len(x) * len(y), total
	} else {
		logn := log2_ceil(4 * total)
		if logn > c.plan.logn_max { return {}, refuse(c, .BIGINT_MUL, .REFUSED_INVALID_SIZE, 4 * total) }
		n = 1 << logn
		mark := c.used
		defer c.used = mark
		f, g := take(c, n), take(c, n)
		bound = split16(f, x) * split16(g, y) // at most (2^16 * 2^27)^2 for any plan this library makes
		if bound > u128(P1 - 1) { return {}, refuse(c, .BIGINT_MUL, .REFUSED_OVERFLOW, n, bound) }
		cyclic_p1(&c.plan, f, g)
		carry: u128 = 0
		for &w, i in z {
			w = 0
			for k in 0 ..< 4 {
				carry += u128(f[4 * i + k])
				w |= (u64(carry) & 0xFFFF) << uint(16 * k)
				carry >>= 16
			}
		}
		muls = 3 * butterflies(n, logn) + 2 * n
	}
	product.words = trim(z)
	product.negative = a.negative != b.negative && len(product.words) > 0
	sign := u64(1) if product.negative else 0
	return product, seal(c, {
		mode = .BIGINT_MUL, status = .OK_DIRECT_FASTPATH if direct else .OK_EXACT_GOLDILOCKS, n_len_u32 = u32(n), field_muls_u32 = u32(muls),
		result_u64 = absorb(digest(product.words), sign),
		aux_u64 = absorb(absorb(digest(x), digest(y)), u64(a.negative) | u64(b.negative) << 1),
		bound_lo_u64 = u64(bound), bound_hi_u64 = u64(bound >> 64),
	})
}

@(private)
trim :: proc "contextless" (w: []u64) -> []u64 {
	n := len(w)
	for n > 0 && w[n - 1] == 0 { n -= 1 }
	return w[:n]
}

// 16-bit digits, zero padded. Returns their sum.
@(private)
split16 :: proc "contextless" (f: []u64, x: []u64) -> (sum: u128) {
	for w, i in x {
		d := f[4 * i:][:4]
		for k in 0 ..< 4 { d[k] = w >> uint(16 * k) & 0xFFFF; sum += u128(d[k]) }
	}
	for &v in f[4 * len(x):] { v = 0 }
	return
}
