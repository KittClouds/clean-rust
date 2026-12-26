package main

import "core:fmt"
import "core:os"
import "core:strconv"
import "core:strings"
import "core:thread"
import "core:time"
import z "../src"

Block_Work :: struct {
	block_id   : int,
	start_idx  : int,
	end_idx    : int,
	out_buf    : []z.ZN1_Episode_Rec_64,
	core_ptr   : ^z.Zenia_R1_Core_16384,
	gf_ptr     : ^z.ZN1_GF64_Tables,
	oph_cap_ok : bool,
}

worker_proc :: proc(t: ^thread.Thread) {
	w := (^Block_Work)(t.data)
	for i in w.start_idx ..< w.end_idx {
		switch w.block_id {
		case 0: w.out_buf[i] = z.zn1_eval_z0_job(i, w.core_ptr)
		case 1: w.out_buf[i] = z.zn1_eval_z1_job(i, w.core_ptr)
		case 2: w.out_buf[i] = z.zn1_eval_z2_job(i, w.core_ptr)
		case 3: w.out_buf[i] = z.zn1_eval_z3_job(i, w.core_ptr, w.gf_ptr)
		case 4: w.out_buf[i] = z.zn1_eval_z4_job(i, w.core_ptr, w.gf_ptr)
		case 5: w.out_buf[i] = z.zn1_eval_z5_job(i, w.core_ptr)
		case 6: w.out_buf[i] = z.zn1_eval_z6_job(i, w.core_ptr, w.oph_cap_ok)
		case 7: w.out_buf[i] = z.zn1_eval_z7_job(i, w.core_ptr)
		}
	}
}

run_block :: proc(bid, count, n_threads: int, core: ^z.Zenia_R1_Core_16384, gf: ^z.ZN1_GF64_Tables, oph_ok: bool, out_dir: string) -> (recs: []z.ZN1_Episode_Rec_64, ns: i64) {
	recs = make([]z.ZN1_Episode_Rec_64, count)
	t0 := time.tick_now()
	if n_threads <= 1 {
		w := Block_Work{bid, 0, count, recs, core, gf, oph_ok}
		th: thread.Thread
		th.data = &w
		worker_proc(&th)
	} else {
		works := make([]Block_Work, n_threads); defer delete(works)
		threads := make([]^thread.Thread, n_threads); defer delete(threads)
		chunk := (count + n_threads - 1) / n_threads
		spawned := 0
		for ti in 0 ..< n_threads {
			s := ti * chunk
			if s >= count { break }
			e := s + chunk
			if e > count { e = count }
			works[ti] = Block_Work{bid, s, e, recs, core, gf, oph_ok}
			th := thread.create(worker_proc)
			th.data = &works[ti]
			threads[spawned] = th
			spawned += 1
			thread.start(th)
		}
		for ti in 0 ..< spawned {
			thread.join(threads[ti])
			thread.destroy(threads[ti])
		}
	}
	ns = time.duration_nanoseconds(time.tick_since(t0))
	raw := ([^]u8)(raw_data(recs))[:count * size_of(z.ZN1_Episode_Rec_64)]
	out_path := fmt.tprintf("%s/zn1_z%d.bin", out_dir, bid)
	_ = os.write_entire_file(out_path, raw)
	return recs, ns
}

