package stem_cell_a004

// ============================================================================
// STEM-CELL-A004 · Reversible Morphogenesis
//   Campaign: STEM-CELL V01 · Inherited from GOO -> GMN -> STEM-CELL-A003
//   T_t = (G, K_t, M_t, S_t, u_t)
//   Strict 0-bit individual cells; 0 hidden task/regime IDs; 0 TwinTsugi;
//   0 floats, 0 `do`, 0 hardware `/` or `%` inside src/*.odin.
//   Authority: proposed · Qualification: HOLD · Review: ai_only_self_audit
// ============================================================================

SC4_MAGIC        :: u32(0x5343_3452) // "SC4R"
SC4_MAX_NODES    :: 256 // up to 8x32 (N=16 two-row compartments)
SC4_MAX_EDGES    :: 256 // max 224 horiz (32x7) or 248 vert (31x8)
SC4_K_MIN        :: u32(2)
SC4_K_MAX        :: u32(112)
SC4_K_INIT       :: u32(48)
SC4_K_PORE       :: u32(64)
SC4_THETA_PORE   :: u32(80)
SC4_STRESS_MAX   :: u8(15) // strict 4-bit saturated S_t in [0..15]
SC4_TAU          :: i32(12)
SC4_COOP_TAU     :: i32(2)

TT2_FALSE        :: u8(0x0)
TT2_AND_NB       :: u8(0x2) // x0 & !x1
TT2_NA_AND_B     :: u8(0x4) // !x0 & x1
TT2_XOR          :: u8(0x6)
TT2_AND          :: u8(0x8)
TT2_X0           :: u8(0xA)
TT2_X1           :: u8(0xC)
TT2_OR           :: u8(0xE)

// Experimental Mechanisms M0..M9 (Section 4)
Arm_Id :: enum u8 {
	M0_OPEN          = 0, // Permanently open tissue
	M1_PREDEF        = 1, // Predefined permanent partitions (K=2, no pore)
	M2_A003_WALL     = 2, // A003 irreversible acquired walls (S>=3 -> mem=1, K:=2, no pore)
	M3_A003_SELECT   = 3, // A003 irreversible selective membranes (S>=3 -> mem=1, K:=2, pore)
	M4_REV_SYM       = 4, // Reversible membrane, symmetric threshold (S>=8, destructive K:=2)
	M5_REV_ASYM      = 5, // Reversible membrane, asymmetric hysteresis (form>=10, diss<=3, destructive K:=2)
	M6_RETAIN_K      = 6, // Reversible membrane, asymmetric hysteresis, RETAINED underlying K!
	M7_BOUNDED_REL   = 7, // Reversible M6 + slow bounded relaxation on completely untouched open edges
	M8_K_ONLY_MATCH  = 8, // Resource-matched non-membrane adaptive K (no M, boosted plasticity gain)
	M9_ORACLE_BOUND  = 9, // Diagnostic oracle-controlled boundary upper bound ONLY
}

// Locked Predictions P1..P4 (registered before exploration)
Prediction_Scoreboard :: struct {
	p1_irrev_detrimental:   bool, // P1: irreversible boundaries hurt in changing env (H2/H4)
	p2_rev_beats_perm:      bool, // P2: reversible beats permanent under matched resources in held-out cycle
	p3_dev_memory_savings:  bool, // P3: previously differentiated tissue reacquires A faster than virgin & loses on C3 ablation
	p4_asym_beats_sym:      bool, // P4: separate form/diss thresholds beat single symmetric threshold on stability under noise
}

Pool_Stats :: struct {
	exact:          u8,
	total_hits:     u8,
	mem_edges:      u32,
	formations:     u32,
	dissolutions:   u32,
	oscillations:   u32,
	false_flips:    u32,
	k_displacement: u64,
	cross_flux:     u64,
	ops:            u64,
	energy_in:      u64,
	lerr:           i64,
}

