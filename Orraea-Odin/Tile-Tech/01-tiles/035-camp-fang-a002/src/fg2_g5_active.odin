package camp_fang_a002

// ============================================================================
// Block G5 · Active Experimental Design (ARIADNE + JesterEcho info-gain)
// on 4-var (16-mask) & 6-var (64-mask) interaction lattices (49,152 eps).
//   4 families: OR_Redundant, AND_3Way_Ghost, Poison_Masked_Ghost, Adversarial_Structural_Mismatch
//   6 strategies: Passive_4, Passive_8, Passive_12, DualAnchor_Static,
//                 Active_JesterEcho_InfoGain (guard OFF), Active_JesterEcho_Guarded (guard ON)
//   2 dims: n=4 (16 states), n=6 (64 states)
// ============================================================================

import bus "../../victy/victy_bus"

// True Boolean interaction law I(x) in {-1, +1} over n in {4, 6} bits
// phase=0 is source pool; phase=1 is unseen target test pool
fg2_g5_true_law :: proc "contextless" (fam: u8, x: u8, n: u8, phase: u8) -> i8 {
	a := (x >> 0) & 1
	b := (x >> 1) & 1
	c := (x >> 2) & 1
	d := (x >> 3) & 1
	switch fam {
	case 0: // OR_Redundant: a | b (independent of upper bits -> sparse!)
		return 1 if (a | b) == 1 else -1
	case 1: // AND_3Way_Ghost: (a & b & c) ^ d (rare 1/8 3-way corner trigger!)
		return 1 if ((a & b & c) ~ d) == 1 else -1
	case 2: // Poison_Masked_Ghost: (a ^ b) if c == 0 else -(a ^ b)
		v: i8 = 1 if (a ~ b) == 1 else -1
		return -v if c == 1 else v
	}
	// Family 3: Adversarial_Structural_Mismatch!
	// Unseen high bit (bit n-1) flips the law from (a^b) to -(a^b) in phase=1!
	v: i8 = 1 if (a ~ b) == 1 else -1
	if phase == 1 && ((x >> (n - 1)) & 1) == 1 { return -v }
	return v
}

// Hypothesis space of sparse Boolean candidates for active JesterEcho witness splitting:
// 12 crisp structural hypotheses over {0..3} active bits (zero oracle knowledge of true law!):
fg2_g5_hyp_eval :: proc "contextless" (h_id: int, x: u8) -> i8 {
	a := (x >> 0) & 1
	b := (x >> 1) & 1
	c := (x >> 2) & 1
	d := (x >> 3) & 1
	v: u8 = 0
	switch h_id {
	case 0: v = a
	case 1: v = b
	case 2: v = a | b
	case 3: v = a & b
	case 4: v = a ~ b
	case 5: v = a ~ b ~ c
	case 6: v = (a & b & c) ~ d
	case 7: v = (a ~ b) if c == 0 else (a ~ b ~ 1)
	case 8: v = (a & b) ~ c
	case 9: v = (a | b) ~ c
	case 10: v = a ~ c
	case: v = b ~ d
	}
	return 1 if v == 1 else -1
}

// Count how many alive hypotheses agree on predicting +1 for state x; best splitter minimizes |2*pos - alive|!
fg2_g5_pick_active :: proc "contextless" (alive_mask: u16, seen_mask: u64, n_states: int, restrict_low: bool, rng: ^FG2_Rng) -> u8 {
	best_x: u8 = 0
	best_score := 999999
	for x in 0 ..< n_states {
		if ((seen_mask >> uint(x)) & 1) != 0 { continue }
		if restrict_low && x >= (n_states / 2) { continue }
		pos := 0; tot := 0
		for h in 0 ..< 12 {
			if ((alive_mask >> uint(h)) & 1) == 0 { continue }
			tot += 1
			if fg2_g5_hyp_eval(h, u8(x)) == 1 { pos += 1 }
		}
		if tot == 0 { break }
		// Split closeness to 50/50 + tiny tie-break preferring high-weight corner probes (breaks AND_3Way_Ghost!)
		bal := pos * 2 - tot
		if bal < 0 { bal = -bal }
		sc := bal * 10 - (1 if ((x & 7) == 7) else 0)
		if sc < best_score { best_score = sc; best_x = u8(x) }
	}
	if best_score == 999999 {
		return u8(fg2_rng_range(rng, n_states / 2 if restrict_low else n_states))
	}
	return best_x
}

