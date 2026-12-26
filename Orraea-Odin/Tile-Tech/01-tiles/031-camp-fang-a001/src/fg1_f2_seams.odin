package camp_fang_a001

// ============================================================================
// Block F2 · Parallel Heterogeneous Seams & The 3-Mind Problem (32,768 eps).
// Part 2A (24,576): 1,024 seeds x 4 periods P in {3,4,5,6} x 6 topologies.
// Part 2B  (8,192): 1,024 seeds x 2 regimes (Invertible_Gauge vs
//                   NonInvertible_Lossy_1Bit) x 4 governance modes.
// ============================================================================

import bus "../../victy/victy_bus"
import ml  "../../mallabor/src"

FG1_F2_Ctx :: struct {
	mm_v : bus.Mother_Constitutional_State,
}

// Part 2A world: 8 pins (5 decoys + 2 contextual 2-XOR charts switching with period P).
// Ground truth bit y_t = (pin[c0] ^ pin[c1]) when (t / P) % 2 == 0 else (pin[c2] ^ pin[c3]).
fg1_f2a_run :: proc(period: u8, topo: u8, seed_id: u32) -> (acc_permille: i32, switches_ok: i32, lock_p: i32, evals: u32, status: u8, dig: u64, fsh: u64) {
	rng := fg1_rng_init(FG1_SALT_F2 ~ u64(seed_id) ~ (u64(period) << 24))
	// Random permutation assigns 4 real pins and 4 decoys (zero fixed-index leak!)
	perm := [8]u8{0, 1, 2, 3, 4, 5, 6, 7}
	for i := 7; i > 0; i -= 1 {
		j := fg1_rng_range(&rng, i + 1)
		tmp := perm[i]; perm[i] = perm[j]; perm[j] = tmp
	}
	c0, c1, c2, c3 := perm[0], perm[1], perm[2], perm[3]
	decoy0 := perm[4]

	T :: 64
	hits := 0
	dig = 0xCBF2_9CE4_8422_2325
	// Learned hypothesis scores for each candidate chart pair (0..27) in CW
	chart_a_ok: [28]i32; chart_b_ok: [28]i32
	p_hits: [7]i32 // QM period detector for P in {2..6}
	hist_x: [T]u8; hist_y: [T]u8
	evals = 0
	cur_est_p: u8 = 4
	cur_phase: u8 = 0
	active_pair_a: u8 = 0; active_pair_b: u8 = 1

	for t in 0 ..< T {
		x: u8 = u8(fg1_rng_next(&rng) & 0xFF)
		// Hidden true chart regime flips every P ticks
		regime := (t / int(period)) & 1
		y: u8 = (((x >> c0) ~ (x >> c1)) & 1) if regime == 0 else (((x >> c2) ~ (x >> c3)) & 1)
		hist_x[t] = x; hist_y[t] = y

		pred: u8 = 0
		switch topo {
		case 0: // Single_CW: tracks best single static pair (fails to flip cleanly across charts!)
			best_sc: i32 = -1; best_k := 0
			for k in 0 ..< 28 { if chart_a_ok[k] > best_sc { best_sc = chart_a_ok[k]; best_k = k } }
			pa, pb := fg1_pair_decode(best_k)
			pred = ((x >> pa) ~ (x >> pb)) & 1
			evals += 2
		case 1: // Single_Dark: blind parity toggle / decoy probe (no QM clock or CW XOR)
			pred = ((x >> decoy0) & 1) ~ u8(t & 1)
			evals += 1
		case 2: // Single_QM_P4: hard-coded period P=4 selector between best A & B charts!
			reg_est := (t / 4) & 1
			pa, pb := fg1_pair_decode(int(active_pair_a if reg_est == 0 else active_pair_b))
			pred = ((x >> pa) ~ (x >> pb)) & 1
			evals += 2
		case 3: // Parallel_MajVote: naive majority vote of 3 blind voters (swamped by disagreement!)
			pa0, pb0 := fg1_pair_decode(int(active_pair_a))
			p_cw := ((x >> pa0) ~ (x >> pb0)) & 1
			p_dk := ((x >> decoy0) & 1) ~ u8(t & 1)
			reg_est := (t / 4) & 1
			pa1, pb1 := fg1_pair_decode(int(active_pair_a if reg_est == 0 else active_pair_b))
			p_qm := ((x >> pa1) ~ (x >> pb1)) & 1
			pred = 1 if (p_cw + p_dk + p_qm) >= 2 else 0
			evals += 5
		case 4: // OneWay_Chain: QM guesses period only from recent transitions without CW feedback (sub-harmonic P=2 alias!)
			ep := cur_est_p
			if ep == 0 { ep = 2 }
			reg_est := (t / int(ep)) & 1
			pa, pb := fg1_pair_decode(int(active_pair_a if reg_est == 0 else active_pair_b))
			pred = ((x >> pa) ~ (x >> pb)) & 1
			evals += 3
		case 5: // Parallel_3Fang_Seam: bidirectional QM period lock + CW chart verification!
			if t >= 12 {
				best_p := 4; best_s: i32 = -1
				for cand in 3 ..< 7 {
					if p_hits[cand] > best_s { best_s = p_hits[cand]; best_p = cand }
				}
				cur_est_p = u8(best_p)
			}
			reg_est := ((t + int(cur_phase)) / int(cur_est_p)) & 1
			pa, pb := fg1_pair_decode(int(active_pair_a if reg_est == 0 else active_pair_b))
			pred = ((x >> pa) ~ (x >> pb)) & 1
			evals += 4
		}

		if t >= 16 && pred == y { hits += 1 }
		if t >= 16 && (t % int(period)) == 0 && pred == y { switches_ok += 1 }

		// Online causal updates strictly after observing true y (zero future peek!)
		k_idx := 0
		for a in u8(0) ..< 8 {
			for b in (a + 1) ..< 8 {
				py := ((x >> a) ~ (x >> b)) & 1
				if py == y {
					if ((t / int(cur_est_p)) & 1) == 0 { chart_a_ok[k_idx] += 1 } else { chart_b_ok[k_idx] += 1 }
				}
				k_idx += 1
			}
		}
		// Update active charts for topologies 2..5
		if t >= 8 && (topo == 2 || topo == 3 || topo == 4 || topo == 5) {
			ba: i32 = -1; bb: i32 = -1; ia := 0; ib := 1
			for k in 0 ..< 28 {
				if chart_a_ok[k] > ba { ba = chart_a_ok[k]; ia = k }
				if chart_b_ok[k] > bb { bb = chart_b_ok[k]; ib = k }
			}
			active_pair_a = u8(ia); active_pair_b = u8(ib)
			if topo == 4 && t >= 12 {
				// OneWay_Chain checks only P in {2, 4} (exposes sub-harmonic aliasing!)
				s2 := 0; s4 := 0
				for u in 0 ..< t + 1 {
					pa, pb := fg1_pair_decode(int(active_pair_a if ((u / 2) & 1) == 0 else active_pair_b))
					if (((hist_x[u] >> pa) ~ (hist_x[u] >> pb)) & 1) == hist_y[u] { s2 += 1 }
					pa4, pb4 := fg1_pair_decode(int(active_pair_a if ((u / 4) & 1) == 0 else active_pair_b))
					if (((hist_x[u] >> pa4) ~ (hist_x[u] >> pb4)) & 1) == hist_y[u] { s4 += 1 }
				}
				cur_est_p = 2 if s2 >= s4 else 4
			} else if topo == 5 && t >= 10 {
				// Bidirectional QM+CW joint likelihood across P in {3,4,5,6} (reset counts per window!)
				for cand in 3 ..< 7 {
					sc_c: i32 = 0
					ca: [28]i32; cb: [28]i32
					for u in 0 ..< t + 1 {
						ru := (u / cand) & 1
						kk := 0
						for a in u8(0) ..< 8 {
							for b in (a + 1) ..< 8 {
								if (((hist_x[u] >> a) ~ (hist_x[u] >> b)) & 1) == hist_y[u] {
									if ru == 0 { ca[kk] += 1 } else { cb[kk] += 1 }
								}
								kk += 1
							}
						}
					}
					ma: i32 = 0; mb: i32 = 0; ka := 0; kb := 1
					for k in 0 ..< 28 {
						if ca[k] > ma { ma = ca[k]; ka = k }
						if cb[k] > mb { mb = cb[k]; kb = k }
					}
					sc_c = ma + mb
					p_hits[cand] = sc_c
					if sc_c > p_hits[int(cur_est_p)] || (cand == 3 && cur_est_p == 4) {
						if cand == 3 || sc_c >= p_hits[int(cur_est_p)] {
							active_pair_a = u8(ka); active_pair_b = u8(kb)
						}
					}
				}
				best_p := 3; best_s := p_hits[3]
				for cand in 4 ..< 7 { if p_hits[cand] > best_s { best_s = p_hits[cand]; best_p = cand } }
				cur_est_p = u8(best_p)
				// Recompute best (ka, kb) for winning period
				ca2: [28]i32; cb2: [28]i32
				for u in 0 ..< t + 1 {
					ru := (u / best_p) & 1
					kk := 0
					for a in u8(0) ..< 8 {
						for b in (a + 1) ..< 8 {
							if (((hist_x[u] >> a) ~ (hist_x[u] >> b)) & 1) == hist_y[u] {
								if ru == 0 { ca2[kk] += 1 } else { cb2[kk] += 1 }
							}
							kk += 1
						}
					}
				}
				ma2: i32 = -1; mb2: i32 = -1; ka2 := 0; kb2 := 1
				for k in 0 ..< 28 {
					if ca2[k] > ma2 { ma2 = ca2[k]; ka2 = k }
					if cb2[k] > mb2 { mb2 = cb2[k]; kb2 = k }
				}
				active_pair_a = u8(ka2); active_pair_b = u8(kb2)
			}
		}
		dig = fg1_mix64(dig, u64(t) | (u64(pred) << 16) | (u64(y) << 24))
	}
	acc_permille = i32((hits * 1000) / (T - 16))
	lock_p = i32(cur_est_p) if (topo == 4 || topo == 5) else (4 if topo == 2 else 0)
	status = 1 if acc_permille >= 850 else 0
	fsh = fg1_mix64(u64(active_pair_a) | (u64(active_pair_b) << 8) | (u64(cur_est_p) << 16), u64(hits))
	return
}

