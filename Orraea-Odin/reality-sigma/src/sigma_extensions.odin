package reality_sigma

// ============================================================================
// G6–G10 Independent Removable Scientific Extensions (Zero-Float Integer Only)
// Each extension is self-contained and cleanly switchable for the Sigma_0..Sigma_4
// subtraction-paradox ladder!
// ============================================================================

// ── G6 · Adaptive Observation Mechanism Selection ({Stochastic, Conserved}) ──

Obs_Select_Mode :: enum u8 {
	Fixed_Stochastic  = 0,
	Fixed_Conserved   = 1,
	Random_50_50      = 2,
	Alternating       = 3,
	Adaptive_Causal   = 4, // Bounded integer evidence selector (pays own exploration!)
	Oracle_Upper      = 5, // Explicitly labeled non-causal oracle upper bound
}

// 32-byte causal selector state (zero environment IDs, zero future labels!).
// Signal idea:
//   - Tracks per-mode delayed correctness EWMA (Q8, integer shift) +
//   - Tracks delayed prediction flips after pilot looked "clean" (disagreement <= 7)
//     and persistent low/high disagreement autocorrelation!
//   - Uses bounded UCB-free epsilon-flip exploration paid strictly out of the SAME
//     9-clock budget (no free second observer!).
Obs_Selector_State :: struct {
	score_s:        i32, // Q8 integer correctness score for Stochastic
	score_c:        i32, // Q8 integer correctness score for Conserved
	cnt_s:          u16,
	cnt_c:          u16,
	clean_err_s:    i32, // Count of errors when pilot looked clean (d <= 7) in S
	clean_err_c:    i32, // Count of errors when pilot looked clean (d <= 7) in C
	cooldown:       u8,
	cur_mode:       u8,  // 0=S, 1=C
	alt_bit:        u8,
	explore_period: u8,
	tick:           u32,
	hist_mode:      [33]u8, // Delayed mode attribution aligned with feedback queue
	hist_d:         [33]u8, // Delayed pilot disagreement aligned with feedback queue
	h_head:         u8,
	h_tail:         u8,
	h_len:          u8,
	pad:            u8,
}

obs_selector_init :: proc "contextless" (s: ^Obs_Selector_State, explore_period: u8 = 24) {
	s^ = {}
	s.score_s = 128
	s.score_c = 128
	s.explore_period = explore_period if explore_period >= 4 else 4
}

obs_selector_choose :: proc "contextless" (
	s:          ^Obs_Selector_State,
	sel_mode:   Obs_Select_Mode,
	rng:        ^u32,
	oracle_use_c: bool,
) -> (use_conserved: bool) {
	s.tick += 1
	switch sel_mode {
	case .Fixed_Stochastic:
		use_conserved = false
	case .Fixed_Conserved:
		use_conserved = true
	case .Random_50_50:
		use_conserved = (sigma_rng_next(rng) & 1) != 0
	case .Alternating:
		use_conserved = (s.alt_bit & 1) != 0
		s.alt_bit ~= 1
	case .Oracle_Upper:
		use_conserved = oracle_use_c
	case .Adaptive_Causal:
		// Paid exploration: periodically sample minority mode for 1 experience (zero free look!).
		if s.tick <= 16 {
			use_conserved = (s.tick & 1) == 0
		} else if s.explore_period > 0 && (s.tick % u32(s.explore_period)) == 0 {
			use_conserved = (s.cur_mode == 0)
		} else {
			// Compare Q8 causal correctness score with clean-pilot penalty (traps punish S!).
			eff_s := s.score_s - (s.clean_err_s >> 2)
			eff_c := s.score_c - (s.clean_err_c >> 2)
			if eff_c > eff_s + 2 {
				use_conserved = true
			} else if eff_s > eff_c + 2 {
				use_conserved = false
			} else {
				use_conserved = (s.cur_mode != 0)
			}
		}
	}
	s.cur_mode = 1 if use_conserved else 0
	return use_conserved
}

obs_selector_record_obs :: proc "contextless" (s: ^Obs_Selector_State, use_conserved: bool, disagreement: u8) {
	if s.h_len < 33 {
		s.hist_mode[s.h_tail] = 1 if use_conserved else 0
		s.hist_d[s.h_tail] = disagreement
		s.h_tail = (s.h_tail + 1) % 33
		s.h_len += 1
	}
}

