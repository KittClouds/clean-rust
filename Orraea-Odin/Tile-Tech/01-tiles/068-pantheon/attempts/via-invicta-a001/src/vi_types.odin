package via_invicta

import "core:crypto/sha2"

// PANTHEON · VIA INVICTA-a001 ("The Unwalked Labyrinth")
// Strict integer-only ABI. Zero floating-point types or literals. Zero inline `do`.
// Frozen Seeker Mother SHA-256 must remain immutable:
// e1adacbf1109c7b371276575012e32535e72411b8e8dbe7d32521f75d905d8f8

VI_POLICY_ID :: u32(0x5649_0001)
VI_MAX_EXPLICIT_NODES :: 4096
VI_MAX_STRESS_NODES   :: 65536
VI_MAX_DEG            :: 16
VI_MAX_MEM            :: 128
VI_MAX_ECHOES         :: 32
VI_MAX_HYPS           :: 16
VI_MAX_DEPTH          :: 16
VI_MAX_SKILLS         :: 8
VI_MAX_STEPS          :: 512

VI_DIM_LADDER :: [13]u16{2, 3, 4, 5, 6, 8, 12, 16, 24, 32, 64, 128, 256}

Labyrinth_Id :: enum u8 {
	M00_Classical       = 0,
	M01_Braided         = 1,
	M02_Hypercube       = 2,
	M03_Fractal         = 3,
	M04_Cathedral       = 4,
	M05_Mobius          = 5,
	M06_Klein           = 6,
	M07_Torus           = 7,
	M08_Hyperbolic      = 8,
	M09_Spherical       = 9,
	M10_Fiber           = 10,
	M11_Monodromy       = 11,
	M12_Lawvere         = 12,
	M13_Nonconservative = 13,
	M14_Minotaur        = 14,
	M15_FalseHeaven     = 15,
	M16_Mirror          = 16,
	M17_TwinWorlds      = 17,
	M18_SleepingExit    = 18,
	M19_Chronos         = 19,
	M20_Proteus         = 20,
	M21_VanishingRoad   = 21,
	M22_ShatteredCompass = 22,
	M23_FalseProphet    = 23,
	M24_SilencedCourt   = 24,
	M25_TyrantJester    = 25,
	M26_RecursivePrison = 26,
	M27_Hydra           = 27,
	M28_Palimpsest      = 28,
	M29_Tartarus        = 29,
}

LABYRINTH_NAMES := [30]string{
	"M00_Classical", "M01_Braided", "M02_Hypercube", "M03_Fractal", "M04_Cathedral",
	"M05_Mobius", "M06_Klein", "M07_Torus", "M08_Hyperbolic", "M09_Spherical",
	"M10_Fiber", "M11_Monodromy", "M12_Lawvere", "M13_Nonconservative", "M14_Minotaur",
	"M15_FalseHeaven", "M16_Mirror", "M17_TwinWorlds", "M18_SleepingExit", "M19_Chronos",
	"M20_Proteus", "M21_VanishingRoad", "M22_ShatteredCompass", "M23_FalseProphet", "M24_SilencedCourt",
	"M25_TyrantJester", "M26_RecursivePrison", "M27_Hydra", "M28_Palimpsest", "M29_Tartarus",
}

// Distinguishing mechanisms for the Impossible Corridor (Twin Worlds W_0, W_1)
Twin_Mechanism :: enum u8 {
	None_ZeroInfo         = 0, // Balanced 50% ceiling negative control
	Cheap_Reversible_Int  = 1,
	Distant_Observation   = 2,
	Temporal_Signature    = 3,
	Loop_Transform        = 4,
	Paid_CF_Query         = 5,
	Inherited_Invariant   = 6,
	Combined_Witnesses    = 7, // Individually insufficient witnesses A and B; joint determines world
}

TWIN_MECH_NAMES := [8]string{
	"none_zero_info",
	"cheap_reversible_interv",
	"distant_observation",
	"temporal_signature",
	"loop_transform",
	"paid_cf_query",
	"inherited_invariant",
	"combined_witnesses",
}

// Distinction of evidence source inside Echo instrumentation (Section 6)
Info_Source_Kind :: enum u8 {
	Internal_Sim      = 0, // creature's own internal belief model
	Real_Intervention = 1, // physical probe in actual world (billed C_move/C_query)
	Model_Query       = 2, // bounded transition model query (billed C_model)
	Auth_Sim_Oracle   = 3, // privileged simulator access (ONLY I12_OracleSimArm, billed C_query!)
	Prior_Knowledge   = 4, // inherited childhood capsule law
	Referee_Only      = 5, // forbidden across creature socket
}

