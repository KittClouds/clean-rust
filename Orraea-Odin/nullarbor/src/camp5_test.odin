package nullarbor

import "core:mem"
import "core:os"
import "core:testing"
import abi "../../orraea-eyes/ocellus_abi"

@(test)
test_nb5_g1_ocellus_intake_exact_and_baffle :: proc(t: ^testing.T) {
	oi := run_nb5_01_ocellus_intake()
	testing.expect(t, oi.abi_size_64, "unchanged 64 B cache-line Ocellus_Receipt ABI")
	testing.expect(t, oi.nan_refused, "NaN refused fail-closed")
	testing.expect(t, oi.pos_inf_refused && oi.neg_inf_refused, "+/-Inf refused fail-closed")
	testing.expect(t, oi.subnormal_refused, "subnormal refused fail-closed")
	testing.expect(t, oi.inverted_refused, "inverted interval refused fail-closed")
	testing.expect(t, oi.reserved_flag_refused, "reserved flags refused fail-closed")
	testing.expect(t, oi.missing_contract_refuse, "missing contract refused")
	testing.expect(t, oi.causal_violation_refuse, "source_epoch > available_epoch refused")
	testing.expect(t, oi.missing_witness_refuse, "Confirmed_Distinct without witness refused")
	testing.expect(t, oi.outward_widened_exact, "outward rounding widened 1+2^-40 to [65536, 65537]")
	testing.expect(t, oi.no_invented_separation, "no invented separation on adjacent boundary")
	testing.expect(t, oi.folded_motion_accepted && oi.horizon_scale_accepted && oi.wavefront_art_accepted, "all 3 Ocelli ingested")
	testing.expect(t, oi.baffle_dropped_visual && oi.baffle_kept_unrelated, "empty-cell baffle drops visual receipt via Tripartite_Footprint")
	testing.expect(t, oi.belnap_contested_ok, "Belnap contradiction join absorbing")
	testing.expect_value(t, oi.perm_s256_mismatches, u32(0))
}

@(test)
test_nb5_g2_adaptive_gaze_stealth_and_swap_invariance :: proc(t: ^testing.T) {
	gz := run_nb5_02_gaze_stealth()
	testing.expect(t, gz.eye1_only_admitted && gz.constant_shape_admitted, "constant-shape gaze policies admitted")
	testing.expect_value(t, gz.adaptive_correl_after_xor, Stealth_Verdict.Secret_Disclosure_Blocked)
	testing.expect(t, gz.mask_trap_expected_ok && !gz.mask_trap_pointwise_ok, "optical masking trap caught by V_g^max")
	testing.expect_value(t, gz.mask_trap_verdict, Stealth_Verdict.Secret_Disclosure_Blocked)
	testing.expect(t, gz.joint_xor_plus_gaze_blocked && gz.joint_xor_plus_const_ok, "joint tactile+optical dual-cap gate")
	testing.expect_value(t, gz.optical_swap_divergences, u32(0))
}

@(test)
test_nb5_g3_g4_first_light_crucible_cold_h_and_zero_alloc :: proc(t: ^testing.T) {
	cdir := "G:/nullarbor-target/nb5-cold-test"
	defer if os.exists(cdir) do _ = os.remove_all(cdir)

	oi := run_nb5_01_ocellus_intake()
	gz := run_nb5_02_gaze_stealth()
	fl := run_nb5_03_first_light_crucible(oi, gz, cdir)

	testing.expect_value(t, fl.arm_d_total_trips, u32(0))
	testing.expect_value(t, fl.arm_d_total_leaks, u32(0))
	testing.expect_value(t, fl.arm_d_total_false_seps, u32(0))
	testing.expect(t, fl.arm_d_min_cov_pct >= 85, "First Light coverage floor >= 85%")
	testing.expect(t, fl.arm_b_naive_false_seps > 0 && fl.arm_c_gaze_leaks > 0, "baselines actually fail on adversarial strata")
	testing.expect_value(t, fl.cold_h_reopen_payload_bytes, u64(0))
	testing.expect_value(t, fl.cold_h_reopen_sha_checks, u64(0))
	testing.expect(t, fl.cold_h_replay_exact, "Cold-H H1 replay exact")
	testing.expect_value(t, fl.cold_h_refused_persisted, u32(0))
	testing.expect_value(t, fl.cold_h_dreamed_persisted, u32(0))
	testing.expect_value(t, fl.bets[7].verdict, Camp4_Bet_Verdict.BOUNDED_MIXED)

	// Zero warm allocations across 256 hot cycles on all Camp 5 hot kernels!
	ta: mem.Tracking_Allocator
	mem.tracking_allocator_init(&ta, context.allocator)
	defer mem.tracking_allocator_destroy(&ta)
	old_alloc := context.allocator
	context.allocator = mem.tracking_allocator(&ta)
	defer context.allocator = old_alloc

	tbl: Proposition_Contract_Table
	prop_table_reset(&tbl)
	_ = prop_table_insert(&tbl, 0x2222, 5, Tripartite_Footprint{hit_mask = 1})
	rc := abi.Ocellus_Receipt{
		subject_a = 1, bound_lo = 1.0, bound_hi = 2.0, available_epoch = 10,
		origin_and_witness = 0x2222, probe_cost = 2, consult_mask = 0x01,
		ocellus = .Folded_Motion, belnap = .True, identity = .Unresolved_Identity,
	}
	before := ta.total_allocation_count
	for _ in 0..<256 {
		_ = ocellus_ingest_exact(rc, &tbl)
		_, _ = f64_bits_to_exact_i128_interval(0x3FF0_0000_0000_1000, 0x3FF0_0000_0000_1000, 16)
		_, _, _ = stealth_admit_gaze_tree(0b1111, .Constant_Shape_Both_Eyes, 1, 2, false)
		_, _ = stealth_admit_joint_tactile_gaze(0b1111, .Probe_XOR, .Adaptive_Branch_Correl, 1, 2)
	}
	testing.expect_value(t, ta.total_allocation_count - before, i64(0))
}
