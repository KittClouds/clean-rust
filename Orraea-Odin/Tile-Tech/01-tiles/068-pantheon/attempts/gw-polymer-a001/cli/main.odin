package main

import "core:fmt"
import "core:os"
import "core:slice"
import "core:strings"
import "core:time"
import gwp "../src"
import gw "../../../../glasswing-tempest-a002/src"

DEFAULT_OUT_DIR :: "C:\\orraea-odin-target\\pantheon\\runs\\gw-polymer-a001"

append_rec :: proc(buf: ^[dynamic]u8, th: ^gwp.Gw_Poly_Thread, rec: ^gwp.Gw_Poly_Receipt_64) {
	gwp.gwp_receipt_seal(th, rec)
	bytes := transmute([64]u8)rec^
	append(buf, ..bytes[:])
}

percentile_ns :: proc(samples: []i64, pct: int) -> i64 {
	if len(samples) == 0 { return 0 }
	idx := (len(samples) * pct) / 100
	if idx >= len(samples) { idx = len(samples) - 1 }
	return samples[idx]
}

main :: proc() {
	args := os.args[1:]
	if len(args) >= 2 && args[0] == "--verify-snapshot" {
		ok, root, count := gwp.gwp_verify_chain_file(args[1])
		if !ok {
			fmt.eprintf("SNAPSHOT_VERIFY_FAIL path=%s count=%d root=0x%016x\n", args[1], count, root)
			os.exit(4)
		}
		fmt.printf("SNAPSHOT_VERIFY_OK path=%s count=%d root=0x%016x\n", args[1], count, root)
		os.exit(0)
	}

	out_dir := DEFAULT_OUT_DIR
	for i := 0; i + 1 < len(args); i += 1 {
		if args[i] == "--out-dir" { out_dir = args[i + 1] }
	}
	_ = os.make_directory(out_dir)

	th: gwp.Gw_Poly_Thread
	recs: [dynamic]u8
	defer delete(recs)

	// =========================================================================
	// GWP-G1 · Series Cascades (32 seeds/row, 2,048 clean test ticks each)
	// =========================================================================
	Series_Row :: struct {
		name:     string,
		allot:    gwp.Gw_Allotrope,
		n_stages: int,
		strict78: bool,
		is_oov9:  bool,
		noise_pm: u32,
	}
	s_rows := [?]Series_Row{
		{"OOV7_0pct_SINGLE_GW",       .SINGLE_GW,       1, false, false, 0},
		{"OOV7_0pct_SERIES_2_SAFE",   .SERIES_2_SAFE,   2, false, false, 0},
		{"OOV7_5pct_SERIES_2_SAFE",   .SERIES_2_SAFE,   2, false, false, 50},
		{"OOV7_5pct_SERIES_2_STRICT", .SERIES_2_STRICT, 2, true,  false, 50},
		{"OOV7_10pct_SERIES_2_SAFE",  .SERIES_2_SAFE,   2, false, false, 100},
		{"OOV7_10pct_SERIES_2_STRICT",.SERIES_2_STRICT, 2, true,  false, 100},
		{"OOV9_0pct_SINGLE_GW",       .SINGLE_GW,       1, false, true,  0},
		{"OOV9_0pct_SERIES_2_SAFE",   .SERIES_2_SAFE,   2, false, true,  0},
		{"OOV9_0pct_SERIES_3_SAFE",   .SERIES_3_SAFE,   3, false, true,  0},
	}

	s_acc_mean: [len(s_rows)]u64
	s_esc_mean: [len(s_rows)]u64
	for row, ri in s_rows {
		acc_sum: u64 = 0
		esc_sum: u64 = 0
		for sd in 0 ..< 32 {
			seed := u64(0x6100_0000) + u64(ri) * 0x10000 + u64(sd) * 0x9e37_79b9
			acc_pm, esc_pm, work, aux := gwp.gwp_run_series_trial(row.n_stages, row.strict78, row.is_oov9, row.noise_pm, seed, 2048)
			acc_sum += u64(acc_pm)
			esc_sum += u64(esc_pm)
			flags: u16 = 0
			if row.noise_pm > 0 { flags |= gwp.GWP_FLAG_NOISE_STRESS }
			status: gwp.Gw_Poly_Status = .OK_CONVERGED
			if acc_pm == 1000 { status = .OK_EXACT }
			if row.strict78 && row.noise_pm >= 100 && esc_pm >= 700 { status = .DEGRADED_NOISE_ESC }
			rec := gwp.Gw_Poly_Receipt_64{
				state_digest       = gwp.gwp_absorb(seed, u64(acc_pm)),
				allotrope          = row.allot,
				status             = status,
				flags              = flags,
				n_tiles            = u16(row.n_stages),
				input_bits         = 9 if row.is_oov9 else 7,
				acc_permille       = acc_pm,
				escalated_permille = esc_pm,
				pair_cov_num       = 1,
				pair_cov_den       = 1,
				work_evals         = work,
				aux_digest         = aux,
			}
			append_rec(&recs, &th, &rec)
		}
		s_acc_mean[ri] = acc_sum / 32
		s_esc_mean[ri] = esc_sum / 32
	}

	// =========================================================================
	// GWP-G2 · Projective Fano/Steiner Lattices (32 held-out trials each)
	// =========================================================================
	c_oct, t_oct := gwp.gwp_cov_octant_2x2x2()
	c_ax,  t_ax  := gwp.gwp_cov_axis_slice_4x4x4()
	c_st,  t_st  := gwp.gwp_cov_steiner11()
	c_py,  t_py  := gwp.gwp_cov_pyramid3()
	c_fn,  t_fn  := gwp.gwp_cov_fano7()

	rng_g2 := gwp.Gw_Rng{0x6200_2026_1223}
	pick_distinct :: proc(r: ^gwp.Gw_Rng, limit: u32, out: ^[4]u8) {
		n := 0
		for n < 4 {
			c := u8(gwp.gwp_rng_below(r, limit))
			dup := false
			for j in 0 ..< n { if out[j] == c { dup = true } }
			if !dup { out[n] = c; n += 1 }
		}
	}

	pyr_x2_exact, f1w_x2_exact, f2w_x2_exact: int
	pyr_x2_acc,   f1w_x2_acc,   f2w_x2_acc: u64
	pyr_d4_exact, f1w_d4_exact, f2w_d4_exact: int
	pyr_d4_acc,   f1w_d4_acc,   f2w_d4_acc: u64
	st_x2_exact: int
	st_x2_acc: u64

	for sd in 0 ..< 32 {
		bt: [4]u8
		pick_distinct(&rng_g2, 56, &bt)
		seed := u64(0x6210_0000) + u64(sd) * 0x1010_0101

		// 56-bit 2-XOR
		ex, acc, cn, cd, wk, aux := gwp.gwp_run_lattice56_trial(false, 1, false, bt, seed)
		if ex { pyr_x2_exact += 1 }; pyr_x2_acc += u64(acc)
		r_p := gwp.Gw_Poly_Receipt_64{
			state_digest = gwp.gwp_absorb(seed, u64(acc)), allotrope = .PYRAMID_3_APEX,
			status = .OK_EXACT if ex else .WALL_NO_SIGNAL, n_tiles = 4, input_bits = 56,
			acc_permille = acc, pair_cov_num = cn, pair_cov_den = cd, work_evals = wk, aux_digest = aux,
		}
		append_rec(&recs, &th, &r_p)

		ex, acc, cn, cd, wk, aux = gwp.gwp_run_lattice56_trial(true, 1, false, bt, seed)
		if ex { f1w_x2_exact += 1 }; f1w_x2_acc += u64(acc)
		r_f1 := gwp.Gw_Poly_Receipt_64{
			state_digest = gwp.gwp_absorb(seed, u64(acc)), allotrope = .FANO_7_1W_APEX,
			status = .OK_EXACT if ex else .OK_CONVERGED, flags = gwp.GWP_FLAG_PAIR_COMPLETE,
			n_tiles = 8, input_bits = 56, acc_permille = acc, pair_cov_num = cn, pair_cov_den = cd, work_evals = wk, aux_digest = aux,
		}
		append_rec(&recs, &th, &r_f1)

		ex, acc, cn, cd, wk, aux = gwp.gwp_run_lattice56_trial(true, 2, false, bt, seed)
		if ex { f2w_x2_exact += 1 }; f2w_x2_acc += u64(acc)
		r_f2 := gwp.Gw_Poly_Receipt_64{
			state_digest = gwp.gwp_absorb(seed, u64(acc)), allotrope = .FANO_7_2W_APEX,
			status = .OK_EXACT if ex else .OK_CONVERGED, flags = gwp.GWP_FLAG_PAIR_COMPLETE,
			n_tiles = 8, input_bits = 56, acc_permille = acc, pair_cov_num = cn, pair_cov_den = cd, work_evals = wk, aux_digest = aux,
		}
		append_rec(&recs, &th, &r_f2)

		// 56-bit degree-4 AND(a^b, c^d)
		bt4: [4]u8
		pick_distinct(&rng_g2, 56, &bt4)
		seed4 := u64(0x6220_0000) + u64(sd) * 0x1010_0101

		ex, acc, cn, cd, wk, aux = gwp.gwp_run_lattice56_trial(false, 1, true, bt4, seed4)
		if ex { pyr_d4_exact += 1 }; pyr_d4_acc += u64(acc)
		r_p4 := gwp.Gw_Poly_Receipt_64{
			state_digest = gwp.gwp_absorb(seed4, u64(acc)), allotrope = .PYRAMID_3_APEX,
			status = .OK_EXACT if ex else .WALL_NO_SIGNAL, n_tiles = 4, input_bits = 56,
			acc_permille = acc, pair_cov_num = cn, pair_cov_den = cd, work_evals = wk, aux_digest = aux,
		}
		append_rec(&recs, &th, &r_p4)

		ex, acc, cn, cd, wk, aux = gwp.gwp_run_lattice56_trial(true, 1, true, bt4, seed4)
		if ex { f1w_d4_exact += 1 }; f1w_d4_acc += u64(acc)
		r_f14 := gwp.Gw_Poly_Receipt_64{
			state_digest = gwp.gwp_absorb(seed4, u64(acc)), allotrope = .FANO_7_1W_APEX,
			status = .OK_EXACT if ex else .WALL_NO_SIGNAL, flags = gwp.GWP_FLAG_PAIR_COMPLETE,
			n_tiles = 8, input_bits = 56, acc_permille = acc, pair_cov_num = cn, pair_cov_den = cd, work_evals = wk, aux_digest = aux,
		}
		append_rec(&recs, &th, &r_f14)

		ex, acc, cn, cd, wk, aux = gwp.gwp_run_lattice56_trial(true, 2, true, bt4, seed4)
		if ex { f2w_d4_exact += 1 }; f2w_d4_acc += u64(acc)
		r_f24 := gwp.Gw_Poly_Receipt_64{
			state_digest = gwp.gwp_absorb(seed4, u64(acc)), allotrope = .FANO_7_2W_APEX,
			status = .OK_EXACT if ex else .OK_CONVERGED, flags = gwp.GWP_FLAG_PAIR_COMPLETE | gwp.GWP_FLAG_DEGREE_DOUBLE,
			n_tiles = 8, input_bits = 56, acc_permille = acc, pair_cov_num = cn, pair_cov_den = cd, work_evals = wk, aux_digest = aux,
		}
		append_rec(&recs, &th, &r_f24)

		// 64-bit Steiner-11 cross-world 2-XOR
		bt64: [4]u8
		pick_distinct(&rng_g2, 64, &bt64)
		seed64 := u64(0x6230_0000) + u64(sd) * 0x1010_0101
		exs, accs, wks := gwp.gwp_run_steiner11_xor2(bt64[0], bt64[1], seed64)
		if exs { st_x2_exact += 1 }; st_x2_acc += u64(accs)
		r_st := gwp.Gw_Poly_Receipt_64{
			state_digest = gwp.gwp_absorb(seed64, u64(accs)), allotrope = .STEINER_11_64B,
			status = .OK_EXACT if exs else .OK_CONVERGED, flags = gwp.GWP_FLAG_PAIR_COMPLETE,
			n_tiles = 11, input_bits = 64, acc_permille = accs, pair_cov_num = c_st, pair_cov_den = t_st, work_evals = wks,
		}
		append_rec(&recs, &th, &r_st)
	}

	// =========================================================================
	// GWP-G3 · Degree-Doubling Stack (16 trials each: blind vs coupled-bank)
	// =========================================================================
	blind_x4_acc: u64 = 0
	coupled_x4_exact: int = 0
	coupled_x4_acc: u64 = 0
	rng_g3 := gwp.Gw_Rng{0x6300_2026_1223}
	for sd in 0 ..< 16 {
		bt: [4]u8
		pick_distinct(&rng_g3, 22, &bt)
		seed := u64(0x6310_0000) + u64(sd) * 0x9e37_79b9

		ab, mm1, mc2, wkb := gwp.gwp_run_stack_blind_xor4(bt[0], bt[1], bt[2], bt[3], seed)
		blind_x4_acc += u64(ab)
		rb := gwp.Gw_Poly_Receipt_64{
			state_digest = gwp.gwp_absorb(seed, u64(ab)), allotrope = .STACK_BLIND_XOR4,
			status = .WALL_NO_SIGNAL, n_tiles = 2, input_bits = 24,
			acc_permille = ab, pair_cov_num = 1, pair_cov_den = 1, work_evals = wkb,
			aux_digest = u64(u32(mm1)) | (u64(u32(mc2)) << 32),
		}
		append_rec(&recs, &th, &rb)

		exc, ac, p0, p1, wkc := gwp.gwp_run_stack_coupled_xor4(bt[0], bt[1], bt[2], bt[3], seed)
		if exc { coupled_x4_exact += 1 }; coupled_x4_acc += u64(ac)
		rc := gwp.Gw_Poly_Receipt_64{
			state_digest = gwp.gwp_absorb(seed, u64(ac)), allotrope = .STACK_COUPLED_XOR4,
			status = .OK_EXACT if exc else .OK_CONVERGED,
			flags = gwp.GWP_FLAG_AUX_SUPERVISED | gwp.GWP_FLAG_DEGREE_DOUBLE,
			n_tiles = 3, input_bits = 24, acc_permille = ac, pair_cov_num = 1, pair_cov_den = 1, work_evals = wkc,
			aux_digest = u64(p0) | (u64(p1) << 8),
		}
		append_rec(&recs, &th, &rc)
	}

	// =========================================================================
	// GWP-G4 · Temporal Delay-Series & Recurrent Delta-Rings (16 trials each)
	// =========================================================================
	delay_exact, raw1_acc, raw2_acc, d1_exact, d2_exact: u64
	delay_acc, delay_stateless, d1_acc, d2_acc, pert1_acc, pert2_acc: u64
	for sd in 0 ..< 16 {
		seed := u64(0x6400_0000) + u64(sd) * 0x9e37_79b9
		ba := u8(sd & 7)
		bb := u8((sd * 3 + 1) & 7)

		exd, ad, as_, wkd := gwp.gwp_run_ring_delay_24b(ba, bb, seed)
		if exd { delay_exact += 1 }
		delay_acc += u64(ad)
		delay_stateless += u64(as_)
		rd := gwp.Gw_Poly_Receipt_64{
			state_digest = gwp.gwp_absorb(seed, u64(ad)), allotrope = .RING_DELAY_24B,
			status = .OK_EXACT if exd else .OK_CONVERGED, n_tiles = 1, input_bits = 24,
			acc_permille = ad, pair_cov_num = 1, pair_cov_den = 1, work_evals = wkd,
			aux_digest = u64(as_),
		}
		append_rec(&recs, &th, &rd)

		ar1, wkr1 := gwp.gwp_run_ring_raw_fb(false, seed)
		raw1_acc += u64(ar1)
		rr1 := gwp.Gw_Poly_Receipt_64{
			state_digest = gwp.gwp_absorb(seed, u64(ar1)), allotrope = .RING_RAW_FB,
			status = .WALL_NO_SIGNAL, n_tiles = 1, input_bits = 9,
			acc_permille = ar1, work_evals = wkr1,
		}
		append_rec(&recs, &th, &rr1)

		ar2, wkr2 := gwp.gwp_run_ring_raw_fb(true, seed)
		raw2_acc += u64(ar2)
		rr2 := gwp.Gw_Poly_Receipt_64{
			state_digest = gwp.gwp_absorb(seed, u64(ar2)), allotrope = .RING_RAW_FB,
			status = .WALL_NO_SIGNAL, n_tiles = 1, input_bits = 9,
			acc_permille = ar2, work_evals = wkr2, aux_digest = 2,
		}
		append_rec(&recs, &th, &rr2)

		ex1, ad1, _, wk1 := gwp.gwp_run_ring_delta_fb(false, -1, seed)
		if ex1 { d1_exact += 1 }; d1_acc += u64(ad1)
		rd1 := gwp.Gw_Poly_Receipt_64{
			state_digest = gwp.gwp_absorb(seed, u64(ad1)), allotrope = .RING_DELTA_FB,
			status = .OK_EXACT if ex1 else .OK_CONVERGED, n_tiles = 1, input_bits = 8,
			acc_permille = ad1, work_evals = wk1, aux_digest = 1,
		}
		append_rec(&recs, &th, &rd1)

		ex2, ad2, _, wk2 := gwp.gwp_run_ring_delta_fb(true, -1, seed)
		if ex2 { d2_exact += 1 }; d2_acc += u64(ad2)
		rd2 := gwp.Gw_Poly_Receipt_64{
			state_digest = gwp.gwp_absorb(seed, u64(ad2)), allotrope = .RING_DELTA_FB,
			status = .OK_EXACT if ex2 else .OK_CONVERGED, n_tiles = 1, input_bits = 8,
			acc_permille = ad2, work_evals = wk2, aux_digest = 2,
		}
		append_rec(&recs, &th, &rd2)

		// 1-bit latch perturbation at tick 1024 (no external resync -> permanent parity inversion)
		_, ap1, _, wkp1 := gwp.gwp_run_ring_delta_fb(false, 1024, seed)
		pert1_acc += u64(ap1)
		rp1 := gwp.Gw_Poly_Receipt_64{
			state_digest = gwp.gwp_absorb(seed, u64(ap1)), allotrope = .RING_DELTA_FB,
			status = .OK_CONVERGED, flags = gwp.GWP_FLAG_FSM_PERTURBED, n_tiles = 1, input_bits = 8,
			acc_permille = ap1, work_evals = wkp1, aux_digest = 1024,
		}
		append_rec(&recs, &th, &rp1)

		_, ap2, _, wkp2 := gwp.gwp_run_ring_delta_fb(true, 1024, seed)
		pert2_acc += u64(ap2)
		rp2 := gwp.Gw_Poly_Receipt_64{
			state_digest = gwp.gwp_absorb(seed, u64(ap2)), allotrope = .RING_DELTA_FB,
			status = .OK_CONVERGED, flags = gwp.GWP_FLAG_FSM_PERTURBED, n_tiles = 1, input_bits = 8,
			acc_permille = ap2, work_evals = wkp2, aux_digest = 2048,
		}
		append_rec(&recs, &th, &rp2)
	}

	// =========================================================================
	// GWP-G6 · Native p50/p95 timings (outside receipt chain!)
	// =========================================================================
	TIMING_N :: 512
	t_series: [TIMING_N]i64
	t_fano: [TIMING_N]i64
	cs_b: gwp.Gw_Series_Cascade
	gwp.gwp_series_reset(&cs_b, 2, false)
	vars_b := [6]u8{0, 1, 2, 3, 4, 5}
	gw.gw_lut6_init_support(&cs_b.stages[0].lut, vars_b[:], 6)
	gw.gw_lut6_init_support(&cs_b.stages[1].lut, vars_b[:], 6)
	gwp.gwp_stage_observe(&cs_b.stages[0], 0x15, 1)
	gwp.gwp_stage_observe(&cs_b.stages[1], 0x15, -1)

	for i in 0 ..< TIMING_N {
		sw := time.tick_now()
		for j in 0 ..< 1000 { _, _ = gwp.gwp_series_predict(&cs_b, u32(i + j)) }
		t_series[i] = time.duration_nanoseconds(time.tick_since(sw)) / 1000
	}
	slice.sort(t_series[:])

	lat_b: gwp.Gw_Fano_Lattice
	lat_b.n_leaves = 7; lat_b.wires_per_lf = 2
	f_blks := gwp.FANO_7_BLOCKS
	gw.gw_lut6_init_support(&lat_b.apex_lut, vars_b[:], 6)
	for i in 0 ..< TIMING_N {
		sw := time.tick_now()
		for j in 0 ..< 100 {
			bus := gwp.gwp_leaf_wire_bus(&lat_b, u64(i * 100 + j), f_blks[:])
			_ = gw.gw_lut6_eval_pm1(&lat_b.apex_lut, bus)
		}
		t_fano[i] = time.duration_nanoseconds(time.tick_since(sw)) / 100
	}
	slice.sort(t_fano[:])

	// Write binary receipt chain
	bin_path := strings.concatenate({out_dir, "\\gwp_receipts.bin"}, context.temp_allocator)
	_ = os.write_entire_file(bin_path, recs[:])

	// Write JSON summary
	b := strings.builder_make(context.temp_allocator)
	fmt.sbprintf(&b, "{{\n")
	fmt.sbprintf(&b, "  \"attempt\": \"gw-polymer-a001\",\n")
	fmt.sbprintf(&b, "  \"receipt_count\": %d,\n", th.tick)
	fmt.sbprintf(&b, "  \"chain_root\": \"0x%016x\",\n", th.root)
	fmt.sbprintf(&b, "  \"receipts_bin_bytes\": %d,\n", len(recs))
	fmt.sbprintf(&b, "  \"structs\": {{\n")
	fmt.sbprintf(&b, "    \"Gw_Poly_Receipt_64\": %d,\n", size_of(gwp.Gw_Poly_Receipt_64))
	fmt.sbprintf(&b, "    \"GW_BoolTensor12\": %d,\n", size_of(gw.GW_BoolTensor12))
	fmt.sbprintf(&b, "    \"GW_SupportLut6\": %d,\n", size_of(gw.GW_SupportLut6))
	fmt.sbprintf(&b, "    \"Gw_Series_Stage\": %d,\n", size_of(gwp.Gw_Series_Stage))
	fmt.sbprintf(&b, "    \"Gw_Series_Cascade\": %d,\n", size_of(gwp.Gw_Series_Cascade))
	fmt.sbprintf(&b, "    \"Gw_Fano_Lattice\": %d\n", size_of(gwp.Gw_Fano_Lattice))
	fmt.sbprintf(&b, "  }},\n")
	fmt.sbprintf(&b, "  \"g1_series\": {{\n")
	for row, ri in s_rows {
		comma := "," if ri + 1 < len(s_rows) else ""
		fmt.sbprintf(&b, "    \"%s\": {{\"acc_permille\": %d, \"esc_permille\": %d}}%s\n", row.name, s_acc_mean[ri], s_esc_mean[ri], comma)
	}
	fmt.sbprintf(&b, "  }},\n")
	fmt.sbprintf(&b, "  \"g2_coverage\": {{\n")
	fmt.sbprintf(&b, "    \"octant_2x2x2\": [%d, %d],\n", c_oct, t_oct)
	fmt.sbprintf(&b, "    \"axis_slice_4x4x4\": [%d, %d],\n", c_ax, t_ax)
	fmt.sbprintf(&b, "    \"steiner_11\": [%d, %d],\n", c_st, t_st)
	fmt.sbprintf(&b, "    \"pyramid_3\": [%d, %d],\n", c_py, t_py)
	fmt.sbprintf(&b, "    \"fano_7\": [%d, %d]\n", c_fn, t_fn)
	fmt.sbprintf(&b, "  }},\n")
	fmt.sbprintf(&b, "  \"g2_lattice\": {{\n")
	fmt.sbprintf(&b, "    \"pyramid3_xor2_exact\": %d, \"pyramid3_xor2_acc_pm\": %d,\n", pyr_x2_exact, pyr_x2_acc / 32)
	fmt.sbprintf(&b, "    \"fano7_1w_xor2_exact\": %d, \"fano7_1w_xor2_acc_pm\": %d,\n", f1w_x2_exact, f1w_x2_acc / 32)
	fmt.sbprintf(&b, "    \"fano7_2w_xor2_exact\": %d, \"fano7_2w_xor2_acc_pm\": %d,\n", f2w_x2_exact, f2w_x2_acc / 32)
	fmt.sbprintf(&b, "    \"pyramid3_deg4_exact\": %d, \"pyramid3_deg4_acc_pm\": %d,\n", pyr_d4_exact, pyr_d4_acc / 32)
	fmt.sbprintf(&b, "    \"fano7_1w_deg4_exact\": %d, \"fano7_1w_deg4_acc_pm\": %d,\n", f1w_d4_exact, f1w_d4_acc / 32)
	fmt.sbprintf(&b, "    \"fano7_2w_deg4_exact\": %d, \"fano7_2w_deg4_acc_pm\": %d,\n", f2w_d4_exact, f2w_d4_acc / 32)
	fmt.sbprintf(&b, "    \"steiner11_64b_xor2_exact\": %d, \"steiner11_64b_xor2_acc_pm\": %d\n", st_x2_exact, st_x2_acc / 32)
	fmt.sbprintf(&b, "  }},\n")
	fmt.sbprintf(&b, "  \"g3_stack\": {{\n")
	fmt.sbprintf(&b, "    \"blind_xor4_acc_pm\": %d,\n", blind_x4_acc / 16)
	fmt.sbprintf(&b, "    \"coupled_xor4_exact\": %d, \"coupled_xor4_acc_pm\": %d\n", coupled_x4_exact, coupled_x4_acc / 16)
	fmt.sbprintf(&b, "  }},\n")
	fmt.sbprintf(&b, "  \"g4_rings\": {{\n")
	fmt.sbprintf(&b, "    \"delay_24b_exact\": %d, \"delay_24b_acc_pm\": %d, \"delay_stateless_acc_pm\": %d,\n", delay_exact, delay_acc / 16, delay_stateless / 16)
	fmt.sbprintf(&b, "    \"raw_fb_fsm1_acc_pm\": %d, \"raw_fb_fsm2_acc_pm\": %d,\n", raw1_acc / 16, raw2_acc / 16)
	fmt.sbprintf(&b, "    \"delta_fb_fsm1_exact\": %d, \"delta_fb_fsm1_acc_pm\": %d,\n", d1_exact, d1_acc / 16)
	fmt.sbprintf(&b, "    \"delta_fb_fsm2_exact\": %d, \"delta_fb_fsm2_acc_pm\": %d,\n", d2_exact, d2_acc / 16)
	fmt.sbprintf(&b, "    \"delta_fb_fsm1_perturbed_acc_pm\": %d, \"delta_fb_fsm2_perturbed_acc_pm\": %d\n", pert1_acc / 16, pert2_acc / 16)
	fmt.sbprintf(&b, "  }},\n")
	fmt.sbprintf(&b, "  \"timings_ns\": {{\n")
	fmt.sbprintf(&b, "    \"series_2_predict_p50_ns\": %d, \"series_2_predict_p95_ns\": %d,\n", percentile_ns(t_series[:], 50), percentile_ns(t_series[:], 95))
	fmt.sbprintf(&b, "    \"fano_7_2w_eval_p50_ns\": %d, \"fano_7_2w_eval_p95_ns\": %d\n", percentile_ns(t_fano[:], 50), percentile_ns(t_fano[:], 95))
	fmt.sbprintf(&b, "  }}\n")
	fmt.sbprintf(&b, "}}\n")

	sum_path := strings.concatenate({out_dir, "\\GWP-SUMMARY.json"}, context.temp_allocator)
	_ = os.write_entire_file(sum_path, transmute([]u8)strings.to_string(b))

	fmt.printf("GWP_RUN_OK receipts=%d bytes=%d root=0x%016x\n", th.tick, len(recs), th.root)
	fmt.printf("G1 OOV7_0pct: single=%d s2_safe=%d | OOV7_5pct: safe=%d(esc=%d) strict=%d(esc=%d) | OOV7_10pct: safe=%d(esc=%d) strict=%d(esc=%d)\n",
		s_acc_mean[0], s_acc_mean[1], s_acc_mean[2], s_esc_mean[2], s_acc_mean[3], s_esc_mean[3],
		s_acc_mean[4], s_esc_mean[4], s_acc_mean[5], s_esc_mean[5])
	fmt.printf("G1 OOV9_0pct: single=%d s2_safe=%d s3_safe=%d\n", s_acc_mean[6], s_acc_mean[7], s_acc_mean[8])
	fmt.printf("G2 COV: oct=%d/%d ax=%d/%d steiner=%d/%d pyr3=%d/%d fano7=%d/%d\n",
		c_oct, t_oct, c_ax, t_ax, c_st, t_st, c_py, t_py, c_fn, t_fn)
	fmt.printf("G2 X2: pyr=%d/32(%d) f1w=%d/32(%d) f2w=%d/32(%d) | D4: pyr=%d/32(%d) f1w=%d/32(%d) f2w=%d/32(%d) | ST11=%d/32(%d)\n",
		pyr_x2_exact, pyr_x2_acc/32, f1w_x2_exact, f1w_x2_acc/32, f2w_x2_exact, f2w_x2_acc/32,
		pyr_d4_exact, pyr_d4_acc/32, f1w_d4_exact, f1w_d4_acc/32, f2w_d4_exact, f2w_d4_acc/32,
		st_x2_exact, st_x2_acc/32)
	fmt.printf("G3 XOR4: blind=%d coupled=%d/16(%d)\n", blind_x4_acc/16, coupled_x4_exact, coupled_x4_acc/16)
	fmt.printf("G4 DELAY: %d/16(%d vs stateless %d) | RAW: fsm1=%d fsm2=%d | DELTA: fsm1=%d/16(%d) fsm2=%d/16(%d) | PERT: fsm1=%d fsm2=%d\n",
		delay_exact, delay_acc/16, delay_stateless/16, raw1_acc/16, raw2_acc/16, d1_exact, d1_acc/16, d2_exact, d2_acc/16, pert1_acc/16, pert2_acc/16)
}
