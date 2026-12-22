package reality_sigma

// ============================================================================
// REALITY-SIGMA-A001 · Standalone Heterogeneous Plastic Observer Block
// (Tile 3 peer to Glasswing & Chronospindle — zero shared mutable state.)
//
// Zero-float constitution:
//   - Zero floating-point types or arithmetic anywhere in src/.
//   - Zero `do` keyword anywhere in src/.
//   - Zero heap allocations in steady-state stepping.
//   - Zero edits to frozen Glasswing, Chronospindle, CBWA, Kitsune FST, Seeker.
//   - Authority: proposed / Qualification: HOLD.
// ============================================================================

import "core:crypto/sha2"
import "core:math/bits"

SIGMA_POLICY_ID     :: u32(0x5253_0001)
SIGMA_TILE_ID       :: u8(3) // Peer to Glasswing(0), Chronospindle(1), Ocellus_Seam(2)
SIGMA_BANK_CAP      :: 16
SIGMA_WIRES         :: 32
SIGMA_MAX_DELAY     :: 32
SIGMA_QUEUE_CAP     :: 33 // Holds delay + 1 entries cleanly without overwrite
SIGMA_CKPT_MAGIC    :: u32(0x5347_4D41) // "SGMA"
SIGMA_CKPT_VERSION  :: u16(1)
SIGMA_CKPT_HDR_LEN  :: 16
SIGMA_CKPT_SHA_LEN  :: 32
SIGMA_CORE_BYTES    :: 896
SIGMA_CKPT_BYTES    :: SIGMA_CKPT_HDR_LEN + SIGMA_CORE_BYTES + SIGMA_CKPT_SHA_LEN // 944 B

Obs_Policy :: enum u8 {
	Auto     = 0, // Uncapped adaptive 2/16 stochastic
	Fixed_2  = 1,
	Fixed_9  = 2,
	Fixed_16 = 3,
	Random   = 4,
	Oracle   = 5,
	Cap      = 6, // Budget-capped adaptive 2/16 stochastic (B_t >= 0)
	Carry    = 7, // Uncapped mod-32 conserved residual
	Bounded  = 8, // Budget-capped mod-32 conserved residual (B_t >= 0)
}

Bank_Mode :: enum u8 {
	Grow   = 0, // Recruit when min Hamming dist > 8
	Wide   = 1, // Recruit when min Hamming dist > 12
	Static = 2, // Fixed low-4-bit addressing (z & 15)
	Freeze = 3, // Recruit (> 8), never adapt prototype counters
	Mirror = 4, // Wide + negative-control global reversible sign inversion
}

Transducer_Kind :: enum u8 {
	Stochastic    = 0,
	Carry_Mod32   = 1,
	Det_Carry_Q8  = 2, // phase.c mode=0 reference
	Dither_Q8     = 3, // phase.c mode=1 candidate
	Phase_Off_Q8  = 4, // Low-cost deterministic wire phase-offset control
}

// 64-byte immutable constitutional anchor (peer to GW_Mother_Constitutional_State).
Sigma_Mother_Anchor_64 :: struct #align(64) {
	policy_id:            u32,    // 0..4
	tile_id:              u8,     // 4
	zero_float_locked:    u8,     // 5
	budget_non_neg_lock:  u8,     // 6
	gen_checked_feedback: u8,     // 7
	lineage_salt:         u64,    // 8..16
	bank_cap:             u16,    // 16..18
	wire_count:           u16,    // 18..20
	max_delay:            u16,    // 20..22
	standalone_block:     u16,    // 22..24
	reserved:             [40]u8, // 24..64
}
#assert(size_of(Sigma_Mother_Anchor_64) == 64 && align_of(Sigma_Mother_Anchor_64) == 64)

