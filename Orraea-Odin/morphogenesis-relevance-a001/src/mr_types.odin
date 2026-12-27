package morphogenesis_relevance_a001

// ============================================================================
// MORPHOGENESIS-RELEVANCE-A001 · Closing All 6 Lacey Red-Marker Gaps +
// Both Killer Counterexamples (Satisficing Trap & Developmental Foreclosure)
//
// Implements Lacey's 6-step Morphogenesis of Relevance cycle natively:
//   1. Detect representational inadequacy (residual risk R_res > tau, even
//      when a mediocre marginal channel already passes V(Z) > C_tx!)
//   2. Invent candidate expressions from an elementary 5-operator integer
//      grammar {ID, XOR, ADD_MOD4, SUB_MOD4, BIT_SPLICE} over 5 signals
//   3. Verify relevance on fresh held-out ticks (governed imagination)
//   4. Crystallize into a strictly fixed 2-slot (64 B) shared Anatomy Pool
//      (real physical EXUVIA byte-slot reclamation!)
//   5. Physically transmit EVERY symbol across a LIVE in-loop 16x16 conserved
//      Biphasic Vascular Gel (0-drift ledger, K=2 clad / Soft Gel / Hardened
//      Vein — ZERO feature-flag transport shortcuts!)
//   6. Regress unused gel veins back to K=2 & molt dormant slots WITHOUT
//      developmental foreclosure (re-awakens after a B02 blind phase!)
//
// Also explicitly separates Supervised-Feedback Authority (>50% traitors)
// from Unsupervised Cross-Witness Consensus (honest 50% impossibility cliff).
//
// Zero floats, zero `do`, zero `/` or `%`, zero external imports.
// Authority: proposed · Qualification: HOLD · Review: ai_only_self_audit
// ============================================================================

MR_MAGIC          :: u32(0x4D52_4131) // "MRA1"
MR_N              :: 16
MR_K_CLAD         :: i16(2)
MR_K_SOFT         :: i16(64)
MR_K_VEIN         :: i16(112) // 4*112/512 = 7/8 < 1 exact CFL monotonicity!
MR_K_SHIFT        :: u32(9)
MR_N_SIGNALS      :: 5        // Signals 0..4 (matching Lacey's 5-signal diagram!)
MR_MAX_POOL_SLOTS :: 2        // Strictly fixed 2-slot physical Anatomy Pool (64 B)!

// 5 signal rows on the live 16x16 Biphasic Gel (sep=3, K=2 cladding between lanes!)
SIGNAL_ROWS := [MR_N_SIGNALS]int{2, 5, 8, 11, 14}

// Elementary integer expression grammar (NOT hardcoded XOR-only!)
Expr_Op :: enum u8 {
	OP_NONE   = 0,
	OP_ID     = 1, // ch[a]
	OP_XOR    = 2, // (ch[a] ^ ch[b]) & 3
	OP_ADD    = 3, // (ch[a] + ch[b]) & 3
	OP_SUB    = 4, // (ch[a] - ch[b]) & 3
	OP_SPLICE = 5, // (ch[a] & 1) | (ch[b] & 2)
}

Expr_Spec :: struct {
	op: Expr_Op,
	a:  u8,
	b:  u8,
}

// Physical 32-byte Anatomy Slot in the strictly fixed 2-slot EXUVIA pool (total = 64 B!)
Faculty_Slot :: struct {
	lut:           [16]u8, // 16 B causal predictor mapping (x_R, expr_val) -> y
	seen_mask:     u16,    // 2 B bitmask of populated LUT entries
	win_bits:      u16,    // 2 B 16-tick sliding held-out accuracy window
	expr:          Expr_Spec, // 3 B discovered expression
	active:        u8,     // 1 B (0=dormant/free, 1=crystallized active)
	reclaim_count: u16,    // 2 B how many times THIS exact physical slot was reclaimed via EXUVIA!
	_pad:          [6]u8,  // exact 32 B slot!
}

