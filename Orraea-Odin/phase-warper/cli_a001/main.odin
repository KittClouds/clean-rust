package main

import "core:fmt"
import "core:mem"
import "core:os"
import "core:strings"
import "core:time"
import pw "../src"

// Standalone CLI for Project PHASE WARPER a001:
//   phase_warper_a001_cli.exe --out-dir <dir> --cold-dir <dir>
//   phase_warper_a001_cli.exe --cold-write <dir>
//   phase_warper_a001_cli.exe --cold-reboot-verify <dir> <expected_hex>
//   phase_warper_a001_cli.exe --cold-corrupt-verify <dir>

verdict_str :: proc(v: pw.PW_Bet_Verdict) -> string {
	switch v {
	case .SUPPORTED:     return "SUPPORTED"
	case .BOUNDED_MIXED: return "BOUNDED_MIXED"
	case .FALSIFIED:     return "FALSIFIED"
	}
	return "UNKNOWN"
}

ws :: #force_inline proc(b: ^strings.Builder, s: string) { strings.write_string(b, s) }

main :: proc() {
	track: mem.Tracking_Allocator
	mem.tracking_allocator_init(&track, context.allocator)
	context.allocator = mem.tracking_allocator(&track)
	defer {
		if len(track.allocation_map) > 0 || len(track.bad_free_array) > 0 {
			fmt.eprintf("LEAK CHECK FAILED: leaks=%d bad_frees=%d\n", len(track.allocation_map), len(track.bad_free_array))
			os.exit(9)
		}
		mem.tracking_allocator_destroy(&track)
	}

	args := os.args
	if len(args) >= 3 && args[1] == "--cold-write" {
		m := pw.pw_build_sample_mirror()
		wr := pw.pw_cold_h_write(args[2], &m)
		if !wr.ok { fmt.eprintln("COLD_WRITE_FAIL"); os.exit(2) }
		fmt.printf("OK abi=0x%08x records=%d inc_before=%d digest=%s\n",
			wr.envelope_abi, wr.record_count, wr.incarnation_before, string(wr.state_digest_hex[:]))
		return
	}

	if len(args) >= 4 && args[1] == "--cold-reboot-verify" {
		rd, _ := pw.pw_cold_h_reboot_verify(args[2])
		if !rd.ok { fmt.eprintln("COLD_REBOOT_VERIFY_FAIL"); os.exit(3) }
		got_hex := string(rd.state_digest_hex[:])
		if got_hex != args[3] {
			fmt.eprintf("COLD_DIGEST_MISMATCH expected=%s got=%s\n", args[3], got_hex)
			os.exit(4)
		}
		fmt.printf("OK inc_before=%d inc_after=%d old_refused=%v new_valid=%v reopen_payload_bytes=%d reopen_payload_sha_checks=%d max_live_handles=%d digest=%s\n",
			rd.incarnation_before, rd.incarnation_after, rd.old_lease_refused, rd.new_lease_valid,
			rd.reopen_payload_bytes, rd.reopen_payload_sha_checks, rd.max_live_handles, got_hex)
		return
	}

	if len(args) >= 3 && args[1] == "--cold-corrupt-verify" {
		rd, _ := pw.pw_cold_h_reboot_verify(args[2])
		if rd.ok { fmt.eprintln("ERROR: corrupt Cold-H unexpectedly succeeded!"); os.exit(6) }
		fmt.println("OK corrupt_frame_rejected=true")
		return
	}

	out_dir  := ""
	cold_dir := "G:\\phase-warper-target\\cold_h_run"
	for i := 1; i + 1 < len(args); i += 1 {
		if args[i] == "--out-dir"  { out_dir  = args[i+1]; i += 1 }
		if args[i] == "--cold-dir" { cold_dir = args[i+1]; i += 1 }
	}
	if out_dir == "" {
		fmt.eprintln("Usage: phase_warper_a001_cli --out-dir <dir> --cold-dir <dir>")
		os.exit(1)
	}
	if !os.exists(out_dir) do _ = os.make_directory_all(out_dir)

	t0 := time.now()
	bx := pw.run_pw1_g2_boxes()
	t1 := time.now()
	wp := pw.run_pw1_g3_warper()
	t2 := time.now()
	mr := pw.run_pw1_g4_mirror()
	t3 := time.now()
	st := pw.run_pw1_g5_staging()
	t4 := time.now()
	et := pw.run_pw1_g6_ettin()
	t5 := time.now()

	sample := pw.pw_build_sample_mirror()
	wr := pw.pw_cold_h_write(cold_dir, &sample)
	if !wr.ok { fmt.eprintln("Cold-H write failed"); os.exit(7) }
	rd, _ := pw.pw_cold_h_reboot_verify(cold_dir)
	if !rd.ok || string(rd.state_digest_hex[:]) != string(wr.state_digest_hex[:]) {
		fmt.eprintln("Cold-H reboot verify failed")
		os.exit(8)
	}
	cor_dir := fmt.tprintf("%s_corrupt", cold_dir)
	if os.exists(cor_dir) do _ = os.remove_all(cor_dir)
	_ = os.make_directory_all(cor_dir)
	raw_bin, rerr1 := os.read_entire_file(fmt.tprintf("%s\\gen_0000.cold_H.bin", cold_dir), context.allocator)
	raw_man, rerr2 := os.read_entire_file(fmt.tprintf("%s\\MANIFEST.active", cold_dir), context.allocator)
	if rerr1 == nil && rerr2 == nil && len(raw_bin) > 64 {
		_ = os.write_entire_file(fmt.tprintf("%s\\gen_0000.cold_H.bin", cor_dir), raw_bin[:len(raw_bin) - 37])
		_ = os.write_entire_file(fmt.tprintf("%s\\MANIFEST.active", cor_dir), raw_man)
		crd, _ := pw.pw_cold_h_reboot_verify(cor_dir)
		rd.corrupt_frame_rejected = !crd.ok
	}
	if len(raw_bin) > 0 do delete(raw_bin)
	if len(raw_man) > 0 do delete(raw_man)
	if os.exists(cor_dir) do _ = os.remove_all(cor_dir)

	t6 := time.now()
	cruc := pw.run_pw1_g7_crucible(bx, wp, mr, st, et, rd)
	t7 := time.now()

	// Warm alloc check (256 hot cycles)
	models := pw.build_sturmian_models()
	wm := pw.pw_build_sample_mirror()
	luz := [8]u64{0, 1, 2, 3, 5, 6, 7, 8}
	sluz := [8]i64{0, 1, 2, 3, 5, 6, 7, 8}
	fk := wm.poly.folded_ckpt.hot[0].canon_key
	kh := wm.poly.folded_ckpt.hot[0].key_hash
	before_a := track.total_allocation_count
	before_f := track.total_free_count
	sink: u64 = 0
	for cyc in 0..<256 {
		ft := pw.phase_warper_v4_normalize(&models, luz[:], sluz[:], 1)
		dv := pw.deadline_verdict(9, ft.t_min, ft.t_max)
		idx := pw.hot_lookup_exact(wm.poly.folded_ckpt.hot[:], kh, fk)
		t0v := pw.t0_deliver(&wm.poly.folded_ckpt.hot[0], 10)
		ls := pw.lease_validate(&wm.gov, {incarnation = 1, domain_id = 7, warp_gen = 10, req_bit = 1})
		pw.mirror_update_churn_ema(&wm.gov, (cyc & 1) == 0)
		sink += u64(dv) + u64(idx + 1) + u64(t0v) + u64(ls) + u64(wm.gov.churn_ema_q8)
	}
	warm_allocs := track.total_allocation_count - before_a
	warm_frees  := track.total_free_count - before_f

	// 1. Deterministic PHASE-WARPER-A001-RECEIPT.json (literal braces, zero timings!)
	rb := strings.builder_make()
	defer strings.builder_destroy(&rb)
	ws(&rb, "{\n")
	ws(&rb, "  \"campaign\": \"ginger-kitsune-odin-lab-v01\",\n")
	ws(&rb, "  \"run\": \"phase-warper-a001\",\n")
	ws(&rb, "  \"attempt\": \"a001\",\n")
	ws(&rb, "  \"authority\": \"proposed\",\n")
	ws(&rb, "  \"scientific_qualification\": \"HOLD\",\n")
	fmt.sbprintf(&rb, "  \"mirror_bytes\": %d,\n", size_of(pw.Mnemosyne_Mirror_3328))
	fmt.sbprintf(&rb, "  \"hot_record_bytes\": %d,\n", size_of(pw.Hot_Record_64))
	fmt.sbprintf(&rb, "  \"clock_fiber_bytes\": %d,\n", size_of(pw.Clock_Fiber_32))
	fmt.sbprintf(&rb, "  \"poly_zone_bytes\": %d,\n", size_of(pw.Poly_Zone_1152))
	fmt.sbprintf(&rb, "  \"warm_allocs_256\": %d,\n", warm_allocs)
	fmt.sbprintf(&rb, "  \"warm_frees_256\": %d,\n", warm_frees)
	fmt.sbprintf(&rb, "  \"warm_sink_checksum\": %d,\n", sink)

	// G2 boxes
	ws(&rb, "  \"pw1_g2_boxes\": {\n")
	fmt.sbprintf(&rb, "    \"churn_episodes_checked\": %d,\n", bx.churn_episodes_checked)
	fmt.sbprintf(&rb, "    \"churn_non_monotone_gaps\": %d,\n", bx.churn_non_monotone_gaps)
	fmt.sbprintf(&rb, "    \"clock_fault_caught\": %v,\n", bx.clock_fault_caught)
	fmt.sbprintf(&rb, "    \"clock_fault_arrival_ok\": %v,\n", bx.clock_fault_arrival_ok)
	fmt.sbprintf(&rb, "    \"twins_pairs_tested\": %d,\n", bx.twins_pairs_tested)
	fmt.sbprintf(&rb, "    \"twins_future_refused\": %d,\n", bx.twins_future_refused)
	fmt.sbprintf(&rb, "    \"oracle_answers_checked\": %d,\n", bx.oracle_answers_checked)
	fmt.sbprintf(&rb, "    \"oracle_mismatches\": %d\n", bx.oracle_mismatches)
	ws(&rb, "  },\n")

	// G3 warper
	ws(&rb, "  \"pw1_g3_warper\": {\n")
	fmt.sbprintf(&rb, "    \"model_count\": %d,\n", wp.model_count)
	fmt.sbprintf(&rb, "    \"luz_survivors\": %d,\n", wp.luz_survivors)
	fmt.sbprintf(&rb, "    \"luz_t_min\": %d,\n", wp.luz_t_min)
	fmt.sbprintf(&rb, "    \"luz_t_max\": %d,\n", wp.luz_t_max)
	fmt.sbprintf(&rb, "    \"luz_verdict_8_refuse\": %v,\n", wp.luz_verdict_8_refuse)
	fmt.sbprintf(&rb, "    \"luz_verdict_9_unresolved\": %v,\n", wp.luz_verdict_9_unresolved)
	fmt.sbprintf(&rb, "    \"luz_verdict_10_admit\": %v,\n", wp.luz_verdict_10_admit)
	fmt.sbprintf(&rb, "    \"hidden_base_survivors\": %d,\n", wp.hidden_base_survivors)
	fmt.sbprintf(&rb, "    \"hidden_base_lo_bits\": %d,\n", wp.hidden_base_lo_bits)
	fmt.sbprintf(&rb, "    \"hidden_base_hi_bits\": %d,\n", wp.hidden_base_hi_bits)
	fmt.sbprintf(&rb, "    \"hidden_base_t_min\": %d,\n", wp.hidden_base_t_min)
	fmt.sbprintf(&rb, "    \"hidden_base_t_max\": %d,\n", wp.hidden_base_t_max)
	fmt.sbprintf(&rb, "    \"brute_1000_mismatches\": %d,\n", wp.brute_1000_mismatches)
	fmt.sbprintf(&rb, "    \"no_alias_uni_vs_alt\": %v,\n", wp.no_alias_uni_vs_alt)
	fmt.sbprintf(&rb, "    \"alt_scale1_eq_scale4\": %v,\n", wp.alt_scale1_eq_scale4)
	fmt.sbprintf(&rb, "    \"skew85_all_5_phases_match\": %v,\n", wp.skew85_all_5_phases_match)
	fmt.sbprintf(&rb, "    \"skew85_disjoint_from_uni\": %v,\n", wp.skew85_disjoint_from_uni)
	fmt.sbprintf(&rb, "    \"jitter_snap_66667_g0\": %d,\n", wp.jitter_snap_66667_g0)
	fmt.sbprintf(&rb, "    \"jitter_snap_alt_recovered\": %v,\n", wp.jitter_snap_alt_recovered)
	fmt.sbprintf(&rb, "    \"green_law1_admit_vs_refuse\": %v,\n", wp.green_law1_admit_vs_refuse)
	fmt.sbprintf(&rb, "    \"clock_fault_lane_ok\": %v,\n", wp.clock_fault_lane_ok)
	fmt.sbprintf(&rb, "    \"ofa_s256_mismatches\": %d\n", wp.ofa_s256_mismatches)
	ws(&rb, "  },\n")

	// G4 mirror
	ws(&rb, "  \"pw1_g4_mirror\": {\n")
	fmt.sbprintf(&rb, "    \"avalanche_unique_low8\": %d,\n", mr.avalanche_unique_low8)
	fmt.sbprintf(&rb, "    \"forced_collision_false_hits\": %d,\n", mr.forced_collision_false_hits)
	fmt.sbprintf(&rb, "    \"ema_after_96_churn\": %d,\n", mr.ema_after_96_churn)
	fmt.sbprintf(&rb, "    \"ema_after_96_protocol\": %d,\n", mr.ema_after_96_protocol)
	fmt.sbprintf(&rb, "    \"full_pin_refused_replace\": %v,\n", mr.full_pin_refused_replace)
	fmt.sbprintf(&rb, "    \"nested_pin_protected\": %v,\n", mr.nested_pin_protected)
	fmt.sbprintf(&rb, "    \"tier0_clean_delivered\": %v,\n", mr.tier0_clean_delivered)
	fmt.sbprintf(&rb, "    \"tier0_pinned_refused\": %v,\n", mr.tier0_pinned_refused)
	fmt.sbprintf(&rb, "    \"tier0_dirty_refused\": %v,\n", mr.tier0_dirty_refused)
	fmt.sbprintf(&rb, "    \"dblbuf_preserved_both_orders\": %d,\n", mr.dblbuf_preserved_both_orders)
	fmt.sbprintf(&rb, "    \"single_buf_lost_order2\": %v,\n", mr.single_buf_lost_order2)
	fmt.sbprintf(&rb, "    \"stale_inc_refused\": %v,\n", mr.stale_inc_refused)
	fmt.sbprintf(&rb, "    \"stale_dom_gen_refused\": %d,\n", mr.stale_dom_gen_refused)
	fmt.sbprintf(&rb, "    \"aff_mask_refused\": %d,\n", mr.aff_mask_refused)
	fmt.sbprintf(&rb, "    \"wrap_exhaustion_refused\": %v\n", mr.wrap_exhaustion_refused)
	ws(&rb, "  },\n")

	// G5 staging
	ws(&rb, "  \"pw1_g5_staging\": {\n")
	fmt.sbprintf(&rb, "    \"decay_probe_beats_c1\": %v,\n", st.decay_probe_beats_c1)
	fmt.sbprintf(&rb, "    \"decay_probe_beats_c2\": %v,\n", st.decay_probe_beats_c2)
	fmt.sbprintf(&rb, "    \"paid_only_low_offers\": %d,\n", st.paid_only_low_offers)
	fmt.sbprintf(&rb, "    \"shadow_only_late_waste\": %d,\n", st.shadow_only_late_waste)
	fmt.sbprintf(&rb, "    \"decay_probe_late_waste\": %d,\n", st.decay_probe_late_waste)
	ws(&rb, "    \"total_3scen_c1\": {")
	for m in 0..<5 {
		fmt.sbprintf(&rb, "\"%s\": %d", pw.STAGING_MODE_NAMES[m], st.total_3scen_c1[m])
		if m < 4 do ws(&rb, ", ")
	}
	ws(&rb, "},\n")
	ws(&rb, "    \"total_3scen_c2\": {")
	for m in 0..<5 {
		fmt.sbprintf(&rb, "\"%s\": %d", pw.STAGING_MODE_NAMES[m], st.total_3scen_c2[m])
		if m < 4 do ws(&rb, ", ")
	}
	ws(&rb, "},\n")
	ws(&rb, "    \"timeliness_flip_c1_h_counters\": {")
	for m in 0..<5 {
		fmt.sbprintf(&rb, "\"%s\": ", pw.STAGING_MODE_NAMES[m])
		ws(&rb, "{")
		fmt.sbprintf(&rb, "\"h_id\": %d, \"h_timely\": %d, \"h_useful\": %d, \"late_waste\": %d",
			st.scen_c1[2].h_id_tot[m], st.scen_c1[2].h_time_tot[m], st.scen_c1[2].h_use_tot[m], st.scen_c1[2].late_waste[m])
		ws(&rb, "}")
		if m < 4 do ws(&rb, ", ")
	}
	ws(&rb, "}\n")
	ws(&rb, "  },\n")

	// G6 ettin
	ws(&rb, "  \"pw1_g6_ettin\": {\n")
	fmt.sbprintf(&rb, "    \"knife_7_fused\": %d, \"knife_7_bicam\": %d,\n", et.knife_7_fused, et.knife_7_bicam)
	fmt.sbprintf(&rb, "    \"knife_8_fused\": %d, \"knife_8_bicam\": %d,\n", et.knife_8_fused, et.knife_8_bicam)
	fmt.sbprintf(&rb, "    \"knife_9_fused\": %d, \"knife_9_bicam\": %d,\n", et.knife_9_fused, et.knife_9_bicam)
	fmt.sbprintf(&rb, "    \"knife_reversal_exact\": %v,\n", et.knife_reversal_exact)
	fmt.sbprintf(&rb, "    \"sweep_total_cells\": %d, \"sweep_fused_wins\": %d, \"sweep_bicam_wins\": %d, \"sweep_ties\": %d,\n",
		et.sweep_total_cells, et.sweep_fused_wins, et.sweep_bicam_wins, et.sweep_ties)
	fmt.sbprintf(&rb, "    \"pin_drain_17_refused\": %v,\n", et.pin_drain_17_refused)
	fmt.sbprintf(&rb, "    \"actual_log_clean_kept\": %v,\n", et.actual_log_clean_kept)
	fmt.sbprintf(&rb, "    \"actual_log_dirty_bumped\": %v,\n", et.actual_log_dirty_bumped)
	fmt.sbprintf(&rb, "    \"asym_beats_all_static\": %v,\n", et.asym_beats_all_static)
	ws(&rb, "    \"grand_totals\": {\n")
	for r in 0..<6 {
		fmt.sbprintf(&rb, "      \"%s\": ", pw.ETTIN_RIVAL_NAMES[r])
		ws(&rb, "{")
		fmt.sbprintf(&rb, "\"total\": %d, \"switches\": %d, \"missed_dl\": %d", et.grand_total[r], et.grand_switches[r], et.grand_missed_dl[r])
		ws(&rb, "}")
		if r < 5 do ws(&rb, ",")
		ws(&rb, "\n")
	}
	ws(&rb, "    },\n")
	ws(&rb, "    \"suites\": [\n")
	for si in 0..<4 {
		ws(&rb, "      {\n")
		fmt.sbprintf(&rb, "        \"name\": \"%s\",\n", pw.ETTIN_SUITE_NAMES[si])
		ws(&rb, "        \"rivals\": {")
		for r in 0..<6 {
			fmt.sbprintf(&rb, "\"%s\": ", pw.ETTIN_RIVAL_NAMES[r])
			ws(&rb, "{")
			fmt.sbprintf(&rb, "\"total\": %d, \"switches\": %d, \"missed_dl\": %d",
				et.suites[si].total[r], et.suites[si].switches[r], et.suites[si].missed_dl[r])
			ws(&rb, "}")
			if r < 5 do ws(&rb, ", ")
		}
		ws(&rb, "}\n")
		ws(&rb, "      }")
		if si < 3 do ws(&rb, ",")
		ws(&rb, "\n")
	}
	ws(&rb, "    ]\n")
	ws(&rb, "  },\n")

	// Cold-H summary
	ws(&rb, "  \"cold_h\": {\n")
	fmt.sbprintf(&rb, "    \"ok\": %v,\n", rd.ok)
	fmt.sbprintf(&rb, "    \"envelope_abi\": \"0x%08x\",\n", rd.envelope_abi)
	fmt.sbprintf(&rb, "    \"record_count\": %d,\n", rd.record_count)
	fmt.sbprintf(&rb, "    \"incarnation_before\": %d,\n", rd.incarnation_before)
	fmt.sbprintf(&rb, "    \"incarnation_after\": %d,\n", rd.incarnation_after)
	fmt.sbprintf(&rb, "    \"old_lease_refused\": %v,\n", rd.old_lease_refused)
	fmt.sbprintf(&rb, "    \"new_lease_valid\": %v,\n", rd.new_lease_valid)
	fmt.sbprintf(&rb, "    \"reopen_payload_bytes\": %d,\n", rd.reopen_payload_bytes)
	fmt.sbprintf(&rb, "    \"reopen_payload_sha_checks\": %d,\n", rd.reopen_payload_sha_checks)
	fmt.sbprintf(&rb, "    \"max_live_handles\": %d,\n", rd.max_live_handles)
	fmt.sbprintf(&rb, "    \"corrupt_frame_rejected\": %v,\n", rd.corrupt_frame_rejected)
	fmt.sbprintf(&rb, "    \"state_digest_sha256\": \"%s\"\n", string(rd.state_digest_hex[:]))
	ws(&rb, "  },\n")

	// G7 Six-Box benchmark + dev hillclimb summary
	ws(&rb, "  \"pw1_g7_six_box\": {\n")
	fmt.sbprintf(&rb, "    \"dev_chosen_jitter_tol\": %d,\n", cruc.hillclimb.chosen.jitter_tol)
	fmt.sbprintf(&rb, "    \"dev_chosen_churn_thresh_q8\": %d,\n", cruc.hillclimb.chosen.churn_thresh_q8)
	fmt.sbprintf(&rb, "    \"dev_chosen_cheap_len_skip\": %d,\n", cruc.hillclimb.chosen.cheap_len_skip)
	fmt.sbprintf(&rb, "    \"dev_baseline_cost\": %d,\n", cruc.hillclimb.baseline_cost)
	fmt.sbprintf(&rb, "    \"dev_final_cost\": %d,\n", cruc.hillclimb.final_cost)
	fmt.sbprintf(&rb, "    \"oracle_mismatches\": %d,\n", cruc.oracle_mismatches)
	ws(&rb, "    \"rivals\": {\n")
	for r in 0..<5 {
		fmt.sbprintf(&rb, "      \"%s\": ", pw.SIX_BOX_RIVAL_NAMES[r])
		ws(&rb, "{")
		fmt.sbprintf(&rb, "\"grand_cost\": %d, \"grand_hits\": %d, \"oracle_answers\": %d, \"boxes\": ",
			cruc.grand_cost[r], cruc.grand_hits[r], cruc.oracle_answers_per_rival[r])
		ws(&rb, "{")
		for b in 0..<6 {
			fmt.sbprintf(&rb, "\"%s\": %d", pw.BOX_NAMES[b], cruc.per_box_cost[r][b])
			if b < 5 do ws(&rb, ", ")
		}
		ws(&rb, "}, \"hits\": {")
		for b in 0..<6 {
			fmt.sbprintf(&rb, "\"%s\": %d", pw.BOX_NAMES[b], cruc.per_box_hits[r][b])
			if b < 5 do ws(&rb, ", ")
		}
		ws(&rb, "}}")
		if r < 4 do ws(&rb, ",")
		ws(&rb, "\n")
	}
	ws(&rb, "    }\n")
	ws(&rb, "  }\n")
	ws(&rb, "}\n")

	if os.write_entire_file(fmt.tprintf("%s\\PHASE-WARPER-A001-RECEIPT.json", out_dir), rb.buf[:]) != nil {
		fmt.eprintln("Failed to write receipt"); os.exit(10)
	}

	// 2. Deterministic PHASE-WARPER-A001-BETS-LEDGER.json
	bb := strings.builder_make()
	defer strings.builder_destroy(&bb)
	ws(&bb, "{\n")
	ws(&bb, "  \"campaign\": \"ginger-kitsune-odin-lab-v01\",\n")
	ws(&bb, "  \"run\": \"phase-warper-a001\",\n")
	ws(&bb, "  \"authority\": \"proposed\",\n")
	ws(&bb, "  \"scientific_qualification\": \"HOLD\",\n")
	ws(&bb, "  \"bets\": [\n")
	for i in 0..<8 {
		bt := cruc.bets[i]
		ws(&bb, "    {\n")
		fmt.sbprintf(&bb, "      \"id\": \"%s\",\n", bt.id)
		fmt.sbprintf(&bb, "      \"name\": \"%s\",\n", bt.name)
		fmt.sbprintf(&bb, "      \"verdict\": \"%s\",\n", verdict_str(bt.verdict))
		fmt.sbprintf(&bb, "      \"claim\": \"%s\",\n", bt.claim)
		fmt.sbprintf(&bb, "      \"evidence\": \"%s\"\n", bt.evidence)
		ws(&bb, "    }")
		if i < 7 do ws(&bb, ",")
		ws(&bb, "\n")
	}
	ws(&bb, "  ]\n")
	ws(&bb, "}\n")
	if os.write_entire_file(fmt.tprintf("%s\\PHASE-WARPER-A001-BETS-LEDGER.json", out_dir), bb.buf[:]) != nil {
		fmt.eprintln("Failed to write bets ledger"); os.exit(11)
	}

	// 3. Dev-Only Hillclimb Log (PHASE-WARPER-A001-HILLCLIMB-LOG.json)
	hb := strings.builder_make()
	defer strings.builder_destroy(&hb)
	ws(&hb, "{\n")
	ws(&hb, "  \"dev_seeds\": \"1000..1004\",\n")
	ws(&hb, "  \"held_out_peeking\": false,\n")
	fmt.sbprintf(&hb, "  \"baseline_cost\": %d,\n", cruc.hillclimb.baseline_cost)
	fmt.sbprintf(&hb, "  \"final_cost\": %d,\n", cruc.hillclimb.final_cost)
	ws(&hb, "  \"chosen\": {")
	fmt.sbprintf(&hb, "\"jitter_tol\": %d, \"churn_thresh_q8\": %d, \"cheap_len_skip\": %d",
		cruc.hillclimb.chosen.jitter_tol, cruc.hillclimb.chosen.churn_thresh_q8, cruc.hillclimb.chosen.cheap_len_skip)
	ws(&hb, "},\n")
	ws(&hb, "  \"steps\": [\n")
	for i in 0..<cruc.hillclimb.step_count {
		sp := cruc.hillclimb.steps[i]
		ws(&hb, "    {")
		fmt.sbprintf(&hb, "\"step\": %d, \"param\": \"%s\", \"value\": %d, \"dev_cost\": %d, \"accepted\": %v",
			sp.step_idx, sp.param_name, sp.candidate_val, sp.dev_total_cost, sp.accepted)
		ws(&hb, "}")
		if i < cruc.hillclimb.step_count - 1 do ws(&hb, ",")
		ws(&hb, "\n")
	}
	ws(&hb, "  ]\n")
	ws(&hb, "}\n")
	if os.write_entire_file(fmt.tprintf("%s\\PHASE-WARPER-A001-HILLCLIMB-LOG.json", out_dir), hb.buf[:]) != nil {
		fmt.eprintln("Failed to write hillclimb log"); os.exit(12)
	}

	// 4. Isolated Integer-Nanosecond Timing Sidecar
	tb := strings.builder_make()
	defer strings.builder_destroy(&tb)
	ws(&tb, "{\n")
	ws(&tb, "  \"note\": \"Wall-clock timings isolated from deterministic receipt & bets ledger.\",\n")
	fmt.sbprintf(&tb, "  \"pw1_g2_boxes_ns\": %d,\n", i64(time.diff(t0, t1)))
	fmt.sbprintf(&tb, "  \"pw1_g3_warper_ns\": %d,\n", i64(time.diff(t1, t2)))
	fmt.sbprintf(&tb, "  \"pw1_g4_mirror_ns\": %d,\n", i64(time.diff(t2, t3)))
	fmt.sbprintf(&tb, "  \"pw1_g5_staging_ns\": %d,\n", i64(time.diff(t3, t4)))
	fmt.sbprintf(&tb, "  \"pw1_g6_ettin_ns\": %d,\n", i64(time.diff(t4, t5)))
	fmt.sbprintf(&tb, "  \"cold_h_write_reboot_corrupt_ns\": %d,\n", i64(time.diff(t5, t6)))
	fmt.sbprintf(&tb, "  \"pw1_g7_crucible_ns\": %d\n", i64(time.diff(t6, t7)))
	ws(&tb, "}\n")
	if os.write_entire_file(fmt.tprintf("%s\\PHASE-WARPER-A001-TIMING-SIDECAR.json", out_dir), tb.buf[:]) != nil {
		fmt.eprintln("Failed to write timing sidecar"); os.exit(13)
	}

	fmt.printf("PW_A001_OK mirror=%d direct=%d lru=%d gcd=%d v4peer=%d v4fused=%d oracle_mis=%d warm_allocs=%d cold_ok=%v corrupt_rej=%v\n",
		size_of(pw.Mnemosyne_Mirror_3328),
		cruc.grand_cost[0], cruc.grand_cost[1], cruc.grand_cost[2], cruc.grand_cost[3], cruc.grand_cost[4],
		cruc.oracle_mismatches, warm_allocs, rd.ok, rd.corrupt_frame_rejected)
}
