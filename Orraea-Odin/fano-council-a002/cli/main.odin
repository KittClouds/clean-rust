package main

import "core:fmt"
import fc2 "../src"

w_name :: proc(w: fc2.World_Kind) -> string {
	switch w {
	case .W0_MAJ5_OFF4:   return "W0_MAJ5@4"
	case .W1_SKEW_OFF8:   return "W1_SKEW@8"
	case .W2_BENT_OFF4:   return "W2_BENT@4"
	case .W3_3XOR_OFF8:   return "W3_3XOR@8"
	case .W4_PAIR_SHIFT:  return "W4_PAIRSH"
	case .W5_ABA_PALIN:   return "W5_ABA"
	case .W5B_ABA_GLITCH: return "W5B_ABAGL"
	case .W6_CRATER_CAMO: return "W6_CRATER"
	case .W7_NULL_CTRL:   return "W7_NULL"
	}
	return "?"
}

a_name :: proc(a: fc2.Ablation_Kind) -> string {
	switch a {
	case .A0_FULL7:        return "A0_FULL7"
	case .A1_NO_GLASSWING: return "-GW"
	case .A2_NO_PHANTOM:   return "-PW"
	case .A3_NO_FORAGE:    return "-FORAGE"
	case .A4_NO_CREDIT:    return "-CREDIT"
	case .A5_NO_HOLONOMIA: return "-HOLON"
	case .A6_NO_HOMEO:     return "-HOMEO"
	case .A7_NO_PALIN:     return "-PALIN"
	}
	return "?"
}

main :: proc() {
	sc := new(fc2.TrackA_Scratch)
	defer free(sc)

	worlds := [9]fc2.World_Kind{
		.W0_MAJ5_OFF4, .W1_SKEW_OFF8, .W2_BENT_OFF4, .W3_3XOR_OFF8,
		.W4_PAIR_SHIFT, .W5_ABA_PALIN, .W5B_ABA_GLITCH, .W6_CRATER_CAMO, .W7_NULL_CTRL,
	}
	abls := [8]fc2.Ablation_Kind{
		.A0_FULL7, .A1_NO_GLASSWING, .A2_NO_PHANTOM, .A3_NO_FORAGE,
		.A4_NO_CREDIT, .A5_NO_HOLONOMIA, .A6_NO_HOMEO, .A7_NO_PALIN,
	}

	table: [9][8]fc2.TrackA_Row
	for w, wi in worlds {
		for a, ai in abls {
			table[wi][ai] = fc2.run_track_a_cell(w, a, sc)
		}
	}

	fmt.printfln("FANO_COUNCIL_A002 Track A: seeds=%d ticks=%d (9 worlds x 8 ablations)", fc2.SEEDS, fc2.TICKS)
	fmt.println("\n=== Track A · Late Accuracy per mille (ticks 1536..2047; binary: 500=chance, 1000=perfect) ===")
	fmt.printfln("%-10s | %-8s | %-6s | %-6s | %-7s | %-7s | %-6s | %-6s | %-6s | full7 telemetry",
		"world", "A0_FULL7", "-GW", "-PW", "-FORAGE", "-CREDIT", "-HOLON", "-HOMEO", "-PALIN")
	for w, wi in worlds {
		f := table[wi][0]
		fmt.printfln("%-10s | %8d | %6d | %6d | %7d | %7d | %6d | %6d | %6d | pw=%d wake=%d/%d schm=%d",
			w_name(w),
			table[wi][0].late_pm, table[wi][1].late_pm, table[wi][2].late_pm, table[wi][3].late_pm,
			table[wi][4].late_pm, table[wi][5].late_pm, table[wi][6].late_pm, table[wi][7].late_pm,
			f.pw_solves, f.wake_passed, f.wake_blocked, f.schmitt_flips)
	}

	fmt.printfln("\nW5_ABA    first-128t A-return: FULL7=%d  -HOMEO=%d  -PALIN=%d  -CREDIT=%d",
		table[5][0].ret_pm, table[5][6].ret_pm, table[5][7].ret_pm, table[5][4].ret_pm)
	fmt.printfln("W5B_ABAGL first-128t A-return: FULL7=%d  -HOMEO=%d  -PALIN=%d  -CREDIT=%d",
		table[6][0].ret_pm, table[6][6].ret_pm, table[6][7].ret_pm, table[6][4].ret_pm)

	fmt.println("\n=== Track A · Mean Across 8 Real Worlds (W0..W6, excluding W7_NULL) ===")
	for a, ai in abls {
		s_all, s_late: u32
		worst_d: i32 = 99999
		worst_w: fc2.World_Kind = .W0_MAJ5_OFF4
		for wi in 0 ..< 8 {
			s_all  += table[wi][ai].acc_pm
			s_late += table[wi][ai].late_pm
			d := i32(table[wi][ai].late_pm) - i32(table[wi][0].late_pm)
			if d < worst_d { worst_d = d; worst_w = worlds[wi] }
		}
		fmt.printfln("%-9s mean_acc=%3d  mean_late=%4d  null=%3d  worst_hit=%s(%+d)",
			a_name(a), s_all / 8, s_late / 8, table[8][ai].late_pm, w_name(worst_w), worst_d)
	}

	fmt.println("\n=== Track B · Live `act_law-a004` -> `homeo_law` Integer Law Discovery & Governance ===")
	cases, b_ok := fc2.run_track_b()
	fmt.printfln("%-16s | found | admit | act/sh | l1_init -> l1_end  | wd_ok | poison_ev | sent_kept | twin_fold", "case")
	for c in cases {
		fmt.printfln("%-16s | %5d | %5d | %2d / %1d | %7d -> %7d | %-5v | %-9v | %-9v | %-9v",
			c.name, c.laws_found, c.admitted, c.active_after, c.shelter_after,
			c.resid_l1_init, c.resid_l1_end, c.watchdog_ok, c.poison_evicted, c.sentinel_kept, c.twin_folded)
	}
	fmt.printfln("TRACK_B_ALL_OK=%v", b_ok)
}
