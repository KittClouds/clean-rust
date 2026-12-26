package lacey_a008

// ============================================================================
// REALITY Σ · PANTHEON-LACEY-a008 · CRYODYNAMICA Core Types
// Strict zero-float, zero-do, ZERO-DIV `/` `%`, zero bright-eye dependencies.
// Authority: proposed / Qualification: HOLD / Review: ai_only_self_audit.
// ============================================================================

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
EL_LST_A003      :: u32(1 << 20)
EL_WALSHVEIL     :: u32(1 << 21)
EL_PALADIN       :: u32(1 << 22)
EL_HEPAR         :: u32(1 << 23)

// Independent multi-axis plasticity state for region i:
//   x_i (knowledge), p_i (multi-axis plasticity), e_i (evidence),
//   r_i (local reliability), d_i (damage est), w_i (delay cost est),
//   c_i (repair cost est), s_i (stability history)
Plasticity_Axes :: struct {
	freq_gate:     i32, // How often region i may update (1..16 ticks cooldown)
	mag_cap:       i32, // Max counter delta per update (1..4)
	scope_mask:    u64, // Permitted address scope
	admit_prob:    i32, // Integer admission probability out of 256 (0..256)
	struct_budget: i32, // Structural multi-bit edits left before re-eval
}

Region_State :: struct {
	x_bit:     u8,
	p:         Plasticity_Axes,
	e_conf:    i32, // signed evidence counter (-127..127)
	r_rel_bp:  i32, // local reliability (0..10000 bp)
	d_dmg:     i32, // estimated modification damage
	w_delay:   i32, // estimated delay cost
	c_repair:  i32, // estimated restoration cost
	s_stab:    i32, // stability streak (ticks without contradiction)
	phase:     u8,  // 0=LIQUID, 1=VISCOUS, 2=CRYSTAL
	cryst_age: i32,
	quaran:    u8,
}

// C02 FUSIONIS melt policies
Melt_Policy :: enum u8 {
	Always_Plastic = 0,
	Always_Frozen  = 1,
	Fixed_Periodic = 2,
	Err_Thresh     = 3,
	Recur_Gated    = 4,
	Rel_Gated      = 5,
	Evid_Directed  = 6,
	Conseq_Aware   = 7,
	ENZYME_A003    = 8,
	Oracle_Eval    = 9, // Evaluator-only upper bound!
}

// C03 SOMATICA II locality policies (ALL 9 explicitly instrumented — CE-M6-06 preserved!)
Soma2_Mode :: enum u8 {
	Global_1      = 0,
	Random_L      = 1,
	Contig_L      = 2,
	Chrono_L      = 3,
	Dep_L         = 4,
	Credit_L      = 5,
	Evid_Directed = 6,
	Multi_Region  = 7,
	Oracle_Exact  = 8, // Evaluator-only!
}

// C04 VISCOSITAS regulation mechanisms
Visc_Mode :: enum u8 {
	Binary_2      = 0,
	Discrete_LST3 = 1,
	Visc_4Bit     = 2,
	Visc_8Bit     = 3,
	Visc_16Bit    = 4,
	Stoch_Admit   = 5,
	Frac_Accum    = 6,
	Mag_Bounded   = 7,
	Freq_Adaptive = 8,
	Struct_Budget = 9,
	Multi_Axis_5  = 10,
}

Visc_Ctrl :: enum u8 {
	None          = 0,
	P_Ctrl        = 1,
	Asym_Ctrl     = 2,
	PI_Bounded    = 3,
	Hysteresis    = 4,
	Event_Driven  = 5,
	Local_Table   = 6,
}

// C05 CRYSTALLIS policies
Cryst_Policy :: enum u8 {
	Age             = 0,
	Recurrence      = 1,
	Pred_Success    = 2,
	Struct_Stab     = 3,
	Indep_Confirm   = 4,
	Cross_Ctx       = 5,
	Marg_Util       = 6,
	Fut_Dmg_Est     = 7,
	Local_Consensus = 8,
	Adaptive_Combo  = 9,
}

// C06 VERNALIS II remelt policies
Remelt_Mode :: enum u8 {
	Direct_Remelt = 0,
	Probationary  = 1,
	Sparse_Rev_Q4 = 2,
	Bounded_CF    = 3,
	Full_Restore  = 4,
}

// C07 CONSEQUENTIA decision policies
Conseq_Policy :: enum u8 {
	Fixed_Thresh    = 0,
	Fixed_Recur     = 1,
	Fixed_Weighted  = 2,
	Local_Cost_Tbl  = 3,
	Fast_Slow_Clk   = 4,
	Asym_Upd        = 5,
	Ctx_Cond_Cost   = 6,
	Minimax_Cons    = 7,
	Bounded_Regret  = 8,
	Equiv_Safe_Isct = 9,
	Oracle_Eval     = 10, // Evaluator-only!
}

// C01 Phase transition families
Trans_Family :: enum u8 {
	Stationary     = 0,
	Periodic       = 1,
	Adversarial    = 2,
	Mixed          = 3,
	Unseen_Holdout = 4,
}

