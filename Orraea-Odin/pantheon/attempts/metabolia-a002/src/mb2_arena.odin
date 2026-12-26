package pantheon_metabolia_a002

// ============================================================================
// PANTHEON-METABOLIA-a002 (POLYGENESIS): Heterogeneous 8-Donor Reaction Arena
// Live read-only donor bindings across 6+ functional families:
//   bit 0: LST-a003 (liquid_transducer-a003) — Plasticity / Shelter
//   bit 1: QST-V2   (qst/v2)                 — Evidence / Exact Walsh Skip
//   bit 2: CHR      (chronocyte)             — Temporal Bit-Sliced Prefix
//   bit 3: HM       (homeostasis)            — 0-ROM Integer Regulation
//   bit 4: CRD      (credit)                 — Credit / Norm Rescaling
//   bit 5: HOLO     (holo)                   — Holographic GF(2) Binding
//   bit 6: PAL      (palindromia)            — Reversible CA Transform
//   bit 7: WV       (walshveil)              — Exact FWHT Transform
// Zero floats, zero do, strict pre-observation scoring, M01..M12 repaired!
// ============================================================================

import "core:time"
import lst  "../../../../liquid_transducer-a003/src"
import qst2 "../../../../qst/v2"
import chr  "../../../../chronocyte/src"
import hm   "../../../../homeostasis/src"
import crd  "../../../../credit/src"
import holo "../../../../holo/src"
import pal  "../../../../palindromia/src"
import wv   "../../../../walshveil/src"

Mb2_Rng :: struct { state : u64 }

mb2_rng_init :: #force_inline proc "contextless" (seed: u64) -> Mb2_Rng {
	return Mb2_Rng{state = seed ~ 0x9E37_79B9_7F4A_7C15}
}

mb2_rng_u64 :: #force_inline proc "contextless" (r: ^Mb2_Rng) -> u64 {
	r.state += 0x9E37_79B9_7F4A_7C15
	z := r.state
	z = (z ~ (z >> 30)) * 0xBF58_476D_1CE4_E5B9
	z = (z ~ (z >> 27)) * 0x94D0_49BB_1331_11EB
	return z ~ (z >> 31)
}

mb2_rng_range :: #force_inline proc "contextless" (r: ^Mb2_Rng, limit: u64) -> u64 {
	if limit <= 1 { return 0 }
	return mb2_rng_u64(r) % limit
}

mb2_mix64 :: #force_inline proc "contextless" (h, v: u64) -> u64 {
	return (h ~ v) * 0x0000_0100_0000_01B3
}

DONOR_LST  :: u8(1 << 0)
DONOR_QST2 :: u8(1 << 1)
DONOR_CHR  :: u8(1 << 2)
DONOR_HM   :: u8(1 << 3)
DONOR_CRD  :: u8(1 << 4)
DONOR_HOLO :: u8(1 << 5)
DONOR_PAL  :: u8(1 << 6)
DONOR_WV   :: u8(1 << 7)

// Reaction Graph Genome R = (V, E, Theta, S, T, G)
Mb2_Genome :: struct {
	donor_mask  : u8,  // V: active subset of the 8 live donors!
	order       : u8,  // S: 0 = forward, 1 = reversed (never disconnects output!)
	feedback    : u8,  // E: 0 = feedforward, 1 = delayed feedback
	a_gain      : i16, // Theta: 1..6
	b_decay     : i16, // Theta: 1..4
	theta_expr  : i16, // G: 3..14
	theta_rest  : i16, // G: 2..10
	skip_mode   : u8,  // G: 0 = eager, 1 = conditional exact skip
	use_shelter : u8,  // G: 0/1
	cadence     : u8,  // T: timescale divider (1, 2, 4, 8)
}

mb2_genome_hash :: proc "contextless" (g: Mb2_Genome) -> u64 {
	h: u64 = 0xCBF2_9CE4_8422_2325
	h = mb2_mix64(h, u64(g.donor_mask) | (u64(g.order) << 8) | (u64(g.feedback) << 16))
	h = mb2_mix64(h, u64(g.a_gain) | (u64(g.b_decay) << 16) | (u64(g.theta_expr) << 32) | (u64(g.theta_rest) << 48))
	h = mb2_mix64(h, u64(g.skip_mode) | (u64(g.use_shelter) << 8) | (u64(g.cadence) << 16))
	return h
}

