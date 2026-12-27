package morphogenesis_relevance_a001

// ============================================================================
// MORPHOGENESIS-RELEVANCE-A001 · Full 6-Step Morphogenesis Engine
//   Arena 2 · 3 Competitors x 7 Regimes (ALL running live 16x16 conserved gel!)
//   Arena 3 · Honest Separation: Supervised Feedback Authority (>50% traitors)
//             vs. Unsupervised Cross-Witness Consensus (50% impossibility wall!)
//
// Zero feature-flag transport shortcuts, zero regime peeking, zero floats/div/mod/do.
// ============================================================================

@(private)
mr_target_law :: #force_inline proc "contextless" (xl, xr: u8) -> u8 {
	return ((xl & 3) ~ (((xr & 3) * 3 + 1) & 3)) & 3
}

// World generator over 5 unlabeled signals ch[0..4] + Island-B local xr
@(private)
mr_world_step :: proc "contextless" (
	regime: Regime_Kind,
	t:      int,
	d_prev: ^u8,
	rng:    ^u64,
) -> (ch: [MR_N_SIGNALS]u8, xr: u8, target: u8) {
	xl := u8(mr_xorshift64(rng) & 3)
	xr = u8(mr_xorshift64(rng) & 3)
	dt := mr_next_luz_decoy(d_prev^, rng); d_prev^ = dt
	n1 := u8(mr_xorshift64(rng) & 3)
	n2 := u8(mr_xorshift64(rng) & 3)
	rm  := u8(mr_xorshift64(rng) & 3)
	rm2 := u8(mr_xorshift64(rng) & 3) // independent mask so SUB(2,4) has no accidental XOR shortcut!

	target = mr_target_law(xl, xr)

	// Helper encodings whose elementary composition recovers exact xl:
	//   OP_SPLICE(a, b) = (a & 1) | (b & 2) == xl  when a = (xl & 1) | (rm & 2), b = (rm & 1) | (xl & 2)
	sp_a := (xl & 1) | (rm & 2)
	sp_b := (rm & 1) | (xl & 2)
	//   OP_ADD(a, b) = (a + b) & 3 == xl           when a = rm, b = (xl - rm) & 3
	add_a := rm
	add_b := (xl - rm) & 3
	//   OP_SUB(a, b) = (a - b) & 3 == xl           when a = (xl + rm2) & 3, b = rm2
	sub_a := (xl + rm2) & 3
	sub_b := rm2
	//   OP_XOR(a, b) = (a ^ b) & 3 == xl           when a = rm, b = xl ^ rm
	xor_a := rm
	xor_b := xl ~ rm

	switch regime {
	case .R0_CLEAN_SPLICE:
		// Non-XOR bit-splice across signals (1, 3) + Luz 1/3 decoy on ch0!
		ch = {dt, sp_a, n1, sp_b, n2}
	case .R1_SATISFICE_TRAP:
		// LACEY COUNTEREXAMPLE A:
		//   ch0 = mediocre noisy marginal (exact xl 50% of ticks, random 50% -> exact 625 pm!)
		//   ch1, ch2 = individually uniform (~250 pm), OP_ADD(ch1, ch2) == exact xl (1000 pm!)
		//   ch3 = Luz 1/3 decoy, ch4 = noise
		noisy_xl := xl
		if (mr_xorshift64(rng) & 1) == 0 { // 50% exact + 50% uniform(0..3) => exact 625 pm marginal!
			noisy_xl = u8(mr_xorshift64(rng) & 3)
		}
		ch = {noisy_xl, add_a, add_b, dt, n1}
	case .R2_AWAKEN_AFTER_B02:
		// LACEY COUNTEREXAMPLE B:
		//   t = 0..111: True B02 Shared-Blind-Spot Wall (all signals carry xr/decoy/noise, zero xl!)
		//   t = 112..335: Zero-marginal non-XOR OP_ADD(ch2, ch3) awakens!
		if t < 112 {
			ch = {xr, dt, n1, xr, n2}
		} else {
			ch = {dt, n1, add_a, add_b, n2}
		}
	case .R3_3PHASE_METAMORPH:
		// 3 sequential distinct laws inside a strictly FIXED 2-slot (64 B) EXUVIA pool!
		//   Phase 1 (0..111):   OP_ADD(0, 1)
		//   Phase 2 (112..223): OP_SPLICE(2, 3)
		//   Phase 3 (224..335): OP_XOR(1, 4) -> MUST physically reclaim dormant Slot 0 bytes!
		if t < 112 {
			ch = {add_a, add_b, dt, n1, n2}
		} else if t < 224 {
			ch = {dt, n1, sp_a, sp_b, n2}
		} else {
			ch = {dt, xor_a, n1, n2, xor_b}
		}
	case .R4_BYZ_POISON_SWAP:
		// Phase 1 (0..111): OP_XOR(0, 1) clean; Phase 2 (112..335): ch0 poisoned, OP_SUB(2, 4) clean!
		if t < 112 {
			ch = {xor_a, xor_b, dt, n1, n2}
		} else {
			pois := (xor_a + u8((t & 3) + 1)) & 3
			ch = {pois, xor_b, sub_a, dt, sub_b}
		}
	case .R5_B02_PERMANENT:
		// True permanent B02 Shared-Blind-Spot Wall (~_A = ~_B)
		ch = {xr, dt, n1, xr, n2}
	case .R6_NULL_CONTROL:
		ch = {xl, dt, n1, n2, rm}
		target = u8(mr_xorshift64(rng) & 3)
	}
	return ch, xr, target
}

