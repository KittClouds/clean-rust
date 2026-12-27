package main

import "core:fmt"
import "core:os"
import "core:strings"
import m2 "../src"

comp_name :: proc(c: m2.M2_Comp) -> string {
	switch c {
	case .VIRGIN_D1_ONLY: return "VIRGIN_D1"
	case .NO_FOSSIL_V3:   return "NO_FOSSIL_V3"
	case .MORPH_V3:       return "MORPH_V3"
	}
	return "?"
}

regime_name :: proc(r: m2.M2_Regime) -> string {
	switch r {
	case .R0_ABCA_INHERIT:   return "R0_ABCA_INH"
	case .R1_DEPTH2_MODULAR: return "R1_D2_MOD"
	case .R2_DEPTH2_3WAY:    return "R2_D2_3WAY"
	case .R3_SATISFICE_AWK:  return "R3_SAT_AWK"
	case .R4_B02_PERMANENT:  return "R4_B02_PERM"
	case .R5_NULL_CONTROL:   return "R5_NULL"
	}
	return "?"
}

op_short :: proc(op: m2.Expr_Op) -> string {
	switch op {
	case .OP_NONE:    return "NONE"
	case .OP_ID:      return "ID"
	case .OP_XOR:     return "XOR"
	case .OP_ADD:     return "ADD"
	case .OP_SUB:     return "SUB"
	case .OP_SPLICE:  return "SPL"
	case .OP_NEG_XOR: return "NXOR"
	}
	return "?"
}

expr_str :: proc(e: m2.Expr_Spec, allocator := context.allocator) -> string {
	if e.depth == 0 { return strings.clone("DORMANT", allocator) }
	if e.depth == 1 {
		if e.op1 == .OP_ID { return fmt.aprintf("ID(%d)", e.a, allocator = allocator) }
		a_s := "S0" if e.a == m2.M2_N_SIGNALS else fmt.aprintf("%d", e.a, allocator = allocator)
		b_s := "S0" if e.b == m2.M2_N_SIGNALS else fmt.aprintf("%d", e.b, allocator = allocator)
		return fmt.aprintf("%s(%s,%s)", op_short(e.op1), a_s, b_s, allocator = allocator)
	}
	return fmt.aprintf("%s(%s(%d,%d),%d)", op_short(e.op2), op_short(e.op1), e.a, e.b, e.c, allocator = allocator)
}

parole_name :: proc(s: m2.Parole_Scenario) -> string {
	switch s {
	case .S0_PERM_70PCT:    return "S0_PERM_70PCT"
	case .S1_REHAB_HEALTHY: return "S1_REHAB_HEALTHY"
	case .S2_PAROLE_GAMERS: return "S2_PAROLE_GAMERS"
	}
	return "?"
}

