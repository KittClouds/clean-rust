package dialectic_ocellus_cli

import "core:fmt"
import "core:os"
import "core:slice"
import "core:strconv"
import "core:strings"
import "core:time"
import abi "../../ocellus_abi"
import di "../src"

xorshift64 :: proc "contextless" (s: ^u64) -> u64 {
	x := s^; x ~= x << 13; x ~= x >> 7; x ~= x << 17; s^ = x; return x
}

write_u128_dec :: proc(b: ^strings.Builder, v: u128) {
	if v == 0 { strings.write_byte(b, '0'); return }
	buf: [40]u8
	pos := 40
	cur := v
	for cur > 0 {
		pos -= 1
		buf[pos] = u8('0' + (cur % 10))
		cur /= 10
	}
	strings.write_string(b, string(buf[pos:]))
}

run_functional :: proc(out_path: string) {
	b: strings.Builder
	strings.builder_init(&b)
	defer strings.builder_destroy(&b)

	strings.write_string(&b, "{\n")
	strings.write_string(&b, "  \"schema\": \"DIALECTIC-OCELLUS-A001-FUNCTIONAL-RECEIPT-V01\",\n")
	strings.write_string(&b, "  \"campaign\": \"ginger-kitsune-odin-lab-v01\",\n")
	strings.write_string(&b, "  \"attempt\": \"dialectic-ocellus-a001\",\n")
	strings.write_string(&b, "  \"authority\": \"proposed\",\n")
	strings.write_string(&b, "  \"qualification\": \"HOLD\",\n")
	fmt.sbprintf(&b, "  \"optic_evidence_bytes\": %d,\n", size_of(di.Optic_Evidence))
	fmt.sbprintf(&b, "  \"proposition_key_bytes\": %d,\n", size_of(di.Proposition_Key))
	fmt.sbprintf(&b, "  \"epicycle_state_bytes\": %d,\n", size_of(di.Epicycle_State))
	fmt.sbprintf(&b, "  \"ocellus_receipt_bytes\": %d,\n", size_of(abi.Ocellus_Receipt))

	// 1. DO-G1: 5,000+ u128 microbit log2 samples (incl. 127-bit near-1 & exact power-of-2)
	seed := u64(0x2026_1220_D1A1_EC71)
	strings.write_string(&b, "  \"log2_samples\": [\n")
	first := true
	for i in 0 ..< 5120 {
		den: u128
		num: u128
		if i == 0 {
			num = (u128(1) << 127) - 1; den = (u128(1) << 127) - 2
		} else if i == 1 {
			num = u128(1) << 120; den = u128(1) << 113
		} else if i < 64 {
			den = u128(1) + u128(xorshift64(&seed) % 1000)
			num = den + u128(1 + (xorshift64(&seed) % 1000))
		} else {
			r_hi := u128(xorshift64(&seed) & 0x7FFF_FFFF_FFFF_FFFF)
			r_lo := u128(xorshift64(&seed))
			a := (r_hi << 64) | r_lo
			s_hi := u128(xorshift64(&seed) & 0x7FFF_FFFF_FFFF_FFFF)
			s_lo := u128(xorshift64(&seed))
			c := (s_hi << 64) | s_lo
			if a == 0 { a = 1 }
			if c == 0 { c = 1 }
			num = max(a, c); den = min(a, c)
		}
		lo, hi, err := di.log2_ratio_microbits_u128(num, den)
		if err != .None { os.exit(1) }
		// Emit every sample for full clean-room mpmath verification (compact? emit 1024 incl. extremes, check all 5120 in loop)
		if i < 512 || i % 10 == 0 {
			if !first { strings.write_string(&b, ",\n") }
			first = false
			strings.write_string(&b, "    [\"")
			write_u128_dec(&b, num); strings.write_string(&b, "\",\"")
			write_u128_dec(&b, den); strings.write_string(&b, "\",")
			fmt.sbprintf(&b, "%d,%d]", lo, hi)
		}
	}
	strings.write_string(&b, "\n  ],\n")
	strings.write_string(&b, "  \"log2_total_evaluated\": 5120,\n")

	// 2. DO-G2: 500 random 3-class destructive ARIADNE trees (exported verbatim for Python oracle!)
	strings.write_string(&b, "  \"ariadne_trees\": [\n")
	for ti in 0 ..< 500 {
		if ti > 0 { strings.write_string(&b, ",\n") }
		n_st := u64(6 + (xorshift64(&seed) % 7)) // 6..12 states
		mask := (u64(1) << n_st) - 1
		cm: [3]u64
		for s := u64(0); s < n_st; s += 1 {
			cl := xorshift64(&seed) % 3
			cm[cl] |= 1 << s
		}
		vs := di.Version_Space_64{mask = mask, class_mask = {0 = cm[0], 1 = cm[1], 2 = cm[2]}, n_states = u8(n_st), n_classes = 3}
		probes: [4]di.Probe_Def
		for p in 0 ..< 4 {
			o0, o1 := u64(0), u64(0)
			for s := u64(0); s < n_st; s += 1 {
				if (xorshift64(&seed) & 1) == 0 { o0 |= 1 << s } else { o1 |= 1 << s }
			}
			dest := u16(xorshift64(&seed) & 0x0F) & ~(u16(1) << u16(p))
			probes[p] = di.Probe_Def{
				outcome_mask = {0 = o0, 1 = o1},
				n_outcomes = 2,
				cost_milli = i64(20 + (xorshift64(&seed) % 180)),
				destroys_mask = dest,
			}
		}
		safe := u16(1 | (xorshift64(&seed) & 0x0F))
		plan := di.ariadne_plan_depth2(vs, probes[:], safe)
		strings.write_byte(&b, '{')
		fmt.sbprintf(&b, "\"n\":%d,\"cm\":[%d,%d,%d],\"safe\":%d,\"probes\":[", n_st, cm[0], cm[1], cm[2], safe)
		for p in 0 ..< 4 {
			if p > 0 { strings.write_byte(&b, ',') }
			fmt.sbprintf(&b, "[%d,%d,%d,%d]", probes[p].outcome_mask[0], probes[p].outcome_mask[1], probes[p].cost_milli, probes[p].destroys_mask)
		}
		fmt.sbprintf(&b, "],\"best_p\":%d,\"d2_net\":%d,\"d2_gain\":%d,\"d1_gain\":%d,\"base_loss\":%d", plan.best_probe, plan.best_d2_net, plan.best_d2_gain, plan.best_d1_gain, plan.base_loss)
		strings.write_byte(&b, '}')
	}
	strings.write_string(&b, "\n  ],\n")

	// 3. DO-G3: 500 random Constellation LP games (m <= 7, D <= 23) exported for clean-room Weak-Duality check!
	strings.write_string(&b, "  \"lp_games\": [\n")
	for gi in 0 ..< 500 {
		if gi > 0 { strings.write_string(&b, ",\n") }
		m := 2 + int(xorshift64(&seed) % 6) // 2..7
		d := 3 + int(xorshift64(&seed) % 21) // 3..23
		mat: [di.MAX_LP_CONSTR][di.MAX_LP_PLAYERS]f64
		for s := 0; s < d; s += 1 {
			for j := 0; j < m; j += 1 {
				mat[s][j] = f64(i64(xorshift64(&seed) % 2001) - 1000) / 1000.0
			}
		}
		lp, err := di.constellation_lp_solve(mat[:d], m)
		if err != .None || !lp.weak_dual_ok { os.exit(1) }
		strings.write_byte(&b, '{')
		fmt.sbprintf(&b, "\"m\":%d,\"d\":%d,\"glo\":%.17g,\"ghi\":%.17g,\"x\":[", m, d, lp.gamma_lo, lp.gamma_hi)
		for j := 0; j < m; j += 1 {
			if j > 0 { strings.write_byte(&b, ',') }
			fmt.sbprintf(&b, "%.17g", lp.x_strategy[j])
		}
		strings.write_string(&b, "],\"y\":[")
		for s := 0; s < d; s += 1 {
			if s > 0 { strings.write_byte(&b, ',') }
			fmt.sbprintf(&b, "%.17g", lp.y_dual[s])
		}
		strings.write_string(&b, "],\"a\":[")
		for s := 0; s < d; s += 1 {
			if s > 0 { strings.write_byte(&b, ',') }
			strings.write_byte(&b, '[')
			for j := 0; j < m; j += 1 {
				if j > 0 { strings.write_byte(&b, ',') }
				fmt.sbprintf(&b, "%.6g", mat[s][j])
			}
			strings.write_byte(&b, ']')
		}
		strings.write_string(&b, "]}")
	}
	strings.write_string(&b, "\n  ],\n")

	// 4. DO-G3 synergy + clone control, CoverageLaw, Transit
	syn := [3][di.MAX_LP_PLAYERS]f64{
		{0 = 0.6,   1 = -0.25, 2 = -0.25, 3 = 0.6},
		{0 = -0.25, 1 = 0.6,   2 = -0.25, 3 = -0.25},
		{0 = -0.25, 1 = -0.25, 2 = 0.6,   3 = -0.25},
	}
	origins := [4]u64{10, 20, 30, 40}
	loo, _ := di.constellation_loo_narcissus(syn[:], origins[:], 4)
	diag_only := u16((1 << 0) | (1 << 4) | (1 << 8))
	cov := di.check_coverage_vs_unique_descent(diag_only, diag_only | (1 << 2))
	dc := di.dcond_verify_4literal_interrogator()

	strings.write_string(&b, "  \"controls\": ")
	strings.write_byte(&b, '{')
	fmt.sbprintf(
		&b,
		"\"syn_glo\":%.17g,\"syn_ghi\":%.17g,\"syn_d0_lo\":%.17g,\"syn_d0_hi\":%.17g,\"clone_dropped\":%v,\"cov_uniq\":%v,\"cov_holds\":%v,\"cov_wit\":[%d,%d],\"dcond_forb\":%d,\"dcond_2\":%d,\"dcond_3\":%d,\"dcond_4\":%d",
		loo.full_gamma_lo, loo.full_gamma_hi, loo.delta_lo[0], loo.delta_hi[0], loo.clone_dropped[3],
		cov.has_unique_descent, cov.coverage_law_holds, cov.witness_row, cov.witness_col,
		dc.forbidden_count, dc.caught_by_2lit_max, dc.caught_by_3lit_max, dc.caught_by_4lit_joint,
	)
	strings.write_string(&b, "},\n")
	strings.write_string(&b, "  \"status\": \"passed\"\n")
	strings.write_string(&b, "}\n")

	if os.write_entire_file_from_bytes(out_path, transmute([]u8)strings.to_string(b)) != nil {
		os.exit(1)
	}
}

