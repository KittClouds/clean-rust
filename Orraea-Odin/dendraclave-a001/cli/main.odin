package main

import "core:fmt"
import "core:os"
import "core:strings"
import dc "../src"

write_bool :: proc(b: ^strings.Builder, v: bool) {
	if v {
		strings.write_string(b, "true")
	} else {
		strings.write_string(b, "false")
	}
}

build_json_report :: proc(rep: ^dc.Full_Report) -> string {
	b: strings.Builder
	strings.builder_init(&b)

	strings.write_string(&b, "{\n")
	fmt.sbprintf(&b, "  \"organism\": \"DENDRACLAVE-A001\",\n")
	fmt.sbprintf(&b, "  \"core_bytes\": %d,\n", rep.core_bytes)
	fmt.sbprintf(&b, "  \"passed_cnt\": %d,\n", rep.passed_cnt)
	strings.write_string(&b, "  \"all_ok\": ")
	write_bool(&b, rep.all_ok)
	strings.write_string(&b, ",\n")
	fmt.sbprintf(&b, "  \"origin_root\": \"0x%016x\",\n", rep.origin_root)

	// D01
	strings.write_string(&b, "  \"d01\": ")
	strings.write_string(&b, "{\n")
	strings.write_string(&b, "    \"ok\": ")
	write_bool(&b, rep.d01.ok)
	strings.write_string(&b, ",\n")
	fmt.sbprintf(&b, "    \"d1_t0_unrestricted\": %d,\n", rep.d01.d1_t0_unrestricted)
	fmt.sbprintf(&b, "    \"d1_t0_invertible\": %d,\n", rep.d01.d1_t0_invertible)
	fmt.sbprintf(&b, "    \"d2_t1_unrestricted\": %d,\n", rep.d01.d2_t1_unrestricted)
	fmt.sbprintf(&b, "    \"d2_t1_invertible\": %d,\n", rep.d01.d2_t1_invertible)
	fmt.sbprintf(&b, "    \"d2_t1_enumerated\": %d,\n", rep.d01.d2_t1_enumerated)
	strings.write_string(&b, "    \"d2_t1_repeat_unchanged\": ")
	write_bool(&b, rep.d01.d2_t1_repeat_unchanged)
	strings.write_string(&b, ",\n")
	fmt.sbprintf(&b, "    \"d2_full_unrestricted\": %d,\n", rep.d01.d2_full_unrestricted)
	fmt.sbprintf(&b, "    \"d2_full_invertible\": %d,\n", rep.d01.d2_full_invertible)
	strings.write_string(&b, "    \"d2_full_exact_recovered\": ")
	write_bool(&b, rep.d01.d2_full_exact_recovered)
	strings.write_string(&b, ",\n")
	fmt.sbprintf(&b, "    \"d3_t2_unrestricted\": %d,\n", rep.d01.d3_t2_unrestricted)
	fmt.sbprintf(&b, "    \"d3_t2_invertible\": %d,\n", rep.d01.d3_t2_invertible)
	strings.write_string(&b, "    \"d3_full_exact_recovered\": ")
	write_bool(&b, rep.d01.d3_full_exact_recovered)
	strings.write_string(&b, ",\n")
	fmt.sbprintf(&b, "    \"d6_t4_unrestricted\": %d,\n", rep.d01.d6_t4_unrestricted)
	fmt.sbprintf(&b, "    \"d6_t4_invertible\": %d,\n", rep.d01.d6_t4_invertible)
	strings.write_string(&b, "    \"d6_full_exact_recovered\": ")
	write_bool(&b, rep.d01.d6_full_exact_recovered)
	strings.write_string(&b, ",\n")
	fmt.sbprintf(&b, "    \"trap_d2_rank_dx\": %d,\n", rep.d01.trap_d2_rank_dx)
	fmt.sbprintf(&b, "    \"trap_d2_rank_dy\": %d,\n", rep.d01.trap_d2_rank_dy)
	strings.write_string(&b, "    \"trap_d2_ker_l_equal\": ")
	write_bool(&b, rep.d01.trap_d2_ker_l_equal)
	strings.write_string(&b, ",\n")
	strings.write_string(&b, "    \"trap_d2_rejected\": ")
	write_bool(&b, rep.d01.trap_d2_rejected)
	strings.write_string(&b, ",\n")
	fmt.sbprintf(&b, "    \"trap_d3_rank_dx\": %d,\n", rep.d01.trap_d3_rank_dx)
	fmt.sbprintf(&b, "    \"trap_d3_rank_dy\": %d,\n", rep.d01.trap_d3_rank_dy)
	strings.write_string(&b, "    \"trap_d3_rejected\": ")
	write_bool(&b, rep.d01.trap_d3_rejected)
	strings.write_string(&b, ",\n")
	strings.write_string(&b, "    \"trap_proj_affine_ok\": ")
	write_bool(&b, rep.d01.trap_proj_affine_ok)
	strings.write_string(&b, ",\n")
	strings.write_string(&b, "    \"trap_proj_inv_rejected\": ")
	write_bool(&b, rep.d01.trap_proj_inv_rejected)
	strings.write_string(&b, "\n  },\n")

	// D02
	strings.write_string(&b, "  \"d02\": ")
	strings.write_string(&b, "{\n")
	strings.write_string(&b, "    \"ok\": ")
	write_bool(&b, rep.d02.ok)
	strings.write_string(&b, ",\n")
	fmt.sbprintf(&b, "    \"agl2_total_maps\": %d,\n", rep.d02.agl2_total_maps)
	fmt.sbprintf(&b, "    \"agl2_total_pairs\": %d,\n", rep.d02.agl2_total_pairs)
	fmt.sbprintf(&b, "    \"unlinked_families_surviving\": %d,\n", rep.d02.unlinked_families_surviving)
	fmt.sbprintf(&b, "    \"unlinked_forced_bit_mask\": %d,\n", rep.d02.unlinked_forced_bit_mask)
	fmt.sbprintf(&b, "    \"unlinked_false_singletons\": %d,\n", rep.d02.unlinked_false_singletons)
	fmt.sbprintf(&b, "    \"linked_a_families_surviving\": %d,\n", rep.d02.linked_a_families_surviving)
	strings.write_string(&b, "    \"linked_a_identified_true\": ")
	write_bool(&b, rep.d02.linked_a_identified_true)
	strings.write_string(&b, ",\n")
	fmt.sbprintf(&b, "    \"linked_b_families_surviving\": %d,\n", rep.d02.linked_b_families_surviving)
	strings.write_string(&b, "    \"linked_b_identified_true\": ")
	write_bool(&b, rep.d02.linked_b_identified_true)
	strings.write_string(&b, ",\n")
	fmt.sbprintf(&b, "    \"deficient_families\": %d,\n", rep.d02.deficient_families)
	fmt.sbprintf(&b, "    \"deficient_false_singletons\": %d,\n", rep.d02.deficient_false_singletons)
	fmt.sbprintf(&b, "    \"full_frame_families\": %d,\n", rep.d02.full_frame_families)
	fmt.sbprintf(&b, "    \"oracle_labelled_ops\": %d,\n", rep.d02.oracle_labelled_ops)
	fmt.sbprintf(&b, "    \"unlabelled_discovery_ops\": %d,\n", rep.d02.unlabelled_discovery_ops)
	fmt.sbprintf(&b, "    \"inconsistent_verdict\": %d,\n", rep.d02.inconsistent_verdict)
	fmt.sbprintf(&b, "    \"inconsistent_families\": %d,\n", rep.d02.inconsistent_families)
	fmt.sbprintf(&b, "    \"stationary_silent_regimes\": %d,\n", rep.d02.stationary_silent_regimes)
	fmt.sbprintf(&b, "    \"stationary_epochs_count\": %d\n", rep.d02.stationary_epochs_count)
	strings.write_string(&b, "  },\n")

	// D03
	strings.write_string(&b, "  \"d03\": ")
	strings.write_string(&b, "{\n")
	strings.write_string(&b, "    \"ok\": ")
	write_bool(&b, rep.d03.ok)
	strings.write_string(&b, ",\n")
	fmt.sbprintf(&b, "    \"dim\": %d,\n", rep.d03.dim)
	fmt.sbprintf(&b, "    \"num_generators\": %d,\n", rep.d03.num_generators)
	fmt.sbprintf(&b, "    \"unseen_branch_count\": %d,\n", rep.d03.unseen_branch_count)
	fmt.sbprintf(&b, "    \"total_domain_states\": %d,\n", rep.d03.total_domain_states)
	fmt.sbprintf(&b, "    \"unseen_preds_tested\": %d,\n", rep.d03.unseen_preds_tested)
	fmt.sbprintf(&b, "    \"unseen_preds_exact\": %d,\n", rep.d03.unseen_preds_exact)
	fmt.sbprintf(&b, "    \"dendra_train_obs\": %d,\n", rep.d03.dendra_train_obs)
	fmt.sbprintf(&b, "    \"baseline_train_obs\": %d,\n", rep.d03.baseline_train_obs)
	fmt.sbprintf(&b, "    \"dendra_acq_ops\": %d,\n", rep.d03.dendra_acq_ops)
	fmt.sbprintf(&b, "    \"dendra_compose_ops\": %d,\n", rep.d03.dendra_compose_ops)
	fmt.sbprintf(&b, "    \"dendra_total_ops\": %d,\n", rep.d03.dendra_total_ops)
	fmt.sbprintf(&b, "    \"baseline_total_ops\": %d,\n", rep.d03.baseline_total_ops)
	fmt.sbprintf(&b, "    \"ops_reduction_pm\": %d,\n", rep.d03.ops_reduction_pm)
	strings.write_string(&b, "    \"ops_le_half\": ")
	write_bool(&b, rep.d03.ops_le_half)
	strings.write_string(&b, ",\n")
	fmt.sbprintf(&b, "    \"chronicle_events_train\": %d,\n", rep.d03.chronicle_events_train)
	fmt.sbprintf(&b, "    \"chronicle_events_after_v\": %d,\n", rep.d03.chronicle_events_after_v)
	strings.write_string(&b, "    \"hypotheses_separated\": ")
	write_bool(&b, rep.d03.hypotheses_separated)
	strings.write_string(&b, ",\n")
	fmt.sbprintf(&b, "    \"raw_dense_bytes\": %d,\n", rep.d03.raw_dense_bytes)
	fmt.sbprintf(&b, "    \"raw_pair_bytes\": %d,\n", rep.d03.raw_pair_bytes)
	fmt.sbprintf(&b, "    \"dendra_charged_bytes\": %d,\n", rep.d03.dendra_charged_bytes)
	fmt.sbprintf(&b, "    \"compress_dense_x100\": %d,\n", rep.d03.compress_dense_x100)
	fmt.sbprintf(&b, "    \"compress_pair_x100\": %d,\n", rep.d03.compress_pair_x100)
	strings.write_string(&b, "    \"compress_ge_4x\": ")
	write_bool(&b, rep.d03.compress_ge_4x)
	strings.write_string(&b, "\n  },\n")

	// D04
	strings.write_string(&b, "  \"d04\": ")
	strings.write_string(&b, "{\n")
	strings.write_string(&b, "    \"ok\": ")
	write_bool(&b, rep.d04.ok)
	strings.write_string(&b, ",\n")
	fmt.sbprintf(&b, "    \"rewind_steps_tested\": %d,\n", rep.d04.rewind_steps_tested)
	fmt.sbprintf(&b, "    \"rewind_steps_exact\": %d,\n", rep.d04.rewind_steps_exact)
	strings.write_string(&b, "    \"composite_state_exact\": ")
	write_bool(&b, rep.d04.composite_state_exact)
	strings.write_string(&b, ",\n")
	strings.write_string(&b, "    \"composite_factor_ambiguous\": ")
	write_bool(&b, rep.d04.composite_factor_ambiguous)
	strings.write_string(&b, ",\n")
	fmt.sbprintf(&b, "    \"proj2_fiber_size\": %d,\n", rep.d04.proj2_fiber_size)
	fmt.sbprintf(&b, "    \"proj2_expected_size\": %d,\n", rep.d04.proj2_expected_size)
	fmt.sbprintf(&b, "    \"proj4_fiber_size\": %d,\n", rep.d04.proj4_fiber_size)
	fmt.sbprintf(&b, "    \"proj4_expected_size\": %d,\n", rep.d04.proj4_expected_size)
	fmt.sbprintf(&b, "    \"fabricated_unique_preds\": %d,\n", rep.d04.fabricated_unique_preds)
	fmt.sbprintf(&b, "    \"unreachable2_fiber_size\": %d,\n", rep.d04.unreachable2_fiber_size)
	fmt.sbprintf(&b, "    \"unreachable4_fiber_size\": %d,\n", rep.d04.unreachable4_fiber_size)
	strings.write_string(&b, "    \"chron2_restored_exact\": ")
	write_bool(&b, rep.d04.chron2_restored_exact)
	strings.write_string(&b, ",\n")
	strings.write_string(&b, "    \"chron2_credited_chronicle\": ")
	write_bool(&b, rep.d04.chron2_credited_chronicle)
	strings.write_string(&b, ",\n")
	fmt.sbprintf(&b, "    \"chron2_bits_used\": %d,\n", rep.d04.chron2_bits_used)
	strings.write_string(&b, "    \"chron4_restored_exact\": ")
	write_bool(&b, rep.d04.chron4_restored_exact)
	strings.write_string(&b, ",\n")
	strings.write_string(&b, "    \"chron4_credited_chronicle\": ")
	write_bool(&b, rep.d04.chron4_credited_chronicle)
	strings.write_string(&b, ",\n")
	fmt.sbprintf(&b, "    \"chron4_bits_used\": %d,\n", rep.d04.chron4_bits_used)
	fmt.sbprintf(&b, "    \"collision_state_fiber_size\": %d,\n", rep.d04.collision_state_fiber_size)
	strings.write_string(&b, "    \"collision_state_unique\": ")
	write_bool(&b, rep.d04.collision_state_unique)
	strings.write_string(&b, ",\n")
	fmt.sbprintf(&b, "    \"collision_gen_matches\": %d,\n", rep.d04.collision_gen_matches)
	strings.write_string(&b, "    \"collision_event_unique\": ")
	write_bool(&b, rep.d04.collision_event_unique)
	strings.write_string(&b, ",\n")
	fmt.sbprintf(&b, "    \"converse_state_fiber_size\": %d,\n", rep.d04.converse_state_fiber_size)
	strings.write_string(&b, "    \"converse_branch_resolves_all\": ")
	write_bool(&b, rep.d04.converse_branch_resolves_all)
	strings.write_string(&b, ",\n")
	fmt.sbprintf(&b, "    \"score_state_pm\": %d,\n", rep.d04.score_state_pm)
	fmt.sbprintf(&b, "    \"score_gen_seq_pm\": %d,\n", rep.d04.score_gen_seq_pm)
	fmt.sbprintf(&b, "    \"score_branch_prov_pm\": %d\n", rep.d04.score_branch_prov_pm)
	strings.write_string(&b, "  },\n")

	// D05
	strings.write_string(&b, "  \"d05\": ")
	strings.write_string(&b, "{\n")
	strings.write_string(&b, "    \"ok\": ")
	write_bool(&b, rep.d05.ok)
	strings.write_string(&b, ",\n")
	fmt.sbprintf(&b, "    \"refute_cert_threshold\": %d,\n", rep.d05.refute_cert_threshold)
	fmt.sbprintf(&b, "    \"noise_ticks_injected\": %d,\n", rep.d05.noise_ticks_injected)
	fmt.sbprintf(&b, "    \"quarantined_noise\": %d,\n", rep.d05.quarantined_noise)
	fmt.sbprintf(&b, "    \"spurious_forks\": %d,\n", rep.d05.spurious_forks)
	fmt.sbprintf(&b, "    \"certified_forks\": %d,\n", rep.d05.certified_forks)
	fmt.sbprintf(&b, "    \"total_epochs_created\": %d,\n", rep.d05.total_epochs_created)
	fmt.sbprintf(&b, "    \"epoch_a_learn_ops\": %d,\n", rep.d05.epoch_a_learn_ops)
	fmt.sbprintf(&b, "    \"epoch_b_learn_ops\": %d,\n", rep.d05.epoch_b_learn_ops)
	fmt.sbprintf(&b, "    \"resurrect_relearn_ops\": %d,\n", rep.d05.resurrect_relearn_ops)
	fmt.sbprintf(&b, "    \"resurrected_epoch_id\": %d,\n", rep.d05.resurrected_epoch_id)
	fmt.sbprintf(&b, "    \"epoch_a_pre_exact\": %d,\n", rep.d05.epoch_a_pre_exact)
	fmt.sbprintf(&b, "    \"epoch_a_pre_total\": %d,\n", rep.d05.epoch_a_pre_total)
	fmt.sbprintf(&b, "    \"epoch_b_exact\": %d,\n", rep.d05.epoch_b_exact)
	fmt.sbprintf(&b, "    \"epoch_b_total\": %d,\n", rep.d05.epoch_b_total)
	fmt.sbprintf(&b, "    \"epoch_a_post_exact\": %d,\n", rep.d05.epoch_a_post_exact)
	fmt.sbprintf(&b, "    \"epoch_a_post_total\": %d,\n", rep.d05.epoch_a_post_total)
	strings.write_string(&b, "    \"epoch_a_archive_intact\": ")
	write_bool(&b, rep.d05.epoch_a_archive_intact)
	strings.write_string(&b, ",\n")
	fmt.sbprintf(&b, "    \"chronicle_events_total\": %d\n", rep.d05.chronicle_events_total)
	strings.write_string(&b, "  },\n")

	// D06
	strings.write_string(&b, "  \"d06\": ")
	strings.write_string(&b, "{\n")
	strings.write_string(&b, "    \"ok\": ")
	write_bool(&b, rep.d06.ok)
	strings.write_string(&b, ",\n")
	fmt.sbprintf(&b, "    \"dim\": %d,\n", rep.d06.dim)
	fmt.sbprintf(&b, "    \"domain_size\": %d,\n", rep.d06.domain_size)
	strings.write_string(&b, "    \"affine_certified\": ")
	write_bool(&b, rep.d06.affine_certified)
	strings.write_string(&b, ",\n")
	fmt.sbprintf(&b, "    \"false_certifications\": %d,\n", rep.d06.false_certifications)
	strings.write_string(&b, "    \"degraded_to_chronicle\": ")
	write_bool(&b, rep.d06.degraded_to_chronicle)
	strings.write_string(&b, ",\n")
	fmt.sbprintf(&b, "    \"chronicle_exact_recall\": %d,\n", rep.d06.chronicle_exact_recall)
	fmt.sbprintf(&b, "    \"raw_dense_bytes\": %d,\n", rep.d06.raw_dense_bytes)
	fmt.sbprintf(&b, "    \"raw_pair_bytes\": %d,\n", rep.d06.raw_pair_bytes)
	fmt.sbprintf(&b, "    \"chronicle_charged_bytes\": %d,\n", rep.d06.chronicle_charged_bytes)
	fmt.sbprintf(&b, "    \"compress_dense_x100\": %d,\n", rep.d06.compress_dense_x100)
	fmt.sbprintf(&b, "    \"compress_pair_x100\": %d,\n", rep.d06.compress_pair_x100)
	strings.write_string(&b, "    \"honest_incompressible_lt1\": ")
	write_bool(&b, rep.d06.honest_incompressible_lt1)
	strings.write_string(&b, "\n  }\n")

	strings.write_string(&b, "}\n")
	return strings.to_string(b)
}