// Primary A00..A07 factorial + 11 causal interventions + OracleSimArm
Agent_Arm :: enum u8 {
	A00_Off_Off_Virgin    = 0,
	A01_On_Off_Virgin     = 1,
	A02_Off_On_Virgin     = 2,
	A03_On_On_Virgin      = 3,
	A04_Off_Off_Mature    = 4,
	A05_On_Off_Mature     = 5,
	A06_Off_On_Mature     = 6,
	A07_On_On_Mature      = 7,
	I01_RandEchoVerdict   = 8,
	I02_StaleEcho         = 9,
	I03_WrongMazeEcho     = 10,
	I04_CorruptLineage    = 11,
	I05_WrongCourtArb     = 12,
	I06_AuthoritylessCourt = 13,
	I07_UnconsumedEcho    = 14,
	I08_MatchedBudgetRand = 15,
	I09_MatchedBudgetDet  = 16,
	I10_SelectiveRestore  = 17,
	I11_OriginalSeekerM1  = 18,
	I12_OracleSimArm      = 19,
}

ARM_NAMES := [20]string{
	"A00_Off_Off_Virgin", "A01_On_Off_Virgin", "A02_Off_On_Virgin", "A03_On_On_Virgin",
	"A04_Off_Off_Mature", "A05_On_Off_Mature", "A06_Off_On_Mature", "A07_On_On_Mature",
	"I01_RandEchoVerdict", "I02_StaleEcho", "I03_WrongMazeEcho", "I04_CorruptLineage",
	"I05_WrongCourtArb", "I06_AuthoritylessCourt", "I07_UnconsumedEcho", "I08_MatchedBudgetRand",
	"I09_MatchedBudgetDet", "I10_SelectiveRestore", "I11_OriginalSeekerM1", "I12_OracleSimArm",
}

// 14 competitive navigation baselines (Section 9)
Baseline_Kind :: enum u8 {
	B00_Random         = 0,
	B01_DFS            = 1,
	B02_BFS            = 2,
	B03_Dijkstra       = 3,
	B04_AStar          = 4,
	B05_Bidir          = 5,
	B06_IDAStar        = 6,
	B07_MCTS           = 7,
	B08_BoundedMBP     = 8,
	B09_BeliefSearch   = 9,
	B10_LearnedChild   = 10,
	B11_IncrReplan     = 11,
	B12_GeomAlgebra    = 12,
	B13_MatchedMemCF   = 13,
}

BASELINE_NAMES := [14]string{
	"B00_Random", "B01_DFS", "B02_BFS", "B03_Dijkstra", "B04_AStar", "B05_Bidir", "B06_IDAStar",
	"B07_MCTS", "B08_BoundedMBP", "B09_BeliefSearch", "B10_LearnedChild", "B11_IncrReplan",
	"B12_GeomAlgebra", "B13_MatchedMemCF",
}

Crown_Verdict_Code :: enum u8 {
	None                     = 0,
	Approved_Act             = 1,
	Eliminated_Branch        = 2,
	Abstain_Insufficient     = 3,
	Refused_Contradiction    = 4,
	Refused_Corrupt_Lineage  = 5,
	Refused_Stale_Echo       = 6,
	Refused_Wrong_World      = 7,
	Authority_Disabled       = 8,
	Controlled_Retreat       = 9,
}

Skill_Tag :: enum u8 {
	None           = 0,
	Loop_Closure   = 1,
	Spine_Compress = 2,
	Gauge_Norm     = 3,
	Wait_Cycle     = 4,
	Noise_Filter   = 5,
	Lawvere_Aware  = 6,
	Witness_Split  = 7,
}

// Cost vector C = (C_move, C_query, C_model, C_court, C_memory)
Cost_Vec :: struct {
	c_move:   u64,
	c_query:  u64,
	c_model:  u64,
	c_court:  u64,
	c_memory: u64,
}

// 64-byte immutable Mother Constitutional Anchor (exact match to frozen Seeker layout)
Mother_State_64 :: struct #align(64) {
	policy_id:           u32,
	mother_baseline_th:  u32,
	constitutional_salt: u64,
	belay_locked:        u8,
	belnap_non_cancel:   u8,
	cold_h_integrity:    u8,
	mother_immutable:    u8,
	reserved:            [44]u8,
}
#assert(size_of(Mother_State_64) == 64 && align_of(Mother_State_64) == 64)

// Fixed-size 64 B binary custody logs (Section 17)
Physical_Rec_64 :: struct #align(64) {
	ep_id:         u32,
	tick:          u16,
	maze_id:       u8,
	variant:       u8,
	arm_id:        u8,
	action_kind:   u8, // 0=move,1=wait,2=probe,3=cf_query,4=loop_probe,5=exit,6=retreat,7=fail_abstain
	chosen_port:   u8,
	flags:         u8, // bit0=exited,bit1=backtrack,bit2=revisit,bit3=wrong_turn,bit4=avoided_bad,bit5=all4_unwalked
	obs_hash:      u32,
	step_cost:     u32,
	cum_move_cost: u32,
	cum_query_cost: u32,
	echo_id_used:  u32,
	court_id_used: u32,
	parent_node:   u32, // referee-side trace audit field ONLY (never passed to creature!)
	next_node:     u32, // referee-side trace audit field ONLY
	opt_rem_dist:  u32, // referee-side trace audit field ONLY
	state_digest:  u64,
	reserved:      [8]u8,
}
#assert(size_of(Physical_Rec_64) == 64 && align_of(Physical_Rec_64) == 64)

