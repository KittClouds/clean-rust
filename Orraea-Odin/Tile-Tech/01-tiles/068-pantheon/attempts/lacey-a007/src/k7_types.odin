package lacey_a007

// ============================================================================
// REALITY Σ · PANTHEON-LACEY-a007 · KINETICA Core Types
// Strict zero-float, zero-do, ZERO-DIV `/` `%`, zero bright-eye dependencies.
// Authority: proposed / Qualification: HOLD / Review: ai_only_self_audit.
// ============================================================================

MAX_CTX :: 8

EL_PRISMATIC     :: u32(1 << 0)
EL_ECHOMANTIA    :: u32(1 << 1)
EL_NOESIS        :: u32(1 << 2)
EL_FERRYMAN      :: u32(1 << 3)
EL_SYZYGY        :: u32(1 << 4)
EL_GLASSWING     :: u32(1 << 5)
EL_CREDIT        :: u32(1 << 6)
EL_PALINDROMIA   :: u32(1 << 7)
EL_YGGDRASIL     :: u32(1 << 8)
EL_AETHER        :: u32(1 << 9)
EL_LOCAL_THAW    :: u32(1 << 10)
EL_HOMEOSTASIS   :: u32(1 << 11)
EL_ZETA_A001     :: u32(1 << 12)
EL_ZETA_A002     :: u32(1 << 13)
EL_FORAGE        :: u32(1 << 14)
EL_CHRONOCYTE    :: u32(1 << 15)
EL_CHRONOSPINDLE :: u32(1 << 16)
EL_SPECTRE       :: u32(1 << 17)
EL_PHANTOMWING   :: u32(1 << 18)
EL_AXON_TILE     :: u32(1 << 19)
EL_AZOTH_DERIV   :: u32(1 << 20)

// K05 Reversibility & Reaction timing modes
Rev_Mode :: enum u8 {
	Direct_Auth        = 0,
	Write_Rollback     = 1, // A003 incumbent style (immediate + rollback probation)
	Membrana_1Slot     = 2, // A005 1-slot queue
	Sparse_Rev_Q4      = 3, // A006 4-slot reversible XOR delta queue
	Deferred_Commit    = 4, // Pure TTL deferral
	Adaptive_Timing    = 5, // Causal EMA error-volatility switches immediate vs queued!
	MV4_MultiVersion   = 6, // Bounded 4-version ring snapshot + instant rollback
	Mixed_Imm_Queue    = 7, // Immediate reversible local bits; queued multi-bit global transports!
}

// K06 Somatic modes (ALL 6 instrumented for exact collat_forget — fixes CE-M6-06!)
Soma_Mode :: enum u8 {
	Global_1      = 0,
	Chrono_Band   = 1,
	Contiguous_8  = 2,
	Random_8      = 3,
	Dep_Row_8     = 4,
	Evid_Directed = 5,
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
	Random_Regulator     = 8,
}

Spec_K7 :: struct {
	id:           u32,
	name:         string,
	mask:         u32,
	ctrl:         Ctrl_Kind,
	is_explore:   bool,
	thaw_thresh:  i32,
	win_len:      i32,
	corr_mode:    u8,
	rev_m:        Rev_Mode,
	soma_m:       Soma_Mode,
	use_a003_inh: bool,
	use_forage:   bool,
	use_zeta2:    bool,
	use_azoth:    bool,
	dual_op:      bool,
	need_agree:   i32,
	ttl:          i32,
	allow_dis:    i32,
	queue_cap:    i32,
	prob_horizon: i32,
	prob_rev_lim: i32,
	homeo_target: i32,
	selective_abs:bool, // K06 selective abstention under high uncertainty!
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
	E32_Unseen_Gauge_Noise10 = 32,
	E33_Unseen_Rare_ABA_Op   = 33,
	E34_Unseen_Op_Local2     = 34,
	E35_Unseen_Gauge_Drift   = 35,
	E36_Unseen_Burst_Inst    = 36,
	E37_Unseen_MultiScale3   = 37,
	E38_Unseen_Deceptive_ABA = 38,
	E39_Unseen_Nonlin_Gauge  = 39,
}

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
	novel_tick:   i64,
	dormant_lo:   i64,
	dormant_hi:   i64,
	obs_delay:    i32, // K01 explicit observation delay (ticks)!
}

