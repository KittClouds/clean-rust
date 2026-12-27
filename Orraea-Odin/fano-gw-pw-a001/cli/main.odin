package main

import "core:fmt"
import fgp "../src"

world_name :: proc(w: fgp.World_Kind) -> string {
	switch w {
	case .W0_MAJ5:       return "W0_MAJ5"
	case .W1_SKEW_LTF:   return "W1_SKEWLTF"
	case .W2_QUAD_BENT:  return "W2_BENT"
	case .W3_3WAY_XOR:   return "W3_3XOR"
	case .W4_HYBRID_MIX: return "W4_HYBRID"
	case .W5_NULL_CTRL:  return "W5_NULL"
	}
	return "?"
}

cfg_name :: proc(c: fgp.Config_Kind) -> string {
	switch c {
	case .C0_SOLO_GW:       return "C0_SOLO_GW"
	case .C1_SOLO_PW:       return "C1_SOLO_PW"
	case .C2_FANO_ALL_GW:   return "C2_ALL_GW"
	case .C3_FANO_ALL_PW:   return "C3_ALL_PW"
	case .C4_FANO_GW5_PW2:  return "C4_GW5_PW2"
	case .C5_FANO_GW2_PW5:  return "C5_GW2_PW5"
	case .C6_FANO_ALT_4_3:  return "C6_ALT_4_3"
	case .C7_FANO_RELAY_GP: return "C7_RELAY_GP"
	}
	return "?"
}

main :: proc() {
	sc := new(fgp.Fano_Scratch)
	defer free(sc)

	worlds := [6]fgp.World_Kind{
		.W0_MAJ5, .W1_SKEW_LTF, .W2_QUAD_BENT, .W3_3WAY_XOR, .W4_HYBRID_MIX, .W5_NULL_CTRL,
	}
	cfgs := [8]fgp.Config_Kind{
		.C0_SOLO_GW, .C1_SOLO_PW, .C2_FANO_ALL_GW, .C3_FANO_ALL_PW,
		.C4_FANO_GW5_PW2, .C5_FANO_GW2_PW5, .C6_FANO_ALT_4_3, .C7_FANO_RELAY_GP,
	}

	table: [6][8]fgp.Row
	for w, wi in worlds {
		for c, ci in cfgs {
			table[wi][ci] = fgp.run_cell(w, c, sc)
		}
	}

	fmt.printfln("FANO_GW_PW_A001 seeds=%d ticks=%d (binary: 500=chance, 1000=perfect)", fgp.SEEDS, fgp.TICKS)
	fmt.println("\n=== Late Accuracy per mille (ticks 768..1023) ===")
	fmt.printfln("%-11s | %-10s | %-10s | %-10s | %-10s | %-10s | %-10s | %-10s | %-11s",
		"world", "C0_SOLO_GW", "C1_SOLO_PW", "C2_ALL_GW", "C3_ALL_PW", "C4_GW5PW2", "C5_GW2PW5", "C6_ALT43", "C7_RELAY_GP")
	for w, wi in worlds {
		fmt.printfln("%-11s | %10d | %10d | %10d | %10d | %10d | %10d | %10d | %11d",
			world_name(w),
			table[wi][0].late_pm, table[wi][1].late_pm, table[wi][2].late_pm, table[wi][3].late_pm,
			table[wi][4].late_pm, table[wi][5].late_pm, table[wi][6].late_pm, table[wi][7].late_pm)
	}

	fmt.println("\n=== Mean Across 5 Real Worlds (W0..W4, excluding W5_NULL) ===")
	for c, ci in cfgs {
		sum_all, sum_late: u32
		sum_ex: u32
		for wi in 0 ..< 5 {
			sum_all  += table[wi][ci].acc_pm
			sum_late += table[wi][ci].late_pm
			sum_ex   += table[wi][ci].pw_exact
		}
		fmt.printfln("%-12s mean_acc=%3d  mean_late=%4d  null_late=%3d  pw_exact=%2d",
			cfg_name(c), sum_all / 5, sum_late / 5, table[5][ci].late_pm, sum_ex)
	}
}