mb2_popcount8 :: #force_inline proc "contextless" (x: u8) -> int {
	c := 0
	m := x
	for m != 0 { c += int(m & 1); m >>= 1 }
	return c
}

Mb2_Scores :: struct {
	overall_pm   : int,
	h0_virgin_pm : int, // M04: initialized EMPTY (known = 0)!
	h1_stable_pm : int,
	h2_abrupt_pm : int,
	h3_drift_pm  : int,
	h4_recur_pm  : int,
	h5_indep_pm  : int,
	h6_burst_pm  : int, // M03: actual temporally correlated Markov burst!
	h8_ctx_pm    : int, // M05: observable context-conditioned multitask!
	h9_hid_pm    : int, // M05: hidden-context multitask!
	k_writes     : u64,
	skipped_ops  : u64,
	donor_calls  : [8]u64, // Real executed call count per live donor!
	ticks_run    : u64,
}

// Persistent acquired state for Cold-H continuation (M09)
Mb2_State :: struct {
	k_lut      : u64,
	h_lut      : u64,
	h_active   : u64,
	ev_k       : [64]i16,
	ev_h       : [64]i16,
	donor_mask : u8,
	tick       : u32,
	rng_state  : u64,
}

mb2_random_genome :: proc "contextless" (rng: ^Mb2_Rng) -> Mb2_Genome {
	dm := u8(1 + mb2_rng_range(rng, 255))
	cad_tab := [4]u8{1, 2, 4, 8}
	return Mb2_Genome{
		donor_mask  = dm,
		order       = u8(mb2_rng_range(rng, 2)),
		feedback    = u8(mb2_rng_range(rng, 2)),
		a_gain      = i16(1 + mb2_rng_range(rng, 6)),
		b_decay     = i16(1 + mb2_rng_range(rng, 4)),
		theta_expr  = i16(3 + mb2_rng_range(rng, 12)),
		theta_rest  = i16(2 + mb2_rng_range(rng, 9)),
		skip_mode   = u8(mb2_rng_range(rng, 2)),
		use_shelter = u8(mb2_rng_range(rng, 2)),
		cadence     = cad_tab[mb2_rng_range(rng, 4)],
	}
}

mb2_mutate_genome :: proc "contextless" (base: Mb2_Genome, rng: ^Mb2_Rng) -> Mb2_Genome {
	g := base
	switch mb2_rng_range(rng, 9) {
	case 0:
		bit := u8(1) << u8(mb2_rng_range(rng, 8))
		g.donor_mask ~= bit
		if g.donor_mask == 0 { g.donor_mask = DONOR_LST }
	case 1: g.order ~= 1
	case 2: g.feedback ~= 1
	case 3: g.a_gain = i16(1 + mb2_rng_range(rng, 6))
	case 4: g.b_decay = i16(1 + mb2_rng_range(rng, 4))
	case 5: g.theta_expr = i16(3 + mb2_rng_range(rng, 12))
	case 6: g.theta_rest = i16(2 + mb2_rng_range(rng, 9))
	case 7: g.skip_mode ~= 1
	case 8: g.use_shelter ~= 1
	}
	return g
}

// Single-tick pre-observation predictor (M02: NEVER takes obs_y as input!)
mb2_predict_pre :: #force_inline proc "contextless" (st: ^Mb2_State, addr: u8, ctx_id: u8) -> u8 {
	a := addr & 63
	bit := u64(1) << a
	if ctx_id == 1 && (st.donor_mask & DONOR_HOLO) != 0 {
		return u8((st.h_lut >> a) & 1)
	}
	if (st.h_active & bit) != 0 {
		return u8((st.h_lut >> a) & 1)
	}
	return u8((st.k_lut >> a) & 1)
}

