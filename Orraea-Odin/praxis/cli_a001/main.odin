package main

import "core:fmt"
import "core:mem"
import "core:os"
import "core:strings"
import "core:time"
import praxis "../src"

// Standalone CLI for Project PRAXIS a001:
//   praxis_a001_cli.exe --out-dir <dir> --cold-dir <dir>   (writes receipt, bets ledger, timing sidecar)
//   praxis_a001_cli.exe --cold-write <dir>                 (child-process writer)
//   praxis_a001_cli.exe --cold-verify <dir> <expected_hex> (child-process reopen verifier!)
//   praxis_a001_cli.exe --cold-corrupt-verify <dir>        (verifies truncated partial frame fails closed!)

verdict_str :: proc(v: praxis.PR_Bet_Verdict) -> string {
	switch v {
	case .SUPPORTED:     return "SUPPORTED"
	case .BOUNDED_MIXED: return "BOUNDED_MIXED"
	case .FALSIFIED:     return "FALSIFIED"
	}
	return "UNKNOWN"
}

write_json_open  :: proc(b: ^strings.Builder, s: string) { strings.write_string(b, s) }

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
		st := praxis.praxis_build_sample_cold_state()
		wr := praxis.praxis_cold_h_write(args[2], &st)
		if !wr.ok {
			fmt.eprintln("COLD_WRITE_FAIL")
			os.exit(2)
		}
		fmt.printf("OK abi=0x%08x records=%d exec=%d cat=%d scars=%d tombs=%d digest=%s\n",
			wr.envelope_abi, wr.record_count, wr.exec_recovered, wr.cat_recovered,
			wr.scars_recovered, wr.tombstones_recovered, string(wr.state_digest_hex[:]))
		return
	}

	if len(args) >= 4 && args[1] == "--cold-verify" {
		rd, rebuilt := praxis.praxis_cold_h_verify_reopen(args[2])
		if !rd.ok {
			fmt.eprintln("COLD_VERIFY_FAIL")
			os.exit(3)
		}
		got_hex := string(rd.state_digest_hex[:])
		if got_hex != args[3] {
			fmt.eprintf("COLD_DIGEST_MISMATCH expected=%s got=%s\n", args[3], got_hex)
			os.exit(4)
		}
		tomb_live := praxis.tombstone_is_blocked(&rebuilt.tombstones, 0x9999_0001, 225)
		if !tomb_live {
			fmt.eprintln("TOMBSTONE_LOST_AFTER_REOPEN")
			os.exit(5)
		}
		fmt.printf("OK reopen_payload_bytes=%d reopen_payload_sha_checks=%d max_live_handles=%d tombs=%d tomb_live=%v digest=%s\n",
			rd.reopen_payload_bytes, rd.reopen_payload_sha_checks, rd.max_live_handles,
			rd.tombstones_recovered, tomb_live, got_hex)
		return
	}

	if len(args) >= 3 && args[1] == "--cold-corrupt-verify" {
		rd, _ := praxis.praxis_cold_h_verify_reopen(args[2])
		if rd.ok {
			fmt.eprintln("ERROR: corrupt Cold-H unexpectedly succeeded!")
			os.exit(6)
		}
		fmt.println("OK corrupt_frame_rejected=true")
		return
	}

	out_dir  := ""
	cold_dir := "G:\\praxis-target\\cold_h_run"
	for i := 1; i + 1 < len(args); i += 1 {
		if args[i] == "--out-dir"  { out_dir  = args[i+1]; i += 1 }
		if args[i] == "--cold-dir" { cold_dir = args[i+1]; i += 1 }
	}
	if out_dir == "" {
		fmt.eprintln("Usage: praxis_a001_cli --out-dir <dir> --cold-dir <dir>")
		os.exit(1)
	}
	if !os.exists(out_dir) do _ = os.make_directory_all(out_dir)

	// Measure timing strictly into isolated sidecar!
	t0 := time.now()
	can := praxis.run_pr1_g2_canonicalizer()
	t1 := time.now()
	grd := praxis.run_pr1_g3_belnap_guard()
	t2 := time.now()
	shl := praxis.run_pr1_g4_two_shelves()
	t3 := time.now()
	dec := praxis.run_pr1_g5_decide_and_compile()
	t4 := time.now()
	ana := praxis.run_pr1_g6_anamnesis_and_govern()
	t5 := time.now()

	sample := praxis.praxis_build_sample_cold_state()
	wr := praxis.praxis_cold_h_write(cold_dir, &sample)
	if !wr.ok {
		fmt.eprintln("Cold-H write failed")
		os.exit(7)
	}
	rd, rebuilt := praxis.praxis_cold_h_verify_reopen(cold_dir)
	if !rd.ok || string(rd.state_digest_hex[:]) != string(wr.state_digest_hex[:]) || !praxis.tombstone_is_blocked(&rebuilt.tombstones, 0x9999_0001, 225) {
		fmt.eprintln("Cold-H reopen verification failed")
		os.exit(8)
	}
	// Corrupted partial-frame test on a disposable copy inside cold_dir
	cor_dir := fmt.tprintf("%s_corrupt", cold_dir)
	if os.exists(cor_dir) do _ = os.remove_all(cor_dir)
	_ = os.make_directory_all(cor_dir)
	raw_bin, rerr1 := os.read_entire_file(fmt.tprintf("%s\\gen_0000.cold_H.bin", cold_dir), context.allocator)
	raw_man, rerr2 := os.read_entire_file(fmt.tprintf("%s\\MANIFEST.active", cold_dir), context.allocator)
	if rerr1 == nil && rerr2 == nil && len(raw_bin) > 64 {
		// Truncate payload mid-frame to simulate partial crash write!
		_ = os.write_entire_file(fmt.tprintf("%s\\gen_0000.cold_H.bin", cor_dir), raw_bin[:len(raw_bin)-37])
		_ = os.write_entire_file(fmt.tprintf("%s\\MANIFEST.active", cor_dir), raw_man)
		crd, _ := praxis.praxis_cold_h_verify_reopen(cor_dir)
		rd.corrupt_frame_rejected = !crd.ok
	}
	if len(raw_bin) > 0 do delete(raw_bin)
	if len(raw_man) > 0 do delete(raw_man)
	if os.exists(cor_dir) do _ = os.remove_all(cor_dir)

	t6 := time.now()
	cruc := praxis.run_pr1_g7_crucible(can, grd, shl, dec, ana, rd)
	t7 := time.now()

	// Warm alloc check (256 hot cycles)
	warm_st := praxis.praxis_build_sample_cold_state()
	wg := warm_st.exec_shelf[0].guard
	before_allocs := track.total_allocation_count
	before_frees  := track.total_free_count
	sink: u64 = 0
	for cyc in 0..<256 {
		ev := praxis.guard_eval_partial(&wg, 0b011, 0b010)
		b, _, _ := praxis.guard_best_aporia_bit(&wg, 0b011, 0b010)
		bh := praxis.bloom_hash_key(warm_st.exec_shelf[0].key)
		_ = praxis.wakefulness_observe(&warm_st.ring16, &warm_st.sketch, u64(cyc), u32(cyc), (cyc & 1) == 0)
		ok_d0 := praxis.prefix_braking_ok(14, 2, 2, 3, 1, 8, 5)
		tb := praxis.tombstone_is_blocked(&warm_st.tombstones, 0x9999_0001, u32(cyc))
		sink += u64(ev) + u64(b) + (bh & 1) + u64(ok_d0) + u64(tb)
	}
	warm_allocs := track.total_allocation_count - before_allocs
	warm_frees  := track.total_free_count - before_frees

	// Emit deterministic PRAXIS-A001-RECEIPT.json (ZERO timings, literal braces!)
	rb := strings.builder_make()
	defer strings.builder_destroy(&rb)
	write_json_open(&rb, "{\n")
	strings.write_string(&rb, "  \"campaign\": \"ginger-kitsune-odin-lab-v01\",\n")
	strings.write_string(&rb, "  \"run\": \"praxis-a001\",\n")
	strings.write_string(&rb, "  \"attempt\": \"a001\",\n")
	strings.write_string(&rb, "  \"authority\": \"proposed\",\n")
	strings.write_string(&rb, "  \"scientific_qualification\": \"HOLD\",\n")
	strings.write_string(&rb, "  \"architecture\": \"standalone_system_1_5_zero_bright_shutters\",\n")
	fmt.sbprintf(&rb, "  \"core_state_bytes\": %d,\n", cruc.core_state_bytes)
	fmt.sbprintf(&rb, "  \"belnap_guard_bytes\": %d,\n", size_of(praxis.Belnap_Guard_256))
	fmt.sbprintf(&rb, "  \"playbook_bytes\": %d,\n", size_of(praxis.S15_Playbook_128))
	fmt.sbprintf(&rb, "  \"metabolic_sketch_bytes\": %d,\n", size_of(praxis.Metabolic_Sketch))
	fmt.sbprintf(&rb, "  \"warm_allocs_256\": %d,\n", warm_allocs)
	fmt.sbprintf(&rb, "  \"warm_frees_256\": %d,\n", warm_frees)
	fmt.sbprintf(&rb, "  \"warm_sink_checksum\": %d,\n", sink)

	// G2 canonical
	write_json_open(&rb, "  \"pr1_g2_canonical\": {\n")
	fmt.sbprintf(&rb, "    \"pathological_mismatches\": %d,\n", can.pathological_mismatches)
	fmt.sbprintf(&rb, "    \"pathological_max_nodes\": %d,\n", can.pathological_max_nodes)
	fmt.sbprintf(&rb, "    \"random_4000_mismatches\": %d,\n", can.random_4000_mismatches)
	fmt.sbprintf(&rb, "    \"random_max_nodes\": %d,\n", can.random_max_nodes)
	fmt.sbprintf(&rb, "    \"s256_digest_mismatches\": %d,\n", can.s256_digest_mismatches)
	fmt.sbprintf(&rb, "    \"sort_leak\": %d,\n", can.sort_leak)
	fmt.sbprintf(&rb, "    \"coupling_leak\": %d,\n", can.coupling_leak)
	fmt.sbprintf(&rb, "    \"empty_support_lane_ok\": %v\n", can.empty_support_lane_ok)
	write_json_open(&rb, "  },\n")

	// G3 guard
	write_json_open(&rb, "  \"pr1_g3_belnap_guard\": {\n")
	fmt.sbprintf(&rb, "    \"size_64_exact\": %v,\n", grd.size_64_exact)
	fmt.sbprintf(&rb, "    \"parity_valid_popcnt\": %d,\n", grd.parity_valid_popcnt)
	fmt.sbprintf(&rb, "    \"parity_errors\": %d,\n", grd.parity_errors)
	fmt.sbprintf(&rb, "    \"partial_eval_ambiguous\": %v,\n", grd.partial_eval_ambiguous)
	fmt.sbprintf(&rb, "    \"ec2_picked_bit\": %d,\n", grd.ec2_picked_bit)
	fmt.sbprintf(&rb, "    \"ec2_gain\": %d,\n", grd.ec2_gain)
	fmt.sbprintf(&rb, "    \"ec2_total_conf\": %d,\n", grd.ec2_total_conf)
	fmt.sbprintf(&rb, "    \"po_false_admissions\": %d,\n", grd.po_false_admissions)
	fmt.sbprintf(&rb, "    \"po_sibling_poisoned\": %v,\n", grd.po_sibling_poisoned)
	fmt.sbprintf(&rb, "    \"po_recovered_exact\": %v\n", grd.po_recovered_exact)
	write_json_open(&rb, "  },\n")

	// G4 shelves
	write_json_open(&rb, "  \"pr1_g4_two_shelves\": {\n")
	fmt.sbprintf(&rb, "    \"catalyst_online_match_tax\": %d,\n", shl.catalyst_online_match_tax)
	fmt.sbprintf(&rb, "    \"chain_l1_credit\": %d,\n", shl.chain_l1_credit)
	fmt.sbprintf(&rb, "    \"chain_l2_credit\": %d,\n", shl.chain_l2_credit)
	fmt.sbprintf(&rb, "    \"dual_init_l1_credit\": %d,\n", shl.dual_init_l1_credit)
	fmt.sbprintf(&rb, "    \"dual_init_l2_credit\": %d,\n", shl.dual_init_l2_credit)
	fmt.sbprintf(&rb, "    \"dual_evicted_count\": %d,\n", shl.dual_evicted_count)
	fmt.sbprintf(&rb, "    \"dual_survivor_l2_credit\": %d,\n", shl.dual_survivor_l2_credit)
	fmt.sbprintf(&rb, "    \"gestation_protected_new\": %v,\n", shl.gestation_protected_new)
	fmt.sbprintf(&rb, "    \"descendant_kept_runtime_ok\": %v,\n", shl.descendant_kept_runtime_ok)
	fmt.sbprintf(&rb, "    \"fuzz_dags_checked\": %d,\n", shl.fuzz_dags_checked)
	fmt.sbprintf(&rb, "    \"fuzz_conservation_violations\": %d\n", shl.fuzz_conservation_violations)
	write_json_open(&rb, "  },\n")

	// G5 decide/compile
	write_json_open(&rb, "  \"pr1_g5_decide_compile\": {\n")
	fmt.sbprintf(&rb, "    \"d0_safe_prefix_ok\": %v,\n", dec.d0_safe_prefix_ok)
	fmt.sbprintf(&rb, "    \"d0_skew_cliff_blocked\": %v,\n", dec.d0_skew_cliff_blocked)
	fmt.sbprintf(&rb, "    \"d1_chosen_id\": %d,\n", dec.d1_chosen_id)
	fmt.sbprintf(&rb, "    \"d1_blocked_physical\": %d,\n", dec.d1_blocked_physical)
	fmt.sbprintf(&rb, "    \"d1_blocked_temporal\": %d,\n", dec.d1_blocked_temporal)
	fmt.sbprintf(&rb, "    \"d1_temp_lhs\": %d,\n", dec.d1_temp_lhs)
	fmt.sbprintf(&rb, "    \"d1_temp_rhs\": %d,\n", dec.d1_temp_rhs)
	fmt.sbprintf(&rb, "    \"d2_picked_bit\": %d,\n", dec.d2_picked_bit)
	fmt.sbprintf(&rb, "    \"df01_final_match_trace_diff_refused\": %v,\n", dec.df01_final_match_trace_diff)
	fmt.sbprintf(&rb, "    \"df01_full_match_accepted\": %v,\n", dec.df01_full_match_accepted)
	fmt.sbprintf(&rb, "    \"trace_commutation_violations\": %d\n", dec.trace_commutation_violations)
	write_json_open(&rb, "  },\n")

	// G6 anamnesis/govern
	write_json_open(&rb, "  \"pr1_g6_anamnesis_govern\": {\n")
	fmt.sbprintf(&rb, "    \"backdate_clock_rejected\": %v,\n", ana.backdate_clock_rejected)
	fmt.sbprintf(&rb, "    \"phys_auth_from_scar_rejected\": %v,\n", ana.phys_auth_from_scar_rejected)
	fmt.sbprintf(&rb, "    \"stale_physical_resurrections\": %d,\n", ana.stale_physical_resurrections)
	fmt.sbprintf(&rb, "    \"hop1_idem_ok\": %v,\n", ana.hop1_idem_ok)
	fmt.sbprintf(&rb, "    \"hop2_absorb_ok\": %v,\n", ana.hop2_absorb_ok)
	fmt.sbprintf(&rb, "    \"trace_2hop_ok\": %v,\n", ana.trace_2hop_ok)
	fmt.sbprintf(&rb, "    \"anamnesis_r0_chasm_cost\": %d,\n", ana.anamnesis_r0_chasm_cost)
	fmt.sbprintf(&rb, "    \"anamnesis_full_chasm_cost\": %d,\n", ana.anamnesis_full_chasm_cost)
	fmt.sbprintf(&rb, "    \"anamnesis_scar_pull_bill\": %d,\n", ana.anamnesis_scar_pull_bill)
	fmt.sbprintf(&rb, "    \"anamnesis_compile_bill\": %d,\n", ana.anamnesis_compile_bill)
	fmt.sbprintf(&rb, "    \"anamnesis_failed_replay_bill\": %d,\n", ana.anamnesis_failed_replay_bill)
	fmt.sbprintf(&rb, "    \"anamnesis_audit_bill\": %d,\n", ana.anamnesis_audit_bill)
	fmt.sbprintf(&rb, "    \"anamnesis_net_savings_vs_r0\": %d,\n", ana.anamnesis_net_savings_vs_r0)
	fmt.sbprintf(&rb, "    \"winter_backoff_reached\": %d,\n", ana.winter_backoff_reached)
	fmt.sbprintf(&rb, "    \"spring_woke_cleanly\": %v,\n", ana.spring_woke_cleanly)
	fmt.sbprintf(&rb, "    \"spring_backoff_after_wake\": %d,\n", ana.spring_backoff_after_wake)
	fmt.sbprintf(&rb, "    \"tombstone_cooldown_1\": %d,\n", ana.tombstone_cooldown_1)
	fmt.sbprintf(&rb, "    \"tombstone_cooldown_2\": %d,\n", ana.tombstone_cooldown_2)
	fmt.sbprintf(&rb, "    \"tombstone_blocked_recompiles\": %d,\n", ana.tombstone_blocked_recompiles)
	fmt.sbprintf(&rb, "    \"constitutional_blocks\": %d\n", ana.constitutional_blocks)
	write_json_open(&rb, "  },\n")

	// Cold-H summary
	write_json_open(&rb, "  \"cold_h\": {\n")
	fmt.sbprintf(&rb, "    \"ok\": %v,\n", rd.ok)
	fmt.sbprintf(&rb, "    \"envelope_abi\": \"0x%08x\",\n", rd.envelope_abi)
	fmt.sbprintf(&rb, "    \"record_count\": %d,\n", rd.record_count)
	fmt.sbprintf(&rb, "    \"exec_recovered\": %d,\n", rd.exec_recovered)
	fmt.sbprintf(&rb, "    \"cat_recovered\": %d,\n", rd.cat_recovered)
	fmt.sbprintf(&rb, "    \"scars_recovered\": %d,\n", rd.scars_recovered)
	fmt.sbprintf(&rb, "    \"tombstones_recovered\": %d,\n", rd.tombstones_recovered)
	fmt.sbprintf(&rb, "    \"unverified_auth_persisted\": %d,\n", rd.unverified_auth_persisted)
	fmt.sbprintf(&rb, "    \"reopen_payload_bytes\": %d,\n", rd.reopen_payload_bytes)
	fmt.sbprintf(&rb, "    \"reopen_payload_sha_checks\": %d,\n", rd.reopen_payload_sha_checks)
	fmt.sbprintf(&rb, "    \"max_live_handles\": %d,\n", rd.max_live_handles)
	fmt.sbprintf(&rb, "    \"corrupt_frame_rejected\": %v,\n", rd.corrupt_frame_rejected)
	fmt.sbprintf(&rb, "    \"state_digest_sha256\": \"%s\"\n", string(rd.state_digest_hex[:]))
	write_json_open(&rb, "  },\n")

	// G7 Crucible grand totals + per-season breakdown
	write_json_open(&rb, "  \"pr1_g7_crucible\": {\n")
	fmt.sbprintf(&rb, "    \"praxis_full_beats_all\": %v,\n", cruc.praxis_full_beats_all)
	fmt.sbprintf(&rb, "    \"artisan_beats_in_quarry\": %v,\n", cruc.artisan_beats_in_quarry)
	fmt.sbprintf(&rb, "    \"winter_matches_artisan\": %v,\n", cruc.winter_matches_artisan)
	fmt.sbprintf(&rb, "    \"no_ecology_return_penalty\": %d,\n", cruc.no_ecology_return_penalty)
	write_json_open(&rb, "    \"grand_totals\": {\n")
	for r in 0..<7 {
		fmt.sbprintf(&rb, "      \"%s\": ", praxis.RIVAL_NAMES[r])
		write_json_open(&rb, "{")
		fmt.sbprintf(&rb, "\"total_cost\": %d, \"trips\": %d, \"seasons\": ", cruc.grand_total_cost[r], cruc.grand_total_trips[r])
		write_json_open(&rb, "{")
		for s in 0..<5 {
			sc := "," if s < 4 else ""
			fmt.sbprintf(&rb, "\"%s\": %d%s", praxis.SEASON_NAMES[s], cruc.grand_season_cost[r][s], sc)
		}
		write_json_open(&rb, "}")
		write_json_open(&rb, "}")
		if r < 6 do write_json_open(&rb, ",")
		write_json_open(&rb, "\n")
	}
	write_json_open(&rb, "    },\n")
	write_json_open(&rb, "    \"permutations\": [\n")
	for p in 0..<3 {
		pm := &cruc.perms[p]
		pcomma := "," if p < 2 else ""
		write_json_open(&rb, "      {\n")
		fmt.sbprintf(&rb, "        \"perm_index\": %d,\n", pm.perm_index)
		write_json_open(&rb, "        \"order\": [")
		for s in 0..<5 {
			sc := "," if s < 4 else ""
			fmt.sbprintf(&rb, "\"%s\"%s", praxis.SEASON_NAMES[int(pm.order[s])], sc)
		}
		write_json_open(&rb, "],\n")
		write_json_open(&rb, "        \"rivals\": {\n")
		for r in 0..<7 {
			rv := &pm.rivals[r]
			fmt.sbprintf(&rb, "          \"%s\": ", praxis.RIVAL_NAMES[r])
			write_json_open(&rb, "{")
			fmt.sbprintf(&rb, "\"total_cost\": %d, \"trips\": %d, \"tomb_blocks\": %d, \"wakes\": %d, \"seasons\": ",
				rv.total_cost, rv.trips, rv.tomb_blocks, rv.wakes)
			write_json_open(&rb, "{")
			for s in 0..<5 {
				sc := "," if s < 4 else ""
				fmt.sbprintf(&rb, "\"%s\": %d%s", praxis.SEASON_NAMES[s], rv.season_cost[s], sc)
			}
			write_json_open(&rb, "}")
		write_json_open(&rb, "}")
		if r < 6 do write_json_open(&rb, ",")
		write_json_open(&rb, "\n")
		}
		write_json_open(&rb, "        }\n")
		fmt.sbprintf(&rb, "      }%s\n", pcomma)
	}
	write_json_open(&rb, "    ]\n")
	write_json_open(&rb, "  }\n")
	write_json_open(&rb, "}\n")

	if os.write_entire_file(fmt.tprintf("%s\\PRAXIS-A001-RECEIPT.json", out_dir), rb.buf[:]) != nil {
		fmt.eprintln("Failed to write receipt")
		os.exit(10)
	}

	// Emit deterministic PRAXIS-A001-BETS-LEDGER.json
	bb := strings.builder_make()
	defer strings.builder_destroy(&bb)
	write_json_open(&bb, "{\n")
	strings.write_string(&bb, "  \"campaign\": \"ginger-kitsune-odin-lab-v01\",\n")
	strings.write_string(&bb, "  \"run\": \"praxis-a001\",\n")
	strings.write_string(&bb, "  \"authority\": \"proposed\",\n")
	strings.write_string(&bb, "  \"scientific_qualification\": \"HOLD\",\n")
	write_json_open(&bb, "  \"bets\": [\n")
	for i in 0..<8 {
		bt := cruc.bets[i]
		comma := "," if i < 7 else ""
		write_json_open(&bb, "    {\n")
		fmt.sbprintf(&bb, "      \"id\": \"%s\",\n", bt.id)
		fmt.sbprintf(&bb, "      \"name\": \"%s\",\n", bt.name)
		fmt.sbprintf(&bb, "      \"verdict\": \"%s\",\n", verdict_str(bt.verdict))
		fmt.sbprintf(&bb, "      \"claim\": \"%s\",\n", bt.claim)
		fmt.sbprintf(&bb, "      \"evidence\": \"%s\"\n", bt.evidence)
		fmt.sbprintf(&bb, "    }%s\n", comma)
	}
	write_json_open(&bb, "  ]\n")
	write_json_open(&bb, "}\n")

	if os.write_entire_file(fmt.tprintf("%s\\PRAXIS-A001-BETS-LEDGER.json", out_dir), bb.buf[:]) != nil {
		fmt.eprintln("Failed to write bets ledger")
		os.exit(11)
	}

	// Emit isolated PRAXIS-A001-TIMING-SIDECAR.json
	tb := strings.builder_make()
	defer strings.builder_destroy(&tb)
	write_json_open(&tb, "{\n")
	strings.write_string(&tb, "  \"note\": \"Wall-clock timings isolated from deterministic receipt & bets ledger.\",\n")
	fmt.sbprintf(&tb, "  \"pr1_g2_canonical_ns\": %d,\n", i64(time.diff(t0, t1)))
	fmt.sbprintf(&tb, "  \"pr1_g3_guard_ns\": %d,\n", i64(time.diff(t1, t2)))
	fmt.sbprintf(&tb, "  \"pr1_g4_shelves_ns\": %d,\n", i64(time.diff(t2, t3)))
	fmt.sbprintf(&tb, "  \"pr1_g5_decide_compile_ns\": %d,\n", i64(time.diff(t3, t4)))
	fmt.sbprintf(&tb, "  \"pr1_g6_anamnesis_govern_ns\": %d,\n", i64(time.diff(t4, t5)))
	fmt.sbprintf(&tb, "  \"cold_h_write_verify_corrupt_ns\": %d,\n", i64(time.diff(t5, t6)))
	fmt.sbprintf(&tb, "  \"pr1_g7_crucible_3perms_ns\": %d\n", i64(time.diff(t6, t7)))
	write_json_open(&tb, "}\n")

	if os.write_entire_file(fmt.tprintf("%s\\PRAXIS-A001-TIMING-SIDECAR.json", out_dir), tb.buf[:]) != nil {
		fmt.eprintln("Failed to write timing sidecar")
		os.exit(12)
	}

	fmt.printf("PRAXIS_A001_OK core=%d full=%d r0=%d artisan=%d census_inc=%d census_fs=%d hoarder=%d warm_allocs=%d cold_ok=%v corrupt_rej=%v\n",
		cruc.core_state_bytes,
		cruc.grand_total_cost[0], cruc.grand_total_cost[1], cruc.grand_total_cost[2],
		cruc.grand_total_cost[3], cruc.grand_total_cost[4], cruc.grand_total_cost[5],
		warm_allocs, rd.ok, rd.corrupt_frame_rejected)
}
