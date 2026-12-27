package main

import "core:fmt"
import pcg "../src"

world_name :: proc(w: pcg.World_Kind) -> string {
	switch w {
	case .W0_PC_CLEAN:  return "W0_CLEAN"
	case .W1_PC_JNTXOR: return "W1_JNTXOR"
	case .W2_3WAY_XOR:  return "W2_3XOR"
	case .W3_MAJ5_BITS: return "W3_MAJ5"
	case .W4_SKEW_LTF:  return "W4_SKEWLTF"
	case .W5_ABA_CYCLE: return "W5_ABA"
	case .W6_NULL_CTRL: return "W6_NULL"
	case .W7_PRNG_LEAK: return "W7_PRNGLK"
	}
	return "?"
}

scen_name :: proc(s: pcg.Cusum_Scenario) -> string {
	switch s {
	case .S0_STAT_NOISE10: return "S0_STAT_NOISE"
	case .S1_ABRUPT_FLIP:  return "S1_ABRUPT"
	case .S2_GRADUAL_RAMP: return "S2_GRAD_RAMP"
	}
	return "?"
}

main :: proc() {
	sc := new(pcg.Swell_Scratch)
	defer free(sc)

	worlds := [8]pcg.World_Kind{
		.W0_PC_CLEAN, .W1_PC_JNTXOR, .W2_3WAY_XOR, .W3_MAJ5_BITS,
		.W4_SKEW_LTF, .W5_ABA_CYCLE, .W6_NULL_CTRL, .W7_PRNG_LEAK,
	}
	agents := [4]pcg.Agent_Kind{.PC_NATIVE, .GW_POLY_V3, .GW_WING_V3, .SWELL_HYBRID}

	table: [8][4]pcg.World_Row
	for w, wi in worlds {
		for a, ai in agents {
			table[wi][ai] = pcg.run_arena1_cell(w, a, sc)
		}
	}

	fmt.printfln("PERFECT_CELL_GLASSWING_A001 seeds=%d ticks=%d", pcg.SEEDS, pcg.TICKS)
	fmt.println("\n=== Arena 1 · Overall / Late Accuracy per mille (ticks 256..1535 / 1280..1535) ===")
	fmt.printfln("%-11s | %-11s | %-11s | %-11s | %-11s | notes",
		"world", "PC_NATIVE", "GW_POLY_V3", "GW_WING_V3", "SWELL_HYB")
	for w, wi in worlds {
		r0 := table[wi][0]; r1 := table[wi][1]; r2 := table[wi][2]; r3 := table[wi][3]
		fmt.printfln("%-11s | %4d / %4d | %4d / %4d | %4d / %4d | %4d / %4d | esc=%d/4 vault=%d t3=%d cusum=%d",
			world_name(w),
			r0.acc_pm, r0.late_pm,
			r1.acc_pm, r1.late_pm,
			r2.acc_pm, r2.late_pm,
			r3.acc_pm, r3.late_pm,
			r3.gw_escalated, r2.vault_hits, r2.t3_triggers, r2.cusum_alarms)
	}
	fmt.printfln("W5_ABA first-128t A-return acc: PC_NATIVE=%d  GW_POLY_V3=%d  GW_WING_V3=%d  SWELL_HYB=%d",
		table[5][0].aba_ret_pm, table[5][1].aba_ret_pm, table[5][2].aba_ret_pm, table[5][3].aba_ret_pm)

	fmt.println("\n=== Arena 2 · Perfect Cell err_streak vs Live Glasswing Two-Speed CUSUM (16 seeds) ===")
	fmt.printfln("%-14s | %-12s | acc | late | reprobes | fast | slow", "scenario", "detector")
	for s in ([?]pcg.Cusum_Scenario{.S0_STAT_NOISE10, .S1_ABRUPT_FLIP, .S2_GRADUAL_RAMP}) {
		a := pcg.run_arena2_cusum(s, false)
		b := pcg.run_arena2_cusum(s, true)
		fmt.printfln("%-14s | %-12s | %3d | %4d | %8d | %4d | %4d", scen_name(s), "PC_STREAK", a.acc_pm, a.late_pm, a.reprobes, a.fast_alarms, a.slow_alarms)
		fmt.printfln("%-14s | %-12s | %3d | %4d | %8d | %4d | %4d", scen_name(s), "GW_2SPD_CUS", b.acc_pm, b.late_pm, b.reprobes, b.fast_alarms, b.slow_alarms)
	}
}
