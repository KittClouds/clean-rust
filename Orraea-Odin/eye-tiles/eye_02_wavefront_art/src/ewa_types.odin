package eye_wavefront_art

import "core:crypto/hash"

EWA_MAGIC        :: u32(0x4557_4131) // "EWA1"
EWA_ABI_VERSION  :: u32(0x0002_0500)
EWA_OCELLUS_KIND :: u8(2)            // Ocellus_Kind.Wavefront_Art

EWA_BELNAP_UNKNOWN   :: u8(0)
EWA_BELNAP_TRUE      :: u8(1)
EWA_BELNAP_FALSE     :: u8(2)
EWA_BELNAP_CONTESTED :: u8(3)

EWA_FLAG_OSA_OK       :: u32(1 << 0)
EWA_FLAG_ART_QUERY_OK :: u32(1 << 1)
EWA_FLAG_TWOCELL_OK   :: u32(1 << 2)
EWA_FLAG_CONTESTED_OK :: u32(1 << 3)
EWA_FLAG_REFUSED_OK   :: u32(1 << 4)
EWA_FLAG_NB2_OK       :: u32(1 << 5)

Ewa_Mother_64 :: struct #align(64) {
	magic:               u32,
	abi_version:         u32,
	flags:               u32,
	ocellus_slots_added: u32, // MUST remain 0!
	ocellus_kind:        u8,  // MUST be 2 (Wavefront_Art)
	donor_receipt_bytes: u8,  // MUST be 64
	reserved0:           u16,
	seed_root:           u64,
	reserved1:           [32]u8,
}
#assert(size_of(Ewa_Mother_64) == 64)
#assert(align_of(Ewa_Mother_64) == 64)

Ewa_Receipt_64 :: struct #align(64) {
	magic_ver:            u32,
	belnap:               u8,
	ocellus_kind:         u8,
	ocellus_slots_added:  u8,
	donor_receipt_bytes:  u8,
	osa_ca_abc:           u32,
	osa_ca_ac:            u32,
	matches_emitted:      u32,
	probe_cost_query:     u32,
	refusals_verified:    u32,
	acl_blocked_nodes:    u32,
	contested_belnap:     u8,
	refused_identity:     u8,
	twocell_leak_seen:    u8,
	all_ok:               u8,
	w0_slabs_verified:    u32,
	w1_slabs_verified:    u32,
	pad_align:            u32,
	match_digest_u64:     u64,
	reserved0:            [4]u8,
	checksum_crc32:       u32,
}
#assert(size_of(Ewa_Receipt_64) == 64)
#assert(align_of(Ewa_Receipt_64) == 64)
#assert(offset_of(Ewa_Receipt_64, checksum_crc32) == 60)

Ewa_State_64 :: struct #align(64) {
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
#assert(size_of(Ewa_State_64) == 64)
#assert(align_of(Ewa_State_64) == 64)

ewa_crc32_bytes :: proc "contextless" (data: []u8) -> u32 {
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

ewa_sha256_bytes :: proc(data: []u8) -> (out: [32]u8) {
	d := hash.hash_bytes(.SHA256, data)
	defer delete(d)
	copy(out[:], d)
	return out
}

ewa_hex32 :: proc "contextless" (d: [32]u8) -> (out: [64]u8) {
	HEX := [16]u8{'0','1','2','3','4','5','6','7','8','9','a','b','c','d','e','f'}
	for i in 0 ..< 32 {
		out[i * 2] = HEX[d[i] >> 4]
		out[i * 2 + 1] = HEX[d[i] & 0x0F]
	}
	return out
}

ewa_make_mother :: proc "contextless" (flags: u32) -> Ewa_Mother_64 {
	return Ewa_Mother_64{
		magic               = EWA_MAGIC,
		abi_version         = EWA_ABI_VERSION,
		flags               = flags,
		ocellus_slots_added = 0,
		ocellus_kind        = EWA_OCELLUS_KIND,
		donor_receipt_bytes = 64,
		seed_root           = 0x4557_415F_3230_3236,
	}
}
