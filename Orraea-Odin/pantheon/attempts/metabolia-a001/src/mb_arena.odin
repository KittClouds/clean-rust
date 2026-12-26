package pantheon_metabolia_a001

// ============================================================================
// PANTHEON-METABOLIA-a001: Five-Minute Executable Plasticity Reaction Arena
// Live donors: liquid_transducer-a003 (Lst_Cell_640) + walshveil (fwht_column)
// Zero floats, zero do, strict pre-observation scoring, zero hidden truth!
// ============================================================================

import "core:time"
import lst "../../../../liquid_transducer-a003/src"
import wv  "../../../../walshveil/src"

Mb_Rng :: struct { state : u64 }

mb_rng_init :: #force_inline proc "contextless" (seed: u64) -> Mb_Rng {
	return Mb_Rng{state = seed ~ 0x9E37_79B9_7F4A_7C15}
}

mb_rng_u64 :: #force_inline proc "contextless" (r: ^Mb_Rng) -> u64 {
	r.state += 0x9E37_79B9_7F4A_7C15
	z := r.state
	z = (z ~ (z >> 30)) * 0xBF58_476D_1CE4_E5B9
	z = (z ~ (z >> 27)) * 0x94D0_49BB_1331_11EB
	return z ~ (z >> 31)
}

mb_rng_range :: #force_inline proc "contextless" (r: ^Mb_Rng, limit: u64) -> u64 {
	if limit <= 1 { return 0 }
	return mb_rng_u64(r) % limit
}

mb_mix64 :: #force_inline proc "contextless" (h, v: u64) -> u64 {
	return (h ~ v) * 0x0000_0100_0000_01B3
}

Mb_Topology :: enum u8 {
	Serial_LST_Gate      = 0,
	Parallel_Vote        = 1,
	Feedback_Coex        = 2,
	Competitive_Dual     = 3,
	Regulatory_Skip      = 4,
	Multiscale_FastSlow  = 5,
}

Mb_Genome :: struct {
	topology    : Mb_Topology,
	order       : u8,  // 0 = forward, 1 = reversed execution order
	a_gain      : i16, // 1..6
	b_decay     : i16, // 1..4
	theta_expr  : i16, // 3..14
	theta_rest  : i16, // 2..10
	fast_gain   : i16, // 1..5
	slow_thresh : i16, // 4..16
	skip_mode   : u8,  // 0 = always eval, 1 = exact conditional skip
	use_shelter : u8,  // 0 = no shelter, 1 = preload/retain shelter
	use_lst     : u8,  // 0 = coex only, 1 = live Lst_Cell_640 active
}

Mb_Scores :: struct {
	overall_pm   : int, // per-mille (0..1000)
	h0_stable_pm : int,
	h1_abrupt_pm : int,
	h2_drift_pm  : int,
	h3_recur_pm  : int,
	h4_burst_pm  : int,
	h5_multi_pm  : int,
	k_writes     : u64,
	evid_updates : u64,
	skipped_ops  : u64,
	false_melts  : u64,
	lst_calls    : u64,
	fwht_calls   : u64,
	ticks_run    : u64,
}

mb_random_genome :: proc "contextless" (rng: ^Mb_Rng) -> Mb_Genome {
	return Mb_Genome{
		topology    = Mb_Topology(mb_rng_range(rng, 6)),
		order       = u8(mb_rng_range(rng, 2)),
		a_gain      = i16(1 + mb_rng_range(rng, 6)),
		b_decay     = i16(1 + mb_rng_range(rng, 4)),
		theta_expr  = i16(3 + mb_rng_range(rng, 12)),
		theta_rest  = i16(2 + mb_rng_range(rng, 9)),
		fast_gain   = i16(1 + mb_rng_range(rng, 5)),
		slow_thresh = i16(4 + mb_rng_range(rng, 13)),
		skip_mode   = u8(mb_rng_range(rng, 2)),
		use_shelter = u8(mb_rng_range(rng, 2)),
		use_lst     = u8(mb_rng_range(rng, 2)),
	}
}