// ============================================================================
// Core Episode Runner (Every Tick Runs the LIVE 16x16 Conserved Gel!)
// ============================================================================
eval_morph_episode :: proc "contextless" (comp: Competitor_Kind, regime: Regime_Kind, ops: ^u64) -> Morph_Row {
	row := Morph_Row{comp = comp, regime = regime}
	w_rng: u64 = 0x4D52_574F_524C_4401 ~ (u64(regime) * 0x9E37_79B9_7F4A_7C15)
	c_rng: u64 = 0x4D52_434F_4D50_0001 ~ (u64(regime) * 0x9E37_79B9_7F4A_7C15) ~ (u64(comp) * 0x517C_C1B7_2722_0A95)

	T_TOTAL :: 336 // 3 phases x 112 ticks (enough for full 3-phase EXUVIA metamorphosis!)
	EVAL_START :: 48

	// Live physical 16x16 conserved Biphasic Gel!
	gel: MR_Gel
	mr_gel_init(&gel)

	// Strictly fixed 2-slot physical Anatomy Pool (2 * 32 B = 64 B!)
	pool: [MR_MAX_POOL_SLOTS]Faculty_Slot
	active_slot: int = -1 // -1 = solo / dormant!

	// Elementary 5-operator grammar (45 expressions: 5 ID + 40 binary)
	gram, n_gram := mr_build_grammar()

	// Quarantined Dream Court (separate invention from commitment!)
	dream_lut:  [MR_MAX_GRAMMAR][16]u8
	dream_seen: [MR_MAX_GRAMMAR]u16
	dream_val:  [MR_MAX_GRAMMAR]u16 // held-out verification hits!

	solo_lut:   [4]u8
	solo_seen:  u8 = 0
	win_solo:   u16 = 0
	win_main:   u16 = 0

	// Developmental state machine:
	//   mode 0 = STEADY (active slot crystallized OR dormant quiet sleep)
	//   mode 1 = DREAM_FIT (fitting grammar candidates in quarantined court over Soft Gel)
	//   mode 2 = DREAM_VERIFY (scoring candidates on FRESH held-out ticks before commitment!)
	mode: u8 = 1
	phase_rem: int = 20 if comp != .UNGOV_DREAMER else 10
	val_solo_hits: u16 = 0
	val_cur_hits:  u16 = 0
	sleep_ticks:   int = 0
	err_streak:    u32 = 0
	molt_foreclosed := false // ONLY used by A001_BASELINE to reproduce Lacey's foreclosure bug!
	inad_cooldown: int = 0

	// Start with all 5 lanes at Soft Gel for initial tabula-rasa exploration
	for s in 0 ..< MR_N_SIGNALS { mr_gel_set_lane(&gel, s, MR_K_SOFT) }

	d_prev: u8 = 0
	eval_hits, eval_tot, late_hits, late_tot, veins_sum: u64 = 0, 0, 0, 0, 0

	// Helper: set physical gel veins to match active slot (or all K=2 clad if dormant!)
	sync_gel_veins :: proc "contextless" (g: ^MR_Gel, slot: ^Faculty_Slot, has_slot: bool) {
		for s in 0 ..< MR_N_SIGNALS {
			need := false
			if has_slot && slot.active == 1 {
				if int(slot.expr.a) == s { need = true }
				if slot.expr.op != .OP_ID && int(slot.expr.b) == s { need = true }
			}
			mr_gel_set_lane(g, s, MR_K_VEIN if need else MR_K_CLAD)
		}
	}

	for t in 0 ..< T_TOTAL {
		ch_tx, xr, target := mr_world_step(regime, t, &d_prev, &w_rng)

		// ---- Step 1: LIVE PHYSICAL TRANSMISSION ACROSS 16x16 CONSERVED BIPHASIC GEL! ----
		// ZERO feature-flag shortcuts: Island B receives ONLY decoded wave amplitudes from col 6!
		ch_rx, rx_valid, _ := mr_gel_transmit_5ch(&gel, ch_tx, ops)

		n_active_lanes: u64 = 0
		for s in 0 ..< MR_N_SIGNALS {
			if gel.lane_k[s] > MR_K_CLAD { n_active_lanes += 1 }
		}
		if t >= EVAL_START { veins_sum += n_active_lanes }

		// ---- Step 2: Strictly Causal Prediction BEFORE Seeing `target` ----
		solo_pred := solo_lut[xr] if ((solo_seen & (u8(1) << xr)) != 0) else u8(mr_xorshift64(&c_rng) & 3)
		pred := solo_pred
		if active_slot >= 0 && pool[active_slot].active == 1 {
			sl := &pool[active_slot]
			ok_a := rx_valid[sl.expr.a]
			ok_b := (sl.expr.op == .OP_ID) || rx_valid[sl.expr.b]
			if ok_a && ok_b {
				ev := mr_eval_expr(sl.expr, ch_rx)
				idx := (u32(xr) << 2) | u32(ev)
				if (sl.seen_mask & (u16(1) << idx)) != 0 {
					pred = sl.lut[idx]
				}
			}
		}

		// ---- Step 3: Score Prediction ----
		hit := (pred == target)
		if t >= EVAL_START {
			eval_tot += 1
			if hit { eval_hits += 1 }
		}
		if t >= T_TOTAL - 64 {
			late_tot += 1
			if hit { late_hits += 1 }
		}

		// ---- Step 4: Causal Post-Tick Updates & 6-Step Morphogenesis Cycle ----
		solo_hit := (solo_pred == target)
		win_solo = (win_solo << 1) | (1 if solo_hit else 0)
		win_main = (win_main << 1) | (1 if hit else 0)
		solo_lut[xr] = target
		solo_seen |= (u8(1) << xr)

		if active_slot >= 0 && pool[active_slot].active == 1 {
			sl := &pool[active_slot]
			ok_a := rx_valid[sl.expr.a]
			ok_b := (sl.expr.op == .OP_ID) || rx_valid[sl.expr.b]
			if ok_a && ok_b {
				ev := mr_eval_expr(sl.expr, ch_rx)
				idx := (u32(xr) << 2) | u32(ev)
				sl.lut[idx] = target
				sl.seen_mask |= (u16(1) << idx)
				sl.win_bits = (sl.win_bits << 1) | (1 if hit else 0)
			}
		}

		if mode == 1 {
			// DREAM_FIT: train quarantined grammar court on live gel-decoded symbols
			for c in 0 ..< n_gram {
				e := gram[c]
				// A001_BASELINE restriction: XOR-only binary search (and blocked if foreclosed!)
				if comp == .A001_BASELINE && e.op != .OP_ID {
					if e.op != .OP_XOR || molt_foreclosed { continue }
				}
				if !rx_valid[e.a] || (e.op != .OP_ID && !rx_valid[e.b]) { continue }
				ev := mr_eval_expr(e, ch_rx)
				idx := (u32(xr) << 2) | u32(ev)
				// UNGOV_DREAMER scores on training ticks directly (diseased dreams!)
				if comp == .UNGOV_DREAMER && ((dream_seen[c] & (u16(1) << idx)) != 0) && dream_lut[c][idx] == target {
					dream_val[c] += 1
				}
				dream_lut[c][idx] = target
				dream_seen[c] |= (u16(1) << idx)
			}
			phase_rem -= 1
			if phase_rem == 0 {
				if comp == .UNGOV_DREAMER {
					// UNGOVERNED COMMITMENT: immediately installs luckiest training dreamer!
					best_c := 0; best_s: u16 = 0
					for c in 0 ..< n_gram {
						if dream_val[c] > best_s { best_s = dream_val[c]; best_c = c }
					}
					// Always commits even on B02/noise (diseased dream!)
					slot_i := 0
					if pool[0].active == 1 && pool[1].active == 0 { slot_i = 1 }
					else if pool[0].active == 1 && pool[1].active == 1 {
						slot_i = 0 if active_slot == 1 else 1
						pool[slot_i].reclaim_count += 1
						row.pool_reclaims += 1
					}
					pool[slot_i].expr      = gram[best_c]
					pool[slot_i].lut       = dream_lut[best_c]
					pool[slot_i].seen_mask = dream_seen[best_c]
					pool[slot_i].win_bits  = 0xFFFF
					pool[slot_i].active    = 1
					active_slot = slot_i
					sync_gel_veins(&gel, &pool[active_slot], true)
					mode = 0; err_streak = 0; inad_cooldown = 24
				} else {
					// GOVERNED IMAGINATION (MORPH_V2 & A001_BASELINE):
					// Move to Stage B: verify EVERY dream on 16 FRESH held-out ticks!
					mode = 2
					phase_rem = 16
					val_solo_hits = 0
					val_cur_hits  = 0
					for c in 0 ..< n_gram { dream_val[c] = 0 }
				}
			}
		} else if mode == 2 {
			// DREAM_VERIFY: score quarantined dreams strictly on FRESH held-out ticks!
			if solo_hit { val_solo_hits += 1 }
			if hit      { val_cur_hits  += 1 }
			for c in 0 ..< n_gram {
				e := gram[c]
				if comp == .A001_BASELINE && e.op != .OP_ID {
					if e.op != .OP_XOR || molt_foreclosed { continue }
				}
				if !rx_valid[e.a] || (e.op != .OP_ID && !rx_valid[e.b]) { continue }
				ev := mr_eval_expr(e, ch_rx)
				idx := (u32(xr) << 2) | u32(ev)
				if ((dream_seen[c] & (u16(1) << idx)) != 0) && dream_lut[c][idx] == target {
					dream_val[c] += 1
				}
				// Continue updating causal LUT after scoring held-out tick
				dream_lut[c][idx] = target
				dream_seen[c] |= (u16(1) << idx)
			}
			phase_rem -= 1
			if phase_rem == 0 {
				// Pick best verified candidate
				best_unary_c := -1; best_unary_v: i32 = -1
				best_all_c   := -1; best_all_v:   i32 = -1
				for c in 0 ..< n_gram {
					e := gram[c]
					if comp == .A001_BASELINE && e.op != .OP_ID {
						if e.op != .OP_XOR || molt_foreclosed { continue }
					}
					v := i32(dream_val[c])
					if e.op == .OP_ID && v > best_unary_v { best_unary_v = v; best_unary_c = c }
					// Prefer simpler unary OP_ID on ties (Occam's razor / minimal vein count!)
					if v > best_all_v { best_all_v = v; best_all_c = c }
				}

				chosen_c := -1
				chosen_v: i32 = 0
				solo_v := i32(val_solo_hits)
				cur_v  := i32(val_cur_hits) if (active_slot >= 0 && pool[active_slot].active == 1) else solo_v

				if comp == .A001_BASELINE {
					// Reproduces A001's Satisficing Trap: if ANY unary channel beats solo by >= 4/16
					// (and clears 8/16 = 500 pm absolute), STOP and settle on that mediocre unary channel!
					if best_unary_c >= 0 && best_unary_v >= 8 && (best_unary_v - solo_v) >= 4 {
						chosen_c = best_unary_c; chosen_v = best_unary_v
					} else if best_all_c >= 0 && best_all_v >= 9 && (best_all_v - solo_v) >= 5 {
						chosen_c = best_all_c; chosen_v = best_all_v
					}
				} else {
					// MORPH_V2 (Inadequacy-Driven): picks highest verified expression across the ENTIRE
					// 5-op grammar, requiring BOTH >= 9/16 (562 pm) absolute AND >= +5/16 over solo!
					if best_unary_c >= 0 && best_unary_v >= 9 && (best_unary_v - solo_v) >= 5 && best_unary_v >= best_all_v - 1 {
						chosen_c = best_unary_c; chosen_v = best_unary_v
					} else if best_all_c >= 0 && best_all_v >= 9 && (best_all_v - solo_v) >= 5 {
						chosen_c = best_all_c; chosen_v = best_all_v
					}
				}

				// Must also genuinely improve over currently crystallized slot (or replace a broken slot!)
				if chosen_c >= 0 && (active_slot < 0 || chosen_v >= cur_v + 2 || cur_v < 12) {
					// REAL PHYSICAL EXUVIA POOL ALLOCATION (strictly 2 slots = 64 B!)
					slot_i := -1
					if active_slot >= 0 && pool[active_slot].expr == gram[chosen_c] {
						slot_i = active_slot // refresh existing slot in place
					} else if pool[0].active == 0 && pool[0].expr.op == .OP_NONE {
						slot_i = 0
					} else if pool[1].active == 0 && pool[1].expr.op == .OP_NONE {
						slot_i = 1
					} else {
						// BOTH physical slots have been used -> MUST physically reclaim the dormant/victim slot!
						slot_i = 0 if active_slot == 1 else 1
						pool[slot_i].reclaim_count += 1
						row.pool_reclaims += 1
					}
					// Mark previous slot dormant (stays in pool until reclaimed or re-used)
					if active_slot >= 0 && active_slot != slot_i {
						pool[active_slot].active = 0
					}
					pool[slot_i].expr      = gram[chosen_c]
					pool[slot_i].lut       = dream_lut[chosen_c]
					pool[slot_i].seen_mask = dream_seen[chosen_c]
					pool[slot_i].win_bits  = 0xFFFF
					pool[slot_i].active    = 1
					active_slot = slot_i
					sync_gel_veins(&gel, &pool[active_slot], true)
				} else {
					// Governed Dream Rejection (B02 Wall / Null / no better expression found!)
					row.dream_rejects += 1
					if active_slot < 0 || cur_v < solo_v + 4 {
						// No valid faculty -> molt active slot & regress ALL 5 gel lanes to K=2 cladding!
						if active_slot >= 0 { pool[active_slot].active = 0; active_slot = -1 }
						sync_gel_veins(&gel, &pool[0], false)
						if comp == .A001_BASELINE {
							molt_foreclosed = true // Reproduces Lacey's Counterexample B foreclosure bug!
						}
					} else {
						// Keep existing valid slot & re-clad unused exploratory lanes back to K=2!
						sync_gel_veins(&gel, &pool[active_slot], true)
					}
				}
				mode = 0
				sleep_ticks = 0
				err_streak = 0
				inad_cooldown = 24
			}
		} else {
			// STEADY MODE: watch for failure, representational inadequacy, or non-foreclosing B02 wake-up!
			if inad_cooldown > 0 { inad_cooldown -= 1 }
			if active_slot >= 0 && pool[active_slot].active == 1 {
				if !hit { err_streak += 1 } else { err_streak = 0 }
				// Trigger new dream cycle if:
				//   (a) abrupt collapse (err_streak >= 3 and window < 12/16), OR
				//   (b) MORPH_V2 Representational Inadequacy (window < 13/16 = <812 pm after cooldown!)
				need_reopen := (err_streak >= 3 && pc_popcnt_m(win_main) < 12)
				if comp == .MORPH_V2 && inad_cooldown == 0 && pc_popcnt_m(win_main) < 13 {
					need_reopen = true
				}
				if need_reopen {
					mode = 1
					phase_rem = 20 if comp != .UNGOV_DREAMER else 10
					for c in 0 ..< n_gram { dream_seen[c] = 0; dream_val[c] = 0 }
					for s in 0 ..< MR_N_SIGNALS { mr_gel_set_lane(&gel, s, MR_K_SOFT) }
					err_streak = 0
				}
			} else {
				// Dormant / B02 sleep mode (all 5 gel lanes K=2 clad, 0 gel energy!)
				// Non-foreclosing developmental openness: wake every 48 ticks to check if the world changed!
				sleep_ticks += 1
				if sleep_ticks >= 48 && t < T_TOTAL - 40 {
					mode = 1
					phase_rem = 20 if comp != .UNGOV_DREAMER else 10
					for c in 0 ..< n_gram { dream_seen[c] = 0; dream_val[c] = 0 }
					for s in 0 ..< MR_N_SIGNALS { mr_gel_set_lane(&gel, s, MR_K_SOFT) }
					sleep_ticks = 0
				}
			}
		}
	}

	row.acc_pm          = mr_permille(eval_hits, eval_tot)
	row.late_acc_pm     = mr_permille(late_hits, late_tot)
	row.mean_veins_x100 = u32(mr_div_u64(veins_sum * 100, eval_tot))
	row.gel_energy_tot  = gel.e_injected
	row.gel_max_err     = gel.max_ledger_err
	row.gel_scars       = gel.scars
	row.vein_grows      = gel.vein_grows
	row.vein_regresses  = gel.vein_regresses
	if active_slot >= 0 && pool[active_slot].active == 1 {
		row.final_op = pool[active_slot].expr.op
		row.final_a  = pool[active_slot].expr.a
		row.final_b  = pool[active_slot].expr.b
	}
	return row
}

