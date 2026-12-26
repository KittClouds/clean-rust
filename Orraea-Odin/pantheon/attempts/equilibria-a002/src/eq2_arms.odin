package pantheon_equilibria_a002

// ============================================================================
// PANTHEON-EQUILIBRIA-a002: Genuine Live-Donor Tournament (A0..A9),
// Information-Matched QST-V2 (R2), Observable-Only DENDRITE (R4),
// & 16-Config Multidimensional Forge Pareto Sweep (R6).
// Zero floats, zero do, zero privileged truth in ANY learner!
// ============================================================================

import "core:time"
import lst  "../../../../liquid_transducer-a003/src"
import qst2 "../../../../qst/v2"

// R1: Genuine LST-a003 wrapper with orthogonal (q, r) expression & conditional acquisition skip.
// When s.enabled == false, delegates verbatim to live lst.lst_tick (exact disabled-faculty parity!).
eq2_seed_step :: proc "contextless" (
	s          : ^Eq2_Seed_State,
	addr       : u8,
	obs_y      : u8,
	a_gain     : i16,
	b_decay    : i16,
	theta_expr : i16,
	theta_rest : i16,
	cond_skip  : bool,
) -> (pred: u8, k_write: int, evid_upd: int, melt: bool) {
	a := addr & 63
	bit := u64(1) << a
	lbl: lst.Lst_Label = .ONE if obs_y == 1 else .ZERO
	if !s.enabled {
		p_out, _ := lst.lst_tick(&s.cell, a, lbl)
		return p_out, 0, 1, (s.cell.phase != .CRYSTAL)
	}

	// Prediction from orthogonal expression layer P_t
	if (s.h_active & bit) != 0 {
		pred = u8((s.h_lut >> a) & 1)
	} else {
		pred = u8((s.k_lut >> a) & 1)
	}

	// Conditional exact skip: when stable, match obs, zero accumulated evidence -> skip LST mutation!
	if cond_skip && pred == obs_y && s.ev_k[a] == 0 && (s.h_active & bit) == 0 {
		return pred, 0, 0, false
	}

	// Step live LST-a003 donor so internal crystal/shelter/CUSUM stay live!
	_, _ = lst.lst_tick(&s.cell, a, lbl)
	evid_upd = 1

	k_bit := u8((s.k_lut >> a) & 1)
	k_err := (k_bit != obs_y)
	if k_err { s.ev_k[a] += a_gain } else { s.ev_k[a] = max(0, s.ev_k[a] - b_decay) }

	if (s.h_active & bit) != 0 {
		h_bit := u8((s.h_lut >> a) & 1)
		if h_bit != obs_y { s.ev_h[a] += a_gain } else { s.ev_h[a] = max(0, s.ev_h[a] - b_decay) }
		// Reversible restoration to retained K_t (zero K_t overwrite!)
		if !k_err && s.ev_h[a] >= theta_rest {
			s.h_active &= ~bit
			s.ev_k[a] = 0
			s.ev_h[a] = 0
			s.r_expr = .Active
			melt = true
		} else if s.ev_h[a] >= theta_expr {
			// Challenger replaced by new provisional hypothesis (still protects K_t)
			s.h_lut = (s.h_lut & ~bit) | (u64(obs_y & 1) << a)
			s.ev_h[a] = 0
			k_write = 1
			melt = true
		}
	} else {
		if s.ev_k[a] >= theta_expr {
			s.h_lut = (s.h_lut & ~bit) | (u64(obs_y & 1) << a)
			s.h_active |= bit
			s.ev_h[a] = 0
			s.r_expr = .Shadow
			melt = true
		}
	}
	return pred, k_write, evid_upd, melt
}

