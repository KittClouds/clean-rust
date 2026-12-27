package stem_cell_a002

// ============================================================================
// STEM-CELL-A002 · Morphogenesis: Raw Inputs, Shared Material
//
// Investigates:
//   I.   Raw-input computational expressivity (M0..M7 substrate elimination)
//   II.  Shared-tissue multi-cell differentiation (N=1,2,4,8; H0..H7; Transplants)
//   III. Regulatory algebra (orbits O_T(f) across 7 operators)
//   IV.  Adversarial consolidation (6 strategies, P3) & Temporal memory (4 tasks, P4)
//   V.   Full 10-gate suite (SC2-G0..SC2-G9) + Pareto frontier resource accounting
//
// Zero TwinTsugi, zero floats, zero `do`, zero hardware `/` or `%` in src/*.odin.
// Zero hidden minterm decoding, zero task IDs, zero task-specific init,
// zero position-dependent inherited rules, zero unbilled persistent state.
// Authority: proposed · Qualification: HOLD · Review: ai_only_self_audit
// ============================================================================

import gmn "../../gmn-a001/src"

SC2_MAGIC        :: u32(0x5343_3230) // "SC20"
SC2_K_MIN        :: u32(4)
SC2_K_MAX        :: u32(112)
SC2_K_VIRGIN     :: u32(32)
SC2_MAX_BUDGETS  :: 9 // b = 0..8

// Canonical 2-input truth tables (x = (x1<<1)|x0 in 0..3)
TT2_FALSE        :: u8(0x0)
TT2_AND_NB       :: u8(0x2) // x0 & !x1
TT2_NA_AND_B     :: u8(0x4) // !x0 & x1
TT2_XOR          :: u8(0x6)
TT2_AND          :: u8(0x8)
TT2_XNOR         :: u8(0x9)
TT2_OR           :: u8(0xE)

// Canonical 3-input truth tables (x = (x2<<2)|(x1<<1)|x0 in 0..7)
TT3_PARITY       :: u8(0x96) // x0 ^ x1 ^ x2
TT3_NPARITY      :: u8(0x69) // ~(x0 ^ x1 ^ x2)
TT3_MAJORITY     :: u8(0xE8) // (x0+x1+x2) >= 2
TT3_MUX          :: u8(0xCA) // x2 ? x1 : x0

// Substrate Elimination Arms (Section I)
Raw_Arm :: enum u8 {
	M0_LINEAR_REF     = 0, // Exact Q16 linear diffusion, linear 15/16 damp (no floor, no unit flux trunc)
	M1_FLUX_QUANT     = 1, // Integer flux quantization ONLY (unit >>9), Q12 linear damp (no floor)
	M2_FLOOR_DAMP     = 2, // Q12 linear flux (no unit trunc), nonlinear unit floor damping ONLY
	M3_FROZEN_INT     = 3, // Both M1 + M2, frozen permeability (exact GRANULARIA/GMN integer operator)
	M4_LIVING_PHYSIS  = 4, // Living PHYSIS (ad >= 16 -> ke += 4, relax on (t&3)==0)
	M5_LIVING_TERO    = 5, // Living TERO (fm >= 2 -> ke += 4, relax on (t&3)==0)
	M6_LIVING_HYBRID  = 6, // Living HYBRID (ke < 24 -> PHYSIS, ke >= 24 -> TERO)
	M7_A001_MINTERM   = 7, // A001 pre-decoded minterm comparator (unmodified 16x16 GMN pool)
}

// 3x3 raw-port grid topology (9 nodes, 12 edges: 6 horiz + 6 vert)
@(rodata)
E3_U := [12]u8{0, 1, 3, 4, 6, 7, 0, 1, 2, 3, 4, 5}
@(rodata)
E3_V := [12]u8{1, 2, 4, 5, 7, 8, 3, 4, 5, 6, 7, 8}

// GRANULARIA-A001 frozen XOR witness on 3x3 (used for exact M0..M6 mechanistic ablation)
@(rodata)
K_WIT_XOR := [12]u32{19, 80, 18, 89, 69, 45, 19, 20, 10, 32, 35, 10}

// ============================================================================
// REPORT SUB-STRUCTS FOR SC2-G0 .. SC2-G9
// ============================================================================

