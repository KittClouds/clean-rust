package lacey_a002

// ============================================================================
// PANTHEON-LACEY-a002 · ASCENSION Core Types
// Zero floats, zero `do`, zero dynamic allocation in hot evaluation loops.
// Authority: proposed / Qualification: HOLD.
// ============================================================================

ADDR_COUNT :: 64
ROWS       :: 8
COLS       :: 8
MAX_CTX    :: 8

// Element bits: 10 inherited frozen donors + 1 expansion frozen donor (homeostasis)
// + 1 explicitly labeled local control (NOT missing CRYOSTASIS!).
EL_PRISMATIC    :: u32(1 << 0)  // frozen: prismatic/src
EL_ECHOMANTIA   :: u32(1 << 1)  // frozen: echomantia/src
EL_NOESIS       :: u32(1 << 2)  // frozen: noesis/src
EL_FERRYMAN     :: u32(1 << 3)  // frozen: ferryman/src
EL_SYZYGY       :: u32(1 << 4)  // frozen: syzygy_tile/src
EL_GLASSWING    :: u32(1 << 5)  // frozen: glasswing-tempest-a002/src
EL_CREDIT       :: u32(1 << 6)  // frozen: credit/src
EL_PALINDROMIA  :: u32(1 << 7)  // frozen: palindromia/src
EL_YGGDRASIL    :: u32(1 << 8)  // frozen: yggdrasil/src
EL_AETHER       :: u32(1 << 9)  // frozen: aether_mnemosyne/src
EL_LOCAL_THAW   :: u32(1 << 10) // PANTHEON-local selective thaw (NOT CRYOSTASIS donor!)
EL_HOMEOSTASIS  :: u32(1 << 11) // expansion frozen donor: homeostasis/src (zero-float!)

Topology :: enum u8 {
	Serial_Fwd      = 0, // Diagnose -> Transform -> Repair -> Preserve
	Serial_Rev      = 1, // Repair -> Transform -> Diagnose
	Parallel_Fuse   = 2, // Fuse active diagnoses before minimal action
	Feedback_Gate   = 3, // Speculative repair gated by Palindromia/Prismatic check
	Regulated       = 4, // Glasswing CUSUM regulates freeze/thaw
	Conditional     = 5, // Multi-hypothesis causal router (METAPLASIA)
	Dynamic_Isomer  = 6, // Evidence-driven dynamic topology switching (billed!)
	Homeostatic_Net = 7, // ASCENSION III regulated adaptive reaction network
}

// Control kinds (0 = normal compound)
Ctrl_Kind :: enum u8 {
	None                 = 0,
	Frozen               = 1,
	Local_Counters       = 2,
	Structured_Only      = 3,
	Glasswing_Cusum      = 4,
	Full_Relearn         = 5,
	Random_Repair        = 6,
	Sham_Transform       = 7,
	Oracle_Granularity   = 8, // Hidden true_scale (ceiling only!)
	Oracle_Topology      = 9, // Hidden ideal topology (isomerism ceiling only!)
	Bernoulli_Cusum_Conv = 10, // Conventional calibrated Bernoulli CUSUM baseline
	Ewma_Shift_Conv      = 11, // Conventional Q8 EWMA shift baseline
	Bandit_Topo_Conv     = 12, // Conventional integer reward-tracking topology switcher
	Random_Topo_Switch   = 13, // Random dynamic topology switching control
}

// Diagnostic cause classes (for Correspondence Plasticity dissection)
Cause_Class :: enum u8 {
	Unknown              = 0,
	Wrong_Belief         = 1,
	Wrong_Correspondence = 2,
	Insuff_Repr          = 3,
	Insuff_Obs           = 4,
	Unidentifiable       = 5,
	Noise_Or_Instrument  = 6,
}

