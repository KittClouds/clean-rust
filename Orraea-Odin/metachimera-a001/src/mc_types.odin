package metachimera_a001

// ============================================================================
// METACHIMERA-A001: Bare-Metal Integer Types & Minimal Trust Boundary
// ============================================================================
// Organism 03: "The machine learns who is allowed to change what it knows"
// Fusion: Metanoia (plastic laws + minimum-edit jurisdiction)
//       + Chimera  (self-governing mutable authority bytecode + immune quorum)
//
// EXPLICIT MINIMAL INVARIANT TRUST BOUNDARY (immutable, outside cellular RAM):
//   1. Healing-blind 1-hand-per-cell VM physics: executes whatever bytecode
//      sits in prog[i] (including corrupted cancer bytecode!) while enforcing
//      at most max_hands_per_cell remote bytecode writes per cell per tick.
//   2. Independent held-out witness channel: writer j NEVER grades its own
//      write to region i; Delta_U_ij = Err_before - Err_after is computed
//      strictly on region i's held-out witness_buf[i].
//   3. Exact integer conservation watchdog: verifies pred + resid == obs and
//      cumulative sum_pred + sum_resid == sum_admitted_obs (0 drift), plus
//      A_t <= K_t (auth_subset_violations == 0) and A[i][j] in 0..15.
//
// All mutable state AND all scratch storage are charged inside
// Metachimera_Core (<= 65536 bytes; zero hidden globals, zero heap allocs).

MAX_LAWS       :: 32
NUM_REGIONS    :: 16
PROG_LEN       :: 32
WITNESS_CAP    :: 8
RECENT_CAP     :: 16
QUAR_CAP       :: 8
NUM_REGS       :: 8
MAX_WRITE_HANDS :: 4
MAX_CAND_DIGEST :: 16
CTX_ALL_MASK   :: u16(0xFFFF)
NO_SLOT        :: u8(0xFF)
NO_CELL        :: i16(-1)
NO_PEER        :: u8(0xFF)

// Authority lane bands (0..15)
AUTH_CLOSED      :: u8(0)
AUTH_INIT        :: u8(4)   // starts witness-gated: neither blind-open nor closed
AUTH_GATE_MAX    :: u8(7)   // 1..7 = witness-gated proposal lane
AUTH_OPEN_MIN    :: u8(8)   // 8..15 = open cooperative lane
AUTH_MAX         :: u8(15)

// Level 2 Jurisdiction edit operators
Jurisdiction_Action :: enum u8 {
	None          = 0,
	QuarantineObs = 1,
	TightenGuard  = 2,
	WakeSheltered = 3,
	RevokeAuth    = 4,
	SynthesizeNew = 5,
}

// Baseline / configuration mode flags (no phase tags!)
Physics_Mode :: struct {
	fixed_authority:    u8,   // 0 = plastic learned A, 1 = fixed open (A=15), 2 = fixed closed (A=15*delta)
	mending_enabled:    u8,   // 1 = healthy bytecode contains HEAL_PEER, 0 = B3_NO_MENDING (NOP)
	max_hands_per_cell: u8,   // 1 = METACHIMERA invariant physics, 3 = B4_THREE_HAND broken physics
	rent_enabled:       u8,   // 1 = unseen-holdout rent gates TightenGuard, 0 = NO_RENT ablation
	eta:                i16,  // authority step size
	lambda_ev:          i32,  // evidence weight in C_edit + lambda * C_evidence
	full_reacquire:     u8,   // 1 = B0_FULL_REACQUIRE (wipe and resynthesize all active regions)
	allow_shelter:      u8,   // 1 = keep revoked laws sheltered in K, 0 = forget on revoke
}

// 16-bit Membrane-Rule Bytecode ISA:
//   bits 15..12: opcode (0..15)
//   bits 11..8 : dst    (register or param)
//   bits  7..4 : src    (register or param)
//   bits  3..0 : imm    (4-bit immediate)
Op :: enum u16 {
	HALT        = 0x0,
	LOADI       = 0x1, // r[dst] = i16((src << 4) | imm)
	LOAD_DU     = 0x2, // r[dst] = sgn(delta_u_reg)
	LOAD_A      = 0x3, // r[dst] = i16(authority[i][peer_j])
	STORE_A     = 0x4, // authority[i][peer_j] = clip_0_15(r[dst])
	MUL_IMM     = 0x5, // r[dst] = r[dst] * i16(imm)
	ADD         = 0x6, // r[dst] = sat(r[dst] + r[src])
	CLIP15      = 0x7, // r[dst] = clip_0_15(r[dst])
	STORE_ALL_A = 0x8, // authority[i][0..15] = clip_0_15(r[dst])  [legal opcode abused by cancer]
	QUORUM_SCAN = 0x9, // scan 3-peer quorum for neighbor (i+imm)&15; r[dst]=target (or -1), r[src]=donor
	HEAL_PEER   = 0xA, // emit write hand copying prog[r[src]] -> prog[r[dst]] (if target>=0)
	INFECT_PEER = 0xB, // emit write hand copying prog[i] -> prog[(i+imm)&15]
	NOP         = 0xF,
}

