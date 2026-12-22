package main

import "core:fmt"
import "core:os"
import "core:strings"
import "core:time"
import ex "../src"

bet_verdict_str :: proc(v: ex.Ex_Bet_Verdict) -> string {
	switch v {
	case .SUPPORTED:     return "SUPPORTED"
	case .BOUNDED_MIXED: return "BOUNDED_MIXED"
	case .FALSIFIED:     return "FALSIFIED"
	}
	return "UNKNOWN"
}

void_str :: proc(k: ex.Void_Trichotomy) -> string {
	switch k {
	case .Tree_Open_Corridor: return "Tree_Open_Corridor"
	case .Unmapped_Fog_Flat:  return "Unmapped_Fog_Flat"
	case .True_Abelian_Vault: return "True_Abelian_Vault"
	}
	return "Unknown"
}

swap_str :: proc(s: ex.Cross_Swap_Status) -> string {
	switch s {
	case .No_Overfitting:            return "No_Overfitting"
	case .Meta_Overfitting_Detected: return "Meta_Overfitting_Detected"
	}
	return "Unknown"
}

main :: proc() {
	out_path    := "D:/exuvia-target/EXUVIA-A001-RECEIPT.json"
	bets_path   := "D:/exuvia-target/EXUVIA-A001-BETS-LEDGER.json"
	timing_path := ""
	cold_dir    := "D:/exuvia-target/ex1-cold"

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
	ch := ex.run_trial1_chorus()
	t1 := time.now()
	va := ex.run_trial2_negative_vault()
	t2 := time.now()
	pl := ex.run_trial3_sympathetic_pluck()
	t3 := time.now()
	dv := ex.run_trial4_devour()
	t4 := time.now()
	cr := ex.run_trial5_crucible(ch, va, pl, dv, cold_dir)
	t5 := time.now()

	sb := strings.builder_make()
	defer strings.builder_destroy(&sb)
	strings.write_string(&sb, "{\n")
	strings.write_string(&sb, "  \"schema\": \"exuvia-a001-receipt-v1\",\n")
	strings.write_string(&sb, "  \"campaign\": \"ginger-kitsune-odin-lab-v01\",\n")
	strings.write_string(&sb, "  \"attempt\": \"exuvia-a001\",\n")
	strings.write_string(&sb, "  \"owner_go_pin\": \"owner-go-exuvia-a001-trials-1-4-jesters-loom-v01\",\n")
	strings.write_string(&sb, "  \"status\": \"completed\",\n")
	strings.write_string(&sb, "  \"authority\": \"proposed\",\n")
	strings.write_string(&sb, "  \"scientific_qualification\": \"HOLD\",\n")
	strings.write_string(&sb, "  \"zero_visual_imports\": true,\n")
	strings.write_string(&sb, "  \"zero_float_logic_paths\": true,\n")
	fmt.sbprintf(&sb, "  \"core_state_bytes\": %d,\n", cr.core_state_bytes)

	strings.write_string(&sb, "  \"trial1_chorus\": {\n")
	fmt.sbprintf(&sb, "    \"max_skins\": %d,\n", ch.max_skins)
	fmt.sbprintf(&sb, "    \"cross_branch_contamination\": %d,\n", ch.cross_branch_contamination)
	fmt.sbprintf(&sb, "    \"shadow_to_phys_promotions\": %d,\n", ch.shadow_to_phys_promotions)
	fmt.sbprintf(&sb, "    \"parent_reach_verified\": %t,\n", ch.parent_reach_verified)
	fmt.sbprintf(&sb, "    \"a_arms_c_conditioned_ok\": %t,\n", ch.a_arms_c_conditioned_ok)
	fmt.sbprintf(&sb, "    \"a_arms_c_blocked_skin1\": %t,\n", ch.a_arms_c_blocked_skin1)
	fmt.sbprintf(&sb, "    \"a_arms_c_safe_for_skin7\": %t,\n", ch.a_arms_c_safe_for_skin7)
	fmt.sbprintf(&sb, "    \"focus_tax_k1\": %d,\n", ch.focus_tax_k1)
	fmt.sbprintf(&sb, "    \"focus_tax_k7\": %d,\n", ch.focus_tax_k7)
	fmt.sbprintf(&sb, "    \"dedup_fused_count\": %d,\n", ch.dedup_fused_count)
	fmt.sbprintf(&sb, "    \"dedup_refunded_tax\": %d,\n", ch.dedup_refunded_tax)
	fmt.sbprintf(&sb, "    \"clock_collision_rejected\": %t,\n", ch.clock_collision_rejected)
	fmt.sbprintf(&sb, "    \"noise_sponge_quarantined\": %t,\n", ch.noise_sponge_quarantined)
	fmt.sbprintf(&sb, "    \"real_latch_graduated\": %t\n", ch.real_latch_graduated)
	strings.write_string(&sb, "  },\n")

	strings.write_string(&sb, "  \"trial2_negative_vault\": {\n")
	fmt.sbprintf(&sb, "    \"tree_kind\": \"%s\",\n", void_str(va.tree_kind))
	fmt.sbprintf(&sb, "    \"fog_kind\": \"%s\",\n", void_str(va.fog_kind))
	fmt.sbprintf(&sb, "    \"fog_hallucinated_vaults\": %d,\n", va.fog_hallucinated_vaults)
	fmt.sbprintf(&sb, "    \"z2_twist_defect\": %d,\n", va.z2_twist_defect)
	fmt.sbprintf(&sb, "    \"double_wound_defect\": %d,\n", va.double_wound_defect)
	fmt.sbprintf(&sb, "    \"s3_abelian_sum\": %d,\n", va.s3_abelian_sum)
	fmt.sbprintf(&sb, "    \"s3_holonomy_non_id\": %t,\n", va.s3_holonomy_non_id)
	fmt.sbprintf(&sb, "    \"non_abelian_vault_caught\": %t,\n", va.non_abelian_vault_caught)
	fmt.sbprintf(&sb, "    \"forged_roofs_admitted\": %d,\n", va.forged_roofs_admitted)
	fmt.sbprintf(&sb, "    \"valid_roof_accepted\": %t\n", va.valid_roof_accepted)
	strings.write_string(&sb, "  },\n")

	strings.write_string(&sb, "  \"trial3_sympathetic_pluck\": {\n")
	fmt.sbprintf(&sb, "    \"max_passports\": %d,\n", pl.max_passports)
	fmt.sbprintf(&sb, "    \"unverified_auth_promoted\": %d,\n", pl.unverified_auth_promoted)
	fmt.sbprintf(&sb, "    \"res_scrambled_matched\": %t,\n", pl.res_scrambled_matched)
	fmt.sbprintf(&sb, "    \"res_skew_2x_matched\": %t,\n", pl.res_skew_2x_matched)
	fmt.sbprintf(&sb, "    \"res_skew_b_think_adv\": %d,\n", pl.res_skew_b_think_adv)
	fmt.sbprintf(&sb, "    \"res_c_exp_transfer\": %d,\n", pl.res_c_exp_transfer)
	fmt.sbprintf(&sb, "    \"res_c_exp_cold\": %d,\n", pl.res_c_exp_cold)
	fmt.sbprintf(&sb, "    \"res_physical_trips\": %d,\n", pl.res_physical_trips)
	fmt.sbprintf(&sb, "    \"foil_caught_pre_trip\": %t,\n", pl.foil_caught_pre_trip)
	fmt.sbprintf(&sb, "    \"foil_retry_blocked\": %t,\n", pl.foil_retry_blocked)
	fmt.sbprintf(&sb, "    \"foil_physical_trips\": %d,\n", pl.foil_physical_trips)
	fmt.sbprintf(&sb, "    \"perm_s256_mismatches\": %d\n", pl.perm_s256_mismatches)
	strings.write_string(&sb, "  },\n")

	strings.write_string(&sb, "  \"trial4_devour\": {\n")
	fmt.sbprintf(&sb, "    \"max_macros\": %d,\n", dv.max_macros)
	fmt.sbprintf(&sb, "    \"splice_shift_exact\": %t,\n", dv.splice_shift_exact)
	fmt.sbprintf(&sb, "    \"splice_holonomy_exact\": %t,\n", dv.splice_holonomy_exact)
	fmt.sbprintf(&sb, "    \"devoured_obstructions_lost\": %d,\n", dv.devoured_obstructions_lost)
	fmt.sbprintf(&sb, "    \"baffle_invalidated_macro\": %t,\n", dv.baffle_invalidated_macro)
	fmt.sbprintf(&sb, "    \"prefix_abort_tau_req\": %d,\n", dv.prefix_abort_tau_req)
	fmt.sbprintf(&sb, "    \"rent_positive_admitted\": %t,\n", dv.rent_positive_admitted)
	fmt.sbprintf(&sb, "    \"rent_negative_regurg\": %t,\n", dv.rent_negative_regurg)
	fmt.sbprintf(&sb, "    \"meal1_n12_ops\": %d,\n", dv.meal1_n12_ops)
	fmt.sbprintf(&sb, "    \"meal1_n12_val\": %d,\n", dv.meal1_n12_val)
	fmt.sbprintf(&sb, "    \"meal1_clamp_caught\": %t,\n", dv.meal1_clamp_caught)
	fmt.sbprintf(&sb, "    \"meal1_ovf_caught\": %t,\n", dv.meal1_ovf_caught)
	fmt.sbprintf(&sb, "    \"meal2_exuvia_flat_cost\": %d,\n", dv.meal2_exuvia_flat_cost)
	fmt.sbprintf(&sb, "    \"meal2_exuvia_twist_traps\": %d,\n", dv.meal2_exuvia_twist_traps)
	fmt.sbprintf(&sb, "    \"meal2_artisan_twist_traps\": %d,\n", dv.meal2_artisan_twist_traps)
	fmt.sbprintf(&sb, "    \"stale_macro_commits\": %d\n", dv.stale_macro_commits)
	strings.write_string(&sb, "  },\n")

	strings.write_string(&sb, "  \"crucible\": {\n")
	fmt.sbprintf(&sb, "    \"neg1_k1_utility\": %d,\n", cr.neg1_k1_utility)
	fmt.sbprintf(&sb, "    \"neg1_k7_utility\": %d,\n", cr.neg1_k7_utility)
	fmt.sbprintf(&sb, "    \"neg1_forks_suppressed\": %t,\n", cr.neg1_forks_suppressed)
	fmt.sbprintf(&sb, "    \"neg2_atomic_utility\": %d,\n", cr.neg2_atomic_utility)
	fmt.sbprintf(&sb, "    \"neg2_static_macro_utility\": %d,\n", cr.neg2_static_macro_utility)
	fmt.sbprintf(&sb, "    \"neg2_stale_commits\": %d,\n", cr.neg2_stale_commits)
	fmt.sbprintf(&sb, "    \"neg2_regurgitated_cleanly\": %t,\n", cr.neg2_regurgitated_cleanly)
	fmt.sbprintf(&sb, "    \"swap_res_d0_utility\": %d,\n", cr.swap_res_d0_utility)
	fmt.sbprintf(&sb, "    \"swap_res_dg1_utility\": %d,\n", cr.swap_res_dg1_utility)
	fmt.sbprintf(&sb, "    \"swap_orth_d0_utility\": %d,\n", cr.swap_orth_d0_utility)
	fmt.sbprintf(&sb, "    \"swap_orth_dg1_utility\": %d,\n", cr.swap_orth_dg1_utility)
	fmt.sbprintf(&sb, "    \"swap_status\": \"%s\",\n", swap_str(cr.swap_status))
	fmt.sbprintf(&sb, "    \"cold_h_reopen_payload_bytes\": %d,\n", cr.cold_h.reopen_payload_bytes)
	fmt.sbprintf(&sb, "    \"cold_h_reopen_sha_checks\": %d,\n", cr.cold_h.reopen_payload_sha)
	fmt.sbprintf(&sb, "    \"cold_h_replay_exact\": %t,\n", cr.cold_h.replay_exact)
	fmt.sbprintf(&sb, "    \"cold_h_max_live_handles\": %d,\n", cr.cold_h.max_live_handles)
	fmt.sbprintf(&sb, "    \"unverified_auth_persisted\": %d,\n", cr.unverified_auth_persisted)
	strings.write_string(&sb, "    \"creatures\": [\n")
	for row, idx in cr.creatures {
		comma := "," if idx < 6 else ""
		strings.write_string(&sb, "      {")
		fmt.sbprintf(&sb, "\"name\": \"%s\", \"c_physical\": %d, \"c_compute\": %d, \"net_utility\": %d, \"physical_trips\": %d, \"traps_hit\": %d, \"stale_commits\": %d, \"cov_pct\": %d",
			row.name, row.c_physical, row.c_compute, row.net_utility, row.physical_trips, row.traps_hit, row.stale_commits, row.cov_pct)
		strings.write_string(&sb, "}")
		strings.write_string(&sb, comma)
		strings.write_string(&sb, "\n")
	}
	strings.write_string(&sb, "    ]\n")
	strings.write_string(&sb, "  }\n")
	strings.write_string(&sb, "}\n")

	if os.write_entire_file(out_path, transmute([]u8)strings.to_string(sb)) != nil {
		fmt.eprintln("Failed writing receipt:", out_path)
		os.exit(4)
	}

	bb := strings.builder_make()
	defer strings.builder_destroy(&bb)
	strings.write_string(&bb, "{\n")
	strings.write_string(&bb, "  \"schema\": \"exuvia-a001-bets-ledger-v1\",\n")
	strings.write_string(&bb, "  \"attempt\": \"exuvia-a001\",\n")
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

	if len(timing_path) > 0 {
		tb := strings.builder_make()
		defer strings.builder_destroy(&tb)
		strings.write_string(&tb, "{\n")
		strings.write_string(&tb, "  \"schema\": \"exuvia-a001-timing-sidecar-v1\",\n")
		strings.write_string(&tb, "  \"attempt\": \"exuvia-a001\",\n")
		fmt.sbprintf(&tb, "  \"trial1_chorus_ns\": %d,\n", time.duration_nanoseconds(time.diff(t0, t1)))
		fmt.sbprintf(&tb, "  \"trial2_vault_ns\": %d,\n", time.duration_nanoseconds(time.diff(t1, t2)))
		fmt.sbprintf(&tb, "  \"trial3_pluck_ns\": %d,\n", time.duration_nanoseconds(time.diff(t2, t3)))
		fmt.sbprintf(&tb, "  \"trial4_devour_ns\": %d,\n", time.duration_nanoseconds(time.diff(t3, t4)))
		fmt.sbprintf(&tb, "  \"trial5_crucible_cold_h_ns\": %d,\n", time.duration_nanoseconds(time.diff(t4, t5)))
		fmt.sbprintf(&tb, "  \"total_ns\": %d\n", time.duration_nanoseconds(time.diff(t0, t5)))
		strings.write_string(&tb, "}\n")
		if os.write_entire_file(timing_path, transmute([]u8)strings.to_string(tb)) != nil {
			fmt.eprintln("Failed writing timing sidecar:", timing_path)
			os.exit(6)
		}
	}

	fmt.printf("EXUVIA a001 written: %s | core_bytes=%d forged_roofs=%d lost_obs=%d swap=%s cold_reopen=%d\n",
		out_path, cr.core_state_bytes, va.forged_roofs_admitted, dv.devoured_obstructions_lost, swap_str(cr.swap_status), cr.cold_h.reopen_payload_bytes)
}