// Measure classical O(2^n) FWHT emulation scaling sidecar (n = 6, 8, 10, 12, 14)
measure_emul_scaling :: proc(out_path: string) {
	b: strings.Builder
	strings.builder_init(&b)
	defer strings.builder_destroy(&b)
	strings.write_string(&b, "{\n  \"scaling_O_2_n\": [\n")
	ns_list := [5]int{6, 8, 10, 12, 14}
	for idx in 0 ..< 5 {
		n := ns_list[idx]
		sz := 1 << uint(n)
		buf := make([]i64, sz)
		for i in 0 ..< sz { buf[i] = 1 if (i & 1) == 0 else -1 }
		t0 := time.tick_now()
		lh := 1
		for lh < sz {
			i := 0
			for i < sz {
				for j in 0 ..< lh {
					u := buf[i + j]; v := buf[i + j + lh]
					buf[i + j] = u + v; buf[i + j + lh] = u - v
				}
				i += lh << 1
			}
			lh <<= 1
		}
		dt := time.duration_nanoseconds(time.tick_since(t0))
		delete(buf)
		comma := "," if idx < 4 else ""
		strings.write_string(&b, "    {")
		fmt.sbprintf(&b, "\"n_qubits\": %d, \"state_dim\": %d, \"bytes\": %d, \"fwht_ns\": %d", n, sz, sz * 8, dt)
		strings.write_string(&b, "}")
		fmt.sbprintf(&b, "%s\n", comma)
	}
	strings.write_string(&b, "  ]\n}\n")
	_ = os.write_entire_file(out_path, transmute([]u8)strings.to_string(b))
}

