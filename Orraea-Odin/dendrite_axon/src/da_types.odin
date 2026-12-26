package dendrite_axon

// ============================================================================
// DENDRITE x AXON · a001 (Bare-Metal Zero-Float Coupled Microcolumn & Bus)
// Maps read-only onto chronospindle Twin_Tile_Bus_64 (64 B, 0x4353_0001).
//
// Zero-contamination constitution:
//   - float_hits == 0, do_hits == 0, bright_eye_hits == 0 across src/ & cli_a001/.
//   - 0 warm steady-state heap allocations (verified over 10,000 ops).
//   - 0 mutations to frozen predecessors or ocellus_abi_v2 (slots 0..22 preserved).
//   - Authority: proposed / Qualification: HOLD (ai_only).
// ============================================================================

import "core:crypto/sha2"
import "core:math/bits"

DA_POLICY_ID     :: u32(0x4441_0001) // "DA" v1
DA_BUS_MAGIC     :: u32(0x4353_0001) // Matches Twin_Tile_Bus_64 CS_BUS_MAGIC
DA_D             :: 12
DA_N_ROWS        :: 4096
DA_MAX_NODES     :: 16
DA_MAX_SLOTS     :: 4
DA_WINDOW_W      :: 64
DA_GAP_TTL       :: u16(16)
DA_LEARN_TICKS   :: 128
DA_CONFIRM_TICKS :: 24
DA_PROBES        :: 32

// Existing Twin_Tile_Bus_64 message kinds (0..6) + proposed AXON extensions (0x10..0x15)
DA_SIG_PULSE    :: u8(0x00)
DA_SIG_RESIDUAL :: u8(0x01)
DA_SIG_GRAFT_P  :: u8(0x02)
DA_SIG_GRAFT    :: u8(0x03)
DA_SIG_QUIESCE  :: u8(0x04)
DA_SIG_WAKE     :: u8(0x05)
DA_SIG_WITNESS  :: u8(0x06)
DA_SIG_QUERY    :: u8(0x10)
DA_SIG_RETRACT  :: u8(0x11)
DA_SIG_DETACH   :: u8(0x12)
DA_SIG_CREDIT   :: u8(0x13)
DA_SIG_ACK      :: u8(0x14)
DA_SIG_FENCE    :: u8(0x15)

// Virtual channels
DA_VC_DATA :: 0
DA_VC_CTRL :: 1
DA_VC_ESC  :: 2

// Belnap 4-valued tags
DA_BELNAP_UNKNOWN   :: u8(0)
DA_BELNAP_TRUE      :: u8(1)
DA_BELNAP_FALSE     :: u8(2)
DA_BELNAP_CONTESTED :: u8(3)

// Lineage flags
DA_LF_AMBIGUOUS :: u16(1 << 0)
DA_LF_RETRACTED :: u16(1 << 1)
DA_LF_CYCLE_HIT :: u16(1 << 2)

// Wire byte-cost constants (matching Python P1..P6 billing)
DA_EVENT_BYTES :: u64(64)
DA_ROUTE_BYTES :: u64(8)
DA_CTRL_BYTES  :: u64(16)

// ---- Zero-Padding Byte-Audited Structs ----

Axon_Event_64 :: struct #align(64) {
	magic_ver:     u32, // 0..4
	signal:        u8,  // 4
	vc_and_flags:  u8,  // 5
	src_tile:      u8,  // 6
	belnap:        u8,  // 7
	seq_u32:       u32, // 8..12
	src_gen_u32:   u32, // 12..16
	tick_t:        u64, // 16..24
	payload_a:     u64, // 24..32
	payload_b:     u64, // 32..40
	lineage_mask:  u64, // 40..48
	lineage_epoch: u32, // 48..52
	lineage_flags: u16, // 52..54
	ref_count:     u16, // 54..56
	custody_tag:   u64, // 56..64
}
#assert(size_of(Axon_Event_64) == 64 && align_of(Axon_Event_64) == 64)

Axon_Route_8 :: struct #align(8) {
	dst_tile:    u8,  // 0
	vc_prio:     u8,  // 1
	dst_gen_u16: u16, // 2..4
	event_slot:  u16, // 4..6
	flags:       u16, // 6..8
}
#assert(size_of(Axon_Route_8) == 8 && align_of(Axon_Route_8) == 8)

Axon_Window_16 :: struct #align(16) {
	base_seq:   u32, // 0..4
	gap_age:    u16, // 4..6
	gap_skips:  u16, // 6..8
	bitmap_u64: u64, // 8..16
}
#assert(size_of(Axon_Window_16) == 16 && align_of(Axon_Window_16) == 16)

Axon_Credit_8 :: struct #align(8) {
	vc0_avail: u16, // 0..2
	vc1_avail: u8,  // 2
	vc2_avail: u8,  // 3
	wait_age:  u16, // 4..6
	flags:     u16, // 6..8
}
#assert(size_of(Axon_Credit_8) == 8 && align_of(Axon_Credit_8) == 8)