Arm_Elim_Row :: struct {
	arm:             Raw_Arm,
	wit_z:           [4]i32, // z on K_WIT_XOR at A=68, t=32 (scaled Q0 integer for M3..M6; Q4 for M0..M2!)
	wit_gamma:       i32,    // superposition defect z[3] - z[2] - z[1] + z[0] (Q4 for M0..M2, Q0 for M3..M6)
	wit_xor_ok:      bool,
	k2_fixed_vocab:  u32,    // /16 across 2,048 matched random 3x3 configs at fixed tau = 1
	k2_enum_vocab:   u32,    // /16 across all integer thresholds
	k2_xor_fixed:    u32,    // count of configs expressing exact XOR at fixed tau = 1
	k2_xor_enum:     u32,    // count of configs expressing exact XOR at any threshold
	k2_xnor_enum:    u32,    // count of configs expressing exact XNOR at any threshold
	k2_mean_abs_gam: u32,    // mean |Gamma| (x16) across configs
	k3_enum_vocab:   u32,    // /256 across 2,048 matched 3-electrode configs
	k3_parity_cnt:   u32,
	k3_maj_cnt:      u32,
	k3_mux_cnt:      u32,
}

G2_Expr_Acq_Ret :: struct {
	// Expressivity control (explicitly labeled hillclimbing on 3x3 raw-port M3!)
	expr_m0_k2_b0:    u32, // /8 f(00)=0 functions expressible by M0 linear ref (XOR excluded -> 7/8!)
	expr_m3_k2_b0:    u32, // /8 f(00)=0 functions expressible by M3 frozen int (includes XOR -> 8/8!)
	expr_m3_k2_b1:    u32, // /16 all 2-in functions with 1-bit polarity regulator!
	expr_m3_k3_par:   bool,
	expr_m3_k3_maj:   bool,
	expr_m3_k3_mux:   bool,
	// Autonomous local acquisition from uniform virgin K=32 (NO global optimizer!)
	acq_hebb_k2_b0:   u32, // /8 f(00)=0 via error-signed local Hebbian flux
	acq_3fac_k2_b0:   u32, // /8 f(00)=0 via local 3-factor eligibility (zero global gradient!)
	acq_3fac_k2_b1:   u32, // /16 with 1-bit polarity regulator
	acq_3fac_xor_ok:  bool,
	acq_3fac_xor_stp: u32,
	acq_3fac_k3_par:  bool,
	acq_3fac_k3_maj:  bool,
	acq_3fac_k3_mux:  bool,
	// Retention of acquired M3 functions under living drift (8 queries) & quiet decay (16 ticks)
	ret_live_physis:  u32, // /acq_3fac_k2_b0
	ret_live_hybrid:  u32, // /acq_3fac_k2_b0
	ret_quiet_16:     u32, // /acq_3fac_k2_b0
}

Habitat_Result :: struct {
	n_cells:         u8,
	cell_bits:       u8,
	n_inputs:        u8, // 4 (2-in) or 8 (3-in)
	all_exact:       bool,
	exact_cells:     u8,
	distinct_exact:  u8, // number of DISTINCT functions simultaneously expressed at 100% accuracy!
	cell_hits:       [8]u8,
	rounds_used:     u32,
	shared_edges:    u32, // count of edges shared between >= 2 cells' local neighborhoods
}

Transplant_Matrix :: struct {
	baseline_c0:     u8, // /4
	baseline_c1:     u8, // /4
	swap_state_c0_f0:u8, // after swapping individual states m0 <-> m1 (keeping positions)
	swap_state_c1_f1:u8,
	swap_state_c0_f1:u8, // did C0 switch to f1 after state swap?
	swap_pos_c0_f1:  u8, // after swapping positions pos0 <-> pos1 (keeping states): does C0 now compute f1?
	swap_pos_c1_f0:  u8,
	reset_k_c0_f0:   u8, // after resetting K -> uniform 32 (proves location alone != specialization!)
	reset_k_c1_f1:   u8,
	transp_k_c0_f0:  u8, // brand-new virgin cells on transplanted sculpted K!
	transp_k_c1_f1:  u8,
	mirror_k_c0_f1:  u8, // left-right mirror of sculpted K (cells stay put!): does C0 now compute f1?
	mirror_k_c1_f0:  u8,
}