mb_mutate_genome :: proc "contextless" (base: Mb_Genome, rng: ^Mb_Rng) -> Mb_Genome {
	g := base
	switch mb_rng_range(rng, 10) {
	case 0: g.topology = Mb_Topology(mb_rng_range(rng, 6))
	case 1: g.order ~= 1
	case 2: g.a_gain = i16(1 + mb_rng_range(rng, 6))
	case 3: g.b_decay = i16(1 + mb_rng_range(rng, 4))
	case 4: g.theta_expr = i16(3 + mb_rng_range(rng, 12))
	case 5: g.theta_rest = i16(2 + mb_rng_range(rng, 9))
	case 6: g.fast_gain = i16(1 + mb_rng_range(rng, 5))
	case 7: g.slow_thresh = i16(4 + mb_rng_range(rng, 13))
	case 8: g.skip_mode ~= 1
	case 9: g.use_shelter ~= 1
	}
	return g
}

// Evaluate one complete reaction genome across `seeds` x 1,536 ticks (6 habitats x 256 ticks).
// Strict pre-observation scoring: predictions scored against clean true_y BEFORE seeing obs_y!
mb_eval_genome :: proc "contextless" (g: Mb_Genome, seed_base: u64, seeds: int, do_fwht: bool = false) -> Mb_Scores {
	sc: Mb_Scores
	ph_ok: [6]u64
	ph_n: [6]u64
	tot_ok, tot_n: u64
	ticks_per_phase :: 256
	ticks_total :: ticks_per_phase * 6

	for s_idx in 0 ..< seeds {
		rng := mb_rng_init(seed_base + u64(s_idx) * 1009)
		law_a := mb_rng_u64(&rng)
		law_b := ~law_a
		law_c := mb_rng_u64(&rng)
		law_d := law_a

		// Live LST-a003 cell
		cell: lst.Lst_Cell_640
		lst.lst_cell_init(&cell, .SELECTIVE)
		lst.lst_load_crystal(&cell, law_a, ~u64(0))
		if g.use_shelter == 1 {
			_ = lst.lst_shelter_add(&cell, law_b, ~u64(0), 0)
		}

		// Orthogonal coexistence & multiscale evidence state
		k_lut := law_a
		h_lut := law_b if g.use_shelter == 1 else law_a
		h_active: u64 = 0
		ev_k: [64]i16
		ev_h: [64]i16
		ev_slow: [64]i16

		for tick in 0 ..< ticks_total {
			ph := tick / ticks_per_phase
			law := law_a
			noise_pct := u64(5)
			switch ph {
			case 0: law = law_a; noise_pct = 5    // H0 Stable acquisition
			case 1: law = law_b; noise_pct = 5    // H1 Abrupt change (A -> B)
			case 2:                               // H2 Gradual drift (1 bit / 12 ticks)
				if (tick % 12) == 0 { law_d ~= (u64(1) << u8((tick / 12) & 63)) }
				law = law_d; noise_pct = 5
			case 3: law = law_a; noise_pct = 5    // H3 Recurring (A -> B -> A)
			case 4: law = law_a; noise_pct = 30   // H4 Correlated burst corruption
			case 5: law = law_c if (tick & 1) == 0 else law_b; noise_pct = 5 // H5 Multi-task
			}

			addr := u8(mb_rng_range(&rng, 64))
			bit := u64(1) << addr
			true_y := u8((law >> addr) & 1)
			noisy := mb_rng_range(&rng, 100) < noise_pct
			obs_y := true_y ~ (1 if noisy else 0)

			// 1. Pre-observation prediction
			k_bit := u8((k_lut >> addr) & 1)
			h_bit := u8((h_lut >> addr) & 1)
			coex_pred := h_bit if (h_active & bit) != 0 else k_bit
			pred := coex_pred

			// Optional order=0 forward LST step
			lst_pred := coex_pred
			lbl: lst.Lst_Label = .ONE if obs_y == 1 else .ZERO
			if g.use_lst == 1 && g.order == 0 {
				p_out, _ := lst.lst_tick(&cell, addr, lbl)
				lst_pred = p_out
				sc.lst_calls += 1
			}

			switch g.topology {
			case .Serial_LST_Gate:
				pred = lst_pred if g.use_lst == 1 else coex_pred
			case .Parallel_Vote:
				if g.use_lst == 1 {
					// Agreeing vote; on tie, prefer incumbent stability
					pred = lst_pred if ev_k[addr] >= g.theta_expr / 2 else coex_pred
				}
			case .Feedback_Coex:
				pred = coex_pred
				if g.use_lst == 1 && cell.phase != .CRYSTAL && (h_active & bit) == 0 {
					pred = lst_pred
				}
			case .Competitive_Dual:
				pred = h_bit if ev_h[addr] < ev_k[addr] else k_bit
			case .Regulatory_Skip:
				pred = lst_pred if (g.use_lst == 1 && (h_active & bit) == 0) else coex_pred
			case .Multiscale_FastSlow:
				pred = h_bit if (ev_slow[addr] >= g.slow_thresh || (h_active & bit) != 0) else k_bit
			}

			if pred == true_y {
				tot_ok += 1
				ph_ok[ph] += 1
			}
			tot_n += 1
			ph_n[ph] += 1
			sc.ticks_run += 1

			// 2. Post-prediction update
			if g.skip_mode == 1 && pred == obs_y && ev_k[addr] == 0 && (h_active & bit) == 0 {
				sc.skipped_ops += 1
			} else {
				sc.evid_updates += 1
				k_err := (k_bit != obs_y)
				if k_err {
					ev_k[addr] = min(64, ev_k[addr] + g.a_gain)
					ev_slow[addr] = min(64, ev_slow[addr] + 1)
				} else {
					ev_k[addr] = max(0, ev_k[addr] - g.b_decay)
					ev_slow[addr] = max(0, ev_slow[addr] - 1)
				}

				if (h_active & bit) != 0 {
					if h_bit != obs_y {
						ev_h[addr] = min(64, ev_h[addr] + g.fast_gain)
					} else {
						ev_h[addr] = max(0, ev_h[addr] - g.b_decay)
					}
					if !k_err && ev_h[addr] >= g.theta_rest {
						h_active &= ~bit
						ev_k[addr] = 0
						ev_h[addr] = 0
						if ph == 0 || ph == 4 { sc.false_melts += 1 }
					} else if ev_h[addr] >= g.theta_expr {
						h_lut = (h_lut & ~bit) | (u64(obs_y) << addr)
						ev_h[addr] = 0
						sc.k_writes += 1
						if ph == 0 || ph == 4 { sc.false_melts += 1 }
					}
				} else {
					if ev_k[addr] >= g.theta_expr {
						h_lut = (h_lut & ~bit) | (u64(obs_y) << addr)
						h_active |= bit
						ev_h[addr] = 0
						if ph == 0 || ph == 4 { sc.false_melts += 1 }
					}
				}
			}

			// Optional order=1 reversed LST step (executes AFTER coex update!)
			if g.use_lst == 1 && g.order == 1 {
				_, _ = lst.lst_tick(&cell, addr, lbl)
				sc.lst_calls += 1
			}
		}

		// Live WALSHVEIL spectrum diagnostic probe per seed on final confirmed champions
		if do_fwht {
			fbuf: [8]i64
			for i in 0 ..< 8 { fbuf[i] = i64(ev_k[i]) - i64(ev_h[i]) }
			wv.fwht_column(fbuf[:])
			sc.fwht_calls += 1
		}
	}

	sc.overall_pm   = int((tot_ok * 1000) / max(tot_n, 1))
	sc.h0_stable_pm = int((ph_ok[0] * 1000) / max(ph_n[0], 1))
	sc.h1_abrupt_pm = int((ph_ok[1] * 1000) / max(ph_n[1], 1))
	sc.h2_drift_pm  = int((ph_ok[2] * 1000) / max(ph_n[2], 1))
	sc.h3_recur_pm  = int((ph_ok[3] * 1000) / max(ph_n[3], 1))
	sc.h4_burst_pm  = int((ph_ok[4] * 1000) / max(ph_n[4], 1))
	sc.h5_multi_pm  = int((ph_ok[5] * 1000) / max(ph_n[5], 1))
	return sc
}

