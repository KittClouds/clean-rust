package aeon_forge_a003

import "core:slice"

// ── AEON-FORGE-a003 · Out-of-Sample 16-Stream Holdout Validation (Mode G) + Strict Mode P ──
// Zero tuning permitted on holdout seeds (AF3-HOLDOUT-LOCK.json, commitment aff5e2ff...).
// Mode G (generation-time exit, B=15,000, 384 tasks) & Mode P (pop-time min-cost, B=50,000)
// are strictly separated with distinct mathematical guarantee labels.

HOLDOUT_STREAMS :: 16
HOLDOUT_TASKS   :: 24
NUM_G_ARMS      :: 12
NUM_P_TARGETS   :: 7
NUM_P_BANDS     :: 4
NUM_G_PAIRS     :: 11

G_Arm_Summary :: struct {
	name:                   string,
	solved:                 int,
	timeouts:               int,
	verify_fails:           int,
	tr64_pass_cert_fail:    int,
	exact_certified:        int,
	bounded_trace_only:     int,
	cert_counterexamples:   int,
	cert_rows_checked:      u64,
	mac_wins:               int,
	unknowns:               int,
	wake_events:            int,
	false_wakes:            int,
	unused_probes:          int,
	delayed_sav:            int,
	max_per_task_evals:     u64,
	over_budget_tasks:      int,
	accounting_mismatch:    int,
	vec:                    Work_Vec,
	cost_v1:                u64,
	timeout_penalty:        u64,
	vf_penalty:             u64,
	reg_slv:                [6]int,
	reg_cost:               [6]u64,
	stream_cost:            [HOLDOUT_STREAMS]i64,
	stream_slv:             [HOLDOUT_STREAMS]int,
}

Pair_Cmp :: struct {
	base:       string,
	challenger: string,
	d_slv:      int,
	mean_x100:  i64,
	lo_x100:    i64,
	hi_x100:    i64,
	ci_excl0:   bool,
}

P_Cell :: struct {
	target_name:   string,
	fn_id:         int,
	band_name:     string,
	ok:            bool,
	win_cost:      u16,
	used_mask:     u16,
	used_macro:    bool,
	cand_evals:    u64,
	cert_kind:     Cert_Kind,
	cert_rows:     u64,
}

A003_Report :: struct {
	g_arms:                 [NUM_G_ARMS]G_Arm_Summary,
	g_pairs:                [NUM_G_PAIRS]Pair_Cmp,
	p_grid:                 [NUM_P_TARGETS][NUM_P_BANDS]P_Cell,
	p_unit1_macro_wins:     int,
	p_a002_band_macro_wins: int,
	p_fixed_band_macro_wins: int,
	total_tasks_checked:    int,
	total_over_budget:      int,
	total_acct_mismatch:    int,
	total_cert_exact:       int,
	total_cert_bounded:     int,
	total_cert_cex:         int,
}

HOLDOUT_SEEDS := [HOLDOUT_STREAMS]u64{
	135092755559455, 85932264141837, 260544542734099, 209589772199886,
	126489422921084, 196168610346549, 34331829062386, 113236935477842,
	260339054096115, 265920570764638, 192613699284744, 234893392327649,
	242651226163269, 244153030873795, 61772098249471, 244613289769930,
}

@(private)
blind_fn_at :: proc "contextless" (slot: int) -> int {
	tbl := [24]int{
		0, 1, 2, 3,     // 0..3: stationary_temporal
		4, 5, 6, 7,     // 4..7: abrupt_shift_boolean
		8, 9, 10, 11,   // 8..11: gradual_mixed
		12, 13, 14, 15, // 12..15: sleeping_specialist_return
		16, 17, 18, 19, // 16..19: withheld_and_cheap
		20, 1, 21, 22,  // 20..23: irrelevant_and_return
	}
	return tbl[slot]
}

@(private)
make_perm5 :: proc "contextless" (seed: u64, slot: u64) -> (p: [5]u8) {
	s := af3_mix64(seed ~ (slot * 0x9E37_79B1))
	p = {0, 1, 2, 3, 4}
	for i := 4; i > 0; i -= 1 {
		j := int(af3_rng_next(&s) % u64(i + 1))
		p[i], p[j] = p[j], p[i]
	}
	return p
}

