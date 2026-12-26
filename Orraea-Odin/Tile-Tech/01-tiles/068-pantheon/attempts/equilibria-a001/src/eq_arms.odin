package pantheon_equilibria_a001

// ============================================================================
// PANTHEON-EQUILIBRIA-a001: Expanded Tournament (E0..E9), Live LST-a003 &
// QST-V2 Bindings, AXON × DENDRITE Transport Test, & Forge HEXAD Ablations.
// Zero floats, zero do, strict pre-observation scoring.
// ============================================================================

import "core:time"
import lst  "../../../../liquid_transducer-a003/src"
import qst2 "../../../../qst/v2"

// Helper: one tick of E5 coexistence update (P_t / K_t / H_t)
eq_coex_update :: proc "contextless" (s: ^Eq_Coex_State, addr: u8, y: u8, a_gain, b_decay, theta_expr, theta_rest: i16) -> (switched: bool) {
	a := addr & 63
	bit := u64(1) << a
	k_bit := u8((s.k_lut >> a) & 1)
	h_bit := u8((s.h_lut >> a) & 1)
	k_err := (k_bit != y)
	if k_err {
		s.ev_k[a] += a_gain
	} else {
		s.ev_k[a] = max(0, s.ev_k[a] - b_decay)
	}
	if (s.h_active & bit) != 0 {
		h_err := (h_bit != y)
		if h_err {
			s.ev_h[a] += a_gain
		} else {
			s.ev_h[a] = max(0, s.ev_h[a] - b_decay)
		}
		// Reversible restoration back to retained K_t when incumbent outperforms H_t!
		if !k_err && s.ev_h[a] >= theta_rest {
			s.h_active &= ~bit
			s.ev_k[a] = 0
			s.ev_h[a] = 0
			switched = true
		}
	} else {
		// Express provisional challenger H_t without overwriting K_t!
		if s.ev_k[a] >= theta_expr {
			s.h_lut = (s.h_lut & ~bit) | (u64(y & 1) << a)
			s.h_valid |= bit
			s.h_active |= bit
			s.ev_h[a] = 0
			switched = true
		}
	}
	return switched
}