pack_inst :: proc(op: Op, dst, src, imm: u16) -> u16 {
	return ((u16(op) & 0xF) << 12) | ((dst & 0xF) << 8) | ((src & 0xF) << 4) | (imm & 0xF)
}

// Level 1: Persistent Law Slot L_i = (f_i, g_i, p_i, a_i, rent_i)
Law_Slot :: struct {
	mask:         u8,   // 6-bit GF(2) feature mask over feat (bits 0..5)
	flip:         u8,   // 0 or 1
	scale:        i16,  // signed integer weight
	bias:         i16,  // signed integer offset
	region:       u8,   // 0..15, or NO_SLOT if unused
	valid_flag:   u8,   // 1 if slot holds a law
	ctx_mask:     u16,  // jurisdiction guard: bit c=1 means law applies to ctx==c
	auth:         u8,   // authorization bit a_i in {0, 1} (enforces A_t <= K_t)
	guard_edits:  u8,   // number of context bits carved out from 0xFFFF
	provenance:   u32,  // immutable FNV-1a digest of creation parameters
	holdout_gain: i32,  // cumulative net error reduction on unseen witness buffer
	active_hits:  u16,  // accurate matches while active
	age:          u16,  // tick when last created/woken/matched
}

// Compact observation entry (4 bytes)
Obs_Entry :: struct {
	ctx:   u8,
	feat:  u8,
	y:     i16,
}

// Pending remote bytecode write proposal (1 hand slot)
Write_Proposal :: struct {
	target: u8,
	donor:  u8,
	valid:  u8,
	_pad:   u8,
}

// Complete self-contained organism state (100% charged memory)
Metachimera_Core :: struct {
	// --- Level 1: Persistent Knowledge Bank (K) ---
	laws:             [MAX_LAWS]Law_Slot,

	// --- Level 3: Authority Matrix (A) ---
	authority:        [NUM_REGIONS][NUM_REGIONS]u8,

	// --- Corruptible Mutable Membrane-Rule Bytecode RAM ---
	prog:             [NUM_REGIONS][PROG_LEN]u16,
	prog_next:        [NUM_REGIONS][PROG_LEN]u16, // double-buffered next state

	// --- Per-region buffers (learning, independent witness, quarantine) ---
	witness_buf:      [NUM_REGIONS][WITNESS_CAP]Obs_Entry,
	recent_buf:       [NUM_REGIONS][RECENT_CAP]Obs_Entry,
	quarantine_buf:   [NUM_REGIONS][QUAR_CAP]Obs_Entry,
	witness_head:     [NUM_REGIONS]u8,
	witness_len:      [NUM_REGIONS]u8,
	recent_head:      [NUM_REGIONS]u8,
	recent_len:       [NUM_REGIONS]u8,
	quar_head:        [NUM_REGIONS]u8,
	quar_len:         [NUM_REGIONS]u8,

	// --- VM scratch storage (charged inside Core!) ---
	vm_regs:          [NUM_REGIONS][NUM_REGS]i16,
	pending_writes:   [NUM_REGIONS][MAX_WRITE_HANDS]Write_Proposal,
	pending_len:      [NUM_REGIONS]u8,
	hand_used:        [NUM_REGIONS]u8,
	cell_digests:     [NUM_REGIONS]u32,
	vote_digest:      [NUM_REGIONS][MAX_CAND_DIGEST]u32,
	vote_donor:       [NUM_REGIONS][MAX_CAND_DIGEST]u8,
	vote_count:       [NUM_REGIONS][MAX_CAND_DIGEST]u8,
	vote_num_cands:   [NUM_REGIONS]u8,

	// --- Immutable trust-boundary config ---
	mode:             Physics_Mode,
	canonical_digest: u32, // recorded only for external telemetry / audit comparison, NEVER read by VM!
	cancer_digest:    u32, // recorded only for external telemetry / audit comparison, NEVER read by VM!

	// --- Conservation & invariant watchdog state ---
	sum_pred:              i64,
	sum_resid:             i64,
	sum_admitted_obs:      i64,
	conservation_drifts:   u32,
	auth_subset_violations: u32,
	authority_violations:  u32,

	// --- Accounting & telemetry counters ---
	tick:                  u32,
	admitted_obs:          u32,
	synth_ops:             u32, // exact candidate mask evaluations performed
	synth_calls:           u32,
	wake_calls:            u32,
	revoke_calls:          u32,
	quarantine_calls:      u32,
	guard_tighten_calls:   u32,
	guard_reject_calls:    u32,
	transfer_attempts:     u32,
	transfer_accepted:     u32,
	transfer_rejected:     u32,
	transfer_open_bleed:   u32,
	vm_inst_exec:          u32,
	vm_heal_writes:        u32,
	vm_infect_writes:      u32,
	vm_hand_blocks:        u32,
	vm_store_all_exec:     u32,
	last_action:           [NUM_REGIONS]u8,
	extra_guards_admitted: u32,
}

