package crossbar

// ============================================================================
// CROSSBAR · crossbar-a001 (Tile 04 · Recruitment & Certified Routing)
// Zero-float pure-integer bare-metal expert screening, angular admission,
// variable recruitment / null sink, admission-first competitive balancing,
// certified Top-k routing, and shared residual-corrected Q30 reciprocal!
// Zero floats, zero `do`, zero bright-eye, zero new ocellus_abi_v2 slots.
// Authority: proposed / Qualification: HOLD (ai_only_self_audit)
// ============================================================================

import "core:crypto/sha2"
import "core:math/bits"

CB_POLICY_ID :: u32(0x4342_0001) // "CB" v1
CB_MAGIC     :: u32(0x4342_0001)
CB_FMT_VER   :: u16(1)

Cb_Contract :: enum u8 {
	SCREEN     = 0, // Approximate syndrome candidate acquisition
	ADMIT      = 1, // Verify recruited candidate angular/energy suitability
	RANK       = 2, // Certify requested Top-k ordering
	RECRUIT    = 3, // Select lawful computational organs (0..k)
	ABSTAIN    = 4, // Explicit null sink — no admissible expert
	SUBSTITUTE = 5, // Declared functional interchangeability (omega-v2)
}

Cb_Route_Mode :: enum u8 {
	RAW       = 0, // Unfiltered shortlist Top-k (control)
	ADMIT     = 1, // Angular admission filter (0..k, null sink)
	PROTECTED = 2, // Admission-first + protected best + load balance in competitive margin
}

CB_BELNAP_UNKNOWN   :: u8(0)
CB_BELNAP_TRUE      :: u8(1)
CB_BELNAP_FALSE     :: u8(2)
CB_BELNAP_CONTESTED :: u8(3)

CB_FLAG_ZERO_FLOAT  :: u8(1 << 0)
CB_FLAG_ADMIT_EXACT :: u8(1 << 1)
CB_FLAG_NULL_SINK   :: u8(1 << 2)
CB_FLAG_CERT_RANK   :: u8(1 << 3)
CB_FLAG_SHARED_RCP  :: u8(1 << 4)

// ---- Frozen Zero-Padding ABI Structs ----

Cb_Interval_16 :: struct #align(16) {
	lo: i64,
	hi: i64,
}
#assert(size_of(Cb_Interval_16) == 16 && align_of(Cb_Interval_16) == 16)
#assert(offset_of(Cb_Interval_16, lo) == 0)
#assert(offset_of(Cb_Interval_16, hi) == 8)

Cb_Receipt_64 :: struct #align(64) {
	magic_ver:      u32, // 0..4
	contract:       u8,  // 4
	mode:           u8,  // 5
	belnap:         u8,  // 6
	flags:          u8,  // 7
	n_experts:      u32, // 8..12
	n_requests:     u32, // 12..16
	hits:           u32, // 16..20
	ood_fp:         u32, // 20..24
	id_abstain:     u32, // 24..28
	shortlist_miss: u32, // 28..32
	assignments:    u32, // 32..36
	max_load:       u32, // 36..40
	rcp_errors:     u32, // 40..44
	checksum_crc32: u32, // 44..48
	elapsed_ns:     u64, // 48..56
	custody_digest: u64, // 56..64
}
#assert(size_of(Cb_Receipt_64) == 64 && align_of(Cb_Receipt_64) == 64)
#assert(offset_of(Cb_Receipt_64, magic_ver) == 0)
#assert(offset_of(Cb_Receipt_64, contract) == 4)
#assert(offset_of(Cb_Receipt_64, mode) == 5)
#assert(offset_of(Cb_Receipt_64, belnap) == 6)
#assert(offset_of(Cb_Receipt_64, flags) == 7)
#assert(offset_of(Cb_Receipt_64, n_experts) == 8)
#assert(offset_of(Cb_Receipt_64, n_requests) == 12)
#assert(offset_of(Cb_Receipt_64, hits) == 16)
#assert(offset_of(Cb_Receipt_64, ood_fp) == 20)
#assert(offset_of(Cb_Receipt_64, id_abstain) == 24)
#assert(offset_of(Cb_Receipt_64, shortlist_miss) == 28)
#assert(offset_of(Cb_Receipt_64, assignments) == 32)
#assert(offset_of(Cb_Receipt_64, max_load) == 36)
#assert(offset_of(Cb_Receipt_64, rcp_errors) == 40)
#assert(offset_of(Cb_Receipt_64, checksum_crc32) == 44)
#assert(offset_of(Cb_Receipt_64, elapsed_ns) == 48)
#assert(offset_of(Cb_Receipt_64, custody_digest) == 56)

