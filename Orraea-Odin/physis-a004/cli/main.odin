package main

import "core:fmt"
import "core:os"
import "core:strings"
import "core:time"
import ph4 "../src"

print_arm :: proc(label: string, a: ph4.Arm_Report) {
	fmt.printf("  %-14s | u(m/e)=%d/%d | r=%2d/%3d | dK=%+5d | DIAG=%2dp(pk=%3d) | LTURN=%2dp(pk=%3d) | STR_H=%2dp(pk=%3d) | STR_V=%2dp(pk=%3d)\n",
		label, a.wave_sum_mid, a.wave_sum_end, a.rest1_ticks, a.rest2_ticks, a.aniso_dk,
		a.diag.pulses_to_hit, a.diag.peak_u_12p,
		a.lturn_ab.pulses_to_hit, a.lturn_ab.peak_u_12p,
		a.straight_h.pulses_to_hit, a.straight_h.peak_u_12p,
		a.straight_v.pulses_to_hit, a.straight_v.peak_u_12p)
}

main :: proc() {
	out_path := "C:\\orraea-odin-target\\physis-a004\\physis_a004_results.json"
	if len(os.args) > 1 { out_path = os.args[1] }

	t0 := time.now()
	rep1 := ph4.run_physis_a004()
	rep2 := ph4.run_physis_a004()
	ms := time.duration_milliseconds(time.since(t0))
	det_ok := (rep1 == rep2)

	fmt.printf("=== PHYSIS-A004 · COLLISIO: THE COLLISION OF HISTORIES (%.2f ms, det=%v, root=0x%016x, neg_clamps=%d) ===\n",
		ms, det_ok, rep1.receipt.origin_root, rep1.neg_clamps)
	print_arm("COLD",         rep1.cold)
	print_arm("A_ONLY_FRESH", rep1.a_only_fresh)
	print_arm("A_ONLY_AGED",  rep1.a_only_aged)
	print_arm("B_ONLY",       rep1.b_only)
	print_arm("A_THEN_B",     rep1.a_then_b)
	print_arm("B_THEN_A (P)", rep1.b_then_a)

	fmt.println("\n=== COLLISION INTERACTIONS & GHOST REFRACTION ===")
	fmt.printf("  [1] Diagonal 2x2 Interaction I_AB (peak_u_12p):  %+d\n", rep1.diag_iab_peak)
	fmt.printf("  [2] Ghost-Relay L-Turn I_AB (peak_u_12p):        %+d\n", rep1.lturn_iab_peak)
	fmt.printf("  [3] Straight-H Power-Split Delta (AB - A_aged):  %+d\n", rep1.straight_split_delta)
	fmt.printf("  [4] Order Non-Commutativity ||K(AB)-K(BA)||_1:   %d (mirror_exact_ok=%v)\n", rep1.order_l1_k_diff, rep1.mirror_exact_ok)
	fmt.printf("  [5] Ghost Refraction ||K(AB)-max(A_ag,B)||_1:    %d (excess_kh=%+d)\n", rep1.refract_l1_k_diff, rep1.refract_excess_kh)

	b: strings.Builder; strings.builder_init(&b); defer strings.builder_destroy(&b)
	fmt.sbprintln(&b, "{")
	fmt.sbprintln(&b, `  "experiment": "physis-a004",`)
	fmt.sbprintln(&b, `  "authority": "proposed",`)
	fmt.sbprintln(&b, `  "qualification": "HOLD",`)
	fmt.sbprintf(&b, "  \"determinism_ok\": %v,\n", det_ok)
	fmt.sbprintf(&b, "  \"origin_root\": \"0x%016x\",\n", rep1.receipt.origin_root)
	fmt.sbprintf(&b, "  \"neg_clamps\": %d,\n", rep1.neg_clamps)
	fmt.sbprintf(&b, "  \"mirror_exact_ok\": %v,\n", rep1.mirror_exact_ok)

	write_arm :: proc(b: ^strings.Builder, name: string, a: ph4.Arm_Report) {
		fmt.sbprintf(b, "  \"%s\": {{\"wmid\":%d,\"wend\":%d,\"r1\":%d,\"r2\":%d,\"kh\":%d,\"kv\":%d,\"dk\":%d,\"diag_p\":%d,\"diag_u\":%d,\"lt_ab_p\":%d,\"lt_ab_u\":%d,\"lt_ba_p\":%d,\"lt_ba_u\":%d,\"sh_p\":%d,\"sh_u\":%d,\"sv_p\":%d,\"sv_u\":%d}},\n",
			name, a.wave_sum_mid, a.wave_sum_end, a.rest1_ticks, a.rest2_ticks, a.sum_kh, a.sum_kv, a.aniso_dk,
			a.diag.pulses_to_hit, a.diag.peak_u_12p,
			a.lturn_ab.pulses_to_hit, a.lturn_ab.peak_u_12p,
			a.lturn_ba.pulses_to_hit, a.lturn_ba.peak_u_12p,
			a.straight_h.pulses_to_hit, a.straight_h.peak_u_12p,
			a.straight_v.pulses_to_hit, a.straight_v.peak_u_12p)
	}
	write_arm(&b, "cold", rep1.cold)
	write_arm(&b, "a_only_fresh", rep1.a_only_fresh)
	write_arm(&b, "a_only_aged", rep1.a_only_aged)
	write_arm(&b, "b_only", rep1.b_only)
	write_arm(&b, "a_then_b", rep1.a_then_b)
	write_arm(&b, "b_then_a", rep1.b_then_a)
	fmt.sbprintf(&b, "  \"interactions\": {{\"diag_iab\":%d,\"lturn_iab\":%d,\"straight_split\":%d,\"order_l1\":%d,\"refract_l1\":%d,\"refract_excess_kh\":%d}},\n",
		rep1.diag_iab_peak, rep1.lturn_iab_peak, rep1.straight_split_delta,
		rep1.order_l1_k_diff, rep1.refract_l1_k_diff, rep1.refract_excess_kh)
	fmt.sbprintf(&b, "  \"elapsed_ms\": %.3f\n", ms)
	fmt.sbprintln(&b, "}")

	_ = os.write_entire_file(out_path, transmute([]u8)strings.to_string(b))
}
