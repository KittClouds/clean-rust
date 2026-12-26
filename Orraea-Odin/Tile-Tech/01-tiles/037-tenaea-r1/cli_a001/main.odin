package main

// ============================================================================
// TENAEA-R1 (tenaea-r1-a001) CLI · 162,816 Episodes · 10,420,224 B Ledgers
// Zero floats, strict tracking allocator (leaks=0 bad_frees=0).
// ============================================================================

import "core:fmt"
import "core:mem"
import "core:os"
import "core:strconv"
import "core:strings"
import "core:time"
import tn1 "../src"

tn1_write_bin :: proc(path: string, recs: []tn1.TN1_Episode_Rec_64) -> bool {
	if len(recs) == 0 { return false }
	raw := ([^]u8)(raw_data(recs))[:len(recs) * size_of(tn1.TN1_Episode_Rec_64)]
	return os.write_entire_file(path, raw) == nil
}

tn1_recs_eq :: proc(a, b: []tn1.TN1_Episode_Rec_64) -> bool {
	if len(a) != len(b) { return false }
	ra := ([^]u8)(raw_data(a))[:len(a) * size_of(tn1.TN1_Episode_Rec_64)]
	rb := ([^]u8)(raw_data(b))[:len(b) * size_of(tn1.TN1_Episode_Rec_64)]
	for i in 0 ..< len(ra) {
		if ra[i] != rb[i] { return false }
	}
	return true
}

tn1_mother_stats :: proc(recs: []tn1.TN1_Episode_Rec_64) -> (ok, bad: int) {
	for r in recs {
		if (r.flags & tn1.TN1_FLAG_MOTHER_OK) != 0 { ok += 1 }
		else { bad += 1 }
	}
	return
}

tn1_exec_spot :: proc(seed_dir, bp_dir: string) -> bool {
	pack, err := tn1.tn1_load_and_verify_boot_pack(seed_dir, bp_dir)
	if !pack.all_ok { fmt.eprintln("BOOT_PACK_FAIL:", err); return false }

	n := 512
	a := make([]tn1.TN1_Episode_Rec_64, n); defer delete(a)
	b := make([]tn1.TN1_Episode_Rec_64, n); defer delete(b)
	good := true

	tn1.tn1_run_r0(a, &pack, 1); tn1.tn1_run_r0(b, &pack, 16); good = good && tn1_recs_eq(a, b)
	tn1.tn1_run_r1(a, &pack, 1); tn1.tn1_run_r1(b, &pack, 16); good = good && tn1_recs_eq(a, b)
	tn1.tn1_run_r2(a, &pack, 1); tn1.tn1_run_r2(b, &pack, 16); good = good && tn1_recs_eq(a, b)
	tn1.tn1_run_r3(a, &pack, 1); tn1.tn1_run_r3(b, &pack, 16); good = good && tn1_recs_eq(a, b)
	tn1.tn1_run_r4(a, &pack, 1); tn1.tn1_run_r4(b, &pack, 16); good = good && tn1_recs_eq(a, b)
	tn1.tn1_run_r5(a, &pack, 1); tn1.tn1_run_r5(b, &pack, 16); good = good && tn1_recs_eq(a, b)
	tn1.tn1_run_r6(a, &pack, 1); tn1.tn1_run_r6(b, &pack, 16); good = good && tn1_recs_eq(a, b)
	tn1.tn1_run_r7(a, &pack, 1); tn1.tn1_run_r7(b, &pack, 16); good = good && tn1_recs_eq(a, b)

	fmt.printf("SPOT_1T_16T_OK=%v (8 blocks x 512 eps)\n", good)
	return good
}

