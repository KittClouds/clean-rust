package eye_dialectic

import "core:crypto/hash"

EDL_MAGIC        :: u32(0x4544_4C31) // "EDL1"
EDL_ABI_VERSION  :: u32(0x0002_0500)
EDL_OCELLUS_KIND :: u8(4)            // Ocellus_Kind.Dialectic

EDL_BELNAP_UNKNOWN   :: u8(0)
EDL_BELNAP_TRUE      :: u8(1)
EDL_BELNAP_FALSE     :: u8(2)
EDL_BELNAP_CONTESTED :: u8(3)

EDL_FLAG_PRISM_OK    :: u32(1 << 0)
EDL_FLAG_ARIADNE_OK  :: u32(1 << 1)
EDL_FLAG_LP_OK       :: u32(1 << 2)
EDL_FLAG_HOLONOMY_OK :: u32(1 << 3)
EDL_FLAG_POLARITY_OK :: u32(1 << 4)
EDL_FLAG_RECEIPT_OK  :: u32(1 << 5)

Edl_Mother_64 :: struct #align(64) {
	magic:               u32,
	abi_version:         u32,
	flags:               u32,
	ocellus_slots_added: u32, // MUST remain 0!
	ocellus_kind:        u8,  // MUST be 4 (Dialectic)
	donor_receipt_bytes: u8,  // MUST be 64
	reserved0:           u16,
	seed_root:           u64,
	reserved1:           [32]u8,
}
#assert(size_of(Edl_Mother_64) == 64)
#assert(align_of(Edl_Mother_64) == 64)

Edl_Receipt_64 :: struct #align(64) {
	magic_ver:            u32,
	belnap:               u8,
	ocellus_kind:         u8,
	ocellus_slots_added:  u8,
	donor_receipt_bytes:  u8,
	cases_checked:        u32,
	refusals_verified:    u32,
	echo_verdict:         u8,
	d_support_origins:    u8,
	d_oppose_origins:     u8,
	clone_dropped:        u8,
	dcond_caught_4lit:    u32,
	restrictor_vetoes:    u32,
	all_ok:               u8,
	cov_unique_descent:   u8,
	cov_law_holds:        u8,
	inf_refused:          u8,
	disclosure_lo_mb:     u64,
	ariadne_xor_d2_net:   i64,
	lp_gamma_lo_bits:     u64,
	reserved0:            [4]u8,
	checksum_crc32:       u32,
}
#assert(size_of(Edl_Receipt_64) == 64)
#assert(align_of(Edl_Receipt_64) == 64)
#assert(offset_of(Edl_Receipt_64, checksum_crc32) == 60)

Edl_State_64 :: struct #align(64) {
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
#assert(size_of(Edl_State_64) == 64)
#assert(align_of(Edl_State_64) == 64)

edl_crc32_bytes :: proc "contextless" (data: []u8) -> u32 {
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

edl_sha256_bytes :: proc(data: []u8) -> (out: [32]u8) {
	d := hash.hash_bytes(.SHA256, data)
	defer delete(d)
	copy(out[:], d)
	return out
}

edl_hex32 :: proc "contextless" (d: [32]u8) -> (out: [64]u8) {
	HEX := [16]u8{'0','1','2','3','4','5','6','7','8','9','a','b','c','d','e','f'}
	for i in 0 ..< 32 {
		out[i * 2] = HEX[d[i] >> 4]
		out[i * 2 + 1] = HEX[d[i] & 0x0F]
	}
	return out
}

edl_make_mother :: proc "contextless" (flags: u32) -> Edl_Mother_64 {
	return Edl_Mother_64{
		magic               = EDL_MAGIC,
		abi_version         = EDL_ABI_VERSION,
		flags               = flags,
		ocellus_slots_added = 0,
		ocellus_kind        = EDL_OCELLUS_KIND,
		donor_receipt_bytes = 64,
		seed_root           = 0x4544_4C5F_3230_3236,
	}
}
