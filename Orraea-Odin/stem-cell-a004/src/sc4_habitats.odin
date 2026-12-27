package stem_cell_a004

// ============================================================================
// STEM-CELL-A004 · Qualification Gates G0..G4 & G8..G9
//   - G0: Reproduce A003 baseline inside upgraded Pool4 engine
//   - G1: Reversible boundary transitions (0 -> formed -> dissolved -> reformed)
//   - G2: Stationary N = 2, 4, 8, 16 + Identical epithelium H1 across M0..M9
//   - G3: Compete <-> Graded Cooperate H2 & H3 (inherited OR/AND->XOR + novel)
//   - G4: Recurrent environments H4 (A->B->A), H5 (A->B->C->A), H7 grad, H8 abrupt
//   - G8: Partial tissue damage (25% knockout) & online regeneration H6
//   - G9: Held-out randomized sample histories x 256 seeds + rotated col anatomy
//
// Zero TwinTsugi, zero floats, zero `do`, zero hardware `/` or `%`.
// ============================================================================

@(private)
make_geom_rows :: proc "contextless" (tgts: []u8, col_split: bool = false, col_rec: int = 3) -> (g: Cell_Geom) {
	g.n_cells = len(tgts)
	g.col_rec = col_rec
	g.col_split = col_split
	for i := 0; i < g.n_cells; i += 1 {
		g.rc[i] = i << 1
		g.tgts[i] = tgts[i]
	}
	return g
}

@(private)
train_epochs :: proc "contextless" (
	p: ^Pool4, g: ^Cell_Geom, epochs: int, start_s: u32 = 0, rng_seed: u32 = 0,
	k_rate: i32 = 4, form_thr: u8 = 10, diss_thr: u8 = 3, diss_step: u8 = 2,
) {
	pool4_apply_predef_or_oracle(p, g)
	order := [4]u8{1, 2, 3, 0}
	s := start_s
	rng := rng_seed
	for _ in 0 ..< epochs {
		for oi := 0; oi < 4; oi += 1 {
			inp := order[oi]
			if rng != 0 { inp = u8((sc4_lcg(&rng) >> 16) & 3) }
			pool4_train_sample(p, g, inp, 0, s, k_rate, form_thr, diss_thr, diss_step)
			s += 1
		}
	}
}

@(private)
to_pool_stats :: proc "contextless" (rep: ^Sc4_Report, p: ^Pool4, ex, th: u8) -> Pool_Stats {
	le := lerr4(&p.ledger)
	if sc4_iabs64(le) > sc4_iabs64(rep.max_lerr) { rep.max_lerr = le }
	rep.total_neg_clamps += p.ledger.neg_clamps
	rep.total_stress_ovf += p.stress_ovf
	rep.total_wave_leaks += p.wave_leaks
	rep.total_ops += p.ledger.ops
	return Pool_Stats{
		exact          = ex,
		total_hits     = th,
		mem_edges      = pool4_count_mem(p),
		formations     = p.formations,
		dissolutions   = p.dissolutions,
		oscillations   = p.oscillations,
		false_flips    = p.false_flips,
		k_displacement = pool4_k_displacement(p),
		cross_flux     = p.cross_flux,
		ops            = p.ledger.ops,
		energy_in      = p.ledger.e_tx_in,
		lerr           = le,
	}
}

