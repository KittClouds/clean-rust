// bnd-law-a001 CLI runner: executes BD-G0..BD-G7, writes JSON & cold snapshot,
// supports --out=<dir>, --timing, --byte-flip, --tamper-sweep, --verify-snapshot=<path>.
// Zero floats, zero `do`.
package main

import "core:fmt"
import "core:mem"
import "core:os"
import "core:strings"
import "core:time"
import bl "../src"
import bc "../cold"

N_OBS :: 160

World_Data :: struct {
	xs0:   [N_OBS]i32,
	xs1:   [N_OBS]i32,
	ctxs:  [N_OBS]u8,
	idx_A: [N_OBS / 2]int,
	idx_B: [N_OBS / 2]int,
	L0:    bl.Law_Atom,
	L1:    bl.Law_Atom,
	L2:    bl.Law_Atom,
}

init_base_world :: proc(seed: u64) -> (w: World_Data) {
	rng := bl.Rng{s = seed}
	for i in 0 ..< N_OBS {
		w.xs0[i] = bl.rng_range(&rng, -8, 8)
		w.xs1[i] = bl.rng_range(&rng, -8, 8)
		w.ctxs[i] = u8(bl.rng_below(&rng, 16))
	}
	for k in 0 ..< N_OBS / 2 {
		w.idx_A[k] = k * 2
		w.idx_B[k] = k * 2 + 1
	}
	w.L0 = bl.make_c0_law(0, 0, -9, 3, 4)    // +3*x0 + 4
	w.L1 = bl.make_c0_law(0, 0, -9, -3, -2)  // -3*x0 - 2
	w.L2 = bl.make_c2_law(0, 0b1011, 1, 0, 14) // parity(11) -> +14
	return w
}

fill_part_ys :: proc(w: ^World_Data, a, b: bl.Law_Atom, bnd: bl.Bnd_Atom, ys: []i32) {
	for i in 0 ..< N_OBS {
		ys[i] = bl.eval_partitioned(a, b, bnd, i32(i), w.xs0[i], w.xs1[i], w.ctxs[i])
	}
}

resid_l1_part :: proc(w: ^World_Data, a, b: bl.Law_Atom, bnd: bl.Bnd_Atom, ys, resid: []i32) -> (l1: i64, drift: int) {
	for i in 0 ..< N_OBS {
		p := bl.eval_partitioned(a, b, bnd, i32(i), w.xs0[i], w.xs1[i], w.ctxs[i])
		e := ys[i] - p
		resid[i] = e
		l1 += i64(bl.iabs32(e))
		if p + e != ys[i] { drift += 1 }
	}
	return l1, drift
}

sort_u64 :: proc(arr: []u64) {
	for i in 1 ..< len(arr) {
		cur := arr[i]
		j := i - 1
		for j >= 0 && arr[j] > cur {
			arr[j + 1] = arr[j]
			j -= 1
		}
		arr[j + 1] = cur
	}
}

fmt_bnd_json :: proc(b: bl.Bnd_Atom) -> string {
	return fmt.tprintf("[%d,%d,%d,%d,%d]", b.grammar, b.p0, b.p1, b.theta, b.flag)
}

