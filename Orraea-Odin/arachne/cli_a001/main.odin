package main

import "core:fmt"
import "core:mem"
import "core:os"
import "core:strings"
import "core:time"
import ar "../src"

ws :: #force_inline proc(b: ^strings.Builder, s: string) { strings.write_string(b, s) }

verdict_str :: proc(v: ar.AR_Bet_Verdict) -> string {
	switch v {
	case .SUPPORTED:     return "SUPPORTED"
	case .BOUNDED_MIXED: return "BOUNDED_MIXED"
	case .FALSIFIED:     return "FALSIFIED"
	}
	return "UNKNOWN"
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
		st := ar.ar_build_sample_core()
		wr := ar.ar_cold_h_write(args[2], &st)
		if !wr.ok { fmt.eprintln("COLD_WRITE_FAIL"); os.exit(2) }
		fmt.printf("OK abi=0x%08x records=%d edges=%d portals=%d pins=%d digest=%s\n",
			wr.envelope_abi, wr.record_count, wr.edges_recovered, wr.portals_recovered, wr.obligation_pins_preserved, string(wr.state_digest_hex[:]))
		return
	}
	if len(args) >= 4 && args[1] == "--cold-verify" {
		rd, _ := ar.ar_cold_h_verify(args[2])
		if !rd.ok { fmt.eprintln("COLD_VERIFY_FAIL"); os.exit(3) }
		got := string(rd.state_digest_hex[:])
		if got != args[3] { fmt.eprintf("DIGEST_MISMATCH %s != %s\n", got, args[3]); os.exit(4) }
		fmt.printf("OK reopen_payload_bytes=%d reopen_payload_sha_checks=%d max_live_handles=%d portals=%d pins=%d digest=%s\n",
			rd.reopen_payload_bytes, rd.reopen_payload_sha_checks, rd.max_live_handles, rd.portals_recovered, rd.obligation_pins_preserved, got)
		return
	}
	if len(args) >= 3 && args[1] == "--cold-corrupt-verify" {
		rd, _ := ar.ar_cold_h_verify(args[2])
		if rd.ok { fmt.eprintln("ERROR: corrupt Cold-H unexpectedly succeeded!"); os.exit(6) }
		fmt.println("OK corrupt_frame_rejected=true")
		return
	}

	out_dir  := ""
	cold_dir := "G:\\arachne-target\\cold_h_run"
	for i := 1; i + 1 < len(args); i += 1 {
		if args[i] == "--out-dir"  { out_dir  = args[i+1]; i += 1 }
		if args[i] == "--cold-dir" { cold_dir = args[i+1]; i += 1 }
	}
	if out_dir == "" { fmt.eprintln("Usage: arachne_a001_cli --out-dir <dir> --cold-dir <dir>"); os.exit(1) }
	if !os.exists(out_dir) do _ = os.make_directory_all(out_dir)

	t0 := time.now()
	wf := ar.run_ar1_g2_wavefront()
	t1 := time.now()
	mv := ar.run_ar1_g3_movement()
	t2 := time.now()
	sr := ar.run_ar1_g4_g5_silk_rim()
	t3 := time.now()
	jt := ar.run_ar1_g6_joint_crucible()
	t4 := time.now()

	sample := ar.ar_build_sample_core()
	wr := ar.ar_cold_h_write(cold_dir, &sample)
	if !wr.ok { fmt.eprintln("Cold-H write failed"); os.exit(7) }
	rd, _ := ar.ar_cold_h_verify(cold_dir)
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
		crd, _ := ar.ar_cold_h_verify(cor_dir)
		rd.corrupt_frame_rejected = !crd.ok
	}
	if len(raw_bin) > 0 do delete(raw_bin)
	if len(raw_man) > 0 do delete(raw_man)
	if os.exists(cor_dir) do _ = os.remove_all(cor_dir)
	t5 := time.now()

	bets := ar.ar_score_bets(wf, mv, sr, jt, rd)

	// Warm alloc check (256 hot cycles)
	wst := ar.ar_build_sample_core()
	portal := wst.portals[0]
	ba, bf := track.total_allocation_count, track.total_free_count
	sink: u64 = 0
	for cyc in 0..<256 {
		hp := ar.hub_penalty_eff(&wst.nodes[0])
		rl := ar.silk_relax(&wst.edges[0], u32(140 + cyc), 5)
		hv := ar.eval_loop_holonomy(true, (cyc & 1) == 0, false)
		pv := ar.admit_phys_silk(5, 1, 2, 1, 1, 1, 2, true, 10, true, &portal)
		sink += u64(hp) + u64(rl) + u64(hv) + u64(pv)
	}
	wa, wf_cnt := track.total_allocation_count - ba, track.total_free_count - bf

	rb := strings.builder_make()
	defer strings.builder_destroy(&rb)
	ws(&rb, "{\n")
	ws(&rb, "  \"campaign\": \"ginger-kitsune-odin-lab-v01\",\n")
	ws(&rb, "  \"run\": \"arachne-a001\",\n")
	ws(&rb, "  \"attempt\": \"a001\",\n")
	ws(&rb, "  \"authority\": \"proposed\",\n")
	ws(&rb, "  \"scientific_qualification\": \"HOLD\",\n")
	fmt.sbprintf(&rb, "  \"core_state_bytes\": %d,\n", size_of(ar.Arachne_Core_State))
	fmt.sbprintf(&rb, "  \"plastic_edge_32_bytes\": %d,\n", size_of(ar.Plastic_Edge_32))
	fmt.sbprintf(&rb, "  \"plastic_edge_32_align\": %d,\n", align_of(ar.Plastic_Edge_32))
	fmt.sbprintf(&rb, "  \"rim_portal_bytes\": %d,\n", size_of(ar.Rim_Portal_16))
	fmt.sbprintf(&rb, "  \"pareto_label_bytes\": %d,\n", size_of(ar.Pareto_Label_8))
	fmt.sbprintf(&rb, "  \"warm_allocs_256\": %d, \"warm_frees_256\": %d, \"warm_sink_checksum\": %d,\n", wa, wf_cnt, sink)

	ws(&rb, "  \"ar1_g2_wavefront\": {\n")
	fmt.sbprintf(&rb, "    \"kind_violations\": %d, \"c_phys_mutations\": %d,\n", wf.kind_violations, wf.c_phys_mutations)
	fmt.sbprintf(&rb, "    \"fwd_shift_ahead\": %d, \"fwd_shift_behind\": %d, \"bwd_retreat_pops\": %d,\n", wf.fwd_shift_ahead, wf.fwd_shift_behind, wf.bwd_retreat_pops)
	fmt.sbprintf(&rb, "    \"witness_rt6_lex_failed\": %v, \"witness_rt6_p4_passed\": %v,\n", wf.witness_rt6_lex_failed, wf.witness_rt6_p4_passed)
	fmt.sbprintf(&rb, "    \"rand_1000_graphs\": %d, \"lex_false_exclusions\": %d, \"pareto4_false_exclusions\": %d\n", wf.rand_1000_graphs, wf.lex_false_exclusions, wf.pareto4_false_exclusions)
	ws(&rb, "  },\n")

	ws(&rb, "  \"ar1_g3_movement\": {\n")
	fmt.sbprintf(&rb, "    \"hub_ht_deg24\": %d, \"toxic_naive_chose_hub\": %v, \"toxic_arachne_detoured\": %v,\n", mv.hub_ht_deg24, mv.toxic_naive_chose_hub, mv.toxic_arachne_detoured)
	fmt.sbprintf(&rb, "    \"civ_deg_only_detoured\": %v, \"civ_arachne_took_hub\": %v, \"betrayal_reset_clean_ok\": %v,\n", mv.civ_deg_only_detoured, mv.civ_arachne_took_hub, mv.betrayal_reset_clean_ok)
	fmt.sbprintf(&rb, "    \"well_floor_w3\": %d, \"asc4_event_only_stuck\": %d, \"asc4_dual_clock_relaxed\": %d,\n", mv.well_floor_w3, mv.asc4_event_only_stuck, mv.asc4_dual_clock_relaxed)
	fmt.sbprintf(&rb, "    \"belnap_opp_blocks_support\": %v, \"grid128_updates\": %d, \"grid128_mismatches\": %d,\n", mv.belnap_opp_blocks_support, mv.grid128_updates, mv.grid128_mismatches)
	fmt.sbprintf(&rb, "    \"grid128_mean_touch_pct_x100\": %d, \"asc2_affected\": %d, \"asc2_repaired\": %d, \"asc2_nav_unresolved\": %d\n", mv.grid128_mean_touch_x100, mv.asc2_affected, mv.asc2_repaired, mv.asc2_nav_unresolved)
	ws(&rb, "  },\n")

	ws(&rb, "  \"ar1_g4_g5_silk_rim\": {\n")
	fmt.sbprintf(&rb, "    \"rt5_1piton_refused\": %v, \"rt5_2piton_expendable\": %v, \"rt6_1piton_sustainable\": %v,\n", sr.rt5_1piton_refused, sr.rt5_2piton_expendable, sr.rt6_1piton_sustainable)
	fmt.sbprintf(&rb, "    \"unstable_anchor_refused\": %v, \"loud_stealth_refused\": %v, \"obligation_pins_recorded\": %d,\n", sr.unstable_anchor_refused, sr.loud_stealth_refused, sr.obligation_pins_recorded)
	fmt.sbprintf(&rb, "    \"asc1_clipped_unresolved\": %v, \"asc1_unfolded_nontrivial\": %v, \"asc1_inchart_trivial\": %v\n", sr.asc1_clipped_unresolved, sr.asc1_unfolded_nontrivial, sr.asc1_inchart_trivial)
	ws(&rb, "  },\n")

	ws(&rb, "  \"ar1_g6_joint_crucible\": {\n")
	fmt.sbprintf(&rb, "    \"full_beats_all_4\": %v, \"zero_trips_all_arms\": %v,\n", jt.full_beats_all_4, jt.zero_trips_all_arms)
	fmt.sbprintf(&rb, "    \"phys_silk_dividend\": %d, \"syzygy_dividend\": %d, \"arachne_dividend\": %d,\n", jt.phys_silk_dividend, jt.syzygy_dividend, jt.arachne_dividend)
	ws(&rb, "    \"arms\": {\n")
	for a in 0..<5 {
		sc := jt.arms[a]
		fmt.sbprintf(&rb, "      \"%s\": ", ar.JOINT_ARM_NAMES[a])
		ws(&rb, "{")
		fmt.sbprintf(&rb, "\"solved\": %d, \"trips\": %d, \"cost\": %d, \"net\": %d", sc.solved, sc.trips, sc.cost, sc.net)
		ws(&rb, "}")
		if a < 4 do ws(&rb, ",")
		ws(&rb, "\n")
	}
	ws(&rb, "    }\n")
	ws(&rb, "  },\n")

	ws(&rb, "  \"cold_h\": {\n")
	fmt.sbprintf(&rb, "    \"ok\": %v, \"envelope_abi\": \"0x%08x\", \"record_count\": %d,\n", rd.ok, rd.envelope_abi, rd.record_count)
	fmt.sbprintf(&rb, "    \"portals_recovered\": %d, \"obligation_pins_preserved\": %d, \"edges_recovered\": %d,\n", rd.portals_recovered, rd.obligation_pins_preserved, rd.edges_recovered)
	fmt.sbprintf(&rb, "    \"reopen_payload_bytes\": %d, \"reopen_payload_sha_checks\": %d, \"max_live_handles\": %d,\n", rd.reopen_payload_bytes, rd.reopen_payload_sha_checks, rd.max_live_handles)
	fmt.sbprintf(&rb, "    \"corrupt_frame_rejected\": %v, \"state_digest_sha256\": \"%s\"\n", rd.corrupt_frame_rejected, string(rd.state_digest_hex[:]))
	ws(&rb, "  }\n")
	ws(&rb, "}\n")
	if os.write_entire_file(fmt.tprintf("%s\\ARACHNE-A001-RECEIPT.json", out_dir), rb.buf[:]) != nil { fmt.eprintln("write receipt fail"); os.exit(10) }

	bb := strings.builder_make()
	defer strings.builder_destroy(&bb)
	ws(&bb, "{\n")
	ws(&bb, "  \"campaign\": \"ginger-kitsune-odin-lab-v01\",\n")
	ws(&bb, "  \"run\": \"arachne-a001\",\n")
	ws(&bb, "  \"authority\": \"proposed\",\n")
	ws(&bb, "  \"scientific_qualification\": \"HOLD\",\n")
	ws(&bb, "  \"bets\": [\n")
	for i in 0..<8 {
		bt := bets[i]
		ws(&bb, "    {\n")
		fmt.sbprintf(&bb, "      \"id\": \"%s\", \"name\": \"%s\", \"verdict\": \"%s\",\n", bt.id, bt.name, verdict_str(bt.verdict))
		fmt.sbprintf(&bb, "      \"claim\": \"%s\", \"evidence\": \"%s\"\n", bt.claim, bt.evidence)
		ws(&bb, "    }")
		if i < 7 do ws(&bb, ",")
		ws(&bb, "\n")
	}
	ws(&bb, "  ]\n")
	ws(&bb, "}\n")
	if os.write_entire_file(fmt.tprintf("%s\\ARACHNE-A001-BETS-LEDGER.json", out_dir), bb.buf[:]) != nil { fmt.eprintln("write bets fail"); os.exit(11) }

	tb := strings.builder_make()
	defer strings.builder_destroy(&tb)
	ws(&tb, "{\n")
	ws(&tb, "  \"note\": \"Wall-clock timings isolated from deterministic receipt & bets ledger.\",\n")
	fmt.sbprintf(&tb, "  \"ar1_g2_wavefront_ns\": %d,\n", i64(time.diff(t0, t1)))
	fmt.sbprintf(&tb, "  \"ar1_g3_movement_ns\": %d,\n", i64(time.diff(t1, t2)))
	fmt.sbprintf(&tb, "  \"ar1_g4_g5_silk_rim_ns\": %d,\n", i64(time.diff(t2, t3)))
	fmt.sbprintf(&tb, "  \"ar1_g6_joint_ns\": %d,\n", i64(time.diff(t3, t4)))
	fmt.sbprintf(&tb, "  \"cold_h_write_verify_corrupt_ns\": %d\n", i64(time.diff(t4, t5)))
	ws(&tb, "}\n")
	if os.write_entire_file(fmt.tprintf("%s\\ARACHNE-A001-TIMING-SIDECAR.json", out_dir), tb.buf[:]) != nil { fmt.eprintln("write timing fail"); os.exit(12) }

	fmt.printf("AR_A001_OK core=%d lex_fe=%d p4_fe=%d touch_x100=%d full_net=%d pins=%d warm_allocs=%d cold_ok=%v corrupt_rej=%v\n",
		size_of(ar.Arachne_Core_State), wf.lex_false_exclusions, wf.pareto4_false_exclusions,
		mv.grid128_mean_touch_x100, jt.arms[4].net, rd.obligation_pins_preserved, wa, rd.ok, rd.corrupt_frame_rejected)
}
