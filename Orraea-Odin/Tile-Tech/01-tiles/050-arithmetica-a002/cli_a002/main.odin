package arithmetica_a002_cli

import "core:fmt"
import "core:mem"
import "core:os"
import "core:strconv"
import "core:time"
import ar2 "../src"

ar2_write_recs :: proc(path: string, recs: []ar2.AR2_Episode_Rec_64) -> bool {
	if len(recs) == 0 { return os.write_entire_file(path, nil) == nil }
	raw := ([^]u8)(raw_data(recs))[:len(recs) * size_of(ar2.AR2_Episode_Rec_64)]
	return os.write_entire_file(path, raw) == nil
}

ar2_run_main :: proc() -> int {
	args := os.args[1:]
	n_threads := 16
	fixture_dir := "C:/orraea-odin-target/arithmetica-a002/fixture"
	oph_dir := "C:/orraea-odin-target/ophione-r1/ophione-r1-frozen-capsule"
	ten_dir := "C:/orraea-odin-target/tenaea-r1/tenaea-r1-frozen-capsule"
	zen_dir := "C:/orraea-odin-target/zenia-r1/zenia-r1-frozen-capsule"
	ar1_dir := "C:/orraea-odin-target/arithmetica-a001/arithmetica-capsule-pack"
	out_dir := "C:/orraea-odin-target/arithmetica-a002/run1"
	pack_dir := "C:/orraea-odin-target/arithmetica-a002/arithmetica-a002-capsule-pack"
	run_all := false
	spot_check := false
	cold_write := false
	cold_verify := false
	cold_tamper := false
	cold_h: u32 = 0

	i := 0
	for i < len(args) {
		switch args[i] {
		case "--all":         run_all = true
		case "--spot-1t-16t": spot_check = true
		case "--cold-write":  cold_write = true
		case "--cold-verify": cold_verify = true
		case "--cold-tamper": cold_tamper = true
		case "--threads":
			if i + 1 < len(args) { i += 1; if v, ok := strconv.parse_int(args[i], 10); ok && v >= 1 && v <= 64 { n_threads = v } }
		case "--fixture-dir": if i + 1 < len(args) { i += 1; fixture_dir = args[i] }
		case "--ophione-cap": if i + 1 < len(args) { i += 1; oph_dir = args[i] }
		case "--tenaea-cap":  if i + 1 < len(args) { i += 1; ten_dir = args[i] }
		case "--zenia-cap":   if i + 1 < len(args) { i += 1; zen_dir = args[i] }
		case "--ar1-pack":    if i + 1 < len(args) { i += 1; ar1_dir = args[i] }
		case "--out":         if i + 1 < len(args) { i += 1; out_dir = args[i] }
		case "--pack-dir":    if i + 1 < len(args) { i += 1; pack_dir = args[i] }
		case "--h-tag":
			if i + 1 < len(args) { i += 1; if v, ok := strconv.parse_int(args[i], 10); ok && v >= 0 { cold_h = u32(v) } }
		}
		i += 1
	}

	boot, berr := ar2.ar2_quad_boot(oph_dir, ten_dir, zen_dir, ar1_dir)
	if !boot.ok { fmt.eprintf("QUAD_BOOT_FAIL: %s\n", berr); return 2 }
	fmt.printf("QUAD_BOOT_OK mother=%s rb=%d sc=%d hd=%d\n",
		string(boot.mother_sha_hex[:16]), boot.max_reopen_b, boot.max_reopen_sha, boot.max_handles)

	if cold_write || cold_verify || cold_tamper {
		if cold_write {
			wr := ar2.ar2_export_capsule_pack(pack_dir, &boot, cold_h, cold_h == 0)
			if !wr.ok { fmt.eprintf("COLD_WRITE_FAIL\n"); return 3 }
			fmt.printf("COLD_WRITE_OK h=%d abi=0x%08x digest=%s\n", cold_h, wr.envelope_abi, string(wr.digest_hex[:16]))
		}
		if cold_verify {
			vr := ar2.ar2_verify_capsule_pack(pack_dir, &boot, cold_h, cold_h == 0)
			if !vr.ok { fmt.eprintf("COLD_VERIFY_FAIL h=%d\n", cold_h); return 4 }
			fmt.printf("COLD_VERIFY_OK h=%d rb=%d sc=%d hd=%d digest=%s\n",
				cold_h, vr.reopen_payload_bytes, vr.reopen_payload_sha_checks, vr.max_live_handles, string(vr.digest_hex[:16]))
		}
		if cold_tamper {
			ref, tot := ar2.ar2_tamper_capsule_pack(pack_dir, &boot)
			fmt.printf("COLD_TAMPER_OK refused=%d/%d\n", ref, tot)
			if ref != tot { return 5 }
		}
		if !run_all && !spot_check { return 0 }
	}

	fx, fx_ok, ferr := ar2.ar2_load_wave2_fixtures(fixture_dir)
	if !fx_ok { fmt.eprintf("FIXTURE_LOAD_FAIL: %s\n", ferr); return 6 }
	defer ar2.ar2_free_fixtures(&fx)
	ctx := ar2.AR2_Ctx{fx = &fx, boot = &boot}

	if spot_check {
		s1 := make([]ar2.AR2_Episode_Rec_64, ar2.AR2_B1_COUNT); defer delete(s1)
		s2 := make([]ar2.AR2_Episode_Rec_64, ar2.AR2_B2_COUNT); defer delete(s2)
		s3 := make([]ar2.AR2_Episode_Rec_64, ar2.AR2_B3_COUNT); defer delete(s3)
		s4 := make([]ar2.AR2_Episode_Rec_64, ar2.AR2_B4_COUNT); defer delete(s4)
		s5 := make([]ar2.AR2_Episode_Rec_64, ar2.AR2_B5_COUNT); defer delete(s5)
		s6 := make([]ar2.AR2_Episode_Rec_64, ar2.AR2_B6_COUNT); defer delete(s6)

		t1 := make([]ar2.AR2_Episode_Rec_64, ar2.AR2_B1_COUNT); defer delete(t1)
		t2 := make([]ar2.AR2_Episode_Rec_64, ar2.AR2_B2_COUNT); defer delete(t2)
		t3 := make([]ar2.AR2_Episode_Rec_64, ar2.AR2_B3_COUNT); defer delete(t3)
		t4 := make([]ar2.AR2_Episode_Rec_64, ar2.AR2_B4_COUNT); defer delete(t4)
		t5 := make([]ar2.AR2_Episode_Rec_64, ar2.AR2_B5_COUNT); defer delete(t5)
		t6 := make([]ar2.AR2_Episode_Rec_64, ar2.AR2_B6_COUNT); defer delete(t6)

		ar2.ar2_run_parallel(s1, 1, &ctx, ar2.ar2_run_b1_range)
		ar2.ar2_run_parallel(s2, 1, &ctx, ar2.ar2_run_b2_range)
		ar2.ar2_run_parallel(s3, 1, &ctx, ar2.ar2_run_b3_range)
		ar2.ar2_run_parallel(s4, 1, &ctx, ar2.ar2_run_b4_range)
		ar2.ar2_run_parallel(s5, 1, &ctx, ar2.ar2_run_b5_range)
		ar2.ar2_run_parallel(s6, 1, &ctx, ar2.ar2_run_b6_range)

		ar2.ar2_run_parallel(t1, 16, &ctx, ar2.ar2_run_b1_range)
		ar2.ar2_run_parallel(t2, 16, &ctx, ar2.ar2_run_b2_range)
		ar2.ar2_run_parallel(t3, 16, &ctx, ar2.ar2_run_b3_range)
		ar2.ar2_run_parallel(t4, 16, &ctx, ar2.ar2_run_b4_range)
		ar2.ar2_run_parallel(t5, 16, &ctx, ar2.ar2_run_b5_range)
		ar2.ar2_run_parallel(t6, 16, &ctx, ar2.ar2_run_b6_range)

		ok1 := ar2.ar2_hash_records(s1) == ar2.ar2_hash_records(t1)
		ok2 := ar2.ar2_hash_records(s2) == ar2.ar2_hash_records(t2)
		ok3 := ar2.ar2_hash_records(s3) == ar2.ar2_hash_records(t3)
		ok4 := ar2.ar2_hash_records(s4) == ar2.ar2_hash_records(t4)
		ok5 := ar2.ar2_hash_records(s5) == ar2.ar2_hash_records(t5)
		ok6 := ar2.ar2_hash_records(s6) == ar2.ar2_hash_records(t6)
		all_eq := ok1 && ok2 && ok3 && ok4 && ok5 && ok6
		fmt.printf("SPOT_1T_16T b1=%v b2=%v b3=%v b4=%v b5=%v b6=%v ALL=%v\n", ok1, ok2, ok3, ok4, ok5, ok6, all_eq)
		if !all_eq { return 7 }
		if !run_all { return 0 }
	}

	if run_all {
		if os.make_directory_all(out_dir) != nil { fmt.eprintf("MKDIR_FAIL\n"); return 8 }
		t0 := time.tick_now()
		b1 := make([]ar2.AR2_Episode_Rec_64, ar2.AR2_B1_COUNT); defer delete(b1)
		b2 := make([]ar2.AR2_Episode_Rec_64, ar2.AR2_B2_COUNT); defer delete(b2)
		b3 := make([]ar2.AR2_Episode_Rec_64, ar2.AR2_B3_COUNT); defer delete(b3)
		b4 := make([]ar2.AR2_Episode_Rec_64, ar2.AR2_B4_COUNT); defer delete(b4)
		b5 := make([]ar2.AR2_Episode_Rec_64, ar2.AR2_B5_COUNT); defer delete(b5)
		b6 := make([]ar2.AR2_Episode_Rec_64, ar2.AR2_B6_COUNT); defer delete(b6)

		ar2.ar2_run_parallel(b1, n_threads, &ctx, ar2.ar2_run_b1_range)
		ar2.ar2_run_parallel(b2, n_threads, &ctx, ar2.ar2_run_b2_range)
		ar2.ar2_run_parallel(b3, n_threads, &ctx, ar2.ar2_run_b3_range)
		ar2.ar2_run_parallel(b4, n_threads, &ctx, ar2.ar2_run_b4_range)
		ar2.ar2_run_parallel(b5, n_threads, &ctx, ar2.ar2_run_b5_range)
		ar2.ar2_run_parallel(b6, n_threads, &ctx, ar2.ar2_run_b6_range)
		dt_ms := time.duration_milliseconds(time.tick_since(t0))

		slices := [6][]ar2.AR2_Episode_Rec_64{b1, b2, b3, b4, b5, b6}
		names  := [6]string{"ar2_b1.bin", "ar2_b2.bin", "ar2_b3.bin", "ar2_b4.bin", "ar2_b5.bin", "ar2_b6.bin"}
		hashes: [6][64]u8
		counts: [6]int
		m_ok := 0; b6_cw := 0; b1_fa := 0; b4_ta := 0
		for k in 0 ..< 6 {
			sl := slices[k]
			counts[k] = len(sl)
			hashes[k] = ar2.ar2_hash_records(sl)
			if !ar2_write_recs(fmt.tprintf("%s/%s", out_dir, names[k]), sl) { return 9 }
			for r in sl {
				if (r.flags & ar2.AR2_FLAG_MOTHER_OK) != 0 { m_ok += 1 }
				if k == 0 && r.metric_d_i32 != 0 { b1_fa += 1 }
				if k == 3 && (r.flags & ar2.AR2_FLAG_TORSION_AMBIG) != 0 { b4_ta += 1 }
				if k == 5 && (r.flags & ar2.AR2_FLAG_CORRUPT_WRITE) != 0 { b6_cw += 1 }
			}
		}
		if !ar2.ar2_write_summary_json(out_dir, &boot, hashes, counts, m_ok, b6_cw, b1_fa, b4_ta) { return 10 }
		fmt.printf("AR2_RUN_OK threads=%d episodes=%d mother_ok=%d b1_fa=%d b4_tors=%d b6_corrupt=%d ms=%.3f\n",
			n_threads, ar2.AR2_TOTAL, m_ok, b1_fa, b4_ta, b6_cw, dt_ms)
		fmt.printf("  b1=%s\n  b2=%s\n  b3=%s\n  b4=%s\n  b5=%s\n  b6=%s\n",
			string(hashes[0][:]), string(hashes[1][:]), string(hashes[2][:]),
			string(hashes[3][:]), string(hashes[4][:]), string(hashes[5][:]))
	}
	return 0
}

main :: proc() {
	track: mem.Tracking_Allocator
	mem.tracking_allocator_init(&track, context.allocator)
	context.allocator = mem.tracking_allocator(&track)
	rc := ar2_run_main()
	leaks := len(track.allocation_map)
	bad_frees := len(track.bad_free_array)
	mem.tracking_allocator_destroy(&track)
	fmt.printf("MEM leaks=%d bad_frees=%d\n", leaks, bad_frees)
	if rc != 0 { os.exit(rc) }
	if leaks != 0 || bad_frees != 0 { os.exit(11) }
}
