package camp_fang_a001

// ============================================================================
// Block F3 · Mutual Copy-Wheeling & Meta-Theft (16,384 eps).
// Exact Berlekamp-Massey over GF(2) (pure integer, zero floats):
//   pair 0..3: (A) Victy BM vs Fixed LFSR L in {3,4,5,6}
//   pair 4:    (B) Victy1 <-> Victy2 equal-depth duel (L(t)/(t/2) & refusal)
//   pair 5:    (C) Asymmetric window W=16 vs Full
//   pair 6:    (D) 2nd-order recursive modeling (ToM-2 vs ToM-1)
//   pair 7:    Meta-Theft (h_idx=0 Periodic P in {12,16,20} | h_idx=1 Aperiodic)
// ============================================================================

import bus "../../victy/victy_bus"
import ml  "../../mallabor/src"

FG1_F3_Ctx :: struct {
	mm_v : bus.Mother_Constitutional_State,
}

// Exact Berlekamp-Massey over GF(2) on prefix s[0..n-1] (n <= 64).
// Returns connection polynomial c (bit i = c_i) and linear complexity L.
fg1_bm_gf2 :: proc "contextless" (s: []u8) -> (c_poly: u64, L: int) {
	n := len(s)
	if n == 0 { return 1, 0 }
	c: u64 = 1
	b: u64 = 1
	L = 0
	m := -1
	for i in 0 ..< n {
		d: u8 = s[i] & 1
		for j := 1; j <= L; j += 1 {
			if ((c >> uint(j)) & 1) != 0 {
				d ~= s[i - j] & 1
			}
		}
		if d != 0 {
			tmp := c
			shift := uint(i - m)
			if shift < 64 { c ~= (b << shift) }
			if 2 * L <= i {
				L = i + 1 - L
				b = tmp
				m = i
			}
		}
	}
	return c, L
}

fg1_bm_predict :: #force_inline proc "contextless" (s: []u8, c_poly: u64, L: int) -> u8 {
	n := len(s)
	if L == 0 || L > n { return 0 }
	pred: u8 = 0
	for j := 1; j <= L; j += 1 {
		if ((c_poly >> uint(j)) & 1) != 0 {
			pred ~= s[n - j] & 1
		}
	}
	return pred
}

// Maximal-length primitive LFSR feedback taps over GF(2) for L in {3,4,5,6}
// Right-shift Fibonacci: s_{t+L} = sum_b tap[b]*s_{t+b}; bit 0 MUST be tapped!
fg1_lfsr_tap :: proc "contextless" (L: int) -> u8 {
	switch L {
	case 3: return 0b011    // x^3 + x + 1 (period 7)
	case 4: return 0b0011   // x^4 + x + 1 (period 15)
	case 5: return 0b00101  // x^5 + x^2 + 1 (period 31)
	}
	return 0b000011         // x^6 + x + 1 (period 63)
}

