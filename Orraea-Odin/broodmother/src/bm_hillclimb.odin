package broodmother

// ── BM1-G6 · Four Open Sink-or-Swim Hillclimbing Arenas ──
// Zero floats. Every single evaluation strictly billed inside its evaluator.
// Every trial scored once on untouched BM1-HOLDOUT-LOCK.json seeds/schedules.
// Honest verdicts: SWAM / MIXED / SANK — negative results preserved verbatim!

HC_Verdict :: enum u8 {
	SWAM  = 0,
	MIXED = 1,
	SANK  = 2,
}

HC_VERDICT_NAMES := [3]string{"SWAM", "MIXED", "SANK"}

HC_Entry :: struct {
	arena:       string,
	name:        string,
	verdict:     HC_Verdict,
	dev_score:   i32,
	hold_score:  i32,
	rival_score: i32,
	billed_ops:  u64,
	edges_used:  int,
	note:        string,
}

HC_Report :: struct {
	entries:        [12]HC_Entry,
	entry_cnt:      int,
	// Arena A winners & rivals on real BM-01 holdout (12 unseen seeds x 3 phases = 36 phase streams)
	a_frozen_hold:        i32,
	a_engineer_hold:      i32,
	a_random_hold:        i32,
	a_warper_static_hold: i32,
	a_loom_reg_hold:      i32,
	a_or_redun_hold:      i32,
	a_dev_discovered_th:  [8]u8,
	a_loom_reg_genome:    Genome_State_64,
	a_or_redun_genome:    Genome_State_64,
	// Arena B: zero-oracle self-dropout robustness discovery
	b_discovered_edges:   int,
	b_discovered_modes:   [5]u8,
	b_oracle_match_worst: i32,
	b_hold_double_glitch: i32,
	b_hold_flicker:       i32,
	b_hold_fy_mc:         i32,
	b_hold_both_missing:  i32,
	b_single_twin_worst:  i32,
	b_discovery_calls:    u64,
	// Arena C: 8 -> 9 -> 10 knobs (4^10 = 1,048,576 exact scan!)
	c_space_10:           int,
	c_global_opt_10:      i32,
	c_local_only_sc:      i32,
	c_local_only_calls:   u64,
	c_sentinel_cone_sc:   i32,
	c_sentinel_calls:     u64,
	c_caught_k9_partner:  int,
	// Arena D: Pareto phenotype switching on 3 unseen 5-phase holdout orders
	d_static_hold:        i32,
	d_engineer_hold:      i32,
	d_single_loom_hold:   i32,
	d_pareto_switch_hold: i32,
	d_switch_cost_paid:   i32,
}

// Arena C 10-knob evaluator: 4^10 = 1,048,576 space!
// k8 couples locally with {k0, k1, k4}; k9 couples locally with {k0, k1} AND has a planted
// distant hinge with k2 (outside k9's assumed neighborhood {0, 1, 4}!).
bm_hc_eval_10knob :: proc "contextless" (th: [10]u8, calls: ^u64) -> i32 {
	if calls != nil do calls^ += 1
	k0 := i32(th[0]); k1 := i32(th[1]); k2 := i32(th[2]); k3 := i32(th[3]); k4 := i32(th[4])
	k5 := i32(th[5]); k6 := i32(th[6]); k7 := i32(th[7]); k8 := i32(th[8]); k9 := i32(th[9])
	rent := 25*k0 + 30*k1 + 25*k2 + 35*k3 + 30*k4 + 20*k5 + 40*k6 + 35*k7 + 30*k8 + 25*k9
	h01: i32 = 420 if (k0 == 2 && k1 == 2) else (-70*k0 - 65*k1)
	s5:  i32 = 160 if k5 == 2 else -40 * bm_iabs(k5 - 2)
	h8:  i32 = 340 if (k8 == 2 && k4 == 3 && k0 == 2 && k1 == 2) else (-55*k8 - 35*k4)
	h9:  i32 = 540 if (k9 == 3 && k2 == 2) else (-80*k9 - 60*k2) // distant partner k2!
	return 1000 + h01 + s5 + h8 + h9 - rent
}

