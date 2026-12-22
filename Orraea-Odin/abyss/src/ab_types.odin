package abyss

import "core:crypto/sha2"

// ── Project ÆON · ABYSS-a001 (`The Primordial Dark`) — Canonical Zero-Float ABI ──
// Zero f16/f32/f64 tokens anywhere in Orraea-Odin/abyss/.
// Zero specialist bright-Eye imports. Zero edits to any of the 27 frozen predecessor roots.

AB_POLICY_ID :: u32(0xAE05_0001)
AB_HOLDOUT_LOCK_SHA256 :: "4fcbb8d202580bacafebbbfd149b1abb7ffb3abdfb07f9efe01ef58a36335892"

// 32-byte container-format discovery record (Abyss-0/1)
Format_Discovery_32 :: struct #align(32) {
	stride_k:      u8,  // 1=Flat/INT8/Rand, 2=BF16/FP16, 4=FP32
	hi_lane:       u8,  // exponent/high byte lane index (0=BE, 1=LE16, 3=LE32)
	biased_bits:   u8,  // count of high-bias bits (|2*ones - N| > N/3)
	format_class:  u8,  // 0=Flat/INT8/Rand, 1=FP16, 2=BF16, 3=FP32
	asym2:         u16, // max(e2) - min(e2) in permille
	asym4:         u16, // max(e4) - min(e4) in permille
	sub_ediff:     u16, // max(|e4[0]-e4[2]|, |e4[1]-e4[3]|) curing 256-bin Poisson trap!
	flags:         u16, // bit 0: big-endian, bit 1: verified_against_container_trap
	bytes_scanned: u32,
	digest_64:     u64,
	reserved:      u64,
}
#assert(size_of(Format_Discovery_32) == 32 && align_of(Format_Discovery_32) == 32)

// 32-byte [The Natural Philosopher] falsifiable conjecture Q = (I, T, P, F)
Conjecture_Q_32 :: struct #align(32) {
	instrument_id: u8, // 1=I1_MargExp, 2=I2_RowL1, 3=I3_PathE_k, 4=I4_HomogM, 5=I5_SignRay
	transform_id:  u8, // 0=P, 1=D+, 2=S, 3=Shear
	predicted_inv: u8, // 1=invariant, 0=broken
	observed_inv:  u8, // 1=invariant, 0=broken
	w6_survived:   u8, // 1=W6 passed, 0=W6 failed
	verdict:       u8, // 0=Pending, 1=Corroborated, 2=Falsified, 3=OverInvariant_Caught
	flags:         u16,
	dist_i4:       u64,
	dist_i3:       u64,
	dist_i5:       u64,
}
#assert(size_of(Conjecture_Q_32) == 32 && align_of(Conjecture_Q_32) == 32)

// 16-byte anonymized GEMATRIA cross-architecture conjecture (ZERO weights, ZERO names!)
Lightning_Conjecture_16 :: struct #align(16) {
	kind:               u8,  // 1 = coupled bilinear factorization B(Tu, Sv) = B(u, v)
	tau_ulp:            u8,  // max relative error in 1/64 units (0=exact pow2, 2=continuous non-pow2)
	require_both_moved: u8,  // 1 = rejects vacuous untouched distractors
	require_non_degen:  u8,  // 1 = rejects non-zero annihilators (||M1||_1 == 0)
	w3_ratio_min:       u8,  // 8 => d_w3 >= 8 * d_w2 + 1
	flags:              u8,
	probe_cost_cap:     u16, // max probes allowed for transfer child
	lineage_tag:        u64,
}
#assert(size_of(Lightning_Conjecture_16) == 16 && align_of(Lightning_Conjecture_16) == 16)

Abyss_Core_State :: struct #align(64) {
	policy_id:  u32,
	format:     Format_Discovery_32,
	conjecture: Lightning_Conjecture_16,
	q_ledger:   [16]Conjecture_Q_32, // 512 B
	q_cnt:      u32,
	billed_ops: u64,
}
#assert(size_of(Abyss_Core_State) <= 32768)

// Canonical zero-float PRNG (SplitMix64)
AB_Rng :: struct { state: u64 }
ab_rng_init :: #force_inline proc "contextless" (seed: u64) -> AB_Rng { return AB_Rng{state = seed ~ 0x9e37_79b9_7f4a_7c15} }
ab_rng_next :: #force_inline proc "contextless" (r: ^AB_Rng) -> u64 {
	r.state += 0x9e37_79b9_7f4a_7c15
	z := r.state
	z = (z ~ (z >> 30)) * 0xbf58_476d_1ce4_e5b9
	z = (z ~ (z >> 27)) * 0x94d0_49bb_1331_11eb
	return z ~ (z >> 31)
}
ab_rng_range :: #force_inline proc "contextless" (r: ^AB_Rng, n: int) -> int { return int(ab_rng_next(r) % u64(n)) }

