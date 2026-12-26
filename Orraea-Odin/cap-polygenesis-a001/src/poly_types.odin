package cap_polygenesis

// ============================================================================
// CAP-POLYGENESIS-a001 · Scientific Reference Branch (All 5 CAP Branches)
//   - CAP-POLY   : Cooperative dual-pool, pair/triple coalitions, interaction id
//   - CAP-TOPO   : Ternary support morphogenesis (grow/retract/split/merge)
//   - CAP-SUSCEPT: Perturbation susceptibility Delta_ij(delta), gauge-invariant
//   - CAP-CUSTOS : Atomic transactional conservation + rollback + live CbWA
//   - CAP-METRON : Causal objective plasticity (L1/L2/TrimL2/Clipped/Hybrid/Adapt)
//
// Live frozen donors imported read-only:
//   - credit/src (crd_clamp, crd_bitlen_u64, crd_sgn)
//   - cbwa-v2/src (seal_generation_envelope, verify_gen_chain_handoff, reconstitute)
//   - cap-frozen/src (frozen reference baseline on S1..S6)
//
// Zero floats, zero `do`, zero scenario-ID leakage into learner, u64 counters
// (tested past 16-bit 65,535 boundary!), honest 10-category memory accounting.
// ============================================================================

import "core:math/bits"

POLY_MAGIC        :: u32(0x4350_5031) // "CPP1"
POLY_MAX_N        :: 128
POLY_WORDS        :: 2                // 2 * 64 = 128 bits
POLY_MAX_F        :: 16               // Up to 16 factor slots
POLY_MAX_E        :: 16384            // Full 128x128 sparse capacity
POLY_HASH_CAP     :: 32768            // Power-of-two O(1) sparse hash index
POLY_HASH_MSK     :: u32(POLY_HASH_CAP - 1)
POLY_POOL_CAP     :: 24               // Top-K dual candidate pool capacity

Factor_State :: enum u8 {
	FREE      = 0,
	ACTIVE    = 1,
	SHELTERED = 2,
	EVICTED   = 3,
}

Objective_Kind :: enum u8 {
	OBJ_L1            = 0,
	OBJ_L2            = 1,
	OBJ_TRIMMED_L2    = 2,
	OBJ_CLIPPED_HUBER = 3,
	OBJ_HYBRID_ROBUST = 4,
	OBJ_ADAPTIVE_AUTO = 5, // Causal prequential selection across 0..4 (zero privileged labels!)
}

OBJ_NAMES := [6]string{
	"L1", "L2", "Trimmed_L2", "Clipped_Huber", "Hybrid_Robust", "Adaptive_Causal",
}

Arm_Id :: enum u8 {
	ARM_DIRECT_SPARSE      = 0,
	ARM_JOINT_LR_SPARSE    = 1,
	ARM_CAP_FROZEN_REF     = 2, // Actual cap-frozen baseline (N=16 S1..S6)
	ARM_GREEDY_SINGLE      = 3,
	ARM_MULTISTART_GREEDY  = 4, // Matched-budget multistart greedy
	ARM_COOP_NO_LIFECYCLE  = 5, // CAP-POLY without CAP-CUSTOS reversal/wake
	ARM_LIFECYCLE_NO_COOP  = 6, // CAP-CUSTOS without CAP-POLY coalitions
	ARM_FULL_POLYGENESIS   = 7, // Full integrated 5-branch CAP-POLYGENESIS
}

ARM_NAMES := [8]string{
	"Direct_Sparse",
	"Joint_LR_Sparse",
	"CAP_Frozen_Ref",
	"Greedy_Single",
	"Multistart_Greedy",
	"Coop_No_Lifecycle",
	"Lifecycle_No_Coop",
	"Full_CAP_Polygenesis",
}

// 128-bit mask helper (2 x u64) for N in {16, 32, 64, 128}
Mask128 :: [POLY_WORDS]u64

mask_get :: #force_inline proc "contextless" (m: Mask128, i: int) -> bool {
	return ((m[i >> 6] >> uint(i & 63)) & 1) != 0
}

mask_set :: #force_inline proc "contextless" (m: ^Mask128, i: int) {
	m[i >> 6] |= u64(1) << uint(i & 63)
}

mask_clr :: #force_inline proc "contextless" (m: ^Mask128, i: int) {
	m[i >> 6] &= ~(u64(1) << uint(i & 63))
}

