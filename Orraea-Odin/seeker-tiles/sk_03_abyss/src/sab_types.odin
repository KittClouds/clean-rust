package sk_abyss

import "core:crypto/hash"

SAB_MAGIC       :: u32(0x5341_4231) // "SAB1"
SAB_ABI_VERSION :: u32(0x0002_0500)

SAB_BELNAP_UNKNOWN   :: u8(0)
SAB_BELNAP_TRUE      :: u8(1)
SAB_BELNAP_FALSE     :: u8(2)
SAB_BELNAP_CONTESTED :: u8(3)

SAB_FLAG_FIRST_STONE_OK :: u32(1 << 0)
SAB_FLAG_PHILOSOPHER_OK :: u32(1 << 1)
SAB_FLAG_LIGHTNING_OK   :: u32(1 << 2)
SAB_FLAG_SHAPE_BLIND_OK :: u32(1 << 3)
SAB_FLAG_CROWN_OK       :: u32(1 << 4)
SAB_FLAG_INTERR_OK      :: u32(1 << 5)
SAB_FLAG_SLEEP_ARCH_OK  :: u32(1 << 6)
SAB_FLAG_REFUSAL_OK     :: u32(1 << 7)

Sab_Mother_64 :: struct #align(64) {
	magic:               u32,
	abi_version:         u32,
	flags:               u32,
	ocellus_slots_added: u32, // MUST remain 0!
	ab_core_bytes:       u32,
	ab2_core_bytes:      u32,
	plotkin_m_bound:     u32,
	holdout_exact_cnt:   u32,
	seed_root:           u64,
	reserved0:           [24]u8,
}
#assert(size_of(Sab_Mother_64) == 64)
#assert(align_of(Sab_Mother_64) == 64)

Sab_Receipt_64 :: struct #align(64) {
	magic_ver:           u32,
	belnap:              u8,
	all_ok:              u8,
	ocellus_slots_added: u8,
	refusals_verified:   u8,
	ab1_holdout_exact:   u32,
	ab3_savings_pct_x10: u32,
	ab4_paired_ok_cnt:   u32,
	ab2_paley5_hollow:   u32,
	ab2_paley5_err1_ok:  u32,
	ab2_lin6_hollow:     u32,
	ab2_lin6_err2_unk:   u32,
	ab2_luz4_silent2:    u32,
	ab2_interr_rounds:   u32,
	ab2_interr_wtouch:   u32,
	ab2_iso_marg_homog:  u64,
	ab2_sleep_cert_dead: u16,
	ab2_sleep_awakened:  u16,
	checksum_crc32:      u32,
}
#assert(size_of(Sab_Receipt_64) == 64)
#assert(align_of(Sab_Receipt_64) == 64)
#assert(offset_of(Sab_Receipt_64, checksum_crc32) == 60)

Sab_State_64 :: struct #align(64) {
	step_clk:            u64,
	flags:               u32,
	ocellus_slots_added: u8,
	all_ok:              u8,
	reserved0:           u16,
	checks_passed:       u32,
	refusals_seen:       u32,
	last_digest_lo:      u64,
	last_digest_hi:      u64,
	rng_state:           u64,
	reserved1:           [16]u8,
}
#assert(size_of(Sab_State_64) == 64)
#assert(align_of(Sab_State_64) == 64)

sab_crc32_bytes :: proc "contextless" (data: []u8) -> u32 {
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

sab_sha256_bytes :: proc(data: []u8) -> (out: [32]u8) {
	d := hash.hash_bytes(.SHA256, data)
	defer delete(d)
	copy(out[:], d)
	return out
}

sab_hex32 :: proc "contextless" (d: [32]u8) -> (out: [64]u8) {
	HEX := [16]u8{'0','1','2','3','4','5','6','7','8','9','a','b','c','d','e','f'}
	for i in 0 ..< 32 {
		out[i * 2] = HEX[d[i] >> 4]
		out[i * 2 + 1] = HEX[d[i] & 0x0F]
	}
	return out
}

sab_make_mother :: proc "contextless" (flags, ab_core_bytes, ab2_core_bytes, plotkin_m_bound, holdout_exact_cnt: u32) -> Sab_Mother_64 {
	return Sab_Mother_64{
		magic               = SAB_MAGIC,
		abi_version         = SAB_ABI_VERSION,
		flags               = flags,
		ocellus_slots_added = 0,
		ab_core_bytes       = ab_core_bytes,
		ab2_core_bytes      = ab2_core_bytes,
		plotkin_m_bound     = plotkin_m_bound,
		holdout_exact_cnt   = holdout_exact_cnt,
		seed_root           = 0x5341_425F_3230_3236,
	}
}
