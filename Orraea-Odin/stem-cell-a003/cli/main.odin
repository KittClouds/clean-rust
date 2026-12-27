package main

import "core:fmt"
import "core:os"
import "core:strings"
import "core:time"
import sc3 "../src"

w_u8_arr :: proc(b: ^strings.Builder, a: []u8) {
	strings.write_byte(b, '[')
	for i := 0; i < len(a); i += 1 {
		if i > 0 { strings.write_byte(b, ',') }
		fmt.sbprintf(b, "%d", a[i])
	}
	strings.write_byte(b, ']')
}

w_i32_arr :: proc(b: ^strings.Builder, a: []i32) {
	strings.write_byte(b, '[')
	for i := 0; i < len(a); i += 1 {
		if i > 0 { strings.write_byte(b, ',') }
		fmt.sbprintf(b, "%d", a[i])
	}
	strings.write_byte(b, ']')
}

w_pop_arr :: proc(b: ^strings.Builder, arr: [4]sc3.Pop_Mode_Result) {
	names := [4]string{"A0_OPEN", "A1_PREDEF", "A2_ACQ_WALL", "A3_SELECT"}
	strings.write_byte(b, '[')
	for i in 0 ..< 4 {
		if i > 0 { strings.write_byte(b, ',') }
		r := arr[i]
		strings.write_byte(b, '{')
		fmt.sbprintf(b, "\"mode\":\"%s\",\"n_cells\":%d,\"exact\":%d,\"mem_edges\":%d,\"ops\":%d,\"comm_e\":%d,\"lerr\":%d,\"hits\":",
			names[i], r.n_cells, r.exact, r.mem_edges, r.ops, r.comm_e, r.lerr)
		w_u8_arr(b, r.hits[:int(r.n_cells)])
		strings.write_byte(b, '}')
	}
	strings.write_byte(b, ']')
}