// ── Pure-Integer BF16 Bit Operations (Zero Floats!) ──
BF16_Decoded :: struct {
	sign: u8,  // 0 or 1
	exp:  u16, // 0..255 (biased 127); 0 means canonical zero
	sig:  u16, // 0 or 128..255 (with implicit leading 1)
}

// Canonicalizes -0.0 (0x8000) and subnormals to (0, 0, 0) cleanly!
bf16_canon :: #force_inline proc "contextless" (b: u16) -> u16 {
	return 0 if ((b & 0x7FFF) == 0) else b
}

bf16_decode :: #force_inline proc "contextless" (raw: u16) -> BF16_Decoded {
	b := bf16_canon(raw)
	e := (b >> 7) & 0xFF
	if e == 0 do return BF16_Decoded{0, 0, 0}
	return BF16_Decoded{
		sign = u8(b >> 15),
		exp  = e,
		sig  = 128 + (b & 0x7F),
	}
}

bf16_encode :: #force_inline proc "contextless" (sign: u8, exp: int, sig: int) -> u16 {
	if sig <= 0 || exp <= 0 do return 0
	e := exp; m := sig
	for m >= 256 { m = (m + 1) >> 1; e += 1 }
	for m < 128 && e > 1 { m <<= 1; e -= 1 }
	if e <= 0 || e >= 255 do return 0
	return (u16(sign & 1) << 15) | (u16(e & 0xFF) << 7) | u16(m & 0x7F)
}

bf16_neg :: #force_inline proc "contextless" (raw: u16) -> u16 {
	b := bf16_canon(raw)
	return 0 if b == 0 else (b ~ 0x8000)
}

bf16_scale_pow2 :: #force_inline proc "contextless" (raw: u16, delta_e: int) -> u16 {
	d := bf16_decode(raw)
	if d.exp == 0 do return 0
	ne := int(d.exp) + delta_e
	if ne <= 0 || ne >= 255 do return 0
	return (u16(d.sign) << 15) | (u16(ne) << 7) | (d.sig - 128)
}

// Continuous rational scaling (e.g. num/den = 3/2, 2/3, 5/4, 4/5, etc.) with round-to-nearest!
bf16_mul_rat :: proc "contextless" (raw: u16, num, den: u64) -> u16 {
	d := bf16_decode(raw)
	if d.exp == 0 || num == 0 || den == 0 do return 0
	// Scale significand up by 2^12 before integer division to preserve full rounding precision!
	p := ((u64(d.sig) * num) << 12)
	q := (p + (den >> 1)) / den
	e := int(d.exp) - 12
	for q >= 256 { q = (q + 1) >> 1; e += 1 }
	for q < 128 && e > 1 { q <<= 1; e -= 1 }
	if e <= 0 || e >= 255 do return 0
	return (u16(d.sign) << 15) | (u16(e) << 7) | u16(q - 128)
}

// Monotonic order-preserving BF16 sort key (cures negative-sign inversion of raw u16!)
bf16_order_key :: #force_inline proc "contextless" (raw: u16) -> u16 {
	b := bf16_canon(raw)
	return (~b) if (b & 0x8000) != 0 else (b ~ 0x8000)
}

// Pure-integer BF16 addition (used for dyadic/general Shear A=[[1,1],[0,1]] & Hadamard blocks!)
bf16_add :: proc "contextless" (a_raw, b_raw: u16) -> u16 {
	a := bf16_decode(a_raw); b := bf16_decode(b_raw)
	if a.exp == 0 do return bf16_canon(b_raw)
	if b.exp == 0 do return bf16_canon(a_raw)
	// Align exponents in i64 with 12 guard bits
	sa := i64(a.sig) << 12; if a.sign != 0 do sa = -sa
	sb := i64(b.sig) << 12; if b.sign != 0 do sb = -sb
	ea := int(a.exp); eb := int(b.exp)
	e: int
	sum: i64
	if ea >= eb {
		sh := ea - eb
		if sh > 24 { sb = 0 } else { sb >>= uint(sh) }
		e = ea; sum = sa + sb
	} else {
		sh := eb - ea
		if sh > 24 { sa = 0 } else { sa >>= uint(sh) }
		e = eb; sum = sa + sb
	}
	if sum == 0 do return 0
	sgn: u8 = 0
	if sum < 0 { sgn = 1; sum = -sum }
	e -= 12
	for sum >= 256 { sum = (sum + 1) >> 1; e += 1 }
	for sum < 128 && e > 1 { sum <<= 1; e -= 1 }
	if e <= 0 || e >= 255 do return 0
	return (u16(sgn) << 15) | (u16(e) << 7) | u16(sum - 128)
}