// 64-byte explicit inter-block bus frame for future composition with Glasswing / Chronospindle.
Sigma_Block_Bus_64 :: struct #align(64) {
	magic:          u32,    // 0..4
	src_tile:       u8,     // 4
	dst_tile:       u8,     // 5
	msg_kind:       u8,     // 6 (0=PREDICT, 1=TEACH, 2=INSPECT, 3=CKPT_REF, 4=RESET)
	pred_bit:       u8,     // 7
	tick:           u32,    // 8..12
	obs_word:       u32,    // 12..16
	slot_id:        u8,     // 16
	exposure:       u8,     // 17
	disagreement:   u8,     // 18
	obs_mode:       u8,     // 19
	slot_gen:       u16,    // 20..22
	flags:          u16,    // 22..24
	credit:         i32,    // 24..28
	vote_val:       i8,     // 28
	sign_state:     u8,     // 29
	recruited:      u8,     // 30
	teach_status:   u8,     // 31 (0=none, 1=applied, 2=stale_rej, 3=dup_rej)
	clocks_spent:   u64,    // 32..40
	lineage_tag:    u64,    // 40..48
	state_digest64: u64,    // 48..56
	reserved:       [8]u8,  // 56..64
}
#assert(size_of(Sigma_Block_Bus_64) == 64 && align_of(Sigma_Block_Bus_64) == 64)

// 32-byte replayable trace event (aligned with GW_Event_32).
Sigma_Event_32 :: struct #align(32) {
	tick:          u32, // 0..4
	obs_word:      u32, // 4..8
	slot:          u8,  // 8
	exposure:      u8,  // 9
	disagreement:  u8,  // 10
	pred_and_rec:  u8,  // 11 (b0=pred, b1=recruited, b2=obs_mode, b3=sign)
	credit:        i32, // 12..16
	slot_gen:      u16, // 16..18
	vote_after:    i8,  // 18
	teach_flags:   u8,  // 19
	popcnt_ops:    u16, // 20..22
	plast_writes:  u16, // 22..24
	state_hash64:  u64, // 24..32
}
#assert(size_of(Sigma_Event_32) == 32 && align_of(Sigma_Event_32) == 32)

// 64-byte read-only diagnostic snapshot.
Sigma_Inspect_64 :: struct #align(64) {
	tick:            u32,   // 0..4
	credit:          i32,   // 4..8
	n_slots:         u8,    // 8
	q_len:           u8,    // 9
	sign:            u8,    // 10
	mirror_cnt:      u8,    // 11
	policy:          u8,    // 12
	mode:            u8,    // 13
	last_slot:       u8,    // 14
	last_pred:       u8,    // 15
	clocks_spent:    u64,   // 16..24
	popcount_ops:    u64,   // 24..32
	plast_writes:    u64,   // 32..40
	teach_updates:   u64,   // 40..48
	stale_rejected:  u32,   // 48..52
	dup_rejected:    u32,   // 52..56
	recruits:        u32,   // 56..60
	budget_viols:    u32,   // 60..64
}
#assert(size_of(Sigma_Inspect_64) == 64 && align_of(Sigma_Inspect_64) == 64)

// Separate instrumentation counters (excluded from core-state physical footprint).
Sigma_Counters :: struct #align(64) {
	experiences:     u64,
	pulse_updates:   u64,
	pilot_evals:     u64,
	ext_evals:       u64,
	popcount_ops:    u64,
	plast_writes:    u64,
	teach_updates:   u64,
	budget_viols:    u32,
	stale_rejected:  u32,
	dup_rejected:    u32,
	recruits:        u32,
	replacements:    u32,
}
#assert(size_of(Sigma_Counters) == 80 || size_of(Sigma_Counters) == 128) // checked below

// Delayed feedback entry (4 bytes, bound to representation generation, not slot alone!).
Sigma_Feedback_Entry :: struct {
	slot:  u8,
	label: u8,
	gen:   u16,
}
#assert(size_of(Sigma_Feedback_Entry) == 4)

