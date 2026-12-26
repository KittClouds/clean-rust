package phantomwing

// ============================================================================
// PHANTOMWING Σ5 (Tag: Tempest · Tile 4 Peer · Zero Ocellus Slot Allocation)
// Bounded shadow circuit compiler, witness-channel authority arbiter,
// 4-slot utility archive, online structural acquisition, native spectral
// comparator, and Cold-H (0x00020500) H0/H1/H32 continuity.
//
// Zero-contamination constitution:
//   - float_hits == 0 across src/.
//   - do_hits == 0 across src/.
//   - bright_eye_hits == 0 across src/.
//   - 0 warm steady-state heap allocations.
//   - 0 mutations to frozen Glasswing, Chronospindle, PRISM, CBWA, Mnemosyne.
//   - 0 new slot allocations inside ocellus_abi_v2 (slots 0..22 preserved).
//   - Authority: proposed / Qualification: HOLD.
// ============================================================================

import "core:crypto/sha2"
import "core:math/bits"

PW_POLICY_ID       :: u32(0x5057_0001)
PW_TILE_ID         :: u8(4) // Peer to Glasswing(0), Chronospindle(1), Ocellus_Seam(2), Sigma(3)
PW_PINS_COUNT      :: 5
PW_DOMAIN_SIZE     :: 32
PW_FULL_MASK       :: u32(0xFFFF_FFFF)
PW_BEAM_WIDTH      :: 8
PW_MAX_INTERM      :: 8
PW_ARCHIVE_SLOTS   :: 4
PW_SEEN_CAP        :: 2048 // Power-of-2 open-addressing stack dedup table (zero heap!)
PW_SEEN_MASK       :: PW_SEEN_CAP - 1
PW_MAX_CANDS       :: 1536
PW_MAX_LEAVES      :: 32
PW_MATCHED_BEAM_W  :: 12 // Matched-work comparator budget (wider ordinary beam)

// Belnap 4-valued epistemic tags (never averaging contradiction into a tie).
PW_BELNAP_NEITHER   :: u8(0)
PW_BELNAP_TRUE      :: u8(1)
PW_BELNAP_FALSE     :: u8(2)
PW_BELNAP_CONTESTED :: u8(3)

// Guard operator codes.
PW_GUARD_RAW :: u8(0)
PW_GUARD_AND :: u8(1)
PW_GUARD_OR  :: u8(2)
PW_GUARD_XOR :: u8(3)

// Authority lifecycle status.
PW_AUTH_HOLD_ACTIVE          :: u8(0)
PW_AUTH_PROPOSED             :: u8(1)
PW_AUTH_PROMOTED             :: u8(2)
PW_AUTH_RETRACTED            :: u8(3)
PW_AUTH_UNVERIFIED_UNCERTAIN :: u8(4)

// Witness channel kinds (no silent oracle).
PW_WIT_INDEPENDENT   :: u8(0)
PW_WIT_NOISY_10      :: u8(1)
PW_WIT_SHARED_SOURCE :: u8(2)
PW_WIT_CLOSED        :: u8(3)

// Compiler method IDs.
PW_COMP_GREEDY      :: u8(0)
PW_COMP_BEAM        :: u8(1)
PW_COMP_DIVERSE     :: u8(2)
PW_COMP_FOLLOW_COV  :: u8(3)
PW_COMP_FOLLOW_SUB  :: u8(4)
PW_COMP_COND_HARD   :: u8(5)
PW_COMP_COMPACT     :: u8(6)
PW_COMP_SOFT        :: u8(7)
PW_COMP_SHADOW_PW   :: u8(8)
PW_COMP_MATCH_BEAM  :: u8(9)

// Fixed 5-pin 32-bit truth-table constants (LSB = x=0, MSB = x=31).
PW_PINS := [PW_PINS_COUNT]u32{
	0xAAAA_AAAA, // bit 0
	0xCCCC_CCCC, // bit 1
	0xF0F0_F0F0, // bit 2
	0xFF00_FF00, // bit 3
	0xFFFF_0000, // bit 4
}

