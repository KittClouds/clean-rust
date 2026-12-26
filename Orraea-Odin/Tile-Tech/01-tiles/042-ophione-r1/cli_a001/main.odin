package main

// ============================================================================
// OPHIONE-R1 (ophione-r1-a001) CLI · 156,160 Episodes · 9,994,240 B Ledgers
// Zero floats, strict tracking allocator (leaks=0 bad_frees=0).
// ============================================================================

import "core:fmt"
import "core:mem"
import "core:os"
import "core:strconv"
import "core:strings"
import "core:time"
import op1 "../src"
import ubus "../../uni/uni_bus"

op1_write_bin :: proc(path: string, recs: []op1.OP1_Episode_Rec_64) -> bool {
	if len(recs) == 0 { return false }
	raw := ([^]u8)(raw_data(recs))[:len(recs) * size_of(op1.OP1_Episode_Rec_64)]
	return os.write_entire_file(path, raw) == nil
}
op1_recs_eq :: proc(a, b: []op1.OP1_Episode_Rec_64) -> bool {
	if len(a) != len(b) { return false }
	ra := ([^]u8)(raw_data(a))[:len(a) * size_of(op1.OP1_Episode_Rec_64)]
	rb := ([^]u8)(raw_data(b))[:len(b) * size_of(op1.OP1_Episode_Rec_64)]
	for i in 0 ..< len(ra) { if ra[i] != rb[i] { return false } }
	return true
}
op1_mother_stats :: proc(recs: []op1.OP1_Episode_Rec_64) -> (ok, bad: int) {
	for r in recs { if (r.flags & op1.OP1_FLAG_MOTHER_OK) != 0 { ok += 1 } else { bad += 1 } }
	return
}

op1_exec_spot :: proc() -> bool {
	mm := op1.op1_make_mother()
	mw := op1.op1_mother_words(&mm)
	n := 512
	a := make([]op1.OP1_Episode_Rec_64, n); defer delete(a)
	b := make([]op1.OP1_Episode_Rec_64, n); defer delete(b)
	good := true
	op1.op1_run_p0(a, &mm, &mw, 1); op1.op1_run_p0(b, &mm, &mw, 16); good = good && op1_recs_eq(a, b)
	op1.op1_run_p1(a, &mm, &mw, 1); op1.op1_run_p1(b, &mm, &mw, 16); good = good && op1_recs_eq(a, b)
	op1.op1_run_p2(a, &mm, &mw, 1); op1.op1_run_p2(b, &mm, &mw, 16); good = good && op1_recs_eq(a, b)
	op1.op1_run_p3(a, &mm, &mw, 1); op1.op1_run_p3(b, &mm, &mw, 16); good = good && op1_recs_eq(a, b)
	op1.op1_run_p4(a, &mm, &mw, 1); op1.op1_run_p4(b, &mm, &mw, 16); good = good && op1_recs_eq(a, b)
	op1.op1_run_p5(a, &mm, &mw, 1); op1.op1_run_p5(b, &mm, &mw, 16); good = good && op1_recs_eq(a, b)
	op1.op1_run_p6(a, &mm, &mw, 1); op1.op1_run_p6(b, &mm, &mw, 16); good = good && op1_recs_eq(a, b)
	op1.op1_run_p7(a, &mm, &mw, 1); op1.op1_run_p7(b, &mm, &mw, 16); good = good && op1_recs_eq(a, b)
	fmt.printf("SPOT_1T_16T_OK=%v (8 blocks x 512 eps)\n", good)
	return good
}

