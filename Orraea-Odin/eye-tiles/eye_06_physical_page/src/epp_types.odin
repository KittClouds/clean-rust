package eye_physical_page

import "core:crypto/hash"

EPP_MAGIC        :: u32(0x4550_5031) // "EPP1"
EPP_ABI_VERSION  :: u32(0x0002_0500)
EPP_OCELLUS_KIND :: u8(6)            // Ocellus_Kind.Physical_Page

EPP_BELNAP_UNKNOWN   :: u8(0)
EPP_BELNAP_TRUE      :: u8(1)
EPP_BELNAP_FALSE     :: u8(2)
EPP_BELNAP_CONTESTED :: u8(3)

EPP_FLAG_BLAKE3_OK  :: u32(1 << 0)
EPP_FLAG_MERKLE_OK  :: u32(1 << 1)
EPP_FLAG_GALOIS_OK  :: u32(1 << 2)
EPP_FLAG_TILE_OK    :: u32(1 << 3)
EPP_FLAG_COALESCE_OK:: u32(1 << 4)
EPP_FLAG_NB2_OK     :: u32(1 << 5)

Epp_Mother_64 :: struct #align(64) {
	magic:               u32,
	abi_version:         u32,
	flags:               u32,
	ocellus_slots_added: u32, // MUST remain 0!
	ocellus_kind:        u8,  // MUST be 6 (Physical_Page)
	donor_receipt_bytes: u8,  // MUST be 64
	reserved0:           u16,
	seed_root:           u64,
	reserved1:           [32]u8,
}
#assert(size_of(Epp_Mother_64) == 64)
#assert(align_of(Epp_Mother_64) == 64)

Epp_Receipt_64 :: struct #align(64) {
	magic_ver:           u32,
	belnap:              u8,
	ocellus_kind:        u8,
	ocellus_slots_added: u8,
	donor_receipt_bytes: u8,
	cases_checked:       u32,
	refusals_verified:   u32,
	galois_fast_hits:    u32,
	galois_mismatches:   u32,
	tile_sum_4x4:        u32,
	parity_opt_even:     u32,
	parity_common_opt:   u32,
	coalesce_blocked:    u32,
	ewma_flicker_sw:     u32,
	probe_cost_billed:   u32,
	merkle_root_lo_u64:  u64,
	blake3_ok:           u8,
	merkle_ok:           u8,
	aba_reactivated:     u8,
	all_ok:              u8,
	checksum_crc32:      u32,
}
#assert(size_of(Epp_Receipt_64) == 64)
#assert(align_of(Epp_Receipt_64) == 64)
#assert(offset_of(Epp_Receipt_64, checksum_crc32) == 60)

Epp_State_64 :: struct #align(64) {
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
#assert(size_of(Epp_State_64) == 64)
#assert(align_of(Epp_State_64) == 64)

epp_crc32_bytes :: proc "contextless" (data: []u8) -> u32 {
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

epp_sha256_bytes :: proc(data: []u8) -> (out: [32]u8) {
	d := hash.hash_bytes(.SHA256, data)
	defer delete(d)
	copy(out[:], d)
	return out
}

epp_hex32 :: proc "contextless" (d: [32]u8) -> (out: [64]u8) {
	HEX := [16]u8{'0','1','2','3','4','5','6','7','8','9','a','b','c','d','e','f'}
	for i in 0 ..< 32 {
		out[i * 2] = HEX[d[i] >> 4]
		out[i * 2 + 1] = HEX[d[i] & 0x0F]
	}
	return out
}

epp_make_mother :: proc "contextless" (flags: u32) -> Epp_Mother_64 {
	return Epp_Mother_64{
		magic               = EPP_MAGIC,
		abi_version         = EPP_ABI_VERSION,
		flags               = flags,
		ocellus_slots_added = 0,
		ocellus_kind        = EPP_OCELLUS_KIND,
		donor_receipt_bytes = 64,
		seed_root           = 0x4550_505F_3230_3236,
	}
}
