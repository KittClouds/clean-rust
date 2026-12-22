package exuvia

import "core:mem"
import "core:os"
import "core:testing"

@(test)
test_da_g1_dark_evidence_64_and_secret_blind_veto :: proc(t: ^testing.T) {
	rep := run_da_g1_abi_and_veto()
	testing.expect(t, rep.size_64_exact, "Dark_Evidence_64 64B #align(64)")
	testing.expect(t, rep.full_64bit_consult_kept, "zero consult_mask truncation")
	testing.expect(t, rep.k_ge_3_contract_ok, "k>=3 hit_mask resolved via contract table")
	testing.expect(t, rep.veto_public_ok && rep.veto_secret_refused, "O_veto public-only, secret-blind")
	testing.expect_value(t, rep.secret_swap_divergences, u32(0))
	testing.expect_value(t, rep.perm_s256_mismatches, u32(0))
}

@(test)
test_da_g2_ebch_64_51_6_and_bilinear_volterra :: proc(t: ^testing.T) {
	rep := run_da_g2_ebch_and_bilinear()
	testing.expect_value(t, rep.rom_bytes, u32(104))
	testing.expect_value(t, rep.k1_5_subsets_checked, u64(8_303_632))
	testing.expect_value(t, rep.k1_5_cancellations, u32(0))
	testing.expect_value(t, rep.k_le_2_unique_ok, u32(2_081))
	testing.expect_value(t, rep.k_le_2_mismatches, u32(0))
	testing.expect_value(t, rep.w4_alias_count_pair01, u32(150))
	testing.expect(t, rep.bisect_recovered_exact && rep.knocks_bisect_total <= 22, "14th knock + <=8-step bisection")
	testing.expect_value(t, rep.k6_control_syndrome, u16(0))
	testing.expect(t, rep.k6_scope_flag_set, "k=6 sharpness negative control")
	testing.expect(t, rep.killer_latch_decoded, "Pyrlar killer latch x63(1-x0) decoded 1-shot")
	testing.expect_value(t, rep.all_2016_latches_ok, u32(2_016))
	testing.expect_value(t, rep.bilinear_probes_max, u32(92))
	testing.expect(t, rep.star_decoded_ok, "2-edge star decoded (hub + weight-2 leaf syndrome)")
	testing.expect(t, rep.triangle_decoded_ok, "3-latch triangle decoded")
	testing.expect(t, rep.disjoint_pair_rank4, "disjoint pair rank == 4")
	testing.expect(t, rep.cubic_two_bg_caught, "Two-Background Invariance catches cubic escape")

	// Cross-verify HC-06 theorem-backed verifier against exhaustive 635,376-subset k=4 loop!
	tbl: Ebch_Tables
	ebch_tables_init(&tbl)
	ex_tot, ex_can := ebch_verify_k1_5_fast(&tbl)
	th_tot, th_ops, th_can := ebch_verify_k1_5_theorem(&tbl)
	testing.expect(t, ex_tot == th_tot && ex_can == 0 && th_can == 0 && th_ops == 2_080, "HC-06 theorem == exhaustive")
}