op1_exec_run :: proc(run_mask: u8, out_dir: string, n_threads: int, export_dir: string, h_tag: u32, write_sum: bool) -> bool {
	if os.make_directory_all(out_dir) != nil { fmt.eprintln("ERR mkdir", out_dir); return false }
	mm := op1.op1_make_mother()
	mhex := ubus.uni_hex32(ubus.uni_mother_sha256(&mm))
	if string(mhex[:]) != op1.OP1_MOTHER_HEX {
		fmt.eprintln("OP1_G0_FAIL mother_sha mismatch")
		return false
	}
	mw := op1.op1_mother_words(&mm)

	p0 := make([]op1.OP1_Episode_Rec_64, op1.OP1_P0_COUNT if (run_mask & 1) != 0 else 0); defer delete(p0)
	p1 := make([]op1.OP1_Episode_Rec_64, op1.OP1_P1_COUNT if (run_mask & 2) != 0 else 0); defer delete(p1)
	p2 := make([]op1.OP1_Episode_Rec_64, op1.OP1_P2_COUNT if (run_mask & 4) != 0 else 0); defer delete(p2)
	p3 := make([]op1.OP1_Episode_Rec_64, op1.OP1_P3_COUNT if (run_mask & 8) != 0 else 0); defer delete(p3)
	p4 := make([]op1.OP1_Episode_Rec_64, op1.OP1_P4_COUNT if (run_mask & 16) != 0 else 0); defer delete(p4)
	p5 := make([]op1.OP1_Episode_Rec_64, op1.OP1_P5_COUNT if (run_mask & 32) != 0 else 0); defer delete(p5)
	p6 := make([]op1.OP1_Episode_Rec_64, op1.OP1_P6_COUNT if (run_mask & 64) != 0 else 0); defer delete(p6)
	p7 := make([]op1.OP1_Episode_Rec_64, op1.OP1_P7_COUNT if (run_mask & 128) != 0 else 0); defer delete(p7)

	ns: [8]i64; hashes: [8][64]u8; m_ok := 0; m_bad := 0
	t_all := time.now()
	if len(p0) > 0 { t := time.now(); op1.op1_run_p0(p0, &mm, &mw, n_threads); ns[0] = time.duration_nanoseconds(time.since(t)); hashes[0] = op1.op1_hash_records(p0); o, b := op1_mother_stats(p0); m_ok += o; m_bad += b; if !op1_write_bin(fmt.tprintf("%s/op1_p0.bin", out_dir), p0) { return false } }
	if len(p1) > 0 { t := time.now(); op1.op1_run_p1(p1, &mm, &mw, n_threads); ns[1] = time.duration_nanoseconds(time.since(t)); hashes[1] = op1.op1_hash_records(p1); o, b := op1_mother_stats(p1); m_ok += o; m_bad += b; if !op1_write_bin(fmt.tprintf("%s/op1_p1.bin", out_dir), p1) { return false } }
	if len(p2) > 0 { t := time.now(); op1.op1_run_p2(p2, &mm, &mw, n_threads); ns[2] = time.duration_nanoseconds(time.since(t)); hashes[2] = op1.op1_hash_records(p2); o, b := op1_mother_stats(p2); m_ok += o; m_bad += b; if !op1_write_bin(fmt.tprintf("%s/op1_p2.bin", out_dir), p2) { return false } }
	if len(p3) > 0 { t := time.now(); op1.op1_run_p3(p3, &mm, &mw, n_threads); ns[3] = time.duration_nanoseconds(time.since(t)); hashes[3] = op1.op1_hash_records(p3); o, b := op1_mother_stats(p3); m_ok += o; m_bad += b; if !op1_write_bin(fmt.tprintf("%s/op1_p3.bin", out_dir), p3) { return false } }
	if len(p4) > 0 { t := time.now(); op1.op1_run_p4(p4, &mm, &mw, n_threads); ns[4] = time.duration_nanoseconds(time.since(t)); hashes[4] = op1.op1_hash_records(p4); o, b := op1_mother_stats(p4); m_ok += o; m_bad += b; if !op1_write_bin(fmt.tprintf("%s/op1_p4.bin", out_dir), p4) { return false } }
	if len(p5) > 0 { t := time.now(); op1.op1_run_p5(p5, &mm, &mw, n_threads); ns[5] = time.duration_nanoseconds(time.since(t)); hashes[5] = op1.op1_hash_records(p5); o, b := op1_mother_stats(p5); m_ok += o; m_bad += b; if !op1_write_bin(fmt.tprintf("%s/op1_p5.bin", out_dir), p5) { return false } }
	if len(p6) > 0 { t := time.now(); op1.op1_run_p6(p6, &mm, &mw, n_threads); ns[6] = time.duration_nanoseconds(time.since(t)); hashes[6] = op1.op1_hash_records(p6); o, b := op1_mother_stats(p6); m_ok += o; m_bad += b; if !op1_write_bin(fmt.tprintf("%s/op1_p6.bin", out_dir), p6) { return false } }
	if len(p7) > 0 { t := time.now(); op1.op1_run_p7(p7, &mm, &mw, n_threads); ns[7] = time.duration_nanoseconds(time.since(t)); hashes[7] = op1.op1_hash_records(p7); o, b := op1_mother_stats(p7); m_ok += o; m_bad += b; if !op1_write_bin(fmt.tprintf("%s/op1_p7.bin", out_dir), p7) { return false } }
	ns_tot := time.duration_nanoseconds(time.since(t_all))
	if m_bad > 0 { fmt.eprintln("ERR mother_bad=", m_bad); return false }

	if write_sum && run_mask == 0xFF {
		sb: strings.Builder; strings.builder_init(&sb); defer strings.builder_destroy(&sb)
		fmt.sbprintf(&sb, "{{\n  \"schema\": \"ophione-r1-summary-v1\",\n  \"total_episodes\": %d,\n  \"total_bytes\": %d,\n  \"mother_sha256\": \"%s\",\n  \"authority\": \"proposed\",\n  \"qualification\": \"HOLD\",\n  \"review\": \"ai_only_self_audit\",\n  \"blocks\": {{\n",
			op1.OP1_TOTAL_COUNT, op1.OP1_TOTAL_COUNT * 64, op1.OP1_MOTHER_HEX)
		cnts := [8]int{len(p0), len(p1), len(p2), len(p3), len(p4), len(p5), len(p6), len(p7)}
		for bi in 0 ..< 8 {
			hb := hashes[bi]
			fmt.sbprintf(&sb, "    \"p%d\": {{\"episodes\": %d, \"bytes\": %d, \"sha256\": \"%s\"}}%s\n", bi, cnts[bi], cnts[bi]*64, string(hb[:]), "," if bi < 7 else "")
		}
		fmt.sbprintf(&sb, "  }}\n}}\n")
		if os.write_entire_file(fmt.tprintf("%s/OP1-SUMMARY.json", out_dir), transmute([]u8)strings.to_string(sb)) != nil { return false }
		side := fmt.tprintf("{{\n  \"schema\": \"op1-timing-sidecar-v1\",\n  \"threads\": %d,\n  \"total_episodes\": %d,\n  \"total_bytes\": %d,\n  \"total_elapsed_ns\": %d,\n  \"mother_ok\": %d,\n  \"mother_bad\": %d,\n  \"blocks_ns\": [%d, %d, %d, %d, %d, %d, %d, %d]\n}}\n",
			n_threads, m_ok, m_ok * 64, ns_tot, m_ok, m_bad, ns[0], ns[1], ns[2], ns[3], ns[4], ns[5], ns[6], ns[7])
		if os.write_entire_file(fmt.tprintf("%s/OP1-TIMING-SIDECAR.json", out_dir), transmute([]u8)side) != nil { return false }
	}

	if len(export_dir) > 0 {
		core: op1.Ophione_R1_Core_16384
		op1.op1_init_core(&core, &mm, &mw)
		for s in u32(0) ..< 16 {
			sv := s
			qs := op1.OP1_Question_Seed_16{magic_u16 = 0x5153, encounter_id = 5, missing_dim_tag = 0xE7, failed_hyp_mask = 0xFFFF, witness_crc32 = op1.op1_crc32(([^]u8)(&sv)[:4])}
			op1.op1_qseed_seal(&qs); core.page1.metanoia_qseeds[s] = qs
		}
		r2_caps: [4]op1.OP1_R2_Capsule_64
		for k in 0 ..< 4 { r2_caps[k] = op1.OP1_R2_Capsule_64{magic = 0x4332_504F, version = 1, kind_id = u8(k), lineage = 0x0910_0002_0000_0000 | u64(k)} }
		eok, chex, core_hex := op1.op1_cold_export_frozen(export_dir, &mm, &core, &r2_caps, h_tag, true)
		if !eok { fmt.eprintln("ERR cold export"); return false }
		fmt.printf("FROZEN_EXPORT_OK dir=%s h=%d cap=%s core=%s\n", export_dir, h_tag, string(chex[:16]), string(core_hex[:16]))
	}
	for bi in 0 ..< 8 {
		if (run_mask & (u8(1) << uint(bi))) != 0 {
			hb := hashes[bi]
			fmt.printf("BLOCK p%d ns=%d sha=%s\n", bi, ns[bi], string(hb[:16]))
		}
	}
	fmt.printf("OP1_DONE total_eps=%d total_ns=%d mother_ok=%d mother_bad=%d\n", m_ok, ns_tot, m_ok, m_bad)
	return true
}