run_bench :: proc(mode: string, iters: int) {
	seed := u64(0xCAFE_1234_5678_9ABC)
	syn := [3][di.MAX_LP_PLAYERS]f64{
		{0 = 0.6,   1 = -0.25, 2 = -0.25},
		{0 = -0.25, 1 = 0.6,   2 = -0.25},
		{0 = -0.25, 1 = -0.25, 2 = 0.6},
	}
	vs := di.Version_Space_64{mask = 0xFF, class_mask = {0 = 0x99, 1 = 0x66}, n_states = 8, n_classes = 2}
	probes := [3]di.Probe_Def{
		{outcome_mask = {0 = 0x55, 1 = 0xAA}, n_outcomes = 2, cost_milli = 100},
		{outcome_mask = {0 = 0x33, 1 = 0xCC}, n_outcomes = 2, cost_milli = 100},
		{outcome_mask = {0 = 0x0F, 1 = 0xF0}, n_outcomes = 2, cost_milli = 100},
	}
	id_r: [64]u64
	for i := u64(0); i < 64; i += 1 { id_r[i] = u64(1) << i }
	samples := make([]f64, iters); defer delete(samples)
	sink := u64(0)
	for it in 0 ..< iters {
		t0 := time.tick_now()
		for k in 0 ..< 100 {
			switch mode {
			case "ARIADNE_D2":
				p := di.ariadne_plan_depth2(vs, probes[:], 0b111)
				sink ~= u64(p.best_d2_net)
			case "LP_WEAK_DUAL":
				lp, _ := di.constellation_lp_solve(syn[:], 3)
				sink ~= transmute(u64)lp.gamma_lo
			case "HOLONOMY_64":
				h := di.holonomy_triangle_check(u64(1) << u64(k&63), id_r, id_r, id_r, true, false)
				sink ~= u64(h.status)
			case "LOG2_U128":
				lo, hi, _ := di.log2_ratio_microbits_u128(u128(100000 + u64(k) + xorshift64(&seed)%500), 100000)
				sink ~= lo ~ hi
			case:
				os.exit(2)
			}
		}
		samples[it] = f64(time.duration_nanoseconds(time.tick_since(t0))) / 1000.0
	}
	slice.sort(samples)
	fmt.print("{")
	fmt.printf("\"mode\":\"%s\",\"iters\":%d,\"ops_per_iter\":100,\"p50_us\":%.3f,\"p95_us\":%.3f,\"p99_us\":%.3f,\"sink\":%d",
		mode, iters, samples[len(samples)/2], samples[(len(samples)*95)/100], samples[(len(samples)*99)/100], sink)
	fmt.println("}")
}

main :: proc() {
	args := os.args
	if len(args) >= 3 && args[1] == "--functional" {
		run_functional(args[2]); return
	}
	if len(args) >= 4 && args[1] == "--bench" {
		it, _ := strconv.parse_int(args[3])
		run_bench(args[2], it); return
	}
	os.exit(2)
}
