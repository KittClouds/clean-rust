package eye_folded_motion

import "core:crypto/hash"

EFM_MAGIC        :: u32(0x4546_4D31) // "EFM1"
EFM_ABI_VERSION  :: u32(0x0002_0500)
EFM_OCELLUS_KIND :: u8(0)            // Ocellus_Kind.Folded_Motion

EFM_BELNAP_UNKNOWN   :: u8(0)
EFM_BELNAP_TRUE      :: u8(1)
EFM_BELNAP_FALSE     :: u8(2)
EFM_BELNAP_CONTESTED :: u8(3)

EFM_FLAG_FAST_EFT_OK    :: u32(1 << 0)
EFM_FLAG_ESCALATED_OK   :: u32(1 << 1)
EFM_FLAG_CANARY_SPLIT   :: u32(1 << 2)
EFM_FLAG_CONFLICT_OK    :: u32(1 << 3)
EFM_FLAG_PAIR_NB2_OK    :: u32(1 << 4)
EFM_FLAG_SIGNED_ZERO_OK :: u32(1 << 5)

Efm_Mother_64 :: struct #align(64) {
	magic:               u32,
	abi_version:         u32,
	flags:               u32,
	ocellus_slots_added: u32, // MUST remain 0!
	ocellus_kind:        u8,  // MUST be 0 (Folded_Motion)
	donor_receipt_bytes: u8,  // MUST be 64
	reserved0:           u16,
	seed_root:           u64,
	reserved1:           [32]u8,
}
#assert(size_of(Efm_Mother_64) == 64)
#assert(align_of(Efm_Mother_64) == 64)

Efm_Receipt_64 :: struct #align(64) {
	magic_ver:           u32,
	belnap:              u8,
	ocellus_kind:        u8,
	ocellus_slots_added: u8,
	donor_receipt_bytes: u8,
	cases_checked:       u32,
	escalated_count:     u32,
	refusals_verified:   u32,
	nb2_perm_verified:   u32,
	normal_rn32_bits:    u32,
	spike_rn32_bits:     u32,
	subnormal_rn32_bits: u32,
	conflict_belnap:     u8,
	conflict_identity:   u8,
	signed_zero_distinct:u8,
	all_ok:              u8,
	flux_checksum_u64:   u64,
	pair_diff_lo_bits:   u64,
	reserved0:           [4]u8,
	checksum_crc32:      u32,
}
#assert(size_of(Efm_Receipt_64) == 64)
#assert(align_of(Efm_Receipt_64) == 64)
#assert(offset_of(Efm_Receipt_64, checksum_crc32) == 60)

Efm_State_64 :: struct #align(64) {
	step_clk:            u64,
	flags:               u32,
	ocellus_kind:        u8,
	ocellus_slots_added: u8,
	all_ok:              u8,
	reserved0:           u8,
	checks_passed:       u32,
	refusals_seen:       u32,
	last_digest_lo:      u64,
	last_digest_hi:      u64,
	rng_state:           u64,
	reserved1:           [16]u8,
}
#assert(size_of(Efm_State_64) == 64)
#assert(align_of(Efm_State_64) == 64)

efm_crc32_bytes :: proc "contextless" (data: []u8) -> u32 {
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

efm_sha256_bytes :: proc(data: []u8) -> (out: [32]u8) {
	d := hash.hash_bytes(.SHA256, data)
	defer delete(d)
	copy(out[:], d)
	return out
}

efm_hex32 :: proc "contextless" (d: [32]u8) -> (out: [64]u8) {
	HEX := [16]u8{'0','1','2','3','4','5','6','7','8','9','a','b','c','d','e','f'}
	for i in 0 ..< 32 {
		out[i * 2] = HEX[d[i] >> 4]
		out[i * 2 + 1] = HEX[d[i] & 0x0F]
	}
	return out
}

efm_make_mother :: proc "contextless" (flags: u32) -> Efm_Mother_64 {
	return Efm_Mother_64{
		magic               = EFM_MAGIC,
		abi_version         = EFM_ABI_VERSION,
		flags               = flags,
		ocellus_slots_added = 0,
		ocellus_kind        = EFM_OCELLUS_KIND,
		donor_receipt_bytes = 64,
		seed_root           = 0x4546_4D5F_3230_3236,
	}
}
