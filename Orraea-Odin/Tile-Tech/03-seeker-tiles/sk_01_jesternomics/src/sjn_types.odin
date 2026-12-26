package sk_jesternomics

import "core:crypto/hash"

SJN_MAGIC       :: u32(0x534A_4E31) // "SJN1"
SJN_ABI_VERSION :: u32(0x0002_0500)

SJN_BELNAP_UNKNOWN   :: u8(0)
SJN_BELNAP_TRUE      :: u8(1)
SJN_BELNAP_FALSE     :: u8(2)
SJN_BELNAP_CONTESTED :: u8(3)

SJN_FLAG_J02B_OK    :: u32(1 << 0)
SJN_FLAG_J03_OK     :: u32(1 << 1)
SJN_FLAG_J04_J05_OK :: u32(1 << 2)
SJN_FLAG_WARPER_OK  :: u32(1 << 3)
SJN_FLAG_J06_OK     :: u32(1 << 4)
SJN_FLAG_SHOCK_OK   :: u32(1 << 5)
SJN_FLAG_REFUSAL_OK :: u32(1 << 6)

Sjn_Mother_64 :: struct #align(64) {
	magic:               u32,
	abi_version:         u32,
	flags:               u32,
	ocellus_slots_added: u32, // MUST remain 0!
	jn_core_bytes:       u32,
	jn2_core_bytes:      u32,
	total_targets:       u32,
	deep_total:          u32,
	seed_root:           u64,
	reserved0:           [24]u8,
}
#assert(size_of(Sjn_Mother_64) == 64)
#assert(align_of(Sjn_Mother_64) == 64)

Sjn_Receipt_64 :: struct #align(64) {
	magic_ver:           u32,
	belnap:              u8,
	all_ok:              u8,
	ocellus_slots_added: u8,
	refusals_verified:   u8,
	j02b_unified_tot:    u32,
	j02b_last_only_miss: u32,
	j03_perm_mismatch:   u32,
	j03_recon_err:       u32,
	j03_select_k2:       u32,
	j03_fourth_k3:       u32,
	jn2_deep_solved:     u32,
	jn2_combined_270:    u32,
	jn2_recover_errors:  u32,
	jn2_j06_errors:      u32,
	jn_molt_cost:        u64,
	jn2_shock_cost:      u32,
	checksum_crc32:      u32,
}
#assert(size_of(Sjn_Receipt_64) == 64)
#assert(align_of(Sjn_Receipt_64) == 64)
#assert(offset_of(Sjn_Receipt_64, checksum_crc32) == 60)

Sjn_State_64 :: struct #align(64) {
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
#assert(size_of(Sjn_State_64) == 64)
#assert(align_of(Sjn_State_64) == 64)

sjn_crc32_bytes :: proc "contextless" (data: []u8) -> u32 {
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

sjn_sha256_bytes :: proc(data: []u8) -> (out: [32]u8) {
	d := hash.hash_bytes(.SHA256, data)
	defer delete(d)
	copy(out[:], d)
	return out
}

sjn_hex32 :: proc "contextless" (d: [32]u8) -> (out: [64]u8) {
	HEX := [16]u8{'0','1','2','3','4','5','6','7','8','9','a','b','c','d','e','f'}
	for i in 0 ..< 32 {
		out[i * 2] = HEX[d[i] >> 4]
		out[i * 2 + 1] = HEX[d[i] & 0x0F]
	}
	return out
}

sjn_make_mother :: proc "contextless" (flags, jn_core_bytes, jn2_core_bytes, total_targets, deep_total: u32) -> Sjn_Mother_64 {
	return Sjn_Mother_64{
		magic               = SJN_MAGIC,
		abi_version         = SJN_ABI_VERSION,
		flags               = flags,
		ocellus_slots_added = 0,
		jn_core_bytes       = jn_core_bytes,
		jn2_core_bytes      = jn2_core_bytes,
		total_targets       = total_targets,
		deep_total          = deep_total,
		seed_root           = 0x534A_4E5F_3230_3236,
	}
}
