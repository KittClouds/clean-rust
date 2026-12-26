package ophidian_v2

// ============================================================================
// OPHIDIAN · ARTICULUS V-A002 · RECONCILIATIO (ophidian-articulus-v-a002)
// Common Fixed-Point Utility Scale S = 16 (Q4), Shared Probe Executor Types,
// 3-Stage Discovery Semantics, State Decomposition S=(K,J,V,A,C,Q,R),
// Zero-Division Exact Integer Division, and cbwa-v2 Crystal Seal.
//
// Zero floats, zero `do`, zero `/` or `%` inside `src/*.odin`.
// Authority: proposed · Qualification: HOLD · Review: ai_only_self_audit
// ============================================================================

import "core:crypto/sha2"
import "core:math/bits"
import crd  "../../credit/src"
import cbwa "../../cbwa-v2/src"

OP2_MAGIC      :: u32(0x4F50_4832) // "OPH2"
OP2_CHAIN_SEED :: u64(0x0FA2_D1A5_0000_0002)
OP2_SCALE      :: i32(16)          // Common utility fixed-point scale S = 16 (Q4)
OP2_SCALE_SH   :: u32(4)
OP2_NUM_RELS   :: 3                // 0=REL_A, 1=REL_B, 2=REL_COOP

REL_A    :: u8(0)
REL_B    :: u8(1)
REL_COOP :: u8(2)
REL_NONE :: u8(255)

OP2_REWARD_HIT    :: i32(100)
OP2_ADOPT_THR     :: i32(4)   // reference threshold in raw utility units (= 64 in Q4!)
OP2_ADOPT_THR_Q4  :: i32(64)  // 4 * 16 = 64
OP2_SUSTAIN_DWELL :: u32(64)  // frozen dwell criterion for ADOPTED_SUSTAINED

// 9 policy arms (8 predecessor + V8_DISC_UCB nonstationary baseline)
Arm_Id :: enum u8 {
	V0_FIXED      = 0,
	V1_FIXED_RATE = 1,
	V2_COMPETENCE = 2,
	V3_CUM_UCB    = 3,
	V4_FRESH_UCB  = 4,
	V5_FIXED_VISC = 5,
	V6_ACQ_VISC   = 6,
	V7_REL_CREDIT = 7,
	V8_DISC_UCB   = 8, // Strong nonstationary baseline: discounted estimator (gamma=15/16) + discounted-pull UCB
}
OP2_NUM_ARMS :: 9

Estimator_Id :: enum u8 {
	CUM_MEAN = 0,
	EMA_Q4   = 1, // beta = 1/16, stored at exact common Q4 scale (S=16)
}
OP2_NUM_ESTS :: 2

// 3 matched investigation window lengths
OP2_NUM_WINDOWS :: 3
OP2_WINDOWS := [OP2_NUM_WINDOWS]u32{1, 8, 32}

// 7 inherited viscosity laws (frozen primary candidate = V_ASYM)
Visc_Law :: enum u8 {
	V_ADD         = 0,
	V_MUL         = 1,
	V_ASYM        = 2,
	V_DUAL        = 3,
	V_CTX         = 4,
	V_OUTCOME_TAU = 5,
	V_LST_MU      = 6,
}
OP2_NUM_VLAWS :: 7

// Execution paths (R0 -> R1 -> N1 correspondence ladder)
Exec_Path :: enum u8 {
	R0_HIST       = 0, // Historical A001 reduced semantics (unscaled bonus, asymmetric window)
	R1_RECON      = 1, // Reconciled reduced model (Q4 common scale, shared executor, 3-stage disc)
	N0_LIVE_A001  = 2, // Live WALSH+CAP+TileWires anatomy with frozen A001 policy semantics
	N1_LIVE_RECON = 3, // Live WALSH+CAP+TileWires anatomy with reconciled policy semantics
}

// Historical habitats (H0..H8) + Randomized transition families (E0..E7)
// + Twin developmental habitats (D0..D3, D_DISC) + Fresh sealed holdout (H8R)
Habitat_Id :: enum u8 {
	H0_ECHO            = 0,
	H1_SYNERGIA        = 1,
	H2_VOID            = 2,
	H3_METAMORPH       = 3,
	H4_OUROBOROS       = 4,
	H5_SILENT_BLOOM    = 5,
	H6_FALSE_SPRING    = 6,
	H7_SEASONS         = 7,
	H8_EXILE_HIST      = 8, // Revealed historical A001 holdout (correspondence only!)
	H8R_EXILE_RECON    = 9, // Fresh sealed A002 transfer holdout!
	D0_STILLWATER      = 10,
	D1_TEMPEST         = 11,
	D2_DESERT          = 12,
	D3_DECEIVER        = 13,
	D_DISC_REL_SHUFFLE = 14, // REL_B stable, REL_COOP volatile (period 128)
}
OP2_NUM_DEV_HABS :: 8

