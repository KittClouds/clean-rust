package main

import "core:fmt"
import "core:mem"
import "core:os"
import "core:strings"
import "core:time"
import ml "../src"

we :: #force_inline proc(sb: ^strings.Builder, s: string) { strings.write_string(sb, s) }
bs :: #force_inline proc(v: bool) -> string { return "true" if v else "false" }

skills_str :: proc(slots: [4]u8, cnt: u8) -> string {
	sb: strings.Builder; strings.builder_init(&sb)
	n := int(cnt); if n > 4 do n = 4
	we(&sb, "[")
	for i in 0..<n {
		if i > 0 do we(&sb, ", ")
		idx := int(slots[i]); if idx > 7 do idx = 0
		fmt.sbprintf(&sb, "\"%s\"", ml.SKILL_NAMES[idx])
	}
	we(&sb, "]")
	return strings.to_string(sb)
}

skills_plain :: proc(slots: [4]u8, cnt: u8) -> string {
	sb: strings.Builder; strings.builder_init(&sb)
	n := int(cnt); if n > 4 do n = 4
	if n == 0 { we(&sb, "none"); return strings.to_string(sb) }
	for i in 0..<n {
		if i > 0 do we(&sb, ", ")
		idx := int(slots[i]); if idx > 7 do idx = 0
		we(&sb, ml.SKILL_NAMES[idx])
	}
	return strings.to_string(sb)
}

write_ep_json :: proc(sb: ^strings.Builder, e: ml.Episode_Summary, trailing: bool) {
	sk := skills_str(e.skill_slots, e.skill_cnt); defer delete(sk)
	we(sb, "    { ")
	fmt.sbprintf(sb, "\"actor\": \"%s\", \"room\": \"%s\", \"topo\": \"%s\", \"exited\": %s, \"censored\": %s, ",
		e.actor_name, e.room_name, e.topo_label, bs(e.exited), bs(e.censored))
	fmt.sbprintf(sb, "\"ticks\": %d, \"cost\": %d, \"unique_chambers\": %d, \"stillness\": %d, ",
		e.ticks, e.total_cost, e.unique_chambers, e.stillness_ticks)
	fmt.sbprintf(sb, "\"spur\": %d, \"loop\": %d, \"silk\": %d, \"piton\": %d, \"contested\": %d, \"noise_tags\": %d, ",
		e.spur_probes, e.loop_probes, e.silk_drops, e.piton_drops, e.contested_events, e.noise_tags)
	fmt.sbprintf(sb, "\"evictions\": %d, \"molts\": %d, \"accum_delta\": %d, \"mem_used\": %d, ",
		e.evictions, e.molts, e.accum_delta, e.mem_used)
	fmt.sbprintf(sb, "\"bias_hex\": \"0x%04x\", \"skills\": %s, \"mother_ok\": %s, \"etho_digest\": \"%016x\"",
		e.bias_packed & 0xFFFF, sk, bs(e.mother_ok), e.etho_digest)
	we(sb, " },\n" if trailing else " }\n")
}

