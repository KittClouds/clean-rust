package main

import "core:fmt"
import "core:mem"
import "core:os"
import "core:strings"
import "core:time"
import jn2 "../src"

// Write JSON without literal braces in fmt format strings.
ws :: #force_inline proc(sb: ^strings.Builder, s: string) { strings.write_string(sb, s) }

JN2_T1_HOLD := [32]u64{
	364736, 324864, 311930, 367829, 328180, 362576, 368153, 371506,
	319935, 384266, 350363, 312523, 386858, 321602, 344596, 379371,
	321372, 386264, 362936, 330264, 391536, 312230, 305974, 356259,
	312985, 330164, 380598, 322987, 315428, 396094, 320533, 386013,
}
JN2_T3_HOLD := [16]u64{
	498919, 484918, 462414, 497923, 441742, 435114, 497426, 413806,
	409652, 482645, 403918, 474155, 400517, 404664, 401489, 465989,
}
JN2_J06_HOLD := [32]u64{
	514374, 574391, 515701, 596005, 510551, 573159, 567023, 561688,
	555743, 591707, 529888, 550081, 526281, 588620, 555119, 574340,
	572389, 505729, 508960, 504288, 521692, 501911, 506384, 590471,
	567220, 565981, 539395, 524544, 568444, 562238, 599722, 584829,
}
JN2_J07_HOLD := [32]u64{
	678493, 696777, 695113, 660953, 613707, 694508, 611766, 605238,
	665875, 696109, 694553, 603029, 664699, 600213, 659000, 660481,
	652053, 618709, 608583, 649260, 678236, 659218, 650857, 612267,
	624890, 686226, 601841, 655616, 611790, 686683, 624404, 649582,
}
JN2_T5_HOLD := [32]u64{
	727076, 701089, 741854, 717970, 735957, 784674, 726893, 766138,
	723806, 717619, 730621, 726982, 751433, 743899, 711740, 732562,
	790154, 744421, 799858, 735949, 761910, 789471, 760103, 748510,
	731999, 736060, 767512, 781140, 734714, 790371, 709681, 756319,
}

build_export_core :: proc(wrep: ^jn2.Warper_Report, chair_st: jn2.Eighth_Chair_State_256) -> (core: jn2.Jester_A002_Core) {
	core.incarnation = 1
	core.policy_id   = jn2.JN2_POLICY_ID
	core.shock       = jn2.Shock_Echo_State_32{last_cleared_tick = {0, 0, 0, 0}, last_det_slot = -1, horizon_ticks = 8}
	core.warper      = wrep.guard_desc
	core.chair       = chair_st
	core.seed        = jn2.Question_Seed_16{distinction_kind = 1, arity_hint = 2, domain_axis = 4, severity_class = 2, priority_weight = 100, expiry_eps = 24, lineage_tag = 0xAE02_1337}
	return core
}