obs_selector_apply_feedback :: proc "contextless" (s: ^Obs_Selector_State, correct: bool, delay: u8) {
	if s.h_len <= delay {
		return
	}
	m := s.hist_mode[s.h_head]
	d := s.hist_d[s.h_head]
	s.h_head = (s.h_head + 1) % 33
	s.h_len -= 1
	target := i32(256) if correct else i32(0)
	if m == 0 {
		s.score_s += (target - s.score_s) >> 4
		if s.cnt_s < 65535 { s.cnt_s += 1 }
		if d <= 7 {
			if !correct {
				s.clean_err_s = min(s.clean_err_s + 4, 256)
			} else {
				s.clean_err_s = max(s.clean_err_s - 1, 0)
			}
		}
	} else {
		s.score_c += (target - s.score_c) >> 4
		if s.cnt_c < 65535 { s.cnt_c += 1 }
		if d <= 7 {
			if !correct {
				s.clean_err_c = min(s.clean_err_c + 4, 256)
			} else {
				s.clean_err_c = max(s.clean_err_c - 1, 0)
			}
		}
	}
}

// ── G7 · Representation Replacement Policy Ladder (Beyond Capacity) ──────────

Replace_Policy :: enum u8 {
	Freeze_Cap        = 0, // Never replace once full (nearest slot absorbs)
	Random_Replace    = 1,
	FIFO              = 2,
	LRU               = 3, // Recency-based
	LFU               = 4, // Frequency-based
	Evidence_Plastic  = 5, // Bounded age + stability + confidence + recency + interference
}

// Bounded metadata for 16 physical slots (zero heap allocation, pure integers).
Capacity_Meta :: struct {
	birth_tick:    [SIGMA_BANK_CAP]u32,
	last_hit_tick: [SIGMA_BANK_CAP]u32,
	hit_freq:      [SIGMA_BANK_CAP]u16, // Saturating, halved on periodic aging
	stability:     [SIGMA_BANK_CAP]u16, // Sum of |trace| stability score
	conflict_cnt:  [SIGMA_BANK_CAP]u8,  // Interference counter (misclassification streaks)
	fifo_ptr:      u8,
	pad:           [3]u8,
	clock_tick:    u32,
}

sigma_cap_choose_victim :: proc "contextless" (
	core:   ^Sigma_Core_State,
	meta:   ^Capacity_Meta,
	policy: Replace_Policy,
	rng:    ^u32,
) -> u8 {
	switch policy {
	case .Freeze_Cap:
		return 255
	case .Random_Replace:
		return u8(sigma_rng_next(rng) & 15)
	case .FIFO:
		v := meta.fifo_ptr
		meta.fifo_ptr = (meta.fifo_ptr + 1) & 15
		return v
	case .LRU:
		best_k := u8(0)
		best_t := meta.last_hit_tick[0]
		for i in 1 ..< SIGMA_BANK_CAP {
			if meta.last_hit_tick[i] < best_t {
				best_t = meta.last_hit_tick[i]
				best_k = u8(i)
			}
		}
		return best_k
	case .LFU:
		best_k := u8(0)
		best_f := meta.hit_freq[0]
		for i in 1 ..< SIGMA_BANK_CAP {
			if meta.hit_freq[i] < best_f || (meta.hit_freq[i] == best_f && meta.last_hit_tick[i] < meta.last_hit_tick[best_k]) {
				best_f = meta.hit_freq[i]
				best_k = u8(i)
			}
		}
		return best_k
	case .Evidence_Plastic:
		// Lowest retention utility = (recency_credit + freq_credit + conf_credit + stab_credit - interference_pen).
		best_k := u8(0)
		best_u := max(i32)
		for i in 0 ..< SIGMA_BANK_CAP {
			age := meta.clock_tick - meta.last_hit_tick[i]
			// Recency decays in buckets of 64 ticks (bounded 0..64)
			rec_pen := i32(min(age >> 4, 256))
			freq_c := i32(min(u32(meta.hit_freq[i]), 64)) * 2
			conf_c := i32(sigma_iabs_i8(core.votes[i])) * 6
			stab_c := i32(meta.stability[i] >> 4)
			int_pen := i32(meta.conflict_cnt[i]) * 8
			util := freq_c + conf_c + stab_c - rec_pen - int_pen
			if util < best_u {
				best_u = util
				best_k = u8(i)
			}
		}
		return best_k
	}
	return 255
}