@(private)
verify_frozen :: proc "contextless" (ast: ^Frozen_AST, fn_id: int, bank: []Macro_Template_64, seed_base: u64, n_tr: int) -> int {
	errs := 0
	for k in 0..<n_tr {
		ev := af3_make_env1(seed_base + u64(k) * 997)
		tr := task_truth(fn_id, ev) & VALID_MASK
		pr := af3_eval_frozen(ast, ast.root, ev, bank) & VALID_MASK
		if pr != tr do errs += 1
	}
	return errs
}

@(private)
bootstrap_ci16 :: proc(diffs: [HOLDOUT_STREAMS]i64) -> (mean_x100, lo_x100, hi_x100: i64, excl0: bool) {
	RESAMP :: 10000
	means: [RESAMP]i64
	rng: u64 = 0x43_2026_1220
	sum_all: i64 = 0
	for d in diffs do sum_all += d
	mean_x100 = (sum_all * 100) / HOLDOUT_STREAMS
	for ri in 0..<RESAMP {
		s: i64 = 0
		for _ in 0..<HOLDOUT_STREAMS {
			s += diffs[int(af3_rng_next(&rng) % HOLDOUT_STREAMS)]
		}
		means[ri] = (s * 100) / HOLDOUT_STREAMS
	}
	slice.sort(means[:])
	lo_x100 = means[250]
	hi_x100 = means[9750]
	excl0 = (lo_x100 > 0) || (hi_x100 < 0)
	return
}

@(private)
make_gauge_bank :: proc "contextless" (dev_w: [NUM_MACROS]u8) -> (g: [7]Search_Gauge_16) {
	g[0] = {w = dev_w, id = 0}
	g[1] = {w = {5, 5, 9, 9, OFF_W, OFF_W}, id = 1}
	g[2] = {w = {OFF_W, OFF_W, OFF_W, 8, 8, 10}, id = 2}
	g[3] = {w = {6, 5, OFF_W, OFF_W, OFF_W, OFF_W}, id = 3}
	g[4] = {w = {OFF_W, OFF_W, OFF_W, OFF_W, OFF_W, OFF_W}, id = 4}
	g[5] = {w = {6, 6, 8, 8, 8, 12}, id = 5}
	g[6] = {w = {7, 7, 10, 10, 10, 14}, id = 6}
	return g
}

@(private)
build_edge_deltas :: proc "contextless" (sup, opp: ^[10][10]u32, shuffled: bool, shuf_map: [10]u8) -> (d: [10][10]i8) {
	for p in 0..<10 {
		for c in 0..<10 {
			s := sup[p][c]; o := opp[p][c]
			if s == 0 && o == 0 do continue
			dv: i8 = -2 if s >= o + 2 else (-1 if s > o else (1 if o >= s + 2 else 0))
			if shuffled {
				d[int(shuf_map[p])][int(shuf_map[c])] = dv
			} else {
				d[p][c] = dv
			}
		}
	}
	return d
}

@(private)
update_edges :: proc "contextless" (ast: ^Frozen_AST, sup, opp: ^[10][10]u32, ok: bool) {
	for i in 0..<ast.count {
		nd := ast.nodes[i]
		p := int(nd.op)
		if p == 0 || p >= 10 do continue
		if nd.arity >= 1 {
			c0 := int(ast.nodes[nd.arg0].op)
			if c0 < 10 { if ok { sup[p][c0] += 1 } else { opp[p][c0] += 1 } }
		}
		if nd.arity >= 2 {
			c1 := int(ast.nodes[nd.arg1].op)
			if c1 < 10 { if ok { sup[p][c1] += 1 } else { opp[p][c1] += 1 } }
		}
	}
}

