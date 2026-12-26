package axon_tile

// ============================================================================
// AXON Tile (axon-tile-a001) · Bare-Metal Zero-Float 64B Living Bus ABI
// Exact #assert-verified cache-line structs, zero float, zero `do`, zero div.
// ============================================================================

import "base:intrinsics"
import "core:crypto/sha2"

AXT_MAGIC    :: u32(0x4158_4F4E) // "AXON"
AXT_ABI_VER  :: u32(1)
AXT_RING_CAP :: 64
AXT_RING_MSK :: u32(AXT_RING_CAP - 1)
AXT_WINDOW_W :: 64
AXT_GAP_TTL  :: u32(16)
AXT_MAX_NODE :: 16
AXT_NUM_VC   :: 3

AXT_LF_AMBIGUOUS :: u16(1 << 0)
AXT_LF_CYCLE_HIT :: u16(1 << 1)
AXT_LF_QUIESCED  :: u16(1 << 2)
AXT_LF_FENCED    :: u16(1 << 3)

AXT_BELNAP_UNKNOWN   :: u8(0)
AXT_BELNAP_TRUE      :: u8(1)
AXT_BELNAP_FALSE     :: u8(2)
AXT_BELNAP_CONTESTED :: u8(3)

Axon_Op_Kind :: enum u8 {
	Data    = 0,
	Graft   = 1,
	Detach  = 2,
	Quiesce = 3,
	Wake    = 4,
	Fence   = 5,
}

Axon_Window_16 :: struct {
	base_seq   : u32,
	gap_age    : u16,
	gap_skips  : u16,
	bitmap_u64 : u64,
}
#assert(size_of(Axon_Window_16) == 16)

Axon_Lineage_16 :: struct {
	root_mask : u64,
	epoch     : u32,
	flags     : u16,
	hops      : u16,
}
#assert(size_of(Axon_Lineage_16) == 16)

// Exact 64 B (1 cache line) bus event frame — zero dead padding bytes
Axon_Event_64 :: struct #align(64) {
	seq       : u32,             // 0..4
	epoch     : u32,             // 4..8
	root_mask : u64,             // 8..16
	payload   : [2]i64,          // 16..32
	src_id    : u16,             // 32..34
	dst_id    : u16,             // 34..36
	vc        : u8,              // 36
	op        : Axon_Op_Kind,    // 37
	belnap    : u8,              // 38
	hops      : u8,              // 39
	flags     : u16,             // 40..42
	reserved0 : u16,             // 42..44
	crc32     : u32,             // 44..48
	tag_u64   : u64,             // 48..56
	lin_epoch : u32,             // 56..60
	lin_flags : u16,             // 60..62
	reserved1 : u16,             // 62..64
}
#assert(size_of(Axon_Event_64) == 64 && align_of(Axon_Event_64) == 64)

Axon_Mother_64 :: struct #align(64) {
	magic               : u32,
	abi_version         : u32,
	ocellus_slots_added : u32, // MUST remain 0
	num_vcs             : u16, // 3
	max_nodes           : u16, // 16
	ring_cap            : u32, // 64
	gap_ttl             : u32, // 16
	seed_root           : u64,
	reserved            : [32]u8,
}
#assert(size_of(Axon_Mother_64) == 64 && align_of(Axon_Mother_64) == 64)

Axon_State_64 :: struct #align(64) {
	live_epoch       : u32,
	active_mask      : u16,
	quiesced_mask    : u16,
	delivered_total  : u64,
	dropped_total    : u64,
	dedup_hits       : u64,
	ambiguous_abst   : u64,
	dormant_bw_bytes : u64,
	fence_rejects    : u32,
	gap_skips        : u32,
	deadlocks        : u32,
	credit_viols     : u32,
}
#assert(size_of(Axon_State_64) == 64 && align_of(Axon_State_64) == 64)

Axon_Receipt_64 :: struct #align(64) {
	magic             : u32,
	abi_version       : u32,
	belnap            : u8,
	winner_transport  : u8, // 0=SPSC, 1=MPSC, 2=3VC_XBar
	reserved0         : u16,
	spsc_delivered    : u32,
	mpsc_delivered    : u32,
	xbar_delivered    : u32,
	xbar_deadlocks    : u32,
	xbar_drops        : u32,
	credit_viols      : u32,
	dormant_bw_bytes  : u32,
	wrap_accept_ok    : u32,
	lin_cycle_dedup   : u32,
	lin_ambig_abstain : u32,
	fence_stale_rej   : u32,
	plastic_ops_ok    : u32,
	checksum_crc32    : u32,
}
#assert(size_of(Axon_Receipt_64) == 64 && align_of(Axon_Receipt_64) == 64)

axt_pop64 :: #force_inline proc "contextless" (x: u64) -> int {
	return int(intrinsics.count_ones(x))
}

axt_crc32 :: proc "contextless" (data: []u8) -> u32 {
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

axt_seal_event :: proc "contextless" (ev: ^Axon_Event_64) {
	ev.crc32 = 0
	raw := ([^]u8)(ev)[:64]
	ev.crc32 = axt_crc32(raw[0:44])
}

axt_verify_event :: proc "contextless" (ev: ^Axon_Event_64) -> bool {
	raw := ([^]u8)(ev)[:64]
	return ev.crc32 == axt_crc32(raw[0:44])
}

axt_sha256_bytes :: proc(data: []u8) -> (out: [32]u8) {
	ctx: sha2.Context_256
	sha2.init_256(&ctx)
	if len(data) > 0 { sha2.update(&ctx, data) }
	sha2.final(&ctx, out[:])
	return out
}

axt_hex32 :: proc "contextless" (d: [32]u8) -> (hex: [64]u8) {
	alpha := "0123456789abcdef"
	for i in 0 ..< 32 {
		hex[i * 2]     = alpha[d[i] >> 4]
		hex[i * 2 + 1] = alpha[d[i] & 0xF]
	}
	return hex
}
