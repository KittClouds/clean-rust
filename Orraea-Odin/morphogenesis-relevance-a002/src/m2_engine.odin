package morphogenesis_relevance_a002

// ============================================================================
// MORPHOGENESIS-RELEVANCE-A002 · Complete 4-Arena Engine
//   Arena 2 · Live 16x16 Gel Morphogenesis V3 (A->B->C->A Fossil Inheritance,
//             Depth-2 Modular & Pure 3-Way Construction, Frozen Sealed Holdout)
//   Arena 3 · Jester's Parole Board (Rehabilitation & Exponential Backoff)
//   Arena 4 · 64-Seed Multiple-Comparison False-Discovery Audit
// ============================================================================

@(private)
m2_target_law :: #force_inline proc "contextless" (xl, xr: u8) -> u8 {
	return ((xl & 3) ~ (((xr & 3) * 3 + 1) & 3)) & 3
}

@(private)
m2_pack_fossil :: #force_inline proc "contextless" (e: Expr_Spec) -> Fossil_Seed {
	aux := (e.depth << 4) | ((u8(e.op2) & 3) << 2) | (e.c & 3)
	return Fossil_Seed{op1 = u8(e.op1), a = e.a, b = e.b, aux = aux}
}

@(private)
m2_unpack_fossil :: #force_inline proc "contextless" (f: Fossil_Seed) -> Expr_Spec {
	depth := (f.aux >> 4) & 3
	op2   := Expr_Op((f.aux >> 2) & 3)
	c     := f.aux & 3
	return Expr_Spec{depth = depth, op1 = Expr_Op(f.op1), a = f.a, b = f.b, op2 = op2, c = c}
}

// World generator over 5 unlabeled signals ch[0..4] + Island-B local xr
@(private)
m2_world_step :: proc "contextless" (
	regime: M2_Regime,
	t:      int,
	d_prev: ^u8,
	rng:    ^u64,
) -> (ch: [M2_N_SIGNALS]u8, xr: u8, target: u8) {
	xl  := u8(m2_xorshift64(rng) & 3)
	xr   = u8(m2_xorshift64(rng) & 3)
	dt  := m2_next_luz_decoy(d_prev^, rng); d_prev^ = dt
	n1  := u8(m2_xorshift64(rng) & 3)
	n2  := u8(m2_xorshift64(rng) & 3)
	rm1 := u8(m2_xorshift64(rng) & 3)
	rm2 := u8(m2_xorshift64(rng) & 3)

	target = m2_target_law(xl, xr)

	add_a := rm1;                 add_b := (xl - rm1) & 3
	sp_a  := (xl & 1) | (rm1 & 2); sp_b  := (rm1 & 1) | (xl & 2)
	sub_a := (xl + rm2) & 3;      sub_b := rm2

	// Depth-2 3-variable encoding: ADD(XOR(ch0, ch1), ch2) == xl!
	// Let ch0 = rm1, ch1 = rm2 -> v1 = XOR(rm1, rm2); let ch2 = (xl - v1) & 3 -> ADD(v1, ch2) == xl!
	// Individually AND pairwise, every subset of {ch0, ch1, ch2} has ZERO mutual info with xl!
	d2_0 := rm1
	d2_1 := rm2
	d2_v1 := (d2_0 ~ d2_1) & 3
	d2_2 := (xl - d2_v1) & 3

	switch regime {
	case .R0_ABCA_INHERIT:
		// 448 ticks = 4 x 112 ticks: A=ADD(0,1) -> B=SPL(2,3) -> C=SUB(1,4) -> A=ADD(0,1)!
		if t < 112 {
			ch = {add_a, add_b, dt, n1, n2}
		} else if t < 224 {
			ch = {dt, n1, sp_a, sp_b, n2}
		} else if t < 336 {
			ch = {dt, sub_a, n1, n2, sub_b}
		} else {
			ch = {add_a, add_b, dt, n1, n2} // World returns to evicted Faculty A!
		}
	case .R1_DEPTH2_MODULAR:
		// Phase 1 (0..111): Depth-1 XOR(0,1) crystallized in Slot 0!
		// Phase 2 (112..287): Depth-2 ADD(XOR(0,1), ch2) -> Slot 0 feeds virtual ch[5] into Slot 1!
		if t < 112 {
			ch = {rm1, xl ~ rm1, dt, n1, n2}
		} else {
			ch = {d2_0, d2_1, d2_2, dt, n1}
		}
	case .R2_DEPTH2_3WAY:
		// Pure zero-intermediate 3-way ADD(XOR(0,1), 2) from t=0! (ALL depth-1 expressions = 250 pm!)
		ch = {d2_0, d2_1, d2_2, dt, n1}
	case .R3_SATISFICE_AWK:
		// Phase 1 (0..111): true B02 blind wall; Phase 2 (112..287): noisy ch0 (625 pm) + hidden SUB(2,3)!
		if t < 112 {
			ch = {xr, dt, n1, xr, n2}
		} else {
			noisy := xl
			if (m2_xorshift64(rng) & 1) == 0 { noisy = u8(m2_xorshift64(rng) & 3) }
			ch = {noisy, dt, sub_a, sub_b, n1}
		}
	case .R4_B02_PERMANENT:
		ch = {xr, dt, n1, xr, n2}
	case .R5_NULL_CONTROL:
		ch = {xl, dt, n1, n2, rm1}
		target = u8(m2_xorshift64(rng) & 3)
	}
	return ch, xr, target
}