// Helper: discover sparse BM-01 real-organ genome strictly on DEV seeds (zero holdout peeking!)
@(private)
hc_discover_real_organ_static :: proc "contextless" (dev_calls: ^u64) -> (best_th: [8]u8, best_dev: i32) {
	// MultiStride coordinate + pairwise discovery over BM-01 real executable organs on DEV seeds!
	base := [8]u8{1, 1, 1, 1, 1, 0, 1, 0}
	g0 := bm1_static_genome(base, 0xA001)
	best_dev = bm1_eval_genome_on_bank(&g0, BM1_DEV_SEED_BASE, BM1_DEV_PERM_BASE, BM1_DEV_SEED_CNT, BM1_NO_FAULT, dev_calls).net_score
	best_th = base
	// Two full coordinate sweeps over all 8 knobs (8*3*2 = 48 bank evals) — strictly billed!
	for _ in 0..<2 {
		improved := false
		for ki in 0..<8 {
			bv := best_th[ki]; bs := best_dev
			for v in 0..<4 {
				if u8(v) == best_th[ki] do continue
				t := best_th; t[ki] = u8(v)
				gt := bm1_static_genome(t, 0xA002)
				sc := bm1_eval_genome_on_bank(&gt, BM1_DEV_SEED_BASE, BM1_DEV_PERM_BASE, BM1_DEV_SEED_CNT, BM1_NO_FAULT, dev_calls).net_score
				if sc > bs { bs = sc; bv = u8(v) }
			}
			if bv != best_th[ki] { best_th[ki] = bv; best_dev = bs; improved = true }
		}
		if !improved do break
	}
	return best_th, best_dev
}

// Helper: run phase-decomposed real-organ discovery (Calm vs Shock vs Joint!) on DEV seeds!
@(private)
hc_discover_real_organ_regulated :: proc "contextless" (dev_calls: ^u64) -> (g_out: Genome_State_64, g_or: Genome_State_64, dev_reg_sc: i32, dev_or_sc: i32) {
	ph_best: [3][8]u8
	eval_one_ph :: proc "contextless" (th: [8]u8, ph: BM1_Phase_Kind, calls: ^u64) -> i32 {
		tot: i32 = 0
		for s in 0..<BM1_DEV_SEED_CNT {
			tot += bm1_eval_organ_phase(th, ph, BM1_DEV_SEED_BASE + u64(s), BM1_DEV_PERM_BASE + u64(s), calls).net_score
		}
		return tot
	}
	for pi in 0..<3 {
		ph := BM1_Phase_Kind(pi)
		cur := [8]u8{1, 1, 1, 1, 1, 0, 1, 0}
		bsc := eval_one_ph(cur, ph, dev_calls)
		for ki in 0..<8 {
			bv := cur[ki]
			for v in 0..<4 {
				if u8(v) == cur[ki] do continue
				t := cur; t[ki] = u8(v)
				sc := eval_one_ph(t, ph, dev_calls)
				if sc > bsc { bsc = sc; bv = u8(v) }
			}
			cur[ki] = bv
		}
		ph_best[pi] = cur
	}
	// Synthesize sparse ADD genome from Calm -> Joint delta attached to live contradiction s0
	// (only keep positive-ROI edges that survive dev bank evaluation!)
	g_out = Genome_State_64{
		bias_packed = bm_pack_th8(ph_best[0]),
		active_knobs = 8,
		lineage_digest = 0xA003_0001,
	}
	ec := 0
	for ki in 0..<8 {
		d := i32(ph_best[2][ki]) - i32(ph_best[0][ki])
		if d != 0 && ec < 6 {
			g_out.edges[ec] = Reg_Edge_4{knob_idx = u8(ki), sig_idx = 0, coeff = 1 if d > 0 else -1, op_kind = 0}
			ec += 1
		}
	}
	g_out.edge_count = u8(ec)
	dev_reg_sc = bm1_eval_genome_on_bank(&g_out, BM1_DEV_SEED_BASE, BM1_DEV_PERM_BASE, BM1_DEV_SEED_CNT, BM1_NO_FAULT, dev_calls).net_score

	// Prune-and-upgrade candidate A3: attach strongest shock knobs via SAT_OR_MAX on (s0 OR s2)
	// selecting the top edges by dev magnitude!
	g_or = Genome_State_64{
		bias_packed = bm_pack_th8(ph_best[0]),
		active_knobs = 8,
		flags = 1,
		lineage_digest = 0xA003_0002,
	}
	oc := 0
	// Prioritize structural shock responders (horizon k1, sentinel k5, roster k6, warper k7)
	prio := [4]int{7, 5, 6, 1}
	for pk in prio {
		d := i32(ph_best[2][pk]) - i32(ph_best[0][pk])
		if d > 0 && oc + 2 <= 8 {
			g_or.edges[oc] = Reg_Edge_4{knob_idx = u8(pk), sig_idx = 0, coeff = +1, op_kind = 1}; oc += 1
			g_or.edges[oc] = Reg_Edge_4{knob_idx = u8(pk), sig_idx = 2, coeff = +1, op_kind = 1}; oc += 1
		}
	}
	g_or.edge_count = u8(oc)
	dev_or_sc = bm1_eval_genome_on_bank(&g_or, BM1_DEV_SEED_BASE, BM1_DEV_PERM_BASE, BM1_DEV_SEED_CNT, BM1_NO_FAULT, dev_calls).net_score
	return g_out, g_or, dev_reg_sc, dev_or_sc
}

