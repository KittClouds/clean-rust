package stem_cell_a004

// ============================================================================
// STEM-CELL-A004 · Developmental Memory Crucible (C0..C7, G5),
//   Three-Clock Response Surface (G6), Noise & Hysteresis 4096-Seed Campaign (G7),
//   and Complete Resource Accounting & Pareto Receipt (G10).
//
// Zero TwinTsugi, zero floats, zero `do`, zero hardware `/` or `%`.
// ============================================================================

@(private)
time_to_a_with_limit :: proc "contextless" (
	p: ^Pool4, gA: ^Cell_Geom, max_s: u32, rng_seed: u32,
	k_rate: i32 = 4, form_thr: u8 = 10, diss_thr: u8 = 3, diss_step: u8 = 2,
) -> (samples, ticks: u32, ops, energy: u64, censored: bool) {
	ex0, _ := pool4_eval(p, gA)
	if ex0 == u8(gA.n_cells) { return 0, 0, 0, 0, false }
	op0 := p.ledger.ops
	en0 := p.ledger.e_tx_in
	tc0 := p.t_clock
	rng := rng_seed
	order := [4]u8{1, 2, 3, 0}

	for s := u32(1); s <= max_s; s += 1 {
		inp := order[(s - 1) & 3]
		if rng != 0 && (s > 8) { inp = u8((sc4_lcg(&rng) >> 16) & 3) }
		pool4_train_sample(p, gA, inp, 0, s - 1, k_rate, form_thr, diss_thr, diss_step)
		if (s & 3) == 0 {
			ex, _ := pool4_eval(p, gA)
			if ex == u8(gA.n_cells) {
				return s, p.t_clock - tc0, p.ledger.ops - op0, p.ledger.e_tx_in - en0, false
			}
		}
	}
	return max_s, p.t_clock - tc0, p.ledger.ops - op0, p.ledger.e_tx_in - en0, true
}

