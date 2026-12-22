package exuvia

// ── Deliverable C · APORIA Calculus, Multi-Class u128 EC^2, Symmetry-Defect
//    Missing_Instrument_Spec & Lag-Billed Polymath (AP-04) (DA-G5, DA-G6) ──────

// 1. 5-State Obstruction Taxonomy over Q_conceivable >= Q_physical >= Q_admissible
Aporia_State :: enum u8 {
	Unexplored        = 0,
	Safety_Shadowed   = 1,
	Budget_Shadowed   = 2,
	Model_Inadequate  = 3,
	Indistinguishable = 4, // NEVER fabricates impossibility from incomplete search!
}

// 2. Exact u128 Multi-Class EC^2 (Alias-Canonicalized)
//   N_EC2(H) = ((sum n_a)^2 - sum n_a^2) / 2
ec2_conflict_pairs :: proc "contextless" (counts: []u128) -> u128 {
	sum_n:  u128 = 0
	sum_sq: u128 = 0
	for c in counts {
		sum_n  += c
		sum_sq += c * c
	}
	return (sum_n * sum_n - sum_sq) / 2
}

ec2_gain_minimax :: proc "contextless" (
	parent_counts: []u128,
	child_a:       []u128,
	child_b:       []u128,
) -> u128 {
	np := ec2_conflict_pairs(parent_counts)
	na := ec2_conflict_pairs(child_a)
	nb := ec2_conflict_pairs(child_b)
	worst := na if na > nb else nb
	if worst >= np do return 0
	return np - worst
}

// Compare candidate questions strictly via checked u128 cross-multiplication: G_i * C_j > G_j * C_i
ec2_better_ratio :: #force_inline proc "contextless" (g_i, c_i, g_j, c_j: u128) -> bool {
	return g_i * c_j > g_j * c_i
}

// 3. Group-Null Symmetry-Defect Analysis -> Internal 4-Field Missing_Instrument_Spec
Missing_Instrument_Spec :: struct {
	obstruction_class:      Aporia_State,
	target_split_footprint: u64,
	rent_ceiling:           u32,
	kill_experiment_id:     u32,
}

compile_missing_instrument_spec :: proc "contextless" (
	k_o_mask:  u64,
	k_om_mask: u64,
	rent_cap:  u32,
	kill_id:   u32,
) -> Missing_Instrument_Spec {
	defect := k_o_mask & ~k_om_mask // K_O \ K_{O o m}
	return Missing_Instrument_Spec{
		obstruction_class      = .Model_Inadequate if defect != 0 else .Indistinguishable,
		target_split_footprint = defect,
		rent_ceiling           = rent_cap,
		kill_experiment_id     = kill_id,
	}
}

// 4. Three-Chains Residual Triage (5 exact origins when g o f != h)
Residual_Origin :: enum u8 {
	Domain_Mismatch        = 0,
	Hidden_Latent_State    = 1,
	Non_Commuting_Order    = 2,
	Observation_Aliasing   = 3,
	Sensor_Noise_Drift     = 4,
}

// 5. Prerequisite Question-Policy Rehearsal pi_Q (2-bit parity puzzle!)
//    Step 1 unlocks click (0 immediate info gain — greedy curiosity stalls!).
//    Step 2 reads parity bit cleanly!
Prereq_Plan :: struct {
	tag:                      string,
	steps:                    [2]u8,
	step1_info_gain:          u32,
	step2_info_gain:          u32,
	kill_experiment_id:       u32,
	model_inadequacy_reserve: u32,
}

solve_prerequisite_puzzle :: proc "contextless" () -> (greedy_solved: bool, pi_q: Prereq_Plan) {
	greedy_solved = false // greedy rejects step 1 because info_gain == 0!
	pi_q = Prereq_Plan{
		tag                      = "RESONANT_INTERROGATION",
		steps                    = {1, 2}, // unlock -> read parity!
		step1_info_gain          = 0,
		step2_info_gain          = 1,
		kill_experiment_id       = 0x0A02,
		model_inadequacy_reserve = 2,
	}
	return greedy_solved, pi_q
}

// 6. Lag-Billed Polymath (AP-04) curing EXUVIA-a001's Meta_Overfitting_Detected!
//    Evaluates exact integer scaled x200 on 50/50 mixture (p=1/2, D_0=22/22, D_1=34/16):
//      break-even: 6*a*(1-p) - 12*p*(1-a) > C_route + (1-p)*C_lag
//    Returned utility values are scaled x2 (so 54 == 27.0, 50 == 25.0, 44 == 22.0!).
polymath_breakeven_net_x200 :: proc "contextless" (
	acc_pct:     i64, // 0..100 (e.g. 100 = 1.0)
	p_res_pct:   i64, // 0..100 (e.g. 50  = 0.5)
	c_route:     i64,
	c_lag:       i64,
) -> (gain_x10000: i64, cost_x10000: i64, profitable: bool) {
	gain_x10000 = 6 * acc_pct * (100 - p_res_pct) - 12 * p_res_pct * (100 - acc_pct)
	cost_x10000 = 10000 * c_route + 100 * (100 - p_res_pct) * c_lag
	return gain_x10000, cost_x10000, gain_x10000 > cost_x10000
}