fg1_pair_decode :: #force_inline proc "contextless" (idx: int) -> (a, b: u8) {
	k := 0
	for i in u8(0) ..< 8 {
		for j in (i + 1) ..< 8 {
			if k == idx { return i, j }
			k += 1
		}
	}
	return 0, 1
}

// Part 2B: The 3-Mind Coupled Plasticity Arena (Eye + Reader + Coordinator)
// Regime 0: Invertible_Gauge (eye applies signed permutation / XOR gauge G_t)
// Regime 1: NonInvertible_Lossy_1Bit (eye drops LSB bit -> irreducible info loss!)
// Modes: 0=A_Unaware_SameClock, 1=B_Frozen_Eye, 2=C_Aware_Decoupled, 3=D_Aware_GaugeBridge
fg1_f2b_run :: proc(regime: u8, mode: u8, seed_id: u32) -> (acc_permille: i32, collisions: i32, gauge_err: i32, status: u8, synced: bool, dig: u64, fsh: u64) {
	rng := fg1_rng_init(FG1_SALT_F2 ~ 0x2B00_0000 ~ (u64(regime) << 32) ~ u64(seed_id))
	T :: 64
	// True 4-bit codeword space (16 states); eye maps raw state s -> token e via gauge G_t
	// Reader tries to predict target bit parity(s & secret_mask) where secret_mask includes bit 0!
	secret_mask: u8 = 0x05 // bit0 + bit2 -> bit0 is LOST in Regime 1!
	eye_xor: u8 = 0
	reader_tbl: [16]i32 // signed confidence for label 1 vs 0 per observed token
	frozen_xor: u8 = u8(fg1_rng_range(&rng, 16))
	hits := 0
	dig = 0xCBF2_9CE4_8422_2325

	for t in 0 ..< T {
		s := u8(fg1_rng_next(&rng) & 0xF)
		true_y := u8((int(s & secret_mask) >> 0 & 1) ~ (int(s & secret_mask) >> 2 & 1))
		// Eye gauge shift every 8 ticks (except mode 1 Frozen_Eye!)
		if mode != 1 && t > 0 && (t % 8) == 0 {
			if mode == 2 {
				// C_Aware_Decoupled waits for Reader freeze window (every 16 ticks, fewer collisions)
				if (t % 16) == 0 { eye_xor = u8(fg1_rng_range(&rng, 16)) }
			} else {
				eye_xor = u8(fg1_rng_range(&rng, 16))
			}
		} else if mode == 1 {
			eye_xor = frozen_xor
		}
		tok := s ~ eye_xor
		if regime == 1 {
			// Lossy compression destroys bit 0 irreversibly!
			tok &= 0xFE
		}

		// Mode 3 D_Aware_GaugeBridge supplies invertible inverse gauge (un-XORs eye_xor!)
		// On Regime 1, bit 0 is already gone so (tok ~ eye_xor) still lacks bit 0!
		eff_tok := tok
		if mode == 3 {
			eff_tok = (tok ~ eye_xor) & (0xFE if regime == 1 else 0x0F)
			synced = true
		} else if mode == 2 && (t % 16) == 0 && t > 0 {
			// Reader explicitly clears stale cache on decoupled handshake tick
			reader_tbl = {}
		} else if mode == 0 && t > 0 && (t % 8) == 0 {
			// Unaware clock shift causes silent semantic collision!
			collisions += 1
		}

		pred: u8 = 1 if reader_tbl[eff_tok] >= 0 else 0
		if t >= 16 && pred == true_y { hits += 1 }
		// Measure gauge drift between raw state s and decoded eff_tok
		if mode != 3 && (tok ~ eye_xor) != s { gauge_err += 1 }
		else if mode == 3 && eff_tok != s { gauge_err += 1 }

		reader_tbl[eff_tok] += 1 if true_y == 1 else -1
		dig = fg1_mix64(dig, u64(t) | (u64(pred) << 8) | (u64(true_y) << 16) | (u64(eff_tok) << 24))
	}
	acc_permille = i32((hits * 1000) / (T - 16))
	status = 1 if acc_permille >= 850 else (2 if regime == 1 else 0)
	fsh = fg1_mix64(u64(hits) | (u64(collisions) << 16), u64(gauge_err))
	return
}

