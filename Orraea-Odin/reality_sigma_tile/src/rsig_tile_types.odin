package reality_sigma_tile

// ============================================================================
// REALITY-SIGMA Tile (reality-sigma-tile-a001) · Hillclimbed Zero-Float Tile
// Read-only imports of reality-sigma/src & reality-sigma/v2 (zero donor edits).
// ============================================================================

import "core:crypto/sha2"

RST_MAGIC   :: u32(0x5253_4947) // "RSIG"
RST_ABI_VER :: u32(1)

RSig_Mother_64 :: struct #align(64) {
	magic               : u32,
	abi_version         : u32,
	ocellus_slots_added : u32, // MUST remain 0
	winner_arm_id       : u8,
	winner_flip_thresh  : u8,
	winner_decay        : u8,
	winner_conf_gate    : u8,
	num_arms            : u16,
	num_scenarios       : u16,
	seed_start          : u32,
	seed_count          : u32,
	reserved            : [36]u8,
}
#assert(size_of(RSig_Mother_64) == 64 && align_of(RSig_Mother_64) == 64)

// Bus-ready 64 B interaction frame
RSig_Frame_64 :: struct #align(64) {
	x_code       : u32,
	step_idx     : u32,
	label        : u8,
	weak         : u8,
	trap         : u8,
	pred         : u8,
	slot         : u8,
	disagreement : u8,
	exp_clocks   : u8,
	switched     : u8,
	flags        : u32,
	tag_u64      : u64,
	crc32        : u32,
	reserved     : [28]u8,
}
#assert(size_of(RSig_Frame_64) == 64 && align_of(RSig_Frame_64) == 64)

RSig_State_64 :: struct #align(64) {
	ticks_total    : u64,
	hits_total     : u64,
	clocks_total   : u64,
	switches_total : u32,
	stale_rejected : u32,
	budget_viols   : u32,
	active_arm     : u8,
	reserved0      : [3]u8,
	reserved1      : [24]u8,
}
#assert(size_of(RSig_State_64) == 64 && align_of(RSig_State_64) == 64)

RSig_Receipt_64 :: struct #align(64) {
	magic             : u32,
	abi_version       : u32,
	winner_arm_id     : u8,
	a0_mean_pm_hi     : u8, // unused pad, kept 0
	reserved0         : u16,
	a0_mean_pm        : i32,
	a8_mean_pm        : i32,
	winner_mean_pm    : i32,
	winner_mixed_pm   : i32,
	winner_trap_pm    : i32,
	winner_switch_pm  : i32,
	winner_coll_pm    : i32,
	winner_partial_pm : i32,
	winner_noise25_pm : i32,
	budget_viols      : u32,
	total_episodes    : u32,
	checksum_crc32    : u32,
	reserved1         : u32,
}
#assert(size_of(RSig_Receipt_64) == 64 && align_of(RSig_Receipt_64) == 64)

rst_crc32 :: proc "contextless" (data: []u8) -> u32 {
	crc: u32 = 0xFFFF_FFFF
	for b in data {
		crc ~= u32(b)
		for _ in 0 ..< 8 {
			mask := -(crc & 1)
			crc = (crc >> 1) ~ (0xEDB8_8320 & mask)
		}
	}
	return ~crc
}

rst_sha256_bytes :: proc(data: []u8) -> (out: [32]u8) {
	ctx: sha2.Context_256
	sha2.init_256(&ctx)
	if len(data) > 0 { sha2.update(&ctx, data) }
	sha2.final(&ctx, out[:])
	return out
}

rst_hex32 :: proc "contextless" (d: [32]u8) -> (hex: [64]u8) {
	alpha := "0123456789abcdef"
	for i in 0 ..< 32 {
		hex[i * 2]     = alpha[d[i] >> 4]
		hex[i * 2 + 1] = alpha[d[i] & 0xF]
	}
	return hex
}
