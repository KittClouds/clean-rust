package prometheus_r2

// ============================================================================
// PANTHEON-PROMETHEUS-a001-R2 · Immutable Pre-Generated Environmental Histories
// All 16 Habitat Families (H00..H15) generated independently of any arm.
//
// Explicit shared-stochastic correlated noise (H05), genuine 2-state Markov
// bursty noise (H06), genuine multi-tick delivery delay/reordering/duplication/
// queue pressure/disconnection (H10..H14), and complementary QST-V3 + WALSHVEIL
// observation structures (H07). Zero floats, zero `do`.
// ============================================================================

import qst "../../../../qst-v3/src"

MAX_HIST_TICKS :: 256

Env_Tick :: struct {
	// Ground truth (Evaluator ONLY — never passed to Owners 2..8!)
	true_key_a:     u8,
	true_turned_a:  bool,
	true_key_b:     u8,   // 0..3
	true_target:    u8,   // 0..3
	regime_id:      u8,
	is_post_shift:  bool,
	is_return_reg:  bool,
	is_conflict:    bool,
	is_outage:      bool,
	err_a_occurred: bool, // ground-truth empirical habitat telemetry
	err_b_occurred: bool,
	shared_shock:   bool,
	burst_storm:    bool,

	// Admitted Observer A input (QST-V3 ONLY)
	qst_mask:       [4]u64,
	qst_onehot_in:  u8,
	obs_a_outage:   bool,
	root_id_a:      u32,

	// Admitted Observer B input (WALSHVEIL ONLY): 4 blocks x width 2 = dim 8 linear operator
	// y[row] = sum_col A[row, col] * x[col], where diagonal block b has diag_val[b] * I_2
	// and off-diagonal blocks (b != j) have strong cross_off[b][j] interference!
	wv_diag:        [4]i8,
	wv_cross_off:   [4][4]i8,
	wv_x:           [8]i8,
	obs_b_outage:   bool,
	root_id_b:      u32,

	// Transport impairment schedule (Transport ONLY)
	deliver_delay:  u8,
	reorder_delta:  i8,
	dup_extra:      u8,
	burst_fanin:    u8,   // extra background queue-pressure packets on H13
	link_down:      bool,
	corrupt_wire:   bool,
	do_retract:     bool,
	retract_root:   u32,
	retract_epoch:  u32,
}

Habitat_Stats :: struct {
	err_a_ticks:     u32,
	err_b_ticks:     u32,
	both_err_ticks:  u32, // for empirical correlation cov(A,B) = P(AB) - P(A)P(B)
	shock_ticks:     u32,
	storm_ticks:     u32,
	storm_lag1_both: u32, // for empirical lag-1 temporal dependence
	delay_sum:       u32,
	reorder_ticks:   u32,
	dup_ticks:       u32,
	disconnect_ticks:u32,
	outage_a_ticks:  u32,
	outage_b_ticks:  u32,
	conflict_ticks:  u32,
	corrupt_ticks:   u32,
	retract_ticks:   u32,
}

Env_History :: struct {
	habitat:        Habitat_Id,
	seed:           u64,
	length:         int,
	qst_k:          u16, // 16, 64, 256
	qst_w:          u8,  // 1, 1, 4
	sign_mode:      qst.Sign,
	complementary:  bool,
	history_digest: u64,
	stats:          Habitat_Stats,
	ticks:          [MAX_HIST_TICKS]Env_Tick,
}

// Helper: flip each bit of [W]u64 independently with probability p_num / 256 (power-of-two denom, zero div!)
@(private)
gen_flip_mask :: proc "contextless" (rng: ^R2_Rng, k: u16, p_256: u32) -> (flips: [4]u64, n_flipped: u32) {
	if p_256 == 0 { return {}, 0 }
	for i in 0 ..< int(k) {
		if u32(r2_rng_u64(rng) & 255) < p_256 {
			flips[i >> 6] |= u64(1) << uint(i & 63)
			n_flipped += 1
		}
	}
	return flips, n_flipped
}

