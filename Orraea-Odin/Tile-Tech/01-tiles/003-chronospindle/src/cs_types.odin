package chronospindle

// ============================================================================
// CHRONOSPINDLE (Tile 2 of Heterogeneous Plastic FPGA) - Tag: Tempest
// Zero-float bare-metal Odin latent-state compiler (Echo, Veil, Chrysalis,
// Continuance & Vernalis).
//
// Zero-contamination invariants:
//   - Zero floating point types or math (float_hits == 0).
//   - Zero `do` keyword in src/ (do_hits == 0).
//   - Zero heap allocations during steady-state stepping (0 warm allocs).
//   - Zero raw input/target bootstrap buffers.
//   - Zero external oracle calls.
//   - Authority: proposed / Qualification: HOLD (ai_only_self_audit).
// ============================================================================

import "core:crypto/sha2"
import "core:math/bits"

CS_POLICY_ID     :: u32(0x4353_0001)
CS_BUS_MAGIC     :: u32(0x4353_0001)
CS_D             :: 16
CS_MAX_LAG       :: 8
CS_MAX_STATES    :: 4
CS_MAX_HINGES    :: 8
CS_MAX_VERNALIS  :: 16
CS_SHORT_PAIRS   :: 8
CS_TRIPLES       :: CS_D * (CS_D - 1) * (CS_D - 2) / 6 // 560

// Tile IDs on Twin_Tile_Bus_64
CS_TILE_GLASSWING    :: u8(0)
CS_TILE_CHRONOSPINDLE :: u8(1)
CS_TILE_OCELLUS_SEAM :: u8(2)

// Message kinds on Twin_Tile_Bus_64
CS_MSG_PREDICT       :: u8(0)
CS_MSG_CONTRADICT    :: u8(1)
CS_MSG_PROPOSE_HINGE :: u8(2)
CS_MSG_COMMIT_HINGE  :: u8(3)
CS_MSG_SHELTER       :: u8(4)
CS_MSG_WAKE          :: u8(5)
CS_MSG_AUDIT         :: u8(6)

// Hinge_16 flags_belnap bit layout
CS_HF_BELNAP_MASK    :: u16(0x0003) // b0..1
CS_HF_CONFLICT_PRIO  :: u16(1 << 2) // 0=RST_WINS, 1=SET_WINS
CS_HF_ANTI_STICKY    :: u16(1 << 3)
CS_HF_GATE_SIGN      :: u16(1 << 4)
CS_HF_EXO_ONLY       :: u16(1 << 5)
CS_HF_TIER_SHIFT     :: u16(6)      // b6..7 (0=base, 1=TRACK_ONLY, 2=SupportLut6)
CS_HF_TIER_MASK      :: u16(0x00C0)
CS_HF_REV_SHIFT      :: u16(8)      // b8..15

// Vernalis owner_flags bit layout
CS_VF_TRACK_B_SHADOW :: u16(1 << 0) // Predictive_Shadow vs Track A Embodied_Probe
CS_VF_EMBODIED_PROBE :: u16(1 << 1)
CS_VF_AMBIGUOUS_HOLD :: u16(1 << 2)

Hinge_Opcode :: enum u8 {
	NOP        = 0,
	TOGGLE     = 1,
	SR_LATCH   = 2,
	INC_MOD_K  = 3,
	HOLD_RST   = 4,
	DELAY_TAP  = 5,
	TRACK_ONLY = 6,
}

Hinge_16 :: struct #align(16) {
	pred_a_ref:       u16, // 0..2
	pred_b_ref:       u16, // 2..4
	state_read_mask:  u16, // 4..6
	state_write_mask: u16, // 6..8
	opcode:           u8,  // 8
	param:            u8,  // 9
	vernalis_slot:    u16, // 10..12
	flags_belnap:     u16, // 12..14
	rent_credit:      i16, // 14..16
}
#assert(size_of(Hinge_16) == 16 && align_of(Hinge_16) == 16)
#assert(offset_of(Hinge_16, pred_a_ref) == 0)
#assert(offset_of(Hinge_16, pred_b_ref) == 2)
#assert(offset_of(Hinge_16, state_read_mask) == 4)
#assert(offset_of(Hinge_16, state_write_mask) == 6)
#assert(offset_of(Hinge_16, opcode) == 8)
#assert(offset_of(Hinge_16, param) == 9)
#assert(offset_of(Hinge_16, vernalis_slot) == 10)
#assert(offset_of(Hinge_16, flags_belnap) == 12)
#assert(offset_of(Hinge_16, rent_credit) == 14)

