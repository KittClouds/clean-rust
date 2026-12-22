package main

import "core:fmt"
import "core:math"
import "core:os"
import "core:slice"
import "core:strconv"
import "core:strings"
import "core:time"
import cw "../src"
import abi "../../ocellus_abi_v2"

// ============================================================================
// CLI for copy_wheel_ocellus (a001):
//   --functional <out.json>     Deterministic zero-timestamp receipt (byte-identical double run)
//   --bench <mode> <iters>      Isolated microbench mode for run-cw-g6.ps1
// ============================================================================

@(private)
cli_rng :: #force_inline proc "contextless" (s: ^u64) -> u64 {
	x := s^
	x = x ~ (x >> 12)
	x = x ~ (x << 25)
	x = x ~ (x >> 27)
	s^ = x
	return x * 0x2545_f491_4f6c_dd1d
}

write_functional_receipt :: proc(out_path: string) -> bool {
	b: strings.Builder
	strings.builder_init(&b)
	defer strings.builder_destroy(&b)

	s: u64 = 0x2026_1221_c0de_f001
	fp_k4 := 0
	fp_k16 := 0
	for _ in 0 ..< 2000 {
		rs: [32]u64
		for i in 0 ..< 32 {
			rs[i] = cli_rng(&s) & 1
		}
		if cw.bm_fp_solve(rs[:], 2, 1, 4).verdict == .Playbook_Locked_Fp {
			fp_k4 += 1
		}
		if cw.bm_fp_solve(rs[:], 2, 16).verdict == .Playbook_Locked_Fp {
			fp_k16 += 1
		}
	}

	// Trading price deg-6 + 10^15 denom-7
	price: [20]i128
	c4 := [4]i128{1, 0, -1, 0}
	s4 := [4]i128{0, 1, 0, -1}
	for i in 0 ..< 20 {
		alt: i128 = 1 if (i % 2 == 0) else -1
		price[i] = 50_000 + 7 * i128(i) + 120 * alt + 300 * c4[i % 4] + 200 * s4[i % 4] + (i128(1) << uint(20 - i))
	}
	rp := cw.steal_rational_crt_bm(price[:16], 8, 4)

	p7: i128 = 1
	for _ in 0 ..< 15 {
		p7 *= 7
	}
	s7: [16]i128
	s7[0] = p7; s7[1] = 2 * p7; s7[2] = 5 * p7
	for i := 3; i < 16; i += 1 {
		s7[i] = (3 * s7[i - 1] - s7[i - 2] + 5 * s7[i - 3]) / 7
	}
	r7 := cw.steal_rational_crt_bm(s7[:12], 8, 4)

	// Piton Thief + DP
	thief := cw.make_piton_thief_mealy()
	stolen, q_cnt, _ := cw.lstar_mealy_wmethod(&thief, 2)
	dp, _ := cw.solve_counter_policy_dp(&stolen, 12, cw.fang_piton_reward)
	qt := thief.init_state
	qh := stolen.init_state
	steals := 0
	catches := 0
	payoff: i64 = 0
	for step in 0 ..< 12 {
		a := dp.pi[11 - step][qh]
		o := thief.out[qt][a]
		payoff += cw.fang_piton_reward(a, o)
		if o == 1 {
			steals += 1
		}
		if o == 2 {
			catches += 1
		}
		qt = thief.trans[qt][a]
		qh = stolen.trans[qh][a]
	}

	// Anti-Feint + Cold-H Grimoire
	gr := cw.run_feint_grimoire_protocol("C:/orraea-odin-target/orraea-eyes/copy-wheel-ocellus/a001/cold-h-grimoire")

	// Prony-TLS deterministic test signal
	ysig: [28]f64
	rp_f := 1.0
	for i in 0 ..< 28 {
		ysig[i] = 10.0 * rp_f * math.cos(0.73 * f64(i) + 0.4)
		rp_f *= 0.97
	}
	sp := cw.prony_real_order2_theft(ysig[:], 6, 8.0, 0.15)

	// CBWA + ABI v2
	cg := cw.evaluate_cbwa_counter_gate()
	causal := abi.Causal_Stamp{source_epoch = 4, available_epoch = 4, origin_root = 0xAA}
	action := abi.Probe_Action{probe_cost = 9, is_perturbing = false, consult_region_r = 0x0F}
	abi_r, abi_ok := cw.emit_copy_wheel_receipt(1, 2, rp.verdict, rp.degree, 4, causal, action)

	fmt.sbprintf(&b, "{{\n")
	fmt.sbprintf(&b, "  \"schema\": \"COPY-WHEEL-OCELLUS-A001-FUNCTIONAL-RECEIPT-V01\",\n")
	fmt.sbprintf(&b, "  \"campaign\": \"ginger-kitsune-odin-lab-v01\",\n")
	fmt.sbprintf(&b, "  \"attempt\": \"copy-wheel-ocellus-a001\",\n")
	fmt.sbprintf(&b, "  \"authority\": \"proposed\",\n")
	fmt.sbprintf(&b, "  \"qualification\": \"HOLD\",\n")
	fmt.sbprintf(&b, "  \"g1_bm_fp\": {{\n")
	fmt.sbprintf(&b, "    \"f2_naive_k4_false_locks\": %d,\n", fp_k4)
	fmt.sbprintf(&b, "    \"f2_budget_k16_false_locks\": %d\n", fp_k16)
	fmt.sbprintf(&b, "  }},\n")
	fmt.sbprintf(&b, "  \"g2_crt_bm\": {{\n")
	fmt.sbprintf(&b, "    \"price_degree\": %d, \"price_denom\": %d, \"price_coeffs\": [%d,%d,%d,%d,%d,%d],\n",
		rp.degree, rp.denom, rp.coeffs[0], rp.coeffs[1], rp.coeffs[2], rp.coeffs[3], rp.coeffs[4], rp.coeffs[5])
	fmt.sbprintf(&b, "    \"denom7_degree\": %d, \"denom7_denom\": %d, \"denom7_coeffs\": [%d,%d,%d],\n",
		r7.degree, r7.denom, r7.coeffs[0], r7.coeffs[1], r7.coeffs[2])
	fmt.sbprintf(&b, "    \"max_crt_bits\": %d\n", max(rp.max_crt_bits, r7.max_crt_bits))
	fmt.sbprintf(&b, "  }},\n")
	fmt.sbprintf(&b, "  \"g3_mealy\": {{\n")
	fmt.sbprintf(&b, "    \"piton_stolen_states\": %d, \"piton_queries\": %d,\n", stolen.n_states, q_cnt)
	fmt.sbprintf(&b, "    \"dp_opt_val\": %d, \"replay_payoff\": %d, \"steals\": %d, \"catches\": %d\n",
		dp.opt_val, payoff, steals, catches)
	fmt.sbprintf(&b, "  }},\n")
	fmt.sbprintf(&b, "  \"g4_grimoire_prony\": {{\n")
	fmt.sbprintf(&b, "    \"feint_1_tick\": %d, \"feint_2_tick\": %d,\n", gr.feint_1_tick, gr.feint_2_tick)
	fmt.sbprintf(&b, "    \"fresh_a_len\": %d, \"recall_a_len\": %d,\n", gr.fresh_a_len, gr.recall_a_len)
	fmt.sbprintf(&b, "    \"cold_h_opened\": %v, \"reopen_payload_bytes\": %d,\n", gr.cold_h_opened, gr.reopen_payload_bytes)
	fmt.sbprintf(&b, "    \"chunks_total\": %d, \"chunks_read\": %d, \"chunks_skipped\": %d,\n", gr.chunks_total, gr.chunks_read, gr.chunks_skipped)
	fmt.sbprintf(&b, "    \"lossy_refused\": %v, \"envelope_handoff_ok\": %v,\n", gr.lossy_refused, gr.envelope_handoff_ok)
	fmt.sbprintf(&b, "    \"prony_verdict\": \"%v\", \"prony_r\": %.10f, \"prony_omega\": %.10f, \"prony_snr\": %.4f\n",
		sp.verdict, sp.r_est, sp.omega_est, sp.snr)
	fmt.sbprintf(&b, "  }},\n")
	fmt.sbprintf(&b, "  \"g5_governance\": {{\n")
	fmt.sbprintf(&b, "    \"acquiring_sandbox_allowed\": %v, \"acquiring_commit_blocked\": %v,\n", cg.acquiring_sandbox_allowed, cg.acquiring_commit_blocked)
	fmt.sbprintf(&b, "    \"locked_commit_allowed\": %v, \"locked_secret_blocked\": %v, \"locked_exceeded_blocked\": %v,\n",
		cg.locked_commit_allowed, cg.locked_secret_blocked, cg.locked_exceeded_blocked)
	fmt.sbprintf(&b, "    \"abi_v2_receipt_ok\": %v, \"abi_v2_ocellus_kind\": %d, \"abi_v2_belnap\": \"%v\"\n",
		abi_ok, u8(abi_r.ocellus), abi_r.belnap)
	fmt.sbprintf(&b, "  }}\n")
	fmt.sbprintf(&b, "}}\n")

	err := os.write_entire_file(out_path, transmute([]u8)strings.to_string(b))
	return err == nil
}