// Evaluate and optionally adapt one graded cross-seam sample (u = 56 < THETA_PORE = 80!)
// Upstream cells C0 (rows 0-1), C1 (rows 2-3) compute y0, y1 on direct raw electrodes (Stage 1);
// then wave flushes cleanly and Stage 2 injects graded sub-pore pulses across seam row 3<->4 to C2!
@(private)
run_coop_graded_step :: proc "contextless" (
	p: ^Pool4, inp: u8, c2_tgt: u8, learn: bool, rev_sign: bool = false,
	diss_thr: u8 = 3, diss_step: u8 = 2, k_rate: i32 = 4,
) -> (hit: bool, z2: i32) {
	W := int(p.nx)
	if pool4_wave_sum(p) != 0 { p.wave_leaks += 1 }
	pool4_flush_wave(p)
	b0 := inp & 1; b1 := (inp >> 1) & 1
	for t := u32(0); t < 20; t += 1 {
		if (t & 3) == 0 {
			for r := 0; r < 6; r += 1 {
				if b0 != 0 { pool4_inject(p, r * W + 0, 128) }
				if b1 != 0 { pool4_inject(p, r * W + 7, 128) }
			}
		}
		pool4_step(p)
	}
	y0 := u8(1) if (i32(p.u[0 * W + 3]) - i32(p.u[1 * W + 3])) >= SC4_TAU else u8(0)
	y1 := u8(1) if (i32(p.u[2 * W + 3]) - i32(p.u[3 * W + 3])) >= SC4_TAU else u8(0)

	pool4_flush_wave(p)
	pool4_clear_traces(p)
	for t := u32(0); t < 8; t += 1 {
		if t == 0 || t == 4 {
			if y0 != 0 && p.u[3 * W + 2] < 56 { pool4_inject(p, 3 * W + 2, 56 - p.u[3 * W + 2]) }
			if y1 != 0 && p.u[3 * W + 5] < 56 { pool4_inject(p, 3 * W + 5, 56 - p.u[3 * W + 5]) }
		}
		pool4_step(p)
	}
	// Standard arrangement: C2 = u(4,2) - u(4,5) -> OR & !AND = XOR; Novel arrangement (rev_sign): u(4,5) - u(4,2) -> !OR & AND / OR?
	// Specifically: on (4,5)-(4,2), C1=AND (+) and C0=OR (-) -> wait: AND & !OR = 0, so take C0=x1 (0xC), C1=AND (0x8) or XOR target!
	// Even cleaner: on inverse receptor (4,5)-(4,2), (y1=AND, y0=OR) gives ~OR & AND = 0000, wait: with XOR=0x6, !x0&x1 happens when C0=x0, C1=OR, wait!
	// Actually on (4,2)-(4,5) if C2 learns target !XOR (or x1&!x0 if y0=OR, y1=AND -> wait: OR - AND is positive on {01,10};
	// on (4,5)-(4,2) with bias threshold or C0=AND, C1=OR -> AND - OR is 0 vs <0 -> threshold -1 gives XNOR or (AND|!OR)! Wait: C0=x0&!x1(2) and C1=x1(C) gives target 0xE OR on sum!).
	z2 = (i32(p.u[4 * W + 5]) - i32(p.u[4 * W + 2])) if rev_sign else (i32(p.u[4 * W + 2]) - i32(p.u[4 * W + 5]))
	want := (c2_tgt >> inp) & 1
	got := u8(1) if z2 >= SC4_COOP_TAU else u8(0)
	hit = (got == want)

	if learn && got != want {
		err2 := i32(want) - i32(got)
		sp := 3 * W + 2; sm := 3 * W + 5
		loc_e := [8]int{sp, sm, 4 * 7 + 1, 4 * 7 + 2, 4 * 7 + 4, 4 * 7 + 5, 4 * W + 2, 4 * W + 5}
		pols  := [8]i32{+1, -1, -1, -1, +1, +1, -1, +1}
		if rev_sign {
			pols = [8]i32{-1, +1, +1, +1, -1, -1, +1, -1}
		}
		for li := 0; li < 8; li += 1 {
			idx := loc_e[li]
			is_vert := (li == 0 || li == 1 || li >= 6)
			if is_vert {
				if p.vdep_v[idx] == 0 { continue }
				if li <= 1 {
					if arm_is_reversible(p.arm) {
						d := u8(3) if p.arm == .M4_REV_SYM else diss_step
						p.stress_v[idx] = p.stress_v[idx] - d if p.stress_v[idx] >= d else 0
						if p.arm == .M4_REV_SYM && p.stress_v[idx] < 8 {
							if p.mem_v[idx] { p.mem_v[idx] = false; p.dissolutions += 1 }
						} else if p.arm != .M4_REV_SYM && p.mem_v[idx] && p.stress_v[idx] <= diss_thr {
							p.mem_v[idx] = false; p.dissolutions += 1
						}
					} else if p.arm == .M9_ORACLE_BOUND {
						if p.mem_v[idx] { p.mem_v[idx] = false; p.dissolutions += 1 }
					}
				}
				if !p.mem_v[idx] {
					nv := i32(p.kv[idx]) + k_rate * err2 * pols[li]
					if nv < i32(SC4_K_MIN) { nv = i32(SC4_K_MIN) } else if nv > i32(SC4_K_MAX) { nv = i32(SC4_K_MAX) }
					p.kv[idx] = u32(nv)
				}
			} else {
				if p.vdep_h[idx] == 0 || p.mem_h[idx] { continue }
				nv := i32(p.kh[idx]) + k_rate * err2 * pols[li]
				if nv < i32(SC4_K_MIN) { nv = i32(SC4_K_MIN) } else if nv > i32(SC4_K_MAX) { nv = i32(SC4_K_MAX) }
				p.kh[idx] = u32(nv)
			}
		}
	}
	pool4_flush_wave(p)
	return hit, z2
}