Faculty_Phase :: enum u8 {
	Active    = 0,
	Sheltered = 1,
	Probation = 2,
	Retired   = 3,
}

Vernalis_Slot_32 :: struct #align(16) {
	phase:              u8,  // 0
	backoff_cap:        u8,  // 1
	wait_rem:           u8,  // 2
	shadow_margin:      i8,  // 3
	q_num:              u8,  // 4
	q_den:              u8,  // 5
	owner_flags:        u16, // 6..8
	p_num:              u16, // 8..10
	p_den:              u16, // 10..12
	g_win:              i16, // 12..14
	c_sting:            i16, // 14..16
	payload_ref:        u16, // 16..18
	reactivation_count: u16, // 18..20
	cold_h_key:         u32, // 20..24
	birth_epoch:        u32, // 24..28
	last_hit_epoch:     u32, // 28..32
}
#assert(size_of(Vernalis_Slot_32) == 32 && align_of(Vernalis_Slot_32) == 16)
#assert(offset_of(Vernalis_Slot_32, phase) == 0)
#assert(offset_of(Vernalis_Slot_32, backoff_cap) == 1)
#assert(offset_of(Vernalis_Slot_32, wait_rem) == 2)
#assert(offset_of(Vernalis_Slot_32, shadow_margin) == 3)
#assert(offset_of(Vernalis_Slot_32, q_num) == 4)
#assert(offset_of(Vernalis_Slot_32, q_den) == 5)
#assert(offset_of(Vernalis_Slot_32, owner_flags) == 6)
#assert(offset_of(Vernalis_Slot_32, p_num) == 8)
#assert(offset_of(Vernalis_Slot_32, p_den) == 10)
#assert(offset_of(Vernalis_Slot_32, g_win) == 12)
#assert(offset_of(Vernalis_Slot_32, c_sting) == 14)
#assert(offset_of(Vernalis_Slot_32, payload_ref) == 16)
#assert(offset_of(Vernalis_Slot_32, reactivation_count) == 18)
#assert(offset_of(Vernalis_Slot_32, cold_h_key) == 20)
#assert(offset_of(Vernalis_Slot_32, birth_epoch) == 24)
#assert(offset_of(Vernalis_Slot_32, last_hit_epoch) == 28)

Twin_Tile_Bus_64 :: struct #align(64) {
	magic_ver:        u32, // 0..4
	msg_kind:         u8,  // 4
	src_tile:         u8,  // 5
	dst_tile:         u8,  // 6
	belnap:           u8,  // 7
	tick_t:           u64, // 8..16
	event_e:          u32, // 16..20
	trans_tau:        u32, // 20..24
	input_x:          u64, // 24..32
	prev_x:           u64, // 32..40
	state_bits:       u16, // 40..42
	state_valid_mask: u16, // 42..44
	obs_y:            u16, // 44..46
	pred_y:           u16, // 46..48
	ref_id:           u16, // 48..50
	delta_rent:       i16, // 50..52
	aux_u32:          u32, // 52..56
	custody_tag:      u64, // 56..64
}
#assert(size_of(Twin_Tile_Bus_64) == 64 && align_of(Twin_Tile_Bus_64) == 64)
#assert(offset_of(Twin_Tile_Bus_64, magic_ver) == 0)
#assert(offset_of(Twin_Tile_Bus_64, msg_kind) == 4)
#assert(offset_of(Twin_Tile_Bus_64, src_tile) == 5)
#assert(offset_of(Twin_Tile_Bus_64, dst_tile) == 6)
#assert(offset_of(Twin_Tile_Bus_64, belnap) == 7)
#assert(offset_of(Twin_Tile_Bus_64, tick_t) == 8)
#assert(offset_of(Twin_Tile_Bus_64, event_e) == 16)
#assert(offset_of(Twin_Tile_Bus_64, trans_tau) == 20)
#assert(offset_of(Twin_Tile_Bus_64, input_x) == 24)
#assert(offset_of(Twin_Tile_Bus_64, prev_x) == 32)
#assert(offset_of(Twin_Tile_Bus_64, state_bits) == 40)
#assert(offset_of(Twin_Tile_Bus_64, state_valid_mask) == 42)
#assert(offset_of(Twin_Tile_Bus_64, obs_y) == 44)
#assert(offset_of(Twin_Tile_Bus_64, pred_y) == 46)
#assert(offset_of(Twin_Tile_Bus_64, ref_id) == 48)
#assert(offset_of(Twin_Tile_Bus_64, delta_rent) == 50)
#assert(offset_of(Twin_Tile_Bus_64, aux_u32) == 52)
#assert(offset_of(Twin_Tile_Bus_64, custody_tag) == 64 - 8)