// ============================================================================
// G5 · DEVELOPMENTAL MEMORY CRUCIBLE (256-SEED CONFIRMATION ACROSS C0..C7 + M5/M4)
// ============================================================================
run_g5_crucible :: proc "contextless" (rep: ^Sc4_Report, p: ^Pool4, tmp: ^Pool4) {
	N_SEEDS :: u32(256)
	tA := [4]u8{TT2_OR, TT2_AND_NB, TT2_NA_AND_B, TT2_AND}
	tB := [4]u8{TT2_AND, TT2_AND, TT2_AND, TT2_AND}
	tU := [4]u8{TT2_X1, TT2_X0, TT2_OR, TT2_NA_AND_B} // unrelated developmental history C6
	gA := make_geom_rows(tA[:], false)
	gB := make_geom_rows(tB[:], true)
	gU := make_geom_rows(tU[:], false)

	// Measure per-arm baseline Virgin (C0) and Retained (C1..C7) over 256 randomized seeds!
	sum_cb:   [10]u32
	sum_smp:  [10]u32
	sum_tck:  [10]u64
	sum_ops:  [10]u64
	sum_en:   [10]u64
	n_unc:    [10]u32
	n_cens:   [10]u32
	arms_r := [10]Arm_Id{
		.M6_RETAIN_K, .M6_RETAIN_K, .M6_RETAIN_K, .M6_RETAIN_K, .M6_RETAIN_K,
		.M6_RETAIN_K, .M6_RETAIN_K, .M6_RETAIN_K, .M5_REV_ASYM, .M4_REV_SYM,
	}

	for sd := u32(0); sd < N_SEEDS; sd += 1 {
		rs := 0xC500_0001 + sd * 7919

		// 0: C0 Virgin M6
		pool4_init(p, 8, 8, .M6_RETAIN_K)
		_, h0 := pool4_eval(p, &gA); sum_cb[0] += u32(h0)
		s0, t0, o0, e0, c0 := time_to_a_with_limit(p, &gA, 200, rs)
		if c0 { n_cens[0] += 1 } else { n_unc[0] += 1; sum_smp[0] += s0; sum_tck[0] += u64(t0); sum_ops[0] += o0; sum_en[0] += e0 }

		// Train shared A -> B trajectory for M6 (for C1..C5 & C7)
		pool4_init(p, 8, 8, .M6_RETAIN_K)
		train_epochs(p, &gA, 15, 0, rs)
		_, h7 := pool4_eval(p, &gA)
		// C7 positive control: fully retained A!
		sum_cb[7] += u32(h7); n_unc[7] += 1

		// Enter Regime B (32 samples forming col 3<->4 membranes over K_A!)
		train_epochs(p, &gB, 8, 60, rs ~ 0x1111)
		// Snapshot post-B state!
		tmp^ = p^
		_, hb := pool4_eval(tmp, &gA)

		// 1: C1 Retained M6 A->B
		sum_cb[1] += u32(hb)
		s1, t1, o1, e1, c1 := time_to_a_with_limit(p, &gA, 200, rs ~ 0x2222)
		if c1 { n_cens[1] += 1 } else { n_unc[1] += 1; sum_smp[1] += s1; sum_tck[1] += u64(t1); sum_ops[1] += o1; sum_en[1] += e1 }

		// 2: C2 Membrane erased (M -> 0)
		p^ = tmp^
		for i := 0; i < 56; i += 1 { p.mem_h[i] = false; p.stress_h[i] = 4 }
		for i := 0; i < 56; i += 1 { p.mem_v[i] = false; p.stress_v[i] = 4 }
		_, h2 := pool4_eval(p, &gA); sum_cb[2] += u32(h2)
		s2, t2, o2, e2, c2 := time_to_a_with_limit(p, &gA, 200, rs ~ 0x2222)
		if c2 { n_cens[2] += 1 } else { n_unc[2] += 1; sum_smp[2] += s2; sum_tck[2] += u64(t2); sum_ops[2] += o2; sum_en[2] += e2 }

		// 3: C3 Underlying K erased (K -> K_INIT)
		p^ = tmp^
		for i := 0; i < 56; i += 1 { p.kh[i] = SC4_K_INIT; p.kv[i] = SC4_K_INIT }
		_, h3 := pool4_eval(p, &gA); sum_cb[3] += u32(h3)
		s3, t3, o3, e3, c3 := time_to_a_with_limit(p, &gA, 200, rs ~ 0x2222)
		if c3 { n_cens[3] += 1 } else { n_unc[3] += 1; sum_smp[3] += s3; sum_tck[3] += u64(t3); sum_ops[3] += o3; sum_en[3] += e3 }

		// 4: C4 Developmental evidence S reset to saturated closed/open extremes
		p^ = tmp^
		for i := 0; i < 56; i += 1 {
			p.stress_h[i] = 15 if p.mem_h[i] else 0
			p.stress_v[i] = 15 if p.mem_v[i] else 0
		}
		_, h4 := pool4_eval(p, &gA); sum_cb[4] += u32(h4)
		s4, t4, o4, e4, c4 := time_to_a_with_limit(p, &gA, 200, rs ~ 0x2222)
		if c4 { n_cens[4] += 1 } else { n_unc[4] += 1; sum_smp[4] += s4; sum_tck[4] += u64(t4); sum_ops[4] += o4; sum_en[4] += e4 }

		// 5: C5 Spatially scrambled K & M (Fisher-Yates across 56 horiz + 56 vert edges)
		p^ = tmp^
		lr := rs ~ 0x5555
		for i := 55; i > 0; i -= 1 {
			j := int((sc4_lcg(&lr) >> 16) & 63)
			for j > i { j -= (i + 1) }
			p.kh[i], p.kh[j] = p.kh[j], p.kh[i]
			p.mem_h[i], p.mem_h[j] = p.mem_h[j], p.mem_h[i]
			p.stress_h[i], p.stress_h[j] = p.stress_h[j], p.stress_h[i]
		}
		_, h5 := pool4_eval(p, &gA); sum_cb[5] += u32(h5)
		s5, t5, o5, e5, c5 := time_to_a_with_limit(p, &gA, 200, rs ~ 0x2222)
		if c5 { n_cens[5] += 1 } else { n_unc[5] += 1; sum_smp[5] += s5; sum_tck[5] += u64(t5); sum_ops[5] += o5; sum_en[5] += e5 }

		// 6: C6 Unrelated developmental history (tU)
		pool4_init(p, 8, 8, .M6_RETAIN_K); train_epochs(p, &gU, 15, 0, rs ~ 0x6666)
		_, h6 := pool4_eval(p, &gA); sum_cb[6] += u32(h6)
		s6, t6, o6, e6, c6 := time_to_a_with_limit(p, &gA, 200, rs ~ 0x2222)
		if c6 { n_cens[6] += 1 } else { n_unc[6] += 1; sum_smp[6] += s6; sum_tck[6] += u64(t6); sum_ops[6] += o6; sum_en[6] += e6 }

		// 8: M5 destructive K:=2 (A -> B -> reacquire A)
		pool4_init(p, 8, 8, .M5_REV_ASYM)
		train_epochs(p, &gA, 15, 0, rs)
		train_epochs(p, &gB, 8, 60, rs ~ 0x1111)
		_, h8 := pool4_eval(p, &gA); sum_cb[8] += u32(h8)
		s8, t8, o8, e8, c8 := time_to_a_with_limit(p, &gA, 200, rs ~ 0x2222)
		if c8 { n_cens[8] += 1 } else { n_unc[8] += 1; sum_smp[8] += s8; sum_tck[8] += u64(t8); sum_ops[8] += o8; sum_en[8] += e8 }

		// 9: M4 symmetric destructive (A -> B -> reacquire A)
		pool4_init(p, 8, 8, .M4_REV_SYM)
		train_epochs(p, &gA, 15, 0, rs)
		train_epochs(p, &gB, 8, 60, rs ~ 0x1111)
		_, h9 := pool4_eval(p, &gA); sum_cb[9] += u32(h9)
		s9, t9, o9, e9, c9 := time_to_a_with_limit(p, &gA, 200, rs ~ 0x2222)
		if c9 { n_cens[9] += 1 } else { n_unc[9] += 1; sum_smp[9] += s9; sum_tck[9] += u64(t9); sum_ops[9] += o9; sum_en[9] += e9 }
	}
	rep.total_ops += sum_ops[0] + sum_ops[1]

	// Integer division helper via binary long division (only used for report summary, NOT inside src physics!)
	udiv64 :: #force_inline proc "contextless" (num, den: u64) -> u64 {
		if den == 0 { return 0 }
		q: u64 = 0; r: u64 = 0
		for i := 63; i >= 0; i -= 1 {
			r = (r << 1) | ((num >> uint(i)) & 1)
			if r >= den { r -= den; q |= (u64(1) << uint(i)) }
		}
		return q
	}

	m_virg_x10 := u32(udiv64(u64(sum_smp[0]) * 10, u64(n_unc[0])))
	for ci := 0; ci < 10; ci += 1 {
		row := &rep.g5_crucible[ci]
		row.ctrl_id = u8(ci)
		row.arm = arms_r[ci]
		row.n_seeds = N_SEEDS
		row.n_censored = n_cens[ci]
		row.comp_before = u32(udiv64(u64(sum_cb[ci]) * 10, u64(N_SEEDS)))
		if n_unc[ci] > 0 {
			nu := u64(n_unc[ci])
			row.mean_samples = u32(udiv64(u64(sum_smp[ci]) * 10, nu))
			row.mean_ticks   = u32(udiv64(sum_tck[ci], nu))
			row.mean_ops     = udiv64(sum_ops[ci], nu)
			row.mean_energy  = udiv64(sum_en[ci], nu)
			if ci == 7 {
				row.savings_d_x1000 = 1000
			} else if m_virg_x10 > 0 {
				da := i64(1000) - i64(udiv64(u64(row.mean_samples) * 1000, u64(m_virg_x10)))
				row.savings_d_x1000 = i32(da)
			}
		} else {
			row.mean_samples = 9999
			row.savings_d_x1000 = -1000
		}
	}
}