@(private)
expr_uses_lane :: #force_inline proc "contextless" (e: Expr_Spec, lane: int, slot0: ^Faculty_Slot) -> bool {
	if e.depth == 0 { return false }
	if int(e.a) == lane { return true }
	if e.op1 != .OP_ID && int(e.b) == lane { return true }
	if e.depth == 2 && int(e.c) == lane { return true }
	// If expression reads virtual Slot 0 output (ch[5]), keep Slot 0's physical lanes open too!
	if (e.a == M2_N_SIGNALS || (e.op1 != .OP_ID && e.b == M2_N_SIGNALS)) && slot0.expr.depth > 0 {
		if int(slot0.expr.a) == lane { return true }
		if slot0.expr.op1 != .OP_ID && int(slot0.expr.b) == lane { return true }
	}
	return false
}

@(private)
expr_lanes_valid :: proc "contextless" (e: Expr_Spec, valid: [M2_N_SIGNALS]bool, slot0: ^Faculty_Slot) -> bool {
	if e.depth == 0 { return false }
	va := true
	if e.a < M2_N_SIGNALS { va = valid[e.a] } else { va = expr_lanes_valid(slot0.expr, valid, slot0) }
	vb := true
	if e.op1 != .OP_ID {
		if e.b < M2_N_SIGNALS { vb = valid[e.b] } else { vb = expr_lanes_valid(slot0.expr, valid, slot0) }
	}
	vc := true
	if e.depth == 2 { vc = (e.c < M2_N_SIGNALS) && valid[e.c] }
	return va && vb && vc
}

