package main

import "core:fmt"
import "core:os"
import "core:strings"
import p2 "../src"

kind_name :: proc(k: p2.P2_Config_Kind) -> string {
	switch k {
	case .FANO_HYPER:   return "FANO_HYPER"
	case .FANO_DRAWING: return "FANO_DRAWING"
	case .WHEEL_7:      return "WHEEL_7"
	case .RING_7:       return "RING_7"
	case .K7_CEILING:   return "K7_CEILING"
	case .RANDOM_HYP3:  return "RANDOM_HYP3"
	case .RANDOM_REG4:  return "RANDOM_REG4"
	case .FANO_MUTANT:  return "FANO_MUTANT"
	}
	return "UNKNOWN"
}

arm_name :: proc(a: p2.P2_Couple_Arm) -> string {
	switch a {
	case .PLAIN_UNREG:         return "PLAIN_UNREG"
	case .SYNAPTO_ONLY:        return "SYNAPTO_ONLY"
	case .CAP_ONLY:            return "CAP_ONLY"
	case .COUPLED_CAP_SYNAPTO: return "COUPLED_CAP_SYNAPTO"
	}
	return "UNKNOWN"
}

pct :: proc(ok, tot: u64) -> f64 {
	if tot == 0 { return 0.0 }
	return 100.0 * f64(ok) / f64(tot)
}

mae :: proc(s, n: u64) -> f64 {
	if n == 0 { return 0.0 }
	return f64(s) / f64(n)
}

