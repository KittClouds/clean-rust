package main

import "core:fmt"
import "core:os"
import "core:strings"
import "core:time"
import mm "../src"

kind_label :: proc(k: u8) -> string {
	switch k {
	case 0: return "FORMULAS"
	case 1: return "ODD_EVEN"
	case 2: return "MACHINE"
	case 3: return "NUMBERS"
	}
	return "NEMESIS"
}

build_json :: proc(rep: ^mm.Mm_Full_Report, det_ok: bool) -> string {
	b: strings.Builder
	strings.builder_init(&b)

	fmt.sbprintf(&b, "{{\"campaign\":\"mahoraga-mimesis-v01\",\"attempt\":\"a001\",\"standing\":\"proposed\",\"qualification\":\"HOLD\",\"det_ok\":%v,\"all_ok\":%v,\"origin_root\":\"0x%016x\",\"gates\":{{\"m2_beats_m0_det\":%v,\"m2_zero_revisit_pokes\":%v,\"m2_dedup_clone_ok\":%v,\"m2_noise_refused_ok\":%v,\"m2_stoch_boundary_ok\":%v,\"m2_cbwa_sealed_ok\":%v}},\"arms\":[",
		det_ok, rep.all_ok, rep.origin_root,
		rep.m2_beats_m0_det, rep.m2_zero_revisit_pokes, rep.m2_dedup_clone_ok,
		rep.m2_noise_refused_ok, rep.m2_stoch_boundary_ok, rep.m2_cbwa_sealed_ok)

	for &a, ai in rep.arms {
		if ai > 0 { strings.write_byte(&b, ',') }
		fmt.sbprintf(&b, "{{\"name\":\"%s\",\"det_post32_pm\":%d,\"rev_post32_pm\":%d,\"total_pokes\":%d,\"revisit_pokes\":%d,\"noise_pokes\":%d,\"spokes\":%d,\"wheel_rots\":%d,\"dedups\":%d,\"noise_refusals\":%d,\"borrowed\":%d,\"cbwa_ok\":%v,\"cbwa_tamper\":%v,\"cbwa_broken\":%v,\"stages\":[",
			a.name, a.total_det_post32_pm, a.revisit_post32_pm, a.total_pokes, a.revisit_pokes, a.noise_pokes,
			a.spokes_mounted, a.total_wheel_rots, a.total_dedups, a.total_noise_refusals, a.total_borrowed,
			a.cbwa_seal_ok, a.cbwa_tamper_caught, a.cbwa_broken_caught)
		for st, si in a.stages {
			if si > 0 { strings.write_byte(&b, ',') }
			fmt.sbprintf(&b, "{{\"idx\":%d,\"curse\":\"%s\",\"revisit\":%v,\"acc_all\":%d,\"acc_post32\":%d,\"pokes\":%d,\"mim_calls\":%d,\"rots\":%d,\"dedups\":%d,\"refusals\":%d,\"borrowed\":%d,\"kind\":\"%s\",\"spoke\":%d,\"face\":\"0x%016x\"}}",
				st.stage_idx, st.curse_name, st.is_revisit, st.acc_all_pm, st.acc_post32_pm,
				st.pokes_spent, st.mimesis_calls, st.wheel_rotations, st.dedup_merges,
				st.noise_refusals, st.wires_borrowed, kind_label(st.detected_kind), st.active_spoke, st.active_face)
		}
		strings.write_string(&b, "]}")
	}
	strings.write_string(&b, "]}")
	return strings.to_string(b)
}

main :: proc() {
	t0 := time.now()
	ra := mm.run_mahoraga_mimesis_a001()
	dt := time.since(t0)
	free_all(context.temp_allocator)
	rb := mm.run_mahoraga_mimesis_a001()

	det_ok := (ra.origin_root == rb.origin_root) &&
		(ra.arms[0].receipt == rb.arms[0].receipt) &&
		(ra.arms[1].receipt == rb.arms[1].receipt) &&
		(ra.arms[2].receipt == rb.arms[2].receipt)

	fmt.printf("=== MAHORAGA-MIMESIS-A001 · Eight-Handled Mimesis Wheel (det_ok=%v, all_ok=%v, elapsed=%.2f ms, root=0x%016x) ===\n",
		det_ok, ra.all_ok, time.duration_milliseconds(dt), ra.origin_root)
	fmt.printf("  Gates: beats_M0=%v | zero_rev_pokes=%v | clone_dedup=%v | noise_ref=%v | stoch_bnd=%v | cbwa_seal=%v\n",
		ra.m2_beats_m0_det, ra.m2_zero_revisit_pokes, ra.m2_dedup_clone_ok,
		ra.m2_noise_refused_ok, ra.m2_stoch_boundary_ok, ra.m2_cbwa_sealed_ok)

	for a in ra.arms {
		fmt.printf("\n[%s] det_post32=%d pm | rev_post32=%d pm | pokes=%d (rev=%d, noise=%d) | spokes=%d rots=%d dedup=%d ref=%d borrow=%d | cbwa=%v\n",
			a.name, a.total_det_post32_pm, a.revisit_post32_pm, a.total_pokes, a.revisit_pokes, a.noise_pokes,
			a.spokes_mounted, a.total_wheel_rots, a.total_dedups, a.total_noise_refusals, a.total_borrowed, a.cbwa_seal_ok)
		for st in a.stages {
			fmt.printf("  S%d %-18s rev=%-5v all=%4d post32=%4d pokes=%5d calls=%d rots=%d ref=%d bor=%d kind=%-8s spk=%2d face=0x%016x\n",
				st.stage_idx, st.curse_name, st.is_revisit, st.acc_all_pm, st.acc_post32_pm,
				st.pokes_spent, st.mimesis_calls, st.wheel_rotations, st.noise_refusals,
				st.wires_borrowed, kind_label(st.detected_kind), st.active_spoke, st.active_face)
		}
	}

	if len(os.args) >= 2 {
		js := build_json(&ra, det_ok)
		defer delete(js)
		err_w := os.write_entire_file(os.args[1], transmute([]u8)js)
		if err_w != nil {
			fmt.eprintln("ERROR: failed writing report json:", err_w)
			os.exit(1)
		}
	}
}