sigma_cap_observe_bank :: proc "contextless" (
	core:           ^Sigma_Core_State,
	meta:           ^Capacity_Meta,
	z:              u32,
	replace_policy: Replace_Policy,
	rng:            ^u32,
	recruit_thresh: int = 10,
	counters:       ^Sigma_Counters = nil,
) -> (slot: u8, replaced: bool, recruited: bool) {
	meta.clock_tick += 1
	// Gentle periodic frequency halving (prevents permanent fossilization of vanished classes!).
	if (meta.clock_tick & 255) == 0 {
		for i in 0 ..< SIGMA_BANK_CAP {
			meta.hit_freq[i] >>= 1
			if meta.conflict_cnt[i] > 0 {
				meta.conflict_cnt[i] -= 1
			}
		}
	}

	best_d := 33
	best_k := 0
	n := int(core.n_slots)
	for i in 0 ..< n {
		d := sigma_pop32(core.keys[i] ~ z)
		if counters != nil { counters.popcount_ops += 1 }
		if d < best_d {
			best_d = d
			best_k = i
		}
	}

	if best_d > recruit_thresh {
		if n < SIGMA_BANK_CAP {
			best_k = n
			core.keys[best_k] = z
			core.votes[best_k] = 0
			for i in 0 ..< SIGMA_WIRES { core.traces[best_k][i] = 0 }
			if core.next_gen == 0 { core.next_gen = 1 }
			core.slot_gen[best_k] = core.next_gen
			core.next_gen += 1
			core.n_slots = u8(n + 1)
			meta.birth_tick[best_k] = meta.clock_tick
			meta.last_hit_tick[best_k] = meta.clock_tick
			meta.hit_freq[best_k] = 1
			meta.stability[best_k] = 0
			meta.conflict_cnt[best_k] = 0
			recruited = true
			if counters != nil { counters.recruits += 1 }
		} else if replace_policy != .Freeze_Cap {
			v := sigma_cap_choose_victim(core, meta, replace_policy, rng)
			if v < SIGMA_BANK_CAP {
				best_k = int(v)
				sigma_bank_replace_slot(core, v, z, counters)
				meta.birth_tick[best_k] = meta.clock_tick
				meta.last_hit_tick[best_k] = meta.clock_tick
				meta.hit_freq[best_k] = 1
				meta.stability[best_k] = 0
				meta.conflict_cnt[best_k] = 0
				replaced = true
			}
		}
	}

	// Update prototype counters (plastic!)
	q := core.keys[best_k]
	stab: u16 = 0
	for i in 0 ..< SIGMA_WIRES {
		bit := int((z >> uint(i)) & 1)
		v := sigma_sat_i8_7(int(core.traces[best_k][i]) + 2 * bit - 1)
		core.traces[best_k][i] = v
		if v != 0 {
			m := u32(1) << uint(i)
			q = (q | m) if (v > 0) else (q & ~m)
		}
		stab += u16(sigma_iabs_i8(v))
	}
	core.keys[best_k] = q
	meta.last_hit_tick[best_k] = meta.clock_tick
	if meta.hit_freq[best_k] < 65535 { meta.hit_freq[best_k] += 1 }
	meta.stability[best_k] = stab
	if counters != nil { counters.plast_writes += SIGMA_WIRES }
	return u8(best_k), replaced, recruited
}

// ── G8 · Localized Historical Interpretation Ladder (5 Rungs) ────────────────

Hist_Mode :: enum u8 {
	Single_Destructive   = 0, // Rung 1: original single vote per slot
	Global_Reversible    = 1, // Rung 2: inherited mirror (negative control!)
	Per_Slot_Reversible  = 2, // Rung 3: localized flip bit + contradiction counter per slot
	Multi_Assoc_K2       = 3, // Rung 4: K=2 bounded historical associations per slot
	Shared_Ctx_Localized = 4, // Rung 5: K=4 shared bank contexts + local per-slot exception override!
}