@(private)
fg1_f2_range :: proc(out: []FG1_Episode_Rec_64, lo, hi: int, ctx_ptr: rawptr) {
	ctx := (^FG1_F2_Ctx)(ctx_ptr)
	mm_anchor := fg1_mother_words(&ctx.mm_v)
	for idx in lo ..< hi {
		mp := fg1_mother_words(&ctx.mm_v)
		mok := fg1_mother_eq(&mp, &mm_anchor)
		if idx < FG1_F2A_COUNT {
			topo := u8(idx % 6)
			t1 := idx / 6
			p_idx := t1 & 3
			period := u8(3 + p_idx)
			seed_id := u32(t1 >> 2)
			acc, sw, lp, ev, st, dg, fsh := fg1_f2a_run(period, topo, seed_id)
			fl: u16 = 0
			if mok { fl |= FG1_FLAG_MOTHER_OK }
			if st == 1 { fl |= FG1_FLAG_TRANSFER }
			out[idx] = FG1_Episode_Rec_64{
				block_id = 2, world_or_arch = period, policy_or_stage = topo, aux_tag = 0, // aux_tag=0 -> 2A
				status_code = st, stolen_rule_id = 0, flags = fl, seed_id = seed_id,
				ticks_or_steps = 64, evals_or_cost = ev,
				metric_a_q10 = acc, metric_b_q10 = sw, metric_c_i32 = lp, metric_d_i32 = i32(period),
				capsule_digest = 0, etho_digest = dg, final_state_h = fsh,
			}
		} else {
			j := idx - FG1_F2A_COUNT
			mode := u8(j & 3)
			t1 := j >> 2
			regime := u8(t1 & 1)
			seed_id := u32(t1 >> 1)
			acc, coll, gerr, st, sync, dg, fsh := fg1_f2b_run(regime, mode, seed_id)
			fl: u16 = 0
			if mok { fl |= FG1_FLAG_MOTHER_OK }
			if sync { fl |= FG1_FLAG_GAUGE_SYNC }
			if regime == 1 && acc < 750 { fl |= FG1_FLAG_REFUSED }
			out[idx] = FG1_Episode_Rec_64{
				block_id = 2, world_or_arch = regime, policy_or_stage = mode, aux_tag = 1, // aux_tag=1 -> 2B
				status_code = st, stolen_rule_id = 0, flags = fl, seed_id = seed_id,
				ticks_or_steps = 64, evals_or_cost = 64,
				metric_a_q10 = acc, metric_b_q10 = gerr, metric_c_i32 = coll, metric_d_i32 = i32(regime),
				capsule_digest = 0, etho_digest = dg, final_state_h = fsh,
			}
		}
	}
}

fg1_run_f2 :: proc(out: []FG1_Episode_Rec_64, n_threads: int) {
	ctx := FG1_F2_Ctx{mm_v = fg1_mother_from_ml(ml.ml_make_mother())}
	fg1_run_parallel(out, n_threads, &ctx, fg1_f2_range)
}

fg1_sanity_f2_lossy :: proc() -> (ok: bool, inv_d_acc: i32, lossy_d_acc: i32) {
	inv_s: i64 = 0; los_s: i64 = 0
	for s in u32(0) ..< 128 {
		a0, _, _, _, _, _, _ := fg1_f2b_run(0, 3, s)
		a1, _, _, _, _, _, _ := fg1_f2b_run(1, 3, s)
		inv_s += i64(a0); los_s += i64(a1)
	}
	inv_d_acc = i32(inv_s / 128); lossy_d_acc = i32(los_s / 128)
	return (inv_d_acc >= 900 && lossy_d_acc < 650), inv_d_acc, lossy_d_acc
}