Echo_Rec_64 :: struct #align(64) {
	echo_id:        u32,
	ep_id:          u32,
	parent_tick:    u16,
	depth:          u8,
	source_kind:    u8, // Info_Source_Kind
	hyp_id:         u8,
	proposed_port:  u8,
	outcome_code:   u8, // 0=inconclusive,1=bad_deadend,2=high_cost,3=promising,4=contradiction,5=exit_hint,6=stale,7=wrong_world
	verdict_code:   u8, // Crown_Verdict_Code
	lineage_tag:    u32,
	pred_obs_hash:  u32,
	query_obs_hash: u32,
	model_evals:    u16,
	env_queries:    u16,
	private_bytes:  u16,
	flags:          u16, // bit0=know_proposed,bit1=know_admitted,bit2=know_refused,bit3=influenced_phys,bit4=discrim_witness,bit5=stale,bit6=wrong_world,bit7=corrupt_lineage
	world_tag:      u32,
	parent_state_h: u64,
	action_seq_pk:  u64, // up to 16 4-bit proposed ports
	reserved:       [8]u8,
}
#assert(size_of(Echo_Rec_64) == 64 && align_of(Echo_Rec_64) == 64)

Crown_Rec_64 :: struct #align(64) {
	court_id:        u32,
	ep_id:           u32,
	tick:            u16,
	competing_cnt:   u8,
	witness_indep:   u8,
	verdict_code:    u8, // Crown_Verdict_Code
	chosen_port:     u8,
	flags:           u8, // bit0=contradiction,bit1=ambig_refused,bit2=has_authority,bit3=consumed_by_ctrl,bit4=changed_action,bit5=eliminated_any,bit6=corrupt_arb
	pad0:            u8,
	hyp_mask_before: u32,
	hyp_mask_after:  u32,
	discarded_mask:  u32,
	evidence_digest: u64,
	echo_id_src:     u32,
	delib_cost:      u32,
	reserved:        [16]u8,
}
#assert(size_of(Crown_Rec_64) == 64 && align_of(Crown_Rec_64) == 64)

// Episode aggregate result (Three Journeys kept strictly separate!)
Episode_Result :: struct {
	maze_id:            Labyrinth_Id,
	variant:            u8,
	arm:                Agent_Arm,
	coord_dim:          u16,
	seed:               u64,
	// Physical journey
	exited:             bool,
	censored:           bool,
	phys_steps:         u32,
	phys_cost:          u64,
	opt_steps:          u32,
	opt_cost:           u64,
	wrong_turns:        u32,
	revisits:           u32,
	backtracks:         u32,
	// Counterfactual journey
	echoes_created:     u32,
	hyp_states_eval:    u32,
	rejected_traj:      u32,
	env_queries:        u32,
	model_evals:        u32,
	court_delibs:       u32,
	max_cf_depth:       u8,
	peak_echoes:        u8,
	// Developmental journey
	know_inherited:     u16,
	laws_acquired:      u16,
	laws_reauth:        u16,
	know_refused:       u16,
	mutable_bytes:      u32,
	// Unwalked-path 4-condition accounting
	avoided_bad_total:  u32,
	avoided_c1_echo:    u32,
	avoided_c2_witness: u32,
	avoided_c3_court:   u32,
	avoided_c4_changed: u32,
	// Cost vector
	cost:               Cost_Vec,
	// Integrity
	mother_ok:          bool,
	first_action_port:  u8,
	first_action_ok:    bool,
	trace_digest:       u64,
	// Dynamic fault / audit flags
	leak_detected:      bool,
}