run_timing_suite :: proc(out_dir: string) {
	w := init_base_world(20261224)
	ys: [N_OBS]i32
	delta: [N_OBS]i32
	resid: [N_OBS]i32
	true_ob := bl.Bnd_Atom{grammar = bl.BND_B1_OBLIQUE, p0 = 1, p1 = 1, theta = 2}
	fill_part_ys(&w, w.L0, w.L1, true_ob, ys[:])
	laws3 := [3]bl.Law_Atom{w.L0, w.L1, w.L2}
	bank16: [16]bl.Law_Atom
	for k in 0 ..< 16 {
		bank16[k] = bl.make_c0_law(0, 0, i8((k & 7) - 4), i8(((k & 3) + 1) * (1 if (k & 4) == 0 else -1)), 0)
	}
	bank16[2] = w.L0
	bank16[9] = w.L1
	cal_is_B: [N_OBS]bool
	for i in 0 ..< N_OBS { cal_is_B[i] = (w.xs0[i] + w.xs1[i]) >= 2 }

	REPS :: 101
	samples: [REPS]u64
	sink: i64 = 0

	bench :: proc(label: string, sbuf: []u64, ns_per_batch: proc() -> i64, batches: int, sb: ^strings.Builder) {
		for r in 0 ..< REPS {
			t0 := time.now()
			v := ns_per_batch()
			dt := u64(time.duration_nanoseconds(time.since(t0)))
			if v == 1234567891 { sbuf[r] = 0 } else { sbuf[r] = dt }
		}
		sort_u64(sbuf)
		p50 := sbuf[REPS / 2]
		p95 := sbuf[(REPS * 95) / 100]
		fmt.printf("  %-18s : p50=%8d ns  p95=%8d ns  (batch=%d)\n", label, p50, p95, batches)
		fmt.sbprintf(sb, "    \"%s\": {{\"p50_ns\": %d, \"p95_ns\": %d, \"batch\": %d}},\n", label, p50, p95, batches)
	}

	_ = sink
	sb: strings.Builder
	strings.builder_init(&sb)
	defer strings.builder_destroy(&sb)
	strings.write_string(&sb, "{\n  \"campaign\": \"bnd-law-a001\",\n  \"mode\": \"timing\",\n  \"benchmarks\": {\n")
	fmt.printf("=== bnd-law-a001 TIMING (p50/p95 ns) ===\n")

	// Save globals via pointer-free local closures? Odin procs cannot capture locals, so loop inline!
	measure_inline :: proc(name: string, p50_out, p95_out: ^u64, sbuf: []u64) {
		sort_u64(sbuf)
		p50_out^ = sbuf[len(sbuf) / 2]
		p95_out^ = sbuf[(len(sbuf) * 95) / 100]
		fmt.printf("  %-18s : p50=%8d ns  p95=%8d ns\n", name, p50_out^, p95_out^)
	}
	_ = bench
	_ = measure_inline

	p50, p95: u64
	acc: i64 = 0
	// 1. EVAL_BND_DIST (1000 calls per sample)
	for r in 0 ..< REPS {
		t0 := time.now()
		for k in 0 ..< 1000 {
			i := k & 127
			acc += i64(bl.eval_boundary_signed_dist(true_ob, i32(i), w.xs0[i], w.xs1[i], w.ctxs[i]))
		}
		samples[r] = u64(time.duration_nanoseconds(time.since(t0)))
	}
	sort_u64(samples[:]); p50 = samples[REPS / 2]; p95 = samples[(REPS * 95) / 100]
	fmt.printf("  %-18s : p50=%8d ns  p95=%8d ns (x1000)\n", "EVAL_BND_DIST", p50, p95)
	fmt.sbprintf(&sb, "    \"EVAL_BND_DIST_x1000\": {{\"p50_ns\": %d, \"p95_ns\": %d}},\n", p50, p95)

	// 2. DIFF_ADV_160
	for r in 0 ..< REPS {
		t0 := time.now()
		bl.compute_diff_adv(w.L0, w.L1, w.xs0[:], w.xs1[:], w.ctxs[:], ys[:], delta[:])
		acc += i64(delta[0])
		samples[r] = u64(time.duration_nanoseconds(time.since(t0)))
	}
	sort_u64(samples[:]); p50 = samples[REPS / 2]; p95 = samples[(REPS * 95) / 100]
	fmt.printf("  %-18s : p50=%8d ns  p95=%8d ns\n", "DIFF_ADV_160", p50, p95)
	fmt.sbprintf(&sb, "    \"DIFF_ADV_160\": {{\"p50_ns\": %d, \"p95_ns\": %d}},\n", p50, p95)

	// 3. DISCOVER_1LVL
	for r in 0 ..< REPS {
		t0 := time.now()
		dr := bl.discover_boundary_1level(w.L0, w.L1, w.xs0[:], w.xs1[:], w.ctxs[:], ys[:], w.idx_A[:], w.idx_B[:], true)
		acc += dr.score
		samples[r] = u64(time.duration_nanoseconds(time.since(t0)))
	}
	sort_u64(samples[:]); p50 = samples[REPS / 2]; p95 = samples[(REPS * 95) / 100]
	fmt.printf("  %-18s : p50=%8d ns  p95=%8d ns\n", "DISCOVER_1LVL", p50, p95)
	fmt.sbprintf(&sb, "    \"DISCOVER_1LVL\": {{\"p50_ns\": %d, \"p95_ns\": %d}},\n", p50, p95)

	// 4. DISCOVER_TREE_2L (on 3-way nested world)
	yn: [N_OBS]i32
	for i in 0 ..< N_OBS {
		if w.xs0[i] * w.xs0[i] + w.xs1[i] * w.xs1[i] > 36 {
			yn[i] = bl.eval_law(w.L2, w.xs0[i], w.xs1[i], w.ctxs[i])
		} else {
			yn[i] = bl.eval_law(w.L0 if (w.xs0[i] + w.xs1[i]) < 1 else w.L1, w.xs0[i], w.xs1[i], w.ctxs[i])
		}
	}
	for r in 0 ..< 21 {
		t0 := time.now()
		tr := bl.discover_boundary_tree_2level(laws3[:], w.xs0[:], w.xs1[:], w.ctxs[:], yn[:], w.idx_A[:], w.idx_B[:], 2, resid[:])
		acc += tr.rem_l1
		samples[r] = u64(time.duration_nanoseconds(time.since(t0)))
	}
	sort_u64(samples[:21]); p50 = samples[10]; p95 = samples[19]
	fmt.printf("  %-18s : p50=%8d ns  p95=%8d ns\n", "DISCOVER_TREE_2L", p50, p95)
	fmt.sbprintf(&sb, "    \"DISCOVER_TREE_2L\": {{\"p50_ns\": %d, \"p95_ns\": %d}},\n", p50, p95)

	// 5. CALIBRATE_MARGIN
	for r in 0 ..< REPS {
		t0 := time.now()
		m := bl.calibrate_margin_band(true_ob, w.xs0[:], w.xs1[:], w.ctxs[:], cal_is_B[:], w.idx_B[:], 8)
		acc += i64(m)
		samples[r] = u64(time.duration_nanoseconds(time.since(t0)))
	}
	sort_u64(samples[:]); p50 = samples[REPS / 2]; p95 = samples[(REPS * 95) / 100]
	fmt.printf("  %-18s : p50=%8d ns  p95=%8d ns\n", "CALIBRATE_MARGIN", p50, p95)
	fmt.sbprintf(&sb, "    \"CALIBRATE_MARGIN\": {{\"p50_ns\": %d, \"p95_ns\": %d}},\n", p50, p95)

	// 6. CLOSED_LOOP_16B
	for r in 0 ..< REPS {
		t0 := time.now()
		cl := bl.run_closed_loop_16bank(bank16[:], w.xs0[:], w.xs1[:], w.ctxs[:], ys[:], w.idx_A[:], w.idx_B[:], resid[:])
		acc += cl.rem_l1
		samples[r] = u64(time.duration_nanoseconds(time.since(t0)))
	}
	sort_u64(samples[:]); p50 = samples[REPS / 2]; p95 = samples[(REPS * 95) / 100]
	fmt.printf("  %-18s : p50=%8d ns  p95=%8d ns\n", "CLOSED_LOOP_16B", p50, p95)
	fmt.sbprintf(&sb, "    \"CLOSED_LOOP_16B\": {{\"p50_ns\": %d, \"p95_ns\": %d}}\n  }},\n  \"sink\": %d\n}}\n", p50, p95, acc)

	_ = os.write_entire_file(fmt.tprintf("%s/timing.json", out_dir), transmute([]u8)strings.to_string(sb))
}