HIST_MAX_CTX :: 4

History_Bank :: struct {
	mode:         Hist_Mode,
	// Rung 2 (global mirror)
	g_sign:       u8,
	g_cnt:        u8,
	// Rung 3 (per-slot reversible)
	s_sign:       [SIGMA_BANK_CAP]u8,
	s_cnt:        [SIGMA_BANK_CAP]u8,
	// Rung 4 (per-slot K=2 bounded associations)
	m2_votes:     [SIGMA_BANK_CAP][2]i8,
	m2_active:    [SIGMA_BANK_CAP]u8, // 0 or 1
	m2_cnt:       [SIGMA_BANK_CAP]u8,
	// Rung 5 (K=4 shared bank contexts + per-slot override!)
	ctx_votes:    [HIST_MAX_CTX][SIGMA_BANK_CAP]i8,
	ctx_used:     [HIST_MAX_CTX]u8,
	ctx_err:      [HIST_MAX_CTX]i16, // Recent contradiction CUSUM per context
	slot_exc:     [SIGMA_BANK_CAP]u8, // Local exception flip bit when ONLY this slot reversed
	slot_exc_cnt: [SIGMA_BANK_CAP]u8,
	active_ctx:   u8,
	n_ctx:        u8,
	switches:     u32,
	false_sw:     u32,
}

hist_init :: proc "contextless" (h: ^History_Bank, mode: Hist_Mode) {
	h^ = {}
	h.mode = mode
	h.n_ctx = 1
	h.ctx_used[0] = 1
}

hist_predict :: proc "contextless" (h: ^History_Bank, core: ^Sigma_Core_State, slot: u8) -> u8 {
	k := int(slot)
	switch h.mode {
	case .Single_Destructive:
		return 1 if core.votes[k] > 0 else 0
	case .Global_Reversible:
		return (1 if core.votes[k] > 0 else 0) ~ h.g_sign
	case .Per_Slot_Reversible:
		return (1 if core.votes[k] > 0 else 0) ~ h.s_sign[k]
	case .Multi_Assoc_K2:
		a := h.m2_active[k]
		return 1 if h.m2_votes[k][a] > 0 else 0
	case .Shared_Ctx_Localized:
		v := h.ctx_votes[h.active_ctx][k]
		return (1 if v > 0 else 0) ~ h.slot_exc[k]
	}
	return 0
}

