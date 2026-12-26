package lacey_a004

// ============================================================================
// PANTHEON-LACEY-a004 · MORPHOGENESIS Core Types
// Strict zero-float, zero-do, zero-div/mod!
// Authority: proposed / Qualification: HOLD.
// ============================================================================

ADDR_COUNT :: 64
MAX_CTX    :: 8

EL_PRISMATIC   :: u32(1 << 0)
EL_ECHOMANTIA  :: u32(1 << 1)
EL_NOESIS      :: u32(1 << 2)
EL_FERRYMAN    :: u32(1 << 3)
EL_SYZYGY      :: u32(1 << 4)
EL_GLASSWING   :: u32(1 << 5)
EL_CREDIT      :: u32(1 << 6)
EL_PALINDROMIA :: u32(1 << 7)
EL_YGGDRASIL   :: u32(1 << 8)
EL_AETHER      :: u32(1 << 9)
EL_LOCAL_THAW  :: u32(1 << 10) // local-only (NOT missing CRYOSTASIS!)
EL_HOMEOSTASIS :: u32(1 << 11)

// E48 ONTOGENESIS maturity mode
Mat_Mode :: enum u8 {
	None             = 0,
	Global_Endog     = 1, // Single endogenous maturity from agreement/settlement
	Per_Reaction     = 2, // Separate maturity per (local, fiber, transport, recall)
	Localized_64     = 3, // Per-address maturity [64]u8 (protects mature bits!)
	Chronological    = 4, // Wall-clock schedule control (t >> shift)
	Random_Mat       = 5, // Resource-matched random maturity control
}

// E49 NEOTENY rejuvenation mode
Neo_Mode :: enum u8 {
	None               = 0,
	Localized_Reopen   = 1, // Reopen maturity strictly at contradicted addresses + small neighborhood
	Global_Rejuvenate  = 2, // Control: reopen ALL 64 addresses on spike
	Permanent_HighPlas = 3, // Control: maturity clamped at 0 forever (high plasticity!)
}

// E52 IMMUNIS selective inhibition & commitment mode
Imm_Mode :: enum u8 {
	None             = 0,
	Reaction_Prob    = 1, // Separate probation + veto per reaction class
	Strict_Immunis   = 2, // High-specificity reversible commitment targeting >=50% fm cut vs Shelter!
	Competitive_Only = 3, // a003 ENZ_COMPETITIVE baseline
	Combined_A003    = 4, // a003 Combined_All baseline
}

// E53 ALLOSTASIS demand-forecasting metabolic allocator
Allo_Mode :: enum u8 {
	Unbounded        = 0,
	Hard_Cap_Fixed   = 1,
	Reserve_A003     = 2,
	Allostatic_Pred  = 3, // Integer shift-only EMA + trend demand forecast + reserve protection!
	Random_Allo      = 4,
}

Ctrl_Kind :: enum u8 {
	None                 = 0,
	Frozen               = 1,
	Full_Relearn         = 2,
	Local_T1             = 3,
	Local_T2             = 4,
	Local_T3             = 5,
	Bernoulli_Cusum_Conv = 6,
	Ungated_Network      = 7,
	Fixed_Regulator      = 8,
	Random_Regulator     = 9,
	Oracle_Granularity   = 10, // isolated evaluator-only!
}

Topo_V4 :: enum u8 {
	Serial_Fwd      = 0,
	Serial_Rev      = 1,
	Parallel_Fuse   = 2,
	Feedback_Gate   = 3,
	Regulated       = 4,
	Conditional     = 5,
	Dynamic_Isomer  = 6,
	Homeostatic_Net = 7,
}

Spec_V4 :: struct {
	id:           u32,
	name:         string,
	mask:         u32,
	topo:         Topo_V4,
	ctrl:         Ctrl_Kind,
	is_explore:   bool,
	thaw_thresh:  i32,
	win_len:      i32,
	perm_mode:    u8, // 0=locked, 1=unlock, 2=shelter
	mat_mode:     Mat_Mode,
	neo_mode:     Neo_Mode,
	imm_mode:     Imm_Mode,
	allo_mode:    Allo_Mode,
	dual_op:      bool,
	use_enz_coop: bool,
	metabol_cap:  i32,
	prob_t:       i32,
	refract_t:    i32,
	homeo_target: i32,
}

