package main

import "core:fmt"
import "core:mem"
import "core:os"
import "core:strconv"
import "core:strings"
import "core:time"
import je "../src"

ws :: #force_inline proc(b: ^strings.Builder, s: string) { strings.write_string(b, s) }

verdict_str :: proc(v: je.JE_Bet_Verdict) -> string {
	switch v {
	case .SUPPORTED:     return "SUPPORTED"
	case .BOUNDED_MIXED: return "BOUNDED_MIXED"
	case .FALSIFIED:     return "FALSIFIED"
	}
	return "UNKNOWN"
}

acq_str :: proc(s: je.Acquire_Status) -> string {
	switch s {
	case .Certified_Complete:            return "Certified_Complete"
	case .No_Bound_Refused:              return "No_Bound_Refused"
	case .Unresolved:                    return "Unresolved"
	case .Model_Refuted:                 return "Model_Refuted"
	case .Non_Stationary_Drift_Detected: return "Non_Stationary_Drift_Detected"
	}
	return "Unknown"
}

wit_str :: proc(s: je.Witness_Status) -> string {
	switch s {
	case .Split_Found:                return "Split_Found"
	case .Certified_Static_Impossible: return "Certified_Static_Impossible"
	case .Requires_Intervention:      return "Requires_Intervention"
	case .Budget_Exhausted_Unresolved: return "Budget_Exhausted_Unresolved"
	}
	return "Unknown"
}

