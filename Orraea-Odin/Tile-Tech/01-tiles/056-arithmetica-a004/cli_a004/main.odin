package arithmetica_a004_cli

import "core:fmt"
import "core:mem"
import "core:os"
import "core:strconv"
import "core:strings"
import "core:time"
import a3 "../src"

TARGET :: "C:/orraea-odin-target/arithmetica-a004"

Chambers :: struct {
	p_rec : []a3.A3_Episode_Rec_64,
	s_rec : []a3.A3_Episode_Rec_64,
	l_rec : []a3.A3_Episode_Rec_64,
	d_rec : []a3.A3_Episode_Rec_64,
	m_rec : []a3.A3_Episode_Rec_64,
	d2_rec: []a3.A3_Episode_Rec_64,
}

a3_run_main :: proc() -> int {
	args := os.args[1:]
	n_threads := 16
	fixture_dir := TARGET + "/fixture"
	oph_dir := "C:/orraea-odin-target/ophione-r1/ophione-r1-frozen-capsule"
	ten_dir := "C:/orraea-odin-target/tenaea-r1/tenaea-r1-frozen-capsule"
	zen_dir := "C:/orraea-odin-target/zenia-r1/zenia-r1-frozen-capsule"
	ar1_dir := "C:/orraea-odin-target/arithmetica-a001/arithmetica-capsule-pack"
	a001_run := "C:/orraea-odin-target/arithmetica-a001/run1"
	dep_index := "C:/code land/clean-rust/Orraea-Odin/arithmetica-a002/attempts/a002/AR2-DEPENDENCY-INDEX.json"
	out_dir := TARGET + "/run1"
	pack_dir := TARGET + "/arithmetica-a004-capsule-pack"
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
		case "--a001-run":    if i + 1 < len(args) { i += 1; a001_run = args[i] }
		case "--dep-index":   if i + 1 < len(args) { i += 1; dep_index = args[i] }
		case "--out":         if i + 1 < len(args) { i += 1; out_dir = args[i] }
		case "--pack-dir":    if i + 1 < len(args) { i += 1; pack_dir = args[i] }
		case "--h-tag":
			if i + 1 < len(args) { i += 1; if v, ok := strconv.parse_int(args[i], 10); ok && v >= 0 { cold_h = u32(v) } }
		}
		i += 1
	}

	boot, berr := a3.a3_quad_boot(oph_dir, ten_dir, zen_dir, ar1_dir)
	if !boot.ok { fmt.eprintf("QUAD_BOOT_FAIL: %s\n", berr); return 2 }
	fmt.printf("QUAD_BOOT_OK mother=%s rb=%d sc=%d hd=%d\n",
		string(boot.mother_sha_hex[:16]), boot.max_reopen_b, boot.max_reopen_sha, boot.max_handles)

	if cold_write || cold_verify || cold_tamper {
		if cold_write {
			wr := a3.a3_export_capsule_pack(pack_dir, &boot, cold_h, cold_h == 0)
			if !wr.ok { fmt.eprintf("COLD_WRITE_FAIL\n"); return 3 }
			fmt.printf("COLD_WRITE_OK h=%d abi=0x%08x digest=%s\n", cold_h, wr.envelope_abi, string(wr.digest_hex[:16]))
		}
		if cold_verify {
			vr := a3.a3_verify_capsule_pack(pack_dir, &boot, cold_h, cold_h == 0)
			if !vr.ok { fmt.eprintf("COLD_VERIFY_FAIL h=%d\n", cold_h); return 4 }
			fmt.printf("COLD_VERIFY_OK h=%d rb=%d sc=%d hd=%d digest=%s\n",
				cold_h, vr.reopen_payload_bytes, vr.reopen_payload_sha_checks, vr.max_live_handles, string(vr.digest_hex[:16]))
		}
		if cold_tamper {
			ref, tot := a3.a3_tamper_capsule_pack(pack_dir, &boot)
			fmt.printf("COLD_TAMPER_OK refused=%d/%d\n", ref, tot)
			if ref != tot { return 5 }
		}
		if !run_all && !spot_check { return 0 }
	}

	fx, fx_ok, ferr := a3.a3_load_wave2_fixtures(fixture_dir)
	if !fx_ok { fmt.eprintf("FIXTURE_LOAD_FAIL: %s\n", ferr); return 6 }
	defer a3.a3_free_fixtures(&fx)
	base := a3.A3_Ctx{fx = &fx, boot = &boot}

	// ── contexts ──
	pctx := a3.P_Ctx{base = base}
	pctx.wit = make([]a3.A3_Witness, a3.P_TOTAL); defer delete(pctx.wit)

	sctx := new(a3.S_Ctx); defer free(sctx)
	sctx.base = base
	for n in 0 ..< a3.S_NN { a3.s_build_table(&sctx.tables[n], a3.S_Ns[n]) }
	cells := make([dynamic]a3.S_Cell); defer delete(cells)
	a3.s_build_cells(&cells, &sctx.tables)
	sctx.cells = cells[:]
	s_total := len(sctx.cells) * a3.S_SEEDS
	sctx.samples = make([]u16, s_total * a3.S_MAXB); defer delete(sctx.samples)
	sctx.wit = make([]a3.A3_Witness, s_total); defer delete(sctx.wit)
	sctx.wit_max = make([]a3.A3_Witness, s_total); defer delete(sctx.wit_max)

	lctx := new(a3.L_Ctx); defer free(lctx)
	lctx.base = base
	a3.l_build(lctx)
	defer a3.l_free(lctx)
	l_total := a3.L_TOTAL(lctx)
	lctx.wit = make([]a3.A3_Witness, l_total); defer delete(lctx.wit)

	hist, a001_sha, hist_ok := a3.a3_load_hist(a001_run)
	if !hist_ok { fmt.eprintf("A001_LOAD_FAIL\n"); return 12 }
	defer delete(hist)
	index, idx_total, idx_sha, idx_ok := a3.a3_load_index(dep_index)
	if !idx_ok { fmt.eprintf("DEP_INDEX_LOAD_FAIL\n"); return 13 }
	defer delete(index)
	tabs := new(a3.D_Tables); defer free(tabs)
	a3.d_build_tables(tabs)
	dctx := new(a3.D_Ctx); defer free(dctx)
	dctx.base = base
	dctx.tabs = tabs
	dctx.hist = hist
	dctx.index = index
	a3.d_prepare(dctx)
	defer a3.d_free(dctx)

	mctx := new(a3.M_Ctx); defer free(mctx)
	mctx.mc = a3.M_Ctxs{base = &base, s = sctx, l = lctx, d = dctx}

	fmt.printf("INPUTS hist=%d index_groups=%d index_total=%d s_cells=%d s_total=%d l_tasks=%d l_total=%d\n",
		len(hist), len(index), idx_total, len(sctx.cells), s_total, len(lctx.tasks), l_total)

	if spot_check {
		ok_all := true
		run_pair :: proc(name: string, n: int, ctx: rawptr, fn: a3.A3_Range_Fn) -> bool {
			a := make([]a3.A3_Episode_Rec_64, n); defer delete(a)
			b := make([]a3.A3_Episode_Rec_64, n); defer delete(b)
			a3.a3_run_parallel(a, 1, ctx, fn)
			a3.a3_run_parallel(b, 16, ctx, fn)
			eq := a3.a3_hash_records(a) == a3.a3_hash_records(b)
			fmt.printf("  spot %s=%v\n", name, eq)
			return eq
		}
		ok_all = run_pair("p", a3.P_TOTAL, &pctx, a3.p_run_range) && ok_all
		ok_all = run_pair("s", s_total, sctx, a3.s_run_range) && ok_all
		ok_all = run_pair("l", l_total, lctx, a3.l_run_range) && ok_all
		ok_all = run_pair("d", a3.D_TOTAL, dctx, a3.d_run_range) && ok_all
		ok_all = run_pair("m", a3.M_TOTAL, mctx, a3.m_run_range) && ok_all
		fmt.printf("SPOT_1T_16T ALL=%v\n", ok_all)
		if !ok_all { return 7 }
		if !run_all { return 0 }
	}

	if run_all {
		if os.make_directory_all(out_dir) != nil { fmt.eprintf("MKDIR_FAIL\n"); return 8 }
		t0 := time.tick_now()
		ch: Chambers
		ch.p_rec = make([]a3.A3_Episode_Rec_64, a3.P_TOTAL); defer delete(ch.p_rec)
		ch.s_rec = make([]a3.A3_Episode_Rec_64, s_total); defer delete(ch.s_rec)
		ch.l_rec = make([]a3.A3_Episode_Rec_64, l_total); defer delete(ch.l_rec)
		ch.d_rec = make([]a3.A3_Episode_Rec_64, a3.D_TOTAL); defer delete(ch.d_rec)
		ch.m_rec = make([]a3.A3_Episode_Rec_64, a3.M_TOTAL); defer delete(ch.m_rec)
		ch.d2_rec = make([]a3.A3_Episode_Rec_64, len(hist)); defer delete(ch.d2_rec)
		a3.a3_run_parallel(ch.p_rec, n_threads, &pctx, a3.p_run_range)
		a3.a3_run_parallel(ch.s_rec, n_threads, sctx, a3.s_run_range)
		a3.a3_run_parallel(ch.l_rec, n_threads, lctx, a3.l_run_range)
		a3.a3_run_parallel(ch.d_rec, n_threads, dctx, a3.d_run_range)
		a3.a3_run_parallel(ch.m_rec, n_threads, mctx, a3.m_run_range)
		// D2: dependency inference records (one per historical question seed)
		for k in 0 ..< len(hist) {
			h := hist[k]
			mins, nm := a3.d_minimal_subsets(dctx.inf_ver[k])
			inferred: u8 = 0
			status: u8 = 0
			min_mask: u8 = 0
			if nm == 0 { status = 0 } else if nm == 1 {
				status = 1
				min_mask = mins[0]
				inferred = a3.d_caps_to_tags(mins[0])
			} else { status = 2 }
			ch.d2_rec[k] = a3.A3_Episode_Rec_64{
				block_id = 8, world_variant = h.block, policy_or_mode = h.world, aux_tag = h.policy,
				status_code = status, verdict_tag = u8(nm), flags = a3.A3_FLAG_MOTHER_OK | (u16(1) << 8 if dctx.inst_ok[k] else 0),
				seed_id = h.seed_id, ticks_or_probes = u32(k), billed_evals = 0,
				metric_a_i32 = i32(min_mask), metric_b_i32 = i32(inferred), metric_c_i32 = i32(dctx.dmask[k]),
				metric_d_i32 = i32(dctx.inf_ver[k]), metric_e_i32 = i32(dctx.inf_auth[k]),
				capsule_digest = h.cap_dig,
			}
		}
		dt_ms := time.duration_milliseconds(time.tick_since(t0))

		names := [6]string{"a3_p.bin", "a3_s.bin", "a3_l.bin", "a3_d.bin", "a3_m.bin", "a3_d2.bin"}
		slices := [6][]a3.A3_Episode_Rec_64{ch.p_rec, ch.s_rec, ch.l_rec, ch.d_rec, ch.m_rec, ch.d2_rec}
		hashes: [6][64]u8
		m_ok_cnt := 0
		for k in 0 ..< 6 {
			hashes[k] = a3.a3_hash_records(slices[k])
			if !a3.a3_write_recs(fmt.tprintf("%s/%s", out_dir, names[k]), slices[k]) { return 9 }
			for r in slices[k] { if (r.flags & a3.A3_FLAG_MOTHER_OK) != 0 { m_ok_cnt += 1 } }
		}
		total_recs := 0
		for k in 0 ..< 6 { total_recs += len(slices[k]) }

		// instance and sample dumps
		insts := make([]a3.P_InstRec, a3.P_N_WORLDS * a3.P_SEEDS); defer delete(insts)
		for w in 0 ..< a3.P_N_WORLDS { for sd in 0 ..< a3.P_SEEDS { insts[w * a3.P_SEEDS + sd] = a3.p_make_instance(u8(w), u32(sd)) } }
		ib := ([^]u8)(raw_data(insts))[:len(insts) * size_of(a3.P_InstRec)]
		if os.write_entire_file(fmt.tprintf("%s/a3_p_inputs.bin", out_dir), ib) != nil { return 9 }
		if !a3.a3_write_u16s(fmt.tprintf("%s/a3_s_samples.bin", out_dir), sctx.samples) { return 9 }
		if !a3.a3_write_p_detail(fmt.tprintf("%s/a3_p_detail.jsonl", out_dir), &fx.gf257_inv) { return 9 }
		if !a3.a3_write_s_theorem(fmt.tprintf("%s/a3_s_theorem.json", out_dir), sctx) { return 9 }
		if !a3.a3_write_l_fits(fmt.tprintf("%s/a3_l_fits.json", out_dir), lctx) { return 9 }

		// witnesses
		aggs := make([dynamic]a3.A3_Wit_Agg); defer delete(aggs)
		a3.a3_wit_aggregate(&aggs, pctx.wit)
		a3.a3_wit_aggregate(&aggs, sctx.wit)
		a3.a3_wit_aggregate(&aggs, sctx.wit_max)
		a3.a3_wit_aggregate(&aggs, lctx.wit)
		// dependency faculty executions (per question resolution tables)
		dw := make([dynamic]a3.A3_Witness); defer delete(dw)
		for ci in 0 ..< a3.D_NCAPS {
			for k in 0 ..< len(hist) {
				r := dctx.res[ci][k]
				op := a3.A3_OP_D_SHAM if ci == 4 else a3.A3_OP_D_BM
				if r.used == (a3.FAC_SIEVE | a3.FAC_LOCATE) { op = a3.A3_OP_D_LOCATE }
				if r.used == (a3.FAC_BM | a3.FAC_CLOCK) { op = a3.A3_OP_D_CLOCK }
				if !r.attempted { continue }
				append(&dw, a3.A3_Witness{in_digest = r.in_dig, out_digest = r.out_dig, cnt = {r.bm_steps, r.probes, r.cands, 0}, op_id = op, executed = 0 if ci == 4 else 1, refused = 0 if r.authorized else 1})
			}
		}
		a3.a3_wit_aggregate(&aggs, dw[:])
		if !a3.a3_write_witness_json(fmt.tprintf("%s/OPERATOR-EXECUTION-WITNESSES.json", out_dir), aggs[:],
			"aggregates over the full run; verification interventions are in a3_m.bin") { return 10 }
		a3.a3_write_wits(fmt.tprintf("%s/a3_p_wit.bin", out_dir), pctx.wit)

		sb := strings.builder_make(); defer strings.builder_destroy(&sb)
		fmt.sbprintf(&sb, "{{\n  \"schema\": \"arithmetica-a004-summary-v1\",\n  \"campaign\": \"ginger-kitsune-odin-lab-v01\",\n  \"run\": \"arithmetica-a004\",\n")
		fmt.sbprintf(&sb, "  \"authority\": \"proposed\",\n  \"scientific_qualification\": \"HOLD\",\n  \"review_kind\": \"ai_only_self_audit\",\n")
		fmt.sbprintf(&sb, "  \"mother_sha256\": \"%s\",\n  \"mother_ok\": %d,\n  \"total_records\": %d,\n  \"source_sha256_of_hot_files\": \"%s\",\n", string(boot.mother_sha_hex[:]), m_ok_cnt, total_recs, a3.A3_SRC_SHA)
		fmt.sbprintf(&sb, "  \"a001_run_sha256\": [")
		for k in 0 ..< 6 { fmt.sbprintf(&sb, "\"%s\"%s", string(a001_sha[k][:]), "," if k < 5 else "") }
		fmt.sbprintf(&sb, "],\n  \"dependency_index_sha256\": \"%s\",\n  \"dependency_index_total\": %d,\n  \"historical_question_seeds\": %d,\n", string(idx_sha[:]), idx_total, len(hist))
		fmt.sbprintf(&sb, "  \"blocks\": {{\n")
		for k in 0 ..< 6 {
			fmt.sbprintf(&sb, "    \"%s\": {{\"records\": %d, \"bytes\": %d, \"sha256\": \"%s\"}}%s\n", names[k], len(slices[k]), len(slices[k]) * 64, string(hashes[k][:]), "," if k < 5 else "")
		}
		fmt.sbprintf(&sb, "  }}\n}}\n")
		if !a3.a3_write_text(fmt.tprintf("%s/A3-SUMMARY.json", out_dir), &sb) { return 10 }
		fmt.printf("A3_RUN_OK threads=%d records=%d mother_ok=%d ms=%.3f\n", n_threads, total_recs, m_ok_cnt, dt_ms)
		for k in 0 ..< 6 { fmt.printf("  %s=%s\n", names[k], string(hashes[k][:])) }
	}
	return 0
}

main :: proc() {
	track: mem.Tracking_Allocator
	mem.tracking_allocator_init(&track, context.allocator)
	context.allocator = mem.tracking_allocator(&track)
	rc := a3_run_main()
	leaks := len(track.allocation_map)
	bad_frees := len(track.bad_free_array)
	mem.tracking_allocator_destroy(&track)
	fmt.printf("MEM leaks=%d bad_frees=%d\n", leaks, bad_frees)
	if rc != 0 { os.exit(rc) }
	if leaks != 0 || bad_frees != 0 { os.exit(11) }
}
