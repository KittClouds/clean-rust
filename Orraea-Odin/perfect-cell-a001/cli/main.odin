package main

import "core:fmt"
import "core:os"
import "core:strings"
import pc "../src"

comp_name :: proc(c: pc.Competitor_Kind) -> string {
	switch c {
	case .IMPERFECT_CELL:    return "IMPERFECT_V3"
	case .SEMI_PERFECT_CELL: return "SEMIPERF_ALL7"
	case .CAPLESS_MAVERICK:  return "CAPLESS_C42"
	case .PERFECT_CELL:      return "PERFECT_V4"
	}
	return "?"
}

regime_name :: proc(r: pc.Regime_Kind) -> string {
	switch r {
	case .R0_CLEAN:       return "R0_CLEAN"
	case .R1_STORM_2BIT:  return "R1_STORM"
	case .R2_CRATER_CUT:  return "R2_CRATER"
	case .R3_LAG_Q8:      return "R3_LAG_Q8"
	case .R4_FAMINE_2K:   return "R4_FAMINE"
	case .R5_CAP_DECAP:   return "R5_DECAP"
	case .R6_BYZ_POISON:  return "R6_POISON"
	case .R7_FAST_SHIFT:  return "R7_SHIFT"
	case .R8_SWAP_DECOY:  return "R8_SWAP"
	case .R9_JOINT_XOR:   return "R9_JNTXOR"
	case .R10_COSMIC_RAY: return "R10_COSMIC"
	case .R11_B02_WALL:   return "R11_B02"
	case .R12_NULL:       return "R12_NULL"
	}
	return "?"
}

ablation_name :: proc(a: pc.Ablation_Kind) -> string {
	switch a {
	case .FULL_PERFECT:     return "FULL_PERFECT"
	case .NO_VASCULAR_VEIN: return "-VASCULAR_VEIN"
	case .NO_SELECTIVE_MEM: return "-SELECTIVE_MEM"
	case .NO_STAGE2_XOR:    return "-STAGE2_XOR"
	case .NO_CROWN_SHADOW:  return "-CROWN_SHADOW"
	case .NO_Q8_PHASE_TAG:  return "-Q8_PHASE_TAG"
	case .NO_NUCLEUS_SCRUB: return "-NUCLEUS_SCRUB"
	}
	return "?"
}

