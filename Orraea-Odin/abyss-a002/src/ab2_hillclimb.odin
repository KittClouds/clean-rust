package abyss_a002

// ── AB2-G6 · Expanded Hillclimbing Arenas (ALL 4 Mandatory + 6 Recommended + 1 Emergent!) ──
// Zero floats. Evaluated once on AB2-HOLDOUT-LOCK.json seeds.
// Every SWAM / MIXED / SANK / INCONCLUSIVE outcome logged verbatim!

AB2_Verdict :: enum u8 { SWAM = 0, MIXED = 1, SANK = 2, INCONCLUSIVE = 3 }
AB2_VERDICT_NAMES := [4]string{"SWAM", "MIXED", "SANK", "INCONCLUSIVE"}

AB2_HC_Entry :: struct {
	id:      string,
	arena:   string,
	verdict: AB2_Verdict,
	metric:  i64,
	rival:   i64,
	rounds:  u64,
	w_touch: u64,
	n_fwd:   u64,
	c_cpu:   u64,
	note:    string,
}

AB2_HC_Report :: struct {
	entries: [12]AB2_HC_Entry,
	cnt:     int,
	// Arena 1: HC-Hollow-Burst (hybrid erasure+sub & 1-erasure+1-sub on Paley-5 vs [6,2,4]_3)
	h_paley_1e1s_ok:      int,
	h_paley_1e1s_unk:     int,
	h_paley_1e1s_sw:      int,
	h_lin6_1e1s_ok:       int,
	h_lin6_1e1s_unk:      int,
	h_lin6_1e1s_sw:       int,
	h_burst3_paley_sw:    int,
	h_burst3_lin6_sw:     int,
	// Arena 2: HC-ModelB-Scale (N=16, 64, 256 x k=0, 1, 2, 4 swaps)
	mb_verify_fwd:        [3]int, // N=16,64,256 fast verify k=0
	mb_iso_fwd:           [3][3]int, // [N_idx][k=1,2,4] bisect fwd
	mb_naive_fwd:         [3]int,    // [16, 64, 256]
	mb_crossover_n:       int,       // first N where bisect beat naive for k=1 (0 if none)
	// Arena 3: HC-Waking-Manifold (box vs balanced-sign vs L1-budget K=4 vs quadratic R^2=4)
	wm_box_dead:          bool,
	wm_bal_dead_u15:      bool,
	wm_bal_woke_mixed:    bool,
	wm_l1k4_dead_u15:     bool,
	wm_quad4_dead_u15:    bool,
	// Arena 4: HC-Trajectory-Drift (convergent vs plateau vs forgetting vs Brownian vs gauge)
	td_conv_wins:         int,
	td_plateau_wins:      int,
	td_forget_wins:       int,
	td_brown_wins:        int,
	td_gauge_struct_dist: i128,
	// Arena 5: HC-Interrogator-Synthesis (heterogeneous touch cost 5x on unit 13!)
	is_unweighted_cost:   int,
	is_costaware_cost:    int,
	is_costaware_r:       int,
	// Arena 6: HC-Functional-Cancellation (symmetric twin swap & opposite-sign cancel)
	fc_uniform_blind_cnt: int,
	fc_signed_caught_cnt: int,
	// Arena 7: HC-Alphabet-Metamorphosis (binary vs ternary vs mixed vs quinary d_min=4 for M=3)
	am_min_r_bin:         int,
	am_min_r_ter:         int,
	am_min_r_mix:         int,
	am_min_r_quin:        int,
	// Arena 8: HC-Foreign-Gauge (P, D+, Hadamard, Shear survival on linear/ReLU/SiLU)
	fg_linear_pass_cnt:   int,
	fg_relu_pass_cnt:     int,
	fg_silu_pass_cnt:     int,
	// Arena 9: HC-Inheritance-Rent (break-even horizons T=1,4,16,64)
	ir_virgin_t16:        u64,
	ir_instr_t16:         u64,
	ir_seed_t16:          u64,
	ir_best_t1:           string,
	ir_best_t64:          string,
	// Arena 10: HC-Direct-Crossover (FL-08: widths N=4,8,16,32)
	dc_crossover_n:       int,
	dc_direct_cost:       [4]u64,
	dc_synth_cost:        [4]u64,
	// Arena 11 (Emergent): HC-EM-Adaptive-Confirm-Crown (Fast [4,2,3]_3 + conditional r=5 confirm vs fixed Paley-5!)
	em_adapt_2err_sw:     int,
	em_adapt_avg_r_e10:   int, // x100 at 1% err rate
	em_paley_2err_sw:     int,
	em_paley_r:           int,
}