// Transition generator families (REC-10)
Trans_Gen :: enum u8 {
	HIST_FIXED    = 0, // Original H0..H8 schedule
	E0_FIXED_PER  = 1, // Fixed periodic (supports non-power-of-two e.g. 192, 257, 313)
	E1_RAND_PHASE = 2, // Periodic with randomized initial phase
	E2_RAND_DWELL = 3, // Independently randomized dwell durations [128..511]
	E3_GEOMETRIC  = 4, // Memoryless geometric transitions (hazard p = 1/256)
	E4_CLUSTERED  = 5, // Clustered rapid switches separated by quiet intervals
	E5_SLOW_DRIFT = 6, // Slowly accelerating transition rate (512 -> 128)
	E6_ABRUPT     = 7, // Abrupt rate change at midpoint (512 -> 96)
	E7_STATIONARY = 8, // Stationary (zero true transitions)
}
OP2_NUM_E_GENS :: 8 // E0..E7

Noise_Id :: enum u8 {
	CLEAN     = 0,
	CORRUPTED = 1,
}
OP2_NUM_NOISE :: 2

// 3-stage opportunity discovery outcome classifications (REC-07)
Disc_Outcome :: enum u8 {
	UNVISITED            = 0,
	VISITED_UNRECOGNIZED = 1,
	RECOGNIZED_UNADOPTED = 2,
	ADOPTED_TRANSIENT    = 3,
	ADOPTED_SUSTAINED    = 4,
	FALSE_RECOGNITION    = 5,
	FALSE_ADOPTION       = 6,
}

// Causal interventions (ablations + schedule replay)
Intervention_Id :: enum u8 {
	NONE             = 0,
	FREEZE_VISC      = 1,
	RESET_VISC_ONLY  = 2,
	RESET_UTIL_ONLY  = 3,
	SEVER_COOP       = 4,
	NO_FEEDBACK      = 5,
	MATCHED_FIXED_CD = 6,
	SHUFFLE_REL_VISC = 7,
}

// Transplant arms (REC-09 T0..T11)
Transplant_Arm :: enum u8 {
	T0_NONE          = 0,
	T1_COMPLETE      = 1,
	T2_VISC_ONLY     = 2,
	T3_UTIL_ONLY     = 3,
	T4_TASK_K_ONLY   = 4,
	T5_AGE_ONLY      = 5,
	T6_VISC_PLUS_AGE = 6,
	T7_VISC_RESET    = 7,
	T8_REL_SHUFFLE   = 8,
	T9_RAND_VISC_MAG = 9,
	T10_SHAM         = 10,
	T11_FIXED_CD     = 11,
}
OP2_NUM_TRANS_ARMS :: 12

// Matched-schedule replay arms (REC-08 S0..S6)
Replay_Arm :: enum u8 {
	S0_NATURAL_V6      = 0,
	S1_SELF_REPLAY     = 1,
	S2_STATIC_TIMES    = 2,
	S3_STATIC_TIME_ID  = 3,
	S4_V6_STATIC_SCHED = 4,
	S5_RAND_MATCHED    = 5,
	S6_SHUFFLED_MULTI  = 6,
}
OP2_NUM_REPLAY_ARMS :: 7

// Replay mode: investigation-only vs full action sequence
Replay_Mode :: enum u8 {
	NONE              = 0,
	INVEST_ONLY_TIMES = 1, // Forces probe start tick; organism chooses rel & adoption
	INVEST_TIME_ID    = 2, // Forces probe start tick + rel identity; adoption evolves
	FULL_ACTION       = 3, // Forces exact chosen[t] on every tick
}

