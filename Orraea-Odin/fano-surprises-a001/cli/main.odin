package main

import "core:fmt"
import fs "../src"
import phx "../../glasswing-phoenix-a001/src"

s1_name :: proc(m: fs.S1_Mode) -> string {
	switch m {
	case .SOLO_GW:        return "SOLO_GW"
	case .SOLO_PW:        return "SOLO_PW"
	case .VOTE_LIN:       return "VOTE_LIN"
	case .RESID_GW_TO_PW: return "RESID_GW->PW"
	case .RESID_PW_TO_GW: return "RESID_PW->GW"
	}
	return "?"
}

s4_name :: proc(d: fs.S4_Det) -> string {
	switch d {
	case .NO_RESET:      return "NO_RESET"
	case .STREAK_3:      return "STREAK_3"
	case .HOMEO_SCHMITT: return "HOMEO_SCHMITT"
	case .FORAGE_CUSUM:  return "FORAGE_CUSUM"
	}
	return "?"
}

main :: proc() {
	pe := new(phx.PHX_Poly_Escalator_V3)
	defer free(pe)

	fmt.printfln("FANO_SURPRISES_A001 seeds=%d ticks=%d (binary: 500=chance, 1000=perfect)", fs.SEEDS, fs.TICKS)

	fmt.println("\n=== S1A · Hard Split-Brain: y = MAJ5(0..4) XOR BENT6(8..13) (50/50 marginals!) ===")
	for m in ([?]fs.S1_Mode{.SOLO_GW, .SOLO_PW, .VOTE_LIN, .RESID_GW_TO_PW, .RESID_PW_TO_GW}) {
		r := fs.run_s1(true, m, pe)
		fmt.printfln("%-14s acc=%4d  late=%4d  pw_solves=%2d/16", s1_name(m), r.acc_pm, r.late_pm, r.pw_solves)
	}

	fmt.println("\n=== S1B · Asymmetric Split-Brain: y = MAJ5(0..4) XOR (b8 & b9) (75/25 split!) ===")
	for m in ([?]fs.S1_Mode{.SOLO_GW, .SOLO_PW, .VOTE_LIN, .RESID_GW_TO_PW, .RESID_PW_TO_GW}) {
		r := fs.run_s1(false, m, pe)
		fmt.printfln("%-14s acc=%4d  late=%4d  pw_solves=%2d/16", s1_name(m), r.acc_pm, r.late_pm, r.pw_solves)
	}

	fmt.println("\n=== S2 · The Gaslighter (flip y_obs ONLY when GW and PW disagree on 3-XOR) ===")
	fmt.printfln("%-8s | true_acc | late_true | lies_spent | gw_crowned | pw_crowned", "lie_pct")
	for lp in ([?]u32{0, 25, 50, 75, 100}) {
		r := fs.run_s2_gaslight(lp, pe)
		fmt.printfln("%7d%% | %8d | %9d | %10d | %10d | %10d", lp, r.true_acc_pm, r.late_true_pm, r.lies_spent, r.gw_crowned, r.pw_crowned)
	}

	fmt.println("\n=== S3 · Correlated Gang (3x 75% shortcuts) vs 1 Lone Genius (100% exact) ===")
	s3 := fs.run_s3_gang()
	fmt.printfln("FLAT_MAJORITY = %4d pm  |  SHAPLEY_VOTE = %4d pm  |  mean phi: gang_each=%d  genius=%d",
		s3.flat_maj_pm, s3.shapley_vote_pm, s3.phi_gang_each, s3.phi_genius)

	fmt.println("\n=== S4 · The Boiling Frog (Law A -> Law B with 75% overlap at t=768) ===")
	fmt.printfln("%-14s | post_acc | late_acc | resets | false_rst", "detector")
	for d in ([?]fs.S4_Det{.NO_RESET, .STREAK_3, .HOMEO_SCHMITT, .FORAGE_CUSUM}) {
		r := fs.run_s4_frog(d)
		fmt.printfln("%-14s | %8d | %8d | %6d | %9d", s4_name(d), r.post_acc, r.late_acc, r.resets, r.false_rst)
	}
}
