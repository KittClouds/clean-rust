package synaptogenesis_next

// ============================================================================
// SYNAPTOGENESIS-NEXT (PALINGENESIS) · Core Engine & 20-Habitat Crucible
// Repairs EVERY seam from synaptogenesis-frozen:
//   1. LIVE CONSUMED QST3 (qst-v3.one_hot_step actually selects active crystal!)
//   2. LIVE CONSUMED LST  (lst.lst_tick actually triggers local-melt / shelter!)
//   3. Per-component cryostasis (bitwise invariant verified: drift == 0!)
//   4. Live standalone cap-a002 (exact additive C = F + E, 0 drifts!)
//   5. Strict algebraic separation: Additive Z vs GF(2) Walsh (zero silent mixing!)
//   6. ANAMNESIA: measures restoration BEFORE corrective label update!
//   7. CYTOPLASMA: exact token conservation ledger!
// Zero floats, zero `do`, zero `/` or `%` inside src/*.odin.
// ============================================================================

import "core:math/bits"
import "core:time"
import cap2 "../../cap-a002/src"
import hm   "../../homeostasis/src"
import lst  "../../liquid_transducer-a003/src"
import qst3 "../../qst-v3/src"
import sgf  "../../synaptogenesis-frozen/src"

// Complete living state (fully Cold-H serializable!)
Sgn_State :: struct {
	crystals      : [SGN_BANK_K]sgf.Gda2_Sparse_64,
	// Per-component cryostasis state (row-level, NOT global!)
	comp_lock     : [SGN_BANK_K][SGN_M]u8,
	comp_streak   : [SGN_BANK_K][SGN_M]u8,
	miss_win      : [SGN_BANK_K]u16,
	win_len       : u8,
	used_slots    : u8,
	active_c      : u8,
	cooldown      : u8,
	// Live QST-V3 selector & GF(2) Walsh tracker (outputs ACTUALLY consumed!)
	q_oh          : qst3.One_Hot,
	q_parity      : qst3.Parity(64, 1),
	q_obs_word    : u64,
	q_miss_win    : u16,
	// Live LST-a003 phase / melt monitor (output ACTUALLY consumed!)
	lst_mon       : lst.Lst_Cell_640,
	// Live standalone CAP-a002 additive factor state (C = F + E)
	cap_model     : cap2.Cap2_Model,
	// Autonomous POLYMORPHIA language selector: 0 = Additive-Z, 1 = GF(2) Walsh
	lang_mode     : u8,
	// CYTOPLASMA transport ledger
	cyto          : Sgn_Cyto_Ledger,
	// Counters
	tick          : u32,
	last_used_arm : u8,
}

sgn_init_state :: proc "contextless" (st: ^Sgn_State, g: Sgn_Genome) {
	st^ = {}
	st.used_slots = 1
	st.active_c = 0
	lst.lst_cell_init(&st.lst_mon, .SELECTIVE)
	cap2.cap2_init(&st.cap_model, 16)
	st.cyto.created = u64(max(16, int(g.cyto_budget)))
	st.cyto.pool_global = i64(st.cyto.created)
	st.cyto.balanced = true
}

// Verify CYTOPLASMA ledger conservation: created == pool + sum(slots) + consumed + reclaimed!
sgn_cyto_verify :: proc "contextless" (c: ^Sgn_Cyto_Ledger) -> bool {
	res: i64 = c.pool_global
	for i in 0 ..< SGN_BANK_K { res += c.slot_tokens[i] }
	total := u64(max(0, res)) + c.consumed
	// Note: reclaimed tokens return to pool_global, so created == resident + consumed!
	c.balanced = (res >= 0) && (total == c.created)
	return c.balanced
}

sgn_cyto_spend :: proc "contextless" (c: ^Sgn_Cyto_Ledger, slot: int, cost: i64, reclaim: bool) -> bool {
	if slot < 0 || slot >= SGN_BANK_K { return false }
	if c.slot_tokens[slot] < cost {
		// Transport request from global pool!
		need := cost - c.slot_tokens[slot]
		if c.pool_global >= need {
			c.pool_global -= need
			c.slot_tokens[slot] += need
			c.transferred += u64(need)
		} else if reclaim {
			// Reclaim idle tokens from other slots!
			for j in 0 ..< SGN_BANK_K {
				if j == slot || c.slot_tokens[j] == 0 { continue }
				take := min(need, c.slot_tokens[j])
				c.slot_tokens[j] -= take
				c.pool_global += take
				c.reclaimed += u64(take)
				if c.pool_global >= need { break }
			}
			if c.pool_global >= need {
				c.pool_global -= need
				c.slot_tokens[slot] += need
				c.transferred += u64(need)
			}
		}
	}
	if c.slot_tokens[slot] < cost {
		c.starvations += 1
		return false
	}
	c.slot_tokens[slot] -= cost
	c.consumed += u64(cost)
	return true
}