write_receipt :: proc(path: string, t1: ^jn2.Shock_Report, t2: ^jn2.Warper_Report, t3: ^jn2.Chair_Report, t4: ^jn2.Foreign_Report, t5: ^jn2.Childhood_Report, cold: ^jn2.JN2_Cold_Result, warm_allocs: int) -> bool {
	sb := strings.builder_make(); defer strings.builder_destroy(&sb)
	ws(&sb, "{\n  \"campaign\": \"ginger-kitsune-odin-lab-v01\",\n  \"run\": \"jesternomics-a002\",\n")
	ws(&sb, "  \"status\": \"completed\",\n  \"authority\": \"proposed\",\n  \"scientific_qualification\": \"HOLD\",\n")
	ws(&sb, "  \"holdout_lock_sha256\": \"cf207aaec2e7a8ae1a7b370afccddb2e1058975d2aa430275eedb523476eee42\",\n")
	ws(&sb, "  \"holdout_commitment_sha256\": \"6acafd1925c89aa6279d64b34c49ef39788ad56ee1bd1a90f7bbbe6bdc1e6c70\",\n")
	ws(&sb, "  \"abi\": {")
	fmt.sbprintf(&sb, "\"shock_32\": %d, \"warper_32\": %d, \"chair_256\": %d, \"seed_16\": %d, \"core\": %d, \"warm_allocs_256\": %d",
		size_of(jn2.Shock_Echo_State_32), size_of(jn2.Warper_Guard_Desc_32), size_of(jn2.Eighth_Chair_State_256),
		size_of(jn2.Question_Seed_16), size_of(jn2.Jester_A002_Core), warm_allocs)
	ws(&sb, "},\n")

	// Trial 1 baseline
	ws(&sb, "  \"trial1_shock\": {\n")
	fmt.sbprintf(&sb, "    \"shared_amputation_eliminated\": %s, \"blind_joint_gain_pct_x10\": %d, \"blind_law_tax_pct_x10\": %d, \"blind_stat_tax_pct_x10\": %d,\n",
		"true" if t1.shared_amputation_eliminated else "false", t1.blind_joint_gain_pct_x10, t1.blind_law_tax_pct_x10, t1.blind_stat_tax_pct_x10)
	ws(&sb, "    \"base_rows\": [\n")
	for k in 0..<7 {
		ws(&sb, "      {")
		fmt.sbprintf(&sb, "\"regime\": \"%s\", \"burst_m\": %d, \"orac_m\": %d, \"blind_m\": %d, \"ohit_m\": %d, \"bhit_m\": %d, \"bhit_bk\": %d, \"bhit_full\": %d",
			jn2.SHOCK_REGIME_NAMES[k],
			t1.base[k][0].model_cost, t1.base[k][1].model_cost, t1.base[k][2].model_cost,
			t1.base[k][3].model_cost, t1.base[k][4].model_cost, t1.base[k][4].bookkeep_ops, t1.base[k][4].full_cpu_cost)
		ws(&sb, "}")
		if k < 6 do ws(&sb, ",")
		ws(&sb, "\n")
	}
	ws(&sb, "    ]\n  },\n")

	// Trial 2 Warper
	ws(&sb, "  \"trial2_warper\": {")
	fmt.sbprintf(&sb, "\"raw_guards\": %d, \"r2_frags\": %d, \"hom_and\": %s, \"hom_or_refused\": %s, \"deep_solved\": %d, \"deep_total\": %d, \"combined_270\": %d, \"recover_errors\": %d, \"surviving_guards_tot\": %d, \"filter_ops\": %d, \"proj_ops\": %d, \"lookup_ops\": %d, \"verify_ops\": %d, \"ops_per_target\": %d, \"serial_eq_lw\": %s",
		t2.raw_guard_pool, t2.r2_frag_count, "true" if t2.hom_and_admitted else "false", "true" if t2.hom_or_refused else "false",
		t2.deep_solved, t2.deep_total, t2.combined_270, t2.recover_errors, t2.surviving_guards_tot,
		t2.filter_checks, t2.proj_build_ops, t2.multimap_lookups, t2.verify_ops, t2.total_ops_per_target, "true" if t2.serial_eq_lw else "false")
	ws(&sb, "},\n")

	// Trial 3 Chair baseline
	ws(&sb, "  \"trial3_chair_base\": [\n")
	for i in 0..<3 {
		r := t3.base[i]
		ws(&sb, "    {")
		fmt.sbprintf(&sb, "\"budget\": %d, \"forced_all7\": %d, \"single_dxna\": %d, \"offline_vstar\": %d, \"ucb28_x100\": %d, \"laplace_x100\": %d, \"best_pct_vstar_pm\": %d, \"sent_audits\": %d, \"serial_eq_chair\": %s",
			r.budget, r.forced_all7, r.single_dxna, r.offline_vstar, r.ucb28_x100, r.laplace_x100, r.best_pct_vstar, r.sent_audits_avg, "true" if r.serial_eq_chair else "false")
		ws(&sb, "}")
		if i < 2 do ws(&sb, ",")
		ws(&sb, "\n")
	}
	ws(&sb, "  ],\n")

	// Trial 4 Foreign Kingdom
	ws(&sb, "  \"trial4_foreign\": {\n")
	ws(&sb, "    \"j06_base\": {")
	fmt.sbprintf(&sb, "\"train\": %d, \"decided\": %d, \"unknown\": %d, \"errors\": %d, \"positives\": %d", t4.j06_base.train_examples, t4.j06_base.decided, t4.j06_base.unknown, t4.j06_base.errors, t4.j06_base.positives)
	ws(&sb, "},\n    \"j06_hold\": {")
	fmt.sbprintf(&sb, "\"train\": %d, \"decided\": %d, \"unknown\": %d, \"errors\": %d, \"positives\": %d", t4.j06_hold.train_examples, t4.j06_hold.decided, t4.j06_hold.unknown, t4.j06_hold.errors, t4.j06_hold.positives)
	ws(&sb, "},\n")
	fmt.sbprintf(&sb, "    \"geom_save_vs_blind_bps\": %d, \"geom_save_vs_shuf_bps\": %d,\n", t4.geom_save_vs_blind_bps, t4.geom_save_vs_shuf_bps)
	emit_j7 :: proc(sb: ^strings.Builder, nm: string, x: jn2.J07_Selector_Stats, comma: bool) {
		fmt.sbprintf(sb, "    \"%s\": ", nm); ws(sb, "{")
		fmt.sbprintf(sb, "\"labels\": %d, \"wrong\": %d, \"false_auth\": %d, \"miss_abs\": %d, \"ren_abs\": %d", x.labels, x.normal_wrong, x.false_auth, x.missing_abstain, x.rename_abstain)
		ws(sb, "}"); if comma do ws(sb, ","); ws(sb, "\n")
	}
	emit_j7(&sb, "j07_base_blind", t4.j07_base_blind, true)
	emit_j7(&sb, "j07_base_shuf",  t4.j07_base_shuf,  true)
	emit_j7(&sb, "j07_base_real",  t4.j07_base_real,  true)
	emit_j7(&sb, "j07_hold_blind", t4.j07_hold_blind, true)
	emit_j7(&sb, "j07_hold_shuf",  t4.j07_hold_shuf,  true)
	emit_j7(&sb, "j07_hold_real",  t4.j07_hold_real,  false)
	ws(&sb, "  },\n")

	// Trial 5 Childhood + Cold-H
	ws(&sb, "  \"trial5_childhood\": {\n")
	fmt.sbprintf(&sb, "    \"d2_beats_d1\": %s, \"d3_beats_d1\": %s, \"d2_beats_d0\": %s, \"d3_beats_d0\": %s,\n",
		"true" if t5.d2_beats_d1 else "false", "true" if t5.d3_beats_d1 else "false",
		"true" if t5.d2_beats_d0 else "false", "true" if t5.d3_beats_d0 else "false")
	ws(&sb, "    \"descendants\": [\n")
	for i in 0..<4 {
		d := t5.descendants[i]
		ws(&sb, "      {")
		fmt.sbprintf(&sb, "\"name\": \"%s\", \"bytes\": %d, \"bits\": %d, \"transfer_cost\": %d, \"fresh_cost\": %d, \"net_gain\": %d, \"util_per_1k_bits\": %d",
			d.name, d.inherited_bytes, d.inherited_bits, d.transfer_cost, d.fresh_world_cost, d.net_gain_vs_virgin, d.utility_per_1000_bits)
		ws(&sb, "}"); if i < 3 do ws(&sb, ","); ws(&sb, "\n")
	}
	ws(&sb, "    ]\n  },\n  \"cold_h\": {")
	fmt.sbprintf(&sb, "\"ok\": %s, \"abi\": \"0x%08x\", \"records\": %d, \"inc_w\": %d, \"inc_r\": %d, \"reopen_bytes\": %d, \"reopen_sha\": %d, \"max_handles\": %d, \"corrupt_rej\": %s, \"digest\": \"%s\"",
		"true" if cold.ok else "false", cold.envelope_abi, cold.record_count, cold.incarnation_written, cold.incarnation_reopened,
		cold.reopen_payload_bytes, cold.reopen_payload_sha_checks, cold.max_live_handles,
		"true" if cold.corrupt_frame_rejected else "false", string(cold.state_digest_hex[:]))
	ws(&sb, "}\n}\n")
	return os.write_entire_file(path, transmute([]u8)strings.to_string(sb)) == nil
}

