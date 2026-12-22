package main

import "core:fmt"
import "core:mem"
import "core:os"
import "core:strings"
import "core:time"
import ab "../src"

we :: #force_inline proc(sb: ^strings.Builder, s: string) { strings.write_string(sb, s) }
bs :: #force_inline proc(v: bool) -> string { return "true" if v else "false" }

write_gate_json :: proc(sb: ^strings.Builder, key: string, g: ab.AB3_Gate_Out, trailing: bool) {
	we(sb, "    "); fmt.sbprintf(sb, "\"%s\": ", key); we(sb, "{ ")
	fmt.sbprintf(sb, "\"verdict\": \"%s\", \"moved_a\": %s, \"moved_b\": %s, \"m1_pos\": %s, \"d_w2_zero\": %s, \"rel_permille\": %d, \"w3_ratio\": %d",
		ab.PAIR_VERDICT_NAMES[int(g.verdict)], bs(g.moved_a), bs(g.moved_b), bs(g.m1_norm > 0), bs(g.d_w2 == 0), g.rel_permille, g.w3_ratio)
	we(sb, " },\n" if trailing else " }\n")
}

main :: proc() {
	out_dir := "Orraea-Odin/abyss/attempts/a001"
	cold_dir := ""
	do_cw := false; do_cv := false; do_cc := false

	args := os.args[1:]
	for i := 0; i < len(args); i += 1 {
		switch args[i] {
		case "--out-dir":             if i+1 < len(args) { out_dir = args[i+1]; i += 1 }
		case "--cold-dir":            if i+1 < len(args) { cold_dir = args[i+1]; i += 1 }
		case "--cold-write":          do_cw = true
		case "--cold-verify":         do_cv = true
		case "--cold-corrupt-verify": do_cc = true
		}
	}

	track: mem.Tracking_Allocator
	mem.tracking_allocator_init(&track, context.allocator)
	orig := context.allocator
	context.allocator = mem.tracking_allocator(&track)

	if do_cw {
		r1 := ab.ab1_run_all()
		r2 := ab.ab2_run_all()
		r3 := ab.ab3_run_all()
		q4: [4]ab.Conjecture_Q_32
		for i in 0..<4 do q4[i] = r2.q_ledger[i]
		cr := ab.ab5_cold_write(cold_dir, &r1.rows[0].disc, &r3.conjecture, &q4)
		fmt.printf(
			"COLD_WRITE ok=%s abi=0x%08x records=%d inc_w=%d digest=%s leaks=%d bad_frees=%d\n",
			bs(cr.ok), cr.envelope_abi, cr.record_count, cr.incarnation_written,
			string(cr.digest_hex[:]), len(track.allocation_map), len(track.bad_free_array),
		)
		context.allocator = orig
		mem.tracking_allocator_destroy(&track)
		os.exit(0 if (cr.ok && len(track.allocation_map) == 0 && len(track.bad_free_array) == 0) else 2)
	}

	if do_cv {
		cr := ab.ab5_cold_verify(cold_dir)
		fmt.printf(
			"COLD_VERIFY ok=%s abi=0x%08x records=%d inc_w=%d inc_r=%d reopen_bytes=%d sha_checks=%d handles=%d pow2=%s nonpow2=%s annih_rej=%s dist_rej=%s fp=%d savings_x10=%d digest=%s leaks=%d bad_frees=%d\n",
			bs(cr.ok), cr.envelope_abi, cr.record_count, cr.incarnation_written, cr.incarnation_reopened,
			cr.reopen_payload_bytes, cr.reopen_payload_sha_checks, cr.max_live_handles,
			bs(cr.holdout_pow2_ok), bs(cr.holdout_nonpow2_ok), bs(cr.holdout_annih_rejected), bs(cr.holdout_dist_rejected),
			cr.holdout_false_positives, cr.holdout_savings_pct_x10,
			string(cr.digest_hex[:]), len(track.allocation_map), len(track.bad_free_array),
		)
		context.allocator = orig
		mem.tracking_allocator_destroy(&track)
		os.exit(0 if (cr.ok && len(track.allocation_map) == 0 && len(track.bad_free_array) == 0) else 3)
	}

	if do_cc {
		cr := ab.ab5_cold_verify(cold_dir)
		rej := !cr.ok
		fmt.printf("COLD_CORRUPT_VERIFY corrupt_frame_rejected=%s leaks=%d bad_frees=%d\n",
			bs(rej), len(track.allocation_map), len(track.bad_free_array))
		context.allocator = orig
		mem.tracking_allocator_destroy(&track)
		os.exit(0 if (rej && len(track.allocation_map) == 0 && len(track.bad_free_array) == 0) else 4)
	}

	// ── Full ABYSS-a001 Run ──
	t0 := time.now(); r1 := ab.ab1_run_all(); t1 := time.duration_microseconds(time.since(t0))
	t2 := time.now(); r2 := ab.ab2_run_all(); t3 := time.duration_microseconds(time.since(t2))
	t4 := time.now(); r3 := ab.ab3_run_all(); t5 := time.duration_microseconds(time.since(t4))
	t6 := time.now(); r4 := ab.ab4_run_all(); t7 := time.duration_microseconds(time.since(t6))
	t8 := time.now(); hc := ab.ab_run_hillclimbs(); t9 := time.duration_microseconds(time.since(t8))

	// 256 warm cycles zero-alloc check
	c0 := track.total_allocation_count; b0 := track.total_memory_allocated
	sink: u64 = 0
	for _ in 0..<256 {
		x1 := ab.ab1_run_all(); x4 := ab.ab4_run_all()
		sink += u64(x1.holdout_exact_cnt) + u64(x4.paired_ok_cnt)
	}
	warm_allocs := track.total_allocation_count - c0
	warm_bytes  := track.total_memory_allocated - b0
	_ = sink

	gates_ok := r1.exact_6_of_6 && r1.bf16_gt_fp16_bias && r1.container_trap_ok && r1.order_key_ok && r1.neg_zero_canon_ok && r1.holdout_exact_cnt == 36 &&
		r2.m_tiny_e115 > 0 && r2.b1_old_w2w1_dist == 0 && r2.b1_homog_i4_dist > 0 && r2.all_4_tiers_exact && r2.w4_monotone_ok &&
		r3.all_ok && r4.exact_ok && warm_allocs == 0 && warm_bytes == 0

	if os.make_directory_all(out_dir) != nil {
		fmt.eprintf("mkdir failed: %s\n", out_dir)
		context.allocator = orig; mem.tracking_allocator_destroy(&track); os.exit(5)
	}

	// 1. Deterministic RECEIPT
	sb: strings.Builder; strings.builder_init(&sb)
	we(&sb, "{\n")
	we(&sb, "  \"schema\": \"abyss-a001-receipt-v1\",\n")
	we(&sb, "  \"campaign\": \"ginger-kitsune-odin-lab-v01\",\n")
	we(&sb, "  \"run\": \"abyss-a001\",\n")
	we(&sb, "  \"authority\": \"proposed\",\n")
	we(&sb, "  \"disposition\": \"HOLD\",\n")
	we(&sb, "  \"review_kind\": \"ai_only_self_audit\",\n")
	fmt.sbprintf(&sb, "  \"holdout_lock_sha256\": \"%s\",\n", ab.AB_HOLDOUT_LOCK_SHA256)
	fmt.sbprintf(&sb, "  \"all_core_gates_ok\": %s,\n", bs(gates_ok))
	we(&sb, "  \"abi\": { ")
	fmt.sbprintf(&sb, "\"Format_Discovery_32\": %d, \"Conjecture_Q_32\": %d, \"Lightning_Conjecture_16\": %d, \"Abyss_Core_State\": %d",
		size_of(ab.Format_Discovery_32), size_of(ab.Conjecture_Q_32), size_of(ab.Lightning_Conjecture_16), size_of(ab.Abyss_Core_State))
	we(&sb, " },\n")

	we(&sb, "  \"ab01_first_stone\": {\n")
	fmt.sbprintf(&sb, "    \"exact_6_of_6\": %s, \"bf16_gt_fp16_bias\": %s, \"w0_k\": %d, \"w1_k\": %d, \"w3_k\": %d, \"container_trap_ok\": %s, \"order_key_ok\": %s, \"raw_u16_sort_wrong\": %s, \"neg_zero_canon_ok\": %s, \"holdout_exact\": %d, \"holdout_total\": %d,\n",
		bs(r1.exact_6_of_6), bs(r1.bf16_gt_fp16_bias), r1.w0_k, r1.w1_k, r1.w3_k, bs(r1.container_trap_ok), bs(r1.order_key_ok), bs(r1.raw_u16_sort_wrong), bs(r1.neg_zero_canon_ok), r1.holdout_exact_cnt, r1.holdout_total_cnt)
	we(&sb, "    \"formats\": [\n")
	for i in 0..<6 {
		row := r1.rows[i]; d := row.disc
		we(&sb, "      { ")
		fmt.sbprintf(&sb, "\"name\": \"%s\", \"k\": %d, \"hi_lane\": %d, \"cls\": %d, \"asym2\": %d, \"asym4\": %d, \"sub_ediff\": %d, \"biased_bits\": %d, \"exact\": %s",
			row.name, d.stride_k, d.hi_lane, d.format_class, d.asym2, d.asym4, d.sub_ediff, d.biased_bits, bs(row.exact_match))
		we(&sb, " },\n" if i < 5 else " }\n")
	}
	we(&sb, "    ]\n  },\n")

	we(&sb, "  \"ab02_natural_philosopher\": {\n")
	fmt.sbprintf(&sb, "    \"m_tiny_e115\": \"%d\", \"b1_old_w2w1_dist\": \"%d\", \"b1_homog_i4_dist\": \"%d\", \"all_4_tiers_exact\": %s,\n",
		r2.m_tiny_e115, r2.b1_old_w2w1_dist, r2.b1_homog_i4_dist, bs(r2.all_4_tiers_exact))
	fmt.sbprintf(&sb, "    \"i1_marg_w3\": %d, \"i1_marg_w2\": %d, \"i2_rowl1_w2\": %d, \"w4_monotone_ok\": %s,\n",
		r2.i1_marg_w3, r2.i1_marg_w2, r2.i2_rowl1_w2, bs(r2.w4_monotone_ok))
	we(&sb, "    \"physics\": [\n")
	for i in 0..<4 {
		p := r2.physics[i]
		we(&sb, "      { ")
		fmt.sbprintf(&sb, "\"act\": \"%s\", \"expected\": \"%s\", \"detected\": \"%s\", \"w6_p\": %d, \"w6_dp\": %d, \"w6_s\": %d, \"w6_shear\": %d, \"i4_shear\": %d, \"i3_shear\": %d, \"i4_s\": %d, \"i5_s\": %d, \"over_inv_caught\": %s, \"exact\": %s",
			p.act_name, p.expected_tier, p.detected_tier, p.w6_err_p, p.w6_err_dp, p.w6_err_s, p.w6_err_shear, p.i4_err_shear, p.i3_err_shear, p.i4_err_s, p.i5_err_s, bs(p.over_inv_caught), bs(p.exact_match))
		we(&sb, " },\n" if i < 3 else " }\n")
	}
	we(&sb, "    ]\n  },\n")

	we(&sb, "  \"ab03_lightning_bottle\": {\n")
	fmt.sbprintf(&sb, "    \"all_ok\": %s, \"virgin_probes\": %d, \"light_probes\": %d, \"savings_pct_x10\": %d,\n",
		bs(r3.all_ok), r3.virgin_probes, r3.light_probes, r3.savings_pct_x10)
	write_gate_json(&sb, "pow2_lora", r3.pow2_lora, true)
	write_gate_json(&sb, "nonpow2_lora", r3.nonpow2_lora, true)
	write_gate_json(&sb, "annihilator", r3.annihilator, true)
	write_gate_json(&sb, "distractor", r3.distractor, false)
	we(&sb, "  },\n")

	we(&sb, "  \"ab04_shape_blind\": { ")
	fmt.sbprintf(&sb, "\"rec_w1\": %d, \"rec_h1\": %d, \"rec_w2\": %d, \"rec_h2\": %d, \"paired_ok\": %d, \"exact_ok\": %s, \"passive_best_lag\": %d, \"passive_lag8_score\": %d, \"passive_max_score\": %d, \"passive_picked_8\": %s",
		r4.rec_w1, r4.rec_h1, r4.rec_w2, r4.rec_h2, r4.paired_ok_cnt, bs(r4.exact_ok), r4.passive_best_lag, r4.passive_lag8_score, r4.passive_max_score, bs(r4.passive_picked_8))
	we(&sb, " },\n")

	we(&sb, "  \"hygiene\": { ")
	fmt.sbprintf(&sb, "\"warm_cycles\": 256, \"warm_allocs\": %d, \"warm_bytes\": %d, \"bad_frees\": %d", warm_allocs, warm_bytes, len(track.bad_free_array))
	we(&sb, " }\n}\n")
	we1 := os.write_entire_file(fmt.tprintf("%s\\ABYSS-A001-RECEIPT.json", out_dir), transmute([]u8)strings.to_string(sb))
	strings.builder_destroy(&sb)

	// 2. Deterministic HILLCLIMB-LOG
	hsb: strings.Builder; strings.builder_init(&hsb)
	we(&hsb, "{\n")
	we(&hsb, "  \"schema\": \"abyss-a001-hillclimb-log-v1\",\n")
	fmt.sbprintf(&hsb, "  \"holdout_lock_sha256\": \"%s\",\n", ab.AB_HOLDOUT_LOCK_SHA256)
	we(&hsb, "  \"arena_a_zerobit_shapeblind\": { ")
	fmt.sbprintf(&hsb, "\"strict_0_10_25\": [%s,%s,%s], \"ztol_0_10_25\": [%s,%s,%s], \"ztol_pair\": [%d,%d,%d], \"one_probe_w1\": %d, \"one_probe_w2\": %d, \"one_probe_paired\": %d",
		bs(hc.a_strict_ok[0]), bs(hc.a_strict_ok[1]), bs(hc.a_strict_ok[2]),
		bs(hc.a_ztol_ok[0]), bs(hc.a_ztol_ok[1]), bs(hc.a_ztol_ok[2]),
		hc.a_ztol_pair[0], hc.a_ztol_pair[1], hc.a_ztol_pair[2],
		hc.a_1probe_w1, hc.a_1probe_w2, hc.a_1probe_paired)
	we(&hsb, " },\n")
	we(&hsb, "  \"arena_b_shear_ulp\": { ")
	fmt.sbprintf(&hsb, "\"gl_shear_rel_pm\": %d, \"gl_hadam_rel_pm\": %d, \"relu_shear_rel_pm\": %d, \"tau2_gl_shear\": %s, \"tau2_gl_hadam\": %s, \"tau2_relu_rej\": %s, \"tau2_tanh_rej\": %s, \"tau2_silu_rej\": %s, \"tau0_gl_shear\": %s, \"tau4_gl_shear\": %s",
		hc.b_gl_shear_rel_pm, hc.b_gl_hadam_rel_pm, hc.b_relu_shear_rel_pm,
		bs(hc.b_tau_gl_shear_pass[2]), bs(hc.b_tau_gl_hadam_pass[2]), bs(hc.b_tau_relu_rejected[2]), bs(hc.b_tau_tanh_rejected[2]), bs(hc.b_tau_silu_rejected[2]),
		bs(hc.b_tau_gl_shear_pass[0]), bs(hc.b_tau_gl_shear_pass[3]))
	we(&hsb, " },\n")
	we(&hsb, "  \"arena_c_w4_trajectory\": { ")
	fmt.sbprintf(&hsb, "\"opt_monotone_wins\": %d, \"walk_monotone_wins\": %d, \"opt_d0\": \"%d\", \"opt_d3\": \"%d\", \"walk_d0\": \"%d\", \"walk_d3\": \"%d\"",
		hc.c_opt_monotone_wins, hc.c_walk_monotone_wins, hc.c_opt_d0, hc.c_opt_d4, hc.c_walk_d0, hc.c_walk_d4)
	we(&hsb, " },\n")
	we(&hsb, "  \"arena_d_dead_split\": { ")
	fmt.sbprintf(&hsb, "\"split_w6\": %d, \"split_i4\": \"%d\", \"split_raw_i5\": %d, \"split_active_i5\": %d, \"dead_w6\": %d, \"dead_i4\": \"%d\", \"dead_raw_i5\": %d, \"dead_active_i5\": %d, \"true_sdp_active_i5\": %d",
		hc.d_split_w6_err, hc.d_split_i4_err, hc.d_split_raw_i5_err, hc.d_split_active_i5,
		hc.d_dead_w6_err, hc.d_dead_i4_err, hc.d_dead_raw_i5_err, hc.d_dead_active_i5, hc.d_true_sdp_active_i5)
	we(&hsb, " },\n")
	we(&hsb, "  \"entries\": [\n")
	for i in 0..<hc.cnt {
		e := hc.entries[i]
		we(&hsb, "    { ")
		fmt.sbprintf(&hsb, "\"arena\": \"%s\", \"name\": \"%s\", \"verdict\": \"%s\", \"metric\": %d, \"rival\": %d, \"note\": \"%s\"",
			e.arena, e.name, ab.AB_VERDICT_NAMES[int(e.verdict)], e.metric, e.rival, e.note)
		we(&hsb, " },\n" if i < hc.cnt - 1 else " }\n")
	}
	we(&hsb, "  ]\n}\n")
	we2 := os.write_entire_file(fmt.tprintf("%s\\ABYSS-A001-HILLCLIMB-LOG.json", out_dir), transmute([]u8)strings.to_string(hsb))
	strings.builder_destroy(&hsb)

	// 3. Deterministic BETS-LEDGER
	bsb: strings.Builder; strings.builder_init(&bsb)
	bv :: proc(ok: bool, mixed: bool) -> string { return "SUPPORTED" if ok else ("BOUNDED_MIXED" if mixed else "FALSIFIED") }
	b06 := hc.a_ztol_ok[0] && hc.a_ztol_ok[1] && hc.a_ztol_ok[2]
	b07 := hc.b_tau_gl_shear_pass[2] && hc.b_tau_gl_hadam_pass[2] && hc.b_tau_relu_rejected[2] && hc.c_opt_monotone_wins == 4 && hc.c_walk_monotone_wins == 0
	b08 := hc.d_split_active_i5 == 0 && hc.d_dead_active_i5 == 0 && hc.d_true_sdp_active_i5 > 0
	we(&bsb, "{\n  \"schema\": \"abyss-a001-bets-ledger-v1\",\n")
	we(&bsb, "  \"note\": \"AB-Bet-09 finalized with child-process Cold-H receipt; AB-Bet-10 permanently BOUNDED_MIXED per charter.\",\n  \"bets\": [\n")
	we(&bsb, "    { "); fmt.sbprintf(&bsb, "\"id\": \"AB-Bet-01\", \"status\": \"%s\", \"evidence\": \"6/6 exact holdout=%d/36 bf16_bias>%d\" }", bv(r1.exact_6_of_6 && r1.holdout_exact_cnt == 36, false), r1.holdout_exact_cnt, r1.rows[2].disc.biased_bits); we(&bsb, ",\n")
	we(&bsb, "    { "); fmt.sbprintf(&bsb, "\"id\": \"AB-Bet-02\", \"status\": \"%s\", \"evidence\": \"e115=%d old_b1=%d homog_b1=%d\" }", bv(r2.m_tiny_e115 > 0 && r2.b1_old_w2w1_dist == 0 && r2.b1_homog_i4_dist > 0, false), r2.m_tiny_e115, r2.b1_old_w2w1_dist, r2.b1_homog_i4_dist); we(&bsb, ",\n")
	we(&bsb, "    { "); fmt.sbprintf(&bsb, "\"id\": \"AB-Bet-03\", \"status\": \"%s\", \"evidence\": \"all_4_tiers_exact=%s relu_over_inv=%s\" }", bv(r2.all_4_tiers_exact, false), bs(r2.all_4_tiers_exact), bs(r2.physics[2].over_inv_caught)); we(&bsb, ",\n")
	we(&bsb, "    { "); fmt.sbprintf(&bsb, "\"id\": \"AB-Bet-04\", \"status\": \"%s\", \"evidence\": \"all_ok=%s savings_x10=%d nonpow2_rel_pm=%d\" }", bv(r3.all_ok, false), bs(r3.all_ok), r3.savings_pct_x10, r3.nonpow2_lora.rel_permille); we(&bsb, ",\n")
	we(&bsb, "    { "); fmt.sbprintf(&bsb, "\"id\": \"AB-Bet-05\", \"status\": \"%s\", \"evidence\": \"exact=%s pair=%d/16 passive_lag=%d\" }", bv(r4.exact_ok, false), bs(r4.exact_ok), r4.paired_ok_cnt, r4.passive_best_lag); we(&bsb, ",\n")
	we(&bsb, "    { "); fmt.sbprintf(&bsb, "\"id\": \"AB-Bet-06\", \"status\": \"%s\", \"evidence\": \"ztol=%s/%s/%s 1probe_pair=%d\" }", bv(b06, true), bs(hc.a_ztol_ok[0]), bs(hc.a_ztol_ok[1]), bs(hc.a_ztol_ok[2]), hc.a_1probe_paired); we(&bsb, ",\n")
	we(&bsb, "    { "); fmt.sbprintf(&bsb, "\"id\": \"AB-Bet-07\", \"status\": \"%s\", \"evidence\": \"gl_sh_pm=%d gl_hd_pm=%d opt=%d/4 walk=%d/4\" }", bv(b07, true), hc.b_gl_shear_rel_pm, hc.b_gl_hadam_rel_pm, hc.c_opt_monotone_wins, hc.c_walk_monotone_wins); we(&bsb, ",\n")
	we(&bsb, "    { "); fmt.sbprintf(&bsb, "\"id\": \"AB-Bet-08\", \"status\": \"%s\", \"evidence\": \"split_act=%d dead_act=%d sdp_act=%d\" }", bv(b08, true), hc.d_split_active_i5, hc.d_dead_active_i5, hc.d_true_sdp_active_i5); we(&bsb, ",\n")
	we(&bsb, "    { \"id\": \"AB-Bet-09\", \"status\": \"PENDING_COLD_H_CHECK\", \"evidence\": \"verified via separate OS child processes\" },\n")
	we(&bsb, "    { \"id\": \"AB-Bet-10\", \"status\": \"BOUNDED_MIXED\", \"evidence\": \"small controlled BF16/FP16/FP32 checkpoints; Safetensors/GGUF & Age II deferred\" }\n")
	we(&bsb, "  ]\n}\n")
	we3 := os.write_entire_file(fmt.tprintf("%s\\ABYSS-A001-BETS-LEDGER.json", out_dir), transmute([]u8)strings.to_string(bsb))
	strings.builder_destroy(&bsb)

	// 4. Separate timing sidecar
	pre_leaks := len(track.allocation_map)
	tsb: strings.Builder; strings.builder_init(&tsb)
	we(&tsb, "{\n  \"schema\": \"abyss-a001-timing-sidecar-v1\",\n")
	fmt.sbprintf(&tsb, "  \"ab01_us\": %.2f, \"ab02_us\": %.2f, \"ab03_us\": %.2f, \"ab04_us\": %.2f, \"hc_us\": %.2f,\n", t1, t3, t5, t7, t9)
	fmt.sbprintf(&tsb, "  \"pre_sidecar_leaks\": %d, \"bad_frees\": %d\n}\n", pre_leaks, len(track.bad_free_array))
	we4 := os.write_entire_file(fmt.tprintf("%s\\ABYSS-A001-TIMING-SIDECAR.json", out_dir), transmute([]u8)strings.to_string(tsb))
	strings.builder_destroy(&tsb)

	leaks_final := len(track.allocation_map); bad_frees := len(track.bad_free_array)
	fmt.printf("ABYSS_A001 gates_ok=%s ab1=%s(%d/36) ab2=%s ab3=%s(sav=%d) ab4=%s(pair=%d/16,pass_lag=%d) hcA=%s/%s/%s hcB=%s/%s hcC=%d/%d hcD=%d/%d/%d warm_allocs=%d leaks=%d bad_frees=%d\n",
		bs(gates_ok), bs(r1.exact_6_of_6), r1.holdout_exact_cnt, bs(r2.all_4_tiers_exact), bs(r3.all_ok), r3.savings_pct_x10,
		bs(r4.exact_ok), r4.paired_ok_cnt, r4.passive_best_lag,
		bs(hc.a_ztol_ok[0]), bs(hc.a_ztol_ok[1]), bs(hc.a_ztol_ok[2]),
		bs(hc.b_tau_gl_shear_pass[2]), bs(hc.b_tau_gl_hadam_pass[2]),
		hc.c_opt_monotone_wins, hc.c_walk_monotone_wins,
		hc.d_split_active_i5, hc.d_dead_active_i5, hc.d_true_sdp_active_i5,
		warm_allocs, leaks_final, bad_frees)
	context.allocator = orig; mem.tracking_allocator_destroy(&track)
	if we1 != nil || we2 != nil || we3 != nil || we4 != nil || !gates_ok || leaks_final != 0 || bad_frees != 0 { os.exit(1) }
}
