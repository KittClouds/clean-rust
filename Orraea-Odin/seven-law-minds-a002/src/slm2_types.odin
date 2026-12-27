package seven_law_minds_a002

// ============================================================================
// SEVEN-LAW-MINDS-A002 · Single-World Autonomous Scientific Organism
//
// Directly addresses Red 1's audit of a001 ("repertoire of faculties, not yet
// one continuously operating autonomous organism"). Preserves a001 untouched.
//
// ONE Hidden World W(x0, x1, ctx) across three regimes (A1 -> B -> A2) flows
// end-to-end through all 7 live unmodified donors with ZERO side-experiments
// and ZERO hand-coded downstream equations:
//   1. FORAGE-LAW       (`forage_law/v02/src`)         — only sensor interface to W
//   2. ACT-LAW          (`act_law-a004/src`)           — ingests ONLY Forage's trace
//   3. GLASSWING        (`glasswing-phoenix-a001/src`) — learns W's binary parity stream
//   4. MIMESIS          (`mimesis/src`)                — pokes live GW & ACT blind
//   5. CBWA-V2          (`cbwa-v2/src`)                — checks LIVE Mimesis GF(2) terms
//   6. QUANTUM MIND EYE (`eye_10_quantum_mind` + `quantum_mind_ocellus`)
//                                                      — reads serialized live Mimesis
//                                                        GF(2) equations from handoff!
//   7. CREDIT-LAW       (`credit_law/src`)             — Shapley on live organs on W +
//                                                        repairs ACT's OWN discovered graph!
//
// Zero floats, zero `do`, zero `/` or `%` in src/*.odin.
// Authority: proposed · Qualification: HOLD · Review: ai_only_self_audit
// ============================================================================

SLM2_MAGIC :: u32(0x374C_4D32) // "7LM2"
SLM2_POOL_N :: 64
SLM2_TEST_N :: 64

slm2_permille :: proc "contextless" (num, den: u64) -> u32 {
	if den == 0 || num == 0 { return 0 }
	scaled := num * 1000
	if scaled >= den * 1000 { return 1000 }
	lo: u64 = 0
	hi: u64 = 1000
	for lo < hi {
		mid := (lo + hi + 1) >> 1
		if mid * den <= scaled { lo = mid } else { hi = mid - 1 }
	}
	return u32(lo)
}

slm2_abs_i32 :: #force_inline proc "contextless" (v: i32) -> i32 {
	return -v if v < 0 else v
}

slm2_fnv_init :: #force_inline proc "contextless" () -> u64 { return 0xcbf2_9ce4_8422_2325 }
slm2_fnv_u64  :: #force_inline proc "contextless" (h, v: u64) -> u64 { return (h ~ v) * 0x0000_0100_0000_01b3 }

SLM2_Rng :: struct { s: u64 }

slm2_rng_seed :: #force_inline proc "contextless" (seed: u64) -> SLM2_Rng {
	x := seed + 0x9e37_79b9_7f4a_7c15
	x = (x ~ (x >> 30)) * 0xbf58_476d_1ce4_e5b9
	x = (x ~ (x >> 27)) * 0x94d0_49bb_1331_11eb
	x = x ~ (x >> 31)
	if x == 0 { x = 1 }
	return SLM2_Rng{s = x}
}

slm2_rng_next :: #force_inline proc "contextless" (r: ^SLM2_Rng) -> u64 {
	r.s += 0x9e37_79b9_7f4a_7c15
	z := r.s
	z = (z ~ (z >> 30)) * 0xbf58_476d_1ce4_e5b9
	z = (z ~ (z >> 27)) * 0x94d0_49bb_1331_11eb
	return z ~ (z >> 31)
}

Organism_Config :: struct {
	name:                string,
	use_forage_quar:     bool, // toggle FORAGE-LAW lying-pin quarantine
	use_act_shelter:     bool, // toggle ACT-LAW shelter retention across A1 -> B -> A2
	use_gw_vault:        bool, // toggle GLASSWING Ash-to-Phoenix Vault across A1 -> B -> A2
	use_mimesis_distill: bool, // toggle MIMESIS blind extraction of GW/ACT & GF(2) handoff
	use_credit_repair:   bool, // toggle CREDIT-LAW compound repair of ACT's OWN discovered graph
	use_cbwa_bind:       bool, // toggle CBWA-V2 shared-origin deduplication across sensors
}