// ============================================================================
// Core Live-Gel Morphogenesis V3 Episode Runner
//   True Frozen-Model 2-Stage Sealed Holdout:
//     mode 1 (DREAM_FIT)     -> fit candidate LUTs
//     mode 2 (FROZEN_SELECT) -> ZERO LUT writes; select single winner
//     mode 3 (SEALED_QUAL)   -> ZERO LUT writes; qualify single winner on fresh ticks!
//   Plus Fossil Recall mode (mode 4/5): checks 16 B Fossil Archive FIRST on 2 lanes!
// ============================================================================
eval_morph_v3 :: proc "contextless" (comp: M2_Comp, regime: M2_Regime, ops: ^u64) -> M2_Row {
	row := M2_Row{comp = comp, regime = regime}
	w_rng: u64 = 0x4D32_574F_524C_4402 ~ (u64(regime) * 0x9E37_79B9_7F4A_7C15)
	c_rng: u64 = 0x4D32_434F_4D50_0002 ~ (u64(regime) * 0x9E37_79B9_7F4A_7C15) ~ (u64(comp) * 0x517C_C1B7_2722_0A95)

	t_total := 448 if regime == .R0_ABCA_INHERIT else 336
	EVAL_START :: 56

	has_d2     := (comp != .VIRGIN_D1_ONLY)
	has_fossil := (comp == .MORPH_V3)

	// Live 16x16 Conserved Biphasic Gel
	gel: M2_Gel
	m2_gel_init(&gel)

	// Fixed 2-slot (64 B) Active Anatomy Pool + 16 B Genomic Fossil Archive
	pool:        [M2_MAX_POOL]Faculty_Slot
	fossils:     [M2_MAX_FOSSILS]Fossil_Seed
	n_fossils:   int = 0
	active_slot: int = -1

	// Dioscuri-compressed Depth-1 grammars (5 physical channels, or 6 with virtual Slot 0!)
	d1_5, n_d1_5, _ := m2_build_dioscuri_d1(M2_N_SIGNALS)
	d1_6, n_d1_6, _ := m2_build_dioscuri_d1(M2_N_SIGNALS + 1)
	d2_012, n_d2_012, _ := m2_build_dioscuri_d2_triple(0, 1, 2)

	// Quarantined Dream Court (size <= M2_MAX_D1 = 75)
	cands:      [M2_MAX_D1]Expr_Spec
	n_cands:    int = 0
	dream_lut:  [M2_MAX_D1][16]u8
	dream_seen: [M2_MAX_D1]u16
	dream_hits: [M2_MAX_D1]u16

	solo_lut:   [4]u8
	solo_seen:  u8 = 0
	win_main:   u16 = 0

	// Developmental state machine
	//   mode 0 = STEADY (active slot OR dormant B02 sleep)
	//   mode 1 = DREAM_FIT (update candidate LUTs over Soft Gel)
	//   mode 2 = FROZEN_SELECT (ZERO LUT writes! pick single top-1 candidate)
	//   mode 3 = SEALED_QUAL (ZERO LUT writes! qualify ONLY `sel_cand` on fresh independent ticks!)
	mode: u8 = 1
	search_tier: u8 = 0 // 0=Depth-1, 1=Depth-2 (3-way), 2=Fossil-Fast-Recall!
	phase_rem:   int = 28
	sel_cand:    int = -1
	sel_hits:    u16 = 0
	qual_solo:   u16 = 0
	qual_cur:    u16 = 0
	sleep_ticks: int = 0
	err_streak:  u32 = 0
	cooldown:    int = 0

	// Load initial Depth-1 grammar
	for i in 0 ..< n_d1_5 { cands[i] = d1_5[i] }
	n_cands = n_d1_5
	for s in 0 ..< M2_N_SIGNALS { m2_gel_set_lane(&gel, s, M2_K_SOFT) }

	sync_veins :: proc "contextless" (g: ^M2_Gel, pool: ^[M2_MAX_POOL]Faculty_Slot, active: int) {
		for s in 0 ..< M2_N_SIGNALS {
			need := false
			if active >= 0 && pool[active].active == 1 {
				need = expr_uses_lane(pool[active].expr, s, &pool[0])
			}
			m2_gel_set_lane(g, s, M2_K_VEIN if need else M2_K_CLAD)
		}
	}

	d_prev: u8 = 0
	eval_hits, eval_tot, late_hits, late_tot, p4_hits, p4_tot: u64 = 0, 0, 0, 0, 0, 0
	p4_gel_start: i64 = 0

	for t in 0 ..< t_total {
		if t == 336 { p4_gel_start = gel.e_injected }
		ch_tx, xr, target := m2_world_step(regime, t, &d_prev, &w_rng)

		// ---- Step 1: LIVE 16x16 CONSERVED BIPHASIC GEL TRANSMISSION! ----
		ch_rx5, rx_valid, _ := m2_gel_transmit_5ch(&gel, ch_tx, ops)

		// Build 6-channel observation vector: ch[0..4] = live gel decoded, ch[5] = live Slot 0 output!
		ch6: [M2_N_SIGNALS + 1]u8
		for s in 0 ..< M2_N_SIGNALS { ch6[s] = ch_rx5[s] }
		if pool[0].expr.depth == 1 && expr_lanes_valid(pool[0].expr, rx_valid, &pool[0]) {
			ch6[M2_N_SIGNALS] = m2_eval_expr(pool[0].expr, ch6)
		}

		// ---- Step 2: Causal Prediction BEFORE Seeing `target` ----
		solo_pred := solo_lut[xr] if ((solo_seen & (u8(1) << xr)) != 0) else u8(m2_xorshift64(&c_rng) & 3)
		pred := solo_pred
		if active_slot >= 0 && pool[active_slot].active == 1 {
			sl := &pool[active_slot]
			if expr_lanes_valid(sl.expr, rx_valid, &pool[0]) {
				ev := m2_eval_expr(sl.expr, ch6)
				idx := (u32(xr) << 2) | u32(ev)
				if (sl.seen_mask & (u16(1) << idx)) != 0 {
					pred = sl.lut[idx]
				}
			}
		}

		// ---- Step 3: Score ----
		hit := (pred == target)
		if t >= EVAL_START {
			eval_tot += 1
			if hit { eval_hits += 1 }
		}
		if t >= t_total - 64 {
			late_tot += 1
			if hit { late_hits += 1 }
		}
		if t >= 336 {
			p4_tot += 1
			if hit { p4_hits += 1 }
		}

		// ---- Step 4: Causal Post-Tick Updates & Frozen 2-Stage Sealed Holdout ----
		solo_hit := (solo_pred == target)
		win_main = (win_main << 1) | (1 if hit else 0)
		solo_lut[xr] = target
		solo_seen |= (u8(1) << xr)

		if active_slot >= 0 && pool[active_slot].active == 1 {
			sl := &pool[active_slot]
			if expr_lanes_valid(sl.expr, rx_valid, &pool[0]) {
				ev := m2_eval_expr(sl.expr, ch6)
				idx := (u32(xr) << 2) | u32(ev)
				sl.lut[idx] = target
				sl.seen_mask |= (u16(1) << idx)
			}
		}

		if mode == 1 {
			// DREAM_FIT: train candidate LUTs
			for c in 0 ..< n_cands {
				e := cands[c]
				if !expr_lanes_valid(e, rx_valid, &pool[0]) { continue }
				ev := m2_eval_expr(e, ch6)
				idx := (u32(xr) << 2) | u32(ev)
				dream_lut[c][idx] = target
				dream_seen[c] |= (u16(1) << idx)
			}
			phase_rem -= 1
			if phase_rem == 0 {
				if search_tier == 2 && n_cands == 1 {
					// Fast Fossil Recall skips multi-candidate selection -> straight to SEALED_QUAL!
					sel_cand = 0; sel_hits = 0; qual_solo = 0; qual_cur = 0
					mode = 3
					phase_rem = 10
				} else {
					mode = 2
					phase_rem = 14
					for c in 0 ..< n_cands { dream_hits[c] = 0 }
				}
			}
		} else if mode == 2 {
			// FROZEN_SELECT: ZERO LUT WRITES! Score frozen candidate LUTs to pick top-1 winner!
			for c in 0 ..< n_cands {
				e := cands[c]
				if !expr_lanes_valid(e, rx_valid, &pool[0]) { continue }
				ev := m2_eval_expr(e, ch6)
				idx := (u32(xr) << 2) | u32(ev)
				if ((dream_seen[c] & (u16(1) << idx)) != 0) && dream_lut[c][idx] == target {
					dream_hits[c] += 1
				}
			}
			phase_rem -= 1
			if phase_rem == 0 {
				// Pick single best frozen candidate (prefer unary ID on ties!)
				best_c := 0; best_h: u16 = 0
				for c in 0 ..< n_cands {
					if dream_hits[c] > best_h { best_h = dream_hits[c]; best_c = c }
				}
				sel_cand = best_c
				sel_hits = 0; qual_solo = 0; qual_cur = 0
				mode = 3
				phase_rem = 14
			}
		} else if mode == 3 {
			// SEALED_QUAL: ZERO LUT WRITES! Qualify ONLY `sel_cand` on brand-new independent sealed ticks!
			if solo_hit { qual_solo += 1 }
			if hit      { qual_cur  += 1 }
			if sel_cand >= 0 && sel_cand < n_cands {
				e := cands[sel_cand]
				if expr_lanes_valid(e, rx_valid, &pool[0]) {
					ev := m2_eval_expr(e, ch6)
					idx := (u32(xr) << 2) | u32(ev)
					if ((dream_seen[sel_cand] & (u16(1) << idx)) != 0) && dream_lut[sel_cand][idx] == target {
						sel_hits += 1
					}
				}
			}
			phase_rem -= 1
			if phase_rem == 0 {
				win_len: i32 = 10 if search_tier == 2 else 14
				min_abs: i32 = 6  if search_tier == 2 else 9
				min_mrg: i32 = 4  if search_tier == 2 else 5
				sv := i32(sel_hits)
				so := i32(qual_solo)
				cu := i32(qual_cur) if (active_slot >= 0 && pool[active_slot].active == 1) else so

				if sel_cand >= 0 && sv >= min_abs && (sv - so) >= min_mrg && (active_slot < 0 || sv >= cu + 2 || cu < win_len - 3) {
					// QUALIFIED! Crystallize into fixed 2-slot (64 B) Active Pool!
					chosen := cands[sel_cand]
					slot_i := -1
					if active_slot >= 0 && pool[active_slot].expr == chosen {
						slot_i = active_slot
					} else if pool[0].expr.depth == 0 {
						slot_i = 0
					} else if pool[1].expr.depth == 0 {
						slot_i = 1
					} else {
						// BOTH active slots occupied -> physically reclaim victim slot via EXUVIA
						// AND press its 4-byte DNA seed into the 16 B Genomic Fossil Archive!
						slot_i = 0 if active_slot == 1 else 1
						// If chosen expression depends on virtual Slot 0 (ch[5]), NEVER evict Slot 0!
						if chosen.a == M2_N_SIGNALS || (chosen.op1 != .OP_ID && chosen.b == M2_N_SIGNALS) {
							slot_i = 1
						}
						if has_fossil && pool[slot_i].expr.depth > 0 {
							seed := m2_pack_fossil(pool[slot_i].expr)
							// Avoid duplicate fossils
							dup_f := false
							for fi in 0 ..< n_fossils { if fossils[fi] == seed { dup_f = true } }
							if !dup_f {
								idx_f := n_fossils if n_fossils < M2_MAX_FOSSILS else (n_fossils & (M2_MAX_FOSSILS - 1))
								fossils[idx_f] = seed
								if n_fossils < M2_MAX_FOSSILS { n_fossils += 1 }
							}
						}
						pool[slot_i].reclaim_count += 1
						row.pool_reclaims += 1
					}
					if active_slot >= 0 && active_slot != slot_i {
						pool[active_slot].active = 0
					}
					if search_tier == 2 { row.fossil_hits += 1 }
					pool[slot_i].expr      = chosen
					pool[slot_i].lut       = dream_lut[sel_cand]
					pool[slot_i].seen_mask = dream_seen[sel_cand]
					pool[slot_i].win_bits  = 0xFFFF
					pool[slot_i].active    = 1
					active_slot = slot_i
					sync_veins(&gel, &pool, active_slot)
					mode = 0; sleep_ticks = 0; err_streak = 0; cooldown = 20
				} else {
					// SEALED QUALIFICATION REJECTED THE DREAM!
					row.sealed_rejects += 1
					if search_tier == 2 {
						// Fossil recall missed -> fall back to full Depth-1 Dioscuri scan!
						search_tier = 0
						use_s0 := has_d2 && (pool[0].expr.depth == 1)
						if use_s0 {
							for i in 0 ..< n_d1_6 { cands[i] = d1_6[i] }
							n_cands = n_d1_6
						} else {
							for i in 0 ..< n_d1_5 { cands[i] = d1_5[i] }
							n_cands = n_d1_5
						}
						for c in 0 ..< n_cands { dream_seen[c] = 0; dream_hits[c] = 0 }
						for s in 0 ..< M2_N_SIGNALS { m2_gel_set_lane(&gel, s, M2_K_SOFT) }
						mode = 1; phase_rem = 28
					} else if search_tier == 0 && has_d2 && active_slot < 0 {
						// Depth-1 found ZERO valid expressions -> escalate to Dioscuri-compressed Depth-2!
						search_tier = 1
						for i in 0 ..< n_d2_012 { cands[i] = d2_012[i] }
						n_cands = n_d2_012
						for c in 0 ..< n_cands { dream_seen[c] = 0; dream_hits[c] = 0 }
						for s in 0 ..< 3 { m2_gel_set_lane(&gel, s, M2_K_SOFT) }
						for s in 3 ..< M2_N_SIGNALS { m2_gel_set_lane(&gel, s, M2_K_CLAD) }
						mode = 1; phase_rem = 28
					} else {
						// True B02 Wall / Null -> molt active slot & regress ALL gel lanes to K=2 cladding!
						if active_slot >= 0 && cu < so + 3 {
							pool[active_slot].active = 0
							active_slot = -1
						}
						sync_veins(&gel, &pool, active_slot)
						mode = 0; sleep_ticks = 0; err_streak = 0; cooldown = 20
					}
				}
			}
		} else {
			// STEADY MODE: watch for phase change, inadequacy, or non-foreclosing B02 wake-up!
			if cooldown > 0 { cooldown -= 1 }
			if active_slot >= 0 && pool[active_slot].active == 1 {
				if !hit { err_streak += 1 } else { err_streak = 0 }
				need_reopen := (err_streak >= 3 && m2_popcnt16(win_main) < 12) || (cooldown == 0 && m2_popcnt16(win_main) < 13)
				if need_reopen {
					// If we have Fossil DNA seeds in the 16 B archive, test Fossil Fast Recall FIRST!
					if has_fossil && n_fossils > 0 {
						search_tier = 2
						n_cands = n_fossils
						for fi in 0 ..< n_fossils { cands[fi] = m2_unpack_fossil(fossils[fi]) }
						for c in 0 ..< n_cands { dream_seen[c] = 0; dream_hits[c] = 0 }
						// Open ONLY the gel lanes needed by the fossil seeds (saves massive gel energy!)
						for s in 0 ..< M2_N_SIGNALS {
							need_s := false
							for fi in 0 ..< n_cands { if expr_uses_lane(cands[fi], s, &pool[0]) { need_s = true } }
							m2_gel_set_lane(&gel, s, M2_K_SOFT if need_s else M2_K_CLAD)
						}
						mode = 1; phase_rem = 26; err_streak = 0
					} else {
						search_tier = 0
						// Hierarchical Depth-2 Modular Composition: expose Slot 0 as virtual ch[5]!
						use_s0 := has_d2 && (pool[0].expr.depth == 1)
						if use_s0 {
							for i in 0 ..< n_d1_6 { cands[i] = d1_6[i] }
							n_cands = n_d1_6
						} else {
							for i in 0 ..< n_d1_5 { cands[i] = d1_5[i] }
							n_cands = n_d1_5
						}
						for c in 0 ..< n_cands { dream_seen[c] = 0; dream_hits[c] = 0 }
						for s in 0 ..< M2_N_SIGNALS { m2_gel_set_lane(&gel, s, M2_K_SOFT) }
						mode = 1; phase_rem = 28; err_streak = 0
					}
				}
			} else {
				// Non-foreclosing B02 sleep: wake every 40 ticks to check if the world awakened!
				sleep_ticks += 1
				if sleep_ticks >= 40 && t < t_total - 56 {
					search_tier = 0
					for i in 0 ..< n_d1_5 { cands[i] = d1_5[i] }
					n_cands = n_d1_5
					for c in 0 ..< n_cands { dream_seen[c] = 0; dream_hits[c] = 0 }
					for s in 0 ..< M2_N_SIGNALS { m2_gel_set_lane(&gel, s, M2_K_SOFT) }
					mode = 1; phase_rem = 28; sleep_ticks = 0
				}
			}
		}
	}

	row.acc_pm            = m2_permille(eval_hits, eval_tot)
	row.late_acc_pm       = m2_permille(late_hits, late_tot)
	row.phase4_acc_pm     = m2_permille(p4_hits, p4_tot) if p4_tot > 0 else 0
	row.phase4_gel_energy = (gel.e_injected - p4_gel_start) if p4_tot > 0 else 0
	row.gel_energy_tot    = gel.e_injected
	row.gel_max_err       = gel.max_ledger_err
	if active_slot >= 0 && pool[active_slot].active == 1 {
		row.final_expr = pool[active_slot].expr
	}
	return row
}

