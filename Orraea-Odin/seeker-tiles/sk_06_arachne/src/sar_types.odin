package sk_arachne

import "core:crypto/hash"

SAR_MAGIC       :: u32(0x5341_5231) // "SAR1"
SAR_ABI_VERSION :: u32(0x0002_0500)
SAR_TILE_ID     :: u8(6)

SAR_BELNAP_UNKNOWN   :: u8(0)
SAR_BELNAP_TRUE      :: u8(1)
SAR_BELNAP_FALSE     :: u8(2)
SAR_BELNAP_CONTESTED :: u8(3)

SAR_FLAG_WAVEFRONT_OK :: u32(1 << 0)
SAR_FLAG_MOVEMENT_OK  :: u32(1 << 1)
SAR_FLAG_SILK_RIM_OK  :: u32(1 << 2)
SAR_FLAG_REFUSAL_OK   :: u32(1 << 3)

Sar_Mother_64 :: struct #align(64) {
	magic:               u32,
	abi_version:         u32,
	flags:               u32,
	ocellus_slots_added: u32, // MUST remain 0
	seed_root:           u64,
	tile_id:             u8,
	donor_count:         u8,
	reserved0:           u16,
	reserved1:           [36]u8,
}
#assert(size_of(Sar_Mother_64) == 64)
#assert(align_of(Sar_Mother_64) == 64)

Sar_Receipt_64 :: struct #align(64) {
	magic_ver:           u32, // 0..4
	belnap:              u8,  // 4
	ocellus_slots_added: u8,  // 5
	refusals_verified:   u8,  // 6
	all_ok:              u8,  // 7
	wf_kind_violations:  u32, // 8..12
	wf_c_phys_mutations: u32, // 12..16
	wf_rand_graphs:      u32, // 16..20
	wf_lex_false_excl:   u32, // 20..24
	wf_p4_false_excl:    u32, // 24..28
	mv_hub_ht_deg24:     u32, // 28..32
	mv_grid128_mm:       u32, // 32..36
	mv_grid128_touch100: u32, // 36..40
	mv_asc2_repaired:    u32, // 40..44
	mv_asc2_unresolved:  u32, // 44..48
	sr_obligation_pins:  u32, // 48..52
	sr_refusals_ok:      u32, // 52..56
	wf_bwd_pops:         u32, // 56..60
	checksum_crc32:      u32, // 60..64
}
#assert(size_of(Sar_Receipt_64) == 64)
#assert(align_of(Sar_Receipt_64) == 64)
#assert(offset_of(Sar_Receipt_64, checksum_crc32) == 60)

Sar_State_64 :: struct #align(64) {
	step_clk:       u64,
	flags:          u32,
	checks_passed:  u32,
	refusals_seen:  u32,
	all_ok:         u8,
	reserved0:      [3]u8,
	last_digest_lo: u64,
	last_digest_hi: u64,
	rng_state:      u64,
	reserved1:      [16]u8,
}
#assert(size_of(Sar_State_64) == 64)
#assert(align_of(Sar_State_64) == 64)

sar_crc32_bytes :: proc "contextless" (data: []u8) -> u32 {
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

sar_sha256_bytes :: proc(data: []u8) -> (out: [32]u8) {
	d := hash.hash_bytes(.SHA256, data)
	defer delete(d)
	copy(out[:], d)
	return out
}

sar_hex32 :: proc "contextless" (d: [32]u8) -> (out: [64]u8) {
	HEX := [16]u8{'0','1','2','3','4','5','6','7','8','9','a','b','c','d','e','f'}
	for i in 0 ..< 32 {
		out[i * 2] = HEX[d[i] >> 4]
		out[i * 2 + 1] = HEX[d[i] & 0x0F]
	}
	return out
}

sar_make_mother :: proc "contextless" (flags: u32) -> Sar_Mother_64 {
	return Sar_Mother_64{
		magic               = SAR_MAGIC,
		abi_version         = SAR_ABI_VERSION,
		flags               = flags,
		ocellus_slots_added = 0,
		seed_root           = 0x5341_525F_3230_3236,
		tile_id             = SAR_TILE_ID,
		donor_count         = 1,
	}
}