// Live GF(2) linear parity equations extracted directly from MIMESIS's learned masks!
// Passed BOTH to CBWA-V2 in-process AND serialized to companion Quantum Mind Eye!
Gf2_Handoff :: struct {
	n_vars:         u8,
	n_eq_a:         u8,
	rows_a:         [8]u64,
	rhs_a:          [8]u8,
	n_eq_b:         u8,
	rows_b:         [8]u64,
	rhs_b:          [8]u8,
	// Mixed system: first 2 equations from live mask_A (history 1) + 3rd equation from live mask_B (history 2)!
	n_eq_mix:       u8,
	rows_mix:       [8]u64,
	rhs_mix:        [8]u8,
	hist_mix:       [8]u32,
	extracted_ok:   bool,
}

Organism_Report :: struct {
	name:                   string,
	// Stage 1: FORAGE-LAW (only sensor interface to World W)
	forage_a1_status:       u8,
	forage_a1_winner:       i64,
	forage_a1_spent:        i64,
	forage_a1_cost:         i64,
	forage_a1_quar:         u8,
	forage_a1_trace_obs:    u32, // actual observations passed to ACT-LAW from frame.trace!
	forage_a1_poison_leaked: u32, // lying-pin readings that leaked into ACT-LAW!

	// Stage 2: ACT-LAW (strictly fed from FORAGE-LAW's trace across A1 -> B -> A2)
	act_a1_laws:            u8,
	act_a1_resid:           i64,
	act_a1_unseen_l1:       i64, // L1 error on 64 UNSEEN held-out points of World W (Regime A)
	act_b_sheltered:        u8,
	act_b_unseen_l1:        i64, // L1 error on 64 UNSEEN points of Regime B
	act_a2_woken:           u32,
	act_a2_ops:             u32,
	act_a2_unseen_l1:       i64,

	// Stage 3: GLASSWING (trains on World W's same A1 -> B -> A2 binary stream, 12.5% noisy)
	gw_a1_acc_pm:           u32,
	gw_b_acc_pm:            u32,
	gw_a2_resurr_pm:        u32,
	gw_vault_hits:          u32,

	// Stage 4: MIMESIS (pokes live converged GW_A, GW_B, and ACT_A blind!)
	mm_gw_a_sure_wires:     u32,
	mm_gw_a_mistakes:       u32,
	mm_gw_a_face:           u64,
	mm_gw_b_sure_wires:     u32,
	mm_gw_b_mistakes:       u32,
	mm_gw_b_face:           u64,
	mm_act_sure:            bool,
	mm_act_mistakes:        u32,

	// Stage 5: CBWA-V2 (strictly from live MIMESIS-extracted GF(2) equations!)
	cbwa_extracted_eqs:     u32,
	cbwa_reg_a_models:      u64,
	cbwa_mixed_ab_models:   u64,
	cbwa_mixed_ab_sat:      bool,
	cbwa_sensor_worlds:     u64, // 2 with shared-origin binding vs 8 without!

	// Stage 6: CREDIT-LAW (Shapley on live organs on W + repairs ACT's OWN discovered graph!)
	shapley_phi_act:        i64,
	shapley_phi_mm:         i64,
	shapley_phi_gw:         i64,
	shapley_phi_forage:     i64,
	shapley_grand_v:        i64,
	shapley_eff_exact:      bool,
	graph_built_from_act:   bool,
	graph_corrupted_l1:     i64, // L1 of organism's OWN corrupted graph on 64 UNSEEN points of W
	graph_post_repair_l1:   i64, // L1 AFTER CREDIT-LAW repair (or unrepaired if ablated!)
	graph_fault_code:       u8,
	forage_post_verify_st:  u8,
	forage_post_verify_ok:  bool,

	handoff:                Gf2_Handoff,
	origin_root:            u64,
}

SLM2_Suite_Report :: struct {
	magic:      u32,
	a0_full:    Organism_Report,
	a1_no_quar: Organism_Report,
	a2_no_shlt: Organism_Report,
	a3_no_vlt:  Organism_Report,
	a4_no_mim:  Organism_Report,
	a5_no_cred: Organism_Report,
	a6_no_bind: Organism_Report,
	gates_ok:   u32, // out of 7 (A0 full + 6 causal ablation deltas!)
	all_ok:     bool,
	origin_root: u64,
}