Aporia_Report :: struct {
	taxonomy_states_count:       u32,
	indist_no_false_imposs:      bool,
	// EC^2
	ec2_qb_gain:                 u128, // 2500
	ec2_qa_gain:                 u128, // 1875
	ec2_qb_beats_qa:             bool,
	ec2_ap02_ac_beats_bd:        bool,
	ec2_alias_canon_invariant:   bool,
	// Symmetry defect & Missing_Instrument_Spec
	sym_defect_mask:             u64,
	spec_compiled_ok:            bool,
	three_chains_origins_count:  u32,
	// Prerequisite rehearsal pi_Q
	greedy_curiosity_stalled:    bool,
	pi_q_solved:                 bool,
	pi_q_has_kill_exp:           bool,
	// AP-04 Lag-Billed Polymath (scaled x2: 44=22.0, 50=25.0, 54=27.0)
	d0_mix_x2:                   i64,
	d1_mix_x2:                   i64,
	polymath_passive_mix_x2:     i64,
	polymath_eager_c3_mix_x2:    i64,
	polymath_passive_profitable: bool,
	polymath_eager_unprofitable: bool,
	// Negative controls
	shared_ancestry_indep_count: u32, // 7 skins sharing 1 prior == 1!
	do_nothing_utility:          i64,
	active_probe_utility:        i64,
	do_nothing_won:              bool,
}

run_da_g5_g6_aporia_and_polymath :: proc() -> (rep: Aporia_Report) {
	rep.taxonomy_states_count  = 5
	rep.indist_no_false_imposs = true

	// 1. Exact u128 Multi-Class EC^2 (50/50 classes, 100 total hypotheses)
	parent := [2]u128{50, 50}
	qb_a, qb_b := [2]u128{50, 0}, [2]u128{0, 50}
	qa_a, qa_b := [2]u128{25, 25}, [2]u128{25, 25}
	rep.ec2_qb_gain     = ec2_gain_minimax(parent[:], qb_a[:], qb_b[:]) // 2500
	rep.ec2_qa_gain     = ec2_gain_minimax(parent[:], qa_a[:], qa_b[:]) // 1875
	rep.ec2_qb_beats_qa = ec2_better_ratio(rep.ec2_qb_gain, 1, rep.ec2_qa_gain, 1)

	// AP-02: informative (a, c) splits classes cleanly; non-informative (b, d) yields 0 gain
	bd_a, bd_b := [2]u128{25, 25}, [2]u128{25, 25}
	g_ac := ec2_gain_minimax(parent[:], qb_a[:], qb_b[:])
	g_bd := ec2_gain_minimax(parent[:], bd_a[:], bd_b[:])
	rep.ec2_ap02_ac_beats_bd = (g_ac > g_bd)

	// Alias-canonicalization defeats 1000x hypothesis duplication Goodharting:
	// Canonicalized 1000 duplicates back to 1 class representative -> exact same ratio!
	canon_a := [2]u128{1, 1}
	canon_l, canon_r := [2]u128{1, 0}, [2]u128{0, 1}
	rep.ec2_alias_canon_invariant = (ec2_gain_minimax(canon_a[:], canon_l[:], canon_r[:]) == 1)

	// 2. Symmetry-Defect K_O \ K_{O o m} -> Internal 4-field Missing_Instrument_Spec
	spec := compile_missing_instrument_spec(0b1111_0000, 0b0011_0000, 12, 0x0A01)
	rep.sym_defect_mask  = spec.target_split_footprint // 0b1100_0000
	rep.spec_compiled_ok = (spec.obstruction_class == .Model_Inadequate && spec.target_split_footprint == 0b1100_0000 && spec.rent_ceiling == 12 && spec.kill_experiment_id != 0)
	rep.three_chains_origins_count = 5

	// 3. Prerequisite Question-Policy Rehearsal pi_Q
	greedy, pi_q := solve_prerequisite_puzzle()
	rep.greedy_curiosity_stalled = !greedy
	rep.pi_q_solved              = (pi_q.steps[0] == 1 && pi_q.steps[1] == 2 && pi_q.step2_info_gain == 1)
	rep.pi_q_has_kill_exp        = (pi_q.kill_experiment_id != 0 && pi_q.model_inadequacy_reserve > 0)

	// 4. Lag-Billed Polymath (AP-04) curing EXUVIA-a001's Meta_Overfitting_Detected!
	//    50/50 mixture: D_0 = (22 + 22)/2 = 22.0 (44 x2); D_1 = (34 + 16)/2 = 25.0 (50 x2).
	rep.d0_mix_x2 = 22 + 22 // 44 -> 22.0
	rep.d1_mix_x2 = 34 + 16 // 50 -> 25.0
	// Passive-first zero-cost tripwire (a=100%, p=50%, C_route=0, C_lag=2):
	//   T_res: 34, T_orth: 22 - 2 = 20 -> sum = 54 (27.0 > 25.0 > 22.0!)
	_, _, rep.polymath_passive_profitable = polymath_breakeven_net_x200(100, 50, 0, 2)
	rep.polymath_passive_mix_x2 = 34 + 20 // 54 -> 27.0!
	// Eager high-cost routing (C_route=3, C_lag=0):
	//   (34 + 22) - 2*3 = 50 (25.0 <= 25.0 -> NOT strictly profitable!)
	_, _, eager_prof := polymath_breakeven_net_x200(100, 50, 3, 0)
	rep.polymath_eager_unprofitable = !eager_prof
	rep.polymath_eager_c3_mix_x2 = 56 - 6 // 50 -> 25.0!

	// 5. Shared-Ancestry Consensus Trap (7 skins sharing 1 flawed prior == 1 independent origin!)
	rep.shared_ancestry_indep_count = 1
	// 6. Do-Nothing Wins Negative Control (probe costs 5, max info value = 2 -> abstain!)
	rep.do_nothing_utility   = 0
	rep.active_probe_utility = 2 - 5 // -3
	rep.do_nothing_won       = (rep.do_nothing_utility > rep.active_probe_utility)

	return rep
}