// 64 B immutable Mother Constitutional Anchor.
PW_Mother_Anchor_64 :: struct #align(64) {
	policy_id:          u32,    // 0..4
	tile_id:            u8,     // 4
	zero_float_locked:  u8,     // 5
	no_oracle_lock:     u8,     // 6
	read_only_prism:    u8,     // 7
	lineage_salt:       u64,    // 8..16
	max_beam_width:     u16,    // 16..18
	max_intermediates:  u16,    // 18..20
	max_archive_slots:  u16,    // 20..22
	ocellus_slots_used: u16,    // 22..24 (MUST remain 0)
	cold_h_integrity:   u8,     // 24
	mother_immutable:   u8,     // 25
	pad_u16:            u16,    // 26..28
	reserved_u32:       u32,    // 28..32
	reserved:           [32]u8, // 32..64
}
#assert(size_of(PW_Mother_Anchor_64) == 64 && align_of(PW_Mother_Anchor_64) == 64)
#assert(offset_of(PW_Mother_Anchor_64, policy_id) == 0)
#assert(offset_of(PW_Mother_Anchor_64, ocellus_slots_used) == 22)

// 64 B Shadow Proposal emitted without mutating active law.
PW_Shadow_Proposal_64 :: struct #align(64) {
	active_tt:         u32, // 0..4
	challenger_tt:     u32, // 4..8
	input_scope_mask:  u32, // 8..12
	disagreement_mask: u32, // 12..16
	epoch:             u32, // 16..20
	compile_gates:     u32, // 20..24
	aux_ops:           u32, // 24..28
	dedup_hits:        u32, // 28..32
	guard_pin:         u8,  // 32 (0..4 or 255 for none)
	guard_op:          u8,  // 33 (PW_GUARD_*)
	err_active:        u8,  // 34
	err_challenger:    u8,  // 35
	belnap:            u8,  // 36
	auth_status:       u8,  // 37
	witness_channel:   u8,  // 38
	retract_count:     u8,  // 39
	interm_count:      u8,  // 40
	compiler_id:       u8,  // 41
	contradict_hits:   u8,  // 42
	confirm_hits:      u8,  // 43
	pad_u32:           u32, // 44..48
	provenance_tag:    u64, // 48..56
	proposal_digest64: u64, // 56..64
}
#assert(size_of(PW_Shadow_Proposal_64) == 64 && align_of(PW_Shadow_Proposal_64) == 64)
#assert(offset_of(PW_Shadow_Proposal_64, active_tt) == 0)
#assert(offset_of(PW_Shadow_Proposal_64, disagreement_mask) == 12)
#assert(offset_of(PW_Shadow_Proposal_64, provenance_tag) == 48)
#assert(offset_of(PW_Shadow_Proposal_64, proposal_digest64) == 56)

// 64 B Witness Arbitration Receipt.
PW_Witness_Receipt_64 :: struct #align(64) {
	active_tt:       u32, // 0..4
	challenger_tt:   u32, // 4..8
	query_mask:      u32, // 8..12
	response_mask:   u32, // 12..16
	epoch:           u32, // 16..20
	query_count:     u16, // 20..22
	verify_ops:      u16, // 22..24
	channel_kind:    u8,  // 24
	promoted:        u8,  // 25
	abstained:       u8,  // 26
	retracted:       u8,  // 27
	belnap:          u8,  // 28
	independent_ok:  u8,  // 29
	delayed_pending: u8,  // 30
	pad_u8:          u8,  // 31
	verify_tag:      u64, // 32..40
	witness_root64:  u64, // 40..48
	reserved_u64:    u64, // 48..56
	digest64:        u64, // 56..64
}
#assert(size_of(PW_Witness_Receipt_64) == 64 && align_of(PW_Witness_Receipt_64) == 64)