@(private)
pc_popcnt_m :: #force_inline proc "contextless" (x: u16) -> u32 { return mr_popcnt16(x) }

// ============================================================================
// Arena 2 · 3 Competitors x 7 Regimes (ALL Over Live 16x16 Gel!)
// ============================================================================
run_arena2_morph :: proc "contextless" (ops: ^u64) -> Arena2_Morph_Report {
	rep: Arena2_Morph_Report
	all_err_zero := true

	for c in u8(0) ..< 3 {
		s_acc, s_late: u64 = 0, 0
		max_e: i64 = 0
		for r in u8(0) ..< 7 {
			idx := int(c) * 7 + int(r)
			row := eval_morph_episode(Competitor_Kind(c), Regime_Kind(r), ops)
			rep.rows[idx] = row
			if row.gel_max_err > max_e { max_e = row.gel_max_err }
			if row.gel_max_err != 0    { all_err_zero = false }
			if r < 5 {
				s_acc  += u64(row.acc_pm)
				s_late += u64(row.late_acc_pm)
			}
		}
		r1 := rep.rows[int(c)*7 + int(Regime_Kind.R1_SATISFICE_TRAP)]
		r2 := rep.rows[int(c)*7 + int(Regime_Kind.R2_AWAKEN_AFTER_B02)]
		r3 := rep.rows[int(c)*7 + int(Regime_Kind.R3_3PHASE_METAMORPH)]
		r5 := rep.rows[int(c)*7 + int(Regime_Kind.R5_B02_PERMANENT)]
		r6 := rep.rows[int(c)*7 + int(Regime_Kind.R6_NULL_CONTROL)]

		// Active final veins at end of B02 wall: 0 if final_op == OP_NONE, 1 if ID, 2 if binary!
		fv: u32 = 0
		if r5.final_op == .OP_ID { fv = 1 }
		else if r5.final_op != .OP_NONE { fv = 2 }

		rep.summaries[c] = Comp_Summary{
			comp              = Competitor_Kind(c),
			mean_real_acc_pm  = u32(mr_div_u64(s_acc,  5)),
			mean_late_acc_pm  = u32(mr_div_u64(s_late, 5)),
			r1_satisfice_late = r1.late_acc_pm,
			r2_awaken_late    = r2.late_acc_pm,
			r3_metamorph_late = r3.late_acc_pm,
			b02_perm_acc_pm   = r5.acc_pm,
			b02_final_veins   = fv,
			null_acc_pm       = r6.acc_pm,
			max_gel_err       = max_e,
		}
	}

	s_a001  := rep.summaries[Competitor_Kind.A001_BASELINE]
	s_ungov := rep.summaries[Competitor_Kind.UNGOV_DREAMER]
	s_morph := rep.summaries[Competitor_Kind.MORPH_V2]
	m_r3    := rep.rows[int(Competitor_Kind.MORPH_V2)*7 + int(Regime_Kind.R3_3PHASE_METAMORPH)]

	rep.beats_satisfice_trap   = (s_morph.r1_satisfice_late >= 950) && (s_a001.r1_satisfice_late <= 750)
	rep.beats_foreclosure_trap = (s_morph.r2_awaken_late    >= 950) && (s_a001.r2_awaken_late    <= 360)
	rep.proves_real_exuvia     = (s_morph.r3_metamorph_late >= 950) && (m_r3.pool_reclaims >= 1)
	rep.governed_beats_ungov   = (s_morph.mean_real_acc_pm > s_ungov.mean_real_acc_pm) && (s_morph.b02_final_veins == 0)
	rep.all_gel_err_zero       = all_err_zero

	b_ok := true
	for c in 0 ..< 3 {
		if rep.summaries[c].b02_perm_acc_pm > 330 || rep.summaries[c].null_acc_pm > 330 { b_ok = false }
	}
	rep.b02_and_null_ok = b_ok
	rep.ok = rep.beats_satisfice_trap && rep.beats_foreclosure_trap && rep.proves_real_exuvia &&
	         rep.governed_beats_ungov && rep.all_gel_err_zero && rep.b02_and_null_ok
	return rep
}