// Run tournament A0..A9 across H0, H1, H3, H4, H5, H6 (strict pre-observation scoring!)
eq2_run_tournament :: proc(rows_out: ^[6]Eq2_Arm_Row) -> (elapsed_ms: u64, digest: u64) {
	t0 := time.tick_now()
	names := [6]string{
		"A0_Direct_Acq",
		"A1_LST_a003_Live",
		"A2_LST_Shelter",
		"A3_LST_Orth_Expr",
		"A4_A3_Cond_Skip",
		"A9_A4_AXON_Dend",
	}
	SEEDS :: 24
	TICKS :: 1536 // 6 habitats x 256 ticks
	digest = 0xCBF2_9CE4_8422_2325

	for ai in 0 ..< 6 {
		tot_ok, tot_n := 0, 0
		ph_ok: [6]int
		ph_n: [6]int
		kw, eu, fm := 0, 0, 0
		stale_sum, backp_sum: u64

		for seed in 0 ..< SEEDS {
			rng := eq2_rng_init(u64(0xA200 + seed * 1009))
			law_a := eq2_rng_u64(&rng)
			law_b := ~law_a                  // H1 retained alternative in shelter
			law_c := eq2_rng_u64(&rng)       // H3 genuine novelty
			law_drift := law_a

			// Arm states
			a0_lut := law_a
			a1_cell: lst.Lst_Cell_640
			lst.lst_cell_init(&a1_cell, .SELECTIVE)
			lst.lst_load_crystal(&a1_cell, law_a, ~u64(0))

			a2_cell: lst.Lst_Cell_640
			lst.lst_cell_init(&a2_cell, .SELECTIVE)
			lst.lst_load_crystal(&a2_cell, law_a, ~u64(0))
			_ = lst.lst_shelter_add(&a2_cell, law_b, ~u64(0), 0)

			st := Eq2_Seed_State{
				k_lut = law_a, h_lut = law_b, axon_gen = 1, dendrite_mask = 0xF,
				q_phase = .Crystal, r_expr = .Active, enabled = true,
			}
			lst.lst_cell_init(&st.cell, .SELECTIVE)
			lst.lst_load_crystal(&st.cell, law_a, ~u64(0))
			_ = lst.lst_shelter_add(&st.cell, law_b, ~u64(0), 0)

			axq := Eq2_Axon_Queue{cur_gen = 1}

			for tick in 0 ..< TICKS {
				phase := tick / 256
				law := law_a
				noise_pct := u64(5)
				switch phase {
				case 0: law = law_a; noise_pct = 5   // H0 Stable
				case 1: law = law_b; noise_pct = 5   // H1 Expressive (B in shelter)
				case 2: law = law_c; noise_pct = 5   // H3 Genuine novelty
				case 3: law = law_c; noise_pct = 30  // H4 Observation corruption burst
				case 4: law = law_a; noise_pct = 5   // H5 Recurrence (A returns!)
				case 5:                              // H6 Slow 1-bit drift every 16 ticks
					if (tick & 15) == 0 {
						law_drift ~= (u64(1) << u8((tick / 16) & 63))
					}
					law = law_drift
					noise_pct = 5
				}
				addr := u8(eq2_rng_range(&rng, 64))
				bit := u64(1) << addr
				true_y := u8((law >> addr) & 1)
				obs_y := true_y ~ (1 if eq2_rng_range(&rng, 100) < noise_pct else 0)

				pred: u8 = 0
				switch ai {
				case 0:
					pred = u8((a0_lut >> addr) & 1)
					a0_lut = (a0_lut & ~bit) | (u64(obs_y) << addr)
					kw += 1; eu += 1
					if phase == 0 || phase == 3 { fm += 1 }
				case 1:
					lbl: lst.Lst_Label = .ONE if obs_y == 1 else .ZERO
					p_out, _ := lst.lst_tick(&a1_cell, addr, lbl)
					pred = p_out; eu += 1
					if a1_cell.phase != .CRYSTAL && (phase == 0 || phase == 3) { fm += 1 }
				case 2:
					lbl: lst.Lst_Label = .ONE if obs_y == 1 else .ZERO
					p_out, _ := lst.lst_tick(&a2_cell, addr, lbl)
					pred = p_out; eu += 1
					if a2_cell.phase != .CRYSTAL && (phase == 0 || phase == 3) { fm += 1 }
				case 3:
					p_out, w, e, m := eq2_seed_step(&st, addr, obs_y, 2, 1, 6, 4, false)
					pred = p_out; kw += w; eu += e
					if m && (phase == 0 || phase == 3) { fm += 1 }
				case 4:
					p_out, w, e, m := eq2_seed_step(&st, addr, obs_y, 2, 1, 6, 4, true)
					pred = p_out; kw += w; eu += e
					if m && (phase == 0 || phase == 3) { fm += 1 }
				case 5:
					// Real AXON ring queue enqueue/dequeue + gen fence + backpressure
					gen := axq.cur_gen - 1 if (tick % 16) == 0 else axq.cur_gen
					_ = eq2_axon_push(&axq, Eq2_Axon_Msg{src = 1, addr = addr, val = obs_y, gen = gen, provenance = u64(tick + 1)})
					if m_in, ok := eq2_axon_pop(&axq); ok {
						p_out, w, e, m := eq2_seed_step(&st, m_in.addr, m_in.val, 2, 1, 6, 4, true)
						pred = p_out; kw += w; eu += e
						if m {
							axq.cur_gen += 1
							st.axon_gen = axq.cur_gen
							if phase == 0 || phase == 3 { fm += 1 }
						}
					} else {
						pred = u8((st.k_lut >> addr) & 1)
					}
				}
				if pred == true_y {
					tot_ok += 1
					ph_ok[phase] += 1
				}
				tot_n += 1
				ph_n[phase] += 1
			}
			stale_sum += axq.stale_rej
			backp_sum += axq.backp_drop
		}
		row := Eq2_Arm_Row{
			arm             = names[ai],
			acc_pct         = (tot_ok * 100) / tot_n,
			h0_pct          = (ph_ok[0] * 100) / ph_n[0],
			h1_pct          = (ph_ok[1] * 100) / ph_n[1],
			h3_pct          = (ph_ok[2] * 100) / ph_n[2],
			h4_pct          = (ph_ok[3] * 100) / ph_n[3],
			h5_pct          = (ph_ok[4] * 100) / ph_n[4],
			h6_pct          = (ph_ok[5] * 100) / ph_n[5],
			k_writes        = kw,
			evid_updates    = eu,
			false_melts     = fm,
			axon_stale_rej  = stale_sum,
			axon_backp_drop = backp_sum,
		}
		rows_out[ai] = row
		digest = eq2_mix64(digest, u64(row.acc_pct * 10000 + row.k_writes))
	}
	return u64(time.duration_milliseconds(time.tick_since(t0))), digest
}

