package main

import "core:fmt"
import "core:mem"
import "core:os"
import "core:strings"
import "core:time"
import ae "../src"

ws :: #force_inline proc(b: ^strings.Builder, s: string) { strings.write_string(b, s) }

verdict_str :: proc(v: ae.AE_Bet_Verdict) -> string {
	switch v {
	case .SUPPORTED:     return "SUPPORTED"
	case .BOUNDED_MIXED: return "BOUNDED_MIXED"
	case .FALSIFIED:     return "FALSIFIED"
	}
	return "UNKNOWN"
}

write_sent_arm :: proc(b: ^strings.Builder, name: string, a: ae.Sentinel_Arm_Score, comma: string) {
	ws(b, "\""); ws(b, name); ws(b, "\": {")
	fmt.sbprintf(b, "\"net\": %d, \"deaths\": %d, \"audits\": %d, \"switches\": %d", a.net, a.cliff_deaths, a.audits, a.switches)
	ws(b, "}"); ws(b, comma)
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
		st := ae.ae_build_sample_core()
		wr := ae.ae_cold_h_write(args[2], &st)
		if !wr.ok { fmt.eprintln("COLD_WRITE_FAIL"); os.exit(2) }
		fmt.printf("OK abi=0x%08x records=%d inc=%d digest=%s\n",
			wr.envelope_abi, wr.record_count, wr.incarnation_written, string(wr.state_digest_hex[:]))
		return
	}
	if len(args) >= 4 && args[1] == "--cold-verify" {
		rd, _ := ae.ae_cold_h_verify(args[2])
		if !rd.ok { fmt.eprintln("COLD_VERIFY_FAIL"); os.exit(3) }
		got := string(rd.state_digest_hex[:])
		if got != args[3] { fmt.eprintf("DIGEST_MISMATCH %s != %s\n", got, args[3]); os.exit(4) }
		if rd.incarnation_reopened != rd.incarnation_written + 1 || !rd.dormant_eye_reactivated || !rd.cold_m5_handle_valid || !rd.gvr_still_pinned || rd.reopen_payload_bytes != 0 || rd.max_live_handles != 0 {
			fmt.eprintln("COLD_INVARIANT_FAIL"); os.exit(5)
		}
		fmt.printf("OK inc=%d->%d dormant=%v cold_m5=%v gvr=%v reopen_payload_bytes=%d reopen_payload_sha_checks=%d max_live_handles=%d digest=%s\n",
			rd.incarnation_written, rd.incarnation_reopened, rd.dormant_eye_reactivated, rd.cold_m5_handle_valid, rd.gvr_still_pinned,
			rd.reopen_payload_bytes, rd.reopen_payload_sha_checks, rd.max_live_handles, got)
		return
	}
	if len(args) >= 3 && args[1] == "--cold-corrupt-verify" {
		rd, _ := ae.ae_cold_h_verify(args[2])
		if rd.ok { fmt.eprintln("ERROR: corrupt Cold-H unexpectedly succeeded!"); os.exit(6) }
		fmt.println("OK corrupt_frame_rejected=true")
		return
	}

	out_dir  := ""
	cold_dir := "G:\\aeon-c1-target\\cold_h_run"
	for i := 1; i + 1 < len(args); i += 1 {
		if args[i] == "--out-dir"  { out_dir  = args[i+1]; i += 1 }
		if args[i] == "--cold-dir" { cold_dir = args[i+1]; i += 1 }
	}
	if out_dir == "" { fmt.eprintln("Usage: aeon_c1_a001_cli --out-dir <dir> --cold-dir <dir>"); os.exit(1) }
	if !os.exists(out_dir) do _ = os.make_directory_all(out_dir)

	t0 := time.now()
	sn := ae.run_ae1_g2_sentinel()
	t1 := time.now()
	cl := ae.run_ae1_g3_clocks()
	t2 := time.now()
	st := ae.run_ae1_g4_g5_stillness()
	t3 := time.now()
	mm := ae.run_ae1_g6_memory()
	t4 := time.now()

	sample := ae.ae_build_sample_core()
	wr := ae.ae_cold_h_write(cold_dir, &sample)
	if !wr.ok { fmt.eprintln("Cold-H write failed"); os.exit(7) }
	rd, _ := ae.ae_cold_h_verify(cold_dir)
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
		crd, _ := ae.ae_cold_h_verify(cor_dir)
		rd.corrupt_frame_rejected = !crd.ok
	}
	if len(raw_bin) > 0 do delete(raw_bin)
	if len(raw_man) > 0 do delete(raw_man)
	if os.exists(cor_dir) do _ = os.remove_all(cor_dir)
	t5 := time.now()

	bets := ae.ae_score_bets(sn, cl, st, mm, rd)

	// Warm alloc check (256 hot cycles)
	test_seq := [12]u8{0, 1, 0, 1, 0, 1, 0, 1, 0, 1, 0, 1}
	ba, bf := track.total_allocation_count, track.total_free_count
	sink: u64 = 0
	for cyc in 0..<256 {
		v := ae.ae_law2_admit_wait(u8(cyc & 3), true, false)
		qp := ae.ae_min_period(test_seq[:], 6)
		qm, pm := ae.ae_min_period_majority(test_seq[:], 6, 1)
		sink += u64(v) + u64(qp) + u64(qm) + u64(pm)
	}
	wa, wf_cnt := track.total_allocation_count - ba, track.total_free_count - bf

	leaks_snap := len(track.allocation_map)
	bad_snap   := len(track.bad_free_array)

	rb := strings.builder_make()
	defer strings.builder_destroy(&rb)
	ws(&rb, "{\n")
	ws(&rb, "  \"campaign\": \"ginger-kitsune-odin-lab-v01\",\n")
	ws(&rb, "  \"run\": \"aeon-c1-a001\",\n")
	ws(&rb, "  \"authority\": \"proposed\",\n")
	ws(&rb, "  \"scientific_qualification\": \"HOLD\",\n")
	ws(&rb, "  \"abi\": {\n")
	fmt.sbprintf(&rb, "    \"eye_card_32_bytes\": %d, \"experiment_program_hdr_64_bytes\": %d, \"aeon_core_state_bytes\": %d,\n",
		size_of(ae.Eye_Card_32), size_of(ae.Experiment_Program_Hdr_64), size_of(ae.Aeon_Core_State))
	ws(&rb, "    \"specialist_bright_eye_imports\": 0, \"float_ops_on_logic\": 0\n")
	ws(&rb, "  },\n")

	ws(&rb, "  \"ae1_g2_sentinel\": {\n")
	fmt.sbprintf(&rb, "    \"lucky_unguarded_deaths\": %d, \"lucky_unguarded_net\": %d, \"lucky_touchgated_deaths\": %d, \"lucky_touchgated_net\": %d,\n",
		sn.lucky_unguarded_deaths, sn.lucky_unguarded_net, sn.lucky_touchgated_deaths, sn.lucky_touchgated_net)
	fmt.sbprintf(&rb, "    \"breakeven_3_8_verified\": %v,\n", sn.breakeven_3_8_verified)
	reg_names := [5]string{"1_Stationary_50", "2_OneSided_Coward80", "3_Full_Coward100", "4_Genuine_Hazard80", "5_Delayed_Coward"}
	ws(&rb, "    \"regimes\": {\n")
	for ri in 0..<5 {
		ws(&rb, "      \""); ws(&rb, reg_names[ri]); ws(&rb, "\": {")
		write_sent_arm(&rb, "Always_Dark", sn.regimes[ri].always_dark, ", ")
		write_sent_arm(&rb, "Online_NoAudit", sn.regimes[ri].online_no_audit, ", ")
		write_sent_arm(&rb, "Sentinel_Stop4", sn.regimes[ri].sentinel_stop4, ", ")
		write_sent_arm(&rb, "Sentinel_VFuture", sn.regimes[ri].sentinel_vfuture, "")
		ws(&rb, "}"); ws(&rb, "," if ri < 4 else ""); ws(&rb, "\n")
	}
	ws(&rb, "    },\n")
	ws(&rb, "    \"grand\": {")
	write_sent_arm(&rb, "Always_Dark", sn.grand_dark, ", ")
	write_sent_arm(&rb, "Online_NoAudit", sn.grand_no_audit, ", ")
	write_sent_arm(&rb, "Sentinel_Stop4", sn.grand_stop4, ", ")
	write_sent_arm(&rb, "Sentinel_VFuture", sn.grand_vfuture, "")
	ws(&rb, "}\n  },\n")

	ws(&rb, "  \"ae1_g3_clocks\": {\n")
	fmt.sbprintf(&rb, "    \"total_configs\": %d, \"stride1_errors\": %d, \"stride2_errors\": %d, \"stride6_errors\": %d,\n",
		cl.total_configs, cl.stride1_errors, cl.stride2_errors, cl.stride6_errors)
	fmt.sbprintf(&rb, "    \"gcd2_count\": %d, \"gcd6_count\": %d, \"fixed_lcm23_fails\": %d, \"witness_160_fails\": %v,\n",
		cl.gcd2_count, cl.gcd6_count, cl.fixed_lcm23_fails, cl.witness_160_fails)
	fmt.sbprintf(&rb, "    \"interleave_s2_errors\": %d, \"interleave_s6_errors\": %d,\n",
		cl.interleave_s2_errors, cl.interleave_s6_errors)
	ws(&rb, "    \"fine_wilf\": {"); fmt.sbprintf(&rb, "\"58\": %d, \"59\": %d, \"60\": %d, \"61\": %d, \"62\": %d",
		cl.fw_err_58, cl.fw_err_59, cl.fw_err_60, cl.fw_err_61, cl.fw_err_62); ws(&rb, "},\n")
	fmt.sbprintf(&rb, "    \"noise1_exact_fails\": %d, \"noise1_majority_fails\": %d, \"hillclimb_noise2_majority_fails\": %d\n",
		cl.noise1_exact_fails, cl.noise1_majority_fails, cl.noise2_majority_fails)
	ws(&rb, "  },\n")

	ws(&rb, "  \"ae1_g4_g5_stillness_useless\": {\n")
	fmt.sbprintf(&rb, "    \"uncontained_refused\": %v, \"uncontained_window_misses\": %d, \"uncontained_fragile_breaks\": %d,\n",
		st.uncontained_verdict == .Refuse_Uncertified_Instrument, st.uncontained_window_misses, st.uncontained_fragile_breaks)
	fmt.sbprintf(&rb, "    \"contained_sandbox_probes\": %d, \"contained_live_damage\": %d, \"paired_stillness_splits\": %v,\n",
		st.contained_sandbox_probes, st.contained_live_damage, st.paired_stillness_splits)
	fmt.sbprintf(&rb, "    \"idtc_env0_x8\": %d, \"idtc_env1_x8\": %d, \"idtc_env2_x8\": %d, \"idtc_total_x8\": %d, \"idtc_dark_x8\": %d,\n",
		st.idtc_env0_net_x8, st.idtc_env1_net_x8, st.idtc_env2_net_x8, st.idtc_total_net_x8, st.idtc_dark_net_x8)
	fmt.sbprintf(&rb, "    \"idtc_cliff_deaths\": %d, \"idtc_window_misses\": %d, \"idtc_fragile_breaks\": %d, \"idtc_wait_ticks_billed\": %d, \"idtc_mod3_locks_verified\": %d,\n",
		st.idtc_cliff_deaths, st.idtc_window_misses, st.idtc_fragile_breaks, st.idtc_wait_ticks_billed, st.idtc_mod3_locks_verified)
	fmt.sbprintf(&rb, "    \"pi_star\": [\"%d/%d\", \"%d/%d\", \"%d/%d\", \"%d/%d\"],\n",
		st.pi_star_h24_num, st.pi_star_h24_den, st.pi_star_h64_num, st.pi_star_h64_den,
		st.pi_star_h160_num, st.pi_star_h160_den, st.pi_star_h640_num, st.pi_star_h640_den)
	fmt.sbprintf(&rb, "    \"shock_x8\": [%d, %d, %d, %d]\n",
		st.shock_dark_x8, st.shock_never_dismiss_x8, st.shock_dismiss_forget_x8, st.shock_metabolic_dormant_x8)
	ws(&rb, "  },\n")

	ws(&rb, "  \"ae1_g6_library_of_one_bit\": {\n")
	ws(&rb, "    \"exp1_stationary_nets\": [")
	for i in 0..<5 { fmt.sbprintf(&rb, "%d%s", mm.exp1[0][i].net, ", " if i < 4 else "") }; ws(&rb, "],\n")
	ws(&rb, "    \"exp1_drifting_nets\": [")
	for i in 0..<5 { fmt.sbprintf(&rb, "%d%s", mm.exp1[1][i].net, ", " if i < 4 else "") }; ws(&rb, "],\n")
	fmt.sbprintf(&rb, "    \"exp1_dropgvr_viols\": [%d, %d], \"exp1_slotaware_viols\": [%d, %d],\n",
		mm.exp1[0][1].safety_viols, mm.exp1[1][1].safety_viols, mm.exp1[0][4].safety_viols, mm.exp1[1][4].safety_viols)
	fmt.sbprintf(&rb, "    \"exp2_trials\": %d, \"exp2_batch_match_lost\": %d, \"exp2_actonly_key_lost\": %d,\n",
		mm.exp2_trials, mm.exp2[1].match_lost, mm.exp2[2].keystone_lost)
	fmt.sbprintf(&rb, "    \"exp2_full_seq_replays\": %d, \"exp2_depcone_val_sum\": %d, \"exp2_depcone_replays\": %d,\n",
		mm.exp2[3].total_replays, mm.exp2[4].total_val, mm.exp2[4].total_replays)
	fmt.sbprintf(&rb, "    \"exp2_depcone_losses\": [%d, %d, %d], \"exp2_density_raw\": %d, \"exp2_density_cross\": %d, \"exp2_nonoracle_delta\": %d,\n",
		mm.exp2[4].match_lost, mm.exp2[4].comp_lost, mm.exp2[4].keystone_lost, mm.exp2_density_raw_val, mm.exp2_density_cross_val, mm.exp2_nonoracle_delta)
	e3n := [4]string{"A_Stat8", "B_Drift8", "C_Mixed44", "D_PinBetrayalR3"}
	ws(&rb, "    \"exp3\": {\n")
	for e in 0..<4 {
		ws(&rb, "      \""); ws(&rb, e3n[e]); ws(&rb, "\": [")
		for p in 0..<4 { fmt.sbprintf(&rb, "%d%s", mm.exp3[e][p].net, ", " if p < 3 else "") }
		ws(&rb, "],\n")
	}
	ws(&rb, "      \"grand\": [")
	for p in 0..<4 { fmt.sbprintf(&rb, "%d%s", mm.exp3_grand[p].net, ", " if p < 3 else "") }
	ws(&rb, "],\n      \"cold_m5_page_loads\": ")
	fmt.sbprintf(&rb, "%d\n", mm.exp3_grand[3].page_loads)
	ws(&rb, "    },\n    \"exp4\": {")
	fmt.sbprintf(&rb, "\"eps\": %d, \"recon_hamm\": %d, \"recon_deaths\": %d, \"recon_net\": %d, \"consq_hamm\": %d, \"consq_deaths\": %d, \"consq_net\": %d",
		mm.exp4_total_eps, mm.exp4_recon_hamm, mm.exp4_recon_deaths, mm.exp4_recon_net, mm.exp4_consq_hamm, mm.exp4_consq_deaths, mm.exp4_consq_net)
	ws(&rb, "}\n  },\n")

	ws(&rb, "  \"ae1_g7_cold_h\": {\n")
	fmt.sbprintf(&rb, "    \"ok\": %v, \"envelope_abi\": \"0x%08x\", \"record_count\": %d,\n", rd.ok, rd.envelope_abi, rd.record_count)
	fmt.sbprintf(&rb, "    \"incarnation_written\": %d, \"incarnation_reopened\": %d,\n", rd.incarnation_written, rd.incarnation_reopened)
	fmt.sbprintf(&rb, "    \"dormant_eye_reactivated\": %v, \"cold_m5_handle_valid\": %v, \"gvr_still_pinned\": %v,\n",
		rd.dormant_eye_reactivated, rd.cold_m5_handle_valid, rd.gvr_still_pinned)
	fmt.sbprintf(&rb, "    \"reopen_payload_bytes\": %d, \"reopen_payload_sha_checks\": %d, \"max_live_handles\": %d,\n",
		rd.reopen_payload_bytes, rd.reopen_payload_sha_checks, rd.max_live_handles)
	fmt.sbprintf(&rb, "    \"state_digest_hex\": \"%s\", \"corrupt_frame_rejected\": %v\n",
		string(rd.state_digest_hex[:]), rd.corrupt_frame_rejected)
	ws(&rb, "  },\n")
	ws(&rb, "  \"ae1_g8_warm_hygiene\": {\n")
	fmt.sbprintf(&rb, "    \"warm_cycles\": 256, \"warm_allocs\": %d, \"warm_frees\": %d, \"leaks\": %d, \"bad_frees\": %d, \"sink\": %d\n",
		wa, wf_cnt, leaks_snap, bad_snap, sink)
	ws(&rb, "  }\n}\n")

	if os.write_entire_file(fmt.tprintf("%s\\AEON-C1-A001-RECEIPT.json", out_dir), rb.buf[:]) != nil {
		fmt.eprintln("write receipt failed"); os.exit(10)
	}

	bb := strings.builder_make()
	defer strings.builder_destroy(&bb)
	ws(&bb, "{\n  \"campaign\": \"ginger-kitsune-odin-lab-v01\",\n  \"run\": \"aeon-c1-a001\",\n  \"bets\": [\n")
	for b, i in bets {
		comma := "," if i + 1 < len(bets) else ""
		ws(&bb, "    {"); fmt.sbprintf(&bb, "\"id\": \"%s\", \"name\": \"%s\", \"verdict\": \"%s\", \"claim\": \"%s\", \"evidence\": \"%s\"",
			b.id, b.name, verdict_str(b.verdict), b.claim, b.evidence); ws(&bb, "}"); ws(&bb, comma); ws(&bb, "\n")
	}
	ws(&bb, "  ]\n}\n")
	if os.write_entire_file(fmt.tprintf("%s\\AEON-C1-A001-BETS-LEDGER.json", out_dir), bb.buf[:]) != nil {
		fmt.eprintln("write bets failed"); os.exit(11)
	}

	tb := strings.builder_make()
	defer strings.builder_destroy(&tb)
	us_g2 := i64(time.diff(t0, t1)) / 1000
	us_g3 := i64(time.diff(t1, t2)) / 1000
	us_g4 := i64(time.diff(t2, t3)) / 1000
	us_g6 := i64(time.diff(t3, t4)) / 1000
	us_g7 := i64(time.diff(t4, t5)) / 1000
	ws(&tb, "{\n")
	fmt.sbprintf(&tb, "  \"ae1_g2_sentinel_us\": %d,\n", us_g2)
	fmt.sbprintf(&tb, "  \"ae1_g3_clocks_us\": %d,\n", us_g3)
	fmt.sbprintf(&tb, "  \"ae1_g4_g5_stillness_us\": %d,\n", us_g4)
	fmt.sbprintf(&tb, "  \"ae1_g6_memory_us\": %d,\n", us_g6)
	fmt.sbprintf(&tb, "  \"ae1_g7_cold_h_us\": %d,\n", us_g7)
	fmt.sbprintf(&tb, "  \"total_us\": %d\n", us_g2 + us_g3 + us_g4 + us_g6 + us_g7)
	ws(&tb, "}\n")
	if os.write_entire_file(fmt.tprintf("%s\\AEON-C1-A001-TIMING-SIDECAR.json", out_dir), tb.buf[:]) != nil {
		fmt.eprintln("write timing failed"); os.exit(12)
	}
	fmt.printf("AEON-C1 a001 OK total_us=%d warm_allocs=%d\n", us_g2 + us_g3 + us_g4 + us_g6 + us_g7, wa)
}