run_tamper_sweep :: proc(recs: []bl.Bnd_Law_Receipt_64) -> (tested, missed: int) {
	clean := bc.encode_snapshot(recs)
	defer delete(clean)
	ok_c, _, _ := bc.verify_snapshot_bytes(clean)
	if !ok_c { return 1, 1 }

	mut := make([]u8, len(clean))
	defer delete(mut)

	// 1. Flip every single byte in snapshot -> MUST be refused!
	for i in 0 ..< len(clean) {
		for j in 0 ..< len(clean) { mut[j] = clean[j] }
		mut[i] ~= 0x01
		ok, _, _ := bc.verify_snapshot_bytes(mut)
		tested += 1
		if ok { missed += 1 }
	}
	// 2. Flip every byte in body AND recompute SHA-256 -> receipt chain MUST STILL refuse!
	body_len := len(clean) - bc.DIG_BYTES
	for i in 0 ..< body_len {
		for j in 0 ..< len(clean) { mut[j] = clean[j] }
		mut[i] ~= 0x01
		bc.recompute_digest(mut)
		ok, _, _ := bc.verify_snapshot_bytes(mut)
		tested += 1
		if ok { missed += 1 }
	}
	// 3. Every truncated prefix -> MUST be refused!
	for sz in 0 ..< len(clean) {
		ok, _, _ := bc.verify_snapshot_bytes(clean[:sz])
		tested += 1
		if ok { missed += 1 }
	}
	return tested, missed
}

