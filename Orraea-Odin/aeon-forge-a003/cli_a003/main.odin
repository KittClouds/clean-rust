package main

import "core:fmt"
import "core:mem"
import "core:os"
import "core:strings"
import "core:time"
import af3 "../src"

// Write JSON without literal braces in fmt format strings.
ws :: #force_inline proc(sb: ^strings.Builder, s: string) { strings.write_string(sb, s) }

cert_name :: proc(k: af3.Cert_Kind) -> string {
	switch k {
	case .Exact_Certified:    return "EXACT_CERTIFIED"
	case .Bounded_Trace_Only: return "BOUNDED_TRACE_ONLY"
	case .Counterexample:     return "COUNTEREXAMPLE"
	}
	return "UNKNOWN"
}

write_receipt_json :: proc(path: string, rep: ^af3.A003_Report) -> bool {
	sb := strings.builder_make(); defer strings.builder_destroy(&sb)
	ws(&sb, "{\n")
	ws(&sb, "  \"campaign\": \"ginger-kitsune-odin-lab-v01\",\n")
	ws(&sb, "  \"run\": \"aeon-forge-a003\",\n")
	ws(&sb, "  \"status\": \"completed\",\n")
	ws(&sb, "  \"authority\": \"proposed\",\n")
	ws(&sb, "  \"scientific_qualification\": \"HOLD\",\n")
	ws(&sb, "  \"holdout_lock_sha256\": \"f93c6c5d087da2f4d5e7b905342a78de7557e154682f92a9b3dbf7a142900396\",\n")
	ws(&sb, "  \"holdout_seed_commitment_sha256\": \"aff5e2ff0af9a12ccb101477b010abc85fc49a6f20ecad46a7bbb8294b8d8754\",\n")
	ws(&sb, "  \"holdout_streams\": 16,\n")
	ws(&sb, "  \"tasks_per_stream\": 24,\n")
	ws(&sb, "  \"tasks_per_arm\": 384,\n")
	ws(&sb, "  \"mode_g_budget_candidate_evals\": 15000,\n")
	ws(&sb, "  \"mode_p_budget_candidate_evals\": 50000,\n")
	fmt.sbprintf(&sb, "  \"total_tasks_checked\": %d,\n", rep.total_tasks_checked)
	fmt.sbprintf(&sb, "  \"total_over_budget\": %d,\n", rep.total_over_budget)
	fmt.sbprintf(&sb, "  \"total_acct_mismatch\": %d,\n", rep.total_acct_mismatch)
	fmt.sbprintf(&sb, "  \"total_cert_exact\": %d,\n", rep.total_cert_exact)
	fmt.sbprintf(&sb, "  \"total_cert_bounded\": %d,\n", rep.total_cert_bounded)
	fmt.sbprintf(&sb, "  \"total_cert_cex\": %d,\n", rep.total_cert_cex)
	fmt.sbprintf(&sb, "  \"p_unit1_macro_wins\": %d,\n", rep.p_unit1_macro_wins)
	fmt.sbprintf(&sb, "  \"p_a002_band_macro_wins\": %d,\n", rep.p_a002_band_macro_wins)
	fmt.sbprintf(&sb, "  \"p_fixed_band_macro_wins\": %d,\n", rep.p_fixed_band_macro_wins)

	// Mode G arms
	ws(&sb, "  \"mode_g_guarantee\": \"BOUNDED_DISCOVERY_ONLY_GEN_TIME_EXIT\",\n")
	ws(&sb, "  \"mode_g_arms\": [\n")
	for i in 0..<af3.NUM_G_ARMS {
		ar := &rep.g_arms[i]
		ws(&sb, "    {\n")
		fmt.sbprintf(&sb, "      \"name\": \"%s\",\n", ar.name)
		fmt.sbprintf(&sb, "      \"solved\": %d, \"timeouts\": %d, \"verify_fails\": %d, \"tr64_pass_cert_fail\": %d,\n",
			ar.solved, ar.timeouts, ar.verify_fails, ar.tr64_pass_cert_fail)
		fmt.sbprintf(&sb, "      \"exact_certified\": %d, \"bounded_trace_only\": %d, \"cert_counterexamples\": %d, \"cert_rows_checked\": %d,\n",
			ar.exact_certified, ar.bounded_trace_only, ar.cert_counterexamples, ar.cert_rows_checked)
		fmt.sbprintf(&sb, "      \"mac_wins\": %d, \"unknowns\": %d, \"wake_events\": %d, \"false_wakes\": %d, \"unused_probes\": %d, \"delayed_sav\": %d,\n",
			ar.mac_wins, ar.unknowns, ar.wake_events, ar.false_wakes, ar.unused_probes, ar.delayed_sav)
		fmt.sbprintf(&sb, "      \"max_per_task_evals\": %d, \"over_budget_tasks\": %d, \"accounting_mismatch\": %d,\n",
			ar.max_per_task_evals, ar.over_budget_tasks, ar.accounting_mismatch)
		fmt.sbprintf(&sb, "      \"cost_v1\": %d, \"timeout_penalty\": %d, \"vf_penalty\": %d,\n",
			ar.cost_v1, ar.timeout_penalty, ar.vf_penalty)
		ws(&sb, "      \"work_vec\": {\n")
		fmt.sbprintf(&sb, "        \"candidate_eval\": %d, \"ast_op\": %d, \"lookup\": %d, \"match_scan\": %d,\n",
			ar.vec.candidate_eval, ar.vec.ast_op, ar.vec.lookup, ar.vec.match_scan)
		fmt.sbprintf(&sb, "        \"update\": %d, \"verify\": %d, \"sync_birth\": %d, \"sync_birth_billed\": %d, \"skipped_pair\": %d\n",
			ar.vec.update, ar.vec.verify, ar.vec.sync_birth, ar.vec.sync_birth * 4, ar.vec.skipped_pair)
		ws(&sb, "      },\n")
		fmt.sbprintf(&sb, "      \"reg_slv\": [%d, %d, %d, %d, %d, %d],\n",
			ar.reg_slv[0], ar.reg_slv[1], ar.reg_slv[2], ar.reg_slv[3], ar.reg_slv[4], ar.reg_slv[5])
		fmt.sbprintf(&sb, "      \"reg_cost\": [%d, %d, %d, %d, %d, %d]\n",
			ar.reg_cost[0], ar.reg_cost[1], ar.reg_cost[2], ar.reg_cost[3], ar.reg_cost[4], ar.reg_cost[5])
		ws(&sb, "    }")
		if i + 1 < af3.NUM_G_ARMS do ws(&sb, ",")
		ws(&sb, "\n")
	}
	ws(&sb, "  ],\n")

	// Mode G paired bootstrap CIs
	ws(&sb, "  \"mode_g_pairs\": [\n")
	for i in 0..<af3.NUM_G_PAIRS {
		p := rep.g_pairs[i]
		ws(&sb, "    {")
		fmt.sbprintf(&sb, "\"base\": \"%s\", \"challenger\": \"%s\", \"d_slv\": %d, \"mean_save_x100\": %d, \"lo_x100\": %d, \"hi_x100\": %d, \"ci_excl0\": %s",
			p.base, p.challenger, p.d_slv, p.mean_x100, p.lo_x100, p.hi_x100, "true" if p.ci_excl0 else "false")
		ws(&sb, "}")
		if i + 1 < af3.NUM_G_PAIRS do ws(&sb, ",")
		ws(&sb, "\n")
	}
	ws(&sb, "  ],\n")

	// Mode P exact pop-time table
	ws(&sb, "  \"mode_p_guarantee\": \"STRICT_POP_TIME_MIN_COST_OPTIMALITY\",\n")
	ws(&sb, "  \"mode_p_grid\": [\n")
	cnt := 0
	tot := af3.NUM_P_TARGETS * af3.NUM_P_BANDS
	for ti in 0..<af3.NUM_P_TARGETS {
		for bi in 0..<af3.NUM_P_BANDS {
			c := rep.p_grid[ti][bi]
			ws(&sb, "    {")
			fmt.sbprintf(&sb, "\"target\": \"%s\", \"fn_id\": %d, \"band\": \"%s\", \"ok\": %s, \"win_cost\": %d, \"used_mask\": %d, \"used_macro\": %s, \"cand_evals\": %d, \"cert\": \"%s\", \"cert_rows\": %d",
				c.target_name, c.fn_id, c.band_name, "true" if c.ok else "false", c.win_cost, c.used_mask,
				"true" if c.used_macro else "false", c.cand_evals, cert_name(c.cert_kind), c.cert_rows)
			ws(&sb, "}")
			cnt += 1
			if cnt < tot do ws(&sb, ",")
			ws(&sb, "\n")
		}
	}
	ws(&sb, "  ]\n")
	ws(&sb, "}\n")
	return os.write_entire_file(path, transmute([]u8)strings.to_string(sb)) == nil
}