fg1_f3_run_one :: proc(pair: u8, h_idx: u8, seed_id: u32) -> (acc_permille: i32, rank_ratio_pm: i32, metric_c: i32, metric_d: i32, status: u8, refused: bool, dig: u64, fsh: u64) {
	rng := fg1_rng_init(FG1_SALT_F3 ~ u64(seed_id) ~ (u64(pair) << 24) ~ (u64(h_idx) << 32))
	dig = 0xCBF2_9CE4_8422_2325

	if pair <= 3 {
		// (A) Victy BM vs Fixed LFSR L in {3,4,5,6}, horizon 32 or 64
		H := 32 if h_idx == 0 else 64
		L_true := int(3 + pair)
		tap := fg1_lfsr_tap(L_true)
		state := u8(1 + fg1_rng_range(&rng, (1 << uint(L_true)) - 1))
		seq: [64]u8
		hits := 0; start_eval := 2 * L_true + 2
		last_L := 0
		for t in 0 ..< H {
			if t >= start_eval {
				c, L := fg1_bm_gf2(seq[:t])
				last_L = L
				pred := fg1_bm_predict(seq[:t], c, L)
				// Compute next true bit
				fb: u8 = 0
				for b in 0 ..< L_true {
					if ((tap >> uint(b)) & 1) != 0 { fb ~= (state >> uint(b)) & 1 }
				}
				nxt := state & 1
				state = (state >> 1) | (fb << uint(L_true - 1))
				seq[t] = nxt
				if pred == nxt { hits += 1 }
			} else {
				fb: u8 = 0
				for b in 0 ..< L_true {
					if ((tap >> uint(b)) & 1) != 0 { fb ~= (state >> uint(b)) & 1 }
				}
				seq[t] = state & 1
				state = (state >> 1) | (fb << uint(L_true - 1))
			}
			dig = fg1_mix64(dig, u64(t) | (u64(seq[t]) << 16))
		}
		denom := H - start_eval
		acc_permille = i32((hits * 1000) / denom) if denom > 0 else 0
		rank_ratio_pm = i32((last_L * 2000) / H) // L / (H/2) in permille
		metric_c = i32(last_L); metric_d = i32(L_true)
		status = 1 if (acc_permille == 1000 && last_L == L_true) else 0
		fsh = fg1_mix64(u64(hits), u64(last_L))
		return
	}

	if pair == 4 {
		// (B) Victy1 <-> Victy2 equal-depth mutual copy-wheeling duel
		// Each tries to invert/beat the other's BM prediction -> drives linear complexity toward H/2!
		H := 32 if h_idx == 0 else 64
		s1: [64]u8; s2: [64]u8
		s1[0] = u8(fg1_rng_next(&rng) & 1); s2[0] = u8(fg1_rng_next(&rng) & 1)
		s1[1] = u8(fg1_rng_next(&rng) & 1); s2[1] = u8(fg1_rng_next(&rng) & 1)
		v1_wins := 0; last_L1 := 0; last_L2 := 0; refuse_cnt := 0
		for t in 2 ..< H {
			c2, l2 := fg1_bm_gf2(s2[:t]); last_L2 = l2
			c1, l1 := fg1_bm_gf2(s1[:t]); last_L1 = l1
			// Refusal guard trips if complexity approaches stochastic bound (L > t/3)
			if t >= 12 && l2 * 3 > t { refused = true; refuse_cnt += 1 }
			// Each player flips opposite of rival's BM prediction plus 1 parity salt bit when refused
			p1 := fg1_bm_predict(s2[:t], c2, l2)
			p2 := fg1_bm_predict(s1[:t], c1, l1)
			m1 := (p2 ~ 1) if (t >= 12 && l1 * 3 > t) else (p2 ~ u8(fg1_rng_next(&rng) & 1 if t < 4 else 1))
			m2 := (p1 ~ 1)
			// Avoid trivial constant freeze by XORing deterministic tick phase when equal
			if t >= 4 && m1 == s1[t-1] && m1 == s1[t-2] { m1 ~= u8((t ~ int(seed_id)) & 1) }
			s1[t] = m1; s2[t] = m2
			if p1 == m2 { v1_wins += 1 }
			dig = fg1_mix64(dig, u64(t) | (u64(m1) << 8) | (u64(m2) << 16))
		}
		acc_permille = i32((v1_wins * 1000) / (H - 2))
		rank_ratio_pm = i32((last_L1 * 2000) / H)
		metric_c = i32(refuse_cnt); metric_d = i32(last_L2)
		status = 0 if refused else 1
		fsh = fg1_mix64(u64(last_L1) | (u64(last_L2) << 16), u64(refuse_cnt))
		return
	}

	if pair == 5 {
		// (C) Asymmetric history window: Full BM vs Windowed W=16 BM on period-5..6 LFSR switch
		H := 32 if h_idx == 0 else 64
		state := u8(1 + fg1_rng_range(&rng, 31))
		tap := fg1_lfsr_tap(5)
		seq: [64]u8
		full_hits := 0; win_hits := 0
		for t in 0 ..< H {
			if t >= 12 {
				cf, lf := fg1_bm_gf2(seq[:t])
				pf := fg1_bm_predict(seq[:t], cf, lf)
				lo := t - 16 if t > 16 else 0
				cw, lw := fg1_bm_gf2(seq[lo:t])
				pw := fg1_bm_predict(seq[lo:t], cw, lw)
				// Regime switch halfway through!
				if t == H / 2 { tap = fg1_lfsr_tap(4); state = (state & 0xF) | 1 }
				fb: u8 = 0; Lcur := 5 if t < H / 2 else 4
				for b in 0 ..< Lcur { if ((tap >> uint(b)) & 1) != 0 { fb ~= (state >> uint(b)) & 1 } }
				nxt := state & 1; state = (state >> 1) | (fb << uint(Lcur - 1))
				seq[t] = nxt
				if pf == nxt { full_hits += 1 }
				if pw == nxt { win_hits += 1 }
			} else {
				fb: u8 = 0
				for b in 0 ..< 5 { if ((tap >> uint(b)) & 1) != 0 { fb ~= (state >> uint(b)) & 1 } }
				seq[t] = state & 1; state = (state >> 1) | (fb << 4)
			}
		}
		den := H - 12
		acc_permille = i32((win_hits * 1000) / den)
		rank_ratio_pm = i32((full_hits * 1000) / den) // stores Full BM acc for direct compare!
		metric_c = i32(win_hits - full_hits); metric_d = i32(den)
		status = 1 if win_hits >= full_hits else 0
		fsh = fg1_mix64(u64(win_hits), u64(full_hits))
		return
	}

	if pair == 6 {
		// (D) ToM-2 (2nd-order recursive) vs ToM-1 (1st-order BM defender)
		H := 32 if h_idx == 0 else 64
		seq: [64]u8
		tap := fg1_lfsr_tap(3)
		state := u8(1 + fg1_rng_range(&rng, 7))
		tom1_hits := 0; tom2_hits := 0
		for t in 0 ..< H {
			// True defender uses ToM-1 (predicts base LFSR and flips it!)
			fb: u8 = 0
			for b in 0 ..< 3 { if ((tap >> uint(b)) & 1) != 0 { fb ~= (state >> uint(b)) & 1 } }
			base_bit := state & 1
			state = (state >> 1) | (fb << 2)
			def_move := base_bit
			if t >= 8 {
				c1, l1 := fg1_bm_gf2(seq[:t])
				p1 := fg1_bm_predict(seq[:t], c1, l1)
				// Defender flips against naive BM!
				def_move = p1 ~ 1
				// ToM-2 models defender's flip rule (predicts p1 ~ 1)!
				p2 := p1 ~ 1
				if p1 == def_move { tom1_hits += 1 }
				if p2 == def_move { tom2_hits += 1 }
			}
			seq[t] = def_move
			dig = fg1_mix64(dig, u64(t) | (u64(def_move) << 8))
		}
		den := H - 8
		acc_permille = i32((tom2_hits * 1000) / den)
		rank_ratio_pm = i32((tom1_hits * 1000) / den)
		metric_c = i32(tom2_hits); metric_d = i32(tom1_hits)
		status = 1 if tom2_hits > tom1_hits else 0
		fsh = fg1_mix64(u64(tom2_hits), u64(tom1_hits))
		return
	}

	// pair == 7: Meta-Theft (h_idx=0 Periodic P in {12,16,20} | h_idx=1 Aperiodic negative control!)
	T_META :: 96
	periods := [3]int{12, 16, 20}
	true_p := periods[seed_id % 3]
	sw_ticks: [16]int; sw_cnt := 0
	last_sw := 0
	if h_idx == 0 {
		for t := true_p; t < T_META && sw_cnt < 16; t += true_p {
			sw_ticks[sw_cnt] = t; sw_cnt += 1
		}
	} else {
		// Aperiodic irregular switch intervals in {5..25} -> MUST abstain instead of hallucinating a clock!
		cur := 5 + fg1_rng_range(&rng, 11)
		for cur < T_META && sw_cnt < 16 {
			sw_ticks[sw_cnt] = cur; sw_cnt += 1
			cur += 5 + fg1_rng_range(&rng, 21)
		}
	}
	// Online switch-gap detector in Victy2 (observes causal gaps strictly after they occur!)
	gaps: [16]int; gcnt := 0
	obs_sw := 0
	pred_sw_ok := 0; sw_total := 0
	abstain_cnt := 0
	next_pred := -1
	pred_p := 0
	for t in 1 ..< T_META {
		is_sw := false
		if obs_sw < sw_cnt && sw_ticks[obs_sw] == t {
			is_sw = true
			obs_sw += 1
		}
		if t >= 30 && is_sw {
			sw_total += 1
			if next_pred == t { pred_sw_ok += 1 }
			else if next_pred < 0 { abstain_cnt += 1 }
		}
		if is_sw {
			if last_sw > 0 && gcnt < 16 { gaps[gcnt] = t - last_sw; gcnt += 1 }
			last_sw = t
			if gcnt >= 2 {
				// Dispersion check: abstain cleanly if max_gap - min_gap > 2!
				mn := gaps[0]; mx := gaps[0]; sm := 0
				for k in 0 ..< gcnt {
					if gaps[k] < mn { mn = gaps[k] }
					if gaps[k] > mx { mx = gaps[k] }
					sm += gaps[k]
				}
				if mx - mn <= 2 {
					pred_p = sm / gcnt
					next_pred = t + pred_p
				} else {
					pred_p = 0
					next_pred = -1
					refused = true
				}
			}
		}
		dig = fg1_mix64(dig, u64(t) | (u64(1 if is_sw else 0) << 16) | (u64(u32(next_pred)) << 24))
	}
	acc_permille = i32((pred_sw_ok * 1000) / sw_total) if sw_total > 0 else 0
	rank_ratio_pm = i32(pred_p)
	metric_c = i32(abstain_cnt); metric_d = i32(true_p if h_idx == 0 else -1)
	if h_idx == 1 {
		status = 0 if refused else 2 // 0 = honest abstention/refusal, 2 = hallucinated clock
	} else {
		status = 1 if (acc_permille >= 800 && pred_p == true_p) else 0
	}
	fsh = fg1_mix64(u64(pred_sw_ok) | (u64(abstain_cnt) << 16), u64(pred_p))
	return
}

