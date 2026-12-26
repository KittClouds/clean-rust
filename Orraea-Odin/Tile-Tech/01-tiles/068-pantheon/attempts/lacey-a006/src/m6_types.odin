package lacey_a006

// ============================================================================
// REALITY Σ · PANTHEON-LACEY-a006 · MORPHOSIS Core Types
// Strict zero-float, zero-do, ZERO-DIV `/` `%`, zero bright-eye dependencies.
// Authority: proposed / Qualification: HOLD / Review: ai_only_self_audit.
// ============================================================================

MAX_CTX :: 8

// Element mask (11 inherited lacey-a005 donors + 7 cross-lab donors + local thaw!)
EL_PRISMATIC    :: u32(1 << 0)
EL_ECHOMANTIA   :: u32(1 << 1)
EL_NOESIS       :: u32(1 << 2)
EL_FERRYMAN     :: u32(1 << 3)
EL_SYZYGY       :: u32(1 << 4)
EL_GLASSWING    :: u32(1 << 5)
EL_CREDIT       :: u32(1 << 6)
EL_PALINDROMIA  :: u32(1 << 7)
EL_YGGDRASIL    :: u32(1 << 8)
EL_AETHER       :: u32(1 << 9)
EL_LOCAL_THAW   :: u32(1 << 10)
EL_HOMEOSTASIS  :: u32(1 << 11)
// Cross-lab sealed donors (M07)
EL_ZETA_A001    :: u32(1 << 12)
EL_FORAGE       :: u32(1 << 13)
EL_CHRONOCYTE   :: u32(1 << 14)
EL_CHRONOSPINDLE:: u32(1 << 15)
EL_SPECTRE      :: u32(1 << 16)
EL_PHANTOMWING  :: u32(1 << 17)
EL_AXON_TILE    :: u32(1 << 18)
// Reimplemented structural witnesses (clearly labeled, NOT imported donor exes!)
EL_AZOTH_DERIV  :: u32(1 << 19)
EL_RX_EQUIV     :: u32(1 << 20)
EL_EVID_LOCAL   :: u32(1 << 21)

// M01 · 10 Distinct Causes of Prediction Failure
Cause_Id :: enum u8 {
	Transient_Noise    = 0,
	Persistent_Shift   = 1,
	Abrupt_Circuit     = 2,
	Gradual_Circuit    = 3,
	Gauge_Transform    = 4,
	Structural_Novelty = 5,
	Recurring_Struct   = 6,
	Competing_Interf   = 7,
	State_Corruption   = 8,
	Simult_Compound    = 9,
	Unknown_Unseen     = 10,
}
CAUSE_COUNT :: 11

// M01 · Diagnostic policies C00..C07 (C07 is evaluator-only upper reference!)
Diag_Policy :: enum u8 {
	C00_Error_Mag         = 0,
	C01_Temporal_Accum    = 1,
	C02_Surprise_Credit   = 2,
	C03_Glasswing_Local   = 3,
	C04_Struct_Witness    = 4,
	C05_Compat_Fiber      = 5,
	C06_Combined_Evidence = 6,
	C07_Oracle_Ref        = 7, // Evaluator-only upper bound; NEVER operational!
}

// M02 · Reaction equivalence classes (defined over action + target + params + safety!)
Rx_Class :: enum u8 {
	Rx_Ignore_Wait       = 0, // Hold belief (noise / transient)
	Rx_Local_Bit_Fix     = 1, // Flip isolated coordinate(s)
	Rx_Fiber_Row_Flip    = 2, // Row/col structured update
	Rx_Gauge_Transport   = 3, // Invertible row permutation (Ferryman+Syzygy)
	Rx_Recall_Context    = 4, // Restore archived context (Aether)
	Rx_Repair_Corrupt    = 5, // Reverse/restore corrupted state (Palindromia)
	Rx_Escalate_Unknown  = 6, // Refuse confident patch; probe or abstain!
}

// M04 · Contrafactum prospective evaluation modes (attacking MEMBRANA 96.8% discard!)
Contra_Mode :: enum u8 {
	Direct_Auth          = 0,
	Write_Rollback       = 1, // a003 incumbent style
	Membrana_1Slot       = 2, // a005 1-slot selective perm (known 96.8% discard!)
	Full_State_Copy      = 3, // Full 64B belief + metadata copy
	Sparse_Rev_Delta     = 4, // Exact inverse XOR delta (reversible!) + 4-slot queue!
	Palindromia_Rev      = 5, // Reversible Feistel-verified state envelope
	Anamnesis_Recon      = 6, // Reconstruct candidate from compact rope key + evidence
	Bounded_Counterfact  = 7, // 4-slot non-blocking shadow scoring (fixes 1-slot contention!)
}

// M05 · Somatic localization modes
Soma_Mode :: enum u8 {
	Global_1      = 0,
	Chrono_Band   = 1,
	Contiguous_8  = 2,
	Random_8      = 3,
	Dep_Row_8     = 4,
	Evid_Directed = 5, // Structural witness mask pins ONLY touched support!
}

// M06 · CONSILIUM cooperation modes A..G
Consilium_Mode :: enum u8 {
	A_Central_Script = 0,
	B_Single_Best    = 1,
	C_Fixed_Pipeline = 2,
	D_Evid_Directed  = 3,
	E_Bounded_Coop   = 4,
	F_Monolith_Match = 5,
	G_Shuffled_Rand  = 6,
}

// Lifetime control & candidate modes (M08)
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

Spec_M6 :: struct {
	id:           u32,
	name:         string,
	mask:         u32,
	ctrl:         Ctrl_Kind,
	is_explore:   bool,
	thaw_thresh:  i32,
	win_len:      i32,
	corr_mode:    u8, // 0=locked, 1=unlock, 2=shelter
	contra_m:     Contra_Mode,
	soma_m:       Soma_Mode,
	cons_m:       Consilium_Mode,
	use_a003_inh: bool,
	use_forage:   bool,
	use_zeta:     bool,
	use_azoth:    bool,
	use_rx_equiv: bool,
	use_evid_loc: bool,
	dual_op:      bool,
	need_agree:   i32, // 1..3 (M04 attack on MEMBRANA instant-kill!)
	ttl:          i32, // 4..24
	allow_dis:    i32, // 1..2
	queue_cap:    i32, // 1 (MEMBRANA) vs 4 (MORPHOSIS!)
	homeo_target: i32,
	metabol_cap:  i32,
}

// 40-regime environment IDs (identical to audited MEMBRANA-a005!)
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
	novel_tick:   i64,
	dormant_lo:   i64,
	dormant_hi:   i64,
}

Metrics_M6 :: struct {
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
	contention_drops:i64, // M04 explicit queue contention counter!
	false_auth_mods: i64,
	true_auth_mods:  i64,
	unres:           i64,
	collat_forget:   i64,
	rev_info_bytes:  i64, // M04 explicit bytes retained for reversal!
	transports:      i64,
	perm_unlocks:    i64,
	recalls:         i64,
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

add_m6 :: proc "contextless" (dst, src: ^Metrics_M6) {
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
	sat_add(&dst.false_auth_mods, src.false_auth_mods, ov)
	sat_add(&dst.true_auth_mods, src.true_auth_mods, ov)
	sat_add(&dst.unres, src.unres, ov)
	sat_add(&dst.collat_forget, src.collat_forget, ov)
	sat_add(&dst.rev_info_bytes, src.rev_info_bytes, ov)
	sat_add(&dst.transports, src.transports, ov)
	sat_add(&dst.perm_unlocks, src.perm_unlocks, ov)
	sat_add(&dst.recalls, src.recalls, ov)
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