run_bench :: proc(mode: string, iters: int) -> bool {
	s64: [32]u64
	for i in 0 ..< 32 {
		s64[i] = u64((i * 7 + 3) % 257)
	}
	price: [16]i128
	c4 := [4]i128{1, 0, -1, 0}
	s4 := [4]i128{0, 1, 0, -1}
	for i in 0 ..< 16 {
		alt: i128 = 1 if (i % 2 == 0) else -1
		price[i] = 50_000 + 7 * i128(i) + 120 * alt + 300 * c4[i % 4] + 200 * s4[i % 4] + (i128(1) << uint(20 - i))
	}
	th := cw.make_piton_thief_mealy()
	ysig: [28]f64
	rp_f := 1.0
	for i in 0 ..< 28 {
		ysig[i] = 10.0 * rp_f * math.cos(0.73 * f64(i) + 0.4)
		rp_f *= 0.97
	}
	samples := make([]f64, iters)
	defer delete(samples)
	sink: u64 = 0
	ops_per_iter := 1

	for i in 0 ..< iters {
		t0 := time.now()
		switch mode {
		case "BM_FP_257":
			ops_per_iter = 200
			for _ in 0 ..< 200 {
				pb := cw.bm_fp_solve(s64[:], 257, 16)
				sink ~= u64(pb.degree)
			}
		case "CRT_BM_PRICE":
			ops_per_iter = 20
			for _ in 0 ..< 20 {
				r := cw.steal_rational_crt_bm(price[:], 8, 4)
				sink ~= u64(r.degree) ~ u64(r.denom)
			}
		case "MEALY_PITON_DP":
			ops_per_iter = 5
			for _ in 0 ..< 5 {
				st, q, _ := cw.lstar_mealy_wmethod(&th, 2)
				dp, _ := cw.solve_counter_policy_dp(&st, 12, cw.fang_piton_reward)
				sink ~= u64(q) ~ u64(dp.opt_val)
			}
		case "PRONY_TLS_O2":
			ops_per_iter = 100
			for _ in 0 ..< 100 {
				sp := cw.prony_real_order2_theft(ysig[:], 6, 8.0, 0.15)
				sink ~= u64(sp.verdict)
			}
		case:
			return false
		}
		dt := time.duration_seconds(time.diff(t0, time.now())) * 1e6 / f64(ops_per_iter)
		samples[i] = dt
	}
	slice.sort(samples)
	fmt.printf("{{\"mode\":\"%s\",\"iters\":%d,\"ops_per_iter\":%d,\"p50_us\":%.4f,\"p95_us\":%.4f,\"p99_us\":%.4f,\"sink\":%d}}\n",
		mode, iters, ops_per_iter, samples[iters / 2], samples[(iters * 95) / 100], samples[(iters * 99) / 100], sink)
	return true
}

main :: proc() {
	if len(os.args) < 3 {
		fmt.eprintln("usage: copy_wheel_ocellus --functional <out.json> | --bench <mode> <iters>")
		os.exit(2)
	}
	if os.args[1] == "--functional" {
		if !write_functional_receipt(os.args[2]) {
			fmt.eprintln("failed to write functional receipt")
			os.exit(1)
		}
		return
	}
	if os.args[1] == "--bench" && len(os.args) >= 4 {
		iters, ok := strconv.parse_int(os.args[3])
		if !ok || iters <= 0 {
			fmt.eprintln("invalid iters")
			os.exit(2)
		}
		if !run_bench(os.args[2], iters) {
			fmt.eprintln("unknown bench mode")
			os.exit(2)
		}
		return
	}
	fmt.eprintln("unknown flag")
	os.exit(2)
}
