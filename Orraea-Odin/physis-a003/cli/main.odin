package main

import "core:fmt"
import "core:os"
import "core:strings"
import "core:time"
import ph3 "../src"

print_probe :: proc(label: string, r: ph3.Aniso_Probe_Result) {
	fmt.printf("  %-22s | cold=%2d | rest=%3dt (u=%d) | sym_def=%2d | K_h=%4d K_v=%4d (dK=%+5d) | A(hor)=%2d B(ver)=%2d C(dst)=%2d\n",
		label, r.cold_baseline, r.rest_ticks, r.wave_sum_after_rest, r.sym_defects,
		r.sum_kh_after_rest, r.sum_kv_after_rest, r.anisotropy_signed,
		r.probe_a_horiz, r.probe_b_vert, r.probe_c_distant)
}

main :: proc() {
	out_path := "C:\\orraea-odin-target\\physis-a003\\physis_a003_results.json"
	if len(os.args) > 1 { out_path = os.args[1] }

	t0 := time.now()
	rep1 := ph3.run_physis_a003()
	rep2 := ph3.run_physis_a003()
	ms := time.duration_milliseconds(time.since(t0))
	det_ok := (rep1.receipt.origin_root == rep2.receipt.origin_root && rep1 == rep2)

	fmt.printf("=== PHYSIS-A003 · ANISOTROPIA & FANO MONOTONICITY (%.2f ms, det_ok=%v, root=0x%016x) ===\n",
		ms, det_ok, rep1.receipt.origin_root)
	fm := rep1.fano_mono
	fmt.printf("  [FANO_MONO] deg=%d shift=%d k_max=%d (6*112/1024=0.65625<=1) | neg_clamps=%d | rest=%dt (u=%d) | cohK=%d noiK=%d\n",
		fm.eff_degree, fm.shift_bits, fm.k_max, fm.neg_clamps, fm.rest_ticks_to_zero, fm.wave_sum_after_rest, fm.coherent_max_k, fm.noise_max_k)

	fmt.println("\n=== G4b · GEOMETRY OF REMEMBERED EXPERIENCE (Same Conditioned 8x8 Tissue, wave_sum == 0!) ===")
	print_probe("G4b_SYM (neg ctrl)",   rep1.g4b_symmetric)
	print_probe("G4b_STRIPE_H (perp)",  rep1.g4b_stripe_h)
	print_probe("G4b_PLANE_H (horiz)",  rep1.g4b_plane_h)
	print_probe("G4b_PLANE_V (P mirr)", rep1.g4b_plane_v)

	fmt.println("\n=== G4b · ANISOTROPIC MEMORY DECAY OVER QUIET REST (extra ticks: 0, 32, 96, 256) ===")
	labels := [4]string{"ASYM_H +0t rest", "ASYM_H +32t rest", "ASYM_H +96t rest", "ASYM_H +256t rest"}
	for i in 0 ..< 4 { print_probe(labels[i], rep1.g4b_asym_sweep[i]) }

	b: strings.Builder; strings.builder_init(&b); defer strings.builder_destroy(&b)
	fmt.sbprintln(&b, "{")
	fmt.sbprintln(&b, `  "experiment": "physis-a003",`)
	fmt.sbprintln(&b, `  "authority": "proposed",`)
	fmt.sbprintln(&b, `  "qualification": "HOLD",`)
	fmt.sbprintf(&b, "  \"determinism_ok\": %v,\n", det_ok)
	fmt.sbprintf(&b, "  \"origin_root\": \"0x%016x\",\n", rep1.receipt.origin_root)
	fmt.sbprintf(&b, "  \"fano_mono\": {{\"eff_degree\":%d,\"shift_bits\":%d,\"k_max\":%d,\"neg_clamps\":%d,\"rest_ticks\":%d,\"wave_sum\":%d,\"coh_k\":%d,\"noi_k\":%d}},\n",
		fm.eff_degree, fm.shift_bits, fm.k_max, fm.neg_clamps, fm.rest_ticks_to_zero, fm.wave_sum_after_rest, fm.coherent_max_k, fm.noise_max_k)

	write_p :: proc(b: ^strings.Builder, name: string, r: ph3.Aniso_Probe_Result, comma: bool) {
		fmt.sbprintf(b, "  \"%s\": {{\"cold\":%d,\"cond_pulses\":%d,\"rest_ticks\":%d,\"wave_sum\":%d,\"sym_defects\":%d,\"sum_kh\":%d,\"sum_kv\":%d,\"aniso\":%d,\"a_horiz\":%d,\"b_vert\":%d,\"c_distant\":%d}}%s\n",
			name, r.cold_baseline, r.cond_pulses, r.rest_ticks, r.wave_sum_after_rest, r.sym_defects,
			r.sum_kh_after_rest, r.sum_kv_after_rest, r.anisotropy_signed,
			r.probe_a_horiz, r.probe_b_vert, r.probe_c_distant, "," if comma else "")
	}

	write_p(&b, "g4b_symmetric", rep1.g4b_symmetric, true)
	write_p(&b, "g4b_stripe_h",  rep1.g4b_stripe_h, true)
	write_p(&b, "g4b_plane_h",   rep1.g4b_plane_h, true)
	write_p(&b, "g4b_plane_v",   rep1.g4b_plane_v, true)
	fmt.sbprintln(&b, `  "g4b_decay_sweep": [`)
	for i in 0 ..< 4 {
		r := rep1.g4b_asym_sweep[i]
		c := "," if i < 3 else ""
		fmt.sbprintf(&b, "    {{\"rest_ticks\":%d,\"wave_sum\":%d,\"aniso\":%d,\"a_horiz\":%d,\"b_vert\":%d,\"c_distant\":%d}}%s\n",
			r.rest_ticks, r.wave_sum_after_rest, r.anisotropy_signed, r.probe_a_horiz, r.probe_b_vert, r.probe_c_distant, c)
	}
	fmt.sbprintln(&b, "  ],")
	fmt.sbprintf(&b, "  \"elapsed_ms\": %.3f\n", ms)
	fmt.sbprintln(&b, "}")

	_ = os.write_entire_file(out_path, transmute([]u8)strings.to_string(b))
}
