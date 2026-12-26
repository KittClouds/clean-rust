package chronocyte

// ============================================================================
// CHRONOCYTE · chronocyte-a001 (Tile 3.5 · The Programmable Temporal Cell)
// Zero-float, multiplier-free & divider-free 64-lane bit-sliced temporal organ!
//   - Three distinct state profiles: COMPACT (168 B), CONSERVED (328 B),
//     CONSERVED-TRAP (408 B) — exact zero-padding #asserts!
//   - Zero floats, zero `do`, zero bright-eye, zero new ocellus_abi_v2 slots
//   - Authority: proposed / Qualification: HOLD (ai_only_self_audit)
// ============================================================================

import "core:crypto/sha2"
import "core:math/bits"

CHR_POLICY_ID :: u32(0x4348_0001) // "CH" v1
CHR_MAGIC     :: u32(0x4348_0001)
CHR_FMT_VER   :: u16(1)

CHR_K      :: 10 // Signed state bit-planes (symmetric [-511, +511])
CHR_RES_K  :: 10 // Conserved residual unsigned bit-planes (Q = 1024, midpoint = 512)
CHR_MASK64 :: u64(0xFFFF_FFFF_FFFF_FFFF)

Chr_Profile :: enum u8 {
	COMPACT        = 0, // 168 B payload
	CONSERVED      = 1, // 328 B payload
	CONSERVED_TRAP = 2, // 408 B payload
}

Chr_Adder_Kind :: enum u8 {
	RCA         = 0, // Ripple-carry (47 ops / depth 19 at K=10)
	BRENT_KUNG  = 1, // Brent-Kung parallel prefix (62 ops / depth 10 at K=10)
	KOGGE_STONE = 2, // Kogge-Stone parallel prefix (95 ops / depth 10 at K=10)
}

CHR_BELNAP_UNKNOWN   :: u8(0)
CHR_BELNAP_TRUE      :: u8(1)
CHR_BELNAP_FALSE     :: u8(2)
CHR_BELNAP_CONTESTED :: u8(3)

CHR_FLAG_ZERO_FLOAT  :: u8(1 << 0)
CHR_FLAG_MUL_FREE    :: u8(1 << 1)
CHR_FLAG_CONSERVED   :: u8(1 << 2)
CHR_FLAG_REVERSIBLE  :: u8(1 << 3)
CHR_FLAG_CLOCK_LOCK  :: u8(1 << 4)

// ---- Exact Inherited State Profiles (C09) ----

Chr_Compact_168 :: struct {
	re:     [CHR_K]u64, // 80 B
	im:     [CHR_K]u64, // 80 B
	x_prev: u64,        // 8 B
}
#assert(size_of(Chr_Compact_168) == 168)

Chr_Conserved_328 :: struct {
	re:     [CHR_K]u64,     // 80 B
	im:     [CHR_K]u64,     // 80 B
	res_re: [CHR_RES_K]u64, // 80 B
	res_im: [CHR_RES_K]u64, // 80 B
	x_prev: u64,            // 8 B
}
#assert(size_of(Chr_Conserved_328) == 328)

Chr_Conserved_Trap_408 :: struct {
	re:     [CHR_K]u64,     // 80 B
	im:     [CHR_K]u64,     // 80 B
	res_re: [CHR_RES_K]u64, // 80 B
	res_im: [CHR_RES_K]u64, // 80 B
	u_prev: [CHR_K]u64,     // 80 B
	x_prev: u64,            // 8 B
}
#assert(size_of(Chr_Conserved_Trap_408) == 408)

// Explicit 4-clock metadata struct (C03: external, eligible, committed, rejected!)
Chr_Clock_32 :: struct #align(16) {
	external_t:  u64, // 0..8
	eligible_t:  u64, // 8..16
	committed_t: u64, // 16..24
	rejected_t:  u64, // 24..32
}
#assert(size_of(Chr_Clock_32) == 32 && align_of(Chr_Clock_32) == 16)

Chr_Receipt_64 :: struct #align(64) {
	magic_ver:        u32, // 0..4
	profile:          u8,  // 4
	adder_kind:       u8,  // 5
	belnap:           u8,  // 6
	flags:            u8,  // 7
	lanes:            u16, // 8..10
	state_width:      u8,  // 10
	res_width:        u8,  // 11
	payload_bytes:    u32, // 12..16
	decay_mismatches: u32, // 16..20
	lift_rt_errs:     u32, // 20..24
	lift_ovf_caught:  u32, // 24..28
	auto_mismatches:  u32, // 28..32
	cross_events:     u32, // 32..36
	robdd_ok_200:     u32, // 36..40
	committed_t:      u32, // 40..44
	checksum_crc32:   u32, // 44..48
	elapsed_ns:       u64, // 48..56
	custody_digest:   u64, // 56..64
}
#assert(size_of(Chr_Receipt_64) == 64 && align_of(Chr_Receipt_64) == 64)

