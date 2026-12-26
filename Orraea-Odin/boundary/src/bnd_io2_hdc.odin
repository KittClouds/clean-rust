package boundary

// ============================================================================
// IO2 · HYPERDIMENSIONAL COMPOSITION & PHANTOM-CORRELATION RESCUE (B04–B06)
// Includes compact pure-Odin FIPS-202 Keccak-f[1600] SHAKE-256 (domain
// "IO2-tie-v1") so canonical BUNDLE_SET matches Tess's Pass II spec verbatim!
// Separates BUNDLE_SET (permutation-invariant multiset, preserves multiplicity)
// from BUNDLE_SEQUENCE (position-bound). Retains rotated-XOR ONLY as ordered
// control (reproduces 100/100 permutation failures!).
// ============================================================================

import "core:math/bits"

// ---- Compact FIPS-202 SHAKE-256 (zero-float, zero-dep!) ----
@(private)
KECCAK_RC := [24]u64{
	0x0000000000000001, 0x0000000000008082, 0x800000000000808a, 0x8000000080008000,
	0x000000000000808b, 0x0000000080000001, 0x8000000080008081, 0x8000000000008009,
	0x000000000000008a, 0x0000000000000088, 0x0000000080008009, 0x000000008000000a,
	0x000000008000808b, 0x800000000000008b, 0x8000000000008089, 0x8000000000008003,
	0x8000000000008002, 0x8000000000000080, 0x000000000000800a, 0x800000008000000a,
	0x8000000080008081, 0x8000000000008080, 0x0000000080000001, 0x8000000080008008,
}
@(private)
KECCAK_ROT := [25]uint{
	0, 1, 62, 28, 27, 36, 44, 6, 55, 20, 3, 10, 43, 25, 39, 41, 45, 15, 21, 8, 18, 2, 61, 56, 14,
}
@(private)
KECCAK_PIL := [25]int{
	0, 10, 20, 5, 15, 16, 1, 11, 21, 6, 7, 17, 2, 12, 22, 23, 8, 18, 3, 13, 14, 24, 9, 19, 4,
}

@(private)
keccak_f1600 :: proc "contextless" (st: ^[25]u64) {
	c: [5]u64; b: [25]u64
	for rnd in 0 ..< 24 {
		for x in 0 ..< 5 { c[x] = st[x] ~ st[x + 5] ~ st[x + 10] ~ st[x + 15] ~ st[x + 20] }
		for x in 0 ..< 5 {
			d := c[(x + 4) % 5] ~ bits.rotate_left64(c[(x + 1) % 5], 1)
			for y in 0 ..< 5 { st[x + y * 5] ~= d }
		}
		for i in 0 ..< 25 { b[KECCAK_PIL[i]] = bits.rotate_left64(st[i], int(KECCAK_ROT[i])) }
		for y in 0 ..< 5 {
			o := y * 5
			for x in 0 ..< 5 { st[o + x] = b[o + x] ~ ((~b[o + (x + 1) % 5]) & b[o + (x + 2) % 5]) }
		}
		st[0] ~= KECCAK_RC[rnd]
	}
}

bnd_shake256_128 :: proc "contextless" (msg: []u8) -> (out: [128]u8) {
	RATE :: 136
	st: [25]u64
	block: [RATE]u8
	pos := 0
	for b in msg {
		block[pos] = b; pos += 1
		if pos == RATE {
			for i in 0 ..< RATE / 8 {
				w: u64 = 0
				for k in 0 ..< 8 { w |= u64(block[i * 8 + k]) << uint(k * 8) }
				st[i] ~= w
			}
			keccak_f1600(&st)
			pos = 0
		}
	}
	for i in pos ..< RATE { block[i] = 0 }
	block[pos] ~= 0x1F
	block[RATE - 1] ~= 0x80
	for i in 0 ..< RATE / 8 {
		w: u64 = 0
		for k in 0 ..< 8 { w |= u64(block[i * 8 + k]) << uint(k * 8) }
		st[i] ~= w
	}
	keccak_f1600(&st)
	// 128 B < RATE (136 B), single squeeze!
	for i in 0 ..< 16 {
		w := st[i]
		for k in 0 ..< 8 { out[i * 8 + k] = u8(w >> uint(k * 8)) }
	}
	return out
}

// ---- Core B04 Operations ----

bnd_bind :: #force_inline proc "contextless" (a, b: Bnd_Vec) -> Bnd_Vec { return bnd_vec_xor(a, b) }
bnd_unbind :: #force_inline proc "contextless" (bound, key: Bnd_Vec) -> Bnd_Vec { return bnd_vec_xor(bound, key) }

bnd_permute :: proc "contextless" (v: Bnd_Vec, shift: int) -> (out: Bnd_Vec) {
	s := shift & 1023
	if s == 0 { return v }
	wshift := s >> 6
	bshift := uint(s & 63)
	for i in 0 ..< BND_WORDS {
		lo := v[i]
		dst := (i + wshift) & 15
		if bshift == 0 {
			out[dst] |= lo
		} else {
			out[dst] |= lo << bshift
			out[(dst + 1) & 15] |= lo >> (64 - bshift)
		}
	}
	return out
}

bnd_inv_permute :: #force_inline proc "contextless" (v: Bnd_Vec, shift: int) -> Bnd_Vec {
	return bnd_permute(v, (-shift) & 1023)
}

