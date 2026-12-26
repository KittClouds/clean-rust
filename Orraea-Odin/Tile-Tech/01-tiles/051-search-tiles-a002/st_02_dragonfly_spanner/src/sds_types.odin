package st_dragonfly_spanner

import "core:crypto/hash"

SDS_MAGIC       :: u32(0x5344_5331) // "SDS1"
SDS_ABI_VERSION :: u32(0x0002_0500)
SDS_SEED_ROOT   :: u64(0x5344_535F_3230_3236)
SDS_CASE_TARGET :: 256

SDS_BELNAP_UNKNOWN   :: u8(0)
SDS_BELNAP_TRUE      :: u8(1)
SDS_BELNAP_FALSE     :: u8(2)
SDS_BELNAP_CONTESTED :: u8(3) // checks in the stated domain pass, but a donor defect reproduces

Sds_Mother_64 :: struct #align(64) {
	magic:               u32,
	abi_version:         u32,
	flags:               u32,
	case_target:         u32,
	seed_root:           u64,
	donor_program_bytes: u32,
	donor_scratch_bytes: u32,
	reserved0:           [32]u8,
}
#assert(size_of(Sds_Mother_64) == 64)
#assert(align_of(Sds_Mother_64) == 64)

Sds_Receipt_64 :: struct #align(64) {
	magic_ver:           u32,
	belnap:              u8,
	all_ok:              u8,
	refusals_verified:   u8,
	defects_recorded:    u8,
	cases_checked:       u32,
	mismatches:          u32,
	simple_cases:        u32,
	layer2_cases:        u32,
	wide_cases:          u32,
	limit_cases:         u32,
	known_defect_mismatches: u32,
	compile_skips:       u32,
	oracle_matches:      u64,
	output_digest:       u64,
	comparisons:         u32,
	checksum_crc32:      u32,
}
#assert(size_of(Sds_Receipt_64) == 64)
#assert(align_of(Sds_Receipt_64) == 64)
#assert(offset_of(Sds_Receipt_64, checksum_crc32) == 60)

Sds_State_64 :: struct #align(64) {
	step_clk:       u64,
	flags:          u32,
	all_ok:         u8,
	reserved0:      u8,
	reserved1:      u16,
	checks_passed:  u32,
	refusals_seen:  u32,
	last_digest_lo: u64,
	last_digest_hi: u64,
	rng_state:      u64,
	reserved2:      [16]u8,
}
#assert(size_of(Sds_State_64) == 64)
#assert(align_of(Sds_State_64) == 64)

sds_crc32_bytes :: proc "contextless" (data: []u8) -> u32 {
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

sds_sha256_bytes :: proc(data: []u8) -> (out: [32]u8) {
	d := hash.hash_bytes(.SHA256, data)
	defer delete(d)
	copy(out[:], d)
	return out
}

sds_hex32 :: proc "contextless" (d: [32]u8) -> (out: [64]u8) {
	HEX := [16]u8{'0','1','2','3','4','5','6','7','8','9','a','b','c','d','e','f'}
	for i in 0 ..< 32 {
		out[i * 2] = HEX[d[i] >> 4]
		out[i * 2 + 1] = HEX[d[i] & 0x0F]
	}
	return out
}

sds_make_mother :: proc "contextless" (flags, program_bytes, scratch_bytes: u32) -> Sds_Mother_64 {
	return Sds_Mother_64{
		magic               = SDS_MAGIC,
		abi_version         = SDS_ABI_VERSION,
		flags               = flags,
		case_target         = SDS_CASE_TARGET,
		seed_root           = SDS_SEED_ROOT,
		donor_program_bytes = program_bytes,
		donor_scratch_bytes = scratch_bytes,
	}
}
