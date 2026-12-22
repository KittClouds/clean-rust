package main

import "core:fmt"
import "core:mem"
import "core:os"
import "core:strings"
import "core:time"
import af2 "../src"

ws :: #force_inline proc(b: ^strings.Builder, s: string) { strings.write_string(b, s) }

vstr :: proc(v: af2.AF2_Bet_Verdict) -> string {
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
		st := af2.af2_build_export_state()
		wr := af2.af2_cold_write(args[2], &st)
		if !wr.ok { fmt.eprintln("COLD_WRITE_FAIL"); os.exit(2) }
		fmt.printf("OK abi=0x%08x records=%d inc=%d digest=%s\n", wr.envelope_abi, wr.record_count, wr.incarnation_written, string(wr.state_digest_hex[:]))
		return
	}
	if len(args) >= 4 && args[1] == "--cold-verify" {
		sa: af2.Search_Arena; af2.search_arena_init(&sa)
		rd, _ := af2.af2_cold_verify(&sa, args[2])
		af2.search_arena_destroy(&sa)
		if !rd.ok || string(rd.state_digest_hex[:]) != args[3] || rd.incarnation_reopened != rd.incarnation_written + 1 || rd.reopen_payload_bytes != 0 || rd.max_live_handles != 0 || rd.reloaded_val_errors != 0 || !rd.unseen_family_solved || rd.unseen_family_errs != 0 {
			fmt.eprintln("COLD_VERIFY_FAIL"); os.exit(3)
		}
		fmt.printf("OK inc=%d->%d val_traces=%d val_errs=%d unseen_ok=%v unseen_errs=%d reopen_bytes=%d max_handles=%d digest=%s\n",
			rd.incarnation_written, rd.incarnation_reopened, rd.reloaded_val_traces, rd.reloaded_val_errors,
			rd.unseen_family_solved, rd.unseen_family_errs, rd.reopen_payload_bytes, rd.max_live_handles, string(rd.state_digest_hex[:]))
		return
	}
	if len(args) >= 3 && args[1] == "--cold-corrupt-verify" {
		sa: af2.Search_Arena; af2.search_arena_init(&sa)
		rd, _ := af2.af2_cold_verify(&sa, args[2])
		af2.search_arena_destroy(&sa)
		if rd.ok { fmt.eprintln("CORRUPT_ACCEPTED"); os.exit(4) }
		fmt.println("OK corrupt_rejected=true"); return
	}
	if len(args) >= 3 && args[1] == "--cold-stale-verify" {
		sa: af2.Search_Arena; af2.search_arena_init(&sa)
		rd, _ := af2.af2_cold_verify(&sa, args[2], 0xDEAD_BEEF)
		af2.search_arena_destroy(&sa)
		if rd.ok { fmt.eprintln("STALE_ACCEPTED"); os.exit(5) }
		fmt.println("OK stale_rejected=true"); return
	}
	if len(args) >= 3 && args[1] == "--cold-partial-verify" {
		sa: af2.Search_Arena; af2.search_arena_init(&sa)
		rd, _ := af2.af2_cold_verify(&sa, args[2])
		af2.search_arena_destroy(&sa)
		if rd.ok { fmt.eprintln("PARTIAL_ACCEPTED"); os.exit(6) }
		fmt.println("OK partial_rejected=true"); return
	}

	out_dir  := ""
	cold_dir := "G:\\aeon-forge-a002-target\\cold_h_run"
	for i := 1; i + 1 < len(args); i += 1 {
		if args[i] == "--out-dir"  { out_dir  = args[i+1]; i += 1 }
		if args[i] == "--cold-dir" { cold_dir = args[i+1]; i += 1 }
	}
	if out_dir == "" { fmt.eprintln("Usage: aeon_forge_a002_cli --out-dir <dir> --cold-dir <dir>"); os.exit(1) }
	if !os.exists(out_dir) do _ = os.make_directory_all(out_dir)

	fa: af2.Forensic_Arena; af2.forensic_arena_init(&fa)
	sa: af2.Search_Arena; af2.search_arena_init(&sa)

	t0 := time.now()
	or_rep := af2.run_af2_g3_oracle()
	t1 := time.now()
	fr_rep := af2.run_af2_g2_forensic(&fa)
	t2 := time.now()
	tr_rep := af2.run_af2_tournament(&sa)
	t3 := time.now()

	// Cold-H in-run check (corrupt + stale + partial!)
	st := af2.af2_build_export_state()
	wr := af2.af2_cold_write(cold_dir, &st)
	if !wr.ok { fmt.eprintln("cold write failed"); os.exit(7) }
	rd, _ := af2.af2_cold_verify(&sa, cold_dir)
	if !rd.ok { fmt.eprintln("cold verify failed"); os.exit(8) }
	stale_rd, _ := af2.af2_cold_verify(&sa, cold_dir, 0xDEAD_BEEF)
	rd.stale_rejected = !stale_rd.ok
	cor_dir := fmt.tprintf("%s_corrupt", cold_dir)
	if os.exists(cor_dir) do _ = os.remove_all(cor_dir)
	_ = os.make_directory_all(cor_dir)
	rb1, re1 := os.read_entire_file(fmt.tprintf("%s\\gen_0000.cold_H.bin", cold_dir), context.allocator)
	rm1, re2 := os.read_entire_file(fmt.tprintf("%s\\MANIFEST.active", cold_dir), context.allocator)
	if re1 == nil && re2 == nil && len(rb1) > 64 {
		_ = os.write_entire_file(fmt.tprintf("%s\\gen_0000.cold_H.bin", cor_dir), rb1[:len(rb1) - 37])
		_ = os.write_entire_file(fmt.tprintf("%s\\MANIFEST.active", cor_dir), rm1)
		cr, _ := af2.af2_cold_verify(&sa, cor_dir)
		rd.corrupt_rejected = !cr.ok
	}
	if len(rb1) > 0 do delete(rb1)
	if len(rm1) > 0 do delete(rm1)
	if os.exists(cor_dir) do _ = os.remove_all(cor_dir)
	// Partial test: write only 5 macros (< 6) into a separate dir
	part_dir := fmt.tprintf("%s_partial", cold_dir)
	pst := st; pst.macro_count = 5
	pwr := af2.af2_cold_write(part_dir, &pst)
	if pwr.ok {
		pr, _ := af2.af2_cold_verify(&sa, part_dir)
		rd.partial_rejected = !pr.ok
	}
	if os.exists(part_dir) do _ = os.remove_all(part_dir)
	t4 := time.now()

	// Warm zero-alloc check (256 hot search cycles!)
	e3 := af2.af2_make_env3(20261220, 0)
	wt0 := (e3.w[0][0] ~ e3.w[1][0] ~ e3.w[2][0]) & af2.VALID_MASK
	wt1 := (e3.w[0][1] ~ e3.w[1][1] ~ e3.w[2][1]) & af2.VALID_MASK
	wt2 := (e3.w[0][2] ~ e3.w[1][2] ~ e3.w[2][2]) & af2.VALID_MASK
	wcfg := af2.Search_Cfg{weights = {5, 5, 10, 9, af2.OFF_W, 12}, w_core = af2.W_CORE, horizon = af2.HORIZON_Q, budget = 2000, rank_comm = true, pull_delay_up = true, full32_dedup = true}
	ba, bf := track.total_allocation_count, track.total_free_count
	sink: u64 = 0
	for _ in 0..<256 {
		so := af2.af2_search(&sa, e3, wt0, wt1, wt2, &wcfg)
		sink += so.vec.candidate_eval
	}
	wa, wf_cnt := track.total_allocation_count - ba, track.total_free_count - bf

	af2.forensic_arena_destroy(&fa)
	af2.search_arena_destroy(&sa)
	leaks_snap := len(track.allocation_map)
	bad_snap   := len(track.bad_free_array)
	bets := af2.af2_score_bets(fr_rep, or_rep, tr_rep.arms, tr_rep.pairs, rd)

	rb := strings.builder_make(); defer strings.builder_destroy(&rb)
	ws(&rb, "{\n  \"campaign\": \"ginger-kitsune-odin-lab-v01\",\n  \"run\": \"aeon-forge-a002\",\n  \"authority\": \"proposed\",\n  \"scientific_qualification\": \"HOLD\",\n")
	ws(&rb, "  \"abi\": {")
	fmt.sbprintf(&rb, "\"expr_node_16\": %d, \"macro_template_64\": %d, \"plastic_edge_32\": %d, \"search_gauge_16\": %d, \"core_state\": %d, \"floats\": 0, \"bright_eye_imports\": 0",
		size_of(af2.Expr_Node_16), size_of(af2.Macro_Template_64), size_of(af2.Plastic_Edge_32), size_of(af2.Search_Gauge_16), size_of(af2.AF2_Core_State))
	ws(&rb, "},\n  \"af2_g2_forensic\": {")
	fmt.sbprintf(&rb, "\"r1_unp_masked\": %d, \"r2_unp_masked\": %d, \"r3_unp_masked\": %d, \"r2_cf_dd_zskip\": %d, \"r3_cf_dd_zskip\": %d, \"r2_rp_masked\": %d, \"r3_rp_masked\": %d, \"r2_unp_full32\": %d, \"r3_unp_full32\": %d, \"r2_rp_full32\": %d, \"r3_rp_full32\": %d, \"perm_total\": %d, \"perm_r2_unp_10k\": %d, \"perm_r3_unp_10k\": %d, \"perm_r2_rp_10k\": %d, \"perm_r3_rp_10k\": %d, \"perm_r2_cf_10k\": %d, \"perm_r3_cf_10k\": %d, \"mono_violations\": %d",
		fr_rep.r1_unp_masked, fr_rep.r2_unp_masked, fr_rep.r3_unp_masked, fr_rep.r2_cf_dd_zskip, fr_rep.r3_cf_dd_zskip,
		fr_rep.r2_rp_masked, fr_rep.r3_rp_masked, fr_rep.r2_unp_full32, fr_rep.r3_unp_full32, fr_rep.r2_rp_full32, fr_rep.r3_rp_full32,
		fr_rep.perm_total, fr_rep.perm_r2_unp_10k, fr_rep.perm_r3_unp_10k, fr_rep.perm_r2_rp_10k, fr_rep.perm_r3_rp_10k, fr_rep.perm_r2_cf_10k, fr_rep.perm_r3_cf_10k, fr_rep.mono_violations)
	ws(&rb, "},\n  \"af2_g3_oracle\": {")
	fmt.sbprintf(&rb, "\"tt_pass\": %d, \"tt_fail\": %d, \"exact\": %v, \"orig\": %d, \"pull\": %d, \"parent_orig\": %d, \"parent_pull\": %d, \"dag_orig\": %d, \"dag_pull\": %d, \"val_only_key\": %d, \"root_key\": %d, \"scaling_parity\": %v, \"small_unp\": %d, \"small_pruned\": %d, \"small_miss\": %d",
		or_rep.tt_passed_count, or_rep.tt_failed_count, or_rep.tt_theorem_exact, or_rep.tariff_orig_cost, or_rep.tariff_pull_cost,
		or_rep.parent_orig_cost, or_rep.parent_pull_cost, or_rep.dag_orig_cost, or_rep.dag_pull_cost, or_rep.val_only_key_cost, or_rep.root_op_key_cost,
		or_rep.scaling_parity_ok, or_rep.small_oracle_unp, or_rep.small_oracle_pruned, or_rep.small_oracle_miss)
	ws(&rb, "},\n  \"zombie_wall\": {")
	fmt.sbprintf(&rb, "\"pass\": %v, \"unit1_wins\": %d, \"qstep_wins\": %d", tr_rep.unit1_zw_pass, tr_rep.unit1_zw_wins, tr_rep.qstep_zw_wins)
	ws(&rb, "},\n  \"arms\": [\n")
	for i in 0..<af2.NUM_ARMS {
		ar := tr_rep.arms[i]
		ws(&rb, "    {")
		fmt.sbprintf(&rb, "\"name\": \"%s\", \"diag\": %v, \"solved\": %d, \"vf\": %d, \"mac_wins\": %d, \"evals\": %d, \"c_v1\": %d, \"c_v2\": %d, \"c_v3\": %d, \"pk_b\": %d, \"wake\": %d, \"fw\": %d, \"up\": %d, \"ds\": %d, \"reg_slv\": [",
			ar.name, ar.diagnostic, ar.solved, ar.verify_fails, ar.mac_wins, ar.vec.candidate_eval, ar.cost_v1, ar.cost_v2, ar.cost_v3, ar.peak_bytes, ar.wake_events, ar.false_wakes, ar.unused_probes, ar.delayed_sav)
		for ri in 0..<6 { fmt.sbprintf(&rb, "%d%s", ar.reg_slv[ri], ", " if ri < 5 else "") }
		ws(&rb, "]}")
		ws(&rb, ",\n" if i < af2.NUM_ARMS - 1 else "\n")
	}
	ws(&rb, "  ],\n  \"pairs\": [\n")
	for pi in 0..<11 {
		p := tr_rep.pairs[pi]
		ws(&rb, "    {")
		fmt.sbprintf(&rb, "\"base\": \"%s\", \"chal\": \"%s\", \"d_slv\": %d, \"mean_x100\": %d, \"lo_x100\": %d, \"hi_x100\": %d, \"excl0\": %v",
			p.base, p.challenger, p.d_slv, p.mean_x100, p.lo_x100, p.hi_x100, p.ci_excl0)
		ws(&rb, "}")
		ws(&rb, ",\n" if pi < 10 else "\n")
	}
	ws(&rb, "  ],\n  \"hillclimb\": [\n")
	for hi in 0..<3 {
		h := tr_rep.hillclimb[hi]
		ws(&rb, "    {")
		fmt.sbprintf(&rb, "\"name\": \"%s\", \"solved\": %d, \"vf\": %d, \"c_v1\": %d, \"evals\": %d, \"reg_slv\": [",
			h.name, h.solved, h.vf, h.cost_v1, h.cand_evals)
		for ri in 0..<6 { fmt.sbprintf(&rb, "%d%s", h.reg_slv[ri], ", " if ri < 5 else "") }
		ws(&rb, "]}")
		ws(&rb, ",\n" if hi < 2 else "\n")
	}
	ws(&rb, "  ],\n  \"cold_h\": {")
	fmt.sbprintf(&rb, "\"ok\": %v, \"abi\": \"0x%08x\", \"records\": %d, \"inc_w\": %d, \"inc_r\": %d, \"reopen_bytes\": %d, \"max_handles\": %d, \"val_tr\": %d, \"val_err\": %d, \"unseen_ok\": %v, \"unseen_err\": %d, \"corrupt_rej\": %v, \"stale_rej\": %v, \"partial_rej\": %v, \"digest\": \"%s\"",
		rd.ok, rd.envelope_abi, rd.record_count, rd.incarnation_written, rd.incarnation_reopened, rd.reopen_payload_bytes, rd.max_live_handles,
		rd.reloaded_val_traces, rd.reloaded_val_errors, rd.unseen_family_solved, rd.unseen_family_errs,
		rd.corrupt_rejected, rd.stale_rejected, rd.partial_rejected, string(rd.state_digest_hex[:]))
	ws(&rb, "},\n  \"warm_hygiene\": {")
	fmt.sbprintf(&rb, "\"warm_cycles\": 256, \"warm_allocs\": %d, \"warm_frees\": %d, \"leaks\": %d, \"bad_frees\": %d, \"sink\": %d", wa, wf_cnt, leaks_snap, bad_snap, sink)
	ws(&rb, "}\n}\n")

	if os.write_entire_file(fmt.tprintf("%s\\AEON-FORGE-A002-RECEIPT.json", out_dir), rb.buf[:]) != nil { fmt.eprintln("write receipt failed"); os.exit(10) }

	bb := strings.builder_make(); defer strings.builder_destroy(&bb)
	ws(&bb, "{\n  \"campaign\": \"ginger-kitsune-odin-lab-v01\",\n  \"run\": \"aeon-forge-a002\",\n  \"bets\": [\n")
	for b, i in bets {
		ws(&bb, "    {")
		fmt.sbprintf(&bb, "\"id\": \"%s\", \"name\": \"%s\", \"verdict\": \"%s\", \"claim\": \"%s\", \"evidence\": \"%s\"", b.id, b.name, vstr(b.verdict), b.claim, b.evidence)
		ws(&bb, "}"); ws(&bb, ",\n" if i + 1 < len(bets) else "\n")
	}
	ws(&bb, "  ]\n}\n")
	if os.write_entire_file(fmt.tprintf("%s\\AEON-FORGE-A002-BETS-LEDGER.json", out_dir), bb.buf[:]) != nil { fmt.eprintln("write bets failed"); os.exit(11) }

	tb := strings.builder_make(); defer strings.builder_destroy(&tb)
	u0 := i64(time.diff(t0, t1))/1000; u1 := i64(time.diff(t1, t2))/1000; u2 := i64(time.diff(t2, t3))/1000; u3 := i64(time.diff(t3, t4))/1000
	ws(&tb, "{\n")
	fmt.sbprintf(&tb, "  \"oracle_us\": %d,\n  \"forensic_720_us\": %d,\n  \"tournament_us\": %d,\n  \"cold_h_us\": %d,\n  \"total_us\": %d\n", u0, u1, u2, u3, u0+u1+u2+u3)
	ws(&tb, "}\n")
	if os.write_entire_file(fmt.tprintf("%s\\AEON-FORGE-A002-TIMING-SIDECAR.json", out_dir), tb.buf[:]) != nil { fmt.eprintln("write timing failed"); os.exit(12) }
	fmt.printf("AEON-FORGE-A002 OK total_us=%d warm_allocs=%d\n", u0+u1+u2+u3, wa)
}