Mb_Champion :: struct {
	role   : string,
	genome : Mb_Genome,
	score  : Mb_Scores,
}

Mb_Campaign_Stats :: struct {
	genomes_eval  : u64,
	total_ticks   : u64,
	total_lst     : u64,
	elapsed_ms    : u64,
	ticks_per_sec : u64,
	champions     : [6]Mb_Champion,
}

// Run principal time-boxed native exploration crucible (duration_s >= 300 for official run!)
mb_run_crucible :: proc(duration_s: u64, stats: ^Mb_Campaign_Stats) {
	t0 := time.tick_now()
	target_ns := i64(duration_s) * 1_000_000_000
	rng := mb_rng_init(0x2026_1224_AAAA)

	stats.champions = [6]Mb_Champion{
		{role = "Best_Overall"},
		{role = "Best_Abrupt_H1"},
		{role = "Best_Drift_H2"},
		{role = "Best_Retention_H3"},
		{role = "Best_Burst_H4"},
		{role = "Best_MultiTask_H5"},
	}
	// Seed exploration pool with random genomes
	elite := mb_random_genome(&rng)
	g_eval: u64 = 0
	t_eval: u64 = 0
	l_eval: u64 = 0

	for {
		// Alternate 50% pure exploration / 50% hillclimb mutation off current best overall
		g := mb_random_genome(&rng) if (g_eval & 1) == 0 else mb_mutate_genome(elite, &rng)
		sc := mb_eval_genome(g, 0x1000_0000 + (g_eval & 0xFF) * 7, 4, false)
		g_eval += 1
		t_eval += sc.ticks_run
		l_eval += sc.lst_calls

		if sc.overall_pm > stats.champions[0].score.overall_pm {
			stats.champions[0].genome = g; stats.champions[0].score = sc; elite = g
		}
		if sc.h1_abrupt_pm > stats.champions[1].score.h1_abrupt_pm {
			stats.champions[1].genome = g; stats.champions[1].score = sc
		}
		if sc.h2_drift_pm > stats.champions[2].score.h2_drift_pm {
			stats.champions[2].genome = g; stats.champions[2].score = sc
		}
		if sc.h3_recur_pm > stats.champions[3].score.h3_recur_pm {
			stats.champions[3].genome = g; stats.champions[3].score = sc
		}
		if sc.h4_burst_pm > stats.champions[4].score.h4_burst_pm {
			stats.champions[4].genome = g; stats.champions[4].score = sc
		}
		if sc.h5_multi_pm > stats.champions[5].score.h5_multi_pm {
			stats.champions[5].genome = g; stats.champions[5].score = sc
		}

		// Check wall clock every 64 genomes
		if (g_eval & 63) == 0 {
			if i64(time.duration_nanoseconds(time.tick_since(t0))) >= target_ns {
				break
			}
		}
	}
	ms := u64(time.duration_milliseconds(time.tick_since(t0)))
	stats.genomes_eval = g_eval
	stats.total_ticks = t_eval
	stats.total_lst = l_eval
	stats.elapsed_ms = ms
	stats.ticks_per_sec = (t_eval * 1000) / max(ms, 1)
}