Metrics_K7 :: struct {
	err_post:        i64,
	err_cum_all:     i64,
	err_early:       i64,
	err_late:        i64,
	err_novel_late:  i64,
	ret_ok:          i64,
	ret_tot:         i64,
	proposed_mods:   i64,
	speculative_mods:i64,
	auth_mods:       i64,
	reverted_mods:   i64,
	discarded_props: i64,
	contention_drops:i64,
	opp_loss_ticks:  i64, // K05 explicit opportunity-loss ticks waiting on pending/stale queue!
	stale_commits:   i64, // K05 commits applied after true_mask changed!
	false_auth_mods: i64,
	true_auth_mods:  i64,
	unres:           i64,
	collat_forget:   i64, // Repaired across ALL 6 somatic modes!
	rev_info_bytes:  i64,
	abstentions:     i64, // K06 explicit abstention count!
	transports:      i64,
	recalls:         i64,
	perm_unlocks:    i64,
	shifts_seen:     i64,
	donor_calls:     i64,
	donor_ops:       i64,
	adapter_ops:     i64,
	reg_ops:         i64,
	forage_alarms:   i64,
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
ema_bp :: #force_inline proc "contextless" (ema: i32, bit: bool) -> i32 {
	obs: i32 = 10000 if bit else 0
	return ema + ((obs - ema) >> 5)
}
sat_add :: #force_inline proc "contextless" (dst: ^i64, inc: i64, ov: ^u32) {
	if inc > 0 && dst^ > (max(i64) - inc) { dst^ = max(i64); ov^ |= 1; return }
	dst^ += inc
}

anf_u64 :: #force_inline proc "contextless" (f: u64) -> u64 {
	a := f
	a ~= (a & 0x5555_5555_5555_5555) << 1
	a ~= (a & 0x3333_3333_3333_3333) << 2
	a ~= (a & 0x0F0F_0F0F_0F0F_0F0F) << 4
	a ~= (a & 0x00FF_00FF_00FF_00FF) << 8
	a ~= (a & 0x0000_FFFF_0000_FFFF) << 16
	a ~= (a & 0x0000_0000_FFFF_FFFF) << 32
	return a
}

add_k7 :: proc "contextless" (dst, src: ^Metrics_K7) {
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
	sat_add(&dst.contention_drops, src.contention_drops, ov)
	sat_add(&dst.opp_loss_ticks, src.opp_loss_ticks, ov)
	sat_add(&dst.stale_commits, src.stale_commits, ov)
	sat_add(&dst.false_auth_mods, src.false_auth_mods, ov)
	sat_add(&dst.true_auth_mods, src.true_auth_mods, ov)
	sat_add(&dst.unres, src.unres, ov)
	sat_add(&dst.collat_forget, src.collat_forget, ov)
	sat_add(&dst.rev_info_bytes, src.rev_info_bytes, ov)
	sat_add(&dst.abstentions, src.abstentions, ov)
	sat_add(&dst.transports, src.transports, ov)
	sat_add(&dst.recalls, src.recalls, ov)
	sat_add(&dst.perm_unlocks, src.perm_unlocks, ov)
	sat_add(&dst.shifts_seen, src.shifts_seen, ov)
	sat_add(&dst.donor_calls, src.donor_calls, ov)
	sat_add(&dst.donor_ops, src.donor_ops, ov)
	sat_add(&dst.adapter_ops, src.adapter_ops, ov)
	sat_add(&dst.reg_ops, src.reg_ops, ov)
	sat_add(&dst.forage_alarms, src.forage_alarms, ov)
	dst.persist_state_b = max(dst.persist_state_b, src.persist_state_b)
	dst.temp_state_b    = max(dst.temp_state_b, src.temp_state_b)
	dst.repr_growth_b   = max(dst.repr_growth_b, src.repr_growth_b)
	dst.total_state_b   = max(dst.total_state_b, src.total_state_b)
	dst.behav_hash      = fnv_mix(dst.behav_hash, src.behav_hash)
}
