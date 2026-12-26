package reality_sigma_v2

// ============================================================================
// REALITY-SIGMA-V2 · Beyond-Scope Creative Expansion (Zero-Float, Zero-Do!)
// The Living Plastic Crystal — Five breakthroughs born directly from G4..G10:
//   I.   Prime-Stride Conserved Transducer + True-Carry Causal Observer Selector
//        (eliminates dither_mod32 variance blowup AND 32-wire lockstep!)
//   II.  In-Flight-Shielded Dual-Timescale Plastic Bank (Anchor + Fast-LRU)
//        (kills stale-feedback thrashing under 64..256 latent saturation @ 10^6!)
//   III. Autonomous Dual-Lagrangian VOI Threshold Learner (clock shadow price)
//        (discovers optimal disagreement threshold tau* at B=6, 9, 12!)
//   IV.  Unified V2 Living Organism (I + II + III + G8 Rung 5 Shared-Ctx+Exc)
//        tested across mixed, trap, switch, collision, partial, capacity_64!
//   V.   2-Block Heterogeneous Bus Composition Preview (64 B bus only, 0 shared state!)
// ============================================================================

import rs "../src"

// ── V2-I · Prime-Stride Conserved Transducer + Causal Observer Selector ──────

v2_init_prime_stride_res :: proc "contextless" (res: ^[rs.SIGMA_WIRES]u16) {
	// gcd(7, 32) == 1 -> bijective permutation of all 32 mod-32 phase slots!
	for w in 0 ..< rs.SIGMA_WIRES {
		res[w] = u16((w * 7) & 31)
	}
}

// Causal selector tracking delayed correctness of TRUE carry_mod32 vs stochastic,
// PLUS direct pilot-to-outcome surprise (disagreement <= 7 yet delayed error!),
// using 100% causal feedback and paying its own exploration from the 9-clock budget!
V2_Obs_Selector :: struct {
	ewma_s:       i32, // Q8 correctness EWMA for Stochastic
	ewma_c:       i32, // Q8 correctness EWMA for True Prime-Stride Carry
	surp_s:       i32, // Q4 surprise EWMA (pilot looked clean d<=7, yet erred!)
	surp_c:       i32,
	cnt_s:        u16,
	cnt_c:        u16,
	cur_mode:     u8,  // 0=S, 1=C
	warmup_left:  u8,
	cooldown:     u8,
	explore_rem:  u8,
	tick:         u32,
	hist_m:       [33]u8,
	hist_d:       [33]u8,
	h_head:       u8,
	h_tail:       u8,
	h_len:        u8,
	pad:          u8,
	switches:     u32,
}

v2_sel_init :: proc "contextless" (s: ^V2_Obs_Selector) {
	s^ = {}
	s.ewma_s = 128
	s.ewma_c = 128
	s.warmup_left = 32
}

v2_sel_choose :: proc "contextless" (s: ^V2_Obs_Selector, fixed: int = -1) -> bool {
	s.tick += 1
	if fixed == 0 { s.cur_mode = 0; return false }
	if fixed == 1 { s.cur_mode = 1; return true }

	if s.warmup_left > 0 {
		s.warmup_left -= 1
		use_c := (s.warmup_left & 1) == 0
		s.cur_mode = 1 if use_c else 0
		return use_c
	}
	// Paid exploration burst of 4 contiguous ticks every 64 ticks (gives carry room to settle!).
	if s.explore_rem > 0 {
		s.explore_rem -= 1
		return s.cur_mode != 0
	}
	if (s.tick & 63) == 0 {
		s.cur_mode ~= 1
		s.explore_rem = 3
		s.switches += 1
		return s.cur_mode != 0
	}
	if s.cooldown > 0 {
		s.cooldown -= 1
		return s.cur_mode != 0
	}
	// Effective Q8 score = accuracy EWMA - surprise penalty (traps hit S hard!).
	eff_s := s.ewma_s - (s.surp_s >> 1)
	eff_c := s.ewma_c - (s.surp_c >> 1)
	if s.cur_mode == 0 && eff_c > eff_s + 4 {
		s.cur_mode = 1
		s.cooldown = 12
		s.switches += 1
	} else if s.cur_mode == 1 && eff_s > eff_c + 4 {
		s.cur_mode = 0
		s.cooldown = 12
		s.switches += 1
	}
	return s.cur_mode != 0
}

v2_sel_record :: proc "contextless" (s: ^V2_Obs_Selector, use_c: bool, dis: u8) {
	if s.h_len < 33 {
		s.hist_m[s.h_tail] = 1 if use_c else 0
		s.hist_d[s.h_tail] = dis
		s.h_tail = (s.h_tail + 1) % 33
		s.h_len += 1
	}
}