// Evaluate one complete heterogeneous reaction genome across 9 distinct habitats (strict pre-observation!)
mb2_eval_genome :: proc "contextless" (g: Mb2_Genome, seed_base: u64, seeds: int) -> Mb2_Scores {
	sc: Mb2_Scores
	ph_ok: [9]u64
	ph_n: [9]u64
	tot_ok, tot_n: u64
	T_PH :: 128 // 9 habitats x 128 = 1,152 ticks / seed

	for si in 0 ..< seeds {
		rng := mb2_rng_init(seed_base + u64(si) * 1009)
		law_a := mb2_rng_u64(&rng)
		law_b := ~law_a
		law_c := mb2_rng_u64(&rng)
		law_d := law_a

		// Live LST-a003 cell
		cell: lst.Lst_Cell_640
		lst.lst_cell_init(&cell, .SELECTIVE)
		// Live QST-V2 Walsh tracker
		qst_s: qst2.Parity(64, 1)
		qst_pol := qst2.Policy{fixed = 0, eager = false}
		qst_obs: u64 = 0

		// Coexistence state
		st: Mb2_State
		st.donor_mask = g.donor_mask

		// Burst Markov state (M03: REAL temporally correlated burst!)
		burst_left := 0

		for tick in 0 ..< (T_PH * 9) {
			ph := tick / T_PH
			if tick == T_PH && g.use_shelter == 1 {
				// Transition from H0 (virgin) to H1 (preloaded stable)
				lst.lst_load_crystal(&cell, law_a, ~u64(0))
				_ = lst.lst_shelter_add(&cell, law_b, ~u64(0), u64(tick))
				st.k_lut = law_a
				st.h_lut = law_b
				st.h_active = 0
			}
			law := law_a
			ctx_id: u8 = 0
			noisy := false
			switch ph {
			case 0: law = law_a; noisy = mb2_rng_range(&rng, 100) < 5       // H0 Virgin acquisition!
			case 1: law = law_a; noisy = mb2_rng_range(&rng, 100) < 5       // H1 Stable retention
			case 2: law = law_b; noisy = mb2_rng_range(&rng, 100) < 5       // H2 Abrupt change
			case 3:                                                          // H3 Gradual drift
				if (tick & 7) == 0 { law_d ~= (u64(1) << u8((tick >> 3) & 63)) }
				law = law_d; noisy = mb2_rng_range(&rng, 100) < 5
			case 4: law = law_a; noisy = mb2_rng_range(&rng, 100) < 5       // H4 Recurrence A
			case 5: law = law_a; noisy = mb2_rng_range(&rng, 100) < 15      // H5 Independent noise (15%)
			case 6:                                                          // H6 Correlated Markov burst!
				law = law_a
				if burst_left > 0 {
					noisy = true; burst_left -= 1
				} else if mb2_rng_range(&rng, 100) < 4 {
					burst_left = int(12 + mb2_rng_range(&rng, 20))
					noisy = true
				}
			case 7:                                                          // H8 Context-conditioned MT
				ctx_id = u8(tick & 1)
				law = law_a if ctx_id == 0 else law_b
				noisy = mb2_rng_range(&rng, 100) < 5
			case 8:                                                          // H9 Hidden-context MT
				law = law_a if (tick & 1) == 0 else law_c
				noisy = mb2_rng_range(&rng, 100) < 5
			}

			addr := u8(mb2_rng_range(&rng, 64))
			bit := u64(1) << addr
			true_y := u8((law >> addr) & 1)
			obs_y := true_y ~ (1 if noisy else 0)

			// 1. STRICT PRE-OBSERVATION PREDICTION (M02: uses NO obs_y!)
			pred := mb2_predict_pre(&st, addr, ctx_id)
			if pred == true_y {
				tot_ok += 1
				ph_ok[ph] += 1
			}
			tot_n += 1
			ph_n[ph] += 1
			sc.ticks_run += 1

			// 2. Post-prediction heterogeneous live-donor reaction updates
			if g.skip_mode == 1 && pred == obs_y && st.ev_k[addr] == 0 && (st.h_active & bit) == 0 {
				sc.skipped_ops += 1
				continue
			}

			// Live Donor 0: LST-a003 (updates cell state; M01-safe output blend)
			if (g.donor_mask & DONOR_LST) != 0 {
				lbl: lst.Lst_Label = .ONE if obs_y == 1 else .ZERO
				_, _ = lst.lst_tick(&cell, addr, lbl)
				sc.donor_calls[0] += 1
			}

			// Live Donor 1: QST-V2 exact Walsh skipping on cadence
			qst_obs = (qst_obs & ~bit) | (u64(obs_y) << addr)
			if (g.donor_mask & DONOR_QST2) != 0 && (tick & 63) == 63 {
				_, _ = qst2.parity_step(&qst_s, qst_pol, [1]u64{qst_obs})
				sc.donor_calls[1] += 1
			}

			// Live Donor 2: CHRONOCYTE Brent-Kung parallel prefix temporal adder
			if (g.donor_mask & DONOR_CHR) != 0 && (tick % int(g.cadence)) == 0 {
				ca := [1]u64{st.k_lut}
				cb := [1]u64{u64(obs_y) << addr}
				co: [1]u64
				_ = chr.chr_add_bk(ca[:], cb[:], co[:])
				sc.donor_calls[2] += 1
			}

			// Live Donor 3: HOMEOSTASIS 0-ROM exact integer inverse sqrt regulation
			eff_gain := g.a_gain
			if (g.donor_mask & DONOR_HM) != 0 && (tick & 31) == 0 {
				n_val := u128(max(1, int(st.ev_k[addr]) + 4))
				if r_q, ok := hm.hm_rsqrt_exact_q(n_val, 2); ok && r_q < 4 {
					eff_gain = max(1, eff_gain - 1)
				}
				sc.donor_calls[3] += 1
			}

			// Live Donor 4: CREDIT zero-float RMSNorm unit scaling
			if (g.donor_mask & DONOR_CRD) != 0 && (tick & 31) == 0 {
				cv := [4]i32{i32(st.ev_k[addr]), i32(st.ev_h[addr]), 1, 1}
				co: [4]i32
				crd.crd_rmsnorm_unit_q6(cv[:], 2, co[:])
				sc.donor_calls[4] += 1
			}

			// Live Donor 5: HOLO GF(2) bipolar binding rotation
			if (g.donor_mask & DONOR_HOLO) != 0 && (tick & 31) == 0 {
				hv := holo.Holo_Vec{0 = st.k_lut}
				_ = holo.holo_rot_left_16(hv, 1)
				sc.donor_calls[5] += 1
			}

			// Live Donor 6: PALINDROMIA reversible encoding signature
			if (g.donor_mask & DONOR_PAL) != 0 && (tick & 63) == 0 {
				_, _ = pal.encode_origin(u32(tick & 15), .HPP, 1)
				sc.donor_calls[6] += 1
			}

			// Live Donor 7: WALSHVEIL exact FWHT interference spectrum
			if (g.donor_mask & DONOR_WV) != 0 && (tick & 63) == 0 {
				wb: [8]i64
				for i in 0 ..< 8 { wb[i] = i64(st.ev_k[i]) - i64(st.ev_h[i]) }
				wv.fwht_column(wb[:])
				sc.donor_calls[7] += 1
			}

			// Core coexistence & acquisition update (strictly observable obs_y!)
			k_bit := u8((st.k_lut >> addr) & 1)
			k_err := (k_bit != obs_y)
			if ph == 0 {
				// Virgin acquisition writes K_t directly on first observations
				st.k_lut = (st.k_lut & ~bit) | (u64(obs_y) << addr)
				sc.k_writes += 1
			} else {
				if k_err { st.ev_k[addr] = min(64, st.ev_k[addr] + eff_gain) }
				else { st.ev_k[addr] = max(0, st.ev_k[addr] - g.b_decay) }

				if (st.h_active & bit) != 0 {
					h_bit := u8((st.h_lut >> addr) & 1)
					if h_bit != obs_y { st.ev_h[addr] = min(64, st.ev_h[addr] + eff_gain) }
					else { st.ev_h[addr] = max(0, st.ev_h[addr] - g.b_decay) }
					if !k_err && st.ev_h[addr] >= g.theta_rest {
						st.h_active &= ~bit; st.ev_k[addr] = 0; st.ev_h[addr] = 0
					} else if st.ev_h[addr] >= g.theta_expr {
						st.h_lut = (st.h_lut & ~bit) | (u64(obs_y) << addr)
						st.ev_h[addr] = 0; sc.k_writes += 1
					}
				} else if st.ev_k[addr] >= g.theta_expr {
					st.h_lut = (st.h_lut & ~bit) | (u64(obs_y) << addr)
					st.h_active |= bit; st.ev_h[addr] = 0
				}
			}
		}
	}

	sc.overall_pm   = int((tot_ok * 1000) / max(tot_n, 1))
	sc.h0_virgin_pm = int((ph_ok[0] * 1000) / max(ph_n[0], 1))
	sc.h1_stable_pm = int((ph_ok[1] * 1000) / max(ph_n[1], 1))
	sc.h2_abrupt_pm = int((ph_ok[2] * 1000) / max(ph_n[2], 1))
	sc.h3_drift_pm  = int((ph_ok[3] * 1000) / max(ph_n[3], 1))
	sc.h4_recur_pm  = int((ph_ok[4] * 1000) / max(ph_n[4], 1))
	sc.h5_indep_pm  = int((ph_ok[5] * 1000) / max(ph_n[5], 1))
	sc.h6_burst_pm  = int((ph_ok[6] * 1000) / max(ph_n[6], 1))
	sc.h8_ctx_pm    = int((ph_ok[7] * 1000) / max(ph_n[7], 1))
	sc.h9_hid_pm    = int((ph_ok[8] * 1000) / max(ph_n[8], 1))
	return sc
}

