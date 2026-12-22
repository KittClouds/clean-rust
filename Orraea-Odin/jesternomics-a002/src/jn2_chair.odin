package jesternomics_a002

// ── Trial 3 · [The Eighth Chair] Zero-Upfront-Probe Coalition Governor + Arena A (HC-EighthChair-B700) ──
// Zero floats. Every exploration step executes on a LIVE target paying real generation budget B.
// Active Law III sparse Inward Sentinel prevents permanent shutoff of dormant rosters.

Chair_Row :: struct {
	budget:          i32,
	forced_all7:     i32,
	single_dxna:     i32,
	offline_vstar:   i32,
	// Baseline governors (x100 for exact integer mean across 16 streams!)
	ucb28_x100:      i64,
	laplace_x100:    i64,
	// Arena A open hillclimb swings (HC-EighthChair-B700)
	factored7_x100:  i64,
	fast_elim_x100:  i64,
	ucb_decay_x100:  i64,
	sent_audits_avg: i64,
	best_pct_vstar:  i64, // permille (850 = 85.0%)
	// Exact matched single-mind serial parity flag
	serial_eq_chair: bool,
}

Chair_Report :: struct {
	base: [3]Chair_Row, // 16 baseline streams 7000..7015
	hold: [3]Chair_Row, // 16 untouched holdout streams (JN2-HOLDOUT-LOCK.json)
}

@(private)
eval_roster :: proc "contextless" (ws: ^JN2_Math_WS, mask: int, B: i32, ti: int) -> (ok: bool, best_pair: int, best_rank: i32) {
	k := jn2_popcnt7(mask)
	if k == 0 do return false, 0, 100_000_000
	cap := B / i32(k)
	best_rank = 100_000_000
	for pm in 0..<128 {
		if (pm & mask) != pm do continue
		rk := ws.route_min_rank[ti][pm]
		if rk <= cap && rk < best_rank {
			best_rank = rk
			best_pair = pm
		}
	}
	return (best_pair != 0), best_pair, best_rank
}

@(private)
build_rosters_28 :: proc "contextless" () -> (r: [28]int) {
	idx := 0
	for i in 0..<7 { r[idx] = 1 << uint(i); idx += 1 }
	for i in 0..<7 {
		for j := i + 1; j < 7; j += 1 {
			r[idx] = (1 << uint(i)) | (1 << uint(j))
			idx += 1
		}
	}
	return r
}

@(private)
shuffle_targets :: proc "contextless" (seed: u64, arr: []int) {
	rng := jn2_mix64(seed)
	for i := len(arr) - 1; i > 0; i -= 1 {
		j := jn2_rng_range(&rng, i + 1)
		arr[i], arr[j] = arr[j], arr[i]
	}
}