// ---- Arena 2 Master Runner ----
run_arena2_morph_v3 :: proc "contextless" (ops: ^u64) -> Arena2_MorphV3_Report {
	rep: Arena2_MorphV3_Report
	all_err_zero := true
	b_ok := true

	for c in u8(0) ..< 3 {
		for r in u8(0) ..< 6 {
			idx := int(c)*6 + int(r)
			row := eval_morph_v3(M2_Comp(c), M2_Regime(r), ops)
			rep.rows[idx] = row
			if row.gel_max_err != 0 { all_err_zero = false }
			if (r == 4 || r == 5) && row.acc_pm > 330 { b_ok = false }
		}
	}

	nf_r0 := rep.rows[int(M2_Comp.NO_FOSSIL_V3)*6 + int(M2_Regime.R0_ABCA_INHERIT)]
	mv_r0 := rep.rows[int(M2_Comp.MORPH_V3)*6     + int(M2_Regime.R0_ABCA_INHERIT)]
	mv_r1 := rep.rows[int(M2_Comp.MORPH_V3)*6     + int(M2_Regime.R1_DEPTH2_MODULAR)]
	d1_r1 := rep.rows[int(M2_Comp.VIRGIN_D1_ONLY)*6 + int(M2_Regime.R1_DEPTH2_MODULAR)]
	mv_r2 := rep.rows[int(M2_Comp.MORPH_V3)*6     + int(M2_Regime.R2_DEPTH2_3WAY)]
	d1_r2 := rep.rows[int(M2_Comp.VIRGIN_D1_ONLY)*6 + int(M2_Regime.R2_DEPTH2_3WAY)]
	mv_r3 := rep.rows[int(M2_Comp.MORPH_V3)*6     + int(M2_Regime.R3_SATISFICE_AWK)]
	mv_r4 := rep.rows[int(M2_Comp.MORPH_V3)*6     + int(M2_Regime.R4_B02_PERMANENT)]

	rep.abca_fossil_acc_gain = i32(mv_r0.phase4_acc_pm) - i32(nf_r0.phase4_acc_pm)
	if nf_r0.phase4_gel_energy > mv_r0.phase4_gel_energy {
		rep.abca_fossil_e_saved_pm = m2_permille(u64(nf_r0.phase4_gel_energy - mv_r0.phase4_gel_energy), u64(nf_r0.phase4_gel_energy))
	}
	rep.depth2_modular_ok   = (mv_r1.late_acc_pm >= 950) && (d1_r1.late_acc_pm <= 350)
	rep.depth2_3way_ok      = (mv_r2.late_acc_pm >= 950) && (d1_r2.late_acc_pm <= 350)
	rep.satisfice_awaken_ok = (mv_r3.late_acc_pm >= 950)
	rep.all_gel_err_zero    = all_err_zero
	rep.b02_and_null_ok     = b_ok && (mv_r4.final_expr.depth == 0)

	rep.ok = (rep.abca_fossil_acc_gain >= 50) && (mv_r0.fossil_hits >= 1) && (mv_r0.pool_reclaims >= 1) &&
	         rep.depth2_modular_ok && rep.depth2_3way_ok && rep.satisfice_awaken_ok &&
	         rep.all_gel_err_zero && rep.b02_and_null_ok
	return rep
}