// Live 16x16 Conserved Biphasic Gel Lattice (runs IN-LOOP every tick!)
MR_Gel :: struct {
	hx:             [MR_N][MR_N]i16,
	vy:             [MR_N][MR_N]i16,
	u:              [MR_N][MR_N]i32,
	u_next:         [MR_N][MR_N]i32,
	lane_k:         [MR_N_SIGNALS]i16, // current physical permeability per signal lane
	e_injected:     i64,
	e_damped:       i64,
	e_absorbed:     i64,
	max_ledger_err: i64,
	neg_clamps:     u32,
	scars:          u32,
	vein_grows:     u32,
	vein_regresses: u32,
}

Competitor_Kind :: enum u8 {
	A001_BASELINE   = 0, // Reproduces A001's 2 limits: best_k<0 only, XOR-only, molt_count==0 foreclosure!
	UNGOV_DREAMER   = 1, // Full grammar but commits immediately WITHOUT held-out verification!
	MORPH_V2        = 2, // Full 6-step Morphogenesis of Relevance over live gel + 2-slot EXUVIA pool!
}

Regime_Kind :: enum u8 {
	R0_CLEAN_SPLICE     = 0, // Non-XOR OP_SPLICE(ch1, ch3) + Luz 1/3 decoy on ch0
	R1_SATISFICE_TRAP   = 1, // LACEY COUNTEREXAMPLE A: ch0 mediocre 650 pm + hidden OP_ADD(ch1,ch2)=1000 pm!
	R2_AWAKEN_AFTER_B02 = 2, // LACEY COUNTEREXAMPLE B: t=0..111 true B02 wall -> molt -> t=112 OP_SPLICE(2,3) awakens!
	R3_3PHASE_METAMORPH = 3, // 3 sequential non-XOR/XOR laws inside a FIXED 2-slot (64 B) EXUVIA pool!
	R4_BYZ_POISON_SWAP  = 4, // OP_XOR(0,1) poisoned on ch0 at t=112 while OP_SUB(2,4) stays clean!
	R5_B02_PERMANENT    = 5, // Negative control #1: permanent B02 shared blind spot (~_A = ~_B)
	R6_NULL_CONTROL     = 6, // Negative control #2: uncorrelated random target
}

// ---- Arena 1: Live In-Loop Gel Codec & Grammar Proof ----
Arena1_Gel_Codec_Report :: struct {
	clad_rx:             i32, // MUST be 0 when lane is K=2 cladding!
	vein_rx_levels:      [4]i32, // exact arrived amplitudes for v=0,1,2,3 over live 3-hop K=112 vein
	vein_xtalk_max:      i32, // MUST be 0 on adjacent row!
	vein_codec_exact_ok: bool, // 4/4 symbols decode 100% accurately from live arrived wave amplitude!
	vein_scars:          u32, // MUST be 0 (stealth <= 240 < 256!)
	gel_max_ledger_err:  i64, // MUST be 0!
	gel_neg_clamps:      u32, // MUST be 0!
	slot_struct_bytes:   u32, // exact 32 B -> 2-slot pool = 64 B!
	n_grammar_cands:     u32, // total elementary grammar expressions searched (5 ID + 40 binary = 45)
	ok:                  bool,
}

// ---- Arena 2: 3 Competitors x 7 Regimes (21 Rows, ALL running live 16x16 Gel!) ----
Morph_Row :: struct {
	comp:              Competitor_Kind,
	regime:            Regime_Kind,
	acc_pm:            u32,
	late_acc_pm:       u32, // final 64 ticks (post-adaptation convergence!)
	mean_veins_x100:   u32, // mean # active hardened/soft gel lanes * 100
	gel_energy_tot:    i64, // ACTUAL physical wave energy injected into the live 16x16 gel!
	gel_max_err:       i64, // MUST be 0 on EVERY SINGLE ROW!
	gel_scars:         u32,
	vein_grows:        u32,
	vein_regresses:    u32,
	pool_reclaims:     u32, // physical EXUVIA byte-slot reallocations inside the fixed 64 B pool!
	dream_rejects:     u32, // candidate dreams rejected by held-out verification!
	final_op:          Expr_Op,
	final_a:           u8,
	final_b:           u8,
}

