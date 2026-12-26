package main

// ============================================================================
// CAMP FANG-OMEGA a001 CLI · Zero floats, strict tracking allocator (leaks=0).
// ============================================================================

import "core:fmt"
import "core:mem"
import "core:os"
import "core:strconv"
import "core:time"
import fg1 "../src"

fg1_check_mother_all :: proc(recs: []fg1.FG1_Episode_Rec_64) -> (ok: int, bad: int) {
	for r in recs {
		if (r.flags & fg1.FG1_FLAG_MOTHER_OK) != 0 { ok += 1 } else { bad += 1 }
	}
	return
}

fg1_recs_eq :: proc(a, b: []fg1.FG1_Episode_Rec_64) -> bool {
	if len(a) != len(b) { return false }
	ra := ([^]u8)(raw_data(a))[:len(a) * size_of(fg1.FG1_Episode_Rec_64)]
	rb := ([^]u8)(raw_data(b))[:len(b) * size_of(fg1.FG1_Episode_Rec_64)]
	for i in 0 ..< len(ra) { if ra[i] != rb[i] { return false } }
	return true
}

fg1_exec_all :: proc(out_dir, fx_path: string, n_threads: int, write_sum, write_seed: bool, seed_dir: string) -> (ok: bool, warm_alloc: int) {
	if os.make_directory_all(out_dir) != nil { fmt.eprintln("ERR mkdir", out_dir); return false, 0 }
	fx, fx_ok := fg1.fg1_fixture_load(fx_path)
	if !fx_ok { fmt.eprintln("ERR load fixture", fx_path); return false, 0 }
	defer fg1.fg1_fixture_free(&fx)

	// Pre-run FG1-G2 sanity gates (halt cold on failure!)
	nc_ok, r5m, sgdm, r5bl := fg1.fg1_sanity_f1_nonconvex()
	fmt.printf("FG1_G2_NONCONVEX ok=%v r5_mean=%d sgd_mean=%d r5_blowups=%d\n", nc_ok, r5m, sgdm, r5bl)
	if !nc_ok { fmt.eprintln("FG1_G2_FAIL nonconvex"); return false, 0 }

	ls_ok, inv_a, los_a := fg1.fg1_sanity_f2_lossy()
	fmt.printf("FG1_G2_LOSSY ok=%v inv_d_acc=%d lossy_d_acc=%d\n", ls_ok, inv_a, los_a)
	if !ls_ok { fmt.eprintln("FG1_G2_FAIL lossy"); return false, 0 }

	f0 := make([]fg1.FG1_Episode_Rec_64, fg1.FG1_F0_COUNT); defer delete(f0)
	f1 := make([]fg1.FG1_Episode_Rec_64, fg1.FG1_F1_COUNT); defer delete(f1)
	f2 := make([]fg1.FG1_Episode_Rec_64, fg1.FG1_F2_COUNT); defer delete(f2)
	f3 := make([]fg1.FG1_Episode_Rec_64, fg1.FG1_F3_COUNT); defer delete(f3)
	f4 := make([]fg1.FG1_Episode_Rec_64, fg1.FG1_F4_COUNT); defer delete(f4)

	t_all := time.now()
	t0 := time.now(); fg1.fg1_run_f0(f0, n_threads); ns0 := time.duration_nanoseconds(time.since(t0))
	t1 := time.now(); fg1.fg1_run_f1(f1, &fx, n_threads); ns1 := time.duration_nanoseconds(time.since(t1))
	t2 := time.now(); fg1.fg1_run_f2(f2, n_threads); ns2 := time.duration_nanoseconds(time.since(t2))
	t3 := time.now(); fg1.fg1_run_f3(f3, n_threads); ns3 := time.duration_nanoseconds(time.since(t3))
	t4 := time.now(); fg1.fg1_run_f4(f4, n_threads); ns4 := time.duration_nanoseconds(time.since(t4))
	ns_tot := time.duration_nanoseconds(time.since(t_all))

	ok0, b0 := fg1_check_mother_all(f0); ok1, b1 := fg1_check_mother_all(f1)
	ok2, b2 := fg1_check_mother_all(f2); ok3, b3 := fg1_check_mother_all(f3)
	ok4, b4 := fg1_check_mother_all(f4)
	if (b0 + b1 + b2 + b3 + b4) > 0 { fmt.eprintln("ERR mother_bad"); return false, 0 }

	s0 := fg1.fg1_hash_records(f0); s1 := fg1.fg1_hash_records(f1)
	s2 := fg1.fg1_hash_records(f2); s3 := fg1.fg1_hash_records(f3)
	s4 := fg1.fg1_hash_records(f4)

	if !fg1.fg1_write_bin(fmt.tprintf("%s/fg1_f0.bin", out_dir), f0) { return false, 0 }
	if !fg1.fg1_write_bin(fmt.tprintf("%s/fg1_f1.bin", out_dir), f1) { return false, 0 }
	if !fg1.fg1_write_bin(fmt.tprintf("%s/fg1_f2.bin", out_dir), f2) { return false, 0 }
	if !fg1.fg1_write_bin(fmt.tprintf("%s/fg1_f3.bin", out_dir), f3) { return false, 0 }
	if !fg1.fg1_write_bin(fmt.tprintf("%s/fg1_f4.bin", out_dir), f4) { return false, 0 }

	if write_sum {
		if !fg1.fg1_write_summaries(out_dir, f0, f1, f2, f3, f4, string(fx.sha_hex[:])) { return false, 0 }
		sb := fmt.tprintf(
			"{{\n  \"schema\": \"fg1-timing-sidecar-v1\",\n  \"threads\": %d,\n  \"fixture_sha256\": \"%s\",\n  \"blocks\": {{\n    \"f0\": {{\"episodes\": %d, \"elapsed_ns\": %d, \"bytes\": %d, \"sha256\": \"%s\", \"mother_ok\": %d, \"mother_bad\": %d}},\n    \"f1\": {{\"episodes\": %d, \"elapsed_ns\": %d, \"bytes\": %d, \"sha256\": \"%s\", \"mother_ok\": %d, \"mother_bad\": %d}},\n    \"f2\": {{\"episodes\": %d, \"elapsed_ns\": %d, \"bytes\": %d, \"sha256\": \"%s\", \"mother_ok\": %d, \"mother_bad\": %d}},\n    \"f3\": {{\"episodes\": %d, \"elapsed_ns\": %d, \"bytes\": %d, \"sha256\": \"%s\", \"mother_ok\": %d, \"mother_bad\": %d}},\n    \"f4\": {{\"episodes\": %d, \"elapsed_ns\": %d, \"bytes\": %d, \"sha256\": \"%s\", \"mother_ok\": %d, \"mother_bad\": %d}}\n  }},\n  \"total_episodes\": %d,\n  \"total_elapsed_ns\": %d,\n  \"mother_ok\": %d,\n  \"mother_bad\": %d,\n  \"mother_sha256\": \"%s\",\n  \"sanity_nonconvex\": {{\"ok\": %v, \"r5_mean\": %d, \"sgd_mean\": %d, \"r5_blowups\": %d}},\n  \"sanity_lossy\": {{\"ok\": %v, \"inv_d_acc\": %d, \"lossy_d_acc\": %d}}\n}}\n",
			n_threads, string(fx.sha_hex[:]),
			len(f0), ns0, len(f0)*64, string(s0[:]), ok0, b0,
			len(f1), ns1, len(f1)*64, string(s1[:]), ok1, b1,
			len(f2), ns2, len(f2)*64, string(s2[:]), ok2, b2,
			len(f3), ns3, len(f3)*64, string(s3[:]), ok3, b3,
			len(f4), ns4, len(f4)*64, string(s4[:]), ok4, b4,
			fg1.FG1_TOTAL_COUNT, ns_tot, ok0+ok1+ok2+ok3+ok4, b0+b1+b2+b3+b4, fg1.FG1_MOTHER_HEX,
			nc_ok, r5m, sgdm, r5bl, ls_ok, inv_a, los_a,
		)
		if os.write_entire_file(fmt.tprintf("%s/FG1-TIMING-SIDECAR.json", out_dir), transmute([]u8)sb) != nil { return false, 0 }
	}
	if write_seed {
		opt_c := fg1.fg1_build_opt_capsule(f1)
		fac_c := fg1.fg1_build_faculty_capsule()
		cok, chex := fg1.fg1_cold_write_bundle(seed_dir, 0, &opt_c, &fac_c, true)
		if !cok || !fg1.fg1_verify_seed_capsules_disk(seed_dir) { fmt.eprintln("ERR seed pack"); return false, 0 }
		fmt.printf("SEED_PACK_OK dir=%s rule=%d cap_hex=%s\n", seed_dir, opt_c.rule_id, string(chex[:]))
	}

	fmt.printf("BLOCK f0 eps=%d ns=%d mother_ok=%d sha=%s\n", len(f0), ns0, ok0, string(s0[:16]))
	fmt.printf("BLOCK f1 eps=%d ns=%d mother_ok=%d sha=%s\n", len(f1), ns1, ok1, string(s1[:16]))
	fmt.printf("BLOCK f2 eps=%d ns=%d mother_ok=%d sha=%s\n", len(f2), ns2, ok2, string(s2[:16]))
	fmt.printf("BLOCK f3 eps=%d ns=%d mother_ok=%d sha=%s\n", len(f3), ns3, ok3, string(s3[:16]))
	fmt.printf("BLOCK f4 eps=%d ns=%d mother_ok=%d sha=%s\n", len(f4), ns4, ok4, string(s4[:16]))
	fmt.printf("FG1_DONE total_eps=%d total_ns=%d mother_ok=%d/%d\n", fg1.FG1_TOTAL_COUNT, ns_tot, ok0+ok1+ok2+ok3+ok4, fg1.FG1_TOTAL_COUNT)
	return true, warm_alloc
}