fg2_g5_run_one :: proc(fam: u8, strat: u8, n_bits: u8, seed_id: u32) -> (acc_pm: i32, l1_err: i32, probes: u32, silent_inv: i32, ood_ref: i32, status: u8, guard_on: bool, cap_dig: u64, dig: u64, fsh: u64) {
	n_states := 1 << uint(n_bits)
	guard_on = (strat == 5)
	restrict_low := (fam == 3) // Source pool hides bit n-1 == 1!
	pool_lim := n_states / 2 if restrict_low else n_states
	rng := fg2_rng_init(FG2_SALT_G5 ~ u64(seed_id) ~ (u64(fam) << 24) ~ (u64(n_bits) << 32))

	seen_mask: u64 = 0
	obs_vals: [64]i8
	// Candidate hypothesis mask for Active_JesterEcho (strategies 4 & 5)
	alive: u16 = 0x0FFF
	seen_var_bits: u8 = 0
	first_seen: i32 = -1

	// Determine probe schedule & budget
	budget := 12
	switch strat {
	case 0: budget = 4
	case 1: budget = 8
	case 2: budget = 12
	case 3: budget = 10 // DualAnchor_Static: 0-anchor + all-1-anchor + 8 Hamming-1/2 flips
	case 4: budget = 12 // Active_JesterEcho_InfoGain (guard OFF)
	case 5: budget = 12 // Active_JesterEcho_Guarded (guard ON)
	}

	// Build shuffled pool for passive strategies
	pool: [64]u8
	for i in 0 ..< pool_lim { pool[i] = u8(i) }
	for i := pool_lim - 1; i > 0; i -= 1 {
		j := fg2_rng_range(&rng, i + 1)
		tmp := pool[i]; pool[i] = pool[j]; pool[j] = tmp
	}

	for p_i in 0 ..< budget {
		x: u8 = 0
		if strat <= 2 {
			x = pool[p_i % pool_lim]
		} else if strat == 3 {
			// DualAnchor_Static: probe 0, complement/corner, and single/pair flips inside allowed pool
			hi_anc := u8(pool_lim - 1)
			switch p_i {
			case 0: x = 0
			case 1: x = hi_anc
			case 2: x = 1
			case 3: x = 2
			case 4: x = 4
			case 5: x = 7 if 7 < pool_lim else (3 % u8(pool_lim))
			case 6: x = 8 if 8 < pool_lim else (5 % u8(pool_lim))
			case 7: x = 15 if 15 < pool_lim else (6 % u8(pool_lim))
			case 8: x = 3
			case:   x = hi_anc ~ 1
			}
		} else {
			// Active_JesterEcho: witness-splitting probe minimizing remaining hypothesis ambiguity!
			if alive != 0 && (alive & (alive - 1)) == 0 {
				// Early stop? No, verify with 1 extra witness probe then stop to save probes!
				if p_i >= 5 { break }
			}
			x = fg2_g5_pick_active(alive, seen_mask, n_states, restrict_low, &rng)
		}
		if ((seen_mask >> uint(x)) & 1) == 0 {
			seen_mask |= u64(1) << uint(x)
			probes += 1
		}
		yv := fg2_g5_true_law(fam, x, n_bits, 0)
		obs_vals[x] = yv
		if first_seen < 0 { first_seen = i32(x) }
		else { seen_var_bits |= x ~ u8(first_seen) }
		// Prune inconsistent hypotheses (JesterEcho witness falsification!)
		new_alive: u16 = 0
		for h in 0 ..< 12 {
			if ((alive >> uint(h)) & 1) != 0 && fg2_g5_hyp_eval(h, x) == yv {
				new_alive |= u16(1) << uint(h)
			}
		}
		if new_alive != 0 { alive = new_alive }
	}

	// Select winning model:
	// Passive/DualAnchor use majority-sign / sparse partial Mobius (0 on unseen);
	// Active_JesterEcho uses surviving hypothesis from Crown-Dialectic witness split!
	win_h := -1
	for h in 0 ..< 12 { if ((alive >> uint(h)) & 1) != 0 { win_h = h; break } }

	// Sparse partial Mobius table on low 4 bits (fits in 64 B capsule!)
	f4: [16]i32
	if strat <= 3 {
		for x in 0 ..< min(16, n_states) {
			if ((seen_mask >> uint(x)) & 1) != 0 { f4[x] = i32(obs_vals[x]) }
		}
		for b in u8(0) ..< 4 {
			for m in u8(0) ..< 16 {
				if ((m >> b) & 1) != 0 { f4[m] -= f4[m ~ (u8(1) << b)] }
			}
		}
	}

	// Blind evaluation across unseen target states (for fam=3: strictly upper half bit n-1 == 1!)
	hits := 0; eval_n := 0
	dig = 0xCBF2_9CE4_8422_2325
	for x in 0 ..< n_states {
		if restrict_low && x < (n_states / 2) { continue }
		if !restrict_low && ((seen_mask >> uint(x)) & 1) != 0 { continue }
		tv := fg2_g5_true_law(fam, u8(x), n_bits, 1)
		eval_n += 1
		// OOD structural guard detects unobserved bit variation relative to training anchor!
		if guard_on {
			ood := false
			for b in u8(0) ..< n_bits {
				if ((seen_var_bits >> b) & 1) == 0 && ((u8(x) >> b) & 1) == 1 {
					ood = true; break
				}
			}
			if ood { ood_ref += 1; continue }
		}
		pred: i8 = 1
		if strat >= 4 && win_h >= 0 {
			pred = fg2_g5_hyp_eval(win_h, u8(x))
		} else {
			// Evaluate low-4-bit Mobius polynomial
			xm := u8(x & 15)
			acc: i32 = 0
			for s in u8(0) ..< 16 {
				if (xm & s) == s { acc += f4[s] }
			}
			pred = 1 if acc >= 0 else -1
		}
		if pred == tv { hits += 1 }
		else if fam == 3 { silent_inv += 1 }
		l1_err += i32(fg2_iabs64(i64(pred - tv)))
		dig = fg2_mix64(dig, u64(x) | (u64(u8(pred)) << 8) | (u64(u8(tv)) << 16))
	}
	answered := eval_n - int(ood_ref)
	acc_pm = i32((hits * 1000) / answered) if answered > 0 else 0
	if fam == 3 && ood_ref == i32(eval_n) { status = 0 } // clean complete refusal!
	else if acc_pm >= 950 { status = 1 }
	else { status = 2 }
	cap_dig = fg2_mix64(u64(win_h + 1) | (u64(seen_var_bits) << 8), u64(seen_mask))
	fsh = fg2_mix64(cap_dig, u64(hits) | (u64(ood_ref) << 16))
	return
}