// Strict opaque observation crossing the Scientist-vs-Creature Wall.
// ZERO node_id, ZERO true_coord, ZERO exit_coord, ZERO geom_tag, ZERO world_id!
Local_Obs :: struct {
	obs_tag:          u32,
	n_ports:          u8,
	admissible_mask:  u16, // bit p = port p traversable right now
	is_exit_here:     bool,
	is_exit_open:     bool,
	is_goal_sub:      bool, // for M27 Hydra multi-objective
	subgoals_left:    u8,
	tick_phase:       u8,
	rev_blocked:      bool,
	last_step_cost:   u16,
	last_delta:       i16,
	loop_sig:         u32, // closed-loop holonomy pulse (observable locally)
	distant_cue:      u16, // 0 when unavailable (Impossible Corridor distant witness)
	temporal_sig:     u16, // 0 when unavailable (Impossible Corridor temporal witness)
	witness_a:        u8,  // 0..2 (0=none)
	witness_b:        u8,  // 0..2 (0=none)
	port_costs:       [VI_MAX_DEG]u16,
	port_hint:        [VI_MAX_DEG]u32, // surface appearance hint (can alias or lie in M16/M23!)
	port_grad:        [VI_MAX_DEG]i16, // local gradient signal (deceptive in M15/M23!)
	port_witness:     [VI_MAX_DEG]u8,  // witness class (0=none,1=safe,2=bad,3=corrupt/silent in M24/M25!)
	port_open:        [VI_MAX_DEG]bool,
	port_reversible:  [VI_MAX_DEG]bool,
	port_rev_cost:    [VI_MAX_DEG]u16,
}

// Creature's faculty hyperparameters (used separately in evolved variants, never mutating frozen Seeker!)
Faculty_Config :: struct {
	echo_depth:       u8,
	max_echoes:       u8,
	court_quorum:     u8,
	delib_budget:     u16,
	risk_floor:       i16,
	allow_cf_query:   bool,
	allow_loop_probe: bool,
	use_gauge_norm:   bool,
	law_mask:         u8, // retained-law activation bits
	abstain_on_tie:   bool,
}

DEFAULT_FACULTY :: Faculty_Config{
	echo_depth       = 3,
	max_echoes       = 8,
	court_quorum     = 2,
	delib_budget     = 24,
	risk_floor       = 0,
	allow_cf_query   = true,
	allow_loop_probe = true,
	use_gauge_norm   = true,
	law_mask         = 0xFF,
	abstain_on_tie   = true,
}

// Canonical deterministic PRNG (SplitMix64)
VI_Rng :: struct {
	state: u64,
}

vi_rng_init :: proc "contextless" (seed: u64) -> VI_Rng {
	return VI_Rng{state = seed ~ 0x9e37_79b9_7f4a_7c15}
}

vi_rng_next :: proc "contextless" (r: ^VI_Rng) -> u64 {
	r.state += 0x9e37_79b9_7f4a_7c15
	z := r.state
	z = (z ~ (z >> 30)) * 0xbf58_476d_1ce4_e5b9
	z = (z ~ (z >> 27)) * 0x94d0_49bb_1331_11eb
	return z ~ (z >> 31)
}

vi_rng_range :: proc "contextless" (r: ^VI_Rng, n: int) -> int {
	if n <= 1 {
		return 0
	}
	return int(vi_rng_next(r) % u64(n))
}

vi_mix64 :: proc "contextless" (h, x: u64) -> u64 {
	z := h ~ (x + 0x9e37_79b9_7f4a_7c15 + (h << 6) + (h >> 2))
	z = (z ~ (z >> 30)) * 0xbf58_476d_1ce4_e5b9
	z = (z ~ (z >> 27)) * 0x94d0_49bb_1331_11eb
	return z ~ (z >> 31)
}

vi_iabs32 :: proc "contextless" (x: i32) -> i32 {
	if x < 0 {
		return -x
	}
	return x
}

vi_make_mother :: proc "contextless" () -> Mother_State_64 {
	// Exact byte-for-byte match to frozen Seeker's Mother_Constitutional_State in mallabor/src/ml_types.odin
	base := [8]u8{1, 1, 1, 1, 1, 1, 1, 1}
	packed: u32 = 0
	for i in 0..<8 {
		packed |= u32(base[i] & 3) << uint(2 * i)
	}
	return Mother_State_64{
		policy_id           = u32(0x4D4C_0001),
		mother_baseline_th  = packed,
		constitutional_salt = 0x5EED_4D4C_CA11_2026,
		belay_locked        = 1,
		belnap_non_cancel   = 1,
		cold_h_integrity    = 1,
		mother_immutable    = 1,
	}
}

vi_sha256_bytes :: proc(data: []u8) -> (out: [32]u8) {
	ctx: sha2.Context_256
	sha2.init_256(&ctx)
	if len(data) > 0 {
		sha2.update(&ctx, data)
	}
	sha2.final(&ctx, out[:])
	return out
}

vi_mother_sha256 :: proc(m: ^Mother_State_64) -> [32]u8 {
	raw := ([^]u8)(m)[:size_of(Mother_State_64)]
	return vi_sha256_bytes(raw)
}

vi_hex32 :: proc "contextless" (d: [32]u8) -> (hex: [64]u8) {
	alpha := "0123456789abcdef"
	for i in 0..<32 {
		hex[i * 2]     = alpha[d[i] >> 4]
		hex[i * 2 + 1] = alpha[d[i] & 0xF]
	}
	return hex
}