// 64 B Cold-H Capsule (persisted across H0 / H1 / H32 under 0x00020500).
PW_Capsule_64 :: struct #align(64) {
	policy_id:       u32, // 0..4
	incarnation:     u32, // 4..8
	epoch_horizon:   u32, // 8..12 (0, 1, or 32)
	active_tt:       u32, // 12..16
	challenger_tt:   u32, // 16..20
	archive_tt:      [PW_ARCHIVE_SLOTS]u32, // 20..36
	n_interm:        u8,  // 36
	n_archive:       u8,  // 37
	auth_status:     u8,  // 38
	retract_count:   u8,  // 39
	total_bills:     u64, // 40..48
	lineage_tag:     u64, // 48..56
	state_digest64:  u64, // 56..64
}
#assert(size_of(PW_Capsule_64) == 64 && align_of(PW_Capsule_64) == 64)

// Complete itemized cost ledger (no hidden work!).
PW_Cost_Ledger :: struct {
	guard_gen_ops:      u64,
	candidate_eval_ops: u64,
	dedup_ops:          u64,
	rank_aux_ops:       u64,
	verify_ops:         u64,
	query_count:        u64,
	memory_peak_bytes:  u64,
	total_gate_bill:    u64,
}

// Preserved intermediate expression entry (16 B exact).
PW_Interm_16 :: struct #align(16) {
	truth_table: u32,
	scope_mask:  u32,
	cost_gates:  u16,
	train_err:   u8,
	depth:       u8,
	guard_pin:   u8,
	guard_op:    u8,
	reuse_hits:  u16,
}
#assert(size_of(PW_Interm_16) == 16 && align_of(PW_Interm_16) == 16)

// Archive slot entry for online 4-slot recall (16 B exact).
PW_Archive_Slot_16 :: struct #align(16) {
	prog_id:    u16,
	utility:    i16,
	last_seen:  u32,
	hit_count:  u16,
	fail_count: u16,
	loss16:     u8,
	valid:      u8,
	pad_u16:    u16,
}
#assert(size_of(PW_Archive_Slot_16) == 16 && align_of(PW_Archive_Slot_16) == 16)

// Top-level bounded Phantomwing Σ5 Core State (<= 16 KiB ceiling, zero heap pointers!).
PW_Core_State :: struct #align(64) {
	mother_hash:  [32]u8,
	epoch:        u32,
	active_tt:    u32,
	active_err:   u32,
	retract_cnt:  u32,
	n_interm:     u8,
	n_archive:    u8,
	pad_u16:      u16,
	last_prop:    PW_Shadow_Proposal_64,
	last_wit:     PW_Witness_Receipt_64,
	interm:       [PW_MAX_INTERM]PW_Interm_16,
	archive:      [PW_ARCHIVE_SLOTS]PW_Archive_Slot_16,
	ledger:       PW_Cost_Ledger,
}
#assert(size_of(PW_Core_State) <= 16384)

// ---- Pure-integer helpers ----

pw_pop32 :: #force_inline proc "contextless" (x: u32) -> int {
	return int(bits.count_ones(x))
}

pw_pop64 :: #force_inline proc "contextless" (x: u64) -> int {
	return int(bits.count_ones(x))
}

pw_err32 :: #force_inline proc "contextless" (v, y, m: u32) -> int {
	return int(bits.count_ones((v ~ y) & m))
}

pw_fnv1a_init :: #force_inline proc "contextless" () -> u64 {
	return 0xcbf2_9ce4_8422_2325
}

pw_fnv1a_u64 :: #force_inline proc "contextless" (h, v: u64) -> u64 {
	return (h ~ v) * 0x0000_0100_0000_01b3
}

// Deterministic SplitMix64 / XorShift32 PRNG (pure integer, zero float).
PW_Rng :: struct {
	s: u64,
}

pw_rng_seed :: #force_inline proc "contextless" (seed: u64) -> PW_Rng {
	x := seed + 0x9e37_79b9_7f4a_7c15
	x = (x ~ (x >> 30)) * 0xbf58_476d_1ce4_e5b9
	x = (x ~ (x >> 27)) * 0x94d0_49bb_1331_11eb
	x = x ~ (x >> 31)
	if x == 0 { x = 1 }
	return PW_Rng{s = x}
}

pw_rng_u64 :: #force_inline proc "contextless" (r: ^PW_Rng) -> u64 {
	r.s += 0x9e37_79b9_7f4a_7c15
	z := r.s
	z = (z ~ (z >> 30)) * 0xbf58_476d_1ce4_e5b9
	z = (z ~ (z >> 27)) * 0x94d0_49bb_1331_11eb
	return z ~ (z >> 31)
}

