package main

import "core:fmt"
import "core:os"
import "core:strings"
import sm "../src"

arm_name :: proc(a: sm.Arm_Kind) -> string {
	switch a {
	case .SOLO_ISLAND_B:     return "ARM0_SOLO_B"
	case .FLOOD_ALL_4CH:     return "ARM1_FLOOD_4CH"
	case .STRUCT_ONLY_TRAP:  return "ARM2_STRUCT_TRAP"
	case .FIXED_CAP_CH0:     return "ARM3_FIXED_CAP"
	case .PROVENANCE_STATIC: return "ARM4_PROV_STATIC"
	case .PLASTIC_MEMBRANE:  return "ARM5_PLASTIC_MEM"
	}
	return "?"
}

regime_name :: proc(r: sm.Regime_Kind) -> string {
	switch r {
	case .R0_CLEAN:          return "R0_CLEAN"
	case .R1_DECOY_HEAVY:    return "R1_DECOY_HEAVY"
	case .R2_BYZANTINE_CH0:  return "R2_BYZ_CH0"
	case .R3_CHANNEL_SWAP:   return "R3_CH_SWAP"
	case .R4_GAUNTLET:       return "R4_GAUNTLET"
	case .R5_B02_BLIND_WALL: return "R5_B02_WALL"
	case .R6_NULL_CONTROL:   return "R6_NULL"
	}
	return "?"
}

