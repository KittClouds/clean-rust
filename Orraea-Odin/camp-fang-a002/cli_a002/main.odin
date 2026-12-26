package main

// ============================================================================
// CAMP FANG-OMEGA a002 CLI · Zero floats, strict tracking allocator (leaks=0).
// ============================================================================

import "core:fmt"
import "core:mem"
import "core:os"
import "core:strconv"
import "core:time"
import fg2 "../src"
import bus "../../victy/victy_bus"

fg2_check_mother :: proc(recs: []fg2.FG2_Episode_Rec_64) -> (ok, bad: int) {
	for r in recs { if (r.flags & fg2.FG2_FLAG_MOTHER_OK) != 0 { ok += 1 } else { bad += 1 } }
	return
}

fg2_recs_eq :: proc(a, b: []fg2.FG2_Episode_Rec_64) -> bool {
	if len(a) != len(b) { return false }
	ra := ([^]u8)(raw_data(a))[:len(a) * size_of(fg2.FG2_Episode_Rec_64)]
	rb := ([^]u8)(raw_data(b))[:len(b) * size_of(fg2.FG2_Episode_Rec_64)]
	for i in 0 ..< len(ra) { if ra[i] != rb[i] { return false } }
	return true
}

fg2_exec_all :: proc(out_dir, fx_path, bp_dir: string, n_threads: int, write_sum, write_bp: bool) -> bool {
	if os.make_directory_all(out_dir) != nil { fmt.eprintln("ERR mkdir", out_dir); return false }
	fx, fx_ok := fg2.fg2_fixture_load(fx_path)
	if !fx_ok { fmt.eprintln("ERR load fixture", fx_path); return false }
	defer fg2.fg2_fixture_free(&fx)

	// Pre-run FG2-G0 Mother anchor exact SHA-256 verification (fail closed!)
	mm0 := fg2.fg2_make_mother()
	mhex := bus.victy_hex32(bus.victy_mother_sha256(&mm0))
	if string(mhex[:]) != fg2.FG2_MOTHER_HEX {
		fmt.eprintln("FG2_G0_FAIL mother_sha mismatch:", string(mhex[:]), "!=", fg2.FG2_MOTHER_HEX)
		return false
	}

	// Pre-run FG2-G2 sanity gates (halt cold on failure!)
	c_ok, gda_d, eg_c := fg2.fg2_sanity_g1_curl()
	fmt.printf("FG2_G2_CURL ok=%v gda_div=%d/128 eg_conv=%d/128\n", c_ok, gda_d, eg_c)
	if !c_ok { fmt.eprintln("FG2_G2_FAIL curl"); return false }

	a_ok, u_inv, g_inv, g_ref := fg2.fg2_sanity_g5_adv()
	fmt.printf("FG2_G2_ADV ok=%v unguarded_inv=%d guarded_inv=%d guarded_ref=%d\n", a_ok, u_inv, g_inv, g_ref)
	if !a_ok { fmt.eprintln("FG2_G2_FAIL adv"); return false }

	g1 := make([]fg2.FG2_Episode_Rec_64, fg2.FG2_G1_COUNT); defer delete(g1)
	g2 := make([]fg2.FG2_Episode_Rec_64, fg2.FG2_G2_COUNT); defer delete(g2)
	g3 := make([]fg2.FG2_Episode_Rec_64, fg2.FG2_G3_COUNT); defer delete(g3)
	g4 := make([]fg2.FG2_Episode_Rec_64, fg2.FG2_G4_COUNT); defer delete(g4)
	g5 := make([]fg2.FG2_Episode_Rec_64, fg2.FG2_G5_COUNT); defer delete(g5)

	t_all := time.now()
	t1 := time.now(); fg2.fg2_run_g1(g1, &fx, n_threads); ns1 := time.duration_nanoseconds(time.since(t1))
	t2 := time.now(); fg2.fg2_run_g2(g2, &fx, n_threads); ns2 := time.duration_nanoseconds(time.since(t2))
	t3 := time.now(); fg2.fg2_run_g3(g3, n_threads);      ns3 := time.duration_nanoseconds(time.since(t3))
	t4 := time.now(); fg2.fg2_run_g4(g4, n_threads);      ns4 := time.duration_nanoseconds(time.since(t4))
	t5 := time.now(); fg2.fg2_run_g5(g5, n_threads);      ns5 := time.duration_nanoseconds(time.since(t5))
	ns_tot := time.duration_nanoseconds(time.since(t_all))

	ok1, b1 := fg2_check_mother(g1); ok2, b2 := fg2_check_mother(g2); ok3, b3 := fg2_check_mother(g3)
	ok4, b4 := fg2_check_mother(g4); ok5, b5 := fg2_check_mother(g5)
	if (b1 + b2 + b3 + b4 + b5) > 0 { fmt.eprintln("ERR mother_bad"); return false }

	s1 := fg2.fg2_hash_records(g1); s2 := fg2.fg2_hash_records(g2); s3 := fg2.fg2_hash_records(g3)
	s4 := fg2.fg2_hash_records(g4); s5 := fg2.fg2_hash_records(g5)

	if !fg2.fg2_write_bin(fmt.tprintf("%s/fg2_g1.bin", out_dir), g1) { return false }
	if !fg2.fg2_write_bin(fmt.tprintf("%s/fg2_g2.bin", out_dir), g2) { return false }
	if !fg2.fg2_write_bin(fmt.tprintf("%s/fg2_g3.bin", out_dir), g3) { return false }
	if !fg2.fg2_write_bin(fmt.tprintf("%s/fg2_g4.bin", out_dir), g4) { return false }
	if !fg2.fg2_write_bin(fmt.tprintf("%s/fg2_g5.bin", out_dir), g5) { return false }

	if write_sum {
		if !fg2.fg2_write_summaries(out_dir, g1, g2, g3, g4, g5, string(fx.sha_hex[:])) { return false }
		sb := fmt.tprintf(
			"{{\n  \"schema\": \"fg2-timing-sidecar-v1\",\n  \"threads\": %d,\n  \"fixture_sha256\": \"%s\",\n  \"blocks\": {{\n    \"g1\": {{\"episodes\": %d, \"elapsed_ns\": %d, \"bytes\": %d, \"sha256\": \"%s\", \"mother_ok\": %d, \"mother_bad\": %d}},\n    \"g2\": {{\"episodes\": %d, \"elapsed_ns\": %d, \"bytes\": %d, \"sha256\": \"%s\", \"mother_ok\": %d, \"mother_bad\": %d}},\n    \"g3\": {{\"episodes\": %d, \"elapsed_ns\": %d, \"bytes\": %d, \"sha256\": \"%s\", \"mother_ok\": %d, \"mother_bad\": %d}},\n    \"g4\": {{\"episodes\": %d, \"elapsed_ns\": %d, \"bytes\": %d, \"sha256\": \"%s\", \"mother_ok\": %d, \"mother_bad\": %d}},\n    \"g5\": {{\"episodes\": %d, \"elapsed_ns\": %d, \"bytes\": %d, \"sha256\": \"%s\", \"mother_ok\": %d, \"mother_bad\": %d}}\n  }},\n  \"total_episodes\": %d,\n  \"total_elapsed_ns\": %d,\n  \"mother_ok\": %d,\n  \"mother_bad\": %d,\n  \"mother_sha256\": \"%s\",\n  \"sanity_curl\": {{\"ok\": %v, \"gda_div\": %d, \"eg_conv\": %d}},\n  \"sanity_adv\": {{\"ok\": %v, \"unguarded_inv\": %d, \"guarded_inv\": %d, \"guarded_ref\": %d}}\n}}\n",
			n_threads, string(fx.sha_hex[:]),
			len(g1), ns1, len(g1)*64, string(s1[:]), ok1, b1,
			len(g2), ns2, len(g2)*64, string(s2[:]), ok2, b2,
			len(g3), ns3, len(g3)*64, string(s3[:]), ok3, b3,
			len(g4), ns4, len(g4)*64, string(s4[:]), ok4, b4,
			len(g5), ns5, len(g5)*64, string(s5[:]), ok5, b5,
			fg2.FG2_TOTAL_COUNT, ns_tot, ok1+ok2+ok3+ok4+ok5, b1+b2+b3+b4+b5, fg2.FG2_MOTHER_HEX,
			c_ok, gda_d, eg_c, a_ok, u_inv, g_inv, g_ref,
		)
		if os.write_entire_file(fmt.tprintf("%s/FG2-TIMING-SIDECAR.json", out_dir), transmute([]u8)sb) != nil { return false }
	}
	if write_bp {
		bok, chex := fg2.fg2_cold_write_blueprint(bp_dir, 0, true)
		if !bok || !fg2.fg2_verify_blueprint_caps(bp_dir) { fmt.eprintln("ERR blueprint pack"); return false }
		fmt.printf("BLUEPRINT_PACK_OK dir=%s cap_hex=%s\n", bp_dir, string(chex[:]))
	}
	fmt.printf("BLOCK g1 eps=%d ns=%d mother_ok=%d sha=%s\n", len(g1), ns1, ok1, string(s1[:16]))
	fmt.printf("BLOCK g2 eps=%d ns=%d mother_ok=%d sha=%s\n", len(g2), ns2, ok2, string(s2[:16]))
	fmt.printf("BLOCK g3 eps=%d ns=%d mother_ok=%d sha=%s\n", len(g3), ns3, ok3, string(s3[:16]))
	fmt.printf("BLOCK g4 eps=%d ns=%d mother_ok=%d sha=%s\n", len(g4), ns4, ok4, string(s4[:16]))
	fmt.printf("BLOCK g5 eps=%d ns=%d mother_ok=%d sha=%s\n", len(g5), ns5, ok5, string(s5[:16]))
	fmt.printf("FG2_DONE total_eps=%d total_ns=%d mother_ok=%d/%d\n", fg2.FG2_TOTAL_COUNT, ns_tot, ok1+ok2+ok3+ok4+ok5, fg2.FG2_TOTAL_COUNT)
	return true
}

