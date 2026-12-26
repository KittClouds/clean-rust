package lacey_a005

// ============================================================================
// PANTHEON-LACEY-a005 · MEMBRANA Core Types
// Strict zero-float, zero-do, zero-div/mod!
// Authority: proposed / Qualification: HOLD.
// ============================================================================

MAX_CTX :: 8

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

// E55 PERMEABILITY · Prospective evaluation modes before authoritative mutation!
Perm_Mode :: enum u8 {
	Direct_Auth        = 0, // Immediate authoritative write (a002 Shelter baseline!)
	Write_Rollback     = 1, // a003/a004 write-first + rollback probation (known autoimmune cost!)
	Sparse_Delta       = 2, // Tiny delta mask queued until 2 confirming hits
	ReadOnly_Overlay   = 3, // Read-only candidate overlay (predictions stay on auth bel!)
	Bounded_Shadow     = 4, // Bounded shadow execution (tracks shadow vs auth error delta!)
	Deferred_Commit    = 5, // Defers commit for fixed TTL unless contradicted
	Selective_Perm     = 6, // Evidence-dependent permeability (zero rollback, zero false auth!)
}

// E56 SOMATICS · Spatial partition topology
Part_Mode :: enum u8 {
	Contiguous = 0, // addr >> shift
	Dep_Aware  = 1, // row/col-aligned dependency grouping
	Overlap    = 2, // overlapping dual regions (permits 128/256 virtual slots!)
	Random_P   = 3, // hashed pseudo-random partition
	Adaptive_P = 4, // contradiction-driven dynamic split/reopen
}

// E59 ECONOMIA · Minimum viable metabolic regulator
Econ_Mode :: enum u8 {
	Unbounded       = 0,
	Hard_Fixed      = 1,
	Random_Alloc    = 2,
	Reserve_Alloc   = 3,
	Volat_Pacer     = 4,
	Predictive_Allo = 5,
	Min_Int_Utility = 6, // Minimal zero-div benefit-per-energy gate!
}

// E60 BIFURCATION · Acquisition <-> Maintenance transition modes
Bif_Mode :: enum u8 {
	None             = 0,
	Fixed_Acq        = 1, // Always plastic (Local_T2-like)
	Fixed_Maint      = 2, // Always mature/conservative (a003-like)
	Chrono_Switch    = 3, // Wall-clock transition at t=256
	Evidence_Switch  = 4, // Causal EMA error-density transition (shared state!)
	Localized_Switch = 5, // Per-address plastic vs mature state!
	Shared_Regulated = 6, // Shared-state enzyme + membrane regulated!
	Duplicated_Ctrl  = 7, // Costed full dual-learner control (explicitly billed 2x state!)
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
}

Topo_V5 :: enum u8 {
	Serial_Fwd      = 0,
	Serial_Rev      = 1,
	Parallel_Fuse   = 2,
	Feedback_Gate   = 3,
	Regulated       = 4,
	Conditional     = 5,
	Dynamic_Isomer  = 6,
	Homeostatic_Net = 7,
}

Spec_V5 :: struct {
	id:           u32,
	name:         string,
	mask:         u32,
	topo:         Topo_V5,
	ctrl:         Ctrl_Kind,
	is_explore:   bool,
	thaw_thresh:  i32,
	win_len:      i32,
	corr_mode:    u8, // 0=locked, 1=unlock, 2=shelter
	perm_m:       Perm_Mode,
	part_m:       Part_Mode,
	n_regions:    u16, // 1, 2, 4, 8, 16, 32, 64, 128, 256
	econ_m:       Econ_Mode,
	bif_m:        Bif_Mode,
	use_a003_inh: bool, // retains a003 enzyme/inh incumbent faithfully
	use_loc_mat:  bool, // localized maturity + reopen
	dual_op:      bool,
	metabol_cap:  i32,
	commit_ttl:   i32,
	commit_need:  i32,
	homeo_target: i32,
	init_state:   u8, // E60: 0=virgin, 1=mature, 2=rejuvenated, 3=part_injured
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
	novel_tick:   i64, // E61: genuinely novel late-life shift!
	dormant_lo:   i64, // E61: extended dormancy window
	dormant_hi:   i64,
}

Metrics_V5 :: struct {
	err_post:        i64,
	err_cum_all:     i64, // E61: FULL cumulative error across ALL ticks (incl. pre-change!)
	err_early:       i64,
	err_late:        i64,
	err_novel_late:  i64, // E61: error strictly during novel late-life shift window!
	ret_ok:          i64,
	ret_tot:         i64,
	// E55 SEPARATE modification accounting!
	proposed_mods:   i64,
	speculative_mods:i64,
	auth_mods:       i64,
	reverted_mods:   i64,
	discarded_props: i64,
	false_auth_mods: i64, // Authoritative false writes ONLY!
	true_auth_mods:  i64,
	unres:           i64,
	// E56 SOMATICS
	collat_forget:   i64,
	reopens:         i64,
	unnec_reopens:   i64,
	// Core counters
	transports:      i64,
	perm_unlocks:    i64,
	recalls:         i64,
	shifts_seen:     i64,
	donor_calls:     i64, // E61 WITNESS: actual donor invocation count!
	donor_ops:       i64,
	adapter_ops:     i64,
	reg_ops:         i64,
	energy_spent:    i64,
	starve_blk:      i64,
	bif_switches:    i64,
	// E61 TOTAL state accounting (never conflating growth with total!)
	persist_state_b: i64,
	temp_state_b:    i64,
	repr_growth_b:   i64,
	total_state_b:   i64,
	overflow_flags:  u32,
	behav_hash:      u64,
}

