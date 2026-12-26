package main

import "core:fmt"
import "core:os"
import "core:strings"
import "core:time"
import gr "../src"

main :: proc() {
	out_path := "C:\\orraea-odin-target\\granularia-a001\\granularia_a001_results.json"
	if len(os.args) > 1 { out_path = os.args[1] }

	t0 := time.now()
	rep1 := gr.run_granularia_a001()
	rep2 := gr.run_granularia_a001()
	ms := time.duration_milliseconds(time.since(t0))
	det_ok := (rep1 == rep2)

	fmt.printf("=== GRANULARIA-A001 · GRANULARITY-BORN EXPRESSIVITY & ACQUISITION (%.2f ms, det=%v, root=0x%016x, neg_clamps=%d) ===\n",
		ms, det_ok, rep1.receipt.origin_root, rep1.neg_clamps)

	fmt.println("\n--- [G0] RESOLUTION SCALING (16,384 Matched 3x3 Configs, 32 ticks, Frozen) ---")
	for pt in rep1.g0 {
		fmt.printf("  A=%4d | fixed_vocab=%2d/16 (xor=%3d) | enum_vocab=%2d/16 (xor=%4d xnor=%4d)\n",
			pt.amp, pt.fixed_vocab, pt.xor_fixed_cnt, pt.enum_vocab, pt.xor_enum_cnt, pt.xnor_enum_cnt)
	}

	r := rep1.g1_robust
	fmt.println("\n--- [G1] ROBUST MULTI-AMPLITUDE & MULTI-TIME FROZEN XOR WITNESS ---")
	fmt.printf("  K=%v | tau=%d | amp_window=[%d..%d] (width=%d) | time_window=[%d..%d] (width=%d)\n",
		r.k, r.tau, r.amp_min, r.amp_max, r.amp_width, r.time_min, r.time_max, r.time_width)
	fmt.printf("  z@best(A=%d)=%v (margin=%d) | pert(+-1/2/4/8)=%d/%d/%d/%d of 24 | extinct_at_S16=%v\n",
		r.best_amp, r.z_at_best, r.margin_at_best, r.pert_ok_1, r.pert_ok_2, r.pert_ok_4, r.pert_ok_8, r.extinct_at_s16)

	fmt.println("\n--- [G2] ACQUISITION OF ALL 16 BOOLEAN FUNCTIONS FROM UNIFORM VIRGIN K=32 (Reset R(S_H)) ---")
	fmt.printf("  A0_HEBBIAN_LOCAL | learned=%2d/16 | XOR=%v (steps=%d) XNOR=%v | H3: S16_survive=%2d/%2d (XOR_S16=%v) | live_surv=%2d/%2d\n",
		rep1.g2_hebb.learned_count, rep1.g2_hebb.xor_learned, rep1.g2_hebb.xor_steps, rep1.g2_hebb.xnor_learned,
		rep1.g2_hebb.h3_survive_s16, rep1.g2_hebb.learned_count, rep1.g2_hebb.h3_xor_surv_s16,
		rep1.g2_hebb.h3_survive_live, rep1.g2_hebb.learned_count)
	fmt.printf("  A1_ELIG_3FACTOR  | learned=%2d/16 | XOR=%v (steps=%d) XNOR=%v | H3: S16_survive=%2d/%2d (XOR_S16=%v) | live_surv=%2d/%2d\n",
		rep1.g2_elig.learned_count, rep1.g2_elig.xor_learned, rep1.g2_elig.xor_steps, rep1.g2_elig.xnor_learned,
		rep1.g2_elig.h3_survive_s16, rep1.g2_elig.learned_count, rep1.g2_elig.h3_xor_surv_s16,
		rep1.g2_elig.h3_survive_live, rep1.g2_elig.learned_count)
	fmt.printf("  A1 acquired XOR: K=%v | z=%v (fixed tau=1)\n", rep1.g2_elig.xor_k, rep1.g2_elig.xor_z)

	c := rep1.g2_conflict
	fmt.println("\n--- [G2-CONFLICT] PREDICTION #6: MEMORY LOSS vs. FUNCTIONAL INTERFERENCE (XOR -> AND) ---")
	fmt.printf("  After f1=XOR:   M(0)=%4d | Acc(XOR)=%d/4\n", c.m0_after_f1, c.acc_f1_after_f1)
	fmt.printf("  After f2=AND:   M(0)=%4d | Acc(XOR)=%d/4 | Acc(AND)=%d/4\n", c.m0_after_f2, c.acc_f1_after_f2, c.acc_f2_after_f2)
	fmt.printf("  Quiet decay:    M(0)=%4d | Acc(XOR)=%d/4\n", c.m0_after_quiet, c.acc_f1_quiet)

	b: strings.Builder; strings.builder_init(&b); defer strings.builder_destroy(&b)
	fmt.sbprintln(&b, "{")
	fmt.sbprintln(&b, `  "experiment": "granularia-a001",`)
	fmt.sbprintln(&b, `  "authority": "proposed",`)
	fmt.sbprintln(&b, `  "qualification": "HOLD",`)
	fmt.sbprintf(&b, "  \"determinism_ok\": %v,\n", det_ok)
	fmt.sbprintf(&b, "  \"origin_root\": \"0x%016x\",\n", rep1.receipt.origin_root)
	fmt.sbprintf(&b, "  \"neg_clamps\": %d,\n", rep1.neg_clamps)

	fmt.sbprintln(&b, `  "g0_resolution": [`)
	for pt, i in rep1.g0 {
		cm := "," if i < 8 else ""
		fmt.sbprintf(&b, "    {{\"amp\":%d,\"fixed_vocab\":%d,\"enum_vocab\":%d,\"xor_fixed\":%d,\"xor_enum\":%d,\"xnor_enum\":%d}}%s\n",
			pt.amp, pt.fixed_vocab, pt.enum_vocab, pt.xor_fixed_cnt, pt.xor_enum_cnt, pt.xnor_enum_cnt, cm)
	}
	fmt.sbprintln(&b, "  ],")

	fmt.sbprintf(&b, "  \"g1_robust\": {{\"k\":[%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d],\"tau\":%d,\"best_amp\":%d,\"amp_min\":%d,\"amp_max\":%d,\"amp_width\":%d,\"time_min\":%d,\"time_max\":%d,\"time_width\":%d,\"z\":[%d,%d,%d,%d],\"margin\":%d,\"pert\":[%d,%d,%d,%d],\"extinct_s16\":%v}},\n",
		r.k[0], r.k[1], r.k[2], r.k[3], r.k[4], r.k[5], r.k[6], r.k[7], r.k[8], r.k[9], r.k[10], r.k[11],
		r.tau, r.best_amp, r.amp_min, r.amp_max, r.amp_width, r.time_min, r.time_max, r.time_width,
		r.z_at_best[0], r.z_at_best[1], r.z_at_best[2], r.z_at_best[3], r.margin_at_best,
		r.pert_ok_1, r.pert_ok_2, r.pert_ok_4, r.pert_ok_8, r.extinct_at_s16)

	fmt.sbprintf(&b, "  \"g2_hebb\": {{\"learned\":%d,\"xor\":%v,\"xnor\":%v,\"s16_surv\":%d,\"xor_s16\":%v,\"live_surv\":%d}},\n",
		rep1.g2_hebb.learned_count, rep1.g2_hebb.xor_learned, rep1.g2_hebb.xnor_learned,
		rep1.g2_hebb.h3_survive_s16, rep1.g2_hebb.h3_xor_surv_s16, rep1.g2_hebb.h3_survive_live)
	fmt.sbprintf(&b, "  \"g2_elig\": {{\"learned\":%d,\"xor\":%v,\"xnor\":%v,\"xor_steps\":%d,\"xnor_steps\":%d,\"xor_k\":[%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d],\"xor_z\":[%d,%d,%d,%d],\"s16_surv\":%d,\"xor_s16\":%v,\"live_surv\":%d}},\n",
		rep1.g2_elig.learned_count, rep1.g2_elig.xor_learned, rep1.g2_elig.xnor_learned,
		rep1.g2_elig.xor_steps, rep1.g2_elig.xnor_steps,
		rep1.g2_elig.xor_k[0], rep1.g2_elig.xor_k[1], rep1.g2_elig.xor_k[2], rep1.g2_elig.xor_k[3],
		rep1.g2_elig.xor_k[4], rep1.g2_elig.xor_k[5], rep1.g2_elig.xor_k[6], rep1.g2_elig.xor_k[7],
		rep1.g2_elig.xor_k[8], rep1.g2_elig.xor_k[9], rep1.g2_elig.xor_k[10], rep1.g2_elig.xor_k[11],
		rep1.g2_elig.xor_z[0], rep1.g2_elig.xor_z[1], rep1.g2_elig.xor_z[2], rep1.g2_elig.xor_z[3],
		rep1.g2_elig.h3_survive_s16, rep1.g2_elig.h3_xor_surv_s16, rep1.g2_elig.h3_survive_live)

	fmt.sbprintf(&b, "  \"g2_conflict\": {{\"m0_f1\":%d,\"acc_f1_f1\":%d,\"m0_f2\":%d,\"acc_f1_f2\":%d,\"acc_f2_f2\":%d,\"m0_q\":%d,\"acc_f1_q\":%d}},\n",
		c.m0_after_f1, c.acc_f1_after_f1, c.m0_after_f2, c.acc_f1_after_f2, c.acc_f2_after_f2, c.m0_after_quiet, c.acc_f1_quiet)
	fmt.sbprintf(&b, "  \"elapsed_ms\": %.3f\n", ms)
	fmt.sbprintln(&b, "}")

	_ = os.write_entire_file(out_path, transmute([]u8)strings.to_string(b))
}