Env_Id :: enum u8 {
	E00_Indep_1Bit           = 0,
	E01_Indep_2Bit           = 1,
	E02_Indep_4Bit           = 2,
	E03_Row_Fiber            = 3,
	E04_Col_Fiber            = 4,
	E05_Dual_Row_Fiber       = 5,
	E06_Op_Checker_55AA      = 6,
	E07_Op_Checker_33CC      = 7,
	E08_Op_Global_Invert     = 8,
	E09_Gauge_Cyclic         = 9,
	E10_Gauge_Shuffled       = 10,
	E11_Gauge_Swap2          = 11,
	E12_Noise_5pct           = 12,
	E13_Noise_15pct          = 13,
	E14_Noise_Bursty         = 14,
	E15_ABA_Row              = 15,
	E16_ABA_Gauge            = 16,
	E17_ABCA_Recurrence      = 17,
	E18_Rare_Addr_Row        = 18,
	E19_Delayed_Obs          = 19,
	E20_MultiScale_Row1Bit   = 20,
	E21_Unknown_NL_Parity    = 21,
	E22_Instrument_2Rows     = 22,
	E23_Instrument_Noise     = 23,
	E24_Env_Only_2Rows       = 24,
	E25_Starvation_Gap16     = 25,
	E26_Starvation_Gap32     = 26,
	E27_Indist_RowVsPerm     = 27,
	E28_Long_MultiShift      = 28,
	E29_Repeated_Gauge_3x    = 29,
	E30_Simult_Gauge_Op      = 30,
	E31_Partial_Obs_Gauge    = 31,
	// Held-out unseen CONF / TERM regimes (32..39)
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

Env_Genome :: struct {
	id:           u16,
	family:       Env_Id,
	n_ticks:      i64,
	change_tick:  i64,
	shift_period: i64,
	true_scale:   u8,
	noise_pct:    u8,
	burst_len:    u8,
	rare_pct:     u8,
	min_gap:      u8,
	inst_xor_cnt: u8,
	recurrence:   u8,
	ambig_mode:   u8,
	simult_op:    u8,
}

Metrics_V4 :: struct {
	err_post:      i64,
	err_early:     i64,
	err_late:      i64,
	err_startup:   i64, // First 64 post-change ticks (E47 startup separation!)
	err_steady:    i64, // After 64 post-change ticks
	ret_ok:        i64,
	ret_tot:       i64,
	acq_lat:       i64,
	acq_censored:  i64,
	fm:            i64,
	tm:            i64,
	unres:         i64,
	collat_forget: i64, // E49: flips on unchanged addresses immediately after reopen!
	reopens:       i64, // E49: rejuvenation events
	repairs:       i64,
	transports:    i64,
	perm_unlocks:  i64,
	recalls:       i64,
	prob_reverts:  i64,
	imm_vetoes:    i64,
	refract_blk:   i64,
	dual_op_hits:  i64,
	dual_op_ambig: i64,
	starve_blk:    i64,
	energy_spent:  i64,
	allo_holds:    i64,
	mat_mean_sum:  i64, // Snapshot sum of maturity levels
	donor_ops:     i64,
	adapter_ops:   i64,
	reg_ops:       i64,
	mut_state_b:   i64,
	tmp_state_b:   i64,
	repr_growth_b: i64,
	prot_viols:    i64,
	behav_hash:    u64,
}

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

rng_bound :: #force_inline proc "contextless" (r: ^Rng, m: u32) -> u32 {
	if m == 0 { return 0 }
	return u32((u128(u32(rng_u64(r))) * u128(m)) >> 32)
}

pop64 :: #force_inline proc "contextless" (x: u64) -> int {
	v := x - ((x >> 1) & 0x5555_5555_5555_5555)
	v = (v & 0x3333_3333_3333_3333) + ((v >> 2) & 0x3333_3333_3333_3333)
	return int((((v + (v >> 4)) & 0x0F0F_0F0F_0F0F_0F0F) * 0x0101_0101_0101_0101) >> 56)
}

fnv_mix :: #force_inline proc "contextless" (h, v: u64) -> u64 {
	return (h ~ v) * 0x1000_0000_01B3
}

row_mask_of :: #force_inline proc "contextless" (r: int) -> u64 { return u64(0xFF) << uint(r * 8) }
col_mask_of :: #force_inline proc "contextless" (c: int) -> u64 { return u64(0x0101_0101_0101_0101) << uint(c) }

perm_row_tbl :: #force_inline proc "contextless" (tbl: u64, perm: [8]u8) -> u64 {
	out: u64 = 0
	for rn in 0 ..< 8 { out |= ((tbl >> uint(perm[rn] * 8)) & 0xFF) << uint(rn * 8) }
	return out
}

add_m4 :: proc "contextless" (dst, src: ^Metrics_V4) {
	dst.err_post      += src.err_post
	dst.err_early     += src.err_early
	dst.err_late      += src.err_late
	dst.err_startup   += src.err_startup
	dst.err_steady    += src.err_steady
	dst.ret_ok        += src.ret_ok
	dst.ret_tot       += src.ret_tot
	dst.acq_lat       += src.acq_lat
	dst.acq_censored  += src.acq_censored
	dst.fm            += src.fm
	dst.tm            += src.tm
	dst.unres         += src.unres
	dst.collat_forget += src.collat_forget
	dst.reopens       += src.reopens
	dst.repairs       += src.repairs
	dst.transports    += src.transports
	dst.perm_unlocks  += src.perm_unlocks
	dst.recalls       += src.recalls
	dst.prob_reverts  += src.prob_reverts
	dst.imm_vetoes    += src.imm_vetoes
	dst.refract_blk   += src.refract_blk
	dst.dual_op_hits  += src.dual_op_hits
	dst.dual_op_ambig += src.dual_op_ambig
	dst.starve_blk    += src.starve_blk
	dst.energy_spent  += src.energy_spent
	dst.allo_holds    += src.allo_holds
	dst.mat_mean_sum  += src.mat_mean_sum
	dst.donor_ops     += src.donor_ops
	dst.adapter_ops   += src.adapter_ops
	dst.reg_ops       += src.reg_ops
	dst.mut_state_b    = max(dst.mut_state_b, src.mut_state_b)
	dst.tmp_state_b    = max(dst.tmp_state_b, src.tmp_state_b)
	dst.repr_growth_b  = max(dst.repr_growth_b, src.repr_growth_b)
	dst.prot_viols    += src.prot_viols
	dst.behav_hash     = fnv_mix(dst.behav_hash, src.behav_hash)
}