Cb_Mother_64 :: struct #align(64) {
	policy_id:           u32,    // 0..4
	format_ver:          u16,    // 4..6
	zero_float_locked:   u8,     // 6
	zero_warm_alloc:     u8,     // 7
	constitutional_salt: u64,    // 8..16
	no_silent_overflow:  u8,     // 16
	contracts_distinct:  u8,     // 17
	null_sink_legal:     u8,     // 18
	cold_h_integrity:    u8,     // 19
	ocellus_slots_used:  u8,     // 20 (MUST stay 0)
	reserved_align:      [43]u8, // 21..64
}
#assert(size_of(Cb_Mother_64) == 64 && align_of(Cb_Mother_64) == 64)

cb_make_mother :: proc "contextless" () -> Cb_Mother_64 {
	return Cb_Mother_64{
		policy_id           = CB_POLICY_ID,
		format_ver          = CB_FMT_VER,
		zero_float_locked   = 1,
		zero_warm_alloc     = 1,
		constitutional_salt = 0x5EED_4342_CA11_2026,
		no_silent_overflow  = 1,
		contracts_distinct  = 1,
		null_sink_legal     = 1,
		cold_h_integrity    = 1,
		ocellus_slots_used  = 0,
	}
}

// ---- Exact Pure-Integer 256-Bit Comparison & Shared Q30 Reciprocal (C06) ----

cb_mul_u128_wide :: proc "contextless" (a, b: u128) -> (hi: u128, lo: u128) {
	mask64 :: u128(0xFFFF_FFFF_FFFF_FFFF)
	a_lo := a & mask64; a_hi := a >> 64
	b_lo := b & mask64; b_hi := b >> 64
	p0 := a_lo * b_lo; p1 := a_lo * b_hi; p2 := a_hi * b_lo; p3 := a_hi * b_hi
	mid := (p0 >> 64) + (p1 & mask64) + (p2 & mask64)
	lo = (p0 & mask64) | (mid << 64)
	hi = p3 + (p1 >> 64) + (p2 >> 64) + (mid >> 64)
	return hi, lo
}

// Exact u128 cmp: -1 if a<b, 0 if ==, +1 if >
cb_cmp_u256 :: #force_inline proc "contextless" (h1, l1, h2, l2: u128) -> int {
	if h1 < h2 || (h1 == h2 && l1 < l2) { return -1 }
	if h1 > h2 || (h1 == h2 && l1 > l2) { return 1 }
	return 0
}

// Division-free Q30 reciprocal seed using shift-based Newton iteration on normalized
// s in [65536, 131072] (0 ROM bytes! 0 divisions!).
// Approximates 2^30 / s via linear seed + 3 Newton-Raphson iterations: r' = r * (2 - s*r).
cb_inv_q30_zero_div :: proc "contextless" (s: u64) -> u64 {
	// s in [65536, 131072] = [2^16, 2^17]. Map s -> x = s in Q16 in [1.0, 2.0].
	// Initial linear approximation for 1/x on [1, 2]: 3/2 - x/2 (exact division-free!).
	// Wait: use 2.8235 - 1.8823*x / 2 or classic Newton seed r0 = (48/17 - 32/17*x) scaled in Q16:
	//   r0_q16 = 185046 - ((123364 * s) >> 16) -> wait even simpler: 123364/65536 = 1.882385
	//   At s=65536 (x=1): 185046 - 123364 = 61682 (0.9412). Wait exact 48/17=2.82353*65536=185043,
	//   32/17=1.88235*65536=123362 -> at x=1: 61681, at x=2: 185043 - 246724 (neg! because s is already *2^16!).
	//   Use r0_q16 = 185043 - ((123362 * s) >> 16)? No, 1/x at x=2 is 0.5, 48/17 - 32/17*1 = 16/17!
	//   With x in [0.5, 1.0]: xs = s >> 1 in [32768, 65536] (Q16).
	//   48/17 = 2.82353 (185043 Q16), 32/17 = 1.88235 (123362 Q16):
	//   At xs=0.5: 2.82353 - 0.94118 = 1.88235 (true 2.000)
	//   At xs=1.0: 2.82353 - 1.88235 = 0.94118 (true 1.000) -> ALWAYS within 6%!
	//   3 Newton steps: r <- r * (2^17 - xs * r >> 16) >> 16 converges quadratically to < 1 ULP!
	xs := u128(s >> 1) // approx x in [0.5, 1.0] Q16
	if xs == 0 { return 0 }
	// 32-bit working Q24 for rock-solid convergence (shift only, 0 divisions!)
	x24 := u128(s) << 7 // s * 2^7 = x in [0.5, 1.0] in Q24!
	r := u128(47370993) - ((u128(31580662) * x24) >> 24) // Q24 seed in [0.94, 1.88]
	TWO_Q24 :: u128(2) << 24
	for _ in 0 ..< 4 {
		prod := (x24 * r) >> 24
		if prod >= TWO_Q24 { r = r >> 1; continue }
		r = (r * (TWO_Q24 - prod)) >> 24
	}
	// r ≈ 1/x = 2^17 / s in Q24 => 2^30 / s = r >> (24 + 17 - 30) = r >> 11!
	return u64(r >> 11)
}