main :: proc() {
	out_path := ""
	for i := 1; i < len(os.args); i += 1 {
		if os.args[i] == "--out" && i + 1 < len(os.args) { out_path = os.args[i + 1]; i += 1 }
	}
	root: u64 = 0x594D_B2F2_0001
	b: strings.Builder
	strings.builder_init(&b)
	defer strings.builder_destroy(&b)

	fmt.sbprint(&b, "{\n  \"schema\": \"symbiogenesis-p2-raw-v1\",\n  \"configs\": [\n")

	fmt.println("=== EXPERIMENT A: Fano PG(2,2) vs 24 Random 7-Node Configs (+ Plastic Rewiring) ===")
	fmt.println("CONFIG       | ID | Edges | Diam | Pairs | PG22 | Stat21 | Plas21 | Rew | NL_Bit  |   MsgB")

	total_cfgs := 0
	rh_cov_sum, rh_stat_sum, rh_plas_sum, rh_rew_sum: u64 = 0, 0, 0, 0
	mt_cov_sum, mt_stat_sum, mt_plas_sum: u64 = 0, 0, 0

	emit_cfg :: proc(b: ^strings.Builder, cfg: ^p2.P2_Config, first: ^bool) {
		if !first^ { fmt.sbprint(b, ",\n") }
		first^ = false
		fmt.sbprint(b, "    {")
		fmt.sbprintf(b, "\"kind\":\"%s\",\"id\":%d,\"edges\":%d,\"diam\":%d,\"pairs_covered\":%d,\"is_fano_pg22\":%v,",
			kind_name(cfg.kind), cfg.id, cfg.edges, cfg.diam, cfg.pairs_covered, cfg.is_fano_pg22)
		fmt.sbprintf(b, "\"static_solved\":%d,\"static_total\":%d,\"plastic_solved\":%d,\"plastic_rewires\":%d,",
			cfg.static_solved, cfg.static_total, cfg.plastic_solved, cfg.plastic_rewires)
		fmt.sbprintf(b, "\"nl_bit_ok\":%d,\"nl_bit_tot\":%d,\"msg_bits\":%d",
			cfg.nl_bit_ok, cfg.nl_bit_tot, cfg.msg_bits)
		fmt.sbprint(b, "}")
	}

	first := true
	print_cfg :: proc(cfg: ^p2.P2_Config) {
		fmt.printf("%-12s | %2d | %5d | %4d | %2d/21 | %-4v | %2d/21  | %2d/21  | %3d | %6.2f%% | %6d\n",
			kind_name(cfg.kind), cfg.id, cfg.edges, cfg.diam, cfg.pairs_covered, cfg.is_fano_pg22,
			cfg.static_solved, cfg.plastic_solved, cfg.plastic_rewires,
			pct(cfg.nl_bit_ok, cfg.nl_bit_tot), (cfg.msg_bits + 7) >> 3)
	}

	// Fixed landmark geometries
	for k in ([]p2.P2_Config_Kind{.FANO_HYPER, .FANO_DRAWING, .WHEEL_7, .RING_7, .K7_CEILING}) {
		cfg: p2.P2_Config
		p2.p2_build_config(&cfg, k, 0, 0xF4A0_0001)
		p2.p2_eval_config_on_all_pairs(&cfg, 0xE111_0001 + u64(k))
		emit_cfg(&b, &cfg, &first)
		print_cfg(&cfg)
		total_cfgs += 1
	}
	// 12 Random 7x3 hypergraphs (exact matched line-size & count vs FANO_HYPER!)
	for i in 0..<p2.P2_RAND_HYP_N {
		cfg: p2.P2_Config
		p2.p2_build_config(&cfg, .RANDOM_HYP3, u16(i), 0xA100_0001 + u64(i) * 997)
		p2.p2_eval_config_on_all_pairs(&cfg, 0xE222_0001 + u64(i) * 131)
		emit_cfg(&b, &cfg, &first)
		if i < 4 { print_cfg(&cfg) }
		rh_cov_sum += u64(cfg.pairs_covered)
		rh_stat_sum += u64(cfg.static_solved)
		rh_plas_sum += u64(cfg.plastic_solved)
		rh_rew_sum += u64(cfg.plastic_rewires)
		total_cfgs += 1
	}
	fmt.printf("RANDOM_HYP3  | x%d avg pairs=%.2f/21 stat=%.2f/21 plas=%.2f/21 rew=%.1f\n",
		p2.P2_RAND_HYP_N,
		f64(rh_cov_sum) / f64(p2.P2_RAND_HYP_N),
		f64(rh_stat_sum) / f64(p2.P2_RAND_HYP_N),
		f64(rh_plas_sum) / f64(p2.P2_RAND_HYP_N),
		f64(rh_rew_sum) / f64(p2.P2_RAND_HYP_N))

	// 8 Random 7-node degree-matched simple graphs
	rr_cov_sum: u64 = 0
	for i in 0..<p2.P2_RAND_REG_N {
		cfg: p2.P2_Config
		p2.p2_build_config(&cfg, .RANDOM_REG4, u16(i), 0xB200_0001 + u64(i) * 773)
		p2.p2_eval_config_on_all_pairs(&cfg, 0xE333_0001 + u64(i) * 101)
		emit_cfg(&b, &cfg, &first)
		rr_cov_sum += u64(cfg.pairs_covered)
		total_cfgs += 1
	}
	fmt.printf("RANDOM_REG4  | x%d avg pairs=%.2f/21 (full-nbrhd cell mask)\n",
		p2.P2_RAND_REG_N, f64(rr_cov_sum) / f64(p2.P2_RAND_REG_N))

	// 4 Fano mutants (1, 2, 3, 4 line perturbations)
	for i in 0..<p2.P2_MUT_N {
		cfg: p2.P2_Config
		p2.p2_build_config(&cfg, .FANO_MUTANT, u16(i), 0xC300_0001 + u64(i) * 521)
		p2.p2_eval_config_on_all_pairs(&cfg, 0xE444_0001 + u64(i) * 97)
		emit_cfg(&b, &cfg, &first)
		print_cfg(&cfg)
		mt_cov_sum += u64(cfg.pairs_covered)
		mt_stat_sum += u64(cfg.static_solved)
		mt_plas_sum += u64(cfg.plastic_solved)
		total_cfgs += 1
	}
	_ = mt_cov_sum; _ = mt_stat_sum; _ = mt_plas_sum

	fmt.sbprint(&b, "\n  ],\n  \"coupled_arms\": [\n")
	fmt.println("\n=== EXPERIMENT B: LIVE Coupled cap-frozen (080) x synaptogenesis-frozen (081) (8 paired seeds) ===")
	fmt.println("ARM                 | A1_End | B1_10% | Ret1_A | Ret_B2 | Ret2_A | CAP_P1 | CAP_P2 | CAP_P3 | PackB | Rev/Wak | Drft | StructB")

	c_first := true
	for ai in 0..<4 {
		arm := p2.P2_Couple_Arm(ai)
		rep := p2.p2_run_coupled_arm(arm, root)
		root = rep.origin_root
		if !c_first { fmt.sbprint(&b, ",\n") }
		c_first = false
		fmt.sbprint(&b, "    {")
		fmt.sbprintf(&b, "\"arm\":\"%s\",\"seeds\":%d,", arm_name(arm), rep.seeds)
		fmt.sbprintf(&b, "\"a1\":[%d,%d],\"b1\":[%d,%d],\"r1\":[%d,%d],\"b2\":[%d,%d],\"r2\":[%d,%d],",
			rep.a1_ok, rep.a1_tot, rep.b1_ok, rep.b1_tot, rep.r1_ok, rep.r1_tot, rep.b2_ok, rep.b2_tot, rep.r2_ok, rep.r2_tot)
		fmt.sbprintf(&b, "\"sg_wakes\":%d,\"sg_births\":%d,", rep.sg_wakes, rep.sg_births)
		fmt.sbprintf(&b, "\"cap_p1\":[%d,%d],\"cap_p2\":[%d,%d],\"cap_p3\":[%d,%d],",
			rep.cap_p1_sum, rep.cap_p1_n, rep.cap_p2_sum, rep.cap_p2_n, rep.cap_p3_sum, rep.cap_p3_n)
		fmt.sbprintf(&b, "\"cap_pack_b_sum\":%d,\"cap_revs\":%d,\"cap_wakes\":%d,\"cap_births\":%d,\"cap_checks\":%d,\"cap_drifts\":%d,",
			rep.cap_pack_b_sum, rep.cap_revs, rep.cap_wakes, rep.cap_births, rep.cap_checks, rep.cap_drifts)
		fmt.sbprintf(&b, "\"sg_struct_b\":%d,\"cap_struct_b\":%d,\"total_struct_b\":%d,\"origin_root\":\"0x%016x\"",
			rep.sg_struct_b, rep.cap_struct_b, rep.total_struct_b, rep.origin_root)
		fmt.sbprint(&b, "}")

		fmt.printf("%-19s | %5.2f%% | %5.2f%% | %5.2f%% | %5.2f%% | %5.2f%% | %6.3f | %6.3f | %6.3f | %5.1f | %3d/%3d | %4d | %7d\n",
			arm_name(arm),
			pct(rep.a1_ok, rep.a1_tot), pct(rep.b1_ok, rep.b1_tot), pct(rep.r1_ok, rep.r1_tot),
			pct(rep.b2_ok, rep.b2_tot), pct(rep.r2_ok, rep.r2_tot),
			mae(rep.cap_p1_sum, rep.cap_p1_n), mae(rep.cap_p2_sum, rep.cap_p2_n), mae(rep.cap_p3_sum, rep.cap_p3_n),
			f64(rep.cap_pack_b_sum) / f64(rep.seeds),
			rep.cap_revs, rep.cap_wakes, rep.cap_drifts, rep.total_struct_b)
	}

	fmt.sbprint(&b, "\n  ],\n")
	fmt.sbprintf(&b, "  \"total_configs\": %d,\n", total_cfgs)
	fmt.sbprintf(&b, "  \"final_receipt_root\": \"0x%016x\"\n", root)
	fmt.sbprint(&b, "}\n")

	fmt.printf("\nFINAL_RECEIPT_ROOT=0x%016x total_configs=%d\n", root, total_cfgs)
	if len(out_path) > 0 {
		err := os.write_entire_file(out_path, transmute([]u8)strings.to_string(b))
		if err != nil { fmt.eprintf("write failed: %v\n", err); os.exit(1) }
		fmt.printf("Wrote %s (%d bytes)\n", out_path, len(strings.to_string(b)))
	}
}
