package jesternomics_a002

// ── Trial 1 · Unknown-Identity Shock Echo & Shared-Premise Hitting-Set Rank (r*) ──
// Zero floats. 7 regimes x 32 streams x 480 steps, channels randomly permuted per seed!
// Reports BOTH `model_cost` AND `full_cpu_cost` (billing timestamp, osc, and dep-intersection ops).

Shock_Mode :: enum u8 {
	Burst_Orig       = 0,
	Shock_Oracle_ID  = 1,
	Shock_Blind_ID   = 2,
	Oracle_Hitset_V2 = 3,
	Blind_Hitset_V2  = 4,
	// Arena B Hillclimb variants (HC-ShockEcho-Adaptive)
	Blind_Hitset_H16 = 5, // adaptive horizon 8 -> 16 ticks on repeat shock
	Blind_Hitset_O3  = 6, // higher osc threshold (>= 3) to test noise-learning tax
	Blind_Hitset_Ema = 7, // decay osc_score by 1 on sustained clean agreement streak
}

SHOCK_REGIME_NAMES := [7]string{"law", "price", "gauge", "bias", "stationary", "shared_01", "joint"}
SHOCK_MODE_NAMES   := [8]string{"burst_orig", "shock_oracle_id", "shock_blind_id", "oracle_hitset_v2", "blind_hitset_v2", "blind_hitset_h16", "blind_hitset_o3", "blind_hitset_ema"}

Shock_Score :: struct {
	model_cost:    u64,
	bookkeep_ops:  u64,
	full_cpu_cost: u64,
	wrong:         u64,
	probes:        u64,
	clears:        u64,
}

Shock_Report :: struct {
	base: [7][5]Shock_Score, // baseline 117000..117031, 7 regimes x 5 baseline modes
	hold: [7][8]Shock_Score, // untouched holdout, 7 regimes x 8 modes (incl Arena B!)
	shared_amputation_eliminated: bool,
	blind_joint_gain_pct_x10:     i64,
	blind_law_tax_pct_x10:        i64,
	blind_stat_tax_pct_x10:       i64,
}

@(private)
gen_ch7_event :: proc "contextless" (rng: ^u64, w: [4]int) -> (j: int, row: [4]int) {
	j = jn2_rng_range(rng, 8)
	x := j & 1; y := (j >> 1) & 1; z := (j >> 2) & 1
	row[0] = x ~ (y & (z ~ w[0]))
	row[1] = 1 if (2 + x + 2 * y) > (3 + z - 2 * w[1]) else 0
	row[2] = (x ~ z) if w[2] != 0 else y
	thr := 7 if (w[3] ~ z) != 0 else 1
	row[3] = 1 if jn2_rng_range(rng, 8) < thr else 0
	return
}

