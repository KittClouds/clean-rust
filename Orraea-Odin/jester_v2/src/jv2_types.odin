package jester_v2

// ============================================================================
// JESTER V2 (jester-v2-a001) · ACULEUS Structural Interrogator & Doubt Engine
// Zero float, zero `do`, zero hardware div/mod in hot loops, zero warm alloc.
// ============================================================================

import "base:intrinsics"
import "core:crypto/sha2"

JV2_MAGIC   :: u32(0x4A53_5432) // "JST2"
JV2_ABI_VER :: u32(2)

JV2_Degree_Status :: enum u8 {
	Unprobed    = 0,
	Fit_Only    = 1, // d_certified < d_fit
	Provisional = 2, // d_tested >= d_fit, domain unbounded
	Certified   = 3, // d_certified >= d_fit under explicit bound
	Contested   = 4, // mixed-diff witness found hidden higher-order term
}

JV2_Distinction_Level :: enum u8 {
	Indistinguishable   = 0,
	Mathematically_Diff = 1,
	Observable_Noisy    = 2,
	Justified_Unique    = 3, // ||ABx - BAx||_inf > 2*eps certified!
	Metanoia_EmptyCourt = 4, // H_t == empty -> emit Question_Seed_16
}

JV2_Question_Seed_16 :: struct {
	magic_u16       : u16, // 0x5153
	encounter_id    : u8,
	missing_dim_tag : u8,
	failed_hyp_mask : u32,
	witness_crc32   : u32,
	checksum_crc32  : u32,
}
#assert(size_of(JV2_Question_Seed_16) == 16)

JV2_Mother_64 :: struct #align(64) {
	magic               : u32,
	abi_version         : u32,
	ocellus_slots_added : u32, // MUST remain 0
	n_bits              : u8,  // 6
	max_degree          : u8,  // 6
	eps_noise_bound     : u16,
	seed_start          : u32,
	seed_count          : u32,
	flags               : u32,
	reserved            : [36]u8,
}
#assert(size_of(JV2_Mother_64) == 64 && align_of(JV2_Mother_64) == 64)

// Bus-ready 64 B interrogation verdict frame
JV2_Probe_Frame_64 :: struct #align(64) {
	snr_num_i64     : i64,
	snr_den_i64     : i64,
	probe_x         : u32,
	hyp_mask_lo     : u32,
	hyp_mask_hi     : u32,
	crc32           : u32,
	q_seed          : JV2_Question_Seed_16,
	d_fit           : u8,
	d_tested        : u8,
	d_certified     : u8,
	deg_status      : JV2_Degree_Status,
	dist_level      : JV2_Distinction_Level,
	noise_eps       : u8,
	probes_used     : u16,
	reserved        : [8]u8,
}
#assert(size_of(JV2_Probe_Frame_64) == 64 && align_of(JV2_Probe_Frame_64) == 64)

JV2_State_64 :: struct #align(64) {
	questions_asked   : u64,
	ghosts_caught     : u32,
	needle_slips      : u32,
	metanoia_events   : u32,
	unique_certified  : u32,
	false_uniq_blocked: u32,
	q_value_net       : i32,
	q_scars           : u32,
	active_arm        : u8,
	reserved          : [27]u8,
}
#assert(size_of(JV2_State_64) == 64 && align_of(JV2_State_64) == 64)

JV2_Receipt_64 :: struct #align(64) {
	magic               : u32,
	abi_version         : u32,
	winner_arm_id       : u8,
	reserved0           : [3]u8,
	v1_ghosts_caught    : u32,
	v2_ghosts_caught    : u32,
	v2_clean_overref    : u32,
	v2_needle_slips     : u32, // honest irreducible floor!
	comm_false_uniq_v1  : u32,
	comm_false_uniq_v2  : u32, // MUST be 0 under bounded-eps cert!
	comm_unique_cert    : u32,
	metanoia_qseeds_ok  : u32,
	q_helpful_net_val   : i32,
	q_scar_count        : u32,
	total_episodes      : u32,
	checksum_crc32      : u32,
	reserved1           : u32,
}
#assert(size_of(JV2_Receipt_64) == 64 && align_of(JV2_Receipt_64) == 64)

JV2_Rng :: struct { state: u64 }
jv2_rng_init :: #force_inline proc "contextless" (seed: u64) -> JV2_Rng {
	return JV2_Rng{state = seed ~ 0x4A53_3200_2026_1223}
}
jv2_rng_next :: #force_inline proc "contextless" (r: ^JV2_Rng) -> u64 {
	r.state += 0x9e37_79b9_7f4a_7c15
	z := r.state
	z = (z ~ (z >> 30)) * 0xbf58_476d_1ce4_e5b9
	z = (z ~ (z >> 27)) * 0x94d0_49bb_1331_11eb
	return z ~ (z >> 31)
}
jv2_rng_range :: #force_inline proc "contextless" (r: ^JV2_Rng, n: u32) -> u32 {
	if n <= 1 { return 0 }
	return u32((u64(u32(jv2_rng_next(r))) * u64(n)) >> 32)
}
jv2_pop64 :: #force_inline proc "contextless" (x: u64) -> int {
	return int(intrinsics.count_ones(x))
}
jv2_iabs32 :: #force_inline proc "contextless" (x: i32) -> i32 {
	return -x if x < 0 else x
}

jv2_crc32 :: proc "contextless" (data: []u8) -> u32 {
	crc: u32 = 0xFFFF_FFFF
	for b in data {
		crc ~= u32(b)
		for _ in 0 ..< 8 {
			mask := -(crc & 1)
			crc = (crc >> 1) ~ (0xEDB8_8320 & mask)
		}
	}
	return ~crc
}

jv2_qseed_seal :: proc "contextless" (qs: ^JV2_Question_Seed_16) {
	raw := ([^]u8)(qs)[:16]
	qs.checksum_crc32 = jv2_crc32(raw[0:12])
}
jv2_qseed_verify :: proc "contextless" (qs: ^JV2_Question_Seed_16) -> bool {
	if qs.magic_u16 != 0x5153 { return false }
	raw := ([^]u8)(qs)[:16]
	return qs.checksum_crc32 == jv2_crc32(raw[0:12])
}

jv2_sha256_bytes :: proc(data: []u8) -> (out: [32]u8) {
	ctx: sha2.Context_256
	sha2.init_256(&ctx)
	if len(data) > 0 { sha2.update(&ctx, data) }
	sha2.final(&ctx, out[:])
	return out
}
jv2_hex32 :: proc "contextless" (d: [32]u8) -> (hex: [64]u8) {
	alpha := "0123456789abcdef"
	for i in 0 ..< 32 {
		hex[i * 2]     = alpha[d[i] >> 4]
		hex[i * 2 + 1] = alpha[d[i] & 0xF]
	}
	return hex
}