Chr_Mother_64 :: struct #align(64) {
	policy_id:           u32,    // 0..4
	format_ver:          u16,    // 4..6
	zero_float_locked:   u8,     // 6
	mul_div_free_core:   u8,     // 7
	constitutional_salt: u64,    // 8..16
	conserved_2s_locked: u8,     // 16
	reversible_atomic:   u8,     // 17
	committed_clk_lock:  u8,     // 18
	cold_h_integrity:    u8,     // 19
	ocellus_slots_used:  u8,     // 20 (MUST stay 0)
	reserved_align:      [43]u8, // 21..64
}
#assert(size_of(Chr_Mother_64) == 64 && align_of(Chr_Mother_64) == 64)

chr_make_mother :: proc "contextless" () -> Chr_Mother_64 {
	return Chr_Mother_64{
		policy_id           = CHR_POLICY_ID,
		format_ver          = CHR_FMT_VER,
		zero_float_locked   = 1,
		mul_div_free_core   = 1,
		constitutional_salt = 0x5EED_4348_CA11_2026,
		conserved_2s_locked = 1,
		reversible_atomic   = 1,
		committed_clk_lock  = 1,
		cold_h_integrity    = 1,
		ocellus_slots_used  = 0,
	}
}

// ---- Encoding / Decoding & Utility Helpers (Outside Hot Bit-Sliced Core) ----

chr_encode_lanes :: proc "contextless" (vals: [64]i32, out: []u64) {
	w := len(out)
	for b in 0 ..< w { out[b] = 0 }
	mask := (u32(1) << uint(w)) - 1
	for lane in 0 ..< 64 {
		u := u32(vals[lane]) & mask
		bt := u64(1) << uint(lane)
		for b in 0 ..< w {
			if ((u >> uint(b)) & 1) != 0 { out[b] |= bt }
		}
	}
}

chr_decode_signed :: proc "contextless" (planes: []u64) -> (out: [64]i32) {
	w := len(planes)
	sign_bit := i32(1) << uint(w - 1)
	full := i32(1) << uint(w)
	for lane in 0 ..< 64 {
		v: i32 = 0
		for b in 0 ..< w {
			if ((planes[b] >> uint(lane)) & 1) != 0 { v |= i32(1) << uint(b) }
		}
		if (v & sign_bit) != 0 { v -= full }
		out[lane] = v
	}
	return out
}

chr_decode_unsigned :: proc "contextless" (planes: []u64) -> (out: [64]i32) {
	w := len(planes)
	for lane in 0 ..< 64 {
		v: i32 = 0
		for b in 0 ..< w {
			if ((planes[b] >> uint(lane)) & 1) != 0 { v |= i32(1) << uint(b) }
		}
		out[lane] = v
	}
	return out
}

chr_pop64 :: #force_inline proc "contextless" (x: u64) -> int {
	return int(bits.count_ones(x))
}

chr_crc32_bytes :: proc "contextless" (data: []u8) -> u32 {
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

CHR_Rng :: struct { s: u64 }
chr_rng_seed :: #force_inline proc "contextless" (seed: u64) -> CHR_Rng {
	return CHR_Rng{s = seed * 0x9E37_79B9_7F4A_7C15 + 0xBF58_476D_1CE4_E5B9}
}
chr_rng_u64 :: #force_inline proc "contextless" (r: ^CHR_Rng) -> u64 {
	r.s += 0x9E37_79B9_7F4A_7C15
	z := r.s
	z = (z ~ (z >> 30)) * 0xBF58_476D_1CE4_E5B9
	z = (z ~ (z >> 27)) * 0x94D0_49BB_1331_11EB
	return z ~ (z >> 31)
}
chr_rng_range_i32 :: #force_inline proc "contextless" (r: ^CHR_Rng, lo, hi: i32) -> i32 {
	span := u64(hi - lo + 1)
	return lo + i32(chr_rng_u64(r) % span)
}

chr_sha256_bytes :: proc(data: []u8) -> (out: [32]u8) {
	ctx: sha2.Context_256
	sha2.init_256(&ctx)
	if len(data) > 0 { sha2.update(&ctx, data) }
	sha2.final(&ctx, out[:])
	return out
}

chr_hex32 :: proc "contextless" (d: [32]u8) -> (hex: [64]u8) {
	alpha := "0123456789abcdef"
	for i in 0 ..< 32 {
		hex[i * 2]     = alpha[d[i] >> 4]
		hex[i * 2 + 1] = alpha[d[i] & 0xF]
	}
	return hex
}
