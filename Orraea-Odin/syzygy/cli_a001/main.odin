package main

import "core:fmt"
import "core:mem"
import "core:os"
import "core:strings"
import "core:time"
import syz "../src"

ws :: #force_inline proc(b: ^strings.Builder, s: string) { strings.write_string(b, s) }

verdict_str :: proc(v: syz.SYZ_Bet_Verdict) -> string {
	switch v {
	case .SUPPORTED:     return "SUPPORTED"
	case .BOUNDED_MIXED: return "BOUNDED_MIXED"
	case .FALSIFIED:     return "FALSIFIED"
	}
	return "UNKNOWN"
}

halt_str :: proc(h: syz.Halt_Reason) -> string {
	switch h {
	case .Settled:                  return "SETTLED"
	case .Ring_Cycle:               return "RING_CYCLE"
	case .Thought_Stall_No_Progress: return "THOUGHT_STALL_NO_PROGRESS"
	case .Budget_Exhausted:         return "BUDGET_EXHAUSTED"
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
		img := syz.syz_build_export_image()
		wr := syz.syz_cold_h_write(args[2], &img)
		if !wr.ok { fmt.eprintln("COLD_WRITE_FAIL"); os.exit(2) }
		fmt.printf("OK abi=0x%08x records=%d pe_zeroed=%v digest=%s\n",
			wr.envelope_abi, wr.record_count, wr.pe_zeroed, string(wr.state_digest_hex[:]))
		return
	}
	if len(args) >= 4 && args[1] == "--cold-extract-verify" {
		rd := syz.syz_cold_h_extract_verify(args[2])
		if !rd.ok { fmt.eprintln("COLD_EXTRACT_FAIL"); os.exit(3) }
		got_hex := string(rd.state_digest_hex[:])
		if got_hex != args[3] { fmt.eprintf("DIGEST_MISMATCH %s != %s\n", got_hex, args[3]); os.exit(4) }
		lr := rd.lacey
		fmt.printf("OK pe_zeroed=%v reopen_payload_bytes=%d reopen_payload_sha_checks=%d max_live_handles=%d i2_ret=%d/%d i2_fut=%d/%d i1_fut=%d/%d i0_ret=%d/%d digest=%s\n",
			rd.pe_zeroed, rd.reopen_payload_bytes, rd.reopen_payload_sha_checks, rd.max_live_handles,
			lr.i2_ret_num, lr.i2_ret_den, lr.i2_fut_num, lr.i2_fut_den,
			lr.i1_fut_num, lr.i1_fut_den, lr.i0_ret_num, lr.i0_ret_den, got_hex)
		return
	}
	if len(args) >= 3 && args[1] == "--cold-corrupt-verify" {
		rd := syz.syz_cold_h_extract_verify(args[2])
		if rd.ok { fmt.eprintln("ERROR: corrupt Cold-H unexpectedly succeeded!"); os.exit(6) }
		fmt.println("OK corrupt_frame_rejected=true")
		return
	}

	out_dir  := ""
	cold_dir := "G:\\syzygy-target\\cold_h_run"
	for i := 1; i + 1 < len(args); i += 1 {
		if args[i] == "--out-dir"  { out_dir  = args[i+1]; i += 1 }
		if args[i] == "--cold-dir" { cold_dir = args[i+1]; i += 1 }
	}
	if out_dir == "" { fmt.eprintln("Usage: syzygy_a001_cli --out-dir <dir> --cold-dir <dir>"); os.exit(1) }
	if !os.exists(out_dir) do _ = os.make_directory_all(out_dir)

	t0 := time.now()
	sg := syz.run_syz1_g2_sync()
	t1 := time.now()
	dt := syz.run_syz1_g3_dctm()
	t2 := time.now()
	eb := syz.run_syz1_g5_echo_basin()
	t3 := time.now()
	fc := syz.run_syz1_g6_factorial()
	t4 := time.now()

	img := syz.syz_build_export_image()
	wr := syz.syz_cold_h_write(cold_dir, &img)
	if !wr.ok { fmt.eprintln("Cold-H write failed"); os.exit(7) }
	rd := syz.syz_cold_h_extract_verify(cold_dir)
	if !rd.ok || string(rd.state_digest_hex[:]) != string(wr.state_digest_hex[:]) {
		fmt.eprintln("Cold-H extract failed"); os.exit(8)
	}
	cor_dir := fmt.tprintf("%s_corrupt", cold_dir)
	if os.exists(cor_dir) do _ = os.remove_all(cor_dir)
	_ = os.make_directory_all(cor_dir)
	raw_bin, rerr1 := os.read_entire_file(fmt.tprintf("%s\\gen_0000.cold_H.bin", cold_dir), context.allocator)
	raw_man, rerr2 := os.read_entire_file(fmt.tprintf("%s\\MANIFEST.active", cold_dir), context.allocator)
	if rerr1 == nil && rerr2 == nil && len(raw_bin) > 64 {
		_ = os.write_entire_file(fmt.tprintf("%s\\gen_0000.cold_H.bin", cor_dir), raw_bin[:len(raw_bin) - 37])
		_ = os.write_entire_file(fmt.tprintf("%s\\MANIFEST.active", cor_dir), raw_man)
		crd := syz.syz_cold_h_extract_verify(cor_dir)
		rd.corrupt_frame_rejected = !crd.ok
	}
	if len(raw_bin) > 0 do delete(raw_bin)
	if len(raw_man) > 0 do delete(raw_man)
	if os.exists(cor_dir) do _ = os.remove_all(cor_dir)
	t5 := time.now()

	bets := syz.syz_score_bets(sg, dt, eb, fc, rd)

	// Warm alloc check (256 hot cycles)
	clk := syz.Four_Clocks_64{e_event = 1, last_sync_e = 0}
	ring: [8]u64
	ba, bf := track.total_allocation_count, track.total_free_count
	sink: u64 = 0
	for cyc in 0..<256 {
		sc := syz.sync_counts_lag(0xAAAA_BBBB_CCCC_DDDD, 0x5555_4444_3333_2222, ~u64(0), 0x1234_5678_9ABC_DEF0, 0xEDCB_A987_6543_210F, ~u64(0), 18)
		tk, rs := syz.run_thought_loop(.Solver_4_Tick, 6, true, &ring)
		clk.e_event = u64(cyc + 2)
		fw := syz.sync_admit_pe_write(.Sigma_E_Event, &clk, 18, 1)
		sink += sc.m_overlap + u64(tk) + u64(rs) + u64(fw)
	}
	wa, wf := track.total_allocation_count - ba, track.total_free_count - bf

	rb := strings.builder_make()
	defer strings.builder_destroy(&rb)
	ws(&rb, "{\n")
	ws(&rb, "  \"campaign\": \"ginger-kitsune-odin-lab-v01\",\n")
	ws(&rb, "  \"run\": \"syzygy-a001\",\n")
	ws(&rb, "  \"attempt\": \"a001\",\n")
	ws(&rb, "  \"authority\": \"proposed\",\n")
	ws(&rb, "  \"scientific_qualification\": \"HOLD\",\n")
	fmt.sbprintf(&rb, "  \"core_state_bytes\": %d,\n", size_of(syz.Syzygy_Core_State))
	fmt.sbprintf(&rb, "  \"plastic_edge_32_bytes\": %d,\n", size_of(syz.Plastic_Edge_32))
	fmt.sbprintf(&rb, "  \"plastic_edge_32_align\": %d,\n", align_of(syz.Plastic_Edge_32))
	fmt.sbprintf(&rb, "  \"warm_allocs_256\": %d,\n", wa)
	fmt.sbprintf(&rb, "  \"warm_frees_256\": %d,\n", wf)
	fmt.sbprintf(&rb, "  \"warm_sink_checksum\": %d,\n", sink)

	ws(&rb, "  \"syz1_g2_sync\": {\n")
	fmt.sbprintf(&rb, "    \"d18_e_signed\": %d, \"d18_m_overlap\": %d,\n", sg.d18_e_signed, sg.d18_m_overlap)
	fmt.sbprintf(&rb, "    \"unfloored_picked_d\": %d, \"floored_picked_d\": %d,\n", sg.unfloored_picked_d, sg.floored_picked_d)
	fmt.sbprintf(&rb, "    \"belnap_m_after_mask\": %d, \"belnap_n_contested\": %d,\n", sg.belnap_m_after_mask, sg.belnap_n_contested)
	fmt.sbprintf(&rb, "    \"echo_witness_count\": %d, \"echo_pe_writes\": %d,\n", sg.echo_witness_count, sg.echo_pe_writes)
	fmt.sbprintf(&rb, "    \"lag0_e_signed\": %d, \"lag0_wire_blocked\": %v, \"sigma_t_write_refused\": %v\n", sg.lag0_e_signed, sg.lag0_wire_blocked, sg.sigma_t_write_refused)
	ws(&rb, "  },\n")

	ws(&rb, "  \"syz1_g3_halting\": {\n")
	halt_row :: proc(b: ^strings.Builder, key: string, ticks: int, reason: syz.Halt_Reason, trailing: string) {
		fmt.sbprintf(b, "    \"%s\": ", key)
		ws(b, "{")
		fmt.sbprintf(b, "\"ticks\": %d, \"reason\": \"%s\"", ticks, halt_str(reason))
		ws(b, "}")
		ws(b, trailing)
		ws(b, "\n")
	}
	halt_row(&rb, "period2_prog",    dt.p2_prog_ticks,      dt.p2_prog_reason,      ",")
	halt_row(&rb, "period11_ring",   dt.p11_ring_ticks,     dt.p11_ring_reason,     ",")
	halt_row(&rb, "period11_prog",   dt.p11_prog_ticks,     dt.p11_prog_reason,     ",")
	halt_row(&rb, "counter_ring",    dt.ctr_ring_ticks,     dt.ctr_ring_reason,     ",")
	halt_row(&rb, "counter_prog",    dt.ctr_prog_ticks,     dt.ctr_prog_reason,     ",")
	halt_row(&rb, "solver_4tick",    dt.solver_prog_ticks,  dt.solver_prog_reason,  ",")
	halt_row(&rb, "solver_1plateau", dt.plateau_prog_ticks, dt.plateau_prog_reason, "")
	ws(&rb, "  },\n")

	ws(&rb, "  \"syz1_g5_echo_basin\": {\n")
	fmt.sbprintf(&rb, "    \"naive_net\": %d, \"anchored_net\": %d, \"exited_at_ep\": %d\n", eb.naive_net, eb.anchored_net, eb.exited_at_ep)
	ws(&rb, "  },\n")

	ws(&rb, "  \"syz1_g6_factorial\": {\n")
	fmt.sbprintf(&rb, "    \"ambig_locks_blocked\": %d,\n", fc.ambig_locks_blocked)
	fmt.sbprintf(&rb, "    \"overlay_contention_ok\": %v,\n", fc.overlay_contention_ok)
	ws(&rb, "    \"arms\": {\n")
	for r in 0..<16 {
		st := fc.stats[r]
		fmt.sbprintf(&rb, "      \"%s\": ", syz.RIVAL_NAMES[r])
		ws(&rb, "{")
		fmt.sbprintf(&rb, "\"secA_p2\": %d, \"secA_p2_den\": %d, \"secB_p1\": %d, \"secB_p1_den\": %d, \"secB_p2\": %d, \"secB_p2_den\": %d, \"joint4\": %d, \"total_ep\": %d",
			st.secA_p2, st.total_ep / 2, st.secB_p1, 3 * (st.total_ep / 2), st.secB_p2, 3 * (st.total_ep / 2), st.joint4, st.total_ep)
		ws(&rb, "}")
		if r < 15 do ws(&rb, ",")
		ws(&rb, "\n")
	}
	ws(&rb, "    }\n")
	ws(&rb, "  },\n")

	lr := rd.lacey
	ws(&rb, "  \"cold_h_lacey\": {\n")
	fmt.sbprintf(&rb, "    \"ok\": %v, \"envelope_abi\": \"0x%08x\", \"pe_zeroed\": %v, \"has_rule_gen\": %v,\n", rd.ok, rd.envelope_abi, rd.pe_zeroed, rd.has_rule_gen)
	fmt.sbprintf(&rb, "    \"reopen_payload_bytes\": %d, \"reopen_payload_sha_checks\": %d, \"max_live_handles\": %d,\n", rd.reopen_payload_bytes, rd.reopen_payload_sha_checks, rd.max_live_handles)
	fmt.sbprintf(&rb, "    \"corrupt_frame_rejected\": %v, \"state_digest_sha256\": \"%s\",\n", rd.corrupt_frame_rejected, string(rd.state_digest_hex[:]))
	fmt.sbprintf(&rb, "    \"i0_ret_num\": %d, \"i0_ret_den\": %d, \"i0_fut_num\": %d, \"i0_fut_den\": %d,\n", lr.i0_ret_num, lr.i0_ret_den, lr.i0_fut_num, lr.i0_fut_den)
	fmt.sbprintf(&rb, "    \"i1_ret_num\": %d, \"i1_ret_den\": %d, \"i1_fut_num\": %d, \"i1_fut_den\": %d,\n", lr.i1_ret_num, lr.i1_ret_den, lr.i1_fut_num, lr.i1_fut_den)
	fmt.sbprintf(&rb, "    \"i2_ret_num\": %d, \"i2_ret_den\": %d, \"i2_fut_num\": %d, \"i2_fut_den\": %d\n", lr.i2_ret_num, lr.i2_ret_den, lr.i2_fut_num, lr.i2_fut_den)
	ws(&rb, "  }\n")
	ws(&rb, "}\n")
	if os.write_entire_file(fmt.tprintf("%s\\SYZYGY-A001-RECEIPT.json", out_dir), rb.buf[:]) != nil { fmt.eprintln("write receipt fail"); os.exit(10) }

	bb := strings.builder_make()
	defer strings.builder_destroy(&bb)
	ws(&bb, "{\n")
	ws(&bb, "  \"campaign\": \"ginger-kitsune-odin-lab-v01\",\n")
	ws(&bb, "  \"run\": \"syzygy-a001\",\n")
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
	if os.write_entire_file(fmt.tprintf("%s\\SYZYGY-A001-BETS-LEDGER.json", out_dir), bb.buf[:]) != nil { fmt.eprintln("write bets fail"); os.exit(11) }

	tb := strings.builder_make()
	defer strings.builder_destroy(&tb)
	ws(&tb, "{\n")
	ws(&tb, "  \"note\": \"Wall-clock timings isolated from deterministic receipt & bets ledger.\",\n")
	fmt.sbprintf(&tb, "  \"syz1_g2_sync_ns\": %d,\n", i64(time.diff(t0, t1)))
	fmt.sbprintf(&tb, "  \"syz1_g3_halting_ns\": %d,\n", i64(time.diff(t1, t2)))
	fmt.sbprintf(&tb, "  \"syz1_g5_echo_ns\": %d,\n", i64(time.diff(t2, t3)))
	fmt.sbprintf(&tb, "  \"syz1_g6_factorial_ns\": %d,\n", i64(time.diff(t3, t4)))
	fmt.sbprintf(&tb, "  \"cold_h_write_extract_corrupt_ns\": %d\n", i64(time.diff(t4, t5)))
	ws(&tb, "}\n")
	if os.write_entire_file(fmt.tprintf("%s\\SYZYGY-A001-TIMING-SIDECAR.json", out_dir), tb.buf[:]) != nil { fmt.eprintln("write timing fail"); os.exit(12) }

	uvs := fc.stats[int(syz.Rival_Id.SYZYGY_UniqueVS_10)]
	fm  := fc.stats[int(syz.Rival_Id.SYZYGY_FirstMatch_10)]
	fmt.printf("SYZ_A001_OK core=%d ambig_blk=%d uvs_j4=%d/%d fm_j4=%d/%d i2_ret=%d/%d i2_fut=%d/%d i1_fut=%d/%d warm_allocs=%d cold_ok=%v corrupt_rej=%v\n",
		size_of(syz.Syzygy_Core_State), fc.ambig_locks_blocked,
		uvs.joint4, uvs.total_ep, fm.joint4, fm.total_ep,
		lr.i2_ret_num, lr.i2_ret_den, lr.i2_fut_num, lr.i2_fut_den, lr.i1_fut_num, lr.i1_fut_den,
		wa, rd.ok, rd.corrupt_frame_rejected)
}