// 64-byte cache-line-aligned receipt (zero padding)
Ophidian2_Receipt_64 :: struct #align(64) {
	result_u64:   u64, // 0..8
	aux_u64:      u64, // 8..16
	net_util_i64: i64, // 16..24
	opp_regret:   i64, // 24..32
	state_epoch:  u64, // 32..40
	origin_root:  u64, // 40..48
	lifetimes:    u32, // 48..52
	magic:        u32, // 52..56
	flags_u16:    u16, // 56..58
	stage:        u8,  // 58
	arm:          u8,  // 59
	hab:          u8,  // 60
	est:          u8,  // 61
	window_idx:   u8,  // 62
	status:       u8,  // 63
}
#assert(size_of(Ophidian2_Receipt_64) == 64 && align_of(Ophidian2_Receipt_64) == 64)
#assert(offset_of(Ophidian2_Receipt_64, origin_root) == 40)
#assert(offset_of(Ophidian2_Receipt_64, magic) == 52)

// Cost coefficients (sensitivity tested separately!)
Cost_Weights :: struct {
	lam_w: i32,
	lam_m: i32,
	lam_i: i32,
}
DEFAULT_COST :: Cost_Weights{lam_w = 1, lam_m = 2, lam_i = 2}

// Organism configuration (frozen before holdout!)
Org2_Config :: struct {
	arm:           Arm_Id,
	est:           Estimator_Id,
	vlaw:          Visc_Law,
	exec_path:     Exec_Path,
	probe_len:     u32, // L in {1, 8, 32}
	fixed_period:  u32, // V1 period (default 64)
	fixed_tau:     u32, // V5 fixed cooldown (default 192)
	nu_init:       i32,
	thicken_up:    i32,
	soften_dn:     i32,
	tau_min:       u32,
	tau_max:       u32,
	adopt_thr:     i32, // raw utility units (default 4 -> 64 in Q4)
	sustain_dwell: u32, // default 64 ticks
	probe_budget:  u32, // 0 = unlimited; >0 = hard max investigation ticks per lifetime (REC-06)
	interv:        Intervention_Id,
	cost:          Cost_Weights,
	// Historical R0/N0 unscaled bonus toggle (strictly false for R1/N1!)
	legacy_a001_scale: bool,
	legacy_a001_ucb_1t: bool,
	// For live anatomy wire delay testing
	wire_delay:    u8,
	// For matched-schedule replay
	replay_mode:   Replay_Mode,
}

// Field-level state decomposition S = (K, J, V, A, C, Q, R):
//   J: utility estimates & estimator statistics
//   V: viscosity & derived reconsideration interval state
//   A: evidence age & acquisition counts
Rel2_State :: struct {
	// [J] Utility estimator state (ALL in Q4 scale S=16 when reconciled!)
	j_sum:      i64, // raw sum for CUM_MEAN
	j_hat_q4:   i32, // common Q4 scale utility estimate (= round(16 * J_hat))
	disc_sum_q4: i64, // discounted sum for V8_DISC_UCB (gamma = 15/16)
	disc_n_q8:  u32, // discounted effective pulls in Q8 (1 pull = 256)
	// [V] Viscosity state
	nu:         i32,
	nu_slow:    i32,
	tau:        u32,
	mu_err_q8:  i32,
	last_gain_q4: i32,
	rel_cred:   i32,
	prod_cnt:   u16,
	unprod_cnt: u16,
	// [A] Evidence age & acquisition counts
	n_pulls:    u32,
	age:        u32,
}

// Reduced-model organ state K_red (used ONLY by R0/R1 paths!)
Reduced_Task_K :: struct {
	cnt_a:  [16]i8,
	cnt_b:  [16]i8,
	cnt_ab: [16]i8,
}

// Common epistemic / control / queue / RNG state (shared by R1 and N1!)
Soma2_Core :: struct {
	// [J, V, A] per relationship
	rels:          [OP2_NUM_RELS]Rel2_State,
	// [C] Incumbent & relationship-selection state
	active_rel:    u8,
	incumb_rel:    u8,
	last_incumb:   u8,
	err_ema_q8:    i32,
	last_switch_t: u32,
	coop_severed:  bool,
	// [Q] Pending investigation queue
	in_probe:      bool,
	probe_rel:     u8,
	probe_rem:     u32,
	probe_len_cur: u32,
	probe_acc_raw: i64,
	probe_ticks:   u32,
	probe_inc_ref_q4: i32, // incumbent reference captured at probe start
	probe_inc_age:    u32, // age of incumbent reference at probe start
	// Sustained adoption dwell tracker
	adopt_cand_t:  u32,
	adopt_hold:    u32,
	adopt_active:  bool,
	// [R] RNG & clock state
	tick:          u32,
	rng_state:     u64,
	// Tracked schedule counters for REC-05/06
	probes_started:     u32,
	probes_completed:   u32,
	probes_interrupted: u32,
	probe_ticks_used:   u32,
	last_probe_tick:    u32,
	have_probe:         bool,
	// Observable recognition event flag (REC-07)
	recog_flag_rel:     u8, // REL_NONE or relationship recognized this tick
}