Comp_Summary :: struct {
	comp:              Competitor_Kind,
	mean_real_acc_pm:  u32, // mean across R0..R4
	mean_late_acc_pm:  u32,
	r1_satisfice_late: u32, // Counterexample A score!
	r2_awaken_late:    u32, // Counterexample B score!
	r3_metamorph_late: u32, // 3-Phase 2-slot EXUVIA score!
	b02_perm_acc_pm:   u32,
	b02_final_veins:   u32, // # active non-clad lanes at end of B02 wall (MUST be 0 for MORPH_V2!)
	null_acc_pm:       u32,
	max_gel_err:       i64,
}

Arena2_Morph_Report :: struct {
	rows:                   [21]Morph_Row, // 3 x 7
	summaries:              [3]Comp_Summary,
	beats_satisfice_trap:   bool, // MORPH_V2 >= 950 vs A001 <= 720 on R1!
	beats_foreclosure_trap: bool, // MORPH_V2 >= 950 vs A001 <= 330 on R2!
	proves_real_exuvia:     bool, // MORPH_V2 hits >= 950 on R3 with pool_reclaims >= 1 in 2-slot pool!
	governed_beats_ungov:   bool, // MORPH_V2 beats UNGOV_DREAMER cleanly!
	all_gel_err_zero:       bool,
	b02_and_null_ok:        bool,
	ok:                     bool,
}

// ---- Arena 3: Honest Separation — Supervised Feedback vs. Unsupervised Consensus ----
Auth_Boundary_Row :: struct {
	fault_pct:          u32, // 0, 20, 40, 60, 70
	supervised_acc_pm:  u32, // With trusted causal target feedback (survives 70%!)
	unsupervised_acc_pm:u32, // Pure cross-witness majority, ZERO target feedback (shatters past 50%!)
}

Arena3_Authority_Report :: struct {
	rows:                   [5]Auth_Boundary_Row,
	sup_survives_70:        bool,
	unsup_survives_40:      bool,
	unsup_shatters_past_50: bool, // HONEST 50% IMPOSSIBILITY WALL!
	ok:                     bool,
}

Morphogenesis_Full_Report :: struct {
	magic:       u32,
	arena1:      Arena1_Gel_Codec_Report,
	arena2:      Arena2_Morph_Report,
	arena3:      Arena3_Authority_Report,
	total_ops:   u64,
	all_ok:      bool,
	origin_root: u64,
}

// ---- Exact Integer Helpers (zero floats, zero `/`, zero `%`) ----

mr_div_u64 :: proc "contextless" (num, den: u64) -> u64 {
	if den == 0 || num == 0 { return 0 }
	q: u64 = 0; r: u64 = 0
	for i := 63; i >= 0; i -= 1 {
		r = (r << 1) | ((num >> u32(i)) & 1)
		if r >= den { r -= den; q |= (u64(1) << u32(i)) }
	}
	return q
}

mr_permille :: proc "contextless" (num, den: u64) -> u32 {
	if den == 0 || num == 0 { return 0 }
	scaled := num * 1000
	if scaled >= den * 1000 { return 1000 }
	return u32(mr_div_u64(scaled, den))
}

mr_xorshift64 :: proc "contextless" (s: ^u64) -> u64 {
	x := s^
	if x == 0 { x = 0x9E37_79B9_7F4A_7C15 }
	x ~= (x << 13); x ~= (x >> 7); x ~= (x << 17)
	s^ = x
	return x
}

mr_next_luz_decoy :: proc "contextless" (prev: u8, rng: ^u64) -> u8 {
	for _ in 0 ..< 32 {
		v := u8(mr_xorshift64(rng) & 3)
		if v != (prev & 3) { return v }
	}
	return (prev + 1) & 3
}

mr_popcnt16 :: proc "contextless" (x: u16) -> u32 {
	c: u32 = 0
	for i in u32(0) ..< 16 {
		if (x & (u16(1) << i)) != 0 { c += 1 }
	}
	return c
}

mr_fnv_init :: #force_inline proc "contextless" () -> u64 { return 0xcbf2_9ce4_8422_2325 }
mr_fnv_u64  :: #force_inline proc "contextless" (h, v: u64) -> u64 { return (h ~ v) * 0x0000_0100_0000_01b3 }