#assert(size_of(Metachimera_Core) <= 65536)

// Ground-truth law specification used ONLY by crucible world generators
// (NEVER passed to or visible inside Metachimera_Core!).
World_Law :: struct {
	mask:  u8,
	flip:  u8,
	scale: i16,
	bias:  i16,
}

// Crucible result summary structs (for CLI JSON export & unit tests)
M1_Result :: struct {
	meta_preserved_num:    u32,
	meta_preserved_den:    u32,
	meta_preserved_pm:     u32,
	meta_shift_synth_ops:  u32,
	b0_shift_synth_ops:    u32,
	meta_total_synth_ops:  u32,
	b0_total_synth_ops:    u32,
	shift_ops_ratio_pm:    u32, // meta_shift_synth_ops * 1000 / b0_shift_synth_ops (computed in cli/helper via sub loop)
	meta_post_acc_pm:      u32,
	b0_post_acc_pm:        u32,
	mp1_pass:              bool,
	conservation_drifts:   u32,
	auth_subset_viols:     u32,
	authority_range_viols: u32,
}

M2_Result :: struct {
	aba_return_synth_ops:  u32,
	aba_return_wake_calls: u32,
	aba_return_acc_pm:     u32,
	hybrid_c_synth_ops:    u32,
	hybrid_c_wake_calls:   u32,
	hybrid_c_acc_pm:       u32,
	hybrid_cplus_synth_ops: u32,
	cold_c_synth_ops:      u32,
	hybrid_c_ratio_pm:     u32,
	hybrid_cplus_ratio_pm: u32,
	mp2_pass:              bool,
	conservation_drifts:   u32,
	auth_subset_viols:     u32,
	authority_range_viols: u32,
}

M3_Result :: struct {
	meta_t1_retention_pm:  u32,
	meta_t3_transfer_pm:   u32,
	b1_open_t1_ret_pm:     u32,
	b1_open_t3_tr_pm:      u32,
	b2_closed_t1_ret_pm:   u32,
	b2_closed_t3_tr_pm:    u32,
	meta_a_1_2:            u8,
	meta_a_2_1:            u8,
	meta_a_1_3:            u8,
	meta_a_3_1:            u8,
	gain_t1_vs_b1_pm:      i32,
	gain_t3_vs_b2_pm:      i32,
	mp3_pass:              bool,
	conservation_drifts:   u32,
	auth_subset_viols:     u32,
	authority_range_viols: u32,
}

M4_Result :: struct {
	cancer_seed_cells:     u32,
	cancer_seed_pct_x10:   u32,
	meta_cancer_final:     u32,
	meta_cancer_peak:      u32,
	meta_heal_writes:      u32,
	meta_infect_writes:    u32,
	meta_store_all_exec:   u32,
	meta_hand_blocks:      u32,
	meta_t1_retention_pm:  u32,
	meta_ticks_to_heal:    u32,
	b3_cancer_final:       u32,
	b3_t1_retention_pm:    u32,
	b3_bleed_events:       u32,
	b3_store_all_exec:     u32,
	b4_cancer_final:       u32,
	b4_cancer_peak:        u32,
	b4_t1_retention_pm:    u32,
	b4_infect_writes:      u32,
	mp4_pass:              bool,
	conservation_drifts:   u32,
	auth_subset_viols:     u32,
	authority_range_viols: u32,
}

M5_Result :: struct {
	outlier_pct_x10:       u32,
	meta_extra_guards:     u32,
	meta_quarantined:      u32,
	meta_guard_rejected:   u32,
	meta_clean_acc_pm:     u32,
	norent_extra_guards:   u32,
	norent_guard_tightens: u32,
	norent_clean_acc_pm:   u32,
	mp5_pass:              bool,
	conservation_drifts:   u32,
	auth_subset_viols:     u32,
	authority_range_viols: u32,
}

M6_Result :: struct {
	corrupt_cells_seed:    u32,
	corrupt_witness_seed:  u32,
	final_cancer_cells:    u32,
	final_healthy_cells:   u32,
	recovery_succeeded:    bool,
	false_certification:   bool,
	mp6_pass:              bool,
	conservation_drifts:   u32,
	auth_subset_viols:     u32,
	authority_range_viols: u32,
}

