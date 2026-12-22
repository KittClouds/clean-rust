package main

import "core:fmt"
import "core:os"
import "core:strings"
import nb "../src"

bet_verdict_str :: proc(v: nb.Bet_Verdict) -> string {
	switch v {
	case .PASS:          return "PASS"
	case .FAIL_HONEST:   return "FAIL_HONEST"
	case .BOUNDED_MIXED: return "BOUNDED_MIXED"
	}
	return "UNKNOWN"
}

main :: proc() {
	out_path  := "G:/nullarbor-target/NB-A02-RECEIPT.json"
	bets_path := "G:/nullarbor-target/NB-A02-BETS-LEDGER.json"
	cold_g1   := "G:/nullarbor-target/nb3-g1-cold"
	cold_g6   := "G:/nullarbor-target/nb3-g6-cold"
	for i := 1; i < len(os.args); i += 1 {
		if os.args[i] == "--out" && i + 1 < len(os.args) {
			out_path = os.args[i + 1]; i += 1
		} else if os.args[i] == "--bets" && i + 1 < len(os.args) {
			bets_path = os.args[i + 1]; i += 1
		} else if os.args[i] == "--cold-g1" && i + 1 < len(os.args) {
			cold_g1 = os.args[i + 1]; i += 1
		} else if os.args[i] == "--cold-g6" && i + 1 < len(os.args) {
			cold_g6 = os.args[i + 1]; i += 1
		}
	}

	g1 := nb.run_nb3_g1_carryover(cold_g1)
	lc := nb.run_nb3_01_living_cave()
	ac := nb.run_nb3_02_acoustics()
	ml := nb.run_nb3_03_molting(cold_g6)
	inh := nb.run_nb3_04_inheritance(lc, ac, ml)

	// Deterministic NB-A02-RECEIPT.json (strings.write_string for every brace!)
	sb := strings.builder_make()
	defer strings.builder_destroy(&sb)
	strings.write_string(&sb, "{\n")
	strings.write_string(&sb, "  \"schema\": \"nullarbor-nb-a02-receipt-v1\",\n")
	strings.write_string(&sb, "  \"campaign\": \"ginger-kitsune-odin-lab-v01\",\n")
	strings.write_string(&sb, "  \"attempt\": \"nullarbor-nb-a02\",\n")
	strings.write_string(&sb, "  \"parent_attempt\": \"nullarbor-nb-a01\",\n")
	strings.write_string(&sb, "  \"owner_go_pin\": \"owner-go-nullarbor-nb-a02-camp3-living-cave-acoustics-certified-molting-v01\",\n")
	strings.write_string(&sb, "  \"status\": \"completed\",\n")
	strings.write_string(&sb, "  \"authority\": \"proposed\",\n")
	strings.write_string(&sb, "  \"scientific_qualification\": \"HOLD\",\n")
	strings.write_string(&sb, "  \"zero_float_hot_paths\": true,\n")

	strings.write_string(&sb, "  \"nb3_g1_carryover\": {\n")
	fmt.sbprintf(&sb, "    \"twins_depths_1_4_split\": %d,\n", g1.twins_depths_1_4_split)
	fmt.sbprintf(&sb, "    \"o_raw_inseparable_twins\": %d,\n", g1.o_raw_inseparable_twins)
	fmt.sbprintf(&sb, "    \"o_veto_restraint_witness\": %d,\n", g1.o_veto_restraint_witness)
	fmt.sbprintf(&sb, "    \"immediate_plastic_scars\": %d,\n", g1.immediate_plastic_scars)
	fmt.sbprintf(&sb, "    \"cumulative_invis_scars\": %d,\n", g1.cumulative_invis_scars)
	fmt.sbprintf(&sb, "    \"oneshot_invis_scars\": %d,\n", g1.oneshot_invis_scars)
	fmt.sbprintf(&sb, "    \"near_fusion_aborts\": %d,\n", g1.near_fusion_aborts)
	fmt.sbprintf(&sb, "    \"fused_pitons\": %d,\n", g1.fused_pitons)
	strings.write_string(&sb, "    \"whisper_curve\": [\n")
	for pt, idx in g1.whisper_curve {
		comma := "," if idx < 2 else ""
		strings.write_string(&sb, "      {")
		fmt.sbprintf(&sb, "\"noise_pct\": %d, \"trials\": %d, \"false_merges\": %d, \"contested_abstain\": %d, \"probe_overhead\": %d",
			pt.noise_pct, pt.trials, pt.false_merges, pt.contested_abstain, pt.probe_overhead)
		strings.write_string(&sb, "}")
		strings.write_string(&sb, comma)
		strings.write_string(&sb, "\n")
	}
	strings.write_string(&sb, "    ],\n")
	fmt.sbprintf(&sb, "    \"unseen_caves_count\": %d,\n", g1.unseen_caves_count)
	fmt.sbprintf(&sb, "    \"unseen_min_coverage_pct\": %d,\n", g1.unseen_min_coverage_pct)
	fmt.sbprintf(&sb, "    \"unseen_perm_mismatches\": %d,\n", g1.unseen_perm_mismatches)
	fmt.sbprintf(&sb, "    \"unseen_physical_trips\": %d,\n", g1.unseen_physical_trips)
	fmt.sbprintf(&sb, "    \"cold_h_reopen_payload\": %d,\n", g1.cold_h_reopen_payload)
	fmt.sbprintf(&sb, "    \"cold_h_replay_exact\": %t\n", g1.cold_h_replay_exact)
	strings.write_string(&sb, "  },\n")

	strings.write_string(&sb, "  \"nb3_01_living_cave\": {\n")
	fmt.sbprintf(&sb, "    \"soundness_stale_commits\": %d,\n", lc.soundness_stale_commits)
	fmt.sbprintf(&sb, "    \"soundness_false_survivals\": %d,\n", lc.soundness_false_survivals)
	fmt.sbprintf(&sb, "    \"soundness_oracle_mismatches\": %d,\n", lc.soundness_oracle_mismatches)
	fmt.sbprintf(&sb, "    \"blocker_truncation_latched\": %t,\n", lc.blocker_truncation_latched)
	fmt.sbprintf(&sb, "    \"correlated_ab_collapsed\": %t,\n", lc.correlated_ab_collapsed)
	fmt.sbprintf(&sb, "    \"tactile_c_survived\": %t,\n", lc.tactile_c_survived)
	fmt.sbprintf(&sb, "    \"baffle_dropped_acoustic_a\": %t,\n", lc.baffle_dropped_acoustic_a)
	fmt.sbprintf(&sb, "    \"baffle_preserved_walls_1_3\": %t,\n", lc.baffle_preserved_walls_1_3)
	fmt.sbprintf(&sb, "    \"silent_mutation_localized\": %t,\n", lc.silent_mutation_localized)
	fmt.sbprintf(&sb, "    \"c_exp_elastic\": %d,\n", lc.c_exp_elastic)
	fmt.sbprintf(&sb, "    \"c_exp_cold\": %d,\n", lc.c_exp_cold)
	fmt.sbprintf(&sb, "    \"deceptive_g2p_caught\": %t,\n", lc.deceptive_g2p_caught)
	fmt.sbprintf(&sb, "    \"gen_fence_rejected_stale\": %t\n", lc.gen_fence_rejected_stale)
	strings.write_string(&sb, "  },\n")

	strings.write_string(&sb, "  \"nb3_02_acoustics\": {\n")
	fmt.sbprintf(&sb, "    \"overflow_refused\": %t,\n", ac.overflow_refused)
	fmt.sbprintf(&sb, "    \"rank_exact_r3\": %t,\n", ac.rank_exact_r3)
	fmt.sbprintf(&sb, "    \"rank_lower_bound_encl\": %t,\n", ac.rank_lower_bound_encl)
	fmt.sbprintf(&sb, "    \"sensor_drift_attributed\": %t,\n", ac.sensor_drift_attributed)
	fmt.sbprintf(&sb, "    \"wall_motion_attributed\": %t,\n", ac.wall_motion_attributed)
	fmt.sbprintf(&sb, "    \"confounded_unresolved\": %t,\n", ac.confounded_unresolved)
	fmt.sbprintf(&sb, "    \"delayed_clipping_caught\": %t,\n", ac.delayed_clipping_caught)
	fmt.sbprintf(&sb, "    \"delayed_clipping_t\": %d,\n", ac.delayed_clipping_t)
	fmt.sbprintf(&sb, "    \"abba_relax_floor_ticks\": %d,\n", ac.abba_relax_floor_ticks)
	fmt.sbprintf(&sb, "    \"linear_foil_false_trig\": %d,\n", ac.linear_foil_false_trig)
	fmt.sbprintf(&sb, "    \"volterra_d_act_found\": %d,\n", ac.volterra_d_act_found)
	fmt.sbprintf(&sb, "    \"fixed_d1_missed_fuses\": %d,\n", ac.fixed_d1_missed_fuses)
	fmt.sbprintf(&sb, "    \"cross_modal_acoust_splits\": %d,\n", ac.cross_modal_acoust_splits)
	fmt.sbprintf(&sb, "    \"cross_modal_touch_splits\": %d,\n", ac.cross_modal_touch_splits)
	fmt.sbprintf(&sb, "    \"arm_costs_A_B_C_D\": [%d, %d, %d, %d]\n", ac.arm_costs[0], ac.arm_costs[1], ac.arm_costs[2], ac.arm_costs[3])
	strings.write_string(&sb, "  },\n")

	strings.write_string(&sb, "  \"nb3_03_molting\": {\n")
	fmt.sbprintf(&sb, "    \"refinement_accepted\": %t,\n", ml.refinement_accepted)
	fmt.sbprintf(&sb, "    \"refinement_refused_drift\": %t,\n", ml.refinement_refused_drift)
	fmt.sbprintf(&sb, "    \"consolidation_accepted\": %t,\n", ml.consolidation_accepted)
	fmt.sbprintf(&sb, "    \"false_collapse_refused\": %t,\n", ml.false_collapse_refused)
	fmt.sbprintf(&sb, "    \"cone_violation_refused\": %t,\n", ml.cone_violation_refused)
	fmt.sbprintf(&sb, "    \"reorg_false_merges\": %d,\n", ml.reorg_false_merges)
	fmt.sbprintf(&sb, "    \"sequential_molts\": %d,\n", ml.sequential_molts)
	fmt.sbprintf(&sb, "    \"gen_h0_ok\": %t,\n", ml.gen_h0_ok)
	fmt.sbprintf(&sb, "    \"gen_h1_ok\": %t,\n", ml.gen_h1_ok)
	fmt.sbprintf(&sb, "    \"gen_h32_plasticity_ok\": %t,\n", ml.gen_h32_plasticity_ok)
	fmt.sbprintf(&sb, "    \"resurrected_stale_handles\": %d,\n", ml.resurrected_stale_handles)
	fmt.sbprintf(&sb, "    \"cold_h_reopen_payload_bytes\": %d,\n", ml.cold_h_reopen_payload_bytes)
	fmt.sbprintf(&sb, "    \"cold_h_replay_exact\": %t,\n", ml.cold_h_replay_exact)
	fmt.sbprintf(&sb, "    \"mid_molt_crash_recovered\": %t,\n", ml.mid_molt_crash_recovered)
	fmt.sbprintf(&sb, "    \"mid_molt_corrupted_bytes\": %d,\n", ml.mid_molt_corrupted_bytes)
	fmt.sbprintf(&sb, "    \"max_live_handles\": %d\n", ml.max_live_handles)
	strings.write_string(&sb, "  },\n")

	strings.write_string(&sb, "  \"nb3_04_inheritance\": {\n")
	strings.write_string(&sb, "    \"related_shift\": {")
	fmt.sbprintf(&sb, "\"g_exp_net\": %d, \"g_cpu_net\": %d, \"stale_commits\": %d", inh.related_shift.g_exp_net, inh.related_shift.g_cpu_net, inh.related_shift.stale_commits)
	strings.write_string(&sb, "},\n")
	strings.write_string(&sb, "    \"orthogonal_shift\": {")
	fmt.sbprintf(&sb, "\"g_exp_net\": %d, \"g_cpu_net\": %d, \"stale_commits\": %d", inh.orthogonal_shift.g_exp_net, inh.orthogonal_shift.g_cpu_net, inh.orthogonal_shift.stale_commits)
	strings.write_string(&sb, "}\n")
	strings.write_string(&sb, "  }\n")
	strings.write_string(&sb, "}\n")

	if os.write_entire_file(out_path, transmute([]u8)strings.to_string(sb)) != nil {
		fmt.eprintln("Failed writing receipt:", out_path)
		os.exit(4)
	}

	// Deterministic NB-A02-BETS-LEDGER.json
	bb := strings.builder_make()
	defer strings.builder_destroy(&bb)
	strings.write_string(&bb, "{\n")
	strings.write_string(&bb, "  \"schema\": \"nullarbor-nb-a02-bets-ledger-v1\",\n")
	strings.write_string(&bb, "  \"attempt\": \"nullarbor-nb-a02\",\n")
	strings.write_string(&bb, "  \"bets\": [\n")
	for b, idx in inh.bets {
		comma := "," if idx < 7 else ""
		strings.write_string(&bb, "    {\n")
		fmt.sbprintf(&bb, "      \"id\": \"%s\",\n", b.id)
		fmt.sbprintf(&bb, "      \"verdict\": \"%s\",\n", bet_verdict_str(b.verdict))
		fmt.sbprintf(&bb, "      \"claim\": %q,\n", b.claim)
		fmt.sbprintf(&bb, "      \"evidence\": %q\n", b.evidence)
		strings.write_string(&bb, "    }")
		strings.write_string(&bb, comma)
		strings.write_string(&bb, "\n")
	}
	strings.write_string(&bb, "  ]\n")
	strings.write_string(&bb, "}\n")

	if os.write_entire_file(bets_path, transmute([]u8)strings.to_string(bb)) != nil {
		fmt.eprintln("Failed writing bets ledger:", bets_path)
		os.exit(5)
	}
	fmt.printf("NB-a02 written: %s | bets: %s (rel_G=%d/%d orth_G=%d/%d molts=%d stale=%d)\n",
		out_path, bets_path, inh.related_shift.g_exp_net, inh.related_shift.g_cpu_net,
		inh.orthogonal_shift.g_exp_net, inh.orthogonal_shift.g_cpu_net, ml.sequential_molts, lc.soundness_stale_commits)
}