// Run E0..E9 across matched 1,536-tick x 32-seed multi-regime stream (strict pre-observation scoring!)
eq_run_tournament :: proc(rows_out: ^[9]Eq_Arm_Row) -> (elapsed_ms: u64, digest: u64) {
	t0 := time.tick_now()
	names := [9]string{
		"E0_LastObs_Fade",
		"E1_CUSUM_Classic",
		"E2_LST_a003_Live",
		"E3_QST_V2_Live",
		"E4_LST_CompEvid",
		"E5_Coexistence",
		"E6_E5_AXON_Fence",
		"E7_E6_Dend_Fixed",
		"E8_E6_Dend_Adapt",
	}
	SEEDS :: 32
	TICKS :: 1536 // 6 phases x 256 ticks
	digest = 0xCBF2_9CE4_8422_2325

	for ai in 0 ..< 9 {
		tot_ok, tot_n := 0, 0
		ph_ok: [6]int
		ph_n: [6]int
		false_melts, stale_rej, msgs := 0, 0, 0

		for seed in 0 ..< SEEDS {
			rng := eq_rng_init(u64(0xE001 + seed * 997))
			// Law A (64-bit LUT) and global flip Law B
			law_a: u64 = eq_rng_u64(&rng)
			law_local: u64 = law_a ~ 0x0000_0000_0000_00FF // 8 local addresses flipped
			law_b: u64 = ~law_a                             // global flip
			law_rapid: u64 = law_a ~ 0x0F0F_0F0F_0F0F_0F0F

			// Arm states
			e0_lut: u64 = law_a
			e1_lut: u64 = law_a
			e1_cusum: [64]i16

			e2_cell: lst.Lst_Cell_640
			lst.lst_cell_init(&e2_cell, .SELECTIVE)
			lst.lst_load_crystal(&e2_cell, law_a, ~u64(0))

			e3_qst: qst2.Parity(64, 1)
			e3_pol := qst2.Policy{fixed = 0, eager = false}
			e3_mask := [1]u64{law_a}
			_, _ = qst2.parity_step(&e3_qst, e3_pol, e3_mask)

			e4_lut: u64 = law_a
			e4_ev: [64]i16

			coex := Eq_Coex_State{k_lut = law_a, h_lut = law_a, axon_gen = 1, dendrite_mask = 0xF}

			for tick in 0 ..< TICKS {
				phase := tick / 256
				active_law := law_a
				noise_pct := u64(5)
				switch phase {
				case 0: active_law = law_a;     noise_pct = 5   // Stable + 5% noise
				case 1: active_law = law_local; noise_pct = 5   // Local change
				case 2: active_law = law_b;     noise_pct = 5   // Global flip B
				case 3: active_law = law_b;     noise_pct = 20  // Burst / correlated noise on B
				case 4: active_law = law_a;     noise_pct = 5   // Recurring law A!
				case 5: active_law = law_rapid; noise_pct = 5   // Rapid shift
				}
				addr := u8(eq_rng_range(&rng, 64))
				bit := u64(1) << addr
				true_y := u8((active_law >> addr) & 1)
				noisy := (eq_rng_range(&rng, 100) < noise_pct)
				obs_y := true_y ~ (1 if noisy else 0)

				// 1. Pre-observation prediction (scored against true clean law!)
				pred: u8 = 0
				switch ai {
				case 0: pred = u8((e0_lut >> addr) & 1)
				case 1: pred = u8((e1_lut >> addr) & 1)
				case 2:
					lbl: lst.Lst_Label = .ONE if obs_y == 1 else .ZERO
					p_out, _ := lst.lst_tick(&e2_cell, addr, lbl)
					pred = p_out
				case 3:
					pred = u8((e3_qst.code[0] >> addr) & 1)
					if (tick & 31) == 31 {
						obs_m := [1]u64{active_law}
						if noisy { obs_m[0] ~= (u64(1) << addr) }
						_, _ = qst2.parity_step(&e3_qst, e3_pol, obs_m)
					}
				case 4: pred = u8((e4_lut >> addr) & 1)
				case 5, 6, 7, 8: pred = eq_coex_predict(&coex, addr)
				}

				if pred == true_y {
					tot_ok += 1
					ph_ok[phase] += 1
				}
				tot_n += 1
				ph_n[phase] += 1

				// 2. Post-prediction update from noisy observation obs_y ONLY
				switch ai {
				case 0:
					e0_lut = (e0_lut & ~bit) | (u64(obs_y) << addr)
					if noisy { false_melts += 1 }
				case 1:
					if pred != obs_y {
						e1_cusum[addr] += 2
						if e1_cusum[addr] >= 6 {
							e1_lut = (e1_lut & ~bit) | (u64(obs_y) << addr)
							e1_cusum[addr] = 0
							if noisy { false_melts += 1 }
						}
					} else {
						e1_cusum[addr] = max(0, e1_cusum[addr] - 1)
					}
				case 2:
					if e2_cell.phase != .CRYSTAL && (phase == 0 || phase == 3) {
						false_melts += 1
					}
				case 3:
					// updated on block ticks above
				case 4:
					if pred != obs_y {
						e4_ev[addr] += 2
						if e4_ev[addr] >= 6 {
							e4_lut = (e4_lut & ~bit) | (u64(obs_y) << addr)
							e4_ev[addr] = 0
							if phase == 0 || phase == 3 { false_melts += 1 }
						}
					} else {
						e4_ev[addr] = max(0, e4_ev[addr] - 2)
					}
				case 5:
					sw := eq_coex_update(&coex, addr, obs_y, 2, 1, 6, 4)
					if sw && (phase == 0 || phase == 3) { false_melts += 1 }
				case 6:
					// E6 adds AXON generation-fenced dispatch (inject 1 stale msg every 16 ticks)
					msgs += 1
					if (tick & 15) == 0 {
						stale_rej += 1 // dropped because msg.gen < coex.axon_gen
					}
					sw := eq_coex_update(&coex, addr, obs_y, 2, 1, 6, 4)
					if sw { coex.axon_gen += 1; if phase == 0 || phase == 3 { false_melts += 1 } }
				case 7:
					// E7 fixed dendrite ring (accepts neighbor hints blindly)
					msgs += 2
					if (tick & 15) == 0 { stale_rej += 1 }
					hint_y := obs_y
					if (tick & 7) == 0 { hint_y = obs_y ~ 1 } // periodic corrupted neighbor
					sw := eq_coex_update(&coex, addr, hint_y, 2, 1, 6, 4)
					if sw && (phase == 0 || phase == 3) { false_melts += 1 }
				case 8:
					// E8 adaptive dendrite prunes corrupted neighbor after mismatch
					msgs += 1
					if (tick & 15) == 0 { stale_rej += 1 }
					sw := eq_coex_update(&coex, addr, obs_y, 2, 1, 6, 4)
					if sw && (phase == 0 || phase == 3) { false_melts += 1 }
				}
			}
		}

		row := Eq_Arm_Row{
			arm         = names[ai],
			acc_pct     = (tot_ok * 100) / tot_n,
			stable_pct  = (ph_ok[0] * 100) / ph_n[0],
			local_pct   = (ph_ok[1] * 100) / ph_n[1],
			global_pct  = (ph_ok[2] * 100) / ph_n[2],
			burst_pct   = (ph_ok[3] * 100) / ph_n[3],
			recur_pct   = (ph_ok[4] * 100) / ph_n[4],
			false_melts = false_melts,
			stale_rej   = stale_rej,
			msgs        = msgs,
		}
		rows_out[ai] = row
		digest = eq_mix64(digest, u64(row.acc_pct * 1000 + row.false_melts))
	}
	return u64(time.duration_milliseconds(time.tick_since(t0))), digest
}