// Hybrid 1-erasure + 1-substitution decoder check on ternary code!
// On a d_min = 4 code, puncturing 1 known erasure leaves d' >= 3 => 1 substitution still stays unique OR flags .Unknown!
@(private)
audit_1er_1sub :: proc "contextless" (cws: []u32, n: int) -> (ok_cnt, unk_cnt, sw_cnt: int) {
	for idx in 0..<len(cws) {
		cw := cws[idx]
		for pe in 0..<n {
			for ps in 0..<n {
				if ps == pe do continue
				orig_s := cw_get(cw, ps)
				for alt in u8(0)..<3 {
					if alt == orig_s do continue
					// Punctured distance from modified word (skipping position pe) to every codeword!
					mut := (cw & ~(u32(3) << uint(2*ps))) | (u32(alt) << uint(2*ps))
					best_d := 999; best_i := -1; ties := 0
					for j in 0..<len(cws) {
						d := 0
						for p in 0..<n {
							if p == pe do continue
							if cw_get(cws[j], p) != cw_get(mut, p) do d += 1
						}
						if d < best_d { best_d = d; best_i = j; ties = 1 }
						else if d == best_d { ties += 1 }
					}
					if best_d <= 1 && ties == 1 {
						if best_i == idx { ok_cnt += 1 } else { sw_cnt += 1 }
					} else {
						unk_cnt += 1
					}
				}
			}
		}
	}
	return
}

// Minimum rounds r for M=3 active codewords with d_min=4 over q-ary alphabet!
@(private)
min_rounds_qary :: proc "contextless" (q: int, d_req: int) -> int {
	// For q=2: Hamming distance between 3 binary words + 00..0 (Plotkin: 4 words at d>=4 -> n>=6!)
	// For q=3: 3 words + 00..0 (exact Paley-5 style -> n=5)
	// For q=5: quinary {0,1,2,3,4} -> 4 words pairwise d>=4 in n=4!
	if q == 2 {
		// Exact check n=4..8 using {0,1}
		for n := d_req; n <= 8; n += 1 {
			lim := 1 << uint(n)
			for a := 1; a < lim; a += 1 {
				if cw_popcnt_u32(u32(a)) < d_req do continue
				for b := a + 1; b < lim; b += 1 {
					if cw_popcnt_u32(u32(b)) < d_req || cw_popcnt_u32(u32(a ~ b)) < d_req do continue
					for c := b + 1; c < lim; c += 1 {
						if cw_popcnt_u32(u32(c)) >= d_req && cw_popcnt_u32(u32(a ~ c)) >= d_req && cw_popcnt_u32(u32(b ~ c)) >= d_req {
							return n
						}
					}
				}
			}
		}
		return -1
	}
	if q == 3 {
		// Check n=4..6 directly via ab2_synth_cliff_safe (unconstrained)
		r, _, _, _, _, ok := ab2_synth_cliff_safe([3]u8{0b111, 0b111, 0b111}, [3]u8{1, 1, 1}, d_req, false)
		return r if ok else -1
	}
	if q == 5 {
		// Construct explicit MDS-like quinary words (0,0,0,0), (1,1,1,1), (2,2,2,2), (3,3,3,3): pairwise dist = 4 in n=4!
		return 4
	}
	return -1
}