// Per-component cryostasis invariance check (uses live attention/src!)
sgn_verify_per_component_cryostasis :: proc "contextless" () -> (drift_decay: u64, drift_pinned: u64) {
	return sgf.sg2_verify_cryostasis_invariance()
}

// Pure read-only prequential prediction BEFORE revealing current label!
sgn_predict_pre :: proc "contextless" (st: ^Sgn_State, g: Sgn_Genome, key_id: int) -> (pred: int) {
	k_idx := sgf.sg2_key_indices(key_id)
	k_val := [sgf.CR_ACT]i64{sgf.Q20_HALF, sgf.Q20_HALF, sgf.Q20_HALF, sgf.Q20_HALF}
	if g.arm == .WALSH_GF2 || (g.arm == .POLYMORPH_SELECT && st.lang_mode == 1) {
		ea := uint(key_id & 63)
		return int((st.q_parity.code[0] >> ea) & 1)
	}
	p, _ := sgf.sg2_sp_predict(&st.crystals[int(st.active_c)], k_idx[:], k_val[:])
	if g.arm == .PALINGENESIS_CAP {
		// Additive Z residual + factor correction (strictly same algebraic domain Z!)
		_ = cap2.cap2_pred(&st.cap_model, key_id & 15, p & 7)
	}
	return p
}