Reg_Op_Stats :: struct {
	name_id:         u8, // 0=POL, 1=PERM, 2=INHIB, 3=THR, 4=TGATE, 5=POLxPERM, 6=BANK
	bits_used:       u8,
	k2_mean_orb_x10: u32, // mean |O_T(f)| x 10 across all 16 2-in functions
	k2_max_orb:      u32,
	k3_mean_orb_x10: u32, // mean |O_T(f)| x 10 across all 256 3-in functions
	k3_max_orb:      u32,
	invertible:      bool,
	interference:    u32, // 0 = zero substrate corruption on switch
	select_ops:      u32, // local ops to select transform
}

Cons_Strategy_Row :: struct {
	strat_id:        u8, // 0=NO_LOCK, 1=FIRST_CONFIRM(S=1), 2=SAT_S3, 3=SAT_S7, 4=REV_CONF, 5=COVERAGE_8B, 6=MAT_HYBRID
	lock_bits:       u8,
	irreversible:    bool,
	normal_acc8:     u8, // benign 2-pass order
	adv_rep_acc8:    u8, // adversarial (S+1) repeats before delayed rare input (P3 test!)
	delayed_rare_8:  u8, // delayed rare input on last tick
	noise_acc8:      u8, // post-training 2-bit noisy teacher flips
	regime_flip_8:   u8, // genuine switch PARITY -> ~PARITY (2 passes)
	p3_broken:       bool, // true iff adv_rep_acc8 < 8!
}

Temporal_Result :: struct {
	n_steps:         u8, // 15
	delay_b0_pers:   u8, // persistent wave b=0
	delay_b0_flush:  u8, // flushed wave b=0
	coinc_b0_pers:   u8,
	coinc_b0_flush:  u8,
	coinc_hit_pers:  u8, // true positives on (1,1) out of 4
	coinc_hit_flush: u8, // MUST drop to 0 when flushed!
	seq10_b0_pers:   u8,
	seq10_b0_flush:  u8,
	seq10_hit_pers:  u8, // true positives on (1,0) out of 4
	seq10_hit_flush: u8,
	rpar_b0_pers:    u8, // honest fading-memory failure for b=0 on infinite-horizon running parity!
	rpar_b1_cell:    u8, // b=1 individual cell -> 15/15 (100%)!
}

Pareto_Point :: struct {
	arch_id:         u8, // 0=ISO_B0, 1=ISO_B1, 2=ISO_B4, 3=ISO_B8, 4=M3_RAW_B0, 5=M3_RAW_B1, 6=SHARED_7x7_B0, 7=SHARED_7x7_B1, 8=M7_A001_B0
	cell_bits:       u32,
	perm_bits_pack:  u32, // packed 7-bit persistent permeability bits
	perm_bits_raw:   u32, // raw u32 storage bits
	vol_wave_bits:   u32, // volatile u[] bits
	prog_bytes_est:  u32, // inherited local rule footprint (bytes)
	k2_diversity:    u32, // /16
	concurrent_cap:  u32, // max distinct concurrent functions in 1 tissue
	train_ops:       u64,
	eval_ops:        u64,
	comm_energy:     u64,
	teacher_bits:    u32,
	acq_latency:     u32,
}

