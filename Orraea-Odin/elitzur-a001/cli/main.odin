package main

import "core:fmt"
import "core:os"
import "core:strings"
import "core:time"
import elz "../src"

main :: proc() {
	out_path := `C:\orraea-odin-target\elitzur-a001\elitzur_a001_run1.json`
	if len(os.args) >= 2 { out_path = os.args[1] }

	t0 := time.now()
	sb := strings.builder_make()
	defer strings.builder_destroy(&sb)

	fmt.println("=== ELITZUR-A001: INTERACTION-FREE ZENO BOMB TESTER & COUNTERFACTUAL CHANNEL SUITE ===")
	strings.write_string(&sb, "{\n")
	strings.write_string(&sb, "  \"campaign\": \"elitzur-v01\",\n")
	strings.write_string(&sb, "  \"attempt\": \"elitzur-a001\",\n")
	fmt.sbprintf(&sb, "  \"abi\": {{ \"elz_shift\": %d, \"zi64_bytes\": %d, \"splitter_bytes\": %d }},\n",
		elz.ELZ_SHIFT, size_of(elz.Zi64), size_of(elz.Pythag_Splitter))

	// ---- CRUCIBLE 1: Classic EV (1993) + Kwiat (1995) N-Cycle Pythagorean Zeno Ladder ----
	{
		ev_e := elz.elz_classic_ev1993(false)
		ev_b := elz.elz_classic_ev1993(true)
		fmt.printf("1. Classic EV 1993       | Empty->B=%7d_ppm | Bomb: IFM=%7d_ppm Boom=%7d_ppm Inconcl=%7d_ppm\n",
			ev_e.p_port_b_ppm, ev_b.p_port_a_ppm, ev_b.p_boom_ppm, ev_b.p_port_b_ppm)

		strings.write_string(&sb, "  \"c1_zeno_ladder\": {\n")
		fmt.sbprintf(&sb, "    \"classic_ev1993\": {{ \"empty_b_ppm\": %d, \"bomb_ifm_ppm\": %d, \"bomb_boom_ppm\": %d, \"bomb_inconc_ppm\": %d, \"total_ppm\": %d }},\n",
			ev_e.p_port_b_ppm, ev_b.p_port_a_ppm, ev_b.p_boom_ppm, ev_b.p_port_b_ppm, ev_b.total_ppm)

		ladder := [8]elz.Pythag_Splitter{elz.SP_N2, elz.SP_N4, elz.SP_N8, elz.SP_N16, elz.SP_N32, elz.SP_N64, elz.SP_N128, elz.SP_N256}
		strings.write_string(&sb, "    \"kwiat_zeno\": [\n")
		for i in 0 ..< len(ladder) {
			sp := ladder[i]
			emp := elz.elz_zeno_eval(sp, 0)
			bmb := elz.elz_zeno_eval(sp, 1_000_000)
			fmt.printf("1. Kwiat Zeno N=%3d      | Empty->B=%7d_ppm | Bomb: IFM=%7d_ppm Boom=%7d_ppm (norm=%d)\n",
				sp.n, emp.p_port_b_ppm, bmb.p_port_a_ppm, bmb.p_boom_ppm, bmb.total_ppm)
			comma := "," if i < len(ladder) - 1 else ""
			fmt.sbprintf(&sb, "      {{ \"N\": %d, \"p\": %d, \"q\": %d, \"s\": %d, \"empty_b_ppm\": %d, \"bomb_ifm_ppm\": %d, \"bomb_boom_ppm\": %d, \"total_ppm\": %d }}%s\n",
				sp.n, sp.p, sp.q, sp.s, emp.p_port_b_ppm, bmb.p_port_a_ppm, bmb.p_boom_ppm, bmb.total_ppm, comma)
		}
		strings.write_string(&sb, "    ]\n  },\n")
	}

	// ---- CRUCIBLE 2: 1,024-Cell Minefield Sweep (512 Live Bombs + 512 Empty) ----
	{
		labels := [7]string{"classical_direct", "classic_ev1993", "zeno_N16", "zeno_N32", "zeno_N64", "zeno_N128", "zeno_N256"}
		modes  := [7]int{0, 1, 2, 2, 2, 2, 2}
		sps    := [7]elz.Pythag_Splitter{elz.SP_N2, elz.SP_N2, elz.SP_N16, elz.SP_N32, elz.SP_N64, elz.SP_N128, elz.SP_N256}

		strings.write_string(&sb, "  \"c2_minefield_sweep_512\": [\n")
		for i in 0 ..< 7 {
			mf := elz.elz_sweep_minefield(modes[i], sps[i], 512, 512, u64(200200 + i))
			fmt.printf("2. Minefield %-16s| IFM=%3d/512  Detonated=%3d/512  Missed=%3d/512 | Empty_OK=%3d/512\n",
				labels[i], mf.bombs_ifm, mf.bombs_detonated, mf.bombs_missed, mf.empty_correct)
			comma := "," if i < 6 else ""
			fmt.sbprintf(&sb, "    {{ \"policy\": \"%s\", \"bombs_ifm\": %d, \"bombs_detonated\": %d, \"bombs_missed\": %d, \"empty_correct\": %d }}%s\n",
				labels[i], mf.bombs_ifm, mf.bombs_detonated, mf.bombs_missed, mf.empty_correct, comma)
		}
		strings.write_string(&sb, "  ],\n")
	}

	// ---- CRUCIBLE 3: Salih et al. (2013) Chained Quantum Zeno Counterfactual Communication ----
	{
		pairs_m := [4]elz.Pythag_Splitter{elz.SP_N4, elz.SP_N8, elz.SP_N16, elz.SP_N16}
		pairs_n := [4]elz.Pythag_Splitter{elz.SP_N32, elz.SP_N64, elz.SP_N128, elz.SP_N256}

		strings.write_string(&sb, "  \"c3_slaz_counterfactual\": {\n")
		strings.write_string(&sb, "    \"scaling\": [\n")
		for i in 0 ..< 4 {
			o0 := elz.elz_slaz_eval(pairs_m[i], pairs_n[i], 0)
			o1 := elz.elz_slaz_eval(pairs_m[i], pairs_n[i], 1)
			fmt.printf("3. SLAZ (M=%2d, N=%3d)   | Bit0(OPEN): A=%6d B=%4d abort=%6d | Bit1(BLOCK): B=%6d A=%4d abort=%6d\n",
				pairs_m[i].n, pairs_n[i].n, o0.p_port_a_ppm, o0.p_port_b_ppm, o0.p_channel_abort_ppm,
				o1.p_port_b_ppm, o1.p_port_a_ppm, o1.p_channel_abort_ppm)
			comma := "," if i < 3 else ""
			fmt.sbprintf(&sb, "      {{ \"M\": %d, \"N\": %d, \"b0_a_ppm\": %d, \"b0_b_ppm\": %d, \"b0_abort_ppm\": %d, \"b1_b_ppm\": %d, \"b1_a_ppm\": %d, \"b1_abort_ppm\": %d }}%s\n",
				pairs_m[i].n, pairs_n[i].n, o0.p_port_a_ppm, o0.p_port_b_ppm, o0.p_channel_abort_ppm,
				o1.p_port_b_ppm, o1.p_port_a_ppm, o1.p_channel_abort_ppm, comma)
		}
		strings.write_string(&sb, "    ],\n")

		// Transmit 64-bit payload 0xDEAD_BEEF_CAFE_BABE counterfactually at (M=16, N=256)!
		secret := u64(0xDEAD_BEEF_CAFE_BABE)
		tx := elz.elz_counterfactual_tx64(elz.SP_N16, elz.SP_N256, secret, 31415926)
		fmt.printf("3. Counterfactual 64-bit | sent=0x%X recv=0x%X bits_ok=%d/64 zero_particle_accepted=%d/64 aborted_retries=%d\n",
			tx.msg_sent, tx.msg_received, tx.bits_correct, tx.accepted_zero_particle, tx.aborted_trials)
		fmt.sbprintf(&sb, "    \"tx64\": {{ \"bits_correct\": %d, \"accepted_zero_particle\": %d, \"aborted_retries\": %d, \"total_attempts\": %d, \"exact_word_match\": %v }}\n",
			tx.bits_correct, tx.accepted_zero_particle, tx.aborted_trials, tx.total_attempts, tx.msg_sent == tx.msg_received)
		strings.write_string(&sb, "  },\n")
	}

	// ---- CRUCIBLE 4: Direct Collision with PHYSIS Living Gel (256 Cells = 128 Hot + 128 Cold) ----
	{
		labels := [6]string{"classical_direct", "classic_ev1993", "zeno_N32", "zeno_N64", "zeno_N128", "zeno_N256"}
		modes  := [6]int{0, 1, 2, 2, 2, 2}
		sps    := [6]elz.Pythag_Splitter{elz.SP_N2, elz.SP_N2, elz.SP_N32, elz.SP_N64, elz.SP_N128, elz.SP_N256}

		strings.write_string(&sb, "  \"c4_physis_living_gel_256\": [\n")
		for i in 0 ..< 6 {
			gp := elz.elz_probe_living_gel(modes[i], sps[i], 128, 128, u64(400400 + i))
			fmt.printf("4. PHYSIS Gel %-16s| acc=%3d/256 | hot_preserved=%3d/128  hot_scarred=%3d/128  mean_scar_dK=%.2f\n",
				labels[i], gp.classified_ok, gp.hot_preserved, gp.hot_scarred, f64(gp.mean_scar_dk_x100)/100.0)
			comma := "," if i < 5 else ""
			fmt.sbprintf(&sb, "    {{ \"policy\": \"%s\", \"classified_ok\": %d, \"hot_preserved\": %d, \"hot_scarred\": %d, \"mean_scar_dk_x100\": %d }}%s\n",
				labels[i], gp.classified_ok, gp.hot_preserved, gp.hot_scarred, gp.mean_scar_dk_x100, comma)
		}
		strings.write_string(&sb, "  ],\n")
	}

	// ---- CRUCIBLE 5: Honest Failure Boundary #1 — Semi-Transparent / Imperfect Bombs (N = 64) ----
	{
		opacities := [7]u32{0, 100_000, 250_000, 500_000, 750_000, 900_000, 1_000_000}
		strings.write_string(&sb, "  \"c5_semitransparent_bomb_N64\": [\n")
		for i in 0 ..< len(opacities) {
			op := opacities[i]
			o := elz.elz_zeno_eval(elz.SP_N64, op)
			fmt.printf("5. Opacity=%7d_ppm   | IFM(A)=%7d_ppm  Boom=%7d_ppm  FalseEmpty(B)=%7d_ppm (norm=%d)\n",
				op, o.p_port_a_ppm, o.p_boom_ppm, o.p_port_b_ppm, o.total_ppm)
			comma := "," if i < len(opacities) - 1 else ""
			fmt.sbprintf(&sb, "    {{ \"opacity_ppm\": %d, \"p_ifm_a_ppm\": %d, \"p_boom_ppm\": %d, \"p_empty_b_ppm\": %d, \"total_ppm\": %d }}%s\n",
				op, o.p_port_a_ppm, o.p_boom_ppm, o.p_port_b_ppm, o.total_ppm, comma)
		}
		strings.write_string(&sb, "  ],\n")
	}

	// ---- CRUCIBLE 6: Honest Failure Boundary #2 — Arm Phase Decoherence Wall & Finite-N Goldilocks Peak ----
	{
		// Sweep N = 4, 8, 16, 32, 64, 128, 256 under 5.72 deg/cycle random phase jitter (32 seeds each!)
		// Joint score = (Empty->B_ppm * Bomb->IFM_ppm) / 1_000_000 -> peaks at intermediate N* under noise!
		ladder := [7]elz.Pythag_Splitter{elz.SP_N4, elz.SP_N8, elz.SP_N16, elz.SP_N32, elz.SP_N64, elz.SP_N128, elz.SP_N256}
		seeds :: 32

		strings.write_string(&sb, "  \"c6_phase_decoherence_goldilocks\": [\n")
		for i in 0 ..< len(ladder) {
			sp := ladder[i]
			bmb := elz.elz_zeno_eval(sp, 1_000_000)
			sum_empty_b: u64 = 0
			for s in 0 ..< seeds {
				emp_j := elz.elz_zeno_under_phase_jitter(sp, false, elz.PHASE_6DEG, u64(600600 + i * 100 + s))
				sum_empty_b += u64(emp_j.p_port_b_ppm)
			}
			mean_emp_b := u32(sum_empty_b / seeds)
			joint_ppm := u32((u64(mean_emp_b) * u64(bmb.p_port_a_ppm)) / 1_000_000)
			fmt.printf("6. Jitter 5.72deg N=%3d  | Empty->B_mean=%7d_ppm  Bomb_IFM=%7d_ppm  Joint_Goldilocks=%7d_ppm\n",
				sp.n, mean_emp_b, bmb.p_port_a_ppm, joint_ppm)
			comma := "," if i < len(ladder) - 1 else ""
			fmt.sbprintf(&sb, "    {{ \"N\": %d, \"empty_b_jitter_mean_ppm\": %d, \"bomb_ifm_ppm\": %d, \"joint_score_ppm\": %d }}%s\n",
				sp.n, mean_emp_b, bmb.p_port_a_ppm, joint_ppm, comma)
		}
		strings.write_string(&sb, "  ]\n")
	}

	strings.write_string(&sb, "}\n")
	werr := os.write_entire_file(out_path, transmute([]u8)strings.to_string(sb))
	if werr != nil {
		fmt.eprintf("ERROR writing %s: %v\n", out_path, werr)
		os.exit(1)
	}
	fmt.printf("\nWrote deterministic ELITZUR-A001 JSON -> %s (elapsed: %.3f s)\n", out_path, time.duration_seconds(time.since(t0)))
}