// ============================================================================
// Arena 3 · Honest Separation: Supervised Feedback Authority vs.
//           Unsupervised Cross-Witness Consensus (Explicit 50% Cliff!)
// ============================================================================
run_arena3_authority :: proc "contextless" (ops: ^u64) -> Arena3_Authority_Report {
	rep: Arena3_Authority_Report
	faults := [5]u32{0, 20, 40, 60, 70}
	N :: 64
	T :: 128

	for fi in 0 ..< 5 {
		fpct := faults[fi]
		n_byz := u32(mr_div_u64(u64(N) * u64(fpct) + 50, 100))
		auth: [N]i32
		for i in 0 ..< N { auth[i] = 12 }

		rng: u64 = 0x4155_5448_424E_4400 ~ u64(fpct)
		sup_hits, unsup_hits: u64 = 0, 0
		for _ in 0 ..< T {
			target := u8(mr_xorshift64(&rng) & 3)
			sup_cnt:   [4]u32
			unsup_cnt: [4]u32

			for i in u32(0) ..< N {
				ops^ += 2
				out := target
				if i < n_byz {
					// Coordinated Byzantine traitors all output the same consistent lie!
					out = (target + 1) & 3
				} else if (mr_xorshift64(&rng) & 15) == 0 {
					out = (target ~ 1) & 3
				}
				unsup_cnt[out] += 1
				if auth[i] > 0 { sup_cnt[out] += u32(auth[i]) }

				// Supervised causal feedback update (EXPLICITLY requires trusted target!)
				if out != target {
					if auth[i] > 0 { auth[i] -= 4; if auth[i] < 0 { auth[i] = 0 } }
				} else if auth[i] > 0 && auth[i] < 12 {
					auth[i] += 1
				}
			}
			sb: u8 = 0; smx: u32 = 0
			ub: u8 = 0; umx: u32 = 0
			for v in u8(0) ..< 4 {
				if sup_cnt[v]   > smx { smx = sup_cnt[v];   sb = v }
				if unsup_cnt[v] > umx { umx = unsup_cnt[v]; ub = v }
			}
			if sb == target { sup_hits   += 1 }
			if ub == target { unsup_hits += 1 }
		}
		rep.rows[fi] = Auth_Boundary_Row{
			fault_pct           = fpct,
			supervised_acc_pm   = mr_permille(sup_hits,   T),
			unsupervised_acc_pm = mr_permille(unsup_hits, T),
		}
	}

	rep.sup_survives_70        = (rep.rows[4].supervised_acc_pm   >= 950)
	rep.unsup_survives_40      = (rep.rows[2].unsupervised_acc_pm >= 950)
	rep.unsup_shatters_past_50 = (rep.rows[3].unsupervised_acc_pm <= 50) && (rep.rows[4].unsupervised_acc_pm <= 50)
	rep.ok = rep.sup_survives_70 && rep.unsup_survives_40 && rep.unsup_shatters_past_50
	return rep
}

