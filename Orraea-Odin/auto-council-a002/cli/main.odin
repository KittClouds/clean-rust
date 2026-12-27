package main

import "core:fmt"
import ac2 "../src"

w_name :: proc(w: ac2.World_Kind) -> string {
	switch w {
	case .W0_MAJ5_OFF4:     return "W0_MAJ5@4"
	case .W1_3XOR_OFF8:     return "W1_3XOR@8"
	case .W2_SPLIT_ASYM:    return "W2_SPLIT"
	case .W3_BOILING_FROG:  return "W3_FROG"
	case .W4_BAND_OFF8:     return "W4_BAND@8"
	case .W5_BAND_XOR_OFF8: return "W5_BNDX@8"
	case .W6_NULL_CTRL:     return "W6_NULL"
	}
	return "?"
}

main :: proc() {
	sc := new(ac2.Auto2_Scratch)
	defer free(sc)
	dict := ac2.build_syn_dict()

	worlds := [7]ac2.World_Kind{
		.W0_MAJ5_OFF4, .W1_3XOR_OFF8, .W2_SPLIT_ASYM, .W3_BOILING_FROG,
		.W4_BAND_OFF8, .W5_BAND_XOR_OFF8, .W6_NULL_CTRL,
	}
	places := [3]ac2.Placement{.P0_NO_SYNAPSE, .P1_SYN_FAR, .P2_SYN_NEAR_FRG}

	table: [7][3]ac2.Row
	for w, wi in worlds {
		for p, pi in places {
			table[wi][pi] = ac2.run_cell(w, p, sc, &dict)
		}
	}

	fmt.printfln("AUTO_COUNCIL_A002 seeds=%d ticks=%d (Auto-Jiggle + Synapse-Law Close to Forage-Law)", ac2.SEEDS, ac2.TICKS)
	fmt.println("\n=== Late Accuracy per mille (ticks 1536..2047; binary: 500=chance, 1000=perfect) ===")
	fmt.printfln("%-10s | %-10s | %-10s | %-10s | P2 carved (CLAD/GW/PW/FP/SYN/GW>PW/SYN>PW) | syn_fits | K",
		"world", "P0_NO_SYN", "P1_SYN_FAR", "P2_SYN_FRG")
	tot_rd, tot_pl: u64
	for w, wi in worlds {
		r := table[wi][2]
		tot_rd += r.syn_planes_rd
		tot_pl += r.syn_planes_tot
		fmt.printfln("%-10s | %10d | %10d | %10d | %2d/%2d/%2d/%2d/%2d/%2d/%2d | %8d | %3d",
			w_name(w),
			table[wi][0].late_pm, table[wi][1].late_pm, table[wi][2].late_pm,
			r.edge_counts[0], r.edge_counts[1], r.edge_counts[2], r.edge_counts[3],
			r.edge_counts[4], r.edge_counts[5], r.edge_counts[6],
			r.syn_fits, r.mean_k_active)
	}

	fmt.println("\n=== Mean Across 6 Real Worlds (W0..W5, excluding W6_NULL) ===")
	pnames := [3]string{"P0_NO_SYN", "P1_SYN_FAR", "P2_SYN_FRG"}
	for pi in 0 ..< 3 {
		sa, sl: u32
		for wi in 0 ..< 6 { sa += table[wi][pi].acc_pm; sl += table[wi][pi].late_pm }
		fmt.printfln("%-11s mean_acc=%3d  mean_late=%4d  null=%3d", pnames[pi], sa / 6, sl / 6, table[6][pi].late_pm)
	}
	if tot_pl > 0 {
		saved_pm := 1000 - (tot_rd * 1000) / tot_pl
		fmt.printfln("Synapse bitplane early-exit savings (P2_SYN_FRG): read=%d / %d (%d pm saved)", tot_rd, tot_pl, saved_pm)
	}
}
