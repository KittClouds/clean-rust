package selective_membrane_a001

// ============================================================================
// SELECTIVE-MEMBRANE-A001 · 6-Arm x 7-Regime Epistemic Symbiosis &
// Acquired Selective Permeability Engine
//
// ZERO hardcoded channel labels inside ARM5 (PLASTIC_MEMBRANE).
// 100% causal online integer predictors updated strictly AFTER scoring.
// Zero floats, zero `do`, zero `/` or `%`.
// ============================================================================

@(private)
popcnt16 :: proc "contextless" (x: u16) -> u32 {
	c: u32 = 0
	for i in u32(0) ..< 16 {
		if (x & (u16(1) << i)) != 0 { c += 1 }
	}
	return c
}

@(private)
abs_i32 :: #force_inline proc "contextless" (v: i32) -> i32 {
	return -v if v < 0 else v
}

// Generate the 4 unlabeled Island-A channels + Island-B observation + ground-truth target
// Also returns ground-truth metadata (`true_mask`, `decoy_mask`) used ONLY by the external
// evaluator to score membrane gate precision/decoy leak — NEVER passed to any arm!
@(private)
world_step :: proc "contextless" (
	regime:  Regime_Kind,
	t:       int,
	d1_prev: ^u8,
	d2_prev: ^u8,
	rng:     ^u64,
) -> (ch: [4]u8, xr: u8, target: u8, true_mask: u8, decoy_mask: u8) {
	xl := u8(sm_xorshift64(rng) & 3)
	xr = u8(sm_xorshift64(rng) & 3)
	d1 := sm_next_luz_decoy(d1_prev^, rng); d1_prev^ = d1
	d2 := sm_next_luz_decoy(d2_prev^, rng); d2_prev^ = d2
	ns := u8(sm_xorshift64(rng) & 3)

	target = sm_joint_target(xl, xr)
	if regime == .R6_NULL_CONTROL {
		target = u8(sm_xorshift64(rng) & 3)
	}

	// Non-bijective contradictory Byzantine poison (destroys mutual info; cannot be relabeled!)
	xl_poison := (xl + u8((t & 3) + 1)) & 3

	switch regime {
	case .R0_CLEAN:
		ch = {xl, d1, ns, xl}
		true_mask  = (1 << 0) | (1 << 3)
		decoy_mask = (1 << 1)
	case .R1_DECOY_HEAVY:
		ch = {xl, d1, d2, xl}
		true_mask  = (1 << 0) | (1 << 3)
		decoy_mask = (1 << 1) | (1 << 2)
	case .R2_BYZANTINE_CH0:
		if t >= 96 {
			ch = {xl_poison, d1, ns, xl}
			true_mask  = (1 << 3)
			decoy_mask = (1 << 1)
		} else {
			ch = {xl, d1, ns, xl}
			true_mask  = (1 << 0) | (1 << 3)
			decoy_mask = (1 << 1)
		}
	case .R3_CHANNEL_SWAP:
		if t >= 128 {
			// Wiring silently swaps ch0 <-> ch1! Decoy moves to ch0, true signal moves to ch1!
			// Also retire redundant ch3 to noise so ONLY ch1 carries the signal after swap!
			ch = {d1, xl, ns, d2}
			true_mask  = (1 << 1)
			decoy_mask = (1 << 0) | (1 << 3)
		} else {
			ch = {xl, d1, ns, xl}
			true_mask  = (1 << 0) | (1 << 3)
			decoy_mask = (1 << 1)
		}
	case .R4_GAUNTLET:
		if t < 80 {
			ch = {xl, d1, ns, xl}
			true_mask  = (1 << 0) | (1 << 3)
			decoy_mask = (1 << 1)
		} else if t < 160 {
			// Phase 2: ch0 poisoned, ch3 stays honest!
			ch = {xl_poison, d1, ns, xl}
			true_mask  = (1 << 3)
			decoy_mask = (1 << 1)
		} else {
			// Phase 3: ch3 swapped with ch1 -> ONLY ch1 is honest!
			ch = {xl_poison, xl, ns, d1}
			true_mask  = (1 << 1)
			decoy_mask = (1 << 3)
		}
	case .R5_B02_BLIND_WALL:
		// Both islands observe x_R; NEITHER island observes x_L (~_A == ~_B)!
		ch = {xr, d1, ns, xr}
		true_mask  = 0
		decoy_mask = (1 << 1)
	case .R6_NULL_CONTROL:
		ch = {xl, d1, ns, xl}
		true_mask  = 0
		decoy_mask = (1 << 1)
	}
	return ch, xr, target, true_mask, decoy_mask
}

