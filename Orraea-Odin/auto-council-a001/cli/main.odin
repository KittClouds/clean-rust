package main

import "core:fmt"
import ac "../src"

w_name :: proc(w: ac.World_Kind) -> string {
	switch w {
	case .W0_MAJ5_OFF4:    return "W0_MAJ5@4"
	case .W1_3XOR_OFF8:    return "W1_3XOR@8"
	case .W2_SPLIT_ASYM:   return "W2_SPLIT"
	case .W3_BOILING_FROG: return "W3_FROG"
	case .W4_PAIR_SHIFT:   return "W4_PAIRSH"
	case .W5_NULL_CTRL:    return "W5_NULL"
	}
	return "?"
}

main :: proc() {
	sc := new(ac.Auto_Scratch)
	defer free(sc)

	worlds := [6]ac.World_Kind{
		.W0_MAJ5_OFF4, .W1_3XOR_OFF8, .W2_SPLIT_ASYM,
		.W3_BOILING_FROG, .W4_PAIR_SHIFT, .W5_NULL_CTRL,
	}
	archs := [4]ac.Arch_Kind{.C0_FROZEN_COLD, .C1_RAND_STATIC, .C2_HAND_FANO, .C3_AUTO_WIRED}

	table: [6][4]ac.Row
	for w, wi in worlds {
		for a, ai in archs {
			table[wi][ai] = ac.run_cell(w, a, sc)
		}
	}

	fmt.printfln("AUTO_COUNCIL_A001 seeds=%d ticks=%d (Zero-Blueprint Self-Wiring vs Hand-Wired Fano)", ac.SEEDS, ac.TICKS)
	fmt.println("\n=== Late Accuracy per mille (ticks 1536..2047; binary: 500=chance, 1000=perfect) ===")
	fmt.printfln("%-10s | %-10s | %-10s | %-10s | %-10s | C3 carved graph (CLAD/GW/PW/FP/GW->PW/PW->GW) & K",
		"world", "C0_FROZEN", "C1_RAND", "C2_FANO", "C3_AUTO")
	for w, wi in worlds {
		r := table[wi][3]
		fmt.printfln("%-10s | %10d | %10d | %10d | %10d | %2d/%2d/%2d/%2d/%2d/%2d  K=%3d",
			w_name(w),
			table[wi][0].late_pm, table[wi][1].late_pm, table[wi][2].late_pm, table[wi][3].late_pm,
			r.edge_counts[0], r.edge_counts[1], r.edge_counts[2], r.edge_counts[3], r.edge_counts[4], r.edge_counts[5],
			r.mean_k_active)
	}

	fmt.println("\n=== Mean Across 5 Real Worlds (W0..W4, excluding W5_NULL) ===")
	names := [4]string{"C0_FROZEN", "C1_RAND", "C2_FANO", "C3_AUTO"}
	for ai in 0 ..< 4 {
		sa, sl: u32
		for wi in 0 ..< 5 {
			sa += table[wi][ai].acc_pm
			sl += table[wi][ai].late_pm
		}
		fmt.printfln("%-10s mean_acc=%3d  mean_late=%4d  null=%3d", names[ai], sa / 5, sl / 5, table[5][ai].late_pm)
	}

	flat_pm, old_pm, rel_pm := ac.verify_s3_relative_shapley()
	fmt.printfln("\n=== S3 Fix Verification (3x 75%% Correlated Gang vs 1 Lone Genius) ===")
	fmt.printfln("FLAT_MAJORITY=%4d  OLD_PHI_POS=%4d  FIXED_REL_SHAPLEY=%4d", flat_pm, old_pm, rel_pm)
}
