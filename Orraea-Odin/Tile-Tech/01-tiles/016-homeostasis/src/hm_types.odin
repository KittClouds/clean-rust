package homeostasis

// ============================================================================
// HOMEOSTASIS · homeostasis-a001 (Tile 05 · Regulation & Normalization)
// Zero-float pure-integer bare-metal inverse-square-root, deferred-scale RMSNorm,
// spatial homeostasis, distinct THRESHOLD / QUOTA / ADAPTIVE modes, temporal
// oscillation rescue, role-dependent activity corridors & Cold-H continuation!
// Zero floats, zero `do`, zero bright-eye, zero new ocellus_abi_v2 slots.
// Authority: proposed / Qualification: HOLD (ai_only_self_audit)
// ============================================================================

import "core:crypto/sha2"
import "core:math/bits"

HM_POLICY_ID :: u32(0x484D_0001) // "HM" v1
HM_MAGIC     :: u32(0x484D_0001)
HM_FMT_VER   :: u16(1)

Hm_Mode :: enum u8 {
	THRESHOLD = 0, // Event-driven threshold firing semantics
	QUOTA     = 1, // Exact instantaneous Top-k activity budget
	ADAPTIVE  = 2, // Temporal regulation over time (no forced instantaneous count)
}

HM_BELNAP_UNKNOWN   :: u8(0)
HM_BELNAP_TRUE      :: u8(1)
HM_BELNAP_FALSE     :: u8(2)
HM_BELNAP_CONTESTED :: u8(3)

HM_FLAG_ZERO_FLOAT :: u8(1 << 0)
HM_FLAG_DEFERRED   :: u8(1 << 1)
HM_FLAG_MODE_LOCK  :: u8(1 << 2)
HM_FLAG_STATE_KEPT :: u8(1 << 3)

Hm_Corridor_16 :: struct #align(16) {
	rho_lo_bp: u32, // 0..4 (0..10000)
	rho_hi_bp: u32, // 4..8
	role_id:   u16, // 8..10 (0=general, 1=rare, 2=sentinel, 3=carrier, 4=highfreq)
	locked:    u16, // 10..12
	flags:     u32, // 12..16
}
#assert(size_of(Hm_Corridor_16) == 16 && align_of(Hm_Corridor_16) == 16)

Hm_Receipt_64 :: struct #align(64) {
	magic_ver:        u32, // 0..4
	mode:             u8,  // 4
	belnap:           u8,  // 5
	flags:            u8,  // 6
	tie_policy:       u8,  // 7
	lanes:            u32, // 8..12
	quota_k:          u32, // 12..16
	tiny_orig_ulp:    u32, // 16..20
	tiny_rescued_ulp: u32, // 20..24
	global_healthy:   u32, // 24..28
	dual_healthy:     u32, // 28..32
	quota_distinct:   u32, // 32..36
	eq_tie_dead:      u32, // 36..40
	rom_bytes:        u32, // 40..44
	checksum_crc32:   u32, // 44..48
	elapsed_ns:       u64, // 48..56
	custody_digest:   u64, // 56..64
}
#assert(size_of(Hm_Receipt_64) == 64 && align_of(Hm_Receipt_64) == 64)

Hm_Mother_64 :: struct #align(64) {
	policy_id:           u32,    // 0..4
	format_ver:          u16,    // 4..6
	zero_float_locked:   u8,     // 6
	zero_warm_alloc:     u8,     // 7
	constitutional_salt: u64,    // 8..16
	no_silent_overflow:  u8,     // 16
	modes_distinct:      u8,     // 17
	deferred_norm_ok:    u8,     // 18
	cold_h_integrity:    u8,     // 19
	ocellus_slots_used:  u8,     // 20 (MUST stay 0)
	reserved_align:      [43]u8, // 21..64
}
#assert(size_of(Hm_Mother_64) == 64 && align_of(Hm_Mother_64) == 64)

hm_make_mother :: proc "contextless" () -> Hm_Mother_64 {
	return Hm_Mother_64{
		policy_id           = HM_POLICY_ID,
		format_ver          = HM_FMT_VER,
		zero_float_locked   = 1,
		zero_warm_alloc     = 1,
		constitutional_salt = 0x5EED_484D_CA11_2026,
		no_silent_overflow  = 1,
		modes_distinct      = 1,
		deferred_norm_ok    = 1,
		cold_h_integrity    = 1,
		ocellus_slots_used  = 0,
	}
}

// ---- Exact Pure-Integer Math Helpers ----

hm_isqrt_u128 :: proc "contextless" (n: u128) -> u128 {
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

// Exact nearest-rounding division (ties upward) for signed i128 numerator, positive u128 den
hm_round_div_i128_u128 :: #force_inline proc "contextless" (num: i128, den: u128) -> i128 {
	if den == 0 { return 0 }
	neg := num < 0
	an := u128(-num) if neg else u128(num)
	q := (an + (den >> 1)) / den
	return -i128(q) if neg else i128(q)
}

hm_pop64 :: #force_inline proc "contextless" (x: u64) -> int {
	return int(bits.count_ones(x))
}

hm_crc32_bytes :: proc "contextless" (data: []u8) -> u32 {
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

HM_Rng :: struct { s: u64 }
hm_rng_seed :: #force_inline proc "contextless" (seed: u64) -> HM_Rng {
	return HM_Rng{s = seed * 0x9E37_79B9_7F4A_7C15 + 0xBF58_476D_1CE4_E5B9}
}
hm_rng_u64 :: #force_inline proc "contextless" (r: ^HM_Rng) -> u64 {
	r.s += 0x9E37_79B9_7F4A_7C15
	z := r.s
	z = (z ~ (z >> 30)) * 0xBF58_476D_1CE4_E5B9
	z = (z ~ (z >> 27)) * 0x94D0_49BB_1331_11EB
	return z ~ (z >> 31)
}
hm_rng_range_i64 :: #force_inline proc "contextless" (r: ^HM_Rng, lo, hi: i64) -> i64 {
	span := u64(hi - lo + 1)
	return lo + i64(hm_rng_u64(r) % span)
}

hm_sha256_bytes :: proc(data: []u8) -> (out: [32]u8) {
	ctx: sha2.Context_256
	sha2.init_256(&ctx)
	if len(data) > 0 { sha2.update(&ctx, data) }
	sha2.final(&ctx, out[:])
	return out
}

hm_hex32 :: proc "contextless" (d: [32]u8) -> (hex: [64]u8) {
	alpha := "0123456789abcdef"
	for i in 0 ..< 32 {
		hex[i * 2]     = alpha[d[i] >> 4]
		hex[i * 2 + 1] = alpha[d[i] & 0xF]
	}
	return hex
}