// R2: Information-matched QST-V2 on its admitted Walsh observation domain (single-bit obs accumulation!)
eq2_run_qst_info_matched :: proc() -> (res: Eq2_Qst_Row, digest: u64) {
	rng := eq2_rng_init(0x2222_4444)
	true_key: u16 = 13
	true_mask := qst2.walsh_code(true_key, 64, 1)[0]

	p_skip: qst2.Parity(64, 1)
	p_eager: qst2.Parity(64, 1)
	pol_s := qst2.Policy{fixed = 0, eager = false}
	pol_e := qst2.Policy{fixed = 0, eager = true}

	obs_buf: u64 = 0
	ok_cnt, tot_cnt := 0, 0
	w_exec, w_skip: u32 = 0, 0
	mm := 0

	for tick in 0 ..< 512 {
		addr := u8(eq2_rng_range(&rng, 64))
		bit := u64(1) << addr
		true_y := u8((true_mask >> addr) & 1)
		obs_y := true_y ~ (1 if eq2_rng_range(&rng, 100) < 5 else 0)
		// Pre-observation prediction from live QST-V2
		if p_skip.started {
			pred := u8((p_skip.code[0] >> addr) & 1)
			if pred == true_y { ok_cnt += 1 }
			tot_cnt += 1
		}
		// Accumulate ONLY single observed bit into buffer (NEVER peeking at true_mask!)
		obs_buf = (obs_buf & ~bit) | (u64(obs_y) << addr)
		if (tick & 63) == 63 {
			k1, w1 := qst2.parity_step(&p_skip, pol_s, [1]u64{obs_buf})
			k2, w2 := qst2.parity_step(&p_eager, pol_e, [1]u64{obs_buf})
			w_exec += w1
			if w2 > w1 { w_skip += (w2 - w1) }
			if k1 != k2 { mm += 1 }
		}
	}
	res = Eq2_Qst_Row{
		acc_pct    = (ok_cnt * 100) / max(tot_cnt, 1),
		whts_exec  = w_exec,
		whts_skip  = w_skip,
		skip_pct   = int((w_skip * 100) / max(w_exec + w_skip, 1)),
		mismatches = mm,
	}
	digest = eq2_mix64(u64(res.acc_pct * 1000 + res.skip_pct), u64(res.mismatches))
	return res, digest
}

