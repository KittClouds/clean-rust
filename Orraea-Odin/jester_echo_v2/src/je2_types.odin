package jester_echo_v2

// ============================================================================
// JESTER-ECHO V2 (jester-echo-v2-a001) · Risk-Conditioned Speculation,
// Temporal Jurisdiction Leases (Retained != Authorized), & 3-Class Quotient Seam
// Zero float, zero `do`, zero hardware div/mod in hot loops, zero warm alloc.
// ============================================================================

import "core:crypto/sha2"

JE2_MAGIC   :: u32(0x4A45_4332) // "JEC2"
JE2_ABI_VER :: u32(2)

JE2_Transport_Class :: enum u8 {
	Invertible          = 0,
	Quotient_Compatible = 1, // T(x)=T(y) => T(f(x))=T(f(y)) certified!
	Refused_Incompat    = 2, // hard fail closed, corrupt_write = 0
}

// Temporal Constitution Tuple L = (f, Gamma, W, tau, R) in 1 cache line (64 B)
JE2_Law_Lease_64 :: struct #align(64) {
	law_id       : u32,
	domain_gamma : u32,
	witness_crc  : u32,
	tau_epoch    : u32,
	revoke_flags : u32,
	authorized   : u8, // 1=currently authorized, 0=suspended/revoked
	retained     : u8, // 1=still retained on shelf (Retained != Authorized!)
	reval_hits   : u8,
	reserved0    : u8,
	params_i32   : [4]i32,
	lineage_u64  : u64,
	crc32        : u32,
	reserved1    : [12]u8,
}
#assert(size_of(JE2_Law_Lease_64) == 64 && align_of(JE2_Law_Lease_64) == 64)

JE2_Mother_64 :: struct #align(64) {
	magic               : u32,
	abi_version         : u32,
	ocellus_slots_added : u32, // MUST remain 0
	rungs               : u8,  // 5 (0..4)
	cat_floor_num       : u8,  // non-zero catastrophe floor (cures Sleeping Faculty!)
	cat_floor_den       : u8,
	reserved0           : u8,
	seed_start          : u32,
	seed_count          : u32,
	reserved1           : [40]u8,
}
#assert(size_of(JE2_Mother_64) == 64 && align_of(JE2_Mother_64) == 64)

JE2_State_64 :: struct #align(64) {
	ticks_total       : u64,
	evals_billed      : u64,
	rollbacks         : u32,
	blowups           : u32,
	first_spike_saved : u32,
	lease_revokes     : u32,
	lease_reauths     : u32,
	quot_ok           : u32,
	quot_refused      : u32,
	corrupt_writes    : u32, // MUST remain 0
	active_arm        : u8,
	reserved          : [15]u8,
}
#assert(size_of(JE2_State_64) == 64 && align_of(JE2_State_64) == 64)

JE2_Receipt_64 :: struct #align(64) {
	magic              : u32,
	abi_version        : u32,
	winner_arm_id      : u8,
	reserved0          : [3]u8,
	always_echo_evals  : u32,
	winner_evals       : u32,
	never_echo_blowups : u32,
	naive_first_ambush : u32, // Sleeping Faculty ambushes on NaiveRiskGate!
	winner_blowups     : u32,
	aba_reauth_ok      : u32, // Law A suspended at t=18, re-authorized at t=40!
	aba_zero_relearn   : u32,
	inv_ok             : u32,
	quot_compat_ok     : u32,
	quot_incompat_ref  : u32,
	corrupt_writes     : u32, // MUST remain 0
	sel_act_saved_ops  : u32, // Selective activation A subseteq K savings
	checksum_crc32     : u32,
}
#assert(size_of(JE2_Receipt_64) == 64 && align_of(JE2_Receipt_64) == 64)

JE2_Rng :: struct { state: u64 }
je2_rng_init :: #force_inline proc "contextless" (seed: u64) -> JE2_Rng {
	return JE2_Rng{state = seed ~ 0x4A45_3200_2026_1223}
}
je2_rng_next :: #force_inline proc "contextless" (r: ^JE2_Rng) -> u64 {
	r.state += 0x9e37_79b9_7f4a_7c15
	z := r.state
	z = (z ~ (z >> 30)) * 0xbf58_476d_1ce4_e5b9
	z = (z ~ (z >> 27)) * 0x94d0_49bb_1331_11eb
	return z ~ (z >> 31)
}
je2_rng_range :: #force_inline proc "contextless" (r: ^JE2_Rng, n: u32) -> u32 {
	if n <= 1 { return 0 }
	return u32((u64(u32(je2_rng_next(r))) * u64(n)) >> 32)
}
je2_iabs64 :: #force_inline proc "contextless" (x: i64) -> i64 { return -x if x < 0 else x }
je2_isign64 :: #force_inline proc "contextless" (x: i64) -> i64 {
	if x > 0 { return 1 }; if x < 0 { return -1 }; return 0
}
je2_clamp_i64 :: #force_inline proc "contextless" (x, lo, hi: i64) -> i64 {
	if x < lo { return lo }; if x > hi { return hi }; return x
}

je2_crc32 :: proc "contextless" (data: []u8) -> u32 {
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
je2_sha256_bytes :: proc(data: []u8) -> (out: [32]u8) {
	ctx: sha2.Context_256
	sha2.init_256(&ctx)
	if len(data) > 0 { sha2.update(&ctx, data) }
	sha2.final(&ctx, out[:])
	return out
}