main :: proc() {
	out_dir := "C:/orraea-odin-target/zenia-r1/run1"
	oph_dir := "C:/orraea-odin-target/ophione-r1/ophione-r1-frozen-capsule"
	cap_dir := "C:/orraea-odin-target/zenia-r1/zenia-r1-frozen-capsule"
	n_threads := 16
	run_mask: u32 = 0
	do_byte_flip := false
	do_cold_verify := false
	for i in 1 ..< len(os.args) {
		a := os.args[i]
		switch {
		case a == "--all": run_mask = 0xFF
		case a == "--z0": run_mask |= 1 << 0
		case a == "--z1": run_mask |= 1 << 1
		case a == "--z2": run_mask |= 1 << 2
		case a == "--z3": run_mask |= 1 << 3
		case a == "--z4": run_mask |= 1 << 4
		case a == "--z5": run_mask |= 1 << 5
		case a == "--z6": run_mask |= 1 << 6
		case a == "--z7": run_mask |= 1 << 7
		case a == "--threads" && i + 1 < len(os.args):
			v, ok := strconv.parse_int(os.args[i + 1])
			if ok && v >= 1 && v <= 64 { n_threads = v }
		case a == "--out" && i + 1 < len(os.args): out_dir = os.args[i + 1]
		case a == "--ophione-cap" && i + 1 < len(os.args): oph_dir = os.args[i + 1]
		case a == "--cap-dir" && i + 1 < len(os.args): cap_dir = os.args[i + 1]
		case a == "--cold-verify": do_cold_verify = true
		case a == "--byte-flip": do_byte_flip = true
		}
	}
	if run_mask == 0 { run_mask = 0xFF }
	_ = os.make_directory_all(out_dir)

	core := new(z.Zenia_R1_Core_16384); defer free(core)
	if !z.zn1_mother_init(core) {
		fmt.println("MOTHER_INIT_FAIL")
		os.exit(2)
	}
	z.zn1_gf257_build_inv_lut(&core.p2.gf257_inv_lut)
	gf := z.zn1_gf64_build()
	oph_ok := z.zn1_check_ophione_capsule_ro(oph_dir)

	if do_byte_flip {
		fdir := fmt.tprintf("%s_flip", cap_dir)
		rec0 := z.zn1_eval_z0_job(0, core)
		_ = z.zn1_cold_write(fdir, &rec0, &core.p0.mother_sha_pre, 1)
		bfp := fmt.tprintf("%s/gen_0000.cold_H.bin", fdir)
		data, err := os.read_entire_file(bfp, context.allocator)
		if err != nil || len(data) < 64 { os.exit(2) }
		data[len(data) - 16] ~= 0x01
		_ = os.write_entire_file(bfp, data)
		v := z.zn1_cold_verify(fdir, &rec0, 1)
		if !v.ok {
			fmt.println("ZN1_COLD_H_BYTE_FLIP_REFUSED=true")
			os.exit(4)
		}
		os.exit(1)
	}

	counts := [8]int{z.ZN1_Z0_COUNT, z.ZN1_Z1_COUNT, z.ZN1_Z2_COUNT, z.ZN1_Z3_COUNT, z.ZN1_Z4_COUNT, z.ZN1_Z5_COUNT, z.ZN1_Z6_COUNT, z.ZN1_Z7_COUNT}
	block_ns: [8]i64
	mother_ok_cnt: u64 = 0
	total_eps: u64 = 0
	var_digest: u64 = 0xCBF29CE484222325
	snap_rec: z.ZN1_Episode_Rec_64

	t_all := time.tick_now()
	for bid in 0 ..< 8 {
		if ((run_mask >> uint(bid)) & 1) == 0 { continue }
		recs, ns := run_block(bid, counts[bid], n_threads, core, &gf, oph_ok, out_dir)
		block_ns[bid] = ns
		if bid == 0 { snap_rec = recs[0] }
		for r in recs {
			total_eps += 1
			if (r.flags & z.ZN1_FLAG_MOTHER_OK) != 0 { mother_ok_cnt += 1 }
			var_digest = z.zn1_fnv64(var_digest, r.final_state_h)
		}
		delete(recs)
	}
	tot_ns := time.duration_nanoseconds(time.tick_since(t_all))
	mother_post_ok := z.zn1_mother_verify(core)

	// Cold-H export/verify (H=0/1/32 + 3 tamper checks)
	cold_ok := true
	cold_dig: [64]u8
	if do_cold_verify || run_mask == 0xFF {
		cw0 := z.zn1_cold_write(cap_dir, &snap_rec, &core.p0.mother_sha_pre, 0)
		cv0 := z.zn1_cold_verify(cap_dir, &snap_rec, 0)
		cv1 := z.zn1_cold_verify(cap_dir, &snap_rec, 1)
		cv32 := z.zn1_cold_verify(cap_dir, &snap_rec, 32)
		bad_rec := snap_rec; bad_rec.metric_a_i32 ~= 1
		cv_t1 := z.zn1_cold_verify(cap_dir, &bad_rec, 1)
		cold_ok = cw0.ok && cv0.ok && cv1.ok && cv32.ok && !cv_t1.ok
		cold_dig = cv1.digest_hex
	}

	measure_emul_scaling(fmt.tprintf("%s/ZN1-TIMING-SIDECAR.json", out_dir))

	// Write compact ZN1-SUMMARY.json (excluding wall-clock ns for exact RUN1==RUN2 parity!)
	sb: strings.Builder
	strings.builder_init(&sb)
	defer strings.builder_destroy(&sb)
	strings.write_string(&sb, "{\n")
	fmt.sbprintf(&sb, "  \"total_episodes\": %d,\n", total_eps)
	fmt.sbprintf(&sb, "  \"mother_ok_count\": %d,\n", mother_ok_cnt)
	fmt.sbprintf(&sb, "  \"mother_post_ok\": %v,\n", mother_post_ok)
	fmt.sbprintf(&sb, "  \"ophione_capsule_ro_ok\": %v,\n", oph_ok)
	fmt.sbprintf(&sb, "  \"cold_h_ok\": %v,\n", cold_ok)
	fmt.sbprintf(&sb, "  \"cold_h_digest\": \"%s\",\n", string(cold_dig[:]))
	fmt.sbprintf(&sb, "  \"ledger_fnv64\": \"0x%016x\",\n", var_digest)
	fmt.sbprintf(&sb, "  \"core_bytes\": %d\n", size_of(z.Zenia_R1_Core_16384))
	strings.write_string(&sb, "}\n")
	_ = os.write_entire_file(fmt.tprintf("%s/ZN1-SUMMARY.json", out_dir), transmute([]u8)strings.to_string(sb))

	fmt.printf("ZN1_DONE eps=%d mother=%d/%d post=%v oph_ro=%v cold_ok=%v threads=%d wall_ms=%d.%d digest=0x%016x\n",
		total_eps, mother_ok_cnt, total_eps, mother_post_ok, oph_ok, cold_ok, n_threads, tot_ns / 1_000_000, (tot_ns / 100_000) % 10, var_digest)
	if !mother_post_ok || !cold_ok { os.exit(1) }
}