main :: proc() {
	rep := m2.run_morphogenesis_relevance_a002()

	fmt.println("============================================================================")
	fmt.println("MORPHOGENESIS-RELEVANCE-A002 · Fossil Inheritance, Depth-2, Dioscuri & Parole")
	fmt.println("============================================================================")
	fmt.printf("ALL_OK=%v  TOTAL_OPS=%d  ORIGIN_ROOT=0x%016x\n",
		rep.all_ok, rep.total_ops, rep.origin_root)

	fmt.println("\n--- ARENA 1: DIOSCURI EXACT PARTITION COMPRESSION & HONEST MEMORY LEDGER ---")
	fmt.printf("  Live Gel : K=2 clad=%d | K=112 amps=[%d,%d,%d,%d] exact=%v err=%d\n",
		rep.arena1.clad_rx, rep.arena1.vein_rx_levels[0], rep.arena1.vein_rx_levels[1],
		rep.arena1.vein_rx_levels[2], rep.arena1.vein_rx_levels[3],
		rep.arena1.vein_codec_exact_ok, rep.arena1.gel_max_ledger_err)
	fmt.printf("  Dioscuri D1 (5 ch): %d raw -> %d canonical classes (-%d.%d%% pruned!)\n",
		rep.arena1.d1_raw_count, rep.arena1.d1_canon_count, rep.arena1.d1_saved_pm / 10, rep.arena1.d1_saved_pm % 10)
	fmt.printf("  Dioscuri D2 (3-var u128): %d raw -> %d canonical classes (-%d.%d%% pruned!)\n",
		rep.arena1.d2_raw_3var_count, rep.arena1.d2_canon_3var_count, rep.arena1.d2_saved_pm / 10, rep.arena1.d2_saved_pm % 10)
	fmt.printf("  HONEST MEMORY LEDGER: ActivePool=%d B | FossilArchive=%d B | DreamCourt=%d B | GelLattice=%d B | TOTAL=%d B\n",
		rep.arena1.mem.active_pool_bytes, rep.arena1.mem.fossil_bytes,
		rep.arena1.mem.dream_court_bytes, rep.arena1.mem.gel_lattice_bytes, rep.arena1.mem.total_org_bytes)

	fmt.println("\n--- ARENA 2: LIVE 16x16 GEL MORPHOGENESIS V3 (FROZEN 2-STAGE SEALED HOLDOUT) ---")
	for r in 0 ..< 6 {
		r0 := rep.arena2.rows[0*6 + r]
		r1 := rep.arena2.rows[1*6 + r]
		r2 := rep.arena2.rows[2*6 + r]
		es := expr_str(r2.final_expr)
		fmt.printf("  %-12s | D1=%4d/%4d | NoFos=%4d/%4d | MORPH_V3=%4d/%4d | %-14s recl=%d fos=%d rej=%d err=%d\n",
			regime_name(m2.M2_Regime(r)),
			r0.acc_pm, r0.late_acc_pm, r1.acc_pm, r1.late_acc_pm, r2.acc_pm, r2.late_acc_pm,
			es, r2.pool_reclaims, r2.fossil_hits, r2.sealed_rejects, r2.gel_max_err)
	}
	nf0 := rep.arena2.rows[1*6 + 0]
	mv0 := rep.arena2.rows[2*6 + 0]
	fmt.printf("  A->B->C->A PHASE-4 INHERITANCE: NO_FOSSIL_V3 acc=%d gelE=%d vs MORPH_V3 acc=%d (%+d) gelE=%d (-%d.%d%% energy!)\n",
		nf0.phase4_acc_pm, nf0.phase4_gel_energy, mv0.phase4_acc_pm, rep.arena2.abca_fossil_acc_gain,
		mv0.phase4_gel_energy, rep.arena2.abca_fossil_e_saved_pm / 10, rep.arena2.abca_fossil_e_saved_pm % 10)

	fmt.println("\n--- ARENA 3: JESTER'S PAROLE BOARD (NON-ABSORBING AUTHORITY + BACKOFF) ---")
	for i in 0 ..< 3 {
		p := rep.arena3.rows[i]
		fmt.printf("  %-17s | Absorbing=%4d/%4d | PAROLE_BOARD=%4d/%4d | rehab=%d re_rev=%d\n",
			parole_name(p.scenario), p.absorbing_all_pm, p.absorbing_late_pm,
			p.parole_all_pm, p.parole_late_pm, p.rehabilitated_cnt, p.re_revoked_cnt)
	}

	fmt.println("\n--- ARENA 4: 64-SEED FALSE-DISCOVERY AUDIT (32 B02 + 32 NULL) ---")
	fmt.printf("  Prequential 1-Stage (select-of-%d) : FalsePos=%2d/64 | MeanBestHits=%d.%02d / 16 (selection optimism!)\n",
		rep.arena1.d1_canon_count, rep.arena4.preq_1stage_false_pos,
		rep.arena4.preq_mean_best_hits / 100, rep.arena4.preq_mean_best_hits % 100)
	fmt.printf("  Frozen 2-Stage Sealed Qualification: FalsePos=%2d/64 | MeanQualHits=%d.%02d / 16 (unbiased!)\n",
		rep.arena4.sealed_2stage_false_pos,
		rep.arena4.sealed_mean_qual_hits / 100, rep.arena4.sealed_mean_qual_hits % 100)

	// ---- Write JSON & CSV Artifacts ----
	out_dir := "C:\\orraea-odin-target\\morphogenesis-relevance-a002"
	os.make_directory(out_dir)

	jb := strings.builder_make()
	defer strings.builder_destroy(&jb)
	strings.write_string(&jb, "{\n")
	fmt.sbprintf(&jb, "  \"campaign\": \"physis-mycelium-v01\",\n")
	fmt.sbprintf(&jb, "  \"attempt\": \"morphogenesis-relevance-a002\",\n")
	fmt.sbprintf(&jb, "  \"standing\": \"proposed\",\n")
	fmt.sbprintf(&jb, "  \"qualification\": \"HOLD\",\n")
	fmt.sbprintf(&jb, "  \"all_ok\": %v,\n", rep.all_ok)
	fmt.sbprintf(&jb, "  \"total_ops\": %d,\n", rep.total_ops)
	fmt.sbprintf(&jb, "  \"origin_root\": \"0x%016x\",\n", rep.origin_root)
	fmt.sbprintf(&jb, "  \"arena1\": {{ \"vein_amps\": [%d,%d,%d,%d], \"gel_err\": %d, \"d1_raw\": %d, \"d1_canon\": %d, \"d2_raw\": %d, \"d2_canon\": %d, \"mem\": {{ \"pool\": %d, \"fossil\": %d, \"dream\": %d, \"gel\": %d, \"total\": %d }}, \"ok\": %v }},\n",
		rep.arena1.vein_rx_levels[0], rep.arena1.vein_rx_levels[1], rep.arena1.vein_rx_levels[2], rep.arena1.vein_rx_levels[3],
		rep.arena1.gel_max_ledger_err, rep.arena1.d1_raw_count, rep.arena1.d1_canon_count,
		rep.arena1.d2_raw_3var_count, rep.arena1.d2_canon_3var_count,
		rep.arena1.mem.active_pool_bytes, rep.arena1.mem.fossil_bytes,
		rep.arena1.mem.dream_court_bytes, rep.arena1.mem.gel_lattice_bytes, rep.arena1.mem.total_org_bytes, rep.arena1.ok)
	fmt.sbprintf(&jb, "  \"arena2\": {{ \"abca_acc_gain\": %d, \"abca_e_saved_pm\": %d, \"d2_mod_ok\": %v, \"d2_3way_ok\": %v, \"sat_awk_ok\": %v, \"gel_err_zero\": %v, \"ok\": %v }},\n",
		rep.arena2.abca_fossil_acc_gain, rep.arena2.abca_fossil_e_saved_pm,
		rep.arena2.depth2_modular_ok, rep.arena2.depth2_3way_ok, rep.arena2.satisfice_awaken_ok,
		rep.arena2.all_gel_err_zero, rep.arena2.ok)
	fmt.sbprintf(&jb, "  \"arena3\": {{ \"s1_abs_late\": %d, \"s1_par_late\": %d, \"s2_par_late\": %d, \"ok\": %v }},\n",
		rep.arena3.rows[1].absorbing_late_pm, rep.arena3.rows[1].parole_late_pm, rep.arena3.rows[2].parole_late_pm, rep.arena3.ok)
	fmt.sbprintf(&jb, "  \"arena4\": {{ \"preq_fp\": %d, \"preq_mean_x100\": %d, \"sealed_fp\": %d, \"sealed_mean_x100\": %d, \"ok\": %v }}\n",
		rep.arena4.preq_1stage_false_pos, rep.arena4.preq_mean_best_hits,
		rep.arena4.sealed_2stage_false_pos, rep.arena4.sealed_mean_qual_hits, rep.arena4.ok)
	strings.write_string(&jb, "}\n")
	_ = os.write_entire_file("C:\\orraea-odin-target\\morphogenesis-relevance-a002\\report.json", transmute([]byte)strings.to_string(jb))

	m2b := strings.builder_make()
	defer strings.builder_destroy(&m2b)
	fmt.sbprintln(&m2b, "competitor,regime,acc_pm,late_acc_pm,phase4_acc_pm,phase4_gel_energy,gel_energy_tot,gel_max_err,pool_reclaims,fossil_hits,sealed_rejects,final_expr")
	for i in 0 ..< 18 {
		r := rep.arena2.rows[i]
		es := expr_str(r.final_expr)
		fmt.sbprintf(&m2b, "%s,%s,%d,%d,%d,%d,%d,%d,%d,%d,%d,%s\n",
			comp_name(r.comp), regime_name(r.regime), r.acc_pm, r.late_acc_pm, r.phase4_acc_pm,
			r.phase4_gel_energy, r.gel_energy_tot, r.gel_max_err, r.pool_reclaims, r.fossil_hits, r.sealed_rejects, es)
	}
	_ = os.write_entire_file("C:\\orraea-odin-target\\morphogenesis-relevance-a002\\morph_v3_18.csv", transmute([]byte)strings.to_string(m2b))

	pb := strings.builder_make()
	defer strings.builder_destroy(&pb)
	fmt.sbprintln(&pb, "scenario,absorbing_all_pm,absorbing_late_pm,parole_all_pm,parole_late_pm,rehabilitated_cnt,re_revoked_cnt")
	for i in 0 ..< 3 {
		p := rep.arena3.rows[i]
		fmt.sbprintf(&pb, "%s,%d,%d,%d,%d,%d,%d\n",
			parole_name(p.scenario), p.absorbing_all_pm, p.absorbing_late_pm,
			p.parole_all_pm, p.parole_late_pm, p.rehabilitated_cnt, p.re_revoked_cnt)
	}
	_ = os.write_entire_file("C:\\orraea-odin-target\\morphogenesis-relevance-a002\\parole3.csv", transmute([]byte)strings.to_string(pb))

	fmt.println("\nWrote report.json, morph_v3_18.csv, parole3.csv to C:\\orraea-odin-target\\morphogenesis-relevance-a002\\")
}