Rev_Transition_Summary :: struct {
	arm:            Arm_Id,
	phase_a_mem:    u32,
	phase_b_mem:    u32, // after cooperative/dissolution phase
	phase_c_mem:    u32, // after return to competition
	formations:     u32,
	dissolutions:   u32,
	verified_cycle: bool, // 0 -> >0 -> dissolved -> >0
}

Comp_Coop_Row :: struct {
	arm:          Arm_Id,
	h2_start:     u8, // /4 graded coop at switch
	h2_after:     u8, // /4 after sample-by-sample adaptation
	h2_z:         [4]i32,
	h2_seam_mem:  u8, // /2 seam edges left closed
	h3_ret_comp:  u8, // /3 return to competition (OR, AND, A&!B)
	h2_novel_arr: u8, // /4 novel cooperative arrangement (C0=OR, C1=AND -> !x0&x1 on inverse receptor)
	dissolutions: u32,
}

Recur_Row :: struct {
	arm:         Arm_Id,
	h4_a1:       u8, // /4
	h4_b:        u8, // /4 (competence on A after B drops!)
	h4_a2:       u8, // /4 after return to A
	h4_t_virg:   u32,
	h4_t_reacq:  u32, // 0xFFFF = censored
	h4_censored: bool,
	h5_a_end:    u8, // /4 after A -> B -> C -> A
	h7_grad:     u8, // /4 gradual transition (stochastic mix)
	h8_abrupt:   u8, // /4 abrupt transition
}

Crucible_Control_Row :: struct {
	ctrl_id:       u8, // 0=C0_VIRGIN .. 7=C7_POSITIVE
	arm:           Arm_Id,
	n_seeds:       u32,
	n_censored:    u32,
	comp_before:   u32, // sum of A hits (/16) x10
	mean_samples:  u32, // x10 among uncensored
	mean_ticks:    u32,
	mean_ops:      u64,
	mean_energy:   u64,
	savings_d_x1000: i32, // (1 - T_reacq / T_virgin) * 1000!
}

Clock_Point :: struct {
	tau_e:         u32, // 4..1024 samples
	mean_acc_fast: u32, // fast M / slow K (permille /1000)
	mean_acc_mat:  u32, // matched M / K (permille /1000)
	mean_acc_slow: u32, // slow M / fast K (permille /1000)
	mean_flips_f:  u32, // x10 boundary flips (fast M)
}

Noise_Row :: struct {
	noise_pct:     u32, // 0, 5, 10, 20, 30, 40
	n_seeds:       u32, // 32 or 4096 in stress campaign!
	sym_acc_pm:    u32, // M4 symmetric edge-state accuracy (/1000)
	asym_acc_pm:   u32, // M6 asymmetric edge-state accuracy (/1000)
	sym_osc_x10:   u32, // mean unwanted oscillations x10
	asym_osc_x10:  u32,
	sym_false_x10: u32, // false form + false diss x10
	asym_false_x10:u32,
}

Damage_Row :: struct {
	arm:         Arm_Id,
	pre_exact:   u8, // /4
	damaged_hits:u8, // /16 immediately after 25% knockout
	regen_exact: u8, // /4 after online sample-by-sample regeneration
	regen_hits:  u8, // /16
	regen_smps:  u32,
}

Pareto_Acct_Row :: struct {
	arm:             Arm_Id,
	cell_bits:       u32, // 0
	k_bits_pack:     u32, // 7 * 112 = 784
	mem_bits:        u32, // 1 * 112 = 112 (0 for M0, M8)
	stress_bits:     u32, // 4 * 112 = 448 (0 for M0, M1, M8)
	wave_bits:       u32, // 32 * 64 = 2048
	struct_bytes:    u32, // actual Odin struct allocation share (bytes)
	stat_n4_exact:   u8,
	h2_coop_hits:    u8,
	h4_da_x1000:     i32,
	mean_ops:        u64,
	mean_energy:     u64,
}