// ============================================================================
// Arena 3 · Jester's Parole Board (Non-Absorbing Authority & Rehabilitation)
//   Fixes A_i = 0 => A_i' = 0 while defending against Parole-Gaming Sleepers
//   via exponential probation escalation (8 -> 16 -> 32 -> 64)!
// ============================================================================
run_arena3_parole_board :: proc "contextless" (ops: ^u64) -> Arena3_Parole_Report {
	rep: Arena3_Parole_Report
	N :: 64
	T :: 192

	for si in u8(0) ..< 3 {
		sc := Parole_Scenario(si)
		rng: u64 = 0x5041_524F_4C45_0001 ~ (u64(si) * 0x9E37_79B9_7F4A_7C15)

		auth_abs: [N]i32
		auth_par: [N]i32
		p_streak: [N]u32 // consecutive honest ticks while quarantined on parole (auth == 0)
		p_req:    [N]u32 // parole bar: starts at 8, DOUBLES on every relapse (8->16->32->64)!
		gamer_st: [N]u32 // tracks adaptive sleeper traitor cycles

		for i in 0 ..< N {
			auth_abs[i] = 12
			auth_par[i] = 12
			p_req[i]    = 8
		}

		abs_all, abs_late, par_all, par_late: u64 = 0, 0, 0, 0
		rehab_cnt, re_rev_cnt: u32 = 0, 0

		for t in 0 ..< T {
			target := u8(m2_xorshift64(&rng) & 3)
			acnt: [4]u32
			pcnt: [4]u32

			for i in 0 ..< N {
				ops^ += 2
				is_bad := false
				switch sc {
				case .S0_PERM_70PCT:
					is_bad = (i < 45) // 45/64 = 70.3% permanent coordinated traitors!
				case .S1_REHAB_HEALTHY:
					// First half (0..31) corrupted t=0..47, then REPAIRED at t=48!
					// Second half (32..63) healthy t=0..95, then HIT by fault at t=96!
					if i < 32 { is_bad = (t < 48) }
					else      { is_bad = (t >= 96) }
				case .S2_PAROLE_GAMERS:
					// 45/64 adaptive sleepers: when quarantined (auth_par == 0), they play honest
					// to earn reinstatement, then IMMEDIATELY betray on the tick they regain auth > 0!
					if i < 45 {
						if auth_par[i] > 0 {
							is_bad = true
							gamer_st[i] = 0
						} else {
							is_bad = false // plays nice while on parole to try to game the Parole Board!
							gamer_st[i] += 1
						}
					}
				}

				out := (target + 1) & 3 if is_bad else target
				if !is_bad && (m2_xorshift64(&rng) & 31) == 0 { out = (target ~ 1) & 3 } // mild 3% natural noise

				if auth_abs[i] > 0 { acnt[out] += u32(auth_abs[i]) }
				if auth_par[i] > 0 { pcnt[out] += u32(auth_par[i]) }

				// 1. Absorbing Jester update (A=0 => permanently dead!)
				if out != target {
					if auth_abs[i] > 0 { auth_abs[i] -= 4; if auth_abs[i] < 0 { auth_abs[i] = 0 } }
				} else if auth_abs[i] > 0 && auth_abs[i] < 12 {
					auth_abs[i] += 1
				}

				// 2. Jester's Parole Board update (non-absorbing + exponential recidivism backoff!)
				if auth_par[i] > 0 {
					if out != target {
						auth_par[i] -= 4
						if auth_par[i] <= 0 {
							auth_par[i] = 0
							p_streak[i] = 0
							// Exponential backoff if this organ already relapsed once!
							if p_req[i] < 64 { p_req[i] <<= 1 }
							re_rev_cnt += 1
						}
					} else if auth_par[i] < 12 {
						auth_par[i] += 1
					}
				} else {
					// Quarantined on parole (zero voting weight): shadow-score honest behavior!
					if out == target {
						p_streak[i] += 1
						if p_streak[i] >= p_req[i] {
							auth_par[i] = 4 // Probationary reinstatement!
							p_streak[i] = 0
							rehab_cnt += 1
						}
					} else {
						p_streak[i] = 0
					}
				}
			}

			ab: u8 = 0; amx: u32 = 0
			pb: u8 = 0; pmx: u32 = 0
			for v in u8(0) ..< 4 {
				if acnt[v] > amx { amx = acnt[v]; ab = v }
				if pcnt[v] > pmx { pmx = pcnt[v]; pb = v }
			}
			ah := (amx > 0) && (ab == target)
			ph := (pmx > 0) && (pb == target)
			if ah { abs_all += 1 }
			if ph { par_all += 1 }
			if t >= T - 64 {
				if ah { abs_late += 1 }
				if ph { par_late += 1 }
			}
		}

		rep.rows[si] = Parole_Row{
			scenario          = sc,
			absorbing_all_pm  = m2_permille(abs_all,  T),
			absorbing_late_pm = m2_permille(abs_late, 64),
			parole_all_pm     = m2_permille(par_all,  T),
			parole_late_pm    = m2_permille(par_late, 64),
			rehabilitated_cnt = rehab_cnt,
			re_revoked_cnt    = re_rev_cnt,
		}
	}

	rep.perm70_ok           = (rep.rows[0].parole_late_pm >= 950)
	rep.rehab_rescued_ok    = (rep.rows[1].parole_late_pm >= 950) && (rep.rows[1].absorbing_late_pm <= 50)
	rep.gamers_contained_ok = (rep.rows[2].parole_late_pm >= 850)
	rep.ok = rep.perm70_ok && rep.rehab_rescued_ok && rep.gamers_contained_ok
	return rep
}