// Updates association memory after delayed label arrives; returns true if a context switch occurred.
hist_teach :: proc "contextless" (h: ^History_Bank, core: ^Sigma_Core_State, slot: u8, label: u8) -> (switched: bool) {
	k := int(slot)
	v := label & 1
	switch h.mode {
	case .Single_Destructive:
		core.votes[k] = sigma_sat_i8_7(int(core.votes[k]) + 2 * int(v) - 1)
	case .Global_Reversible:
		if sigma_iabs_i8(core.votes[k]) >= 3 {
			pred := (u8(1) if core.votes[k] > 0 else u8(0)) ~ h.g_sign
			wrong := pred ~ v
			if wrong != 0 {
				h.g_cnt += 1
			} else {
				h.g_cnt = 0 if h.g_cnt <= 2 else (h.g_cnt - 2)
			}
			if h.g_cnt >= 4 {
				h.g_sign ~= 1
				h.g_cnt = 0
				h.switches += 1
				switched = true
			} else if wrong != 0 {
				return false
			}
		}
		tv := v ~ h.g_sign
		core.votes[k] = sigma_sat_i8_7(int(core.votes[k]) + 2 * int(tv) - 1)
	case .Per_Slot_Reversible:
		if sigma_iabs_i8(core.votes[k]) >= 3 {
			pred := (u8(1) if core.votes[k] > 0 else u8(0)) ~ h.s_sign[k]
			wrong := pred ~ v
			if wrong != 0 {
				h.s_cnt[k] += 1
			} else {
				h.s_cnt[k] = 0 if h.s_cnt[k] <= 2 else (h.s_cnt[k] - 2)
			}
			if h.s_cnt[k] >= 2 {
				// Flip ONLY this representation slot — zero collateral damage on unchanged slots!
				h.s_sign[k] ~= 1
				h.s_cnt[k] = 0
				h.switches += 1
				switched = true
			} else if wrong != 0 {
				return false
			}
		}
		tv := v ~ h.s_sign[k]
		core.votes[k] = sigma_sat_i8_7(int(core.votes[k]) + 2 * int(tv) - 1)
	case .Multi_Assoc_K2:
		a := h.m2_active[k]
		if sigma_iabs_i8(h.m2_votes[k][a]) >= 3 {
			pred := u8(1) if h.m2_votes[k][a] > 0 else u8(0)
			if pred != v {
				h.m2_cnt[k] += 1
				if h.m2_cnt[k] >= 2 {
					other := a ~ 1
					h.m2_active[k] = other
					h.m2_cnt[k] = 0
					h.switches += 1
					switched = true
					a = other
				} else {
					return false
				}
			} else {
				h.m2_cnt[k] = 0 if h.m2_cnt[k] <= 1 else (h.m2_cnt[k] - 1)
			}
		}
		h.m2_votes[k][a] = sigma_sat_i8_7(int(h.m2_votes[k][a]) + 2 * int(v) - 1)
	case .Shared_Ctx_Localized:
		// Track contradiction score against EVERY used context on slot k (integer Q1!).
		// Active context enjoys local exception bit for isolated partial reversals;
		// only if >= 3 distinct slots fail simultaneously (bank-wide CUSUM) do we switch/allocate a bank context!
		act := h.active_ctx
		cur_v := h.ctx_votes[act][k]
		cur_p := (u8(1) if cur_v > 0 else u8(0)) ~ h.slot_exc[k]
		cur_conf := sigma_iabs_i8(cur_v)

		for c := 0; c < int(h.n_ctx); c += 1 {
			cv := h.ctx_votes[c][k]
			if sigma_iabs_i8(cv) >= 3 {
				cp := u8(1) if cv > 0 else u8(0)
				if cp != v {
					h.ctx_err[c] = min(h.ctx_err[c] + 3, 200)
				} else {
					h.ctx_err[c] = max(h.ctx_err[c] - 2, 0)
				}
			}
		}

		// Local per-slot exception check (protects unchanged slots on partial reversal!).
		if cur_conf >= 3 {
			if cur_p != v {
				h.slot_exc_cnt[k] += 1
				if h.slot_exc_cnt[k] >= 2 {
					h.slot_exc[k] ~= 1
					h.slot_exc_cnt[k] = 0
					switched = true
				}
			} else {
				h.slot_exc_cnt[k] = 0 if h.slot_exc_cnt[k] <= 1 else (h.slot_exc_cnt[k] - 1)
			}
		}

		// Check if active context is undergoing a GLOBAL contradiction (multiple slots disagree!).
		if h.ctx_err[act] >= 12 {
			// Prefer recalling best existing historical context with strictly lower error!
			best_c := int(act)
			best_e := h.ctx_err[act]
			for c := 0; c < int(h.n_ctx); c += 1 {
				if c != int(act) && h.ctx_err[c] + 4 < best_e {
					best_e = h.ctx_err[c]
					best_c = c
				}
			}
			if best_c != int(act) {
				h.active_ctx = u8(best_c)
				for i in 0 ..< SIGMA_BANK_CAP {
					h.slot_exc[i] = 0
					h.slot_exc_cnt[i] = 0
				}
				h.ctx_err[act] = 0
				h.switches += 1
				switched = true
			} else if int(h.n_ctx) < HIST_MAX_CTX {
				nc := h.n_ctx
				h.n_ctx += 1
				h.ctx_used[nc] = 1
				h.active_ctx = nc
				for i in 0 ..< SIGMA_BANK_CAP {
					h.slot_exc[i] = 0
					h.slot_exc_cnt[i] = 0
				}
				h.ctx_err[act] = 0
				h.switches += 1
				switched = true
			}
		}

		// Write only if consistent with current interpretation (or low confidence).
		act = h.active_ctx
		tv := v ~ h.slot_exc[k]
		h.ctx_votes[act][k] = sigma_sat_i8_7(int(h.ctx_votes[act][k]) + 2 * int(tv) - 1)
	}
	return switched
}

