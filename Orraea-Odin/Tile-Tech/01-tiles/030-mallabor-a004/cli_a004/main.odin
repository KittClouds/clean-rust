package main

// ============================================================================
// MALLABOR-a004 CLI: mallabor_a004.exe
// ML4-G0..G4: pure integer, 0 warm allocs, 0 leaks, 1T==16T, RUN-01==RUN-02,
// pre-run sanity assertions stopping harness bugs cold (ML4-G2).
// ============================================================================

import "core:fmt"
import "core:mem"
import "core:os"
import "core:strconv"
import "core:strings"
import "core:time"
import ml4 "../src"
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
			ok, msg := ml4.ml4_cold_write_cmd(args[2], u32(hz))
			fmt.println(msg); if !ok { os.exit(2) }; os.exit(0)
		}
		if args[1] == "--cold-tamper" {
			caught, msg := ml4.ml4_cold_tamper_cmd(args[2], u32(hz))
			fmt.println(msg); if !caught { os.exit(3) }; os.exit(0)
		}
		ok, msg := ml4.ml4_cold_verify_cmd(args[2], u32(hz))
		fmt.println(msg); if !ok { os.exit(4) }; os.exit(0)
	}

	n_threads := 16
	out_dir := "C:\\orraea-odin-target\\mallabor-a004\\run01"
	emit_sum := false
	spot_chk := false
	run_all := false

	i := 1
	for i < len(args) {
		a := args[i]
		if a == "--all" { run_all = true }
		else if a == "--summaries" { emit_sum = true }
		else if a == "--spot-1t-16t" { spot_chk = true }
		else if a == "--threads" && i + 1 < len(args) {
			i += 1
			v, ok := strconv.parse_int(args[i], 10)
			if ok && v >= 1 && v <= 64 { n_threads = v }
		} else if a == "--out" && i + 1 < len(args) {
			i += 1; out_dir = args[i]
		}
		i += 1
	}
	if !run_all && !spot_chk { run_all = true; emit_sum = true }

	mm := ml4.ml4_mother_from_ml(ml.ml_make_mother())
	mm_hex := ml4.ml4_hex32(ml4.ml4_sha256_bytes(([^]u8)(&mm)[:64]))
	if string(mm_hex[:]) != ml4.ML4_MOTHER_HEX {
		fmt.eprintf("MOTHER_ANCHOR_MISMATCH got=%s\n", string(mm_hex[:])); os.exit(6)
	}
	_ = os.make_directory_all(out_dir)

	if spot_chk {
		all_ok := true
		b1a := make([]ml4.ML4_Episode_Rec_64, 512); defer delete(b1a)
		b1b := make([]ml4.ML4_Episode_Rec_64, 512); defer delete(b1b)
		ml4.ml4_run_m1(b1a, 1); ml4.ml4_run_m1(b1b, 16)
		if ml4.ml4_sha256_bytes(([^]u8)(raw_data(b1a))[:512 * 64]) != ml4.ml4_sha256_bytes(([^]u8)(raw_data(b1b))[:512 * 64]) { all_ok = false; fmt.eprintln("SPOT_FAIL m1") }

		b2a := make([]ml4.ML4_Episode_Rec_64, ml4.ML4_M2_COUNT); defer delete(b2a)
		b2b := make([]ml4.ML4_Episode_Rec_64, ml4.ML4_M2_COUNT); defer delete(b2b)
		ml4.ml4_run_m2(b2a, 1); ml4.ml4_run_m2(b2b, 16)
		if ml4.ml4_sha256_bytes(([^]u8)(raw_data(b2a))[:len(b2a) * 64]) != ml4.ml4_sha256_bytes(([^]u8)(raw_data(b2b))[:len(b2b) * 64]) { all_ok = false; fmt.eprintln("SPOT_FAIL m2") }

		b3a := make([]ml4.ML4_Episode_Rec_64, 700); defer delete(b3a)
		b3b := make([]ml4.ML4_Episode_Rec_64, 700); defer delete(b3b)
		ml4.ml4_run_m3(b3a, 1); ml4.ml4_run_m3(b3b, 16)
		if ml4.ml4_sha256_bytes(([^]u8)(raw_data(b3a))[:700 * 64]) != ml4.ml4_sha256_bytes(([^]u8)(raw_data(b3b))[:700 * 64]) { all_ok = false; fmt.eprintln("SPOT_FAIL m3") }

		b4a := make([]ml4.ML4_Episode_Rec_64, 512); defer delete(b4a)
		b4b := make([]ml4.ML4_Episode_Rec_64, 512); defer delete(b4b)
		ml4.ml4_run_m4(b4a, 1); ml4.ml4_run_m4(b4b, 16)
		if ml4.ml4_sha256_bytes(([^]u8)(raw_data(b4a))[:512 * 64]) != ml4.ml4_sha256_bytes(([^]u8)(raw_data(b4b))[:512 * 64]) { all_ok = false; fmt.eprintln("SPOT_FAIL m4") }

		b5a := make([]ml4.ML4_Episode_Rec_64, ml4.ML4_M5_COUNT); defer delete(b5a)
		b5b := make([]ml4.ML4_Episode_Rec_64, ml4.ML4_M5_COUNT); defer delete(b5b)
		p1 := ml4.ml4_run_m5(b5a, 1); p2 := ml4.ml4_run_m5(b5b, 16)
		if !p1 || !p2 || ml4.ml4_sha256_bytes(([^]u8)(raw_data(b5a))[:len(b5a) * 64]) != ml4.ml4_sha256_bytes(([^]u8)(raw_data(b5b))[:len(b5b) * 64]) { all_ok = false; fmt.eprintln("SPOT_FAIL m5") }

		fmt.printf("SPOT_1T_16T_OK=%v (m1=512, m2=%d full, m3=700, m4=512, m5=%d full)\n", all_ok, ml4.ML4_M2_COUNT, ml4.ML4_M5_COUNT)
		if !all_ok { os.exit(7) }
		if !run_all { os.exit(0) }
	}

	// ML4-G2 Pre-Run Sanity: True_Tyrant sign flip MUST hold before accepting M3!
	tt_ok, p1_off_ex, p1_on_ex, p2_off_ex, p2_on_ex, p1_off_c, p1_on_c, p2_off_c, p2_on_c := ml4.ml4_sanity_true_tyrant()
	fmt.printf("ML4_G2_TRUE_TYRANT ok=%v P1(off=%d/%dc, on=%d/%dc) P2(off=%d/%dc, on=%d/%dc)\n",
		tt_ok, p1_off_ex, p1_off_c, p1_on_ex, p1_on_c, p2_off_ex, p2_off_c, p2_on_ex, p2_on_c)
	if !tt_ok {
		fmt.eprintln("ML4_G2_FAIL True_Tyrant did not flip sign cleanly!")
		os.exit(11)
	}

	ts: strings.Builder; strings.builder_init(&ts)
	fmt.sbprintf(&ts, "{{\n  \"schema\": \"ml4-timing-sidecar-v1\",\n  \"threads\": %d,\n  \"blocks\": {{\n", n_threads)
	t_all := time.tick_now()
	tot_eps: u64 = 0; tot_ok: u64 = 0; tot_bad: u64 = 0

	wt := proc(b: ^strings.Builder, comma: bool, nm: string, eps: int, ns: i64, bytes: int, sh: [64]u8, mok, mbad: u64) {
		sl := sh
		fmt.sbprintf(b, "    \"%s\": {{\"episodes\": %d, \"elapsed_ns\": %d, \"bytes\": %d, \"sha256\": \"%s\", \"mother_ok\": %d, \"mother_bad\": %d}}%s\n",
			nm, eps, ns, bytes, string(sl[:]), mok, mbad, "," if comma else "")
	}

	// M1
	m1 := make([]ml4.ML4_Episode_Rec_64, ml4.ML4_M1_COUNT); defer delete(m1)
	t0 := time.tick_now(); ml4.ml4_run_m1(m1, n_threads); ns1 := time.duration_nanoseconds(time.tick_since(t0))
	mok1, mbad1 := ml4.ml4_check_mother(m1)
	ok1, sh1 := ml4.ml4_write_bin(fmt.tprintf("%s\\ml4_m1.bin", out_dir), m1)
	if !ok1 || mbad1 > 0 { os.exit(8) }
	if emit_sum { ml4.ml4_write_m1_summary(fmt.tprintf("%s\\M1-MUSEUM.json", out_dir), m1) }
	wt(&ts, true, "m1", len(m1), ns1, len(m1) * 64, sh1, mok1, mbad1)
	tot_eps += u64(len(m1)); tot_ok += mok1; tot_bad += mbad1
	fmt.printf("BLOCK m1 eps=%d ns=%d mother_ok=%d sha=%s\n", len(m1), ns1, mok1, string(sh1[:16]))

	// M2 + ML4-G2 checks (P0 drift == 0, P1..P6 exits > 0 on all regimes!)
	m2 := make([]ml4.ML4_Episode_Rec_64, ml4.ML4_M2_COUNT); defer delete(m2)
	t0 = time.tick_now(); ml4.ml4_run_m2(m2, n_threads); ns2 := time.duration_nanoseconds(time.tick_since(t0))
	mok2, mbad2 := ml4.ml4_check_mother(m2)
	ok2, sh2 := ml4.ml4_write_bin(fmt.tprintf("%s\\ml4_m2.bin", out_dir), m2)
	if !ok2 || mbad2 > 0 { os.exit(8) }
	p0_drift, min_p16_ex := ml4.ml4_write_m2_summary(fmt.tprintf("%s\\M2-CATHEDRAL-COMMONS.json", out_dir), m2)
	fmt.printf("ML4_G2_M2 p0_seed_drift=%d min_p1_6_exits=%d\n", p0_drift, min_p16_ex)
	if p0_drift != 0 || min_p16_ex <= 0 {
		fmt.eprintln("ML4_G2_FAIL M2 sanity failed!"); os.exit(12)
	}
	wt(&ts, true, "m2", len(m2), ns2, len(m2) * 64, sh2, mok2, mbad2)
	tot_eps += u64(len(m2)); tot_ok += mok2; tot_bad += mbad2
	fmt.printf("BLOCK m2 eps=%d ns=%d mother_ok=%d sha=%s\n", len(m2), ns2, mok2, string(sh2[:16]))

	// M3
	m3 := make([]ml4.ML4_Episode_Rec_64, ml4.ML4_M3_COUNT); defer delete(m3)
	t0 = time.tick_now(); ml4.ml4_run_m3(m3, n_threads); ns3 := time.duration_nanoseconds(time.tick_since(t0))
	mok3, mbad3 := ml4.ml4_check_mother(m3)
	ok3, sh3 := ml4.ml4_write_bin(fmt.tprintf("%s\\ml4_m3.bin", out_dir), m3)
	if !ok3 || mbad3 > 0 { os.exit(8) }
	if emit_sum { ml4.ml4_write_m3_summary(fmt.tprintf("%s\\M3-ISONOMIA-SCORECARD.json", out_dir), fmt.tprintf("%s\\M3-ISONOMIA-SCORECARD.csv", out_dir), m3) }
	wt(&ts, true, "m3", len(m3), ns3, len(m3) * 64, sh3, mok3, mbad3)
	tot_eps += u64(len(m3)); tot_ok += mok3; tot_bad += mbad3
	fmt.printf("BLOCK m3 eps=%d ns=%d mother_ok=%d sha=%s\n", len(m3), ns3, mok3, string(sh3[:16]))

	// M4
	m4 := make([]ml4.ML4_Episode_Rec_64, ml4.ML4_M4_COUNT); defer delete(m4)
	t0 = time.tick_now(); ml4.ml4_run_m4(m4, n_threads); ns4 := time.duration_nanoseconds(time.tick_since(t0))
	mok4, mbad4 := ml4.ml4_check_mother(m4)
	ok4, sh4 := ml4.ml4_write_bin(fmt.tprintf("%s\\ml4_m4.bin", out_dir), m4)
	if !ok4 || mbad4 > 0 { os.exit(8) }
	wt(&ts, true, "m4", len(m4), ns4, len(m4) * 64, sh4, mok4, mbad4)
	tot_eps += u64(len(m4)); tot_ok += mok4; tot_bad += mbad4
	fmt.printf("BLOCK m4 eps=%d ns=%d mother_ok=%d sha=%s\n", len(m4), ns4, mok4, string(sh4[:16]))

	// M5 + ML4-G2 check: PRISM V_S(3) MUST have > 1 distinct value!
	m5 := make([]ml4.ML4_Episode_Rec_64, ml4.ML4_M5_COUNT); defer delete(m5)
	t0 = time.tick_now(); pr_ok := ml4.ml4_run_m5(m5, n_threads); ns5 := time.duration_nanoseconds(time.tick_since(t0))
	mok5, mbad5 := ml4.ml4_check_mother(m5)
	ok5, sh5 := ml4.ml4_write_bin(fmt.tprintf("%s\\ml4_m5.bin", out_dir), m5)
	if !ok5 || mbad5 > 0 || !pr_ok { os.exit(8) }
	seen_v: [65]bool; dist_ch := 0; seen_l: [65]bool; dist_lr := 0
	for r in m5 {
		vc := r.aux_a
		if vc >= 0 && vc < 65 && !seen_v[vc] { seen_v[vc] = true; dist_ch += 1 }
		vl := r.aux_b & 0xFFFF
		if vl >= 0 && vl < 65 && !seen_l[vl] { seen_l[vl] = true; dist_lr += 1 }
	}
	fmt.printf("ML4_G2_M5 prism_ro=%v distinct_cold_h_v3=%d distinct_lru_v3=%d\n", pr_ok, dist_ch, dist_lr)
	if dist_ch <= 1 && dist_lr <= 1 { fmt.eprintln("ML4_G2_FAIL M5 PRISM constant!"); os.exit(13) }
	wt(&ts, false, "m5", len(m5), ns5, len(m5) * 64, sh5, mok5, mbad5)
	tot_eps += u64(len(m5)); tot_ok += mok5; tot_bad += mbad5
	fmt.printf("BLOCK m5 eps=%d ns=%d mother_ok=%d prism_ro=%v sha=%s\n", len(m5), ns5, mok5, pr_ok, string(sh5[:16]))

	// Zero warm steady-state allocations check (ML4-G0)
	wbuf := make([]ml4.ML4_Episode_Rec_64, 64)
	wa0 := track.total_allocation_count
	ml4.ml4_run_m1(wbuf, 1); ml4.ml4_run_m3(wbuf, 1); ml4.ml4_run_m4(wbuf, 1)
	wa1 := track.total_allocation_count
	delete(wbuf)
	warm_delta := wa1 - wa0

	tot_ns := time.duration_nanoseconds(time.tick_since(t_all))
	mm_post_h := ml4.ml4_hex32(ml4.ml4_sha256_bytes(([^]u8)(&mm)[:64]))
	m_final_ok := (string(mm_post_h[:]) == ml4.ML4_MOTHER_HEX) && (tot_bad == 0)

	fmt.sbprintf(&ts, "  }},\n  \"total_episodes\": %d,\n  \"total_elapsed_ns\": %d,\n  \"mother_ok\": %d,\n  \"mother_bad\": %d,\n  \"mother_sha256\": \"%s\",\n  \"warm_alloc_delta_1t\": %d,\n  \"true_tyrant_sanity\": {{\"ok\": %v, \"p1_off_ex\": %d, \"p1_on_ex\": %d, \"p2_off_ex\": %d, \"p2_on_ex\": %d}},\n  \"m2_sanity\": {{\"p0_seed_drift\": %d, \"min_p1_6_exits\": %d}},\n  \"m5_sanity\": {{\"distinct_cold_h_v3\": %d, \"distinct_lru_v3\": %d}}\n}}\n",
		tot_eps, tot_ns, tot_ok, tot_bad, string(mm_post_h[:]), warm_delta,
		tt_ok, p1_off_ex, p1_on_ex, p2_off_ex, p2_on_ex, p0_drift, min_p16_ex, dist_ch, dist_lr)
	_ = os.write_entire_file(fmt.tprintf("%s\\ML4-TIMING-SIDECAR.json", out_dir), transmute([]u8)strings.to_string(ts))
	strings.builder_destroy(&ts)

	fmt.printf("ML4_DONE total_eps=%d total_ns=%d mother_ok=%d/%d warm_alloc=%d leaks=%d bad_frees=%d\n",
		tot_eps, tot_ns, tot_ok, tot_eps, warm_delta, len(track.allocation_map), len(track.bad_free_array))
	if !m_final_ok || warm_delta != 0 { os.exit(8) }
}
