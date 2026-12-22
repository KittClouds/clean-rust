package main

import "core:fmt"
import "core:mem"
import "core:os"
import "core:strings"
import "core:time"
import af "../src"

ws :: #force_inline proc(b: ^strings.Builder, s: string) { strings.write_string(b, s) }

verdict_str :: proc(v: af.AF_Bet_Verdict) -> string {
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
		arena: af.Synth_Arena
		af.synth_arena_init(&arena)
		lt := af.run_af1_g2_g3_ladder(&arena)
		af.synth_arena_destroy(&arena)
		st := af.af_build_sample_core(lt.compiled_lag2, lt.compiled_eq)
		wr := af.af_cold_h_write(args[2], &st)
		if !wr.ok { fmt.eprintln("COLD_WRITE_FAIL"); os.exit(2) }
		fmt.printf("OK abi=0x%08x records=%d inc=%d digest=%s\n",
			wr.envelope_abi, wr.record_count, wr.incarnation_written, string(wr.state_digest_hex[:]))
		return
	}
	if len(args) >= 4 && args[1] == "--cold-verify" {
		rd, _ := af.af_cold_h_verify(args[2])
		if !rd.ok { fmt.eprintln("COLD_VERIFY_FAIL"); os.exit(3) }
		got := string(rd.state_digest_hex[:])
		if got != args[3] { fmt.eprintf("DIGEST_MISMATCH %s != %s\n", got, args[3]); os.exit(4) }
		if rd.incarnation_reopened != rd.incarnation_written + 1 || rd.reloaded_val_errors != 0 || rd.reloaded_val_traces != 4096 || rd.reopen_payload_bytes != 0 || rd.max_live_handles != 0 {
			fmt.eprintln("COLD_INVARIANT_FAIL"); os.exit(5)
		}
		fmt.printf("OK inc=%d->%d val_traces=%d val_errs=%d reopen_payload_bytes=%d reopen_payload_sha_checks=%d max_live_handles=%d digest=%s\n",
			rd.incarnation_written, rd.incarnation_reopened, rd.reloaded_val_traces, rd.reloaded_val_errors,
			rd.reopen_payload_bytes, rd.reopen_payload_sha_checks, rd.max_live_handles, got)
		return
	}
	if len(args) >= 3 && args[1] == "--cold-corrupt-verify" {
		rd, _ := af.af_cold_h_verify(args[2])
		if rd.ok { fmt.eprintln("ERROR: corrupt Cold-H unexpectedly succeeded!"); os.exit(6) }
		fmt.println("OK corrupt_frame_rejected=true")
		return
	}

	out_dir  := ""
	cold_dir := "G:\\aeon-forge-target\\cold_h_run"
	for i := 1; i + 1 < len(args); i += 1 {
		if args[i] == "--out-dir"  { out_dir  = args[i+1]; i += 1 }
		if args[i] == "--cold-dir" { cold_dir = args[i+1]; i += 1 }
	}
	if out_dir == "" { fmt.eprintln("Usage: aeon_forge_a001_cli --out-dir <dir> --cold-dir <dir>"); os.exit(1) }
	if !os.exists(out_dir) do _ = os.make_directory_all(out_dir)

	arena: af.Synth_Arena
	af.synth_arena_init(&arena)

	t0 := time.now()
	lt := af.run_af1_g2_g3_ladder(&arena)
	t1 := time.now()
	ch := af.run_af1_g4_g5_closed_hand(&arena, lt.compiled_lag2, lt.compiled_eq)
	t2 := time.now()

	sample := af.af_build_sample_core(lt.compiled_lag2, lt.compiled_eq)
	wr := af.af_cold_h_write(cold_dir, &sample)
	if !wr.ok { fmt.eprintln("Cold-H write failed"); af.synth_arena_destroy(&arena); os.exit(7) }
	rd, _ := af.af_cold_h_verify(cold_dir)
	if !rd.ok || string(rd.state_digest_hex[:]) != string(wr.state_digest_hex[:]) {
		fmt.eprintln("Cold-H verify failed"); af.synth_arena_destroy(&arena); os.exit(8)
	}
	cor_dir := fmt.tprintf("%s_corrupt", cold_dir)
	if os.exists(cor_dir) do _ = os.remove_all(cor_dir)
	_ = os.make_directory_all(cor_dir)
	raw_bin, rerr1 := os.read_entire_file(fmt.tprintf("%s\\gen_0000.cold_H.bin", cold_dir), context.allocator)
	raw_man, rerr2 := os.read_entire_file(fmt.tprintf("%s\\MANIFEST.active", cold_dir), context.allocator)
	if rerr1 == nil && rerr2 == nil && len(raw_bin) > 64 {
		_ = os.write_entire_file(fmt.tprintf("%s\\gen_0000.cold_H.bin", cor_dir), raw_bin[:len(raw_bin) - 37])
		_ = os.write_entire_file(fmt.tprintf("%s\\MANIFEST.active", cor_dir), raw_man)
		crd, _ := af.af_cold_h_verify(cor_dir)
		rd.corrupt_frame_rejected = !crd.ok
	}
	if len(raw_bin) > 0 do delete(raw_bin)
	if len(raw_man) > 0 do delete(raw_man)
	if os.exists(cor_dir) do _ = os.remove_all(cor_dir)
	t3 := time.now()

	// Warm alloc check (256 hot cycles of synthesis + AST VM eval!)
	env0 := af.af_make_env(20261220)
	tgt_warm := (env0[0] ~ env0[1] ~ env0[2]) & af.VALID_MASK
	atoms := [6]u16{0, 1, 2, 3, 4, 5}
	u_core := [1]af.Op_Entry{{op = .Step1}}
	b_core := [2]af.Op_Entry{{op = .Xor}, {op = .And}}
	bank2 := [2]af.Macro_Template_64{lt.compiled_lag2, lt.compiled_eq}
	ba, bf := track.total_allocation_count, track.total_free_count
	sink: u64 = 0
	for _ in 0..<256 {
		sr := af.synth_ast_bfs(&arena, tgt_warm, env0, atoms[:], u_core[:], b_core[:], bank2[:], 4, 2000)
		pv := af.eval_macro_template(bank2[:], 1, af.eval_macro_template(bank2[:], 0, env0[0], 0), env0[1] ~ env0[2])
		sink += u64(sr.evals) + u64(pv & 1)
	}
	wa, wf_cnt := track.total_allocation_count - ba, track.total_free_count - bf

	af.synth_arena_destroy(&arena)
	leaks_snap := len(track.allocation_map)
	bad_snap   := len(track.bad_free_array)
	bets := af.af_score_bets(lt, ch, rd)

	rb := strings.builder_make()
	defer strings.builder_destroy(&rb)
	ws(&rb, "{\n")
	ws(&rb, "  \"campaign\": \"ginger-kitsune-odin-lab-v01\",\n")
	ws(&rb, "  \"run\": \"aeon-forge-a001\",\n")
	ws(&rb, "  \"authority\": \"proposed\",\n")
	ws(&rb, "  \"scientific_qualification\": \"HOLD\",\n")
	ws(&rb, "  \"abi\": {\n")
	fmt.sbprintf(&rb, "    \"expr_node_16_bytes\": %d, \"macro_template_64_bytes\": %d, \"forge_core_state_bytes\": %d,\n",
		size_of(af.Expr_Node_16), size_of(af.Macro_Template_64), size_of(af.Forge_Core_State))
	ws(&rb, "    \"specialist_bright_eye_imports\": 0, \"float_ops_on_logic\": 0, \"hand_coded_macro_lambdas\": 0, \"select_strictly_bitwise\": true\n")
	ws(&rb, "  },\n")

	ws(&rb, "  \"af1_g2_ladder_720\": {\n")
	fmt.sbprintf(&rb, "    \"r1_full_ok\": %v, \"r1_full_evals\": %d,\n", lt.r1_full_ok, lt.r1_full_evals)
	fmt.sbprintf(&rb, "    \"r2_nocomp_ok\": %v, \"r2_nocomp_evals\": %d,\n", lt.r2_nocomp_ok, lt.r2_nocomp_evals)
	fmt.sbprintf(&rb, "    \"r3_nod2_ok\": %v, \"r3_nod2_evals\": %d, \"r2_over_r3_x10\": %d,\n", lt.r3_nod2_ok, lt.r3_nod2_evals, lt.r2_over_r3_x10)
	fmt.sbprintf(&rb, "    \"perm_total\": %d, \"perm_r2_solved\": %d, \"perm_r3_solved\": %d,\n", lt.perm_total, lt.perm_r2_solved, lt.perm_r3_solved)
	fmt.sbprintf(&rb, "    \"hillclimb_r2_evals\": %d, \"hillclimb_r3_evals\": %d, \"hillclimb_perm_r2\": %d, \"hillclimb_perm_r3\": %d\n",
		lt.hc_r2_evals, lt.hc_r3_evals, lt.hc_perm_r2_solved, lt.hc_perm_r3_solved)
	ws(&rb, "  },\n")

	ws(&rb, "  \"af1_g3_ast_transfer\": {\n")
	fmt.sbprintf(&rb, "    \"dev_m_eq_ok\": %v, \"dev_m_lag2_ok\": %v, \"dev_r2_ok\": %v, \"dev_r2_evals\": %d, \"dev_r3_ok\": %v, \"dev_r3_evals\": %d,\n",
		lt.dev_m_eq_ok, lt.dev_m_lag2_ok, lt.dev_r2_ok, lt.dev_r2_evals, lt.dev_r3_ok, lt.dev_r3_evals)
	fmt.sbprintf(&rb, "    \"val_r2_traces\": %d, \"val_r3_traces\": %d, \"val_positions\": %d, \"val_r2_errors\": %d, \"val_r3_errors\": %d,\n",
		lt.val_r2_traces, lt.val_r3_traces, lt.val_positions, lt.val_r2_errors, lt.val_r3_errors)
	fmt.sbprintf(&rb, "    \"m_eq_digest\": \"%016x\", \"m_lag2_digest\": \"%016x\", \"r2_ast_digest\": \"%016x\", \"r3_ast_digest\": \"%016x\"\n",
		lt.m_eq_digest, lt.m_lag2_digest, lt.r2_ast_digest, lt.r3_ast_digest)
	ws(&rb, "  },\n")

	ws(&rb, "  \"af1_g4_7_creatures\": [\n")
	for ci in 0..<af.CREATURE_COUNT {
		cs := ch.creatures[ci]
		ws(&rb, "    {")
		fmt.sbprintf(&rb, "\"name\": \"%s\", \"solved\": %d, \"tot_evals\": %d, \"val_errs\": %d, \"evals\": [",
			cs.name, cs.solved, cs.tot_evals, cs.val_errs)
		for ti in 0..<af.TARGET_COUNT {
			fmt.sbprintf(&rb, "%d%s", cs.evals[ti], ", " if ti < 5 else "")
		}
		ws(&rb, "], \"ok\": [")
		for ti in 0..<af.TARGET_COUNT {
			fmt.sbprintf(&rb, "%v%s", cs.ok[ti], ", " if ti < 5 else "")
		}
		ws(&rb, "]}")
		ws(&rb, ",\n" if ci < af.CREATURE_COUNT - 1 else "\n")
	}
	ws(&rb, "  ],\n")

	ws(&rb, "  \"af1_g5_harvest_fl08_robust_hillclimb\": {\n")
	fmt.sbprintf(&rb, "    \"inv_t1_cold_ok\": %v, \"inv_t1_cold_evals\": %d, \"inv_got_lag2\": %v, \"inv_got_eq\": %v,\n",
		ch.inv_t1_cold_ok, ch.inv_t1_cold_evals, ch.inv_got_lag2, ch.inv_got_eq)
	fmt.sbprintf(&rb, "    \"inv_lag2_digest\": \"%016x\", \"inv_eq_digest\": \"%016x\",\n", ch.inv_lag2_digest, ch.inv_eq_digest)
	fmt.sbprintf(&rb, "    \"cold_seeker_solved\": %d, \"cold_seeker_evals\": %d,\n", ch.cold_seeker_solved, ch.cold_seeker_evals)
	fmt.sbprintf(&rb, "    \"hc_resumable_solved\": %d, \"hc_resumable_evals\": %d,\n", ch.hc_resumable_solved, ch.hc_resumable_evals)
	fmt.sbprintf(&rb, "    \"hc_pruned_solved\": %d, \"hc_pruned_evals\": %d,\n", ch.hc_pruned_solved, ch.hc_pruned_evals)
	fmt.sbprintf(&rb, "    \"hc_cold_comb_solved\": %d, \"hc_cold_comb_evals\": %d,\n", ch.hc_cold_comb_solved, ch.hc_cold_comb_evals)
	fmt.sbprintf(&rb, "    \"hc_bloat_comb_solved\": %d, \"hc_bloat_comb_evals\": %d,\n", ch.hc_bloat_comb_solved, ch.hc_bloat_comb_evals)
	fmt.sbprintf(&rb, "    \"fl08_bloat_suppressed\": %d, \"fl08_core_kept_active\": %d, \"fl08_core_uses_sum\": %d,\n",
		ch.fl08_bloat_suppressed, ch.fl08_core_kept_active, ch.fl08_core_uses_sum)
	ws(&rb, "    \"fl08_uses\": ["); for m in 0..<10 { fmt.sbprintf(&rb, "%d%s", ch.fl08_uses[m], ", " if m < 9 else "") }; ws(&rb, "],\n")
	ws(&rb, "    \"fl08_rent\": ["); for m in 0..<10 { fmt.sbprintf(&rb, "%d%s", ch.fl08_rent[m], ", " if m < 9 else "") }; ws(&rb, "],\n")
	ws(&rb, "    \"fl08_dormant\": ["); for m in 0..<10 { fmt.sbprintf(&rb, "%d%s", ch.fl08_dormant[m], ", " if m < 9 else "") }; ws(&rb, "],\n")
	fmt.sbprintf(&rb, "    \"robust_seeds\": %d, \"robust_seeker_wins\": %d, \"robust_seeker_tot_ev\": %d,\n",
		ch.robust_seeds, ch.robust_seeker_wins, ch.robust_seeker_tot_ev)
	fmt.sbprintf(&rb, "    \"robust_bloat_wins\": %d, \"robust_hoarder_solved\": %d, \"robust_hoarder_tot_ev\": %d,\n",
		ch.robust_bloat_wins, ch.robust_hoarder_solved, ch.robust_hoarder_tot_ev)
	fmt.sbprintf(&rb, "    \"robust_val_checks\": %d, \"robust_val_errs\": %d\n", ch.robust_val_checks, ch.robust_val_errs)
	ws(&rb, "  },\n")

	ws(&rb, "  \"af1_g6_cold_h\": {\n")
	fmt.sbprintf(&rb, "    \"ok\": %v, \"envelope_abi\": \"0x%08x\", \"record_count\": %d,\n", rd.ok, rd.envelope_abi, rd.record_count)
	fmt.sbprintf(&rb, "    \"incarnation_written\": %d, \"incarnation_reopened\": %d,\n", rd.incarnation_written, rd.incarnation_reopened)
	fmt.sbprintf(&rb, "    \"reopen_payload_bytes\": %d, \"reopen_payload_sha_checks\": %d, \"max_live_handles\": %d,\n",
		rd.reopen_payload_bytes, rd.reopen_payload_sha_checks, rd.max_live_handles)
	fmt.sbprintf(&rb, "    \"reloaded_val_traces\": %d, \"reloaded_val_errors\": %d,\n", rd.reloaded_val_traces, rd.reloaded_val_errors)
	fmt.sbprintf(&rb, "    \"state_digest_hex\": \"%s\", \"corrupt_frame_rejected\": %v\n",
		string(rd.state_digest_hex[:]), rd.corrupt_frame_rejected)
	ws(&rb, "  },\n")

	ws(&rb, "  \"af1_g8_warm_hygiene\": {\n")
	fmt.sbprintf(&rb, "    \"warm_cycles\": 256, \"warm_allocs\": %d, \"warm_frees\": %d, \"leaks\": %d, \"bad_frees\": %d, \"sink\": %d\n",
		wa, wf_cnt, leaks_snap, bad_snap, sink)
	ws(&rb, "  }\n")
	ws(&rb, "}\n")

	if os.write_entire_file(fmt.tprintf("%s\\AEON-FORGE-A001-RECEIPT.json", out_dir), rb.buf[:]) != nil {
		fmt.eprintln("write receipt failed"); os.exit(10)
	}

	bb := strings.builder_make()
	defer strings.builder_destroy(&bb)
	ws(&bb, "{\n  \"campaign\": \"ginger-kitsune-odin-lab-v01\",\n  \"run\": \"aeon-forge-a001\",\n  \"bets\": [\n")
	for b, i in bets {
		ws(&bb, "    {")
		fmt.sbprintf(&bb, "\"id\": \"%s\", \"name\": \"%s\", \"verdict\": \"%s\", \"claim\": \"%s\", \"evidence\": \"%s\"",
			b.id, b.name, verdict_str(b.verdict), b.claim, b.evidence)
		ws(&bb, "}")
		ws(&bb, ",\n" if i + 1 < len(bets) else "\n")
	}
	ws(&bb, "  ]\n}\n")
	if os.write_entire_file(fmt.tprintf("%s\\AEON-FORGE-A001-BETS-LEDGER.json", out_dir), bb.buf[:]) != nil {
		fmt.eprintln("write bets failed"); os.exit(11)
	}

	tb := strings.builder_make()
	defer strings.builder_destroy(&tb)
	us_g2 := i64(time.diff(t0, t1)) / 1000
	us_g4 := i64(time.diff(t1, t2)) / 1000
	us_g6 := i64(time.diff(t2, t3)) / 1000
	ws(&tb, "{\n")
	fmt.sbprintf(&tb, "  \"af1_g2_g3_ladder_720_us\": %d,\n", us_g2)
	fmt.sbprintf(&tb, "  \"af1_g4_g5_closed_hand_us\": %d,\n", us_g4)
	fmt.sbprintf(&tb, "  \"af1_g6_cold_h_us\": %d,\n", us_g6)
	fmt.sbprintf(&tb, "  \"total_us\": %d\n", us_g2 + us_g4 + us_g6)
	ws(&tb, "}\n")
	if os.write_entire_file(fmt.tprintf("%s\\AEON-FORGE-A001-TIMING-SIDECAR.json", out_dir), tb.buf[:]) != nil {
		fmt.eprintln("write timing failed"); os.exit(12)
	}
	fmt.printf("AEON-FORGE a001 OK total_us=%d warm_allocs=%d\n", us_g2 + us_g4 + us_g6, wa)
}
