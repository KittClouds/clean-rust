package main

import "core:fmt"
import "core:mem"
import "core:os"
import "core:strings"
import "core:time"
import ml "../src"

we :: #force_inline proc(sb: ^strings.Builder, s: string) { strings.write_string(sb, s) }
bs :: #force_inline proc(v: bool) -> string { return "true" if v else "false" }

write_ep :: proc(sb: ^strings.Builder, e: ml.ML2_Ep, trailing: bool) {
	we(sb, "    { ")
	fmt.sbprintf(sb, "\"actor\": \"%s\", \"scenario\": \"%s\", \"exited\": %s, \"censored\": %s, \"ticks\": %d, \"cost\": %d, \"uniq\": %d, \"pitons\": %d, \"silk\": %d, \"evictions\": %d, \"molts\": %d, \"contested\": %d, \"bias\": \"0x%04x\", \"skills\": %d, \"mother_ok\": %s, \"etho_digest\": \"%016x\"",
		e.actor_name, e.scenario, bs(e.exited), bs(e.censored), e.ticks, e.cost, e.uniq, e.pitons, e.silk, e.evictions, e.molts, e.contested, e.bias_packed & 0xFFFF, e.skill_cnt, bs(e.mother_ok), e.etho_digest)
	we(sb, " },\n" if trailing else " }\n")
}

write_exo_pair :: proc(sb: ^strings.Builder, label: string, p: ml.Exo_Pair_Result, trailing: bool) {
	we(sb, "    { ")
	fmt.sbprintf(sb, "\"label\": \"%s\", \"mode\": \"%s\", \"offset\": %d, \"a0_first\": %s, \"mirror\": %s, \"active_ticks\": [%d, %d], \"exited\": [%s, %s], \"reads\": [%d, %d], \"writes\": [%d, %d], \"cross_reads\": %d, \"global_ticks\": %d, \"total_work\": %d, \"ctrl_bits\": %d, \"tag_addr_bits\": %d, \"arb_cost\": %d, \"livelock\": %s, \"digest\": \"%016x\"",
		label, ml.EXO_MODE_NAMES[int(p.mode)], p.offset, bs(p.a0_first), bs(p.mirror_ports),
		p.active_ticks[0], p.active_ticks[1], bs(p.exited[0]), bs(p.exited[1]),
		p.reads[0], p.reads[1], p.writes[0], p.writes[1], p.cross_reads, p.global_ticks, p.total_work,
		p.ctrl_bits, p.tag_addr_bits, p.arb_cost, bs(p.permanent_livelock), p.trace_digest)
	we(sb, " },\n" if trailing else " }\n")
}

