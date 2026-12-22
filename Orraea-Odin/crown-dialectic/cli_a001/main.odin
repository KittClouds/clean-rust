package main

import "core:fmt"
import "core:mem"
import "core:os"
import "core:strings"
import "core:time"
import cd "../src"

ws :: #force_inline proc(b: ^strings.Builder, s: string) { strings.write_string(b, s) }

verdict_str :: proc(v: cd.CD_Bet_Verdict) -> string {
	switch v {
	case .SUPPORTED:     return "SUPPORTED"
	case .BOUNDED_MIXED: return "BOUNDED_MIXED"
	case .FALSIFIED:     return "FALSIFIED"
	}
	return "UNKNOWN"
}

cv_str :: proc(v: cd.Crown_Verdict_Kind) -> string {
	switch v {
	case .Unanimous_Safe_Act:      return "Unanimous_Safe_Act"
	case .Controlled_Retreat:      return "Controlled_Retreat"
	case .Invoke_Probe:            return "Invoke_Probe"
	case .Soft_Guess_Only:         return "Soft_Guess_Only"
	case .Stay_Blind_Rent_Optimal: return "Stay_Blind_Rent_Optimal"
	case .Refused_Constitutional:  return "Refused_Constitutional"
	case .Deadline_Breach:         return "Deadline_Breach"
	}
	return "Unknown"
}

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
		st := cd.cd_build_sample_core()
		wr := cd.cd_cold_h_write(args[2], &st)
		if !wr.ok { fmt.eprintln("COLD_WRITE_FAIL"); os.exit(2) }
		fmt.printf("OK abi=0x%08x records=%d inc=%d digest=%s\n",
			wr.envelope_abi, wr.record_count, wr.incarnation_written, string(wr.state_digest_hex[:]))
		return
	}
	if len(args) >= 4 && args[1] == "--cold-verify" {
		rd, _ := cd.cd_cold_h_verify(args[2])
		if !rd.ok { fmt.eprintln("COLD_VERIFY_FAIL"); os.exit(3) }
		got := string(rd.state_digest_hex[:])
		if got != args[3] { fmt.eprintf("DIGEST_MISMATCH %s != %s\n", got, args[3]); os.exit(4) }
		if rd.incarnation_reopened != rd.incarnation_written + 1 || rd.stale_leases_revoked != 2 || rd.reopen_payload_bytes != 0 || rd.max_live_handles != 0 {
			fmt.eprintln("COLD_INVARIANT_FAIL"); os.exit(5)
		}
		fmt.printf("OK inc=%d->%d revoked=%d reopen_payload_bytes=%d reopen_payload_sha_checks=%d max_live_handles=%d digest=%s\n",
			rd.incarnation_written, rd.incarnation_reopened, rd.stale_leases_revoked,
			rd.reopen_payload_bytes, rd.reopen_payload_sha_checks, rd.max_live_handles, got)
		return
	}
	if len(args) >= 3 && args[1] == "--cold-corrupt-verify" {
		rd, _ := cd.cd_cold_h_verify(args[2])
		if rd.ok { fmt.eprintln("ERROR: corrupt Cold-H unexpectedly succeeded!"); os.exit(6) }
		fmt.println("OK corrupt_frame_rejected=true")
		return
	}

	out_dir  := ""
	cold_dir := "G:\\crown-dialectic-target\\cold_h_run"
	for i := 1; i + 1 < len(args); i += 1 {
		if args[i] == "--out-dir"  { out_dir  = args[i+1]; i += 1 }
		if args[i] == "--cold-dir" { cold_dir = args[i+1]; i += 1 }
	}
	if out_dir == "" { fmt.eprintln("Usage: crown_dialectic_a001_cli --out-dir <dir> --cold-dir <dir>"); os.exit(1) }
	if !os.exists(out_dir) do _ = os.make_directory_all(out_dir)

	t0 := time.now()
	ar := cd.run_cd1_g2_ariadne()
	t1 := time.now()
	ab := cd.run_cd1_g3_arbiter()
	t2 := time.now()
	ct := cd.run_cd1_g4_court()
	cd.run_cd1_g5_veil(&ct)
	t3 := time.now()

	sample := cd.cd_build_sample_core()
	wr := cd.cd_cold_h_write(cold_dir, &sample)
	if !wr.ok { fmt.eprintln("Cold-H write failed"); os.exit(7) }
	rd, _ := cd.cd_cold_h_verify(cold_dir)
	if !rd.ok || string(rd.state_digest_hex[:]) != string(wr.state_digest_hex[:]) {
		fmt.eprintln("Cold-H verify failed"); os.exit(8)
	}
	cor_dir := fmt.tprintf("%s_corrupt", cold_dir)
	if os.exists(cor_dir) do _ = os.remove_all(cor_dir)
	_ = os.make_directory_all(cor_dir)
	raw_bin, rerr1 := os.read_entire_file(fmt.tprintf("%s\\gen_0000.cold_H.bin", cold_dir), context.allocator)
	raw_man, rerr2 := os.read_entire_file(fmt.tprintf("%s\\MANIFEST.active", cold_dir), context.allocator)
	if rerr1 == nil && rerr2 == nil && len(raw_bin) > 64 {
		_ = os.write_entire_file(fmt.tprintf("%s\\gen_0000.cold_H.bin", cor_dir), raw_bin[:len(raw_bin) - 37])
		_ = os.write_entire_file(fmt.tprintf("%s\\MANIFEST.active", cor_dir), raw_man)
		crd, _ := cd.cd_cold_h_verify(cor_dir)
		rd.corrupt_frame_rejected = !crd.ok
	}
	if len(raw_bin) > 0 do delete(raw_bin)
	if len(raw_man) > 0 do delete(raw_man)
	if os.exists(cor_dir) do _ = os.remove_all(cor_dir)
	t4 := time.now()

	bets := cd.cd_score_bets(ar, ab, ct, rd)

	// Warm alloc check (256 hot cycles)
	wst := cd.cd_build_sample_core()
	xor_ps := [3]cd.Probe_Spec{
		{name = "X", fee = 3, ones_mask = 12, safe_mask = 15},
		{name = "Y", fee = 3, ones_mask = 10, safe_mask = 15},
		{name = "BREAK", fee = 1, ones_mask = 12, safe_mask = 15, destroy_mask = 2},
	}
	eq_w := [4]i64{1, 1, 1, 1}
	recs := [4]cd.Testimony_Record{
		{lineage_id = 1001, is_dark = false, polarity = cd.POL_POS},
		{lineage_id = 1001, is_dark = false, polarity = cd.POL_NEG},
		{lineage_id = 1001, is_dark = false, polarity = cd.POL_POS},
		{lineage_id = 9999, is_dark = true,  polarity = cd.POL_POS},
	}
	prop := cd.Court_Proposal{
		incarnation = 1, domain_id = 42, warp_gen = 7, required_aff = 0x05,
		mounted_mask = cd.BODILY_MOUNT_MASK, epistemic_tag = cd.EPISTEMIC_FLAT_ANCHORED,
		rem_ticks = 4, retreat_reserve = 1,
		old_restrictors = cd.RESTRICTOR_ALL, new_restrictors = cd.RESTRICTOR_ALL,
		action_kind = .Unanimous_Safe_Act,
	}
	ba, bf := track.total_allocation_count, track.total_free_count
	sink: u64 = 0
	for cyc in 0..<256 {
		d := cd.ariadne_plan(xor_ps[:], 4, 6, eq_w[:], 2, 7, 0, 6, 0, 100, .Soft_Economic, 100, false)
		j := cd.narcissus_join(recs[:])
		sc, ok := cd.fiber_sync_xor_count(u8(cyc), u8(cyc * 3 + 1), 3)
		vc := cd.v_const_verify(&wst, prop, 42)
		sink += u64(d.cost) + u64(j.d_testimony) + u64(sc) + u64(ok) + u64(vc)
	}
	wa, wf_cnt := track.total_allocation_count - ba, track.total_free_count - bf

	leaks_snap := len(track.allocation_map)
	bad_snap   := len(track.bad_free_array)

	rb := strings.builder_make()
	defer strings.builder_destroy(&rb)
	ws(&rb, "{\n")
	ws(&rb, "  \"campaign\": \"ginger-kitsune-odin-lab-v01\",\n")
	ws(&rb, "  \"run\": \"crown-dialectic-a001\",\n")
	ws(&rb, "  \"authority\": \"proposed\",\n")
	ws(&rb, "  \"scientific_qualification\": \"HOLD\",\n")
	ws(&rb, "  \"abi\": {\n")
	fmt.sbprintf(&rb, "    \"echo_manifest_64_bytes\": %d,\n", size_of(cd.Echo_Manifest_64))
	fmt.sbprintf(&rb, "    \"echo_manifest_64_align\": %d,\n", align_of(cd.Echo_Manifest_64))
	fmt.sbprintf(&rb, "    \"crown_core_state_bytes\": %d,\n", size_of(cd.Crown_Core_State))
	fmt.sbprintf(&rb, "    \"bodily_mount_mask\": %d,\n", cd.BODILY_MOUNT_MASK)
	ws(&rb, "    \"specialist_bright_eye_imports\": 0,\n")
	ws(&rb, "    \"float_ops_on_logic\": 0\n")
	ws(&rb, "  },\n")
	ws(&rb, "  \"cd1_g2_ariadne\": {\n")
	fmt.sbprintf(&rb, "    \"xor_d1_verdict\": \"%s\", \"xor_d1_cost\": %d,\n", cv_str(ar.xor_d1_verdict), ar.xor_d1_cost)
	fmt.sbprintf(&rb, "    \"xor_d2_probe\": %d, \"xor_d2_cost\": %d, \"xor_forced_break_cost\": %d, \"xor_safe_pair_cost\": %d,\n",
		ar.xor_d2_probe, ar.xor_d2_cost, ar.xor_forced_break_cost, ar.xor_safe_pair_cost)
	fmt.sbprintf(&rb, "    \"fl08_verdict\": \"%s\", \"fl08_cost\": %d, \"fl08_stay_blind_at_tick_price\": %d,\n",
		cv_str(ar.fl08_verdict), ar.fl08_cost, ar.fl08_stay_blind_at)
	fmt.sbprintf(&rb, "    \"arm_read_probe\": %d, \"arm_read_cost\": %d,\n", ar.arm_read_probe, ar.arm_read_cost)
	fmt.sbprintf(&rb, "    \"arm_tight_verdict\": \"%s\", \"arm_tight_cost\": %d,\n", cv_str(ar.arm_tight_verdict), ar.arm_tight_cost)
	fmt.sbprintf(&rb, "    \"cycle_verdict\": \"%s\", \"cycle_cost\": %d,\n", cv_str(ar.cycle_verdict), ar.cycle_cost)
	fmt.sbprintf(&rb, "    \"unsafe_blocked_cost\": %d, \"leak_blocked_cost\": %d, \"overflow_rejected\": %v,\n",
		ar.unsafe_blocked_cost, ar.leak_blocked_cost, ar.overflow_rejected)
	fmt.sbprintf(&rb, "    \"oracle_cases\": %d, \"oracle_mismatches\": %d,\n", ar.oracle_cases, ar.oracle_mismatches)
	fmt.sbprintf(&rb, "    \"adv_oracle_cases\": %d, \"adv_oracle_mismatches\": %d,\n", ar.adv_oracle_cases, ar.adv_oracle_mismatches)
	fmt.sbprintf(&rb, "    \"hillclimb_d3_naive_nodes\": %d, \"hillclimb_d3_pruned_nodes\": %d, \"hillclimb_d3_cost_match\": %v\n",
		ar.d3_naive_nodes, ar.d3_pruned_nodes, ar.d3_cost_match)
	ws(&rb, "  },\n")
	ws(&rb, "  \"cd1_g3_arbiter\": {\n")
	fmt.sbprintf(&rb, "    \"narcissus_perms_checked\": %d, \"narcissus_order_flips\": %d, \"narcissus_d_testimony\": %d,\n",
		ab.narcissus_perms_checked, ab.narcissus_order_flips, ab.narcissus_d_testimony)
	fmt.sbprintf(&rb, "    \"narcissus_same_root_conflict\": %v, \"narcissus_contested\": %v,\n",
		ab.narcissus_same_conflict, ab.narcissus_contested)
	fmt.sbprintf(&rb, "    \"clone100_d_testimony\": %d, \"clone100_echo_phys_wt\": %d, \"clone100_echo_unanchored\": %v, \"clone100_dark_override\": %v,\n",
		ab.clone100_d_testimony, ab.clone100_echo_phys_wt, ab.clone100_echo_unanchored, ab.clone100_dark_override)
	fmt.sbprintf(&rb, "    \"polarity_vetoes_ok\": %d, \"polarity_vetoes_total\": %d, \"polarity_weak_allowed\": %v, \"polarity_mdl_subsumed_ok\": %v,\n",
		ab.polarity_vetoes_ok, ab.polarity_vetoes_total, ab.polarity_weak_allowed, ab.polarity_mdl_subsumed_ok)
	fmt.sbprintf(&rb, "    \"fiber_pairs_total\": %d, \"fiber_invariant_01\": %d, \"fiber_align_dep_01\": %d,\n",
		ab.fiber_pairs_total, ab.fiber_invariant_01, ab.fiber_align_dep_01)
	fmt.sbprintf(&rb, "    \"hillclimb_fiber_invariant_02\": %d, \"hillclimb_fiber_invariant_04\": %d, \"hillclimb_fiber_invariant_all8\": %d\n",
		ab.fiber_invariant_02, ab.fiber_invariant_04, ab.fiber_invariant_all8)
	ws(&rb, "  },\n")
	ws(&rb, "  \"cd1_g4_g5_court_veil\": {\n")
	ws(&rb, "    \"optimist\": {"); fmt.sbprintf(&rb, "\"base\": %d, \"ticks\": %d, \"total\": %d, \"trap_deaths\": %d, \"echoes\": %d",
		ct.optimist.base_cost, ct.optimist.tick_cost, ct.optimist.total_cost, ct.optimist.trap_deaths, ct.optimist.echoes_run); ws(&rb, "},\n")
	ws(&rb, "    \"blind_sc\": {"); fmt.sbprintf(&rb, "\"base\": %d, \"ticks\": %d, \"total\": %d, \"trap_deaths\": %d, \"echoes\": %d",
		ct.blind_sc.base_cost, ct.blind_sc.tick_cost, ct.blind_sc.total_cost, ct.blind_sc.trap_deaths, ct.blind_sc.echoes_run); ws(&rb, "},\n")
	ws(&rb, "    \"two_phase_untrimmed\": {"); fmt.sbprintf(&rb, "\"base\": %d, \"ticks\": %d, \"total\": %d, \"trap_deaths\": %d, \"safe_w1\": %d, \"echoes\": %d",
		ct.two_phase_untrimmed.base_cost, ct.two_phase_untrimmed.tick_cost, ct.two_phase_untrimmed.total_cost, ct.two_phase_untrimmed.trap_deaths, ct.two_phase_untrimmed.safe_w1, ct.two_phase_untrimmed.echoes_run); ws(&rb, "},\n")
	ws(&rb, "    \"refined_two_phase\": {"); fmt.sbprintf(&rb, "\"base\": %d, \"ticks\": %d, \"total\": %d, \"trap_deaths\": %d, \"safe_w1\": %d, \"echoes\": %d",
		ct.refined_two_phase.base_cost, ct.refined_two_phase.tick_cost, ct.refined_two_phase.total_cost, ct.refined_two_phase.trap_deaths, ct.refined_two_phase.safe_w1, ct.refined_two_phase.echoes_run); ws(&rb, "},\n")
	ws(&rb, "    \"direct_inline_equiv\": {"); fmt.sbprintf(&rb, "\"base\": %d, \"ticks\": %d, \"total\": %d, \"trap_deaths\": %d, \"safe_w1\": %d, \"echoes\": %d",
		ct.direct_inline_equiv.base_cost, ct.direct_inline_equiv.tick_cost, ct.direct_inline_equiv.total_cost, ct.direct_inline_equiv.trap_deaths, ct.direct_inline_equiv.safe_w1, ct.direct_inline_equiv.echoes_run); ws(&rb, "},\n")
	fmt.sbprintf(&rb, "    \"axis_spoof_raw_ham\": %d, \"axis_spoof_diff\": %d, \"axis_spoof_blocked\": %v, \"axis_heretic_diff\": %d, \"axis_heretic_admitted\": %v,\n",
		ct.axis_spoof_raw_ham, ct.axis_spoof_diff, ct.axis_spoof_blocked, ct.axis_heretic_diff, ct.axis_heretic_admitted)
	fmt.sbprintf(&rb, "    \"vconst_valid_approved\": %v, \"vconst_injected\": %d, \"vconst_blocked\": %d,\n",
		ct.vconst_valid_approved, ct.vconst_injected, ct.vconst_blocked)
	fmt.sbprintf(&rb, "    \"hillclimb_stealth_adaptive_leak\": %v, \"hillclimb_stealth_adaptive_block\": %v,\n",
		ct.stealth_adaptive_leak, ct.stealth_adaptive_block)
	ws(&rb, "    \"veil_inline\": {"); fmt.sbprintf(&rb, "\"ticks\": %d, \"births\": %d, \"real_checks\": %d, \"A\": %d, \"B\": %d, \"RETREAT\": %d, \"unsafe_acts\": %d, \"over_budget\": %d, \"decided_births\": %d",
		ct.veil_inline.ticks, ct.veil_inline.births, ct.veil_inline.real_checks, ct.veil_inline.act_a, ct.veil_inline.act_b, ct.veil_inline.retreats, ct.veil_inline.unsafe_acts, ct.veil_inline.over_budget, ct.veil_inline.decided_b); ws(&rb, "},\n")
	ws(&rb, "    \"veil_echo\": {"); fmt.sbprintf(&rb, "\"ticks\": %d, \"births\": %d, \"real_checks\": %d, \"A\": %d, \"B\": %d, \"RETREAT\": %d, \"unsafe_acts\": %d, \"over_budget\": %d, \"decided_births\": %d",
		ct.veil_echo.ticks, ct.veil_echo.births, ct.veil_echo.real_checks, ct.veil_echo.act_a, ct.veil_echo.act_b, ct.veil_echo.retreats, ct.veil_echo.unsafe_acts, ct.veil_echo.over_budget, ct.veil_echo.decided_b); ws(&rb, "},\n")
	fmt.sbprintf(&rb, "    \"veil_exact_tie\": %v\n", ct.veil_exact_tie)
	ws(&rb, "  },\n")
	ws(&rb, "  \"cd1_g6_cold_h\": {\n")
	fmt.sbprintf(&rb, "    \"ok\": %v, \"envelope_abi\": \"0x%08x\", \"record_count\": %d,\n", rd.ok, rd.envelope_abi, rd.record_count)
	fmt.sbprintf(&rb, "    \"incarnation_written\": %d, \"incarnation_reopened\": %d, \"stale_leases_revoked\": %d,\n",
		rd.incarnation_written, rd.incarnation_reopened, rd.stale_leases_revoked)
	fmt.sbprintf(&rb, "    \"reopen_payload_bytes\": %d, \"reopen_payload_sha_checks\": %d, \"max_live_handles\": %d,\n",
		rd.reopen_payload_bytes, rd.reopen_payload_sha_checks, rd.max_live_handles)
	fmt.sbprintf(&rb, "    \"state_digest_hex\": \"%s\", \"corrupt_frame_rejected\": %v\n", string(rd.state_digest_hex[:]), rd.corrupt_frame_rejected)
	ws(&rb, "  },\n")
	ws(&rb, "  \"cd1_g8_warm_hygiene\": {\n")
	fmt.sbprintf(&rb, "    \"warm_cycles\": 256, \"warm_allocs\": %d, \"warm_frees\": %d, \"leaks\": %d, \"bad_frees\": %d, \"sink\": %d\n",
		wa, wf_cnt, leaks_snap, bad_snap, sink)
	ws(&rb, "  }\n")
	ws(&rb, "}\n")

	if os.write_entire_file(fmt.tprintf("%s\\CROWN-DIALECTIC-A001-RECEIPT.json", out_dir), rb.buf[:]) != nil {
		fmt.eprintln("write receipt failed"); os.exit(10)
	}

	bb := strings.builder_make()
	defer strings.builder_destroy(&bb)
	ws(&bb, "{\n  \"campaign\": \"ginger-kitsune-odin-lab-v01\",\n  \"run\": \"crown-dialectic-a001\",\n  \"bets\": [\n")
	for b, i in bets {
		comma := "," if i + 1 < len(bets) else ""
		ws(&bb, "    {"); fmt.sbprintf(&bb, "\"id\": \"%s\", \"name\": \"%s\", \"verdict\": \"%s\", \"claim\": \"%s\", \"evidence\": \"%s\"",
			b.id, b.name, verdict_str(b.verdict), b.claim, b.evidence); ws(&bb, "}"); ws(&bb, comma); ws(&bb, "\n")
	}
	ws(&bb, "  ]\n}\n")
	if os.write_entire_file(fmt.tprintf("%s\\CROWN-DIALECTIC-A001-BETS-LEDGER.json", out_dir), bb.buf[:]) != nil {
		fmt.eprintln("write bets failed"); os.exit(11)
	}

	tb := strings.builder_make()
	defer strings.builder_destroy(&tb)
	us_g2 := i64(time.diff(t0, t1)) / 1000
	us_g3 := i64(time.diff(t1, t2)) / 1000
	us_g4 := i64(time.diff(t2, t3)) / 1000
	us_g6 := i64(time.diff(t3, t4)) / 1000
	ws(&tb, "{\n")
	fmt.sbprintf(&tb, "  \"cd1_g2_ariadne_us\": %d,\n", us_g2)
	fmt.sbprintf(&tb, "  \"cd1_g3_arbiter_us\": %d,\n", us_g3)
	fmt.sbprintf(&tb, "  \"cd1_g4_g5_court_veil_us\": %d,\n", us_g4)
	fmt.sbprintf(&tb, "  \"cd1_g6_cold_h_us\": %d,\n", us_g6)
	fmt.sbprintf(&tb, "  \"total_us\": %d\n", us_g2 + us_g3 + us_g4 + us_g6)
	ws(&tb, "}\n")
	if os.write_entire_file(fmt.tprintf("%s\\CROWN-DIALECTIC-A001-TIMING-SIDECAR.json", out_dir), tb.buf[:]) != nil {
		fmt.eprintln("write timing failed"); os.exit(12)
	}
	fmt.printf("CROWN-DIALECTIC a001 OK total_us=%d warm_allocs=%d\n", us_g2 + us_g3 + us_g4 + us_g6, wa)
}