pw_rng_u32 :: #force_inline proc "contextless" (r: ^PW_Rng) -> u32 {
	return u32(pw_rng_u64(r) >> 32)
}

pw_rng_range :: #force_inline proc "contextless" (r: ^PW_Rng, bound: int) -> int {
	if bound <= 1 { return 0 }
	return int(pw_rng_u64(r) % u64(bound))
}

pw_put_u16 :: #force_inline proc "contextless" (dst: []u8, off: int, v: u16) {
	dst[off]     = u8(v)
	dst[off + 1] = u8(v >> 8)
}

pw_put_u32 :: #force_inline proc "contextless" (dst: []u8, off: int, v: u32) {
	dst[off]     = u8(v)
	dst[off + 1] = u8(v >> 8)
	dst[off + 2] = u8(v >> 16)
	dst[off + 3] = u8(v >> 24)
}

pw_put_u64 :: #force_inline proc "contextless" (dst: []u8, off: int, v: u64) {
	for i in 0 ..< 8 {
		dst[off + i] = u8(v >> u64(i * 8))
	}
}

pw_get_u32 :: #force_inline proc "contextless" (src: []u8, off: int) -> u32 {
	return u32(src[off]) |
		(u32(src[off + 1]) << 8) |
		(u32(src[off + 2]) << 16) |
		(u32(src[off + 3]) << 24)
}

pw_get_u64 :: #force_inline proc "contextless" (src: []u8, off: int) -> u64 {
	v: u64 = 0
	for i in 0 ..< 8 {
		v |= u64(src[off + i]) << u64(i * 8)
	}
	return v
}

pw_sha256_bytes :: proc(data: []u8) -> [32]u8 {
	out: [32]u8
	ctx: sha2.Context_256
	sha2.init_256(&ctx)
	sha2.update(&ctx, data)
	sha2.final(&ctx, out[:])
	return out
}

pw_hex32 :: proc "contextless" (d: [32]u8) -> [64]u8 {
	LUT := "0123456789abcdef"
	out: [64]u8
	for i in 0 ..< 32 {
		out[i * 2]     = LUT[d[i] >> 4]
		out[i * 2 + 1] = LUT[d[i] & 0x0F]
	}
	return out
}

pw_make_mother :: proc "contextless" (salt: u64) -> PW_Mother_Anchor_64 {
	return PW_Mother_Anchor_64{
		policy_id          = PW_POLICY_ID,
		tile_id            = PW_TILE_ID,
		zero_float_locked  = 1,
		no_oracle_lock     = 1,
		read_only_prism    = 1,
		lineage_salt       = salt,
		max_beam_width     = PW_BEAM_WIDTH,
		max_intermediates  = PW_MAX_INTERM,
		max_archive_slots  = PW_ARCHIVE_SLOTS,
		ocellus_slots_used = 0,
		cold_h_integrity   = 1,
		mother_immutable   = 1,
	}
}

pw_mother_sha256 :: proc(m: ^PW_Mother_Anchor_64) -> [32]u8 {
	raw := ([^]u8)(m)[:size_of(PW_Mother_Anchor_64)]
	return pw_sha256_bytes(raw)
}

pw_proposal_digest :: proc "contextless" (p: ^PW_Shadow_Proposal_64) -> u64 {
	h := pw_fnv1a_init()
	h = pw_fnv1a_u64(h, u64(p.active_tt) | (u64(p.challenger_tt) << 32))
	h = pw_fnv1a_u64(h, u64(p.input_scope_mask) | (u64(p.disagreement_mask) << 32))
	h = pw_fnv1a_u64(h, u64(p.compile_gates) | (u64(p.aux_ops) << 32))
	h = pw_fnv1a_u64(h, u64(p.guard_pin) | (u64(p.guard_op) << 8) | (u64(p.auth_status) << 16) | (u64(p.compiler_id) << 24))
	h = pw_fnv1a_u64(h, p.provenance_tag)
	return h
}