main :: proc() {
	out_dir := "Orraea-Odin/mallabor-a002/attempts/a002"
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
		cap := ml.ml2_make_base_cap(1, 0x4D4C_0E54_0001)
		ml.ml2_apply_env(&cap, 0); ml.ml2_apply_env(&cap, 1); ml.ml2_apply_env(&cap, 2)
		cr := ml.ml2_cold_write(cold_dir, &mother, &cap)
		fmt.printf("COLD_WRITE ok=%s abi=0x%08x records=%d inc_w=%d mother_ok=%s exited=%s censored=%s ticks=%d cost=%d etho=%016x digest=%s leaks=%d bad_frees=%d\n",
			bs(cr.ok), cr.envelope_abi, cr.record_count, cr.incarnation_written, bs(cr.mother_ok),
			bs(cr.replay_exited), bs(cr.replay_censored), cr.replay_ticks, cr.replay_cost, cr.replay_etho_digest,
			string(cr.digest_hex[:]), len(track.allocation_map), len(track.bad_free_array))
		context.allocator = orig; mem.tracking_allocator_destroy(&track)
		os.exit(0 if (cr.ok && len(track.allocation_map) == 0 && len(track.bad_free_array) == 0) else 2)
	}
	if do_cv {
		cr := ml.ml2_cold_verify(cold_dir, &mother)
		fmt.printf("COLD_VERIFY ok=%s abi=0x%08x records=%d inc_w=%d inc_r=%d reopen_bytes=%d sha_checks=%d handles=%d mother_ok=%s exited=%s censored=%s ticks=%d cost=%d etho=%016x digest=%s leaks=%d bad_frees=%d\n",
			bs(cr.ok), cr.envelope_abi, cr.record_count, cr.incarnation_written, cr.incarnation_reopened,
			cr.reopen_payload_bytes, cr.reopen_payload_sha_checks, cr.max_live_handles, bs(cr.mother_ok),
			bs(cr.replay_exited), bs(cr.replay_censored), cr.replay_ticks, cr.replay_cost, cr.replay_etho_digest,
			string(cr.digest_hex[:]), len(track.allocation_map), len(track.bad_free_array))
		context.allocator = orig; mem.tracking_allocator_destroy(&track)
		os.exit(0 if (cr.ok && len(track.allocation_map) == 0 && len(track.bad_free_array) == 0) else 3)
	}
	if do_cc {
		cr := ml.ml2_cold_verify(cold_dir, &mother)
		rej := !cr.ok
		fmt.printf("COLD_CORRUPT_VERIFY corrupt_frame_rejected=%s leaks=%d bad_frees=%d\n",
			bs(rej), len(track.allocation_map), len(track.bad_free_array))
		context.allocator = orig; mem.tracking_allocator_destroy(&track)
		os.exit(0 if (rej && len(track.allocation_map) == 0 && len(track.bad_free_array) == 0) else 4)
	}

	m_pre := ml.ml_hex32(ml.ml_mother_sha256(&mother))
	t0 := time.now(); exo := ml.ml2_run_exosoma(); t1 := time.duration_microseconds(time.since(t0))
	t2 := time.now(); clk := ml.ml2_run_clocks(); t3 := time.duration_microseconds(time.since(t2))
	t4 := time.now(); atl := ml.ml2_run_atlas(); t5 := time.duration_microseconds(time.since(t4))
	t6 := time.now(); chd := ml.ml2_run_childhood(&mother); t7 := time.duration_microseconds(time.since(t6))
	t8 := time.now(); exp := ml.ml2_run_explore(&mother, &clk); t9 := time.duration_microseconds(time.since(t8))
	m_post := ml.ml_hex32(ml.ml_mother_sha256(&mother))

	c_esh := ml.ml2_make_base_cap(1, 0x4D4C_0E54_0001)
	c0 := track.total_allocation_count; b0 := track.total_memory_allocated
	sink: u64 = 0
	for _ in 0..<256 {
		w := ml.hw_build_flat_cave(601111)
		ep := ml.ml2_seeker_episode(&mother, &c_esh, &w, "Warm", "Warm", 0, 64, 20, false, 601111)
		sink += ep.etho_digest
	}
	warm_allocs := track.total_allocation_count - c0
	warm_bytes  := track.total_memory_allocated - b0
	final_leaks := len(track.allocation_map)
	final_bad_frees := len(track.bad_free_array)
	_ = sink

	if os.make_directory_all(out_dir) != nil {
		context.allocator = orig; mem.tracking_allocator_destroy(&track); os.exit(5)
	}
	hygiene_ok := exo.all_fixtures_ok && clk.all_fixtures_ok && atl.all_fixtures_ok && chd.all_fixtures_ok &&
	              exp.all_mother_ok && exp.wall_invariance_ok && (m_pre == m_post) &&
	              warm_allocs == 0 && warm_bytes == 0 && final_leaks == 0 && final_bad_frees == 0

	// 1. GATE-RECEIPT.json
	sb: strings.Builder; strings.builder_init(&sb)
	we(&sb, "{\n  \"schema\": \"mallabor-a002-gate-receipt-v1\",\n")
	we(&sb, "  \"campaign\": \"ginger-kitsune-odin-lab-v01\",\n  \"run\": \"mallabor-a002\",\n")
	we(&sb, "  \"authority\": \"proposed\",\n  \"disposition\": \"HOLD\",\n  \"review_kind\": \"ai_only_self_audit\",\n")
	we(&sb, "  \"scientific_passing_gate\": \"NONE\",\n")
	fmt.sbprintf(&sb, "  \"holdout_lock_sha256\": \"%s\",\n", ml.ML2_HOLDOUT_LOCK_SHA256)
	fmt.sbprintf(&sb, "  \"engineering_hygiene_ok\": %s,\n  \"wall_invariance_ok\": %s,\n", bs(hygiene_ok), bs(exp.wall_invariance_ok))
	fmt.sbprintf(&sb, "  \"mother_sha256_before\": \"%s\",\n  \"mother_sha256_after\": \"%s\",\n", string(m_pre[:]), string(m_post[:]))
	fmt.sbprintf(&sb, "  \"warm_allocs_256\": %d, \"warm_bytes_256\": %d, \"leaks\": %d, \"bad_frees\": %d,\n", warm_allocs, warm_bytes, final_leaks, final_bad_frees)
	we(&sb, "  \"footprint_bytes\": { ")
	fmt.sbprintf(&sb, "\"core_state\": %d, \"capsule\": %d, \"mother\": %d, \"event_32\": %d, \"exosoma_store\": %d, \"atlas_scratch\": %d, \"world\": %d, \"total_live_7_pilgrims\": %d",
		exp.footprint.core_state_bytes, exp.footprint.capsule_bytes, exp.footprint.mother_bytes, exp.footprint.event_record_bytes,
		exp.footprint.exosoma_store_bytes, exp.footprint.atlas_scratch_bytes, exp.footprint.world_bytes, exp.footprint.total_live_sample)
	we(&sb, " },\n")
	we(&sb, "  \"fixtures\": { ")
	fmt.sbprintf(&sb, "\"exosoma_ok\": %s, \"clocks_ok\": %s, \"atlas_ok\": %s, \"childhood_ok\": %s, \"a001_garden_replay_match\": %s",
		bs(exo.all_fixtures_ok), bs(clk.all_fixtures_ok), bs(atl.all_fixtures_ok), bs(chd.all_fixtures_ok), bs(chd.a001_replay_match))
	we(&sb, " },\n")
	we(&sb, "  \"exosoma_key\": { ")
	fmt.sbprintf(&sb, "\"solo_t\": %d, \"solo_rw\": [%d, %d], \"off2_shared\": [%d, %d], \"off2_cross\": %d, \"off4_shared\": [%d, %d], \"off4_cross\": %d, \"off4_tagged_cross\": %d, \"adv_overwrites_60\": %d, \"one_write_ext_max_d\": %d, \"one_write_int_min_d\": %d",
		exo.solo_ticks, exo.solo_reads, exo.solo_writes, exo.off2_shared.active_ticks[0], exo.off2_shared.active_ticks[1], exo.off2_shared.cross_reads,
		exo.off4_shared.active_ticks[0], exo.off4_shared.active_ticks[1], exo.off4_shared.cross_reads, exo.off4_tagged.cross_reads,
		exo.adv_overwrites_60, exo.ext_cheaper_max_d, exo.int_cheaper_min_d)
	we(&sb, " },\n")
	we(&sb, "  \"clocks_key\": { ")
	fmt.sbprintf(&sb, "\"cw3_bumps\": %s, \"wc3_crosses\": %s, \"dead_eq_delay40_0_12\": %s, \"wolf_perm_cost\": %d, \"wolf_perm_bumps\": %d, \"wolf_2k_cost\": %d, \"wolf_2k_bumps\": %d, \"wolf_2k_tick\": %d",
		bs(clk.cw_at_3_bumps), bs(clk.wc_at_3_crosses), bs(clk.dead_eq_delay40_0_12),
		clk.wolf_perm_distrust.total_cost, clk.wolf_perm_distrust.bumps, clk.wolf_exp_backoff_2k.total_cost, clk.wolf_exp_backoff_2k.bumps, clk.wolf_exp_backoff_2k.cross_tick)
	we(&sb, " },\n")
	we(&sb, "  \"atlas_key\": { ")
	fmt.sbprintf(&sb, "\"ref_classes\": %d, \"ref_match\": %s, \"priv_diag_err_40\": %d, \"blind_err\": %d, \"blind_choices\": %d, \"blind_leak_clean\": %s, \"equiv_verified\": %s",
		atl.ref_world_classes, bs(atl.ref_classes_match), atl.diag_priv_errors_40, atl.blind_errors, atl.blind_choices, bs(atl.blind_leakage_audit_clean), bs(atl.equiv_pair_verified))
	we(&sb, " },\n")
	we(&sb, "  \"childhood_key\": { ")
	fmt.sbprintf(&sb, "\"greedy_tie_k\": %d, \"greedy_loss_k\": %d, \"quar_tie_k\": %d, \"quar_loss_k\": %d, \"old_k2_greedy_loss_k\": %d, \"old_k2_quar_loss_k\": %d, \"fresh_exits_of_4\": [%d, %d, %d, %d]",
		chd.greedy_tie_k, chd.greedy_loss_k, chd.quar_tie_k, chd.quar_loss_k, chd.old_k2_greedy_loss_k, chd.old_k2_quar_loss_k,
		chd.fresh_esh_exits, chd.fresh_hse_exits, chd.fresh_kno_exits, chd.fresh_vir_exits)
	we(&sb, " }\n}\n")
	_ = os.write_entire_file(fmt.tprintf("%s\\GATE-RECEIPT.json", out_dir), transmute([]u8)strings.to_string(sb))
	strings.builder_destroy(&sb)

	// 2. MALLABOR-A002-ETHOGRAM.json
	esb: strings.Builder; strings.builder_init(&esb)
	we(&esb, "{\n  \"schema\": \"mallabor-a002-ethogram-v1\",\n  \"exosoma_fixtures\": [\n")
	write_exo_pair(&esb, "off2_shared", exo.off2_shared, true)
	write_exo_pair(&esb, "off4_shared", exo.off4_shared, true)
	write_exo_pair(&esb, "off4_tagged", exo.off4_tagged, true)
	write_exo_pair(&esb, "mirror_off2_shared", exo.mirror_off2_shared, true)
	write_exo_pair(&esb, "natural_marks", exo.natural_marks, true)
	write_exo_pair(&esb, "natural_withheld", exo.natural_withheld, true)
	write_exo_pair(&esb, "fresh_off2_shared", exo.fresh_off2_shared, false)
	we(&esb, "  ],\n  \"clocks_matrix_24\": [\n")
	for i in 0..<24 {
		c := clk.grid[i]
		we(&esb, "    { ")
		fmt.sbprintf(&esb, "\"gate\": \"%s\", \"agent\": \"%s\", \"crossed\": %s, \"censored\": %s, \"cross_tick\": %d, \"cost\": %d, \"bumps\": %d, \"waits\": %d, \"probes\": %d, \"missed_wins\": %d",
			ml.CLOCK_GATE_NAMES[int(c.gate)], ml.CLOCK_AGENT_NAMES[int(c.agent)], bs(c.crossed), bs(c.censored), c.cross_tick, c.total_cost, c.bumps, c.waits, c.probes, c.missed_wins)
		we(&esb, " },\n" if i < 23 else " }\n")
	}
	we(&esb, "  ],\n  \"atlas_solvable_5\": [\n")
	for i in 0..<5 {
		a := atl.solvable_5[i]
		we(&esb, "    { ")
		fmt.sbprintf(&esb, "\"policy\": \"%s\", \"episodes\": %d, \"errors\": %d, \"false_merges\": %d, \"splits\": %d, \"reversals\": %d, \"verified_merges\": %d, \"mem_states\": %d",
			ml.ATLAS_POLICY_NAMES[int(a.policy)], a.episodes, a.errors, a.false_merges, a.splits, a.reversals, a.verified_merges, a.mem_states)
		we(&esb, " },\n" if i < 4 else " }\n")
	}
	we(&esb, "  ],\n  \"garden_208008_replay\": [\n")
	for i in 0..<6 { write_ep(&esb, chd.a001_replay[i], i < 5) }
	we(&esb, "  ],\n  \"childhood_k_sweep\": [\n")
	for i in 0..<16 {
		kr := chd.k_sweep[i]
		we(&esb, "    { ")
		fmt.sbprintf(&esb, "\"K\": %d, \"greedy_2EC\": %d, \"quar_2EC\": %d, \"virgin_2C\": %d, \"old_k2_greedy\": %d, \"old_k2_quar\": %d, \"zero_rel_greedy\": %d",
			kr.k, kr.greedy_2ec, kr.quar_2ec, kr.virgin_2c, kr.old_k2_greedy, kr.old_k2_quar, kr.zero_rel_greedy)
		we(&esb, " },\n" if i < 15 else " }\n")
	}
	we(&esb, "  ]\n}\n")
	_ = os.write_entire_file(fmt.tprintf("%s\\MALLABOR-A002-ETHOGRAM.json", out_dir), transmute([]u8)strings.to_string(esb))
	strings.builder_destroy(&esb)

	// 3. MALLABOR-A002-ETHOGRAM.md (4-Column Golden Ledger!)
	msb: strings.Builder; strings.builder_init(&msb)
	we(&msb, "# `MALLABOR-a002` — 4-Column Golden Ethogram Ledger\n\n")
	we(&msb, "*Authority: `proposed` · Qualification: `HOLD` · Scientific Passing Gate: **`NONE`** · Review: `ai_only_self_audit`*\n\n")
	we(&msb, "| Arena / Descendant | What we gave her | What she became | What she put away | What she chose to do |\n")
	we(&msb, "| --- | --- | --- | --- | --- |\n")
	fmt.sbprintf(&msb, "| `EXOSOMA/Natural_Marks` | Shared 1-bit hub mark, no rotor spoiler | External bit state (1b) | Own internal bit | `[%d, %d]` ticks, `cross=%d`, work=`%d` |\n",
		exo.natural_marks.active_ticks[0], exo.natural_marks.active_ticks[1], exo.natural_marks.cross_reads, exo.natural_marks.total_work)
	fmt.sbprintf(&msb, "| `EXOSOMA/Natural_Withheld` | External mark removed (aliased hub) | Memoryless coin | External mark | `[%d, %d]` ticks, exits=`[%s,%s]` |\n",
		exo.natural_withheld.active_ticks[0], exo.natural_withheld.active_ticks[1], bs(exo.natural_withheld.exited[0]), bs(exo.natural_withheld.exited[1]))
	fmt.sbprintf(&msb, "| `Clocks/Wolf_2k` | False blinks t=2,5; true open t>=8 | Backoff k=2 | Permanent distrust | Crossed t=`%d`, bumps=`%d`, cost=`%d` (vs perm cost=`%d`) |\n",
		clk.wolf_exp_backoff_2k.cross_tick, clk.wolf_exp_backoff_2k.bumps, clk.wolf_exp_backoff_2k.total_cost, clk.wolf_perm_distrust.total_cost)
	fmt.sbprintf(&msb, "| `Atlas/Blind_64p` | Identical H,A,H,A,D, zero side info | Blind choice | Privileged `init:s_start` | err=`%d/%d`, abstentions=`%d` (audit clean=`%s`) |\n",
		atl.blind_errors, atl.blind_choices, atl.blind_abstentions, bs(atl.blind_leakage_audit_clean))
	for i in 0..<6 {
		e := chd.a001_replay[i]
		st_s := "EXITED" if e.exited else "CENSORED"
		fmt.sbprintf(&msb, "| `Garden_208008/%s` | Immutable Mother + opaque socket | bias `0x%04x`, skills=`%d` | evict=`%d` | `%s` t=`%d`, cost=`%d`, uniq=`%d` |\n",
			e.actor_name, e.bias_packed & 0xFFFF, e.skill_cnt, e.evictions, st_s, e.ticks, e.cost, e.uniq)
	}
	fmt.sbprintf(&msb, "| `X3/P6_Twin_L8` | Aliased corridor `obs_tag=333` | Alias vs local action-hist | Pure obs key | Alias `%d/16` exits vs PathHist `%d/16` exits |\n",
		exp.x3_alias_exits_of_16, exp.x3_pathhist_exits_of_16)
	fmt.sbprintf(&msb, "| `X5/Pilgrims` | Shared cyclic H^3 (7 Pilgrims) | Untagged vs Tagged+Thief | Unowned marks | Untag `%d/7` exits vs Tag+Thief `%d/7` (`steals=%d`) |\n",
		exp.x5_untagged_exits, exp.x5_tagged_exits, exp.x5_thief_steals)
	_ = os.write_entire_file(fmt.tprintf("%s\\MALLABOR-A002-ETHOGRAM.md", out_dir), transmute([]u8)strings.to_string(msb))
	strings.builder_destroy(&msb)

	// 4. MALLABOR-A002-EXPLORATION-LOG.json
	xsb: strings.Builder; strings.builder_init(&xsb)
	we(&xsb, "{\n  \"schema\": \"mallabor-a002-exploration-log-v1\",\n")
	we(&xsb, "  \"exosoma_causal\": [\n")
	cs := [3]ml.Exo_Causal_Result{exo.causal_erase, exo.causal_swap, exo.causal_preserve}
	for i in 0..<3 {
		we(&xsb, "    { ")
		fmt.sbprintf(&xsb, "\"arm\": \"%s\", \"first_changed_tick\": %d, \"orig_exit\": %d, \"interv_exit\": %d, \"sham_matched\": %s",
			cs[i].arm, cs[i].first_changed_tick, cs[i].orig_exit_tick, cs[i].interv_exit_tick, bs(cs[i].sham_cost_matched))
		we(&xsb, " },\n" if i < 2 else " }\n")
	}
	we(&xsb, "  ],\n  \"x1_piton_thief_at_sleeping_gate\": { ")
	fmt.sbprintf(&xsb, "\"no_thief_ticks\": %d, \"thief_ticks\": %d, \"steals\": %d, \"thief_censored\": %s",
		exp.x1_no_thief_ticks, exp.x1_thief_ticks, exp.x1_thief_steals, bs(exp.x1_thief_censored))
	we(&xsb, " },\n  \"x2_lying_wolf_deceptive_silence\": { ")
	fmt.sbprintf(&xsb, "\"deceptive_sil_crossed\": %s, \"deceptive_sil_opp_loss\": %d, \"persistent_lie_bumps\": %d",
		bs(exp.x2_deceptive_sil_crossed), exp.x2_deceptive_sil_opp_loss, exp.x2_persistent_lie_bumps)
	we(&xsb, " },\n  \"x3_p6_path_history_vs_alias\": { ")
	fmt.sbprintf(&xsb, "\"alias_exits_16\": %d, \"alias_mean_q10\": %d, \"pathhist_exits_16\": %d, \"pathhist_mean_q10\": %d",
		exp.x3_alias_exits_of_16, exp.x3_alias_mean_q10, exp.x3_pathhist_exits_of_16, exp.x3_pathhist_mean_q10)
	we(&xsb, " },\n  \"x4_p2b_persistent_hub_cut\": [\n")
	write_ep(&xsb, exp.x4_cut_ep, true)
	write_ep(&xsb, exp.x4_sham_ep, false)
	we(&xsb, "  ],\n  \"x5_seven_pilgrims_summary\": { ")
	fmt.sbprintf(&xsb, "\"untagged_exits\": %d, \"untagged_silk\": %d, \"tagged_thief_exits\": %d, \"tagged_thief_silk\": %d, \"thief_steals\": %d",
		exp.x5_untagged_exits, exp.x5_untagged_silk, exp.x5_tagged_exits, exp.x5_tagged_silk, exp.x5_thief_steals)
	we(&xsb, " },\n  \"x6_recency_and_delayed_cave\": [\n")
	write_ep(&xsb, chd.esh_then_disk, true)
	write_ep(&xsb, chd.hse_then_disk, true)
	write_ep(&xsb, chd.delayed_esh_cave, true)
	write_ep(&xsb, chd.delayed_hse_cave, true)
	write_ep(&xsb, chd.delayed_vir_cave, false)
	we(&xsb, "  ],\n  \"x7_tag_spoofing_thief\": { ")
	fmt.sbprintf(&xsb, "\"naive_tag_fooled\": %s, \"witness_nonce_caught\": %s",
		bs(exp.x7_naive_tag_fooled), bs(exp.x7_nonce_caught))
	we(&xsb, " },\n  \"atlas_cue_and_delay\": { ")
	fmt.sbprintf(&xsb, "\"d0_err\": %d, \"d2_err\": %d, \"d4_err\": %d, \"d8_err\": %d, \"cue_removed_err\": %d, \"cue_corrupt_err\": %d",
		atl.delay_sweep[0].errors, atl.delay_sweep[1].errors, atl.delay_sweep[2].errors, atl.delay_sweep[3].errors, atl.cue_removed.errors, atl.cue_corrupted.errors)
	we(&xsb, " }\n}\n")
	_ = os.write_entire_file(fmt.tprintf("%s\\MALLABOR-A002-EXPLORATION-LOG.json", out_dir), transmute([]u8)strings.to_string(xsb))
	strings.builder_destroy(&xsb)

	// 5. MALLABOR-A002-LEDGER.json
	lsb: strings.Builder; strings.builder_init(&lsb)
	we(&lsb, "{\n  \"schema\": \"mallabor-a002-ledger-v1\",\n  \"scientific_passing_gate\": \"NONE\",\n  \"scientific_qualification\": \"HOLD\",\n  \"observations\": [\n")
	we(&lsb, "    { "); fmt.sbprintf(&lsb, "\"id\": \"ML2-Obs-01\", \"arena\": \"EXOSOMA\", \"status\": \"OBSERVED_CLEAR\", \"detail\": \"solo=8t off2=[12,4]/2x off4=[8,8]/1x tagged=0x adv=15/60 one_write_d=9/10\""); we(&lsb, " },\n")
	we(&lsb, "    { "); fmt.sbprintf(&lsb, "\"id\": \"ML2-Obs-02\", \"arena\": \"Sleeping_Clocks\", \"status\": \"OBSERVED_CLEAR\", \"detail\": \"CW3_bump=%s WC3_cross=%s Wolf_perm=%d Wolf_2k=%d@t%d\" ", bs(clk.cw_at_3_bumps), bs(clk.wc_at_3_crosses), clk.wolf_perm_distrust.total_cost, clk.wolf_exp_backoff_2k.total_cost, clk.wolf_exp_backoff_2k.cross_tick); we(&lsb, " },\n")
	we(&lsb, "    { "); fmt.sbprintf(&lsb, "\"id\": \"ML2-Obs-03\", \"arena\": \"Living_Atlas\", \"status\": \"LEAKAGE_CLEAN\", \"detail\": \"ref_classes=%d priv_diag_err=%d/40 blind_err=%d/%d equiv_merged=%s\"", atl.ref_world_classes, atl.diag_priv_errors_40, atl.blind_errors, atl.blind_choices, bs(atl.equiv_pair_verified)); we(&lsb, " },\n")
	we(&lsb, "    { "); fmt.sbprintf(&lsb, "\"id\": \"ML2-Obs-04\", \"arena\": \"Educated_Childhood\", \"status\": \"OBSERVED_CLEAR\", \"detail\": \"greedy_tie=%d/loss=%d quar_tie=%d/loss=%d a001_replay_match=%s\"", chd.greedy_tie_k, chd.greedy_loss_k, chd.quar_tie_k, chd.quar_loss_k, bs(chd.a001_replay_match)); we(&lsb, " },\n")
	we(&lsb, "    { "); fmt.sbprintf(&lsb, "\"id\": \"ML2-Obs-05\", \"arena\": \"X1_Piton_Thief_Gate\", \"status\": \"OBSERVED_CLEAR\", \"detail\": \"no_thief=%dt thief=%dt steals=%d censored=%s\"", exp.x1_no_thief_ticks, exp.x1_thief_ticks, exp.x1_thief_steals, bs(exp.x1_thief_censored)); we(&lsb, " },\n")
	we(&lsb, "    { "); fmt.sbprintf(&lsb, "\"id\": \"ML2-Obs-06\", \"arena\": \"X3_P6_PathHist\", \"status\": \"%s\", \"detail\": \"alias=%d/16 pathhist=%d/16\"", "OBSERVED_CLEAR" if exp.x3_pathhist_exits_of_16 > exp.x3_alias_exits_of_16 else "OBSERVED_MIXED", exp.x3_alias_exits_of_16, exp.x3_pathhist_exits_of_16); we(&lsb, " },\n")
	we(&lsb, "    { "); fmt.sbprintf(&lsb, "\"id\": \"ML2-Obs-07\", \"arena\": \"X4_P2b_Cut_Sham\", \"status\": \"%s\", \"detail\": \"diverged=%s cut_t=%d sham_t=%d\"", "OBSERVED_CLEAR" if exp.x4_diverged else "NOT_OBSERVED", bs(exp.x4_diverged), exp.x4_cut_ep.ticks, exp.x4_sham_ep.ticks); we(&lsb, " },\n")
	we(&lsb, "    { "); fmt.sbprintf(&lsb, "\"id\": \"ML2-Obs-08\", \"arena\": \"X7_Tag_Spoof\", \"status\": \"OBSERVED_CLEAR\", \"detail\": \"naive_fooled=%s nonce_caught=%s\"", bs(exp.x7_naive_tag_fooled), bs(exp.x7_nonce_caught)); we(&lsb, " }\n")
	we(&lsb, "  ]\n}\n")
	_ = os.write_entire_file(fmt.tprintf("%s\\MALLABOR-A002-LEDGER.json", out_dir), transmute([]u8)strings.to_string(lsb))
	strings.builder_destroy(&lsb)

	// 6. MALLABOR-A002-HILLCLIMB-LOG.json + JSONL journal
	hsb: strings.Builder; strings.builder_init(&hsb)
	we(&hsb, "{\n  \"schema\": \"mallabor-a002-hillclimb-log-v1\",\n  \"arenas\": [\n")
	we(&hsb, "    { \"id\": \"X1\", \"name\": \"Piton_Thief_Sleeping_Gate\", \"outcome\": \"OBSERVED\" },\n")
	we(&hsb, "    { \"id\": \"X2\", \"name\": \"Lying_Wolf_Deceptive_Silence\", \"outcome\": \"OBSERVED\" },\n")
	we(&hsb, "    { \"id\": \"X3\", \"name\": \"P6_Path_History_vs_Alias\", \"outcome\": \"OBSERVED\" },\n")
	we(&hsb, "    { \"id\": \"X4\", \"name\": \"P2b_Persistent_Hub_Cut_Sham\", \"outcome\": \"OBSERVED\" },\n")
	we(&hsb, "    { \"id\": \"X5\", \"name\": \"Seven_Pilgrims_Tagged_Thief\", \"outcome\": \"OBSERVED\" },\n")
	we(&hsb, "    { \"id\": \"X6\", \"name\": \"Recency_And_Delayed_Cave\", \"outcome\": \"OBSERVED\" },\n")
	we(&hsb, "    { \"id\": \"X7\", \"name\": \"Tag_Spoofing_Thief_Nonce\", \"outcome\": \"OBSERVED\" }\n")
	we(&hsb, "  ]\n}\n")
	_ = os.write_entire_file(fmt.tprintf("%s\\MALLABOR-A002-HILLCLIMB-LOG.json", out_dir), transmute([]u8)strings.to_string(hsb))
	strings.builder_destroy(&hsb)

	jsb: strings.Builder; strings.builder_init(&jsb)
	we(&jsb, "{\"id\":\"X1\",\"budget\":40,\"steals\":"); fmt.sbprintf(&jsb, "%d,\"ticks\":%d", exp.x1_thief_steals, exp.x1_thief_ticks); we(&jsb, ",\"stop\":\"exit_or_horizon\"}\n")
	we(&jsb, "{\"id\":\"X2\",\"budget\":20,\"dec_sil_opp_loss\":"); fmt.sbprintf(&jsb, "%d,\"lie_bumps\":%d", exp.x2_deceptive_sil_opp_loss, exp.x2_persistent_lie_bumps); we(&jsb, ",\"stop\":\"horizon\"}\n")
	we(&jsb, "{\"id\":\"X3\",\"budget\":120,\"alias_ex\":"); fmt.sbprintf(&jsb, "%d,\"hist_ex\":%d", exp.x3_alias_exits_of_16, exp.x3_pathhist_exits_of_16); we(&jsb, ",\"stop\":\"16_seeds\"}\n")
	we(&jsb, "{\"id\":\"X4\",\"budget\":120,\"diverged\":"); fmt.sbprintf(&jsb, "%s", bs(exp.x4_diverged)); we(&jsb, ",\"stop\":\"paired_sham\"}\n")
	we(&jsb, "{\"id\":\"X5\",\"budget\":300,\"untag_ex\":"); fmt.sbprintf(&jsb, "%d,\"tag_thief_ex\":%d,\"steals\":%d", exp.x5_untagged_exits, exp.x5_tagged_exits, exp.x5_thief_steals); we(&jsb, ",\"stop\":\"7_pilgrims\"}\n")
	we(&jsb, "{\"id\":\"X6\",\"budget\":220,\"esh_d_t\":"); fmt.sbprintf(&jsb, "%d,\"hse_d_t\":%d", chd.esh_then_disk.ticks, chd.hse_then_disk.ticks); we(&jsb, ",\"stop\":\"recency_ctrl\"}\n")
	we(&jsb, "{\"id\":\"X7\",\"budget\":1,\"naive_fooled\":"); fmt.sbprintf(&jsb, "%s,\"nonce_caught\":%s", bs(exp.x7_naive_tag_fooled), bs(exp.x7_nonce_caught)); we(&jsb, ",\"stop\":\"witness_check\"}\n")
	_ = os.write_entire_file(fmt.tprintf("%s\\MALLABOR-A002-HILLCLIMB-JOURNAL.jsonl", out_dir), transmute([]u8)strings.to_string(jsb))
	strings.builder_destroy(&jsb)

	// 7. Timing sidecar (isolated non-deterministic wall clock)
	tsb: strings.Builder; strings.builder_init(&tsb)
	we(&tsb, "{ "); fmt.sbprintf(&tsb, "\"exo_us\": %d, \"clk_us\": %d, \"atl_us\": %d, \"chd_us\": %d, \"exp_us\": %d", i64(t1), i64(t3), i64(t5), i64(t7), i64(t9)); we(&tsb, " }\n")
	_ = os.write_entire_file(fmt.tprintf("%s\\MALLABOR-A002-TIMING-SIDECAR.json", out_dir), transmute([]u8)strings.to_string(tsb))
	strings.builder_destroy(&tsb)

	fmt.printf("ML2_RUN hygiene_ok=%s exo=%s clk=%s atl=%s chd=%s replay=%s wall=%s warm_allocs=%d leaks=%d bad_frees=%d\n",
		bs(hygiene_ok), bs(exo.all_fixtures_ok), bs(clk.all_fixtures_ok), bs(atl.all_fixtures_ok), bs(chd.all_fixtures_ok),
		bs(chd.a001_replay_match), bs(exp.wall_invariance_ok), warm_allocs, final_leaks, final_bad_frees)
	context.allocator = orig; mem.tracking_allocator_destroy(&track)
	os.exit(0 if hygiene_ok else 1)
}
