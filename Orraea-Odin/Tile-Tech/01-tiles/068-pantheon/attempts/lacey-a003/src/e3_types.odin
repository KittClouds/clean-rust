package lacey_a003

// ============================================================================
// PANTHEON-LACEY-a003 · ENZYME Core Types
// Strict zero-float, zero-do, zero-div/mod!
// Authority: proposed / Qualification: HOLD.
// ============================================================================

ADDR_COUNT :: 64
MAX_CTX    :: 8

// Element bits (11 live frozen zero-float Odin donors + 1 local-only thaw control)
EL_PRISMATIC   :: u32(1 << 0)  // frozen: prismatic/src
EL_ECHOMANTIA  :: u32(1 << 1)  // frozen: echomantia/src
EL_NOESIS      :: u32(1 << 2)  // frozen: noesis/src
EL_FERRYMAN    :: u32(1 << 3)  // frozen: ferryman/src
EL_SYZYGY      :: u32(1 << 4)  // frozen: syzygy_tile/src
EL_GLASSWING   :: u32(1 << 5)  // frozen: glasswing-tempest-a002/src
EL_CREDIT      :: u32(1 << 6)  // frozen: credit/src
EL_PALINDROMIA :: u32(1 << 7)  // frozen: palindromia/src
EL_YGGDRASIL   :: u32(1 << 8)  // frozen: yggdrasil/src
EL_AETHER      :: u32(1 << 9)  // frozen: aether_mnemosyne/src
EL_LOCAL_THAW  :: u32(1 << 10) // local-only selective thaw (NOT missing CRYOSTASIS!)
EL_HOMEOSTASIS :: u32(1 << 11) // frozen: homeostasis/src

Topology :: enum u8 {
	Serial_Fwd      = 0,
	Serial_Rev      = 1,
	Parallel_Fuse   = 2,
	Feedback_Gate   = 3,
	Regulated       = 4,
	Conditional     = 5,
	Dynamic_Isomer  = 6,
	Homeostatic_Net = 7,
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
	Oracle_Granularity   = 10, // isolated evaluation only!
	Oracle_Topology      = 11, // isolated evaluation only!
}

// Enzyme / Regulator Family (E41 CATALYSIS, E42 INHIBITION, E43 METABOLISM, E44 E30!)
Enzyme_Mode :: enum u8 {
	None                 = 0,
	Michaelis_Barrier    = 1, // Adaptive shift-only barrier lowering on coherent substrate
	Competitive_Inhib    = 2, // Competing contradictions raise effective Km
	Cooperative_Hill     = 3, // Superlinear activation when >=2 witnesses agree
	Allosteric_Full      = 4, // Michaelis + Competitive + Cooperative combined
	Overeager_Failed     = 5, // Preserved negative candidate: barrier too low!
}

Inhib_Mode :: enum u8 {
	None               = 0,
	Probation_Revert   = 1, // Revert speculative writes if post-write errs spike
	Refractory_Timer   = 2, // Per-address + global cooldown against noise thrashing
	Competitive_Veto   = 3, // Suppress scattered low-streak local flips
	Combined_All       = 4, // Probation + Refractory + Competitive Veto
}

Metab_Mode :: enum u8 {
	Unbounded          = 0,
	Hard_Cap_Fixed     = 1, // Spend until 0, then dead
	Reserve_Allocator  = 2, // Conserve emergency reserve below 25% cap (>> 2!)
	Volatility_Pacer   = 3, // Paces spending using causal error-rate EMA
	Random_Allocator   = 4, // Resource-matched random regulator control
}

Dual_Op_Mode :: enum u8 {
	Off                = 0, // Standard row-Hamming Ferryman only
	Dual_Op_Search     = 1, // E44 attack on E30: test candidate global XOR masks before Ferryman!
}