main :: proc() {
	rep := sm.run_selective_membrane_a001()

	fmt.println("============================================================================")
	fmt.println("SELECTIVE-MEMBRANE-A001 · Selective Permeability & Acquired Modularity")
	fmt.println("============================================================================")
	fmt.printf("ALL_OK=%v  TOTAL_OPS=%d  ORIGIN_ROOT=0x%016x  GEL_ERR=%d\n",
		rep.all_ok, rep.total_ops, rep.origin_root, rep.arena1.gel_max_ledger_err)

	fmt.println("\n--- ARENA 1: LUZ DECOY STRUCTURE vs RELEVANCE & CONSERVED GEL BRIDGE ---")
	fmt.printf("  Luz Decoy P(D_t+2 == D_t) = %d pm (theory 333) | Uniform xL = %d pm (theory 250)\n",
		rep.arena1.decoy_lag2_match_pm, rep.arena1.signal_lag2_match_pm)
	fmt.printf("  Task Y Acc: Decoy=%d pm | Solo xL=%d pm | Solo xR=%d pm | Joint (xL,xR)=%d pm\n",
		rep.arena1.decoy_y_acc_pm, rep.arena1.solo_xl_y_acc_pm, rep.arena1.solo_xr_y_acc_pm, rep.arena1.joint_y_acc_pm)
	fmt.printf("  PHYSIS Gel Bridge: 1-ch rx=%d E=%d | 4-ch E=%d (exact 4x) | max_ledger_err=%d\n",
		rep.arena1.gel_1ch_rx, rep.arena1.gel_1ch_energy, rep.arena1.gel_4ch_energy, rep.arena1.gel_max_ledger_err)

	fmt.println("\n--- ARENA 2: 6 ARMS SUMMARY ACROSS R0..R4 (+ B02 WALL & NULL CONTROLS) ---")
	for a in 0 ..< 6 {
		s := rep.summaries[a]
		fmt.printf("  %-17s | MeanAcc=%4d Late=%4d | OpenCh=%3d.%02d | DecoyLeak=%4d | E=%4d Eff=%4d | B02=%3d Null=%3d\n",
			arm_name(s.arm), s.mean_real_acc_pm, s.mean_late_acc_pm,
			s.mean_open_ch_x100 / 100, s.mean_open_ch_x100 % 100,
			s.mean_decoy_leak_pm, s.mean_energy, s.mean_pareto_eff, s.b02_wall_acc_pm, s.null_acc_pm)
	}

	fmt.println("\n--- ARENA 2B: PER-REGIME BREAKDOWN (ACC / LATE_ACC / OPEN_CH / DECOY_LEAK) ---")
	for r in 0 ..< 7 {
		fmt.printf("  [%s]\n", regime_name(sm.Regime_Kind(r)))
		for a in 0 ..< 6 {
			row := rep.rows[a * 7 + r]
			fmt.printf("    %-17s: acc=%4d late=%4d open=%3d.%02d decoy=%4d true=%4d E=%4d veto=%d rewire=%d\n",
				arm_name(row.arm), row.acc_pm, row.late_acc_pm,
				row.mean_open_ch_x100 / 100, row.mean_open_ch_x100 % 100,
				row.decoy_leak_pm, row.true_gate_pm, row.total_energy, row.veto_count, row.rewire_count)
		}
	}

	fmt.println("\n--- ARENA 3: ECONOMY SENSITIVITY SWEEP ON PLASTIC_MEMBRANE (tx_cost = 0..16) ---")
	for i in 0 ..< 5 {
		e := rep.econ_sweep[i]
		fmt.printf("  tx_cost=%2d | R0_acc=%4d R0_open=%3d.%02d R0_decoy=%4d | R3_late=%4d R4_late=%4d\n",
			e.tx_cost, e.r0_acc_pm, e.r0_open_ch_x100 / 100, e.r0_open_ch_x100 % 100,
			e.r0_decoy_leak_pm, e.r3_late_acc_pm, e.r4_late_acc_pm)
	}

	// ---- Write JSON & CSV Artifacts ----
	out_dir := "C:\\orraea-odin-target\\selective-membrane-a001"
	os.make_directory(out_dir)

	jb := strings.builder_make()
	defer strings.builder_destroy(&jb)
	strings.write_string(&jb, "{\n")
	fmt.sbprintf(&jb, "  \"campaign\": \"physis-mycelium-v01\",\n")
	fmt.sbprintf(&jb, "  \"attempt\": \"selective-membrane-a001\",\n")
	fmt.sbprintf(&jb, "  \"standing\": \"proposed\",\n")
	fmt.sbprintf(&jb, "  \"qualification\": \"HOLD\",\n")
	fmt.sbprintf(&jb, "  \"all_ok\": %v,\n", rep.all_ok)
	fmt.sbprintf(&jb, "  \"total_ops\": %d,\n", rep.total_ops)
	fmt.sbprintf(&jb, "  \"origin_root\": \"0x%016x\",\n", rep.origin_root)
	fmt.sbprintf(&jb, "  \"arena1\": {{ \"decoy_lag2_pm\": %d, \"signal_lag2_pm\": %d, \"decoy_y_pm\": %d, \"solo_xl_pm\": %d, \"solo_xr_pm\": %d, \"joint_y_pm\": %d, \"gel_1ch_rx\": %d, \"gel_1ch_e\": %d, \"gel_4ch_e\": %d, \"gel_err\": %d, \"ok\": %v }},\n",
		rep.arena1.decoy_lag2_match_pm, rep.arena1.signal_lag2_match_pm, rep.arena1.decoy_y_acc_pm,
		rep.arena1.solo_xl_y_acc_pm, rep.arena1.solo_xr_y_acc_pm, rep.arena1.joint_y_acc_pm,
		rep.arena1.gel_1ch_rx, rep.arena1.gel_1ch_energy, rep.arena1.gel_4ch_energy, rep.arena1.gel_max_ledger_err, rep.arena1.ok)
	fmt.sbprintf(&jb, "  \"gates\": {{ \"solo_capped_ok\": %v, \"struct_trapped\": %v, \"plastic_beats_all\": %v, \"b02_wall_holds\": %v, \"null_all_ok\": %v }},\n",
		rep.solo_capped_ok, rep.struct_trapped, rep.plastic_beats_all, rep.b02_wall_holds, rep.null_all_ok)
	fmt.sbprintf(&jb, "  \"plastic_summary\": {{ \"mean_acc\": %d, \"mean_late\": %d, \"open_ch_x100\": %d, \"decoy_leak\": %d, \"energy\": %d, \"pareto_eff\": %d, \"b02_wall\": %d, \"null\": %d }}\n",
		rep.summaries[5].mean_real_acc_pm, rep.summaries[5].mean_late_acc_pm,
		rep.summaries[5].mean_open_ch_x100, rep.summaries[5].mean_decoy_leak_pm,
		rep.summaries[5].mean_energy, rep.summaries[5].mean_pareto_eff,
		rep.summaries[5].b02_wall_acc_pm, rep.summaries[5].null_acc_pm)
	strings.write_string(&jb, "}\n")
	_ = os.write_entire_file("C:\\orraea-odin-target\\selective-membrane-a001\\report.json", transmute([]byte)strings.to_string(jb))

	mb := strings.builder_make()
	defer strings.builder_destroy(&mb)
	fmt.sbprintln(&mb, "arm,regime,acc_pm,late_acc_pm,open_ch_x100,decoy_leak_pm,true_gate_pm,total_energy,pareto_eff,veto_count,rewire_count")
	for i in 0 ..< 42 {
		r := rep.rows[i]
		fmt.sbprintf(&mb, "%s,%s,%d,%d,%d,%d,%d,%d,%d,%d,%d\n",
			arm_name(r.arm), regime_name(r.regime), r.acc_pm, r.late_acc_pm, r.mean_open_ch_x100,
			r.decoy_leak_pm, r.true_gate_pm, r.total_energy, r.pareto_eff, r.veto_count, r.rewire_count)
	}
	_ = os.write_entire_file("C:\\orraea-odin-target\\selective-membrane-a001\\matrix42.csv", transmute([]byte)strings.to_string(mb))

	eb := strings.builder_make()
	defer strings.builder_destroy(&eb)
	fmt.sbprintln(&eb, "tx_cost,r0_acc_pm,r0_open_ch_x100,r0_decoy_leak_pm,r3_late_acc_pm,r4_late_acc_pm")
	for i in 0 ..< 5 {
		e := rep.econ_sweep[i]
		fmt.sbprintf(&eb, "%d,%d,%d,%d,%d,%d\n",
			e.tx_cost, e.r0_acc_pm, e.r0_open_ch_x100, e.r0_decoy_leak_pm, e.r3_late_acc_pm, e.r4_late_acc_pm)
	}
	_ = os.write_entire_file("C:\\orraea-odin-target\\selective-membrane-a001\\econ5.csv", transmute([]byte)strings.to_string(eb))

	fmt.println("\nWrote report.json, matrix42.csv, econ5.csv to C:\\orraea-odin-target\\selective-membrane-a001\\")
}