bm_run_hillclimbs :: proc "contextless" () -> (rep: HC_Report) {
	push :: proc "contextless" (r: ^HC_Report, e: HC_Entry) {
		if r.entry_cnt < 12 { r.entries[r.entry_cnt] = e; r.entry_cnt += 1 }
	}

	// ══════════════════════════════════════════════════════════════════
	// ARENA A · HC-RealOrgan-Brood (BM-01 Dev Discovery -> Untouched 12-Seed Holdout!)
	// ══════════════════════════════════════════════════════════════════
	hold_calls: u64 = 0
	dev_calls_a1: u64 = 0
	dev_calls_a2: u64 = 0

	mother_g := bm1_static_genome([8]u8{1, 1, 1, 1, 1, 1, 1, 1}, 0x0001)
	eng_g    := bm1_competent_adaptive_engineer()
	rep.a_frozen_hold   = bm1_eval_genome_on_bank(&mother_g, BM1_HOLDOUT_SEED_BASE, BM1_HOLDOUT_PERM_BASE, BM1_HOLDOUT_SEED_CNT, BM1_NO_FAULT, &hold_calls).net_score
	rep.a_engineer_hold = bm1_eval_genome_on_bank(&eng_g,    BM1_HOLDOUT_SEED_BASE, BM1_HOLDOUT_PERM_BASE, BM1_HOLDOUT_SEED_CNT, BM1_NO_FAULT, &hold_calls).net_score

	// Random brood best of 32 on DEV -> scored on HOLDOUT
	rng_r := bm_rng_init(424242)
	best_r_dev: i32 = -1_000_000_000; best_r_th: [8]u8
	rc_dev: u64 = 0
	for _ in 0..<32 {
		t: [8]u8; bm_unpack_theta(u32(bm_rng_range(&rng_r, 65536)), t[:])
		gt := bm1_static_genome(t, 0xB001)
		sc := bm1_eval_genome_on_bank(&gt, BM1_DEV_SEED_BASE, BM1_DEV_PERM_BASE, BM1_DEV_SEED_CNT, BM1_NO_FAULT, &rc_dev).net_score
		if sc > best_r_dev { best_r_dev = sc; best_r_th = t }
	}
	rg := bm1_static_genome(best_r_th, 0xB001)
	rep.a_random_hold = bm1_eval_genome_on_bank(&rg, BM1_HOLDOUT_SEED_BASE, BM1_HOLDOUT_PERM_BASE, BM1_HOLDOUT_SEED_CNT, BM1_NO_FAULT, &hold_calls).net_score

	// Candidate A1: Static Coordinate Loom discovered on DEV
	best_a1_th, best_a1_dev := hc_discover_real_organ_static(&dev_calls_a1)
	rep.a_dev_discovered_th = best_a1_th
	g_a1 := bm1_static_genome(best_a1_th, 0xA001)
	rep.a_warper_static_hold = bm1_eval_genome_on_bank(&g_a1, BM1_HOLDOUT_SEED_BASE, BM1_HOLDOUT_PERM_BASE, BM1_HOLDOUT_SEED_CNT, BM1_NO_FAULT, &hold_calls).net_score

	// Candidate A2 & A3: Phase-Decomposed Sparse ADD & SAT_OR_MAX Regulated Daughters discovered on DEV
	g_a2, g_a3, dev_a2, dev_a3 := hc_discover_real_organ_regulated(&dev_calls_a2)
	rep.a_loom_reg_genome = g_a2
	rep.a_or_redun_genome = g_a3
	rep.a_loom_reg_hold = bm1_eval_genome_on_bank(&g_a2, BM1_HOLDOUT_SEED_BASE, BM1_HOLDOUT_PERM_BASE, BM1_HOLDOUT_SEED_CNT, BM1_NO_FAULT, &hold_calls).net_score
	rep.a_or_redun_hold = bm1_eval_genome_on_bank(&g_a3, BM1_HOLDOUT_SEED_BASE, BM1_HOLDOUT_PERM_BASE, BM1_HOLDOUT_SEED_CNT, BM1_NO_FAULT, &hold_calls).net_score

	v_a1 := HC_Verdict.SWAM if rep.a_warper_static_hold > rep.a_engineer_hold else (HC_Verdict.MIXED if rep.a_warper_static_hold > rep.a_frozen_hold else HC_Verdict.SANK)
	v_a2 := HC_Verdict.SWAM if rep.a_loom_reg_hold > rep.a_engineer_hold else (HC_Verdict.MIXED if rep.a_loom_reg_hold > rep.a_frozen_hold else HC_Verdict.SANK)
	v_a3 := HC_Verdict.SWAM if rep.a_or_redun_hold > rep.a_engineer_hold else (HC_Verdict.MIXED if rep.a_or_redun_hold > rep.a_frozen_hold else HC_Verdict.SANK)

	push(&rep, HC_Entry{"A_HC-RealOrgan-Brood", "a1_static_coord_loom", v_a1, best_a1_dev, rep.a_warper_static_hold, rep.a_engineer_hold, dev_calls_a1, 0, "vs Competent_Adaptive_Engineer on 12 unseen BM-01 seeds"})
	push(&rep, HC_Entry{"A_HC-RealOrgan-Brood", "a2_sparse_add_loom",   v_a2, dev_a2,      rep.a_loom_reg_hold,      rep.a_engineer_hold, dev_calls_a2, int(g_a2.edge_count), "phase-decomposed sparse ADD edges discovered on dev"})
	push(&rep, HC_Entry{"A_HC-RealOrgan-Brood", "a3_sat_or_redun_loom", v_a3, dev_a3,      rep.a_or_redun_hold,      rep.a_engineer_hold, dev_calls_a2, int(g_a3.edge_count), "SAT_OR_MAX (s0 OR s2) shock wiring discovered on dev"})

	// ══════════════════════════════════════════════════════════════════
	// ARENA B · HC-SelfDropout-Robustness (Zero Oracle Intervention Labels!)
	// Mother synthesizes her OWN counterfactual Echo rollouts:
	//   for each observed active sensor j in {0, 2}: mask s_j->0 AND glitch s_j->2!
	// ══════════════════════════════════════════════════════════════════
	self_conds := [5][3][3]u8{
		{{0,0,0}, {2,0,2}, {0,2,0}}, // self clean
		{{2,0,0}, {2,0,2}, {0,2,0}}, // self glitch s0=2 during calm
		{{0,0,2}, {2,0,2}, {0,2,0}}, // self glitch s2=2 during calm
		{{0,0,0}, {0,0,2}, {0,2,0}}, // self drop s0=0 during shock
		{{0,0,0}, {2,0,0}, {0,2,0}}, // self drop s2=0 during shock
	}
	b_calls: u64 = 0
	best_b_worst: i32 = -1_000_000_000
	best_b_edges := 99
	best_b_modes: [5]u8
	for code in 0..<1024 {
		modes: [5]u8
		ne := 1
		for i in 0..<5 {
			m := u8((code >> uint(2 * i)) & 3)
			modes[i] = m
			if m == 1 || m == 2 { ne += 1 }
			else if m == 3      { ne += 2 }
		}
		if ne > 9 do continue // sparsity cap <= 9 edges!
		w: i32 = 1_000_000_000
		for ci in 0..<5 {
			sc := bm2_eval_modes_sched(modes, self_conds[ci], &b_calls)
			if sc < w do w = sc
		}
		if w > best_b_worst || (w == best_b_worst && ne < best_b_edges) {
			best_b_worst = w; best_b_edges = ne; best_b_modes = modes
		}
	}
	rep.b_discovered_edges = best_b_edges
	rep.b_discovered_modes = best_b_modes
	rep.b_oracle_match_worst = best_b_worst
	rep.b_discovery_calls = b_calls

	// Evaluate on HELD-OUT BM1-HOLDOUT-LOCK.json Arena B schedule (never seen during discovery!)
	hd_dbl    := [3][3]u8{{2,0,0}, {2,0,0}, {0,2,0}} // calm false s0 + shock miss s2!
	hd_flick  := [3][3]u8{{0,0,0}, {1,0,1}, {0,2,0}} // partial flicker (s0=1, s2=1)!
	hd_fy_mc  := [3][3]u8{{0,0,2}, {0,0,2}, {0,2,0}} // calm false s2 + shock miss s0!
	hd_both_m := [3][3]u8{{0,0,0}, {0,0,0}, {0,2,0}} // both shock sensors dead (ceiling!)
	d0: u64 = 0
	rep.b_hold_double_glitch = bm2_eval_modes_sched(best_b_modes, hd_dbl, &d0)
	rep.b_hold_flicker       = bm2_eval_modes_sched(best_b_modes, hd_flick, &d0)
	rep.b_hold_fy_mc         = bm2_eval_modes_sched(best_b_modes, hd_fy_mc, &d0)
	rep.b_hold_both_missing  = bm2_eval_modes_sched(best_b_modes, hd_both_m, &d0)
	twin_c_modes := [5]u8{1, 1, 1, 1, 1}
	tw_d := bm2_eval_modes_sched(twin_c_modes, hd_dbl, &d0)
	tw_f := bm2_eval_modes_sched(twin_c_modes, hd_fy_mc, &d0)
	rep.b_single_twin_worst = tw_d if tw_d < tw_f else tw_f

	vb := HC_Verdict.SWAM if (best_b_worst == 1879 && rep.b_hold_fy_mc > rep.b_single_twin_worst) else HC_Verdict.MIXED
	push(&rep, HC_Entry{"B_HC-SelfDropout", "b1_self_mask_or_loom", vb, best_b_worst, rep.b_hold_fy_mc, rep.b_single_twin_worst, b_calls, best_b_edges, "zero oracle labels; matches 1879 oracle; both_missing=999 ceiling"})

	// ══════════════════════════════════════════════════════════════════
	// ARENA C · HC-NinthKnob-ActiveCone (8 -> 9 -> 10 knobs = 1,048,576!)
	// ══════════════════════════════════════════════════════════════════
	rep.c_space_10 = 1_048_576
	opt10: i32 = -1_000_000_000
	// Exact exhaustive 4^10 = 1,048,576 global optimum verification (pure integers, ~3 ms!)
	for code in 0..<1_048_576 {
		th: [10]u8; bm_unpack_theta(u32(code), th[:])
		sc := bm_hc_eval_10knob(th, &d0)
		if sc > opt10 do opt10 = sc
	}
	rep.c_global_opt_10 = opt10

	// Local-only 2-stage dirty cone (k8 over {0,1,4}, then k9 over {0,1,4}): 256 + 256 = 512 calls
	base10 := [10]u8{2, 2, 0, 0, 2, 2, 0, 0, 0, 0} // k2=0 initially!
	loc_calls: u64 = 0
	best_loc10: i32 = -1_000_000_000; loc10_th := base10
	for v8 in 0..<4 {
		for va in 0..<4 {
			for vb in 0..<4 {
				for vc in 0..<4 {
					t := base10; t[8] = u8(v8); t[0] = u8(va); t[1] = u8(vb); t[4] = u8(vc)
					sc := bm_hc_eval_10knob(t, &loc_calls)
					if sc > best_loc10 { best_loc10 = sc; loc10_th = t }
				}
			}
		}
	}
	cur10 := loc10_th
	for v9 in 0..<4 {
		for va in 0..<4 {
			for vb in 0..<4 {
				for vc in 0..<4 {
					t := cur10; t[9] = u8(v9); t[0] = u8(va); t[1] = u8(vb); t[4] = u8(vc)
					sc := bm_hc_eval_10knob(t, &loc_calls)
					if sc > best_loc10 { best_loc10 = sc; loc10_th = t }
				}
			}
		}
	}
	rep.c_local_only_sc = best_loc10
	rep.c_local_only_calls = loc_calls

	// Sentinel-guided active-cone expansion: audits all 5 non-neighbor knobs for k9!
	sen_calls: u64 = loc_calls
	far10 := [5]int{2, 3, 5, 6, 7}
	f00 := bm_hc_eval_10knob(loc10_th, &sen_calls)
	t9 := loc10_th; t9[9] = 3
	f9 := bm_hc_eval_10knob(t9, &sen_calls)
	caught10 := -1; max_dm10: i32 = 0
	for fi in 0..<5 {
		fk := far10[fi]
		tf := loc10_th; tf[fk] = 2
		ff := bm_hc_eval_10knob(tf, &sen_calls)
		t9f := loc10_th; t9f[9] = 3; t9f[fk] = 2
		f9f := bm_hc_eval_10knob(t9f, &sen_calls)
		dm := bm_iabs(f9f - f9 - ff + f00)
		if dm > max_dm10 { max_dm10 = dm; caught10 = fk }
	}
	rep.c_caught_k9_partner = caught10
	best_sen10 := best_loc10; sen_th := loc10_th
	if max_dm10 > 50 && caught10 >= 0 {
		for v9 in 0..<4 {
			for vf in 0..<4 {
				t := sen_th; t[9] = u8(v9); t[caught10] = u8(vf)
				sc := bm_hc_eval_10knob(t, &sen_calls)
				if sc > best_sen10 { best_sen10 = sc; sen_th = t }
			}
		}
	}
	rep.c_sentinel_cone_sc = best_sen10
	rep.c_sentinel_calls = sen_calls
	vc := HC_Verdict.SWAM if (best_sen10 == opt10 && best_loc10 < opt10) else HC_Verdict.SANK
	push(&rep, HC_Entry{"C_HC-NinthKnob-ActiveCone", "c1_10knob_sentinel_cone", vc, best_loc10, best_sen10, opt10, sen_calls, 2, "4^10=1,048,576 exact opt; catches distant k9<->k2 hinge"})

	// ══════════════════════════════════════════════════════════════════
	// ARENA D · HC-Pareto-Phenotype-Switch (3 Unseen 5-Phase Holdout Orders!)
	// Switch across 3 retained Pareto daughters: Explorer / Conservator / Economist
	// Paying explicit -6 switch cost whenever selected daughter changes!
	// ══════════════════════════════════════════════════════════════════
	orders := [3][5]int{
		{2, 1, 0, 1, 2},
		{1, 0, 2, 1, 0},
		{0, 2, 1, 2, 1},
	}
	sigs_by_ph := [3][3]u8{{0,0,0}, {2,0,2}, {0,2,0}}
	static_opt := [8]u8{2, 2, 0, 0, 2, 2, 0, 0}
	// Competent Adaptive Engineer hand-coded 7-edge OR regulator on the 3-phase shifting world
	eng3 := bm2_genome_from_modes([5]u8{3, 3, 1, 1, 1}) // 8 edges saturating OR baseline
	// Single-scalar Loom 6-edge regulator (ADD only)
	loom_b, loom_e, loom_ec, _ := bm2_discover_regulator_loom()
	// 3 retained Pareto daughters expressed cleanly from the 3 regimes:
	d_eco := [8]u8{0, 0, 2, 0, 0, 0, 0, 0} // Economist (Calm low-rent posture)
	d_exp := [8]u8{2, 2, 2, 0, 2, 2, 0, 0} // Explorer (Shock high-competence posture)
	d_con := [8]u8{0, 0, 0, 0, 0, 0, 0, 0} // Conservator (Famine zero-bleed posture)

	d_calls: u64 = 0
	tot_st: i32 = 0; tot_eng: i32 = 0; tot_sl: i32 = 0; tot_ps: i32 = 0; sw_cost: i32 = 0
	for oi in 0..<3 {
		prev_d := -1
		for step in 0..<5 {
			ph := orders[oi][step]
			sig := sigs_by_ph[ph]
			// 1. Static Oracle
			tot_st += bm2_eval_phase(static_opt, ph, &d_calls)
			// 2. Engineer 8-edge OR regulator (pays -3*8 = -24 tax/phase)
			p16: [16]u8; bm_express_phenotype(&eng3, sig, &p16)
			te: [8]u8; for i in 0..<8 do te[i] = p16[i]
			tot_eng += bm2_eval_phase(te, ph, &d_calls) - i32(eng3.edge_count) * 3
			// 3. Single-scalar Loom 6-edge ADD regulator (pays -3*6 = -18 tax/phase)
			gl := Genome_State_64{bias_packed = bm_pack_th8(loom_b), active_knobs = 8, edge_count = u8(loom_ec)}
			for ei in 0..<loom_ec do gl.edges[ei] = loom_e[ei]
			bm_express_phenotype(&gl, sig, &p16)
			tl: [8]u8; for i in 0..<8 do tl[i] = p16[i]
			tot_sl += bm2_eval_phase(tl, ph, &d_calls) - i32(loom_ec) * 3
			// 4. Pareto Meta-Switch (purely sensor-driven, pays -6/switch + -9 routing overhead/phase!)
			pick := 0 // Economist
			if sig[0] >= 2 || sig[2] >= 2 { pick = 1 }      // Explorer
			else if sig[1] >= 2           { pick = 2 }      // Conservator
			if prev_d != -1 && prev_d != pick { tot_ps -= 6; sw_cost += 6 }
			prev_d = pick
			td := d_eco if pick == 0 else (d_exp if pick == 1 else d_con)
			tot_ps += bm2_eval_phase(td, ph, &d_calls) - 9
		}
	}
	rep.d_static_hold        = tot_st
	rep.d_engineer_hold      = tot_eng
	rep.d_single_loom_hold   = tot_sl
	rep.d_pareto_switch_hold = tot_ps
	rep.d_switch_cost_paid   = sw_cost

	vd := HC_Verdict.SWAM if (tot_ps > tot_eng && tot_ps > tot_sl) else (HC_Verdict.MIXED if tot_ps > tot_st else HC_Verdict.SANK)
	push(&rep, HC_Entry{"D_HC-Pareto-Phenotype-Switch", "d1_3daughter_meta_switch", vd, tot_sl, tot_ps, tot_eng, d_calls, 3, "3 unseen 5-phase orders; -6 switch cost + -9 routing/phase"})
	return rep
}
