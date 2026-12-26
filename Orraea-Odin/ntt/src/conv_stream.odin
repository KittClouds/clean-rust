package ntt

import "core:math/bits"

// ---- causal filter over a stream: y[n] = sum of h[j] x[n - j] ----

FIR_DIRECT_MAX :: 64

Fir_Path :: enum u8 { AUTO, DIRECT, SPECTRAL }

Fir :: struct {
	hop:      int, // samples per block: the kernel length rounded up to a power of two
	direct:   bool,
	l1:       u128,
	reversed: []i64, // kernel, last tap first
	history:  []i64, // the last `hop` samples
	spectrum: []u64, // transformed kernel, 2 * hop
}

fir_make :: proc(c: ^Ctx, kernel: []i64, path := Fir_Path.AUTO, allocator := context.allocator) -> (f: Fir, ok: bool) {
	logn := log2_ceil(len(kernel))
	if len(kernel) == 0 || logn + 1 > c.plan.logn_max { return {}, false }
	f.hop = 1 << logn
	f.direct = path == .DIRECT || (path == .AUTO && len(kernel) <= FIR_DIRECT_MAX)
	f.l1 = l1_norm(kernel)
	words, err := make([]u64, 3 * f.hop + len(kernel), allocator)
	if err != nil { return {}, false }
	f.spectrum = words[:2 * f.hop]
	f.history = ([^]i64)(raw_data(words[2 * f.hop:]))[:f.hop]
	f.reversed = ([^]i64)(raw_data(words[3 * f.hop:]))[:len(kernel)]
	for v, j in kernel { f.reversed[len(kernel) - 1 - j] = v }
	load_signed(f.spectrum, kernel, P1)
	dif_p1(&c.plan, f.spectrum)
	return f, true
}

fir_destroy :: proc(f: ^Fir, allocator := context.allocator) {
	delete(([^]u64)(raw_data(f.spectrum))[:3 * f.hop + len(f.reversed)], allocator)
	f^ = {}
}

// x and y hold the same whole number of blocks and do not overlap. A refused push leaves the stream where it was.
fir_push :: proc "contextless" (c: ^Ctx, f: ^Fir, y, x: []i64) -> Ntt_Receipt_64 {
	if len(x) == 0 || len(x) != len(y) || len(x) & (f.hop - 1) != 0 { return refuse(c, .OVERLAP_SAVE, .REFUSED_INVALID_SIZE, len(x)) }
	bound, fits := bound_mul(l1_norm(f.history) + l1_norm(x), f.l1)
	if !fits || bound > u128(HALF_P1) { return refuse(c, .OVERLAP_SAVE, .REFUSED_OVERFLOW, len(x), bound) }
	mark := c.used
	defer c.used = mark
	muls := 0
	if f.direct {
		window := as_signed(take(c, 2 * f.hop))
		k := len(f.reversed)
		for start := 0; start < len(x); start += f.hop {
			copy(window[:f.hop], f.history)
			copy(window[f.hop:], x[start:][:f.hop])
			for n in 0 ..< f.hop {
				sum: i64 = 0
				recent := window[f.hop + n + 1 - k:][:k]
				for h, j in f.reversed { sum += h * recent[j] }
				y[start + n] = sum
			}
			copy(f.history, x[start:][:f.hop])
		}
		muls = len(x) * k
	} else {
		a := take(c, 2 * f.hop)
		for start := 0; start < len(x); start += f.hop {
			for v, i in f.history { a[i] = from_i64(v, P1) }
			for v, i in x[start:][:f.hop] { a[f.hop + i] = from_i64(v, P1) }
			dif_p1(&c.plan, a)
			pointwise_p1(&c.plan, a, f.spectrum)
			// The first half wraps around; the second half is the stream.
			for &v, i in y[start:][:f.hop] { v = p1_to_signed(a[f.hop + i]) }
			copy(f.history, x[start:][:f.hop])
			muls += 2 * butterflies(2 * f.hop, uint(bits.count_trailing_zeros(2 * f.hop))) + 4 * f.hop
		}
	}
	return seal(c, {
		mode = .OVERLAP_SAVE, status = .OK_DIRECT_FASTPATH if f.direct else .OK_EXACT_GOLDILOCKS,
		n_len_u32 = u32(len(x) if f.direct else 2 * f.hop), field_muls_u32 = u32(muls),
		result_u64 = digest(as_words(y)), aux_u64 = digest(as_words(x)), bound_lo_u64 = u64(bound),
	})
}

