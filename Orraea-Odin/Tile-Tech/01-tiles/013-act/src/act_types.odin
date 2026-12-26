package act

// ============================================================================
// ACT · act-a001 (Tile 02 · The Nonlinear Computational Cell)
// Pure zero-float bare-metal nonlinear arithmetic substrate:
//   - Folded ReLU(x) - r(|x|) for SiLU & GELU (32 B hillclimbed ROMs!)
//   - Multiplier-free FlexPWL signed-shift path (actual add/sub/zero dispatch)
//   - Dense full-width SwiGLU / GeGLU + exact error decomposition
//   - Exact orthogonal product grids + Sobol dual-rail streams
//   - Dip-aware block-RMQ interval propagation + 4-corner product bounds
//   - 0 floats, 0 `do`, 0 bright-eye, 0 new ocellus_abi_v2 slots
//   - Authority: proposed / Qualification: HOLD (ai_only_self_audit)
// ============================================================================

import "core:crypto/sha2"
import "core:math/bits"

ACT_POLICY_ID :: u32(0x4143_0001) // "AC" v1
ACT_MAGIC     :: u32(0x4143_0001)
ACT_FMT_VER   :: u16(1)

Act_Contract :: enum u8 {
	VALUE         = 0, // Completed declared integer kernel result
	BOUND_KERNEL  = 1, // Sound enclosure of implemented integer kernel
	BOUND_REAL    = 2, // Real-function proof (explicitly HOLD until formally verified)
	BOUND_PRODUCT = 3, // Outward-rounded 4-corner gated product enclosure
	BOUND_STREAM  = 4, // Declared stream-encoding enclosure
	DECISION      = 5, // Certified requested predicate / sign decision
}

Act_Kind :: enum u8 {
	RELU = 0,
	SILU = 1,
	GELU = 2,
}

ACT_BELNAP_UNKNOWN   :: u8(0)
ACT_BELNAP_TRUE      :: u8(1)
ACT_BELNAP_FALSE     :: u8(2)
ACT_BELNAP_CONTESTED :: u8(3)

ACT_FLAG_ZERO_FLOAT   :: u8(1 << 0)
ACT_FLAG_ZERO_PRES    :: u8(1 << 1)
ACT_FLAG_DIP_AWARE    :: u8(1 << 2)
ACT_FLAG_BOUND_SOUND  :: u8(1 << 3)
ACT_FLAG_REAL_HOLD    :: u8(1 << 4)

// ---- Frozen Zero-Padding ABI Structs (with full offset #asserts) ----

Act_Interval_16 :: struct #align(16) {
	lo: i64, // 0..8
	hi: i64, // 8..16
}
#assert(size_of(Act_Interval_16) == 16 && align_of(Act_Interval_16) == 16)
#assert(offset_of(Act_Interval_16, lo) == 0)
#assert(offset_of(Act_Interval_16, hi) == 8)

Act_Receipt_64 :: struct #align(64) {
	magic_ver:      u32, // 0..4
	contract:       u8,  // 4
	kind:           u8,  // 5
	belnap:         u8,  // 6
	flags:          u8,  // 7
	n_elems:        u32, // 8..12
	table_bytes:    u32, // 12..16
	meta_bytes:     u32, // 16..20
	max_err_ulp:    u32, // 20..24
	mismatches:     u32, // 24..28
	exact_fallback: u32, // 28..32
	checksum_crc32: u32, // 32..36
	pad_reserved:   u32, // 36..40
	stream_len:     u32, // 40..44
	sat_events:     u32, // 44..48
	elapsed_ns:     u64, // 48..56
	custody_digest: u64, // 56..64
}
#assert(size_of(Act_Receipt_64) == 64 && align_of(Act_Receipt_64) == 64)
#assert(offset_of(Act_Receipt_64, magic_ver) == 0)
#assert(offset_of(Act_Receipt_64, contract) == 4)
#assert(offset_of(Act_Receipt_64, kind) == 5)
#assert(offset_of(Act_Receipt_64, belnap) == 6)
#assert(offset_of(Act_Receipt_64, flags) == 7)
#assert(offset_of(Act_Receipt_64, n_elems) == 8)
#assert(offset_of(Act_Receipt_64, table_bytes) == 12)
#assert(offset_of(Act_Receipt_64, meta_bytes) == 16)
#assert(offset_of(Act_Receipt_64, max_err_ulp) == 20)
#assert(offset_of(Act_Receipt_64, mismatches) == 24)
#assert(offset_of(Act_Receipt_64, exact_fallback) == 28)
#assert(offset_of(Act_Receipt_64, checksum_crc32) == 32)
#assert(offset_of(Act_Receipt_64, pad_reserved) == 36)
#assert(offset_of(Act_Receipt_64, stream_len) == 40)
#assert(offset_of(Act_Receipt_64, sat_events) == 44)
#assert(offset_of(Act_Receipt_64, elapsed_ns) == 48)
#assert(offset_of(Act_Receipt_64, custody_digest) == 56)

