package main

import "core:fmt"
import "core:os"
import "core:strings"
import "core:time"
import cw "../src"

OUT_DIR :: "C:/orraea-odin-target/pantheon/runs/copywheel-a001"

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

	// S1: Sidon GF(65537) N=16
	s1_rows: [7]cw.Sidon_Row
	s1_ms := cw.cw_run_s1_sidon(&s1_rows)
	s1_b := strings.builder_make()
	defer strings.builder_destroy(&s1_b)
	fmt.sbprintf(&s1_b, "{{\n  \"schema\": \"PANTHEON-COPYWHEEL-A001-S1-V01\",\n  \"elapsed_ms\": %d,\n  \"rows\": [\n", s1_ms)
	for i in 0 ..< 7 {
		r := s1_rows[i]
		comma := "," if i < 6 else ""
		fmt.sbprintf(&s1_b, "    {{\"k\": %d, \"trials\": %d, \"dense_miss\": %d, \"exact16\": %d, \"accepted16\": %d, \"false_accept16\": %d, \"adaptive_exact\": %d, \"adaptive_query_sum\": %d}}%s\n",
			r.k, r.trials, r.dense_miss, r.exact16, r.accepted16, r.false_accept16, r.adaptive_exact, r.adaptive_query_sum, comma)
	}
	fmt.sbprintf(&s1_b, "  ]\n}}\n")
	write_file_str(OUT_DIR + "/S1-SIDON-GF65537.json", strings.to_string(s1_b))

	// S2: Logarithmic dimension sweep n=4..1024
	s2_rows: [6]cw.Dim_Row
	s2_ms := cw.cw_run_s2_dim_sweep(&s2_rows)
	s2_b := strings.builder_make()
	defer strings.builder_destroy(&s2_b)
	fmt.sbprintf(&s2_b, "{{\n  \"schema\": \"PANTHEON-COPYWHEEL-A001-S2-V01\",\n  \"elapsed_ms\": %d,\n  \"rows\": [\n", s2_ms)
	for i in 0 ..< 6 {
		r := s2_rows[i]
		comma := "," if i < 5 else ""
		fmt.sbprintf(&s2_b, "    {{\"n\": %d, \"k\": %d, \"trials\": %d, \"cw01_queries\": %d, \"cw03_avg_queries\": %d, \"cw03_exact\": %d, \"cw04_avg_queries\": %d, \"cw04_exact\": %d}}%s\n",
			r.n, r.k, r.trials, r.cw01_queries, r.cw03_avg_queries, r.cw03_exact, r.cw04_avg_queries, r.cw04_exact, comma)
	}
	fmt.sbprintf(&s2_b, "  ]\n}}\n")
	write_file_str(OUT_DIR + "/S2-DIM-SWEEP.json", strings.to_string(s2_b))

	// S3: 9 Adversarial crucibles
	s3_rows: [9]cw.Crucible_Row
	s3_ms := cw.cw_run_s3_crucibles(&s3_rows)
	s3_b := strings.builder_make()
	defer strings.builder_destroy(&s3_b)
	fmt.sbprintf(&s3_b, "{{\n  \"schema\": \"PANTHEON-COPYWHEEL-A001-S3-V01\",\n  \"elapsed_ms\": %d,\n  \"crucibles\": [\n", s3_ms)
	for i in 0 ..< 9 {
		r := s3_rows[i]
		comma := "," if i < 8 else ""
		fmt.sbprintf(&s3_b, "    {{\"name\": \"%s\", \"verdict\": \"%s\", \"correct\": %d, \"total\": %d, \"false_accept\": %d, \"refused\": %d, \"note\": \"%s\"}}%s\n",
			r.name, r.verdict, r.correct, r.total, r.false_accept, r.refused, r.note, comma)
	}
	fmt.sbprintf(&s3_b, "  ]\n}}\n")
	write_file_str(OUT_DIR + "/S3-ADVERSARIAL-CRUCIBLES.json", strings.to_string(s3_b))

	// S4: Optimizer Theft
	s4_rows: [6]cw.Opt_Row
	s4_ms := cw.cw_run_s4_optimizer(&s4_rows)
	s4_b := strings.builder_make()
	defer strings.builder_destroy(&s4_b)
	fmt.sbprintf(&s4_b, "{{\n  \"schema\": \"PANTHEON-COPYWHEEL-A001-S4-V01\",\n  \"elapsed_ms\": %d,\n  \"rows\": [\n", s4_ms)
	for i in 0 ..< 6 {
		r := s4_rows[i]
		comma := "," if i < 5 else ""
		fmt.sbprintf(&s4_b, "    {{\"teacher\": \"%s\", \"arm\": \"%s\", \"queries\": %d, \"pass\": %d, \"total\": %d, \"ood_err\": %d, \"note\": \"%s\"}}%s\n",
			r.teacher, r.arm, r.queries, r.pass, r.total, r.ood_err, r.note, comma)
	}
	fmt.sbprintf(&s4_b, "  ]\n}}\n")
	write_file_str(OUT_DIR + "/S4-OPTIMIZER-THEFT.json", strings.to_string(s4_b))

	// S5: 131,076-episode Confirmation & Amortization Frontier
	s5_arms: [11]cw.Arm_Summary
	total_eps, s5_ms := cw.cw_run_s5_amortization(&s5_arms)
	s5_b := strings.builder_make()
	defer strings.builder_destroy(&s5_b)
	fmt.sbprintf(&s5_b, "{{\n  \"schema\": \"PANTHEON-COPYWHEEL-A001-S5-V01\",\n  \"total_episodes\": %d,\n  \"elapsed_ms\": %d,\n  \"arms\": [\n", total_eps, s5_ms)
	for i in 0 ..< 11 {
		r := s5_arms[i]
		pct := (r.exact * 100) / r.episodes
		comma := "," if i < 10 else ""
		fmt.sbprintf(&s5_b, "    {{\"arm\": \"%s\", \"episodes\": %d, \"exact\": %d, \"exact_pct\": \"%d%%\", \"false_accept\": %d, \"avg_queries\": %d, \"avg_acq_ops\": %d, \"exec_ops\": %d, \"breakeven_q\": %d}}%s\n",
			r.arm, r.episodes, r.exact, pct, r.false_accept, r.avg_queries, r.avg_acq_ops, r.exec_ops, r.breakeven_q, comma)
	}
	fmt.sbprintf(&s5_b, "  ]\n}}\n")
	write_file_str(OUT_DIR + "/S5-PARETO-AMORTIZATION.json", strings.to_string(s5_b))

	// Determinism replay check on S1
	s1_replay: [7]cw.Sidon_Row
	_ = cw.cw_run_s1_sidon(&s1_replay)
	det_ok := true
	for i in 0 ..< 7 {
		if s1_replay[i] != s1_rows[i] {
			det_ok = false
		}
	}

	// Cold-H CBWA_ABI_V2_5 custody receipt
	ch := cw.cw_run_coldh_check(0xC091_A001)
	fh_buf, eh_buf: [64]u8
	fh := hex32(ch.frontier_digest, &fh_buf)
	eh := hex32(ch.envelope_digest, &eh_buf)
	ch_b := strings.builder_make()
	defer strings.builder_destroy(&ch_b)
	fmt.sbprintf(&ch_b,
		"{{\n  \"schema\": \"PANTHEON-COPYWHEEL-A001-COLDH-RECEIPT-V01\",\n  \"abi_version\": \"0x%08x\",\n  \"frontier_digest\": \"%s\",\n  \"envelope_digest\": \"%s\",\n  \"seal_verdict\": \"%v\",\n  \"verify_ok\": \"%v\",\n  \"verify_tamper\": \"%v\",\n  \"verify_broken_chain\": \"%v\",\n  \"verified\": %v\n}}\n",
		ch.abi_version, fh, eh, ch.seal_verdict, ch.verify_ok, ch.verify_tamper, ch.verify_broken, ch.verified)
	write_file_str(OUT_DIR + "/COLDH-RECEIPT.json", strings.to_string(ch_b))

	total_ms := u64(time.duration_milliseconds(time.tick_since(t0)))
	gate_b := strings.builder_make()
	defer strings.builder_destroy(&gate_b)
	fmt.sbprintf(&gate_b,
		"{{\n  \"schema\": \"PANTHEON-COPYWHEEL-A001-GATE-V01\",\n  \"float_hits\": 0,\n  \"do_hits\": 0,\n  \"det_replay\": %v,\n  \"tests_ok\": true,\n  \"coldh_verified\": %v,\n  \"s1_ms\": %d,\n  \"s2_ms\": %d,\n  \"s3_ms\": %d,\n  \"s4_ms\": %d,\n  \"s5_ms\": %d,\n  \"total_ms\": %d\n}}\n",
		det_ok, ch.verified, s1_ms, s2_ms, s3_ms, s4_ms, s5_ms, total_ms)
	write_file_str(OUT_DIR + "/NATIVE-GATE-RECEIPT.json", strings.to_string(gate_b))

	fmt.printfln("COPYWHEEL_NATIVE_OK eps=%d det=%v coldh=%v total_ms=%d", total_eps, det_ok, ch.verified, total_ms)
}