main :: proc() {
	json_path := ""
	args := os.args
	for i := 1; i < len(args); i += 1 {
		if args[i] == "--json" && i + 1 < len(args) {
			json_path = args[i + 1]
			i += 1
		}
	}

	core := new(dc.Dendraclave_Core)
	defer free(core)

	rep := dc.run_all_crucibles(core)

	fmt.printf("DENDRACLAVE-A001 · Core=%d B (<=65536 B) · Passed=%d/6 · OriginRoot=0x%016x\n",
		rep.core_bytes, rep.passed_cnt, rep.origin_root)
	fmt.printf("  D01 (MinWitness+KerL):   ok=%v  d1=(%d,%d) d2_t1=(%d,%d,enum=%d) d6_t4=(%d,%d) trap_d2_rej=%v trap_d3_rej=%v\n",
		rep.d01.ok, rep.d01.d1_t0_unrestricted, rep.d01.d1_t0_invertible,
		rep.d01.d2_t1_unrestricted, rep.d01.d2_t1_invertible, rep.d01.d2_t1_enumerated,
		rep.d01.d6_t4_unrestricted, rep.d01.d6_t4_invertible, rep.d01.trap_d2_rejected, rep.d01.trap_d3_rejected)
	fmt.printf("  D02 (SwitchedTwins):     ok=%v  unlinked=%d(fmask=0b%02b,false=%d) linkedA=%d(%v) linkedB=%d(%v) incon_v=%d(silent=%d)\n",
		rep.d02.ok, rep.d02.unlinked_families_surviving, rep.d02.unlinked_forced_bit_mask,
		rep.d02.unlinked_false_singletons, rep.d02.linked_a_families_surviving, rep.d02.linked_a_identified_true,
		rep.d02.linked_b_families_surviving, rep.d02.linked_b_identified_true,
		rep.d02.inconsistent_verdict, rep.d02.stationary_silent_regimes)
	fmt.printf("  D03 (TemporalTransfer):  ok=%v  unseen=%d/%d  ops=%d vs %d (-%d pm)  bytes=%d vs %d/%d (%d.%02dx / %d.%02dx)\n",
		rep.d03.ok, rep.d03.unseen_preds_exact, rep.d03.unseen_preds_tested,
		rep.d03.dendra_total_ops, rep.d03.baseline_total_ops, rep.d03.ops_reduction_pm,
		rep.d03.dendra_charged_bytes, rep.d03.raw_dense_bytes, rep.d03.raw_pair_bytes,
		rep.d03.compress_dense_x100 / 100, rep.d03.compress_dense_x100 % 100,
		rep.d03.compress_pair_x100 / 100, rep.d03.compress_pair_x100 % 100)
	fmt.printf("  D04 (Rewind+Fibers):     ok=%v  rev=%d/%d  proj2=%d proj4=%d fab=%d unr=(%d,%d) chron=(%d,%d bits) col=(st=%d,gen=%d)\n",
		rep.d04.ok, rep.d04.rewind_steps_exact, rep.d04.rewind_steps_tested,
		rep.d04.proj2_fiber_size, rep.d04.proj4_fiber_size, rep.d04.fabricated_unique_preds,
		rep.d04.unreachable2_fiber_size, rep.d04.unreachable4_fiber_size,
		rep.d04.chron2_bits_used, rep.d04.chron4_bits_used,
		rep.d04.collision_state_fiber_size, rep.d04.collision_gen_matches)
	fmt.printf("  D05 (EpochForking A-B-A):ok=%v  noise=%d/%d spurious=%d forks=%d epochs=%d res_id=%d res_ops=%d intact=%v\n",
		rep.d05.ok, rep.d05.quarantined_noise, rep.d05.noise_ticks_injected,
		rep.d05.spurious_forks, rep.d05.certified_forks, rep.d05.total_epochs_created,
		rep.d05.resurrected_epoch_id, rep.d05.resurrect_relearn_ops, rep.d05.epoch_a_archive_intact)
	fmt.printf("  D06 (Incompressible):    ok=%v  affine_cert=%v false=%d recall=%d/64 bytes=%d vs %d/%d (%d.%02dx / %d.%02dx)\n",
		rep.d06.ok, rep.d06.affine_certified, rep.d06.false_certifications,
		rep.d06.chronicle_exact_recall, rep.d06.chronicle_charged_bytes,
		rep.d06.raw_dense_bytes, rep.d06.raw_pair_bytes,
		rep.d06.compress_dense_x100 / 100, rep.d06.compress_dense_x100 % 100,
		rep.d06.compress_pair_x100 / 100, rep.d06.compress_pair_x100 % 100)

	if len(json_path) > 0 {
		js := build_json_report(&rep)
		defer delete(js)
		w_err := os.write_entire_file(json_path, transmute([]u8)js)
		if w_err != nil {
			fmt.eprintf("Failed to write JSON report to %s: %v\n", json_path, w_err)
			os.exit(1)
		}
	}

	if !rep.all_ok {
		os.exit(1)
	}
}
