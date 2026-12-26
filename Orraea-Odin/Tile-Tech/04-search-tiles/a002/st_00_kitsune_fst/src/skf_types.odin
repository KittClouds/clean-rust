package st_kitsune_fst

import "core:crypto/hash"

SKF_MAGIC       :: u32(0x534B_4631) // "SKF1"
SKF_ABI_VERSION :: u32(0x0002_0500)
SKF_SEED_ROOT   :: u64(0x534B_465F_3230_3236)
SKF_CASE_TARGET :: 256

SKF_BELNAP_UNKNOWN   :: u8(0)
SKF_BELNAP_TRUE      :: u8(1)
SKF_BELNAP_FALSE     :: u8(2)
SKF_BELNAP_CONTESTED :: u8(3) // checks in the stated domain pass, but a donor defect reproduces

SKF_FLAG_EBA_OK     :: u32(1 << 0)
SKF_FLAG_DICT_OK    :: u32(1 << 1)
SKF_FLAG_REGEX_OK   :: u32(1 << 2)
SKF_FLAG_EQUIV_OK   :: u32(1 << 3)
SKF_FLAG_COMPOSE_OK :: u32(1 << 4)
SKF_FLAG_LENS_OK    :: u32(1 << 5)
SKF_FLAG_ROPE_OK    :: u32(1 << 6)
SKF_FLAG_REFUSAL_OK :: u32(1 << 7)

SKF_DEFECT_ATOM_LIMIT      :: u32(1 << 0)
SKF_DEFECT_EAGER_MULTI     :: u32(1 << 1)
SKF_DEFECT_FROZEN_OUTPUT   :: u32(1 << 2)
SKF_DEFECT_NESTED_COMPOSE  :: u32(1 << 3)

Skf_Mother_64 :: struct #align(64) {
	magic:              u32,
	abi_version:        u32,
	flags:              u32,
	case_target:        u32,
	seed_root:          u64,
	donor_universe_bytes: u32,
	donor_rope_node_bytes: u32,
	reserved0:          [32]u8,
}
#assert(size_of(Skf_Mother_64) == 64)
#assert(align_of(Skf_Mother_64) == 64)

Skf_Receipt_64 :: struct #align(64) {
	magic_ver:         u32,
	belnap:            u8,
	all_ok:            u8,
	refusals_verified: u8,
	defects_recorded:  u8,
	cases_checked:     u32,
	mismatches:        u32,
	eba_cases:         u32,
	dict_cases:        u32,
	regex_cases:       u32,
	compose_cases:     u32,
	lens_cases:        u32,
	rope_cases:        u32,
	known_defect_mismatches: u32,
	equiv_unwitnessed: u32,
	output_digest:     u64,
	comparisons:       u32,
	checksum_crc32:    u32,
}
#assert(size_of(Skf_Receipt_64) == 64)
#assert(align_of(Skf_Receipt_64) == 64)
#assert(offset_of(Skf_Receipt_64, checksum_crc32) == 60)

Skf_State_64 :: struct #align(64) {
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
#assert(size_of(Skf_State_64) == 64)
#assert(align_of(Skf_State_64) == 64)

skf_crc32_bytes :: proc "contextless" (data: []u8) -> u32 {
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

skf_sha256_bytes :: proc(data: []u8) -> (out: [32]u8) {
	d := hash.hash_bytes(.SHA256, data)
	defer delete(d)
	copy(out[:], d)
	return out
}

skf_hex32 :: proc "contextless" (d: [32]u8) -> (out: [64]u8) {
	HEX := [16]u8{'0','1','2','3','4','5','6','7','8','9','a','b','c','d','e','f'}
	for i in 0 ..< 32 {
		out[i * 2] = HEX[d[i] >> 4]
		out[i * 2 + 1] = HEX[d[i] & 0x0F]
	}
	return out
}

skf_make_mother :: proc "contextless" (flags, universe_bytes, rope_node_bytes: u32) -> Skf_Mother_64 {
	return Skf_Mother_64{
		magic                 = SKF_MAGIC,
		abi_version           = SKF_ABI_VERSION,
		flags                 = flags,
		case_target           = SKF_CASE_TARGET,
		seed_root             = SKF_SEED_ROOT,
		donor_universe_bytes  = universe_bytes,
		donor_rope_node_bytes = rope_node_bytes,
	}
}
