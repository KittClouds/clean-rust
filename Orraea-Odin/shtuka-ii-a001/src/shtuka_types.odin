package shtuka_ii

import pal "../../palindromia/src"

// ============================================================================
// ABSOLUTE SHTUKA II · Stages S02–S05 (Pure Integer, Zero Float, Zero `do`)
//   S02: Enablement Observatory (exhaustive 4-bit Boolean universe + Normalizer
//        3-regime audit + observational quotient under restricted channels)
//   S03: Developmental Discovery (autonomous composition & order discovery under
//        charged C_lifecycle, with zero-standalone-utility constituents!)
//   S04: Reflection (SOLE-REPRESENTATION Palindromia LIN2X2 fossils — ZERO
//        plaintext shadow copy in RAM — + obsolete-fossil trap!)
//   S05: Collective Sufficiency (complete 2^3 = 8-arm vascular bus factorial
//        over {Vein, Chiralia, Elitzur} across 4 sieges incl. CRATER+BOMB!)
// ============================================================================

N_PRIMS :: 8
N_STATES :: 16 // exact 4-bit Boolean universe Fin 16

Prim_Op :: enum u8 {
	ID         = 0, // identity
	SWAP_PAIRS = 1, // swap (0,1) & (2,3) — permutation (order 2)
	REV4       = 2, // reverse bits 0..3 — permutation (order 2)
	ROTL1      = 3, // cyclic rotate left by 1 — permutation (order 4)
	LEAK_INV   = 4, // un-leak (prefix XOR) — local linear
	RUN_INV    = 5, // un-running (x ^ (x << 1)) — local linear
	QUAD_INV   = 6, // acyclic triangular nonlinear peel (i>=2: y[i] ^= y[i-1]&y[i-2]) — exact 16/16 bijection!
	MASK_A     = 7, // x ^ 0b1010 — checkerboard local mask
}

// Executable expression in <L> of depth 0..3: applies ops[0], then ops[1], then ops[2].
Expr3 :: struct {
	len: u8,
	ops: [3]Prim_Op,
}

// Exact 64-bit functional fingerprint of any map Fin 16 -> Fin 16 (4 bits * 16 states = 64 bits!).
Map16 :: distinct u64

// ---- S02 Report ----
Normalizer_Regime :: enum u8 {
	IDENTICAL       = 0, // H_DP == H_PD (order unidentifiable)
	PARTIAL_OVERLAP = 1, // 0 < |H_DP \cap H_PD| < |H_DP|
	DISJOINT        = 2, // H_DP \cap H_PD == empty
}

S02_Normalizer_Row :: struct {
	perm_id:          u8,
	family_id:        u8, // 0=local{LEAK,RUN,QUAD,MASK}, 1=full_S4_closed{ID,SWAP,REV,ROT}, 2=global_const{ID,NOT}
	h_dp_size:        int,
	h_pd_size:        int,
	overlap_full:     int,
	regime_full:      Normalizer_Regime,
	overlap_restr8:   int, // restricted channel: only 8 even inputs observable!
	regime_restr8:    Normalizer_Regime,
	overlap_hw_only:  int, // restricted channel: only Hamming weight observable!
	regime_hw_only:   Normalizer_Regime,
}

S02_Observatory_Report :: struct {
	d1_raw:                int,
	d1_canon:              int,
	d2_raw:                int,
	d2_canon:              int,
	d3_raw:                int,
	d3_canon:              int,
	// Exhaustive enablement counts over all 64 depth-2 targets (tau = 16/16 exact):
	total_d2_targets:      int,
	zero_standalone_enab:  int, // Q(id)<16, Q(P)<16, Q(F)<16, Q(F o P)==16
	order_dep_enab:        int, // above AND Q(P o F)<16 (strict noncommuting enablement!)
	// Also at softer threshold tau = 12/16 (75%):
	zero_stand_tau12:      int,
	order_dep_tau12:       int,
	norm_rows:             [9]S02_Normalizer_Row,
}

// ---- S03 Report ----
Learner_Kind :: enum u8 {
	GREEDY_ACC        = 0, // extends only depth-1 ops that improve accuracy over id
	BRUTE_ENUM        = 1, // exhaustive raw search over all depth-1..2 (or 3)
	DIOSCURI_ENUM     = 2, // exact canonical-partition compressed search
	ENABLEMENT_SEEKER = 3, // blind Hamming-accessibility scoring + order-aware expansion
}

S03_Trial_Row :: struct {
	world_idx:       int,
	is_enablement:   bool, // true when neither constituent hits tau alone!
	is_order_dep:    bool, // true when F o P != P o F
	learner:         Learner_Kind,
	holdout_right:   int,  // out of 8 held-out test inputs (strictly disjoint from 8 train inputs!)
	solved:          bool, // holdout_right == 8 (exact competence!)
	c_lifecycle:     int,  // exact charged cost: train evals + verify evals + expr length rent
	found_len:       int,
}

// ---- S04 Report: SOLE-REPRESENTATION Palindromia LIN2X2 Fossil (ZERO shadow copy!) ----
// Holds ONLY evolved 256-bit Palindromia planes + horizon. NO plaintext Expr3 anywhere!
Sole_Pal_Fossil :: struct {
	valid:   bool,
	horizon: u32,
	evolved: pal.Planes, // 32 B ONLY — plaintext destroyed after evolve_lin2x2!
}

S04_Policy :: enum u8 {
	REACQUIRE_ALWAYS = 0, // always pays full search from scratch
	NAIVE_REUSE      = 1, // reuses archived fossil on 2-input match (falls into obsolete trap!)
	SOLE_PAL_REFLECT = 2, // rewinds sole LIN2X2 planes, verifies full train set, rejects trap, recalls A cheaply!
}

S04_Row :: struct {
	trial_idx:      int,
	policy:         S04_Policy,
	phase_a1_ok:    bool,
	phase_b_ok:     bool,
	phase_c_trap_ok: bool, // MUST reject obsolete A fossil and solve deceptive C!
	phase_a2_ok:    bool, // genuine return to A
	total_cost:     int,  // total charged C_lifecycle across all 4 phases
	a2_cost:        int,  // charged cost specifically on A_RETURN
	rewinds_paid:   int,
	trap_rejected:  bool,
	pal_bit_errors: int,  // exact integrity check via embedded CRC inside sole planes (0 errors!)
}

// ---- S05 Report: Complete 2^3 = 8-Arm Vascular Bus Factorial ----
Bus_Siege4 :: enum u8 {
	CALM_BUS        = 0,
	CRATER_SIEGE    = 1, // dead crater severs middle straight-line lanes
	BOMB_BYZANTINE  = 2, // 2/5 lanes are hair-trigger bombs
	CRATER_AND_BOMB = 3, // SIMULTANEOUS crater + hair-trigger bombs!
}

S05_Bus_Row :: struct {
	tile_idx:        int,
	siege:           Bus_Siege4,
	mask_vce:        u8,   // bit 0 = Vein, bit 1 = Chiralia, bit 2 = Elitzur (0..7)
	delivered:       int,
	bombs_detonated: int,
	bombs_ifm:       int,
	backscattered:   int,  // MUST BE 0!
	e_injected:      i64,
	e_damped:        i64,
	gel_ledger_err:  i64,  // MUST BE 0!
	elz_prob_ppm:    u32,  // MUST BE 1,000,000!
	council_right:   int,  // out of 1,024
}
