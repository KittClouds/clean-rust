package eye_fiber_time

import "core:crypto/hash"

EFT_MAGIC        :: u32(0x4546_5431) // "EFT1"
EFT_ABI_VERSION  :: u32(0x0002_0500)
EFT_OCELLUS_KIND :: u8(5)            // Ocellus_Kind.Fiber_Time

EFT_BELNAP_UNKNOWN   :: u8(0)
EFT_BELNAP_TRUE      :: u8(1)
EFT_BELNAP_FALSE     :: u8(2)
EFT_BELNAP_CONTESTED :: u8(3)

EFT_FLAG_AEGIS_OK  :: u32(1 << 0)
EFT_FLAG_ROPE_OK   :: u32(1 << 1)
EFT_FLAG_FATE_OK   :: u32(1 << 2)
EFT_FLAG_BANACH_OK :: u32(1 << 3)
EFT_FLAG_Q40_OK    :: u32(1 << 4)
EFT_FLAG_NB2_OK    :: u32(1 << 5)

Eft_Mother_64 :: struct #align(64) {
	magic:               u32,
	abi_version:         u32,
	flags:               u32,
	ocellus_slots_added: u32, // MUST remain 0!
	ocellus_kind:        u8,  // MUST be 5 (Fiber_Time)
	donor_receipt_bytes: u8,  // MUST be 64
	reserved0:           u16,
	seed_root:           u64,
	reserved1:           [32]u8,
}
#assert(size_of(Eft_Mother_64) == 64)
#assert(align_of(Eft_Mother_64) == 64)

Eft_Receipt_64 :: struct #align(64) {
	magic_ver:           u32,
	belnap:              u8,
	ocellus_kind:        u8,
	ocellus_slots_added: u8,
	donor_receipt_bytes: u8,
	cases_checked:       u32,
	refusals_verified:   u32,
	cow_nodes_after_1:   u32,
	fate_break_tick:     u32,
	q40_fast_mm:         u32,
	aegis_razor_ref:     u8,
	rope_immut_ok:       u8,
	banach_cert_ok:      u8,
	all_ok:              u8,
	r_classic_lo_bits:   u64,
	r_rest_lo_bits:      u64,
	lyap_h_safe_lo:      u64,
	reserved0:           [4]u8,
	checksum_crc32:      u32,
}
#assert(size_of(Eft_Receipt_64) == 64)
#assert(align_of(Eft_Receipt_64) == 64)
#assert(offset_of(Eft_Receipt_64, checksum_crc32) == 60)

Eft_State_64 :: struct #align(64) {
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
#assert(size_of(Eft_State_64) == 64)
#assert(align_of(Eft_State_64) == 64)

eft_crc32_bytes :: proc "contextless" (data: []u8) -> u32 {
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

eft_sha256_bytes :: proc(data: []u8) -> (out: [32]u8) {
	d := hash.hash_bytes(.SHA256, data)
	defer delete(d)
	copy(out[:], d)
	return out
}

eft_hex32 :: proc "contextless" (d: [32]u8) -> (out: [64]u8) {
	HEX := [16]u8{'0','1','2','3','4','5','6','7','8','9','a','b','c','d','e','f'}
	for i in 0 ..< 32 {
		out[i * 2] = HEX[d[i] >> 4]
		out[i * 2 + 1] = HEX[d[i] & 0x0F]
	}
	return out
}

eft_make_mother :: proc "contextless" (flags: u32) -> Eft_Mother_64 {
	return Eft_Mother_64{
		magic               = EFT_MAGIC,
		abi_version         = EFT_ABI_VERSION,
		flags               = flags,
		ocellus_slots_added = 0,
		ocellus_kind        = EFT_OCELLUS_KIND,
		donor_receipt_bytes = 64,
		seed_root           = 0x4546_545F_3230_3236,
	}
}