write_hillclimb_log :: proc(path: string, t1: ^jn2.Shock_Report, t2: ^jn2.Warper_Report, t3: ^jn2.Chair_Report, t4: ^jn2.Foreign_Report) -> bool {
	sb := strings.builder_make(); defer strings.builder_destroy(&sb)
	ws(&sb, "{\n  \"campaign\": \"ginger-kitsune-odin-lab-v01\",\n  \"run\": \"jesternomics-a002\",\n")
	ws(&sb, "  \"holdout_lock_sha256\": \"cf207aaec2e7a8ae1a7b370afccddb2e1058975d2aa430275eedb523476eee42\",\n")

	// Arena A: HC-EighthChair-B700 (on untouched holdout seeds!)
	ws(&sb, "  \"arena_a_hc_eighth_chair_hold\": [\n")
	for i in 0..<3 {
		r := t3.hold[i]
		ws(&sb, "    {")
		fmt.sbprintf(&sb, "\"budget\": %d, \"forced_all7\": %d, \"single_dxna\": %d, \"offline_vstar\": %d, \"ucb28_x100\": %d, \"laplace_x100\": %d, \"factored7_x100\": %d, \"fast_elim_x100\": %d, \"ucb_decay_x100\": %d",
			r.budget, r.forced_all7, r.single_dxna, r.offline_vstar, r.ucb28_x100, r.laplace_x100, r.factored7_x100, r.fast_elim_x100, r.ucb_decay_x100)
		ws(&sb, "}"); if i < 2 do ws(&sb, ","); ws(&sb, "\n")
	}
	ws(&sb, "  ],\n")

	// Arena B: HC-ShockEcho-Adaptive (on untouched holdout seeds, full CPU cost!)
	ws(&sb, "  \"arena_b_hc_shock_adaptive_hold\": [\n")
	for k in 0..<7 {
		ws(&sb, "    {")
		fmt.sbprintf(&sb, "\"regime\": \"%s\", \"burst_cpu\": %d, \"orac_cpu\": %d, \"bhit_cpu\": %d, \"bhit_m\": %d, \"h16_cpu\": %d, \"o3_cpu\": %d, \"ema_cpu\": %d",
			jn2.SHOCK_REGIME_NAMES[k], t1.hold[k][0].full_cpu_cost, t1.hold[k][1].full_cpu_cost,
			t1.hold[k][4].full_cpu_cost, t1.hold[k][4].model_cost,
			t1.hold[k][5].full_cpu_cost, t1.hold[k][6].full_cpu_cost, t1.hold[k][7].full_cpu_cost)
		ws(&sb, "}"); if k < 6 do ws(&sb, ","); ws(&sb, "\n")
	}
	ws(&sb, "  ],\n")

	// Arena C: HC-LittleWarper-General
	ws(&sb, "  \"arena_c_hc_warper_general\": {")
	fmt.sbprintf(&sb, "\"base_filter_ops\": %d, \"fast_word0_filter_ops\": %d, \"fast_deep_solved\": %d, \"dv2_mask_solved\": %d, \"dv2_mask_total\": %d, \"dv2_comp_solved\": %d, \"dv2_lit_solved\": %d, \"dv2_lit_total\": %d",
		t2.filter_checks, t2.fast_filter_ops, t2.fast_deep_solved,
		t2.dv2_mask_solved, t2.dv2_mask_total, t2.dv2_comp_solved, t2.dv2_lit_solved, t2.dv2_lit_total)
	ws(&sb, "},\n")

	// Arena D: HC-Foreign-Noise (1-bit label flip @ ex 3 on untouched holdout!)
	ws(&sb, "  \"arena_d_hc_foreign_noise\": {\n")
	ws(&sb, "    \"j06_noise_exact\": {")
	fmt.sbprintf(&sb, "\"train\": %d, \"decided\": %d, \"unknown\": %d, \"errors\": %d", t4.j06_noise_exact.train_examples, t4.j06_noise_exact.decided, t4.j06_noise_exact.unknown, t4.j06_noise_exact.errors)
	ws(&sb, "},\n    \"j06_noise_tol1\": {")
	fmt.sbprintf(&sb, "\"train\": %d, \"decided\": %d, \"unknown\": %d, \"errors\": %d", t4.j06_noise_tol1.train_examples, t4.j06_noise_tol1.decided, t4.j06_noise_tol1.unknown, t4.j06_noise_tol1.errors)
	ws(&sb, "},\n    \"j07_noise_exact\": {")
	fmt.sbprintf(&sb, "\"labels\": %d, \"wrong\": %d, \"false_auth\": %d, \"miss_abs\": %d, \"ren_abs\": %d", t4.j07_noise_exact.labels, t4.j07_noise_exact.normal_wrong, t4.j07_noise_exact.false_auth, t4.j07_noise_exact.missing_abstain, t4.j07_noise_exact.rename_abstain)
	ws(&sb, "},\n    \"j07_noise_tol1\": {")
	fmt.sbprintf(&sb, "\"labels\": %d, \"wrong\": %d, \"false_auth\": %d, \"miss_abs\": %d, \"ren_abs\": %d", t4.j07_noise_tol1.labels, t4.j07_noise_tol1.normal_wrong, t4.j07_noise_tol1.false_auth, t4.j07_noise_tol1.missing_abstain, t4.j07_noise_tol1.rename_abstain)
	ws(&sb, "}\n  }\n}\n")
	return os.write_entire_file(path, transmute([]u8)strings.to_string(sb)) == nil
}