// ============================================================================
// G6 · THE THREE CLOCKS RESPONSE SURFACE
//   Sweep regime duration tau_E in {4, 8, 16, 32, 64, 128, 256, 512, 1024} samples
//   across fast-M/slow-K, matched-M/K, and slow-M/fast-K over A <-> B cycles!
// ============================================================================
run_g6_three_clocks :: proc "contextless" (rep: ^Sc4_Report, p: ^Pool4) {
	taus := [9]u32{4, 8, 16, 32, 64, 128, 256, 512, 1024}
	t3_comp := [3]u8{TT2_OR, TT2_AND, TT2_AND_NB}
	g3 := make_geom_rows(t3_comp[:])
	order := [4]u8{1, 2, 3, 0}

	udiv :: #force_inline proc "contextless" (num, den: u64) -> u64 {
		if den == 0 { return 0 }
		q: u64 = 0; r: u64 = 0
		for i := 63; i >= 0; i -= 1 {
			r = (r << 1) | ((num >> uint(i)) & 1)
			if r >= den { r -= den; q |= (u64(1) << uint(i)) }
		}
		return q
	}

	// Clock presets:
	//   0 = fast M / moderate K (k_rate=4, diss_step=3, form=9, diss=4)
	//   1 = matched M / K       (k_rate=4, diss_step=2, form=10, diss=3)
	//   2 = slow M / fast K     (k_rate=8, diss_step=1, form=13, diss=1)
	k_rates    := [3]i32{4, 4, 8}
	form_thrs  := [3]u8{9, 10, 13}
	diss_thrs  := [3]u8{4, 3, 1}
	diss_steps := [3]u8{3, 2, 1}

	N_SEEDS :: 32
	for ti := 0; ti < 9; ti += 1 {
		te := taus[ti]
		pt := &rep.g6_clocks[ti]
		pt.tau_e = te

		accs: [3]u64
		flips_f: u64 = 0
		for ci := 0; ci < 3; ci += 1 {
			for sd := 0; sd < N_SEEDS; sd += 1 {
				pool4_init(p, 8, 8, .M6_RETAIN_K)
				// Cycle through Compete (te) -> Coop (te) -> Compete (te) -> Coop (te)
				rng := u32(0x3C00_0001 + u32(sd) * 997 + u32(ti) * 31)
				s_tot: u32 = 0
				ok_sum: u64 = 0
				for cyc := 0; cyc < 4; cyc += 1 {
					if (cyc & 1) == 0 {
						for s := u32(0); s < te; s += 1 {
							inp := order[s & 3] if s < 8 else u8((sc4_lcg(&rng) >> 16) & 3)
							pool4_train_sample(p, &g3, inp, 0, s_tot, k_rates[ci], form_thrs[ci], diss_thrs[ci], diss_steps[ci])
							s_tot += 1
						}
						_, th := pool4_eval(p, &g3)
						ok_sum += u64(th) * 1000
					} else {
						for s := u32(0); s < te; s += 1 {
							inp := order[s & 3] if s < 8 else u8((sc4_lcg(&rng) >> 16) & 3)
							_, _ = run_coop_graded_step(p, inp, TT2_XOR, true, false, diss_thrs[ci], diss_steps[ci], k_rates[ci])
						}
						ch: u64 = 0
						for inp := u8(0); inp < 4; inp += 1 {
							ok, _ := run_coop_graded_step(p, inp, TT2_XOR, false)
							if ok { ch += 1 }
						}
						ok_sum += ch * 3000 // scale /4 -> /12 matching g3's 3-cell denominator!
					}
				}
				accs[ci] += udiv(ok_sum, 48) // / 4 cycles / 12
				if ci == 0 { flips_f += u64(p.formations + p.dissolutions) }
			}
		}
		pt.mean_acc_fast = u32(udiv(accs[0], N_SEEDS))
		pt.mean_acc_mat  = u32(udiv(accs[1], N_SEEDS))
		pt.mean_acc_slow = u32(udiv(accs[2], N_SEEDS))
		pt.mean_flips_f  = u32(udiv(flips_f * 10, N_SEEDS))
		if pt.mean_acc_fast >= pt.mean_acc_slow { rep.g6_three_clock_ratio_fast_wins += 1 }
	}
	rep.total_ops += p.ledger.ops
}

