package sk_exuvia

import "core:crypto/hash"

SEX_MAGIC       :: u32(0x5345_5831) // "SEX1"
SEX_ABI_VERSION :: u32(0x0002_0500)
SEX_TILE_ID     :: u8(7)

SEX_BELNAP_UNKNOWN   :: u8(0)
SEX_BELNAP_TRUE      :: u8(1)
SEX_BELNAP_FALSE     :: u8(2)
SEX_BELNAP_CONTESTED :: u8(3)

SEX_FLAG_APORIA_OK   :: u32(1 << 0)
SEX_FLAG_CHORUS_OK   :: u32(1 << 1)
SEX_FLAG_DARK_ABI_OK :: u32(1 << 2)
SEX_FLAG_EBCH_OK     :: u32(1 << 3)
SEX_FLAG_DEVOUR_OK   :: u32(1 << 4)
SEX_FLAG_PLUCK_OK    :: u32(1 << 5)
SEX_FLAG_REFUSAL_OK  :: u32(1 << 6)

Sex_Mother_64 :: struct #align(64) {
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
#assert(size_of(Sex_Mother_64) == 64)
#assert(align_of(Sex_Mother_64) == 64)

Sex_Receipt_64 :: struct #align(64) {
	magic_ver:            u32, // 0..4
	belnap:               u8,  // 4
	ocellus_slots_added:  u8,  // 5
	refusals_verified:    u8,  // 6
	all_ok:               u8,  // 7
	chorus_max_skins:     u32, // 8..12
	chorus_contam:        u32, // 12..16
	dark_abi_secret_div:  u32, // 16..20
	ebch_rom_bytes:       u32, // 20..24
	ebch_k1_5_cancel:     u32, // 24..28
	ebch_k_le_2_ok:       u32, // 28..32
	ebch_latches_ok:      u32, // 32..36
	aporia_ec2_qb_gain:   u32, // 36..40
	devour_max_macros:    u32, // 40..44
	devour_stale_commits: u32, // 44..48
	pluck_max_passports:  u32, // 48..52
	pluck_foil_trips:     u32, // 52..56
	ebch_k1_5_subsets:    u32, // 56..60
	checksum_crc32:       u32, // 60..64
}
#assert(size_of(Sex_Receipt_64) == 64)
#assert(align_of(Sex_Receipt_64) == 64)
#assert(offset_of(Sex_Receipt_64, checksum_crc32) == 60)

Sex_State_64 :: struct #align(64) {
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
#assert(size_of(Sex_State_64) == 64)
#assert(align_of(Sex_State_64) == 64)

sex_crc32_bytes :: proc "contextless" (data: []u8) -> u32 {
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

sex_sha256_bytes :: proc(data: []u8) -> (out: [32]u8) {
	d := hash.hash_bytes(.SHA256, data)
	defer delete(d)
	copy(out[:], d)
	return out
}

sex_hex32 :: proc "contextless" (d: [32]u8) -> (out: [64]u8) {
	HEX := [16]u8{'0','1','2','3','4','5','6','7','8','9','a','b','c','d','e','f'}
	for i in 0 ..< 32 {
		out[i * 2] = HEX[d[i] >> 4]
		out[i * 2 + 1] = HEX[d[i] & 0x0F]
	}
	return out
}

sex_make_mother :: proc "contextless" (flags: u32) -> Sex_Mother_64 {
	return Sex_Mother_64{
		magic               = SEX_MAGIC,
		abi_version         = SEX_ABI_VERSION,
		flags               = flags,
		ocellus_slots_added = 0,
		seed_root           = 0x5345_585F_3230_3236,
		tile_id             = SEX_TILE_ID,
		donor_count         = 1,
	}
}