// Exact 896-byte (14 cache lines, <= 1 KiB) zero-pointer standalone core organism state.
Sigma_Core_State :: struct #align(64) {
	keys:              [SIGMA_BANK_CAP]u32,                       // 0..64   (64 B)
	traces:            [SIGMA_BANK_CAP][SIGMA_WIRES]i8,           // 64..576 (512 B)
	votes:             [SIGMA_BANK_CAP]i8,                        // 576..592 (16 B)
	residuals:         [SIGMA_WIRES]u16,                          // 592..656 (64 B, holds 0..510 Q8 or 0..31 mod-32)
	slot_gen:          [SIGMA_BANK_CAP]u16,                       // 656..688 (32 B, generation identity per slot)
	queue:             [SIGMA_QUEUE_CAP]Sigma_Feedback_Entry,     // 688..820 (132 B, delay <= 32)
	credit:            i32,                                       // 820..824
	tick:              u32,                                       // 824..828
	rng_state:         u32,                                       // 828..832 (xorshift32)
	dither_rng:        u32,                                       // 832..836 (xorshift32)
	next_gen:          u16,                                       // 836..838
	last_slot:         u8,                                        // 838
	last_pred:         u8,                                        // 839
	last_word:         u32,                                       // 840..844
	last_disagreement: u8,                                        // 844
	last_exposure:     u8,                                        // 845
	last_recruited:    u8,                                        // 846
	last_obs_mode:     u8,                                        // 847
	n_slots:           u8,                                        // 848
	sign:              u8,                                        // 849
	mirror_cnt:        u8,                                        // 850
	delay:             u8,                                        // 851
	policy:            u8,                                        // 852
	mode:              u8,                                        // 853
	q_head:            u8,                                        // 854
	q_tail:            u8,                                        // 855
	q_len:             u8,                                        // 856
	enforce_gen_check: u8,                                        // 857 (1 = reject stale gen; 0 = legacy slot-only parity)
	last_valid:        u8,                                        // 858
	last_teach_status: u8,                                        // 859 (0=none, 1=applied, 2=stale, 3=dup)
	last_teach_slot:   u8,                                        // 860
	last_teach_label:  u8,                                        // 861
	pad_b:             [2]u8,                                     // 862..864
	clocks_spent:      u64,                                       // 864..872
	lineage_tag:       u64,                                       // 872..880
	last_teach_seq:    u32,                                       // 880..884
	epoch:             u32,                                       // 884..888
	policy_id:         u32,                                       // 888..892
	teach_seq_counter: u32,                                       // 892..896
}
#assert(size_of(Sigma_Core_State) == SIGMA_CORE_BYTES && align_of(Sigma_Core_State) == 64)

// Compact 512-byte packed-nibble comparison state (G4 footprint vs speed trade-off).
Sigma_Packed_512 :: struct #align(64) {
	keys:          [SIGMA_BANK_CAP]u32,          // 64 B
	traces_nibble: [SIGMA_BANK_CAP][16]u8,       // 256 B (512 signed [-7..7] offset-8 nibbles)
	votes_nibble:  [8]u8,                        // 8 B (16 signed [-7..7] offset-8 nibbles)
	residuals_q8:  [SIGMA_WIRES]u16,             // 64 B
	slot_gen:      [SIGMA_BANK_CAP]u16,          // 32 B
	credit:        i32,                          // 4 B (aligned at 424)
	tick:          u32,                          // 4 B
	rng_state:     u32,                          // 4 B
	dither_rng:    u32,                          // 4 B
	queue_packed:  [33]u16,                      // 66 B (slot:4, label:1, gen_lo:11)
	ctrl:          [6]u8,                        // 6 B (total = 512 B exact!)
}
#assert(size_of(Sigma_Packed_512) == 512 && align_of(Sigma_Packed_512) == 64)

// Standalone heterogeneous computational block (zero shared mutable state across instances).
Sigma_Block :: struct #align(64) {
	mother:   Sigma_Mother_Anchor_64,
	core:     Sigma_Core_State,
	counters: Sigma_Counters,
}