fg1_exec_spot :: proc(fx_path: string) -> bool {
	fx, ok := fg1.fg1_fixture_load(fx_path)
	if !ok { fmt.eprintln("ERR load fixture"); return false }
	defer fg1.fg1_fixture_free(&fx)

	// Check 1T == 16T bit-exact across slices of ALL 5 blocks
	n0 := 512; n1 := 2048; n2 := 1024; n3 := 512; n4 := 512
	a0 := make([]fg1.FG1_Episode_Rec_64, n0); defer delete(a0); b0 := make([]fg1.FG1_Episode_Rec_64, n0); defer delete(b0)
	a1 := make([]fg1.FG1_Episode_Rec_64, n1); defer delete(a1); b1 := make([]fg1.FG1_Episode_Rec_64, n1); defer delete(b1)
	a2 := make([]fg1.FG1_Episode_Rec_64, n2); defer delete(a2); b2 := make([]fg1.FG1_Episode_Rec_64, n2); defer delete(b2)
	a3 := make([]fg1.FG1_Episode_Rec_64, n3); defer delete(a3); b3 := make([]fg1.FG1_Episode_Rec_64, n3); defer delete(b3)
	a4 := make([]fg1.FG1_Episode_Rec_64, n4); defer delete(a4); b4 := make([]fg1.FG1_Episode_Rec_64, n4); defer delete(b4)

	fg1.fg1_run_f0(a0, 1); fg1.fg1_run_f0(b0, 16)
	fg1.fg1_run_f1(a1, &fx, 1); fg1.fg1_run_f1(b1, &fx, 16)
	fg1.fg1_run_f2(a2, 1); fg1.fg1_run_f2(b2, 16)
	fg1.fg1_run_f3(a3, 1); fg1.fg1_run_f3(b3, 16)
	fg1.fg1_run_f4(a4, 1); fg1.fg1_run_f4(b4, 16)

	// Also verify Part 1B (tail slice of f1) matches 1T == 16T!
	f1_1 := make([]fg1.FG1_Episode_Rec_64, fg1.FG1_F1_COUNT); defer delete(f1_1)
	f1_m := make([]fg1.FG1_Episode_Rec_64, fg1.FG1_F1_COUNT); defer delete(f1_m)
	fg1.fg1_run_f1(f1_1, &fx, 1); fg1.fg1_run_f1(f1_m, &fx, 16)

	good := fg1_recs_eq(a0, b0) && fg1_recs_eq(a1, b1) && fg1_recs_eq(f1_1, f1_m) && fg1_recs_eq(a2, b2) && fg1_recs_eq(a3, b3) && fg1_recs_eq(a4, b4)
	fmt.printf("SPOT_1T_16T_OK=%v (f0=%d f1_full=%d f2=%d f3=%d f4=%d)\n", good, n0, fg1.FG1_F1_COUNT, n2, n3, n4)
	return good
}

