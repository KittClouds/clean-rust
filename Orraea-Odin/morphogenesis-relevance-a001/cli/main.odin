package main

import "core:fmt"
import "core:os"
import "core:strings"
import mr "../src"

comp_name :: proc(c: mr.Competitor_Kind) -> string {
	switch c {
	case .A001_BASELINE: return "A001_BASELINE"
	case .UNGOV_DREAMER: return "UNGOV_DREAMER"
	case .MORPH_V2:      return "MORPH_V2"
	}
	return "?"
}

regime_name :: proc(r: mr.Regime_Kind) -> string {
	switch r {
	case .R0_CLEAN_SPLICE:     return "R0_SPLICE"
	case .R1_SATISFICE_TRAP:   return "R1_SATISFICE"
	case .R2_AWAKEN_AFTER_B02: return "R2_AWAKEN"
	case .R3_3PHASE_METAMORPH: return "R3_3PHASE"
	case .R4_BYZ_POISON_SWAP:  return "R4_BYZSWAP"
	case .R5_B02_PERMANENT:    return "R5_B02_PERM"
	case .R6_NULL_CONTROL:     return "R6_NULL"
	}
	return "?"
}

op_str :: proc(op: mr.Expr_Op, a, b: u8, allocator := context.allocator) -> string {
	switch op {
	case .OP_NONE:   return strings.clone("DORMANT", allocator)
	case .OP_ID:     return fmt.aprintf("ID(%d)", a, allocator = allocator)
	case .OP_XOR:    return fmt.aprintf("XOR(%d,%d)", a, b, allocator = allocator)
	case .OP_ADD:    return fmt.aprintf("ADD(%d,%d)", a, b, allocator = allocator)
	case .OP_SUB:    return fmt.aprintf("SUB(%d,%d)", a, b, allocator = allocator)
	case .OP_SPLICE: return fmt.aprintf("SPL(%d,%d)", a, b, allocator = allocator)
	}
	return strings.clone("?", allocator)
}