run_af3_suite :: proc(a: ^Search_Arena) -> (rep: A003_Report) {
	// Frozen a002 policy parameters verbatim (ZERO tuning against HOLDOUT_SEEDS!)
	DEV_W  := [NUM_MACROS]u8{5, 5, 10, 9, OFF_W, 12}
	CEXP   := [NUM_MACROS]u8{8, 8, 12, 12, 12, 20} // exact a002 Mode G CEXP verbatim

	// ── 1. MODE G (Generation-Time Early Exit, B=15,000, 16 Untouched Holdout Streams = 384 Tasks/Arm) ──
	g_names := [NUM_G_ARMS]string{
		"A3_dev", "A4", "A5", "A7", "A7_scalar_ctrl", "A7_shuffled_ctrl",
		"A8_7slot", "A9", "A9_reset",
		"HC0_DevGentleWake", "HC1_HybridEcho_3P4R", "HC2_InnerWeb_ScanOnly",
	}

	for ai in 0..<NUM_G_ARMS {
		ar := &rep.g_arms[ai]
		ar.name = g_names[ai]
		for si in 0..<HOLDOUT_STREAMS {
			seed := HOLDOUT_SEEDS[si]
			w := DEV_W
			evals_attr: [NUM_MACROS]u64
			sup, opp: [10][10]u32
			shuf_map := [10]u8{0, 1, 2, 3, 4, 5, 6, 7, 8, 9}
			srng := af3_mix64(seed ~ u64(ai * 7919))
			for i := 9; i > 0; i -= 1 {
				j := int(af3_rng_next(&srng) % u64(i + 1))
				shuf_map[i], shuf_map[j] = shuf_map[j], shuf_map[i]
			}
			gauges := make_gauge_bank(DEV_W)
			g_cur := 0
			s_vec: Work_Vec
			s_slv := 0; s_to := 0; s_vf := 0

			for slot in 0..<HOLDOUT_TASKS {
				fn_id := blind_fn_at(slot)
				perm := make_perm5(seed, u64(slot))
				e3 := af3_make_env3(seed, u64(slot), perm)
				t0 := task_truth(fn_id, {e3.w[0][0], e3.w[1][0], e3.w[2][0], e3.w[3][0], e3.w[4][0], e3.w[5][0]}) & VALID_MASK
				t1 := task_truth(fn_id, {e3.w[0][1], e3.w[1][1], e3.w[2][1], e3.w[3][1], e3.w[4][1], e3.w[5][1]}) & VALID_MASK
				t2 := task_truth(fn_id, {e3.w[0][2], e3.w[1][2], e3.w[2][2], e3.w[3][2], e3.w[4][2], e3.w[5][2]}) & VALID_MASK
				tvec: Work_Vec
				so: Search_Out

				switch ai {
				case 0: // A3_dev
					c := Search_Cfg{weights = w, w_core = W_CORE, horizon = HORIZON_Q, budget = B_MODE_G, rank_comm = true, pull_delay_up = true, full32_dedup = true}
					so = af3_search(a, e3, t0, t1, t2, &c); tvec = so.vec
				case 1: // A4 win-only
					c := Search_Cfg{weights = w, w_core = W_CORE, horizon = HORIZON_Q, budget = B_MODE_G, rank_comm = true, pull_delay_up = true, full32_dedup = true}
					so = af3_search(a, e3, t0, t1, t2, &c); tvec = so.vec; tvec.update += 1
					if so.ok {
						um := af3_ast_used_mask(&so.ast)
						for m in 0..<NUM_MACROS {
							if (um & (u16(1) << uint(m))) != 0 && w[m] != OFF_W {
								w[m] = max(u8(W_CORE), w[m] - 1)
							} else if w[m] != OFF_W {
								nw := w[m] + 1
								w[m] = OFF_W if nw >= CEXP[m] else nw
							}
						}
					}
				case 2, 3, 4, 5: // A5, A7, A7_scalar_ctrl, A7_shuffled_ctrl
					use_e := (ai == 3 || ai == 5)
					ed := build_edge_deltas(&sup, &opp, ai == 5, shuf_map)
					main_cap := (B_MODE_G - 2500) if (slot % 6 == 5) else B_MODE_G
					c := Search_Cfg{
						weights = w, w_core = W_CORE, horizon = HORIZON_Q, budget = main_cap,
						rank_comm = true, pull_delay_up = true, full32_dedup = true,
						use_edges = use_e, edge_deltas = ed, root_keyed = use_e,
					}
					so = af3_search(a, e3, t0, t1, t2, &c); tvec = so.vec
					for m in 0..<NUM_MACROS do evals_attr[m] += so.gen_by_m[m]
					if so.ok {
						um := af3_ast_used_mask(&so.ast)
						for m in 0..<NUM_MACROS {
							if (um & (u16(1) << uint(m))) != 0 {
								evals_attr[m] = 0
								if w[m] != OFF_W do w[m] = max(u8(W_CORE), w[m] - 1)
							} else if w[m] != OFF_W && evals_attr[m] >= 1200 {
								nw := w[m] + 1
								w[m] = OFF_W if nw >= CEXP[m] else nw
								evals_attr[m] = 0
							}
						}
						for m in 0..<NUM_MACROS {
							if w[m] == OFF_W {
								tvec.match_scan += 1
								if af3_ast_matches_macro(&so.ast, m) {
									w[m] = CEXP[m] - 2
									ar.wake_events += 1
									tvec.update += 1
								}
							}
						}
						if use_e { update_edges(&so.ast, &sup, &opp, true); tvec.update += 2 }
					} else {
						for m in 0..<NUM_MACROS {
							if w[m] != OFF_W && evals_attr[m] >= 800 {
								w[m] = OFF_W; evals_attr[m] = 0; tvec.update += 1
							}
						}
					}
					rem := B_MODE_G - int(tvec.candidate_eval)
					if slot % 6 == 5 || (!so.ok && rem >= 1500) {
						if rem < 800 {
							ar.unknowns += 1
						} else {
							dorm: [NUM_MACROS]int; dcnt := 0
							for m in 0..<NUM_MACROS { if w[m] == OFF_W { dorm[dcnt] = m; dcnt += 1 } }
							if dcnt > 0 {
								cm := dorm[slot % dcnt]
								wt := w; wt[cm] = CEXP[cm] - 2
								b_try := min(rem, 2500)
								ct := Search_Cfg{
									weights = wt, w_core = W_CORE, horizon = HORIZON_Q, budget = b_try,
									rank_comm = true, pull_delay_up = true, full32_dedup = true,
									use_edges = use_e, edge_deltas = ed, root_keyed = use_e,
								}
								sot := af3_search(a, e3, t0, t1, t2, &ct)
								work_add(&tvec, sot.vec)
								if sot.ok && (!so.ok || sot.vec.candidate_eval < so.vec.candidate_eval) {
									w[cm] = CEXP[cm] - 2; ar.wake_events += 1; ar.delayed_sav += 1
									if !so.ok do so = sot
								} else if sot.ok {
									ar.unused_probes += 1
								} else {
									ar.false_wakes += 1
								}
							}
						}
					}
				case 6: // A8_7slot
					g := &gauges[g_cur]
					c := Search_Cfg{weights = g.w, w_core = W_CORE, horizon = HORIZON_Q, budget = B_MODE_G, rank_comm = true, pull_delay_up = true, full32_dedup = true}
					so = af3_search(a, e3, t0, t1, t2, &c); tvec = so.vec; tvec.lookup += 7
					if so.ok {
						g.wins += 1; g.miss = 0; g.last_cost = u32(tvec.candidate_eval)
						um := af3_ast_used_mask(&so.ast)
						for m in 0..<NUM_MACROS {
							if (um & (u16(1) << uint(m))) != 0 && g.w[m] != OFF_W do g.w[m] = max(u8(W_CORE), g.w[m] - 1)
							if g.w[m] == OFF_W && af3_ast_matches_macro(&so.ast, m) { g.w[m] = CEXP[m] - 2; tvec.match_scan += 1 }
						}
						tvec.update += 1
					} else {
						g.miss += 1; g_cur = (g_cur + 1) % 7; tvec.update += 1
					}
				case 7, 8: // A9, A9_reset
					if ai == 8 do gauges = make_gauge_bank(DEV_W)
					ec := &gauges[g_cur]
					c := Search_Cfg{weights = ec.w, w_core = W_CORE, horizon = HORIZON_Q, budget = 10000, rank_comm = true, pull_delay_up = true, full32_dedup = true}
					so = af3_search(a, e3, t0, t1, t2, &c); tvec = so.vec; tvec.sync_birth += 1
					if !so.ok {
						for off in 1..=2 {
							rem := B_MODE_G - int(tvec.candidate_eval)
							if rem < 1500 do break
							ie := (g_cur + off) % 7
							ce := Search_Cfg{weights = gauges[ie].w, w_core = W_CORE, horizon = HORIZON_Q, budget = min(rem, 2500), rank_comm = true, pull_delay_up = true, full32_dedup = true}
							soe := af3_search(a, e3, t0, t1, t2, &ce)
							work_add(&tvec, soe.vec); tvec.sync_birth += 1
							if soe.ok { so = soe; g_cur = ie; gauges[ie].wins += 1; break }
						}
					}
					if so.ok {
						um := af3_ast_used_mask(&so.ast)
						e2 := &gauges[g_cur]
						for m in 0..<NUM_MACROS {
							if (um & (u16(1) << uint(m))) != 0 && e2.w[m] != OFF_W do e2.w[m] = max(u8(W_CORE), e2.w[m] - 1)
							if e2.w[m] == OFF_W && af3_ast_matches_macro(&so.ast, m) { e2.w[m] = CEXP[m] - 2; tvec.match_scan += 1 }
						}
						tvec.update += 1
					} else {
						g_cur = (g_cur + 1) % 7
					}
				case 9: // HC0_DevGentleWake (verbatim from a002)
					c := Search_Cfg{weights = w, w_core = W_CORE, horizon = HORIZON_Q, budget = B_MODE_G, rank_comm = true, pull_delay_up = true, full32_dedup = true}
					so = af3_search(a, e3, t0, t1, t2, &c); tvec = so.vec
					if so.ok {
						um := af3_ast_used_mask(&so.ast)
						for m in 0..<NUM_MACROS {
							if (um & (u16(1) << uint(m))) != 0 && w[m] != OFF_W do w[m] = max(u8(W_CORE), w[m] - 1)
							if w[m] == OFF_W && af3_ast_matches_macro(&so.ast, m) { w[m] = CEXP[m] - 2; tvec.match_scan += 1 }
						}
					}
				case 10: // HC1_HybridEcho_3P4R (verbatim from a002)
					ec := &gauges[g_cur]
					c := Search_Cfg{weights = ec.w, w_core = W_CORE, horizon = HORIZON_Q, budget = 10000, rank_comm = true, pull_delay_up = true, full32_dedup = true}
					so = af3_search(a, e3, t0, t1, t2, &c); tvec = so.vec; tvec.sync_birth += 1
					if !so.ok {
						fresh_b := make_gauge_bank(DEV_W)
						for ie in 3..<7 {
							rem := B_MODE_G - int(tvec.candidate_eval)
							if rem < 1200 do break
							ce := Search_Cfg{weights = fresh_b[ie].w, w_core = W_CORE, horizon = HORIZON_Q, budget = min(rem, 2500), rank_comm = true, pull_delay_up = true, full32_dedup = true}
							soe := af3_search(a, e3, t0, t1, t2, &ce); work_add(&tvec, soe.vec); tvec.sync_birth += 1
							if soe.ok { so = soe; g_cur = ie % 3; break }
						}
					}
				case 11: // HC2_InnerWeb_ScanOnly (verbatim from a002)
					ed := build_edge_deltas(&sup, &opp, false, {0, 1, 2, 3, 4, 5, 6, 7, 8, 9})
					c := Search_Cfg{weights = w, w_core = W_CORE, horizon = HORIZON_Q, budget = B_MODE_G, rank_comm = true, pull_delay_up = true, full32_dedup = true, use_edges = true, edge_deltas = ed, root_keyed = true}
					so = af3_search(a, e3, t0, t1, t2, &c); tvec = so.vec
					if so.ok {
						update_edges(&so.ast, &sup, &opp, true); tvec.update += 2
						for m in 0..<NUM_MACROS {
							if w[m] == OFF_W && af3_ast_matches_macro(&so.ast, m) { w[m] = CEXP[m] - 2; tvec.match_scan += 1 }
						}
					}
				}

				// Caution 4: hard per-task budget tracking!
				rep.total_tasks_checked += 1
				if tvec.candidate_eval > ar.max_per_task_evals do ar.max_per_task_evals = tvec.candidate_eval
				if tvec.candidate_eval > B_MODE_G {
					ar.over_budget_tasks += 1
					rep.total_over_budget += 1
				}

				reg := slot / 4
				if so.ok {
					tvec.verify += 64
					ve := verify_frozen(&so.ast, fn_id, a.bank[:], seed + 900_000 + u64(slot) * 1000, 64)
					// Caution 1: exact exhaustive finite-window Boolean equivalence certification!
					ck, crows := af3_certify_exact(&so.ast, fn_id, a.bank[:])
					ar.cert_rows_checked += crows
					switch ck {
					case .Exact_Certified:    ar.exact_certified += 1; rep.total_cert_exact += 1
					case .Bounded_Trace_Only: ar.bounded_trace_only += 1; rep.total_cert_bounded += 1
					case .Counterexample:     ar.cert_counterexamples += 1; rep.total_cert_cex += 1
					}
					if ve == 0 && ck != .Counterexample {
						s_slv += 1; ar.reg_slv[reg] += 1
						if af3_ast_used_mask(&so.ast) != 0 do ar.mac_wins += 1
					} else {
						if ve == 0 && ck == .Counterexample do ar.tr64_pass_cert_fail += 1
						s_vf += 1; ar.verify_fails += 1
						ar.reg_cost[reg] += u64(B_MODE_G)
					}
				} else {
					s_to += 1
					ar.reg_cost[reg] += u64(B_MODE_G)
				}
				ar.reg_cost[reg] += tariff_v1(tvec)
				work_add(&s_vec, tvec)
			}

			ar.solved += s_slv; ar.timeouts += s_to
			work_add(&ar.vec, s_vec)
			tp := u64(s_to) * u64(B_MODE_G)
			vp := u64(s_vf) * u64(B_MODE_G)
			ar.timeout_penalty += tp
			ar.vf_penalty += vp
			sc1 := tariff_v1(s_vec) + tp + vp
			ar.cost_v1 += sc1
			ar.stream_cost[si] = i64(sc1)
			ar.stream_slv[si]  = s_slv
		}

		// Exact 8-class additive accounting verification (0 discrepancy!)
		chk := ar.vec.candidate_eval + ar.vec.ast_op + ar.vec.lookup + ar.vec.match_scan +
			ar.vec.update + ar.vec.verify + ar.vec.sync_birth * 4 + ar.timeout_penalty + ar.vf_penalty
		reg_sum: u64 = 0
		for rc in ar.reg_cost do reg_sum += rc
		if chk != ar.cost_v1 || reg_sum != ar.cost_v1 {
			ar.accounting_mismatch += 1
			rep.total_acct_mismatch += 1
		}
	}

	// Paired 10,000-resample bootstrap 95% CIs over the 16 independent holdout streams
	// (positive mean_x100 = challenger saves cost over base!)
	pair_defs := [NUM_G_PAIRS][2]int{
		{0, 10}, // A3_dev -> HC1_HybridEcho_3P4R
		{0, 9},  // A3_dev -> HC0_DevGentleWake
		{0, 11}, // A3_dev -> HC2_InnerWeb_ScanOnly
		{3, 11}, // A7 -> HC2_InnerWeb_ScanOnly
		{2, 11}, // A5 -> HC2_InnerWeb_ScanOnly
		{1, 2},  // A4 -> A5
		{2, 3},  // A5 -> A7
		{4, 3},  // A7_scalar_ctrl -> A7
		{5, 3},  // A7_shuffled_ctrl -> A7
		{6, 7},  // A8_7slot -> A9
		{8, 7},  // A9_reset -> A9
	}
	for pi in 0..<NUM_G_PAIRS {
		bi := pair_defs[pi][0]; ci := pair_defs[pi][1]
		diffs: [HOLDOUT_STREAMS]i64
		dslv := 0
		for si in 0..<HOLDOUT_STREAMS {
			diffs[si] = rep.g_arms[bi].stream_cost[si] - rep.g_arms[ci].stream_cost[si]
			dslv += rep.g_arms[ci].stream_slv[si] - rep.g_arms[bi].stream_slv[si]
		}
		mx, lo, hi, ex := bootstrap_ci16(diffs)
		rep.g_pairs[pi] = Pair_Cmp{base = rep.g_arms[bi].name, challenger = rep.g_arms[ci].name, d_slv = dslv, mean_x100 = mx, lo_x100 = lo, hi_x100 = hi, ci_excl0 = ex}
	}

	// ── 2. MODE P (Strict Pop-Time Minimum-Cost Optimality, B=50,000, Separate Guarantee!) ──
	// 7 canonical exact targets testing ALL 6 macros + non-macro diff_a!
	p_fns := [NUM_P_TARGETS]int{23, 10, 24, 4, 14, 9, 2}
	p_names := [NUM_P_TARGETS]string{"d2_a", "l1x_ab", "eq_ab", "or_ab", "nor_ab", "diff_a", "lag3_xor"}
	band_names := [NUM_P_BANDS]string{"prim_only", "unit1_zombie_w3", "qstep_a002_6699912", "qstep_fixed_669669"}
	band_wc := [NUM_P_BANDS]u16{4, 1, 4, 4}
	band_h  := [NUM_P_BANDS]int{48, 12, 48, 48}
	band_w  := [NUM_P_BANDS][NUM_MACROS]u8{
		{OFF_W, OFF_W, OFF_W, OFF_W, OFF_W, OFF_W},
		{3, 3, 3, 3, 3, 3},
		{6, 6, 9, 9, 9, 12},
		{6, 6, 9, 6, 6, 9},
	}

	e3p := af3_make_env3(20261220, 0)
	for ti in 0..<NUM_P_TARGETS {
		fid := p_fns[ti]
		t0 := task_truth(fid, {e3p.w[0][0], e3p.w[1][0], e3p.w[2][0], e3p.w[3][0], e3p.w[4][0], e3p.w[5][0]}) & VALID_MASK
		t1 := task_truth(fid, {e3p.w[0][1], e3p.w[1][1], e3p.w[2][1], e3p.w[3][1], e3p.w[4][1], e3p.w[5][1]}) & VALID_MASK
		t2 := task_truth(fid, {e3p.w[0][2], e3p.w[1][2], e3p.w[2][2], e3p.w[3][2], e3p.w[4][2], e3p.w[5][2]}) & VALID_MASK
		for bi in 0..<NUM_P_BANDS {
			cfg := Search_Cfg{
				weights = band_w[bi], w_core = band_wc[bi], horizon = band_h[bi], budget = B_MODE_P,
				rank_comm = true, pull_delay_up = true, full32_dedup = true, pop_time_win = true,
			}
			so := af3_search(a, e3p, t0, t1, t2, &cfg)
			um: u16 = 0
			ck := Cert_Kind.Bounded_Trace_Only
			cr: u64 = 0
			if so.ok {
				um = af3_ast_used_mask(&so.ast)
				ck, cr = af3_certify_exact(&so.ast, fid, a.bank[:])
				switch ck {
				case .Exact_Certified:    rep.total_cert_exact += 1
				case .Bounded_Trace_Only: rep.total_cert_bounded += 1
				case .Counterexample:     rep.total_cert_cex += 1
				}
			}
			used_m := (um != 0)
			if bi == 1 && used_m do rep.p_unit1_macro_wins += 1
			if bi == 2 && used_m do rep.p_a002_band_macro_wins += 1
			if bi == 3 && used_m do rep.p_fixed_band_macro_wins += 1
			rep.p_grid[ti][bi] = P_Cell{
				target_name = p_names[ti], fn_id = fid, band_name = band_names[bi],
				ok = so.ok, win_cost = so.win_cost, used_mask = um, used_macro = used_m,
				cand_evals = so.vec.candidate_eval, cert_kind = ck, cert_rows = cr,
			}
		}
	}
	return rep
}