// Recorded investigation schedule entry (REC-08)
Sched_Event :: struct {
	start_t: u32,
	rel:     u8,
	dur:     u8,
	_pad:    u16,
}

// Complete per-lifetime metrics (REC-06, REC-07, REC-14)
Lifetime_Metrics2 :: struct {
	hits:             u32,
	ticks:            u32,
	raw_reward:       i64,
	work_cost:        u64, // W: real op count (live donor ops on N0/N1!)
	comm_packets:     u64, // M: actual sealed/delivered Axon_Packet_64 count!
	comm_bad_crc:     u64,
	n_obs:            u64, // N_obs: admitted observations/consequences
	invest_ticks:     u64, // T_probe
	n_probe_start:    u32, // N_probe started
	n_probe_done:     u32, // N_probe completed
	n_probe_int:      u32, // N_probe interrupted
	switches:         u32,
	net_util:         i64,
	oracle_util:      i64,
	regret:           i64,
	opp_regret:       i64,
	// 3-stage opportunity discovery (REC-07)
	tv_vis_lat:       u32, // T_v - t0 (or horizon-t0 if unvisited)
	tr_rec_lat:       u32, // T_r - t0
	ta_ado_lat:       u32, // T_a - t0
	visited:          u8,
	recognized:       u8,
	adopted:          u8,
	sustained:        u8,
	false_recog_cnt:  u32,
	false_adopt_cnt:  u32,
	disc_outcome:     Disc_Outcome,
	// Relationship execution mix
	a_ticks:          u32,
	b_ticks:          u32,
	coop_ticks:       u32,
	// Inter-probe intervals
	interval_sum:     u64,
	interval_cnt:     u32,
	prod_probes:      u32,
	unprod_probes:    u32,
	// Final epistemic state
	final_nu_b:       i32,
	final_tau_b:      u32,
	final_nu_coop:    i32,
	final_tau_coop:   u32,
	inc_age_sum:      u64,
	inc_age_cnt:      u32,
	saturations:      u32,
	// Live-donor op telemetry (N0/N1 only)
	walsh_ops:        u64,
	cap_ops:          u64,
	donor_state_bytes: u64,
}

// ============================================================================
// Pure integer math helpers (zero float, zero hardware `/` or `%`!)
// ============================================================================

mix64 :: #force_inline proc "contextless" (v: u64) -> u64 {
	z := v
	z = (z ~ (z >> 30)) * 0xbf58476d1ce4e5b9
	z = (z ~ (z >> 27)) * 0x94d049bb133111eb
	return z ~ (z >> 31)
}

sm64 :: #force_inline proc "contextless" (st: ^u64) -> u64 {
	st^ += 0x9e3779b97f4a7c15
	return mix64(st^)
}

iabs32 :: #force_inline proc "contextless" (x: i32) -> i32 {
	return -x if x < 0 else x
}

clamp_i32 :: #force_inline proc "contextless" (x, lo, hi: i32) -> i32 {
	return crd.crd_clamp(x, lo, hi)
}

clamp_u32 :: #force_inline proc "contextless" (x, lo, hi: u32) -> u32 {
	if x < lo { return lo }
	if x > hi { return hi }
	return x
}

RCP_LUT_Q16 := [16]u64{
	65536, 61681, 58254, 55188, 52429, 49932, 47662, 45590,
	43691, 41943, 40330, 38836, 37449, 36158, 34953, 33825,
}

