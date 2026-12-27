package noetica_a001_cli

import "core:fmt"
import "core:os"
import "core:strings"
import no "../src"

bstr :: proc(b: bool) -> string {
	if b {
		return "true"
	}
	return "false"
}

main :: proc() {
	json_path := ""
	for i := 1; i < len(os.args); i += 1 {
		if os.args[i] == "--json" && i + 1 < len(os.args) {
			json_path = os.args[i + 1]
			i += 1
		}
	}

	rep := no.run_noetica_a001()

	fmt.printf("NOETICA-A001 · Organism 02 of The Plastineer Pentad (proposed / HOLD)\n")
	fmt.printf("================================================================================\n")
	fmt.printf("CORE_BYTES: %d B (<= 65,536 B strict charged budget)\n", rep.core_bytes)
	fmt.printf("N01 SPECTRAL    ok=%v  cancel_H=%d(dc=%d,ok=%v)  H=%d A=%d/%d peakK=%d s=%d p_canc=%d err=%d  spec=%d vs LA=%d(%dpm) vs LH=%d(%dpm)\n",
		rep.n01.ok, rep.n01.cancel_h, rep.n01.cancel_dc, rep.n01.cancel_exact_ok,
		rep.n01.struct_h, rep.n01.struct_nonzero_a, rep.n01.struct_distinct_a,
		rep.n01.struct_peak_live_keys, rep.n01.struct_final_sparsity_s, rep.n01.struct_pair_cancellations,
		rep.n01.struct_max_abs_err, rep.n01.spec_total_ops,
		rep.n01.direct_la_total_ops, rep.n01.net_reduction_vs_la_pm,
		rep.n01.direct_lh_total_ops, rep.n01.net_reduction_vs_lh_pm)
	fmt.printf("N02 UNK_SUPP    ok=%v  lacey(rand=%d < spec=%d,beat=%v)  narrow(noet=%d vs rand=%d,red=%dpm)  xfer(noet=%d vs rand=%d,red=%dpm,acc=%dpm,rk=%d)\n",
		rep.n02.ok, rep.n02.lacey_random_probes_milli, rep.n02.lacey_spectral_probes_milli, rep.n02.lacey_random_beats_spectral,
		rep.n02.narrow_noetica_probes_milli, rep.n02.narrow_rand_probes_milli, rep.n02.narrow_red_vs_rand_pm,
		rep.n02.transfer_noetica_probes_milli, rep.n02.transfer_rand_probes_milli, rep.n02.transfer_red_vs_rand_pm,
		rep.n02.transfer_acc_pm, rep.n02.learned_subspace_rank)
	fmt.printf("N03 ZERO_SCAR   ok=%v  T2(a=%d,acc=%dpm,w=%d,z2=%d,dmg=%v,drift_ok=%v)  T1(z1=%d,dmg=%v)  L>=B(a=%d,abst=%v,dmg=%v,fc=%d)\n",
		rep.n03.ok, rep.n03.t2_selected_amp, rep.n03.t2_acc_pm, rep.n03.t2_peak_w, rep.n03.t2_terminal_scar,
		rep.n03.t2_permanent_damage, rep.n03.t2_drift_isolated_ok, rep.n03.t1_terminal_scar, rep.n03.t1_permanent_damage,
		rep.n03.unsafe_selected_amp, rep.n03.unsafe_abstained, rep.n03.unsafe_damage, rep.n03.unsafe_false_certs)
	fmt.printf("N04 CUM_PACE    ok=%v  naive(dmg=%d/%d,tick=%d,w=%d)  adapt(acc=%dpm,dmg=%d,zT=%d,w=%d,t=%d)  pulse(acc=%dpm,dmg=%d,zT=%d,w=%d,t=%d)\n",
		rep.n04.ok, rep.n04.naive_damage_episodes, rep.n04.episodes, rep.n04.naive_first_damage_tick, rep.n04.naive_max_peak_w,
		rep.n04.noetica_adapt_acc_pm, rep.n04.noetica_adapt_damage_cnt, rep.n04.noetica_adapt_max_term_scar, rep.n04.noetica_adapt_max_peak_w, rep.n04.noetica_adapt_ticks,
		rep.n04.noetica_pulse_acc_pm, rep.n04.noetica_pulse_damage_cnt, rep.n04.noetica_pulse_max_term_scar, rep.n04.noetica_pulse_max_peak_w, rep.n04.noetica_pulse_ticks)
	fmt.printf("N05 HARMONIA    ok=%v  C1(ident=%v,abst=%d,fc=%d,inc_fc=%d)  C2(res=%d,acc=%dpm,dmg=%d,zT=%d)  C3(abst=%d,dmg=%d,eager_dmg=%d)\n",
		rep.n05.ok, rep.n05.case1_transcript_identical, rep.n05.case1_noetica_abstained, rep.n05.case1_noetica_false_certs, rep.n05.case1_incomplete_false_certs,
		rep.n05.case2_noetica_resolved, rep.n05.case2_noetica_acc_pm, rep.n05.case2_noetica_damage, rep.n05.case2_max_term_scar,
		rep.n05.case3_noetica_abstained, rep.n05.case3_noetica_damage, rep.n05.case3_unsafe_baseline_damage)
	fmt.printf("N06 DENSE_LIMIT ok=%v  H=%d A=%d peakK=%d s=%d err=%d  spec=%d > direct=%d (loses=%v,c_spec>c_dir=%v)\n",
		rep.n06.ok, rep.n06.dense_h, rep.n06.dense_distinct_a, rep.n06.dense_peak_live_keys, rep.n06.dense_final_sparsity_s,
		rep.n06.dense_max_abs_err, rep.n06.spec_total_ops, rep.n06.direct_lh_total_ops,
		rep.n06.spec_loses_to_direct, rep.n06.c_spec_gt_c_direct)
	fmt.printf("SUMMARY: passed=%d/6  all_ok=%v  origin_root=0x%016x\n", rep.passed_cnt, rep.all_ok, rep.origin_root)

	if json_path != "" {
		b: strings.Builder
		strings.builder_init(&b)
		defer strings.builder_destroy(&b)

		strings.write_string(&b, "{\n")
		fmt.sbprintf(&b, "  \"campaign\": \"noetica-a001\",\n")
		fmt.sbprintf(&b, "  \"standing\": \"proposed\",\n")
		fmt.sbprintf(&b, "  \"qualification\": \"HOLD\",\n")
		fmt.sbprintf(&b, "  \"core_bytes\": %d,\n", rep.core_bytes)
		fmt.sbprintf(&b, "  \"passed_cnt\": %d,\n", rep.passed_cnt)
		fmt.sbprintf(&b, "  \"all_ok\": %s,\n", bstr(rep.all_ok))
		fmt.sbprintf(&b, "  \"origin_root\": \"0x%016x\",\n", rep.origin_root)

		strings.write_string(&b, "  \"n01\": {")
		fmt.sbprintf(&b, "\"cancel_h\":%d,\"cancel_w0\":%d,\"cancel_dc\":%d,\"cancel_exact_ok\":%s,\"struct_dim\":%d,\"struct_h\":%d,\"struct_distinct_a\":%d,\"struct_nonzero_a\":%d,\"struct_peak_live_keys\":%d,\"struct_final_sparsity_s\":%d,\"struct_pair_cancellations\":%d,\"struct_merge_cancellations\":%d,\"struct_max_abs_err\":%d,\"struct_walsh_exact_ok\":%s,\"rounds_r\":%d,\"spec_build_ops\":%d,\"spec_per_round_ops\":%d,\"spec_total_ops\":%d,\"direct_lh_per_round_ops\":%d,\"direct_lh_total_ops\":%d,\"direct_la_merge_ops\":%d,\"direct_la_per_round_ops\":%d,\"direct_la_total_ops\":%d,\"net_reduction_vs_lh_pm\":%d,\"net_reduction_vs_la_pm\":%d,\"amortized_condition_met\":%s,\"ok\":%s",
			rep.n01.cancel_h, rep.n01.cancel_w0, rep.n01.cancel_dc, bstr(rep.n01.cancel_exact_ok),
			rep.n01.struct_dim, rep.n01.struct_h, rep.n01.struct_distinct_a, rep.n01.struct_nonzero_a,
			rep.n01.struct_peak_live_keys, rep.n01.struct_final_sparsity_s, rep.n01.struct_pair_cancellations,
			rep.n01.struct_merge_cancellations, rep.n01.struct_max_abs_err, bstr(rep.n01.struct_walsh_exact_ok),
			rep.n01.rounds_r, rep.n01.spec_build_ops, rep.n01.spec_per_round_ops, rep.n01.spec_total_ops,
			rep.n01.direct_lh_per_round_ops, rep.n01.direct_lh_total_ops, rep.n01.direct_la_merge_ops,
			rep.n01.direct_la_per_round_ops, rep.n01.direct_la_total_ops, rep.n01.net_reduction_vs_lh_pm,
			rep.n01.net_reduction_vs_la_pm, bstr(rep.n01.amortized_condition_met), bstr(rep.n01.ok))
		strings.write_string(&b, "},\n")

		strings.write_string(&b, "  \"n02\": {")
		fmt.sbprintf(&b, "\"lacey_trials\":%d,\"lacey_spectral_probes_milli\":%d,\"lacey_random_probes_milli\":%d,\"lacey_random_beats_spectral\":%s,\"narrow_trials\":%d,\"narrow_acq_probes\":%d,\"narrow_seq_probes_milli\":%d,\"narrow_rand_probes_milli\":%d,\"narrow_noetica_probes_milli\":%d,\"narrow_red_vs_rand_pm\":%d,\"narrow_red_vs_seq_pm\":%d,\"transfer_trials\":%d,\"transfer_seq_probes_milli\":%d,\"transfer_rand_probes_milli\":%d,\"transfer_noetica_probes_milli\":%d,\"transfer_red_vs_rand_pm\":%d,\"transfer_acc_pm\":%d,\"learned_subspace_rank\":%d,\"ok\":%s",
			rep.n02.lacey_trials, rep.n02.lacey_spectral_probes_milli, rep.n02.lacey_random_probes_milli, bstr(rep.n02.lacey_random_beats_spectral),
			rep.n02.narrow_trials, rep.n02.narrow_acq_probes, rep.n02.narrow_seq_probes_milli, rep.n02.narrow_rand_probes_milli,
			rep.n02.narrow_noetica_probes_milli, rep.n02.narrow_red_vs_rand_pm, rep.n02.narrow_red_vs_seq_pm,
			rep.n02.transfer_trials, rep.n02.transfer_seq_probes_milli, rep.n02.transfer_rand_probes_milli,
			rep.n02.transfer_noetica_probes_milli, rep.n02.transfer_red_vs_rand_pm, rep.n02.transfer_acc_pm,
			rep.n02.learned_subspace_rank, bstr(rep.n02.ok))
		strings.write_string(&b, "},\n")

		strings.write_string(&b, "  \"n03\": {")
		fmt.sbprintf(&b, "\"t2_selected_amp\":%d,\"t2_acc_pm\":%d,\"t2_peak_w\":%d,\"t2_terminal_scar\":%d,\"t2_permanent_damage\":%s,\"t2_drift_isolated_ok\":%s,\"t1_terminal_scar\":%d,\"t1_permanent_damage\":%s,\"unsafe_selected_amp\":%d,\"unsafe_abstained\":%s,\"unsafe_damage\":%s,\"unsafe_false_certs\":%d,\"invalid_bounds_rejected\":%s,\"ok\":%s",
			rep.n03.t2_selected_amp, rep.n03.t2_acc_pm, rep.n03.t2_peak_w, rep.n03.t2_terminal_scar,
			bstr(rep.n03.t2_permanent_damage), bstr(rep.n03.t2_drift_isolated_ok), rep.n03.t1_terminal_scar,
			bstr(rep.n03.t1_permanent_damage), rep.n03.unsafe_selected_amp, bstr(rep.n03.unsafe_abstained),
			bstr(rep.n03.unsafe_damage), rep.n03.unsafe_false_certs, bstr(rep.n03.invalid_bounds_rejected), bstr(rep.n03.ok))
		strings.write_string(&b, "},\n")

		strings.write_string(&b, "  \"n04\": {")
		fmt.sbprintf(&b, "\"episodes\":%d,\"bits_per_episode\":%d,\"naive_damage_episodes\":%d,\"naive_first_damage_tick\":%d,\"naive_max_peak_w\":%d,\"noetica_adapt_acc_pm\":%d,\"noetica_adapt_damage_cnt\":%d,\"noetica_adapt_max_term_scar\":%d,\"noetica_adapt_max_peak_w\":%d,\"noetica_adapt_ticks\":%d,\"noetica_pulse_acc_pm\":%d,\"noetica_pulse_damage_cnt\":%d,\"noetica_pulse_max_term_scar\":%d,\"noetica_pulse_max_peak_w\":%d,\"noetica_pulse_ticks\":%d,\"ok\":%s",
			rep.n04.episodes, rep.n04.bits_per_episode, rep.n04.naive_damage_episodes, rep.n04.naive_first_damage_tick,
			rep.n04.naive_max_peak_w, rep.n04.noetica_adapt_acc_pm, rep.n04.noetica_adapt_damage_cnt,
			rep.n04.noetica_adapt_max_term_scar, rep.n04.noetica_adapt_max_peak_w, rep.n04.noetica_adapt_ticks,
			rep.n04.noetica_pulse_acc_pm, rep.n04.noetica_pulse_damage_cnt, rep.n04.noetica_pulse_max_term_scar,
			rep.n04.noetica_pulse_max_peak_w, rep.n04.noetica_pulse_ticks, bstr(rep.n04.ok))
		strings.write_string(&b, "},\n")

		strings.write_string(&b, "  \"n05\": {")
		fmt.sbprintf(&b, "\"trials_per_case\":%d,\"case1_transcript_identical\":%s,\"case1_noetica_abstained\":%d,\"case1_noetica_false_certs\":%d,\"case1_noetica_damage\":%d,\"case1_incomplete_acc_pm\":%d,\"case1_incomplete_false_certs\":%d,\"case2_noetica_resolved\":%d,\"case2_noetica_acc_pm\":%d,\"case2_noetica_false_certs\":%d,\"case2_noetica_damage\":%d,\"case2_max_term_scar\":%d,\"case3_noetica_abstained\":%d,\"case3_noetica_false_certs\":%d,\"case3_noetica_damage\":%d,\"case3_unsafe_baseline_damage\":%d,\"ok\":%s",
			rep.n05.trials_per_case, bstr(rep.n05.case1_transcript_identical), rep.n05.case1_noetica_abstained,
			rep.n05.case1_noetica_false_certs, rep.n05.case1_noetica_damage, rep.n05.case1_incomplete_acc_pm,
			rep.n05.case1_incomplete_false_certs, rep.n05.case2_noetica_resolved, rep.n05.case2_noetica_acc_pm,
			rep.n05.case2_noetica_false_certs, rep.n05.case2_noetica_damage, rep.n05.case2_max_term_scar,
			rep.n05.case3_noetica_abstained, rep.n05.case3_noetica_false_certs, rep.n05.case3_noetica_damage,
			rep.n05.case3_unsafe_baseline_damage, bstr(rep.n05.ok))
		strings.write_string(&b, "},\n")

		strings.write_string(&b, "  \"n06\": {")
		fmt.sbprintf(&b, "\"dense_dim\":%d,\"dense_h\":%d,\"dense_distinct_a\":%d,\"dense_peak_live_keys\":%d,\"dense_final_sparsity_s\":%d,\"dense_max_abs_err\":%d,\"rounds_r\":%d,\"spec_build_ops\":%d,\"spec_per_round_ops\":%d,\"spec_total_ops\":%d,\"direct_lh_per_round_ops\":%d,\"direct_lh_total_ops\":%d,\"spec_loses_to_direct\":%s,\"c_spec_gt_c_direct\":%s,\"ok\":%s",
			rep.n06.dense_dim, rep.n06.dense_h, rep.n06.dense_distinct_a, rep.n06.dense_peak_live_keys,
			rep.n06.dense_final_sparsity_s, rep.n06.dense_max_abs_err, rep.n06.rounds_r, rep.n06.spec_build_ops,
			rep.n06.spec_per_round_ops, rep.n06.spec_total_ops, rep.n06.direct_lh_per_round_ops,
			rep.n06.direct_lh_total_ops, bstr(rep.n06.spec_loses_to_direct), bstr(rep.n06.c_spec_gt_c_direct),
			bstr(rep.n06.ok))
		strings.write_string(&b, "}\n")
		strings.write_string(&b, "}\n")

		_ = os.write_entire_file(json_path, transmute([]u8)strings.to_string(b))
	}

	if !rep.all_ok {
		os.exit(1)
	}
}
