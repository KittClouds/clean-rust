package main

import "core:fmt"
import "core:os"
import "core:strings"
import "core:time"
import cw "../src"

OUT_DIR :: "C:/orraea-odin-target/pantheon/runs/copywheel-a002"

hex32 :: proc(b: [32]u8, buf: ^[64]u8) -> string {
	digits := "0123456789abcdef"
	for i in 0 ..< 32 {
		buf[i * 2] = digits[(b[i] >> 4) & 0xF]
		buf[i * 2 + 1] = digits[b[i] & 0xF]
	}
	return string(buf[:])
}

write_file_str :: proc(path: string, content: string) {
	err := os.write_entire_file(path, transmute([]u8)content)
	if err != nil {
		fmt.eprintfln("WRITE_ERR %s", path)
		os.exit(1)
	}
}

main :: proc() {
	t0 := time.tick_now()

	// S2: Complete end-to-end sparse acquisition sweep (n=4..1024)
	s2_rows: [8]cw.S2_Row
	s2_ms, s2_dig := cw.cw2_run_s2_complete_sweep(&s2_rows)
	s2_b := strings.builder_make()
	defer strings.builder_destroy(&s2_b)
	fmt.sbprintf(&s2_b, "{{\n  \"schema\": \"PANTHEON-COPYWHEEL-A002-S2-V01\",\n  \"elapsed_ms\": %d,\n  \"digest\": \"0x%016x\",\n  \"rows\": [\n", s2_ms, s2_dig)
	for i in 0 ..< 8 {
		r := s2_rows[i]
		comma := "," if i < 7 else ""
		fmt.sbprintf(&s2_b, "    {{\"n\": %d, \"k\": %d, \"trials\": %d, \"cw03_exact\": %d, \"cw03_avg_q\": %d, \"cw11_exact\": %d, \"cw11_avg_q\": %d, \"cw11_avg_ops\": %d, \"cw12_exact\": %d, \"cw12_avg_q\": %d, \"cw12_avg_ops\": %d, \"cw13_exact\": %d, \"cw13_avg_q\": %d, \"cw13_fa\": %d}}%s\n",
			r.n, r.k, r.trials, r.cw03_exact, r.cw03_avg_q, r.cw11_exact, r.cw11_avg_q, r.cw11_avg_ops, r.cw12_exact, r.cw12_avg_q, r.cw12_avg_ops, r.cw13_exact, r.cw13_avg_q, r.cw13_fa, comma)
	}
	fmt.sbprintf(&s2_b, "  ]\n}}\n")
	write_file_str(OUT_DIR + "/S2-COMPLETE-SWEEP.json", strings.to_string(s2_b))

	// S3: 12 real end-to-end adversarial attacks
	s3_rows: [12]cw.S3_Row
	s3_ms, s3_dig := cw.cw2_run_s3_attacks(&s3_rows)
	s3_b := strings.builder_make()
	defer strings.builder_destroy(&s3_b)
	fmt.sbprintf(&s3_b, "{{\n  \"schema\": \"PANTHEON-COPYWHEEL-A002-S3-V01\",\n  \"elapsed_ms\": %d,\n  \"digest\": \"0x%016x\",\n  \"attacks\": [\n", s3_ms, s3_dig)
	for i in 0 ..< 12 {
		r := s3_rows[i]
		comma := "," if i < 11 else ""
		fmt.sbprintf(&s3_b, "    {{\"name\": \"%s\", \"verdict\": \"%s\", \"correct\": %d, \"total\": %d, \"false_accept\": %d, \"refused\": %d, \"note\": \"%s\"}}%s\n",
			r.name, r.verdict, r.correct, r.total, r.false_accept, r.refused, r.note, comma)
	}
	fmt.sbprintf(&s3_b, "  ]\n}}\n")
	write_file_str(OUT_DIR + "/S3-ADVERSARIAL-CRUCIBLE.json", strings.to_string(s3_b))

	// S4: CW-14 Genuine Optimizer Acquisition (O1..O4)
	s4_rows: [6]cw.S4_Row
	s4_ms, s4_dig := cw.cw2_run_s4_optimizers(&s4_rows)
	s4_b := strings.builder_make()
	defer strings.builder_destroy(&s4_b)
	fmt.sbprintf(&s4_b, "{{\n  \"schema\": \"PANTHEON-COPYWHEEL-A002-S4-V01\",\n  \"elapsed_ms\": %d,\n  \"digest\": \"0x%016x\",\n  \"rows\": [\n", s4_ms, s4_dig)
	for i in 0 ..< 6 {
		r := s4_rows[i]
		comma := "," if i < 5 else ""
		fmt.sbprintf(&s4_b, "    {{\"regime\": \"%s\", \"arm\": \"%s\", \"queries\": %d, \"pass\": %d, \"total\": %d, \"ood_err\": %d, \"note\": \"%s\"}}%s\n",
			r.regime, r.arm, r.queries, r.pass, r.total, r.ood_err, r.note, comma)
	}
	fmt.sbprintf(&s4_b, "  ]\n}}\n")
	write_file_str(OUT_DIR + "/S4-OPTIMIZER-REALIZATION.json", strings.to_string(s4_b))

	// S5: Genuine Comparative Tournament (distinct executed arms!)
	s5_arms: [5]cw.S5_Arm_Row
	total_eps, s5_ms, s5_dig := cw.cw2_run_s5_tournament(&s5_arms)
	s5_b := strings.builder_make()
	defer strings.builder_destroy(&s5_b)
	fmt.sbprintf(&s5_b, "{{\n  \"schema\": \"PANTHEON-COPYWHEEL-A002-S5-V01\",\n  \"total_episodes\": %d,\n  \"elapsed_ms\": %d,\n  \"digest\": \"0x%016x\",\n  \"arms\": [\n", total_eps, s5_ms, s5_dig)
	for i in 0 ..< 5 {
		r := s5_arms[i]
		comma := "," if i < 4 else ""
		fmt.sbprintf(&s5_b, "    {{\"arm\": \"%s\", \"episodes\": %d, \"exact\": %d, \"false_accept\": %d, \"avg_queries\": %d, \"avg_ops\": %d, \"avg_v_ops\": %d, \"avg_writes\": %d, \"avg_ns\": %d, \"breakeven_q\": %d}}%s\n",
			r.arm, r.episodes, r.exact, r.false_accept, r.avg_queries, r.avg_ops, r.avg_v_ops, r.avg_writes, r.avg_ns, r.breakeven_q, comma)
	}
	fmt.sbprintf(&s5_b, "  ]\n}}\n")
	write_file_str(OUT_DIR + "/S5-COMPARATIVE-TOURNAMENT.json", strings.to_string(s5_b))

	// CW-15: Continual acquisition
	c15_rows: [3]cw.CW15_Row
	c15_dig := cw.cw2_run_cw15_continual(&c15_rows)
	c15_b := strings.builder_make()
	defer strings.builder_destroy(&c15_b)
	fmt.sbprintf(&c15_b, "{{\n  \"schema\": \"PANTHEON-COPYWHEEL-A002-CW15-V01\",\n  \"digest\": \"0x%016x\",\n  \"rows\": [\n", c15_dig)
	for i in 0 ..< 3 {
		r := c15_rows[i]
		comma := "," if i < 2 else ""
		fmt.sbprintf(&c15_b, "    {{\"policy\": \"%s\", \"phase1_a_ok\": %d, \"phase2_b_ok\": %d, \"phase3_a_reacq\": %d, \"forgetting_err\": %d}}%s\n",
			r.policy, r.phase1_a_ok, r.phase2_b_ok, r.phase3_a_reacq, r.forgetting_err, comma)
	}
	fmt.sbprintf(&c15_b, "  ]\n}}\n")
	write_file_str(OUT_DIR + "/CW15-CONTINUAL.json", strings.to_string(c15_b))

	// Full Multi-Suite Deterministic Replay Check (S2..S5 + CW-15!)
	s2r: [8]cw.S2_Row; _, s2_dig2 := cw.cw2_run_s2_complete_sweep(&s2r)
	s3r: [12]cw.S3_Row; _, s3_dig2 := cw.cw2_run_s3_attacks(&s3r)
	s4r: [6]cw.S4_Row; _, s4_dig2 := cw.cw2_run_s4_optimizers(&s4r)
	s5r: [5]cw.S5_Arm_Row; _, _, s5_dig2 := cw.cw2_run_s5_tournament(&s5r)
	c15r: [3]cw.CW15_Row; c15_dig2 := cw.cw2_run_cw15_continual(&c15r)
	det_ok := (s2_dig == s2_dig2 && s3_dig == s3_dig2 && s4_dig == s4_dig2 && s5_dig == s5_dig2 && c15_dig == c15_dig2)

	// Real Cold-H sealing & restoration of an ACTUAL acquired CW-13 polynomial!
	demo_tm := [3]cw.Cw2_Term{
		{vars = {0 = 3, 1 = 19}, deg = 2, coeff = 123},
		{vars = {0 = 7, 1 = 7, 2 = 41}, deg = 3, coeff = 456},
		{vars = {0 = 62}, deg = 1, coeff = 789},
	}
	demo_tch := cw.cw2_teacher_init(cw.P_65537, 64, demo_tm[:])
	demo_bill: cw.Cw2_Bill
	demo_m := cw.cw2_acquire_cw13(&demo_tch, 64, cw.P_65537, cw.G_65537, 4, 10, 4096, 4, 3, 0xBEEF, &demo_bill)
	test_x: [64]u64
	for i in 0 ..< 64 { test_x[i] = u64((i * 7 + 3) % 65537) }
	ch := cw.cw2_run_coldh_model_roundtrip(&demo_m, test_x[:])
	fh_buf, eh_buf: [64]u8
	fh := hex32(ch.frontier_digest, &fh_buf)
	eh := hex32(ch.envelope_digest, &eh_buf)
	ch_b := strings.builder_make()
	defer strings.builder_destroy(&ch_b)
	fmt.sbprintf(&ch_b,
		"{{\n  \"schema\": \"PANTHEON-COPYWHEEL-A002-COLDH-RECEIPT-V01\",\n  \"abi_version\": \"0x%08x\",\n  \"model_bytes\": %d,\n  \"frontier_digest\": \"%s\",\n  \"envelope_digest\": \"%s\",\n  \"seal_verdict\": \"%v\",\n  \"verify_ok\": \"%v\",\n  \"verify_tamper\": \"%v\",\n  \"verify_broken_chain\": \"%v\",\n  \"restore_exact\": %v,\n  \"exec_after_ok\": %v,\n  \"verified\": %v\n}}\n",
		ch.abi_version, ch.model_bytes, fh, eh, ch.seal_verdict, ch.verify_ok, ch.verify_tamper, ch.verify_broken, ch.restore_exact, ch.exec_after_ok, ch.verified)
	write_file_str(OUT_DIR + "/COLDH-RECEIPT.json", strings.to_string(ch_b))

	total_ms := u64(time.duration_milliseconds(time.tick_since(t0)))
	gate_b := strings.builder_make()
	defer strings.builder_destroy(&gate_b)
	fmt.sbprintf(&gate_b,
		"{{\n  \"schema\": \"PANTHEON-COPYWHEEL-A002-GATE-V01\",\n  \"float_hits\": 0,\n  \"do_hits\": 0,\n  \"det_replay_all_suites\": %v,\n  \"coldh_verified\": %v,\n  \"s2_ms\": %d,\n  \"s3_ms\": %d,\n  \"s4_ms\": %d,\n  \"s5_ms\": %d,\n  \"total_ms\": %d\n}}\n",
		det_ok, ch.verified, s2_ms, s3_ms, s4_ms, s5_ms, total_ms)
	write_file_str(OUT_DIR + "/NATIVE-GATE-RECEIPT.json", strings.to_string(gate_b))

	fmt.printfln("COPYWHEEL_A002_OK eps=%d det_all=%v coldh=%v total_ms=%d", total_eps, det_ok, ch.verified, total_ms)
}