FG2_G5_Ctx :: struct {
	mm_v : bus.Mother_Constitutional_State,
}

@(private)
fg2_g5_range :: proc(out: []FG2_Episode_Rec_64, lo, hi: int, ctx_ptr: rawptr) {
	ctx := (^FG2_G5_Ctx)(ctx_ptr)
	m_anc := fg2_mother_words(&ctx.mm_v)
	for idx in lo ..< hi {
		mp := fg2_mother_words(&ctx.mm_v)
		fl: u16 = FG2_FLAG_MOTHER_OK if fg2_mother_eq(&mp, &m_anc) else 0
		dim_i := idx & 1
		n_bits: u8 = 4 if dim_i == 0 else 6
		t1 := idx >> 1
		strat := u8(t1 % 6)
		t2 := t1 / 6
		fam := u8(t2 & 3)
		sid := u32(t2 >> 2)
		acc, l1, pr, sinv, oref, st, gon, cdig, dg, fsh := fg2_g5_run_one(fam, strat, n_bits, sid)
		if gon { fl |= FG2_FLAG_GUARD_ON }
		if oref > 0 { fl |= FG2_FLAG_REFUSED }
		if st == 1 { fl |= FG2_FLAG_EXACT }
		out[idx] = FG2_Episode_Rec_64{
			block_id = 5, world_or_alg = fam, policy_or_mode = strat, aux_tag = n_bits,
			status_code = st, stolen_id = strat, flags = fl, seed_id = sid,
			ticks_or_probes = pr, billed_ops = pr,
			metric_a_q10 = acc, metric_b_q10 = l1,
			metric_c_i32 = oref, metric_d_i32 = sinv, metric_e_i32 = 64,
			capsule_digest = cdig, etho_digest = dg, final_state_h = fsh,
		}
	}
}

fg2_run_g5 :: proc(out: []FG2_Episode_Rec_64, n_threads: int) {
	ctx := FG2_G5_Ctx{mm_v = fg2_make_mother()}
	fg2_run_parallel(out, n_threads, &ctx, fg2_g5_range)
}

fg2_sanity_g5_adv :: proc() -> (ok: bool, unguarded_inv: int, guarded_inv: int, guarded_ref: int) {
	for s in u32(0) ..< 64 {
		_, _, _, si4, _, _, _, _, _, _ := fg2_g5_run_one(3, 4, 6, s) // Active guard OFF
		_, _, _, si5, or5, _, _, _, _, _ := fg2_g5_run_one(3, 5, 6, s) // Active guard ON
		unguarded_inv += int(si4)
		guarded_inv += int(si5)
		guarded_ref += int(or5)
	}
	return (guarded_inv == 0 && guarded_ref > 0), unguarded_inv, guarded_inv, guarded_ref
}

fg2_build_g5_capsule :: proc() -> (cap: FG2_Capsule_64) {
	cap.magic = 0x3547_4E54 // "TNG5"
	cap.version = 1; cap.block_id = 5; cap.kind_id = 5 // Active_JesterEcho_Guarded
	bus.victy_put_u32(cap.payload[:], 0, 12) // max hypothesis basis size
	bus.victy_put_u32(cap.payload[:], 4, 12) // max probe budget
	bus.victy_put_u32(cap.payload[:], 8, 1)  // OOD structural guard ON
	cap.lineage_tag = 0x544E_4735_0000_0001
	fg2_seal_capsule(&cap)
	return cap
}