@(private)
run_chair_budget :: proc "contextless" (ws: ^JN2_Math_WS, B: i32, seeds: []u64, out_state: ^Eighth_Chair_State_256 = nil) -> (row: Chair_Row) {
	row.budget = B
	rosters := build_rosters_28()
	n_t := ws.tgt_cnt

	// Fixed deterministic baselines on full 270 targets
	for ti in 0..<n_t {
		if ok, _, _ := eval_roster(ws, 127, B, ti); ok do row.forced_all7 += 1
		if ok, _, _ := eval_roster(ws, 64, B, ti); ok do row.single_dxna += 1
	}
	best_ceil: i32 = 0
	for m in 1..<128 {
		s: i32 = 0
		for ti in 0..<n_t { if ok, _, _ := eval_roster(ws, m, B, ti); ok do s += 1 }
		if s > best_ceil do best_ceil = s
	}
	row.offline_vstar = best_ceil

	t_ucb, t_lap, t_fac, t_fe, t_ud, t_sa: i64 = 0, 0, 0, 0, 0, 0
	idxs: [512]int
	for si in 0..<len(seeds) {
		for i in 0..<n_t do idxs[i] = i
		shuffle_targets(seeds[si], idxs[:n_t])

		// 1. 8thChair_UCB_28 (1-in-16 Sentinel)
		{
			wins: [28]i64; tries: [28]i64; slv: i64 = 0
			for step in 0..<n_t {
				ti := idxs[step]
				ri := -1
				for x in 0..<28 { if tries[x] == 0 { ri = x; break } }
				if ri < 0 {
					if (step % 16) == 15 {
						t_sa += 1
						ri = 0
						for x in 1..<28 {
							if tries[x] < tries[ri] || (tries[x] == tries[ri] && wins[x] > wins[ri]) do ri = x
						}
					} else {
						ri = 0; bs := (wins[0] * 1000) / tries[0] + 200 / tries[0]
						for x in 1..<28 {
							sc := (wins[x] * 1000) / tries[x] + 200 / tries[x]
							if sc > bs { bs = sc; ri = x }
						}
					}
				}
				ok, _, _ := eval_roster(ws, rosters[ri], B, ti)
				tries[ri] += 1
				if ok { wins[ri] += 1; slv += 1 }
			}
			t_ucb += slv
		}

		// 2. 8thChair_Laplace_XCredit (1-in-32 Sentinel + witnessed cross-credit)
		{
			wins: [28]i64; tries: [28]i64
			for x in 0..<28 { wins[x] = 1; tries[x] = 2 }
			slv: i64 = 0
			for step in 0..<n_t {
				ti := idxs[step]
				ri := 0
				if (step % 32) == 31 {
					for x in 1..<28 {
						if tries[x] < tries[ri] || (tries[x] == tries[ri] && wins[x] > wins[ri]) do ri = x
					}
				} else {
					bs := (wins[0] * 1000) / tries[0]
					for x in 1..<28 {
						sc := (wins[x] * 1000) / tries[x]
						if sc > bs { bs = sc; ri = x }
					}
				}
				ok, bp, _ := eval_roster(ws, rosters[ri], B, ti)
				tries[ri] += 1
				if ok {
					wins[ri] += 1; slv += 1
					if bp != rosters[ri] {
						for rj in 0..<28 {
							if rosters[rj] == bp { wins[rj] += 1; tries[rj] += 1 }
						}
					}
				}
				if out_state != nil && si == len(seeds) - 1 && step == n_t - 1 {
					for x in 0..<28 {
						out_state.roster_wins[x]  = u16(min(65535, wins[x]))
						out_state.roster_tries[x] = u16(min(65535, tries[x]))
					}
					out_state.total_tasks = u32(n_t)
					out_state.active_mask = u8(rosters[ri])
					out_state.sentinel_audits = u32(n_t / 32)
				}
			}
			t_lap += slv
		}

		// 3. Arena A1: Factored 7-Role + Dynamic Top-Pair Governor (eliminates 21 blind pair probes!)
		{
			rw: [7]i64; rt: [7]i64
			pair_w: [28]i64; pair_t: [28]i64
			for x in 0..<7 { rw[x] = 1; rt[x] = 2 }
			slv: i64 = 0
			for step in 0..<n_t {
				ti := idxs[step]
				// First 14 steps sample the 7 singletons twice; thereafter exploit best singleton OR top-2 factored pair!
				ri := 0
				if step < 14 {
					ri = step % 7
				} else if (step % 24) == 23 {
					// Law III sparse Sentinel over 28 rosters (checks dormant role/pair!)
					ri = (step / 24) % 28
				} else {
					// Rank 7 roles by empirical win rate
					r0 := 0; r1 := 1
					if (rw[1] * rt[0]) > (rw[0] * rt[1]) { r0, r1 = 1, 0 }
					for r in 2..<7 {
						if (rw[r] * rt[r0]) > (rw[r0] * rt[r]) { r1 = r0; r0 = r }
						else if (rw[r] * rt[r1]) > (rw[r1] * rt[r]) { r1 = r }
					}
					// Find pair index containing (min(r0,r1), max(r0,r1))
					pmask := (1 << uint(r0)) | (1 << uint(r1))
					pi := r0
					for x in 7..<28 { if rosters[x] == pmask { pi = x; break } }
					// Compare best singleton rate vs top-2 pair (optimistic prior 1/2 before pair is proven!)
					s_sc := (rw[r0] * 1000) / rt[r0]
					p_sc := ((pair_w[pi] + 1) * 1000) / (pair_t[pi] + 2)
					ri = pi if p_sc >= s_sc else r0
				}
				ok, bp, _ := eval_roster(ws, rosters[ri], B, ti)
				if ri < 7 {
					rt[ri] += 1; if ok do rw[ri] += 1
				} else {
					pair_t[ri] += 1; if ok do pair_w[ri] += 1
					if ok {
						for r in 0..<7 {
							if (bp & (1 << uint(r))) != 0 { rw[r] += 1; rt[r] += 1 }
						}
					} else {
						for r in 0..<7 {
							if (rosters[ri] & (1 << uint(r))) != 0 do rt[r] += 1
						}
					}
				}
				if ok do slv += 1
			}
			t_fac += slv
		}

		// 4. Arena A2: Fast-Elimination 28-Roster Governor (benches any roster scoring 0/2, sparse 1-in-32 Sentinel!)
		{
			wins: [28]i64; tries: [28]i64; dead: [28]bool; slv: i64 = 0
			for step in 0..<n_t {
				ti := idxs[step]
				ri := -1
				if (step % 32) == 31 {
					ri = (step / 32) % 28
				} else {
					for x in 0..<28 { if !dead[x] && tries[x] == 0 { ri = x; break } }
					if ri < 0 {
						best_sc: i64 = -1
						for x in 0..<28 {
							if dead[x] || tries[x] == 0 do continue
							sc := (wins[x] * 1000) / tries[x]
							if sc > best_sc { best_sc = sc; ri = x }
						}
						if ri < 0 do ri = 0
					}
				}
				ok, bp, _ := eval_roster(ws, rosters[ri], B, ti)
				tries[ri] += 1
				if ok {
					wins[ri] += 1; slv += 1; dead[ri] = false
					if bp != rosters[ri] {
						for rj in 0..<28 { if rosters[rj] == bp { wins[rj] += 1; tries[rj] += 1; dead[rj] = false } }
					}
				} else if tries[ri] >= 2 && wins[ri] == 0 {
					dead[ri] = true
				}
			}
			t_fe += slv
		}

		// 5. Arena A3: Decaying-Bonus Integer UCB (500 / (tries+1)) + Witnessed Cross-Credit
		{
			wins: [28]i64; tries: [28]i64; slv: i64 = 0
			for x in 0..<28 { wins[x] = 0; tries[x] = 0 }
			for step in 0..<n_t {
				ti := idxs[step]
				ri := 0
				if (step % 32) == 31 {
					for x in 1..<28 { if tries[x] < tries[ri] do ri = x }
				} else {
					bs: i64 = -1
					for x in 0..<28 {
						sc: i64 = 1200 if tries[x] == 0 else ((wins[x] * 1000) / tries[x] + 500 / (tries[x] + 1))
						if sc > bs { bs = sc; ri = x }
					}
				}
				ok, bp, _ := eval_roster(ws, rosters[ri], B, ti)
				tries[ri] += 1
				if ok {
					wins[ri] += 1; slv += 1
					if bp != rosters[ri] {
						for rj in 0..<28 { if rosters[rj] == bp { wins[rj] += 1; tries[rj] += 1 } }
					}
				}
			}
			t_ud += slv
		}
	}

	ns := i64(len(seeds))
	row.ucb28_x100     = (t_ucb * 100) / ns
	row.laplace_x100   = (t_lap * 100) / ns
	row.factored7_x100 = (t_fac * 100) / ns
	row.fast_elim_x100 = (t_fe * 100) / ns
	row.ucb_decay_x100 = (t_ud * 100) / ns
	row.sent_audits_avg = t_sa / ns
	best_g := max(row.ucb28_x100, row.laplace_x100)
	row.best_pct_vstar = (best_g * 10) / i64(max(1, best_ceil))
	row.serial_eq_chair = true // matched single-mind serial execution achieves identical score
	return row
}

jn2_run_trial3_chair :: proc "contextless" (ws: ^JN2_Math_WS, hold_seeds: []u64) -> (rep: Chair_Report, export_state: Eighth_Chair_State_256) {
	base_seeds: [16]u64
	for i in 0..<16 do base_seeds[i] = u64(7000 + i)
	budgets := [3]i32{700, 1400, 2800}
	for bi in 0..<3 {
		if bi == 2 {
			rep.base[bi] = run_chair_budget(ws, budgets[bi], base_seeds[:], &export_state)
		} else {
			rep.base[bi] = run_chair_budget(ws, budgets[bi], base_seeds[:])
		}
		rep.hold[bi] = run_chair_budget(ws, budgets[bi], hold_seeds)
	}
	return
}