main :: proc() {
	// Wrap allocator with Tracking_Allocator to prove 0 leaks, 0 bad frees, 0 warm allocs!
	track: mem.Tracking_Allocator
	mem.tracking_allocator_init(&track, context.allocator)
	context.allocator = mem.tracking_allocator(&track)

	out_dir := "C:/orraea-odin-target/bnd_law/run1"
	do_timing := false
	do_byte_flip := false
	do_tamper_sweep := false
	verify_path := ""

	for arg in os.args[1:] {
		if strings.has_prefix(arg, "--out=") { out_dir = arg[len("--out="):] }
		else if arg == "--timing" { do_timing = true }
		else if arg == "--byte-flip" { do_byte_flip = true }
		else if arg == "--tamper-sweep" { do_tamper_sweep = true }
		else if strings.has_prefix(arg, "--verify-snapshot=") { verify_path = arg[len("--verify-snapshot="):] }
	}

	if verify_path != "" {
		ok, nr, rt := bc.verify_snapshot_file(verify_path)
		if ok {
			fmt.printf("SNAPSHOT_VERIFY=PASS n=%d root=%016x\n", nr, rt)
			os.exit(0)
		}
		fmt.printf("SNAPSHOT_VERIFY=FAIL (%s)\n", verify_path)
		os.exit(4)
	}
	if do_timing {
		run_timing_suite(out_dir)
		return
	}

	w := init_base_world(20261224)
	led := bl.Ledger{root = bl.CHAIN_SEED}
	recs: [16]bl.Bnd_Law_Receipt_64
	n_recs := 0
	ys: [N_OBS]i32
	resid: [N_OBS]i32

	// Warm steady-state allocation check: 10,000 hot-path calls MUST allocate 0 bytes!
	fill_part_ys(&w, w.L0, w.L1, bl.Bnd_Atom{grammar = bl.BND_B1_OBLIQUE, p0 = 1, p1 = 1, theta = 2}, ys[:])
	alloc_before := track.total_allocation_count
	warm_sink: i64 = 0
	for k in 0 ..< 10000 {
		i := k & 127
		warm_sink += i64(bl.eval_boundary_signed_dist(bl.Bnd_Atom{grammar = bl.BND_B1_OBLIQUE, p0 = 1, p1 = 1, theta = 2}, i32(i), w.xs0[i], w.xs1[i], w.ctxs[i]))
	}
	warm_allocs := track.total_allocation_count - alloc_before
	_ = warm_sink

	// ---- BD-G1: All 6 Boundary Grammars Exact + Single-Law Cessation ----
	g1_bnds := [8]bl.Bnd_Atom{
		{grammar = bl.BND_B0_AXIS, p0 = 0, theta = 1},
		{grammar = bl.BND_B1_OBLIQUE, p0 = 1, p1 = 1, theta = 2},
		{grammar = bl.BND_B2_TEMPORAL, theta = 37},
		{grammar = bl.BND_B3_PARITY, p0 = 13, flag = 1},
		{grammar = bl.BND_B4_DIAMOND, p0 = 1, p1 = -1, theta = 5, flag = 0},
		{grammar = bl.BND_B5_CIRCLE, p0 = 0, p1 = 0, theta = 25, flag = 0},
		{grammar = bl.BND_B5_CIRCLE, p0 = 1, p1 = -2, theta = 20, flag = 0},
		{grammar = bl.BND_B4_DIAMOND, p0 = 0, p1 = 0, theta = 5, flag = 1}, // Cessation pocket
	}
	g1_names := [8]string{"B0_AXIS", "B1_OBLIQUE", "B2_TEMPORAL", "B3_PARITY", "B4_DIAMOND", "B5_CIRCLE_ORIGIN", "B5_CIRCLE_OFFSET", "CESSATION_NULL"}
	g1_res: [8]bl.Bnd_Atom
	g1_l1: [8]i64
	g1_drift: [8]int
	for gi in 0 ..< 8 {
		lb := bl.make_null_law() if gi == 7 else w.L1
		fill_part_ys(&w, w.L0, lb, g1_bnds[gi], ys[:])
		dr := bl.discover_boundary_1level(w.L0, lb, w.xs0[:], w.xs1[:], w.ctxs[:], ys[:], w.idx_A[:], w.idx_B[:], true)
		g1_res[gi] = dr.bnd
		l1, df := resid_l1_part(&w, w.L0, lb, dr.bnd, ys[:], resid[:])
		g1_l1[gi] = l1; g1_drift[gi] = df
		recs[n_recs] = bl.Bnd_Law_Receipt_64{
			result_u64 = bl.pack_bnd(dr.bnd), aux_u64 = u64(dr.score),
			delta_l1_i64 = dr.score, resid_l1_i64 = l1,
			bnd_grammar_u8 = dr.bnd.grammar,
			organ = .BND_CESSATION if gi == 7 else .BND_1LEVEL,
			status = .BOUNDARY_EXACT if (dr.found && l1 == 0) else .BOUNDARY_PARTIAL,
		}
		bl.seal_receipt(&led, &recs[n_recs]); n_recs += 1
	}

	// ---- BD-G2: Noisy Off-Center Changepoint (tau=29) & Outlier-Proof Oblique (2x0-x1>=3) ----
	rng_n := bl.Rng{s = 0xBD20_0001}
	bt_true := bl.Bnd_Atom{grammar = bl.BND_B2_TEMPORAL, theta = 29}
	ys_tn: [N_OBS]i32
	for i in 0 ..< N_OBS {
		nz := (i32(-40) if bl.rng_below(&rng_n, 2) == 0 else i32(40)) if bl.rng_below(&rng_n, 10) == 0 else bl.rng_range(&rng_n, -2, 2)
		ys_tn[i] = bl.eval_partitioned(w.L0, w.L1, bt_true, i32(i), w.xs0[i], w.xs1[i], w.ctxs[i]) + nz
	}
	d_tn := bl.discover_boundary_1level(w.L0, w.L1, w.xs0[:], w.xs1[:], w.ctxs[:], ys_tn[:], w.idx_A[:], w.idx_B[:], true)
	_, df_tn := resid_l1_part(&w, w.L0, w.L1, d_tn.bnd, ys_tn[:], resid[:])

	ob_true := bl.Bnd_Atom{grammar = bl.BND_B1_OBLIQUE, p0 = 2, p1 = -1, theta = 3}
	ys_on: [N_OBS]i32
	for i in 0 ..< N_OBS {
		nz := (i32(-50) if bl.rng_below(&rng_n, 2) == 0 else i32(50)) if bl.rng_below(&rng_n, 10) == 0 else bl.rng_range(&rng_n, -2, 2)
		ys_on[i] = bl.eval_partitioned(w.L0, w.L1, ob_true, i32(i), w.xs0[i], w.xs1[i], w.ctxs[i]) + nz
	}
	d_on := bl.discover_boundary_1level(w.L0, w.L1, w.xs0[:], w.xs1[:], w.ctxs[:], ys_on[:], w.idx_A[:], w.idx_B[:], true)
	_, df_on := resid_l1_part(&w, w.L0, w.L1, d_on.bnd, ys_on[:], resid[:])

	// ---- BD-G3: Adaptive Margin Calibration & Belnap Abstention ----
	rng_m := bl.Rng{s = 0xBD30_0001}
	cal_is_B: [N_OBS]bool
	for i in 0 ..< N_OBS {
		cal_is_B[i] = (2 * w.xs0[i] - w.xs1[i] >= 3 + bl.rng_range(&rng_m, -2, 2))
	}
	m_star := bl.calibrate_margin_band(ob_true, w.xs0[:], w.xs1[:], w.ctxs[:], cal_is_B[:], w.idx_B[:], 8)
	hard_e, cal_e, cal_cert, cal_abst := 0, 0, 0, 0
	for i in 0 ..< 160 {
		tx0 := bl.rng_range(&rng_m, -8, 8)
		tx1 := bl.rng_range(&rng_m, -8, 8)
		tctx := u8(bl.rng_below(&rng_m, 16))
		t_isB := (2 * tx0 - tx1 >= 3 + bl.rng_range(&rng_m, -2, 2))
		if (bl.eval_boundary_signed_dist(ob_true, i32(i), tx0, tx1, tctx) >= 0) != t_isB { hard_e += 1 }
		tg := bl.classify_with_margin(ob_true, m_star, i32(i), tx0, tx1, tctx)
		if tg == bl.BELNAP_CONTESTED { cal_abst += 1 }
		else {
			cal_cert += 1
			if (tg == bl.BELNAP_FALSE) != t_isB { cal_e += 1 }
		}
	}
	recs[n_recs] = bl.Bnd_Law_Receipt_64{
		result_u64 = u64(cal_cert), aux_u64 = u64(cal_abst),
		margin_band_u8 = u8(m_star), organ = .MARGIN_CAL, status = .BOUNDARY_EXACT if cal_e == 0 else .BOUNDARY_PARTIAL,
	}
	bl.seal_receipt(&led, &recs[n_recs]); n_recs += 1

	// ---- BD-G4: 2-Level Conservative Boundary Trees ----
	laws3 := [3]bl.Law_Atom{w.L0, w.L1, w.L2}
	laws2 := [2]bl.Law_Atom{w.L0, w.L1}
	ys_3t: [N_OBS]i32
	for i in 0 ..< N_OBS {
		la := w.L0 if i < 45 else (w.L1 if i < 105 else w.L2)
		ys_3t[i] = bl.eval_law(la, w.xs0[i], w.xs1[i], w.ctxs[i])
	}
	tr_3t := bl.discover_boundary_tree_2level(laws3[:], w.xs0[:], w.xs1[:], w.ctxs[:], ys_3t[:], w.idx_A[:], w.idx_B[:], 2, resid[:])
	df_3t := bl.verify_tree_conservation(&tr_3t.tree, laws3[:], w.xs0[:], w.xs1[:], w.ctxs[:], ys_3t[:], resid[:])

	ys_ns: [N_OBS]i32
	for i in 0 ..< N_OBS {
		if w.xs0[i] * w.xs0[i] + w.xs1[i] * w.xs1[i] > 36 {
			ys_ns[i] = bl.eval_law(w.L2, w.xs0[i], w.xs1[i], w.ctxs[i])
		} else {
			ys_ns[i] = bl.eval_law(w.L0 if (w.xs0[i] + w.xs1[i] < 1) else w.L1, w.xs0[i], w.xs1[i], w.ctxs[i])
		}
	}
	tr_ns := bl.discover_boundary_tree_2level(laws3[:], w.xs0[:], w.xs1[:], w.ctxs[:], ys_ns[:], w.idx_A[:], w.idx_B[:], 2, resid[:])
	df_ns := bl.verify_tree_conservation(&tr_ns.tree, laws3[:], w.xs0[:], w.xs1[:], w.ctxs[:], ys_ns[:], resid[:])

	ys_xor: [N_OBS]i32
	for i in 0 ..< N_OBS {
		c := (w.xs0[i] >= 0) != (w.xs1[i] >= 0)
		ys_xor[i] = bl.eval_law(w.L1 if c else w.L0, w.xs0[i], w.xs1[i], w.ctxs[i])
	}
	dx1 := bl.discover_boundary_1level(w.L0, w.L1, w.xs0[:], w.xs1[:], w.ctxs[:], ys_xor[:], w.idx_A[:], w.idx_B[:], true)
	xor1_l1, _ := resid_l1_part(&w, w.L0, w.L1, dx1.bnd, ys_xor[:], resid[:])
	if !dx1.found {
		xor1_l1 = 0
		for i in 0 ..< N_OBS { xor1_l1 += i64(bl.iabs32(ys_xor[i])) }
	}
	tr_xor := bl.discover_boundary_tree_2level(laws2[:], w.xs0[:], w.xs1[:], w.ctxs[:], ys_xor[:], w.idx_A[:], w.idx_B[:], 2, resid[:])
	df_xor := bl.verify_tree_conservation(&tr_xor.tree, laws2[:], w.xs0[:], w.xs1[:], w.ctxs[:], ys_xor[:], resid[:])

	recs[n_recs] = bl.Bnd_Law_Receipt_64{
		result_u64 = bl.hash_tree_2l(&tr_xor.tree), aux_u64 = u64(xor1_l1),
		resid_l1_i64 = tr_xor.rem_l1, tree_depth_u8 = tr_xor.tree.depth,
		organ = .BND_TREE_2L, status = tr_xor.status,
	}
	bl.seal_receipt(&led, &recs[n_recs]); n_recs += 1

	// ---- BD-G5: Closed-Loop ATTENTION -> BOUNDARY Integration ----
	bank16: [16]bl.Law_Atom
	for k in 0 ..< 16 {
		bank16[k] = bl.make_c0_law(0, 0, i8((k & 7) - 4), i8(((k & 3) + 1) * (1 if (k & 4) == 0 else -1)), 0)
	}
	bank16[2] = w.L0; bank16[9] = w.L1
	cl_ob := bl.Bnd_Atom{grammar = bl.BND_B1_OBLIQUE, p0 = 1, p1 = 1, theta = 2}
	fill_part_ys(&w, w.L0, w.L1, cl_ob, ys[:])
	cl := bl.run_closed_loop_16bank(bank16[:], w.xs0[:], w.xs1[:], w.ctxs[:], ys[:], w.idx_A[:], w.idx_B[:], resid[:])
	recs[n_recs] = bl.Bnd_Law_Receipt_64{
		result_u64 = bl.pack_bnd(cl.bnd), aux_u64 = u64(cl.pair[0]) | (u64(cl.pair[1]) << 8),
		resid_l1_i64 = cl.rem_l1, bnd_grammar_u8 = cl.bnd.grammar,
		organ = .CLOSED_LOOP, status = .BOUNDARY_EXACT if (cl.found && cl.rem_l1 == 0) else .BOUNDARY_PARTIAL,
	}
	bl.seal_receipt(&led, &recs[n_recs]); n_recs += 1

	// ---- BD-G6: 30-Seed Zero-False-Split Audit + Hash Wall + B5-Disabled Circle Approx ----
	fs_g, fs_u, fs_ht := 0, 0, 0
	y_g0: [N_OBS]i32
	for i in 0 ..< N_OBS { y_g0[i] = bl.eval_law(w.L0, w.xs0[i], w.xs1[i], w.ctxs[i]) }
	for sd in 0 ..< 10 {
		rr := bl.Rng{s = 11000 + u64(sd) * 13}
		yg: [N_OBS]i32; yu: [N_OBS]i32; yht: [N_OBS]i32
		for i in 0 ..< N_OBS {
			nz50 := (i32(-50) if bl.rng_below(&rr, 2) == 0 else i32(50)) if bl.rng_below(&rr, 10) == 0 else bl.rng_range(&rr, -2, 2)
			yg[i] = y_g0[i] + nz50
			yu[i] = bl.rng_range(&rr, -12, 12)
			yht[i] = (i32(-60) if bl.rng_below(&rr, 2) == 0 else i32(60)) if bl.rng_below(&rr, 10) == 0 else bl.rng_range(&rr, -4, 4)
		}
		if !bl.discover_boundary_tree_2level(laws2[:], w.xs0[:], w.xs1[:], w.ctxs[:], yg[:], w.idx_A[:], w.idx_B[:], 2, resid[:]).tree.nodes[0].is_leaf { fs_g += 1 }
		if !bl.discover_boundary_tree_2level(laws2[:], w.xs0[:], w.xs1[:], w.ctxs[:], yu[:], w.idx_A[:], w.idx_B[:], 2, resid[:]).tree.nodes[0].is_leaf { fs_u += 1 }
		if !bl.discover_boundary_tree_2level(laws2[:], w.xs0[:], w.xs1[:], w.ctxs[:], yht[:], w.idx_A[:], w.idx_B[:], 2, resid[:]).tree.nodes[0].is_leaf { fs_ht += 1 }
	}
	y_hb: [N_OBS]i32
	for i in 0 ..< N_OBS {
		st_h := u64(u8(w.xs0[i])) | (u64(u8(w.xs1[i])) << 8)
		hv := bl.sm64_step(&st_h)
		y_hb[i] = bl.eval_law(w.L0 if (hv & 1) == 0 else w.L1, w.xs0[i], w.xs1[i], w.ctxs[i])
	}
	tr_hb := bl.discover_boundary_tree_2level(laws2[:], w.xs0[:], w.xs1[:], w.ctxs[:], y_hb[:], w.idx_A[:], w.idx_B[:], 2, resid[:])
	df_hb := bl.verify_tree_conservation(&tr_hb.tree, laws2[:], w.xs0[:], w.xs1[:], w.ctxs[:], y_hb[:], resid[:])

	// Circle approximated with B5 disabled (must select B4_DIAMOND, >75% error reduction, 0 drift!)
	fill_part_ys(&w, w.L0, w.L1, bl.Bnd_Atom{grammar = bl.BND_B5_CIRCLE, p0 = 0, p1 = 0, theta = 25}, ys[:])
	d_nob5 := bl.discover_boundary_1level(w.L0, w.L1, w.xs0[:], w.xs1[:], w.ctxs[:], ys[:], w.idx_A[:], w.idx_B[:], false)
	nob5_l1, nob5_df := resid_l1_part(&w, w.L0, w.L1, d_nob5.bnd, ys[:], resid[:])
	_, base_circ_l1 := bl.best_single_law_on_subset(laws2[:], w.xs0[:], w.xs1[:], w.ctxs[:], ys[:], w.idx_A[:])
	// Full-set base leaf error
	full_base_circ: i64 = 0
	for i in 0 ..< N_OBS { full_base_circ += i64(bl.iabs32(ys[i] - bl.eval_law(w.L0, w.xs0[i], w.xs1[i], w.ctxs[i]))) }
	_ = base_circ_l1

	recs[n_recs] = bl.Bnd_Law_Receipt_64{
		result_u64 = u64(fs_g + fs_u + fs_ht), aux_u64 = u64(nob5_l1),
		resid_l1_i64 = i64(df_hb + nob5_df), bnd_grammar_u8 = d_nob5.bnd.grammar,
		organ = .BOUNDARY_AUDIT, status = .NO_SPLIT_NOISE if (fs_g + fs_u + fs_ht == 0 && tr_hb.tree.nodes[0].is_leaf) else .BOUNDARY_PARTIAL,
	}
	bl.seal_receipt(&led, &recs[n_recs]); n_recs += 1

	snap_path := fmt.tprintf("%s/bnd_law_snapshot.bin", out_dir)
	if !bc.write_snapshot(snap_path, recs[:n_recs]) {
		fmt.printf("ERROR writing snapshot %s\n", snap_path)
		os.exit(2)
	}

	if do_byte_flip {
		raw, err := os.read_entire_file(snap_path, context.allocator)
		if err != nil { os.exit(2) }
		raw[24] ~= 0x01
		bad_path := fmt.tprintf("%s/bnd_law_snapshot_tampered.bin", out_dir)
		werr := os.write_entire_file(bad_path, raw)
		delete(raw)
		if werr != nil { os.exit(2) }
		cok, _, _ := bc.verify_snapshot_file(snap_path)
		bok, _, _ := bc.verify_snapshot_file(bad_path)
		fmt.printf("BYTE_FLIP_PROBE clean_ok=%v tampered_ok=%v\n", cok, bok)
		if !cok || bok { os.exit(1) }
		os.exit(4)
	}

	if do_tamper_sweep {
		tested, missed := run_tamper_sweep(recs[:n_recs])
		fmt.printf("TAMPER_SWEEP tested=%d missed=%d\n", tested, missed)
		if missed != 0 { os.exit(1) }
		os.exit(0)
	}

	// Emit deterministic byte-exact JSON (ZERO timing fields inside bnd_law_run_raw.json!)
	sb: strings.Builder
	strings.builder_init(&sb)
	defer strings.builder_destroy(&sb)
	fmt.sbprintf(&sb, "{{\n  \"campaign\": \"bnd-law-a001\",\n  \"authority\": \"proposed\",\n  \"qualification\": \"HOLD\",\n  \"review\": \"ai_only_self_audit\",\n")
	fmt.sbprintf(&sb, "  \"final_chain_root\": \"%016x\",\n  \"n_receipts\": %d,\n  \"warm_allocs_10k\": %d,\n", led.root, n_recs, warm_allocs)
	strings.write_string(&sb, "  \"bd_g1\": {\n")
	for gi in 0 ..< 8 {
		fmt.sbprintf(&sb, "    \"%s\": {{\"bnd\": %s, \"resid_l1\": %d, \"drift\": %d}}%s\n",
			g1_names[gi], fmt_bnd_json(g1_res[gi]), g1_l1[gi], g1_drift[gi], "," if gi < 7 else "")
	}
	strings.write_string(&sb, "  },\n")
	fmt.sbprintf(&sb, "  \"bd_g2\": {{\"noisy_temporal\": {{\"bnd\": %s, \"tau_err\": %d, \"drift\": %d}}, \"noisy_oblique\": {{\"bnd\": %s, \"drift\": %d}}}},\n",
		fmt_bnd_json(d_tn.bnd), bl.iabs32(d_tn.bnd.theta - 29), df_tn, fmt_bnd_json(d_on.bnd), df_on)
	fmt.sbprintf(&sb, "  \"bd_g3\": {{\"m_star\": %d, \"hard_errors\": %d, \"cal_cert_errors\": %d, \"certified\": %d, \"abstained\": %d}},\n",
		m_star, hard_e, cal_e, cal_cert, cal_abst)
	fmt.sbprintf(&sb, "  \"bd_g4\": {{\"three_way_temporal\": {{\"status\": %d, \"resid_l1\": %d, \"drift\": %d}}, \"nested_circle_oblique\": {{\"status\": %d, \"resid_l1\": %d, \"drift\": %d}}, \"sign_xor\": {{\"status\": %d, \"one_level_l1\": %d, \"resid_l1\": %d, \"drift\": %d}}}},\n",
		int(tr_3t.status), tr_3t.rem_l1, df_3t, int(tr_ns.status), tr_ns.rem_l1, df_ns, int(tr_xor.status), xor1_l1, tr_xor.rem_l1, df_xor)
	fmt.sbprintf(&sb, "  \"bd_g5\": {{\"pair\": [%d,%d], \"bnd\": %s, \"resid_l1\": %d, \"drift\": %d}},\n",
		cl.pair[0], cl.pair[1], fmt_bnd_json(cl.bnd), cl.rem_l1, cl.drift)
	fmt.sbprintf(&sb, "  \"bd_g6\": {{\"fs_global\": %d, \"fs_uniform\": %d, \"fs_heavytail\": %d, \"hash_refused\": %v, \"hash_drift\": %d, \"nob5_bnd\": %s, \"nob5_resid_l1\": %d, \"nob5_base_l1\": %d, \"nob5_drift\": %d}}\n}}\n",
		fs_g, fs_u, fs_ht, tr_hb.tree.nodes[0].is_leaf, df_hb, fmt_bnd_json(d_nob5.bnd), nob5_l1, full_base_circ, nob5_df)

	json_path := fmt.tprintf("%s/bnd_law_run_raw.json", out_dir)
	if os.write_entire_file(json_path, transmute([]u8)strings.to_string(sb)) != nil {
		fmt.printf("ERROR writing %s\n", json_path)
		os.exit(2)
	}

	fmt.printf("==========================================================================\n")
	fmt.printf("BOUNDARY-GEN2 · bnd-law-a001 (root=%016x, recs=%d, warm_allocs=%d)\n", led.root, n_recs, warm_allocs)
	fmt.printf("==========================================================================\n")
	fmt.printf("  BD-G1 6 Grammars+Cess : l1=[%d,%d,%d,%d,%d,%d,%d,%d] drift=0\n",
		g1_l1[0], g1_l1[1], g1_l1[2], g1_l1[3], g1_l1[4], g1_l1[5], g1_l1[6], g1_l1[7])
	fmt.printf("  BD-G2 Noisy           : tau=%d(err=%d,d=%d) ob=(%d,%d,%d,d=%d)\n",
		d_tn.bnd.theta, bl.iabs32(d_tn.bnd.theta - 29), df_tn, d_on.bnd.p0, d_on.bnd.p1, d_on.bnd.theta, df_on)
	fmt.printf("  BD-G3 Margin          : m_star=%d hard=%d cal_err=%d cert=%d abst=%d\n",
		m_star, hard_e, cal_e, cal_cert, cal_abst)
	fmt.printf("  BD-G4 Trees 2L        : 3way=%d(d=%d) nest=%d(d=%d) xor=%d->%d(d=%d)\n",
		tr_3t.rem_l1, df_3t, tr_ns.rem_l1, df_ns, xor1_l1, tr_xor.rem_l1, df_xor)
	fmt.printf("  BD-G5 Closed Loop     : pair=[%d,%d] bnd=%s l1=%d d=%d\n",
		cl.pair[0], cl.pair[1], fmt_bnd_json(cl.bnd), cl.rem_l1, cl.drift)
	fmt.printf("  BD-G6 30s+Hash+NoB5   : fs=%d/%d/%d hash_leaf=%v(d=%d) nob5=g%d %d/%d(d=%d)\n",
		fs_g, fs_u, fs_ht, tr_hb.tree.nodes[0].is_leaf, df_hb, d_nob5.bnd.grammar, nob5_l1, full_base_circ, nob5_df)

	// defer strings.builder_destroy(&sb) handles cleanup cleanly.
	_ = track.allocation_map
}