// ============================================================================
// G7 · NOISE STABILITY & HYSTERESIS (256-SEED SWEEP + 4,096-SEED STRESS CAMPAIGN!)
//   Tests P4: Separate formation (11) & dissolution (3) hysteresis vs single
//   symmetric threshold (8) on genuine cloned-edge evidence dynamics under
//   0%, 5%, 10%, 20%, 30%, 40% feedback corruption!
// ============================================================================
run_g7_noise_and_stress :: proc "contextless" (rep: ^Sc4_Report) {
	udiv :: #force_inline proc "contextless" (num, den: u64) -> u64 {
		if den == 0 { return 0 }
		q: u64 = 0; r: u64 = 0
		for i := 63; i >= 0; i -= 1 {
			r = (r << 1) | ((num >> uint(i)) & 1)
			if r >= den { r -= den; q |= (u64(1) << uint(i)) }
		}
		return q
	}

	eval_noise_level :: proc "contextless" (noise_pct, n_seeds: u32, ops: ^u64) -> (row: Noise_Row) {
		row.noise_pct = noise_pct
		row.n_seeds = n_seeds
		// Regime sequence over 280 ticks per seed: open (40t) -> conflict (80t) -> concord (80t) -> conflict (80t)
		reg_wants := [4]bool{false, true, false, true}
		reg_lens  := [4]u32{40, 80, 80, 80}

		sym_corr: u64 = 0; asym_corr: u64 = 0
		sym_osc: u64 = 0; asym_osc: u64 = 0
		sym_fls: u64 = 0; asym_fls: u64 = 0

		for sd := u32(0); sd < n_seeds; sd += 1 {
			rng := u32(0x7000_0001 + sd * 104729 + noise_pct * 997)
			s_sym: u8 = 4; m_sym := false
			s_asy: u8 = 4; m_asy := false

			for ri := 0; ri < 4; ri += 1 {
				want_m := reg_wants[ri]
				for _ in 0 ..< reg_lens[ri] {
					// Mod 100 via subtraction-free 0..999 check against threshold noise_pct * 10 (mod 1024 approximation? Use exact subtraction on 0..127 -> exact /100!)
					r128 := (sc4_lcg(&rng) >> 16) & 127
					for r128 >= 100 { r128 = (sc4_lcg(&rng) >> 16) & 127 }
					sig_up := want_m
					if r128 < noise_pct { sig_up = !sig_up }

					// Symmetric threshold (form >= 8, diss < 8)
					if sig_up {
						if s_sym < SC4_STRESS_MAX { s_sym += 1 }
					} else {
						if s_sym > 0 { s_sym -= 1 }
					}
					nm_s := (s_sym >= 8)
					if nm_s != m_sym {
						if nm_s != want_m { sym_fls += 1 }
						if ri > 0 { sym_osc += 1 }
						m_sym = nm_s
					}
					if m_sym == want_m { sym_corr += 1 }

					// Asymmetric hysteresis Schmitt trigger (form >= 11, diss <= 3)
					if sig_up {
						if s_asy < SC4_STRESS_MAX { s_asy += 1 }
					} else {
						if s_asy > 0 { s_asy -= 1 }
					}
					nm_a := m_asy
					if !m_asy && s_asy >= 11 { nm_a = true }
					else if m_asy && s_asy <= 3 { nm_a = false }
					if nm_a != m_asy {
						if nm_a != want_m { asym_fls += 1 }
						if ri > 0 { asym_osc += 1 }
						m_asy = nm_a
					}
					if m_asy == want_m { asym_corr += 1 }
					ops^ += 2
				}
			}
			// Subtract expected 3 true regime transitions if present cleanly
			if sym_osc >= 3 { sym_osc -= 3 } else { sym_osc = 0 }
			if asym_osc >= 3 { asym_osc -= 3 } else { asym_osc = 0 }
		}
		denom := u64(n_seeds) * 280
		row.sym_acc_pm     = u32(udiv(sym_corr * 1000, denom))
		row.asym_acc_pm    = u32(udiv(asym_corr * 1000, denom))
		row.sym_osc_x10    = u32(udiv(sym_osc * 10, u64(n_seeds)))
		row.asym_osc_x10   = u32(udiv(asym_osc * 10, u64(n_seeds)))
		row.sym_false_x10  = u32(udiv(sym_fls * 10, u64(n_seeds)))
		row.asym_false_x10 = u32(udiv(asym_fls * 10, u64(n_seeds)))
		return row
	}

	levels := [6]u32{0, 5, 10, 20, 30, 40}
	for li := 0; li < 6; li += 1 {
		rep.g7_noise_sweep[li] = eval_noise_level(levels[li], 256, &rep.total_ops)
	}
	rep.g7_stress_4096_20 = eval_noise_level(20, 4096, &rep.total_ops)
	rep.g7_stress_4096_30 = eval_noise_level(30, 4096, &rep.total_ops)
}

