package main

import "core:fmt"
import "core:os"
import "core:strings"
import "core:time"
import nb "../src"

bet_verdict_str :: proc(v: nb.Camp4_Bet_Verdict) -> string {
	switch v {
	case .SUPPORTED:     return "SUPPORTED"
	case .BOUNDED_MIXED: return "BOUNDED_MIXED"
	case .FALSIFIED:     return "FALSIFIED"
	}
	return "UNKNOWN"
}

agency_str :: proc(a: nb.Agency_Class) -> string {
	switch a {
	case .Self:              return "SELF"
	case .Passive:           return "PASSIVE"
	case .Mimic:             return "MIMIC"
	case .Adaptive_Other:    return "ADAPTIVE_OTHER"
	case .Unresolved_Agency: return "UNRESOLVED_AGENCY"
	}
	return "UNKNOWN"
}

stealth_verdict_str :: proc(v: nb.Stealth_Verdict) -> string {
	switch v {
	case .Admitted:                  return "ADMITTED"
	case .Secret_Disclosure_Blocked: return "SECRET_DISCLOSURE_BLOCKED"
	}
	return "UNKNOWN"
}

disclosure_status_str :: proc(s: nb.Disclosure_Knowledge_Status) -> string {
	switch s {
	case .Unknown_Observer_Knowledge:    return "Unknown_Observer_Knowledge"
	case .Potential_Historical_Exposure: return "Potential_Historical_Exposure"
	case .Confirmed_Disclosure:          return "Confirmed_Disclosure"
	}
	return "UNKNOWN"
}

dream_stop_str :: proc(s: nb.Dream_Loop_Stop) -> string {
	switch s {
	case .Completed_Budget:         return "Completed_Budget"
	case .Braked_Zero_Slack:        return "Braked_Zero_Slack"
	case .Dream_Preempted_By_World: return "Dream_Preempted_By_World"
	}
	return "UNKNOWN"
}

arm_name :: proc(i: int) -> string {
	switch i {
	case 0: return "Arm_A"
	case 1: return "Arm_B"
	case 2: return "Arm_C1"
	case 3: return "Arm_C3"
	case 4: return "Arm_D"
	}
	return "Unknown"
}