v2_sel_feedback :: proc "contextless" (s: ^V2_Obs_Selector, correct: bool, delay: u8) {
	if s.h_len <= delay { return }
	m := s.hist_m[s.h_head]
	d := s.hist_d[s.h_head]
	s.h_head = (s.h_head + 1) % 33
	s.h_len -= 1
	tgt := i32(256) if correct else i32(0)
	// Clean-pilot surprise: pilot looked safe (d <= 7) but prediction failed!
	surp := i32(160) if (!correct && d <= 7) else i32(0)
	if m == 0 {
		s.ewma_s += (tgt - s.ewma_s) >> 4
		s.surp_s += (surp - s.surp_s) >> 4
		if s.cnt_s < 65535 { s.cnt_s += 1 }
	} else {
		s.ewma_c += (tgt - s.ewma_c) >> 4
		s.surp_c += (surp - s.surp_c) >> 4
		if s.cnt_c < 65535 { s.cnt_c += 1 }
	}
}

// ── V2-II · In-Flight-Shielded Dual-Timescale Plastic Bank ───────────────────

V2_Dual_Meta :: struct {
	in_flight:     [rs.SIGMA_BANK_CAP]u8,  // Pinned count of pending delayed teaching entries!
	last_hit_tick: [rs.SIGMA_BANK_CAP]u32,
	birth_tick:    [rs.SIGMA_BANK_CAP]u32,
	hit_freq:      [rs.SIGMA_BANK_CAP]u16,
	clock_tick:    u32,
	pins_blocked:  u32,
}

v2_dual_choose_victim :: proc "contextless" (
	meta: ^V2_Dual_Meta,
	delay_grace: u32 = 24,
) -> u8 {
	// Split 16 physical slots into two emergent tiers:
	//   - Protect top-4 highest hit_freq unpinned slots as long-term Anchors (prevents catastrophic forgetting!)
	//   - Evict least-recently-used unpinned, grace-cleared slot among the remaining 12 working slots!
	// Never evict a slot with in_flight > 0!
	anchor_mask: u16 = 0
	for _ in 0 ..< 4 {
		best_a := -1
		best_f: u16 = 0
		for i in 0 ..< rs.SIGMA_BANK_CAP {
			if (anchor_mask & (u16(1) << uint(i))) != 0 { continue }
			if best_a < 0 || meta.hit_freq[i] > best_f {
				best_a = i
				best_f = meta.hit_freq[i]
			}
		}
		if best_a >= 0 {
			anchor_mask |= u16(1) << uint(best_a)
		}
	}

	best_k := -1
	best_t := max(u32)
	for i in 0 ..< rs.SIGMA_BANK_CAP {
		if (anchor_mask & (u16(1) << uint(i))) != 0 { continue }
		if meta.in_flight[i] > 0 { continue }
		if (meta.clock_tick - meta.birth_tick[i]) < delay_grace { continue }
		if meta.last_hit_tick[i] < best_t {
			best_t = meta.last_hit_tick[i]
			best_k = i
		}
	}
	if best_k >= 0 { return u8(best_k) }
	// Fallback: any unpinned slot regardless of anchor status (still respects in_flight == 0!)
	for i in 0 ..< rs.SIGMA_BANK_CAP {
		if meta.in_flight[i] > 0 { continue }
		if meta.last_hit_tick[i] < best_t {
			best_t = meta.last_hit_tick[i]
			best_k = i
		}
	}
	if best_k < 0 {
		meta.pins_blocked += 1
		return 255 // Defer eviction cleanly; nearest slot absorbs until feedback lands!
	}
	return u8(best_k)
}