main :: proc() {
	rep := mr.run_morphogenesis_relevance_a001()

	fmt.println("============================================================================")
	fmt.println("MORPHOGENESIS-RELEVANCE-A001 · Live In-Loop Gel & Acquired Anatomy")
	fmt.println("============================================================================")
	fmt.printf("ALL_OK=%v  TOTAL_OPS=%d  ORIGIN_ROOT=0x%016x  POOL=2x%dB=%dB\n",
		rep.all_ok, rep.total_ops, rep.origin_root, rep.arena1.slot_struct_bytes, rep.arena1.slot_struct_bytes * 2)

	fmt.println("\n--- ARENA 1: LIVE 16x16 GEL 4-LEVEL CODEC & GRAMMAR ---")
	fmt.printf("  K=2 Clad rx=%d | K=112 Vein 4-level amps=[%d, %d, %d, %d] | exact=%v | xtalk=%d scars=%d err=%d\n",
		rep.arena1.clad_rx,
		rep.arena1.vein_rx_levels[0], rep.arena1.vein_rx_levels[1],
		rep.arena1.vein_rx_levels[2], rep.arena1.vein_rx_levels[3],
		rep.arena1.vein_codec_exact_ok, rep.arena1.vein_xtalk_max,
		rep.arena1.vein_scars, rep.arena1.gel_max_ledger_err)
	fmt.printf("  Elementary Grammar Size = %d expressions (5 ID + 40 binary {{XOR,ADD,SUB,SPLICE}})\n",
		rep.arena1.n_grammar_cands)

	fmt.println("\n--- ARENA 2: 3 COMPETITORS SUMMARY (ALL RUNNING LIVE 16x16 GEL!) ---")
	for c in 0 ..< 3 {
		s := rep.arena2.summaries[c]
		fmt.printf("  %-14s | Mean=%4d Late=%4d | R1_Sat=%4d R2_Awk=%4d R3_3Ph=%4d | B02=%3d (veins=%d) Null=%3d | gel_err=%d\n",
			comp_name(s.comp), s.mean_real_acc_pm, s.mean_late_acc_pm,
			s.r1_satisfice_late, s.r2_awaken_late, s.r3_metamorph_late,
			s.b02_perm_acc_pm, s.b02_final_veins, s.null_acc_pm, s.max_gel_err)
	}

	fmt.println("\n--- ARENA 2B: PER-REGIME BREAKDOWN (acc / late | MORPH_V2 Anatomy & Gel Ledger) ---")
	for r in 0 ..< 7 {
		r0 := rep.arena2.rows[0*7 + r]
		r1 := rep.arena2.rows[1*7 + r]
		r2 := rep.arena2.rows[2*7 + r]
		fs := op_str(r2.final_op, r2.final_a, r2.final_b)
		defer delete(fs)
		fmt.printf("  %-12s | A001=%4d/%4d | UNGOV=%4d/%4d | MORPH_V2=%4d/%4d | %-9s veins=%d.%02d recl=%d rej=%d gelE=%7d err=%d\n",
			regime_name(mr.Regime_Kind(r)),
			r0.acc_pm, r0.late_acc_pm, r1.acc_pm, r1.late_acc_pm, r2.acc_pm, r2.late_acc_pm,
			fs, r2.mean_veins_x100 / 100, r2.mean_veins_x100 % 100,
			r2.pool_reclaims, r2.dream_rejects, r2.gel_energy_tot, r2.gel_max_err)
	}

	fmt.println("\n--- ARENA 3: HONEST AUTHORITY SEPARATION (SUPERVISED vs UNSUPERVISED) ---")
	for i in 0 ..< 5 {
		a := rep.arena3.rows[i]
		fmt.printf("  TraitorPct=%2d%% | Supervised(trusted feedback)=%4d pm | Unsupervised(zero feedback)=%4d pm\n",
			a.fault_pct, a.supervised_acc_pm, a.unsupervised_acc_pm)
	}

	// ---- Write JSON & CSV Artifacts ----
	out_dir := "C:\\orraea-odin-target\\morphogenesis-relevance-a001"
	os.make_directory(out_dir)

	jb := strings.builder_make()
	defer strings.builder_destroy(&jb)
	strings.write_string(&jb, "{\n")
	fmt.sbprintf(&jb, "  \"campaign\": \"physis-mycelium-v01\",\n")
	fmt.sbprintf(&jb, "  \"attempt\": \"morphogenesis-relevance-a001\",\n")
	fmt.sbprintf(&jb, "  \"standing\": \"proposed\",\n")
	fmt.sbprintf(&jb, "  \"qualification\": \"HOLD\",\n")
	fmt.sbprintf(&jb, "  \"all_ok\": %v,\n", rep.all_ok)
	fmt.sbprintf(&jb, "  \"total_ops\": %d,\n", rep.total_ops)
	fmt.sbprintf(&jb, "  \"origin_root\": \"0x%016x\",\n", rep.origin_root)
	fmt.sbprintf(&jb, "  \"arena1\": {{ \"clad_rx\": %d, \"vein_amps\": [%d,%d,%d,%d], \"codec_ok\": %v, \"xtalk\": %d, \"scars\": %d, \"gel_err\": %d, \"slot_bytes\": %d, \"n_grammar\": %d, \"ok\": %v }},\n",
		rep.arena1.clad_rx, rep.arena1.vein_rx_levels[0], rep.arena1.vein_rx_levels[1],
		rep.arena1.vein_rx_levels[2], rep.arena1.vein_rx_levels[3],
		rep.arena1.vein_codec_exact_ok, rep.arena1.vein_xtalk_max, rep.arena1.vein_scars,
		rep.arena1.gel_max_ledger_err, rep.arena1.slot_struct_bytes, rep.arena1.n_grammar_cands, rep.arena1.ok)
	fmt.sbprintf(&jb, "  \"arena2\": {{ \"a001_mean\": %d, \"ungov_mean\": %d, \"morph_mean\": %d, \"morph_late\": %d, \"r1_sat_a001\": %d, \"r1_sat_morph\": %d, \"r2_awk_a001\": %d, \"r2_awk_morph\": %d, \"r3_reclaims\": %d, \"all_gel_err_zero\": %v, \"ok\": %v }},\n",
		rep.arena2.summaries[0].mean_real_acc_pm, rep.arena2.summaries[1].mean_real_acc_pm,
		rep.arena2.summaries[2].mean_real_acc_pm, rep.arena2.summaries[2].mean_late_acc_pm,
		rep.arena2.summaries[0].r1_satisfice_late, rep.arena2.summaries[2].r1_satisfice_late,
		rep.arena2.summaries[0].r2_awaken_late, rep.arena2.summaries[2].r2_awaken_late,
		rep.arena2.rows[2*7 + 3].pool_reclaims, rep.arena2.all_gel_err_zero, rep.arena2.ok)
	fmt.sbprintf(&jb, "  \"arena3\": {{ \"sup_70\": %d, \"unsup_40\": %d, \"unsup_60\": %d, \"unsup_70\": %d, \"ok\": %v }}\n",
		rep.arena3.rows[4].supervised_acc_pm, rep.arena3.rows[2].unsupervised_acc_pm,
		rep.arena3.rows[3].unsupervised_acc_pm, rep.arena3.rows[4].unsupervised_acc_pm, rep.arena3.ok)
	strings.write_string(&jb, "}\n")
	_ = os.write_entire_file("C:\\orraea-odin-target\\morphogenesis-relevance-a001\\report.json", transmute([]byte)strings.to_string(jb))

	mb := strings.builder_make()
	defer strings.builder_destroy(&mb)
	fmt.sbprintln(&mb, "competitor,regime,acc_pm,late_acc_pm,mean_veins_x100,gel_energy_tot,gel_max_err,gel_scars,vein_grows,vein_regresses,pool_reclaims,dream_rejects,final_expr")
	for i in 0 ..< 21 {
		r := rep.arena2.rows[i]
		fs := op_str(r.final_op, r.final_a, r.final_b)
		defer delete(fs)
		fmt.sbprintf(&mb, "%s,%s,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%s\n",
			comp_name(r.comp), regime_name(r.regime), r.acc_pm, r.late_acc_pm, r.mean_veins_x100,
			r.gel_energy_tot, r.gel_max_err, r.gel_scars, r.vein_grows, r.vein_regresses,
			r.pool_reclaims, r.dream_rejects, fs)
	}
	_ = os.write_entire_file("C:\\orraea-odin-target\\morphogenesis-relevance-a001\\morph21.csv", transmute([]byte)strings.to_string(mb))

	ab := strings.builder_make()
	defer strings.builder_destroy(&ab)
	fmt.sbprintln(&ab, "fault_pct,supervised_acc_pm,unsupervised_acc_pm")
	for i in 0 ..< 5 {
		a := rep.arena3.rows[i]
		fmt.sbprintf(&ab, "%d,%d,%d\n", a.fault_pct, a.supervised_acc_pm, a.unsupervised_acc_pm)
	}
	_ = os.write_entire_file("C:\\orraea-odin-target\\morphogenesis-relevance-a001\\authority5.csv", transmute([]byte)strings.to_string(ab))

	fmt.println("\nWrote report.json, morph21.csv, authority5.csv to C:\\orraea-odin-target\\morphogenesis-relevance-a001\\")
}