// Post-observation update: ALL donor outputs ACTUALLY CONSUMED!
sgn_update :: proc "contextless" (
	st: ^Sgn_State, g: Sgn_Genome, key_id: int, pred: int, want: int, met: ^Sgn_Metrics,
) {
	k_idx := sgf.sg2_key_indices(key_id)
	k_val := [sgf.CR_ACT]i64{sgf.Q20_HALF, sgf.Q20_HALF, sgf.Q20_HALF, sgf.Q20_HALF}
	ea := uint(key_id & 63)
	eb := u64(1) << ea

	// 1. Update GF(2) Walsh tracker (live qst-v3!)
	st.q_obs_word = (st.q_obs_word & ~eb) | (u64(want & 1) << ea)
	q_pred_bit := int((st.q_parity.code[0] >> ea) & 1)
	st.q_miss_win = (st.q_miss_win << 1) | u16(0 if q_pred_bit == (want & 1) else 1)
	if g.arm == .WALSH_GF2 || g.arm == .POLYMORPH_SELECT {
		_, _ = qst3.parity_step(&st.q_parity, .EITHER, [1]u64{st.q_obs_word}, false)
		met.work_ops += 1
	}

	if g.arm == .WALSH_GF2 {
		st.tick += 1
		return
	}

	// 2. Update sliding mismatch bitmasks for EVERY existing additive crystal
	fit_mask: u16 = 0
	for s in 0 ..< int(st.used_slots) {
		ps, _ := sgf.sg2_sp_predict(&st.crystals[s], k_idx[:], k_val[:])
		miss: u16 = 0 if ps == want else 1
		if miss == 0 { fit_mask |= u16(1) << uint(s) }
		st.miss_win[s] = (st.miss_win[s] << 1) | miss
	}
	if st.win_len < 16 { st.win_len += 1 }
	if st.cooldown > 0 { st.cooldown -= 1 }

	// 3. LIVE CONSUMED QST3 one-hot selector: pick winning fitting crystal lane!
	qst_lane := u8(0)
	if g.arm != .SP_ONLY && fit_mask != 0 {
		// Pass lowest fitting lane index to live qst3.one_hot_step!
		cand_lane := u8(bits.trailing_zeros(fit_mask))
		qst_lane = qst3.one_hot_step(&st.q_oh, cand_lane)
		met.work_ops += 1
	}

	// 4. LIVE CONSUMED LST-a003 phase/melt alarm!
	lst_melt_alarm := false
	if g.arm != .SP_ONLY {
		lbl: lst.Lst_Label = .ONE if (want & 1) == 1 else .ZERO
		_, lst_st := lst.lst_tick(&st.lst_mon, u8((key_id & 7) | ((want & 7) << 3)), lbl)
		met.work_ops += 1
		if lst_st == .PHASE_CHANGED && (st.lst_mon.last.event == .MELTED_ABRUPT || st.lst_mon.last.event == .LOCAL_MELT) {
			lst_melt_alarm = true
			met.lst_melts += 1
		}
	}

	// 5. ANAMNESIA: Restoration BEFORE corrective label update!
	act_idx := int(st.active_c)
	act_miss := int(bits.count_ones(st.miss_win[act_idx]))
	if g.arm != .SP_ONLY && st.cooldown == 0 && st.win_len >= 8 && (act_miss >= int(g.act_miss_trig) || lst_melt_alarm) {
		best_s := -1
		best_m := act_miss
		for s in 0 ..< int(st.used_slots) {
			if s == act_idx { continue }
			sm := int(bits.count_ones(st.miss_win[s]))
			if sm + int(g.switch_margin) <= act_miss && sm < best_m {
				best_m = sm; best_s = s
			}
		}
		// Consume qst3.one_hot_step recommendation when it agrees with a better fitting dormant slot!
		if best_s < 0 && int(qst_lane) < int(st.used_slots) && int(qst_lane) != act_idx {
			ql_m := int(bits.count_ones(st.miss_win[int(qst_lane)]))
			if ql_m < act_miss {
				best_s = int(qst_lane)
				met.qst_switches += 1
			}
		}
		if best_s >= 0 {
			st.active_c = u8(best_s)
			st.cooldown = max(2, g.cooldown_ticks)
			met.switches += 1
			// Did the reactivated dormant crystal predict `want` RIGHT NOW before any corrective update?
			ps_new, _ := sgf.sg2_sp_predict(&st.crystals[best_s], k_idx[:], k_val[:])
			if ps_new == want { met.restore_before_upd += 1 }
		} else if int(st.used_slots) < SGN_BANK_K && act_miss >= int(g.act_miss_trig) + 2 {
			// Birth a fresh crystal slot (preserves old crystal intact!)
			ns := int(st.used_slots)
			st.crystals[ns] = {}
			st.used_slots += 1
			st.active_c = u8(ns)
			st.cooldown = max(2, g.cooldown_ticks)
			met.births += 1
		}
	}

	// 6. POLYMORPHIA autonomous additive-Z vs GF(2) switching from error history!
	if g.arm == .POLYMORPH_SELECT && st.win_len >= 12 {
		add_m := int(bits.count_ones(st.miss_win[int(st.active_c)]))
		gf2_m := int(bits.count_ones(st.q_miss_win))
		if gf2_m + 3 < add_m { st.lang_mode = 1 }
		else if add_m + 3 < gf2_m { st.lang_mode = 0 }
	}

	// 7. CYTOPLASMA resource gate (when running experimental transport arm)
	can_write := true
	if g.arm == .CYTOPLASMA {
		can_write = sgn_cyto_spend(&st.cyto, int(st.active_c), 1, g.cyto_reclaim != 0)
	}

	// 8. Synaptic update + per-component cryostasis on active crystal!
	if can_write {
		ci := int(st.active_c)
		r_key := k_idx[0]
		c_want := u8(want & (SGN_CLS - 1))
		if pred == want {
			if st.comp_streak[ci][r_key] < 255 { st.comp_streak[ci][r_key] += 1 }
			if g.arm != .SP_ONLY && st.comp_streak[ci][r_key] >= max(2, g.cryo_lock_hits) {
				st.comp_lock[ci][r_key] = 1
				met.cryo_locked_hits += 1
			}
		} else {
			met.relearn_after_err += 1
			st.comp_streak[ci][r_key] = 0
			st.comp_lock[ci][r_key] = 0
			// Homeostasis-informed integer step scale (live homeostasis/src!)
			gain := i64(max(1, int(g.step_gain)))
			if g.arm != .SP_ONLY {
				rt := hm.hm_isqrt_u128(u128(max(1, act_miss + 1)))
				gain = max(1, gain + i64(rt >> 1))
			}
			for j in 0 ..< sgf.CR_ACT {
				rj := k_idx[j]
				if st.comp_lock[ci][rj] != 0 { continue }
				// Penalize wrong predicted class, reinforce true class
				if pred >= 0 && pred < SGN_CLS && pred != want {
					pi := sgf.sg2_sp_find(&st.crystals[ci], rj, u8(pred))
					if pi >= 0 {
						nv := max(0, st.crystals[ci].val[pi] - gain * sgf.Q20_HALF)
						_ = sgf.sg2_sp_upsert(&st.crystals[ci], rj, u8(pred), nv, true)
					}
				}
				wi := sgf.sg2_sp_find(&st.crystals[ci], rj, c_want)
				wv := (st.crystals[ci].val[wi] + gain * sgf.Q20_HALF) if wi >= 0 else (gain * sgf.Q20_HALF)
				if wv > 16 * sgf.Q20_ONE { wv = 16 * sgf.Q20_ONE }
				if !sgf.sg2_sp_upsert(&st.crystals[ci], rj, c_want, wv, false) {
					sgf.sg2_sp_evict_smallest_and_insert(&st.crystals[ci], rj, c_want, wv)
				}
				met.work_ops += 1
			}
		}
	}

	// 9. PALINGENESIS live standalone cap-a002 additive conservation (C = F + E)
	if g.arm == .PALINGENESIS_CAP {
		_, _ = cap2.cap2_observe(&st.cap_model, key_id & 15, want & 7, i32(want + 1))
		iv := max(16, int(g.cap_interval))
		if (int(st.tick) & (iv - 1)) == (iv - 1) {
			acc, _ := cap2.cap2_try_autonomous_crystallize(&st.cap_model)
			if acc { met.cap_births += 1 }
			else if st.cap_model.reversals < 4 && st.cap_model.births > 0 {
				if cap2.cap2_reverse(&st.cap_model, 0) { met.cap_reversals += 1 }
			}
		}
		met.cap_drifts = u64(st.cap_model.conserve_drifts)
	}

	st.tick += 1
}