Act_Mother_64 :: struct #align(64) {
	policy_id:           u32,    // 0..4
	format_ver:          u16,    // 4..6
	zero_float_locked:   u8,     // 6
	zero_pres_locked:    u8,     // 7
	constitutional_salt: u64,    // 8..16
	i16_min_safe:        u8,     // 16
	bound_real_hold:     u8,     // 17
	fwht_optional_only:  u8,     // 18
	cold_h_integrity:    u8,     // 19
	ocellus_slots_used:  u8,     // 20 (MUST stay 0)
	reserved_align:      [43]u8, // 21..64
}
#assert(size_of(Act_Mother_64) == 64 && align_of(Act_Mother_64) == 64)

act_make_mother :: proc "contextless" () -> Act_Mother_64 {
	return Act_Mother_64{
		policy_id           = ACT_POLICY_ID,
		format_ver          = ACT_FMT_VER,
		zero_float_locked   = 1,
		zero_pres_locked    = 1,
		constitutional_salt = 0x5EED_4143_CA11_2026,
		i16_min_safe        = 1,
		bound_real_hold     = 1,
		fwht_optional_only  = 1,
		cold_h_integrity    = 1,
		ocellus_slots_used  = 0,
	}
}

// ---- Pure-Integer Safety & Rounding Helpers ----

// Safe absolute value of signed i16 (widens BEFORE negating so |-32768| == +32768!)
act_abs_i16_safe :: #force_inline proc "contextless" (x: i16) -> u32 {
	w := i64(x)
	return u32(-w if w < 0 else w)
}

act_round_rshift_sym :: #force_inline proc "contextless" (val: i64, shift: uint) -> i64 {
	if shift == 0 { return val }
	half := i64(1) << (shift - 1)
	if val >= 0 { return (val + half) >> shift }
	return -((-val + half) >> shift)
}

act_round_div_sym :: #force_inline proc "contextless" (num, den: i64) -> i64 {
	if num >= 0 { return (num + (den >> 1)) / den }
	return -((-num + (den >> 1)) / den)
}

act_pop64 :: #force_inline proc "contextless" (x: u64) -> i64 {
	return i64(bits.count_ones(x))
}

act_crc32_bytes :: proc "contextless" (data: []u8) -> u32 {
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

ACT_Rng :: struct { s: u64 }

act_rng_seed :: #force_inline proc "contextless" (seed: u64) -> ACT_Rng {
	return ACT_Rng{s = seed * 0x9E37_79B9_7F4A_7C15 + 0xBF58_476D_1CE4_E5B9}
}

act_rng_u64 :: #force_inline proc "contextless" (r: ^ACT_Rng) -> u64 {
	r.s += 0x9E37_79B9_7F4A_7C15
	z := r.s
	z = (z ~ (z >> 30)) * 0xBF58_476D_1CE4_E5B9
	z = (z ~ (z >> 27)) * 0x94D0_49BB_1331_11EB
	return z ~ (z >> 31)
}

act_sha256_bytes :: proc(data: []u8) -> (out: [32]u8) {
	ctx: sha2.Context_256
	sha2.init_256(&ctx)
	if len(data) > 0 { sha2.update(&ctx, data) }
	sha2.final(&ctx, out[:])
	return out
}

act_hex32 :: proc "contextless" (d: [32]u8) -> (hex: [64]u8) {
	alpha := "0123456789abcdef"
	for i in 0 ..< 32 {
		hex[i * 2]     = alpha[d[i] >> 4]
		hex[i * 2 + 1] = alpha[d[i] & 0xF]
	}
	return hex
}