Sc2_Report :: struct {
	// SC2-G0 · A001 controls reproduced
	g0_ep1_hist:     [5]u32,
	g0_ep2_hist:     [5]u32,
	g0_ep4_hist:     [5]u32,
	g0_two_bit_ok:   u32,
	g0_m7_k2_cnt:    u32, // 16/16
	g0_m7_par_acc8:  u8,  // 8/8
	g0_exact_ok:     bool,

	// SC2-G1 · Raw-port elimination sweep (M0..M6 + M7 comparator)
	g1_arms:         [7]Arm_Elim_Row, // M0..M6

	// SC2-G2 · Expressivity vs Autonomous Acquisition vs Retention
	g2:              G2_Expr_Acq_Ret,

	// SC2-G3 · Shared-tissue differentiation across N=1,2,4,8 and H0..H7
	g3_n1_single:    Habitat_Result, // N=1 single cell in 7x7 continuous pool (XOR)
	g3_h0_sym:       Habitat_Result, // H0: N=2 identical tasks (OR, OR), symmetric locations
	g3_h1_or_and:    Habitat_Result, // H1: N=2 b=0 (OR, AND) -> P2 primary witness!
	g3_h2_xor_xnor_b0: Habitat_Result, // H2: N=2 b=0 no tonic bias (honest XNOR f(00)=1 boundary!)
	g3_h2_xor_xnor_b1: Habitat_Result, // H2: N=2 b=1 REG_1B_POL on shared XOR tissue (spontaneous m0=0, m1=1!)
	g3_h3_par_maj:   Habitat_Result, // H3: N=2 b=0 3-electrode (PARITY, MAJORITY)!
	g3_h4_mux_par:   Habitat_Result, // H4: N=2 b=0 3-electrode (MUX, PARITY)!
	g3_h5_four_b0:   Habitat_Result, // H5: N=4 b=0 (OR, AND, XOR, x0&!x1) in ONE continuous 7x7 pool!
	g3_h5_eight_b0:  Habitat_Result, // N=8 population in ONE 7x7 pool (capacity/crowding stress test!)

	// SC2-G4 · Critical Transplantation & Causal Localization
	g4_mat_h1_b0:    Transplant_Matrix, // b=0 H1 (OR, AND): follows MATERIAL!
	g4_ind_h2_b1:    Transplant_Matrix, // b=1 H2 (XOR, XNOR): follows INDIVIDUAL x MATERIAL!

	// SC2-G5 · Regulatory Algebra (7 operators)
	g5_ops:          [7]Reg_Op_Stats,

	// SC2-G6 · Adversarial Consolidation (7 rows covering all 6 mechanisms + S=3/S=7)
	g6_cons:         [7]Cons_Strategy_Row,

	// SC2-G7 · Temporal Memory Attribution
	g7_temp:         Temporal_Result,

	// SC2-G8 · Retention, Reversal (H6), Disturbance (H7) & Interference
	g8_h6_rev_c0:    u8, // /4 after niche reversal (C0: OR->AND, C1: AND->OR)
	g8_h6_rev_c1:    u8, // /4
	g8_h6_rev_rounds:u32,
	g8_h7_live_c0:   u8, // /4 after 8 unlabelled living PHYSIS queries (H7 disturbance)
	g8_h7_live_c1:   u8, // /4
	g8_h7_pert_ok:   u32, // /24 single-edge +-2 perturbations preserving BOTH H1 cells simultaneously!

	// SC2-G9 · Pareto Frontier & Global Conservation/Hygiene
	g9_pareto:       [9]Pareto_Point,

	// Locked Predictions P1..P4 Scoreboard
	p1_confirmed:    bool,
	p2_confirmed:    bool,
	p3_confirmed:    bool,
	p4_confirmed:    bool,

	max_lerr:        i64,
	total_neg_clamps:u32,
	total_eval_scars:u64,
	total_wave_leaks:u64,
	total_ops:       u64,
	origin_root:     u64,
}

// ============================================================================
// SHARED INTEGER HELPERS (ZERO FLOATS, ZERO `/` OR `%`)
// ============================================================================

sc2_lcg :: #force_inline proc "contextless" (s: ^u32) -> u32 {
	s^ = s^ * 1664525 + 1013904223
	return s^
}

sc2_iabs32 :: #force_inline proc "contextless" (x: i32) -> u32 {
	return u32(-x if x < 0 else x)
}

sc2_iabs64 :: #force_inline proc "contextless" (x: i64) -> u64 {
	return u64(-x if x < 0 else x)
}

sc2_mix64 :: #force_inline proc "contextless" (h: ^u64, v: u64) {
	h^ ~= v
	h^ *= 0x100000001b3
}

sc2_pop16 :: #force_inline proc "contextless" (m: u32) -> u32 {
	c: u32 = 0
	for i := u32(0); i < 16; i += 1 {
		if (m & (1 << i)) != 0 { c += 1 }
	}
	return c
}

sc2_pop256 :: proc "contextless" (seen: ^[256]bool) -> u32 {
	c: u32 = 0
	for i := 0; i < 256; i += 1 {
		if seen[i] { c += 1 }
	}
	return c
}

// Unmodified GMN helper check (keeps gmn import clean in sc2_types.odin)
sc2_gmn_lerr :: #force_inline proc "contextless" (p: ^gmn.Gmn_Pool) -> i64 {
	return gmn.gmn_lerr(&p.ledger)
}