fg2_exec_spot :: proc(fx_path: string) -> bool {
	fx, ok := fg2.fg2_fixture_load(fx_path); if !ok { return false }; defer fg2.fg2_fixture_free(&fx)
	a1 := make([]fg2.FG2_Episode_Rec_64, fg2.FG2_G1_COUNT); defer delete(a1); b1 := make([]fg2.FG2_Episode_Rec_64, fg2.FG2_G1_COUNT); defer delete(b1)
	a2 := make([]fg2.FG2_Episode_Rec_64, fg2.FG2_G2_COUNT); defer delete(a2); b2 := make([]fg2.FG2_Episode_Rec_64, fg2.FG2_G2_COUNT); defer delete(b2)
	a3 := make([]fg2.FG2_Episode_Rec_64, fg2.FG2_G3_COUNT); defer delete(a3); b3 := make([]fg2.FG2_Episode_Rec_64, fg2.FG2_G3_COUNT); defer delete(b3)
	a4 := make([]fg2.FG2_Episode_Rec_64, 1024); defer delete(a4); b4 := make([]fg2.FG2_Episode_Rec_64, 1024); defer delete(b4)
	a5 := make([]fg2.FG2_Episode_Rec_64, 1024); defer delete(a5); b5 := make([]fg2.FG2_Episode_Rec_64, 1024); defer delete(b5)
	fg2.fg2_run_g1(a1, &fx, 1); fg2.fg2_run_g1(b1, &fx, 16)
	fg2.fg2_run_g2(a2, &fx, 1); fg2.fg2_run_g2(b2, &fx, 16)
	fg2.fg2_run_g3(a3, 1); fg2.fg2_run_g3(b3, 16)
	fg2.fg2_run_g4(a4, 1); fg2.fg2_run_g4(b4, 16)
	fg2.fg2_run_g5(a5, 1); fg2.fg2_run_g5(b5, 16)
	good := fg2_recs_eq(a1, b1) && fg2_recs_eq(a2, b2) && fg2_recs_eq(a3, b3) && fg2_recs_eq(a4, b4) && fg2_recs_eq(a5, b5)
	fmt.printf("SPOT_1T_16T_OK=%v (g1=%d g2=%d g3=%d g4=1024 g5=1024)\n", good, fg2.FG2_G1_COUNT, fg2.FG2_G2_COUNT, fg2.FG2_G3_COUNT)
	return good
}