@(private)
as_signed :: proc "contextless" (s: []u64) -> []i64 { return ([^]i64)(raw_data(s))[:len(s)] }

// ---- delay between two signals ----

// out[t] = sum of x[n] y[n + t], cyclic. result = the delay with the largest value, the smallest one on a tie.
delay_correlation :: proc "contextless" (c: ^Ctx, out: []i128, y, x: []i64) -> Ntt_Receipt_64 {
	n := len(x)
	if !size_ok(c, n) || len(y) != n || len(out) != n { return refuse(c, .CORRELATION, .REFUSED_INVALID_SIZE, n) }
	mark := c.used
	defer c.used = mark
	reversed := as_signed(take(c, n))
	for v, i in x { reversed[(n - i) & (n - 1)] = v }
	epoch, root := c.epoch, c.root
	r := conv_signed(c, out, y, reversed, uint(bits.count_trailing_zeros(n)), 0, .CORRELATION)
	if !is_ok(r.status) { return r }
	best, tied := 0, false
	for v, t in out { if v > out[best] { best, tied = t, false } else if t != best && v == out[best] { tied = true } }
	r.result_u64, r.aux_u64 = u64(best), u64(out[best])
	r.flags = FLAG_TIED_PEAK if tied else 0
	c.epoch, c.root = epoch, root // reseal the one receipt with the delay in it
	return seal(c, r)
}

// The baseline: the same idea with a Walsh-Hadamard transform finds shifts by XOR, not by addition.
xor_correlation :: proc "contextless" (out, y, x: []i64) {
	n := len(x)
	copy(out, y)
	walsh(out)
	// W(W(x) W(y)) needs W(x) too; computed one value at a time to need no memory.
	for &v, k in out {
		sum: i64 = 0
		for a, i in x { sum += -a if bits.count_ones(u64(i & k)) & 1 == 1 else a }
		v *= sum
	}
	walsh(out)
	shift := uint(bits.count_trailing_zeros(n))
	for &v in out { v >>= shift }
}

@(private)
walsh :: proc "contextless" (a: []i64) {
	for half := 1; half < len(a); half <<= 1 {
		for start := 0; start < len(a); start += 2 * half {
			for j in start ..< start + half { a[j], a[j + half] = a[j] + a[j + half], a[j] - a[j + half] }
		}
	}
}

// ---- Hankel matrix times vector: out[i] = sum of h[i + j] x[j], h of length 2n - 1 ----

hankel_matvec :: proc "contextless" (c: ^Ctx, out: []i128, h, x: []i64) -> Ntt_Receipt_64 {
	n := len(x)
	if n == 0 || len(out) != n || len(h) != 2 * n - 1 { return refuse(c, .HANKEL, .REFUSED_INVALID_SIZE, n) }
	// Length 2n - 1 is enough: what wraps around lands below the rows that are read.
	logn := log2_ceil(2 * n - 1)
	if logn > c.plan.logn_max { return refuse(c, .HANKEL, .REFUSED_INVALID_SIZE, n) }
	mark := c.used
	defer c.used = mark
	reversed := as_signed(take(c, n))
	for v, j in x { reversed[n - 1 - j] = v }
	return conv_signed(c, out, h, reversed, logn, n - 1, .HANKEL)
}

// ---- SWIFFT over Z_12289[x]/(x^64 + 1) ----