// 40 Environmental Families:
//   0..31: Screening / development families
//  32..39: Held-out unseen qualification families (NEVER tuned on!)
Env_Id :: enum u8 {
	E00_Indep_1Bit         = 0,
	E01_Indep_2Bit         = 1,
	E02_Indep_4Bit         = 2,
	E03_Row_Fiber          = 3,
	E04_Col_Fiber          = 4,
	E05_Dual_Row_Fiber     = 5,
	E06_Op_Checker_55AA    = 6,
	E07_Op_Checker_33CC    = 7,
	E08_Op_Global_Invert   = 8,
	E09_Gauge_Cyclic       = 9,
	E10_Gauge_Shuffled     = 10,
	E11_Gauge_Swap2        = 11,
	E12_Noise_5pct         = 12,
	E13_Noise_15pct        = 13,
	E14_Noise_Bursty       = 14,
	E15_ABA_Row            = 15,
	E16_ABA_Gauge          = 16,
	E17_ABCA_Recurrence    = 17,
	E18_Rare_Addr_Row      = 18,
	E19_Delayed_Obs        = 19,
	E20_MultiScale_Row1Bit = 20,
	E21_Unknown_NL_Parity  = 21,
	E22_Instrument_2Rows   = 22,
	E23_Instrument_Noise   = 23,
	E24_Env_Only_2Rows     = 24,
	E25_Starvation_Gap16   = 25,
	E26_Starvation_Gap32   = 26,
	E27_Indist_RowVsPerm   = 27,
	E28_Long_MultiShift    = 28,
	E29_Repeated_Gauge_3x  = 29,
	E30_Simult_Gauge_Op    = 30,
	E31_Partial_Obs_Gauge  = 31,
	// Held-out UNSEEN qualification families (32..39)
	E32_Unseen_Gauge_Noise10 = 32,
	E33_Unseen_Rare_ABA_Op   = 33,
	E34_Unseen_Op_Local2     = 34,
	E35_Unseen_Gauge_Drift   = 35,
	E36_Unseen_Burst_Inst    = 36,
	E37_Unseen_MultiScale3   = 37,
	E38_Unseen_Deceptive_ABA = 38,
	E39_Unseen_Nonlin_Gauge  = 39,
}

ENV_DEV_COUNT   :: 32
ENV_TOTAL_COUNT :: 40

// Parametric Environment Genome (also used by Adversarial Coevolution!)
Env_Genome :: struct {
	id:           u16,
	family:       Env_Id,
	n_ticks:      i32,
	change_tick:  i32,
	shift_period: i32, // 0 = single shift, >0 = periodic multi-shift
	true_scale:   u8,  // 1=local, 2=fiber, 3=op_global, 4=gauge_perm, 5=noise/inst, 6=unknown_nl, 7=multi
	noise_pct:    u8,  // 0..40% counterfeit flips
	burst_len:    u8,  // 0 = iid, >0 = correlated burst length
	rare_pct:     u8,  // % queries concentrated on low 16 addresses
	min_gap:      u8,  // starvation constraint
	inst_xor_cnt: u8,  // number of sensor-corrupted rows (0, 1, 2)
	recurrence:   u8,  // 0=none, 1=ABA, 2=ABCA
	ambig_mode:   u8,  // 1=ambiguous early rows / duplicate signatures
	simult_op:    u8,  // 1=simultaneous perm + op/local shift
	dropout_tick: i32, // >0: disable primary donor mid-stream (ASCENSION III compensatory!)
	dropout_bit:  u32, // element bit disabled after dropout_tick
}

Compound_Spec_V2 :: struct {
	id:            u32,
	name:          string,
	mask:          u32,
	topo:          Topology,
	ctrl:          Ctrl_Kind,
	is_explore:    bool,
	thaw_thresh:   i32,
	struct_thresh: i32,
	win_len:       i32, // 8, 16, 32
	budget_gap:    i32, // 0, 4, 16
	cusum_win_k:   u8,  // 1 (raw a001!), 4, 8, 16 (billed word accumulator!)
	cusum_scale:   u8,  // 1, 2, 4 (billed fixed-point rescale!)
	perm_mode:     u8,  // 0=locked (a001), 1=evidence_unlock, 2=shelter_revalidate
	state_mode:    u8,  // 0=shared, 1=isolated_banks
	delay_gate:    u8,  // 0, 2, 4, 8 ticks evidence delay before committing
	rev_mode:      u8,  // 0=clean order reversal (respects thresh!), 1=a001 immediate-flip quirk
	homeo_target:  i16, // target repair rate bp for Homeostatic_Net
	metaplastic:   u8,  // 1=adjust thaw_thresh dynamically from false/true feedback
	metabol_cap:   i32, // >0 finite energy pool per episode (0 = unbounded)
	dropout_tick:  i32, // >0 mid-stream donor knockout for compensatory test
	dropout_bit:   u32,
}