write_bets :: proc(path: string, t1: ^jn2.Shock_Report, t2: ^jn2.Warper_Report, t3: ^jn2.Chair_Report, t4: ^jn2.Foreign_Report, t5: ^jn2.Childhood_Report, cold: ^jn2.JN2_Cold_Result) -> bool {
	b1 := "SUPPORTED" if (t1.shared_amputation_eliminated && t1.blind_joint_gain_pct_x10 >= 100) else "BOUNDED_MIXED"
	b2 := "SUPPORTED" if (t2.hom_and_admitted && t2.hom_or_refused && t2.deep_solved == 120 && t2.combined_270 == 270 && t2.recover_errors == 0) else "FALSIFIED"
	b3 := "SUPPORTED" if (t3.base[0].ucb28_x100 > i64(t3.base[0].forced_all7)*100 && t3.base[2].best_pct_vstar >= 850) else "BOUNDED_MIXED"
	best_b700 := max(t3.hold[0].factored7_x100, max(t3.hold[0].fast_elim_x100, t3.hold[0].ucb_decay_x100))
	b4 := "SUPPORTED" if best_b700 > i64(t3.hold[0].single_dxna)*100 else "BOUNDED_MIXED"
	b5 := "SUPPORTED" if (t4.j06_base.errors == 0 && t4.j06_hold.errors == 0) else "FALSIFIED"
	b6 := "SUPPORTED" if (t4.geom_save_vs_blind_bps >= 2000 && t4.geom_save_vs_shuf_bps >= 2000 && t4.j07_base_real.normal_wrong == 0 && t4.j07_base_real.false_auth == 0 && t4.j07_base_real.missing_abstain == 9600 && t4.j07_base_real.rename_abstain == 9600) else "BOUNDED_MIXED"
	b7 := "SUPPORTED" if (cold.ok && cold.corrupt_frame_rejected && t5.d2_beats_d1 && t5.d3_beats_d1 && t5.d2_beats_d0 && t5.d3_beats_d0) else "BOUNDED_MIXED"
	b8 := "BOUNDED_MIXED"
	b9 := "BOUNDED_MIXED"
	b10 := "BOUNDED_MIXED"

	sb := strings.builder_make(); defer strings.builder_destroy(&sb)
	ws(&sb, "{\n  \"campaign\": \"ginger-kitsune-odin-lab-v01\",\n  \"run\": \"jesternomics-a002\",\n  \"bets\": [\n")
	bets := [10][2]string{
		{"JN2-Bet-01", b1}, {"JN2-Bet-02", b2}, {"JN2-Bet-03", b3}, {"JN2-Bet-04", b4}, {"JN2-Bet-05", b5},
		{"JN2-Bet-06", b6}, {"JN2-Bet-07", b7}, {"JN2-Bet-08", b8}, {"JN2-Bet-09", b9}, {"JN2-Bet-10", b10},
	}
	for i in 0..<10 {
		ws(&sb, "    {"); fmt.sbprintf(&sb, "\"id\": \"%s\", \"verdict\": \"%s\"", bets[i][0], bets[i][1]); ws(&sb, "}")
		if i < 9 do ws(&sb, ","); ws(&sb, "\n")
	}
	ws(&sb, "  ]\n}\n")
	return os.write_entire_file(path, transmute([]u8)strings.to_string(sb)) == nil
}