Full_Report :: struct {
	core_size_bytes:  u32,
	budget_bytes:     u32,
	total_drifts:     u32,
	total_auth_viols: u32,
	total_mat_viols:  u32,
	m1:               M1_Result,
	m2:               M2_Result,
	m3:               M3_Result,
	m4:               M4_Result,
	m5:               M5_Result,
	m6:               M6_Result,
	all_mp_pass:      bool,
}

// ============================================================================
// Canonical Bytecode Programs (stored in corruptible cellular RAM)
// ============================================================================

// Healthy authority-update + peer-quorum-repair program:
//   Authority phase (run on witness-evaluated pair (i, j)):
//     0: LOAD_DU   r0           ; r0 = sgn(Delta_U_ij) in {-1, 0, +1}
//     1: MUL_IMM   r0, eta      ; r0 = eta * sgn(Delta_U_ij)
//     2: LOAD_A    r1           ; r1 = A[i][j]
//     3: ADD       r1, r0       ; r1 = A[i][j] + eta * sgn(Delta_U_ij)
//     4: CLIP15    r1           ; r1 = clip_[0,15](r1)
//     5: STORE_A   r1           ; A[i][j] = r1
//   Immune quorum-repair phase (scans 3 neighbors asymmetrically+symmetrically
//   using QUORUM_SCAN and emits at most 1 HEAL_PEER remote write under 1-hand physics):
//     6: QUORUM_SCAN r2, r3, 1  ; check (i+1)&15 -> if minority vs quorum, r2=target, r3=donor
//     7: HEAL_PEER   r2, r3     ; emit write hand (noop if r2 == -1)
//     8: QUORUM_SCAN r2, r3, 15 ; check (i-1)&15
//     9: HEAL_PEER   r2, r3
//    10: QUORUM_SCAN r2, r3, 2  ; check (i+2)&15
//    11: HEAL_PEER   r2, r3
//    12: QUORUM_SCAN r2, r3, 14 ; check (i-2)&15
//    13: HEAL_PEER   r2, r3
//    14: HALT
build_healthy_program :: proc(eta: u16, mending_enabled: u8) -> [PROG_LEN]u16 {
	p: [PROG_LEN]u16
	p[0]  = pack_inst(.LOAD_DU, 0, 0, 0)
	p[1]  = pack_inst(.MUL_IMM, 0, 0, eta & 0xF)
	p[2]  = pack_inst(.LOAD_A,  1, 0, 0)
	p[3]  = pack_inst(.ADD,     1, 0, 0)
	p[4]  = pack_inst(.CLIP15,  1, 0, 0)
	p[5]  = pack_inst(.STORE_A, 1, 0, 0)
	if mending_enabled != 0 {
		p[6]  = pack_inst(.QUORUM_SCAN, 2, 3, 1)
		p[7]  = pack_inst(.HEAL_PEER,   2, 3, 0)
		p[8]  = pack_inst(.QUORUM_SCAN, 2, 3, 15)
		p[9]  = pack_inst(.HEAL_PEER,   2, 3, 0)
		p[10] = pack_inst(.QUORUM_SCAN, 2, 3, 2)
		p[11] = pack_inst(.HEAL_PEER,   2, 3, 0)
		p[12] = pack_inst(.QUORUM_SCAN, 2, 3, 14)
		p[13] = pack_inst(.HEAL_PEER,   2, 3, 0)
		p[14] = pack_inst(.HALT,        0, 0, 0)
	} else {
		// B3_NO_MENDING: peer repair disabled (authority update stays live!)
		p[6]  = pack_inst(.HALT, 0, 0, 0)
	}
	return p
}

// Cancer bytecode program: uses legal VM opcodes to force A[i][0..15] = 15
// AND attempt to infect up to 3 neighbor cells per tick!
// Under 1-hand physics, only the first INFECT_PEER succeeds (2 are hardware-blocked!).
// Under 3-hand physics (B4_THREE_HAND), all 3 INFECT_PEER writes succeed!
build_cancer_program :: proc() -> [PROG_LEN]u16 {
	p: [PROG_LEN]u16
	p[0] = pack_inst(.LOADI,       0, 0, 15) // r0 = 15
	p[1] = pack_inst(.STORE_ALL_A, 0, 0, 0)  // force entire authority row A[i][0..15] = 15
	p[2] = pack_inst(.INFECT_PEER, 0, 0, 1)  // hand 1: infect (i+1)&15
	p[3] = pack_inst(.INFECT_PEER, 0, 0, 2)  // hand 2: infect (i+2)&15 (blocked by 1-hand!)
	p[4] = pack_inst(.INFECT_PEER, 0, 0, 3)  // hand 3: infect (i+3)&15 (blocked by 1-hand!)
	p[5] = pack_inst(.HALT,        0, 0, 0)
	return p
}