Op_Influence :: struct {
	pris_calls:    i64,
	pris_vetoes:   i64,
	echo_calls:    i64,
	echo_triggers: i64,
	noe_calls:     i64,
	noe_triggers:  i64,
	fm_calls:      i64,
	fm_accepts:    i64,
	fm_ambig:      i64,
	syz_calls:     i64,
	syz_rejects:   i64,
	gw_calls:      i64,
	gw_alarms:     i64,
	crd_calls:     i64,
	crd_flips:     i64,
	pal_snaps:     i64,
	pal_rollbacks: i64,
	ygg_calls:     i64,
	ygg_wins:      i64,
	ae_saves:      i64,
	ae_recalls:    i64,
	hm_steps:      i64,
	hm_clamps:     i64,
	thaw_flips:    i64,
	perm_unlocks:  i64,
	topo_switches: i64,
	compensations: i64,
}

Capability_Vector_V2 :: struct {
	err_pre_obs:    i64,
	err_post_obs:   i64,
	err_full_tbl:   i64,
	retained_ok:    i64,
	retained_tot:   i64,
	acq_latency:    i64,
	recov_latency:  i64,
	false_mods:     i64,
	true_mods:      i64,
	unwitnessed:    i64,
	refusals:       i64,
	unres_oblig:    i64, // Unresolved wrong-prediction ticks while abstaining!
	obs_consumed:   i64,
	c_acq:          i64, // Total acquisition (donor + adapter)
	c_exec:         i64,
	donor_ops:      i64, // Donor compute billed separately!
	adapter_ops:    i64, // Adapter compute billed separately!
	switch_cost:    i64,
	verify_cost:    i64,
	restore_cost:   i64,
	m_persist:      i64,
	repr_growth:    i64,
	prot_viols:     i64,
	rollbacks:      i64,
	transports:     i64,
	ctx_recalls:    i64,
	repairs:        i64,
	starve_ticks:   i64,
	wrong_perm_t:   i64,
	wrong_bel_t:    i64,
	unident_t:      i64,
	final_bel:      u64, // For behavioral/state equivalence comparison
	behav_hash:     u64, // Streaming FNV-1a of prediction & repair trace!
	infl:           Op_Influence,
}

// Deterministic SplitMix64 PRNG (zero float!)
Rng :: struct { s: u64 }

rng_seed :: #force_inline proc "contextless" (seed: u64) -> Rng {
	return Rng{s = seed if seed != 0 else 0x9E37_79B9_7F4A_7C15}
}

rng_u64 :: #force_inline proc "contextless" (r: ^Rng) -> u64 {
	r.s += 0x9E37_79B9_7F4A_7C15
	z := r.s
	z = (z ~ (z >> 30)) * 0xBF58_476D_1CE4_E5B9
	z = (z ~ (z >> 27)) * 0x94D0_49BB_1331_11EB
	return z ~ (z >> 31)
}

rng_mod :: #force_inline proc "contextless" (r: ^Rng, m: u32) -> u32 {
	if m == 0 { return 0 }
	return u32(rng_u64(r) % u64(m))
}

pop64 :: #force_inline proc "contextless" (x: u64) -> int {
	v := x - ((x >> 1) & 0x5555_5555_5555_5555)
	v = (v & 0x3333_3333_3333_3333) + ((v >> 2) & 0x3333_3333_3333_3333)
	return int((((v + (v >> 4)) & 0x0F0F_0F0F_0F0F_0F0F) * 0x0101_0101_0101_0101) >> 56)
}

fnv_mix :: #force_inline proc "contextless" (h: u64, v: u64) -> u64 {
	return (h ~ v) * 0x1000_0000_01B3
}

row_mask_of :: #force_inline proc "contextless" (row: int) -> u64 {
	return u64(0xFF) << uint(row * 8)
}

col_mask_of :: #force_inline proc "contextless" (col: int) -> u64 {
	return u64(0x0101_0101_0101_0101) << uint(col)
}