mask_flip :: #force_inline proc "contextless" (m: ^Mask128, i: int) {
	m[i >> 6] ~= u64(1) << uint(i & 63)
}

mask_pop :: #force_inline proc "contextless" (m: Mask128) -> u32 {
	return u32(bits.count_ones(m[0])) + u32(bits.count_ones(m[1]))
}

mask_full :: #force_inline proc "contextless" (n: int) -> (m: Mask128) {
	if n >= 64 {
		m[0] = max(u64)
		if n >= 128 { m[1] = max(u64) }
		else if n > 64 { m[1] = (u64(1) << uint(n - 64)) - 1 }
	} else if n > 0 {
		m[0] = (u64(1) << uint(n)) - 1
	}
	return m
}

// Physically packed ternary-support rank-1 integer factor supporting N up to 128.
// Uses u64 ticks & IDs (ZERO 16-bit counter wrap!).
Poly_Factor :: struct {
	u_mask:   Mask128, // 16 B
	u_bits:   Mask128, // 16 B
	v_mask:   Mask128, // 16 B
	v_bits:   Mask128, // 16 B
	scale:    i32,     // 4 B (strictly positive canonical gauge!)
	state:    Factor_State, // 1 B
	flags:    u8,      // 1 B (bit 0 = coalition-born, bit 1 = split-born, bit 2 = merged-born)
	win_fill: u8,      // 1 B
	pad0:     u8,      // 1 B
	id:       u64,     // 8 B (64-bit unique ID — never wraps!)
	born_t:   u64,     // 8 B
	last_t:   u64,     // 8 B
	hits:     u64,     // 8 B
	misses:   u64,     // 8 B
	miss_win: u32,     // 4 B (rolling 24-tick contradiction window)
	n_dim:    u16,     // 2 B
	pad1:     u16,     // 2 B
} // 120 B exact

#assert(size_of(Poly_Factor) == 120)

// Physically sparse SoA residual E with O(1) open-addressed sparse index!
// Values are i32 (eliminates i16 truncation/saturation on large-scale habitats;
// explicit clamp bounds checked on every write!).
Poly_Sparse_E :: struct {
	key:       [POLY_MAX_E]u16,    // (row << 7) | col (exact for N <= 128)
	val:       [POLY_MAX_E]i32,    // exact i32 residual value
	count:     u32,                // live nonzero entries
	// O(1) hash index: 0 = empty, pos+1 = index in key/val arrays (honestly metered in memory accounting!)
	ht_key:    [POLY_HASH_CAP]u16,
	ht_pos_p1: [POLY_HASH_CAP]u16,
}

// Literal observation mask Omega (128 rows x 128 bits = 2,048 B)
Poly_Omega :: struct {
	rows:  [POLY_MAX_N]Mask128,
	n_dim: u16,
	count: u32,
}

// Canonical computational state (separate from diagnostic counters so failed tx rollback
// restores canonical state bit-for-bit while preserving failed-attempt diagnostic counts!).
Poly_Canonical_State :: struct {
	factors:     [POLY_MAX_F]Poly_Factor,
	e:           Poly_Sparse_E,
	omega:       Poly_Omega,
	n_dim:       u16,
	active_obj:  Objective_Kind,
	tick:        u64,
	next_fac_id: u64,
	// Causal objective rolling prequential scores (strictly from Omega, zero privileged labels!)
	obj_preq_err: [5]u64,
	obj_preq_cnt: [5]u64,
}

// Separate diagnostic telemetry counters (NOT rolled back on failed transactions!)
Poly_Diag_Counters :: struct {
	births:                  u64,
	coalition_births:        u64,
	reversals:               u64,
	wakes:                   u64,
	replacements:            u64,
	splits:                  u64,
	merges:                  u64,
	evictions:               u64,
	reacquisitions:          u64,
	refused:                 u64,
	tx_commits:              u64,
	tx_rollbacks:            u64,
	tx_overflow_refusals:    u64,
	tx_capacity_refusals:    u64,
	conserve_checks:         u64,
	conserve_drifts:         u64,
	incomplete_acquisitions: u64, // Section 2.4: explicitly counts clamped/incomplete updates!
	cand_evaluations:        u64,
	rejected_reconsidered:   u64,
	redundant_dedup_skipped: u64,
	obj_switches:            u64,
	donor_crd_calls:         u64,
	donor_cbwa_calls:        u64,
}

