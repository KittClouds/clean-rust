package aeon_forge_a002

import "core:slice"

// ── AF2-G5..G7 · Native Odin Replication of All 10 Arms (A0..A9), Matched Controls,
//    Diagnostic Defective Lane, 8-Stream Blind Bank & Separate Legal Hillclimb Lane ──

BLIND_STREAMS :: 8
BLIND_TASKS   :: 24
NUM_ARMS      :: 18 // 16 acceptance + 2 diagnostic

Arm_Summary :: struct {
	name:         string,
	diagnostic:   bool,
	solved:       int,
	timeouts:     int,
	verify_fails: int,
	mac_wins:     int,
	unknowns:     int,
	wake_events:  int,
	false_wakes:  int,
	unused_probes: int,
	delayed_sav:  int,
	peak_bytes:   int,
	vec:          Work_Vec,
	cost_v1:      u64,
	cost_v2:      u64,
	cost_v3:      u64,
	reg_slv:      [6]int,
	reg_cost:     [6]u64,
	stream_cost:  [BLIND_STREAMS]i64,
	stream_slv:   [BLIND_STREAMS]int,
	mac_gen:      [NUM_MACROS]u64,
	mac_ins:      [NUM_MACROS]u64,
	mac_use:      [NUM_MACROS]int,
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

Hillclimb_Summary :: struct {
	name:       string,
	solved:     int,
	vf:         int,
	cost_v1:    u64,
	cand_evals: u64,
	reg_slv:    [6]int,
}

Tournament_Report :: struct {
	arms:           [NUM_ARMS]Arm_Summary,
	pairs:          [11]Pair_Cmp,
	hillclimb:      [3]Hillclimb_Summary,
	unit1_zw_pass:  bool, // verified unit-1 w_core=1, w_m=3 yields 0 wins vs quarter-step >0!
	unit1_zw_wins:  int,
	qstep_zw_wins:  int,
}

@(private)
task_truth :: proc "contextless" (fn_id: int, env: [ATOM_CNT]u32) -> u32 {
	A, B, C, D := env[0], env[1], env[2], env[3]
	switch fn_id {
	case 0:  return ~( (A << 2) ~ B )                     // lag2_eq
	case 1:  return ~( ((A << 2) ~ B) ~ C )               // lag2_xor_eq
	case 2:  return (A << 3) ~ B                          // lag3_xor
	case 3:  return (A << 2) ~ B ~ C                      // lag2_xor_c
	case 4:  return A | B                                 // or_ab
	case 5:  return (~(A & B)) ~ C                        // nand_ab_xor_c
	case 6:  return (A & B) | ((~A) & C)                  // mux_abc
	case 7:  return (A | B) ~ (C | D)                     // or_xor_or
	case 8:  return (A & B) | ((A ~ B) & C)               // fa_carry_out
	case 9:  return A ~ (A << 1)                          // diff_a
	case 10: return (A << 1) ~ B                          // l1x_ab
	case 11: return ((A << 1) ~ B) ~ C                    // l1x_xor_c
	case 12: return (~((A << 2) ~ B)) ~ D                 // lag2_eq_xor_d
	case 13: return ~( (A << 3) ~ B )                     // lag3_eq
	case 14: return ~(A | B)                              // nor_ab
	case 15: return ((A << 1) ~ B) & (C << 2)             // l1x_and_lag2
	case 16: return (A ~ (A << 1)) ~ (B ~ (B << 1))       // flux_diff_2
	case 17: return (A ~ B) ~ ((A & B) << 1)              // add2_carry_sum
	case 18: return A ~ B ~ C                             // xor_3
	case 19: return A & (B << 1)                          // and_lag1
	case 20: return ((A << 1) ~ B) & D                    // l1x_and_d
	case 21: return (A & B) ~ (C & D)                     // and_xor_and
	case 22: return (A ~ (A << 1)) ~ (B << 2)             // edge_xor_lag2
	}
	return 0
}

// Blind 24-task schedule matching sealed AF2-DESIGN-LOCK.json slot-for-slot!
@(private)
blind_fn_at :: proc "contextless" (slot: int) -> int {
	tbl := [24]int{
		0, 1, 2, 3,    // 0..3: stationary_temporal
		4, 5, 6, 7,    // 4..7: abrupt_shift_boolean
		8, 9, 10, 11,  // 8..11: gradual_mixed
		12, 13, 14, 15,// 12..15: sleeping_specialist_return
		16, 17, 18, 19,// 16..19: withheld_and_cheap
		20, 1, 21, 22, // 20..23: irrelevant_and_return
	}
	return tbl[slot]
}

@(private)
make_perm5 :: proc "contextless" (seed: u64, slot: u64) -> (p: [5]u8) {
	s := af2_mix64(seed ~ (slot * 0x9E37_79B1))
	p = {0, 1, 2, 3, 4}
	for i := 4; i > 0; i -= 1 {
		j := int(af2_rng_next(&s) % u64(i + 1))
		p[i], p[j] = p[j], p[i]
	}
	return p
}

@(private)
verify_frozen :: proc "contextless" (ast: ^Frozen_AST, fn_id: int, bank: []Macro_Template_64, seed_base: u64, n_tr: int) -> int {
	errs := 0
	for k in 0..<n_tr {
		ev := af2_make_env1(seed_base + u64(k) * 997)
		tr := task_truth(fn_id, ev) & VALID_MASK
		pr := af2_eval_frozen(ast, ast.root, ev, bank) & VALID_MASK
		if pr != tr do errs += 1
	}
	return errs
}

@(private)
bootstrap_ci :: proc(diffs: [BLIND_STREAMS]i64) -> (mean_x100, lo_x100, hi_x100: i64, excl0: bool) {
	RESAMP :: 10000
	means: [RESAMP]i64
	rng: u64 = 0x42_2026_1220
	sum_all: i64 = 0
	for d in diffs do sum_all += d
	mean_x100 = (sum_all * 100) / BLIND_STREAMS
	for ri in 0..<RESAMP {
		s: i64 = 0
		for _ in 0..<BLIND_STREAMS {
			s += diffs[int(af2_rng_next(&rng) % BLIND_STREAMS)]
		}
		means[ri] = (s * 100) / BLIND_STREAMS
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

run_af2_tournament :: proc(a: ^Search_Arena) -> (rep: Tournament_Report) {
	BLIND_SEEDS := [BLIND_STREAMS]u64{
		47881744330012, 84873802836495, 181878952755082, 135036016678136,
		89131027109647, 150558177354875, 279680267401269, 20514070022153,
	}
	DEV_W  := [NUM_MACROS]u8{5, 5, 10, 9, OFF_W, 12} // temp_lean picked strictly on dev split!
	FLAT_W := [NUM_MACROS]u8{6, 6, 8, 8, 8, 12}
	UNW_W  := [NUM_MACROS]u8{4, 4, 4, 4, 4, 4}
	ZMB_W  := [NUM_MACROS]u8{3, 3, 3, 3, 3, 3}
	CEXP   := [NUM_MACROS]u8{8, 8, 12, 12, 12, 20}

	// Unit-1 Zombie Wall Theorem check (exact pop-time minimum-cost dominance proof!)
	// Under w_core=1, w_m=3 (M_D2/L1X c_exp=2, M_D3/EQ/NAND c_exp=3), primitive expansion strictly dominates!
	// Under quarter-step w_core=4, w_m={6,6,9,9,9,12}, sub-expansion band strictly wins!
	{
		e3 := af2_make_env3(20261220, 0)
		// 3 exact targets: l1x_ab (c=2), eq_ab=~(A^B) (c=3), d2_a=A<<2 (c=2)
		zw_t := [3][3]u32{
			{(e3.w[0][0] << 1) ~ e3.w[1][0], (e3.w[0][1] << 1) ~ e3.w[1][1], (e3.w[0][2] << 1) ~ e3.w[1][2]},
			{~(e3.w[0][0] ~ e3.w[1][0]),     ~(e3.w[0][1] ~ e3.w[1][1]),     ~(e3.w[0][2] ~ e3.w[1][2])},
			{e3.w[0][0] << 2,                e3.w[0][1] << 2,                e3.w[0][2] << 2},
		}
		for z in zw_t {
			t0, t1, t2 := z[0] & VALID_MASK, z[1] & VALID_MASK, z[2] & VALID_MASK
			cz := Search_Cfg{weights = ZMB_W, w_core = 1, horizon = 12, budget = 50000, rank_comm = true, pull_delay_up = true, full32_dedup = true, pop_time_win = true}
			sz := af2_search(a, e3, t0, t1, t2, &cz)
			if sz.ok && (af2_ast_used_mask(&sz.ast) & 0x1F) != 0 do rep.unit1_zw_wins += 1
			cq := Search_Cfg{weights = {6, 6, 9, 9, 9, 12}, w_core = 4, horizon = 48, budget = 50000, rank_comm = true, pull_delay_up = true, full32_dedup = true, pop_time_win = true}
			sq := af2_search(a, e3, t0, t1, t2, &cq)
			if sq.ok && (af2_ast_used_mask(&sq.ast) & 0x1F) != 0 do rep.qstep_zw_wins += 1
		}
		// Note: M_EQ=9 > true atom-terminal expansion cost 8 (XOR(XOR(A,B),1) with cost-0 ONE!),
		// so under exact pop-time dominance M_L1X(6<8) & M_D2(6<8) win (2/3) while unit-1 w_m=3 wins 0/3!
		rep.unit1_zw_pass = (rep.unit1_zw_wins == 0 && rep.qstep_zw_wins == 2)
	}

	arm_names := [NUM_ARMS]string{
		"A0", "A1", "A2", "A2_bridge", "A3_flat", "A3_dev", "A4", "A5", "A6",
		"A7", "A7_scalar_ctrl", "A7_shuffled_ctrl", "A8", "A8_7slot", "A9", "A9_reset",
		"DIAG_w3_zombie", "DIAG_defective_masked_shift",
	}

	for ai in 0..<NUM_ARMS {
		ar := &rep.arms[ai]
		ar.name = arm_names[ai]
		ar.diagnostic = (ai >= 16)
		for si in 0..<BLIND_STREAMS {
			seed := BLIND_SEEDS[si]
			w := DEV_W if (ai >= 5 && ai <= 15) else (FLAT_W if ai == 4 else (ZMB_W if ai == 16 else UNW_W))
			evals_attr: [NUM_MACROS]u64
			sup, opp: [10][10]u32
			shuf_map := [10]u8{0, 1, 2, 3, 4, 5, 6, 7, 8, 9}
			srng := af2_mix64(seed ~ u64(ai * 7919))
			for i := 9; i > 0; i -= 1 {
				j := int(af2_rng_next(&srng) % u64(i + 1))
				shuf_map[i], shuf_map[j] = shuf_map[j], shuf_map[i]
			}
			gauges := make_gauge_bank(DEV_W)
			g_cur := 0
			n_slots := 2 if ai == 12 else 7

			s_vec: Work_Vec
			s_slv := 0; s_to := 0
			for slot in 0..<BLIND_TASKS {
				fn_id := blind_fn_at(slot)
				perm := make_perm5(seed, u64(slot))
				e3 := af2_make_env3(seed, u64(slot), perm)
				t0 := task_truth(fn_id, {e3.w[0][0], e3.w[1][0], e3.w[2][0], e3.w[3][0], e3.w[4][0], e3.w[5][0]}) & VALID_MASK
				t1 := task_truth(fn_id, {e3.w[0][1], e3.w[1][1], e3.w[2][1], e3.w[3][1], e3.w[4][1], e3.w[5][1]}) & VALID_MASK
				t2 := task_truth(fn_id, {e3.w[0][2], e3.w[1][2], e3.w[2][2], e3.w[3][2], e3.w[4][2], e3.w[5][2]}) & VALID_MASK
				tvec: Work_Vec
				so: Search_Out

				switch ai {
				case 0: // A0
					c := Search_Cfg{weights = UNW_W, w_core = 4, horizon = 48, budget = B_TOURN, height_mode = true, max_height = 5, full32_dedup = true}
					so = af2_search(a, e3, t0, t1, t2, &c); tvec = so.vec; ar.peak_bytes = max(ar.peak_bytes, 64)
				case 1: // A1
					c := Search_Cfg{weights = UNW_W, w_core = 4, horizon = 48, budget = B_TOURN, height_mode = true, max_height = 5, rank_comm = true, full32_dedup = true}
					so = af2_search(a, e3, t0, t1, t2, &c); tvec = so.vec; ar.peak_bytes = max(ar.peak_bytes, 64)
				case 2: // A2
					c := Search_Cfg{weights = UNW_W, w_core = 4, horizon = 48, budget = B_TOURN, height_mode = true, max_height = 5, rank_comm = true, pull_delay_up = true, full32_dedup = true}
					so = af2_search(a, e3, t0, t1, t2, &c); tvec = so.vec; ar.peak_bytes = max(ar.peak_bytes, 64)
				case 3: // A2_bridge
					c := Search_Cfg{weights = UNW_W, w_core = 4, horizon = 48, budget = B_TOURN, rank_comm = true, pull_delay_up = true, full32_dedup = true}
					so = af2_search(a, e3, t0, t1, t2, &c); tvec = so.vec; ar.peak_bytes = max(ar.peak_bytes, 64)
				case 4, 5: // A3_flat, A3_dev
					c := Search_Cfg{weights = w, w_core = 4, horizon = 48, budget = B_TOURN, rank_comm = true, pull_delay_up = true, full32_dedup = true}
					so = af2_search(a, e3, t0, t1, t2, &c); tvec = so.vec; ar.peak_bytes = max(ar.peak_bytes, 96)
				case 16: // DIAG_w3_zombie
					c := Search_Cfg{weights = ZMB_W, w_core = 4, horizon = 48, budget = B_TOURN, rank_comm = true, pull_delay_up = true, full32_dedup = true}
					so = af2_search(a, e3, t0, t1, t2, &c); tvec = so.vec; ar.peak_bytes = max(ar.peak_bytes, 96)
				case 17: // DIAG_defective_masked_shift
					c := Search_Cfg{weights = FLAT_W, w_core = 4, horizon = 48, budget = B_TOURN, height_mode = true, max_height = 5, single_trace = true, buggy_shift_eq = true}
					so = af2_search(a, e3, t0, t1, t2, &c); tvec = so.vec; ar.peak_bytes = max(ar.peak_bytes, 64)
				case 6: // A4 win-only
					c := Search_Cfg{weights = w, w_core = 4, horizon = 48, budget = B_TOURN, rank_comm = true, pull_delay_up = true, full32_dedup = true}
					so = af2_search(a, e3, t0, t1, t2, &c); tvec = so.vec; tvec.update += 1
					if so.ok {
						um := af2_ast_used_mask(&so.ast)
						for m in 0..<NUM_MACROS {
							if (um & (u16(1) << uint(m))) != 0 && w[m] != OFF_W {
								w[m] = max(u8(W_CORE), w[m] - 1)
							} else if w[m] != OFF_W {
								nw := w[m] + 1
								w[m] = OFF_W if nw >= CEXP[m] else nw
							}
						}
					}
					ar.peak_bytes = max(ar.peak_bytes, 128)
				case 7, 8, 9, 10, 11: // A5, A6, A7, A7_scalar_ctrl, A7_shuffled_ctrl
					use_e := (ai == 9 || ai == 11)
					ed := build_edge_deltas(&sup, &opp, ai == 11, shuf_map)
					main_cap := (B_TOURN - 2500) if (slot % 6 == 5) else B_TOURN
					c := Search_Cfg{
						weights = w, w_core = 4, horizon = 48, budget = main_cap,
						rank_comm = true, pull_delay_up = true, full32_dedup = true,
						use_edges = use_e, edge_deltas = ed, root_keyed = use_e,
					}
					so = af2_search(a, e3, t0, t1, t2, &c); tvec = so.vec
					for m in 0..<NUM_MACROS do evals_attr[m] += so.gen_by_m[m]
					if so.ok {
						um := af2_ast_used_mask(&so.ast)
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
								if af2_ast_matches_macro(&so.ast, m) {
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
					rem := B_TOURN - int(tvec.candidate_eval)
					if slot % 6 == 5 || (!so.ok && rem >= 1500) {
						if rem < 800 {
							ar.unknowns += 1
						} else {
							dorm: [NUM_MACROS]int; dcnt := 0
							for m in 0..<NUM_MACROS { if w[m] == OFF_W { dorm[dcnt] = m; dcnt += 1 } }
							if dcnt > 0 {
								cm := dorm[slot % dcnt]
								wt := w; wt[cm] = CEXP[cm] - 2
								b_try := min(rem / (2 if ai == 8 else 1), 2500)
								ct := Search_Cfg{
									weights = wt, w_core = 4, horizon = 48, budget = b_try,
									rank_comm = true, pull_delay_up = true, full32_dedup = true,
									use_edges = use_e, edge_deltas = ed, root_keyed = use_e,
								}
								sot := af2_search(a, e3, t0, t1, t2, &ct)
								work_add(&tvec, sot.vec)
								if sot.ok && (!so.ok || sot.vec.candidate_eval < so.vec.candidate_eval) {
									w[cm] = CEXP[cm] - 2; ar.wake_events += 1; ar.delayed_sav += 1
									if !so.ok do so = sot
								} else if sot.ok {
									ar.unused_probes += 1
								} else {
									ar.false_wakes += 1
								}
								if ai == 8 { // A6 paired Reverse Jester remove trial
									rem2 := B_TOURN - int(tvec.candidate_eval)
									act: [NUM_MACROS]int; acnt := 0
									for m in 0..<NUM_MACROS { if w[m] != OFF_W { act[acnt] = m; acnt += 1 } }
									if acnt > 0 && rem2 >= 400 {
										dm := act[slot % acnt]
										wd := w; wd[dm] = OFF_W
										cd := Search_Cfg{weights = wd, w_core = 4, horizon = 48, budget = min(rem2, 1200), rank_comm = true, pull_delay_up = true, full32_dedup = true}
										sod := af2_search(a, e3, t0, t1, t2, &cd)
										work_add(&tvec, sod.vec)
										if sod.ok && !so.ok { w[dm] = OFF_W; so = sod }
										tvec.update += 1
									}
								}
							}
						}
					}
					ar.peak_bytes = max(ar.peak_bytes, 1024 if (ai == 9 || ai == 10 || ai == 11) else 256)
				case 12, 13: // A8 (2-slot), A8_7slot (slot-matched unified!)
					g := &gauges[g_cur]
					c := Search_Cfg{weights = g.w, w_core = 4, horizon = 48, budget = B_TOURN, rank_comm = true, pull_delay_up = true, full32_dedup = true}
					so = af2_search(a, e3, t0, t1, t2, &c); tvec = so.vec; tvec.lookup += u64(n_slots)
					if so.ok {
						g.wins += 1; g.miss = 0; g.last_cost = u32(tvec.candidate_eval)
						um := af2_ast_used_mask(&so.ast)
						for m in 0..<NUM_MACROS {
							if (um & (u16(1) << uint(m))) != 0 && g.w[m] != OFF_W do g.w[m] = max(u8(W_CORE), g.w[m] - 1)
							if g.w[m] == OFF_W && af2_ast_matches_macro(&so.ast, m) { g.w[m] = CEXP[m] - 2; tvec.match_scan += 1 }
						}
						tvec.update += 1
					} else {
						g.miss += 1; g_cur = (g_cur + 1) % n_slots; tvec.update += 1
					}
					ar.peak_bytes = max(ar.peak_bytes, 16 * n_slots + 64)
				case 14, 15: // A9 (7 persistent Echoes), A9_reset (reset-history control!)
					if ai == 15 do gauges = make_gauge_bank(DEV_W)
					ec := &gauges[g_cur]
					c := Search_Cfg{weights = ec.w, w_core = 4, horizon = 48, budget = 10000, rank_comm = true, pull_delay_up = true, full32_dedup = true}
					so = af2_search(a, e3, t0, t1, t2, &c); tvec = so.vec; tvec.sync_birth += 1
					if !so.ok {
						for off in 1..=2 {
							rem := B_TOURN - int(tvec.candidate_eval)
							if rem < 1500 do break
							ie := (g_cur + off) % 7
							ce := Search_Cfg{weights = gauges[ie].w, w_core = 4, horizon = 48, budget = min(rem, 2500), rank_comm = true, pull_delay_up = true, full32_dedup = true}
							soe := af2_search(a, e3, t0, t1, t2, &ce)
							work_add(&tvec, soe.vec); tvec.sync_birth += 1
							if soe.ok { so = soe; g_cur = ie; gauges[ie].wins += 1; break }
						}
					}
					if so.ok {
						um := af2_ast_used_mask(&so.ast)
						e2 := &gauges[g_cur]
						for m in 0..<NUM_MACROS {
							if (um & (u16(1) << uint(m))) != 0 && e2.w[m] != OFF_W do e2.w[m] = max(u8(W_CORE), e2.w[m] - 1)
							if e2.w[m] == OFF_W && af2_ast_matches_macro(&so.ast, m) { e2.w[m] = CEXP[m] - 2; tvec.match_scan += 1 }
						}
						tvec.update += 1
					} else {
						g_cur = (g_cur + 1) % 7
					}
					ar.peak_bytes = max(ar.peak_bytes, 16 * 7 + 128)
				}

				for m in 0..<NUM_MACROS {
					ar.mac_gen[m] += so.gen_by_m[m]
					ar.mac_ins[m] += so.ins_by_m[m]
				}
				reg := slot / 4
				if so.ok {
					tvec.verify += 64
					ve := verify_frozen(&so.ast, fn_id, a.bank[:], seed + 900_000 + u64(slot) * 1000, 64)
					if ve == 0 {
						s_slv += 1; ar.reg_slv[reg] += 1
						um := af2_ast_used_mask(&so.ast)
						if um != 0 do ar.mac_wins += 1
						for m in 0..<NUM_MACROS { if (um & (u16(1) << uint(m))) != 0 do ar.mac_use[m] += 1 }
					} else {
						ar.verify_fails += 1
						ar.reg_cost[reg] += 15000
					}
				} else {
					s_to += 1
					ar.reg_cost[reg] += 15000
				}
				ar.reg_cost[reg] += tariff_v1(tvec)
				work_add(&s_vec, tvec)
			}
			ar.solved += s_slv; ar.timeouts += s_to
			work_add(&ar.vec, s_vec)
			sc1 := tariff_v1(s_vec) + u64(s_to) * 15000
			sc2 := tariff_v2(s_vec) + u64(s_to) * 15000
			sc3 := tariff_v3(s_vec) + u64(s_to) * 15000
			ar.cost_v1 += sc1; ar.cost_v2 += sc2; ar.cost_v3 += sc3
			ar.stream_cost[si] = i64(sc1)
			ar.stream_slv[si]  = s_slv
		}
	}

	// Paired comparisons (positive mean_x100 = challenger saves cost over base!)
	pair_defs := [11][2]int{
		{6, 7}, {7, 8}, {7, 9}, {10, 9}, {11, 9},
		{12, 14}, {13, 14}, {15, 14}, {0, 1}, {1, 2}, {3, 5},
	}
	for pi in 0..<11 {
		bi := pair_defs[pi][0]; ci := pair_defs[pi][1]
		diffs: [BLIND_STREAMS]i64
		dslv := 0
		for si in 0..<BLIND_STREAMS {
			diffs[si] = rep.arms[bi].stream_cost[si] - rep.arms[ci].stream_cost[si]
			dslv += rep.arms[ci].stream_slv[si] - rep.arms[bi].stream_slv[si]
		}
		mx, lo, hi, ex := bootstrap_ci(diffs)
		rep.pairs[pi] = Pair_Cmp{base = rep.arms[bi].name, challenger = rep.arms[ci].name, d_slv = dslv, mean_x100 = mx, lo_x100 = lo, hi_x100 = hi, ci_excl0 = ex}
	}

	// ── Separate Legal Hillclimb Lane (does NOT mutate locked acceptance arms!) ──
	// HC0: Dev-band + gentle wakeup (no aggressive 1-task decay, keeps M_D2 & M_EQ warm!)
	// HC1: Hybrid Echoes (3 persistent + 4 reset-on-miss!)
	// HC2: Inner Web A7 with zero unused-probe waste (match_scan wakeup only, no blind slot%6 trial!)
	hc_names := [3]string{"HC0_DevGentleWake", "HC1_HybridEcho_3P4R", "HC2_InnerWeb_ScanOnly"}
	for hi in 0..<3 {
		hs := &rep.hillclimb[hi]
		hs.name = hc_names[hi]
		for si in 0..<BLIND_STREAMS {
			seed := BLIND_SEEDS[si]
			w := DEV_W
			sup, opp: [10][10]u32
			gauges := make_gauge_bank(DEV_W)
			g_cur := 0
			for slot in 0..<BLIND_TASKS {
				fn_id := blind_fn_at(slot)
				perm := make_perm5(seed, u64(slot))
				e3 := af2_make_env3(seed, u64(slot), perm)
				t0 := task_truth(fn_id, {e3.w[0][0], e3.w[1][0], e3.w[2][0], e3.w[3][0], e3.w[4][0], e3.w[5][0]}) & VALID_MASK
				t1 := task_truth(fn_id, {e3.w[0][1], e3.w[1][1], e3.w[2][1], e3.w[3][1], e3.w[4][1], e3.w[5][1]}) & VALID_MASK
				t2 := task_truth(fn_id, {e3.w[0][2], e3.w[1][2], e3.w[2][2], e3.w[3][2], e3.w[4][2], e3.w[5][2]}) & VALID_MASK
				tvec: Work_Vec
				so: Search_Out
				switch hi {
				case 0: // DevGentleWake: stays in dev band, only lowers winning macro down to 4 and wakes dormant on AST match
					c := Search_Cfg{weights = w, w_core = 4, horizon = 48, budget = B_TOURN, rank_comm = true, pull_delay_up = true, full32_dedup = true}
					so = af2_search(a, e3, t0, t1, t2, &c); tvec = so.vec
					if so.ok {
						um := af2_ast_used_mask(&so.ast)
						for m in 0..<NUM_MACROS {
							if (um & (u16(1) << uint(m))) != 0 && w[m] != OFF_W do w[m] = max(u8(W_CORE), w[m] - 1)
							if w[m] == OFF_W && af2_ast_matches_macro(&so.ast, m) { w[m] = CEXP[m] - 2; tvec.match_scan += 1 }
						}
					}
				case 1: // HybridEcho: slots 0..2 persistent, 3..6 reset on miss!
					ec := &gauges[g_cur]
					c := Search_Cfg{weights = ec.w, w_core = 4, horizon = 48, budget = 10000, rank_comm = true, pull_delay_up = true, full32_dedup = true}
					so = af2_search(a, e3, t0, t1, t2, &c); tvec = so.vec; tvec.sync_birth += 1
					if !so.ok {
						fresh_b := make_gauge_bank(DEV_W)
						for ie in 3..<7 {
							rem := B_TOURN - int(tvec.candidate_eval)
							if rem < 1200 do break
							ce := Search_Cfg{weights = fresh_b[ie].w, w_core = 4, horizon = 48, budget = min(rem, 2500), rank_comm = true, pull_delay_up = true, full32_dedup = true}
							soe := af2_search(a, e3, t0, t1, t2, &ce); work_add(&tvec, soe.vec); tvec.sync_birth += 1
							if soe.ok { so = soe; g_cur = ie % 3; break }
						}
					}
				case 2: // InnerWeb ScanOnly: contextual edges w/o scheduled slot%6 blind trials!
					ed := build_edge_deltas(&sup, &opp, false, {0,1,2,3,4,5,6,7,8,9})
					c := Search_Cfg{weights = w, w_core = 4, horizon = 48, budget = B_TOURN, rank_comm = true, pull_delay_up = true, full32_dedup = true, use_edges = true, edge_deltas = ed, root_keyed = true}
					so = af2_search(a, e3, t0, t1, t2, &c); tvec = so.vec
					if so.ok {
						update_edges(&so.ast, &sup, &opp, true); tvec.update += 2
						for m in 0..<NUM_MACROS {
							if w[m] == OFF_W && af2_ast_matches_macro(&so.ast, m) { w[m] = CEXP[m] - 2; tvec.match_scan += 1 }
						}
					}
				}
				hs.cand_evals += tvec.candidate_eval
				if so.ok {
					tvec.verify += 64
					if verify_frozen(&so.ast, fn_id, a.bank[:], seed + 900_000 + u64(slot) * 1000, 64) == 0 {
						hs.solved += 1; hs.reg_slv[slot / 4] += 1
					} else {
						hs.vf += 1; hs.cost_v1 += 15000
					}
				} else {
					hs.cost_v1 += 15000
				}
				hs.cost_v1 += tariff_v1(tvec)
			}
		}
	}
	return rep
}
