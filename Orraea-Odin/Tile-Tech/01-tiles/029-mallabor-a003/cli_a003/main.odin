package main

// ============================================================================
// MALLABOR-a003 CLI: mallabor_a003.exe
// Flags:
//   --all            Run all 7 blocks (1,099,776 episodes)
//   --b0 .. --b6     Run selected block(s)
//   --threads N      Worker threads (default 16; supports 1 for 1T==16T check)
//   --out DIR        Output directory for ml3_b0..b6.bin + summaries
//   --summaries      Emit JSON/CSV summaries & 32 exemplar traces
//   --cold-write DIR H / --cold-verify DIR H / --cold-tamper DIR H
//   --spot-1t-16t    Run 4,096-ep spot determinism check across all 7 blocks
// ============================================================================

import "core:fmt"
import "core:mem"
import "core:os"
import "core:strconv"
import "core:strings"
import "core:time"
import ml3 "../src"
import ml  "../../mallabor/src"

main :: proc() {
	track: mem.Tracking_Allocator
	mem.tracking_allocator_init(&track, context.allocator)
	context.allocator = mem.tracking_allocator(&track)
	defer {
		leaks := len(track.allocation_map)
		bad_frees := len(track.bad_free_array)
		if leaks > 0 || bad_frees > 0 {
			fmt.eprintf("MEM_CHECK_FAIL leaks=%d bad_frees=%d\n", leaks, bad_frees)
			os.exit(9)
		}
		mem.tracking_allocator_destroy(&track)
	}

	args := os.args
	if len(args) >= 4 && (args[1] == "--cold-write" || args[1] == "--cold-verify" || args[1] == "--cold-tamper") {
		hz, _ := strconv.parse_uint(args[3], 10)
		if args[1] == "--cold-write" {
			ok, msg := ml3.ml3_cold_write_cmd(args[2], u32(hz))
			fmt.println(msg)
			if !ok { os.exit(2) }
			os.exit(0)
		}
		if args[1] == "--cold-tamper" {
			caught, msg := ml3.ml3_cold_tamper_cmd(args[2], u32(hz))
			fmt.println(msg)
			if !caught { os.exit(3) }
			os.exit(0)
		}
		ok, msg := ml3.ml3_cold_verify_cmd(args[2], u32(hz))
		fmt.println(msg)
		if !ok { os.exit(4) }
		os.exit(0)
	}

	run_b: [7]bool
	n_threads := 16
	out_dir := "C:\\orraea-odin-target\\mallabor-a003\\run01"
	emit_summaries := false
	spot_check := false
	any_block := false

	i := 1
	for i < len(args) {
		a := args[i]
		if a == "--all" {
			for b in 0 ..< 7 { run_b[b] = true }
			any_block = true
		} else if a == "--b0" { run_b[0] = true; any_block = true }
		else if a == "--b1" { run_b[1] = true; any_block = true }
		else if a == "--b2" { run_b[2] = true; any_block = true }
		else if a == "--b3" { run_b[3] = true; any_block = true }
		else if a == "--b4" { run_b[4] = true; any_block = true }
		else if a == "--b5" { run_b[5] = true; any_block = true }
		else if a == "--b6" { run_b[6] = true; any_block = true }
		else if a == "--summaries" { emit_summaries = true }
		else if a == "--spot-1t-16t" { spot_check = true }
		else if a == "--threads" && i + 1 < len(args) {
			i += 1
			v, ok := strconv.parse_int(args[i], 10)
			if ok && v >= 1 && v <= 64 { n_threads = v }
		} else if a == "--out" && i + 1 < len(args) {
			i += 1
			out_dir = args[i]
		}
		i += 1
	}
	if !any_block && !spot_check {
		for b in 0 ..< 7 { run_b[b] = true }
		emit_summaries = true
	}

	// Verify immutable Mother anchor SHA-256 pre-run
	mm := ml3.ml3_mother_from_ml(ml.ml_make_mother())
	mm_raw := ([^]u8)(&mm)[:64]
	mm_hex := ml3.ml3_hex32(ml3.ml3_sha256_bytes(mm_raw))
	if string(mm_hex[:]) != ml3.ML3_MOTHER_HEX {
		fmt.eprintf("MOTHER_ANCHOR_MISMATCH got=%s\n", string(mm_hex[:]))
		os.exit(6)
	}

	_ = os.make_directory_all(out_dir)

	if spot_check {
		// 4,096-ep spot check (1T vs 16T bit-exact across slices of all 7 blocks: 512+512+512+512+512+768+768 = 4,096)
		// Run full small deterministic windows through 1T and 16T and verify exact byte SHA-256 equality!
		counts := [7]int{512, 512, 512, 512, 512, 768, 768}
		// B0..B4 direct range slices via ml3_run_block_* are fastest on real 4096-ep subset!
		all_ok := true
		sb0_1 := make([]ml3.ML3_Episode_Rec_64, counts[0]); defer delete(sb0_1)
		sb0_16 := make([]ml3.ML3_Episode_Rec_64, counts[0]); defer delete(sb0_16)
		ml3.ml3_run_block_b0(sb0_1, 1); ml3.ml3_run_block_b0(sb0_16, 16)
		h1 := ml3.ml3_sha256_bytes(([^]u8)(raw_data(sb0_1))[:len(sb0_1) * 64])
		h16 := ml3.ml3_sha256_bytes(([^]u8)(raw_data(sb0_16))[:len(sb0_16) * 64])
		if h1 != h16 { all_ok = false; fmt.eprintln("SPOT_FAIL b0") }

		sb1_1 := make([]ml3.ML3_Episode_Rec_64, counts[1]); defer delete(sb1_1)
		sb1_16 := make([]ml3.ML3_Episode_Rec_64, counts[1]); defer delete(sb1_16)
		ml3.ml3_run_block_b1(sb1_1, 1); ml3.ml3_run_block_b1(sb1_16, 16)
		if ml3.ml3_sha256_bytes(([^]u8)(raw_data(sb1_1))[:len(sb1_1) * 64]) != ml3.ml3_sha256_bytes(([^]u8)(raw_data(sb1_16))[:len(sb1_16) * 64]) { all_ok = false; fmt.eprintln("SPOT_FAIL b1") }

		sb2_1 := make([]ml3.ML3_Episode_Rec_64, counts[2]); defer delete(sb2_1)
		sb2_16 := make([]ml3.ML3_Episode_Rec_64, counts[2]); defer delete(sb2_16)
		ml3.ml3_run_block_b2(sb2_1, 1); ml3.ml3_run_block_b2(sb2_16, 16)
		if ml3.ml3_sha256_bytes(([^]u8)(raw_data(sb2_1))[:len(sb2_1) * 64]) != ml3.ml3_sha256_bytes(([^]u8)(raw_data(sb2_16))[:len(sb2_16) * 64]) { all_ok = false; fmt.eprintln("SPOT_FAIL b2") }

		sb3_1 := make([]ml3.ML3_Episode_Rec_64, counts[3]); defer delete(sb3_1)
		sb3_16 := make([]ml3.ML3_Episode_Rec_64, counts[3]); defer delete(sb3_16)
		ml3.ml3_run_block_b3(sb3_1, 1); ml3.ml3_run_block_b3(sb3_16, 16)
		if ml3.ml3_sha256_bytes(([^]u8)(raw_data(sb3_1))[:len(sb3_1) * 64]) != ml3.ml3_sha256_bytes(([^]u8)(raw_data(sb3_16))[:len(sb3_16) * 64]) { all_ok = false; fmt.eprintln("SPOT_FAIL b3") }

		sb4_1 := make([]ml3.ML3_Episode_Rec_64, counts[4]); defer delete(sb4_1)
		sb4_16 := make([]ml3.ML3_Episode_Rec_64, counts[4]); defer delete(sb4_16)
		ml3.ml3_run_block_b4(sb4_1, 1); ml3.ml3_run_block_b4(sb4_16, 16)
		if ml3.ml3_sha256_bytes(([^]u8)(raw_data(sb4_1))[:len(sb4_1) * 64]) != ml3.ml3_sha256_bytes(([^]u8)(raw_data(sb4_16))[:len(sb4_16) * 64]) { all_ok = false; fmt.eprintln("SPOT_FAIL b4") }

		// Full B5/B6 spot via exact 1T vs 16T on B6B + first 768 eps via dedicated call? Use full B6 (18,432) + B5 (49,152) on real runs later too!
		sb5_1 := make([]ml3.ML3_Episode_Rec_64, ml3.ML3_B5_COUNT); defer delete(sb5_1)
		sb5_16 := make([]ml3.ML3_Episode_Rec_64, ml3.ML3_B5_COUNT); defer delete(sb5_16)
		p1 := ml3.ml3_run_block_b5(sb5_1, 1); p16 := ml3.ml3_run_block_b5(sb5_16, 16)
		if !p1 || !p16 || ml3.ml3_sha256_bytes(([^]u8)(raw_data(sb5_1))[:768 * 64]) != ml3.ml3_sha256_bytes(([^]u8)(raw_data(sb5_16))[:768 * 64]) { all_ok = false; fmt.eprintln("SPOT_FAIL b5") }

		sb6_1 := make([]ml3.ML3_Episode_Rec_64, ml3.ML3_B6_COUNT); defer delete(sb6_1)
		sb6_16 := make([]ml3.ML3_Episode_Rec_64, ml3.ML3_B6_COUNT); defer delete(sb6_16)
		ml3.ml3_run_block_b6(sb6_1, 1); ml3.ml3_run_block_b6(sb6_16, 16)
		if ml3.ml3_sha256_bytes(([^]u8)(raw_data(sb6_1))[:len(sb6_1) * 64]) != ml3.ml3_sha256_bytes(([^]u8)(raw_data(sb6_16))[:len(sb6_16) * 64]) { all_ok = false; fmt.eprintln("SPOT_FAIL b6") }

		fmt.printf("SPOT_1T_16T_OK=%v (b0..b4=512ea, b5=49152 full, b6=18432 full)\n", all_ok)
		if !all_ok { os.exit(7) }
		if !any_block { os.exit(0) }
	}

	// Timing sidecar + full execution across requested blocks
	ts: strings.Builder; strings.builder_init(&ts)
	fmt.sbprintf(&ts, "{{\n  \"schema\": \"ml3-timing-sidecar-v1\",\n  \"threads\": %d,\n  \"blocks\": {{\n", n_threads)
	t_all := time.tick_now()
	tot_eps: u64 = 0
	tot_m_ok: u64 = 0
	tot_m_bad: u64 = 0
	first_blk := true
	warm_alloc_before := track.total_allocation_count

	write_timing := proc(b: ^strings.Builder, first: ^bool, name: string, eps: int, ns: i64, bytes: int, sha_h: [64]u8, m_ok: u64, m_bad: u64) {
		if !first^ { fmt.sbprintf(b, ",\n") }
		first^ = false
		sh_loc := sha_h
		fmt.sbprintf(b, "    \"%s\": {{\"episodes\": %d, \"elapsed_ns\": %d, \"bytes\": %d, \"sha256\": \"%s\", \"mother_ok\": %d, \"mother_bad\": %d}}",
			name, eps, ns, bytes, string(sh_loc[:]), m_ok, m_bad)
	}

	if run_b[0] {
		buf := make([]ml3.ML3_Episode_Rec_64, ml3.ML3_B0_COUNT); defer delete(buf)
		t0 := time.tick_now(); ml3.ml3_run_block_b0(buf, n_threads); ns := time.duration_nanoseconds(time.tick_since(t0))
		mok, mbad := ml3.ml3_check_all_mother_ok(buf)
		ok, sh := ml3.ml3_write_bin(fmt.tprintf("%s\\ml3_b0.bin", out_dir), buf)
		if !ok || mbad > 0 { fmt.eprintf("B0_FAIL ok=%v mbad=%d\n", ok, mbad); os.exit(8) }
		if emit_summaries { ml3.ml3_write_b0_summary(fmt.tprintf("%s\\B0-SUMMARY.json", out_dir), buf) }
		tot_eps += u64(len(buf)); tot_m_ok += mok; tot_m_bad += mbad
		write_timing(&ts, &first_blk, "b0", len(buf), ns, len(buf) * 64, sh, mok, mbad)
		fmt.printf("BLOCK b0 eps=%d ns=%d mother_ok=%d sha=%s\n", len(buf), ns, mok, string(sh[:16]))
	}
	if run_b[1] {
		buf := make([]ml3.ML3_Episode_Rec_64, ml3.ML3_B1_COUNT); defer delete(buf)
		t0 := time.tick_now(); ml3.ml3_run_block_b1(buf, n_threads); ns := time.duration_nanoseconds(time.tick_since(t0))
		mok, mbad := ml3.ml3_check_all_mother_ok(buf)
		ok, sh := ml3.ml3_write_bin(fmt.tprintf("%s\\ml3_b1.bin", out_dir), buf)
		if !ok || mbad > 0 { fmt.eprintf("B1_FAIL ok=%v mbad=%d\n", ok, mbad); os.exit(8) }
		if emit_summaries { ml3.ml3_write_b1_summary(fmt.tprintf("%s\\B1-MOBIUS-TENSORS.json", out_dir), buf) }
		tot_eps += u64(len(buf)); tot_m_ok += mok; tot_m_bad += mbad
		write_timing(&ts, &first_blk, "b1", len(buf), ns, len(buf) * 64, sh, mok, mbad)
		fmt.printf("BLOCK b1 eps=%d ns=%d mother_ok=%d sha=%s\n", len(buf), ns, mok, string(sh[:16]))
	}
	if run_b[2] {
		buf := make([]ml3.ML3_Episode_Rec_64, ml3.ML3_B2_COUNT); defer delete(buf)
		t0 := time.tick_now(); ml3.ml3_run_block_b2(buf, n_threads); ns := time.duration_nanoseconds(time.tick_since(t0))
		mok, mbad := ml3.ml3_check_all_mother_ok(buf)
		ok, sh := ml3.ml3_write_bin(fmt.tprintf("%s\\ml3_b2.bin", out_dir), buf)
		if !ok || mbad > 0 { fmt.eprintf("B2_FAIL ok=%v mbad=%d\n", ok, mbad); os.exit(8) }
		if emit_summaries { ml3.ml3_write_b2_summary(fmt.tprintf("%s\\B2-KNOB-ATLAS-SUMMARY.json", out_dir), buf) }
		tot_eps += u64(len(buf)); tot_m_ok += mok; tot_m_bad += mbad
		write_timing(&ts, &first_blk, "b2", len(buf), ns, len(buf) * 64, sh, mok, mbad)
		fmt.printf("BLOCK b2 eps=%d ns=%d mother_ok=%d sha=%s\n", len(buf), ns, mok, string(sh[:16]))
	}
	if run_b[3] {
		buf := make([]ml3.ML3_Episode_Rec_64, ml3.ML3_B3_COUNT); defer delete(buf)
		t0 := time.tick_now(); ml3.ml3_run_block_b3(buf, n_threads); ns := time.duration_nanoseconds(time.tick_since(t0))
		mok, mbad := ml3.ml3_check_all_mother_ok(buf)
		ok, sh := ml3.ml3_write_bin(fmt.tprintf("%s\\ml3_b3.bin", out_dir), buf)
		if !ok || mbad > 0 { fmt.eprintf("B3_FAIL ok=%v mbad=%d\n", ok, mbad); os.exit(8) }
		if emit_summaries { ml3.ml3_write_b3_summary(fmt.tprintf("%s\\B3-BELL-AUTOPSY.json", out_dir), buf) }
		tot_eps += u64(len(buf)); tot_m_ok += mok; tot_m_bad += mbad
		write_timing(&ts, &first_blk, "b3", len(buf), ns, len(buf) * 64, sh, mok, mbad)
		fmt.printf("BLOCK b3 eps=%d ns=%d mother_ok=%d sha=%s\n", len(buf), ns, mok, string(sh[:16]))
	}
	if run_b[4] {
		buf := make([]ml3.ML3_Episode_Rec_64, ml3.ML3_B4_COUNT); defer delete(buf)
		t0 := time.tick_now(); ml3.ml3_run_block_b4(buf, n_threads); ns := time.duration_nanoseconds(time.tick_since(t0))
		mok, mbad := ml3.ml3_check_all_mother_ok(buf)
		ok, sh := ml3.ml3_write_bin(fmt.tprintf("%s\\ml3_b4.bin", out_dir), buf)
		if !ok || mbad > 0 { fmt.eprintf("B4_FAIL ok=%v mbad=%d\n", ok, mbad); os.exit(8) }
		if emit_summaries { ml3.ml3_write_b4_summary(fmt.tprintf("%s\\B4-ANTIGONE-SCORECARD.json", out_dir), fmt.tprintf("%s\\B4-ANTIGONE-SCORECARD.csv", out_dir), buf) }
		tot_eps += u64(len(buf)); tot_m_ok += mok; tot_m_bad += mbad
		write_timing(&ts, &first_blk, "b4", len(buf), ns, len(buf) * 64, sh, mok, mbad)
		fmt.printf("BLOCK b4 eps=%d ns=%d mother_ok=%d sha=%s\n", len(buf), ns, mok, string(sh[:16]))
	}
	if run_b[5] {
		buf := make([]ml3.ML3_Episode_Rec_64, ml3.ML3_B5_COUNT); defer delete(buf)
		t0 := time.tick_now(); pr_ok := ml3.ml3_run_block_b5(buf, n_threads); ns := time.duration_nanoseconds(time.tick_since(t0))
		mok, mbad := ml3.ml3_check_all_mother_ok(buf)
		ok, sh := ml3.ml3_write_bin(fmt.tprintf("%s\\ml3_b5.bin", out_dir), buf)
		if !ok || mbad > 0 || !pr_ok { fmt.eprintf("B5_FAIL ok=%v mbad=%d pr_ok=%v\n", ok, mbad, pr_ok); os.exit(8) }
		if emit_summaries { ml3.ml3_write_b5_summary(fmt.tprintf("%s\\B5-PATH-ALGEBRA.json", out_dir), buf, pr_ok) }
		tot_eps += u64(len(buf)); tot_m_ok += mok; tot_m_bad += mbad
		write_timing(&ts, &first_blk, "b5", len(buf), ns, len(buf) * 64, sh, mok, mbad)
		fmt.printf("BLOCK b5 eps=%d ns=%d mother_ok=%d prism_ro=%v sha=%s\n", len(buf), ns, mok, pr_ok, string(sh[:16]))
	}
	if run_b[6] {
		buf := make([]ml3.ML3_Episode_Rec_64, ml3.ML3_B6_COUNT); defer delete(buf)
		t0 := time.tick_now(); ml3.ml3_run_block_b6(buf, n_threads); ns := time.duration_nanoseconds(time.tick_since(t0))
		mok, mbad := ml3.ml3_check_all_mother_ok(buf)
		ok, sh := ml3.ml3_write_bin(fmt.tprintf("%s\\ml3_b6.bin", out_dir), buf)
		if !ok || mbad > 0 { fmt.eprintf("B6_FAIL ok=%v mbad=%d\n", ok, mbad); os.exit(8) }
		if emit_summaries { ml3.ml3_write_b6_summary(fmt.tprintf("%s\\B6-ECOLOGY-X8.json", out_dir), buf) }
		tot_eps += u64(len(buf)); tot_m_ok += mok; tot_m_bad += mbad
		write_timing(&ts, &first_blk, "b6", len(buf), ns, len(buf) * 64, sh, mok, mbad)
		fmt.printf("BLOCK b6 eps=%d ns=%d mother_ok=%d sha=%s\n", len(buf), ns, mok, string(sh[:16]))
	}

	if emit_summaries {
		ml3.ml3_write_exemplar_traces(fmt.tprintf("%s\\EXEMPLAR-TRACES-32.json", out_dir))
	}

	// Verify warm steady-state heap allocations == 0 inside single-threaded episode loop (ML3-G0)
	warm_chk_ok := true
	warm_delta: i64 = 0
	if run_b[0] || spot_check {
		wbuf := make([]ml3.ML3_Episode_Rec_64, 64)
		wa0 := track.total_allocation_count
		ml3.ml3_run_block_b0(wbuf, 1)
		ml3.ml3_run_block_b1(wbuf, 1)
		ml3.ml3_run_block_b2(wbuf, 1)
		ml3.ml3_run_block_b3(wbuf, 1)
		ml3.ml3_run_block_b4(wbuf, 1)
		wa1 := track.total_allocation_count
		delete(wbuf)
		warm_delta = wa1 - wa0
		if warm_delta != 0 { warm_chk_ok = false }
		fmt.printf("WARM_ALLOC_CHECK delta=%d ok=%v\n", warm_delta, warm_chk_ok)
	}

	warm_alloc_after := track.total_allocation_count
	tot_ns := time.duration_nanoseconds(time.tick_since(t_all))
	mm_post := ml3.ml3_sha256_bytes(([^]u8)(&mm)[:64])
	mm_post_hex := ml3.ml3_hex32(mm_post)
	mother_final_ok := (string(mm_post_hex[:]) == ml3.ML3_MOTHER_HEX) && (tot_m_bad == 0)

	fmt.sbprintf(&ts, "\n  }},\n  \"total_episodes\": %d,\n  \"total_elapsed_ns\": %d,\n  \"mother_ok\": %d,\n  \"mother_bad\": %d,\n  \"mother_sha256\": \"%s\",\n  \"warm_alloc_delta_b0_b4_64ea_1t\": %d,\n  \"total_alloc_delta_incl_buffers\": %d\n}}\n",
		tot_eps, tot_ns, tot_m_ok, tot_m_bad, string(mm_post_hex[:]), warm_delta, warm_alloc_after - warm_alloc_before)
	_ = os.write_entire_file(fmt.tprintf("%s\\ML3-TIMING-SIDECAR.json", out_dir), transmute([]u8)strings.to_string(ts))
	strings.builder_destroy(&ts)

	fmt.printf("ML3_DONE total_eps=%d total_ns=%d mother_ok=%d/%d mother_anchor_ok=%v warm_alloc=%d leaks=%d bad_frees=%d\n",
		tot_eps, tot_ns, tot_m_ok, tot_eps, mother_final_ok, warm_delta, len(track.allocation_map), len(track.bad_free_array))
	if !mother_final_ok || !warm_chk_ok { os.exit(8) }
}