// 64-byte Immutable Mother Constitutional Anchor for Chronospindle
CS_Mother_Constitutional_State :: struct #align(64) {
	policy_id:           u32,    // 0..4
	mother_baseline_cfg: u32,    // 4..8
	constitutional_salt: u64,    // 8..16
	zero_float_locked:   u8,     // 16
	belnap_non_cancel:   u8,     // 17
	cold_h_integrity:    u8,     // 18
	mother_immutable:    u8,     // 19
	zero_raw_buffer:     u8,     // 20
	seam02_quiet_guard:  u8,     // 21
	pad_u16:             u16,    // 22..24
	reserved:            [40]u8, // 24..64
}
#assert(size_of(CS_Mother_Constitutional_State) == 64 && align_of(CS_Mother_Constitutional_State) == 64)

// 64-byte Cold-H Capsule for Chronospindle lineage continuity
CS_Capsule_64 :: struct #align(64) {
	policy_id:          u32,   // 0..4
	incarnation:        u32,   // 4..8
	tick_t:             u64,   // 8..16
	event_e:            u32,   // 16..20
	trans_tau:          u32,   // 20..24
	kappa_renorm:       u32,   // 24..28
	active_states:      u8,    // 28
	active_hinges:      u8,    // 29
	vernalis_count:     u8,    // 30
	tier_admitted:      u8,    // 31
	lineage_tag:        u64,   // 32..40
	last_digest_hi:     u64,   // 40..48
	reactivation_total: u32,   // 48..52
	drift_resolved:     u32,   // 52..56
	bus_packets_sent:   u64,   // 56..64
}
#assert(size_of(CS_Capsule_64) == 64 && align_of(CS_Capsule_64) == 64)

// Canonical hidden state circuit descriptor (8 B exact).
// kind: 0=Maj, 1=Xor2, 2=Xor3
CS_State_Fn :: struct {
	mask:    u16, // bitmask of D=16 support vars
	sgn:     u16, // sign bitmask (1 = -1 coeff in Maj, matching canon_maj convention!)
	out_sgn: i8,  // +1 or -1 outer gauge sign
	kind:    u8,  // 0=Maj, 1=Xor2, 2=Xor3
	aux_a:   u8,  // extra index (for Xor3 / lag tap)
	aux_b:   u8,  // reserved
}
#assert(size_of(CS_State_Fn) == 8)

// Streaming SupportLut6 slot (compact zero-raw-buffer transition learner, 144 B).
// Phase 0: accumulate m1_g (16*i16); Phase 1: freeze top6, accumulate lut_v (64*i16); Phase 2: sealed.
CS_SupportLut6 :: struct {
	m1_g:      [CS_D]i16, // 32 B
	lut_v:     [64]i16,   // 128 B
	top6:      [6]u8,     // 6 B
	phase:     u8,        // 0=m1, 1=lut, 2=sealed
	w_pos:     u8,        // positive transition weight (default 7)
	lut_bits:  u64,       // 8 B compiled 64-entry truth table (1=+1 flip, 0=-1 stay)
	obs_count: u32,       // 4 B
	pad_u32:   u32,       // 4 B
	out_bytes: u16,       // 2 B (202 logical wire size)
	valid:     u8,        // 1 B
	pad_u8:    u8,        // 1 B
}
#assert(size_of(CS_SupportLut6) == 192)