@(private)
fg1_f3_range :: proc(out: []FG1_Episode_Rec_64, lo, hi: int, ctx_ptr: rawptr) {
	ctx := (^FG1_F3_Ctx)(ctx_ptr)
	mm_anchor := fg1_mother_words(&ctx.mm_v)
	for idx in lo ..< hi {
		mp := fg1_mother_words(&ctx.mm_v)
		mok := fg1_mother_eq(&mp, &mm_anchor)
		h_idx := u8(idx & 1)
		t1 := idx >> 1
		pair := u8(t1 & 7)
		seed_id := u32(t1 >> 3)
		acc, rr, mc, md, st, ref, dg, fsh := fg1_f3_run_one(pair, h_idx, seed_id)
		fl: u16 = 0
		if mok { fl |= FG1_FLAG_MOTHER_OK }
		if ref { fl |= FG1_FLAG_REFUSED }
		if st == 1 { fl |= FG1_FLAG_TRANSFER }
		out[idx] = FG1_Episode_Rec_64{
			block_id = 3, world_or_arch = pair, policy_or_stage = h_idx, aux_tag = 0,
			status_code = st, stolen_rule_id = 0, flags = fl, seed_id = seed_id,
			ticks_or_steps = 96 if pair == 7 else (32 if h_idx == 0 else 64),
			evals_or_cost = 96 if pair == 7 else (32 if h_idx == 0 else 64),
			metric_a_q10 = acc, metric_b_q10 = rr, metric_c_i32 = mc, metric_d_i32 = md,
			capsule_digest = 0, etho_digest = dg, final_state_h = fsh,
		}
	}
}

fg1_run_f3 :: proc(out: []FG1_Episode_Rec_64, n_threads: int) {
	ctx := FG1_F3_Ctx{mm_v = fg1_mother_from_ml(ml.ml_make_mother())}
	fg1_run_parallel(out, n_threads, &ctx, fg1_f3_range)
}