// ============================================================================
// Arena 4 · 64-Seed Multiple-Comparison False-Discovery Audit (Luz Green Marker)
//   Directly measures selection optimism of 1-stage prequential best-of-45
//   vs. 2-stage Frozen Sealed Holdout across 32 B02 + 32 Random Null worlds!
// ============================================================================
run_arena4_fdr_audit :: proc "contextless" (ops: ^u64) -> Arena4_FDR_Report {
	rep: Arena4_FDR_Report
	rep.n_seeds_total = 64

	d1, n_d1, _ := m2_build_dioscuri_d1(M2_N_SIGNALS)
	sum_preq_best:   u64 = 0
	sum_sealed_qual: u64 = 0

	for seed_i in u64(0) ..< 64 {
		is_b02 := (seed_i < 32)
		rng: u64 = 0x4644_525F_0000_0001 ~ (seed_i * 0x9E37_79B9_7F4A_7C15)
		d_prev: u8 = u8(seed_i & 3)

		lut_preq:   [M2_MAX_D1][16]u8; seen_preq:   [M2_MAX_D1]u16
		lut_froz:   [M2_MAX_D1][16]u8; seen_froz:   [M2_MAX_D1]u16
		solo_lut:   [4]u8;             solo_seen:   u8 = 0

		gen_null_tick :: proc "contextless" (is_b02: bool, d_prev: ^u8, rng: ^u64) -> (ch: [M2_N_SIGNALS + 1]u8, xr: u8, target: u8) {
			xl := u8(m2_xorshift64(rng) & 3)
			xr  = u8(m2_xorshift64(rng) & 3)
			dt := m2_next_luz_decoy(d_prev^, rng); d_prev^ = dt
			n1 := u8(m2_xorshift64(rng) & 3)
			n2 := u8(m2_xorshift64(rng) & 3)
			if is_b02 {
				target = m2_target_law(xl, xr)
				ch = {xr, dt, n1, xr, n2, 0}
			} else {
				target = u8(m2_xorshift64(rng) & 3)
				ch = {xl, dt, n1, n2, u8(m2_xorshift64(rng) & 3), 0}
			}
			return ch, xr, target
		}

		// Phase 1: 20 fit ticks
		for _ in 0 ..< 20 {
			ch, xr, target := gen_null_tick(is_b02, &d_prev, &rng)
			solo_lut[xr] = target; solo_seen |= (u8(1) << xr)
			for c in 0 ..< n_d1 {
				ev := m2_eval_expr(d1[c], ch)
				idx := (u32(xr) << 2) | u32(ev)
				lut_preq[c][idx] = target; seen_preq[c] |= (u16(1) << idx)
				lut_froz[c][idx] = target; seen_froz[c] |= (u16(1) << idx)
			}
			ops^ += u64(n_d1)
		}

		// Phase 2: 16 selection ticks
		//   - Prequential updates lut_preq AFTER scoring each tick (A001 style)
		//   - Frozen NEVER touches lut_froz!
		preq_h: [M2_MAX_D1]u16
		froz_h: [M2_MAX_D1]u16
		solo_p2: u16 = 0
		for _ in 0 ..< 16 {
			ch, xr, target := gen_null_tick(is_b02, &d_prev, &rng)
			if ((solo_seen & (u8(1) << xr)) != 0) && solo_lut[xr] == target { solo_p2 += 1 }
			for c in 0 ..< n_d1 {
				ev := m2_eval_expr(d1[c], ch)
				idx := (u32(xr) << 2) | u32(ev)
				if ((seen_preq[c] & (u16(1) << idx)) != 0) && lut_preq[c][idx] == target { preq_h[c] += 1 }
				if ((seen_froz[c] & (u16(1) << idx)) != 0) && lut_froz[c][idx] == target { froz_h[c] += 1 }
				// Prequential continues updating; Frozen stays 100% FROZEN!
				lut_preq[c][idx] = target; seen_preq[c] |= (u16(1) << idx)
			}
			ops^ += u64(n_d1)
		}

		// Best of all candidates under Prequential 1-stage vs Frozen selector
		pb_h: u16 = 0
		fb_c: int = 0; fb_h: u16 = 0
		for c in 0 ..< n_d1 {
			if preq_h[c] > pb_h { pb_h = preq_h[c] }
			if froz_h[c] > fb_h { fb_h = froz_h[c]; fb_c = c }
		}
		sum_preq_best += u64(pb_h)
		// A001-style 1-stage commit criterion (best >= 8 and best - solo >= 4 on selection window!)
		if i32(pb_h) >= 8 && (i32(pb_h) - i32(solo_p2)) >= 4 {
			rep.preq_1stage_false_pos += 1
		}

		// Phase 3: 16 BRAND-NEW SEALED QUALIFICATION ticks on ONLY the single frozen winner `fb_c`!
		qual_h: u16 = 0
		solo_p3: u16 = 0
		for _ in 0 ..< 16 {
			ch, xr, target := gen_null_tick(is_b02, &d_prev, &rng)
			if ((solo_seen & (u8(1) << xr)) != 0) && solo_lut[xr] == target { solo_p3 += 1 }
			ev := m2_eval_expr(d1[fb_c], ch)
			idx := (u32(xr) << 2) | u32(ev)
			if ((seen_froz[fb_c] & (u16(1) << idx)) != 0) && lut_froz[fb_c][idx] == target { qual_h += 1 }
			ops^ += 2
		}
		sum_sealed_qual += u64(qual_h)
		if i32(qual_h) >= 9 && (i32(qual_h) - i32(solo_p3)) >= 5 {
			rep.sealed_2stage_false_pos += 1
		}
	}

	rep.preq_mean_best_hits   = u32(m2_div_u64(sum_preq_best * 100,   64)) // x100 hits out of 16!
	rep.sealed_mean_qual_hits = u32(m2_div_u64(sum_sealed_qual * 100, 64)) // x100 hits out of 16!
	rep.ok = (rep.sealed_2stage_false_pos < rep.preq_1stage_false_pos) &&
	         (rep.sealed_2stage_false_pos <= 2) &&
	         (rep.sealed_mean_qual_hits < rep.preq_mean_best_hits)
	return rep
}