tn1_write_summaries :: proc(
	out_dir: string,
	r0, r1, r2, r3, r4, r5, r6, r7: []tn1.TN1_Episode_Rec_64,
	hashes: [8][64]u8,
) -> bool {
	sb: strings.Builder
	strings.builder_init(&sb)
	defer strings.builder_destroy(&sb)
	fmt.sbprintf(&sb, "{{\n  \"schema\": \"tenaea-r1-summary-v1\",\n  \"total_episodes\": %d,\n  \"total_bytes\": %d,\n  \"mother_sha256\": \"%s\",\n  \"authority\": \"proposed\",\n  \"qualification\": \"HOLD\",\n  \"review\": \"ai_only_self_audit\",\n  \"blocks\": {{\n",
		tn1.TN1_TOTAL_COUNT, tn1.TN1_TOTAL_COUNT * 64, tn1.TN1_MOTHER_HEX)
	cnts := [8]int{len(r0), len(r1), len(r2), len(r3), len(r4), len(r5), len(r6), len(r7)}
	for bi in 0 ..< 8 {
		hb := hashes[bi]
		fmt.sbprintf(&sb, "    \"r%d\": {{\"episodes\": %d, \"bytes\": %d, \"sha256\": \"%s\"}}%s\n",
			bi, cnts[bi], cnts[bi] * 64, string(hb[:]), "," if bi < 7 else "")
	}
	fmt.sbprintf(&sb, "  }}\n}}\n")
	return os.write_entire_file(fmt.tprintf("%s/TN1-SUMMARY.json", out_dir), transmute([]u8)strings.to_string(sb)) == nil
}