Poly_Candidate :: struct {
	f:          Poly_Factor,
	score_a:    i64,
	score_b:    i64,
	l2_drop_a:  i64,
	pool_id:    u8, // 0 = global/dominant pool A, 1 = local/residual pool B
	was_rej:    bool,
}

// Dual Candidate Pool + Rejected Reconsideration Cache (Section 3.1)
Poly_Pools :: struct {
	pool_a:     [POLY_POOL_CAP]Poly_Candidate,
	cnt_a:      int,
	pool_b:     [POLY_POOL_CAP]Poly_Candidate,
	cnt_b:      int,
	rej_cache:  [POLY_POOL_CAP]Poly_Candidate,
	rej_cnt:    int,
}

// Transient discovery workspace (explicitly separated from persistent model & honestly metered!)
Poly_Workspace :: struct {
	res:         [POLY_MAX_N][POLY_MAX_N]i32, // 64 KiB transient scratch ONLY during search
	vres:        [POLY_MAX_N][POLY_MAX_N]i32, // 64 KiB virtual residual scratch (E - A) for CAP-POLY
	snap_omega:  [POLY_MAX_N][POLY_MAX_N]i32, // 64 KiB conservation snapshot scratch
	backup_e:    Poly_Sparse_E,               // atomic rollback buffer
	backup_facs: [POLY_MAX_F]Poly_Factor,     // atomic factor rollback buffer
	pools:       Poly_Pools,
	// Baseline-only general integer low-rank state (for ARM_JOINT_LR_SPARSE)
	jlr_dq:      [4][POLY_MAX_N]i32,
	jlr_dk:      [4][POLY_MAX_N]i32,
}

// Section 2.5: Honest 10-Category Memory Accounting!
Poly_Mem_Accounting :: struct {
	active_logical_payload_b:    u64, // Active F packed bits + live E (key,val) + Omega bits
	sheltered_knowledge_b:       u64, // Sheltered F packed bits
	residual_storage_b:          u64, // Live sparse E entries (key + val)
	observation_metadata_b:      u64, // Omega bitmask for active N x N
	candidate_populations_b:     u64, // Poly_Pools resident bytes
	temporary_workspace_b:       u64, // Poly_Workspace scratch arrays
	allocated_capacity_b:        u64, // Full static size_of(Poly_Canonical_State)
	actual_resident_structures_b:u64, // Active+sheltered structs + live E + Omega + hash occupancy
	serialized_continuation_b:   u64, // Exact CbWA serialized continuation byte length
	peak_working_memory_b:       u64, // Canonical state + Workspace during peak discovery/tx
}

// Configurable Learner Hyperparameters (for hillclimbing & evolutionary refinement; ZERO scenario IDs!)
Poly_Config :: struct {
	arm:                 Arm_Id,
	objective:           Objective_Kind,
	enable_coop_pairs:   bool,
	enable_coop_triples: bool,
	enable_topo_morph:   bool, // grow/retract/split/merge support morphogenesis
	enable_lifecycle:    bool, // reverse/shelter/wake/replace/evict
	enable_rej_recons:   bool, // reconsider previously rejected candidates in coalitions
	max_active_f:        u8,   // 1..16
	pool_k:              u8,   // 4..16
	max_scale:           i32,  // e.g. 16 or 64
	update_clamp:        i32,  // e.g. 256 (inherited) or 32767 (wide); clamp hits ALWAYS counted!
	trim_thresh:         i32,  // outlier trim threshold (e.g. 7 or 12)
	clip_delta:          i32,  // Huber/clipped delta (e.g. 4 or 6)
	row_gain_lambda:     i64,  // CAP-TOPO support-relative coordinate penalty lambda
	min_support:         u8,   // minimum active rows/cols (e.g. 3 or 4)
	rev_win_len:         u8,   // contradiction window length (12..24)
	rev_miss_thr:        u8,   // contradiction reversal trigger
	cryst_interval:      u16,  // online discovery trigger cadence
	mdl_margin_bits:     i64,  // MDL admission margin in bits
}

// Deterministic SplitMix64 PRNG (BIT-EXACT parity with Python oracles/verify_polygenesis.py!)
poly_sm64 :: #force_inline proc "contextless" (state: ^u64) -> u64 {
	state^ += 0x9E37_79B9_7F4A_7C15
	z := state^
	z = (z ~ (z >> 30)) * 0xBF58_476D_1CE4_E5B9
	z = (z ~ (z >> 27)) * 0x94D0_49BB_1331_11EB
	return z ~ (z >> 31)
}