fg1_exec_single_block :: proc(mode, out_dir, fx_path: string, n_threads: int) -> bool {
	if os.make_directory_all(out_dir) != nil { return false }
	switch mode {
	case "--f0":
		s := make([]fg1.FG1_Episode_Rec_64, fg1.FG1_F0_COUNT); defer delete(s)
		fg1.fg1_run_f0(s, n_threads)
		return fg1.fg1_write_bin(fmt.tprintf("%s/fg1_f0.bin", out_dir), s)
	case "--f1":
		fx, ok := fg1.fg1_fixture_load(fx_path); if !ok { return false }; defer fg1.fg1_fixture_free(&fx)
		s := make([]fg1.FG1_Episode_Rec_64, fg1.FG1_F1_COUNT); defer delete(s)
		fg1.fg1_run_f1(s, &fx, n_threads)
		return fg1.fg1_write_bin(fmt.tprintf("%s/fg1_f1.bin", out_dir), s)
	case "--f2":
		s := make([]fg1.FG1_Episode_Rec_64, fg1.FG1_F2_COUNT); defer delete(s)
		fg1.fg1_run_f2(s, n_threads)
		return fg1.fg1_write_bin(fmt.tprintf("%s/fg1_f2.bin", out_dir), s)
	case "--f3":
		s := make([]fg1.FG1_Episode_Rec_64, fg1.FG1_F3_COUNT); defer delete(s)
		fg1.fg1_run_f3(s, n_threads)
		return fg1.fg1_write_bin(fmt.tprintf("%s/fg1_f3.bin", out_dir), s)
	case "--f4":
		s := make([]fg1.FG1_Episode_Rec_64, fg1.FG1_F4_COUNT); defer delete(s)
		fg1.fg1_run_f4(s, n_threads)
		return fg1.fg1_write_bin(fmt.tprintf("%s/fg1_f4.bin", out_dir), s)
	}
	return false
}

