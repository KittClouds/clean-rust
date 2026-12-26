package arithmetica_a001_cli

import "core:fmt"
import "core:mem"
import "core:os"
import "core:strconv"
import "core:time"
import ar1 "../src"

ar1_write_recs :: proc(path: string, recs: []ar1.AR1_Episode_Rec_64) -> bool {
	if len(recs) == 0 { return os.write_entire_file(path, nil) == nil }
	raw := ([^]u8)(raw_data(recs))[:len(recs) * size_of(ar1.AR1_Episode_Rec_64)]
	return os.write_entire_file(path, raw) == nil
}

ar1_run_main :: proc() -> int {
	args := os.args[1:]
	n_threads := 16
	fixture_dir := "C:/orraea-odin-target/arithmetica-a001/fixture"
	oph_dir := "C:/orraea-odin-target/ophione-r1/ophione-r1-frozen-capsule"
	ten_dir := "C:/orraea-odin-target/tenaea-r1/tenaea-r1-frozen-capsule"
	zen_dir := "C:/orraea-odin-target/zenia-r1/zenia-r1-frozen-capsule"
	out_dir := "C:/orraea-odin-target/arithmetica-a001/run"
	pack_dir := "C:/orraea-odin-target/arithmetica-a001/arithmetica-capsule-pack"
	run_all := false
	spot_check := false
	write_sums := false
	cold_write := false
	cold_verify := false
	cold_tamper := false
	cold_h: u32 = 0

	i := 0
	for i < len(args) {
		a := args[i]
		switch a {
		case "--all":         run_all = true
		case "--spot-1t-16t": spot_check = true
		case "--summaries":   write_sums = true
		case "--cold-write":  cold_write = true
		case "--cold-verify": cold_verify = true
		case "--cold-tamper": cold_tamper = true
		case "--threads":
			if i + 1 < len(args) {
				i += 1
				if v, ok := strconv.parse_int(args[i], 10); ok && v >= 1 && v <= 64 { n_threads = v }
			}
		case "--fixture-dir": if i + 1 < len(args) { i += 1; fixture_dir = args[i] }
		case "--ophione-cap": if i + 1 < len(args) { i += 1; oph_dir = args[i] }
		case "--tenaea-cap":  if i + 1 < len(args) { i += 1; ten_dir = args[i] }
		case "--zenia-cap":   if i + 1 < len(args) { i += 1; zen_dir = args[i] }
		case "--out":         if i + 1 < len(args) { i += 1; out_dir = args[i] }
		case "--pack-dir":    if i + 1 < len(args) { i += 1; pack_dir = args[i] }
		case "--h-tag":
			if i + 1 < len(args) {
				i += 1
				if v, ok := strconv.parse_int(args[i], 10); ok && v >= 0 { cold_h = u32(v) }
			}
		}
		i += 1
	}

	boot, berr := ar1.ar1_triple_boot(oph_dir, ten_dir, zen_dir)
	if !boot.ok {
		fmt.eprintf("TRIPLE_BOOT_FAIL: %s\n", berr)
		return 2
	}
	fmt.printf("TRIPLE_BOOT_OK mother=%s oph_rb=%d ten_rb=%d zen_rb=%d\n",
		string(boot.mother_sha_hex[:16]), boot.ophione_reopen_b, boot.tenaea_reopen_b, boot.zenia_reopen_b)

	if cold_write || cold_verify || cold_tamper {
		if cold_write {
			wr := ar1.ar1_export_capsule_pack(pack_dir, &boot, cold_h, cold_h == 0)
			if !wr.ok { fmt.eprintf("COLD_WRITE_FAIL\n"); return 3 }
			fmt.printf("COLD_WRITE_OK h=%d abi=0x%08x digest=%s\n", cold_h, wr.envelope_abi, string(wr.digest_hex[:16]))
		}
		if cold_verify {
			vr := ar1.ar1_verify_capsule_pack(pack_dir, &boot, cold_h, cold_h == 0)
			if !vr.ok { fmt.eprintf("COLD_VERIFY_FAIL h=%d\n", cold_h); return 4 }
			fmt.printf("COLD_VERIFY_OK h=%d rb=%d sc=%d hd=%d digest=%s\n",
				cold_h, vr.reopen_payload_bytes, vr.reopen_payload_sha_checks, vr.max_live_handles, string(vr.digest_hex[:16]))
		}
		if cold_tamper {
			refused, total := ar1.ar1_tamper_capsule_pack(pack_dir, &boot)
			fmt.printf("COLD_TAMPER_OK refused=%d/%d\n", refused, total)
			if refused != total { return 5 }
		}
		if !run_all && !spot_check { return 0 }
	}

	fx, fx_ok, ferr := ar1.ar1_load_fixtures(fixture_dir)
	if !fx_ok {
		fmt.eprintf("FIXTURE_LOAD_FAIL: %s\n", ferr)
		return 6
	}
	defer ar1.ar1_free_fixtures(&fx)
	ctx := ar1.AR1_Ctx{fx = &fx, boot = &boot}

	if spot_check {
		s_a1 := make([]ar1.AR1_Episode_Rec_64, ar1.AR1_A1_COUNT); defer delete(s_a1)
		s_a2 := make([]ar1.AR1_Episode_Rec_64, ar1.AR1_A2_COUNT); defer delete(s_a2)
		s_a3 := make([]ar1.AR1_Episode_Rec_64, ar1.AR1_A3_COUNT); defer delete(s_a3)
		s_a4 := make([]ar1.AR1_Episode_Rec_64, ar1.AR1_A4_COUNT); defer delete(s_a4)
		s_a5 := make([]ar1.AR1_Episode_Rec_64, ar1.AR1_A5_COUNT); defer delete(s_a5)
		s_a6 := make([]ar1.AR1_Episode_Rec_64, ar1.AR1_A6_COUNT); defer delete(s_a6)

		t_a1 := make([]ar1.AR1_Episode_Rec_64, ar1.AR1_A1_COUNT); defer delete(t_a1)
		t_a2 := make([]ar1.AR1_Episode_Rec_64, ar1.AR1_A2_COUNT); defer delete(t_a2)
		t_a3 := make([]ar1.AR1_Episode_Rec_64, ar1.AR1_A3_COUNT); defer delete(t_a3)
		t_a4 := make([]ar1.AR1_Episode_Rec_64, ar1.AR1_A4_COUNT); defer delete(t_a4)
		t_a5 := make([]ar1.AR1_Episode_Rec_64, ar1.AR1_A5_COUNT); defer delete(t_a5)
		t_a6 := make([]ar1.AR1_Episode_Rec_64, ar1.AR1_A6_COUNT); defer delete(t_a6)

		ar1.ar1_run_parallel(s_a1, 1, &ctx, ar1.ar1_run_a1_range)
		ar1.ar1_run_parallel(s_a2, 1, &ctx, ar1.ar1_run_a2_range)
		ar1.ar1_run_parallel(s_a3, 1, &ctx, ar1.ar1_run_a3_range)
		ar1.ar1_run_parallel(s_a4, 1, &ctx, ar1.ar1_run_a4_range)
		ar1.ar1_run_parallel(s_a5, 1, &ctx, ar1.ar1_run_a5_range)
		ar1.ar1_run_parallel(s_a6, 1, &ctx, ar1.ar1_run_a6_range)

		ar1.ar1_run_parallel(t_a1, 16, &ctx, ar1.ar1_run_a1_range)
		ar1.ar1_run_parallel(t_a2, 16, &ctx, ar1.ar1_run_a2_range)
		ar1.ar1_run_parallel(t_a3, 16, &ctx, ar1.ar1_run_a3_range)
		ar1.ar1_run_parallel(t_a4, 16, &ctx, ar1.ar1_run_a4_range)
		ar1.ar1_run_parallel(t_a5, 16, &ctx, ar1.ar1_run_a5_range)
		ar1.ar1_run_parallel(t_a6, 16, &ctx, ar1.ar1_run_a6_range)

		ok1 := ar1.ar1_hash_records(s_a1) == ar1.ar1_hash_records(t_a1)
		ok2 := ar1.ar1_hash_records(s_a2) == ar1.ar1_hash_records(t_a2)
		ok3 := ar1.ar1_hash_records(s_a3) == ar1.ar1_hash_records(t_a3)
		ok4 := ar1.ar1_hash_records(s_a4) == ar1.ar1_hash_records(t_a4)
		ok5 := ar1.ar1_hash_records(s_a5) == ar1.ar1_hash_records(t_a5)
		ok6 := ar1.ar1_hash_records(s_a6) == ar1.ar1_hash_records(t_a6)
		all_eq := ok1 && ok2 && ok3 && ok4 && ok5 && ok6
		fmt.printf("SPOT_1T_16T a1=%v a2=%v a3=%v a4=%v a5=%v a6=%v ALL=%v\n", ok1, ok2, ok3, ok4, ok5, ok6, all_eq)
		if !all_eq { return 7 }
		if !run_all { return 0 }
	}

	if run_all {
		if os.make_directory_all(out_dir) != nil {
			fmt.eprintf("MKDIR_FAIL: %s\n", out_dir)
			return 8
		}
		t0 := time.tick_now()
		b1 := make([]ar1.AR1_Episode_Rec_64, ar1.AR1_A1_COUNT); defer delete(b1)
		b2 := make([]ar1.AR1_Episode_Rec_64, ar1.AR1_A2_COUNT); defer delete(b2)
		b3 := make([]ar1.AR1_Episode_Rec_64, ar1.AR1_A3_COUNT); defer delete(b3)
		b4 := make([]ar1.AR1_Episode_Rec_64, ar1.AR1_A4_COUNT); defer delete(b4)
		b5 := make([]ar1.AR1_Episode_Rec_64, ar1.AR1_A5_COUNT); defer delete(b5)
		b6 := make([]ar1.AR1_Episode_Rec_64, ar1.AR1_A6_COUNT); defer delete(b6)

		ar1.ar1_run_parallel(b1, n_threads, &ctx, ar1.ar1_run_a1_range)
		ar1.ar1_run_parallel(b2, n_threads, &ctx, ar1.ar1_run_a2_range)
		ar1.ar1_run_parallel(b3, n_threads, &ctx, ar1.ar1_run_a3_range)
		ar1.ar1_run_parallel(b4, n_threads, &ctx, ar1.ar1_run_a4_range)
		ar1.ar1_run_parallel(b5, n_threads, &ctx, ar1.ar1_run_a5_range)
		ar1.ar1_run_parallel(b6, n_threads, &ctx, ar1.ar1_run_a6_range)

		dt_ms := time.duration_milliseconds(time.tick_since(t0))

		slices := [6][]ar1.AR1_Episode_Rec_64{b1, b2, b3, b4, b5, b6}
		names  := [6]string{"ar1_a1.bin", "ar1_a2.bin", "ar1_a3.bin", "ar1_a4.bin", "ar1_a5.bin", "ar1_a6.bin"}
		hashes: [6][64]u8
		counts: [6]int
		mother_ok := 0
		corrupt_w := 0
		norm_v_z := 0
		qseeds := 0

		for k in 0 ..< 6 {
			sl := slices[k]
			counts[k] = len(sl)
			hashes[k] = ar1.ar1_hash_records(sl)
			if !ar1_write_recs(fmt.tprintf("%s/%s", out_dir, names[k]), sl) {
				fmt.eprintf("WRITE_FAIL: %s\n", names[k])
				return 9
			}
			for r in sl {
				if (r.flags & ar1.AR1_FLAG_MOTHER_OK) != 0 { mother_ok += 1 }
				if (r.flags & ar1.AR1_FLAG_QSEED_EMITTED) != 0 { qseeds += 1 }
				if k == 5 && (r.flags & ar1.AR1_FLAG_CORRUPT_WRITE) != 0 { corrupt_w += 1 }
				if (r.flags & ar1.AR1_FLAG_NORM_VIOL) != 0 { norm_v_z += 1 }
			}
		}

		if write_sums {
			if !ar1.ar1_write_summary_json(out_dir, &boot, hashes, counts, mother_ok, corrupt_w, norm_v_z, qseeds) {
				fmt.eprintf("SUMMARY_WRITE_FAIL\n")
				return 10
			}
		}
		fmt.printf("AR1_RUN_OK threads=%d episodes=%d mother_ok=%d corrupt=%d norm_v=%d qseeds=%d ms=%.3f\n",
			n_threads, ar1.AR1_TOTAL, mother_ok, corrupt_w, norm_v_z, qseeds, dt_ms)
		fmt.printf("  a1=%s\n  a2=%s\n  a3=%s\n  a4=%s\n  a5=%s\n  a6=%s\n",
			string(hashes[0][:]), string(hashes[1][:]), string(hashes[2][:]),
			string(hashes[3][:]), string(hashes[4][:]), string(hashes[5][:]))
	}
	return 0
}

main :: proc() {
	track: mem.Tracking_Allocator
	mem.tracking_allocator_init(&track, context.allocator)
	context.allocator = mem.tracking_allocator(&track)
	rc := ar1_run_main()
	leaks := len(track.allocation_map)
	bad_frees := len(track.bad_free_array)
	mem.tracking_allocator_destroy(&track)
	fmt.printf("MEM leaks=%d bad_frees=%d\n", leaks, bad_frees)
	if rc != 0 { os.exit(rc) }
	if leaks != 0 || bad_frees != 0 { os.exit(11) }
}