Rng :: struct { s: u64 }
rng_seed :: #force_inline proc "contextless" (seed: u64) -> Rng { return Rng{s = seed if seed != 0 else 0x9E37_79B9_7F4A_7C15} }
rng_u64 :: #force_inline proc "contextless" (r: ^Rng) -> u64 {
	r.s += 0x9E37_79B9_7F4A_7C15; z := r.s
	z = (z ~ (z >> 30)) * 0xBF58_476D_1CE4_E5B9; z = (z ~ (z >> 27)) * 0x94D0_49BB_1331_11EB; return z ~ (z >> 31)
}
rng_bound :: #force_inline proc "contextless" (r: ^Rng, m: u32) -> u32 {
	if m == 0 { return 0 }; return u32((u128(u32(rng_u64(r))) * u128(m)) >> 32)
}
pop64 :: #force_inline proc "contextless" (x: u64) -> int {
	v := x - ((x >> 1) & 0x5555_5555_5555_5555)
	v = (v & 0x3333_3333_3333_3333) + ((v >> 2) & 0x3333_3333_3333_3333)
	return int((((v + (v >> 4)) & 0x0F0F_0F0F_0F0F_0F0F) * 0x0101_0101_0101_0101) >> 56)
}
fnv_mix :: #force_inline proc "contextless" (h, v: u64) -> u64 { return (h ~ v) * 0x1000_0000_01B3 }
row_mask_of :: #force_inline proc "contextless" (r: int) -> u64 { return u64(0xFF) << uint(r * 8) }
col_mask_of :: #force_inline proc "contextless" (c: int) -> u64 { return u64(0x0101_0101_0101_0101) << uint(c) }
perm_row_tbl :: #force_inline proc "contextless" (tbl: u64, perm: [8]u8) -> u64 {
	out: u64 = 0; for rn in 0 ..< 8 { out |= ((tbl >> uint(perm[rn]*8)) & 0xFF) << uint(rn*8) }; return out
}

// Saturating i64 add setting overflow_flags bit 0 if ever threatened!
sat_add :: #force_inline proc "contextless" (dst: ^i64, inc: i64, ov: ^u32) {
	if inc > 0 && dst^ > (max(i64) - inc) { dst^ = max(i64); ov^ |= 1; return }
	dst^ += inc
}

add_m5 :: proc "contextless" (dst, src: ^Metrics_V5) {
	ov := &dst.overflow_flags
	dst.overflow_flags |= src.overflow_flags
	sat_add(&dst.err_post, src.err_post, ov)
	sat_add(&dst.err_cum_all, src.err_cum_all, ov)
	sat_add(&dst.err_early, src.err_early, ov)
	sat_add(&dst.err_late, src.err_late, ov)
	sat_add(&dst.err_novel_late, src.err_novel_late, ov)
	sat_add(&dst.ret_ok, src.ret_ok, ov)
	sat_add(&dst.ret_tot, src.ret_tot, ov)
	sat_add(&dst.proposed_mods, src.proposed_mods, ov)
	sat_add(&dst.speculative_mods, src.speculative_mods, ov)
	sat_add(&dst.auth_mods, src.auth_mods, ov)
	sat_add(&dst.reverted_mods, src.reverted_mods, ov)
	sat_add(&dst.discarded_props, src.discarded_props, ov)
	sat_add(&dst.false_auth_mods, src.false_auth_mods, ov)
	sat_add(&dst.true_auth_mods, src.true_auth_mods, ov)
	sat_add(&dst.unres, src.unres, ov)
	sat_add(&dst.collat_forget, src.collat_forget, ov)
	sat_add(&dst.reopens, src.reopens, ov)
	sat_add(&dst.unnec_reopens, src.unnec_reopens, ov)
	sat_add(&dst.transports, src.transports, ov)
	sat_add(&dst.perm_unlocks, src.perm_unlocks, ov)
	sat_add(&dst.recalls, src.recalls, ov)
	sat_add(&dst.shifts_seen, src.shifts_seen, ov)
	sat_add(&dst.donor_calls, src.donor_calls, ov)
	sat_add(&dst.donor_ops, src.donor_ops, ov)
	sat_add(&dst.adapter_ops, src.adapter_ops, ov)
	sat_add(&dst.reg_ops, src.reg_ops, ov)
	sat_add(&dst.energy_spent, src.energy_spent, ov)
	sat_add(&dst.starve_blk, src.starve_blk, ov)
	sat_add(&dst.bif_switches, src.bif_switches, ov)
	dst.persist_state_b = max(dst.persist_state_b, src.persist_state_b)
	dst.temp_state_b    = max(dst.temp_state_b, src.temp_state_b)
	dst.repr_growth_b   = max(dst.repr_growth_b, src.repr_growth_b)
	dst.total_state_b   = max(dst.total_state_b, src.total_state_b)
	dst.behav_hash      = fnv_mix(dst.behav_hash, src.behav_hash)
}