tn1_exec_run :: proc(
	run_mask: u8,
	seed_dir, bp_dir, out_dir: string,
	n_threads: int,
	export_dir: string,
	h_tag: u32,
	write_sum: bool,
) -> bool {
	if os.make_directory_all(out_dir) != nil { fmt.eprintln("ERR mkdir", out_dir); return false }
	pack, err := tn1.tn1_load_and_verify_boot_pack(seed_dir, bp_dir)
	if !pack.all_ok { fmt.eprintln("TN1_G0_FAIL boot_pack:", err); return false }
	fmt.printf("BOOT_CAPS_OK=true (7/7 capsules + FG1/FG2 cold_H + mother=%s)\n", tn1.TN1_MOTHER_HEX[:16])

	r0 := make([]tn1.TN1_Episode_Rec_64, tn1.TN1_R0_COUNT if (run_mask & 1) != 0 else 0); defer delete(r0)
	r1 := make([]tn1.TN1_Episode_Rec_64, tn1.TN1_R1_COUNT if (run_mask & 2) != 0 else 0); defer delete(r1)
	r2 := make([]tn1.TN1_Episode_Rec_64, tn1.TN1_R2_COUNT if (run_mask & 4) != 0 else 0); defer delete(r2)
	r3 := make([]tn1.TN1_Episode_Rec_64, tn1.TN1_R3_COUNT if (run_mask & 8) != 0 else 0); defer delete(r3)
	r4 := make([]tn1.TN1_Episode_Rec_64, tn1.TN1_R4_COUNT if (run_mask & 16) != 0 else 0); defer delete(r4)
	r5 := make([]tn1.TN1_Episode_Rec_64, tn1.TN1_R5_COUNT if (run_mask & 32) != 0 else 0); defer delete(r5)
	r6 := make([]tn1.TN1_Episode_Rec_64, tn1.TN1_R6_COUNT if (run_mask & 64) != 0 else 0); defer delete(r6)
	r7 := make([]tn1.TN1_Episode_Rec_64, tn1.TN1_R7_COUNT if (run_mask & 128) != 0 else 0); defer delete(r7)

	ns: [8]i64
	hashes: [8][64]u8
	m_ok_tot := 0; m_bad_tot := 0
	t_all := time.now()

	if len(r0) > 0 { t := time.now(); tn1.tn1_run_r0(r0, &pack, n_threads); ns[0] = time.duration_nanoseconds(time.since(t)); hashes[0] = tn1.tn1_hash_records(r0); ok, bad := tn1_mother_stats(r0); m_ok_tot += ok; m_bad_tot += bad; if !tn1_write_bin(fmt.tprintf("%s/tn1_r0.bin", out_dir), r0) { return false } }
	if len(r1) > 0 { t := time.now(); tn1.tn1_run_r1(r1, &pack, n_threads); ns[1] = time.duration_nanoseconds(time.since(t)); hashes[1] = tn1.tn1_hash_records(r1); ok, bad := tn1_mother_stats(r1); m_ok_tot += ok; m_bad_tot += bad; if !tn1_write_bin(fmt.tprintf("%s/tn1_r1.bin", out_dir), r1) { return false } }
	if len(r2) > 0 { t := time.now(); tn1.tn1_run_r2(r2, &pack, n_threads); ns[2] = time.duration_nanoseconds(time.since(t)); hashes[2] = tn1.tn1_hash_records(r2); ok, bad := tn1_mother_stats(r2); m_ok_tot += ok; m_bad_tot += bad; if !tn1_write_bin(fmt.tprintf("%s/tn1_r2.bin", out_dir), r2) { return false } }
	if len(r3) > 0 { t := time.now(); tn1.tn1_run_r3(r3, &pack, n_threads); ns[3] = time.duration_nanoseconds(time.since(t)); hashes[3] = tn1.tn1_hash_records(r3); ok, bad := tn1_mother_stats(r3); m_ok_tot += ok; m_bad_tot += bad; if !tn1_write_bin(fmt.tprintf("%s/tn1_r3.bin", out_dir), r3) { return false } }
	if len(r4) > 0 { t := time.now(); tn1.tn1_run_r4(r4, &pack, n_threads); ns[4] = time.duration_nanoseconds(time.since(t)); hashes[4] = tn1.tn1_hash_records(r4); ok, bad := tn1_mother_stats(r4); m_ok_tot += ok; m_bad_tot += bad; if !tn1_write_bin(fmt.tprintf("%s/tn1_r4.bin", out_dir), r4) { return false } }
	if len(r5) > 0 { t := time.now(); tn1.tn1_run_r5(r5, &pack, n_threads); ns[5] = time.duration_nanoseconds(time.since(t)); hashes[5] = tn1.tn1_hash_records(r5); ok, bad := tn1_mother_stats(r5); m_ok_tot += ok; m_bad_tot += bad; if !tn1_write_bin(fmt.tprintf("%s/tn1_r5.bin", out_dir), r5) { return false } }
	if len(r6) > 0 { t := time.now(); tn1.tn1_run_r6(r6, &pack, n_threads); ns[6] = time.duration_nanoseconds(time.since(t)); hashes[6] = tn1.tn1_hash_records(r6); ok, bad := tn1_mother_stats(r6); m_ok_tot += ok; m_bad_tot += bad; if !tn1_write_bin(fmt.tprintf("%s/tn1_r6.bin", out_dir), r6) { return false } }
	if len(r7) > 0 { t := time.now(); tn1.tn1_run_r7(r7, &pack, n_threads); ns[7] = time.duration_nanoseconds(time.since(t)); hashes[7] = tn1.tn1_hash_records(r7); ok, bad := tn1_mother_stats(r7); m_ok_tot += ok; m_bad_tot += bad; if !tn1_write_bin(fmt.tprintf("%s/tn1_r7.bin", out_dir), r7) { return false } }

	ns_tot := time.duration_nanoseconds(time.since(t_all))
	if m_bad_tot > 0 { fmt.eprintln("ERR mother_bad=", m_bad_tot); return false }

	if write_sum && run_mask == 0xFF {
		if !tn1_write_summaries(out_dir, r0, r1, r2, r3, r4, r5, r6, r7, hashes) { return false }
		side := fmt.tprintf(
			"{{\n  \"schema\": \"tn1-timing-sidecar-v1\",\n  \"threads\": %d,\n  \"total_episodes\": %d,\n  \"total_bytes\": %d,\n  \"total_elapsed_ns\": %d,\n  \"mother_ok\": %d,\n  \"mother_bad\": %d,\n  \"blocks_ns\": [%d, %d, %d, %d, %d, %d, %d, %d]\n}}\n",
			n_threads, m_ok_tot, m_ok_tot * 64, ns_tot, m_ok_tot, m_bad_tot,
			ns[0], ns[1], ns[2], ns[3], ns[4], ns[5], ns[6], ns[7],
		)
		if os.write_entire_file(fmt.tprintf("%s/TN1-TIMING-SIDECAR.json", out_dir), transmute([]u8)side) != nil { return false }
	}

	if len(export_dir) > 0 {
		core: tn1.Tenaea_R1_Core_16384
		tn1.tn1_init_core(&core, &pack, 3)
		// Populate deterministic sealed Question_Seed_16 vault entries for Encounter 5
		for s in u32(0) ..< 16 {
			sv := s
			qs := tn1.Question_Seed_16{
				magic_u16 = 0x5153, encounter_id = 5, missing_dim_tag = 0xE5,
				failed_hyp_mask = 0b0001_1111, witness_crc32 = tn1.tn1_crc32(([^]u8)(&sv)[:4]),
			}
			tn1.tn1_qseed_seal(&qs)
			core.page1.question_seed_vault[s] = qs
		}
		r2_caps: [4]tn1.TN1_R2_Capsule_64
		r2_caps[0] = tn1.TN1_R2_Capsule_64{magic = 0x4332_5254, version = 1, kind_id = 0, ep_count = tn1.TN1_R3_COUNT, lineage = 0x7EA1_0002_0000_0000}
		r2_caps[1] = tn1.TN1_R2_Capsule_64{magic = 0x4332_5254, version = 1, kind_id = 1, ep_count = tn1.TN1_R4_COUNT + tn1.TN1_R5_COUNT, lineage = 0x7EA1_0002_0000_0001}
		r2_caps[2] = tn1.TN1_R2_Capsule_64{magic = 0x4332_5254, version = 1, kind_id = 2, ep_count = tn1.TN1_R6_COUNT, lineage = 0x7EA1_0002_0000_0002}
		r2_caps[3] = tn1.TN1_R2_Capsule_64{magic = 0x4332_5254, version = 1, kind_id = 3, ep_count = tn1.TN1_R7_COUNT, lineage = 0x7EA1_0002_0000_0003}
		eok, chex, core_hex := tn1.tn1_cold_export_frozen(export_dir, &pack, &core, &r2_caps, h_tag, true)
		if !eok { fmt.eprintln("ERR cold export"); return false }
		fmt.printf("FROZEN_EXPORT_OK dir=%s h=%d cap=%s core=%s\n", export_dir, h_tag, string(chex[:16]), string(core_hex[:16]))
	}

	for bi in 0 ..< 8 {
		if (run_mask & (u8(1) << uint(bi))) != 0 {
			fmt.printf("BLOCK r%d ns=%d sha=%s\n", bi, ns[bi], string(hashes[bi][:16]))
		}
	}
	fmt.printf("TN1_DONE total_eps=%d total_ns=%d mother_ok=%d mother_bad=%d\n", m_ok_tot, ns_tot, m_ok_tot, m_bad_tot)
	return true
}