Env_Cfg_C8 :: struct {
	id:           u16,
	family:       Trans_Family,
	n_ticks:      i64,
	dwell:        i64,
	gradual:      bool,
	obs_delay:    i32,
	fb_delay:     i32,
	fb_rel_pct:   u8, // 50..100
	contradict_p: u8, // 0..40
	corrupt_p:    u8, // 0..30
	novel_rate_p: u8, // 0..50
	interf_str:   u8, // 0..4
	c_dmg:        i32,
	c_delay:      i32,
	c_repair:     i32,
	locality_k:   u8, // 0=1bit, 1=row8, 2=noncontig, 3=distrib, 4=simult2
}

Metrics_C8 :: struct {
	err_total:       i64,
	err_post:        i64,
	err_early:       i64,
	err_mid:         i64,
	err_late:        i64,
	err_novel_late:  i64,
	ret_ok:          i64,
	ret_tot:         i64,
	proposed_mods:   i64,
	auth_mods:       i64,
	reverted_mods:   i64,
	discarded_props: i64,
	opp_loss_ticks:  i64,
	stale_commits:   i64,
	false_auth:      i64,
	true_auth:       i64,
	missed_adapt:    i64,
	collat_forget:   i64,
	actual_upd_mag:  i64,
	actual_upd_freq: i64,
	premature_cryst: i64,
	delayed_cryst:   i64,
	wrong_retained:  i64,
	unnec_remelt:    i64,
	missed_remelt:   i64,
	thaw_cycles:     i64,
	abstentions:     i64,
	oscillations:    i64,
	saturations:     i64,
	starvations:     i64,
	rev_info_bytes:  i64,
	donor_calls:     i64,
	donor_ops:       i64,
	persist_b:       i64,
	temp_b:          i64,
	total_b:         i64,
	overflow_flags:  u32,
	behav_hash:      u64,
	cal_err_sum:     i64,
	total_loss:      i64,
	tail_catast:     i64,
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
sat_add :: #force_inline proc "contextless" (dst: ^i64, inc: i64, ov: ^u32) {
	if inc > 0 && dst^ > (max(i64) - inc) { dst^ = max(i64); ov^ |= 1; return }
	dst^ += inc
}
clamp_i32 :: #force_inline proc "contextless" (v, lo, hi: i32) -> i32 {
	return lo if v < lo else (hi if v > hi else v)
}

add_c8 :: proc "contextless" (dst, src: ^Metrics_C8) {
	ov := &dst.overflow_flags
	dst.overflow_flags |= src.overflow_flags
	sat_add(&dst.err_total, src.err_total, ov)
	sat_add(&dst.err_post, src.err_post, ov)
	sat_add(&dst.err_early, src.err_early, ov)
	sat_add(&dst.err_mid, src.err_mid, ov)
	sat_add(&dst.err_late, src.err_late, ov)
	sat_add(&dst.err_novel_late, src.err_novel_late, ov)
	sat_add(&dst.ret_ok, src.ret_ok, ov)
	sat_add(&dst.ret_tot, src.ret_tot, ov)
	sat_add(&dst.proposed_mods, src.proposed_mods, ov)
	sat_add(&dst.auth_mods, src.auth_mods, ov)
	sat_add(&dst.reverted_mods, src.reverted_mods, ov)
	sat_add(&dst.discarded_props, src.discarded_props, ov)
	sat_add(&dst.opp_loss_ticks, src.opp_loss_ticks, ov)
	sat_add(&dst.stale_commits, src.stale_commits, ov)
	sat_add(&dst.false_auth, src.false_auth, ov)
	sat_add(&dst.true_auth, src.true_auth, ov)
	sat_add(&dst.missed_adapt, src.missed_adapt, ov)
	sat_add(&dst.collat_forget, src.collat_forget, ov)
	sat_add(&dst.actual_upd_mag, src.actual_upd_mag, ov)
	sat_add(&dst.actual_upd_freq, src.actual_upd_freq, ov)
	sat_add(&dst.premature_cryst, src.premature_cryst, ov)
	sat_add(&dst.delayed_cryst, src.delayed_cryst, ov)
	sat_add(&dst.wrong_retained, src.wrong_retained, ov)
	sat_add(&dst.unnec_remelt, src.unnec_remelt, ov)
	sat_add(&dst.missed_remelt, src.missed_remelt, ov)
	sat_add(&dst.thaw_cycles, src.thaw_cycles, ov)
	sat_add(&dst.abstentions, src.abstentions, ov)
	sat_add(&dst.oscillations, src.oscillations, ov)
	sat_add(&dst.saturations, src.saturations, ov)
	sat_add(&dst.starvations, src.starvations, ov)
	sat_add(&dst.rev_info_bytes, src.rev_info_bytes, ov)
	sat_add(&dst.donor_calls, src.donor_calls, ov)
	sat_add(&dst.donor_ops, src.donor_ops, ov)
	sat_add(&dst.cal_err_sum, src.cal_err_sum, ov)
	sat_add(&dst.total_loss, src.total_loss, ov)
	sat_add(&dst.tail_catast, src.tail_catast, ov)
	dst.persist_b = max(dst.persist_b, src.persist_b)
	dst.temp_b = max(dst.temp_b, src.temp_b)
	dst.total_b = max(dst.total_b, src.total_b)
	dst.behav_hash = fnv_mix(dst.behav_hash, src.behav_hash)
}