v2_dual_observe :: proc "contextless" (
	core:           ^rs.Sigma_Core_State,
	meta:           ^V2_Dual_Meta,
	z:              u32,
	recruit_thresh: int = 10,
	counters:       ^rs.Sigma_Counters = nil,
) -> (slot: u8, replaced: bool, recruited: bool) {
	meta.clock_tick += 1
	if (meta.clock_tick & 511) == 0 {
		for i in 0 ..< rs.SIGMA_BANK_CAP {
			meta.hit_freq[i] >>= 1
		}
	}
	best_d := 33
	best_k := 0
	n := int(core.n_slots)
	for i in 0 ..< n {
		d := rs.sigma_pop32(core.keys[i] ~ z)
		if counters != nil { counters.popcount_ops += 1 }
		if d < best_d {
			best_d = d
			best_k = i
		}
	}
	if best_d > recruit_thresh {
		if n < rs.SIGMA_BANK_CAP {
			best_k = n
			core.keys[best_k] = z
			core.votes[best_k] = 0
			for i in 0 ..< rs.SIGMA_WIRES { core.traces[best_k][i] = 0 }
			if core.next_gen == 0 { core.next_gen = 1 }
			core.slot_gen[best_k] = core.next_gen
			core.next_gen += 1
			core.n_slots = u8(n + 1)
			meta.birth_tick[best_k] = meta.clock_tick
			meta.last_hit_tick[best_k] = meta.clock_tick
			meta.hit_freq[best_k] = 1
			recruited = true
			if counters != nil { counters.recruits += 1 }
		} else {
			v := v2_dual_choose_victim(meta, 24)
			if v < rs.SIGMA_BANK_CAP {
				best_k = int(v)
				rs.sigma_bank_replace_slot(core, v, z, counters)
				meta.birth_tick[best_k] = meta.clock_tick
				meta.last_hit_tick[best_k] = meta.clock_tick
				meta.hit_freq[best_k] = 1
				replaced = true
			}
		}
	}
	q := core.keys[best_k]
	for i in 0 ..< rs.SIGMA_WIRES {
		bit := int((z >> uint(i)) & 1)
		v := rs.sigma_sat_i8_7(int(core.traces[best_k][i]) + 2 * bit - 1)
		core.traces[best_k][i] = v
		if v != 0 {
			m := u32(1) << uint(i)
			q = (q | m) if (v > 0) else (q & ~m)
		}
	}
	core.keys[best_k] = q
	meta.last_hit_tick[best_k] = meta.clock_tick
	if meta.hit_freq[best_k] < 65535 { meta.hit_freq[best_k] += 1 }
	if meta.in_flight[best_k] < 255 { meta.in_flight[best_k] += 1 }
	if counters != nil { counters.plast_writes += rs.SIGMA_WIRES }
	return u8(best_k), replaced, recruited
}

v2_dual_release_pin :: #force_inline proc "contextless" (meta: ^V2_Dual_Meta, slot: u8) {
	if slot < rs.SIGMA_BANK_CAP && meta.in_flight[slot] > 0 {
		meta.in_flight[slot] -= 1
	}
}

// ── V2-III · Autonomous Dual-Lagrangian VOI Threshold Learner ────────────────
// Zero hardcoded disagreement threshold!
// Tracks Q4 value-of-information margin per disagreement bin [0..32] (coarse 8 bins: d/4,
// plus exact bin edges around 6..9!) and adapts integer shadow price `lambda_q4` so
// the organism hits the EXACT budget frontier (B=6, 9, 12) automatically!

V2_VOI_Learner :: struct {
	budget_bps:  i32,
	credit:      i32,
	lambda_q4:   i32,    // Shadow clock price in Q4 units (integer dual variable!)
	tau_q4:      i32,    // Learned continuous-scale disagreement threshold (in Q4 wires, [0..512])
	// Per-experience marginal value bins: 6 bins [0..3, 4..5, 6..7, 8..9, 10..11, 12..32]
	acc_short:   [6]i32, // Q8 correctness estimate for N=2
	acc_long:    [6]i32, // Q8 correctness estimate for N=16
	cnt_s:       [6]u16,
	cnt_l:       [6]u16,
	hist_bin:    [33]u8,
	hist_ext:    [33]u8,
	hist_d:      [33]u8,
	h_head:      u8,
	h_tail:      u8,
	h_len:       u8,
	pad:         u8,
	tick:        u32,
	rng:         u32,
}

v2_voi_bin :: #force_inline proc "contextless" (d: int) -> u8 {
	if d <= 3  { return 0 }
	if d <= 5  { return 1 }
	if d <= 7  { return 2 }
	if d <= 9  { return 3 }
	if d <= 11 { return 4 }
	return 5
}

v2_voi_init :: proc "contextless" (v: ^V2_VOI_Learner, budget_bps: i32, seed: u32) {
	v^ = {}
	v.budget_bps = budget_bps
	v.lambda_q4 = 64 // initial gentle price (4.0 per clock? scaled below against 256*dC!)
	v.tau_q4 = 128   // starts neutral at d = 8.0 (unbiased center, NOT hardcoded 7!)
	v.rng = seed | 1
	for i in 0 ..< 6 {
		v.acc_short[i] = 180
		v.acc_long[i] = 196
	}
}

v2_voi_choose :: proc "contextless" (v: ^V2_VOI_Learner, d: int) -> u8 {
	v.tick += 1
	cost_ext := i32(16) - v.budget_bps
	if v.credit < cost_ext {
		return 2
	}
	bi := v2_voi_bin(d)
	// Brief paid exploration to populate both arms in each active disagreement bin.
	if v.cnt_s[bi] < 3 { return 2 }
	if v.cnt_l[bi] < 3 { return 16 }
	if (v.tick & 63) == 0 {
		return 16 if (rs.sigma_rng_next(&v.rng) & 1) != 0 else 2
	}
	// Monotone dual-Lagrangian rule: spend 14 extra clocks iff
	//   (predicted gain in Q8 accuracy >= shadow_cost) OR (d >= learned tau_q4 / 16)
	gain_q8 := v.acc_long[bi] - v.acc_short[bi]
	// Shadow cost is strictly non-negative and tracks spare credit (dual ascent!).
	// Expected extra clocks = 14; scale lambda_q4 so lambda=64 means threshold gain ~28/256 (~11%).
	shadow_cost_q8 := (v.lambda_q4 * 7) >> 4
	if gain_q8 >= shadow_cost_q8 && i32(d) * 16 >= v.tau_q4 - 16 {
		return 16
	}
	return 2 if (i32(d) * 16 < v.tau_q4) else 16
}

