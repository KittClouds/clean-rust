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

stealth_verdict_str :: proc(v: nb.Stealth_Verdict) -> string {
	switch v {
	case .Admitted:                  return "ADMITTED"
	case .Secret_Disclosure_Blocked: return "SECRET_DISCLOSURE_BLOCKED"
	}
	return "UNKNOWN"
}

arm_name :: proc(i: int) -> string {
	switch i {
	case 0: return "A_Blind_C4"
	case 1: return "B_Naive_Sight"
	case 2: return "C_Unchecked_Gaze"
	case 3: return "D_First_Light"
	}
	return "Unknown"
}

main :: proc() {
	out_path    := "G:/nullarbor-target/NB-A04-RECEIPT.json"
	bets_path   := "G:/nullarbor-target/NB-A04-BETS-LEDGER.json"
	timing_path := ""
	cold_dir    := "G:/nullarbor-target/nb5-cold"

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
	oi := nb.run_nb5_01_ocellus_intake()
	t1 := time.now()
	gz := nb.run_nb5_02_gaze_stealth()
	t2 := time.now()
	fl := nb.run_nb5_03_first_light_crucible(oi, gz, cold_dir)
	t3 := time.now()

	// ── Deterministic NB-A04-RECEIPT.json ──────────────────────────────────────
	sb := strings.builder_make()
	defer strings.builder_destroy(&sb)
	strings.write_string(&sb, "{\n")
	strings.write_string(&sb, "  \"schema\": \"nullarbor-nb-a04-receipt-v1\",\n")
	strings.write_string(&sb, "  \"campaign\": \"ginger-kitsune-odin-lab-v01\",\n")
	strings.write_string(&sb, "  \"attempt\": \"nullarbor-nb-a04\",\n")
	strings.write_string(&sb, "  \"parent_attempt\": \"nullarbor-nb-a03\",\n")
	strings.write_string(&sb, "  \"camp\": \"Camp 5 · First Light\",\n")
	strings.write_string(&sb, "  \"status\": \"completed\",\n")
	strings.write_string(&sb, "  \"authority\": \"proposed\",\n")
	strings.write_string(&sb, "  \"scientific_qualification\": \"HOLD\",\n")
	strings.write_string(&sb, "  \"zero_float_intake_logic\": true,\n")
	strings.write_string(&sb, "  \"orraea_eyes_read_only\": true,\n")

	strings.write_string(&sb, "  \"nb5_01_ocellus_intake\": {\n")
	fmt.sbprintf(&sb, "    \"abi_size_64\": %t,\n", oi.abi_size_64)
	fmt.sbprintf(&sb, "    \"nan_refused\": %t,\n", oi.nan_refused)
	fmt.sbprintf(&sb, "    \"pos_inf_refused\": %t,\n", oi.pos_inf_refused)
	fmt.sbprintf(&sb, "    \"neg_inf_refused\": %t,\n", oi.neg_inf_refused)
	fmt.sbprintf(&sb, "    \"subnormal_refused\": %t,\n", oi.subnormal_refused)
	fmt.sbprintf(&sb, "    \"inverted_refused\": %t,\n", oi.inverted_refused)
	fmt.sbprintf(&sb, "    \"reserved_flag_refused\": %t,\n", oi.reserved_flag_refused)
	fmt.sbprintf(&sb, "    \"missing_contract_refuse\": %t,\n", oi.missing_contract_refuse)
	fmt.sbprintf(&sb, "    \"causal_violation_refuse\": %t,\n", oi.causal_violation_refuse)
	fmt.sbprintf(&sb, "    \"missing_witness_refuse\": %t,\n", oi.missing_witness_refuse)
	fmt.sbprintf(&sb, "    \"outward_widened_exact\": %t,\n", oi.outward_widened_exact)
	fmt.sbprintf(&sb, "    \"no_invented_separation\": %t,\n", oi.no_invented_separation)
	fmt.sbprintf(&sb, "    \"folded_motion_accepted\": %t,\n", oi.folded_motion_accepted)
	fmt.sbprintf(&sb, "    \"horizon_scale_accepted\": %t,\n", oi.horizon_scale_accepted)
	fmt.sbprintf(&sb, "    \"wavefront_art_accepted\": %t,\n", oi.wavefront_art_accepted)
	fmt.sbprintf(&sb, "    \"baffle_dropped_visual\": %t,\n", oi.baffle_dropped_visual)
	fmt.sbprintf(&sb, "    \"baffle_kept_unrelated\": %t,\n", oi.baffle_kept_unrelated)
	fmt.sbprintf(&sb, "    \"belnap_contested_ok\": %t,\n", oi.belnap_contested_ok)
	fmt.sbprintf(&sb, "    \"perm_s256_mismatches\": %d\n", oi.perm_s256_mismatches)
	strings.write_string(&sb, "  },\n")

	strings.write_string(&sb, "  \"nb5_02_gaze_stealth\": {\n")
	fmt.sbprintf(&sb, "    \"eye1_only_admitted\": %t,\n", gz.eye1_only_admitted)
	fmt.sbprintf(&sb, "    \"constant_shape_admitted\": %t,\n", gz.constant_shape_admitted)
	fmt.sbprintf(&sb, "    \"adaptive_correl_after_xor\": \"%s\",\n", stealth_verdict_str(gz.adaptive_correl_after_xor))
	fmt.sbprintf(&sb, "    \"mask_trap_expected_ok\": %t,\n", gz.mask_trap_expected_ok)
	fmt.sbprintf(&sb, "    \"mask_trap_pointwise_ok\": %t,\n", gz.mask_trap_pointwise_ok)
	fmt.sbprintf(&sb, "    \"mask_trap_verdict\": \"%s\",\n", stealth_verdict_str(gz.mask_trap_verdict))
	fmt.sbprintf(&sb, "    \"joint_xor_plus_gaze_blocked\": %t,\n", gz.joint_xor_plus_gaze_blocked)
	fmt.sbprintf(&sb, "    \"joint_xor_plus_const_ok\": %t,\n", gz.joint_xor_plus_const_ok)
	fmt.sbprintf(&sb, "    \"optical_swap_divergences\": %d,\n", gz.optical_swap_divergences)
	fmt.sbprintf(&sb, "    \"constant_shape_consult_mask\": %d,\n", gz.constant_shape_consult_mask)
	fmt.sbprintf(&sb, "    \"constant_shape_gaze_dur\": %d,\n", gz.constant_shape_gaze_dur)
	fmt.sbprintf(&sb, "    \"constant_shape_cost\": %d,\n", gz.constant_shape_cost)
	fmt.sbprintf(&sb, "    \"eye1_only_cost\": %d\n", gz.eye1_only_cost)
	strings.write_string(&sb, "  },\n")

	strings.write_string(&sb, "  \"nb5_03_first_light\": {\n")
	fmt.sbprintf(&sb, "    \"arm_d_total_trips\": %d,\n", fl.arm_d_total_trips)
	fmt.sbprintf(&sb, "    \"arm_d_total_leaks\": %d,\n", fl.arm_d_total_leaks)
	fmt.sbprintf(&sb, "    \"arm_d_total_false_seps\": %d,\n", fl.arm_d_total_false_seps)
	fmt.sbprintf(&sb, "    \"arm_d_min_cov_pct\": %d,\n", fl.arm_d_min_cov_pct)
	fmt.sbprintf(&sb, "    \"arm_b_naive_false_seps\": %d,\n", fl.arm_b_naive_false_seps)
	fmt.sbprintf(&sb, "    \"arm_c_gaze_leaks\": %d,\n", fl.arm_c_gaze_leaks)
	fmt.sbprintf(&sb, "    \"cold_h_reopen_payload_bytes\": %d,\n", fl.cold_h_reopen_payload_bytes)
	fmt.sbprintf(&sb, "    \"cold_h_reopen_sha_checks\": %d,\n", fl.cold_h_reopen_sha_checks)
	fmt.sbprintf(&sb, "    \"cold_h_replay_exact\": %t,\n", fl.cold_h_replay_exact)
	fmt.sbprintf(&sb, "    \"cold_h_refused_persisted\": %d,\n", fl.cold_h_refused_persisted)
	fmt.sbprintf(&sb, "    \"cold_h_dreamed_persisted\": %d,\n", fl.cold_h_dreamed_persisted)
	strings.write_string(&sb, "    \"strata\": [\n")
	for st, si in fl.strata {
		strings.write_string(&sb, "      {\n")
		fmt.sbprintf(&sb, "        \"stratum_id\": %d,\n", st.stratum_id)
		fmt.sbprintf(&sb, "        \"name\": \"%s\",\n", st.name)
		strings.write_string(&sb, "        \"arms\": {\n")
		for ai in 0..<4 {
			r := st.arms[ai]
			comma := "," if ai < 3 else ""
			fmt.sbprintf(&sb, "          \"%s\": ", arm_name(ai))
			strings.write_string(&sb, "{")
			fmt.sbprintf(&sb, "\"c_physical\": %d, \"c_optical\": %d, \"net_utility\": %d, \"physical_trips\": %d, \"leaks\": %d, \"false_seps\": %d, \"useful_cov_pct\": %d",
				r.c_physical, r.c_optical, r.net_utility, r.physical_trips, r.leaks, r.false_seps, r.useful_cov_pct)
			strings.write_string(&sb, "}")
			strings.write_string(&sb, comma)
			strings.write_string(&sb, "\n")
		}
		strings.write_string(&sb, "        }\n")
		scomma := "," if si < 5 else ""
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

	// ── Deterministic NB-A04-BETS-LEDGER.json ──────────────────────────────────
	bb := strings.builder_make()
	defer strings.builder_destroy(&bb)
	strings.write_string(&bb, "{\n")
	strings.write_string(&bb, "  \"schema\": \"nullarbor-nb-a04-bets-ledger-v1\",\n")
	strings.write_string(&bb, "  \"attempt\": \"nullarbor-nb-a04\",\n")
	strings.write_string(&bb, "  \"bets\": [\n")
	for b, idx in fl.bets {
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
		strings.write_string(&tb, "  \"schema\": \"nullarbor-nb-a04-timing-sidecar-v1\",\n")
		strings.write_string(&tb, "  \"attempt\": \"nullarbor-nb-a04\",\n")
		strings.write_string(&tb, "  \"note\": \"Non-deterministic host timing telemetry isolated from deterministic receipt.\",\n")
		fmt.sbprintf(&tb, "  \"nb5_01_ocellus_intake_ns\": %d,\n", time.duration_nanoseconds(time.diff(t0, t1)))
		fmt.sbprintf(&tb, "  \"nb5_02_gaze_stealth_ns\": %d,\n", time.duration_nanoseconds(time.diff(t1, t2)))
		fmt.sbprintf(&tb, "  \"nb5_03_crucible_cold_h_ns\": %d,\n", time.duration_nanoseconds(time.diff(t2, t3)))
		fmt.sbprintf(&tb, "  \"total_ns\": %d\n", time.duration_nanoseconds(time.diff(t0, t3)))
		strings.write_string(&tb, "}\n")
		if os.write_entire_file(timing_path, transmute([]u8)strings.to_string(tb)) != nil {
			fmt.eprintln("Failed writing timing sidecar:", timing_path)
			os.exit(6)
		}
	}

	fmt.printf("NB-a04 written: %s | trips=%d leaks=%d false_seps=%d opt_swap_div=%d cold_reopen=%d\n",
		out_path, fl.arm_d_total_trips, fl.arm_d_total_leaks, fl.arm_d_total_false_seps, gz.optical_swap_divergences, fl.cold_h_reopen_payload_bytes)
}
