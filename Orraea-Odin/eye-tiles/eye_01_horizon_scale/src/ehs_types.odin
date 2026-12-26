package eye_horizon_scale

import "core:crypto/hash"

EHS_MAGIC        :: u32(0x4548_5331) // "EHS1"
EHS_ABI_VERSION  :: u32(0x0002_0500)
EHS_OCELLUS_KIND :: u8(1)            // Ocellus_Kind.Horizon_Scale

EHS_BELNAP_UNKNOWN   :: u8(0)
EHS_BELNAP_TRUE      :: u8(1)
EHS_BELNAP_FALSE     :: u8(2)
EHS_BELNAP_CONTESTED :: u8(3)

EHS_FLAG_SAT_OK       :: u32(1 << 0)
EHS_FLAG_LADDER_OK    :: u32(1 << 1)
EHS_FLAG_BIT_AUDIT_OK :: u32(1 << 2)
EHS_FLAG_BETA_OOD_OK  :: u32(1 << 3)
EHS_FLAG_CONTESTED_OK :: u32(1 << 4)
EHS_FLAG_REFUSAL_OK   :: u32(1 << 5)

Ehs_Mother_64 :: struct #align(64) {
	magic:               u32,
	abi_version:         u32,
	flags:               u32,
	ocellus_slots_added: u32, // MUST remain 0!
	ocellus_kind:        u8,  // MUST be 1 (Horizon_Scale)
	donor_receipt_bytes: u8,  // MUST be 64
	reserved0:           u16,
	seed_root:           u64,
	reserved1:           [32]u8,
}
#assert(size_of(Ehs_Mother_64) == 64)
#assert(align_of(Ehs_Mother_64) == 64)

Ehs_Receipt_64 :: struct #align(64) {
	magic_ver:            u32,
	belnap:               u8,
	ocellus_kind:         u8,
	ocellus_slots_added:  u8,
	donor_receipt_bytes:  u8,
	sat_refusals_ok:      u32,
	pow2_exact_pass:      u32,
	pow2_plus1_starved:   u32,
	refusals_verified:    u32,
	entropy_starved_def:  u32,
	contradiction_belnap: u8,
	ood_collision_ref:    u8,
	ood_calib_accepted:   u8,
	all_ok:               u8,
	sat_h_lo_bits:        u64,
	beta_q01_hi_bits:     u64,
	cantelli_q01_hi_bits: u64,
	reserved0:            [4]u8,
	checksum_crc32:       u32,
}
#assert(size_of(Ehs_Receipt_64) == 64)
#assert(align_of(Ehs_Receipt_64) == 64)
#assert(offset_of(Ehs_Receipt_64, checksum_crc32) == 60)

Ehs_State_64 :: struct #align(64) {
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
#assert(size_of(Ehs_State_64) == 64)
#assert(align_of(Ehs_State_64) == 64)

ehs_crc32_bytes :: proc "contextless" (data: []u8) -> u32 {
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

ehs_sha256_bytes :: proc(data: []u8) -> (out: [32]u8) {
	d := hash.hash_bytes(.SHA256, data)
	defer delete(d)
	copy(out[:], d)
	return out
}

ehs_hex32 :: proc "contextless" (d: [32]u8) -> (out: [64]u8) {
	HEX := [16]u8{'0','1','2','3','4','5','6','7','8','9','a','b','c','d','e','f'}
	for i in 0 ..< 32 {
		out[i * 2] = HEX[d[i] >> 4]
		out[i * 2 + 1] = HEX[d[i] & 0x0F]
	}
	return out
}

ehs_make_mother :: proc "contextless" (flags: u32) -> Ehs_Mother_64 {
	return Ehs_Mother_64{
		magic               = EHS_MAGIC,
		abi_version         = EHS_ABI_VERSION,
		flags               = flags,
		ocellus_slots_added = 0,
		ocellus_kind        = EHS_OCELLUS_KIND,
		donor_receipt_bytes = 64,
		seed_root           = 0x4548_535F_3230_3236,
	}
}