main :: proc() {
	rep := pc.run_perfect_cell_a001()

	fmt.println("============================================================================")
	fmt.println("PERFECT-CELL-A001 · GOO-V4 / GMN-2 (THE CELL GAMES)")
	fmt.println("============================================================================")
	fmt.printf("ALL_OK=%v  TOTAL_OPS=%d  ORIGIN_ROOT=0x%016x  CORE_BYTES(N=64)=%d B\n",
		rep.all_ok, rep.total_ops, rep.origin_root, rep.arena1.core_struct_bytes)

	fmt.println("\n--- ARENA 1: FIRST-PRINCIPLES KERNELS (BIPHASIC GEL, VEIN, NUCLEUS TMR) ---")
	fmt.printf("  Biphasic Gel: clad_xtalk=%d (sep=1) | soft_rx=%d scars=%d | cryst=%d/3 -> regress=%d/3 | err=%d neg=%d\n",
		rep.arena1.clad_xtalk_rx, rep.arena1.soft_gel_rx, rep.arena1.soft_gel_scars,
		rep.arena1.vein_crystallized, rep.arena1.vein_regressed, rep.arena1.gel_max_ledger_err, rep.arena1.gel_neg_clamps)
	fmt.printf("  Vascular Vein: Tub base=%d -> GTP-shield=%d | RULE_BEST=%v | Chiralia 12/16=%d | Q8=%v | Decoy lag2=%d pm\n",
		rep.arena1.tub_base_storm_pm, rep.arena1.tub_shield_storm_pm, rep.arena1.tub_rule_best_ok,
		rep.arena1.chiralia_detour_pm, rep.arena1.q8_braid_ok, rep.arena1.luz_decoy_lag2_pm)
	fmt.printf("  Cell Nucleus : 1-bit cosmic-ray scrubs=%d/64 | honest 2-copy TMR limit=%v\n",
		rep.arena1.nucleus_1bit_fixed, rep.arena1.nucleus_2bit_caught)

	fmt.println("\n--- ARENA 2: THE CELL GAMES SUMMARY (11 REAL REGIMES R0..R10 + B02 + NULL) ---")
	for c in 0 ..< 4 {
		s := rep.arena2.summaries[c]
		fmt.printf("  %-14s | MeanAcc=%4d Late=%4d | Open=%2d.%02d | E=%4d Eff=%4d | B02=%3d (open=%d.%02d) | Null=%3d\n",
			comp_name(s.comp), s.mean_real_acc_pm, s.mean_late_acc_pm,
			s.mean_open_ch_x100 / 100, s.mean_open_ch_x100 % 100,
			s.mean_energy, s.mean_pareto_eff,
			s.b02_wall_acc_pm, s.b02_open_ch_x100 / 100, s.b02_open_ch_x100 % 100, s.null_acc_pm)
	}

	fmt.println("\n--- ARENA 2B: PER-REGIME CELL GAMES SCOREBOARD (acc / late) ---")
	fmt.println("  REGIME      | IMPERFECT_V3 | SEMIPERF_ALL7 | CAPLESS_C42  | PERFECT_V4   | Perfect Extra")
	for r in 0 ..< 13 {
		r0 := rep.arena2.rows[0*13 + r]
		r1 := rep.arena2.rows[1*13 + r]
		r2 := rep.arena2.rows[2*13 + r]
		r3 := rep.arena2.rows[3*13 + r]
		fmt.printf("  %-11s | %4d / %4d  | %4d / %4d   | %4d / %4d  | %4d / %4d  | open=%d.%02d molt=%d fix=%d ag=%d\n",
			regime_name(pc.Regime_Kind(r)),
			r0.acc_pm, r0.late_acc_pm, r1.acc_pm, r1.late_acc_pm, r2.acc_pm, r2.late_acc_pm, r3.acc_pm, r3.late_acc_pm,
			r3.open_ch_x100 / 100, r3.open_ch_x100 % 100, r3.molt_count, r3.nucleus_fixes, r3.anchor_gen)
	}

	fmt.println("\n--- ARENA 3: CLEAN-ROOM ABLATION AUDIT (ZERO DEAD WEIGHT PROOF) ---")
	for a in 0 ..< 7 {
		ar := rep.arena3.rows[a]
		fmt.printf("  %-15s | Mean=%4d (d=%+4d) | WorstHit=%-10s (%+4d) | E=%4d Eff=%4d\n",
			ablation_name(ar.ablation), ar.mean_real_acc_pm, ar.delta_vs_full,
			regime_name(ar.worst_hit_regime), ar.worst_hit_delta, ar.mean_energy, ar.mean_pareto_eff)
	}

	fmt.println("\n--- ARENA 4: FAULT-TOLERANT SCALING (N=7..64 x 0%..70% DESTRUCTION+TRAITORS) ---")
	fmt.printf("  LINEAR_OPS_OK=%v (N=16 ops=%d -> N=64 ops=%d, exact 4x)\n",
		rep.arena4.linear_ops_ok, rep.arena4.rows[5].ops_per_tick, rep.arena4.rows[15].ops_per_tick)
	for i in 0 ..< 20 {
		sr := rep.arena4.rows[i]
		if sr.fault_pct == 0 || sr.fault_pct == 40 || sr.fault_pct == 60 || sr.fault_pct == 70 {
			fmt.printf("  N=%2d fault=%2d%% | bytes=%4d ops/t=%3d | Imperf=%4d SemiPerf=%4d PERFECT=%4d\n",
				sr.n_organs, sr.fault_pct, sr.core_bytes, sr.ops_per_tick,
				sr.imperfect_acc_pm, sr.semiperf_acc_pm, sr.perfect_acc_pm)
		}
	}

	// ---- Write JSON & CSV Artifacts ----
	out_dir := "C:\\orraea-odin-target\\perfect-cell-a001"
	os.make_directory(out_dir)

	jb := strings.builder_make()
	defer strings.builder_destroy(&jb)
	strings.write_string(&jb, "{\n")
	fmt.sbprintf(&jb, "  \"campaign\": \"physis-mycelium-v01\",\n")
	fmt.sbprintf(&jb, "  \"attempt\": \"perfect-cell-a001\",\n")
	fmt.sbprintf(&jb, "  \"standing\": \"proposed\",\n")
	fmt.sbprintf(&jb, "  \"qualification\": \"HOLD\",\n")
	fmt.sbprintf(&jb, "  \"all_ok\": %v,\n", rep.all_ok)
	fmt.sbprintf(&jb, "  \"total_ops\": %d,\n", rep.total_ops)
	fmt.sbprintf(&jb, "  \"origin_root\": \"0x%016x\",\n", rep.origin_root)
	fmt.sbprintf(&jb, "  \"arena1\": {{ \"clad_xtalk\": %d, \"soft_rx\": %d, \"scars\": %d, \"cryst\": %d, \"regress\": %d, \"gel_err\": %d, \"tub_base\": %d, \"tub_shield\": %d, \"chiralia\": %d, \"decoy_lag2\": %d, \"nuc_1bit\": %d, \"nuc_2bit_limit\": %v, \"core_bytes\": %d, \"ok\": %v }},\n",
		rep.arena1.clad_xtalk_rx, rep.arena1.soft_gel_rx, rep.arena1.soft_gel_scars,
		rep.arena1.vein_crystallized, rep.arena1.vein_regressed, rep.arena1.gel_max_ledger_err,
		rep.arena1.tub_base_storm_pm, rep.arena1.tub_shield_storm_pm, rep.arena1.chiralia_detour_pm,
		rep.arena1.luz_decoy_lag2_pm, rep.arena1.nucleus_1bit_fixed, rep.arena1.nucleus_2bit_caught,
		rep.arena1.core_struct_bytes, rep.arena1.ok)
	fmt.sbprintf(&jb, "  \"arena2\": {{ \"imperfect_mean\": %d, \"semiperf_mean\": %d, \"maverick_mean\": %d, \"perfect_mean\": %d, \"perfect_late\": %d, \"perfect_eff\": %d, \"semiperf_eff\": %d, \"b02_holds\": %v, \"null_ok\": %v, \"ok\": %v }},\n",
		rep.arena2.summaries[0].mean_real_acc_pm, rep.arena2.summaries[1].mean_real_acc_pm,
		rep.arena2.summaries[2].mean_real_acc_pm, rep.arena2.summaries[3].mean_real_acc_pm,
		rep.arena2.summaries[3].mean_late_acc_pm, rep.arena2.summaries[3].mean_pareto_eff,
		rep.arena2.summaries[1].mean_pareto_eff, rep.arena2.b02_wall_holds, rep.arena2.null_all_ok, rep.arena2.ok)
	fmt.sbprintf(&jb, "  \"arena3\": {{ \"all_layers_earned\": %v, \"ok\": %v }},\n", rep.arena3.all_layers_earned, rep.arena3.ok)
	fmt.sbprintf(&jb, "  \"arena4\": {{ \"linear_ops_ok\": %v, \"n64_f70_perfect\": %d, \"n64_f70_semiperf\": %d, \"n64_f70_imperfect\": %d, \"ok\": %v }}\n",
		rep.arena4.linear_ops_ok, rep.arena4.rows[19].perfect_acc_pm, rep.arena4.rows[19].semiperf_acc_pm, rep.arena4.rows[19].imperfect_acc_pm, rep.arena4.ok)
	strings.write_string(&jb, "}\n")
	_ = os.write_entire_file("C:\\orraea-odin-target\\perfect-cell-a001\\report.json", transmute([]byte)strings.to_string(jb))

	gb := strings.builder_make()
	defer strings.builder_destroy(&gb)
	fmt.sbprintln(&gb, "competitor,regime,acc_pm,late_acc_pm,open_ch_x100,decoy_leak_pm,total_energy,pareto_eff,veto_count,rewire_count,molt_count,nucleus_fixes,anchor_gen")
	for i in 0 ..< 52 {
		r := rep.arena2.rows[i]
		fmt.sbprintf(&gb, "%s,%s,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d\n",
			comp_name(r.comp), regime_name(r.regime), r.acc_pm, r.late_acc_pm, r.open_ch_x100,
			r.decoy_leak_pm, r.total_energy, r.pareto_eff, r.veto_count, r.rewire_count,
			r.molt_count, r.nucleus_fixes, r.anchor_gen)
	}
	_ = os.write_entire_file("C:\\orraea-odin-target\\perfect-cell-a001\\cell_games52.csv", transmute([]byte)strings.to_string(gb))

	ab := strings.builder_make()
	defer strings.builder_destroy(&ab)
	fmt.sbprintln(&ab, "ablation,mean_real_acc_pm,delta_vs_full,worst_hit_regime,worst_hit_delta,mean_energy,mean_pareto_eff")
	for i in 0 ..< 7 {
		a := rep.arena3.rows[i]
		fmt.sbprintf(&ab, "%s,%d,%d,%s,%d,%d,%d\n",
			ablation_name(a.ablation), a.mean_real_acc_pm, a.delta_vs_full,
			regime_name(a.worst_hit_regime), a.worst_hit_delta, a.mean_energy, a.mean_pareto_eff)
	}
	_ = os.write_entire_file("C:\\orraea-odin-target\\perfect-cell-a001\\ablation7.csv", transmute([]byte)strings.to_string(ab))

	sb := strings.builder_make()
	defer strings.builder_destroy(&sb)
	fmt.sbprintln(&sb, "n_organs,fault_pct,core_bytes,ops_per_tick,imperfect_acc_pm,semiperf_acc_pm,perfect_acc_pm,perfect_energy")
	for i in 0 ..< 20 {
		s := rep.arena4.rows[i]
		fmt.sbprintf(&sb, "%d,%d,%d,%d,%d,%d,%d,%d\n",
			s.n_organs, s.fault_pct, s.core_bytes, s.ops_per_tick,
			s.imperfect_acc_pm, s.semiperf_acc_pm, s.perfect_acc_pm, s.perfect_energy)
	}
	_ = os.write_entire_file("C:\\orraea-odin-target\\perfect-cell-a001\\scaling20.csv", transmute([]byte)strings.to_string(sb))

	fmt.println("\nWrote report.json, cell_games52.csv, ablation7.csv, scaling20.csv to C:\\orraea-odin-target\\perfect-cell-a001\\")
}
