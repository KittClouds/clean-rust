package main

import "core:fmt"
import "core:os"
import "core:strings"
import me "../src"

w_name :: proc(w: me.Me_World_Id) -> string {
	switch w {
	case .W0_PURE_NOISE:  return "W0_NOISE"
	case .W1_RANK1:       return "W1_RANK1"
	case .W2_XOR_DYADIC:  return "W2_XOR"
	case .W3_CIRCULANT:   return "W3_CIRC"
	case .W4_2ADIC_ULTRA: return "W4_2ADIC"
	case .W5_R1_MASK_2A:  return "W5_R1x2A"
	case .W6_XOR_X_CIRC:  return "W6_XOxCI"
	case .W7_R1_X_XOR:    return "W7_R1xXO"
	case .W8_GEN2_TRIPLE: return "W8_GEN2"
	}
	return "?"
}

a_name :: proc(a: u8) -> string {
	switch a {
	case 0: return "STATIC_4"
	case 1: return "EVO_DENOVO"
	case 2: return "EVO_HERIT"
	}
	return "?"
}

op_name :: proc(op: me.Me_Op) -> string {
	switch op {
	case .PRIMITIVE: return "PRIM"
	case .GATE_SGN:  return "GATE_SGN"
	case .PROMOTE:   return "PROMOTE"
	}
	return "?"
}

pct :: proc(ok, tot: u64) -> f64 {
	if tot == 0 { return 0.0 }
	return 100.0 * f64(ok) / f64(tot)
}

emit_row :: proc(b: ^strings.Builder, r: ^me.Me_Eval_Row, first: ^bool, stage: string) {
	if !first^ { fmt.sbprint(b, ",\n") }
	first^ = false
	fmt.sbprint(b, "    {")
	fmt.sbprintf(b, "\"stage\":\"%s\",\"world\":\"%s\",\"arm\":\"%s\",\"trials\":%d,\"un_ne_ok\":%d,\"un_ne_tot\":%d,\"un_ne_ae\":%d,",
		stage, w_name(r.world), a_name(r.arm_id), r.trials, r.un_ne_ok, r.un_ne_tot, r.un_ne_ae)
	fmt.sbprintf(b, "\"packed_b_sum\":%d,\"births_sum\":%d,\"gen1_sum\":%d,\"gen2_sum\":%d,\"new_sp_sum\":%d,",
		r.packed_b_sum, r.births_sum, r.gen1_sum, r.gen2_sum, r.new_sp_sum)
	fmt.sbprintf(b, "\"cand_evals_sum\":%d,\"fit_prim_calls_sum\":%d,\"mod_em_calls_sum\":%d,\"mdl_score_calls_sum\":%d,\"prim_cell_ops_sum\":%d,",
		r.cand_evals_sum, r.fit_prim_calls_sum, r.mod_em_calls_sum, r.mdl_score_calls_sum, r.prim_cell_ops_sum)
	fmt.sbprintf(b, "\"drifts_sum\":%d,\"rollbacks\":%d,\"rep_rollbacks\":%d,\"rep_full_refusals\":%d,\"rep_final\":%d,\"origin_root\":\"0x%016x\"",
		r.drifts_sum, r.rollbacks, r.rep_rollbacks, r.rep_full_refusals, r.rep_final, r.origin_root)
	fmt.sbprint(b, "}")
	fmt.printf("%-6s | %-8s | %-10s | %6.2f%% | %5.0f | %5.1f | %6.1f | %5.1f | %9.0f | %3d | %2d | %d\n",
		stage, w_name(r.world), a_name(r.arm_id),
		pct(r.un_ne_ok, r.un_ne_tot),
		f64(r.packed_b_sum) / f64(r.trials),
		f64(r.cand_evals_sum) / f64(r.trials),
		f64(r.fit_prim_calls_sum) / f64(r.trials),
		f64(r.mod_em_calls_sum) / f64(r.trials),
		f64(r.prim_cell_ops_sum) / f64(r.trials),
		r.new_sp_sum,
		r.rep_rollbacks,
		r.drifts_sum)
}