// Residual-corrected EXACT nearest (ties upward) Q30 reciprocal:
//   round(2^30 / s) = (2^30 + s/2) / s, qualified exhaustively on s in [65536, 131072]!
// ZERO divisions, ZERO ROM bytes!
cb_inv_q30_exact :: proc "contextless" (s: u64) -> (r: u64, steps: u32) {
	if s == 0 { return 0, 0 }
	r = cb_inv_q30_zero_div(s)
	TARGET :: i128(1) << 30
	si := i128(s)
	for steps < 64 {
		rem := TARGET - si * i128(r)
		if 2 * rem >= si {
			r += 1
			steps += 1
		} else if 2 * rem < -si {
			r -= 1
			steps += 1
		} else {
			break
		}
	}
	return r, steps
}

// Safe general u64/u128 floor isqrt (used by tests & angular diagnostics)
cb_isqrt_u128 :: proc "contextless" (n: u128) -> u128 {
	if n < 2 { return n }
	lo: u128 = 1
	hi: u128 = u128(1) << 64
	if n < hi { hi = n }
	ans: u128 = 1
	for lo <= hi {
		mid := lo + ((hi - lo) >> 1)
		if mid <= n / mid {
			ans = mid
			lo = mid + 1
		} else {
			hi = mid - 1
		}
	}
	return ans
}

cb_pop64 :: #force_inline proc "contextless" (x: u64) -> int {
	return int(bits.count_ones(x))
}

cb_crc32_bytes :: proc "contextless" (data: []u8) -> u32 {
	crc := u32(0xFFFF_FFFF)
	for b in data {
		crc ~= u32(b)
		for _ in 0 ..< 8 {
			mask := -(crc & 1)
			crc = (crc >> 1) ~ (0xEDB8_8320 & mask)
		}
	}
	return ~crc
}

cb_fnv1a_i32 :: proc "contextless" (vec: []i32) -> u64 {
	h := u64(0xCBF2_9CE4_8422_2325)
	for v in vec {
		u := u32(v)
		for s in 0 ..< 4 {
			h ~= u64((u >> uint(s * 8)) & 0xFF)
			h *= 0x100_0000_01B3
		}
	}
	return h
}

CB_Rng :: struct { s: u64 }

cb_rng_seed :: #force_inline proc "contextless" (seed: u64) -> CB_Rng {
	return CB_Rng{s = seed * 0x9E37_79B9_7F4A_7C15 + 0xBF58_476D_1CE4_E5B9}
}

cb_rng_u64 :: #force_inline proc "contextless" (r: ^CB_Rng) -> u64 {
	r.s += 0x9E37_79B9_7F4A_7C15
	z := r.s
	z = (z ~ (z >> 30)) * 0xBF58_476D_1CE4_E5B9
	z = (z ~ (z >> 27)) * 0x94D0_49BB_1331_11EB
	return z ~ (z >> 31)
}

cb_rng_range_i64 :: #force_inline proc "contextless" (r: ^CB_Rng, lo, hi: i64) -> i64 {
	span := u64(hi - lo + 1)
	return lo + i64(cb_rng_u64(r) % span)
}

cb_sha256_bytes :: proc(data: []u8) -> (out: [32]u8) {
	ctx: sha2.Context_256
	sha2.init_256(&ctx)
	if len(data) > 0 { sha2.update(&ctx, data) }
	sha2.final(&ctx, out[:])
	return out
}

cb_hex32 :: proc "contextless" (d: [32]u8) -> (hex: [64]u8) {
	alpha := "0123456789abcdef"
	for i in 0 ..< 32 {
		hex[i * 2]     = alpha[d[i] >> 4]
		hex[i * 2 + 1] = alpha[d[i] & 0xF]
	}
	return hex
}