main :: proc() {
	track: mem.Tracking_Allocator
	mem.tracking_allocator_init(&track, context.allocator)
	context.allocator = mem.tracking_allocator(&track)

	args := os.args[1:]
	run_mask: u8 = 0; spot := false; write_sum := false; n_threads := 16; h_tag: u32 = 0
	out_dir := "C:/orraea-odin-target/ophione-r1/run01"
	export_dir := ""; verify_dir := ""; tamper_dir := ""
	i := 0
	for i < len(args) {
		switch args[i] {
		case "--all": run_mask = 0xFF
		case "--p0": run_mask |= 1 << 0
		case "--p1": run_mask |= 1 << 1
		case "--p2": run_mask |= 1 << 2
		case "--p3": run_mask |= 1 << 3
		case "--p4": run_mask |= 1 << 4
		case "--p5": run_mask |= 1 << 5
		case "--p6": run_mask |= 1 << 6
		case "--p7": run_mask |= 1 << 7
		case "--spot-1t-16t": spot = true
		case "--summaries": write_sum = true
		case "--threads": if i + 1 < len(args) { v, _ := strconv.parse_int(args[i + 1], 10); n_threads = v; i += 1 }
		case "--out": if i + 1 < len(args) { out_dir = args[i + 1]; i += 1 }
		case "--cold-export": if i + 1 < len(args) { export_dir = args[i + 1]; i += 1 }
		case "--cold-h": if i + 1 < len(args) { v, _ := strconv.parse_int(args[i + 1], 10); h_tag = u32(v); i += 1 }
		case "--cold-verify": if i + 1 < len(args) { verify_dir = args[i + 1]; i += 1 }
		case "--cold-tamper": if i + 1 < len(args) { tamper_dir = args[i + 1]; i += 1 }
		}
		i += 1
	}

	rc := 0
	if spot {
		if !op1_exec_spot() { rc = 3 }
	} else if len(verify_dir) > 0 {
		ok, rb, sc, hd, ch, mh := op1.op1_cold_verify_frozen(verify_dir, true)
		fmt.printf("COLD_VERIFY ok=%v reopen_bytes=%d sha_checks=%d handles=%d cap=%s mother=%s\n", ok, rb, sc, hd, string(ch[:16]), string(mh[:16]))
		if !ok { rc = 4 }
	} else if len(tamper_dir) > 0 {
		ref, tot := op1.op1_cold_tamper_3of3(tamper_dir)
		fmt.printf("COLD_TAMPER refused=%d/%d\n", ref, tot)
		if ref != tot { rc = 4 }
	} else if run_mask != 0 {
		if !op1_exec_run(run_mask, out_dir, n_threads, export_dir, h_tag, write_sum) { rc = 2 }
	} else if len(export_dir) > 0 {
		mm := op1.op1_make_mother(); mw := op1.op1_mother_words(&mm)
		core: op1.Ophione_R1_Core_16384; op1.op1_init_core(&core, &mm, &mw)
		for s in u32(0) ..< 16 {
			sv := s
			qs := op1.OP1_Question_Seed_16{magic_u16 = 0x5153, encounter_id = 5, missing_dim_tag = 0xE7, failed_hyp_mask = 0xFFFF, witness_crc32 = op1.op1_crc32(([^]u8)(&sv)[:4])}
			op1.op1_qseed_seal(&qs); core.page1.metanoia_qseeds[s] = qs
		}
		r2_caps: [4]op1.OP1_R2_Capsule_64
		for k in 0 ..< 4 { r2_caps[k] = op1.OP1_R2_Capsule_64{magic = 0x4332_504F, version = 1, kind_id = u8(k), lineage = 0x0910_0002_0000_0000 | u64(k)} }
		eok, chex, _ := op1.op1_cold_export_frozen(export_dir, &mm, &core, &r2_caps, h_tag, true)
		fmt.printf("FROZEN_EXPORT_OK=%v h=%d cap=%s\n", eok, h_tag, string(chex[:16]))
		if !eok { rc = 4 }
	} else {
		fmt.eprintln("Usage: --all|--p0..--p7|--spot-1t-16t|--cold-export DIR|--cold-verify DIR|--cold-tamper DIR")
		rc = 1
	}

	leaks := len(track.allocation_map); bad := len(track.bad_free_array)
	fmt.printf("MEM leaks=%d bad_frees=%d\n", leaks, bad)
	mem.tracking_allocator_destroy(&track)
	if leaks > 0 || bad > 0 { os.exit(9) }
	if rc != 0 { os.exit(rc) }
}
