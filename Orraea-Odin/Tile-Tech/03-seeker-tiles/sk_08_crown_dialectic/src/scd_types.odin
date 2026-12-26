package sk_crown_dialectic

import "core:crypto/hash"

SCD_MAGIC       :: u32(0x5343_4431) // "SCD1"
SCD_ABI_VERSION :: u32(0x0002_0500)

SCD_BELNAP_UNKNOWN   :: u8(0)
SCD_BELNAP_TRUE      :: u8(1)
SCD_BELNAP_FALSE     :: u8(2)
SCD_BELNAP_CONTESTED :: u8(3)

SCD_FLAG_ARIADNE_OK   :: u32(1 << 0)
SCD_FLAG_ARBITER_OK   :: u32(1 << 1)
SCD_FLAG_COURT_OK     :: u32(1 << 2)
SCD_FLAG_VEIL_OK      :: u32(1 << 3)
SCD_FLAG_REFUSALS_OK  :: u32(1 << 4)
SCD_FLAG_MOUNT_OK     :: u32(1 << 5)

Scd_Mother_64 :: struct #align(64) {
	magic:               u32,
	abi_version:         u32,
	flags:               u32,
	ocellus_slots_added: u32, // MUST remain 0
	mounted_mask:        u8,
	donor_tag:           u8,
	reserved0:           u16,
	oracle_cases:        u32,
	adv_oracle_cases:    u32,
	fiber_pairs_total:   u32,
	narcissus_perms:     u32,
	reserved0_pad:       u32,
	seed_root:           u64,
	reserved1:           [16]u8,
}
#assert(size_of(Scd_Mother_64) == 64)
#assert(align_of(Scd_Mother_64) == 64)

Scd_Receipt_64 :: struct #align(64) {
	magic_ver:            u32,
	belnap:               u8,
	ocellus_slots_added:  u8,
	all_ok:               u8,
	mounted_mask:         u8,
	xor_d2_cost:          i32,
	fl08_cost:            i32,
	oracle_mismatches:    u32,
	adv_mismatches:       u32,
	narcissus_flips:      u32,
	clone100_d_testimony: u32,
	polarity_vetoes_ok:   u32,
	fiber_invariant_01:   u32,
	refined_cost:         i32,
	blind_sc_cost:        i32,
	vconst_blocked:       u32,
	refusals_verified:    u32,
	checksum_crc32:       u32,
	reserved0:            [4]u8,
}
#assert(size_of(Scd_Receipt_64) == 64)
#assert(align_of(Scd_Receipt_64) == 64)

Scd_State_64 :: struct #align(64) {
	step_clk:            u64,
	flags:               u32,
	ocellus_slots_added: u32,
	checks_passed:       u32,
	refusals_seen:       u32,
	oracle_total:        u32,
	mounted_mask:        u8,
	all_ok:              u8,
	reserved0:           u16,
	digest_lo:           u64,
	digest_hi:           u64,
	rng_state:           u64,
	reserved1:           [8]u8,
}
#assert(size_of(Scd_State_64) == 64)
#assert(align_of(Scd_State_64) == 64)

scd_crc32_bytes :: proc "contextless" (data: []u8) -> u32 {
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

scd_sha256_bytes :: proc(data: []u8) -> (out: [32]u8) {
	d := hash.hash_bytes(.SHA256, data)
	defer delete(d)
	copy(out[:], d)
	return out
}

scd_hex32 :: proc "contextless" (d: [32]u8) -> (out: [64]u8) {
	HEX := [16]u8{'0', '1', '2', '3', '4', '5', '6', '7', '8', '9', 'a', 'b', 'c', 'd', 'e', 'f'}
	for i in 0 ..< 32 {
		out[i * 2] = HEX[d[i] >> 4]
		out[i * 2 + 1] = HEX[d[i] & 0x0F]
	}
	return out
}

scd_make_mother :: proc "contextless" (flags: u32, mounted_mask: u8, oracle_cases, adv_cases, fiber_pairs, narc_perms: u32) -> Scd_Mother_64 {
	return Scd_Mother_64{
		magic               = SCD_MAGIC,
		abi_version         = SCD_ABI_VERSION,
		flags               = flags,
		ocellus_slots_added = 0,
		mounted_mask        = mounted_mask,
		donor_tag           = 8,
		oracle_cases        = oracle_cases,
		adv_oracle_cases    = adv_cases,
		fiber_pairs_total   = fiber_pairs,
		narcissus_perms     = narc_perms,
		seed_root           = 0x5343_445F_3230_3236,
	}
}