main :: proc() {
	out_path := ""
	for i := 1; i < len(os.args); i += 1 {
		if os.args[i] == "--out" && i + 1 < len(os.args) { out_path = os.args[i + 1]; i += 1 }
	}
	root: u64 = 0x4D45_A002_0001
	b: strings.Builder
	strings.builder_init(&b)
	defer strings.builder_destroy(&b)

	fmt.sbprint(&b, "{\n  \"schema\": \"morphogen-evo-a002-raw-v1\",\n  \"seeds\": 12,\n  \"rows\": [\n")
	fmt.println("==========================================================================================================================")
	fmt.println("  MORPHOGEN-EVO-A002 · Atomic Cross-State (org,rep) TX & Exact Primitive Operation Accounting · 12 paired seeds")
	fmt.println("==========================================================================================================================")
	fmt.println("STAGE  | WORLD    | ARM        | UnNEEx% | PackB | CndEv | FitPrm | ModEM | PrimClOps | New | RR | D")

	first := true
	EPOCH1_SALT :: u64(0xE100_0001)
	EPOCH2_SALT :: u64(0xE200_0001)

	for wid in ([]me.Me_World_Id{.W0_PURE_NOISE, .W1_RANK1, .W2_XOR_DYADIC, .W3_CIRCULANT, .W4_2ADIC_ULTRA}) {
		r, _ := me.me_run_row(wid, 1, 1, true, EPOCH1_SALT, nil, root)
		root = r.origin_root
		emit_row(&b, &r, &first, "PRIM")
	}

	evolved_reps: [3]me.Me_Repertoire
	g1_worlds := [3]me.Me_World_Id{.W5_R1_MASK_2A, .W6_XOR_X_CIRC, .W7_R1_X_XOR}
	for wid, wi in g1_worlds {
		rs, _ := me.me_run_row(wid, 0, 0, false, EPOCH1_SALT, nil, root)
		root = rs.origin_root
		emit_row(&b, &rs, &first, "EP1_G1")

		re, rep_e := me.me_run_row(wid, 1, 1, true, EPOCH1_SALT, nil, root)
		root = re.origin_root
		evolved_reps[wi] = rep_e
		emit_row(&b, &re, &first, "EP1_G1")

		rh_s, _ := me.me_run_row(wid, 0, 0, false, EPOCH2_SALT, nil, root)
		root = rh_s.origin_root
		emit_row(&b, &rh_s, &first, "EP2_TR")

		rh_dn, _ := me.me_run_row(wid, 1, 1, true, EPOCH2_SALT, nil, root)
		root = rh_dn.origin_root
		emit_row(&b, &rh_dn, &first, "EP2_TR")

		rh_ht, _ := me.me_run_row(wid, 2, 1, false, EPOCH2_SALT, &rep_e, root)
		root = rh_ht.origin_root
		emit_row(&b, &rh_ht, &first, "EP2_TR")
	}

	r8_s, _ := me.me_run_row(.W8_GEN2_TRIPLE, 0, 0, false, EPOCH1_SALT, nil, root)
	root = r8_s.origin_root
	emit_row(&b, &r8_s, &first, "GEN2")

	r8_g1, _ := me.me_run_row(.W8_GEN2_TRIPLE, 1, 1, true, EPOCH1_SALT, nil, root)
	root = r8_g1.origin_root
	emit_row(&b, &r8_g1, &first, "GEN2")

	r8_g2, rep_g2 := me.me_run_row(.W8_GEN2_TRIPLE, 2, 2, true, EPOCH1_SALT, &evolved_reps[0], root)
	root = r8_g2.origin_root
	emit_row(&b, &r8_g2, &first, "GEN2")

	fmt.sbprint(&b, "\n  ],\n  \"evolved_genes\": [\n")
	fmt.println("\n=== EVOLVED HERITABLE REPERTOIRE GENES ===")
	g_first := true
	emit_rep :: proc(b: ^strings.Builder, label: string, rep: ^me.Me_Repertoire, g_first: ^bool) {
		for gi in u8(4)..<rep.count {
			g := rep.genes[gi]
			if !g.active { continue }
			if !g_first^ { fmt.sbprint(b, ",\n") }
			g_first^ = false
			fmt.sbprint(b, "    {")
			fmt.sbprintf(b, "\"source\":\"%s\",\"idx\":%d,\"gen\":%d,\"op\":\"%s\",\"p1\":%d,\"p2\":%d,\"pack_b\":%d}",
				label, gi, g.gen, op_name(g.op), g.p1, g.p2, g.pack_b)
			fmt.printf("  %-12s gene[%d] gen=%d %s(p1=%d, p2=%d) pack=%d B\n", label, gi, g.gen, op_name(g.op), g.p1, g.p2, g.pack_b)
		}
	}
	emit_rep(&b, "W5_R1x2A", &evolved_reps[0], &g_first)
	emit_rep(&b, "W6_XOxCI", &evolved_reps[1], &g_first)
	emit_rep(&b, "W7_R1xXO", &evolved_reps[2], &g_first)
	emit_rep(&b, "W8_GEN2",  &rep_g2,          &g_first)
	if r8_g2.has_gen2_sample {
		g := r8_g2.gen2_sample
		if !g_first { fmt.sbprint(&b, ",\n") }
		g_first = false
		fmt.sbprint(&b, "    {")
		fmt.sbprintf(&b, "\"source\":\"W8_GEN2_SAMP\",\"idx\":%d,\"gen\":%d,\"op\":\"%s\",\"p1\":%d,\"p2\":%d,\"pack_b\":%d}",
			r8_g2.gen2_sample_idx, g.gen, op_name(g.op), g.p1, g.p2, g.pack_b)
		fmt.printf("  %-12s gene[%d] gen=%d %s(p1=%d, p2=%d) pack=%d B\n", "W8_GEN2_SAMP", r8_g2.gen2_sample_idx, g.gen, op_name(g.op), g.p1, g.p2, g.pack_b)
	}

	fmt.sbprint(&b, "\n  ],\n")
	fmt.sbprintf(&b, "  \"final_receipt_root\": \"0x%016x\"\n", root)
	fmt.sbprint(&b, "}\n")
	fmt.printf("\nFINAL_RECEIPT_ROOT=0x%016x\n", root)
	if len(out_path) > 0 {
		err := os.write_entire_file(out_path, transmute([]u8)strings.to_string(b))
		if err != nil { fmt.eprintf("write failed: %v\n", err); os.exit(1) }
		fmt.printf("Wrote %s (%d bytes)\n", out_path, len(strings.to_string(b)))
	}
}
