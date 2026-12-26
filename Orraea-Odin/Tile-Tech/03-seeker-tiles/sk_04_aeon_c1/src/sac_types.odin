package sk_aeon_c1

import "core:crypto/hash"

SAC_MAGIC       :: u32(0x5341_4331) // "SAC1"
SAC_ABI_VERSION :: u32(0x0002_0500)
SAC_TILE_ID     :: u8(4)

SAC_BELNAP_UNKNOWN   :: u8(0)
SAC_BELNAP_TRUE      :: u8(1)
SAC_BELNAP_FALSE     :: u8(2)
SAC_BELNAP_CONTESTED :: u8(3)

SAC_FLAG_CLOCKS_OK    :: u32(1 << 0)
SAC_FLAG_MEMORY_OK    :: u32(1 << 1)
SAC_FLAG_SENTINEL_OK  :: u32(1 << 2)
SAC_FLAG_STILLNESS_OK :: u32(1 << 3)
SAC_FLAG_REFUSAL_OK   :: u32(1 << 4)

Sac_Mother_64 :: struct #align(64) {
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
#assert(size_of(Sac_Mother_64) == 64)
#assert(align_of(Sac_Mother_64) == 64)

Sac_Receipt_64 :: struct #align(64) {
	magic_ver:             u32, // 0..4
	belnap:                u8,  // 4
	ocellus_slots_added:   u8,  // 5
	refusals_verified:     u8,  // 6
	all_ok:                u8,  // 7
	clocks_total_configs:  u32, // 8..12
	clocks_s2_errors:      u32, // 12..16
	clocks_s6_errors:      u32, // 16..20
	clocks_ilv_errors:     u32, // 20..24
	clocks_fw60_errors:    u32, // 24..28
	clocks_noise1_maj_err: u32, // 28..32
	sentinel_ung_deaths:   u32, // 32..36
	sentinel_tg_deaths:    u32, // 36..40
	stillness_idtc_deaths: u32, // 40..44
	mem_exp1_viols:        u32, // 44..48
	mem_exp2_lost:         u32, // 48..52
	mem_exp4_consq_deaths: u32, // 52..56
	mem_exp4_recon_deaths: u32, // 56..60
	checksum_crc32:        u32, // 60..64
}
#assert(size_of(Sac_Receipt_64) == 64)
#assert(align_of(Sac_Receipt_64) == 64)
#assert(offset_of(Sac_Receipt_64, checksum_crc32) == 60)

Sac_State_64 :: struct #align(64) {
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
#assert(size_of(Sac_State_64) == 64)
#assert(align_of(Sac_State_64) == 64)

sac_crc32_bytes :: proc "contextless" (data: []u8) -> u32 {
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

sac_sha256_bytes :: proc(data: []u8) -> (out: [32]u8) {
	d := hash.hash_bytes(.SHA256, data)
	defer delete(d)
	copy(out[:], d)
	return out
}

sac_hex32 :: proc "contextless" (d: [32]u8) -> (out: [64]u8) {
	HEX := [16]u8{'0','1','2','3','4','5','6','7','8','9','a','b','c','d','e','f'}
	for i in 0 ..< 32 {
		out[i * 2] = HEX[d[i] >> 4]
		out[i * 2 + 1] = HEX[d[i] & 0x0F]
	}
	return out
}

sac_make_mother :: proc "contextless" (flags: u32) -> Sac_Mother_64 {
	return Sac_Mother_64{
		magic               = SAC_MAGIC,
		abi_version         = SAC_ABI_VERSION,
		flags               = flags,
		ocellus_slots_added = 0,
		seed_root           = 0x5341_435F_3230_3236,
		tile_id             = SAC_TILE_ID,
		donor_count         = 1,
	}
}
