package sk_nullarbor

import "core:crypto/hash"

SNB_MAGIC       :: u32(0x534E_4231) // "SNB1"
SNB_ABI_VERSION :: u32(0x0002_0500)

SNB_BELNAP_UNKNOWN   :: u8(0)
SNB_BELNAP_TRUE      :: u8(1)
SNB_BELNAP_FALSE     :: u8(2)
SNB_BELNAP_CONTESTED :: u8(3)

SNB_FLAG_CAMP2_OK    :: u32(1 << 0)
SNB_FLAG_ACOUST_OK   :: u32(1 << 1)
SNB_FLAG_MOLT_OK     :: u32(1 << 2)
SNB_FLAG_CANE_OK     :: u32(1 << 3)
SNB_FLAG_OCELLI_OK   :: u32(1 << 4)
SNB_FLAG_REFUSALS_OK :: u32(1 << 5)

Snb_Mother_64 :: struct #align(64) {
	magic:               u32,
	abi_version:         u32,
	flags:               u32,
	ocellus_slots_added: u32, // MUST remain 0
	donor_tag:           u8,
	camps_exercised:     u8,
	reserved0:           u16,
	c2_cells:            u32,
	c2_threads:          u32,
	ocelli_valid_cnt:    u32,
	ocelli_mirage_cnt:   u32,
	reserved1:           u32,
	seed_root:           u64,
	reserved2:           [16]u8,
}
#assert(size_of(Snb_Mother_64) == 64)
#assert(align_of(Snb_Mother_64) == 64)

Snb_Receipt_64 :: struct #align(64) {
	magic_ver:           u32,
	belnap:              u8,
	ocellus_slots_added: u8,
	all_ok:              u8,
	perm_invariance_ok:  u8,
	c2_splits:           u32,
	c2_contested:        u32,
	c2_pitons_recovered: u32,
	c2_trips:            u32,
	ac_volterra_d_act:   u32,
	ac_touch_splits:     u32,
	ac_linear_false:     u32,
	cane_perm_mism:      u32,
	cane_trips:          u32,
	ocelli_valid:        u32,
	ocelli_mirage:       u32,
	ocelli_baffle_drop:  u32,
	refusals_verified:   u32,
	checksum_crc32:      u32,
}
#assert(size_of(Snb_Receipt_64) == 64)
#assert(align_of(Snb_Receipt_64) == 64)

Snb_State_64 :: struct #align(64) {
	step_clk:            u64,
	flags:               u32,
	ocellus_slots_added: u32,
	checks_passed:       u32,
	refusals_seen:       u32,
	scars_accumulated:   u32,
	ocelli_s256_mism:    u32,
	all_ok:              u8,
	reserved0:           [7]u8,
	digest_lo:           u64,
	digest_hi:           u64,
	rng_state:           u64,
}
#assert(size_of(Snb_State_64) == 64)
#assert(align_of(Snb_State_64) == 64)

snb_crc32_bytes :: proc "contextless" (data: []u8) -> u32 {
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

snb_sha256_bytes :: proc(data: []u8) -> (out: [32]u8) {
	d := hash.hash_bytes(.SHA256, data)
	defer delete(d)
	copy(out[:], d)
	return out
}

snb_hex32 :: proc "contextless" (d: [32]u8) -> (out: [64]u8) {
	HEX := [16]u8{'0', '1', '2', '3', '4', '5', '6', '7', '8', '9', 'a', 'b', 'c', 'd', 'e', 'f'}
	for i in 0 ..< 32 {
		out[i * 2] = HEX[d[i] >> 4]
		out[i * 2 + 1] = HEX[d[i] & 0x0F]
	}
	return out
}

snb_make_mother :: proc "contextless" (flags, c2_cells, c2_threads, ocelli_valid, ocelli_mirage: u32) -> Snb_Mother_64 {
	return Snb_Mother_64{
		magic               = SNB_MAGIC,
		abi_version         = SNB_ABI_VERSION,
		flags               = flags,
		ocellus_slots_added = 0,
		donor_tag           = 11,
		camps_exercised     = 4,
		c2_cells            = c2_cells,
		c2_threads          = c2_threads,
		ocelli_valid_cnt    = ocelli_valid,
		ocelli_mirage_cnt   = ocelli_mirage,
		seed_root           = 0x534E_425F_3230_3236,
	}
}
