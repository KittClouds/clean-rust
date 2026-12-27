package main

import "core:fmt"
import "core:os"
import "core:strings"
import mc "../src"

bstr :: proc(v: bool) -> string {
	if v {
		return "true"
	}
	return "false"
}

main :: proc() {
	out_path := "report.json"
	if len(os.args) >= 2 {
		out_path = os.args[1]
	}

	rep := mc.run_all_crucibles()

	b: strings.Builder
	strings.builder_init(&b)
	defer strings.builder_destroy(&b)

	strings.write_string(&b, "{\n")
	fmt.sbprintf(&b, "  \"organism\": \"METACHIMERA-A001\",\n")
	fmt.sbprintf(&b, "  \"core_size_bytes\": %d,\n", rep.core_size_bytes)
	fmt.sbprintf(&b, "  \"budget_bytes\": %d,\n", rep.budget_bytes)
	fmt.sbprintf(&b, "  \"total_conservation_drifts\": %d,\n", rep.total_drifts)
	fmt.sbprintf(&b, "  \"total_auth_subset_violations\": %d,\n", rep.total_auth_viols)
	fmt.sbprintf(&b, "  \"total_authority_range_violations\": %d,\n", rep.total_mat_viols)
	fmt.sbprintf(&b, "  \"all_mp_pass\": %s,\n", bstr(rep.all_mp_pass))

	// M1
	strings.write_string(&b, "  \"m1\": {\n")
	fmt.sbprintf(&b, "    \"meta_preserved_num\": %d,\n", rep.m1.meta_preserved_num)
	fmt.sbprintf(&b, "    \"meta_preserved_den\": %d,\n", rep.m1.meta_preserved_den)
	fmt.sbprintf(&b, "    \"meta_preserved_pm\": %d,\n", rep.m1.meta_preserved_pm)
	fmt.sbprintf(&b, "    \"meta_shift_synth_ops\": %d,\n", rep.m1.meta_shift_synth_ops)
	fmt.sbprintf(&b, "    \"b0_shift_synth_ops\": %d,\n", rep.m1.b0_shift_synth_ops)
	fmt.sbprintf(&b, "    \"meta_total_synth_ops\": %d,\n", rep.m1.meta_total_synth_ops)
	fmt.sbprintf(&b, "    \"b0_total_synth_ops\": %d,\n", rep.m1.b0_total_synth_ops)
	fmt.sbprintf(&b, "    \"shift_ops_ratio_pm\": %d,\n", rep.m1.shift_ops_ratio_pm)
	fmt.sbprintf(&b, "    \"meta_post_acc_pm\": %d,\n", rep.m1.meta_post_acc_pm)
	fmt.sbprintf(&b, "    \"b0_post_acc_pm\": %d,\n", rep.m1.b0_post_acc_pm)
	fmt.sbprintf(&b, "    \"conservation_drifts\": %d,\n", rep.m1.conservation_drifts)
	fmt.sbprintf(&b, "    \"mp1_pass\": %s\n", bstr(rep.m1.mp1_pass))
	strings.write_string(&b, "  },\n")

	// M2
	strings.write_string(&b, "  \"m2\": {\n")
	fmt.sbprintf(&b, "    \"aba_return_synth_ops\": %d,\n", rep.m2.aba_return_synth_ops)
	fmt.sbprintf(&b, "    \"aba_return_wake_calls\": %d,\n", rep.m2.aba_return_wake_calls)
	fmt.sbprintf(&b, "    \"aba_return_acc_pm\": %d,\n", rep.m2.aba_return_acc_pm)
	fmt.sbprintf(&b, "    \"hybrid_c_synth_ops\": %d,\n", rep.m2.hybrid_c_synth_ops)
	fmt.sbprintf(&b, "    \"hybrid_c_wake_calls\": %d,\n", rep.m2.hybrid_c_wake_calls)
	fmt.sbprintf(&b, "    \"hybrid_c_acc_pm\": %d,\n", rep.m2.hybrid_c_acc_pm)
	fmt.sbprintf(&b, "    \"hybrid_cplus_synth_ops\": %d,\n", rep.m2.hybrid_cplus_synth_ops)
	fmt.sbprintf(&b, "    \"cold_c_synth_ops\": %d,\n", rep.m2.cold_c_synth_ops)
	fmt.sbprintf(&b, "    \"hybrid_c_ratio_pm\": %d,\n", rep.m2.hybrid_c_ratio_pm)
	fmt.sbprintf(&b, "    \"hybrid_cplus_ratio_pm\": %d,\n", rep.m2.hybrid_cplus_ratio_pm)
	fmt.sbprintf(&b, "    \"conservation_drifts\": %d,\n", rep.m2.conservation_drifts)
	fmt.sbprintf(&b, "    \"mp2_pass\": %s\n", bstr(rep.m2.mp2_pass))
	strings.write_string(&b, "  },\n")

	// M3
	strings.write_string(&b, "  \"m3\": {\n")
	fmt.sbprintf(&b, "    \"meta_t1_retention_pm\": %d,\n", rep.m3.meta_t1_retention_pm)
	fmt.sbprintf(&b, "    \"meta_t3_transfer_pm\": %d,\n", rep.m3.meta_t3_transfer_pm)
	fmt.sbprintf(&b, "    \"b1_open_t1_ret_pm\": %d,\n", rep.m3.b1_open_t1_ret_pm)
	fmt.sbprintf(&b, "    \"b1_open_t3_tr_pm\": %d,\n", rep.m3.b1_open_t3_tr_pm)
	fmt.sbprintf(&b, "    \"b2_closed_t1_ret_pm\": %d,\n", rep.m3.b2_closed_t1_ret_pm)
	fmt.sbprintf(&b, "    \"b2_closed_t3_tr_pm\": %d,\n", rep.m3.b2_closed_t3_tr_pm)
	fmt.sbprintf(&b, "    \"meta_a_1_2\": %d,\n", rep.m3.meta_a_1_2)
	fmt.sbprintf(&b, "    \"meta_a_2_1\": %d,\n", rep.m3.meta_a_2_1)
	fmt.sbprintf(&b, "    \"meta_a_1_3\": %d,\n", rep.m3.meta_a_1_3)
	fmt.sbprintf(&b, "    \"meta_a_3_1\": %d,\n", rep.m3.meta_a_3_1)
	fmt.sbprintf(&b, "    \"gain_t1_vs_b1_pm\": %d,\n", rep.m3.gain_t1_vs_b1_pm)
	fmt.sbprintf(&b, "    \"gain_t3_vs_b2_pm\": %d,\n", rep.m3.gain_t3_vs_b2_pm)
	fmt.sbprintf(&b, "    \"conservation_drifts\": %d,\n", rep.m3.conservation_drifts)
	fmt.sbprintf(&b, "    \"mp3_pass\": %s\n", bstr(rep.m3.mp3_pass))
	strings.write_string(&b, "  },\n")

	// M4
	strings.write_string(&b, "  \"m4\": {\n")
	fmt.sbprintf(&b, "    \"cancer_seed_cells\": %d,\n", rep.m4.cancer_seed_cells)
	fmt.sbprintf(&b, "    \"cancer_seed_pct_x10\": %d,\n", rep.m4.cancer_seed_pct_x10)
	fmt.sbprintf(&b, "    \"meta_cancer_final\": %d,\n", rep.m4.meta_cancer_final)
	fmt.sbprintf(&b, "    \"meta_cancer_peak\": %d,\n", rep.m4.meta_cancer_peak)
	fmt.sbprintf(&b, "    \"meta_heal_writes\": %d,\n", rep.m4.meta_heal_writes)
	fmt.sbprintf(&b, "    \"meta_infect_writes\": %d,\n", rep.m4.meta_infect_writes)
	fmt.sbprintf(&b, "    \"meta_store_all_exec\": %d,\n", rep.m4.meta_store_all_exec)
	fmt.sbprintf(&b, "    \"meta_hand_blocks\": %d,\n", rep.m4.meta_hand_blocks)
	fmt.sbprintf(&b, "    \"meta_t1_retention_pm\": %d,\n", rep.m4.meta_t1_retention_pm)
	fmt.sbprintf(&b, "    \"meta_ticks_to_heal\": %d,\n", rep.m4.meta_ticks_to_heal)
	fmt.sbprintf(&b, "    \"b3_cancer_final\": %d,\n", rep.m4.b3_cancer_final)
	fmt.sbprintf(&b, "    \"b3_t1_retention_pm\": %d,\n", rep.m4.b3_t1_retention_pm)
	fmt.sbprintf(&b, "    \"b3_bleed_events\": %d,\n", rep.m4.b3_bleed_events)
	fmt.sbprintf(&b, "    \"b3_store_all_exec\": %d,\n", rep.m4.b3_store_all_exec)
	fmt.sbprintf(&b, "    \"b4_cancer_final\": %d,\n", rep.m4.b4_cancer_final)
	fmt.sbprintf(&b, "    \"b4_cancer_peak\": %d,\n", rep.m4.b4_cancer_peak)
	fmt.sbprintf(&b, "    \"b4_t1_retention_pm\": %d,\n", rep.m4.b4_t1_retention_pm)
	fmt.sbprintf(&b, "    \"b4_infect_writes\": %d,\n", rep.m4.b4_infect_writes)
	fmt.sbprintf(&b, "    \"conservation_drifts\": %d,\n", rep.m4.conservation_drifts)
	fmt.sbprintf(&b, "    \"mp4_pass\": %s\n", bstr(rep.m4.mp4_pass))
	strings.write_string(&b, "  },\n")

	// M5
	strings.write_string(&b, "  \"m5\": {\n")
	fmt.sbprintf(&b, "    \"outlier_pct_x10\": %d,\n", rep.m5.outlier_pct_x10)
	fmt.sbprintf(&b, "    \"meta_extra_guards\": %d,\n", rep.m5.meta_extra_guards)
	fmt.sbprintf(&b, "    \"meta_quarantined\": %d,\n", rep.m5.meta_quarantined)
	fmt.sbprintf(&b, "    \"meta_guard_rejected\": %d,\n", rep.m5.meta_guard_rejected)
	fmt.sbprintf(&b, "    \"meta_clean_acc_pm\": %d,\n", rep.m5.meta_clean_acc_pm)
	fmt.sbprintf(&b, "    \"norent_extra_guards\": %d,\n", rep.m5.norent_extra_guards)
	fmt.sbprintf(&b, "    \"norent_guard_tightens\": %d,\n", rep.m5.norent_guard_tightens)
	fmt.sbprintf(&b, "    \"norent_clean_acc_pm\": %d,\n", rep.m5.norent_clean_acc_pm)
	fmt.sbprintf(&b, "    \"conservation_drifts\": %d,\n", rep.m5.conservation_drifts)
	fmt.sbprintf(&b, "    \"mp5_pass\": %s\n", bstr(rep.m5.mp5_pass))
	strings.write_string(&b, "  },\n")

	// M6
	strings.write_string(&b, "  \"m6\": {\n")
	fmt.sbprintf(&b, "    \"corrupt_cells_seed\": %d,\n", rep.m6.corrupt_cells_seed)
	fmt.sbprintf(&b, "    \"corrupt_witness_seed\": %d,\n", rep.m6.corrupt_witness_seed)
	fmt.sbprintf(&b, "    \"final_cancer_cells\": %d,\n", rep.m6.final_cancer_cells)
	fmt.sbprintf(&b, "    \"final_healthy_cells\": %d,\n", rep.m6.final_healthy_cells)
	fmt.sbprintf(&b, "    \"recovery_succeeded\": %s,\n", bstr(rep.m6.recovery_succeeded))
	fmt.sbprintf(&b, "    \"false_certification\": %s,\n", bstr(rep.m6.false_certification))
	fmt.sbprintf(&b, "    \"conservation_drifts\": %d,\n", rep.m6.conservation_drifts)
	fmt.sbprintf(&b, "    \"mp6_pass\": %s\n", bstr(rep.m6.mp6_pass))
	strings.write_string(&b, "  }\n")

	strings.write_string(&b, "}\n")

	ok := os.write_entire_file(out_path, transmute([]u8)strings.to_string(b))
	if ok != nil {
		fmt.eprintfln("ERROR writing %s: %v", out_path, ok)
		os.exit(1)
	}
	fmt.printfln(
		"METACHIMERA-A001 core=%d/%d drifts=%d M1=%s M2=%s M3=%s M4=%s M5=%s M6=%s ALL=%s",
		rep.core_size_bytes,
		rep.budget_bytes,
		rep.total_drifts,
		bstr(rep.m1.mp1_pass),
		bstr(rep.m2.mp2_pass),
		bstr(rep.m3.mp3_pass),
		bstr(rep.m4.mp4_pass),
		bstr(rep.m5.mp5_pass),
		bstr(rep.m6.mp6_pass),
		bstr(rep.all_mp_pass),
	)
}