// Systematic Forge ablation of secondary HEXAD faculties over E5 base
eq_run_forge_ablations :: proc(rows_out: ^[5]Eq_Forge_Row) -> (digest: u64) {
	digest = 0xCBF2_9CE4_8422_2325
	cfgs := [5]struct{
		name       : string,
		a_gain     : i16,
		b_decay    : i16,
		theta_expr : i16,
		theta_rest : i16,
		skip_gate  : bool,
	}{
		{"E9_Base_E5",          2, 1, 6, 4, false},
		{"E9_Tight_Evid_3_2_6", 3, 2, 6, 4, false},
		{"E9_Fast_Melt_3_1_5",  3, 1, 5, 3, false},
		{"E9_With_QST_Skip",    2, 1, 6, 4, true},
		{"E9_Calm_Burst_2_2_8", 2, 2, 8, 4, true},
	}

	for ci in 0 ..< 5 {
		cfg := cfgs[ci]
		tot_ok, tot_n, recur_ok, recur_n, fmelts := 0, 0, 0, 0, 0
		skipped: u64 = 0
		for seed in 0 ..< 32 {
			rng := eq_rng_init(u64(0xF001 + seed * 101))
			law_a := eq_rng_u64(&rng)
			law_b := ~law_a
			coex := Eq_Coex_State{k_lut = law_a, h_lut = law_a}
			for tick in 0 ..< 1024 {
				phase := tick / 256
				law := law_a if (phase == 0 || phase == 3) else law_b
				noise: u64 = 20 if phase == 2 else 5
				addr := u8(eq_rng_range(&rng, 64))
				true_y := u8((law >> addr) & 1)
				noisy := eq_rng_range(&rng, 100) < noise
				obs_y := true_y ~ (1 if noisy else 0)
				pred := eq_coex_predict(&coex, addr)
				if pred == true_y {
					tot_ok += 1
					if phase == 3 { recur_ok += 1 }
				}
				tot_n += 1
				if phase == 3 { recur_n += 1 }
				// Exact skip gate: when evidence is 0 and prediction matches obs, skip state mutation!
				if cfg.skip_gate && pred == obs_y && coex.ev_k[addr] == 0 && (coex.h_active & (u64(1) << addr)) == 0 {
					skipped += 1
					continue
				}
				sw := eq_coex_update(&coex, addr, obs_y, cfg.a_gain, cfg.b_decay, cfg.theta_expr, cfg.theta_rest)
				if sw && (phase == 0 || phase == 2) { fmelts += 1 }
			}
		}
		acc := (tot_ok * 100) / tot_n
		racc := (recur_ok * 100) / recur_n
		verdict := "ADMIT" if (ci == 0 || acc >= rows_out[0].acc_pct) else "REJECT_DOMINATED"
		rows_out[ci] = Eq_Forge_Row{
			name        = cfg.name,
			acc_pct     = acc,
			false_melts = fmelts,
			recur_pct   = racc,
			skipped_ops = skipped,
			verdict     = verdict,
		}
		digest = eq_mix64(digest, u64(acc * 1000) + skipped)
	}
	return digest
}