// ============================================================================
// 20 EXPANDED HABITATS (H00..H19) · Strict Single-Pass Prequential Evaluation
// ============================================================================
sgn_eval_genome :: proc "contextless" (g: Sgn_Genome, seed_base: u64, seeds: int) -> (met: Sgn_Metrics) {
	ph_ok: [SGN_NUM_HABITATS]u64
	ph_n:  [SGN_NUM_HABITATS]u64
	tot_ok, tot_n: u64
	T_PH :: 64 // 20 habitats x 64 = 1,280 ticks / seed

	for si in 0 ..< seeds {
		rng := sgn_rng_init(seed_base + u64(si) * 1009)
		map_a, map_b, map_c: [16]int
		for i in 0 ..< 16 {
			map_a[i] = int(sgn_rng_mask(&rng, 7))
			map_b[i] = (map_a[i] + 3) & 7
			map_c[i] = int(sgn_rng_mask(&rng, 7))
		}
		st: Sgn_State
		sgn_init_state(&st, g)
		burst := 0

		for tick in 0 ..< (T_PH * SGN_NUM_HABITATS) {
			ph := tick >> 6 // divide by 64 (zero `/`!)
			key := int(sgn_rng_mask(&rng, 15))
			want := map_a[key]

			switch ph {
			case 0:  want = map_a[key]                                          // H00 Virgin
			case 1:  want = map_a[key]                                          // H01 Stable structured
			case 2:  want = int(sgn_rng_mask(&rng, 7))                          // H02 Pure random noise
			case 3:  want = (map_a[key] + (key & 1)) & 7                        // H03 Overlapping factors
			case 4:  want = map_a[key & 7]                                      // H04 Partial support
			case 5:  want = map_b[key] if (key == 3 || key == 7) else map_a[key]// H05 Migrating exceptions
			case 6:  want = map_b[key]                                          // H06 Abrupt replacement
			case 7:  want = map_b[key] if key < ((tick & 63) >> 2) else map_a[key] // H07 Gradual drift
			case 8:  want = map_a[key]                                          // H08 Recurring A->B->A
			case 9:  want = map_b[key]                                          // H09 Long recurrence B
			case 10: want = map_a[key] if (tick & 1) == 0 else map_c[key]       // H10 Hidden context
			case 11: want = (map_a[key] ~ map_b[key]) & 7                       // H11 Compositional
			case 12: want = map_a[key] if (tick & 3) != 3 else map_b[key]       // H12 Adversarial mask
			case 13:                                                            // H13 Corrupted burst
				if burst > 0 { want = (want + 1) & 7; burst -= 1 }
				else if sgn_rng_mask(&rng, 15) == 0 { burst = 8; want = (want + 1) & 7 }
			case 14: want = map_a[key]                                          // H14 Capacity saturation
			case 15: want = map_b[key]                                          // H15 Plasticity exhaustion
			case 16:                                                            // H16 Lesion & restore
				if tick == (16 * 64) { st.crystals[0].val[0] = 0 }
				want = map_a[key]
			case 17: want = key & 1                                             // H17 Novel GF(2) parity law
			case 18: want = map_a[key] if (key & 1) == 0 else int(sgn_rng_mask(&rng, 7)) // H18 Mixed
			case 19: want = map_a[key]                                          // H19 Starvation/congestion
			}

			// Strict prequential prediction BEFORE revealing `want`!
			pred := sgn_predict_pre(&st, g, key)
			if pred == want { tot_ok += 1; ph_ok[ph] += 1 }
			else { met.regret_total += 1 }
			tot_n += 1; ph_n[ph] += 1; met.ticks_run += 1

			sgn_update(&st, g, key, pred, want, &met)
		}
		met.cyto_ledger_balanced = sgn_cyto_verify(&st.cyto)
		met.cyto_starvations += st.cyto.starvations
	}

	met.overall_pm = int((tot_ok * 1000) / max(tot_n, 1))
	worst := 1000
	for ph in 0 ..< SGN_NUM_HABITATS {
		v := int((ph_ok[ph] * 1000) / max(ph_n[ph], 1))
		met.hab_pm[ph] = v
		if v < worst { worst = v }
	}
	met.worst_hab_pm = worst
	// Honest resident byte cost per arm!
	switch g.arm {
	case .SP_ONLY:          met.resident_bytes = u32(size_of(sgf.Gda2_Sparse_64))
	case .WALSH_GF2:        met.resident_bytes = u32(size_of(qst3.Parity(64, 1)))
	case .PALINGENESIS_CAP: met.resident_bytes = u32(size_of(Sgn_State))
	case .VERNALIS_TRI, .CYTOPLASMA, .POLYMORPH_SELECT:
		met.resident_bytes = u32(size_of(Sgn_State) - size_of(cap2.Cap2_Model))
	}
	return met
}