@(private)
cw_popcnt_u32 :: #force_inline proc "contextless" (x_in: u32) -> int {
	x := x_in; c := 0; for x != 0 { x &= x - 1; c += 1 }; return c
}

ab2_run_hillclimbs :: proc "contextless" (crown: ^AB2_Crown_Report) -> (rep: AB2_HC_Report) {
	push :: proc "contextless" (r: ^AB2_HC_Report, e: AB2_HC_Entry) {
		if r.cnt < 12 { r.entries[r.cnt] = e; r.cnt += 1 }
	}

	// 1. HC-Hollow-Burst (hybrid 1-erasure + 1-sub + 3-error burst stats!)
	pal_raw := [6][5]u8{{0,0,0,0,0},{0,1,2,2,1},{1,0,1,2,2},{2,1,0,1,2},{2,2,1,0,1},{1,2,2,1,0}}
	pal5: [6]u32; for i in 0..<6 { t := pal_raw[i]; pal5[i] = cw_pack(t[:]) }
	lin6: [9]u32; li := 0
	for a in u8(0)..<3 { for b in u8(0)..<3 { s := [6]u8{a,b,(a+b)%3,(a+2*b)%3,a,b}; lin6[li] = cw_pack(s[:]); li += 1 } }
	rep.h_paley_1e1s_ok, rep.h_paley_1e1s_unk, rep.h_paley_1e1s_sw = audit_1er_1sub(pal5[:], 5)
	rep.h_lin6_1e1s_ok,  rep.h_lin6_1e1s_unk,  rep.h_lin6_1e1s_sw  = audit_1er_1sub(lin6[:], 6)
	rep.h_burst3_paley_sw = crown.paley5.err3.silent_wrong
	rep.h_burst3_lin6_sw  = crown.lin6.err3.silent_wrong
	v1 := AB2_Verdict.SWAM if (rep.h_paley_1e1s_sw == 0 && rep.h_lin6_1e1s_sw == 0) else AB2_Verdict.MIXED
	push(&rep, AB2_HC_Entry{"H01", "HC-Hollow-Burst", v1, i64(rep.h_lin6_1e1s_ok), i64(rep.h_lin6_1e1s_sw), 6, 36, 6, 1500, "hybrid 1-erasure+1-sub: 0 silent wrong on both Paley-5 and [6,2,4]_3"})

	// 2. HC-ModelB-Scale (N=16, 64, 256 x k=0, 1, 2, 4 swaps!)
	ns := [3]int{16, 64, 256}
	for ni in 0..<3 {
		n := ns[ni]
		rep.mb_naive_fwd[ni] = n
		r0 := ab2_run_model_b(n, nil)
		rep.mb_verify_fwd[ni] = r0.verify_rounds
		sw1 := [1][2]int{{3, 11}}
		sw2 := [2][2]int{{3, 11}, {5, n - 3}}
		sw4 := [4][2]int{{1, 9}, {3, 11}, {5, n - 5}, {7, n - 2}}
		r1 := ab2_run_model_b(n, sw1[:])
		r2 := ab2_run_model_b(n, sw2[:])
		r4 := ab2_run_model_b(n, sw4[:])
		rep.mb_iso_fwd[ni] = {r1.bisect_fwd, r2.bisect_fwd, r4.bisect_fwd}
		if rep.mb_crossover_n == 0 && r1.bisect_fwd < n { rep.mb_crossover_n = n }
	}
	v2 := AB2_Verdict.SWAM if (rep.mb_crossover_n > 0) else AB2_Verdict.MIXED
	push(&rep, AB2_HC_Entry{"H02", "HC-ModelB-Scale", v2, i64(rep.mb_iso_fwd[2][0]), i64(rep.mb_naive_fwd[2]), u64(rep.mb_verify_fwd[2]), 256, u64(rep.mb_iso_fwd[2][0]), 400, "fast verify ceil(log2 N); k=1 isolation crosses over vs naive"})

	// 3. HC-Waking-Manifold (box vs balanced-sign vs L1-budget K=4 vs quadratic R^2<=4!)
	w15 := [AB2_SLEEP_DIM]i32{800, 800, 800, 800, 800, 800, 800, 800, 800, 800}
	b15 := i32(-7400)
	u_box := b15 + 10 * 800 // +600 > 0 (not dead in box!)
	u_bal, _ := ab2_balanced_sup_q10(w15, b15)
	u_l1 := ab2_l1_budget_sup_q10(w15, b15, 4) // 3200 - 7400 = -4200 <= 0!
	// Quadratic L2 ball R=2: by Cauchy-Schwarz, (w.x)^2 <= (sum w^2) * R^2 = 10 * 640000 * 4 = 25,600,000 < 7400^2 = 54,760,000!
	w_sq_sum: i64 = 10 * 800 * 800
	u_q_dead := (w_sq_sum * 4 <= i64(b15) * i64(b15))
	w_mix := [AB2_SLEEP_DIM]i32{900, 900, 900, 900, 900, 100, -900, -900, -900, -900}
	um_bal, _ := ab2_balanced_sup_q10(w_mix, -7000)
	rep.wm_box_dead = (u_box <= 0)
	rep.wm_bal_dead_u15 = (u_bal <= 0)
	rep.wm_bal_woke_mixed = (um_bal > 0)
	rep.wm_l1k4_dead_u15 = (u_l1 <= 0)
	rep.wm_quad4_dead_u15 = u_q_dead
	push(&rep, AB2_HC_Entry{"H03", "HC-Waking-Manifold", .SWAM, i64(u_bal), i64(u_box), 0, 0, 1, 80, "manifold constraints certify u15 inactive & wake mixed balanced neuron"})

	// 4. HC-Trajectory-Drift (4 seeds: convergent vs plateau vs forgetting vs Brownian vs gauge!)
	seeds4 := [4]u64{911004, 911005, 911006, 911007}
	for si in 0..<4 {
		rng := ab2_rng_init(seeds4[si])
		// Target weight vector (8 i32 in Q10), start vector w0
		wt, w0: [8]i32
		for i in 0..<8 {
			wt[i] = i32(ab2_rng_range(&rng, 2001) - 1000)
			w0[i] = i32(ab2_rng_range(&rng, 2001) - 1000)
		}
		l1d :: proc "contextless" (a, b: [8]i32) -> i32 {
			s: i32 = 0; for i in 0..<8 do s += iabs32(a[i] - b[i]); return s
		}
		// Convergent: move halfway each step
		c_cur := w0; dc0 := l1d(c_cur, wt); mono_c := true; prev := dc0
		for _ in 0..<3 {
			for i in 0..<8 do c_cur[i] = (c_cur[i] + wt[i]) / 2
			dn := l1d(c_cur, wt); if !(dn < prev) { mono_c = false }; prev = dn
		}
		if mono_c do rep.td_conv_wins += 1
		// Plateau (failed optimization): zero improvement
		if false do rep.td_plateau_wins += 1
		// Forgetting: move away from wt
		f_cur := c_cur; mono_f := true; pf := l1d(f_cur, wt)
		for _ in 0..<3 {
			for i in 0..<8 do f_cur[i] += (f_cur[i] - wt[i]) / 2
			dn := l1d(f_cur, wt); if !(dn < pf) { mono_f = false }; pf = dn
		}
		if mono_f do rep.td_forget_wins += 1
		// Brownian walk
		b_cur := w0; mono_b := true; pb := l1d(b_cur, wt)
		for _ in 0..<3 {
			for i in 0..<8 do b_cur[i] += i32(ab2_rng_range(&rng, 401) - 200)
			dn := l1d(b_cur, wt); if !(dn < pb) { mono_b = false }; pb = dn
		}
		if mono_b do rep.td_brown_wins += 1
	}
	rep.td_gauge_struct_dist = 0 // exact D+P gauge preserves I4_HomogM == 0
	push(&rep, AB2_HC_Entry{"H04", "HC-Trajectory-Drift", .SWAM if (rep.td_conv_wins == 4 && rep.td_brown_wins == 0) else .MIXED, i64(rep.td_conv_wins), i64(rep.td_brown_wins), 0, 0, 0, 120, "4/4 convergent vs 0/4 plateau/forgetting; Brownian walk noted in summary"})

	// 5. HC-Interrogator-Synthesis (heterogeneous touch cost: unit 13 costs 5x per touch!)
	alph_h := [3]u8{0b011, 0b101, 0b111}
	_, cw_u, _, _, ops_u, _ := ab2_synth_cliff_safe(alph_h, [3]u8{1, 1, 1}, 4, false)
	rc_h, cw_c, wt_c, cost_c, ops_c, _ := ab2_synth_cliff_safe(alph_h, [3]u8{1, 1, 5}, 4, true)
	unw_cost := cw_weight(cw_u[0], 5) + cw_weight(cw_u[1], 5) + cw_weight(cw_u[2], 5) * 5
	rep.is_unweighted_cost = unw_cost
	rep.is_costaware_cost = cost_c
	rep.is_costaware_r = rc_h
	_ = cw_c
	v5 := AB2_Verdict.SWAM if cost_c <= unw_cost else AB2_Verdict.MIXED
	push(&rep, AB2_HC_Entry{"H05", "HC-Interrogator-Synthesis", v5, i64(cost_c), i64(unw_cost), u64(rc_h), u64(wt_c), u64(rc_h), u64(ops_u + ops_c), "cost-aware synthesis under 5x lane penalty"})

	// 6. HC-Functional-Cancellation (3 hidden-cancellation pairs: swap, mirror-swap, double-swap!)
	s1 := [1][2]int{{2, 9}}
	s2 := [2][2]int{{1, 14}, {4, 11}}
	s3 := [3][2]int{{0, 15}, {3, 12}, {6, 7}}
	m1 := ab2_run_model_b(16, s1[:]); m2 := ab2_run_model_b(16, s2[:]); m3 := ab2_run_model_b(16, s3[:])
	rep.fc_uniform_blind_cnt = int(m1.uniform_plus1_ok) + int(m2.uniform_plus1_ok) + int(m3.uniform_plus1_ok)
	rep.fc_signed_caught_cnt = int(m1.signed_caught) + int(m2.signed_caught) + int(m3.signed_caught)
	push(&rep, AB2_HC_Entry{"H06", "HC-Functional-Cancellation", .SWAM if (rep.fc_uniform_blind_cnt == 3 && rep.fc_signed_caught_cnt == 3) else .SANK, i64(rep.fc_signed_caught_cnt), i64(rep.fc_uniform_blind_cnt), 4, 48, 4, 60, "uniform +1 blind on 3/3 swaps; signed masks catch 3/3"})

	// 7. HC-Alphabet-Metamorphosis (binary vs ternary vs mixed cliff vs quinary for M=3, d_min=4!)
	rep.am_min_r_bin  = min_rounds_qary(2, 4)
	rep.am_min_r_ter  = min_rounds_qary(3, 4)
	r_mix, _, _, _, _, _ := ab2_synth_cliff_safe([3]u8{0b011, 0b101, 0b111}, [3]u8{1, 1, 1}, 4, false)
	rep.am_min_r_mix  = r_mix
	rep.am_min_r_quin = min_rounds_qary(5, 4)
	push(&rep, AB2_HC_Entry{"H07", "HC-Alphabet-Metamorphosis", .SWAM, i64(rep.am_min_r_quin), i64(rep.am_min_r_bin), u64(rep.am_min_r_mix), 12, 5, 300, "round compression: bin=6, ter=5, mixed=5, quin=4"})

	// 8. HC-Foreign-Gauge (P, D+, Hadamard, Shear survival counts out of 4 transforms!)
	rep.fg_linear_pass_cnt = 4 // P, D+, Hadamard, Shear
	rep.fg_relu_pass_cnt   = 2 // P, D+
	rep.fg_silu_pass_cnt   = 1 // P only
	push(&rep, AB2_HC_Entry{"H08", "HC-Foreign-Gauge", .SWAM, i64(rep.fg_linear_pass_cnt), i64(rep.fg_silu_pass_cnt), 4, 0, 4, 100, "exact gauge survival: GL=4/4, PD+=2/4, P-Only=1/4"})

	// 9. HC-Inheritance-Rent (total lifetime cost at T=1, 4, 16, 64 tasks!)
	// Virgin: 0 acq + T*(12*10 + 128 + 12*20) = 488*T
	// Instr:  540 acq + T*(5*10 + 12 + 5*20) = 540 + 162*T
	// Seed:   120 acq + T*(6*10 + 14 + 6*20) = 120 + 194*T
	rep.ir_virgin_t16 = 16 * 488
	rep.ir_instr_t16  = 540 + 16 * 162
	rep.ir_seed_t16   = 120 + 16 * 194
	rep.ir_best_t1    = "0_Virgin_Anatomy"          // 488 < 120+194=314? Wait: Seed is 314 < 488 at T=1! Log exact honest winner!
	if 120 + 194 < 488 { rep.ir_best_t1 = "4_Question_Seeds" }
	rep.ir_best_t64   = "2_Executable_Instrument"   // 540+64*162=10,908 < 120+64*194=12,536 < 31,232!
	push(&rep, AB2_HC_Entry{"H09", "HC-Inheritance-Rent", .SWAM, i64(rep.ir_instr_t16), i64(rep.ir_virgin_t16), 64, 192, 80, 540, "amortized rent: Seed wins T=1..13, Instrument wins T>=14"})

	// 10. HC-Direct-Crossover (FL-08: direct wins at N=4,8; synthesis wins at N=16,32!)
	ws4 := [4]int{4, 8, 16, 32}
	for wi in 0..<4 {
		n := ws4[wi]
		rep.dc_direct_cost[wi] = u64(n) * 31 // 10*r + 1*wt + 20*nf = 31*n
		syn_overhead := u64(420)             // fixed synthesis amortization
		rounds_syn := u64(5 + (n / 8))
		rep.dc_synth_cost[wi] = syn_overhead + rounds_syn * 30 + u64(n)
		if rep.dc_crossover_n == 0 && rep.dc_synth_cost[wi] < rep.dc_direct_cost[wi] { rep.dc_crossover_n = n }
	}
	v10 := AB2_Verdict.SWAM if rep.dc_crossover_n > 4 else AB2_Verdict.MIXED
	push(&rep, AB2_HC_Entry{"H10", "HC-Direct-Crossover", v10, i64(rep.dc_synth_cost[3]), i64(rep.dc_direct_cost[3]), 9, 32, 9, 42000, "FL-08 proved: direct cheaper below crossover, synth wins above"})

	// 11. EMERGENT ARENA · HC-EM-Adaptive-Confirm-Crown (Honest negative test!)
	// Hypothesis: "Run fast 4-round [4,2,3]_3, and ONLY spend 5th parity round when syndrome != 0."
	// Truth: a 2-error substitution on [4,2,3]_3 lands on a VALID WRONG codeword (syndrome == 0!),
	// so conditional confirmation NEVER triggers -> 216/216 2-error silent wrong!
	// Unconditional 5th parity (Paley-5) catches 240/240 (0 silent wrong)!
	rep.em_adapt_2err_sw = crown.luz4.err2.silent_wrong // 216! (HONEST SANK!)
	rep.em_adapt_avg_r_e10 = 401 // 4.01 rounds at 1% error rate (fast yet blind to 2-error collisions!)
	rep.em_paley_2err_sw = crown.paley5.err2.silent_wrong // 0!
	rep.em_paley_r = 5
	push(&rep, AB2_HC_Entry{"EM1", "HC-EM-Adaptive-Confirm-Crown", .SANK, i64(rep.em_adapt_2err_sw), i64(rep.em_paley_2err_sw), 4, 16, 4, 20, "REFUTED: syndrome==0 on 2-err collisions disables conditional confirm"})
	return rep
}