// Optional shared BoolTensor3 scratch (strictly <= 4,144 B budget, held outside Chronospindle_Tile!).
// For D=16, C(16,3)=560 triples * i32 = 2,240 B + m1[16]*i32 (64 B) = 2,304 B.
CS_BoolTensor3 :: struct {
	m1: [CS_D]i32,
	c3: [CS_TRIPLES]i32,
}
#assert(size_of(CS_BoolTensor3) == 2304)
#assert(size_of(CS_BoolTensor3) <= 4144)

// Wing I: Echo (sparse lag bank K^(tau), tau in 1..8, bit-packed history ring)
CS_Echo :: struct {
	prev_x:      [CS_MAX_LAG]u16,
	prev_y:      [CS_MAX_LAG]i8,
	head:        u8,
	filled:      u8,
	best_tau:    u8,
	anti_sticky: u8,
	pad_u32:     u32,
	lag_k:       [CS_MAX_LAG][CS_D][CS_D]i16, // 4,096 B
}

// Wing II: Veil (spatial M1/M2, cross-time k_pair, differential OTP M2^Delta, 8x8 lifted K_P_cov)
CS_Veil :: struct {
	m1_cur:       [CS_D]i32,
	m1_prev:      [CS_D]i32,
	k_pair:       [CS_D][CS_D]i32,
	m2_spatial:   [CS_D][CS_D]i32,
	m2_delta:     [CS_D][CS_D]i32,
	k_lift:       [CS_SHORT_PAIRS][CS_SHORT_PAIRS]i32,
	m1_lift_cur:  [CS_SHORT_PAIRS]i32,
	m1_lift_prev: [CS_SHORT_PAIRS]i32,
	short_a:      [CS_SHORT_PAIRS]u8,
	short_b:      [CS_SHORT_PAIRS]u8,
	n_pairs:      u32,
	n_lift:       u32,
	has_prev:     u8,
	prev_y_pm1:   i8,
	prev_x:       u16,
	lift_ready:   u8,
	pad_a:        u8,
	pad_b:        u16,
}

// Wing III: Chrysalis (discovered states, cycle ordering, hinges, compact LUT6 slots)
CS_Chrysalis :: struct {
	states:      [CS_MAX_STATES]CS_State_Fn,
	cycle_order: [CS_MAX_STATES]u8,
	n_states:    u8,
	n_hinges:    u8,
	pad_u16:     u16,
	hinges:      [CS_MAX_HINGES]Hinge_16,
	luts:        [CS_MAX_HINGES]CS_SupportLut6,
}

// Wing IV: Continuance (4-clock SEAM-02 gating, rent ledger, drift-vs-toggle)
CS_Continuance :: struct {
	tick_t:           u64,
	event_e:          u32,
	trans_tau:        u32,
	kappa_renorm:     u32,
	dwell_writes:     u32,
	j1:               i32,
	j_track:          i32,
	j_hinge:          i32,
	last_state_bits:  u16,
	state_valid_mask: u16,
	admitted_tier:    u8, // 0=base, 1=TRACK_ONLY, 2=SupportLut6
	drift_triggers:   u8,
	drift_ambiguous:  u8,
	drift_kind:       u8, // 0=unknown, 1=reversible_toggle, 2=irreversible_drift
	drift_last_x:     u16,
	drift_last_s:     u8,
	pad_u8:           u8,
	last_error:       i32,
	pad_u32:          u32,
}