main :: proc() {
	track: mem.Tracking_Allocator
	mem.tracking_allocator_init(&track, context.allocator)
	context.allocator = mem.tracking_allocator(&track)

	args := os.args[1:]
	mode := ""; out_dir := "C:/orraea-odin-target/camp-fang-a001/run01"
	fx_path := "C:/orraea-odin-target/camp-fang-a001/fixture/foreign_traces_q16.bin"
	seed_dir := "C:/orraea-odin-target/camp-fang-a001/tenaea-r1-seed-pack"
	n_threads := 16; write_sum := false; write_seed := false; cold_h: u32 = 0
	cold_dir := ""
	i := 0
	for i < len(args) {
		switch args[i] {
		case "--all", "--spot-1t-16t", "--f0", "--f1", "--f2", "--f3", "--f4":
			mode = args[i]
		case "--cold-write", "--cold-verify", "--cold-tamper":
			flag := args[i]
			mode = flag
			if i + 1 < len(args) { cold_dir = args[i + 1]; i += 1 }
			if flag != "--cold-tamper" && i + 1 < len(args) { v, _ := strconv.parse_int(args[i + 1], 10); cold_h = u32(v); i += 1 }
		case "--threads":
			if i + 1 < len(args) { v, _ := strconv.parse_int(args[i + 1], 10); n_threads = v; i += 1 }
		case "--out":
			if i + 1 < len(args) { out_dir = args[i + 1]; i += 1 }
		case "--fixture":
			if i + 1 < len(args) { fx_path = args[i + 1]; i += 1 }
		case "--seed-dir":
			if i + 1 < len(args) { seed_dir = args[i + 1]; i += 1 }; write_seed = true
		case "--summaries":
			write_sum = true
		}
		i += 1
	}

	rc := 0
	switch mode {
	case "--all":
		ok, _ := fg1_exec_all(out_dir, fx_path, n_threads, write_sum, write_seed, seed_dir)
		if !ok { rc = 2 }
	case "--spot-1t-16t":
		if !fg1_exec_spot(fx_path) { rc = 3 }
	case "--f0", "--f1", "--f2", "--f3", "--f4":
		if !fg1_exec_single_block(mode, out_dir, fx_path, n_threads) { rc = 2 }
	case "--cold-write":
		opt_c := fg1.FG1_Tenaea_Opt_Capsule_64{magic = 0x314F_4E54, version = 1, rule_id = 4, q_shift = 12, lineage_tag = 0x544E_3100_0000_0001}
		raw_o := ([^]u8)(&opt_c)[:64]; opt_c.digest_u64 = fg1.fg1_fnv_bytes(raw_o[0:48])
		fac_c := fg1.fg1_build_faculty_capsule()
		ok, ch := fg1.fg1_cold_write_bundle(cold_dir, cold_h, &opt_c, &fac_c, false)
		fmt.printf("COLD_WRITE H=%d ok=%v cap=%s\n", cold_h, ok, string(ch[:]))
		if !ok { rc = 4 }
	case "--cold-verify":
		ok, rb, sc, hd, ch, mh := fg1.fg1_cold_verify_dir(cold_dir)
		fmt.printf("COLD_VERIFY H=%d ok=%v reopen_bytes=%d sha_checks=%d handles=%d cap=%s mother=%s\n", cold_h, ok, rb, sc, hd, string(ch[:]), string(mh[:]))
		if !ok { rc = 4 }
	case "--cold-tamper":
		ok := fg1.fg1_cold_tamper_test(cold_dir)
		fmt.printf("COLD_TAMPER ok=%v dir=%s\n", ok, cold_dir)
		if !ok { rc = 4 }
	case:
		fmt.eprintln("Usage: --all|--spot-1t-16t|--f0..--f4|--cold-write|--cold-verify|--cold-tamper")
		rc = 1
	}

	// Tracking allocator check AFTER all helper defers have already released memory!
	leaks := len(track.allocation_map)
	bad_frees := len(track.bad_free_array)
	fmt.printf("MEM leaks=%d bad_frees=%d\n", leaks, bad_frees)
	mem.tracking_allocator_destroy(&track)
	if leaks > 0 || bad_frees > 0 { os.exit(9) }
	if rc != 0 { os.exit(rc) }
}