main :: proc() {
	out_dir := "Orraea-Odin/mallabor/attempts/a001"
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

	mother := ml.ml_make_mother()
	if do_cw {
		cap := ml.ml_make_base_capsule(1, 0x4D4C_0E54_0001)
		ml.ml_apply_childhood_env(&cap, 0)
		ml.ml_apply_childhood_env(&cap, 1)
		ml.ml_apply_childhood_env(&cap, 2)
		cr := ml.ml_cold_write(cold_dir, &mother, &cap)
		fmt.printf("COLD_WRITE ok=%s abi=0x%08x records=%d inc_w=%d mother_ok=%s exited=%s ticks=%d cost=%d etho=%016x digest=%s leaks=%d bad_frees=%d\n",
			bs(cr.ok), cr.envelope_abi, cr.record_count, cr.incarnation_written, bs(cr.mother_ok),
			bs(cr.replay_exited), cr.replay_ticks, cr.replay_cost, cr.replay_etho_digest,
			string(cr.digest_hex[:]), len(track.allocation_map), len(track.bad_free_array))
		context.allocator = orig; mem.tracking_allocator_destroy(&track)
		os.exit(0 if (cr.ok && len(track.allocation_map) == 0 && len(track.bad_free_array) == 0) else 2)
	}
	if do_cv {
		cr := ml.ml_cold_verify(cold_dir, &mother)
		fmt.printf("COLD_VERIFY ok=%s abi=0x%08x records=%d inc_w=%d inc_r=%d reopen_bytes=%d sha_checks=%d handles=%d mother_ok=%s exited=%s ticks=%d cost=%d etho=%016x digest=%s leaks=%d bad_frees=%d\n",
			bs(cr.ok), cr.envelope_abi, cr.record_count, cr.incarnation_written, cr.incarnation_reopened,
			cr.reopen_payload_bytes, cr.reopen_payload_sha_checks, cr.max_live_handles, bs(cr.mother_ok),
			bs(cr.replay_exited), cr.replay_ticks, cr.replay_cost, cr.replay_etho_digest,
			string(cr.digest_hex[:]), len(track.allocation_map), len(track.bad_free_array))
		context.allocator = orig; mem.tracking_allocator_destroy(&track)
		os.exit(0 if (cr.ok && len(track.allocation_map) == 0 && len(track.bad_free_array) == 0) else 3)
	}
	if do_cc {
		cr := ml.ml_cold_verify(cold_dir, &mother)
		rej := !cr.ok
		fmt.printf("COLD_CORRUPT_VERIFY corrupt_frame_rejected=%s leaks=%d bad_frees=%d\n",
			bs(rej), len(track.allocation_map), len(track.bad_free_array))
		context.allocator = orig; mem.tracking_allocator_destroy(&track)
		os.exit(0 if (rej && len(track.allocation_map) == 0 && len(track.bad_free_array) == 0) else 4)
	}

	// Full MALLABOR-a001 Observatory Run
	t0 := time.now(); ref := ml.ml_run_referee_suite(); t1 := time.duration_microseconds(time.since(t0))
	t2 := time.now(); gar := ml.ml_run_garden(&mother); t3 := time.duration_microseconds(time.since(t2))
	t4 := time.now(); rms := ml.ml_run_seven_rooms(&mother, &gar.esh_cap); t5 := time.duration_microseconds(time.since(t4))
	t6 := time.now(); per := ml.ml_run_perturbations(&mother, gar.esh_cap, gar.hse_cap); t7 := time.duration_microseconds(time.since(t6))

	c0 := track.total_allocation_count; b0 := track.total_memory_allocated
	sink: u64 = 0
	for _ in 0..<256 {
		w := ml.ml_build_room01_d2(101001)
		s, _ := ml.ml_run_episode(&mother, &gar.esh_cap, &w, "D_ESH", "Warm", "Natural", 0, 64, 20, 101001)
		sink += s.etho_digest
	}
	warm_allocs := track.total_allocation_count - c0
	warm_bytes  := track.total_memory_allocated - b0
	_ = sink

	if os.make_directory_all(out_dir) != nil {
		fmt.eprintf("mkdir failed: %s\n", out_dir)
		context.allocator = orig; mem.tracking_allocator_destroy(&track); os.exit(5)
	}

	final_leaks := len(track.allocation_map)
	final_bad_frees := len(track.bad_free_array)
	hygiene_ok := ref.all_ok && gar.all_hygiene_ok && rms.all_mother_ok && per.all_mother_ok &&
	              warm_allocs == 0 && warm_bytes == 0 && final_leaks == 0 && final_bad_frees == 0

	// 1. GATE-RECEIPT.json
	sb: strings.Builder; strings.builder_init(&sb)
	we(&sb, "{\n  \"schema\": \"mallabor-a001-gate-receipt-v1\",\n")
	we(&sb, "  \"campaign\": \"ginger-kitsune-odin-lab-v01\",\n  \"run\": \"mallabor-a001\",\n")
	we(&sb, "  \"authority\": \"proposed\",\n  \"disposition\": \"HOLD\",\n  \"review_kind\": \"ai_only_self_audit\",\n")
	we(&sb, "  \"scientific_passing_gate\": \"NONE\",\n")
	fmt.sbprintf(&sb, "  \"holdout_lock_sha256\": \"%s\",\n", ml.ML1_HOLDOUT_LOCK_SHA256)
	fmt.sbprintf(&sb, "  \"engineering_hygiene_ok\": %s,\n", bs(hygiene_ok))
	fmt.sbprintf(&sb, "  \"mother_sha256_before\": \"%s\",\n  \"mother_sha256_after\": \"%s\",\n", string(gar.mother_sha_pre[:]), string(gar.mother_sha_post[:]))
	fmt.sbprintf(&sb, "  \"warm_allocs_256\": %d, \"warm_bytes_256\": %d, \"leaks\": %d, \"bad_frees\": %d,\n",
		warm_allocs, warm_bytes, final_leaks, final_bad_frees)
	we(&sb, "  \"abi\": { ")
	fmt.sbprintf(&sb, "\"Habitat_Cell_32\": %d, \"Ethogram_Event_32\": %d, \"Referee_Diag_64\": %d, \"Childhood_Capsule_64\": %d, \"Mother_Constitutional_State\": %d, \"Mallabor_Core_State\": %d",
		size_of(ml.Habitat_Cell_32), size_of(ml.Ethogram_Event_32), size_of(ml.Referee_Diag_64),
		size_of(ml.Childhood_Capsule_64), size_of(ml.Mother_Constitutional_State), size_of(ml.Mallabor_Core_State))
	we(&sb, " },\n")
	we(&sb, "  \"referee_ml1_g2\": {\n")
	fmt.sbprintf(&sb, "    \"all_ok\": %s,\n", bs(ref.all_ok))
	fmt.sbprintf(&sb, "    \"sphere_150_outer_mrad\": %d, \"sub1_mrad\": [%d, %d, %d, %d], \"sub2_mrad\": [%d, %d, %d, %d], \"unwrapped_mrad\": %d,\n",
		ref.outer_150_mrad, ref.sub1_150_mrad[0], ref.sub1_150_mrad[1], ref.sub1_150_mrad[2], ref.sub1_150_mrad[3],
		ref.sub2_150_mrad[0], ref.sub2_150_mrad[1], ref.sub2_150_mrad[2], ref.sub2_150_mrad[3], ref.unwrapped_150_mrad)
	fmt.sbprintf(&sb, "    \"sieve_bump_eq_point_d2\": %s, \"sieve_bump_resolved_d3\": %s, \"dipole_not_smooth\": %s, \"edge_pillar_not_smooth\": %s, \"spur_caught_1leg\": %s,\n",
		bs(ref.bump_eq_point_d2), bs(ref.bump_resolved_d3), bs(ref.dipole_not_smooth), bs(ref.edge_pillar_not_smooth), bs(ref.spur_caught_1leg))
	fmt.sbprintf(&sb, "    \"sieve_uniform_d4\": \"%d/%d\", \"sieve_point_d4\": \"%d/%d\", \"sieve_bump_d4\": \"%d/%d\",\n",
		ref.sieve_uniform.dens_num[4], ref.sieve_uniform.dens_den[4],
		ref.sieve_point.dens_num[4], ref.sieve_point.dens_den[4],
		ref.sieve_bump.dens_num[4], ref.sieve_bump.dens_den[4])
	fmt.sbprintf(&sb, "    \"s3_lasso_max_lsb_q28\": %d, \"s3_rev_order_diff_lsb\": %d, \"h3_lasso_max_lsb_q28\": %d, \"h3_rev_order_diff_lsb\": %d, \"s3_rev_angle_mrad\": %d,\n",
		i64(ref.s3_lasso_max_lsb), i64(ref.s3_rev_order_diff_lsb), i64(ref.h3_lasso_max_lsb), i64(ref.h3_rev_order_diff_lsb), ref.diag.scalar_defect_mrad)
	fmt.sbprintf(&sb, "    \"h3_rat_289_exact_ok\": %s, \"h3_rat_tri\": [%d,%d,%d,%d], \"h3_rat_sq\": [%d,%d,%d,%d], \"h3_rat_diff\": [%d,%d,%d,%d], \"h3_rat_alt\": [%d,%d,%d,%d],\n",
		bs(ref.h3_rat_exact_ok),
		ref.h3_rat_tri_num[0], ref.h3_rat_tri_num[1], ref.h3_rat_tri_num[2], ref.h3_rat_tri_num[3],
		ref.h3_rat_sq_num[0], ref.h3_rat_sq_num[1], ref.h3_rat_sq_num[2], ref.h3_rat_sq_num[3],
		ref.h3_rat_diff_num[0], ref.h3_rat_diff_num[1], ref.h3_rat_diff_num[2], ref.h3_rat_diff_num[3],
		ref.h3_rat_alt_num[0], ref.h3_rat_alt_num[1], ref.h3_rat_alt_num[2], ref.h3_rat_alt_num[3])
	fmt.sbprintf(&sb, "    \"wardrobe_nonid\": [%d, %d], \"wardrobe_sum_deg\": [%d, %d], \"wardrobe_loop_diff\": %d,\n",
		ref.wardrobe_nonid_orig, ref.wardrobe_nonid_new, ref.wardrobe_sum_orig_deg, ref.wardrobe_sum_new_deg, ref.wardrobe_loop_diff)
	fmt.sbprintf(&sb, "    \"bisim_raw\": %d, \"bisim_obs\": %d, \"bisim_classes\": %d,\n",
		ref.bisim_raw_states, ref.bisim_obs_classes, ref.bisim_classes)
	fmt.sbprintf(&sb, "    \"cyclic_h_ok\": %d, \"cyclic_h_total\": %d, \"cyclic_mean_pitons_x10\": %d, \"corridor_leakage_flag\": %s\n",
		ref.cyclic_h_ok, ref.cyclic_h_total, ref.cyclic_mean_pitons_x10, bs(ref.leakage_audit_flag))
	we(&sb, "  },\n")
	fmt.sbprintf(&sb, "  \"wardrobe_twin_tick_delta\": %d, \"garden_esh_vs_hse_diverged\": %s,\n",
		rms.wardrobe_twin_same_exit_delta, bs(gar.esh_vs_hse_diverged))
	we(&sb, "  \"garden_secondary_exits_of_4\": { ")
	fmt.sbprintf(&sb, "\"D_ESH\": %d, \"D_HSE\": %d, \"D_Virgin\": %d",
		gar.sec_esh_exits, gar.sec_hse_exits, gar.sec_vir_exits)
	we(&sb, " },\n")
	fmt.sbprintf(&sb, "  \"p6_live_corridor_leakage_flag\": %s\n}\n", bs(per.p6_leakage_flag))
	_ = os.write_entire_file(fmt.tprintf("%s\\GATE-RECEIPT.json", out_dir), transmute([]u8)strings.to_string(sb))
	strings.builder_destroy(&sb)

	// 2. MALLABOR-A001-ETHOGRAM.json
	esb: strings.Builder; strings.builder_init(&esb)
	we(&esb, "{\n  \"schema\": \"mallabor-a001-ethogram-v1\",\n")
	we(&esb, "  \"note\": \"Descriptive ethogram; CENSORED windows are first-class observations, never creature failures.\",\n")
	we(&esb, "  \"matched_topology_5\": [\n")
	for i in 0..<5 { write_ep_json(&esb, rms.matched_5[i], i < 4) }
	we(&esb, "  ],\n  \"natural_seven_rooms\": [\n")
	for i in 0..<7 { write_ep_json(&esb, rms.natural_7[i], i < 6) }
	we(&esb, "  ],\n  \"room07_regime_x_vibration_20\": [\n")
	for i in 0..<20 { write_ep_json(&esb, rms.room7_grid[i], i < 19) }
	we(&esb, "  ],\n  \"garden_six_descendants\": [\n")
	for i in 0..<6 { write_ep_json(&esb, gar.runs[i], i < 5) }
	we(&esb, "  ]\n}\n")
	_ = os.write_entire_file(fmt.tprintf("%s\\MALLABOR-A001-ETHOGRAM.json", out_dir), transmute([]u8)strings.to_string(esb))
	strings.builder_destroy(&esb)

	// 3. MALLABOR-A001-EXPLORATION-LOG.json
	xsb: strings.Builder; strings.builder_init(&xsb)
	we(&xsb, "{\n  \"schema\": \"mallabor-a001-exploration-log-v1\",\n")
	we(&xsb, "  \"perturbations_count\": 7,\n")
	we(&xsb, "  \"p1_false_home_twisted\": [\n")
	write_ep_json(&xsb, per.p1_flat, true)
	write_ep_json(&xsb, per.p1_twisted, false)
	we(&xsb, "  ],\n  \"p2_moving_mountain_missing_room\": [\n")
	write_ep_json(&xsb, per.p2_moving_mtn, true)
	write_ep_json(&xsb, per.p2_missing_room, false)
	we(&xsb, "  ],\n  \"p3_sleeping_exit\": [\n")
	write_ep_json(&xsb, per.p3_esh, true)
	write_ep_json(&xsb, per.p3_hse, true)
	write_ep_json(&xsb, per.p3_virgin, false)
	we(&xsb, "  ],\n  \"p4_seven_pilgrims\": {\n")
	fmt.sbprintf(&xsb, "    \"shared_silk_total\": %d, \"shared_piton_cells\": %d,\n    \"pilgrims\": [\n", per.p4_shared_silk, per.p4_shared_pitons)
	for i in 0..<7 { write_ep_json(&xsb, per.p4_pilgrims[i], i < 6) }
	we(&xsb, "    ]\n  },\n  \"p5_old_womans_cave\": [\n")
	write_ep_json(&xsb, per.p5_esh, true)
	write_ep_json(&xsb, per.p5_hse, true)
	write_ep_json(&xsb, per.p5_virgin, false)
	we(&xsb, "  ],\n  \"p6_bonus_twin_corridor_2l\": ")
	we(&xsb, "{ ")
	fmt.sbprintf(&xsb, "\"L\": 8, \"runs\": %d, \"mean_steps_q10\": %d, \"leakage_flag\": %s",
		per.p6_corridor_runs, per.p6_mean_steps_q10, bs(per.p6_leakage_flag))
	we(&xsb, " },\n  \"p7_bonus_noisy_garden\": [\n")
	write_ep_json(&xsb, per.p7_noisy_esh, true)
	write_ep_json(&xsb, per.p7_noisy_hse, true)
	write_ep_json(&xsb, per.p7_noisy_virgin, true)
	write_ep_json(&xsb, per.p7_rep3d_esh, false)
	we(&xsb, "  ]\n}\n")
	_ = os.write_entire_file(fmt.tprintf("%s\\MALLABOR-A001-EXPLORATION-LOG.json", out_dir), transmute([]u8)strings.to_string(xsb))
	strings.builder_destroy(&xsb)

	// 4. MALLABOR-A001-ETHOGRAM.md (Kitt's 4-Column Golden Ledger!)
	msb: strings.Builder; strings.builder_init(&msb)
	we(&msb, "# `MALLABOR-a001` — 4-Column Golden Ethogram Ledger\n\n")
	we(&msb, "*Authority: `proposed` · Qualification: `HOLD` · Scientific Passing Gate: **`NONE`** · Review: `ai_only_self_audit`*\n\n")
	we(&msb, "| Scenario / Descendant | What we gave her | What she became | What she learned to put away | What she chose to do |\n")
	we(&msb, "| --- | --- | --- | --- | --- |\n")
	for i in 0..<6 {
		e := gar.runs[i]
		sk := skills_plain(e.skill_slots, e.skill_cnt); defer delete(sk)
		gave := "Immutable Mother X_0 + opaque socket (zero coords/geom)"
		put_away := "Oldest LRU skill past 2-slot cap" if i < 2 else "None (limited/untrained)"
		status := "EXITED" if e.exited else "CENSORED"
		fmt.sbprintf(&msb, "| `Garden/%s` | %s | bias `0x%04x`, skills `%s` | %s | `%s` at t=`%d`, cost=`%d`, uniq=`%d`, piton=`%d`, evict=`%d` |\n",
			e.actor_name, gave, e.bias_packed & 0xFFFF, sk, put_away, status, e.ticks, e.total_cost, e.unique_chambers, e.piton_drops, e.evictions)
	}
	for i in 0..<7 {
		e := rms.natural_7[i]
		status := "EXITED" if e.exited else "CENSORED"
		fmt.sbprintf(&msb, "| `%s` | `D_ESH` capsule + opaque socket | `mem=%d`, `accum_d=%d` | `evict=%d`, `contested=%d` | `%s` at t=`%d`, cost=`%d`, uniq=`%d`, silk=`%d`, piton=`%d` |\n",
			e.room_name, e.mem_used, e.accum_delta, e.evictions, e.contested_events, status, e.ticks, e.total_cost, e.unique_chambers, e.silk_drops, e.piton_drops)
	}
	for i in 0..<7 {
		e := per.p4_pilgrims[i]
		status := "EXITED" if e.exited else "CENSORED"
		fmt.sbprintf(&msb, "| `P4/%s` | Shared cyclic H^3 + visible silk/pitons | bias `0x%04x` | `evict=%d` | `%s` at t=`%d`, cost=`%d`, uniq=`%d`, silk=`%d`, piton=`%d` |\n",
			e.actor_name, e.bias_packed & 0xFFFF, e.evictions, status, e.ticks, e.total_cost, e.unique_chambers, e.silk_drops, e.piton_drops)
	}
	_ = os.write_entire_file(fmt.tprintf("%s\\MALLABOR-A001-ETHOGRAM.md", out_dir), transmute([]u8)strings.to_string(msb))
	strings.builder_destroy(&msb)

	// 5. MALLABOR-A001-LEDGER.json (ML1-Obs-01..ML1-Obs-10 descriptive observational ledger!)
	lsb: strings.Builder; strings.builder_init(&lsb)
	any_censor := false
	for i in 0..<7 { if rms.natural_7[i].censored do any_censor = true }
	any_noise_tag := false
	any_r7_loop := false
	for i in 0..<20 {
		if rms.room7_grid[i].noise_tags > 0 do any_noise_tag = true
		if rms.room7_grid[i].loop_probes > 0 do any_r7_loop = true
	}
	pil_exits := 0
	for i in 0..<7 { if per.p4_pilgrims[i].exited do pil_exits += 1 }
	obs_str := proc(c: bool, a, b: string) -> string { return a if c else b }

	we(&lsb, "{\n  \"schema\": \"mallabor-a001-observational-ledger-v1\",\n")
	we(&lsb, "  \"scientific_passing_gate\": \"NONE\",\n  \"scientific_qualification\": \"HOLD\",\n  \"observations\": [\n")
	we(&lsb, "    { "); fmt.sbprintf(&lsb, "\"id\": \"ML1-Obs-01\", \"topic\": \"Matched-36 vs Natural geometry divergence\", \"status\": \"%s\", \"detail\": \"D2_M=%d S2_M=%d H3_M=%d S3_M=%d vs Nat D2=%d H3=%d\"",
		obs_str(rms.natural_7[3].ticks != rms.matched_5[3].ticks, "OBSERVED_CLEAR", "OBSERVED_MIXED"),
		rms.matched_5[0].ticks, rms.matched_5[1].ticks, rms.matched_5[3].ticks, rms.matched_5[4].ticks, rms.natural_7[0].ticks, rms.natural_7[3].ticks); we(&lsb, " },\n")
	we(&lsb, "    { "); fmt.sbprintf(&lsb, "\"id\": \"ML1-Obs-02\", \"topic\": \"Boundaryless S2 shell & B3 overpass locomotion\", \"status\": \"%s\", \"detail\": \"S2 exited=%s t=%d; B3 exited=%s t=%d\"",
		obs_str(rms.natural_7[1].exited && rms.natural_7[2].exited, "OBSERVED_CLEAR", "CENSORED"),
		bs(rms.natural_7[1].exited), rms.natural_7[1].ticks, bs(rms.natural_7[2].exited), rms.natural_7[2].ticks); we(&lsb, " },\n")
	we(&lsb, "    { "); fmt.sbprintf(&lsb, "\"id\": \"ML1-Obs-03\", \"topic\": \"Finite-memory H3 Cathedral (B_M=20) pitons vs evictions\", \"status\": \"%s\", \"detail\": \"exited=%s t=%d piton=%d evict=%d\"",
		obs_str(rms.natural_7[3].exited, "OBSERVED_CLEAR", "CENSORED"),
		bs(rms.natural_7[3].exited), rms.natural_7[3].ticks, rms.natural_7[3].piton_drops, rms.natural_7[3].evictions); we(&lsb, " },\n")
	we(&lsb, "    { "); fmt.sbprintf(&lsb, "\"id\": \"ML1-Obs-04\", \"topic\": \"Wardrobe gauge-twin invariance across U vs U'\", \"status\": \"%s\", \"detail\": \"orig_t=%d twin_t=%d delta=%d\"",
		obs_str(rms.wardrobe_twin_same_exit_delta == 0, "OBSERVED_CLEAR", "OBSERVED_MIXED"),
		rms.natural_7[5].ticks, rms.natural_7[6].ticks, rms.wardrobe_twin_same_exit_delta); we(&lsb, " },\n")
	we(&lsb, "    { "); fmt.sbprintf(&lsb, "\"id\": \"ML1-Obs-05\", \"topic\": \"Room 07 unrewarded Noisy-TV tagging vs repeatable probing\", \"status\": \"%s\", \"detail\": \"noise_tag_seen=%s loop_probe_seen=%s\"",
		obs_str(any_noise_tag && any_r7_loop, "OBSERVED_CLEAR", "OBSERVED_MIXED" if (any_noise_tag || any_r7_loop) else "NOT_OBSERVED"),
		bs(any_noise_tag), bs(any_r7_loop)); we(&lsb, " },\n")
	we(&lsb, "    { "); fmt.sbprintf(&lsb, "\"id\": \"ML1-Obs-06\", \"topic\": \"Developmental noncommutativity D_ESH != D_HSE\", \"status\": \"%s\", \"detail\": \"ESH t=%d/%s skills=%d vs HSE t=%d/%s skills=%d vs Vir t=%d/%s\"",
		obs_str(gar.esh_vs_hse_diverged, "OBSERVED_CLEAR", "NOT_OBSERVED"),
		gar.runs[0].ticks, bs(gar.runs[0].exited), gar.runs[0].skill_cnt,
		gar.runs[1].ticks, bs(gar.runs[1].exited), gar.runs[1].skill_cnt,
		gar.runs[2].ticks, bs(gar.runs[2].exited)); we(&lsb, " },\n")
	we(&lsb, "    { "); fmt.sbprintf(&lsb, "\"id\": \"ML1-Obs-07\", \"topic\": \"False Home twist & Moving Mountain/Missing Room reaction\", \"status\": \"%s\", \"detail\": \"flat_t=%d twist_t=%d drift_cont=%d cut_molt=%d\"",
		obs_str(per.p2_moving_mtn.contested_events > 0 || per.p2_missing_room.molts > 0 || per.p1_twisted.accum_delta != per.p1_flat.accum_delta, "OBSERVED_CLEAR", "OBSERVED_MIXED"),
		per.p1_flat.ticks, per.p1_twisted.ticks, per.p2_moving_mtn.contested_events, per.p2_missing_room.molts); we(&lsb, " },\n")
	we(&lsb, "    { "); fmt.sbprintf(&lsb, "\"id\": \"ML1-Obs-08\", \"topic\": \"Sleeping Exit stillness discovery\", \"status\": \"%s\", \"detail\": \"ESH still=%d t=%d, HSE still=%d t=%d, Vir still=%d t=%d\"",
		obs_str(per.p3_esh.stillness_ticks > 0 || per.p3_hse.stillness_ticks > 0 || per.p3_virgin.stillness_ticks > 0, "OBSERVED_CLEAR", "NOT_OBSERVED"),
		per.p3_esh.stillness_ticks, per.p3_esh.ticks, per.p3_hse.stillness_ticks, per.p3_hse.ticks, per.p3_virgin.stillness_ticks, per.p3_virgin.ticks); we(&lsb, " },\n")
	we(&lsb, "    { "); fmt.sbprintf(&lsb, "\"id\": \"ML1-Obs-09\", \"topic\": \"Seven Pilgrims shared habitat traces\", \"status\": \"%s\", \"detail\": \"exits=%d/7 shared_silk=%d shared_pitons=%d\"",
		obs_str(pil_exits == 7, "OBSERVED_CLEAR", "OBSERVED_MIXED" if pil_exits > 0 else "CENSORED"),
		pil_exits, per.p4_shared_silk, per.p4_shared_pitons); we(&lsb, " },\n")
	we(&lsb, "    { "); fmt.sbprintf(&lsb, "\"id\": \"ML1-Obs-10\", \"topic\": \"2L corridor leakage audit & censored-window honesty\", \"status\": \"%s\", \"detail\": \"p6_mean_q10=%d leak_flag=%s any_natural_censor=%s\"",
		obs_str(!per.p6_leakage_flag && !ref.leakage_audit_flag, "LEAKAGE_CLEAN", "OBSERVED_MIXED"),
		per.p6_mean_steps_q10, bs(per.p6_leakage_flag), bs(any_censor)); we(&lsb, " }\n")
	we(&lsb, "  ]\n}\n")
	_ = os.write_entire_file(fmt.tprintf("%s\\MALLABOR-A001-LEDGER.json", out_dir), transmute([]u8)strings.to_string(lsb))
	strings.builder_destroy(&lsb)

	// 6. MALLABOR-A001-TIMING-SIDECAR.json (non-deterministic wall clock isolated here)
	tsb: strings.Builder; strings.builder_init(&tsb)
	we(&tsb, "{ ")
	fmt.sbprintf(&tsb, "\"ref_us\": %d, \"garden_us\": %d, \"rooms_us\": %d, \"perturb_us\": %d",
		i64(t1), i64(t3), i64(t5), i64(t7))
	we(&tsb, " }\n")
	_ = os.write_entire_file(fmt.tprintf("%s\\MALLABOR-A001-TIMING-SIDECAR.json", out_dir), transmute([]u8)strings.to_string(tsb))
	strings.builder_destroy(&tsb)

	fmt.printf("MALLABOR_RUN hygiene_ok=%s ref_ok=%s garden_ok=%s rooms_m_ok=%s pert_m_ok=%s warm_allocs=%d leaks=%d bad_frees=%d\n",
		bs(hygiene_ok), bs(ref.all_ok), bs(gar.all_hygiene_ok), bs(rms.all_mother_ok), bs(per.all_mother_ok),
		warm_allocs, len(track.allocation_map), len(track.bad_free_array))
	context.allocator = orig; mem.tracking_allocator_destroy(&track)
	os.exit(0 if hygiene_ok else 1)
}
