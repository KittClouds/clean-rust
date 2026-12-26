package sk_aeon_forge

import "core:crypto/hash"

SAF_MAGIC       :: u32(0x5341_4631) // "SAF1"
SAF_ABI_VERSION :: u32(0x0002_0500)
SAF_TILE_ID     :: u8(5)

SAF_BELNAP_UNKNOWN   :: u8(0)
SAF_BELNAP_TRUE      :: u8(1)
SAF_BELNAP_FALSE     :: u8(2)
SAF_BELNAP_CONTESTED :: u8(3)

SAF_FLAG_AF1_OK     :: u32(1 << 0)
SAF_FLAG_AF2_OK     :: u32(1 << 1)
SAF_FLAG_AF3_OK     :: u32(1 << 2)
SAF_FLAG_REFUSAL_OK :: u32(1 << 3)

Saf_Mother_64 :: struct #align(64) {
	magic:               u32,
	abi_version:         u32,
	flags:               u32,
	ocellus_slots_added: u32, // MUST remain 0
	seed_root:           u64,
	tile_id:             u8,
	donor_count:         u8, // 3 (af1 + af2 + af3)
	reserved0:           u16,
	reserved1:           [36]u8,
}
#assert(size_of(Saf_Mother_64) == 64)
#assert(align_of(Saf_Mother_64) == 64)

Saf_Receipt_64 :: struct #align(64) {
	magic_ver:           u32, // 0..4
	belnap:              u8,  // 4
	ocellus_slots_added: u8,  // 5
	refusals_verified:   u8,  // 6
	all_ok:              u8,  // 7
	af1_perm_total:      u32, // 8..12
	af1_perm_r2_solved:  u32, // 12..16
	af1_perm_r3_solved:  u32, // 16..20
	af1_val_positions:   u32, // 20..24
	af1_val_errors:      u32, // 24..28
	af1_r2_over_r3_x10:  u32, // 28..32
	af2_tt_passed:       u32, // 32..36
	af2_tt_failed:       u32, // 36..40
	af2_small_miss:      u32, // 40..44
	af3_win_cost:        u32, // 44..48
	af3_cert_rows:       u32, // 48..52
	af3_ce_refused:      u32, // 52..56
	reserved0:           u32, // 56..60
	checksum_crc32:      u32, // 60..64
}
#assert(size_of(Saf_Receipt_64) == 64)
#assert(align_of(Saf_Receipt_64) == 64)
#assert(offset_of(Saf_Receipt_64, checksum_crc32) == 60)

Saf_State_64 :: struct #align(64) {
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
#assert(size_of(Saf_State_64) == 64)
#assert(align_of(Saf_State_64) == 64)

saf_crc32_bytes :: proc "contextless" (data: []u8) -> u32 {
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

saf_sha256_bytes :: proc(data: []u8) -> (out: [32]u8) {
	d := hash.hash_bytes(.SHA256, data)
	defer delete(d)
	copy(out[:], d)
	return out
}

saf_hex32 :: proc "contextless" (d: [32]u8) -> (out: [64]u8) {
	HEX := [16]u8{'0','1','2','3','4','5','6','7','8','9','a','b','c','d','e','f'}
	for i in 0 ..< 32 {
		out[i * 2] = HEX[d[i] >> 4]
		out[i * 2 + 1] = HEX[d[i] & 0x0F]
	}
	return out
}

saf_make_mother :: proc "contextless" (flags: u32) -> Saf_Mother_64 {
	return Saf_Mother_64{
		magic               = SAF_MAGIC,
		abi_version         = SAF_ABI_VERSION,
		flags               = flags,
		ocellus_slots_added = 0,
		seed_root           = 0x5341_465F_3230_3236,
		tile_id             = SAF_TILE_ID,
		donor_count         = 3,
	}
}