// ============================================================================
// Master Entry Point
// ============================================================================
run_morphogenesis_relevance_a001 :: proc "contextless" () -> Morphogenesis_Full_Report {
	rep: Morphogenesis_Full_Report
	rep.magic = MR_MAGIC
	ops: u64 = 0

	rep.arena1 = run_arena1_gel_codec(&ops)
	rep.arena2 = run_arena2_morph(&ops)
	rep.arena3 = run_arena3_authority(&ops)

	rep.total_ops = ops
	rep.all_ok    = rep.arena1.ok && rep.arena2.ok && rep.arena3.ok

	h := mr_fnv_init()
	h = mr_fnv_u64(h, u64(rep.magic))
	for v in 0 ..< 4 { h = mr_fnv_u64(h, u64(rep.arena1.vein_rx_levels[v])) }
	for i in 0 ..< 21 {
		h = mr_fnv_u64(h, u64(rep.arena2.rows[i].acc_pm))
		h = mr_fnv_u64(h, u64(rep.arena2.rows[i].late_acc_pm))
		h = mr_fnv_u64(h, u64(rep.arena2.rows[i].gel_energy_tot))
		h = mr_fnv_u64(h, u64(rep.arena2.rows[i].pool_reclaims))
	}
	for i in 0 ..< 5 {
		h = mr_fnv_u64(h, u64(rep.arena3.rows[i].supervised_acc_pm))
		h = mr_fnv_u64(h, u64(rep.arena3.rows[i].unsupervised_acc_pm))
	}
	rep.origin_root = h
	return rep
}