@(private)
bnd_majority_with_tie :: proc "contextless" (xs: []Bnd_Vec, tie: Bnd_Vec) -> (out: Bnd_Vec) {
	n := len(xs)
	if n == 0 { return out }
	for w in 0 ..< BND_WORDS {
		tw := tie[w]
		ow: u64 = 0
		for b in 0 ..< 64 {
			cnt := 0
			for i in 0 ..< n {
				cnt += int((xs[i][w] >> uint(b)) & 1)
			}
			c2 := cnt * 2
			if c2 > n || (c2 == n && ((tw >> uint(b)) & 1) != 0) {
				ow |= u64(1) << uint(b)
			}
		}
		out[w] = ow
	}
	return out
}

// Negative control 1: static tie mask (reproduces E[<A,B>] = D * tau_M^2!)
bnd_bundle_static_tie :: proc "contextless" (xs: []Bnd_Vec, static_tie: Bnd_Vec) -> Bnd_Vec {
	return bnd_majority_with_tie(xs, static_tie)
}

// Negative control 2 / ordered-only: rotated-XOR (fails permutation invariance 100/100!)
bnd_bundle_rotxor :: proc "contextless" (xs: []Bnd_Vec) -> Bnd_Vec {
	tie: Bnd_Vec
	for i in 0 ..< len(xs) {
		tie = bnd_vec_xor(tie, bnd_permute(xs[i], i))
	}
	return bnd_majority_with_tie(xs, tie)
}

@(private)
bnd_vec_lt :: proc "contextless" (a, b: Bnd_Vec) -> bool {
	// Little-endian integer comparison (matches sorted(xs) in Python!)
	for i := BND_WORDS - 1; i >= 0; i -= 1 {
		if a[i] != b[i] { return a[i] < b[i] }
	}
	return false
}

// Canonical permutation-invariant multiset bundler (sorts copy + SHAKE-256 "IO2-tie-v1")
bnd_bundle_set_canonical :: proc(xs: []Bnd_Vec) -> Bnd_Vec {
	n := len(xs)
	if n == 0 { return Bnd_Vec{} }
	sorted := make([]Bnd_Vec, n)
	defer delete(sorted)
	copy(sorted, xs)
	// Insertion sort (tiny M) — deterministic, stable
	for i in 1 ..< n {
		key := sorted[i]
		j := i - 1
		for j >= 0 && bnd_vec_lt(key, sorted[j]) {
			sorted[j + 1] = sorted[j]
			j -= 1
		}
		sorted[j + 1] = key
	}
	DOMAIN :: "IO2-tie-v1"
	buf := make([]u8, len(DOMAIN) + n * 128)
	defer delete(buf)
	copy(buf[:len(DOMAIN)], DOMAIN)
	for i in 0 ..< n {
		by := bnd_vec_to_bytes(sorted[i])
		copy(buf[len(DOMAIN) + i * 128 : len(DOMAIN) + (i + 1) * 128], by[:])
	}
	tie_b := bnd_shake256_128(buf)
	tie := bnd_bytes_to_vec(tie_b[:])
	return bnd_majority_with_tie(xs, tie)
}

// Fast native permutation-invariant multiset alternative:
// Commutative additive (mod 2^64) per-word mixing — DOES NOT cancel duplicates!
// (Duplicates add 2*h(v), strictly distinguishing multiplicity unlike XOR!)
bnd_bundle_set_fast_comm :: proc "contextless" (xs: []Bnd_Vec) -> Bnd_Vec {
	sum0: u64 = 0
	sum1: u64 = 0x9E37_79B9_7F4A_7C15
	for v in xs {
		h0: u64 = 0x517C_C1B7_2722_0A95
		h1: u64 = 0xBF58_476D_1CE4_E5B9
		for w in v {
			h0 = (h0 ~ w) * 0x9E37_79B9_7F4A_7C15
			h0 = bits.rotate_left64(h0, 17)
			h1 = (h1 ~ w) * 0x94D0_49BB_1331_11EB
			h1 = bits.rotate_left64(h1, 29)
		}
		// Commutative integer addition (multiplicity-preserving!) + count mixed in
		sum0 += h0 ~ (h0 >> 32)
		sum1 += h1 ~ (h1 >> 31)
	}
	cnt := u64(len(xs))
	r := bnd_rng_seed(sum0 ~ (sum1 << 1) ~ (cnt * 0xD1B5_4A32_D192_ED03))
	tie := bnd_rng_vec(&r)
	return bnd_majority_with_tie(xs, tie)
}

// BUNDLE_SEQUENCE: position-bound ordered bundling (perm(v_i, i+1) + canonical tie)
bnd_bundle_sequence :: proc(xs: []Bnd_Vec) -> Bnd_Vec {
	n := len(xs)
	if n == 0 { return Bnd_Vec{} }
	shifted := make([]Bnd_Vec, n)
	defer delete(shifted)
	for i in 0 ..< n {
		shifted[i] = bnd_permute(xs[i], i + 1)
	}
	return bnd_bundle_set_canonical(shifted)
}

// Positional retrieval probe: un-permute by slot (pos+1) and pick max-dot member in codebook
bnd_retrieve_position :: proc "contextless" (bundle: Bnd_Vec, pos: int, codebook: []Bnd_Vec) -> (best_idx: int, best_dot: i32, runner_up: i32) {
	probe := bnd_inv_permute(bundle, pos + 1)
	best_idx = 0
	best_dot = -BND_DIM - 1
	runner_up = -BND_DIM - 1
	for i in 0 ..< len(codebook) {
		d := bnd_dot_binary(probe, codebook[i])
		if d > best_dot {
			runner_up = best_dot
			best_dot = d
			best_idx = i
		} else if d > runner_up {
			runner_up = d
		}
	}
	return
}