@(test)
test_da_g3_g4_h1_noctiluca_causality_and_baptism :: proc(t: ^testing.T) {
	rep := run_da_g3_g4_vault_noctiluca_baptism()
	testing.expect_value(t, rep.gauge_invariant_8_of_8, u32(8))
	testing.expect_value(t, rep.flat_loop_status, Loop_Status.Loop_Unobserved_Interior)
	testing.expect_value(t, rep.twisted_loop_status, Loop_Status.Cocycle_Twisted_H1)
	testing.expect(t, rep.reversible_map_status == .Holonomy_Reversible && rep.reversible_image_size == 4, "bijective holonomy")
	testing.expect(t, rep.scar_map_status == .Scar_Irreversible && rep.scar_image_size == 3, "rank-dropping scar")
	testing.expect_value(t, rep.noctiluca_r_star, u32(5))
	testing.expect(t, rep.noctiluca_r4_num == 83521 && rep.noctiluca_r4_den == 88624, "exact r=4 fraction")
	testing.expect(t, rep.noctiluca_r5_num == 1419857 && rep.noctiluca_r5_den == 1435166, "exact r=5 fraction")
	testing.expect(t, rep.noctiluca_large_r_no_ovf && rep.corr_noise_quarantined, "overflow-proof r* + corr noise quarantine")
	testing.expect_value(t, rep.cause_passive_linear, Dark_Cause_Class.PASSIVE_LINEAR)
	testing.expect_value(t, rep.cause_passive_nonlinear, Dark_Cause_Class.PASSIVE_NONLINEAR)
	testing.expect_value(t, rep.cause_hidden_confounder, Dark_Cause_Class.HIDDEN_CONFOUNDER)
	testing.expect(t, rep.cause_adaptive_other == .ADAPTIVE_OTHER && rep.adaptive_dir_uncertain, "directional uncertainty preserved")
	testing.expect_value(t, rep.cause_quiescent_mimic, Dark_Cause_Class.QUIESCENT_MIMIC)
	testing.expect_value(t, rep.baptism_checks_passed, u32(5))
	testing.expect(t, rep.liar_triple_quarantined && rep.liar_triple_belnap == 3 && rep.ungrounded_visual_promoted == 0, "Coherent Visual Liar Triple quarantined")
}

@(test)
test_da_g5_g6_g7_g8_aporia_polymath_cold_h_and_zero_alloc :: proc(t: ^testing.T) {
	ap := run_da_g5_g6_aporia_and_polymath()
	testing.expect_value(t, ap.taxonomy_states_count, u32(5))
	testing.expect(t, ap.indist_no_false_imposs, "Indistinguishable never fabricates impossibility")
	testing.expect_value(t, ap.ec2_qb_gain, u128(2500))
	testing.expect_value(t, ap.ec2_qa_gain, u128(1875))
	testing.expect(t, ap.ec2_qb_beats_qa && ap.ec2_ap02_ac_beats_bd && ap.ec2_alias_canon_invariant, "EC^2 checks")
	testing.expect(t, ap.spec_compiled_ok && ap.sym_defect_mask == 0b1100_0000, "Missing_Instrument_Spec compiled")
	testing.expect_value(t, ap.three_chains_origins_count, u32(5))
	testing.expect(t, ap.greedy_curiosity_stalled && ap.pi_q_solved && ap.pi_q_has_kill_exp, "prerequisite pi_Q rehearsal")
	testing.expect(t, ap.polymath_passive_profitable && ap.polymath_passive_mix_x2 > ap.d1_mix_x2 && ap.d1_mix_x2 > ap.d0_mix_x2, "AP-04 Polymath beats D1 (25.0) and D0 (22.0)")
	testing.expect(t, ap.polymath_eager_unprofitable, "eager C_route=3 unprofitable")
	testing.expect_value(t, ap.shared_ancestry_indep_count, u32(1))
	testing.expect(t, ap.do_nothing_won, "Do-Nothing negative control")

	cdir := "D:/exuvia-target/ex2-cold-test"
	defer if os.exists(cdir) do _ = os.remove_all(cdir)
	ch := exuvia_cold_h_seal_verify(cdir)
	testing.expect(t, ch.ok && ch.reopen_payload_bytes == 0 && ch.reopen_payload_sha == 0 && ch.replay_exact, "Cold-H 0-payload reopen")

	// Zero warm allocations across 256 hot cycles on all DA hot kernels!
	ta: mem.Tracking_Allocator
	mem.tracking_allocator_init(&ta, context.allocator)
	defer mem.tracking_allocator_destroy(&ta)
	old := context.allocator
	context.allocator = mem.tracking_allocator(&ta)
	defer context.allocator = old

	before := ta.total_allocation_count
	for _ in 0..<256 {
		_ = run_da_g1_abi_and_veto()
		_ = run_da_g3_g4_vault_noctiluca_baptism()
		_ = run_da_g5_g6_aporia_and_polymath()
	}
	testing.expect_value(t, ta.total_allocation_count - before, i64(0))
}