main :: proc() {
	track: mem.Tracking_Allocator
	mem.tracking_allocator_init(&track, context.allocator)
	context.allocator = mem.tracking_allocator(&track)

	args := os.args[1:]
	mode := ""; out_dir := "C:/orraea-odin-target/camp-fang-a002/run01"
	fx_path := "C:/orraea-odin-target/camp-fang-a002/fixture/fg2_foreign_traces_q16.bin"
	bp_dir := "C:/orraea-odin-target/camp-fang-a002/tenaea-r1-blueprint-pack"
	cold_dir := ""; cold_h: u32 = 0; n_threads := 16; write_sum := false; write_bp := false
	i := 0
	for i < len(args) {
		switch args[i] {
		case "--all", "--spot-1t-16t", "--g1", "--g2", "--g3", "--g4", "--g5":
			mode = args[i]
		case "--cold-write", "--cold-verify", "--cold-tamper":
			fl := args[i]; mode = fl
			if i + 1 < len(args) { cold_dir = args[i + 1]; i += 1 }
			if fl != "--cold-tamper" && i + 1 < len(args) { v, _ := strconv.parse_int(args[i + 1], 10); cold_h = u32(v); i += 1 }
		case "--threads":
			if i + 1 < len(args) { v, _ := strconv.parse_int(args[i + 1], 10); n_threads = v; i += 1 }
		case "--out":
			if i + 1 < len(args) { out_dir = args[i + 1]; i += 1 }
		case "--fixture":
			if i + 1 < len(args) { fx_path = args[i + 1]; i += 1 }
		case "--bp-dir":
			if i + 1 < len(args) { bp_dir = args[i + 1]; i += 1 }; write_bp = true
		case "--summaries":
			write_sum = true
		}
		i += 1
	}

	rc := 0
	switch mode {
	case "--all":
		if !fg2_exec_all(out_dir, fx_path, bp_dir, n_threads, write_sum, write_bp) { rc = 2 }
	case "--spot-1t-16t":
		if !fg2_exec_spot(fx_path) { rc = 3 }
	case "--cold-write":
		ok, ch := fg2.fg2_cold_write_blueprint(cold_dir, cold_h, false)
		fmt.printf("COLD_WRITE H=%d ok=%v cap=%s\n", cold_h, ok, string(ch[:]))
		if !ok { rc = 4 }
	case "--cold-verify":
		ok, rb, sc, hd, ch, mh := fg2.fg2_cold_verify_dir(cold_dir)
		fmt.printf("COLD_VERIFY H=%d ok=%v reopen_bytes=%d sha_checks=%d handles=%d cap=%s mother=%s\n", cold_h, ok, rb, sc, hd, string(ch[:]), string(mh[:]))
		if !ok { rc = 4 }
	case "--cold-tamper":
		ok := fg2.fg2_cold_tamper_test(cold_dir)
		fmt.printf("COLD_TAMPER ok=%v dir=%s\n", ok, cold_dir)
		if !ok { rc = 4 }
	case:
		fmt.eprintln("Usage: --all|--spot-1t-16t|--cold-write|--cold-verify|--cold-tamper")
		rc = 1
	}

	leaks := len(track.allocation_map)
	bad_frees := len(track.bad_free_array)
	fmt.printf("MEM leaks=%d bad_frees=%d\n", leaks, bad_frees)
	mem.tracking_allocator_destroy(&track)
	if leaks > 0 || bad_frees > 0 { os.exit(9) }
	if rc != 0 { os.exit(rc) }
}
