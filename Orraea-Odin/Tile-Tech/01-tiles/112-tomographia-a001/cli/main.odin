package main

import "core:fmt"
import "core:os"
import "core:strings"
import "core:time"
import tm "../src"

main :: proc() {
	out_path := "C:\\orraea-odin-target\\tomographia-a001\\tomographia_a001_results.json"
	if len(os.args) > 1 { out_path = os.args[1] }

	t0 := time.now()
	rep1 := tm.run_tomographia_a001()
	rep2 := tm.run_tomographia_a001()
	ms := time.duration_milliseconds(time.since(t0))
	det_ok := (rep1 == rep2)

	fmt.printf("=== TOMOGRAPHIA-A001 · PHYSIS MYCELIUM (%.2f ms, det=%v, root=0x%016x, neg_clamps=%d) ===\n",
		ms, det_ok, rep1.receipt.origin_root, rep1.neg_clamps)

	t0_names := [6]string{"COLD", "POINT", "STRIPE_H", "PLANE_H", "CROSSED_AB", "RANDOM"}
	fmt.println("\n--- [T0] SILENT SPECTROSCOPY: h(n) = M(n-1) - 2*M(n) + M(n+1) ---")
	for r in rep1.t0 {
		fmt.printf("  %-12s | L0=%v (exp=%v) | M(0)=%5d | nz_bins=%2d | hist_L1_err=%d\n",
			t0_names[r.name_id], r.l0_detected, r.l0_expected, r.m0_mass, r.nonzero_bins, r.hist_l1_err)
	}

	t1_names := [3]string{"PAIR0_TRANSPOSE(H vs V)", "PAIR1_SCRAMBLE(H vs Shuf)", "PAIR2_SHIFTED(Top vs Bot)"}
	fmt.println("\n--- [T1] INDISTINGUISHABLE MEMORIES (Spectroscopy Nullspace vs Boundary Tomography) ---")
	for r in rep1.t1 {
		fmt.printf("  %-26s | hist_diff=%d | M_curve_diff=%d | spatial_L1=%4d | boundary_L1=%5d\n",
			t1_names[r.pair_id], r.hist_l1_diff, r.m_curve_l1_diff, r.spatial_l1_diff, r.boundary_l1_diff)
	}

	fmt.println("\n--- [T2] BOUNDARY TOMOGRAPHY (60 Blind Tissues, Frozen vs Living Measurement Disturbance) ---")
	fmt.printf("  FROZEN_PROBES | L0=%2d/60 | L2_orient=%2d/60 | L2_quad=%2d/50 | L3_class=%2d/60 | disturb_L1 mean=%4d max=%4d\n",
		rep1.t2_frozen.l0_correct, rep1.t2_frozen.l2_orient_ok, rep1.t2_frozen.l2_quad_ok, rep1.t2_frozen.l3_class_ok,
		rep1.t2_frozen.mean_disturb_l1, rep1.t2_frozen.max_disturb_l1)
	fmt.printf("  LIVING_PROBES | L0=%2d/60 | L2_orient=%2d/60 | L2_quad=%2d/50 | L3_class=%2d/60 | disturb_L1 mean=%4d max=%4d\n",
		rep1.t2_living.l0_correct, rep1.t2_living.l2_orient_ok, rep1.t2_living.l2_quad_ok, rep1.t2_living.l3_class_ok,
		rep1.t2_living.mean_disturb_l1, rep1.t2_living.max_disturb_l1)

	pnames := [3]string{"FIXED", "RANDOM", "ADAPTIVE"}
	fmt.println("\n--- [T3] ACQUIRED OBSERVATION (96 Blind Tissues, Matched Budget B=4 Probes) ---")
	for i in 0 ..< 3 {
		f := rep1.t3_frozen[i]; l := rep1.t3_living[i]
		fmt.printf("  %-8s | FROZEN: orient=%2d/96 band=%2d/96 joint=%2d/96 | LIVING: orient=%2d/96 band=%2d/96 joint=%2d/96 (disturb=%4d)\n",
			pnames[i], f.orient_ok, f.band_ok, f.joint_ok, l.orient_ok, l.band_ok, l.joint_ok, l.mean_disturb_l1)
	}

	fmt.println("\n--- [T4] PHYSARUM CORRESPONDENCE (Gradient PHYSIS vs Flux-Driven Tero) ---")
	p4 := rep1.t4_physis; t4 := rep1.t4_tero
	fmt.printf("  PHYSIS_GRAD | G1(cold/warm)=%d/%d | G4=%dp->%dp | sym_def=%d | stripe_dK=%+5d | plane_dK=%+5d (A=%dp B=%dp) | COLL diag=%d->%d lt=%d->%d refr=%d\n",
		p4.g1_cold_reach, p4.g1_warm_reach, p4.g4_first_carve, p4.g4_second_carve, p4.g4b_sym_defects,
		p4.g4b_stripe_dk, p4.g4b_plane_dk, p4.g4b_plane_a_hor, p4.g4b_plane_b_ver,
		p4.coll_diag_cold, p4.coll_diag_ab, p4.coll_lturn_cold, p4.coll_lturn_ab, p4.coll_refract_l1)
	fmt.printf("  TERO_FLUX   | G1(cold/warm)=%d/%d | G4=%dp->%dp | sym_def=%d | stripe_dK=%+5d | plane_dK=%+5d (A=%dp B=%dp) | COLL diag=%d->%d lt=%d->%d refr=%d\n",
		t4.g1_cold_reach, t4.g1_warm_reach, t4.g4_first_carve, t4.g4_second_carve, t4.g4b_sym_defects,
		t4.g4b_stripe_dk, t4.g4b_plane_dk, t4.g4b_plane_a_hor, t4.g4b_plane_b_ver,
		t4.coll_diag_cold, t4.coll_diag_ab, t4.coll_lturn_cold, t4.coll_lturn_ab, t4.coll_refract_l1)

	b: strings.Builder; strings.builder_init(&b); defer strings.builder_destroy(&b)
	fmt.sbprintln(&b, "{")
	fmt.sbprintln(&b, `  "experiment": "tomographia-a001",`)
	fmt.sbprintln(&b, `  "authority": "proposed",`)
	fmt.sbprintln(&b, `  "qualification": "HOLD",`)
	fmt.sbprintf(&b, "  \"determinism_ok\": %v,\n", det_ok)
	fmt.sbprintf(&b, "  \"origin_root\": \"0x%016x\",\n", rep1.receipt.origin_root)
	fmt.sbprintf(&b, "  \"neg_clamps\": %d,\n", rep1.neg_clamps)

	fmt.sbprintln(&b, `  "t0_spectroscopy": [`)
	for r, i in rep1.t0 {
		c := "," if i < 5 else ""
		fmt.sbprintf(&b, "    {{\"name\":\"%s\",\"l0_det\":%v,\"l0_exp\":%v,\"m0\":%d,\"nz_bins\":%d,\"hist_l1_err\":%d}}%s\n",
			t0_names[r.name_id], r.l0_detected, r.l0_expected, r.m0_mass, r.nonzero_bins, r.hist_l1_err, c)
	}
	fmt.sbprintln(&b, "  ],")

	fmt.sbprintln(&b, `  "t1_indistinguishable": [`)
	for r, i in rep1.t1 {
		c := "," if i < 2 else ""
		fmt.sbprintf(&b, "    {{\"name\":\"%s\",\"hist_diff\":%d,\"m_curve_diff\":%d,\"spatial_l1\":%d,\"boundary_l1\":%d}}%s\n",
			t1_names[r.pair_id], r.hist_l1_diff, r.m_curve_l1_diff, r.spatial_l1_diff, r.boundary_l1_diff, c)
	}
	fmt.sbprintln(&b, "  ],")

	fmt.sbprintf(&b, "  \"t2_frozen\": {{\"n\":%d,\"l0\":%d,\"l2_orient\":%d,\"l2_quad\":%d,\"l3_class\":%d,\"mean_disturb\":%d,\"max_disturb\":%d}},\n",
		rep1.t2_frozen.n_tissues, rep1.t2_frozen.l0_correct, rep1.t2_frozen.l2_orient_ok, rep1.t2_frozen.l2_quad_ok,
		rep1.t2_frozen.l3_class_ok, rep1.t2_frozen.mean_disturb_l1, rep1.t2_frozen.max_disturb_l1)
	fmt.sbprintf(&b, "  \"t2_living\": {{\"n\":%d,\"l0\":%d,\"l2_orient\":%d,\"l2_quad\":%d,\"l3_class\":%d,\"mean_disturb\":%d,\"max_disturb\":%d}},\n",
		rep1.t2_living.n_tissues, rep1.t2_living.l0_correct, rep1.t2_living.l2_orient_ok, rep1.t2_living.l2_quad_ok,
		rep1.t2_living.l3_class_ok, rep1.t2_living.mean_disturb_l1, rep1.t2_living.max_disturb_l1)

	fmt.sbprintln(&b, `  "t3_observer": [`)
	for i in 0 ..< 3 {
		f := rep1.t3_frozen[i]; l := rep1.t3_living[i]
		c := "," if i < 2 else ""
		fmt.sbprintf(&b, "    {{\"policy\":\"%s\",\"f_orient\":%d,\"f_band\":%d,\"f_joint\":%d,\"l_orient\":%d,\"l_band\":%d,\"l_joint\":%d,\"l_disturb\":%d}}%s\n",
			pnames[i], f.orient_ok, f.band_ok, f.joint_ok, l.orient_ok, l.band_ok, l.joint_ok, l.mean_disturb_l1, c)
	}
	fmt.sbprintln(&b, "  ],")

	write_t4 :: proc(b: ^strings.Builder, key: string, r: tm.T4_Law_Result, comma: bool) {
		fmt.sbprintf(b, "  \"%s\": {{\"g1_cold\":%d,\"g1_warm\":%d,\"g4_1\":%d,\"g4_2\":%d,\"sym_def\":%d,\"stripe_dk\":%d,\"plane_dk\":%d,\"plane_a\":%d,\"plane_b\":%d,\"diag_cold\":%d,\"diag_ab\":%d,\"lt_cold\":%d,\"lt_ab\":%d,\"refr_l1\":%d}}%s\n",
			key, r.g1_cold_reach, r.g1_warm_reach, r.g4_first_carve, r.g4_second_carve, r.g4b_sym_defects,
			r.g4b_stripe_dk, r.g4b_plane_dk, r.g4b_plane_a_hor, r.g4b_plane_b_ver,
			r.coll_diag_cold, r.coll_diag_ab, r.coll_lturn_cold, r.coll_lturn_ab, r.coll_refract_l1, "," if comma else "")
	}
	write_t4(&b, "t4_physis", p4, true)
	write_t4(&b, "t4_tero",   t4, true)
	fmt.sbprintf(&b, "  \"elapsed_ms\": %.3f\n", ms)
	fmt.sbprintln(&b, "}")

	_ = os.write_entire_file(out_path, transmute([]u8)strings.to_string(b))
}