Sc4_Report :: struct {
	// G0: A003 baseline reproduction & conservation invariants
	g0_a003_n4_open:   u8,
	g0_a003_n4_sel:    u8,
	g0_a003_n8_sel:    u8,
	g0_a003_coop_sel:  u8,
	g0_all_clean:      bool,

	// G1: Reversible transition proof (0 -> formed -> dissolved -> reformed)
	g1_rev:            [4]Rev_Transition_Summary, // M3(irrev), M4(sym), M5(asym_destr), M6(retain_K)

	// G2: Stationary N=2,4,8,16 + Identical epithelium H1 across arms
	g2_n2:             [10]Pool_Stats, // M0..M9
	g2_n4:             [10]Pool_Stats, // M0..M9
	g2_n8_m0_m3_m6:    [4]Pool_Stats,  // M0, M3, M6, M8
	g2_n16_m0_m6:      [2]Pool_Stats,  // M0 vs M6
	g2_h1_ident_4:     [4]Pool_Stats,  // M0, M3, M6, M8 on OR x 4

	// G3: Competition <-> Cooperation transitions (H2 & H3)
	g3_cc:             [10]Comp_Coop_Row, // M0..M9

	// G4: Recurrent developmental environments (H4, H5, H7, H8)
	g4_rec:            [10]Recur_Row, // M0..M9

	// G5: Developmental Memory Crucible (256-seed confirmation across C0..C7 + M5/M4)
	g5_crucible:       [10]Crucible_Control_Row, // C0..C7 on M6 + M5_C1 + M4_C1

	// G6: Three-Clock Response Surface (tau_E in {4, 8, 16, 32, 64, 128, 256, 512, 1024})
	g6_clocks:         [9]Clock_Point,
	g6_three_clock_ratio_fast_wins: u8, // how many tau_E bins fast-M beats slow-M!

	// G7: Noise Stability & Hysteresis (0..40% + 4,096-seed high-confidence stress campaign!)
	g7_noise_sweep:    [6]Noise_Row,  // 256 seeds per noise level
	g7_stress_4096_20: Noise_Row,     // 4,096 seeds at 20% noise
	g7_stress_4096_30: Noise_Row,     // 4,096 seeds at 30% noise

	// G8: Damage & Regeneration H6 (N=4)
	g8_damage:         [5]Damage_Row, // M2, M3, M5, M6, M8

	// G9: Held-out histories & anatomies (H9: random sample streams x 256 seeds + held-out cycle x 64 + rotated cols)
	g9_held_m2_acc:    u32, // /400 stationary
	g9_held_m6_acc:    u32,
	g9_held_m8_acc:    u32,
	g9_held_cycle_m2:  u32, // /400 held-out A->B->A cycle
	g9_held_cycle_m6:  u32,
	g9_held_cycle_m8:  u32,
	g9_rotated_n2_m6:  u8,  // /2 rotated col-pair anatomy

	// G10: Complete resource accounting
	g10_pareto:        [10]Pareto_Acct_Row,

	predictions:       Prediction_Scoreboard,
	max_lerr:          i64,
	total_neg_clamps:  u32,
	total_stress_ovf:  u32, // MUST be 0 (verifying strict <= 15!)
	total_eval_scars:  u64, // MUST be 0!
	total_wave_leaks:  u64, // MUST be 0!
	total_ops:         u64,
	origin_root:       u64,
}

sc4_lcg :: #force_inline proc "contextless" (s: ^u32) -> u32 {
	s^ = s^ * 1664525 + 1013904223
	return s^
}

sc4_iabs32 :: #force_inline proc "contextless" (x: i32) -> u32 {
	return u32(-x if x < 0 else x)
}

sc4_iabs64 :: #force_inline proc "contextless" (x: i64) -> u64 {
	return u64(-x if x < 0 else x)
}

sc4_mix64 :: #force_inline proc "contextless" (h: ^u64, v: u64) {
	h^ ~= v
	h^ *= 0x100000001b3
}
