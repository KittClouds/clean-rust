package selective_membrane_a001

// ============================================================================
// SELECTIVE-MEMBRANE-A001 · Selective Permeability of Information &
// Acquired Modularity across Complementary AEROSMITH Islands
//
// Tests Luz's synthesis directly in bare-metal integer Odin:
//   - Epistemic Symbiosis (~_A \cap ~_B): solo A & solo B capped at 250 pm
//   - Real-but-Useless Decoy (P(D_{t+2} = D_t) = 1/3 vs 1/4, I(Y;D) = 0)
//   - Structure vs. Relevance vs. Economy (6 arms incl. Structure-Only Trap
//     and Acquired Selective Permeability Plastic Membrane)
//   - Access != Authority (Byzantine poisoning, channel-role swaps, gauntlet)
//   - B02 Shared-Blind-Spot Wall Control (~_A = ~_B) & R6_NULL anti-cheat
//
// Zero floats, zero `do`, zero `/` or `%` in src/*.odin, zero external imports,
// exact 0-drift conservation ledger on the 16x16 PHYSIS gel transport bridge.
//
// Authority: proposed · Qualification: HOLD · Review: ai_only_self_audit
// ============================================================================

SM_MAGIC       :: u32(0x534D_4131) // "SMA1"
SM_N           :: 16
SM_K_MIN       :: i16(2)
SM_K_MAX       :: i16(112)
SM_K_SHIFT     :: u32(9)
SM_TICKS       :: 256
SM_EVAL_START  :: 32 // score after initial warm-up / across full adaptive episodes
SM_CH_TX_COST  :: u32(8) // physical energy cost per open cross-island channel per tick!

Arm_Kind :: enum u8 {
	SOLO_ISLAND_B     = 0, // No cross-island comm (proves 250 pm solo ceiling)
	FLOOD_ALL_4CH     = 1, // Unrestricted flooding of all 4 channels (context dilution + 4x energy + poison!)
	STRUCT_ONLY_TRAP  = 2, // Naive Harmonia trap: opens gate to highest lag-2 structure (chases Luz decoy!)
	FIXED_CAP_CH0     = 3, // Static engineer-wired Dorsal CAP on ch[0]
	PROVENANCE_STATIC = 4, // Fixed Jester authority on ch[0] & ch[3] (no plastic discovery of ch[1]!)
	PLASTIC_MEMBRANE  = 5, // Acquired Selective Permeability: learns BOTH V(Z) relevance & authority A_k!
}

Regime_Kind :: enum u8 {
	R0_CLEAN           = 0, // ch0=xL, ch1=LuzDecoy(1/3), ch2=Noise, ch3=xL_redundant
	R1_DECOY_HEAVY     = 1, // ch0=xL, ch1=LuzDecoy1, ch2=LuzDecoy2, ch3=xL_redundant
	R2_BYZANTINE_CH0   = 2, // At t>=96, ch0 turns Byzantine liar (xL^3); ch3 stays honest!
	R3_CHANNEL_SWAP    = 3, // At t>=128, ch0 <-> ch1 swap! True signal moves to ch1, decoy to ch0!
	R4_GAUNTLET        = 4, // At t>=80 ch0 poisoned, at t>=160 ch3 <-> ch1 swap!
	R5_B02_BLIND_WALL  = 5, // Negative control: BOTH islands see xR, NEITHER sees xL (~_A = ~_B)!
	R6_NULL_CONTROL    = 6, // Negative control: uncorrelated random target Y_t!
}

// ---- Conserved 16x16 PHYSIS Gel Bridge ----
SM_Lattice :: struct {
	hx:             [SM_N][SM_N]i16,
	vy:             [SM_N][SM_N]i16,
	u:              [SM_N][SM_N]i32,
	u_next:         [SM_N][SM_N]i32,
	e_injected:     i64,
	e_damped:       i64,
	max_ledger_err: i64,
	neg_clamps:     u32,
}

// ---- Arena 1: Decoy Statistics & Conserved Gel Bridge Proofs ----
Arena1_Foundation_Report :: struct {
	decoy_lag2_match_pm:  u32, // empirical P(D_{t+2} == D_t) over 4096 ticks (~333 pm!)
	signal_lag2_match_pm: u32, // empirical P(xL_{t+2} == xL_t) over 4096 ticks (~250 pm!)
	decoy_y_acc_pm:       u32, // empirical accuracy predicting Y from D_t alone (~250 pm = 0 relevance!)
	solo_xl_y_acc_pm:     u32, // empirical accuracy predicting Y from xL alone (~250 pm!)
	solo_xr_y_acc_pm:     u32, // empirical accuracy predicting Y from xR alone (~250 pm!)
	joint_y_acc_pm:       u32, // exact joint accuracy predicting Y from (xL, xR) (1000 pm!)
	gel_1ch_rx:           i32,
	gel_1ch_energy:       i64,
	gel_4ch_energy:       i64,
	gel_max_ledger_err:   i64,
	ok:                   bool,
}

