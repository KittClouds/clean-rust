package zeta_tile_cli

import "core:fmt"
import "core:os"
import "core:strings"
import "core:time"
import zt "../src"

CHI_TEST_NS :: [20]u64{
	0, 1, 2, 3, 5, 6, 7, 12, 15, 21,
	30, 35, 97, 210, 313, 317, 1009, 100489, 18480, 9239,
}

VAL_TEST_NS :: [8]u64{
	1, 2, 12, 18480, 9239, 13188096, 9797, 5000015,
}

write_parity_json :: proc(out_path: string) {
	b: strings.Builder
	strings.builder_init(&b)
	defer strings.builder_destroy(&b)

	fmt.sbprintln(&b, "{")
	fmt.sbprintln(&b, `  "schema": "ZETA-A001-ODIN-PARITY-V01",`)
	fmt.sbprintln(&b, `  "tile_sizes": {"Char_FP_16": 16, "Val_Vec_32": 32, "Zeta_Receipt_64": 64},`)

	// Z01 character parity vectors
	chi_ns := CHI_TEST_NS
	fmt.sbprintln(&b, `  "z01_parity_vectors": [`)
	for i := 0; i < len(chi_ns); i += 1 {
		n := chi_ns[i]
		fp := zt.char_fp_compute(n)
		comma := "," if i + 1 < len(chi_ns) else ""
		fmt.sbprintf(&b, "    {{\"n\": %d, \"neg_hex\": \"0x%016x\", \"zero_hex\": \"0x%016x\"}}%s\n", n, fp.neg_mask, fp.zero_mask, comma)
	}
	fmt.sbprintln(&b, "  ],")

	// Z01 homomorphism + quadratic alias counts
	mult_ok := 0
	for a: u64 = 1; a <= 50; a += 1 {
		fa := zt.char_fp_compute(a)
		for bv: u64 = 1; bv <= 80; bv += 1 {
			fb := zt.char_fp_compute(bv)
			fab := zt.char_fp_compute(a * bv)
			m := zt.char_fp_mul(fa, fb)
			if m.neg_mask == fab.neg_mask && m.zero_mask == fab.zero_mask {
				mult_ok += 1
			}
		}
	}
	alias_same := 0
	for x: u64 = 1; x <= 200; x += 1 {
		fx := zt.char_fp_compute(x)
		fy := zt.char_fp_compute(x * 317 * 317)
		if fx.neg_mask == fy.neg_mask && fx.zero_mask == fy.zero_mask {
			alias_same += 1
		}
	}
	fmt.sbprintf(&b, "  \"z01_mult_ok\": %d,\n", mult_ok)
	fmt.sbprintf(&b, "  \"z01_alias_317sq_of_200\": %d,\n", alias_same)

	// Z02 valuation parity vectors
	val_ns := VAL_TEST_NS
	fmt.sbprintln(&b, `  "z02_parity_vectors": [`)
	for i := 0; i < len(val_ns); i += 1 {
		n := val_ns[i]
		v := zt.val_vec_extract(n)
		strings.write_string(&b, fmt.tprintf("    {{\"n\": %d, \"exps\": [", n))
		for j := 0; j < 16; j += 1 {
			if j > 0 {
				strings.write_string(&b, ", ")
			}
			fmt.sbprintf(&b, "%d", v.exps[j])
		}
		comma := "," if i + 1 < len(val_ns) else ""
		fmt.sbprintf(&b, "], \"cofactor\": %d, \"sat_mask\": %d, \"complete\": %s}}%s\n", v.cofactor, v.sat_mask, "true" if zt.val_vec_is_complete(v) else "false", comma)
	}
	fmt.sbprintln(&b, "  ],")

	val_ok := 0
	for a: u64 = 1; a <= 50; a += 1 {
		va := zt.val_vec_extract(a)
		for bv: u64 = 1; bv <= 50; bv += 1 {
			vb := zt.val_vec_extract(bv)
			vab := zt.val_vec_extract(a * bv)
			vm, ok := zt.val_vec_mul(va, vb)
			if ok && zt.val_vec_equal(vm, vab) {
				val_ok += 1
			}
		}
	}
	fmt.sbprintf(&b, "  \"z02_mult_ok\": %d,\n", val_ok)

	// Z03 minimax fiber parity on dense_1_to_64 and smooth_2_3_5
	entries: [64]zt.Fiber_Entry
	for i := 0; i < 64; i += 1 {
		entries[i] = zt.fiber_entry_build(u64(i + 1))
	}
	d_tot := 0
	d_max := 0
	d_unres := 0
	for ti := 0; ti < 64; ti += 1 {
		q, rem := zt.fiber_reconstruct_minimax(entries[:], ti, .Mixed)
		d_tot += q
		if q > d_max { d_max = q }
		if rem > 1 { d_unres += 1 }
	}
	sm: [36]zt.Fiber_Entry
	si := 0
	p2: u64 = 1
	for a := 0; a < 4; a += 1 {
		p3: u64 = 1
		for bv := 0; bv < 3; bv += 1 {
			p5: u64 = 1
			for c := 0; c < 3; c += 1 {
				sm[si] = zt.fiber_entry_build(p2 * p3 * p5)
				si += 1
				p5 *= 5
			}
			p3 *= 3
		}
		p2 *= 2
	}
	s_tot := 0
	s_max := 0
	s_unres := 0
	for ti := 0; ti < 36; ti += 1 {
		q, rem := zt.fiber_reconstruct_minimax(sm[:], ti, .Mixed)
		s_tot += q
		if q > s_max { s_max = q }
		if rem > 1 { s_unres += 1 }
	}
	fmt.sbprintf(&b, "  \"z03_dense64_mixed_minimax\": {{\"total_queries\": %d, \"max_queries\": %d, \"unresolved\": %d}},\n", d_tot, d_max, d_unres)
	fmt.sbprintf(&b, "  \"z03_smooth36_mixed_minimax\": {{\"total_queries\": %d, \"max_queries\": %d, \"unresolved\": %d}},\n", s_tot, s_max, s_unres)

	// Z05 Bareiss parity + overflow guard + wedge2 novelty
	m1: [6][6]i128
	m1[0][0] = 2; m1[0][1] = 3; m1[0][2] = 1
	m1[1][0] = 1; m1[1][1] = 4; m1[1][2] = 2
	m1[2][0] = 5; m1[2][1] = 1; m1[2][2] = 3
	m2: [6][6]i128
	m2[0][0] = 1; m2[0][1] = 2; m2[0][2] = 3
	m2[1][0] = 4; m2[1][1] = 5; m2[1][2] = 6
	m2[2][0] = 7; m2[2][1] = 8; m2[2][2] = 9
	m3: [6][6]i128
	m3[0][0] = 3; m3[0][1] = -2; m3[0][2] = 1; m3[0][3] = 4
	m3[1][0] = 1; m3[1][1] = 0; m3[1][2] = 2; m3[1][3] = -1
	m3[2][0] = -2; m3[2][1] = 5; m3[2][2] = 1; m3[2][3] = 3
	m3[3][0] = 4; m3[3][1] = 1; m3[3][2] = -3; m3[3][3] = 2
	b1 := zt.bareiss_det_i128(m1, 3)
	b2 := zt.bareiss_det_i128(m2, 3)
	b3 := zt.bareiss_det_i128(m3, 4)

	mov: [6][6]i128
	v11: i128 = 100_000_000_000
	mov[0][0] = v11; mov[1][1] = v11; mov[2][2] = v11; mov[3][3] = v11
	bov := zt.bareiss_det_i128(mov, 4)

	u := [4]i128{1, 2, 3, 5}
	vr := [4]i128{2, 4, 6, 10}
	vn := [4]i128{1, 3, 7, 11}
	vm := [4]i128{1, 2, 3, 102}
	wr, _ := zt.wedge2_d4(u, vr)
	wn, _ := zt.wedge2_d4(u, vn)
	wm, _ := zt.wedge2_d4(u, vm)

	fmt.sbprintln(&b, `  "z05_parity_vectors": [`)
	fmt.sbprintf(&b, "    {{\"det\": %d, \"gf2_rank\": %d, \"ok\": %s}},\n", i64(b1.det), zt.gf2_rank_mat(m1, 3, 3), "true" if b1.ok else "false")
	fmt.sbprintf(&b, "    {{\"det\": %d, \"gf2_rank\": %d, \"ok\": %s}},\n", i64(b2.det), zt.gf2_rank_mat(m2, 3, 3), "true" if b2.ok else "false")
	fmt.sbprintf(&b, "    {{\"det\": %d, \"gf2_rank\": %d, \"ok\": %s}}\n", i64(b3.det), zt.gf2_rank_mat(m3, 4, 4), "true" if b3.ok else "false")
	fmt.sbprintln(&b, "  ],")
	fmt.sbprintf(&b, "  \"z05_diag_1e11_4_overflow_detected\": %s,\n", "true" if (!bov.ok && bov.overflow) else "false")
	fmt.sbprintf(&b, "  \"z05_redundant_wedge2_zero\": %s,\n", "true" if zt.wedge2_is_zero(wr) else "false")
	fmt.sbprintf(&b, "  \"z05_novel_wedge2\": [%d, %d, %d, %d, %d, %d],\n", i64(wn[0]), i64(wn[1]), i64(wn[2]), i64(wn[3]), i64(wn[4]), i64(wn[5]))
	fmt.sbprintf(&b, "  \"z05_near_collinear_vp97\": %d\n", zt.wedge2_vp_max_minor(wm, 97))
	fmt.sbprintln(&b, "}")

	_ = os.write_entire_file(out_path, b.buf[:])
}

