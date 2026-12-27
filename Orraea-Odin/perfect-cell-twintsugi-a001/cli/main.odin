package main

import "core:fmt"
import pct "../src"

sub_name :: proc(s: pct.Substrate) -> string {
	switch s {
	case .BARE_1B:     return "BARE_1B"
	case .TMR_24B:     return "TMR_24B"
	case .TT1B_1B:     return "TT1B_1B"
	case .TT_ARR_1B:   return "TT_ARR_1B"
	case .TT_SHEET_8B: return "TT_SHEET_8B"
	}
	return "?"
}

reg_name :: proc(r: pct.Test_Regime) -> string {
	switch r {
	case .R0_CLEAN:         return "R0_CLEAN"
	case .R1_STORM_2BIT:    return "R1_STORM"
	case .R2_CRATER_CUT:    return "R2_CRATER"
	case .R3_LAG_Q8:        return "R3_LAG_Q8"
	case .R4_FAMINE_2K:     return "R4_FAMINE"
	case .R5_CAP_DECAP:     return "R5_DECAP"
	case .R6_BYZ_POISON:    return "R6_POISON"
	case .R7_FAST_SHIFT:    return "R7_SHIFT"
	case .R8_SWAP_DECOY:    return "R8_SWAP"
	case .R9_JOINT_XOR:     return "R9_JNTXOR"
	case .R10_COSMIC_1BIT:  return "R10_COS_1B"
	case .R11_B02_WALL:     return "R11_B02"
	case .R12_NULL:         return "R12_NULL"
	case .R13_COSMIC_2BIT:  return "R13_COS_2B"
	case .R14_GLITCH_STORM: return "R14_GLITCH"
	}
	return "?"
}

main :: proc() {
	subs := [5]pct.Substrate{.BARE_1B, .TMR_24B, .TT1B_1B, .TT_ARR_1B, .TT_SHEET_8B}
	regs := [15]pct.Test_Regime{
		.R0_CLEAN, .R1_STORM_2BIT, .R2_CRATER_CUT, .R3_LAG_Q8, .R4_FAMINE_2K,
		.R5_CAP_DECAP, .R6_BYZ_POISON, .R7_FAST_SHIFT, .R8_SWAP_DECOY, .R9_JOINT_XOR,
		.R10_COSMIC_1BIT, .R11_B02_WALL, .R12_NULL, .R13_COSMIC_2BIT, .R14_GLITCH_STORM,
	}

	table: [15][5]pct.Cell_Row
	for r, ri in regs {
		for s, si in subs {
			table[ri][si] = pct.run_cell(s, r, true)
		}
	}

	fmt.printfln("PERFECT_CELL_TWINTSUGI_A001 seeds=%d ticks=%d", pct.SEEDS, pct.TICKS)
	fmt.printfln("control_bytes: BARE_1B=%d TMR_24B=%d TT1B_1B=%d TT_ARR_1B=%d TT_SHEET_8B=%d",
		table[0][0].ctrl_bytes, table[0][1].ctrl_bytes, table[0][2].ctrl_bytes, table[0][3].ctrl_bytes, table[0][4].ctrl_bytes)
	fmt.println("\n=== Accuracy per mille (eval ticks 32..255) ===")
	fmt.printfln("%-11s | %-7s | %-7s | %-7s | %-9s | %-11s", "regime", "BARE_1B", "TMR_24B", "TT1B_1B", "TT_ARR_1B", "TT_SHEET_8B")
	for r, ri in regs {
		fmt.printfln("%-11s | %7d | %7d | %7d | %9d | %11d",
			reg_name(r),
			table[ri][0].acc_pm, table[ri][1].acc_pm, table[ri][2].acc_pm,
			table[ri][3].acc_pm, table[ri][4].acc_pm)
	}

	fmt.println("\n=== Cosmic-Ray & Fault Telemetry (total over 16 seeds) ===")
	for r_idx in ([?]int{10, 13, 14}) {
		fmt.printfln("\n--- %s ---", reg_name(regs[r_idx]))
		fmt.printfln("%-12s | acc | late | h1b   | c2b   | mend  | corrup | false_sw | welds", "substrate")
		for _, si in subs {
			c := table[r_idx][si]
			fmt.printfln("%-12s | %3d | %4d | %5d | %5d | %5d | %6d | %8d | %5d",
				sub_name(c.sub), c.acc_pm, c.late_acc_pm, c.healed_1b, c.caught_2b,
				c.nbr_mended, c.silent_corrupt, c.false_switches, c.welds)
		}
	}

	// Liquid-melt ablation on R14_GLITCH_STORM: ON vs OFF
	fmt.println("\n=== Liquitsugi 2-bit Melt Thermostat Ablation (R14_GLITCH_STORM) ===")
	for s in ([?]pct.Substrate{.TT1B_1B, .TT_SHEET_8B}) {
		on  := pct.run_cell(s, .R14_GLITCH_STORM, true)
		off := pct.run_cell(s, .R14_GLITCH_STORM, false)
		fmt.printfln("%-12s melt=ON : acc=%3d late=%3d false_sw=%4d welds=%4d", sub_name(s), on.acc_pm, on.late_acc_pm, on.false_switches, on.welds)
		fmt.printfln("%-12s melt=OFF: acc=%3d late=%3d false_sw=%4d welds=%4d", sub_name(s), off.acc_pm, off.late_acc_pm, off.false_switches, off.welds)
	}
}
