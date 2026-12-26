package sk_praxis

import "core:crypto/hash"

SPX_MAGIC       :: u32(0x5350_5831) // "SPX1"
SPX_ABI_VERSION :: u32(0x0002_0500)

SPX_BELNAP_UNKNOWN   :: u8(0)
SPX_BELNAP_TRUE      :: u8(1)
SPX_BELNAP_FALSE     :: u8(2)
SPX_BELNAP_CONTESTED :: u8(3)

SPX_FLAG_CANON_OK    :: u32(1 << 0)
SPX_FLAG_GUARD_OK    :: u32(1 << 1)
SPX_FLAG_SHELVES_OK  :: u32(1 << 2)
SPX_FLAG_DECIDE_OK   :: u32(1 << 3)
SPX_FLAG_ANAMN_OK    :: u32(1 << 4)
SPX_FLAG_REFUSALS_OK :: u32(1 << 5)

Spx_Mother_64 :: struct #align(64) {
	magic:               u32,
	abi_version:         u32,
	flags:               u32,
	ocellus_slots_added: u32, // MUST remain 0
	donor_tag:           u8,
	max_ess_nodes:       u8,
	ir_node_budget:      u16,
	fuzz_dags_checked:   u32,
	constitutional_cap:  u32,
	parity_popcnt:       u32,
	seed_root:           u64,
	reserved0:           [24]u8,
}
#assert(size_of(Spx_Mother_64) == 64)
#assert(align_of(Spx_Mother_64) == 64)

Spx_Receipt_64 :: struct #align(64) {
	magic_ver:             u32,
	belnap:                u8,
	ocellus_slots_added:   u8,
	all_ok:                u8,
	empty_support_ok:      u8,
	canon_mismatches:      u32,
	parity_errors:         u32,
	po_false_admissions:   u32,
	fuzz_violations:       u32,
	chain_l1_credit:       i32,
	dual_survivor_credit:  i32,
	d1_chosen_id:          u32,
	trace_comm_violations: u32,
	stale_resurrections:   u32,
	tombstone_cd1:         u32,
	tombstone_cd2:         u32,
	constitutional_blocks: u32,
	refusals_verified:     u32,
	checksum_crc32:        u32,
}
#assert(size_of(Spx_Receipt_64) == 64)
#assert(align_of(Spx_Receipt_64) == 64)

Spx_State_64 :: struct #align(64) {
	step_clk:            u64,
	flags:               u32,
	ocellus_slots_added: u32,
	checks_passed:       u32,
	refusals_seen:       u32,
	pathological_max:    u32,
	random_max:          u32,
	all_ok:              u8,
	reserved0:           [7]u8,
	digest_lo:           u64,
	digest_hi:           u64,
	rng_state:           u64,
}
#assert(size_of(Spx_State_64) == 64)
#assert(align_of(Spx_State_64) == 64)

spx_crc32_bytes :: proc "contextless" (data: []u8) -> u32 {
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

spx_sha256_bytes :: proc(data: []u8) -> (out: [32]u8) {
	d := hash.hash_bytes(.SHA256, data)
	defer delete(d)
	copy(out[:], d)
	return out
}

spx_hex32 :: proc "contextless" (d: [32]u8) -> (out: [64]u8) {
	HEX := [16]u8{'0', '1', '2', '3', '4', '5', '6', '7', '8', '9', 'a', 'b', 'c', 'd', 'e', 'f'}
	for i in 0 ..< 32 {
		out[i * 2] = HEX[d[i] >> 4]
		out[i * 2 + 1] = HEX[d[i] & 0x0F]
	}
	return out
}

spx_make_mother :: proc "contextless" (flags, fuzz_dags, const_cap, popcnt: u32) -> Spx_Mother_64 {
	return Spx_Mother_64{
		magic               = SPX_MAGIC,
		abi_version         = SPX_ABI_VERSION,
		flags               = flags,
		ocellus_slots_added = 0,
		donor_tag           = 9,
		max_ess_nodes       = 8,
		ir_node_budget      = 96,
		fuzz_dags_checked   = fuzz_dags,
		constitutional_cap  = const_cap,
		parity_popcnt       = popcnt,
		seed_root           = 0x5350_585F_3230_3236,
	}
}
