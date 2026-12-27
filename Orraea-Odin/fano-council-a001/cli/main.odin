package main

import "core:fmt"
import fc "../src"

world_name :: proc(w: fc.World_Kind) -> string {
	switch w {
	case .W0_MAJ5_OFF4:  return "W0_MAJ5@4"
	case .W1_SKEW_OFF8:  return "W1_SKEW@8"
	case .W2_BENT_OFF4:  return "W2_BENT@4"
	case .W3_3XOR_OFF8:  return "W3_3XOR@8"
	case .W4_PAIR_SHIFT: return "W4_PAIRSH"
	case .W5_ABA_PALIN:  return "W5_ABA"
	case .W6_CRATER_CAMO: return "W6_CRATER"
	case .W7_NULL_CTRL:  return "W7_NULL"
	}
	return "?"
}

abl_name :: proc(a: fc.Ablation_Kind) -> string {
	switch a {
	case .A0_FULL_FANO7:   return "A0_FULL7"
	case .A1_NO_GLASSWING: return "-GW"
	case .A2_NO_PHANTOM:   return "-PW"
	case .A3_NO_FORAGE:    return "-FORAGE"
	case .A4_NO_CREDIT:    return "-CREDIT"
	case .A5_NO_HOLONOMIA: return "-HOLON"
	case .A6_NO_PALIN:     return "-PALIN"
	}
	return "?"
}

main :: proc() {
	sc := new(fc.Council_Scratch)
	defer free(sc)

	worlds := [8]fc.World_Kind{
		.W0_MAJ5_OFF4, .W1_SKEW_OFF8, .W2_BENT_OFF4, .W3_3XOR_OFF8,
		.W4_PAIR_SHIFT, .W5_ABA_PALIN, .W6_CRATER_CAMO, .W7_NULL_CTRL,
	}
	abls := [7]fc.Ablation_Kind{
		.A0_FULL_FANO7, .A1_NO_GLASSWING, .A2_NO_PHANTOM, .A3_NO_FORAGE,
		.A4_NO_CREDIT, .A5_NO_HOLONOMIA, .A6_NO_PALIN,
	}

	table: [8][7]fc.Row
	for w, wi in worlds {
		for a, ai in abls {
			table[wi][ai] = fc.run_cell(w, a, sc)
		}
	}

	fmt.printfln("FANO_COUNCIL_A001 seeds=%d ticks=%d (7 complementary seats; ZERO PW memorization!)", fc.SEEDS, fc.TICKS)
	fmt.println("\n=== Late Accuracy per mille (ticks 1536..2047; binary: 500=chance, 1000=perfect) ===")
	fmt.printfln("%-10s | %-8s | %-8s | %-8s | %-8s | %-8s | %-8s | %-8s | full7 telemetry",
		"world", "A0_FULL7", "-GW", "-PW", "-FORAGE", "-CREDIT", "-HOLON", "-PALIN")
	for w, wi in worlds {
		f := table[wi][0]
		fmt.printfln("%-10s | %8d | %8d | %8d | %8d | %8d | %8d | %8d | pw=%d pal=%d holo=%d shap=%d",
			world_name(w),
			table[wi][0].late_pm, table[wi][1].late_pm, table[wi][2].late_pm, table[wi][3].late_pm,
			table[wi][4].late_pm, table[wi][5].late_pm, table[wi][6].late_pm,
			f.pw_solves, f.pal_rewinds, f.holo_reads, f.shap_calls)
	}

	fmt.printfln("\nW5_ABA first-128t A-return acc: FULL7=%d  -PALIN=%d  -CREDIT=%d  -PW=%d",
		table[5][0].ret_pm, table[5][6].ret_pm, table[5][4].ret_pm, table[5][2].ret_pm)

	fmt.println("\n=== Overall Mean Across 7 Real Worlds (W0..W6, excluding W7_NULL) ===")
	for a, ai in abls {
		s_all, s_late: u32
		worst_d: i32 = 99999
		worst_w: fc.World_Kind = .W0_MAJ5_OFF4
		for wi in 0 ..< 7 {
			s_all  += table[wi][ai].acc_pm
			s_late += table[wi][ai].late_pm
			d := i32(table[wi][ai].late_pm) - i32(table[wi][0].late_pm)
			if d < worst_d { worst_d = d; worst_w = worlds[wi] }
		}
		fmt.printfln("%-9s mean_acc=%3d  mean_late=%4d  null=%3d  worst_hit=%s(%+d)",
			abl_name(a), s_all / 7, s_late / 7, table[7][ai].late_pm, world_name(worst_w), worst_d)
	}
}