// EXACT floor(|num| / den) using CLZ + LUT + 2 Newton steps + exact correction!
// Zero hardware `/` or `%`! Zero approximation error!
exact_floor_div_u64 :: #force_inline proc "contextless" (an: u64, d: u64) -> u64 {
	if d == 0 { return 0 }
	if d == 1 { return an }
	if an < d { return 0 }
	lz := uint(bits.leading_zeros(d))
	e := 63 - lz
	u_q16 := (d << (16 - e)) if e <= 16 else (d >> (e - 16))
	idx := (u_q16 >> 12) & 15
	y := RCP_LUT_Q16[idx]
	for _ in 0 ..< 2 {
		uy := (u_q16 * y) >> 16
		y = (y * (131072 - uy)) >> 16
	}
	// Avoid overflow on huge an*y: shift an right if needed
	q: u64
	if an < (u64(1) << 45) {
		q = (an * y) >> (16 + e)
	} else {
		q = ((an >> 16) * y) >> e
	}
	// Exact correction (at most 1-2 steps!)
	for q > 0 && q * d > an { q -= 1 }
	for (q + 1) * d <= an { q += 1 }
	return q
}

// Historical A001 un-corrected division (kept ONLY for R0_HIST exact parity!)
zero_div_i64_u32_legacy :: #force_inline proc "contextless" (num: i64, den: u32) -> i64 {
	if den == 0 { return 0 }
	if den == 1 { return num }
	d := u64(den)
	lz := uint(bits.leading_zeros(d))
	e := 63 - lz
	u_q16 := (d << (16 - e)) if e <= 16 else (d >> (e - 16))
	idx := (u_q16 >> 12) & 15
	y := RCP_LUT_Q16[idx]
	for _ in 0 ..< 2 {
		uy := (u_q16 * y) >> 16
		y = (y * (131072 - uy)) >> 16
	}
	neg := num < 0
	an := u64(-num if neg else num)
	q := i64((an * y) >> (16 + e))
	return -q if neg else q
}

// Exact signed half-away-from-zero rounded division in Q4 common scale!
// Computes round((num * 16) / den) with zero hardware div/mod and ZERO error vs rational!
exact_div_round_q4 :: #force_inline proc "contextless" (num: i64, den: u32) -> i32 {
	if den == 0 { return 0 }
	neg := num < 0
	an := u64(-num if neg else num) << OP2_SCALE_SH
	d := u64(den)
	q := exact_floor_div_u64(an, d)
	rem := an - q * d
	if (rem << 1) >= d { q += 1 }
	// Saturate safely into i32 range
	if q > 0x3FFF_FFFF { q = 0x3FFF_FFFF }
	res := i32(q)
	return -res if neg else res
}

// Exact signed half-away-from-zero division of raw num / den (for probe mean, etc.)
exact_div_round_raw :: #force_inline proc "contextless" (num: i64, den: u32) -> i32 {
	if den == 0 { return 0 }
	neg := num < 0
	an := u64(-num if neg else num)
	d := u64(den)
	q := exact_floor_div_u64(an, d)
	rem := an - q * d
	if (rem << 1) >= d { q += 1 }
	if q > 0x3FFF_FFFF { q = 0x3FFF_FFFF }
	res := i32(q)
	return -res if neg else res
}

// Exact EMA Q4 update: j_hat_q4' = j_hat_q4 + round_sym(((x * 16) - j_hat_q4) / 16)
ema_q4_update :: #force_inline proc "contextless" (cur_q4: i32, net_raw: i32) -> i32 {
	target_q4 := net_raw << OP2_SCALE_SH
	diff := target_q4 - cur_q4
	// Symmetric round-half-away-from-zero >> 4:
	step: i32
	if diff >= 0 {
		step = (diff + 8) >> 4
	} else {
		step = -((-diff + 8) >> 4)
	}
	return clamp_i32(cur_q4 + step, -16384, 16384)
}

// Zero-division integer log2(n + 1)
ilog2_u32 :: #force_inline proc "contextless" (n: u32) -> u32 {
	if n == 0 { return 0 }
	return u32(32 - bits.leading_zeros(n))
}

ISQRT_LUT := [17]i32{0, 16, 23, 28, 32, 36, 39, 42, 45, 48, 51, 53, 55, 58, 60, 62, 64}

// UCB exploration bonus ALWAYS in Q4 scale (S=16)!
// Equal effective strength across CUM_MEAN and EMA_Q4!
ucb_bonus_q4 :: #force_inline proc "contextless" (total_t: u32, pulls: u32) -> i32 {
	if pulls == 0 { return 4000 }
	lg := ilog2_u32(total_t + 1)
	pl := ilog2_u32(pulls)
	if pl == 0 { return 2000 }
	sq_lg := ISQRT_LUT[min(int(lg), 16)]
	sh := (pl - 1) >> 1
	b := (sq_lg * 24) >> sh
	if ((pl - 1) & 1) == 1 {
		b = (b * 181) >> 8
	}
	return b
}