main :: proc() {
	out_dir := "."
	if len(os.args) >= 2 { out_dir = os.args[1] }

	rep := new(sc3.Sc3_Report); defer free(rep)
	p1 := new(sc3.Gmn_Clone_Pool); defer free(p1)
	p2 := new(sc3.Gmn_Clone_Pool); defer free(p2)

	t0 := time.now()
	sc3.run_stem_cell_a003_suite(rep, p1, p2)
	elapsed_ms := i64(time.duration_milliseconds(time.diff(t0, time.now())))

	m_names := [4]string{"A0_OPEN", "A1_PREDEF", "A2_ACQ_WALL", "A3_SELECT"}
	fmt.printf("==========================================================================\n")
	fmt.printf("STEM-CELL-A003 · Membranogenesis (Cloned GMN, Sample-by-Sample Online)\n")
	fmt.printf("  elapsed=%d ms | ops=%d | max_lerr=%d | neg_clamps=%d | eval_scars=%d | wave_leaks=%d | root=0x%016x\n",
		elapsed_ms, rep.total_ops, rep.max_lerr, rep.total_neg_clamps, rep.g0_eval_scars, rep.g0_wave_leaks, rep.origin_root)
	fmt.printf("  CONJECTURES: interference=%v | acquired_n4_n8=%v | selective_beats_walls=%v\n",
		rep.conj_interference_confirmed, rep.conj_acquired_scales_n4_n8, rep.conj_selective_beats_walls)
	fmt.printf("  SC3-G1 (Sample-by-Sample Population Scaling):\n")
	for mi in 0 ..< 4 {
		fmt.printf("    %-11s | N1=%d/1 | N2=%d/2 | N4=%d/4(mem=%2d) | N8=%d/8(mem=%3d) | Ident4=%d/4(mem=%2d)\n",
			m_names[mi], rep.g1_n1[mi].exact, rep.g1_n2[mi].exact,
			rep.g1_n4[mi].exact, rep.g1_n4[mi].mem_edges,
			rep.g1_n8[mi].exact, rep.g1_n8[mi].mem_edges,
			rep.g2_ident_4[mi].exact, rep.g2_ident_4[mi].mem_edges)
	}
	fmt.printf("  SC3-G3 (Cooperative Multicellular XOR across Membrane):\n")
	for mi in 0 ..< 4 {
		c := rep.g3_coop_xor[mi]
		fmt.printf("    %-11s | up=(%d/4,%d/4) seam_mem=%d/8 | C2_XOR=%d/4 z2=%v lerr=%d\n",
			m_names[mi], c.upstream_c0, c.upstream_c1, c.seam_mem_cnt, c.c2_xor_hits, c.c2_z, c.lerr)
	}
	fmt.printf("  SC3-G4 (Two-Timescale Separation on N=4 A3): frozen=%d/16 | pers_live(PHY=%d/16 TERO=%d/16 HYB=%d/16) | elastic_tero=%d/16\n",
		rep.g4_frozen_pure_hits, rep.g4_pers_live_physis_h, rep.g4_pers_live_tero_h, rep.g4_pers_live_hybrid_h, rep.g4_elastic_tero_h)
	fmt.printf("  SC3-G5 (Membrane Ablation/Transplant): base=%d/4 | dissolve_mem=%d/4(%d/16) | mem_only=%d/4(%d/16) | full_transp=%d/4(%d/16)\n",
		rep.g5_baseline_exact, rep.g5_dissolve_mem_exact, rep.g5_dissolve_mem_hits,
		rep.g5_mem_only_exact, rep.g5_mem_only_hits, rep.g5_full_transp_exact, rep.g5_full_transp_hits)
	fmt.printf("  SC3-G6 (Online vs HC Comparator): online_1cell_XOR=%d/4 | hc_1cell_XOR=%d/4 | online_multicell_A3_XOR=%d/4\n",
		rep.g6_online_1cell_xor, rep.g6_hc_1cell_xor, rep.g6_online_coop_xor)
	fmt.printf("==========================================================================\n")

	b: strings.Builder
	strings.builder_init(&b); defer strings.builder_destroy(&b)
	strings.write_string(&b, "{\n")
	fmt.sbprintf(&b, "  \"campaign\": \"stem-cell-v01\",\n  \"attempt\": \"stem-cell-a003\",\n  \"authority\": \"proposed\",\n  \"qualification\": \"HOLD\",\n  \"review\": \"ai_only_self_audit\",\n")
	fmt.sbprintf(&b, "  \"origin_root\": \"0x%016x\",\n  \"max_lerr\": %d,\n  \"total_neg_clamps\": %d,\n  \"g0_eval_scars\": %d,\n  \"g0_wave_leaks\": %d,\n  \"g0_all_lerr_zero\": %s,\n  \"total_ops\": %d,\n",
		rep.origin_root, rep.max_lerr, rep.total_neg_clamps, rep.g0_eval_scars, rep.g0_wave_leaks,
		"true" if rep.g0_all_lerr_zero else "false", rep.total_ops)
	strings.write_string(&b, "  \"conjectures\": { ")
	fmt.sbprintf(&b, "\"interference_confirmed\": %s, \"acquired_scales_n4_n8\": %s, \"selective_beats_walls\": %s ",
		"true" if rep.conj_interference_confirmed else "false",
		"true" if rep.conj_acquired_scales_n4_n8 else "false",
		"true" if rep.conj_selective_beats_walls else "false")
	strings.write_string(&b, "},\n")

	strings.write_string(&b, "  \"sc3_g1\": {\n    \"n1\": "); w_pop_arr(&b, rep.g1_n1)
	strings.write_string(&b, ",\n    \"n2\": "); w_pop_arr(&b, rep.g1_n2)
	strings.write_string(&b, ",\n    \"n4\": "); w_pop_arr(&b, rep.g1_n4)
	strings.write_string(&b, ",\n    \"n8\": "); w_pop_arr(&b, rep.g1_n8)
	strings.write_string(&b, "\n  },\n  \"sc3_g2_ident_4\": "); w_pop_arr(&b, rep.g2_ident_4)

	strings.write_string(&b, ",\n  \"sc3_g3_coop_xor\": [")
	for mi in 0 ..< 4 {
		if mi > 0 { strings.write_byte(&b, ',') }
		c := rep.g3_coop_xor[mi]
		strings.write_byte(&b, '{')
		fmt.sbprintf(&b, "\"mode\":\"%s\",\"upstream_c0\":%d,\"upstream_c1\":%d,\"seam_mem_cnt\":%d,\"c2_xor_hits\":%d,\"lerr\":%d,\"c2_z\":",
			m_names[mi], c.upstream_c0, c.upstream_c1, c.seam_mem_cnt, c.c2_xor_hits, c.lerr)
		w_i32_arr(&b, c.c2_z[:])
		strings.write_byte(&b, '}')
	}
	strings.write_string(&b, "],\n")

	strings.write_string(&b, "  \"sc3_g4\": { ")
	fmt.sbprintf(&b, "\"frozen_pure_exact\": %d, \"frozen_pure_hits\": %d, \"pers_live_physis_h\": %d, \"pers_live_tero_h\": %d, \"pers_live_hybrid_h\": %d, \"elastic_tero_h\": %d ",
		rep.g4_frozen_pure_exact, rep.g4_frozen_pure_hits, rep.g4_pers_live_physis_h, rep.g4_pers_live_tero_h, rep.g4_pers_live_hybrid_h, rep.g4_elastic_tero_h)
	strings.write_string(&b, "},\n")

	strings.write_string(&b, "  \"sc3_g5\": { ")
	fmt.sbprintf(&b, "\"baseline_exact\": %d, \"dissolve_mem_exact\": %d, \"dissolve_mem_hits\": %d, \"mem_only_exact\": %d, \"mem_only_hits\": %d, \"full_transp_exact\": %d, \"full_transp_hits\": %d ",
		rep.g5_baseline_exact, rep.g5_dissolve_mem_exact, rep.g5_dissolve_mem_hits,
		rep.g5_mem_only_exact, rep.g5_mem_only_hits, rep.g5_full_transp_exact, rep.g5_full_transp_hits)
	strings.write_string(&b, "},\n")

	strings.write_string(&b, "  \"sc3_g6\": { ")
	fmt.sbprintf(&b, "\"online_1cell_xor\": %d, \"hc_1cell_xor\": %d, \"online_coop_xor\": %d ",
		rep.g6_online_1cell_xor, rep.g6_hc_1cell_xor, rep.g6_online_coop_xor)
	strings.write_string(&b, "},\n")

	strings.write_string(&b, "  \"sc3_g7_accounting\": { ")
	fmt.sbprintf(&b, "\"n4_cell_bits\": %d, \"n4_k_bits_packed\": %d, \"n4_mem_bits\": %d, \"n4_stress_bits\": %d, \"n4_wave_bits\": %d, \"n8_cell_bits\": %d, \"n8_k_bits_packed\": %d, \"n8_mem_bits\": %d, \"n8_stress_bits\": %d, \"n8_wave_bits\": %d ",
		rep.g7_n4_cell_bits, rep.g7_n4_k_bits_packed, rep.g7_n4_mem_bits, rep.g7_n4_stress_bits, rep.g7_n4_wave_bits,
		rep.g7_n8_cell_bits, rep.g7_n8_k_bits_packed, rep.g7_n8_mem_bits, rep.g7_n8_stress_bits, rep.g7_n8_wave_bits)
	strings.write_string(&b, "}\n}\n")

	out_path := fmt.tprintf("%s/sc3_a003_results.json", out_dir)
	if err := os.write_entire_file(out_path, transmute([]u8)strings.to_string(b)); err != nil {
		fmt.eprintf("ERROR: failed to write %s (%v)\n", out_path, err)
		os.exit(1)
	}
}
