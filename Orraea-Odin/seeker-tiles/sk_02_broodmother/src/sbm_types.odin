package sk_broodmother

import "core:crypto/hash"

SBM_MAGIC       :: u32(0x5342_4D31) // "SBM1"
SBM_ABI_VERSION :: u32(0x0002_0500)

SBM_BELNAP_UNKNOWN   :: u8(0)
SBM_BELNAP_TRUE      :: u8(1)
SBM_BELNAP_FALSE     :: u8(2)
SBM_BELNAP_CONTESTED :: u8(3)

SBM_FLAG_ORGANS_OK  :: u32(1 << 0)
SBM_FLAG_NERVOUS_OK :: u32(1 << 1)
SBM_FLAG_NINTH_OK   :: u32(1 << 2)
SBM_FLAG_LOOM_OK    :: u32(1 << 3)
SBM_FLAG_MOTHER_OK  :: u32(1 << 4)
SBM_FLAG_REFUSAL_OK :: u32(1 << 5)

Sbm_Mother_64 :: struct #align(64) {
	magic:               u32,
	abi_version:         u32,
	flags:               u32,
	ocellus_slots_added: u32, // MUST remain 0!
	bm_core_bytes:       u32,
	bm1_seed_cnt:        u32,
	bm4_global_space:    u32,
	pareto_cnt:          u32,
	seed_root:           u64,
	reserved0:           [24]u8,
}
#assert(size_of(Sbm_Mother_64) == 64)
#assert(align_of(Sbm_Mother_64) == 64)

Sbm_Receipt_64 :: struct #align(64) {
	magic_ver:           u32,
	belnap:              u8,
	all_ok:              u8,
	ocellus_slots_added: u8,
	refusals_verified:   u8,
	bm1_safety_viols:    u32,
	bm2_static_oracle:   i32,
	bm2_loom_clean:      i32,
	bm2_robust_cap8:     i32,
	bm2_best9_clean:     i32,
	bm3_world_a_opt:     i32,
	bm3_world_b_opt:     i32,
	bm3_world_c_opt:     i32,
	bm3_world_c_naive:   i32,
	bm4_caught_partner:  u32,
	bm4_sentinel_calls:  u32,
	bm2_loom_calls:      u32,
	mother_sha_lo_u32:   u32,
	checksum_crc32:      u32,
}
#assert(size_of(Sbm_Receipt_64) == 64)
#assert(align_of(Sbm_Receipt_64) == 64)
#assert(offset_of(Sbm_Receipt_64, checksum_crc32) == 60)

Sbm_State_64 :: struct #align(64) {
	step_clk:            u64,
	flags:               u32,
	ocellus_slots_added: u8,
	all_ok:              u8,
	reserved0:           u16,
	checks_passed:       u32,
	refusals_seen:       u32,
	last_digest_lo:      u64,
	last_digest_hi:      u64,
	rng_state:           u64,
	reserved1:           [16]u8,
}
#assert(size_of(Sbm_State_64) == 64)
#assert(align_of(Sbm_State_64) == 64)

sbm_crc32_bytes :: proc "contextless" (data: []u8) -> u32 {
	crc := u32(0xFFFF_FFFF)
	for b in data {
		crc ~= u32(b)
		for _ in 0 ..< 8 {
			m := -(crc & 1)
			crc = (crc >> 1) ~ (0xEDB8_8320 & m)
		}
	}
	return ~crc
}

sbm_sha256_bytes :: proc(data: []u8) -> (out: [32]u8) {
	d := hash.hash_bytes(.SHA256, data)
	defer delete(d)
	copy(out[:], d)
	return out
}

sbm_hex32 :: proc "contextless" (d: [32]u8) -> (out: [64]u8) {
	HEX := [16]u8{'0','1','2','3','4','5','6','7','8','9','a','b','c','d','e','f'}
	for i in 0 ..< 32 {
		out[i * 2] = HEX[d[i] >> 4]
		out[i * 2 + 1] = HEX[d[i] & 0x0F]
	}
	return out
}

sbm_make_mother :: proc "contextless" (flags, bm_core_bytes, bm1_seed_cnt, bm4_global_space, pareto_cnt: u32) -> Sbm_Mother_64 {
	return Sbm_Mother_64{
		magic               = SBM_MAGIC,
		abi_version         = SBM_ABI_VERSION,
		flags               = flags,
		ocellus_slots_added = 0,
		bm_core_bytes       = bm_core_bytes,
		bm1_seed_cnt        = bm1_seed_cnt,
		bm4_global_space    = bm4_global_space,
		pareto_cnt          = pareto_cnt,
		seed_root           = 0x5342_4D5F_3230_3236,
	}
}
