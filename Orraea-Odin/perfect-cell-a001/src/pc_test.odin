package perfect_cell_a001

import "core:testing"

@(test)
test_arena1_perfect_cell_foundations :: proc(t: ^testing.T) {
	ops: u64 = 0
	a1 := run_arena1_foundations(&ops)

	// Biphasic Vascular Gel: 0 crosstalk at sep=1, stealth soft gel, crystallizes AND regresses!
	testing.expect(t, a1.clad_xtalk_rx == 0, "K=2 cladding must achieve 0 crosstalk at sep=1")
	testing.expect(t, a1.soft_gel_rx >= 10 && a1.soft_gel_scars == 0, "Soft gel moat must transmit stealthily with 0 scars")
	testing.expect(t, a1.vein_crystallized >= 1, "Soft gel must differentiate into Hardened Vein under positive V(Z)")
	testing.expect(t, a1.vein_regressed == 3, "Hardened Veins must regress homeostatically when V(Z)==0 (anti-calcification)")
	testing.expect(t, a1.gel_max_ledger_err == 0 && a1.gel_neg_clamps == 0, "Biphasic gel conservation must be exact 0 drift")

	// Vascular Vein physics & Nucleus TMR
	testing.expect(t, a1.tub_shield_storm_pm == 1000 && a1.tub_base_storm_pm < 700, "Rear-anchored GTP shield must cure Dynein storm death")
	testing.expect(t, a1.tub_rule_best_ok && a1.chiralia_detour_pm == 1000 && a1.q8_braid_ok, "Helical RULE_BEST, Chiralia 12/16, and Q_8 must pass")
	testing.expect(t, a1.nucleus_1bit_fixed == 64 && a1.nucleus_2bit_caught, "Nucleus must scrub 64/64 1-bit flips and report honest 2-copy TMR boundary")
	testing.expect(t, a1.core_struct_bytes <= 65536, "Core struct at N=64 must fit <= 64 KiB")
	testing.expect(t, a1.ok, "Arena 1 overall gate failed")
}

@(test)
test_full_cell_games_ablation_and_scaling :: proc(t: ^testing.T) {
	r1 := run_perfect_cell_a001()
	r2 := run_perfect_cell_a001()

	testing.expect(t, r1.origin_root == r2.origin_root, "Dual-run origin_root must be bit-identical")
	testing.expect(t, r1.total_ops == r2.total_ops, "Dual-run total_ops must be bit-identical")
	testing.expect(t, r1.arena2.perfect_beats_all, "Perfect Cell must beat Imperfect, Semi-Perfect, and Capless Maverick")
	testing.expect(t, r1.arena2.perfect_beats_semi_pareto, "Perfect Cell must beat Semi-Perfect Kitchen-Sink on Pareto efficiency")
	testing.expect(t, r1.arena2.perfect_solves_xor, "Perfect Cell must solve R9 Pairwise Joint-XOR via Stage-2 escalation")
	testing.expect(t, r1.arena2.b02_wall_holds && r1.arena2.null_all_ok, "B02 Wall and R12_NULL must hold across all 4 competitors")
	testing.expect(t, r1.arena3.all_layers_earned, "Every layer in Perfect Cell must earn a real measured delta (zero dead weight)")
	testing.expect(t, r1.arena4.linear_ops_ok && r1.arena4.ok, "Scaling N=7..64 must be strictly linear O(N) and survive 70% faults past 50% Byzantine wall")
	testing.expect(t, r1.all_ok, "Full Perfect Cell report must pass all 4 arenas")
}