main :: proc() {
	out_dir := ""
	args := os.args[1:]
	for i := 0; i < len(args); i += 1 {
		if args[i] == "--out-dir" && i + 1 < len(args) {
			out_dir = args[i + 1]
			i += 1
		}
	}
	if out_dir == "" {
		fmt.eprintln("usage: aeon_forge_a003_cli --out-dir <dir>")
		os.exit(2)
	}
	_ = os.make_directory_all(out_dir)

	track: mem.Tracking_Allocator
	mem.tracking_allocator_init(&track, context.allocator)
	context.allocator = mem.tracking_allocator(&track)

	arena: af3.Search_Arena
	af3.search_arena_init(&arena)
	t0 := time.now()
	rep := af3.run_af3_suite(&arena)
	elapsed_ms := i64(time.duration_milliseconds(time.since(t0)))
	af3.search_arena_destroy(&arena)

	rpath := fmt.tprintf("%s\\AEON-FORGE-A003-RECEIPT.json", out_dir)
	if !write_receipt_json(rpath, &rep) {
		fmt.eprintln("failed to write receipt")
		os.exit(1)
	}

	// Separate timing sidecar so receipt stays byte-identical across runs!
	pre_sidecar_leaks := len(track.allocation_map)
	pre_sidecar_bad := len(track.bad_free_array)
	tsb := strings.builder_make()
	ws(&tsb, "{\n")
	fmt.sbprintf(&tsb, "  \"elapsed_ms\": %d,\n", elapsed_ms)
	fmt.sbprintf(&tsb, "  \"leaks\": %d,\n", pre_sidecar_leaks)
	fmt.sbprintf(&tsb, "  \"bad_frees\": %d\n", pre_sidecar_bad)
	ws(&tsb, "}\n")
	tbytes := transmute([]u8)strings.to_string(tsb)
	_ = os.write_entire_file(fmt.tprintf("%s\\AEON-FORGE-A003-TIMING-SIDECAR.json", out_dir), tbytes)
	strings.builder_destroy(&tsb)

	fmt.printf("AEON-FORGE-a003 OK: tasks=%d over_budget=%d acct_mismatch=%d cert_exact=%d cert_bounded=%d cert_cex=%d p_zmb=%d p_a002=%d p_fix=%d elapsed_ms=%d leaks=%d bad_frees=%d\n",
		rep.total_tasks_checked, rep.total_over_budget, rep.total_acct_mismatch,
		rep.total_cert_exact, rep.total_cert_bounded, rep.total_cert_cex,
		rep.p_unit1_macro_wins, rep.p_a002_band_macro_wins, rep.p_fixed_band_macro_wins,
		elapsed_ms, len(track.allocation_map), len(track.bad_free_array))
	if len(track.allocation_map) > 0 || len(track.bad_free_array) > 0 {
		mem.tracking_allocator_destroy(&track)
		os.exit(1)
	}
	mem.tracking_allocator_destroy(&track)
}