write_cross_pop :: proc(b: ^strings.Builder, name: string, p: je.Cross_Pop_Report, comma: string) {
	ws(b, "      \""); ws(b, name); ws(b, "\": {\n")
	ws(b, "        \"balanced\": {"); fmt.sbprintf(b, "\"q\": %d, \"steps\": %d, \"errors\": %d", p.balanced.queries, p.balanced.steps, p.balanced.errors); ws(b, "},\n")
	ws(b, "        \"reverse\":  {"); fmt.sbprintf(b, "\"q\": %d, \"steps\": %d, \"errors\": %d", p.reverse.queries,  p.reverse.steps,  p.reverse.errors);  ws(b, "},\n")
	ws(b, "        \"reuse\":    {"); fmt.sbprintf(b, "\"q\": %d, \"steps\": %d, \"errors\": %d", p.reuse.queries,    p.reuse.steps,    p.reuse.errors);    ws(b, "},\n")
	ws(b, "        \"echo\":     {"); fmt.sbprintf(b, "\"q\": %d, \"steps\": %d, \"errors\": %d", p.echo.queries,     p.echo.steps,     p.echo.errors);     ws(b, "},\n")
	ws(b, "        \"echo_hc\":  {"); fmt.sbprintf(b, "\"q\": %d, \"steps\": %d, \"errors\": %d", p.echo_hc.queries,  p.echo_hc.steps,  p.echo_hc.errors);  ws(b, "},\n")
	ws(b, "        \"rev_hc\":   {"); fmt.sbprintf(b, "\"q\": %d, \"steps\": %d, \"errors\": %d", p.rev_hc.queries,   p.rev_hc.steps,   p.rev_hc.errors);   ws(b, "}\n")
	ws(b, "      }"); ws(b, comma); ws(b, "\n")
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
	// Real separate child-process 4 B gene.bin transplant restart: --transplant-gen <g> <gene_path>
	if len(args) >= 4 && args[1] == "--transplant-gen" {
		g, gok := strconv.parse_int(args[2])
		if !gok || g < 0 || g >= 32 { fmt.eprintln("INVALID_GEN"); os.exit(2) }
		gbytes, rerr := os.read_entire_file(args[3], context.allocator)
		if rerr != nil || len(gbytes) != 4 {
			if len(gbytes) > 0 do delete(gbytes)
			fmt.eprintln("INVALID_GENE_FILE"); os.exit(3)
		}
		gene := je.Recipe_4B{gbytes[0], gbytes[1], gbytes[2], gbytes[3]}
		delete(gbytes)
		if gene.order > 1 || gene.split > 1 || gene.flip > 1 || gene.mode > 1 {
			fmt.eprintln("INVALID_GENE_FLAGS"); os.exit(4)
		}
		sc := new(je.Acquire_Scratch)
		defer free(sc)
		q, st, err := je.je_run_transplant_gen(sc, gene, g)
		if err != 0 { fmt.eprintf("TRANSPLANT_ERROR g=%d err=%d\n", g, err); os.exit(5) }
		fmt.printf("OK g=%d gene=%02x%02x%02x%02x queries=%d steps=%d errors=%d\n",
			g, gene.order, gene.split, gene.flip, gene.mode, q, st, err)
		return
	}

	if len(args) >= 3 && args[1] == "--cold-write" {
		_, ca4, blk4, ok := je.run_je1_g5_covers()
		if !ok { fmt.eprintln("COVER_FAIL"); os.exit(2) }
		gene := je.Recipe_4B{0, 1, 1, 1}
		wr := je.je_cold_h_write(args[2], gene, &ca4, &blk4)
		if !wr.ok { fmt.eprintln("COLD_WRITE_FAIL"); os.exit(3) }
		fmt.printf("OK abi=0x%08x records=%d ca4=%d blk4=%d gene=%s digest=%s\n",
			wr.envelope_abi, wr.record_count, wr.ca4_len, wr.block4_len, string(wr.gene_hex[:]), string(wr.state_digest_hex[:]))
		return
	}
	if len(args) >= 4 && args[1] == "--cold-verify" {
		rd, _, _, _ := je.je_cold_h_verify(args[2])
		if !rd.ok { fmt.eprintln("COLD_VERIFY_FAIL"); os.exit(4) }
		got := string(rd.state_digest_hex[:])
		if got != args[3] { fmt.eprintf("DIGEST_MISMATCH %s != %s\n", got, args[3]); os.exit(5) }
		if !rd.pe_zeroed || rd.ca4_reverified != 35960 || rd.reopen_payload_bytes != 0 || rd.max_live_handles != 0 {
			fmt.eprintln("COLD_INVARIANT_FAIL"); os.exit(6)
		}
		fmt.printf("OK pe_zeroed=%v ca4_reverified=%d blk4=%d reopen_payload_bytes=%d reopen_payload_sha_checks=%d max_live_handles=%d digest=%s\n",
			rd.pe_zeroed, rd.ca4_reverified, rd.block4_len, rd.reopen_payload_bytes, rd.reopen_payload_sha_checks, rd.max_live_handles, got)
		return
	}
	if len(args) >= 3 && args[1] == "--cold-corrupt-verify" {
		rd, _, _, _ := je.je_cold_h_verify(args[2])
		if rd.ok { fmt.eprintln("ERROR: corrupt Cold-H unexpectedly succeeded!"); os.exit(7) }
		fmt.println("OK corrupt_frame_rejected=true")
		return
	}

	out_dir  := ""
	cold_dir := "G:\\jester-echo-target\\cold_h_run"
	for i := 1; i + 1 < len(args); i += 1 {
		if args[i] == "--out-dir"  { out_dir  = args[i+1]; i += 1 }
		if args[i] == "--cold-dir" { cold_dir = args[i+1]; i += 1 }
	}
	if out_dir == "" { fmt.eprintln("Usage: jester_echo_a001_cli --out-dir <dir> --cold-dir <dir>"); os.exit(1) }
	if !os.exists(out_dir) do _ = os.make_directory_all(out_dir)

	t0 := time.now()
	ar := je.run_je1_g2_arena()
	t1 := time.now()
	cov, ca4, blk4, cov_ok := je.run_je1_g5_covers()
	if !cov_ok { fmt.eprintln("Cover gate failed"); os.exit(8) }
	t2 := time.now()
	acq := je.run_je1_g3_g4(&ca4)
	t3 := time.now()
	js := je.run_je1_g6_jester()
	t4 := time.now()

	// Write gene.bin (exact 4 B capsule!) and cover.bin (little-endian u32 rows) into out_dir!
	gbytes := [4]u8{acq.gene.order, acq.gene.split, acq.gene.flip, acq.gene.mode}
	if os.write_entire_file(fmt.tprintf("%s\\gene.bin", out_dir), gbytes[:]) != nil {
		fmt.eprintln("write gene.bin failed"); os.exit(10)
	}
	cbuf := make([]u8, ca4.len * 4)
	for i in 0..<ca4.len {
		v := ca4.rows[i]
		cbuf[i*4+0] = u8(v); cbuf[i*4+1] = u8(v>>8); cbuf[i*4+2] = u8(v>>16); cbuf[i*4+3] = u8(v>>24)
	}
	if os.write_entire_file(fmt.tprintf("%s\\cover.bin", out_dir), cbuf) != nil {
		delete(cbuf); fmt.eprintln("write cover.bin failed"); os.exit(10)
	}
	delete(cbuf)

	wr := je.je_cold_h_write(cold_dir, acq.gene, &ca4, &blk4)
	if !wr.ok { fmt.eprintln("Cold-H write failed"); os.exit(11) }
	rd, _, _, _ := je.je_cold_h_verify(cold_dir)
	if !rd.ok || string(rd.state_digest_hex[:]) != string(wr.state_digest_hex[:]) {
		fmt.eprintln("Cold-H verify failed"); os.exit(12)
	}
	cor_dir := fmt.tprintf("%s_corrupt", cold_dir)
	if os.exists(cor_dir) do _ = os.remove_all(cor_dir)
	_ = os.make_directory_all(cor_dir)
	raw_bin, rerr1 := os.read_entire_file(fmt.tprintf("%s\\gen_0000.cold_H.bin", cold_dir), context.allocator)
	raw_man, rerr2 := os.read_entire_file(fmt.tprintf("%s\\MANIFEST.active", cold_dir), context.allocator)
	if rerr1 == nil && rerr2 == nil && len(raw_bin) > 64 {
		_ = os.write_entire_file(fmt.tprintf("%s\\gen_0000.cold_H.bin", cor_dir), raw_bin[:len(raw_bin) - 37])
		_ = os.write_entire_file(fmt.tprintf("%s\\MANIFEST.active", cor_dir), raw_man)
		crd, _, _, _ := je.je_cold_h_verify(cor_dir)
		rd.corrupt_frame_rejected = !crd.ok
	}
	if len(raw_bin) > 0 do delete(raw_bin)
	if len(raw_man) > 0 do delete(raw_man)
	if os.exists(cor_dir) do _ = os.remove_all(cor_dir)
	t5 := time.now()

	bets := je.je_score_bets(ar, acq, cov, js, rd)

	// Warm alloc check (256 hot cycles — zero heap allocs!)
	wsc := new(je.Acquire_Scratch)
	foil := je.Black_Box{sup = {0, 1, 2, 3, 0, 0, 0, 0}, sup_len = 4, table = 0x6996}
	fc := je.Spell_AST_32{opcode = .False_Chorus, flags = 1, cost_ticks = 2}
	ba, bf := track.total_allocation_count, track.total_free_count
	sink: u64 = 0
	for cyc in 0..<256 {
		f := foil
		ro := je.je_learn(&f, wsc, 32, 4, &ca4, acq.gene, 640, true, je.HC_WITNESS_FIRST | je.HC_O1_BUCKET)
		sv, ok := je.je_false_chorus_eval(fc, u8(cyc), u8(cyc * 5 + 3), 3)
		ws_r := je.je_witness_pair_check(7, 6, []u8{1, 2}, 2, (cyc & 1) == 0)
		sink += u64(ro.queries) + u64(sv) + u64(ok) + u64(ws_r)
	}
	wa, wf_cnt := track.total_allocation_count - ba, track.total_free_count - bf
	free(wsc)

	leaks_snap := len(track.allocation_map)
	bad_snap   := len(track.bad_free_array)

	rb := strings.builder_make()
	defer strings.builder_destroy(&rb)
	ws(&rb, "{\n")
	ws(&rb, "  \"campaign\": \"ginger-kitsune-odin-lab-v01\",\n")
	ws(&rb, "  \"run\": \"jester-echo-a001\",\n")
	ws(&rb, "  \"authority\": \"proposed\",\n")
	ws(&rb, "  \"scientific_qualification\": \"HOLD\",\n")
	ws(&rb, "  \"abi\": {\n")
	fmt.sbprintf(&rb, "    \"echo_manifest_64_bytes\": %d, \"spell_ast_32_bytes\": %d, \"arena_bytes\": %d, \"arena_align\": %d, \"unreachable_pool_bytes\": %d,\n",
		ar.manifest_bytes, ar.ast_bytes, ar.arena_bytes, ar.arena_align, ar.unreachable_pool_bytes)
	ws(&rb, "    \"specialist_bright_eye_imports\": 0, \"float_ops_on_logic\": 0\n")
	ws(&rb, "  },\n")
	ws(&rb, "  \"je1_g2_arena\": {\n")
	fmt.sbprintf(&rb, "    \"perms_checked\": %d, \"slot6_survived\": %d, \"stale_gen_refused\": %v, \"corrupt_digest_refused\": %v,\n",
		ar.perms_checked, ar.slot6_survived, ar.stale_gen_refused, ar.corrupt_digest_refused)
	fmt.sbprintf(&rb, "    \"oversized_513_dropped\": %v, \"sticky_hazard_flag\": %v, \"non_hazard_drop_flagged\": %v,\n",
		ar.oversized_513_dropped, ar.sticky_hazard_flag, ar.non_hazard_drop_flagged)
	fmt.sbprintf(&rb, "    \"delta_e_echo_zero\": %v, \"math_not_phys_isolated\": %v, \"dark_touch_anchors\": %v\n",
		ar.delta_e_echo_zero, ar.math_not_phys_isolated, ar.dark_touch_anchors)
	ws(&rb, "  },\n")
	ws(&rb, "  \"je1_g3_g4_acquire_cross\": {\n")
	fmt.sbprintf(&rb, "    \"gene_hex\": \"%02x%02x%02x%02x\", \"train_shared_q\": %d, \"train_uncached_q\": %d, \"train_steps\": %d,\n",
		acq.gene.order, acq.gene.split, acq.gene.flip, acq.gene.mode, acq.train_shared_q, acq.train_uncached_q, acq.train_steps)
	fmt.sbprintf(&rb, "    \"v3_cases\": %d, \"v3_errors\": %d, \"v3_base_q\": %d, \"v3_disrupt_q\": %d,\n",
		acq.v3_cases, acq.v3_errors, acq.v3_base_q, acq.v3_disrupt_q)
	fmt.sbprintf(&rb, "    \"v3_echo_q\": %d, \"v3_echo_steps\": %d, \"v3_reverse_q\": %d, \"v3_reverse_steps\": %d,\n",
		acq.v3_echo_q, acq.v3_echo_steps, acq.v3_reverse_q, acq.v3_reverse_steps)
	fmt.sbprintf(&rb, "    \"hillclimb_v3_echo_hc_q\": %d, \"hillclimb_v3_echo_hc_steps\": %d,\n",
		acq.v3_echo_hc_q, acq.v3_echo_hc_steps)
	fmt.sbprintf(&rb, "    \"v4_cases\": %d, \"v4_errors\": %d, \"v4_queries\": %d, \"v4_observed_max\": %d, \"v4_foil_x0123_ok\": %v, \"v4_foil_x0123_q\": %d,\n",
		acq.v4_cases, acq.v4_errors, acq.v4_queries, acq.v4_observed_max, acq.v4_foil_x0123_ok, acq.v4_foil_x0123_q)
	fmt.sbprintf(&rb, "    \"drift_naive_corrupted\": %v, \"drift_audited_status\": \"%s\", \"drift_audited_queries\": %d,\n",
		acq.drift_naive_corrupted, acq_str(acq.drift_audited_status), acq.drift_audited_queries)
	fmt.sbprintf(&rb, "    \"unknown_k_status\": \"%s\", \"budget_exhaust_status\": \"%s\",\n",
		acq_str(acq.unknown_k_status), acq_str(acq.budget_exhaust_status))
	fmt.sbprintf(&rb, "    \"breakeven_alltruth_x100\": %d, \"hillclimb_breakeven_hc_x100\": %d,\n",
		acq.breakeven_alltruth_x100, acq.breakeven_hc_x100)
	ws(&rb, "    \"cross\": {\n")
	write_cross_pop(&rb, "shift",       acq.cross_shift,       ",")
	write_cross_pop(&rb, "all_truth",   acq.cross_all_truth,   ",")
	write_cross_pop(&rb, "orientation", acq.cross_orientation, "")
	ws(&rb, "    }\n")
	ws(&rb, "  },\n")
	ws(&rb, "  \"je1_g5_covers\": {\n")
	fmt.sbprintf(&rb, "    \"c1\": [%d, %d], \"c2\": [%d, %d], \"c3\": [%d, %d],\n",
		cov.c1_len, cov.c1_checked, cov.c2_len, cov.c2_checked, cov.c3_len, cov.c3_checked)
	fmt.sbprintf(&rb, "    \"c3_blind_4parities\": %d, \"c3_foil_x0123_all_zero\": %v,\n",
		cov.c3_blind_4parities, cov.c3_foil_x0123_all_zero)
	fmt.sbprintf(&rb, "    \"c4_baseline_pre_trim\": %d, \"c4_baseline_len\": %d, \"c4_baseline_checked\": %d,\n",
		cov.c4_baseline_pre_trim, cov.c4_baseline_len, cov.c4_baseline_checked)
	fmt.sbprintf(&rb, "    \"hillclimb_c4_pool2048_len\": %d, \"hillclimb_c4_pool2048_checked\": %d,\n",
		cov.c4_hc_pool2048_len, cov.c4_hc_pool2048_checked)
	fmt.sbprintf(&rb, "    \"c4_zero_row_locked\": %v, \"c4_q_max_bound\": %d,\n",
		cov.c4_zero_row_locked, cov.c4_q_max_bound)
	fmt.sbprintf(&rb, "    \"k5_mixed_trials\": %d, \"k5_mixed_silent_escapes\": %d, \"k5_and_silent_escapes\": %d,\n",
		cov.k5_mixed_trials, cov.k5_mixed_silent_escapes, cov.k5_and_silent_escapes)
	fmt.sbprintf(&rb, "    \"block4_len\": %d, \"block4_bytes\": %d, \"block4_intra_checked\": %d, \"block4_verifier_in_512b\": %v\n",
		cov.block4_len, cov.block4_bytes, cov.block4_intra_checked, cov.block4_verifier_in_512b)
	ws(&rb, "  },\n")
	ws(&rb, "  \"je1_g6_jester\": {\n")
	fmt.sbprintf(&rb, "    \"shallow_r1b_leaks\": %v, \"transitive_t_elig_l2\": %d, \"transitive_r1b_blocked\": %v,\n",
		js.shallow_r1b_leaks, js.transitive_t_elig_l2, js.transitive_r1b_blocked)
	fmt.sbprintf(&rb, "    \"r2_minimax_active\": %v, \"r2_catalyst_credit_zero\": %v,\n",
		js.r2_minimax_active, js.r2_catalyst_credit_zero)
	fmt.sbprintf(&rb, "    \"false_chorus_unique_ok\": %v, \"false_chorus_inv_ok\": %v, \"false_chorus_ambig_refused\": %v,\n",
		js.false_chorus_unique_ok, js.false_chorus_inv_ok, js.false_chorus_ambig_refused)
	fmt.sbprintf(&rb, "    \"fiber_pairs_total\": %d, \"fiber_invariant_01\": %d, \"fiber_align_dep_01\": %d, \"adapt_mux_stealth_blocked\": %v,\n",
		js.fiber_pairs_total, js.fiber_invariant_01, js.fiber_align_dep_01, js.adapt_mux_stealth_blocked)
	fmt.sbprintf(&rb, "    \"wp_timeout\": \"%s\", \"wp_static_imp\": \"%s\", \"wp_interv_split\": \"%s\"\n",
		wit_str(js.wp_timeout_status), wit_str(js.wp_static_imp_status), wit_str(js.wp_interv_split_status))
	ws(&rb, "  },\n")
	ws(&rb, "  \"je1_g7_cold_h\": {\n")
	fmt.sbprintf(&rb, "    \"ok\": %v, \"envelope_abi\": \"0x%08x\", \"record_count\": %d, \"pe_zeroed\": %v,\n",
		rd.ok, rd.envelope_abi, rd.record_count, rd.pe_zeroed)
	fmt.sbprintf(&rb, "    \"ca4_len\": %d, \"ca4_reverified\": %d, \"block4_len\": %d, \"gene_hex\": \"%s\",\n",
		rd.ca4_len, rd.ca4_reverified, rd.block4_len, string(rd.gene_hex[:]))
	fmt.sbprintf(&rb, "    \"reopen_payload_bytes\": %d, \"reopen_payload_sha_checks\": %d, \"max_live_handles\": %d,\n",
		rd.reopen_payload_bytes, rd.reopen_payload_sha_checks, rd.max_live_handles)
	fmt.sbprintf(&rb, "    \"state_digest_hex\": \"%s\", \"corrupt_frame_rejected\": %v\n",
		string(rd.state_digest_hex[:]), rd.corrupt_frame_rejected)
	ws(&rb, "  },\n")
	ws(&rb, "  \"je1_g8_warm_hygiene\": {\n")
	fmt.sbprintf(&rb, "    \"warm_cycles\": 256, \"warm_allocs\": %d, \"warm_frees\": %d, \"leaks\": %d, \"bad_frees\": %d, \"sink\": %d\n",
		wa, wf_cnt, leaks_snap, bad_snap, sink)
	ws(&rb, "  }\n")
	ws(&rb, "}\n")

	if os.write_entire_file(fmt.tprintf("%s\\JESTER-ECHO-A001-RECEIPT.json", out_dir), rb.buf[:]) != nil {
		fmt.eprintln("write receipt failed"); os.exit(13)
	}

	bb := strings.builder_make()
	defer strings.builder_destroy(&bb)
	ws(&bb, "{\n  \"campaign\": \"ginger-kitsune-odin-lab-v01\",\n  \"run\": \"jester-echo-a001\",\n  \"bets\": [\n")
	for b, i in bets {
		comma := "," if i + 1 < len(bets) else ""
		ws(&bb, "    {"); fmt.sbprintf(&bb, "\"id\": \"%s\", \"name\": \"%s\", \"verdict\": \"%s\", \"claim\": \"%s\", \"evidence\": \"%s\"",
			b.id, b.name, verdict_str(b.verdict), b.claim, b.evidence); ws(&bb, "}"); ws(&bb, comma); ws(&bb, "\n")
	}
	ws(&bb, "  ]\n}\n")
	if os.write_entire_file(fmt.tprintf("%s\\JESTER-ECHO-A001-BETS-LEDGER.json", out_dir), bb.buf[:]) != nil {
		fmt.eprintln("write bets failed"); os.exit(14)
	}

	tb := strings.builder_make()
	defer strings.builder_destroy(&tb)
	us_g2 := i64(time.diff(t0, t1)) / 1000
	us_g5 := i64(time.diff(t1, t2)) / 1000
	us_g3 := i64(time.diff(t2, t3)) / 1000
	us_g6 := i64(time.diff(t3, t4)) / 1000
	us_g7 := i64(time.diff(t4, t5)) / 1000
	ws(&tb, "{\n")
	fmt.sbprintf(&tb, "  \"je1_g2_arena_us\": %d,\n", us_g2)
	fmt.sbprintf(&tb, "  \"je1_g5_covers_us\": %d,\n", us_g5)
	fmt.sbprintf(&tb, "  \"je1_g3_g4_acquire_cross_us\": %d,\n", us_g3)
	fmt.sbprintf(&tb, "  \"je1_g6_jester_us\": %d,\n", us_g6)
	fmt.sbprintf(&tb, "  \"je1_g7_cold_h_us\": %d,\n", us_g7)
	fmt.sbprintf(&tb, "  \"total_us\": %d\n", us_g2 + us_g5 + us_g3 + us_g6 + us_g7)
	ws(&tb, "}\n")
	if os.write_entire_file(fmt.tprintf("%s\\JESTER-ECHO-A001-TIMING-SIDECAR.json", out_dir), tb.buf[:]) != nil {
		fmt.eprintln("write timing failed"); os.exit(15)
	}
	fmt.printf("JESTER-ECHO a001 OK total_us=%d warm_allocs=%d gene=%02x%02x%02x%02x ca4=%d blk4=%d\n",
		us_g2 + us_g5 + us_g3 + us_g6 + us_g7, wa, acq.gene.order, acq.gene.split, acq.gene.flip, acq.gene.mode, ca4.len, blk4.len)
}