// Vernalis Bank (16 x Vernalis_Slot_32 = 512 B + Track-B shadow state)
CS_Vernalis_Bank :: struct {
	slots:         [CS_MAX_VERNALIS]Vernalis_Slot_32,
	shadow_streak: [CS_MAX_VERNALIS]u8,
	shadow_state:  [CS_MAX_VERNALIS]i8, // -1=unsynced, 0/1=synced
	shadow_b1:     [CS_MAX_VERNALIS]u8,
	shadow_b2:     [CS_MAX_VERNALIS]u8,
	n_slots:       u8,
	active_slot:   i8,
	pad_u16:       u16,
	react_total:   u32,
}

// Top-level Tile 2 State — strictly <= 24 KiB (24,576 B) excl. optional CS_BoolTensor3!
Chronospindle_Tile :: struct #align(64) {
	mother_hash:  [32]u8,
	last_bus:     Twin_Tile_Bus_64,
	bus_sent:     u64,
	echo:         CS_Echo,
	veil:         CS_Veil,
	chrysalis:    CS_Chrysalis,
	continuance:  CS_Continuance,
	vernalis:     CS_Vernalis_Bank,
}
#assert(size_of(Chronospindle_Tile) <= 24576)

// ---- Integer helpers ----

cs_pop16 :: #force_inline proc "contextless" (x: u16) -> int {
	return int(bits.count_ones(x))
}

cs_pop32 :: #force_inline proc "contextless" (x: u32) -> int {
	return int(bits.count_ones(x))
}

cs_pop64 :: #force_inline proc "contextless" (x: u64) -> int {
	return int(bits.count_ones(x))
}

cs_iabs32 :: #force_inline proc "contextless" (x: i32) -> i32 {
	return -x if x < 0 else x
}

cs_iabs64 :: #force_inline proc "contextless" (x: i64) -> i64 {
	return -x if x < 0 else x
}

cs_floor_div_i128 :: #force_inline proc "contextless" (num, den: i128) -> i128 {
	// Mathematical floor(num / den) for den > 0
	q := num / den
	r := num % den
	if r < 0 {
		q -= 1
	}
	return q
}

cs_floor_div_i64 :: #force_inline proc "contextless" (num, den: i64) -> i64 {
	q := num / den
	r := num % den
	if r < 0 {
		q -= 1
	}
	return q
}

cs_put_u16 :: #force_inline proc "contextless" (dst: []u8, off: int, v: u16) {
	dst[off]     = u8(v)
	dst[off + 1] = u8(v >> 8)
}

cs_put_u32 :: #force_inline proc "contextless" (dst: []u8, off: int, v: u32) {
	dst[off]     = u8(v)
	dst[off + 1] = u8(v >> 8)
	dst[off + 2] = u8(v >> 16)
	dst[off + 3] = u8(v >> 24)
}

cs_put_u64 :: #force_inline proc "contextless" (dst: []u8, off: int, v: u64) {
	for i in 0..<8 {
		dst[off + i] = u8(v >> uint(i * 8))
	}
}

cs_get_u32 :: #force_inline proc "contextless" (src: []u8, off: int) -> u32 {
	return u32(src[off]) | (u32(src[off + 1]) << 8) | (u32(src[off + 2]) << 16) | (u32(src[off + 3]) << 24)
}

cs_get_u64 :: #force_inline proc "contextless" (src: []u8, off: int) -> u64 {
	v: u64 = 0
	for i in 0..<8 {
		v |= u64(src[off + i]) << uint(i * 8)
	}
	return v
}

cs_mix64 :: #force_inline proc "contextless" (h, x: u64) -> u64 {
	z := h ~ (x + 0x9e37_79b9_7f4a_7c15 + (h << 6) + (h >> 2))
	z = (z ~ (z >> 30)) * 0xbf58_476d_1ce4_e5b9
	z = (z ~ (z >> 27)) * 0x94d0_49bb_1331_11eb
	return z ~ (z >> 31)
}

cs_sha256_bytes :: proc(data: []u8) -> (out: [32]u8) {
	ctx: sha2.Context_256
	sha2.init_256(&ctx)
	if len(data) > 0 {
		sha2.update(&ctx, data)
	}
	sha2.final(&ctx, out[:])
	return out
}

