package st_dragonfly_x

import "core:crypto/hash"

SDX_MAGIC       :: u32(0x5344_5831) // "SDX1"
SDX_ABI_VERSION :: u32(0x0002_0500)
SDX_SEED_ROOT   :: u64(0x5344_585F_3230_3236)
SDX_CASE_TARGET :: 256

SDX_BELNAP_UNKNOWN   :: u8(0)
SDX_BELNAP_TRUE      :: u8(1)
SDX_BELNAP_FALSE     :: u8(2)
SDX_BELNAP_CONTESTED :: u8(3) // checks in the stated domain pass, but a donor defect reproduces

SDX_DEFECT_DYN_ID_REUSE   :: u32(1 << 0)
SDX_DEFECT_SLP_BOUNDARY   :: u32(1 << 1)

Sdx_Mother_64 :: struct #align(64) {
	magic:                 u32,
	abi_version:           u32,
	flags:                 u32,
	case_target:           u32,
	seed_root:             u64,
	donor_automaton_bytes: u32,
	donor_dynamic_bytes:   u32,
	reserved0:             [32]u8,
}
#assert(size_of(Sdx_Mother_64) == 64)
#assert(align_of(Sdx_Mother_64) == 64)

Sdx_Receipt_64 :: struct #align(64) {
	magic_ver:         u32,
	belnap:            u8,
	all_ok:            u8,
	refusals_verified: u8,
	defects_recorded:  u8,
	cases_checked:     u32,
	mismatches:        u32,
	overlap_cases:     u32,
	leftmost_cases:    u32,
	mlp_cases:         u32,
	long_cases:        u32,
	dynamic_cases:     u32,
	slp_cases:         u32,
	oracle_matches:    u64,
	output_digest:     u64,
	comparisons:       u32,
	checksum_crc32:    u32,
}
#assert(size_of(Sdx_Receipt_64) == 64)
#assert(align_of(Sdx_Receipt_64) == 64)
#assert(offset_of(Sdx_Receipt_64, checksum_crc32) == 60)

Sdx_State_64 :: struct #align(64) {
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
#assert(size_of(Sdx_State_64) == 64)
#assert(align_of(Sdx_State_64) == 64)

sdx_crc32_bytes :: proc "contextless" (data: []u8) -> u32 {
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

sdx_sha256_bytes :: proc(data: []u8) -> (out: [32]u8) {
	d := hash.hash_bytes(.SHA256, data)
	defer delete(d)
	copy(out[:], d)
	return out
}

sdx_hex32 :: proc "contextless" (d: [32]u8) -> (out: [64]u8) {
	HEX := [16]u8{'0','1','2','3','4','5','6','7','8','9','a','b','c','d','e','f'}
	for i in 0 ..< 32 {
		out[i * 2] = HEX[d[i] >> 4]
		out[i * 2 + 1] = HEX[d[i] & 0x0F]
	}
	return out
}

sdx_make_mother :: proc "contextless" (flags, automaton_bytes, dynamic_bytes: u32) -> Sdx_Mother_64 {
	return Sdx_Mother_64{
		magic                 = SDX_MAGIC,
		abi_version           = SDX_ABI_VERSION,
		flags                 = flags,
		case_target           = SDX_CASE_TARGET,
		seed_root             = SDX_SEED_ROOT,
		donor_automaton_bytes = automaton_bytes,
		donor_dynamic_bytes   = dynamic_bytes,
	}
}