jn2_shock_episode :: proc "contextless" (seed: u64, perm_seed: u64, kind: int, mode: Shock_Mode, probe_cost: u64 = 3) -> (sc: Shock_Score) {
	// perm maps logical channel -> anonymous slot 0..3
	prng := jn2_mix64(perm_seed)
	perm := [4]int{0, 1, 2, 3}
	for i := 3; i > 0; i -= 1 {
		j := jn2_rng_range(&prng, i + 1)
		perm[i], perm[j] = perm[j], perm[i]
	}
	logical_deps := [4]u16{0b10001, 0b10010, 0b00100, 0b01000} // bit 4 shared between logical 0 & 1!
	slot_deps: [4]u16
	for li in 0..<4 do slot_deps[perm[li]] = logical_deps[li]

	rng := jn2_mix64(seed)
	w: [4]int
	for i in 0..<4 do w[i] = jn2_rng_range(&rng, 2)

	tab: [4][8]int
	last_flip_val: [4][8]int
	for s in 0..<4 { for jj in 0..<8 do last_flip_val[s][jj] = -1 }
	osc_score: [4]int
	clean_streak: [4]int
	last_cleared_tick := [4]int{-999, -999, -999, -999}
	coupled_streak := 0
	last_det_slot := -1
	last_det_tick := -999
	last_det_dep: u16 = 0
	horizon := 8

	for tick in 0..<480 {
		if tick > 0 && (tick % 96) == 0 {
			switch kind {
			case 0, 1, 2, 3: w[kind] ~= 1
			case 4: // stationary
			case 5: w[0] ~= 1; w[1] ~= 1 // shared_01!
			case 6: for i in 0..<4 do w[i] = 1 - w[i] // joint!
			}
		}
		j, log_row := gen_ch7_event(&rng, w)
		row: [4]int
		for li in 0..<4 do row[perm[li]] = log_row[li]

		preds: [4]int
		for s in 0..<4 {
			sc.model_cost += 1
			if tab[s][j] == 0 {
				sc.probes += 1; sc.model_cost += probe_cost
				preds[s] = row[s]
				tab[s][j] = 1 if row[s] != 0 else -1
			} else {
				preds[s] = 1 if tab[s][j] > 0 else 0
			}
		}
		all_ok := true
		for s in 0..<4 { if preds[s] != row[s] do all_ok = false }
		sc.model_cost += 1

		if all_ok {
			coupled_streak = 0
			for s in 0..<4 {
				nv := tab[s][j] + (1 if preds[s] != 0 else -1)
				if nv > 6 do nv = 6; if nv < -6 do nv = -6
				tab[s][j] = nv
				if mode == .Blind_Hitset_Ema {
					clean_streak[s] += 1
					if clean_streak[s] >= 24 && osc_score[s] > 0 {
						osc_score[s] -= 1
						clean_streak[s] = 0
						sc.bookkeep_ops += 1
					}
				}
			}
		} else {
			sc.wrong += 1
			sc.model_cost += 12
			coupled_streak += 1
			if coupled_streak >= 2 {
				// Probe in ascending |tab[s][j]| order
				order := [4]int{0, 1, 2, 3}
				for a := 1; a < 4; a += 1 {
					c := order[a]; cv := abs(tab[c][j]); b := a - 1
					for b >= 0 && abs(tab[order[b]][j]) > cv { order[b + 1] = order[b]; b -= 1 }
					order[b + 1] = c
				}
				bad_s := -1
				for s in order {
					sc.probes += 1; sc.model_cost += probe_cost
					if preds[s] != row[s] {
						if mode != .Burst_Orig && mode != .Shock_Oracle_ID && mode != .Oracle_Hitset_V2 {
							sc.bookkeep_ops += 2 // osc update
						}
						if last_flip_val[s][j] != -1 && last_flip_val[s][j] == row[s] {
							osc_score[s] += 1
						}
						last_flip_val[s][j] = preds[s]
						clean_streak[s] = 0
						bad_s = s
						break
					}
				}
				if bad_s != -1 {
					is_noisy := false
					switch mode {
					case .Burst_Orig, .Shock_Oracle_ID, .Oracle_Hitset_V2:
						is_noisy = (bad_s == perm[3])
					case .Shock_Blind_ID, .Blind_Hitset_V2, .Blind_Hitset_H16, .Blind_Hitset_Ema:
						sc.bookkeep_ops += 4 // max_osc scan
						mx := 0
						for s in 0..<4 { if osc_score[s] > mx do mx = osc_score[s] }
						is_noisy = (osc_score[bad_s] >= 2 && osc_score[bad_s] == mx)
					case .Blind_Hitset_O3:
						sc.bookkeep_ops += 4
						mx := 0
						for s in 0..<4 { if osc_score[s] > mx do mx = osc_score[s] }
						is_noisy = (osc_score[bad_s] >= 3 && osc_score[bad_s] == mx)
					}

					if !is_noisy {
						switch mode {
						case .Burst_Orig:
							for jj in 0..<8 do tab[bad_s][jj] = 0
							sc.clears += 1; sc.model_cost += 8
							tab[bad_s][j] = 1 if row[bad_s] != 0 else -1
						case .Shock_Oracle_ID, .Shock_Blind_ID:
							sc.bookkeep_ops += 2 // timestamp compare
							if last_det_slot != -1 && last_det_slot != bad_s && (tick - last_det_tick) <= 8 {
								for s in 0..<4 {
									for jj in 0..<8 do tab[s][jj] = 0
									sc.clears += 1; sc.model_cost += 8
								}
								tab[bad_s][j] = 1 if row[bad_s] != 0 else -1
								last_det_slot = -1
							} else {
								for jj in 0..<8 do tab[bad_s][jj] = 0
								sc.clears += 1; sc.model_cost += 8
								tab[bad_s][j] = 1 if row[bad_s] != 0 else -1
								last_det_slot = bad_s; last_det_tick = tick
							}
						case .Oracle_Hitset_V2, .Blind_Hitset_V2, .Blind_Hitset_H16, .Blind_Hitset_O3, .Blind_Hitset_Ema:
							sc.bookkeep_ops += 3 // timestamp + dep intersection
							h_now := horizon if mode == .Blind_Hitset_H16 else 8
							if last_det_slot != -1 && last_det_slot != bad_s && (tick - last_det_tick) <= h_now {
								common := last_det_dep & slot_deps[bad_s]
								if common != 0 {
									// r* == 1 shared-premise collapse: clear only un-cleared sharing common!
									for s in 0..<4 {
										sc.bookkeep_ops += 1
										if (slot_deps[s] & common) != 0 && (tick - last_cleared_tick[s]) > 8 {
											for jj in 0..<8 do tab[s][jj] = 0
											sc.clears += 1; sc.model_cost += 8
											last_cleared_tick[s] = tick
										}
									}
									tab[bad_s][j] = 1 if row[bad_s] != 0 else -1
									last_det_dep = common; last_det_slot = bad_s; last_det_tick = tick
								} else {
									// r* >= 2 disjoint failure: true catastrophe!
									if mode == .Blind_Hitset_H16 do horizon = 16
									for s in 0..<4 {
										sc.bookkeep_ops += 1
										if (tick - last_cleared_tick[s]) > 8 {
											for jj in 0..<8 do tab[s][jj] = 0
											sc.clears += 1; sc.model_cost += 8
											last_cleared_tick[s] = tick
										}
									}
									tab[bad_s][j] = 1 if row[bad_s] != 0 else -1
									last_det_slot = -1; last_det_dep = 0
								}
							} else {
								if mode == .Blind_Hitset_H16 do horizon = 8
								for jj in 0..<8 do tab[bad_s][jj] = 0
								sc.clears += 1; sc.model_cost += 8
								last_cleared_tick[bad_s] = tick
								tab[bad_s][j] = 1 if row[bad_s] != 0 else -1
								last_det_slot = bad_s; last_det_tick = tick; last_det_dep = slot_deps[bad_s]
							}
						}
					} else {
						tab[bad_s][j] = 1 if row[bad_s] != 0 else -1
					}
				}
				coupled_streak = 0
			}
		}
	}
	sc.full_cpu_cost = sc.model_cost + sc.bookkeep_ops
	return sc
}