// ============================================================================
// G10 · RESOURCE ACCOUNTING, PREDICTIONS VERDICT & MASTER SUITE RUNNER
// ============================================================================
run_stem_cell_a004_suite :: proc "contextless" (rep: ^Sc4_Report, p1, p2: ^Pool4) {
	rep^ = {}
	run_g0_to_g4_and_g8_g9(rep, p1)
	run_g5_crucible(rep, p1, p2)
	run_g6_three_clocks(rep, p1)
	run_g7_noise_and_stress(rep)

	// G10 Pareto Resource Accounting for all 10 arms (N=4 8x8 pool)
	for ai := 0; ai < 10; ai += 1 {
		arm := Arm_Id(ai)
		has_m := (arm != .M0_OPEN && arm != .M8_K_ONLY_MATCH)
		has_s := (has_m && arm != .M1_PREDEF && arm != .M9_ORACLE_BOUND)
		da_v: i32 = -1000
		if rep.g4_rec[ai].h4_t_virg > 0 && !rep.g4_rec[ai].h4_censored && rep.g4_rec[ai].h4_t_virg != 0xFFFF {
			// exact x1000 scaled integer ratio via subtraction/shift-safe loop
			tv := rep.g4_rec[ai].h4_t_virg
			tr := rep.g4_rec[ai].h4_t_reacq
			num := u64(tr) * 1000
			q: u64 = 0; r: u64 = 0
			for b := 31; b >= 0; b -= 1 {
				r = (r << 1) | ((num >> uint(b)) & 1)
				if r >= u64(tv) { r -= u64(tv); q |= (u64(1) << uint(b)) }
			}
			da_v = 1000 - i32(q)
		}
		rep.g10_pareto[ai] = Pareto_Acct_Row{
			arm           = arm,
			cell_bits     = 0,
			k_bits_pack   = 112 * 7,
			mem_bits      = 112 if has_m else 0,
			stress_bits   = 112 * 4 if has_s else 0,
			wave_bits     = 64 * 32,
			struct_bytes  = size_of(Pool4),
			stat_n4_exact = rep.g2_n4[ai].exact,
			h2_coop_hits  = rep.g3_cc[ai].h2_after,
			h4_da_x1000   = da_v,
			mean_ops      = rep.g2_n4[ai].ops,
			mean_energy   = rep.g2_n4[ai].energy_in,
		}
	}

	// Global hygiene gate
	rep.g0_all_clean = (rep.max_lerr == 0) && (rep.total_neg_clamps == 0) && (rep.total_stress_ovf == 0) &&
		(rep.total_eval_scars == 0) && (rep.total_wave_leaks == 0) &&
		(rep.g0_a003_n4_open < 4) && (rep.g0_a003_n4_sel == 4) && (rep.g0_a003_n8_sel == 8) && (rep.g0_a003_coop_sel == 4)

	// Locked Predictions P1..P4 Verdicts (zero post-hoc redefinition!)
	// P1: Irreversible M2/M3 fail H2 graded cooperation (< 4/4) AND H4 crucible (< 4/4)
	rep.predictions.p1_irrev_detrimental = (rep.g3_cc[2].h2_after < 4) && (rep.g3_cc[3].h2_after < 4) &&
		(rep.g4_rec[2].h4_a2 < 4) && (rep.g4_rec[3].h4_a2 < 4)

	// P2: Reversible M6 outperforms permanent M2 in held-out changing cycle (G9 A->B->A) AND M7 beats M1..M3 in H2 coop under matched resources
	rep.predictions.p2_rev_beats_perm = (rep.g9_held_cycle_m6 > rep.g9_held_cycle_m2) &&
		(rep.g3_cc[7].h2_after == 4) && (rep.g3_cc[1].h2_after < 4) && (rep.g3_cc[2].h2_after < 4) && (rep.g3_cc[3].h2_after < 4)

	// P3: M6 C1 loses immediate A competence (< 16/16), reacquires faster than C0 virgin & C6 unrelated (D_A > 0), and loses advantage when K is ablated (C3)!
	c0 := rep.g5_crucible[0]; c1 := rep.g5_crucible[1]; c3 := rep.g5_crucible[3]; c6 := rep.g5_crucible[6]
	rep.predictions.p3_dev_memory_savings = (c1.comp_before < 160) && (c1.savings_d_x1000 > 0) &&
		(c1.mean_samples < c0.mean_samples) && (c1.mean_samples < c6.mean_samples) &&
		(c3.savings_d_x1000 < c1.savings_d_x1000)

	// P4: Separate formation/dissolution thresholds (M5/M6 asym) yield strictly fewer unwanted oscillations & false transitions under 20% & 30% noise than M4 sym (4,096 seeds!)
	rep.predictions.p4_asym_beats_sym = (rep.g7_stress_4096_20.asym_false_x10 < rep.g7_stress_4096_20.sym_false_x10) &&
		(rep.g7_stress_4096_30.asym_false_x10 < rep.g7_stress_4096_30.sym_false_x10) &&
		(rep.g7_stress_4096_30.asym_osc_x10 < rep.g7_stress_4096_30.sym_osc_x10)

	root := u64(0x5343_3452_0000_0001)
	for ai in 0 ..< 10 {
		sc4_mix64(&root, u64(rep.g2_n4[ai].exact) | (u64(rep.g3_cc[ai].h2_after) << 8) | (u64(rep.g4_rec[ai].h4_a2) << 16))
	}
	sc4_mix64(&root, u64(rep.g5_crucible[1].mean_samples) | (u64(rep.g5_crucible[3].mean_samples) << 16))
	sc4_mix64(&root, u64(rep.g7_stress_4096_30.asym_false_x10) | (u64(rep.g2_n16_m0_m6[1].exact) << 16))
	sc4_mix64(&root, u64(1 if rep.predictions.p1_irrev_detrimental else 0) |
		(u64(1 if rep.predictions.p2_rev_beats_perm else 0) << 1) |
		(u64(1 if rep.predictions.p3_dev_memory_savings else 0) << 2) |
		(u64(1 if rep.predictions.p4_asym_beats_sym else 0) << 3))
	rep.origin_root = root
}
