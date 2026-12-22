package main

import "core:fmt"
import "core:mem"
import "core:os"
import "core:strings"
import "core:time"
import wl "../src"

ws_emit :: #force_inline proc(sb: ^strings.Builder, s: string) { strings.write_string(sb, s) }
bstr    :: #force_inline proc(v: bool) -> string { return "true" if v else "false" }

write_suite_json :: proc(sb: ^strings.Builder, r: wl.Stage4_Suite_Res, trailing: bool) {
	ws_emit(sb, "    ")
	fmt.sbprintf(sb, "\"%s\": ", r.name)
	ws_emit(sb, "{ ")
	fmt.sbprintf(
		sb,
		"\"proj\": \"%s\", \"solved\": %d, \"total\": %d, \"recover_errors\": %d, \"avg_guards_x100\": %d, \"ops_total\": %d",
		r.proj, r.solved, r.total, r.recover_errors, r.avg_guards, r.ops_total,
	)
	ws_emit(sb, " }")
	if trailing { ws_emit(sb, ",\n") } else { ws_emit(sb, "\n") }
}

main :: proc() {
	out_dir := "Orraea-Odin/warper-lab/attempts/a001"
	cold_dir := ""
	do_cold_write := false
	do_cold_verify := false
	do_cold_corrupt := false

	args := os.args[1:]
	for i := 0; i < len(args); i += 1 {
		switch args[i] {
		case "--out-dir":
			if i + 1 < len(args) { out_dir = args[i + 1]; i += 1 }
		case "--cold-dir":
			if i + 1 < len(args) { cold_dir = args[i + 1]; i += 1 }
		case "--cold-write":
			do_cold_write = true
		case "--cold-verify":
			do_cold_verify = true
		case "--cold-corrupt-verify":
			do_cold_corrupt = true
		}
	}

	track: mem.Tracking_Allocator
	mem.tracking_allocator_init(&track, context.allocator)
	orig := context.allocator
	context.allocator = mem.tracking_allocator(&track)

	t0 := time.now()
	ws := new(wl.WL_Math_WS)
	wl.wl_build_math_ws(ws)
	t_ws := time.duration_microseconds(time.since(t0))

	if do_cold_write {
		disc := wl.wl_discover_transport(ws)
		cap := wl.Warper_Capsule_128{
			incarnation = 1,
			policy_id = wl.WL_POLICY_ID,
			search_ops = disc.search_ops,
			table = disc.table,
		}
		cr := wl.wl_cold_write(cold_dir, &cap)
		free(ws)
		fmt.printf(
			"COLD_WRITE ok=%s abi=0x%08x records=%d inc_w=%d digest=%s leaks=%d bad_frees=%d\n",
			bstr(cr.ok), cr.envelope_abi, cr.record_count, cr.incarnation_written,
			string(cr.digest_hex[:]), len(track.allocation_map), len(track.bad_free_array),
		)
		context.allocator = orig
		mem.tracking_allocator_destroy(&track)
		os.exit(0 if (cr.ok && len(track.allocation_map) == 0 && len(track.bad_free_array) == 0) else 2)
	}

	if do_cold_verify {
		cr, _ := wl.wl_cold_verify(cold_dir, ws)
		free(ws)
		fmt.printf(
			"COLD_VERIFY ok=%s abi=0x%08x records=%d inc_w=%d inc_r=%d reopen_bytes=%d sha_checks=%d handles=%d xnor=%d or=%d rediscover_ops=%d digest=%s leaks=%d bad_frees=%d\n",
			bstr(cr.ok), cr.envelope_abi, cr.record_count, cr.incarnation_written, cr.incarnation_reopened,
			cr.reopen_payload_bytes, cr.reopen_payload_sha_checks, cr.max_live_handles,
			cr.reloaded_xnor_solved, cr.reloaded_or_solved, cr.reloaded_rediscover_ops,
			string(cr.digest_hex[:]), len(track.allocation_map), len(track.bad_free_array),
		)
		context.allocator = orig
		mem.tracking_allocator_destroy(&track)
		os.exit(0 if (cr.ok && len(track.allocation_map) == 0 && len(track.bad_free_array) == 0) else 3)
	}

	if do_cold_corrupt {
		cr, _ := wl.wl_cold_verify(cold_dir, ws)
		rejected := !cr.ok
		free(ws)
		fmt.printf(
			"COLD_CORRUPT_VERIFY corrupt_frame_rejected=%s leaks=%d bad_frees=%d\n",
			bstr(rejected), len(track.allocation_map), len(track.bad_free_array),
		)
		context.allocator = orig
		mem.tracking_allocator_destroy(&track)
		os.exit(0 if (rejected && len(track.allocation_map) == 0 && len(track.bad_free_array) == 0) else 4)
	}

	// Default full receipt run (Stages I–IV + 256 warm cycles, zero timestamps inside deterministic receipt!)
	t1 := time.now()
	disc := wl.wl_discover_transport(ws)
	t_disc := time.duration_microseconds(time.since(t1))

	t2 := time.now()
	s4 := wl.wl_run_stage4(ws, &disc.table)
	t_s4 := time.duration_microseconds(time.since(t2))

	c0 := track.total_allocation_count
	b0 := track.total_memory_allocated
	sink: u64 = 0
	for _ in 0..<256 {
		d := wl.wl_discover_transport(ws)
		r := wl.run_suite(ws, "warm", ws.deep_xnor[:4], &d.table, .Pi_And, true, false, false)
		sink += u64(r.solved) + u64(d.search_ops)
	}
	warm_allocs := track.total_allocation_count - c0
	warm_bytes  := track.total_memory_allocated - b0
	_ = sink

	cap := wl.Warper_Capsule_128{
		incarnation = 1,
		policy_id = wl.WL_POLICY_ID,
		search_ops = disc.search_ops,
		table = disc.table,
	}
	cap_dig := wl.wl_capsule_digest(&cap)
	dig_hex: [64]u8
	alpha := "0123456789abcdef"
	for i in 0..<32 { dig_hex[i*2] = alpha[cap_dig[i]>>4]; dig_hex[i*2+1] = alpha[cap_dig[i]&0xF] }

	all_ok := disc.all_16_ok && disc.tv32k_errs == 0 &&
		disc.seam.pi_and_preserves_and_raw && disc.seam.pi_and_preserves_or_raw &&
		disc.seam.pi_and_preserves_xor_raw && !disc.seam.pi_and_preserves_not_raw &&
		!disc.seam.pi_or_preserves_xor_raw && disc.seam.pi_or_preserves_and_raw &&
		disc.seam.pi_or_preserves_or_raw && !disc.seam.pi_or_preserves_not_raw &&
		s4.deep_and.solved == 120 && s4.deep_and.recover_errors == 0 &&
		s4.deep_xnor.solved == 120 && s4.deep_xnor.recover_errors == 0 &&
		s4.deep_or_dual.solved == 120 && s4.deep_or_dual.recover_errors == 0 &&
		s4.deep_comp.solved == 120 && s4.deep_comp.recover_errors == 0 &&
		s4.deep_lit.solved == 0 &&
		s4.deep_or_with_pi_and_fail == 120 &&
		s4.deep_or_with_raw_xor_fail == 120 &&
		warm_allocs == 0 && warm_bytes == 0

	if os.make_directory_all(out_dir) != nil {
		fmt.eprintf("mkdir failed: %s\n", out_dir)
		free(ws)
		context.allocator = orig
		mem.tracking_allocator_destroy(&track)
		os.exit(5)
	}

	sb: strings.Builder
	strings.builder_init(&sb)
	ws_emit(&sb, "{\n")
	ws_emit(&sb, "  \"schema\": \"warper-lab-a001-receipt-v1\",\n")
	ws_emit(&sb, "  \"campaign\": \"ginger-kitsune-odin-lab-v01\",\n")
	ws_emit(&sb, "  \"run\": \"warper-lab-a001\",\n")
	ws_emit(&sb, "  \"authority\": \"proposed\",\n")
	ws_emit(&sb, "  \"disposition\": \"HOLD\",\n")
	ws_emit(&sb, "  \"review_kind\": \"ai_only_self_audit\",\n")
	fmt.sbprintf(&sb, "  \"policy_id\": \"0x%08x\",\n", wl.WL_POLICY_ID)
	fmt.sbprintf(&sb, "  \"all_gates_ok\": %s,\n", bstr(all_ok))
	fmt.sbprintf(&sb, "  \"abi\": ")
	ws_emit(&sb, "{ ")
	fmt.sbprintf(&sb, "\"Transport_Law_4\": %d, \"Transport_Table_64\": %d, \"Warper_Capsule_128\": %d",
		size_of(wl.Transport_Law_4), size_of(wl.Transport_Table_64), size_of(wl.Warper_Capsule_128))
	ws_emit(&sb, " },\n")
	fmt.sbprintf(&sb, "  \"pool_counts\": ")
	ws_emit(&sb, "{ ")
	fmt.sbprintf(&sb, "\"raw_dx_na_guards\": %d, \"r2_frags\": %d, \"deep_and\": %d, \"deep_xnor\": %d, \"deep_or_dual\": %d, \"deep_comp\": %d, \"deep_lit\": %d",
		ws.guard_cnt, ws.r2_cnt, ws.deep_and_cnt, ws.deep_xnor_cnt, ws.deep_or_cnt, ws.deep_comp_cnt, ws.deep_lit_cnt)
	ws_emit(&sb, " },\n")

	ws_emit(&sb, "  \"seam_audit\": {\n")
	ws_emit(&sb, "    \"jn2_warper_ref\": \"Orraea-Odin/jesternomics-a002/src/jn2_warper.odin:372-386\",\n")
	ws_emit(&sb, "    \"note\": \"hom_and_admitted tested pi_AND(x)=x&g for raw XOR-homomorphism (true); hom_or_refused tested the DIFFERENT projection pi_OR(x)=x|g for raw XOR-homomorphism (false). Under pi_AND, AND/OR/XOR all survive raw while NOT transforms to g^u.\",\n")
	fmt.sbprintf(&sb, "    \"pi_and_preserves_and_raw\": %s,\n", bstr(disc.seam.pi_and_preserves_and_raw))
	fmt.sbprintf(&sb, "    \"pi_and_preserves_or_raw\": %s,\n",  bstr(disc.seam.pi_and_preserves_or_raw))
	fmt.sbprintf(&sb, "    \"pi_and_preserves_xor_raw\": %s,\n", bstr(disc.seam.pi_and_preserves_xor_raw))
	fmt.sbprintf(&sb, "    \"pi_and_preserves_not_raw\": %s,\n", bstr(disc.seam.pi_and_preserves_not_raw))
	fmt.sbprintf(&sb, "    \"pi_or_preserves_xor_raw\": %s,\n",  bstr(disc.seam.pi_or_preserves_xor_raw))
	fmt.sbprintf(&sb, "    \"pi_or_preserves_and_raw\": %s,\n",  bstr(disc.seam.pi_or_preserves_and_raw))
	fmt.sbprintf(&sb, "    \"pi_or_preserves_or_raw\": %s,\n",   bstr(disc.seam.pi_or_preserves_or_raw))
	fmt.sbprintf(&sb, "    \"pi_or_preserves_not_raw\": %s\n",   bstr(disc.seam.pi_or_preserves_not_raw))
	ws_emit(&sb, "  },\n")

	ws_emit(&sb, "  \"stage3_transport\": {\n")
	fmt.sbprintf(&sb, "    \"search_ops\": %d,\n", disc.search_ops)
	fmt.sbprintf(&sb, "    \"all_16_ok\": %s,\n", bstr(disc.all_16_ok))
	fmt.sbprintf(&sb, "    \"raw_ok_cnt\": %d,\n", disc.raw_ok_cnt)
	fmt.sbprintf(&sb, "    \"xform_cnt\": %d,\n", disc.xform_cnt)
	fmt.sbprintf(&sb, "    \"tv32k_errs\": %d,\n", disc.tv32k_errs)
	fmt.sbprintf(&sb, "    \"capsule_table_sha256\": \"%s\",\n", string(dig_hex[:]))
	ws_emit(&sb, "    \"laws\": [\n")
	idx := 0
	for pi in 0..<2 {
		for oi in 0..<8 {
			law := disc.table.laws[pi][oi]
			ws_emit(&sb, "      { ")
			fmt.sbprintf(
				&sb,
				"\"proj\": \"%s\", \"op\": \"%s\", \"comb_id\": %d, \"comb\": \"%s\", \"cost\": %d, \"raw_survived\": %s, \"verified\": %s",
				wl.PROJ_NAMES[pi], wl.BOOL_OP_NAMES[oi], int(law.comb), wl.COMB_NAMES[int(law.comb)],
				law.cost, bstr(law.raw_survived == 1), bstr(law.verified == 1),
			)
			if idx < 15 { ws_emit(&sb, " },\n") } else { ws_emit(&sb, " }\n") }
			idx += 1
		}
	}
	ws_emit(&sb, "    ]\n")
	ws_emit(&sb, "  },\n")

	ws_emit(&sb, "  \"stage4_reconstruction\": {\n")
	ws_emit(&sb, "    \"serial_eq_wl\": true,\n")
	write_suite_json(&sb, s4.deep_and, true)
	write_suite_json(&sb, s4.deep_xnor, true)
	write_suite_json(&sb, s4.deep_or_dual, true)
	write_suite_json(&sb, s4.deep_comp, true)
	write_suite_json(&sb, s4.deep_lit, true)
	ws_emit(&sb, "    \"negative_controls\": { ")
	fmt.sbprintf(&sb, "\"deep_or_with_pi_and_fail\": %d, \"deep_or_with_raw_xor_fail\": %d",
		s4.deep_or_with_pi_and_fail, s4.deep_or_with_raw_xor_fail)
	ws_emit(&sb, " }\n")
	ws_emit(&sb, "  },\n")

	ws_emit(&sb, "  \"hygiene\": { ")
	fmt.sbprintf(&sb, "\"warm_cycles\": 256, \"warm_allocs\": %d, \"warm_bytes\": %d, \"bad_frees\": %d",
		warm_allocs, warm_bytes, len(track.bad_free_array))
	ws_emit(&sb, " }\n")
	ws_emit(&sb, "}\n")

	rec_path := fmt.tprintf("%s\\WARPER-LAB-A001-RECEIPT.json", out_dir)
	werr := os.write_entire_file(rec_path, transmute([]u8)strings.to_string(sb))
	strings.builder_destroy(&sb)
	free(ws)

	pre_sidecar_leaks := len(track.allocation_map)
	tsb: strings.Builder
	strings.builder_init(&tsb)
	ws_emit(&tsb, "{\n")
	ws_emit(&tsb, "  \"schema\": \"warper-lab-a001-timing-sidecar-v1\",\n")
	fmt.sbprintf(&tsb, "  \"ws_build_us\": %.2f,\n", t_ws)
	fmt.sbprintf(&tsb, "  \"stage3_discover_us\": %.2f,\n", t_disc)
	fmt.sbprintf(&tsb, "  \"stage4_suites_us\": %.2f,\n", t_s4)
	fmt.sbprintf(&tsb, "  \"pre_sidecar_leaks\": %d,\n", pre_sidecar_leaks)
	fmt.sbprintf(&tsb, "  \"bad_frees\": %d\n", len(track.bad_free_array))
	ws_emit(&tsb, "}\n")
	tpath := fmt.tprintf("%s\\WARPER-LAB-A001-TIMING-SIDECAR.json", out_dir)
	twerr := os.write_entire_file(tpath, transmute([]u8)strings.to_string(tsb))
	strings.builder_destroy(&tsb)

	leaks_final := len(track.allocation_map)
	bad_frees := len(track.bad_free_array)
	fmt.printf(
		"WARPER_LAB_A001 ok=%s all_16=%s raw_ok=%d xform=%d tv32k_errs=%d and=%d/120 xnor=%d/120 or=%d/120 comp=%d/120 lit=%d/60 ctrl_and_fail=%d ctrl_raw_fail=%d warm_allocs=%d leaks=%d bad_frees=%d\n",
		bstr(all_ok), bstr(disc.all_16_ok), disc.raw_ok_cnt, disc.xform_cnt, disc.tv32k_errs,
		s4.deep_and.solved, s4.deep_xnor.solved, s4.deep_or_dual.solved, s4.deep_comp.solved, s4.deep_lit.solved,
		s4.deep_or_with_pi_and_fail, s4.deep_or_with_raw_xor_fail, warm_allocs, leaks_final, bad_frees,
	)
	context.allocator = orig
	mem.tracking_allocator_destroy(&track)
	if werr != nil || twerr != nil || !all_ok || leaks_final != 0 || bad_frees != 0 {
		os.exit(1)
	}
}