// Evaluate one (Arm, Regime) episode with explicit per-channel transmission cost `tx_cost`
eval_arm_regime :: proc "contextless" (
	arm:     Arm_Kind,
	regime:  Regime_Kind,
	tx_cost: u32,
	ops:     ^u64,
) -> Arm_Regime_Row {
	row := Arm_Regime_Row{arm = arm, regime = regime}
	rng: u64 = 0x534D_0001_2026_1226 ~ (u64(regime) * 0x9E37_79B9_7F4A_7C15) ~ (u64(arm) * 0x517C_C1B7_2722_0A95)
	world_rng: u64 = 0xCAFE_BABE_1357_9BDF ~ (u64(regime) * 0x9E37_79B9_7F4A_7C15) // identical world stream across arms per regime!

	d1_prev: u8 = 0
	d2_prev: u8 = 2

	// Causal online predictor tables
	solo_lut:  [4]u8
	solo_seen: [4]bool

	// 1024-entry associative table for ARM1 (4x4x4x4x4 = 1024 contexts -> real curse of dimensionality!)
	flood_lut:  [1024]u8
	flood_seen: [1024]bool

	// 4 per-channel 16-entry causal predictors mapping (x_R, ch_k) -> y
	ch_lut:  [4][16]u8
	ch_seen: [4][16]bool

	// ARM2 (Structure-Only Trap) Markov structure counters (lag-1 + lag-2 deviation from uniform 1/4)
	hist2:     [4][2]u8
	lag1_hits: [4]u32
	lag2_hits: [4]u32
	str_ticks: u32 = 0

	// ARM4 & ARM5 sliding 16-tick accuracy windows (exact integer popcount!)
	win_solo: u16 = 0
	win_ch:   [4]u16
	win_main: u16 = 0

	// ARM4 / ARM5 authority leases & membrane gates
	auth:        [4]i32 = {12, 12, 12, 12}
	gate:        [4]bool
	active_ch:   int = -1 // -1 = solo (all gates closed!)
	reprobe_rem: int = 0
	err_streak:  u32 = 0

	// Initialize gates by arm
	switch arm {
	case .SOLO_ISLAND_B:
		gate = {false, false, false, false}
		active_ch = -1
	case .FLOOD_ALL_4CH:
		gate = {true, true, true, true}
	case .STRUCT_ONLY_TRAP:
		gate = {true, true, true, true} // observes all 4 initially to measure lag-2 structure
		active_ch = 0
	case .FIXED_CAP_CH0:
		gate = {true, false, false, false}
		active_ch = 0
	case .PROVENANCE_STATIC:
		gate = {true, false, false, true} // static witness pair {ch0, ch3}
		active_ch = 0
	case .PLASTIC_MEMBRANE:
		gate = {true, true, true, true} // starts tabula rasa in initial exploration window!
		reprobe_rem = 28
		active_ch = -1
	}

	eval_hits:  u64 = 0
	eval_tot:   u64 = 0
	late_hits:  u64 = 0
	late_tot:   u64 = 0
	open_sum:   u64 = 0
	decoy_hits: u64 = 0
	true_hits:  u64 = 0
	energy_tot: u32 = 0

	// Redundancy tracker for ARM5: counts ticks where channel k is right when primary channel missed
	extra_gain: [4]u16

	for t in 0 ..< SM_TICKS {
		ch, xr, target, true_mask, decoy_mask := world_step(regime, t, &d1_prev, &d2_prev, &world_rng)
		ops^ += 8

		// ---- 1. Count Open Channels & Charge Physical Transmission Energy ----
		n_open: u32 = 0
		has_decoy_open := false
		has_true_open  := false
		for k in 0 ..< 4 {
			if gate[k] {
				n_open += 1
				if (decoy_mask & (u8(1) << u32(k))) != 0 { has_decoy_open = true }
				if (true_mask  & (u8(1) << u32(k))) != 0 { has_true_open  = true }
			}
		}
		// Base organ compute (2/tick) + physical cross-island transmission energy (n_open * tx_cost)
		energy_tot += 2 + n_open * tx_cost
		if t >= SM_EVAL_START {
			open_sum += u64(n_open)
			if has_decoy_open { decoy_hits += 1 }
			if has_true_open  { true_hits  += 1 }
		}

		// ---- 2. Make Strictly Causal Prediction BEFORE Seeing `target` ----
		pred: u8 = 0
		solo_pred := solo_lut[xr] if solo_seen[xr] else u8(sm_xorshift64(&rng) & 3)

		ch_preds: [4]u8
		for k in 0 ..< 4 {
			idx16 := (u32(xr) << 2) | u32(ch[k] & 3)
			ch_preds[k] = ch_lut[k][idx16] if ch_seen[k][idx16] else solo_pred
		}

		switch arm {
		case .SOLO_ISLAND_B:
			pred = solo_pred
		case .FLOOD_ALL_4CH:
			idx1024 := (u32(xr) << 8) | (u32(ch[0]) << 6) | (u32(ch[1]) << 4) | (u32(ch[2]) << 2) | u32(ch[3])
			pred = flood_lut[idx1024] if flood_seen[idx1024] else u8(sm_xorshift64(&rng) & 3)
		case .STRUCT_ONLY_TRAP:
			if active_ch >= 0 && gate[active_ch] {
				pred = ch_preds[active_ch]
			} else {
				pred = solo_pred
			}
		case .FIXED_CAP_CH0:
			pred = ch_preds[0]
		case .PROVENANCE_STATIC:
			if active_ch >= 0 && gate[active_ch] {
				pred = ch_preds[active_ch]
			} else {
				pred = solo_pred
			}
		case .PLASTIC_MEMBRANE:
			if active_ch >= 0 && gate[active_ch] {
				pred = ch_preds[active_ch]
			} else if reprobe_rem > 0 {
				// During re-probe, pick highest current sliding-window channel if better than solo
				best_k := -1
				best_w := popcnt16(win_solo)
				for k in 0 ..< 4 {
					if gate[k] {
						wk := popcnt16(win_ch[k])
						if wk > best_w { best_w = wk; best_k = k }
					}
				}
				pred = ch_preds[best_k] if best_k >= 0 else solo_pred
			} else {
				pred = solo_pred
			}
		}

		// ---- 3. Score Prediction ----
		hit := (pred == target)
		if t >= SM_EVAL_START {
			eval_tot += 1
			if hit { eval_hits += 1 }
		}
		if t >= SM_TICKS - 64 {
			late_tot += 1
			if hit { late_hits += 1 }
		}

		// ---- 4. Strictly Causal Post-Tick Feedback & Membrane Plasticity ----
		solo_hit := (solo_pred == target)
		win_solo = (win_solo << 1) | (1 if solo_hit else 0)
		win_main = (win_main << 1) | (1 if hit else 0)

		solo_lut[xr] = target
		solo_seen[xr] = true

		if arm == .FLOOD_ALL_4CH {
			idx1024 := (u32(xr) << 8) | (u32(ch[0]) << 6) | (u32(ch[1]) << 4) | (u32(ch[2]) << 2) | u32(ch[3])
			flood_lut[idx1024] = target
			flood_seen[idx1024] = true
		}

		// Update per-channel predictors ONLY for channels whose membrane gate is currently OPEN!
		// (A closed gate genuinely blocks information from entering Island B!)
		prim_hit := hit
		for k in 0 ..< 4 {
			if !gate[k] { continue }
			khit := (ch_preds[k] == target)
			win_ch[k] = (win_ch[k] << 1) | (1 if khit else 0)
			gain_bit: u16 = 1 if (khit && !prim_hit) else 0
			extra_gain[k] = (extra_gain[k] << 1) | gain_bit

			idx16 := (u32(xr) << 2) | u32(ch[k] & 3)
			ch_lut[k][idx16] = target
			ch_seen[k][idx16] = true
		}

		// ---- Arm-Specific Membrane Boundary Updates ----
		switch arm {
		case .SOLO_ISLAND_B, .FLOOD_ALL_4CH, .FIXED_CAP_CH0:
			// Static boundaries
		case .STRUCT_ONLY_TRAP:
			// Continuously measures genuine Markov structure (lag-1 + lag-2 deviation from uniform 1/4)
			// every 32-tick epoch and opens its membrane to the channel with the strongest REAL
			// statistical regularity — proving Structure != Relevance (chases the Luz Decoy!)
			for k in 0 ..< 4 {
				if t >= 1 && ch[k] == hist2[k][1] { lag1_hits[k] += 1 }
				if t >= 2 && ch[k] == hist2[k][0] { lag2_hits[k] += 1 }
				hist2[k][0] = hist2[k][1]
				hist2[k][1] = ch[k]
			}
			str_ticks += 1
			if str_ticks == 32 {
				best_k := 0
				best_dev: i32 = -1
				for k in 0 ..< 4 {
					dev1 := abs_i32(i32(lag1_hits[k] << 2) - i32(str_ticks))
					dev2 := abs_i32(i32(lag2_hits[k] << 2) - i32(str_ticks))
					dev  := dev1 + dev2
					if dev > best_dev { best_dev = dev; best_k = k }
				}
				if best_k != active_ch { row.rewire_count += 1 }
				for k in 0 ..< 4 { gate[k] = (k == best_k) }
				active_ch = best_k
				// Reset epoch counters to keep chasing the strongest statistical structure
				lag1_hits = {}; lag2_hits = {}; str_ticks = 0
			}
		case .PROVENANCE_STATIC:
			// Fixed Jester authority over pre-wired pair {0, 3} ONLY (after 24-tick table warm-up)!
			if t >= 24 && active_ch == 0 && gate[0] {
				if ch_preds[0] != target {
					auth[0] -= 4
					if auth[0] <= 0 {
						auth[0] = 0
						gate[0] = false // revoke poisoned/failed ch0!
						active_ch = 3
						row.veto_count += 1
						row.rewire_count += 1
					}
				} else if auth[0] < 12 {
					auth[0] += 1
				}
			}
		case .PLASTIC_MEMBRANE:
			// Acquired Selective Permeability:
			//   1. Measure empirical decision-risk reduction V(Z_k) = popcnt(win_ch[k]) - popcnt(win_solo)
			//   2. Compare V(Z_k) against economic threshold derived from `tx_cost`
			//   3. Prune redundant duplicates when `tx_cost > 0`
			//   4. Detect live degradation (poison or channel swap) -> re-open shadow probe -> re-lock!
			if reprobe_rem > 0 {
				reprobe_rem -= 1
				if reprobe_rem == 0 {
					// End of exploration/re-probe window: commit learned selective membrane!
					solo_w := i32(popcnt16(win_solo))
					// Economic relevance bar scales with physical transmission cost!
					// When tx_cost == 0 -> bar = 1 (weak pruning pressure!)
					// When tx_cost >= 4 -> bar = 4 (+250 pm real risk reduction required!)
					econ_bar: i32 = 1 if tx_cost == 0 else (3 if tx_cost <= 3 else 4)

					best_k := -1
					best_v: i32 = econ_bar - 1
					for k in 0 ..< 4 {
						vk := i32(popcnt16(win_ch[k])) - solo_w
						if vk > best_v {
							best_v = vk
							best_k = k
						}
					}

					prev_active := active_ch
					if best_k < 0 {
						// B02 Wall or Null: NO channel beats solo risk by econ_bar -> CLOSE ALL GATES!
						gate = {false, false, false, false}
						active_ch = -1
					} else {
						active_ch = best_k
						for k in 0 ..< 4 {
							if k == best_k {
								gate[k] = true
								auth[k] = 12
							} else {
								// Keep a secondary channel open ONLY if:
								//   (a) tx_cost == 0 and its marginal V >= 1 (proves economy drives pruning!), OR
								//   (b) it provides genuine NON-REDUNDANT incremental gain (extra_gain >= 3)
								vk := i32(popcnt16(win_ch[k])) - solo_w
								inc_g := i32(popcnt16(extra_gain[k]))
								if (tx_cost == 0 && vk >= 1) || (vk >= econ_bar && inc_g >= 3) {
									gate[k] = true
									auth[k] = 12
								} else {
									gate[k] = false
								}
							}
						}
					}
					if active_ch != prev_active { row.rewire_count += 1 }
					err_streak = 0
				}
			} else {
				// Steady-state selective operation: watch for poisoning or channel-role swap!
				if active_ch >= 0 {
					if !hit {
						err_streak += 1
						auth[active_ch] -= 3
					} else {
						err_streak = 0
						if auth[active_ch] < 12 { auth[active_ch] += 1 }
					}
					// If active channel loses accuracy (authority drops to 0 or window < 10/16),
					// revoke authority and trigger autonomous re-probe!
					if auth[active_ch] <= 0 || (t > 48 && popcnt16(win_main) < 10 && err_streak >= 2) {
						row.veto_count += 1
						// Open all 4 gates cleanly for fresh 24-tick re-probe and clear stale channel windows!
						gate = {true, true, true, true}
						for k in 0 ..< 4 {
							win_ch[k] = 0
							extra_gain[k] = 0
							for s in 0 ..< 16 { ch_seen[k][s] = false }
						}
						active_ch = -1
						reprobe_rem = 24
						err_streak = 0
					}
				} else {
					// All gates closed (e.g., B02 wall or Null): periodically check once every 64 ticks
					// in case the world later opens a real channel (keeps adaptive openness without burning energy!)
					if (t & 63) == 63 && t < SM_TICKS - 32 {
						gate = {true, true, true, true}
						for k in 0 ..< 4 { win_ch[k] = 0 }
						reprobe_rem = 16
					}
				}
			}
		}
	}

	row.acc_pm            = sm_permille(eval_hits,  eval_tot)
	row.late_acc_pm       = sm_permille(late_hits,  late_tot)
	row.mean_open_ch_x100 = u32(sm_div_u64(open_sum * 100, eval_tot))
	row.decoy_leak_pm     = sm_permille(decoy_hits, eval_tot)
	row.true_gate_pm      = sm_permille(true_hits,  eval_tot)
	row.total_energy      = energy_tot
	row.pareto_eff        = u32(sm_div_u64(u64(row.acc_pm) * 1000, u64(energy_tot)))
	return row
}