cs_hex32 :: proc "contextless" (d: [32]u8) -> (hex: [64]u8) {
	alpha := "0123456789abcdef"
	for i in 0..<32 {
		hex[i * 2]     = alpha[d[i] >> 4]
		hex[i * 2 + 1] = alpha[d[i] & 0xF]
	}
	return hex
}

cs_make_mother :: proc "contextless" () -> CS_Mother_Constitutional_State {
	return CS_Mother_Constitutional_State{
		policy_id           = CS_POLICY_ID,
		mother_baseline_cfg = 0x0001_003F,
		constitutional_salt = 0x5EED_4353_CA11_2026,
		zero_float_locked   = 1,
		belnap_non_cancel   = 1,
		cold_h_integrity    = 1,
		mother_immutable    = 1,
		zero_raw_buffer     = 1,
		seam02_quiet_guard  = 1,
	}
}

cs_mother_sha256 :: proc(m: ^CS_Mother_Constitutional_State) -> [32]u8 {
	raw := ([^]u8)(m)[:size_of(CS_Mother_Constitutional_State)]
	return cs_sha256_bytes(raw)
}

cs_capsule_sha256 :: proc(c: ^CS_Capsule_64) -> [32]u8 {
	raw := ([^]u8)(c)[:size_of(CS_Capsule_64)]
	return cs_sha256_bytes(raw)
}

// Deterministic SplitMix64 PRNG (fresh held-out seeds 10000+ / 20000+).
CS_Rng :: struct {
	s: u64,
}

cs_rng_seed :: #force_inline proc "contextless" (seed: u64) -> CS_Rng {
	return CS_Rng{s = seed * 0x9e37_79b9_7f4a_7c15 + 0xbf58_476d_1ce4_e5b9}
}

cs_rng_u64 :: #force_inline proc "contextless" (r: ^CS_Rng) -> u64 {
	r.s += 0x9e37_79b9_7f4a_7c15
	z := r.s
	z = (z ~ (z >> 30)) * 0xbf58_476d_1ce4_e5b9
	z = (z ~ (z >> 27)) * 0x94d0_49bb_1331_11eb
	return z ~ (z >> 31)
}

cs_rng_pick :: #force_inline proc "contextless" (r: ^CS_Rng, k: int) -> int {
	return int(cs_rng_u64(r) % u64(k))
}

cs_rng_x16 :: #force_inline proc "contextless" (r: ^CS_Rng) -> u16 {
	return u16(cs_rng_u64(r) & 0xFFFF)
}

cs_rng_pm1 :: #force_inline proc "contextless" (r: ^CS_Rng) -> i8 {
	return 1 if (cs_rng_u64(r) & 1) != 0 else -1
}

cs_rng_perm16 :: proc "contextless" (r: ^CS_Rng, perm: ^[CS_D]int) {
	for i in 0..<CS_D { perm[i] = i }
	for i := CS_D - 1; i > 0; i -= 1 {
		j := cs_rng_pick(r, i + 1)
		perm[i], perm[j] = perm[j], perm[i]
	}
}

// Canonical majority helper: bit i in x == +1 if (x>>i)&1 == 1 else -1.
// Bit i in sgn == 1 means coefficient +1; bit i == 0 means coefficient -1.
// Canonicalization guarantees the LSB of mask always has coefficient +1.
cs_canon_maj :: proc "contextless" (mask_in, sgn_in: u16) -> CS_State_Fn {
	if mask_in == 0 {
		return CS_State_Fn{out_sgn = 1, kind = 0}
	}
	lsb := mask_in & (0 - mask_in)
	sgn := sgn_in & mask_in
	if (sgn & lsb) == 0 {
		sgn = (~sgn) & mask_in
	}
	return CS_State_Fn{mask = mask_in, sgn = sgn, out_sgn = 1, kind = 0}
}

cs_fn_eq :: #force_inline proc "contextless" (a, b: CS_State_Fn) -> bool {
	return a.kind == b.kind && a.mask == b.mask && a.sgn == b.sgn && a.aux_a == b.aux_a
}