SWIFFT_BLOCKS :: 4 // 256 bits in, 896 bits out: this size does not compress
SWIFFT_MAX_BLOCKS :: 16 // 1,024 bits in, 896 bits out
SWIFFT_DIGEST_BYTES :: 112

Swifft_Digest :: [64]u16

q_plan_init :: proc "contextless" (q: ^Q_Plan) {
	q_tables(q)
	state := u64(0x5357_4946_4654_3131)
	for &key in q.key_mont {
		for &k in key { // nonzero, so that flipping any one input bit moves every output
			for k == 0 || u32(k) >= Q {
				state += 0x9E37_79B9_7F4A_7C15
				k = u16(mix64(state) & 0x3FFF)
			}
		}
		_ = negacyclic_forward_q(q, &key, false)
		for &k in key { k = u16(q_mont_red(u32(k) * R2_Q16)) }
	}
}

// Blocks of coefficients below 4Q: the linear map itself.
swifft_ring :: proc "contextless" (c: ^Ctx, out: ^Swifft_Digest, blocks: [][64]u16) -> Ntt_Receipt_64 {
	if len(blocks) == 0 || len(blocks) > SWIFFT_MAX_BLOCKS { return refuse(c, .SWIFFT_12289, .REFUSED_INVALID_SIZE, len(blocks)) }
	aux := u64(len(blocks))
	sum: Swifft_Digest
	for block, i in blocks {
		a := block
		for v in a { if u32(v) >= 4 * Q { return refuse(c, .SWIFFT_12289, .REFUSED_OVERFLOW, 64) } }
		words := transmute([16]u64)a
		aux = absorb(aux, digest(words[:]))
		_ = negacyclic_forward_q(&c.q, &a, false)
		key := &c.q.key_mont[i]
		for &s, k in sum {
			t := u32(s) + q_mont_red(u32(a[k]) * u32(key[k]))
			s = u16(t - Q if t >= Q else t)
		}
	}
	_ = negacyclic_inverse_q(&c.q, &sum, false)
	q_finish(&sum)
	out^ = sum
	words := transmute([16]u64)sum
	return seal(c, {
		mode = .SWIFFT_12289, status = .OK_MODULAR_RING, n_len_u32 = 64,
		field_muls_u32 = u32((len(blocks) + 1) * 192 + len(blocks) * 64 + 64),
		result_u64 = digest(words[:]), aux_u64 = aux,
	})
}

// Bit i of word b is the coefficient of x^i in block b.
// Linear, so H(X | Y) = H(X) + H(Y) when X and Y share no bits: anyone can forge sums. Not a MAC, not a random oracle.
swifft_hash :: proc "contextless" (c: ^Ctx, out: ^Swifft_Digest, message: []u64) -> Ntt_Receipt_64 {
	blocks: [SWIFFT_MAX_BLOCKS][64]u16
	if len(message) > SWIFFT_MAX_BLOCKS { return refuse(c, .SWIFFT_12289, .REFUSED_INVALID_SIZE, len(message)) }
	for w, b in message { for &v, i in blocks[b] { v = u16(w >> uint(i) & 1) } }
	return swifft_ring(c, out, blocks[:len(message)])
}

swifft_add :: proc "contextless" (a, b: Swifft_Digest) -> (s: Swifft_Digest) {
	for &v, i in s { v = a[i] + b[i]; if v >= u16(Q) { v -= u16(Q) } }
	return
}

// 14 bits per coefficient, low bits first.
swifft_pack :: proc "contextless" (d: Swifft_Digest) -> (bytes: [SWIFFT_DIGEST_BYTES]u8) {
	held, count, at := u32(0), uint(0), 0
	for v in d {
		held |= u32(v) << count
		for count += 14; count >= 8; count -= 8 {
			bytes[at] = u8(held)
			held >>= 8
			at += 1
		}
	}
	return
}