main :: proc() {
	track: mem.Tracking_Allocator
	mem.tracking_allocator_init(&track, context.allocator)
	context.allocator = mem.tracking_allocator(&track)

	args := os.args[1:]
	run_mask: u8 = 0
	spot := false
	cold_verify_dir := ""
	cold_tamper_dir := ""
	cold_export_dir := ""
	h_tag: u32 = 0
	seed_dir := "C:/orraea-odin-target/camp-fang-a001/tenaea-r1-seed-pack"
	bp_dir := "C:/orraea-odin-target/camp-fang-a002/tenaea-r1-blueprint-pack"
	out_dir := "C:/orraea-odin-target/tenaea-r1/run01"
	n_threads := 16
	write_sum := false

	i := 0
	for i < len(args) {
		switch args[i] {
		case "--all": run_mask = 0xFF
		case "--r0":  run_mask |= 1 << 0
		case "--r1":  run_mask |= 1 << 1
		case "--r2":  run_mask |= 1 << 2
		case "--r3":  run_mask |= 1 << 3
		case "--r4":  run_mask |= 1 << 4
		case "--r5":  run_mask |= 1 << 5
		case "--r6":  run_mask |= 1 << 6
		case "--r7":  run_mask |= 1 << 7
		case "--spot-1t-16t": spot = true
		case "--summaries": write_sum = true
		case "--threads":
			if i + 1 < len(args) { v, _ := strconv.parse_int(args[i + 1], 10); n_threads = v; i += 1 }
		case "--seed-pack":
			if i + 1 < len(args) { seed_dir = args[i + 1]; i += 1 }
		case "--blueprint-pack":
			if i + 1 < len(args) { bp_dir = args[i + 1]; i += 1 }
		case "--out":
			if i + 1 < len(args) { out_dir = args[i + 1]; i += 1 }
		case "--cold-export":
			if i + 1 < len(args) { cold_export_dir = args[i + 1]; i += 1 }
		case "--cold-h":
			if i + 1 < len(args) { v, _ := strconv.parse_int(args[i + 1], 10); h_tag = u32(v); i += 1 }
		case "--cold-verify":
			if i + 1 < len(args) { cold_verify_dir = args[i + 1]; i += 1 }
		case "--cold-tamper":
			if i + 1 < len(args) { cold_tamper_dir = args[i + 1]; i += 1 }
		}
		i += 1
	}

	rc := 0
	if spot {
		if !tn1_exec_spot(seed_dir, bp_dir) { rc = 3 }
	} else if len(cold_verify_dir) > 0 {
		ok, rb, sc, hd, ch, mh := tn1.tn1_cold_verify_frozen(cold_verify_dir, true)
		fmt.printf("COLD_VERIFY ok=%v reopen_bytes=%d sha_checks=%d handles=%d cap=%s mother=%s\n", ok, rb, sc, hd, string(ch[:16]), string(mh[:16]))
		if !ok { rc = 4 }
	} else if len(cold_tamper_dir) > 0 {
		ref, tot := tn1.tn1_cold_tamper_3of3(cold_tamper_dir)
		fmt.printf("COLD_TAMPER refused=%d/%d\n", ref, tot)
		if ref != tot { rc = 4 }
	} else if run_mask != 0 {
		if !tn1_exec_run(run_mask, seed_dir, bp_dir, out_dir, n_threads, cold_export_dir, h_tag, write_sum) { rc = 2 }
	} else if len(cold_export_dir) > 0 {
		pack, err := tn1.tn1_load_and_verify_boot_pack(seed_dir, bp_dir)
		if !pack.all_ok { fmt.eprintln("BOOT_PACK_FAIL:", err); rc = 4 }
		else {
			core: tn1.Tenaea_R1_Core_16384
			tn1.tn1_init_core(&core, &pack, 3)
			for s in u32(0) ..< 16 {
				sv := s
				qs := tn1.Question_Seed_16{magic_u16 = 0x5153, encounter_id = 5, missing_dim_tag = 0xE5, failed_hyp_mask = 0b0001_1111, witness_crc32 = tn1.tn1_crc32(([^]u8)(&sv)[:4])}
				tn1.tn1_qseed_seal(&qs)
				core.page1.question_seed_vault[s] = qs
			}
			r2_caps: [4]tn1.TN1_R2_Capsule_64
			for k in 0 ..< 4 { r2_caps[k] = tn1.TN1_R2_Capsule_64{magic = 0x4332_5254, version = 1, kind_id = u8(k), lineage = 0x7EA1_0002_0000_0000 | u64(k)} }
			eok, chex, core_hex := tn1.tn1_cold_export_frozen(cold_export_dir, &pack, &core, &r2_caps, h_tag, true)
			fmt.printf("FROZEN_EXPORT_OK=%v h=%d cap=%s core=%s\n", eok, h_tag, string(chex[:16]), string(core_hex[:16]))
			if !eok { rc = 4 }
		}
	} else {
		fmt.eprintln("Usage: --all|--r0..--r7|--spot-1t-16t|--cold-export DIR|--cold-verify DIR|--cold-tamper DIR")
		rc = 1
	}

	leaks := len(track.allocation_map)
	bad_frees := len(track.bad_free_array)
	fmt.printf("MEM leaks=%d bad_frees=%d\n", leaks, bad_frees)
	mem.tracking_allocator_destroy(&track)
	if leaks > 0 || bad_frees > 0 { os.exit(9) }
	if rc != 0 { os.exit(rc) }
}