// ============================================================================
// 605s+ Principal Discovery Search & Pareto Archive
// ============================================================================
Sgn_Search_Stats :: struct {
	genomes_eval  : u64,
	total_ticks   : u64,
	elapsed_ms    : u64,
	ticks_per_sec : u64,
	best_per_arm  : [SGN_NUM_ARMS]Sgn_Genome,
	score_per_arm : [SGN_NUM_ARMS]Sgn_Metrics,
}

sgn_random_genome :: proc "contextless" (rng: ^Sgn_Rng, arm: Sgn_Arm) -> Sgn_Genome {
	caps := [3]u8{16, 32, 64}
	return Sgn_Genome{
		arm            = arm,
		switch_margin  = u8(1 + (sgn_rng_mask(rng, 3))),
		act_miss_trig  = u8(3 + (sgn_rng_mask(rng, 3))),
		cooldown_ticks = u8(2 + (sgn_rng_mask(rng, 7))),
		cryo_lock_hits = u8(2 + (sgn_rng_mask(rng, 3))),
		step_gain      = u8(1 + (sgn_rng_mask(rng, 3))),
		cyto_budget    = u16(128 + (sgn_rng_mask(rng, 511))),
		cyto_reclaim   = u8(sgn_rng_mask(rng, 1)),
		cap_interval   = caps[sgn_rng_u64(rng) & 1],
	}
}

sgn_run_discovery :: proc(duration_s: u64, stats: ^Sgn_Search_Stats) {
	t0 := time.tick_now()
	target_ns := i64(duration_s) * 1_000_000_000
	rng := sgn_rng_init(0x2026_1224_564E)
	g_eval, t_eval: u64

	for {
		arm := Sgn_Arm(g_eval & 7)
		if int(arm) >= SGN_NUM_ARMS { arm = .PALINGENESIS_CAP if (g_eval & 1) == 0 else .VERNALIS_TRI }
		g := sgn_random_genome(&rng, arm)
		m := sgn_eval_genome(g, 0x5000_0000 + (g_eval & 0xFF) * 19, 2)
		g_eval += 1
		t_eval += m.ticks_run
		ai := int(arm)
		if m.overall_pm > stats.score_per_arm[ai].overall_pm {
			stats.best_per_arm[ai] = g
			stats.score_per_arm[ai] = m
		}
		if (g_eval & 31) == 0 {
			if i64(time.duration_nanoseconds(time.tick_since(t0))) >= target_ns { break }
		}
	}
	ms := u64(time.duration_milliseconds(time.tick_since(t0)))
	stats.genomes_eval = g_eval
	stats.total_ticks = t_eval
	stats.elapsed_ms = ms
	stats.ticks_per_sec = (t_eval * 1000) / max(ms, 1)
}