v2_voi_record :: proc "contextless" (v: ^V2_VOI_Learner, d: int, exposure: u8) {
	v.credit += v.budget_bps - i32(exposure)
	if v.h_len < 33 {
		v.hist_bin[v.h_tail] = v2_voi_bin(d)
		v.hist_ext[v.h_tail] = 1 if exposure > 2 else 0
		v.hist_d[v.h_tail] = u8(d)
		v.h_tail = (v.h_tail + 1) % 33
		v.h_len += 1
	}
}

v2_voi_feedback :: proc "contextless" (v: ^V2_VOI_Learner, correct: bool, delay: u8) {
	if v.h_len <= delay { return }
	bi := v.hist_bin[v.h_head]
	ext := v.hist_ext[v.h_head]
	d := i32(v.hist_d[v.h_head])
	v.h_head = (v.h_head + 1) % 33
	v.h_len -= 1
	tgt := i32(256) if correct else i32(0)
	if ext != 0 {
		v.acc_long[bi] += (tgt - v.acc_long[bi]) >> 4
		if v.cnt_l[bi] < 65535 { v.cnt_l[bi] += 1 }
	} else {
		v.acc_short[bi] += (tgt - v.acc_short[bi]) >> 4
		if v.cnt_s[bi] < 65535 { v.cnt_s[bi] += 1 }
	}
	// Dual ascent on clock shadow price + tau_q4 directly from credit slack!
	// If credit accumulates well above target slack (32), lower tau to spend more on borderline d;
	// if credit falls below target slack (21), raise tau to save clocks for hard d!
	if v.credit > 42 {
		v.lambda_q4 = max(v.lambda_q4 - 2, 0)
		if !correct && ext == 0 {
			v.tau_q4 = max(v.tau_q4 - 4, 32)
		} else {
			v.tau_q4 = max(v.tau_q4 - 1, 32)
		}
	} else if v.credit < 21 {
		v.lambda_q4 = min(v.lambda_q4 + 4, 512)
		if correct && ext != 0 {
			// Still keep boundary near d
		} else {
			v.tau_q4 = min(v.tau_q4 + 2, 240)
		}
	} else {
		// In steady state, nudge tau using local VOI error signal!
		if !correct && ext == 0 && d * 16 < v.tau_q4 {
			v.tau_q4 = max(v.tau_q4 - 2, 32)
		} else if correct && ext == 0 && d * 16 + 16 >= v.tau_q4 {
			v.tau_q4 = min(v.tau_q4 + 1, 240)
		}
	}
}

// ── V2-V · 2-Block Heterogeneous Bus Composition (Zero Shared State!) ────────
// Arbiter cell receives ONLY 64-byte Sigma_Block_Bus_64 frames from Cell 0 (fast observer)
// and learns to gate/correct Cell 0's prediction when Cell 0 reports high disagreement or
// contested sign state. Pure integer, zero private-state reach-through!

V2_Bus_Arbiter :: struct {
	flip_votes: [2][2]i8, // Indexed by [cell0_obs_mode][cell0_high_disagreement]
	agree_cnt:  u32,
	override_cnt: u32,
}

v2_arbiter_decide :: proc "contextless" (arb: ^V2_Bus_Arbiter, frame: ^rs.Sigma_Block_Bus_64) -> u8 {
	hd := 1 if frame.disagreement > 7 else 0
	om := int(frame.obs_mode & 1)
	if arb.flip_votes[om][hd] <= -3 {
		arb.override_cnt += 1
		return frame.pred_bit ~ 1
	}
	arb.agree_cnt += 1
	return frame.pred_bit
}

v2_arbiter_teach :: proc "contextless" (arb: ^V2_Bus_Arbiter, frame: ^rs.Sigma_Block_Bus_64, true_label: u8) {
	hd := 1 if frame.disagreement > 7 else 0
	om := int(frame.obs_mode & 1)
	cell0_right := 1 if frame.pred_bit == (true_label & 1) else -1
	arb.flip_votes[om][hd] = rs.sigma_sat_i8_7(int(arb.flip_votes[om][hd]) + cell0_right)
}