// Bitwise & saturating arithmetic helpers (zero floats).
sigma_pop32 :: #force_inline proc "contextless" (x: u32) -> int {
	return int(bits.count_ones(x))
}

sigma_sat_i8_7 :: #force_inline proc "contextless" (v: int) -> i8 {
	if v > 7 {
		return 7
	}
	if v < -7 {
		return -7
	}
	return i8(v)
}

sigma_sat_i16 :: #force_inline proc "contextless" (v: int, lo, hi: int) -> i16 {
	if v > hi {
		return i16(hi)
	}
	if v < lo {
		return i16(lo)
	}
	return i16(v)
}

sigma_iabs_i8 :: #force_inline proc "contextless" (v: i8) -> int {
	return -int(v) if v < 0 else int(v)
}

// Native xorshift32 PRNG — exact bit-for-bit match to phase.c draw() and Glasswing GW_Rng.
sigma_rng_next :: #force_inline proc "contextless" (s: ^u32) -> u32 {
	x := s^
	if x == 0 {
		x = 0x6d2b_79f5
	}
	x ~= x << 13
	x ~= x >> 17
	x ~= x << 5
	s^ = x
	return x
}

sigma_mix64 :: #force_inline proc "contextless" (h, x: u64) -> u64 {
	z := h ~ (x + 0x9e37_79b9_7f4a_7c15 + (h << 6) + (h >> 2))
	z = (z ~ (z >> 30)) * 0xbf58_476d_1ce4_e5b9
	z = (z ~ (z >> 27)) * 0x94d0_49bb_1331_11eb
	return z ~ (z >> 31)
}

// Little-endian wire helpers matching glasswing-tempest-a002.
sigma_put_u16 :: #force_inline proc "contextless" (dst: []u8, off: int, v: u16) {
	dst[off]     = u8(v)
	dst[off + 1] = u8(v >> 8)
}

sigma_put_u32 :: #force_inline proc "contextless" (dst: []u8, off: int, v: u32) {
	dst[off]     = u8(v)
	dst[off + 1] = u8(v >> 8)
	dst[off + 2] = u8(v >> 16)
	dst[off + 3] = u8(v >> 24)
}

sigma_put_u64 :: #force_inline proc "contextless" (dst: []u8, off: int, v: u64) {
	for i in 0 ..< 8 {
		dst[off + i] = u8(v >> uint(i * 8))
	}
}

sigma_get_u16 :: #force_inline proc "contextless" (src: []u8, off: int) -> u16 {
	return u16(src[off]) | (u16(src[off + 1]) << 8)
}

sigma_get_u32 :: #force_inline proc "contextless" (src: []u8, off: int) -> u32 {
	return u32(src[off]) | (u32(src[off + 1]) << 8) | (u32(src[off + 2]) << 16) | (u32(src[off + 3]) << 24)
}

sigma_get_u64 :: #force_inline proc "contextless" (src: []u8, off: int) -> u64 {
	v: u64 = 0
	for i in 0 ..< 8 {
		v |= u64(src[off + i]) << uint(i * 8)
	}
	return v
}

sigma_sha256 :: proc(data: []u8) -> (out: [32]u8) {
	ctx: sha2.Context_256
	sha2.init_256(&ctx)
	if len(data) > 0 {
		sha2.update(&ctx, data)
	}
	sha2.final(&ctx, out[:])
	return out
}

sigma_make_mother :: proc "contextless" (salt: u64 = 0x5253_A001_2026_1221) -> Sigma_Mother_Anchor_64 {
	return Sigma_Mother_Anchor_64{
		policy_id            = SIGMA_POLICY_ID,
		tile_id              = SIGMA_TILE_ID,
		zero_float_locked    = 1,
		budget_non_neg_lock  = 1,
		gen_checked_feedback = 1,
		lineage_salt         = salt,
		bank_cap             = SIGMA_BANK_CAP,
		wire_count           = SIGMA_WIRES,
		max_delay            = SIGMA_MAX_DELAY,
		standalone_block     = 1,
	}
}
