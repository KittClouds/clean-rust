package main

import "core:fmt"
import "core:os"
import "core:strings"
import "core:time"
import pal "../../palindromia/src"
import cv  "../src"

main :: proc() {
	out_path := ""
	for i := 1; i + 1 < len(os.args); i += 1 {
		if os.args[i] == "--out" { out_path = os.args[i + 1] }
	}
	if out_path == "" {
		out_path = `C:\orraea-odin-target\chrono-vault-a001\run1\cv_raw.json`
	}
	spv_path := `C:\orraea-odin-target\hephaestus\a001\spv\palindromia_rev.spv`

	t0 := time.now()
	book := make([]pal.Planes, pal.ORIGIN_COUNT)
	defer delete(book)
	assert(pal.build_codebook(book, .FEISTEL2X2, 16))

	pal_grid, pal_t2, pal_multi := cv.cv_run_pal_stage(book)
	ak_rows, ak_c5 := cv.cv_run_anamnesis_stage()
	qt := cv.cv_run_quantum_and_tub_stage()
	iv_rows, iv_sw_caught, iv_sw_tot := cv.cv_run_iron_vault_stage(book)
	gpu := cv.cv_run_hephaestus_gpu_sweep(spv_path)
	elapsed_ms := i64(time.duration_milliseconds(time.since(t0)))

	// Receipt chain root over deterministic CPU outcomes + GPU parity counts!
	root: u64 = 0x4356_4130_3031_2026
	for r in pal_grid  { root = cv.cv_chain(root, u64(r.rule_idx)<<8|u64(r.horizon), u64(r.t1_catch_8), u64(r.retro_e8_ok)) }
	for r in pal_t2    { root = cv.cv_chain(root, u64(r.flips), u64(r.repaired), u64(r.miscorr)) }
	for r in ak_rows   { root = cv.cv_chain(root, u64(r.steps), u64(r.d_min), u64(r.dec_at_rad_ok)) }
	for r in iv_rows   { root = cv.cv_chain(root, u64(r.flips), u64(r.healed_auth_ok), u64(r.silent_wrong)) }
	for r in gpu.rows  { root = cv.cv_chain(root, u64(r.horizon), u64(r.clean_exact), u64(r.corrupt_detected)) }

	b := strings.builder_make()
	defer strings.builder_destroy(&b)

	fmt.sbprintln(&b, "{")
	fmt.sbprintln(&b, "  \"schema\": \"CHRONO-VAULT-A001-V01\",")
	fmt.sbprintf(&b, "  \"final_receipt_root\": \"0x%016x\",\n", root)

	fmt.sbprintln(&b, "  \"palindromia_grid\": [")
	for i in 0..<25 {
		r := pal_grid[i]
		comma := "," if i < 24 else ""
		fmt.sbprint(&b, "    {")
		fmt.sbprintf(&b, "\"rule\":\"%s\",\"h\":%d,\"trials\":%d,\"t1_c1\":%d,\"t1_c2\":%d,\"t1_c4\":%d,\"t1_c8\":%d,\"t1_c16\":%d,\"t1_c32\":%d,\"t1_c40\":%d,\"e4\":%d,\"e8\":%d,\"swap_c\":%d,\"aval1\":%d}%s\n",
			cv.PAL_RULE_NAMES[r.rule_idx], r.horizon, r.trials,
			r.t1_catch_1, r.t1_catch_2, r.t1_catch_4, r.t1_catch_8, r.t1_catch_16, r.t1_catch_32, r.t1_catch_40,
			r.retro_e4_ok, r.retro_e8_ok, r.t1_swap_caught, r.avalanche_1b_sum, comma)
	}
	fmt.sbprintln(&b, "  ],")

	fmt.sbprintln(&b, "  \"pal_feistel16_t2\": [")
	for i in 0..<7 {
		r := pal_t2[i]
		comma := "," if i < 6 else ""
		fmt.sbprint(&b, "    {")
		fmt.sbprintf(&b, "\"flips\":%d,\"trials\":%d,\"repaired\":%d,\"refused\":%d,\"miscorr\":%d}%s\n",
			r.flips, r.trials, r.repaired, r.refused, r.miscorr, comma)
	}
	fmt.sbprintln(&b, "  ],")

	fmt.sbprintln(&b, "  \"pal_multi_3rule\": [")
	for i in 0..<6 {
		r := pal_multi[i]
		comma := "," if i < 5 else ""
		fmt.sbprint(&b, "    {")
		fmt.sbprintf(&b, "\"flips\":%d,\"trials\":%d,\"solo_catch\":%d,\"tri_catch\":%d,\"tri_heal\":%d,\"tri_mis\":%d}%s\n",
			r.flips, r.trials, r.solo_catch, r.tri_catch, r.tri_heal, r.tri_mis, comma)
	}
	fmt.sbprintln(&b, "  ],")

	fmt.sbprintln(&b, "  \"anamnesis_kodi_ca\": [")
	for i in 0..<7 {
		r := ak_rows[i]
		comma := "," if i < 6 else ""
		fmt.sbprint(&b, "    {")
		fmt.sbprintf(&b, "\"steps\":%d,\"d_min\":%d,\"radius\":%d,\"rev_err\":%d,\"trials\":%d,\"t1_c1\":%d,\"t1_c4\":%d,\"rad_ok\":%d,\"rad_mc\":%d,\"past_ok\":%d,\"past_ref\":%d,\"past_mc\":%d,\"e4\":%d,\"e8\":%d}%s\n",
			r.steps, r.d_min, r.radius, r.rev_errors, r.trials, r.t1_catch_1, r.t1_catch_4,
			r.dec_at_rad_ok, r.dec_at_rad_mc, r.dec_past_ok, r.dec_past_ref, r.dec_past_mc,
			r.fiber_e4_ok, r.fiber_e8_ok, comma)
	}
	fmt.sbprintln(&b, "  ],")

	fmt.sbprint(&b, "  \"anamnesis_code5\": {")
	fmt.sbprintf(&b, "\"single_ok\":%d,\"single_tot\":%d,\"double_ok\":%d,\"double_tot\":%d,\"double_fooled\":%d},\n",
		ak_c5.single_ok, ak_c5.single_tot, ak_c5.double_ok, ak_c5.double_tot, ak_c5.double_fooled)

	fmt.sbprint(&b, "  \"entropia_dfs\": {")
	fmt.sbprintf(&b, "\"collective_ok\":%d,\"unencoded_ok\":%d,\"independent_ok\":%d,\"octants\":8},\n",
		qt.dfs_collective_ok, qt.dfs_unencoded_ok, qt.dfs_independent_ok)

	fmt.sbprintln(&b, "  \"tubulina_v2\": [")
	for i in 0..<7 {
		comma := "," if i < 6 else ""
		fmt.sbprint(&b, "    {")
		fmt.sbprintf(&b, "\"flips\":%d,\"same_tick\":%v,\"ok\":%d,\"refused\":%d,\"silent_wrong\":%d}%s\n",
			qt.tub_flips[i], i == 6, qt.tub_repaired_ok[i], qt.tub_refused_ok[i], qt.tub_silent_wrong[i], comma)
	}
	fmt.sbprintln(&b, "  ],")
	fmt.sbprint(&b, "  \"tubulina_bad_log\": {")
	fmt.sbprintf(&b, "\"caught\":%d,\"tot\":%d},\n", qt.tub_bad_log_caught, qt.tub_bad_log_tot)

	fmt.sbprint(&b, "  \"holotsugi_8x8\": {")
	fmt.sbprintf(&b, "\"er12\":%d,\"er23\":%d,\"er28\":%d,\"sc1\":%d,\"sc2\":%d,\"sc3\":%d,\"sc6\":%d,\"trials\":64},\n",
		qt.ht_er_12_ok, qt.ht_er_23_ok, qt.ht_er_28_ok, qt.ht_sc_1_ok, qt.ht_sc_2_ok, qt.ht_sc_3_ok, qt.ht_sc_6_ok)

	fmt.sbprintln(&b, "  \"iron_vault\": [")
	for i in 0..<8 {
		r := iv_rows[i]
		comma := "," if i < 7 else ""
		fmt.sbprint(&b, "    {")
		fmt.sbprintf(&b, "\"flips\":%d,\"trials\":%d,\"ok\":%d,\"refused\":%d,\"silent_wrong\":%d,\"rewind_rescues\":%d}%s\n",
			r.flips, r.trials, r.healed_auth_ok, r.refused_safe, r.silent_wrong, r.rewind_rescues, comma)
	}
	fmt.sbprintln(&b, "  ],")
	fmt.sbprint(&b, "  \"iron_vault_swap\": {")
	fmt.sbprintf(&b, "\"caught\":%d,\"tot\":%d},\n", iv_sw_caught, iv_sw_tot)

	// Omit volatile timings from deterministic JSON; print timings to stdout!
	fmt.sbprint(&b, "  \"hephaestus_gpu\": {")
	fmt.sbprintf(&b, "\"gpu_ok\":%v,\"val_errors\":%d,\"live_leaks\":%d,\"rows\":[",
		gpu.gpu_ok, gpu.val_errors, gpu.live_leaks)
	for i in 0..<3 {
		r := gpu.rows[i]
		comma := "," if i < 2 else ""
		fmt.sbprint(&b, "{")
		fmt.sbprintf(&b, "\"pop\":%d,\"h\":%d,\"transitions\":%d,\"clean_exact\":%d,\"cpu_gpu_mm\":%d,\"corrupt_det\":%d}%s",
			r.pop, r.horizon, r.transitions, r.clean_exact, r.cpu_gpu_mismatch, r.corrupt_detected, comma)
	}
	fmt.sbprintln(&b, "]}")
	fmt.sbprintln(&b, "}")

	data := strings.to_string(b)
	if err := os.write_entire_file(out_path, transmute([]byte)data); err != nil {
		fmt.eprintfln("write failed: %v", err)
		os.exit(1)
	}
	fmt.printfln("CV_OK elapsed_ms=%d bytes=%d root=0x%016x gpu_ok=%v", elapsed_ms, len(data), root, gpu.gpu_ok)
	for r in gpu.rows {
		fmt.printfln("  GPU H=%d pop=%d trans=%d clean=%d/%d mm=%d det=%d/%d gpu_ms=%.2f cpu_est_ms=%.2f",
			r.horizon, r.pop, r.transitions, r.clean_exact, r.pop, r.cpu_gpu_mismatch, r.corrupt_detected, r.pop,
			f64(r.gpu_ms_x100) / 100.0, f64(r.cpu_ms_x100) / 100.0)
	}
}