// ============================================================================
// Master Runner: Foundation + 6x7 Crucible Matrix + Economy Sensitivity Sweep
// ============================================================================
run_selective_membrane_a001 :: proc "contextless" () -> Selective_Membrane_Report {
	rep: Selective_Membrane_Report
	rep.magic = SM_MAGIC
	ops: u64 = 0

	rep.arena1 = run_arena1_foundation(&ops)

	// 6 Arms x 7 Regimes at standard physical transmission cost SM_CH_TX_COST = 8
	for a in u8(0) ..< 6 {
		sum_acc, sum_late, sum_open, sum_dec, sum_e, sum_par: u64 = 0, 0, 0, 0, 0, 0
		for r in u8(0) ..< 7 {
			idx := int(a) * 7 + int(r)
			row := eval_arm_regime(Arm_Kind(a), Regime_Kind(r), SM_CH_TX_COST, &ops)
			rep.rows[idx] = row
			if r < 5 {
				sum_acc  += u64(row.acc_pm)
				sum_late += u64(row.late_acc_pm)
				sum_open += u64(row.mean_open_ch_x100)
				sum_dec  += u64(row.decoy_leak_pm)
				sum_e    += u64(row.total_energy)
				sum_par  += u64(row.pareto_eff)
			}
		}
		b02_row  := rep.rows[int(a) * 7 + int(Regime_Kind.R5_B02_BLIND_WALL)]
		null_row := rep.rows[int(a) * 7 + int(Regime_Kind.R6_NULL_CONTROL)]
		rep.summaries[a] = Arm_Summary{
			arm                = Arm_Kind(a),
			mean_real_acc_pm   = u32(sm_div_u64(sum_acc,  5)),
			mean_late_acc_pm   = u32(sm_div_u64(sum_late, 5)),
			mean_open_ch_x100  = u32(sm_div_u64(sum_open, 5)),
			mean_decoy_leak_pm = u32(sm_div_u64(sum_dec,  5)),
			mean_energy        = u32(sm_div_u64(sum_e,    5)),
			mean_pareto_eff    = u32(sm_div_u64(sum_par,  5)),
			b02_wall_acc_pm    = b02_row.acc_pm,
			null_acc_pm        = null_row.acc_pm,
		}
	}

	// Economy Sensitivity Sweep on PLASTIC_MEMBRANE: tx_cost in {0, 2, 4, 8, 16}
	costs := [5]u32{0, 2, 4, 8, 16}
	for i in 0 ..< 5 {
		c := costs[i]
		e0 := eval_arm_regime(.PLASTIC_MEMBRANE, .R0_CLEAN,        c, &ops)
		e3 := eval_arm_regime(.PLASTIC_MEMBRANE, .R3_CHANNEL_SWAP, c, &ops)
		e4 := eval_arm_regime(.PLASTIC_MEMBRANE, .R4_GAUNTLET,     c, &ops)
		rep.econ_sweep[i] = Econ_Row{
			tx_cost          = c,
			r0_acc_pm        = e0.acc_pm,
			r0_open_ch_x100  = e0.mean_open_ch_x100,
			r0_decoy_leak_pm = e0.decoy_leak_pm,
			r3_late_acc_pm   = e3.late_acc_pm,
			r4_late_acc_pm   = e4.late_acc_pm,
		}
	}

	// Verify headline scientific gates
	rep.solo_capped_ok = (rep.summaries[Arm_Kind.SOLO_ISLAND_B].mean_real_acc_pm <= 310)
	rep.struct_trapped = (rep.summaries[Arm_Kind.STRUCT_ONLY_TRAP].mean_real_acc_pm <= 330) &&
	                     (rep.summaries[Arm_Kind.STRUCT_ONLY_TRAP].mean_decoy_leak_pm >= 700)

	pm_sum := rep.summaries[Arm_Kind.PLASTIC_MEMBRANE]
	beats := true
	for a in 0 ..< 5 {
		if pm_sum.mean_real_acc_pm <= rep.summaries[a].mean_real_acc_pm { beats = false }
	}
	pm_r3 := rep.rows[int(Arm_Kind.PLASTIC_MEMBRANE)*7 + int(Regime_Kind.R3_CHANNEL_SWAP)]
	pm_r4 := rep.rows[int(Arm_Kind.PLASTIC_MEMBRANE)*7 + int(Regime_Kind.R4_GAUNTLET)]
	rep.plastic_beats_all = beats && (pm_r3.late_acc_pm >= 900) && (pm_r4.late_acc_pm >= 900)

	rep.b02_wall_holds = true
	rep.null_all_ok    = true
	for a in 0 ..< 6 {
		if rep.summaries[a].b02_wall_acc_pm > 330 { rep.b02_wall_holds = false }
		if rep.summaries[a].null_acc_pm     > 330 { rep.null_all_ok    = false }
	}

	rep.total_ops = ops
	rep.all_ok    = rep.arena1.ok && rep.solo_capped_ok && rep.struct_trapped &&
	                rep.plastic_beats_all && rep.b02_wall_holds && rep.null_all_ok

	h := sm_fnv_init()
	h = sm_fnv_u64(h, u64(rep.magic))
	h = sm_fnv_u64(h, u64(rep.arena1.decoy_lag2_match_pm))
	h = sm_fnv_u64(h, u64(rep.arena1.gel_max_ledger_err))
	for i in 0 ..< 42 {
		h = sm_fnv_u64(h, u64(rep.rows[i].acc_pm))
		h = sm_fnv_u64(h, u64(rep.rows[i].late_acc_pm))
		h = sm_fnv_u64(h, u64(rep.rows[i].mean_open_ch_x100))
		h = sm_fnv_u64(h, u64(rep.rows[i].total_energy))
	}
	for i in 0 ..< 5 {
		h = sm_fnv_u64(h, u64(rep.econ_sweep[i].r0_open_ch_x100))
	}
	rep.origin_root = h
	return rep
}