// ── G9 · Autonomous Integer Measurement Expenditure Learner ──────────────────
// Learns disagreement threshold `tau` and per-bin extension preference directly
// from delayed utility U_t = alpha * C_t - beta * N_t under strict budget B_t >= 0!

Budget_Learner :: struct {
	budget_per_sample: i32,     // e.g. 6, 9, or 12
	credit:            i32,
	alpha:             i32,     // correctness reward (integer)
	beta:              i32,     // per-clock penalty (integer)
	tau:               i32,     // learned disagreement threshold [0..32]
	// 4 disagreement bins: [0..5], [6..7], [8..9], [10..32]
	u_short:           [4]i32,  // Q4 integer utility estimate for N=2
	u_long:            [4]i32,  // Q4 integer utility estimate for N=16
	cnt_short:         [4]u16,
	cnt_long:          [4]u16,
	hist_bin:          [33]u8,
	hist_ext:          [33]u8,
	h_head:            u8,
	h_tail:            u8,
	h_len:             u8,
	pad:               u8,
	tick:              u32,
}

budget_learner_init :: proc "contextless" (bl: ^Budget_Learner, budget_per_sample: i32, alpha: i32 = 32, beta: i32 = 1) {
	bl^ = {}
	bl.budget_per_sample = budget_per_sample
	bl.alpha = alpha
	bl.beta = beta
	bl.tau = 7
	for i in 0 ..< 4 {
		bl.u_short[i] = 160
		bl.u_long[i] = 160
	}
}

budget_bin_of_d :: #force_inline proc "contextless" (d: int) -> u8 {
	if d <= 5 { return 0 }
	if d <= 7 { return 1 }
	if d <= 9 { return 2 }
	return 3
}

budget_learner_choose :: proc "contextless" (bl: ^Budget_Learner, d: int, is_learned: bool) -> (n: u8) {
	bl.tick += 1
	cost_ext := i32(16) - bl.budget_per_sample
	if bl.credit < cost_ext {
		return 2
	}
	if !is_learned {
		return 16 if d > 7 else 2
	}
	bi := budget_bin_of_d(d)
	// Paid exploration: sample both arms in early window or every 32 ticks within credit!
	if bl.cnt_short[bi] < 4 {
		return 2
	}
	if bl.cnt_long[bi] < 4 {
		return 16
	}
	if (bl.tick & 31) == 0 {
		return 16 if bl.u_long[bi] < bl.u_short[bi] else 2
	}
	return 16 if bl.u_long[bi] > bl.u_short[bi] else 2
}

budget_learner_record :: proc "contextless" (bl: ^Budget_Learner, d: int, exposure: u8) {
	bl.credit += bl.budget_per_sample - i32(exposure)
	if bl.h_len < 33 {
		bl.hist_bin[bl.h_tail] = budget_bin_of_d(d)
		bl.hist_ext[bl.h_tail] = 1 if exposure > 2 else 0
		bl.h_tail = (bl.h_tail + 1) % 33
		bl.h_len += 1
	}
}

budget_learner_feedback :: proc "contextless" (bl: ^Budget_Learner, correct: bool, delay: u8) {
	if bl.h_len <= delay {
		return
	}
	bi := bl.hist_bin[bl.h_head]
	ext := bl.hist_ext[bl.h_head]
	bl.h_head = (bl.h_head + 1) % 33
	bl.h_len -= 1
	n := i32(16) if ext != 0 else i32(2)
	u := (bl.alpha if correct else i32(0)) - bl.beta * n
	u_q4 := u << 3
	if ext != 0 {
		bl.u_long[bi] += (u_q4 - bl.u_long[bi]) >> 4
		if bl.cnt_long[bi] < 65535 { bl.cnt_long[bi] += 1 }
	} else {
		bl.u_short[bi] += (u_q4 - bl.u_short[bi]) >> 4
		if bl.cnt_short[bi] < 65535 { bl.cnt_short[bi] += 1 }
	}
}