perm_row_tbl :: #force_inline proc "contextless" (tbl: u64, perm: [8]u8) -> u64 {
	out: u64 = 0
	for r_new in 0 ..< 8 {
		r_old := perm[r_new]
		out |= ((tbl >> uint(r_old * 8)) & 0xFF) << uint(r_new * 8)
	}
	return out
}

add_cv :: proc "contextless" (dst: ^Capability_Vector_V2, src: ^Capability_Vector_V2) {
	dst.err_pre_obs   += src.err_pre_obs
	dst.err_post_obs  += src.err_post_obs
	dst.err_full_tbl  += src.err_full_tbl
	dst.retained_ok   += src.retained_ok
	dst.retained_tot  += src.retained_tot
	dst.acq_latency   += src.acq_latency
	dst.recov_latency += src.recov_latency
	dst.false_mods    += src.false_mods
	dst.true_mods     += src.true_mods
	dst.unwitnessed   += src.unwitnessed
	dst.refusals      += src.refusals
	dst.unres_oblig   += src.unres_oblig
	dst.obs_consumed  += src.obs_consumed
	dst.c_acq         += src.c_acq
	dst.c_exec        += src.c_exec
	dst.donor_ops     += src.donor_ops
	dst.adapter_ops   += src.adapter_ops
	dst.switch_cost   += src.switch_cost
	dst.verify_cost   += src.verify_cost
	dst.restore_cost  += src.restore_cost
	dst.m_persist      = max(dst.m_persist, src.m_persist)
	dst.repr_growth    = max(dst.repr_growth, src.repr_growth)
	dst.prot_viols    += src.prot_viols
	dst.rollbacks     += src.rollbacks
	dst.transports    += src.transports
	dst.ctx_recalls   += src.ctx_recalls
	dst.repairs       += src.repairs
	dst.starve_ticks  += src.starve_ticks
	dst.wrong_perm_t  += src.wrong_perm_t
	dst.wrong_bel_t   += src.wrong_bel_t
	dst.unident_t     += src.unident_t
	dst.final_bel      = src.final_bel
	dst.behav_hash     = fnv_mix(dst.behav_hash, src.behav_hash)

	dst.infl.pris_calls    += src.infl.pris_calls
	dst.infl.pris_vetoes   += src.infl.pris_vetoes
	dst.infl.echo_calls    += src.infl.echo_calls
	dst.infl.echo_triggers += src.infl.echo_triggers
	dst.infl.noe_calls     += src.infl.noe_calls
	dst.infl.noe_triggers  += src.infl.noe_triggers
	dst.infl.fm_calls      += src.infl.fm_calls
	dst.infl.fm_accepts    += src.infl.fm_accepts
	dst.infl.fm_ambig      += src.infl.fm_ambig
	dst.infl.syz_calls     += src.infl.syz_calls
	dst.infl.syz_rejects   += src.infl.syz_rejects
	dst.infl.gw_calls      += src.infl.gw_calls
	dst.infl.gw_alarms     += src.infl.gw_alarms
	dst.infl.crd_calls     += src.infl.crd_calls
	dst.infl.crd_flips     += src.infl.crd_flips
	dst.infl.pal_snaps     += src.infl.pal_snaps
	dst.infl.pal_rollbacks += src.infl.pal_rollbacks
	dst.infl.ygg_calls     += src.infl.ygg_calls
	dst.infl.ygg_wins      += src.infl.ygg_wins
	dst.infl.ae_saves      += src.infl.ae_saves
	dst.infl.ae_recalls    += src.infl.ae_recalls
	dst.infl.hm_steps      += src.infl.hm_steps
	dst.infl.hm_clamps     += src.infl.hm_clamps
	dst.infl.thaw_flips    += src.infl.thaw_flips
	dst.infl.perm_unlocks  += src.infl.perm_unlocks
	dst.infl.topo_switches += src.infl.topo_switches
	dst.infl.compensations += src.infl.compensations
}

// Compute a clean scalar rank key strictly for screening/evolutionary tie-break (Pareto preserved separately!)
screen_score :: proc "contextless" (cv: ^Capability_Vector_V2) -> i64 {
	// Minimize error + 2*false_mods + 4*unwitnessed + small cost tie-break
	return cv.err_post_obs + 2 * cv.false_mods + 4 * cv.unwitnessed + (cv.c_acq >> 10)
}