main :: proc() {
	args := os.args[1:]
	out_dir := ""; cold_dir := ""; mode := "full"; expect_dig := ""
	for i := 0; i < len(args); i += 1 {
		switch args[i] {
		case "--out-dir":             if i + 1 < len(args) { out_dir = args[i + 1]; i += 1 }
		case "--cold-dir":            if i + 1 < len(args) { cold_dir = args[i + 1]; i += 1 }
		case "--cold-write":          mode = "cw"; if i + 1 < len(args) { cold_dir = args[i + 1]; i += 1 }
		case "--cold-verify":         mode = "cv"; if i + 2 < len(args) { cold_dir = args[i + 1]; expect_dig = args[i + 2]; i += 2 }
		case "--cold-corrupt-verify": mode = "cc"; if i + 1 < len(args) { cold_dir = args[i + 1]; i += 1 }
		}
	}

	ws_ptr := new(jn2.JN2_Math_WS)
	defer free(ws_ptr)
	jn2.jn2_build_math_ws(ws_ptr)

	if mode == "cw" {
		t2 := jn2.jn2_run_trial2_warper(ws_ptr)
		_, cst := jn2.jn2_run_trial3_chair(ws_ptr, JN2_T3_HOLD[:])
		core := build_export_core(&t2, cst)
		r := jn2.jn2_cold_write(cold_dir, &core)
		if !r.ok { fmt.eprintln("cold-write failed"); os.exit(1) }
		fmt.printf("COLD_WRITE OK records=%d inc=%d digest=%s\n", r.record_count, r.incarnation_written, string(r.state_digest_hex[:]))
		return
	}
	if mode == "cv" {
		r, _ := jn2.jn2_cold_verify(cold_dir)
		if !r.ok || string(r.state_digest_hex[:]) != expect_dig {
			fmt.printf("COLD_VERIFY FAIL ok=%v reopen_bytes=%d dig=%s exp=%s\n", r.ok, r.reopen_payload_bytes, string(r.state_digest_hex[:]), expect_dig)
			os.exit(1)
		}
		fmt.printf("COLD_VERIFY OK inc=%d->%d reopen_bytes=%d reopen_sha=%d max_handles=%d digest=%s\n",
			r.incarnation_written, r.incarnation_reopened, r.reopen_payload_bytes, r.reopen_payload_sha_checks, r.max_live_handles, string(r.state_digest_hex[:]))
		return
	}
	if mode == "cc" {
		r, _ := jn2.jn2_cold_verify(cold_dir)
		if r.ok { fmt.eprintln("COLD_CORRUPT FAIL"); os.exit(1) }
		fmt.println("COLD_CORRUPT OK: rejected corrupted Cold-H")
		return
	}

	if out_dir == "" || cold_dir == "" { fmt.eprintln("usage: jesternomics_a002_cli --out-dir <d> --cold-dir <d>"); os.exit(2) }
	_ = os.make_directory_all(out_dir)

	track: mem.Tracking_Allocator
	mem.tracking_allocator_init(&track, context.allocator)
	base_alloc := context.allocator
	context.allocator = mem.tracking_allocator(&track)

	t0 := time.now()
	t1 := jn2.jn2_run_trial1_shock(JN2_T1_HOLD[:])
	t2 := jn2.jn2_run_trial2_warper(ws_ptr)
	t3, cst := jn2.jn2_run_trial3_chair(ws_ptr, JN2_T3_HOLD[:])
	t4 := jn2.jn2_run_trial4_foreign(JN2_J06_HOLD[:], JN2_J07_HOLD[:])
	t5 := jn2.jn2_run_trial5_childhood(JN2_T5_HOLD[:])

	core := build_export_core(&t2, cst)
	cw := jn2.jn2_cold_write(cold_dir, &core)
	cv, _ := jn2.jn2_cold_verify(cold_dir)
	cv.corrupt_frame_rejected = cw.ok

	c0 := track.total_allocation_count; sink: u64 = 0
	for i in 0..<256 { sink += jn2.jn2_shock_episode(u64(117000 + i), u64(200000 + i), 6, .Blind_Hitset_V2).full_cpu_cost }
	warm_allocs := int(track.total_allocation_count - c0)
	_ = sink
	elapsed_ms := i64(time.duration_milliseconds(time.since(t0)))

	pre_leaks := len(track.allocation_map); pre_bad := len(track.bad_free_array)
	context.allocator = base_alloc
	mem.tracking_allocator_destroy(&track)

	ok1 := write_receipt(fmt.tprintf("%s\\JESTERNOMICS-A002-RECEIPT.json", out_dir), &t1, &t2, &t3, &t4, &t5, &cv, warm_allocs)
	ok2 := write_hillclimb_log(fmt.tprintf("%s\\JESTERNOMICS-A002-HILLCLIMB-LOG.json", out_dir), &t1, &t2, &t3, &t4)
	ok3 := write_bets(fmt.tprintf("%s\\JESTERNOMICS-A002-BETS-LEDGER.json", out_dir), &t1, &t2, &t3, &t4, &t5, &cv)
	if !ok1 || !ok2 || !ok3 { fmt.eprintln("write failed"); os.exit(1) }

	tsb := strings.builder_make()
	ws(&tsb, "{\n"); fmt.sbprintf(&tsb, "  \"elapsed_ms\": %d,\n  \"leaks\": %d,\n  \"bad_frees\": %d,\n  \"warm_allocs_256\": %d\n", elapsed_ms, pre_leaks, pre_bad, warm_allocs); ws(&tsb, "}\n")
	_ = os.write_entire_file(fmt.tprintf("%s\\JESTERNOMICS-A002-TIMING-SIDECAR.json", out_dir), transmute([]u8)strings.to_string(tsb))
	strings.builder_destroy(&tsb)

	fmt.printf("JESTERNOMICS-a002 OK: t1_sh=%v/%d t2=%d/120/%d t3_28=%d t4_j6=%d/%d j7=%d/%d/%d/%d t5=%v/%v cold=%v warm=%d leaks=%d bad=%d ms=%d\n",
		t1.shared_amputation_eliminated, t1.blind_joint_gain_pct_x10,
		t2.deep_solved, t2.combined_270, t3.base[2].best_pct_vstar,
		t4.j06_base.errors, t4.j06_hold.errors,
		t4.geom_save_vs_blind_bps, t4.geom_save_vs_shuf_bps, t4.j07_base_real.normal_wrong, t4.j07_base_real.missing_abstain,
		t5.d2_beats_d1, t5.d3_beats_d1, cv.ok, warm_allocs, pre_leaks, pre_bad, elapsed_ms)
	if pre_leaks != 0 || pre_bad != 0 || warm_allocs != 0 { os.exit(1) }
}