// Discounted UCB bonus in Q4 using effective pull count in Q8 (256 = 1 pull)
disc_ucb_bonus_q4 :: #force_inline proc "contextless" (eff_total_q8: u32, eff_pulls_q8: u32) -> i32 {
	if eff_pulls_q8 < 64 { return 4000 }
	ep := max(eff_pulls_q8 >> 8, 1)
	et := max(eff_total_q8 >> 8, ep)
	return ucb_bonus_q4(et, ep)
}

// Freshness bonus in Q4 scale (S=16)
fresh_bonus_q4 :: #force_inline proc "contextless" (age: u32) -> i32 {
	return i32(min(age, 512)) >> 1
}

// Zero-division mod by small positive u32 (used ONLY by non-power-of-two habitat generators)
small_rem_u32 :: #force_inline proc "contextless" (x: u32, m: u32) -> u32 {
	if m == 0 { return 0 }
	q := exact_floor_div_u64(u64(x), u64(m))
	return x - u32(q) * m
}

// Receipt chain root
chain_root :: proc "contextless" (prev: u64, r: ^Ophidian2_Receipt_64) -> u64 {
	words := transmute([8]u64)r^
	h := prev
	for w, i in words {
		if i == 5 { continue }
		h = mix64(h ~ w)
	}
	return h
}

Ledger2 :: struct {
	root:  u64,
	epoch: u64,
}

seal_receipt2 :: proc "contextless" (l: ^Ledger2, r: ^Ophidian2_Receipt_64) {
	l.epoch += 1
	r.state_epoch = l.epoch
	r.magic = OP2_MAGIC
	r.origin_root = chain_root(l.root, r)
	l.root = r.origin_root
}

// Live cbwa-v2 crystal seal & byte-exact reconstitution
op2_cbwa_seal :: proc(cfg_bytes: []u8, recs: []Ophidian2_Receipt_64) -> (ok: bool, total_b: u64, sha_out: [32]u8) {
	total := len(cfg_bytes) + len(recs) * 64
	buf := make([]u8, total)
	defer delete(buf)
	for i in 0 ..< len(cfg_bytes) { buf[i] = cfg_bytes[i] }
	for ri in 0 ..< len(recs) {
		rb := transmute([64]u8)recs[ri]
		off := len(cfg_bytes) + ri * 64
		for i in 0 ..< 64 { buf[off + i] = rb[i] }
	}
	total_b = u64(total)
	ctx: sha2.Context_256
	sha2.init_256(&ctx)
	sha2.update(&ctx, buf)
	sha2.final(&ctx, sha_out[:])

	contract := cbwa.Continuation_Contract{
		gen_id = 1, contract_tier = .Revision_Capable_Crystal, capability_loss_mask = 0,
		continuation_err_bound_micro = 0, event_count = u64(len(recs)), max_causal_height = 1,
		live_root_count = 1, active_law_count = 1,
		model_summary_digest = sha_out, proof_frontier_digest = sha_out,
		generation_state_digest = sha_out, declared_menu_digest = sha_out, cold_history_digest = sha_out,
	}
	zdig: [32]u8
	sealed, sv := cbwa.seal_generation_envelope(contract, 0, zdig)
	if sv != .Ok { return false, total_b, sha_out }
	if cbwa.verify_gen_chain_handoff(&sealed, .Revision_Capable_Crystal, 0, zdig) != .Ok { return false, total_b, sha_out }
	meta := [1]cbwa.Cold_History_Record{{event_id = 1, causal_height = 1, offset = 0, byte_count = u32(total), digest = sha_out}}
	cryst := cbwa.Cold_History_Crystal_View{gen_id = 1, archive_digest = sha_out, bytes = buf, records = meta[:]}
	eids := [1]u64{1}; views: [1]cbwa.History_Record_View
	w, rst := cbwa.reconstitute_from_sealed_generation(&sealed, &cryst, eids[:], views[:])
	if rst != .Ok || w != 1 || len(views[0].bytes) != total { return false, total_b, sha_out }
	for i in 0 ..< total { if views[0].bytes[i] != buf[i] { return false, total_b, sha_out } }
	return true, total_b, sha_out
}