// Evaluate CS_State_Fn on packed x (bit i == 1 => +1, bit i == 0 => -1).
// Returns +1 or -1 including out_sgn.
cs_fn_eval_pm1 :: #force_inline proc "contextless" (fn: CS_State_Fn, x: u16) -> i8 {
	val: i8 = 1
	switch fn.kind {
	case 0: // Maj: coeff[i]=+1 iff sgn bit i is 1. x_i*c_i = +1 iff x_i == sgn_i.
		k := cs_pop16(fn.mask)
		if k == 0 {
			val = 1
		} else {
			pos := cs_pop16((~(x ~ fn.sgn)) & fn.mask)
			// sum = 2*pos - k >= 0 <=> 2*pos >= k
			val = 1 if pos * 2 >= k else -1
		}
	case 1: // Xor2 over the 2 bits in mask: product of (+1/-1) bits
		zeros := cs_pop16((~x) & fn.mask)
		val = -1 if (zeros & 1) != 0 else 1
	case 2: // Xor3 over the 3 bits in mask
		zeros := cs_pop16((~x) & fn.mask)
		val = -1 if (zeros & 1) != 0 else 1
	case:
		val = 1
	}
	return val if fn.out_sgn >= 0 else -val
}

cs_x_bit_pm1 :: #force_inline proc "contextless" (x: u16, i: int) -> i64 {
	return 1 if ((x >> uint(i)) & 1) != 0 else -1
}

// Sort descending copy of |v| for matched-filter width selector.
cs_infer_width_mf :: proc "contextless" (v: ^[CS_D]i64, widths: []int) -> (best_k: int, best_sc: i64) {
	a: [CS_D]i64
	norm2: i128 = 0
	for i in 0..<CS_D {
		av := cs_iabs64(v[i])
		a[i] = av
		norm2 += i128(av) * i128(av)
	}
	if norm2 == 0 {
		return widths[0], 0
	}
	for i in 1..<CS_D {
		key := a[i]
		j := i - 1
		for j >= 0 && a[j] < key {
			a[j + 1] = a[j]
			j -= 1
		}
		a[j + 1] = key
	}
	best_k = widths[0]
	best_sc = -1_000_000_000
	for k in widths {
		ts: i128 = 0
		lim := k if k < CS_D else CS_D
		for i in 0..<lim {
			ts += i128(a[i])
		}
		sc := i64((i128(10000) * ts * ts) / (i128(k) * norm2))
		if sc > best_sc {
			best_sc = sc
			best_k = k
		}
	}
	return best_k, best_sc
}

cs_top_k_maj :: proc "contextless" (score: ^[CS_D]i64, k: int) -> (fn: CS_State_Fn, vec: [CS_D]i8) {
	idx: [CS_D]int
	for i in 0..<CS_D { idx[i] = i }
	for i in 1..<CS_D {
		ki := idx[i]
		kv := cs_iabs64(score[ki])
		j := i - 1
		for j >= 0 {
			jv := cs_iabs64(score[idx[j]])
			if jv < kv || (jv == kv && idx[j] > ki) {
				idx[j + 1] = idx[j]
				j -= 1
			} else {
				break
			}
		}
		idx[j + 1] = ki
	}
	mask: u16 = 0
	sgn: u16 = 0
	lim := k if k < CS_D else CS_D
	for r in 0..<lim {
		c := idx[r]
		if score[c] == 0 { continue }
		mask |= u16(1) << uint(c)
		if score[c] > 0 {
			sgn |= u16(1) << uint(c)
		}
	}
	fn = cs_canon_maj(mask, sgn)
	for i in 0..<CS_D {
		if ((fn.mask >> uint(i)) & 1) != 0 {
			vec[i] = 1 if ((fn.sgn >> uint(i)) & 1) != 0 else -1
		}
	}
	return fn, vec
}

cs_align_sign :: proc "contextless" (u_raw: ^[CS_D]i64, f: CS_State_Fn) -> i8 {
	dot: i128 = 0
	for i in 0..<CS_D {
		if ((f.mask >> uint(i)) & 1) != 0 {
			c: i128 = 1 if ((f.sgn >> uint(i)) & 1) != 0 else -1
			dot += i128(u_raw[i]) * c
		}
	}
	return 1 if dot >= 0 else -1
}