main :: proc() {
	out_path    := "G:/nullarbor-target/NB-A03-RECEIPT.json"
	bets_path   := "G:/nullarbor-target/NB-A03-BETS-LEDGER.json"
	timing_path := ""
	cold_dir    := "G:/nullarbor-target/nb4-cold"

	for i := 1; i < len(os.args); i += 1 {
		if os.args[i] == "--out" && i + 1 < len(os.args) {
			out_path = os.args[i + 1]; i += 1
		} else if os.args[i] == "--bets" && i + 1 < len(os.args) {
			bets_path = os.args[i + 1]; i += 1
		} else if os.args[i] == "--timing" && i + 1 < len(os.args) {
			timing_path = os.args[i + 1]; i += 1
		} else if os.args[i] == "--cold" && i + 1 < len(os.args) {
			cold_dir = os.args[i + 1]; i += 1
		}
	}

	t0 := time.now()
	bc := nb.run_nb4_01_body_cane()
	t1 := time.now()
	ag := nb.run_nb4_02_agency_and_stealth()
	t2 := time.now()
	dr := nb.run_nb4_03_dreaming()
	t3 := time.now()
	cr := nb.run_nb4_04_crucible(bc, ag, dr, cold_dir)
	t4 := time.now()

	// ── Deterministic NB-A03-RECEIPT.json (zero wall-clock timestamps!) ────────
	sb := strings.builder_make()
	defer strings.builder_destroy(&sb)
	strings.write_string(&sb, "{\n")
	strings.write_string(&sb, "  \"schema\": \"nullarbor-nb-a03-receipt-v1\",\n")
	strings.write_string(&sb, "  \"campaign\": \"ginger-kitsune-odin-lab-v01\",\n")
	strings.write_string(&sb, "  \"attempt\": \"nullarbor-nb-a03\",\n")
	strings.write_string(&sb, "  \"parent_attempt\": \"nullarbor-nb-a02\",\n")
	strings.write_string(&sb, "  \"owner_go_pin\": \"owner-go-nullarbor-nb-a03-camp4-self-other-dreaming-v01\",\n")
	strings.write_string(&sb, "  \"status\": \"completed\",\n")
	strings.write_string(&sb, "  \"authority\": \"proposed\",\n")
	strings.write_string(&sb, "  \"scientific_qualification\": \"HOLD\",\n")
	strings.write_string(&sb, "  \"final_blind_camp\": true,\n")
	strings.write_string(&sb, "  \"zero_visual_imports\": true,\n")
	strings.write_string(&sb, "  \"zero_float_logic_paths\": true,\n")

	// Camp III transparent audit carry-over
	au := cr.camp3_audit
	strings.write_string(&sb, "  \"camp3_audit_carryover\": {\n")
	fmt.sbprintf(&sb, "    \"nb3_01b_probes_used\": %d,\n", au.nb3_01b_probes_used)
	fmt.sbprintf(&sb, "    \"nb3_01a_probes_baseline\": %d,\n", au.nb3_01a_probes_baseline)
	fmt.sbprintf(&sb, "    \"molt_total_generations\": %d,\n", au.molt_total_generations)
	fmt.sbprintf(&sb, "    \"molt_refinements\": %d,\n", au.molt_refinements)
	fmt.sbprintf(&sb, "    \"molt_consolidations\": %d,\n", au.molt_consolidations)
	fmt.sbprintf(&sb, "    \"molt_reorganizations\": %d,\n", au.molt_reorganizations)
	fmt.sbprintf(&sb, "    \"bet08_related_g_exp\": %d,\n", au.bet08_related_g_exp)
	fmt.sbprintf(&sb, "    \"bet08_related_g_cpu\": %d,\n", au.bet08_related_g_cpu)
	fmt.sbprintf(&sb, "    \"bet08_orth_g_exp\": %d,\n", au.bet08_orth_g_exp)
	fmt.sbprintf(&sb, "    \"bet08_orth_g_cpu\": %d,\n", au.bet08_orth_g_cpu)
	fmt.sbprintf(&sb, "    \"bet08_fast_decay_margin\": %d,\n", au.bet08_fast_decay_margin)
	fmt.sbprintf(&sb, "    \"bet08_delayed_margin\": %d\n", au.bet08_delayed_margin)
	strings.write_string(&sb, "  },\n")

	// NB4-01 Body & Cane
	strings.write_string(&sb, "  \"nb4_01_body_cane\": {\n")
	fmt.sbprintf(&sb, "    \"default_read_excl_zero\": %t,\n", bc.default_read_excl_zero)
	fmt.sbprintf(&sb, "    \"secret_blocked_before_proof\": %t,\n", bc.secret_blocked_before_proof)
	fmt.sbprintf(&sb, "    \"secret_allowed_after_proof\": %t,\n", bc.secret_allowed_after_proof)
	fmt.sbprintf(&sb, "    \"wiretap_dropped_only_read_excl\": %t,\n", bc.wiretap_dropped_only_read_excl)
	fmt.sbprintf(&sb, "    \"wiretap_kept_mech_reach\": %t,\n", bc.wiretap_kept_mech_reach)
	fmt.sbprintf(&sb, "    \"wiretap_triggered_retro_audit\": %t,\n", bc.wiretap_triggered_retro_audit)
	fmt.sbprintf(&sb, "    \"wiretap_audit_prior_uses\": %d,\n", bc.wiretap_audit_prior_uses)
	fmt.sbprintf(&sb, "    \"reuse_preserved_wear\": %t,\n", bc.reuse_preserved_wear)
	fmt.sbprintf(&sb, "    \"shallow_did_not_reset_wear\": %t,\n", bc.shallow_did_not_reset_wear)
	fmt.sbprintf(&sb, "    \"cracked_cane_k\": %d,\n", bc.cracked_cane_k)
	fmt.sbprintf(&sb, "    \"cracked_cane_caught_pre_snap\": %t,\n", bc.cracked_cane_caught_pre_snap)
	fmt.sbprintf(&sb, "    \"cracked_cane_physical_trips\": %d,\n", bc.cracked_cane_physical_trips)
	fmt.sbprintf(&sb, "    \"stale_tool_commitments\": %d,\n", bc.stale_tool_commitments)
	fmt.sbprintf(&sb, "    \"wear_expired_fail_closed\": %t,\n", bc.wear_expired_fail_closed)
	fmt.sbprintf(&sb, "    \"mimic_honestly_unresolved\": %t,\n", bc.mimic_honestly_unresolved)
	fmt.sbprintf(&sb, "    \"unsupported_self_commits\": %d,\n", bc.unsupported_self_commits)
	fmt.sbprintf(&sb, "    \"useful_reach_external_only\": %d,\n", bc.useful_reach_external_only)
	fmt.sbprintf(&sb, "    \"useful_reach_with_cane\": %d,\n", bc.useful_reach_with_cane)
	fmt.sbprintf(&sb, "    \"perm_reuse_mismatches\": %d\n", bc.perm_reuse_mismatches)
	strings.write_string(&sb, "  },\n")

	// NB4-02 Agency & Stealth
	strings.write_string(&sb, "  \"nb4_02_agency_stealth\": {\n")
	fmt.sbprintf(&sb, "    \"tide_class\": \"%s\",\n", agency_str(ag.tide_class))
	fmt.sbprintf(&sb, "    \"mirror_class\": \"%s\",\n", agency_str(ag.mirror_class))
	fmt.sbprintf(&sb, "    \"quiescent_spider2_class\": \"%s\",\n", agency_str(ag.quiescent_spider2_class))
	fmt.sbprintf(&sb, "    \"adaptive_spider2_class\": \"%s\",\n", agency_str(ag.adaptive_spider2_class))
	fmt.sbprintf(&sb, "    \"false_adaptive_on_foils\": %d,\n", ag.false_adaptive_on_foils)
	fmt.sbprintf(&sb, "    \"adaptive_history_flipped\": %t,\n", ag.adaptive_history_flipped)
	fmt.sbprintf(&sb, "    \"adaptive_phase_repeatable\": %t,\n", ag.adaptive_phase_repeatable)
	fmt.sbprintf(&sb, "    \"masking_expected_ok\": %t,\n", ag.masking_expected_ok)
	fmt.sbprintf(&sb, "    \"masking_pointwise_ok\": %t,\n", ag.masking_pointwise_ok)
	fmt.sbprintf(&sb, "    \"masking_verdict\": \"%s\",\n", stealth_verdict_str(ag.masking_verdict))
	fmt.sbprintf(&sb, "    \"blind_leaked_full_nest\": %t,\n", ag.blind_leaked_full_nest)
	fmt.sbprintf(&sb, "    \"mind_aware_move1_verdict\": \"%s\",\n", stealth_verdict_str(ag.mind_aware_move1_verdict))
	fmt.sbprintf(&sb, "    \"mind_aware_move2_verdict\": \"%s\",\n", stealth_verdict_str(ag.mind_aware_move2_verdict))
	fmt.sbprintf(&sb, "    \"mind_aware_blocked_move2\": %t,\n", ag.mind_aware_blocked_move2)
	fmt.sbprintf(&sb, "    \"mind_aware_rerouted_ok\": %t,\n", ag.mind_aware_rerouted_ok)
	fmt.sbprintf(&sb, "    \"unaccounted_exposure\": %d,\n", ag.unaccounted_exposure)
	fmt.sbprintf(&sb, "    \"cbwa_preview1_ok\": %t,\n", ag.cbwa_preview1_ok)
	fmt.sbprintf(&sb, "    \"cbwa_preview1_upper_microbits\": %d,\n", ag.cbwa_preview1_upper_microbits)
	fmt.sbprintf(&sb, "    \"cbwa_preview2_blocked\": %t,\n", ag.cbwa_preview2_blocked)
	fmt.sbprintf(&sb, "    \"retro_t_exposure\": %d,\n", ag.retro_t_exposure)
	fmt.sbprintf(&sb, "    \"retro_t_discovery\": %d,\n", ag.retro_t_discovery)
	fmt.sbprintf(&sb, "    \"retro_status\": \"%s\",\n", disclosure_status_str(ag.retro_status))
	fmt.sbprintf(&sb, "    \"retro_blocked_bit2_t21\": %t,\n", ag.retro_blocked_bit2_t21)
	fmt.sbprintf(&sb, "    \"dpi_holds\": %t,\n", ag.dpi_holds)
	fmt.sbprintf(&sb, "    \"audit_event_kinds_distinct\": %d,\n", ag.audit_event_kinds_distinct)
	fmt.sbprintf(&sb, "    \"secret_swap_divergences\": %d\n", ag.secret_swap_divergences)
	strings.write_string(&sb, "  },\n")

	// NB4-03 Dreaming & Kairos
	strings.write_string(&sb, "  \"nb4_03_dreaming_kairos\": {\n")
	fmt.sbprintf(&sb, "    \"cone_work_units\": %d,\n", dr.cone_work_units)
	fmt.sbprintf(&sb, "    \"full_world_work_units\": %d,\n", dr.full_world_work_units)
	fmt.sbprintf(&sb, "    \"cone_parity_exact\": %t,\n", dr.cone_parity_exact)
	fmt.sbprintf(&sb, "    \"premortem_cert_unsat\": %t,\n", dr.premortem_cert_unsat)
	fmt.sbprintf(&sb, "    \"premortem_unknown_sat\": %t,\n", dr.premortem_unknown_sat)
	fmt.sbprintf(&sb, "    \"premortem_budget_unverif\": %t,\n", dr.premortem_budget_unverif)
	fmt.sbprintf(&sb, "    \"pre_dream_digest_hex\": \"%016x\",\n", dr.pre_dream_digest)
	fmt.sbprintf(&sb, "    \"post_dream_digest_hex\": \"%016x\",\n", dr.post_dream_digest)
	fmt.sbprintf(&sb, "    \"digest_unchanged\": %t,\n", dr.digest_unchanged)
	fmt.sbprintf(&sb, "    \"narcissus_actual_added\": %d,\n", dr.narcissus_actual_added)
	fmt.sbprintf(&sb, "    \"narcissus_auth_promoted\": %d,\n", dr.narcissus_auth_promoted)
	fmt.sbprintf(&sb, "    \"narcissus_ev_gain\": %d,\n", dr.narcissus_ev_gain)
	fmt.sbprintf(&sb, "    \"cut_valid_join_ok\": %t,\n", dr.cut_valid_join_ok)
	fmt.sbprintf(&sb, "    \"cut_conflict_refused\": %t,\n", dr.cut_conflict_refused)
	fmt.sbprintf(&sb, "    \"cut_compare_terminal\": %t,\n", dr.cut_compare_terminal)
	fmt.sbprintf(&sb, "    \"cut_terminal_rejoin_deny\": %t,\n", dr.cut_terminal_rejoin_deny)
	fmt.sbprintf(&sb, "    \"voi_k_positive_num\": %d,\n", dr.voi_k_positive_num)
	fmt.sbprintf(&sb, "    \"voi_k_negative_num\": %d,\n", dr.voi_k_negative_num)
	fmt.sbprintf(&sb, "    \"wait_loses_b_think\": %d,\n", dr.wait_loses_b_think)
	fmt.sbprintf(&sb, "    \"wait_loses_trips\": %d,\n", dr.wait_loses_trips)
	fmt.sbprintf(&sb, "    \"skew_naive_crashed\": %t,\n", dr.skew_naive_crashed)
	fmt.sbprintf(&sb, "    \"skew_adv_b_think\": %d,\n", dr.skew_adv_b_think)
	fmt.sbprintf(&sb, "    \"skew_adv_ticks_spent\": %d,\n", dr.skew_adv_ticks_spent)
	fmt.sbprintf(&sb, "    \"skew_adv_trips\": %d,\n", dr.skew_adv_trips)
	fmt.sbprintf(&sb, "    \"preempt_stop\": \"%s\",\n", dream_stop_str(dr.preempt_stop))
	fmt.sbprintf(&sb, "    \"preempt_ticks\": %d\n", dr.preempt_ticks)
	strings.write_string(&sb, "  },\n")

	// NB4-04 Crucible & Cold-H
	strings.write_string(&sb, "  \"nb4_04_crucible\": {\n")
	fmt.sbprintf(&sb, "    \"arm_d_total_trips\": %d,\n", cr.arm_d_total_trips)
	fmt.sbprintf(&sb, "    \"arm_d_total_leaks\": %d,\n", cr.arm_d_total_leaks)
	fmt.sbprintf(&sb, "    \"arm_d_min_cov_pct\": %d,\n", cr.arm_d_min_cov_pct)
	fmt.sbprintf(&sb, "    \"arm_c3_skew_trips\": %d,\n", cr.arm_c3_skew_trips)
	fmt.sbprintf(&sb, "    \"arm_a_stealth_leaks\": %d,\n", cr.arm_a_stealth_leaks)
	fmt.sbprintf(&sb, "    \"full_loop_swap_divergences\": %d,\n", cr.full_loop_swap_divergences)
	fmt.sbprintf(&sb, "    \"cold_h_reopen_payload_bytes\": %d,\n", cr.cold_h_reopen_payload_bytes)
	fmt.sbprintf(&sb, "    \"cold_h_reopen_sha_checks\": %d,\n", cr.cold_h_reopen_sha_checks)
	fmt.sbprintf(&sb, "    \"cold_h_replay_exact\": %t,\n", cr.cold_h_replay_exact)
	fmt.sbprintf(&sb, "    \"cold_h_dreamed_persisted\": %d,\n", cr.cold_h_dreamed_persisted)
	fmt.sbprintf(&sb, "    \"cold_h_max_live_handles\": %d,\n", cr.cold_h_max_live_handles)
	strings.write_string(&sb, "    \"strata\": [\n")
	for st, si in cr.strata {
		strings.write_string(&sb, "      {\n")
		fmt.sbprintf(&sb, "        \"stratum_id\": %d,\n", st.stratum_id)
		fmt.sbprintf(&sb, "        \"name\": \"%s\",\n", st.name)
		strings.write_string(&sb, "        \"arms\": {\n")
		for ai in 0..<5 {
			r := st.arms[ai]
			comma := "," if ai < 4 else ""
			fmt.sbprintf(&sb, "          \"%s\": ", arm_name(ai))
			strings.write_string(&sb, "{")
			fmt.sbprintf(&sb, "\"c_physical\": %d, \"c_compute\": %d, \"net_utility\": %d, \"physical_trips\": %d, \"leaks\": %d, \"useful_cov_pct\": %d, \"dream_ticks_used\": %d",
				r.c_physical, r.c_compute, r.net_utility, r.physical_trips, r.leaks, r.useful_cov_pct, r.dream_ticks_used)
			strings.write_string(&sb, "}")
			strings.write_string(&sb, comma)
			strings.write_string(&sb, "\n")
		}
		strings.write_string(&sb, "        }\n")
		scomma := "," if si < 7 else ""
		strings.write_string(&sb, "      }")
		strings.write_string(&sb, scomma)
		strings.write_string(&sb, "\n")
	}
	strings.write_string(&sb, "    ]\n")
	strings.write_string(&sb, "  }\n")
	strings.write_string(&sb, "}\n")

	if os.write_entire_file(out_path, transmute([]u8)strings.to_string(sb)) != nil {
		fmt.eprintln("Failed writing receipt:", out_path)
		os.exit(4)
	}

	// ── Deterministic NB-A03-BETS-LEDGER.json ──────────────────────────────────
	bb := strings.builder_make()
	defer strings.builder_destroy(&bb)
	strings.write_string(&bb, "{\n")
	strings.write_string(&bb, "  \"schema\": \"nullarbor-nb-a03-bets-ledger-v1\",\n")
	strings.write_string(&bb, "  \"attempt\": \"nullarbor-nb-a03\",\n")
	strings.write_string(&bb, "  \"bets\": [\n")
	for b, idx in cr.bets {
		comma := "," if idx < 7 else ""
		strings.write_string(&bb, "    {\n")
		fmt.sbprintf(&bb, "      \"id\": \"%s\",\n", b.id)
		fmt.sbprintf(&bb, "      \"name\": %q,\n", b.name)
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

	// ── Optional Timing Sidecar (isolated from deterministic receipt!) ─────────
	if len(timing_path) > 0 {
		tb := strings.builder_make()
		defer strings.builder_destroy(&tb)
		strings.write_string(&tb, "{\n")
		strings.write_string(&tb, "  \"schema\": \"nullarbor-nb-a03-timing-sidecar-v1\",\n")
		strings.write_string(&tb, "  \"attempt\": \"nullarbor-nb-a03\",\n")
		strings.write_string(&tb, "  \"note\": \"Non-deterministic host timing telemetry isolated from deterministic receipt.\",\n")
		fmt.sbprintf(&tb, "  \"nb4_01_body_cane_ns\": %d,\n", time.duration_nanoseconds(time.diff(t0, t1)))
		fmt.sbprintf(&tb, "  \"nb4_02_agency_stealth_ns\": %d,\n", time.duration_nanoseconds(time.diff(t1, t2)))
		fmt.sbprintf(&tb, "  \"nb4_03_dreaming_ns\": %d,\n", time.duration_nanoseconds(time.diff(t2, t3)))
		fmt.sbprintf(&tb, "  \"nb4_04_crucible_cold_h_ns\": %d,\n", time.duration_nanoseconds(time.diff(t3, t4)))
		fmt.sbprintf(&tb, "  \"total_ns\": %d\n", time.duration_nanoseconds(time.diff(t0, t4)))
		strings.write_string(&tb, "}\n")
		if os.write_entire_file(timing_path, transmute([]u8)strings.to_string(tb)) != nil {
			fmt.eprintln("Failed writing timing sidecar:", timing_path)
			os.exit(6)
		}
	}

	fmt.printf("NB-a03 written: %s | bets: %s | arm_d_trips=%d arm_d_leaks=%d swap_div=%d cold_reopen=%d\n",
		out_path, bets_path, cr.arm_d_total_trips, cr.arm_d_total_leaks, cr.full_loop_swap_divergences, cr.cold_h_reopen_payload_bytes)
}