// Helper: encode 2-bit class `cls` (0..3) into 4 diagonal block signs (+6 / -6):
//   block 0: bit0 (+6 if 1 else -6)
//   block 1: bit1 (+6 if 1 else -6)
//   block 2: bit0 ^ bit1 (+6 if 1 else -6) — parity redundancy
//   block 3: +6 (reference polarity)
// Wait: we use signed amplitudes (+6 / -6) and off-diagonal interference ±14..±22
// so raw unshielded F(x) is swamped, while WALSHVEIL recovers exact diagonal ±6!
@(private)
encode_wv_blocks :: proc "contextless" (cls: u8, invert_all: bool, flip_blk_mask: u8) -> (diag: [4]i8) {
	b0 := (cls & 1) != 0
	b1 := ((cls >> 1) & 1) != 0
	bp := b0 != b1
	diag[0] = 6 if b0 else -6
	diag[1] = 6 if b1 else -6
	diag[2] = 6 if bp else -6
	diag[3] = 6
	for i in 0 ..< 4 {
		if ((flip_blk_mask >> uint(i)) & 1) != 0 { diag[i] = -diag[i] }
		if invert_all { diag[i] = -diag[i] }
	}
	return diag
}

// Pre-generate an immutable environmental history (independent of any arm).
generate_history :: proc "contextless" (
	hist: ^Env_History,
	habitat: Habitat_Id,
	seed: u64,
	length_in: int,
	qst_k: u16,
	sign_mode: qst.Sign,
) {
	hist^ = {}
	L := clamp(length_in, 16, MAX_HIST_TICKS)
	hist.habitat = habitat
	hist.seed = seed
	hist.length = L
	hist.qst_k = qst_k
	hist.qst_w = 4 if qst_k == 256 else 1
	hist.sign_mode = sign_mode
	hist.complementary = (habitat == .H07_COMPLEMENTARY)

	rng := r2_rng_seed(seed ~ (u64(habitat) * 0x517C_C1B7_2722_0A95) ~ u64(qst_k))
	k_mask := u16(qst_k - 1)

	// Pick distinct regime keys from 0..<qst_k (guaranteed distinct low 2 bits for classes 0..3!)
	base_hi := (u16(r2_rng_u64(&rng)) & (k_mask & ~u16(3)))
	reg_keys: [4]u8
	for r in 0 ..< 4 {
		// Distinct keys across 0..<qst_k whose low 2 bits equal r
		hi := ((base_hi + u16(r * 4)) & (k_mask & ~u16(3)))
		reg_keys[r] = u8((hi | u16(r)) & k_mask)
	}
	base_cls := u8(r2_rng_u64(&rng) & 3)
	alt_cls := (base_cls + 1 + u8(r2_rng_u64(&rng) % 3)) & 3
	third_cls := (base_cls + 2) & 3
	if third_cls == alt_cls { third_cls = (base_cls + 3) & 3 }

	// Markov storm state for H06_BURSTY_NOISE
	storm := false
	prev_storm := false

	// Build immutable tick stream
	h_dig := u64(0x4849_5354_5232_0001)
	h_dig = r2_mix64(h_dig, u64(habitat) | (u64(L) << 8) | (u64(qst_k) << 24) | (u64(sign_mode) << 40))
	h_dig = r2_mix64(h_dig, seed)

	for t in 0 ..< L {
		tk := &hist.ticks[t]
		// Default stationary values
		cls_a := base_cls
		cls_b := base_cls
		turned := false
		reg_id := u8(0)

		p_a_256: u32 = 16 // ~6.25% mild baseline sign noise on A
		p_b_flip_256: u32 = 0 // Observer B block flip prob
		delay: u8 = 1
		reord: i8 = 0
		dup_x: u8 = 0
		fanin: u8 = 0
		l_down := false
		c_wire := false
		out_a := false
		out_b := false
		conflict := false
		post_sh := false
		ret_reg := false
		do_ret := false
		ret_root: u32 = 0
		ret_ep: u32 = 0
		sh_shock := false

		// Default distinct roots per tick (epoch 0, bits 0..31 for A, 32..63 for B)
		tk.root_id_a = u32(t & 31)
		tk.root_id_b = u32(32 + (t & 31))

		switch habitat {
		case .H00_CLEAN_STATIONARY:
			p_a_256 = 0
			p_b_flip_256 = 0
			delay = 1

		case .H01_ABRUPT_REVERSAL:
			p_a_256 = 20
			half := L >> 1
			if t >= half {
				cls_a = alt_cls
				cls_b = alt_cls
				turned = (sign_mode == .EITHER)
				reg_id = 1
				if t < half + 24 { post_sh = true }
			}

		case .H02_GRADUAL_TRANS:
			p_a_256 = 24
			t1 := L / 3
			t2 := (2 * L) / 3
			if t < t1 {
				cls_a = base_cls; cls_b = base_cls; reg_id = 0
			} else if t >= t2 {
				cls_a = alt_cls; cls_b = alt_cls; reg_id = 1
				if t < t2 + 16 { post_sh = true }
			} else {
				// Linear ramp probability of alt_cls across [t1, t2)
				span := max(1, t2 - t1)
				prog := u32(((t - t1) * 256) / span)
				if u32(r2_rng_u64(&rng) & 255) < prog {
					cls_a = alt_cls; cls_b = alt_cls; reg_id = 1
				} else {
					cls_a = base_cls; cls_b = base_cls; reg_id = 0
				}
			}

		case .H03_RAPID_CHANGES:
			p_a_256 = 16
			phase := (t >> 4) & 3 // switches every 16 ticks
			reg_id = u8(phase)
			cls_a = (base_cls + u8(phase)) & 3
			cls_b = cls_a
			if (t & 15) < 6 && t >= 16 { post_sh = true }

		case .H04_INDEP_NOISE:
			// Independent noise on A and B (two independent RNG draws, no shared shock)
			p_a_256 = 56 // ~21.9% sign flip rate on QST-V3
			p_b_flip_256 = 56 // ~21.9% independent block flip rate on WALSHVEIL
			if t >= (L >> 1) { cls_a = alt_cls; cls_b = alt_cls; reg_id = 1 }

		case .H05_SHARED_CORR:
			// EXPLICIT SHARED STOCHASTIC SHOCK Z_t corrupting BOTH A and B simultaneously!
			if t >= (L >> 1) { cls_a = alt_cls; cls_b = alt_cls; reg_id = 1 }
			// Base low independent noise + explicit shared shock (P(Z_t=1) = 48/256 = 18.75%)
			if u32(r2_rng_u64(&rng) & 255) < 48 {
				sh_shock = true
				p_a_256 = 160 // heavy corruption on A during shared shock
				p_b_flip_256 = 224 // simultaneous heavy corruption on B during shared shock
			} else {
				p_a_256 = 12
				p_b_flip_256 = 8
			}

		case .H06_BURSTY_NOISE:
			// EXPLICIT 2-state Markov chain: P(CALM->STORM)=1/16, P(STORM->STORM)=7/8
			if t >= (L >> 1) { cls_a = alt_cls; cls_b = alt_cls; reg_id = 1 }
			if storm {
				if (r2_rng_u64(&rng) & 7) == 0 { storm = false } // stay prob 7/8
			} else {
				if (r2_rng_u64(&rng) & 15) == 0 { storm = true } // enter prob 1/16
			}
			tk.burst_storm = storm
			if storm {
				p_a_256 = 112 // ~43.75% storm sign noise
				p_b_flip_256 = 140
			} else {
				p_a_256 = 8
				p_b_flip_256 = 4
			}

		case .H07_COMPLEMENTARY:
			// Genuine unconfounded complementary observers (8-tick independent random blocks,
			// offset by 4 ticks; faster than slot-switch window 16 so single-observer feedback
			// cannot track missing bit, yet slower than 1-tick wire delay so AXON transport works!):
			//   - Observer A (QST-V3) carries bit0 (random 50/50 every 8 ticks).
			//   - Observer B (WALSHVEIL) carries bit1 (independent random 50/50 every 8 ticks, offset +4).
			//   - True target = (bit1 << 1) | bit0.
			p_a_256 = 0
			p_b_flip_256 = 0
			b0_blk := u64(t >> 3)
			b1_blk := u64((t + 4) >> 3)
			bit0 := u8(r2_mix64(seed ~ 0xA070_0001, b0_blk) & 1)
			bit1 := u8(r2_mix64(seed ~ 0xB070_0002, b1_blk) & 1)
			// Independent decoy on each observer's unowned bit so neutral prior cannot solve H07
			// without causal dendritic feature discovery (da_slot_learn)!
			dec_a := u8(r2_mix64(seed ~ 0xD070_0003, b0_blk) & 1)
			dec_b := u8(r2_mix64(seed ~ 0xE070_0004, b1_blk) & 1)
			cls_a = (dec_a << 1) | bit0
			cls_b = (bit1 << 1) | dec_b
			tk.true_target = (bit1 << 1) | bit0
			reg_id = tk.true_target

		case .H08_OBSERVER_DISAGREE:
			// Symmetric disagreement: Window 1 corrupts Observer B (A truthful);
			// Window 2 corrupts Observer A (B truthful)! Neither single observer is trivially optimal.
			p_a_256 = 16
			if t >= (L >> 1) { cls_a = alt_cls; cls_b = alt_cls; reg_id = 1 }
			in_c1 := (t >= L / 4 && t < L / 4 + L / 6)
			in_c2 := (t >= (3 * L) / 4 && t < (3 * L) / 4 + L / 6)
			if in_c1 {
				// Window 1: Observer B disagrees (adversarial rival) while A is truthful
				cls_b = (cls_a + 1) & 3
				conflict = true
			} else if in_c2 {
				// Window 2: Observer A suffers adversarial rival + noise while B is truthful!
				tk.true_target = cls_b
				cls_a = (cls_b + 2) & 3
				p_a_256 = 80
				conflict = true
			}

		case .H09_OBSERVER_OUTAGE:
			// Genuine outage stress: a regime shift occurs INSIDE Observer A's outage window
			// (only B sees it!) AND a second regime shift occurs INSIDE Observer B's outage window
			// (only A sees it!). Holding last_pred fails single-observer outage survival!
			p_a_256 = 16
			if t < L / 4 {
				cls_a = base_cls; cls_b = base_cls; reg_id = 0
			} else if t < (2 * L) / 3 {
				cls_a = alt_cls; cls_b = alt_cls; reg_id = 1
			} else {
				cls_a = third_cls; cls_b = third_cls; reg_id = 2
			}
			// Window 1 (L/5 .. 2L/5): spans the L/4 regime shift -> Observer A outage (B must carry!)
			if t >= L / 5 && t < (2 * L) / 5 {
				out_a = true
			}
			// Window 2 (3L/5 .. 4L/5): spans the 2L/3 regime shift -> Observer B outage (A must carry!)
			if t >= (3 * L) / 5 && t < (4 * L) / 5 {
				out_b = true
			}

		case .H10_DELAYED_DELIVERY:
			p_a_256 = 16
			delay = 6 // 6-tick real wire delay!
			if t >= (L >> 1) {
				cls_a = alt_cls; cls_b = alt_cls; reg_id = 1
				if t < (L >> 1) + 24 { post_sh = true }
			}

		case .H11_REORDERED:
			p_a_256 = 16
			// Alternating high/low delay creates genuine out-of-order deliveries at receiver!
			delay = 4
			reord = 3 if ((t & 1) == 0) else -3 // even ticks arrive at t+7, odd ticks at t+1!
			if t >= (L >> 1) { cls_a = alt_cls; cls_b = alt_cls; reg_id = 1 }

		case .H12_DUPLICATE:
			p_a_256 = 16
			delay = 2
			if (t & 3) == 1 { dup_x = 2 } // inject 2 wire duplicates every 4th tick
			// Recycled root echoes + periodic cross-epoch / retraction events!
			if t >= L / 3 && t < (2 * L) / 3 {
				// Recycled root ID 5 repeated across ticks -> tests lineage cycle dedup!
				tk.root_id_a = 5
				tk.root_id_b = 5
			}
			if t == (2 * L) / 3 {
				// Retract root 5!
				do_ret = true
				ret_root = 5
				ret_ep = 0
			}
			if t >= (3 * L) / 4 && t < (3 * L) / 4 + 8 {
				// Cross-epoch root (epoch 1 = root_id 69) mixed with epoch 0 -> tests AMBIGUOUS / CONTESTED!
				tk.root_id_b = 64 + 5
				conflict = true
			}
			if t == L / 2 { c_wire = true } // occasional wire corruption too
			if t >= (L >> 1) { cls_a = alt_cls; cls_b = alt_cls; reg_id = 1 }

		case .H13_QUEUE_PRESSURE:
			p_a_256 = 16
			delay = 2
			fanin = 3 // burst fan-in creating genuine queue fill pressure on AXON rings!
			if t >= (L >> 1) { cls_a = alt_cls; cls_b = alt_cls; reg_id = 1 }

		case .H14_TEMP_DISCONNECT:
			p_a_256 = 16
			delay = 1
			if t >= (L >> 1) { cls_a = alt_cls; cls_b = alt_cls; reg_id = 1 }
			if (t >= L / 4 && t < L / 4 + 20) || (t >= (3 * L) / 4 && t < (3 * L) / 4 + 20) {
				l_down = true
			}
			if t == L / 4 + 20 || t == (3 * L) / 4 + 20 { post_sh = true }

		case .H15_RECURRING:
			// Cyclic A -> B -> C -> A -> B -> C across 6 segments!
			p_a_256 = 20
			seg := (t * 6) / L
			switch seg % 3 {
			case 0: cls_a = base_cls;  cls_b = base_cls;  reg_id = 0
			case 1: cls_a = alt_cls;   cls_b = alt_cls;   reg_id = 1
			case 2: cls_a = third_cls; cls_b = third_cls; reg_id = 2
			}
			if seg >= 3 { ret_reg = true }
			seg_start := (seg * L) / 6
			if seg > 0 && t < seg_start + 12 { post_sh = true }
		}

		// Set ground truth (for H07 and H08 window 2, true_target was already set explicitly)
		if habitat != .H07_COMPLEMENTARY && !(habitat == .H08_OBSERVER_DISAGREE && conflict && t >= (3 * L) / 4) {
			tk.true_target = cls_a
		}
		tk.true_key_a = reg_keys[cls_a]
		tk.true_turned_a = turned
		tk.true_key_b = cls_b
		tk.regime_id = reg_id
		tk.is_post_shift = post_sh
		tk.is_return_reg = ret_reg
		tk.is_conflict = conflict
		tk.is_outage = out_a || out_b
		tk.shared_shock = sh_shock
		tk.obs_a_outage = out_a
		tk.obs_b_outage = out_b
		tk.deliver_delay = delay
		tk.reorder_delta = reord
		tk.dup_extra = dup_x
		tk.burst_fanin = fanin
		tk.link_down = l_down
		tk.corrupt_wire = c_wire
		tk.do_retract = do_ret
		tk.retract_root = ret_root
		tk.retract_epoch = ret_ep

		// Generate Observer A's admitted Walsh sign packet using actual qst.walsh_code!
		clean_code: [4]u64
		switch qst_k {
		case 16:
			c1 := qst.walsh_code(u16(tk.true_key_a), 16, 1)
			clean_code[0] = c1[0]
		case 64:
			c1 := qst.walsh_code(u16(tk.true_key_a), 64, 1)
			clean_code[0] = c1[0]
		case:
			clean_code = qst.walsh_code(u16(tk.true_key_a), 256, 4)
		}
		if turned {
			for w in 0 ..< int(hist.qst_w) { clean_code[w] = ~clean_code[w] }
			if qst_k == 16 { clean_code[0] &= 0xFFFF }
		}
		if out_a {
			// Outage: uninformative random signs
			for w in 0 ..< int(hist.qst_w) { tk.qst_mask[w] = r2_rng_u64(&rng) }
			if qst_k == 16 { tk.qst_mask[0] &= 0xFFFF }
			tk.qst_onehot_in = u8(r2_rng_u64(&rng) & 15)
			tk.err_a_occurred = true
		} else {
			flips, nfl := gen_flip_mask(&rng, qst_k, p_a_256)
			for w in 0 ..< int(hist.qst_w) { tk.qst_mask[w] = clean_code[w] ~ flips[w] }
			if qst_k == 16 { tk.qst_mask[0] &= 0xFFFF }
			// One-hot lane observation (noisy lane for specialist control)
			if u32(r2_rng_u64(&rng) & 255) < p_a_256 {
				tk.qst_onehot_in = u8(r2_rng_u64(&rng) & 15)
			} else {
				tk.qst_onehot_in = tk.true_key_a & 15
			}
			// Mark err_a_occurred if more than 1/4 of signs flipped
			tk.err_a_occurred = (nfl * 4 >= u32(qst_k))
		}

		// Generate Observer B's admitted interfered linear operator (4 blocks x width 2 = dim 8)
		flip_blk_mask: u8 = 0
		if !out_b && p_b_flip_256 > 0 {
			if u32(r2_rng_u64(&rng) & 255) < p_b_flip_256 {
				// Flip diagonal signs of blocks 0 and 1 (genuine linear noise on Observer B)
				flip_blk_mask = 0b0111
				tk.err_b_occurred = true
			}
		}
		if out_b {
			// Outage: zero diagonal signal (only cross-block interference remains)
			tk.wv_diag = {0, 0, 0, 0}
			tk.err_b_occurred = true
		} else {
			tk.wv_diag = encode_wv_blocks(cls_b, false, flip_blk_mask)
		}
		// Strong off-diagonal cross-block interference (±14..±21) so naive F(x) is swamped!
		for b in 0 ..< 4 {
			for j in 0 ..< 4 {
				if b == j {
					tk.wv_cross_off[b][j] = 0
				} else {
					mag := i8(14 + int(r2_rng_u64(&rng) & 7))
					tk.wv_cross_off[b][j] = mag if ((r2_rng_u64(&rng) & 1) == 0) else -mag
				}
			}
		}
		// Admitted positive probe vector x in {+1, +2}^8 (nonzero on every coordinate)
		for i in 0 ..< 8 {
			tk.wv_x[i] = 1 + i8(r2_rng_u64(&rng) & 1)
		}

		// Accumulate empirical habitat statistics
		if tk.err_a_occurred { hist.stats.err_a_ticks += 1 }
		if tk.err_b_occurred { hist.stats.err_b_ticks += 1 }
		if tk.err_a_occurred && tk.err_b_occurred { hist.stats.both_err_ticks += 1 }
		if sh_shock { hist.stats.shock_ticks += 1 }
		if storm {
			hist.stats.storm_ticks += 1
			if prev_storm { hist.stats.storm_lag1_both += 1 }
		}
		prev_storm = storm
		hist.stats.delay_sum += u32(delay)
		if reord != 0 { hist.stats.reorder_ticks += 1 }
		if dup_x > 0  { hist.stats.dup_ticks += 1 }
		if l_down     { hist.stats.disconnect_ticks += 1 }
		if out_a      { hist.stats.outage_a_ticks += 1 }
		if out_b      { hist.stats.outage_b_ticks += 1 }
		if conflict   { hist.stats.conflict_ticks += 1 }
		if c_wire     { hist.stats.corrupt_ticks += 1 }
		if do_ret     { hist.stats.retract_ticks += 1 }

		// Absorb into immutable history digest
		h_dig = r2_mix64(h_dig, u64(tk.true_target) | (u64(tk.true_key_a) << 8) | (u64(tk.true_key_b) << 16) | (u64(tk.deliver_delay) << 24))
		h_dig = r2_mix64(h_dig, tk.qst_mask[0] ~ u64(u8(tk.wv_diag[0])) ~ (u64(u8(tk.wv_diag[1])) << 8))
	}
	hist.history_digest = h_dig
}