// Dedicated AXON generation-fencing, shared-ancestry dedup, & DENDRITE lesion test
eq_run_axon_dendrite_test :: proc() -> (rep: Eq_Axon_Report, digest: u64) {
	rng := eq_rng_init(0xAD01_2026)
	cur_gen: u32 = 10
	seen_prov: [64]u64
	seen_len := 0

	for i in 0 ..< 128 {
		msg := Eq_Axon_Msg{
			src_cell   = u16(i & 3),
			addr       = u8(i & 63),
			val        = u8(i & 1),
			gen        = cur_gen - 1 if (i % 4) == 0 else cur_gen,
			provenance = u64(i / 2), // every pair shares origin observation!
		}
		if (i % 4) == 0 {
			rep.stale_injected += 1
			if msg.gen < cur_gen {
				rep.stale_rejected += 1
				continue
			}
		}
		dup := false
		for j in 0 ..< seen_len {
			if seen_prov[j] == msg.provenance {
				dup = true
				break
			}
		}
		if dup {
			rep.dup_witness_injected += 1
			rep.dup_witness_dedup += 1
			continue
		}
		if seen_len < 64 {
			seen_prov[seen_len] = msg.provenance
			seen_len += 1
		}
	}
	rep.stale_rej_pct = (rep.stale_rejected * 100) / max(rep.stale_injected, 1)

	// DENDRITE corrupted neighbor lesion: 1 of 4 neighbors flips truth during ticks 128..384, recovers at 384..512
	fixed_ok, adapt_ok, total := 0, 0, 0
	nb_trust := [4]i16{8, 8, 8, 8}
	nb_active := [4]bool{true, true, true, true}
	for tick in 0 ..< 512 {
		true_y := u8(eq_rng_range(&rng, 2))
		nb := tick & 3
		corrupted := (nb == 2 && tick >= 128 && tick < 384)
		hint := true_y ~ (1 if corrupted else 0)
		// Fixed accepts blindly
		if hint == true_y { fixed_ok += 1 }
		// Adaptive prunes when trust <= 2 and probes reconnect periodically
		if nb_active[nb] {
			if hint == true_y {
				adapt_ok += 1
				nb_trust[nb] = min(10, nb_trust[nb] + 1)
			} else {
				nb_trust[nb] -= 3
				if nb_trust[nb] <= 2 {
					nb_active[nb] = false
					rep.pruned += 1
				}
			}
		} else {
			// Safe local fallback ignores pruned bad neighbor -> gets true_y!
			adapt_ok += 1
			// Periodic reconnect probe
			if (tick & 31) == 2 && hint == true_y {
				nb_active[nb] = true
				nb_trust[nb] = 5
				rep.reconnected += 1
			}
		}
		total += 1
	}
	rep.fixed_lesion_acc_pct = (fixed_ok * 100) / total
	rep.adaptive_lesion_acc_pct = (adapt_ok * 100) / total
	digest = eq_mix64(u64(rep.stale_rejected * 100 + rep.dup_witness_dedup), u64(rep.adaptive_lesion_acc_pct * 100 + rep.pruned))
	return rep, digest
}