write_timing_json :: proc(out_path: string) {
	N :: 16384
	fps := make([]zt.Char_FP_16, N)
	defer delete(fps)

	t0 := time.now()
	for i := 0; i < N; i += 1 {
		fps[i] = zt.char_fp_compute(u64(i + 1))
	}
	chi_acq_us := time.duration_microseconds(time.since(t0))

	t1 := time.now()
	acc := zt.Char_FP_16{0, 0}
	for r := 0; r < 256; r += 1 {
		for i := 0; i < N; i += 1 {
			acc = zt.char_fp_mul(acc, fps[i])
		}
	}
	swar_us := time.duration_microseconds(time.since(t1))

	t2 := time.now()
	val_sink: u64 = 0
	for i := 0; i < 50000; i += 1 {
		v := zt.val_vec_extract(u64(i + 1))
		val_sink ~= v.cofactor
	}
	val_acq_us := time.duration_microseconds(time.since(t2))

	m3: [6][6]i128
	m3[0][0] = 3; m3[0][1] = -2; m3[0][2] = 1; m3[0][3] = 4
	m3[1][0] = 1; m3[1][1] = 0; m3[1][2] = 2; m3[1][3] = -1
	m3[2][0] = -2; m3[2][1] = 5; m3[2][2] = 1; m3[2][3] = 3
	m3[3][0] = 4; m3[3][1] = 1; m3[3][2] = -3; m3[3][3] = 2
	t3 := time.now()
	bar_sink: i128 = 0
	for i := 0; i < 10000; i += 1 {
		br := zt.bareiss_det_i128(m3, 4)
		bar_sink += br.det
	}
	bar_us := time.duration_microseconds(time.since(t3))

	u := [4]i128{1, 2, 3, 5}
	vn := [4]i128{1, 3, 7, 11}
	t4 := time.now()
	w_sink: u128 = 0
	for i := 0; i < 100000; i += 1 {
		wm, _ := zt.wedge2_d4(u, vn)
		w_sink ~= zt.wedge2_max_abs(wm)
	}
	w_us := time.duration_microseconds(time.since(t4))

	b: strings.Builder
	strings.builder_init(&b)
	defer strings.builder_destroy(&b)
	fmt.sbprintln(&b, "{")
	fmt.sbprintln(&b, `  "schema": "ZETA-A001-ODIN-TIMING-V01",`)
	fmt.sbprintln(&b, `  "note": "Warm single-thread micro-benchmarks (external telemetry only; not quiet-host gated).",`)
	fmt.sbprintf(&b, "  \"chi_acq_16384x64_ms\": %.3f,\n", chi_acq_us / 1000.0)
	fmt.sbprintf(&b, "  \"chi_swar_256x16384_ms\": %.3f,\n", swar_us / 1000.0)
	fmt.sbprintf(&b, "  \"chi_swar_ns_per_op\": %.3f,\n", (swar_us * 1000.0) / f64(256 * N))
	fmt.sbprintf(&b, "  \"val_acq_50000x16_ms\": %.3f,\n", val_acq_us / 1000.0)
	fmt.sbprintf(&b, "  \"bareiss_4x4_10000_ms\": %.3f,\n", bar_us / 1000.0)
	fmt.sbprintf(&b, "  \"wedge2_d4_100000_ms\": %.3f,\n", w_us / 1000.0)
	fmt.sbprintf(&b, "  \"sink_checksum\": \"0x%016x\"\n", acc.neg_mask ~ acc.zero_mask ~ val_sink ~ u64(bar_sink) ~ u64(w_sink))
	fmt.sbprintln(&b, "}")
	_ = os.write_entire_file(out_path, b.buf[:])
}

main :: proc() {
	args := os.args
	if len(args) >= 3 && args[1] == "--parity" {
		write_parity_json(args[2])
		return
	}
	if len(args) >= 3 && args[1] == "--bench" {
		write_timing_json(args[2])
		return
	}
	fmt.println("usage: zeta_tile_a001 --parity <out.json> | --bench <out.json>")
	os.exit(2)
}
