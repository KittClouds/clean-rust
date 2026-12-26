package eye_blind_scout

import "core:crypto/hash"

EBS_MAGIC        :: u32(0x4542_5331) // "EBS1"
EBS_ABI_VERSION  :: u32(0x0002_0500)
EBS_OCELLUS_KIND :: u8(3)            // Ocellus_Kind.Blind_Scout

EBS_BELNAP_UNKNOWN   :: u8(0)
EBS_BELNAP_TRUE      :: u8(1)
EBS_BELNAP_FALSE     :: u8(2)
EBS_BELNAP_CONTESTED :: u8(3)

EBS_FLAG_QUIET_OK      :: u32(1 << 0)
EBS_FLAG_HOLE_OK       :: u32(1 << 1)
EBS_FLAG_LINEAR_OK     :: u32(1 << 2)
EBS_FLAG_REFUSED_OK    :: u32(1 << 3)
EBS_FLAG_CORR_NOISE_OK :: u32(1 << 4)
EBS_FLAG_BELAY_VETO_OK :: u32(1 << 5)

Ebs_Mother_64 :: struct #align(64) {
	magic:               u32,
	abi_version:         u32,
	flags:               u32,
	ocellus_slots_added: u32, // MUST remain 0!
	ocellus_kind:        u8,  // MUST be 3 (Blind_Scout)
	donor_receipt_bytes: u8,  // MUST be 64
	reserved0:           u16,
	seed_root:           u64,
	reserved1:           [32]u8,
}
#assert(size_of(Ebs_Mother_64) == 64)
#assert(align_of(Ebs_Mother_64) == 64)

Ebs_Receipt_64 :: struct #align(64) {
	magic_ver:           u32,
	belnap:              u8,
	ocellus_kind:        u8,
	ocellus_slots_added: u8,
	donor_receipt_bytes: u8,
	cases_projected:     u32,
	refusals_verified:   u32,
	pos_lo_i64:          i64,
	pos_hi_i64:          i64,
	neg_lo_i64:          i64,
	neg_hi_i64:          i64,
	quiet_exact_zero:    u8,
	corr_quarantined:    u8,
	veto_provisional:    u8,
	all_ok:              u8,
	consult_folded_u32:  u32,
	reserved0:           [4]u8,
	checksum_crc32:      u32,
}
#assert(size_of(Ebs_Receipt_64) == 64)
#assert(align_of(Ebs_Receipt_64) == 64)
#assert(offset_of(Ebs_Receipt_64, checksum_crc32) == 60)

Ebs_State_64 :: struct #align(64) {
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
#assert(size_of(Ebs_State_64) == 64)
#assert(align_of(Ebs_State_64) == 64)

ebs_crc32_bytes :: proc "contextless" (data: []u8) -> u32 {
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

ebs_sha256_bytes :: proc(data: []u8) -> (out: [32]u8) {
	d := hash.hash_bytes(.SHA256, data)
	defer delete(d)
	copy(out[:], d)
	return out
}

ebs_hex32 :: proc "contextless" (d: [32]u8) -> (out: [64]u8) {
	HEX := [16]u8{'0','1','2','3','4','5','6','7','8','9','a','b','c','d','e','f'}
	for i in 0 ..< 32 {
		out[i * 2] = HEX[d[i] >> 4]
		out[i * 2 + 1] = HEX[d[i] & 0x0F]
	}
	return out
}

ebs_make_mother :: proc "contextless" (flags: u32) -> Ebs_Mother_64 {
	return Ebs_Mother_64{
		magic               = EBS_MAGIC,
		abi_version         = EBS_ABI_VERSION,
		flags               = flags,
		ocellus_slots_added = 0,
		ocellus_kind        = EBS_OCELLUS_KIND,
		donor_receipt_bytes = 64,
		seed_root           = 0x4542_535F_3230_3236,
	}
}