jn2_run_trial1_shock :: proc "contextless" (hold_seeds: []u64) -> (rep: Shock_Report) {
	// Baseline bank: 117000..117031
	for k in 0..<7 {
		for m in 0..<5 {
			tot: Shock_Score
			for s in 0..<32 {
				e := jn2_shock_episode(u64(117000 + s), u64(200000 + s), k, Shock_Mode(m))
				tot.model_cost += e.model_cost; tot.bookkeep_ops += e.bookkeep_ops; tot.full_cpu_cost += e.full_cpu_cost
				tot.wrong += e.wrong; tot.probes += e.probes; tot.clears += e.clears
			}
			rep.base[k][m] = tot
		}
	}
	// Holdout bank: 32 disjoint locked seeds + all 8 modes (incl Arena B!)
	for k in 0..<7 {
		for m in 0..<8 {
			tot: Shock_Score
			for si in 0..<len(hold_seeds) {
				e := jn2_shock_episode(hold_seeds[si], hold_seeds[si] ~ 0x55AA_3311, k, Shock_Mode(m))
				tot.model_cost += e.model_cost; tot.bookkeep_ops += e.bookkeep_ops; tot.full_cpu_cost += e.full_cpu_cost
				tot.wrong += e.wrong; tot.probes += e.probes; tot.clears += e.clears
			}
			rep.hold[k][m] = tot
		}
	}
	rep.shared_amputation_eliminated = (rep.base[5][3].model_cost == rep.base[5][0].model_cost)
	b_j := i64(rep.base[6][0].model_cost); bh_j := i64(rep.base[6][4].model_cost)
	rep.blind_joint_gain_pct_x10 = ((b_j - bh_j) * 1000) / b_j
	o_l := i64(rep.base[0][1].model_cost); bh_l := i64(rep.base[0][4].model_cost)
	rep.blind_law_tax_pct_x10 = ((bh_l - o_l) * 1000) / o_l
	o_s := i64(rep.base[4][1].model_cost); bh_s := i64(rep.base[4][4].model_cost)
	rep.blind_stat_tax_pct_x10 = ((bh_s - o_s) * 1000) / o_s
	return rep
}