Spec_V3 :: struct {
	id:           u32,
	name:         string,
	mask:         u32,
	topo:         Topology,
	ctrl:         Ctrl_Kind,
	is_explore:   bool,
	thaw_thresh:  i32,
	struct_th:    i32,
	win_len:      i32,
	perm_mode:    u8,   // 0=locked, 1=revisable_unlock, 2=shelter_revalidate
	enz_mode:     Enzyme_Mode,
	inh_mode:     Inhib_Mode,
	metab_mode:   Metab_Mode,
	dual_op:      Dual_Op_Mode,
	probation_t:  i32,  // 4, 8, 16, 32
	refract_t:    i32,  // 2, 4, 8, 16, 32
	metabol_cap:  i32,  // finite energy pool
	homeo_target: i32,  // bp target (default 1200)
	reg_budget:   i32,  // optional fixed regulator call cap
}

// Re-export key environment identifiers (reuse a002's exact 40 families cleanly via copy to keep isolated!)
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
	// Held-out CONF / TERM unseen families (32..39)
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
	n_ticks:      i64, // i64 supports 1,000,000,000 (1B) ticks without overflow!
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

Metrics_V3 :: struct {
	err_post:       i64,
	err_early:      i64, // First half of post-change horizon (aging check!)
	err_late:       i64, // Second half of post-change horizon (plasticity retention!)
	ret_ok:         i64,
	ret_tot:        i64,
	acq_lat:        i64,
	fm:             i64,
	tm:             i64,
	unres:          i64,
	refusals:       i64,
	repairs:        i64,
	transports:     i64,
	perm_unlocks:   i64,
	recalls:        i64,
	rollbacks:      i64,
	prob_reverts:   i64,
	refract_blocks: i64,
	veto_blocks:    i64,
	enz_catalyses:  i64,
	enz_inhibs:     i64,
	dual_op_hits:   i64,
	dual_op_ambig:  i64,
	energy_spent:   i64,
	starve_blocks:  i64,
	donor_ops:      i64,
	adapter_ops:    i64,
	switch_cost:    i64,
	mut_state_b:    i64,
	temp_state_b:   i64,
	repr_growth_b:  i64,
	prot_viols:     i64,
	behav_hash:     u64,
}

// Pure bitwise PRNG (zero-div / zero-mod except explicit power-of-2 masks or Lemire mul-high!)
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

// Fast division-free Lemire bounded range in [0, m) using u128 multiply-high!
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

add_m3 :: proc "contextless" (dst, src: ^Metrics_V3) {
	dst.err_post       += src.err_post
	dst.err_early      += src.err_early
	dst.err_late       += src.err_late
	dst.ret_ok         += src.ret_ok
	dst.ret_tot        += src.ret_tot
	dst.acq_lat        += src.acq_lat
	dst.fm             += src.fm
	dst.tm             += src.tm
	dst.unres          += src.unres
	dst.refusals       += src.refusals
	dst.repairs        += src.repairs
	dst.transports     += src.transports
	dst.perm_unlocks   += src.perm_unlocks
	dst.recalls        += src.recalls
	dst.rollbacks      += src.rollbacks
	dst.prob_reverts   += src.prob_reverts
	dst.refract_blocks += src.refract_blocks
	dst.veto_blocks    += src.veto_blocks
	dst.enz_catalyses  += src.enz_catalyses
	dst.enz_inhibs     += src.enz_inhibs
	dst.dual_op_hits   += src.dual_op_hits
	dst.dual_op_ambig  += src.dual_op_ambig
	dst.energy_spent   += src.energy_spent
	dst.starve_blocks  += src.starve_blocks
	dst.donor_ops      += src.donor_ops
	dst.adapter_ops    += src.adapter_ops
	dst.switch_cost    += src.switch_cost
	dst.mut_state_b     = max(dst.mut_state_b, src.mut_state_b)
	dst.temp_state_b    = max(dst.temp_state_b, src.temp_state_b)
	dst.repr_growth_b   = max(dst.repr_growth_b, src.repr_growth_b)
	dst.prot_viols     += src.prot_viols
	dst.behav_hash      = fnv_mix(dst.behav_hash, src.behav_hash)
}