// ============================================================================
// Master Entry Point
// ============================================================================
run_morphogenesis_relevance_a002 :: proc "contextless" () -> MorphV3_Full_Report {
	rep: MorphV3_Full_Report
	rep.magic = M2_MAGIC
	ops: u64 = 0

	rep.arena1 = run_arena1_dioscuri_and_gel(&ops)
	rep.arena2 = run_arena2_morph_v3(&ops)
	rep.arena3 = run_arena3_parole_board(&ops)
	rep.arena4 = run_arena4_fdr_audit(&ops)

	rep.total_ops = ops
	rep.all_ok    = rep.arena1.ok && rep.arena2.ok && rep.arena3.ok && rep.arena4.ok

	h := m2_fnv_init()
	h = m2_fnv_u64(h, u64(rep.magic))
	h = m2_fnv_u64(h, u64(rep.arena1.d1_canon_count))
	h = m2_fnv_u64(h, u64(rep.arena1.d2_canon_3var_count))
	for i in 0 ..< 18 {
		h = m2_fnv_u64(h, u64(rep.arena2.rows[i].acc_pm))
		h = m2_fnv_u64(h, u64(rep.arena2.rows[i].phase4_acc_pm))
		h = m2_fnv_u64(h, u64(rep.arena2.rows[i].gel_energy_tot))
	}
	for i in 0 ..< 3 {
		h = m2_fnv_u64(h, u64(rep.arena3.rows[i].parole_late_pm))
	}
	h = m2_fnv_u64(h, u64(rep.arena4.preq_1stage_false_pos))
	h = m2_fnv_u64(h, u64(rep.arena4.sealed_2stage_false_pos))
	rep.origin_root = h
	return rep
}