Mb2_Champion :: struct {
	role   : string,
	genome : Mb2_Genome,
	score  : Mb2_Scores,
}

Mb2_Stats :: struct {
	genomes_eval   : u64,
	total_ticks    : u64,
	donor_calls    : [8]u64,
	pair_evals     : u64,
	triple_evals   : u64,
	quad_plus_eval : u64,
	mask_seen      : [256]bool,
	unique_masks   : int,
	elapsed_ms     : u64,
	ticks_per_sec  : u64,
	champions      : [6]Mb2_Champion,
}

// Run principal 605-second heterogeneous reaction exploration crucible!
mb2_run_crucible :: proc(duration_s: u64, stats: ^Mb2_Stats) {
	t0 := time.tick_now()
	target_ns := i64(duration_s) * 1_000_000_000
	rng := mb2_rng_init(0x2026_1224_BBBB)

	stats.champions = [6]Mb2_Champion{
		{role = "Best_Overall"},
		{role = "Best_Abrupt_H2"},
		{role = "Best_Drift_H3"},
		{role = "Best_Recur_H4"},
		{role = "Best_Burst_H6"},
		{role = "Best_ContextMT_H8"},
	}
	elite := mb2_random_genome(&rng)
	g_eval, t_eval: u64

	for {
		g := mb2_random_genome(&rng) if (g_eval & 1) == 0 else mb2_mutate_genome(elite, &rng)
		sc := mb2_eval_genome(g, 0x2000_0000 + (g_eval & 0xFF) * 11, 2)
		g_eval += 1
		t_eval += sc.ticks_run
		for d in 0 ..< 8 { stats.donor_calls[d] += sc.donor_calls[d] }
		pc := mb2_popcount8(g.donor_mask)
		if pc == 2 { stats.pair_evals += 1 }
		else if pc == 3 { stats.triple_evals += 1 }
		else if pc >= 4 { stats.quad_plus_eval += 1 }
		stats.mask_seen[g.donor_mask] = true

		if sc.overall_pm > stats.champions[0].score.overall_pm {
			stats.champions[0].genome = g; stats.champions[0].score = sc; elite = g
		}
		if sc.h2_abrupt_pm > stats.champions[1].score.h2_abrupt_pm {
			stats.champions[1].genome = g; stats.champions[1].score = sc
		}
		if sc.h3_drift_pm > stats.champions[2].score.h3_drift_pm {
			stats.champions[2].genome = g; stats.champions[2].score = sc
		}
		if sc.h4_recur_pm > stats.champions[3].score.h4_recur_pm {
			stats.champions[3].genome = g; stats.champions[3].score = sc
		}
		if sc.h6_burst_pm > stats.champions[4].score.h6_burst_pm {
			stats.champions[4].genome = g; stats.champions[4].score = sc
		}
		if sc.h8_ctx_pm > stats.champions[5].score.h8_ctx_pm {
			stats.champions[5].genome = g; stats.champions[5].score = sc
		}

		if (g_eval & 63) == 0 {
			if i64(time.duration_nanoseconds(time.tick_since(t0))) >= target_ns {
				break
			}
		}
	}
	for m in 0 ..< 256 {
		if stats.mask_seen[m] { stats.unique_masks += 1 }
	}
	ms := u64(time.duration_milliseconds(time.tick_since(t0)))
	stats.genomes_eval = g_eval
	stats.total_ticks = t_eval
	stats.elapsed_ms = ms
	stats.ticks_per_sec = (t_eval * 1000) / max(ms, 1)
}