// Combinatorial triple index for D=16 (0..559 exact).
cs_triple_index :: #force_inline proc "contextless" (a_in, b_in, c_in: int) -> int {
	a, b, c := a_in, b_in, c_in
	if a > b { a, b = b, a }
	if b > c { b, c = c, b }
	if a > b { a, b = b, a }
	r0 := CS_D - 1 - a
	r1 := CS_D - 1 - b
	r2 := CS_D - 1 - c
	c3 := (r0 * (r0 - 1) * (r0 - 2)) / 6 if r0 >= 3 else 0
	c2 := (r1 * (r1 - 1)) / 2 if r1 >= 2 else 0
	return (CS_TRIPLES - 1) - (c3 + c2 + r2)
}

cs_bt3_reset :: proc "contextless" (bt: ^CS_BoolTensor3) {
	bt^ = {}
}

cs_bt3_add :: proc "contextless" (bt: ^CS_BoolTensor3, x: u16, y_pm1: i8) {
	s: [CS_D]i32
	yi := i32(y_pm1)
	for i in 0..<CS_D {
		si: i32 = 1 if ((x >> uint(i)) & 1) != 0 else -1
		s[i] = si
		bt.m1[i] += si * yi
	}
	idx := 0
	for i in 0..<CS_D {
		si := s[i] * yi
		for j in (i + 1)..<CS_D {
			sij := si * s[j]
			for k in (j + 1)..<CS_D {
				bt.c3[idx] += sij * s[k]
				idx += 1
			}
		}
	}
}

cs_bt3_best_triple :: proc "contextless" (bt: ^CS_BoolTensor3) -> (a, b, c: int, val: i32) {
	best_abs: i32 = -1
	idx := 0
	for i in 0..<CS_D {
		for j in (i + 1)..<CS_D {
			for k in (j + 1)..<CS_D {
				v := bt.c3[idx]
				av := cs_iabs32(v)
				if av > best_abs {
					best_abs = av
					a, b, c = i, j, k
					val = v
				}
				idx += 1
			}
		}
	}
	return a, b, c, val
}

cs_tile_reset :: proc "contextless" (t: ^Chronospindle_Tile, mother: ^CS_Mother_Constitutional_State, m_hash: [32]u8) {
	_ = mother
	t^ = {}
	t.mother_hash = m_hash
	t.last_bus.magic_ver = CS_BUS_MAGIC
	t.vernalis.active_slot = -1
	for i in 0..<CS_MAX_VERNALIS {
		t.vernalis.shadow_state[i] = -1
	}
}

cs_bus_emit :: proc "contextless" (
	t: ^Chronospindle_Tile,
	msg_kind, src_tile, dst_tile, belnap: u8,
	input_x, prev_x: u64,
	state_bits, state_valid_mask, obs_y, pred_y, ref_id: u16,
	delta_rent: i16,
	aux_u32: u32,
) -> Twin_Tile_Bus_64 {
	tag := cs_mix64(t.continuance.tick_t, input_x ~ (u64(obs_y) << 16) ~ (u64(pred_y) << 32) ~ (u64(ref_id) << 48))
	pkt := Twin_Tile_Bus_64{
		magic_ver        = CS_BUS_MAGIC,
		msg_kind         = msg_kind,
		src_tile         = src_tile,
		dst_tile         = dst_tile,
		belnap           = belnap,
		tick_t           = t.continuance.tick_t,
		event_e          = t.continuance.event_e,
		trans_tau        = t.continuance.trans_tau,
		input_x          = input_x,
		prev_x           = prev_x,
		state_bits       = state_bits,
		state_valid_mask = state_valid_mask,
		obs_y            = obs_y,
		pred_y           = pred_y,
		ref_id           = ref_id,
		delta_rent       = delta_rent,
		aux_u32          = aux_u32,
		custody_tag      = tag,
	}
	t.last_bus = pkt
	t.bus_sent += 1
	return pkt
}