// R4: Observable-Only DENDRITE lesion test (ZERO access to hidden true_y inside trust estimator!)
eq2_run_observable_dendrite :: proc() -> (rep: Eq2_Habitats_Row, digest: u64) {
	rng := eq2_rng_init(0xD3D3_0002)
	// 4 peers observe the same stream; peer 2 becomes corrupted during ticks 128..384.
	// Learner sees ONLY peer hints and the peer-median consensus (NO true_y!).
	fixed_ok, adapt_ok, total := 0, 0, 0
	trust := [4]i16{8, 8, 8, 8}
	active := [4]bool{true, true, true, true}

	for tick in 0 ..< 512 {
		true_y := u8(eq2_rng_range(&rng, 2))
		hints: [4]u8
		for p in 0 ..< 4 {
			corrupt := (p == 2 && tick >= 128 && tick < 384)
			hints[p] = true_y ~ (1 if corrupt else 0)
		}
		// Observable consensus across currently active peers (ZERO true_y!)
		ones := 0
		act_cnt := 0
		for p in 0 ..< 4 {
			if active[p] {
				act_cnt += 1
				if hints[p] == 1 { ones += 1 }
			}
		}
		cons: u8 = 1 if (ones * 2 >= max(act_cnt, 1)) else 0
		// Fixed: unweighted average over all 4 peers including corrupted peer 2
		all_ones := int(hints[0]) + int(hints[1]) + int(hints[2]) + int(hints[3])
		fixed_pred: u8 = 1 if (all_ones >= 2) else 0
		if fixed_pred == true_y { fixed_ok += 1 }
		if cons == true_y { adapt_ok += 1 }
		// Update observable peer trust STRICTLY by agreement with consensus (never true_y!)
		for p in 0 ..< 4 {
			if active[p] {
				if hints[p] == cons {
					trust[p] = min(10, trust[p] + 1)
				} else {
					trust[p] -= 2
					if trust[p] <= 2 {
						active[p] = false
						rep.dend_pruned += 1
					}
				}
			} else if (tick & 31) == 0 && hints[p] == cons {
				active[p] = true
				trust[p] = 5
				rep.dend_reconnected += 1
			}
		}
		total += 1
	}
	rep.dend_fixed_acc_pct = (fixed_ok * 100) / total
	rep.dend_adapt_acc_pct = (adapt_ok * 100) / total
	digest = eq2_mix64(u64(rep.dend_adapt_acc_pct * 100 + rep.dend_pruned), u64(rep.dend_reconnected))
	return rep, digest
}

// R6: Genuine 16-config multidimensional Forge Pareto sweep
eq2_run_forge_pareto :: proc(rows_out: ^[16]Eq2_Forge_Row) -> (digest: u64) {
	digest = 0xCBF2_9CE4_8422_2325
	a_vals := [4]i16{1, 2, 3, 4}
	th_vals := [4]i16{4, 6, 8, 12}
	idx := 0
	for ai in 0 ..< 4 {
		for ti in 0 ..< 4 {
			a_g := a_vals[ai]
			th := th_vals[ti]
			tot_ok, tot_n, d_ok, d_n, kw, sk, fm := 0, 0, 0, 0, 0, 0, 0
			for seed in 0 ..< 16 {
				rng := eq2_rng_init(u64(0xF600 + seed * 31))
				law_a := eq2_rng_u64(&rng)
				law_b := ~law_a
				law_d := law_a
				st := Eq2_Seed_State{k_lut = law_a, h_lut = law_b, enabled = true}
				lst.lst_cell_init(&st.cell, .SELECTIVE)
				lst.lst_load_crystal(&st.cell, law_a, ~u64(0))
				for tick in 0 ..< 512 {
					ph := tick / 128
					law := law_a
					noise: u64 = 5
					if ph == 1 { law = law_b; noise = 25 }
					else if ph == 2 { law = law_a; noise = 5 }
					else if ph == 3 {
						if (tick & 7) == 0 { law_d ~= (u64(1) << u8((tick / 8) & 63)) }
						law = law_d
					}
					addr := u8(eq2_rng_range(&rng, 64))
					ty := u8((law >> addr) & 1)
					oy := ty ~ (1 if eq2_rng_range(&rng, 100) < noise else 0)
					p_out, w, e, m := eq2_seed_step(&st, addr, oy, a_g, 1, th, max(2, th / 2), true)
					if p_out == ty {
						tot_ok += 1
						if ph == 3 { d_ok += 1 }
					}
					tot_n += 1
					if ph == 3 { d_n += 1 }
					kw += w
					if e == 0 { sk += 1 }
					if m && ph == 1 { fm += 1 }
				}
			}
			rows_out[idx] = Eq2_Forge_Row{
				name        = "a_th", // formatted cleanly in main.odin
				acc_pct     = (tot_ok * 100) / tot_n,
				k_writes    = kw,
				skipped     = sk,
				false_melts = fm,
				drift_pct   = (d_ok * 100) / d_n,
				pareto      = "DOMINATED",
			}
			idx += 1
		}
	}
	// Mark genuine Pareto-nondominated configs over (max acc, min false_melts, max skipped)
	for i in 0 ..< 16 {
		dom := false
		for j in 0 ..< 16 {
			if i == j { continue }
			a := rows_out[i]
			b := rows_out[j]
			if b.acc_pct >= a.acc_pct && b.false_melts <= a.false_melts && b.skipped >= a.skipped &&
			   (b.acc_pct > a.acc_pct || b.false_melts < a.false_melts || b.skipped > a.skipped) {
				dom = true
				break
			}
		}
		if !dom { rows_out[i].pareto = "PARETO_FRONT" }
		digest = eq2_mix64(digest, u64(rows_out[i].acc_pct * 1000 + rows_out[i].false_melts))
	}
	return digest
}