// ---- Per-(Arm, Regime) Evaluation Row ----
Arm_Regime_Row :: struct {
	arm:               Arm_Kind,
	regime:            Regime_Kind,
	acc_pm:            u32, // overall post-warmup accuracy (t=32..255)
	late_acc_pm:       u32, // final 64 ticks (t=192..255) showing post-adaptation convergence!
	mean_open_ch_x100: u32, // mean # open channels * 100 (e.g., 100 = 1.00 open channel!)
	decoy_leak_pm:     u32, // % of ticks where a decoy channel had gate OPEN!
	true_gate_pm:      u32, // % of ticks where at least one honest relevant channel had gate OPEN!
	total_energy:      u32, // total transmission + probe + compute energy over 256 ticks
	pareto_eff:        u32, // (acc_pm * 1000) / max(1, total_energy)
	veto_count:        u32, // Byzantine revocations triggered
	rewire_count:      u32, // Autonomous membrane gate switches
}

// ---- Per-Arm Summary Across R0..R4 (Plus B02 & Null Controls) ----
Arm_Summary :: struct {
	arm:                Arm_Kind,
	mean_real_acc_pm:   u32, // mean across R0..R4
	mean_late_acc_pm:   u32, // mean late accuracy across R0..R4
	mean_open_ch_x100:  u32,
	mean_decoy_leak_pm: u32,
	mean_energy:        u32,
	mean_pareto_eff:    u32,
	b02_wall_acc_pm:    u32, // MUST stay <= 330 pm!
	null_acc_pm:        u32, // MUST stay <= 330 pm!
}

// ---- Economy Sensitivity Sweep (Testing our Hypothesis to Luz!) ----
// Sweeps C_tx_cost = {0, 2, 4, 8, 16} on PLASTIC_MEMBRANE to verify whether
// zero transmission cost weakens decoy/redundancy pruning!
Econ_Row :: struct {
	tx_cost:           u32,
	r0_acc_pm:         u32,
	r0_open_ch_x100:   u32,
	r0_decoy_leak_pm:  u32,
	r3_late_acc_pm:    u32,
	r4_late_acc_pm:    u32,
}

Selective_Membrane_Report :: struct {
	magic:            u32,
	arena1:           Arena1_Foundation_Report,
	rows:             [42]Arm_Regime_Row, // 6 arms x 7 regimes
	summaries:        [6]Arm_Summary,
	econ_sweep:       [5]Econ_Row,
	// Headline scientific gates
	solo_capped_ok:   bool,
	struct_trapped:   bool, // ARM2 chases Luz decoy & fails!
	plastic_beats_all:bool, // ARM5 beats ARM0..ARM4 on mean_real_acc_pm AND adapts to R3/R4!
	b02_wall_holds:   bool, // ALL 6 arms pinned <= 330 pm on R5_B02_BLIND_WALL!
	null_all_ok:      bool, // ALL 6 arms pinned <= 330 pm on R6_NULL_CONTROL!
	total_ops:        u64,
	all_ok:           bool,
	origin_root:      u64,
}

// ---- Exact Integer Helpers (zero floats, zero `/`, zero `%`) ----

sm_div_u64 :: proc "contextless" (num, den: u64) -> u64 {
	if den == 0 || num == 0 { return 0 }
	q: u64 = 0
	r: u64 = 0
	for i := 63; i >= 0; i -= 1 {
		r = (r << 1) | ((num >> u32(i)) & 1)
		if r >= den {
			r -= den
			q |= (u64(1) << u32(i))
		}
	}
	return q
}

sm_permille :: proc "contextless" (num, den: u64) -> u32 {
	if den == 0 || num == 0 { return 0 }
	scaled := num * 1000
	if scaled >= den * 1000 { return 1000 }
	return u32(sm_div_u64(scaled, den))
}

sm_xorshift64 :: proc "contextless" (s: ^u64) -> u64 {
	x := s^
	if x == 0 { x = 0x9E37_79B9_7F4A_7C15 }
	x ~= (x << 13)
	x ~= (x >> 7)
	x ~= (x << 17)
	s^ = x
	return x
}

// Uniform choice in {0, 1, 2} excluding `prev` -> exact Luz 4-word Markov decoy!
// Uses rejection sampling on 2-bit PRNG (exact 1/3 probability, zero modulo bias!).
sm_next_luz_decoy :: proc "contextless" (prev: u8, rng: ^u64) -> u8 {
	for _ in 0 ..< 32 {
		v := u8(sm_xorshift64(rng) & 3)
		if v != (prev & 3) { return v }
	}
	return (prev + 1) & 3
}

sm_fnv_init :: #force_inline proc "contextless" () -> u64 { return 0xcbf2_9ce4_8422_2325 }
sm_fnv_u64  :: #force_inline proc "contextless" (h, v: u64) -> u64 { return (h ~ v) * 0x0000_0100_0000_01b3 }
