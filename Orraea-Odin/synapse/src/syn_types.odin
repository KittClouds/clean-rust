package synapse

// ============================================================================
// SYNAPSE · synapse-a001 (Tile 01 · The Arithmetic Cell)
// Pure zero-float bare-metal exact integer arithmetic substrate:
//   - 4 distinct computational contracts: EXACT, RANK, FIRE, BOUND
//   - 3 representations: DUAL_BITPLANE, BITCOS_SPARSE (b=2-z), PACKED_TRIT (1.60 bpw)
//   - Proven accumulator width derivation (never sampled!)
//   - Zero floats, zero `do`, zero bright-eye, zero new ocellus_abi_v2 slots
//   - Authority: proposed / Qualification: HOLD (ai_only_self_audit)
// ============================================================================

import "core:crypto/sha2"
import "core:math/bits"

SYN_POLICY_ID :: u32(0x5359_0001) // "SY" v1
SYN_MAGIC     :: u32(0x5359_0001)
SYN_FMT_VER   :: u16(1)

Synapse_Contract :: enum u8 {
	EXACT = 0, // Complete exact integer MAC over declared operands
	RANK  = 1, // Exact ordered Top-k under declared tie semantics
	FIRE  = 2, // Exact threshold decision (y_i > theta)
	BOUND = 3, // Sound certified interval [lo, hi] enclosing exact result
}

Synapse_Repr :: enum u8 {
	DUAL_BITPLANE = 0, // 2 bits/weight (wp, wn; wp & wn == 0)
	BITCOS_SPARSE = 1, // 1-bit nz mask + compact sign bits (ideal 2 - z bpw)
	PACKED_TRIT   = 2, // 5 trits/byte base-3 (ideal 1.60 bpw; valid byte < 243)
}

SYN_BELNAP_UNKNOWN   :: u8(0)
SYN_BELNAP_TRUE      :: u8(1)
SYN_BELNAP_FALSE     :: u8(2)
SYN_BELNAP_CONTESTED :: u8(3)

// Flags
SYN_FLAG_ZERO_FLOAT   :: u8(1 << 0)
SYN_FLAG_BOUND_SOUND  :: u8(1 << 1)
SYN_FLAG_ACTIVE_MASK  :: u8(1 << 2)
SYN_FLAG_SCALED_DOM   :: u8(1 << 3)
SYN_FLAG_FALLBACK_HIT :: u8(1 << 4)

// ---- Frozen Zero-Padding ABI Structs (with full offset #asserts) ----

Synapse_Interval_16 :: struct #align(16) {
	lo: i64, // 0..8
	hi: i64, // 8..16
}
#assert(size_of(Synapse_Interval_16) == 16 && align_of(Synapse_Interval_16) == 16)
#assert(offset_of(Synapse_Interval_16, lo) == 0)
#assert(offset_of(Synapse_Interval_16, hi) == 8)

Synapse_Receipt_64 :: struct #align(64) {
	magic_ver:      u32, // 0..4
	contract:       u8,  // 4
	repr:           u8,  // 5
	belnap:         u8,  // 6
	flags:          u8,  // 7
	rows:           u32, // 8..12
	cols:           u32, // 12..16
	k_top:          u16, // 16..18
	planes_total:   u8,  // 18
	bit_width:      u8,  // 19
	planes_done:    u32, // 20..24
	rows_pruned:    u32, // 24..28
	decided_exact:  u32, // 28..32
	exact_fallback: u32, // 32..36
	payload_bytes:  u32, // 36..40
	metadata_bytes: u32, // 40..44
	checksum_crc32: u32, // 44..48
	elapsed_ns:     u64, // 48..56
	custody_digest: u64, // 56..64
}
#assert(size_of(Synapse_Receipt_64) == 64 && align_of(Synapse_Receipt_64) == 64)
#assert(offset_of(Synapse_Receipt_64, magic_ver) == 0)
#assert(offset_of(Synapse_Receipt_64, contract) == 4)
#assert(offset_of(Synapse_Receipt_64, repr) == 5)
#assert(offset_of(Synapse_Receipt_64, belnap) == 6)
#assert(offset_of(Synapse_Receipt_64, flags) == 7)
#assert(offset_of(Synapse_Receipt_64, rows) == 8)
#assert(offset_of(Synapse_Receipt_64, cols) == 12)
#assert(offset_of(Synapse_Receipt_64, k_top) == 16)
#assert(offset_of(Synapse_Receipt_64, planes_total) == 18)
#assert(offset_of(Synapse_Receipt_64, bit_width) == 19)
#assert(offset_of(Synapse_Receipt_64, planes_done) == 20)
#assert(offset_of(Synapse_Receipt_64, rows_pruned) == 24)
#assert(offset_of(Synapse_Receipt_64, decided_exact) == 28)
#assert(offset_of(Synapse_Receipt_64, exact_fallback) == 32)
#assert(offset_of(Synapse_Receipt_64, payload_bytes) == 36)
#assert(offset_of(Synapse_Receipt_64, metadata_bytes) == 40)
#assert(offset_of(Synapse_Receipt_64, checksum_crc32) == 44)
#assert(offset_of(Synapse_Receipt_64, elapsed_ns) == 48)
#assert(offset_of(Synapse_Receipt_64, custody_digest) == 56)

