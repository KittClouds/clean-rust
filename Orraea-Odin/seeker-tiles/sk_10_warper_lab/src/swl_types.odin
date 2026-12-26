package sk_warper_lab

import "core:crypto/hash"

SWL_MAGIC       :: u32(0x5357_4C31) // "SWL1"
SWL_ABI_VERSION :: u32(0x0002_0500)

SWL_BELNAP_UNKNOWN   :: u8(0)
SWL_BELNAP_TRUE      :: u8(1)
SWL_BELNAP_FALSE     :: u8(2)
SWL_BELNAP_CONTESTED :: u8(3)

SWL_FLAG_SEAM_OK      :: u32(1 << 0)
SWL_FLAG_TRANSPORT_OK :: u32(1 << 1)
SWL_FLAG_STAGE4_OK    :: u32(1 << 2)
SWL_FLAG_BOUNDARY_OK  :: u32(1 << 3)
SWL_FLAG_REFUSALS_OK  :: u32(1 << 4)
SWL_FLAG_ABI_OK       :: u32(1 << 5)

Swl_Mother_64 :: struct #align(64) {
	magic:               u32,
	abi_version:         u32,
	flags:               u32,
	ocellus_slots_added: u32, // MUST remain 0
	donor_tag:           u8,
	law_count:           u8,
	guard_cnt:           u16,
	r2_cnt:              u32,
	search_ops:          u32,
	tv32k_words:         u32,
	seed_root:           u64,
	reserved0:           [24]u8,
}
#assert(size_of(Swl_Mother_64) == 64)
#assert(align_of(Swl_Mother_64) == 64)

Swl_Receipt_64 :: struct #align(64) {
	magic_ver:            u32,
	belnap:               u8,
	ocellus_slots_added:  u8,
	all_ok:               u8,
	all_16_laws_ok:       u8,
	tv32k_errs:           u32,
	deep_and_solved:      u32,
	deep_xnor_solved:     u32,
	deep_or_dual_solved:  u32,
	deep_comp_solved:     u32,
	deep_lit_solved:      u32,
	pi_and_fail_cnt:      u32,
	raw_xor_fail_cnt:     u32,
	not_pi_and_comb:      u32,
	xor_pi_or_comb:       u32,
	raw_survived_pi_or:   u32,
	refusals_verified:    u32,
	checksum_crc32:       u32,
	reserved0:            [4]u8,
}
#assert(size_of(Swl_Receipt_64) == 64)
#assert(align_of(Swl_Receipt_64) == 64)

Swl_State_64 :: struct #align(64) {
	step_clk:            u64,
	flags:               u32,
	ocellus_slots_added: u32,
	checks_passed:       u32,
	refusals_seen:       u32,
	search_ops:          u32,
	recover_errors:      u32,
	all_ok:              u8,
	reserved0:           [7]u8,
	digest_lo:           u64,
	digest_hi:           u64,
	rng_state:           u64,
}
#assert(size_of(Swl_State_64) == 64)
#assert(align_of(Swl_State_64) == 64)

swl_crc32_bytes :: proc "contextless" (data: []u8) -> u32 {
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

swl_sha256_bytes :: proc(data: []u8) -> (out: [32]u8) {
	d := hash.hash_bytes(.SHA256, data)
	defer delete(d)
	copy(out[:], d)
	return out
}

swl_hex32 :: proc "contextless" (d: [32]u8) -> (out: [64]u8) {
	HEX := [16]u8{'0', '1', '2', '3', '4', '5', '6', '7', '8', '9', 'a', 'b', 'c', 'd', 'e', 'f'}
	for i in 0 ..< 32 {
		out[i * 2] = HEX[d[i] >> 4]
		out[i * 2 + 1] = HEX[d[i] & 0x0F]
	}
	return out
}

swl_make_mother :: proc "contextless" (flags: u32, guard_cnt: u16, r2_cnt, search_ops: u32) -> Swl_Mother_64 {
	return Swl_Mother_64{
		magic               = SWL_MAGIC,
		abi_version         = SWL_ABI_VERSION,
		flags               = flags,
		ocellus_slots_added = 0,
		donor_tag           = 10,
		law_count           = 16,
		guard_cnt           = guard_cnt,
		r2_cnt              = r2_cnt,
		search_ops          = search_ops,
		tv32k_words         = 512,
		seed_root           = 0x5357_4C5F_3230_3236,
	}
}