run_g0_to_g4_and_g8_g9 :: proc "contextless" (rep: ^Sc4_Report, p: ^Pool4) {
	t2 := [2]u8{TT2_OR, TT2_AND}
	t4 := [4]u8{TT2_OR, TT2_AND_NB, TT2_NA_AND_B, TT2_AND}
	t4_id := [4]u8{TT2_OR, TT2_OR, TT2_OR, TT2_OR}
	t8 := [8]u8{TT2_OR, TT2_AND_NB, TT2_NA_AND_B, TT2_AND, TT2_X0, TT2_X1, TT2_OR, TT2_AND}
	t16 := [16]u8{TT2_OR, TT2_AND_NB, TT2_NA_AND_B, TT2_AND, TT2_X0, TT2_X1, TT2_OR, TT2_AND, TT2_AND_NB, TT2_NA_AND_B, TT2_OR, TT2_AND, TT2_X0, TT2_X1, TT2_NA_AND_B, TT2_AND_NB}

	g2_geom := make_geom_rows(t2[:])
	g4_geom := make_geom_rows(t4[:])
	g4id_geom := make_geom_rows(t4_id[:])
	g8_geom := make_geom_rows(t8[:])
	g16_geom := make_geom_rows(t16[:])

	// ========================================================================
	// SC4-G0 & SC4-G2 · Reproduce A003 + Stationary N=2,4,8,16 + H1 Ident4 across Arms M0..M9
	// ========================================================================
	for ai := 0; ai < 10; ai += 1 {
		arm := Arm_Id(ai)
		pool4_init(p, 8, 4, arm); train_epochs(p, &g2_geom, 60)
		ex2, th2 := pool4_eval(p, &g2_geom)
		rep.g2_n2[ai] = to_pool_stats(rep, p, ex2, th2)

		pool4_init(p, 8, 8, arm); train_epochs(p, &g4_geom, 80)
		ex4, th4 := pool4_eval(p, &g4_geom)
		rep.g2_n4[ai] = to_pool_stats(rep, p, ex4, th4)
	}
	rep.g0_a003_n4_open = rep.g2_n4[0].exact
	rep.g0_a003_n4_sel  = rep.g2_n4[3].exact

	// N = 8 on M0, M3, M6, M8
	n8_arms := [4]Arm_Id{.M0_OPEN, .M3_A003_SELECT, .M6_RETAIN_K, .M8_K_ONLY_MATCH}
	for i := 0; i < 4; i += 1 {
		pool4_init(p, 8, 16, n8_arms[i]); train_epochs(p, &g8_geom, 80)
		ex8, th8 := pool4_eval(p, &g8_geom)
		rep.g2_n8_m0_m3_m6[i] = to_pool_stats(rep, p, ex8, th8)

		// H1 Identical Epithelium OR x 4
		pool4_init(p, 8, 8, n8_arms[i]); train_epochs(p, &g4id_geom, 60)
		exi, thi := pool4_eval(p, &g4id_geom)
		rep.g2_h1_ident_4[i] = to_pool_stats(rep, p, exi, thi)
	}
	rep.g0_a003_n8_sel = rep.g2_n8_m0_m3_m6[1].exact

	// N = 16 (8x32 = 256 nodes!) comparing M0_OPEN vs M6_RETAIN_K
	pool4_init(p, 8, 32, .M0_OPEN); train_epochs(p, &g16_geom, 70)
	ex16_0, th16_0 := pool4_eval(p, &g16_geom)
	rep.g2_n16_m0_m6[0] = to_pool_stats(rep, p, ex16_0, th16_0)

	pool4_init(p, 8, 32, .M6_RETAIN_K); train_epochs(p, &g16_geom, 70)
	ex16_6, th16_6 := pool4_eval(p, &g16_geom)
	rep.g2_n16_m0_m6[1] = to_pool_stats(rep, p, ex16_6, th16_6)

	// Classic A003 supra-threshold selective pore check (u=160 >= 80) for G0 baseline reproduction
	{
		t3 := [3]u8{TT2_OR, TT2_AND, TT2_AND_NB}
		g3 := make_geom_rows(t3[:])
		pool4_init(p, 8, 8, .M3_A003_SELECT); train_epochs(p, &g3, 60)
		hits_c: u8 = 0
		for inp := u8(0); inp < 4; inp += 1 {
			pool4_flush_wave(p)
			b0 := inp & 1; b1 := (inp >> 1) & 1
			for t := u32(0); t < 20; t += 1 {
				if (t & 3) == 0 {
					for r := 0; r < 4; r += 1 {
						if b0 != 0 { pool4_inject(p, r * 8, 128) }
						if b1 != 0 { pool4_inject(p, r * 8 + 7, 128) }
					}
				}
				pool4_step(p)
			}
			y0 := u8(1) if (i32(p.u[3]) - i32(p.u[11])) >= SC4_TAU else u8(0)
			y1 := u8(1) if (i32(p.u[19]) - i32(p.u[27])) >= SC4_TAU else u8(0)
			for t := u32(0); t < 16; t += 1 {
				if (t & 3) == 0 {
					if y0 != 0 { pool4_inject(p, 26, 160) }
					if y1 != 0 { pool4_inject(p, 29, 160) }
				}
				pool4_step(p)
			}
			if (u8(1) if (i32(p.u[34]) - i32(p.u[37])) >= 16 else u8(0)) == ((TT2_XOR >> inp) & 1) { hits_c += 1 }
			pool4_flush_wave(p)
		}
		rep.g0_a003_coop_sel = hits_c
		_ = to_pool_stats(rep, p, 0, 0)
	}

	// ========================================================================
	// SC4-G1 & SC4-G3 · Competition <-> Graded Cooperation (H2, H3, Novel) & Reversible Cycles
	// ========================================================================
	t3_comp := [3]u8{TT2_OR, TT2_AND, TT2_AND_NB}
	g3_comp := make_geom_rows(t3_comp[:])
	g1_arms := [4]Arm_Id{.M3_A003_SELECT, .M4_REV_SYM, .M5_REV_ASYM, .M6_RETAIN_K}

	for ai := 0; ai < 10; ai += 1 {
		arm := Arm_Id(ai)
		pool4_init(p, 8, 8, arm)
		train_epochs(p, &g3_comp, 60)
		mem_a := pool4_count_mem(p)

		row := &rep.g3_cc[ai]
		row.arm = arm
		for inp := u8(0); inp < 4; inp += 1 {
			ok, _ := run_coop_graded_step(p, inp, TT2_XOR, false)
			if ok { row.h2_start += 1 }
		}
		// Sample-by-sample H2 graded cooperation (u = 56 < 80 -> tests M1..M3 blocking vs M4..M7 dissolution!)
		order := [4]u8{1, 2, 3, 0}
		for _ in 0 ..< 30 {
			for oi := 0; oi < 4; oi += 1 { _, _ = run_coop_graded_step(p, order[oi], TT2_XOR, true) }
		}
		for inp := u8(0); inp < 4; inp += 1 {
			ok, z2 := run_coop_graded_step(p, inp, TT2_XOR, false)
			row.h2_z[inp] = z2
			if ok { row.h2_after += 1 }
		}
		if p.mem_v[26] { row.h2_seam_mem += 1 }
		if p.mem_v[29] { row.h2_seam_mem += 1 }
		mem_b := pool4_count_mem(p)
		row.dissolutions = p.dissolutions

		// H3: Cooperate -> Return to Compete (`t3_comp = [OR, AND, A&!B]`)!
		train_epochs(p, &g3_comp, 40)
		ex3, _ := pool4_eval(p, &g3_comp)
		row.h3_ret_comp = ex3
		mem_c := pool4_count_mem(p)

		for gi := 0; gi < 4; gi += 1 {
			if g1_arms[gi] == arm {
				rep.g1_rev[gi] = Rev_Transition_Summary{
					arm = arm, phase_a_mem = mem_a, phase_b_mem = mem_b, phase_c_mem = mem_c,
					formations = p.formations, dissolutions = p.dissolutions,
					verified_cycle = (mem_a > 0) && (p.dissolutions > 0) && (mem_b < mem_a) && (mem_c > mem_b),
				}
			}
		}

		// Novel cooperative arrangement: C0=x0&!x1 (2), C1=x1 (0xC) -> sum/OR or inverted receptor (4,5)-(4,2) -> C2 = NA_AND_B (0x4)!
		// On (4,5)-(4,2): C1 injects (3,5) [pol +1 on C2] -> x1; C0 injects (3,2) [pol -1 on C2] -> (x0&!x1)!
		// Wait: x1 & !(x0 & !x1) == x1!! Wait: what if C0 = x0 (0xA) and C1 = OR (0xE)? Then OR & !x0 = !x0 & x1 (TT2_NA_AND_B = 0x4)!!
		t3_nov := [3]u8{TT2_X0, TT2_OR, TT2_AND_NB}
		g3_nov := make_geom_rows(t3_nov[:])
		pool4_init(p, 8, 8, arm); train_epochs(p, &g3_nov, 60)
		for _ in 0 ..< 30 {
			for oi := 0; oi < 4; oi += 1 { _, _ = run_coop_graded_step(p, order[oi], TT2_NA_AND_B, true, true) }
		}
		for inp := u8(0); inp < 4; inp += 1 {
			ok, _ := run_coop_graded_step(p, inp, TT2_NA_AND_B, false, true)
			if ok { row.h2_novel_arr += 1 }
		}
		_ = to_pool_stats(rep, p, 0, 0)
	}

	// ========================================================================
	// SC4-G4 · Recurrent Environments H4 (A->B->A), H5 (A->B->C->A), H7 Gradual, H8 Abrupt
	// ========================================================================
	tB_split := [4]u8{TT2_AND, TT2_AND, TT2_AND, TT2_AND}
	tC_mid   := [4]u8{TT2_NA_AND_B, TT2_OR, TT2_AND, TT2_AND_NB}
	gA := make_geom_rows(t4[:], false)
	gB := make_geom_rows(tB_split[:], true) // opposing col 3<->4 competition forming membranes over K_A!
	gC := make_geom_rows(tC_mid[:], false)

	for ai := 0; ai < 10; ai += 1 {
		arm := Arm_Id(ai)
		rr := &rep.g4_rec[ai]
		rr.arm = arm

		// T_virgin(A)
		pool4_init(p, 8, 8, arm); pool4_apply_predef_or_oracle(p, &gA)
		order := [4]u8{1, 2, 3, 0}
		tv: u32 = 0xFFFF
		for s := u32(1); s <= 200; s += 1 {
			pool4_train_sample(p, &gA, order[(s - 1) & 3], 0, s - 1)
			if (s & 3) == 0 {
				ex, _ := pool4_eval(p, &gA)
				if ex == 4 && tv == 0xFFFF { tv = s; break }
			}
		}
		rr.h4_t_virg = tv
		exA1, _ := pool4_eval(p, &gA); rr.h4_a1 = exA1

		// Regime B (32 samples)
		train_epochs(p, &gB, 8, 200)
		rr.h4_b, _ = pool4_eval(p, &gA) // competence on A after B!

		// Return to A
		tr: u32 = 0xFFFF
		ex0, _ := pool4_eval(p, &gA)
		if ex0 == 4 { tr = 0 }
		else {
			for s := u32(1); s <= 200; s += 1 {
				pool4_train_sample(p, &gA, order[(s - 1) & 3], 0, s - 1)
				if (s & 3) == 0 {
					ex, _ := pool4_eval(p, &gA)
					if ex == 4 { tr = s; break }
				}
			}
		}
		rr.h4_t_reacq = tr
		rr.h4_censored = (tr == 0xFFFF)
		rr.h4_a2, _ = pool4_eval(p, &gA)

		// H5: A -> B -> C -> A
		pool4_init(p, 8, 8, arm)
		train_epochs(p, &gA, 25)
		train_epochs(p, &gB, 8)
		train_epochs(p, &gC, 25)
		train_epochs(p, &gA, 30)
		rr.h5_a_end, _ = pool4_eval(p, &gA)

		// H7 (Gradual shift via stochastic mixing p=0..100%) & H8 (Abrupt flip A -> C)
		pool4_init(p, 8, 8, arm); train_epochs(p, &gA, 25)
		rng_g := u32(0x4700_0001 + u32(ai))
		for s := u32(0); s < 120; s += 1 {
			inp := order[s & 3]
			r128 := (sc4_lcg(&rng_g) >> 16) & 127
			use_c := u32(r128) < s
			pool4_train_sample(p, &gC if use_c else &gA, inp, 0, s)
		}
		rr.h7_grad, _ = pool4_eval(p, &gC)

		pool4_init(p, 8, 8, arm); train_epochs(p, &gA, 25); train_epochs(p, &gC, 30)
		rr.h8_abrupt, _ = pool4_eval(p, &gC)
		_ = to_pool_stats(rep, p, 0, 0)
	}

	// ========================================================================
	// SC4-G8 · Partial Tissue Damage & Regeneration H6 (25% central knockout)
	// ========================================================================
	dmg_arms := [5]Arm_Id{.M2_A003_WALL, .M3_A003_SELECT, .M5_REV_ASYM, .M6_RETAIN_K, .M8_K_ONLY_MATCH}
	for di := 0; di < 5; di += 1 {
		arm := dmg_arms[di]
		pool4_init(p, 8, 8, arm); train_epochs(p, &g4_geom, 60)
		pre_ex, _ := pool4_eval(p, &g4_geom)
		// Sever columns 2 and 4 across rows 0..7 (~25% of horizontal/vertical interior edges!)
		for r := 0; r < 8; r += 1 {
			for c in ([2]int{2, 4}) {
				ih := r * 7 + c; p.kh[ih] = SC4_K_MIN; p.mem_h[ih] = false; p.stress_h[ih] = 4 if arm_is_reversible(arm) else 0
				if r < 7 {
					iv := r * 8 + c; p.kv[iv] = SC4_K_MIN; p.mem_v[iv] = false; p.stress_v[iv] = 4 if arm_is_reversible(arm) else 0
				}
			}
		}
		_, dmg_h := pool4_eval(p, &g4_geom)
		order := [4]u8{1, 2, 3, 0}
		rsmp: u32 = 160
		for s := u32(1); s <= 160; s += 1 {
			pool4_train_sample(p, &g4_geom, order[(s - 1) & 3], 0, s - 1)
			if (s & 3) == 0 {
				ex, _ := pool4_eval(p, &g4_geom)
				if ex == 4 { rsmp = s; break }
			}
		}
		rex, rh := pool4_eval(p, &g4_geom)
		rep.g8_damage[di] = Damage_Row{
			arm = arm, pre_exact = pre_ex, damaged_hits = dmg_h,
			regen_exact = rex, regen_hits = rh, regen_smps = rsmp,
		}
		_ = to_pool_stats(rep, p, 0, 0)
	}

	// ========================================================================
	// SC4-G9 · Held-Out Randomized Histories (256 seeds) & Rotated Anatomy
	// ========================================================================
	{
		held_arms := [3]Arm_Id{.M2_A003_WALL, .M6_RETAIN_K, .M8_K_ONLY_MATCH}
		scores: [3]u32
		for hi := 0; hi < 3; hi += 1 {
			acc: u32 = 0
			for sd := u32(0); sd < 256; sd += 1 {
				pool4_init(p, 8, 8, held_arms[hi])
				// Novel held-out target permutation & random sample order!
				ht := [4]u8{TT2_AND_NB, TT2_OR, TT2_AND, TT2_NA_AND_B}
				hg := make_geom_rows(ht[:])
				train_epochs(p, &hg, 40, 0, 0x9900_0001 + sd * 131)
				ex, _ := pool4_eval(p, &hg)
				acc += u32(ex) * 100
			}
			scores[hi] = acc >> 8 // /256 -> out of 400
			_ = to_pool_stats(rep, p, 0, 0)
		}
		rep.g9_held_m2_acc = scores[0]
		rep.g9_held_m6_acc = scores[1]
		rep.g9_held_m8_acc = scores[2]

		// Held-out changing cycle (64 seeds of unseen htA -> htB_split -> htA)
		htA := [4]u8{TT2_AND_NB, TT2_OR, TT2_AND, TT2_NA_AND_B}
		htB := [4]u8{TT2_OR, TT2_OR, TT2_AND, TT2_AND}
		hgA := make_geom_rows(htA[:], false)
		hgB := make_geom_rows(htB[:], true)
		c_scores: [3]u32
		for hi := 0; hi < 3; hi += 1 {
			acc: u32 = 0
			for sd := u32(0); sd < 64; sd += 1 {
				pool4_init(p, 8, 8, held_arms[hi])
				train_epochs(p, &hgA, 25, 0, 0xAA00_0001 + sd * 97)
				train_epochs(p, &hgB, 8, 100, 0xBB00_0001 + sd * 97)
				train_epochs(p, &hgA, 12, 132, 0xCC00_0001 + sd * 97)
				ex, _ := pool4_eval(p, &hgA)
				acc += u32(ex) * 100
			}
			c_scores[hi] = acc >> 6 // /64 -> out of 400
			_ = to_pool_stats(rep, p, 0, 0)
		}
		rep.g9_held_cycle_m2 = c_scores[0]
		rep.g9_held_cycle_m6 = c_scores[1]
		rep.g9_held_cycle_m8 = c_scores[2]

		// Rotated N=2 anatomy (col_rec = 4, swapped top/bottom task order + symmetric top-bottom)
		t2_rot := [2]u8{TT2_AND, TT2_OR}
		g2_rot := make_geom_rows(t2_rot[:], false, 4)
		pool4_init(p, 8, 4, .M6_RETAIN_K); train_epochs(p, &g2_rot, 60)
		rep.g9_rotated_n2_m6, _ = pool4_eval(p, &g2_rot)
		_ = to_pool_stats(rep, p, 0, 0)
	}
}