poly_mix64 :: #force_inline proc "contextless" (h, x: u64) -> u64 {
	z := h ~ (x + 0x9E37_79B9_7F4A_7C15 + (h << 6) + (h >> 2))
	z = (z ~ (z >> 30)) * 0xBF58_476D_1CE4_E5B9
	z = (z ~ (z >> 27)) * 0x94D0_49BB_1331_11EB
	return z ~ (z >> 31)
}

poly_abs64 :: #force_inline proc "contextless" (x: i64) -> i64 {
	return -x if x < 0 else x
}

// Full SplitMix64 avalanche split of (a, b) into {0, 1} for prequential Omega_A / Omega_B.
// Replaces inherited 1-multiply hash (which aliased rows 0..3 and blinded entire columns b=3,10,15 from Omega_A!).
poly_split_half :: #force_inline proc "contextless" (a, b: int) -> u64 {
	z := u64((a << 7) | b) + 0x9E37_79B9_7F4A_7C15
	z = (z ~ (z >> 30)) * 0xBF58_476D_1CE4_E5B9
	z = (z ~ (z >> 27)) * 0x94D0_49BB_1331_11EB
	return ((z ~ (z >> 31)) >> 63) & 1
}

poly_config_id :: proc "contextless" (c: Poly_Config) -> u64 {
	h := u64(0x504F_4C59_2026_0001)
	w0 := u64(c.arm) | (u64(c.objective) << 8) | (u64(c.enable_coop_pairs) << 16) |
		(u64(c.enable_coop_triples) << 17) | (u64(c.enable_topo_morph) << 18) |
		(u64(c.enable_lifecycle) << 19) | (u64(c.enable_rej_recons) << 20) |
		(u64(c.max_active_f) << 24) | (u64(c.pool_k) << 32) | (u64(c.min_support) << 40) |
		(u64(c.rev_win_len) << 48) | (u64(c.rev_miss_thr) << 56)
	h = poly_mix64(h, w0)
	w1 := u64(u32(c.max_scale)) | (u64(u32(c.update_clamp)) << 32)
	h = poly_mix64(h, w1)
	w2 := u64(u32(c.trim_thresh)) | (u64(u32(c.clip_delta)) << 16) | (u64(c.cryst_interval) << 32)
	h = poly_mix64(h, w2)
	h = poly_mix64(h, u64(c.row_gain_lambda))
	return poly_mix64(h, u64(c.mdl_margin_bits))
}

poly_mem_accounting :: proc "contextless" (st: ^Poly_Canonical_State, ser_bytes: u64) -> (mem: Poly_Mem_Accounting) {
	n := u64(st.n_dim)
	// Exact packed factor bit size: 4 * N bits (u_mask, u_bits, v_mask, v_bits) + 32-bit scale -> (N/2 + 4) bytes
	fac_pack := (n >> 1) + 4
	n_act, n_sh: u64 = 0, 0
	for i in 0 ..< POLY_MAX_F {
		if st.factors[i].state == .ACTIVE { n_act += 1 }
		else if st.factors[i].state == .SHELTERED { n_sh += 1 }
	}
	res_b := u64(st.e.count) * 6 // u16 key + i32 val = 6 B per live entry
	omg_b := (n * n + 7) >> 3    // exact N*N observation mask bits
	mem.active_logical_payload_b     = n_act * fac_pack + res_b + omg_b
	mem.sheltered_knowledge_b        = n_sh * fac_pack
	mem.residual_storage_b           = res_b
	mem.observation_metadata_b       = omg_b
	mem.candidate_populations_b      = u64(size_of(Poly_Pools))
	mem.temporary_workspace_b        = u64(size_of(Poly_Workspace))
	mem.allocated_capacity_b         = u64(size_of(Poly_Canonical_State))
	mem.actual_resident_structures_b = (n_act + n_sh) * u64(size_of(Poly_Factor)) + res_b + omg_b + u64(st.e.count) * 4
	mem.serialized_continuation_b    = ser_bytes
	mem.peak_working_memory_b        = u64(size_of(Poly_Canonical_State) + size_of(Poly_Workspace))
	return mem
}