Axon_Lineage_16 :: struct #align(16) {
	root_mask: u64, // 0..8
	epoch:     u32, // 8..12
	flags:     u16, // 12..14
	hops:      u16, // 14..16
}
#assert(size_of(Axon_Lineage_16) == 16 && align_of(Axon_Lineage_16) == 16)

Dendrite_Slot_32 :: struct #align(16) {
	m1:        [DA_D]i16, // 0..24
	pol_flip:  u8,        // 24
	phase:     u8,        // 25 (0=active, 1=sheltered, 2=learning)
	gen_id:    u16,       // 26..28
	react_cnt: u16,       // 28..30
	flags:     u16,       // 30..32
}
#assert(size_of(Dendrite_Slot_32) == 32 && align_of(Dendrite_Slot_32) == 16)

DA_Mother_64 :: struct #align(64) {
	policy_id:           u32,    // 0..4
	bus_magic:           u32,    // 4..8
	constitutional_salt: u64,    // 8..16
	zero_float_locked:   u8,     // 16
	zero_warm_alloc:     u8,     // 17
	belnap_non_cancel:   u8,     // 18
	cold_h_integrity:    u8,     // 19
	mother_immutable:    u8,     // 20
	ocellus_slots_used:  u8,     // 21 (MUST stay 0)
	pad_u16:             u16,    // 22..24
	reserved:            [40]u8, // 24..64
}
#assert(size_of(DA_Mother_64) == 64 && align_of(DA_Mother_64) == 64)

// ---- Deterministic SplitMix64 (matches cs_types.odin) ----

DA_Rng :: struct {
	s: u64,
}

da_rng_seed :: #force_inline proc "contextless" (seed: u64) -> DA_Rng {
	return DA_Rng{s = seed * 0x9E37_79B9_7F4A_7C15 + 0xBF58_476D_1CE4_E5B9}
}

da_rng_u64 :: #force_inline proc "contextless" (r: ^DA_Rng) -> u64 {
	r.s += 0x9E37_79B9_7F4A_7C15
	z := r.s
	z = (z ~ (z >> 30)) * 0xBF58_476D_1CE4_E5B9
	z = (z ~ (z >> 27)) * 0x94D0_49BB_1331_11EB
	return z ~ (z >> 31)
}

da_rng_range :: #force_inline proc "contextless" (r: ^DA_Rng, n: int) -> int {
	return int(da_rng_u64(r) % u64(n))
}

da_rng_shuffle_int :: proc "contextless" (r: ^DA_Rng, arr: []int) {
	for i := len(arr) - 1; i > 0; i -= 1 {
		j := da_rng_range(r, i + 1)
		arr[i], arr[j] = arr[j], arr[i]
	}
}

da_mix64 :: #force_inline proc "contextless" (h, x: u64) -> u64 {
	z := h ~ (x + 0x9E37_79B9_7F4A_7C15 + (h << 6) + (h >> 2))
	z = (z ~ (z >> 30)) * 0xBF58_476D_1CE4_E5B9
	z = (z ~ (z >> 27)) * 0x94D0_49BB_1331_11EB
	return z ~ (z >> 31)
}

da_pop64 :: #force_inline proc "contextless" (x: u64) -> int {
	return int(bits.count_ones(x))
}

da_abs_i128 :: #force_inline proc "contextless" (x: i128) -> u128 {
	if x < 0 {
		return u128(-(x + 1)) + 1
	}
	return u128(x)
}

da_gcd_u128 :: proc "contextless" (a_in, b_in: u128) -> u128 {
	a, b := a_in, b_in
	for b != 0 {
		t := a % b
		a = b
		b = t
	}
	return a
}

da_isqrt_u64 :: proc "contextless" (n: u64) -> u64 {
	if n == 0 {
		return 0
	}
	x := u64(1) << uint((64 - bits.leading_zeros(n) + 1) >> 1)
	for {
		y := (x + (n / x)) >> 1
		if y >= x {
			return x
		}
		x = y
	}
}

da_make_mother :: proc "contextless" () -> DA_Mother_64 {
	return DA_Mother_64{
		policy_id           = DA_POLICY_ID,
		bus_magic           = DA_BUS_MAGIC,
		constitutional_salt = 0x5EED_4441_CA11_2026,
		zero_float_locked   = 1,
		zero_warm_alloc     = 1,
		belnap_non_cancel   = 1,
		cold_h_integrity    = 1,
		mother_immutable    = 1,
		ocellus_slots_used  = 0,
	}
}

da_sha256_bytes :: proc(data: []u8) -> (out: [32]u8) {
	ctx: sha2.Context_256
	sha2.init_256(&ctx)
	if len(data) > 0 {
		sha2.update(&ctx, data)
	}
	sha2.final(&ctx, out[:])
	return out
}

da_hex32 :: proc "contextless" (d: [32]u8) -> (hex: [64]u8) {
	alpha := "0123456789abcdef"
	for i in 0 ..< 32 {
		hex[i * 2]     = alpha[d[i] >> 4]
		hex[i * 2 + 1] = alpha[d[i] & 0xF]
	}
	return hex
}