Synapse_Mother_64 :: struct #align(64) {
	policy_id:           u32,    // 0..4
	format_ver:          u16,    // 4..6
	zero_float_locked:   u8,     // 6
	zero_warm_alloc:     u8,     // 7
	constitutional_salt: u64,    // 8..16
	no_silent_overflow:  u8,     // 16
	fwht_optional_only:  u8,     // 17
	contracts_distinct:  u8,     // 18
	cold_h_integrity:    u8,     // 19
	ocellus_slots_used:  u8,     // 20 (MUST stay 0)
	reserved_align:      [43]u8, // 21..64
}
#assert(size_of(Synapse_Mother_64) == 64 && align_of(Synapse_Mother_64) == 64)

syn_make_mother :: proc "contextless" () -> Synapse_Mother_64 {
	return Synapse_Mother_64{
		policy_id           = SYN_POLICY_ID,
		format_ver          = SYN_FMT_VER,
		zero_float_locked   = 1,
		zero_warm_alloc     = 1,
		constitutional_salt = 0x5EED_5359_CA11_2026,
		no_silent_overflow  = 1,
		fwht_optional_only  = 1,
		contracts_distinct  = 1,
		cold_h_integrity    = 1,
		ocellus_slots_used  = 0,
	}
}

// ---- Proven Mathematical Accumulator Bound Derivation (S03) ----
// For ternary w in {-1, 0, +1} and signed B-bit two's-complement x in [-2^(B-1), 2^(B-1)-1]:
//   |y| <= K * 2^(B-1)
// With n_planes extra planes (each capped <= max weight) + |bias| + |max_scale|:
//   |y_scaled| <= (n_planes * K * 2^(B-1)) * |max_scale| + |bias|
syn_derive_bound :: proc "contextless" (K: u64, bit_w: u8, n_planes: u8, max_abs_scale: u64, max_abs_bias: u64) -> (raw_bound: u128, scaled_bound: u128, need_bits: u32) {
	if bit_w == 0 || bit_w > 62 { return 0, 0, 128 }
	x_max := u128(1) << uint(bit_w - 1)
	raw_bound = u128(K) * x_max * u128(max(u8(1), n_planes))
	ms := u128(max(u64(1), max_abs_scale))
	scaled_bound = raw_bound * ms + u128(max_abs_bias)
	// Signed integer needs 1 sign bit strictly above magnitude
	tmp := scaled_bound
	b: u32 = 1
	for tmp > 0 {
		tmp >>= 1
		b += 1
	}
	if b <= 32 { return raw_bound, scaled_bound, 32 }
	if b <= 64 { return raw_bound, scaled_bound, 64 }
	return raw_bound, scaled_bound, 128
}

// Safe chunk width: max elements accumulated in signed i32 without overflow
syn_safe_i32_chunk :: proc "contextless" (bit_w: u8) -> int {
	if bit_w == 0 || bit_w >= 31 { return 1 }
	x_max := i64(1) << uint(bit_w - 1)
	return int(i64(0x7FFF_FFFF) / x_max)
}

// ---- Exact Pure-Integer Rounding & Math Helpers ----

syn_round_div_sym :: #force_inline proc "contextless" (num, den: i64) -> i64 {
	if num >= 0 {
		return (num + (den >> 1)) / den
	}
	return -((-num + (den >> 1)) / den)
}

syn_round_rshift_sym :: #force_inline proc "contextless" (val: i64, shift: uint) -> i64 {
	if shift == 0 { return val }
	half := i64(1) << (shift - 1)
	if val >= 0 {
		return (val + half) >> shift
	}
	return -((-val + half) >> shift)
}

syn_pop64 :: #force_inline proc "contextless" (x: u64) -> i64 {
	return i64(bits.count_ones(x))
}

syn_crc32_bytes :: proc "contextless" (data: []u8) -> u32 {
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

// ---- Deterministic SplitMix64 ----

SYN_Rng :: struct {
	s: u64,
}

syn_rng_seed :: #force_inline proc "contextless" (seed: u64) -> SYN_Rng {
	return SYN_Rng{s = seed * 0x9E37_79B9_7F4A_7C15 + 0xBF58_476D_1CE4_E5B9}
}

syn_rng_u64 :: #force_inline proc "contextless" (r: ^SYN_Rng) -> u64 {
	r.s += 0x9E37_79B9_7F4A_7C15
	z := r.s
	z = (z ~ (z >> 30)) * 0xBF58_476D_1CE4_E5B9
	z = (z ~ (z >> 27)) * 0x94D0_49BB_1331_11EB
	return z ~ (z >> 31)
}

syn_sha256_bytes :: proc(data: []u8) -> (out: [32]u8) {
	ctx: sha2.Context_256
	sha2.init_256(&ctx)
	if len(data) > 0 { sha2.update(&ctx, data) }
	sha2.final(&ctx, out[:])
	return out
}

syn_hex32 :: proc "contextless" (d: [32]u8) -> (hex: [64]u8) {
	alpha := "0123456789abcdef"
	for i in 0 ..< 32 {
		hex[i * 2]     = alpha[d[i] >> 4]
		hex[i * 2 + 1] = alpha[d[i] & 0xF]
	}
	return hex
}