// Exact Q16 conversion for W6 forward passes (1.0 = 65536, zero floats!)
bf16_to_q16 :: #force_inline proc "contextless" (raw: u16) -> i64 {
	d := bf16_decode(raw)
	if d.exp == 0 do return 0
	sh := int(d.exp) - 118 // 1.0 (e=127, sig=128): 128 << 9 = 65536
	v: i64
	if sh >= 0 {
		if sh > 40 { v = i64(d.sig) << 40 } else { v = i64(d.sig) << uint(sh) }
	} else {
		rsh := -sh
		if rsh >= 16 { v = 0 } else { v = i64(d.sig) >> uint(rsh) }
	}
	return -v if d.sign != 0 else v
}

// Create a BF16 from signed integer mantissa * 2^exp_pow2 (e.g. val=3, pow2=-2 => 0.75)
bf16_from_int_pow2 :: proc "contextless" (val: i64, pow2: int) -> u16 {
	if val == 0 do return 0
	sgn: u8 = 0; v := val
	if v < 0 { sgn = 1; v = -v }
	e := 127 + 7 + pow2
	for v >= 256 { v = (v + 1) >> 1; e += 1 }
	for v < 128 && e > 1 { v <<= 1; e -= 1 }
	if e <= 0 || e >= 255 do return 0
	return (u16(sgn) << 15) | (u16(e) << 7) | u16(v - 128)
}

// Dynamic i128 contribution of product (a * b) shifted by common ref_shift = max(e1+e2) - 40
bf16_prod_i128 :: #force_inline proc "contextless" (a_raw, b_raw: u16, ref_shift: int) -> i128 {
	a := bf16_decode(a_raw); b := bf16_decode(b_raw)
	if a.exp == 0 || b.exp == 0 do return 0
	sh := int(a.exp) + int(b.exp) - ref_shift
	mag := i128(a.sig) * i128(b.sig)
	if sh >= 0 {
		if sh > 96 do sh = 96
		mag <<= uint(sh)
	} else {
		rsh := -sh
		if rsh >= 120 do return 0
		mag >>= uint(rsh)
	}
	return -mag if ((a.sign ~ b.sign) != 0) else mag
}

ab_iabs128 :: #force_inline proc "contextless" (x: i128) -> i128 { return -x if x < 0 else x }
ab_iabs64  :: #force_inline proc "contextless" (x: i64) -> i64 { return -x if x < 0 else x }

ab_sha256_bytes :: proc(data: []u8) -> (out: [32]u8) {
	ctx: sha2.Context_256
	sha2.init_256(&ctx)
	if len(data) > 0 do sha2.update(&ctx, data)
	sha2.final(&ctx, out[:])
	return out
}

ab_hex32 :: proc "contextless" (d: [32]u8) -> (hex: [64]u8) {
	alpha := "0123456789abcdef"
	for i in 0..<32 { hex[i*2] = alpha[d[i]>>4]; hex[i*2+1] = alpha[d[i]&0xF] }
	return hex
}

ab_put_u32 :: #force_inline proc "contextless" (dst: []u8, off: int, v: u32) {
	dst[off] = u8(v); dst[off+1] = u8(v>>8); dst[off+2] = u8(v>>16); dst[off+3] = u8(v>>24)
}
ab_put_u64 :: #force_inline proc "contextless" (dst: []u8, off: int, v: u64) {
	for i in 0..<8 do dst[off+i] = u8(v >> uint(i*8))
}
ab_get_u32 :: #force_inline proc "contextless" (src: []u8, off: int) -> u32 {
	return u32(src[off]) | (u32(src[off+1])<<8) | (u32(src[off+2])<<16) | (u32(src[off+3])<<24)
}
ab_get_u64 :: #force_inline proc "contextless" (src: []u8, off: int) -> u64 {
	v: u64 = 0; for i in 0..<8 do v |= u64(src[off+i]) << uint(i*8); return v
}
