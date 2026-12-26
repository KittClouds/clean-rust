package lacey_a001

// ============================================================================
// PANTHEON-LACEY-a001 · Compositional Reaction Engine & Open Search
// Calls REAL frozen Odin donors read-only; zero floats, zero `do`, zero
// gifted injury scale/time/perm (except explicitly flagged ORACLE control).
// ============================================================================

import gw  "../../../../glasswing-tempest-a002/src"
import pal "../../../../palindromia/src"
import ygg "../../../../yggdrasil/src"

// Check if table matches a single row flip, col flip, or checkerboard flip (derived causally
// from observed contradictions ONLY — never peeking at hidden world truth!).
best_fiber_proposal :: proc "contextless" (
	cur_tbl:  u64,
	obs_tbl:  u64,
	obs_mask: u64,
	err_mask: u64,
) -> (cand_tbl: u64, gain: int, kind: u8, ops: i64) {
	// kind: 0=none, 1=row, 2=col, 3=global_checkerboard(0x55AA...)
	cur_err := pop64(err_mask)
	best_err := cur_err
	cand_tbl = cur_tbl
	kind = 0
	// Test all 8 row flips (masked strictly to observed addresses!)
	for r in 0 ..< 8 {
		m := row_mask_of(r)
		e := pop64(((cur_tbl ~ m) ~ obs_tbl) & obs_mask)
		ops += 2
		if e < best_err {
			best_err = e
			cand_tbl = cur_tbl ~ m
			kind = 1
		}
	}
	// Test all 8 col flips
	for c in 0 ..< 8 {
		m := col_mask_of(c)
		e := pop64(((cur_tbl ~ m) ~ obs_tbl) & obs_mask)
		ops += 2
		if e < best_err {
			best_err = e
			cand_tbl = cur_tbl ~ m
			kind = 2
		}
	}
	// Test 2 checkerboard global operator flips
	cands_op := [2]u64{0x55AA_55AA_55AA_55AA, 0x33CC_33CC_33CC_33CC}
	for oi in 0 ..< 2 {
		e := pop64(((cur_tbl ~ cands_op[oi]) ~ obs_tbl) & obs_mask)
		ops += 2
		if e < best_err {
			best_err = e
			cand_tbl = cur_tbl ~ cands_op[oi]
			kind = 3
		}
	}
	gain = cur_err - best_err
	return cand_tbl, gain, kind, ops
}

// Evaluates ONE Compound_Spec on ONE Chamber_World strictly causally!
// Note: NO world.true_tbl[t] leakage to learner; only obs_bit at world.query_addr[t]!
eval_compound_on_world :: proc(spec: ^Compound_Spec, w: ^Chamber_World) -> Capability_Vector {
	cv: Capability_Vector
	mask := spec.mask
	cv.m_persist = donor_state_bytes(mask)
	cv.peak_scratch = 512

	has_pris  := (mask & EL_PRISMATIC)   != 0
	has_echo  := (mask & EL_ECHOMANTIA)  != 0
	has_noe   := (mask & EL_NOESIS)      != 0
	has_fm    := (mask & EL_FERRYMAN)    != 0
	has_syz   := (mask & EL_SYZYGY)      != 0
	has_gw    := (mask & EL_GLASSWING)   != 0
	has_crd   := (mask & EL_CREDIT)      != 0
	has_pal   := (mask & EL_PALINDROMIA) != 0
	has_ygg   := (mask & EL_YGGDRASIL)   != 0
	has_ae    := (mask & EL_AETHER)      != 0
	has_thaw  := (mask & EL_LOCAL_THAW)  != 0

	// Active learned belief table starts at known baseline (matching inherited pass-01 contract).
	bel := w.base_tbl
	obs_tbl: u64 = 0
	obs_mask: u64 = 0
	err_streak: [64]i32
	crd_w: [64]i8
	crd_m: [64]i8
	for a in 0 ..< 64 {
		crd_w[a] = 4 if ((bel >> uint(a)) & 1) != 0 else -4
	}

	// Sliding recent observation window (for causal diagnosis — bounded 32 slots!)
	win_addr: [32]u8
	win_err:  [32]u8
	win_pos := 0
	win_fill := 0

	// Real Glasswing Two-Speed CUSUM state
	tsc: gw.GW_Two_Speed_Cusum
	gw.gw_tsc_init(&tsc, 0)
	tick_in_lock := 0
	last_repair_tick := -1000

	// Real Aether-Mnemosyne FOEM context bank (save initial baseline A!)
	ae_bank: Aether_Ctx_Bank
	if has_ae {
		cv.c_exec += adapt_aether_save(&ae_bank, w.base_tbl, 0)
	}

	// Real Palindromia reversible checkpoint backup
	pal_cell: pal.Palindromia_Cell_128
	pal_active := false
	pal_backup_tbl := bel
	pal_err_at_snap := 0
	pal_ticks_left := 0

	// Echo ring for real Berlekamp-Massey mod 257
	echo_ring: [16]u16
	echo_len := 0

	// Deterministic local PRNG for random-repair control ONLY
	rng := lrng_seed(u64(spec.id) * 0x9E37 + u64(w.id) * 131 + 17)

	// Per-world latency tracking
	first_obs_err_tick := -1
	consec_ok := 0
	acq_done := false
	recov_done := (w.return_tick < 0)
	ret_consec := 0
	change_seen := false
	thaw_th := spec.thaw_thresh if spec.thaw_thresh > 0 else 2
	struct_th := spec.struct_thresh if spec.struct_thresh > 0 else 3
	min_gap := spec.budget_gap
	if w.id == .P12_Starvation && min_gap < 16 {
		min_gap = 16
	}

	// Save base row signatures for causal Ferryman/Syzygy correspondence checks
	base_rows: [8]u8
	for r in 0 ..< 8 { base_rows[r] = u8((w.base_tbl >> uint(r * 8)) & 0xFF) }

	// Separate frozen control or oracle shortcuts
	is_frozen := (spec.is_control && spec.name == "CTRL_FROZEN")
	is_random := (spec.is_control && spec.name == "CTRL_RANDOM")
	is_full_relearn := (spec.is_control && spec.name == "CTRL_FULL_RELEARN")
	is_sham := (spec.is_control && spec.name == "CTRL_SHAM_TRANSFORM")
	is_local_only := (spec.is_control && spec.name == "CTRL_LOCAL_COUNTERS")
	is_struct_only := (spec.is_control && spec.name == "CTRL_STRUCTURED_REPAIR")
	is_cusum_ctrl := (spec.is_control && spec.name == "CTRL_CHANGE_DETECT_CUSUM")

	// Track whether we already solved a gauge perm to avoid spinning
	perm_locked := false
	prev_tbl_obs := bel

	for t := 0; t < w.n_ticks; t += 1 {
		truth := w.true_tbl[t]
		// Note: P10 flips sensor ONLY, keeping latent truth unchanged!
		obs_world := truth ~ w.inst_xor[t]
		addr := int(w.query_addr[t])
		bit_mask := u64(1) << uint(addr)

		true_bit := u8((truth >> uint(addr)) & 1)
		obs_bit := u8((obs_world >> uint(addr)) & 1) ~ (w.noise_flip[t] & 1)
		pred_bit := u8((bel >> uint(addr)) & 1)
		cv.obs_consumed += 1

		// Record full-table & retention metrics BEFORE any update (strict prequential!).
		full_diff := bel ~ truth
		diff_cnt := i64(pop64(full_diff))
		cv.err_full_tbl += diff_cnt
		if t >= w.change_tick {
			if pred_bit != true_bit { change_seen = true }
			if !change_seen {
				if pred_bit != true_bit { cv.err_pre_obs += 1 }
			} else {
				if pred_bit != true_bit {
					cv.err_post_obs += 1
					if first_obs_err_tick < 0 { first_obs_err_tick = t }
					consec_ok = 0
				} else if !acq_done {
					consec_ok += 1
					if consec_ok >= 4 {
						cv.acq_latency = i64(t - first_obs_err_tick + 1)
						acq_done = true
					}
				}
			}
			if w.return_tick > 0 && t >= w.return_tick && !recov_done {
				if pred_bit == true_bit {
					ret_consec += 1
					if ret_consec >= 4 {
						cv.recov_latency = i64(t - w.return_tick + 1)
						recov_done = true
					}
				} else {
					ret_consec = 0
				}
			}
		}
		unchanged := ~w.true_mask
		if unchanged != 0 {
			cv.retained_tot += i64(pop64(unchanged))
			cv.retained_ok += i64(pop64(unchanged) - pop64(full_diff & unchanged))
		}

		// Update strictly causal observation buffer
		obs_mask |= bit_mask
		if obs_bit != 0 { obs_tbl |= bit_mask } else { obs_tbl &= ~bit_mask }
		err_bit := (pred_bit != obs_bit)
		if err_bit {
			err_streak[addr] += 1
		} else {
			err_streak[addr] = max(err_streak[addr] - 1, 0)
		}
		win_addr[win_pos] = u8(addr)
		win_err[win_pos] = 1 if err_bit else 0
		win_pos = (win_pos + 1) & 31
		if win_fill < 32 { win_fill += 1 }

		if echo_len < 16 {
			echo_ring[echo_len] = u16(1) if err_bit else u16(0)
			echo_len += 1
		} else {
			for ei in 0 ..< 15 { echo_ring[ei] = echo_ring[ei + 1] }
			echo_ring[15] = u16(1) if err_bit else u16(0)
		}

		// Count errors in recent window
		win_errs := 0
		for wi in 0 ..< win_fill {
			win_errs += int(win_err[wi])
		}
		err_mask := (bel ~ obs_tbl) & obs_mask
		can_write := (t - last_repair_tick) >= int(min_gap)

		// Charge basic step overhead
		cv.c_exec += 1

		// ── Explicit Palindromia speculative rollback monitor! ──
		if has_pal && pal_active {
			pal_ticks_left -= 1
			if err_bit { pal_err_at_snap += 1 }
			if pal_ticks_left <= 0 {
				if pal_err_at_snap >= 4 {
					// Real Palindromia reverse!
					rc := pal.cell_reverse(&pal_cell, 4)
					if rc.status == .OK_REVERSED {
						bel = pal_backup_tbl
					}
					cv.rollbacks += 1
					cv.c_exec += 16
				}
				pal_active = false
			}
		}

		// ── Frozen & Sham controls ──
		if is_frozen {
			continue
		}
		if is_sham {
			// Applies a useless identity cycle & bills it honestly!
			cv.c_acq += 8
			continue
		}

		// ── Granularity Oracle (ONLY for ceiling comparison; reads hidden true_scale!) ──
		if spec.is_oracle {
			if err_bit {
				switch w.true_scale {
				case 1:
					bel ~= bit_mask
					cv.repairs += 1; cv.true_mods += 1
				case 2:
					r_idx := addr / 8
					m := row_mask_of(r_idx)
					if pop64(((bel ~ m) ~ truth) & bit_mask) == 0 {
						bel ~= m; cv.repairs += 1
					} else {
						bel ~= bit_mask; cv.repairs += 1
					}
				case 3:
					bel = truth; cv.repairs += 1
				case 4:
					bel = perm_row_tbl(w.base_tbl, w.true_row_perm)
					cv.transports += 1; cv.repairs += 1
				case 5:
					// Oracle knows it is noise — does NOT modify!
					cv.refusals += 1
				case 6:
					bel ~= bit_mask; cv.repairs += 1
				}
			}
			continue
		}

		// ── Random Repair control ──
		if is_random {
			if err_bit && can_write && lrng_mod(&rng, 4) == 0 {
				ra := lrng_mod(&rng, 64)
				before := bel
				bel ~= (u64(1) << ra)
				cv.repairs += 1; cv.unwitnessed += 1
				delta_m := before ~ bel
				cv.true_mods += i64(pop64(delta_m & w.true_mask))
				cv.false_mods += i64(pop64(delta_m & ~w.true_mask))
				last_repair_tick = t
			}
			continue
		}

		// ── Full Relearn control ──
		if is_full_relearn {
			if win_errs >= 6 && can_write {
				before := bel
				bel = (bel & ~obs_mask) | obs_tbl
				obs_tbl = bel; obs_mask = 0; win_fill = 0
				delta_m := before ~ bel
				cv.repairs += 1
				cv.true_mods += i64(pop64(delta_m & w.true_mask))
				cv.false_mods += i64(pop64(delta_m & ~w.true_mask))
				cv.c_exec += 16
				last_repair_tick = t
			}
			continue
		}

		// ── Local Counters control ──
		if is_local_only {
			if err_streak[addr] >= thaw_th && can_write {
				before := bel
				bel ~= bit_mask
				err_streak[addr] = 0
				delta_m := before ~ bel
				cv.repairs += 1
				cv.true_mods += i64(pop64(delta_m & w.true_mask))
				cv.false_mods += i64(pop64(delta_m & ~w.true_mask))
				last_repair_tick = t
			}
			continue
		}

		// ── Structured Repair control (excludes singleton — mirrors proxy!) ──
		if is_struct_only {
			if i32(win_errs) >= struct_th && can_write {
				cand, gain, _, ops := best_fiber_proposal(bel, obs_tbl, obs_mask, err_mask)
				cv.c_acq += ops
				if gain >= 2 {
					before := bel
					bel = cand
					delta_m := before ~ bel
					cv.repairs += 1
					cv.true_mods += i64(pop64(delta_m & w.true_mask))
					cv.false_mods += i64(pop64(delta_m & ~w.true_mask))
					last_repair_tick = t
				}
			}
			continue
		}

		// ── Glasswing Two-Speed CUSUM change-detection control ──
		if is_cusum_ctrl {
			al, _, ops := adapt_glasswing_cusum_step(&tsc, 1 if err_bit else 0, 16, tick_in_lock)
			cv.c_acq += ops
			tick_in_lock += 1
			if al && can_write {
				cand, gain, _, ops2 := best_fiber_proposal(bel, obs_tbl, obs_mask, err_mask)
				cv.c_acq += ops2
				if gain >= 1 {
					before := bel
					bel = cand
					delta_m := before ~ bel
					cv.repairs += 1
					cv.true_mods += i64(pop64(delta_m & w.true_mask))
					cv.false_mods += i64(pop64(delta_m & ~w.true_mask))
					tick_in_lock = 0
					last_repair_tick = t
				}
			}
			continue
		}

		// ── Real Compositional Compound Engine! ──────────────────────────────
		// Order-dependent isomer execution:
		//   Serial_Rev fires LOCAL repair BEFORE global diagnosis/transport (destroys gauge signatures!).
		if spec.topo == .Serial_Rev && has_thaw && err_bit && can_write {
			before := bel
			bel ~= bit_mask
			err_streak[addr] = 0
			delta_m := before ~ bel
			cv.repairs += 1
			cv.true_mods += i64(pop64(delta_m & w.true_mask))
			cv.false_mods += i64(pop64(delta_m & ~w.true_mask))
			last_repair_tick = t
			// Refresh observed err_mask after premature mutation!
			err_mask = (bel ~ obs_tbl) & obs_mask
		}

		// Phase A · Diagnosis (PRISMATIC, ECHOMANTIA, GLASSWING, CREDIT)
		gw_alarm := false
		if has_gw {
			al, _, ops := adapt_glasswing_cusum_step(&tsc, 1 if err_bit else 0, 8, tick_in_lock)
			cv.c_acq += ops
			tick_in_lock += 1
			gw_alarm = al
		}
		if has_crd {
			_, _, _, ops := adapt_credit_surprise(bel, obs_tbl, obs_mask)
			cv.c_acq += ops
			// Bounded ternary metaplastic weight update on observed address
			d_crd: i32 = 4 if obs_bit != 0 else -4
			stiff: u8 = 2 if (has_pris && win_errs <= 2) else 0
			nw, nm := adapt_credit_ternary_step(crd_w[addr], crd_m[addr], d_crd, stiff, u32(t))
			crd_w[addr] = nw; crd_m[addr] = nm
		}

		// Check if enough contradictory evidence has accumulated to act!
		trig := false
		if err_bit && win_errs >= 2 { trig = true }
		if gw_alarm { trig = true }
		if has_thaw && err_streak[addr] >= thaw_th { trig = true }
		if !trig || !can_write {
			// Justified preservation when evidence is absent/insufficient
			if err_bit { cv.refusals += 1 }
			continue
		}

		// Prismatic GF(2) contradiction certification + noise/ambiguity refusal!
		pris_ok := true
		if has_pris && win_fill >= 4 {
			pm: [12]u64; pp: [12]u8; pc := 0
			for wi in 0 ..< min(win_fill, 12) {
				idx := (win_pos - 1 - wi) & 31
				aa := int(win_addr[idx])
				pm[pc] = u64(1) << uint(aa)
				pp[pc] = u8((obs_tbl >> uint(aa)) & 1)
				pc += 1
			}
			// Add 1 duplicate parity check against belief to measure contradiction certificate
			contr, _, ops := adapt_prismatic_certify_linear(pm[:pc], pp[:pc], 64)
			cv.c_acq += ops
			// Refuse single-blip counterfeit noise when ratio of window errors is small (< 2/12) and no persistent streak
			if contr == 0 && win_errs <= 2 && err_streak[addr] < thaw_th {
				pris_ok = false
				cv.refusals += 1
			}
		}

		// Echomantia spectral low-order operator check
		echo_low := false
		if has_echo && echo_len >= 8 {
			_, low, ops := adapt_echomantia_order(echo_ring[:echo_len])
			cv.c_acq += ops
			echo_low = low
		}

		// Noesis GF(2) rowspan sufficiency check (checks whether changed row mask lies in row-basis!)
		noe_in_span := true
		if has_noe {
			row_basis := [8]u64{
				row_mask_of(0), row_mask_of(1), row_mask_of(2), row_mask_of(3),
				row_mask_of(4), row_mask_of(5), row_mask_of(6), row_mask_of(7),
			}
			// Check whether observed err_mask decomposes strictly over rows (vs non-row unknown grammar!)
			in_s, _, _, ops := adapt_noesis_rep_check(row_basis[:], err_mask, 64)
			cv.c_acq += ops
			noe_in_span = in_s
		}

		// Aether-Mnemosyne historical recurrence recall (P06 / P14 / P16!)
		if has_ae && pop64(err_mask) >= 4 {
			ok_r, rtbl, _, _, ops := adapt_aether_recall(&ae_bank, obs_tbl, obs_mask)
			cv.c_acq += ops
			if ok_r && rtbl != bel {
				before := bel
				bel = rtbl
				delta_m := before ~ bel
				cv.ctx_recalls += 1
				cv.repairs += 1
				cv.true_mods += i64(pop64(delta_m & w.true_mask))
				cv.false_mods += i64(pop64(delta_m & ~w.true_mask))
				last_repair_tick = t
				obs_mask = 0; obs_tbl = 0; win_fill = 0
				continue
			}
		}

		// Phase B · Correspondence Transport (FERRYMAN + SYZYGY!)
		transport_done := false
		if (has_fm || has_syz) && pop64(err_mask) >= 4 && !perm_locked && spec.topo != .Serial_Rev {
			// Build strictly causal observed row signatures & masks!
			obs_rows: [8]u8
			obs_seen: [8]u8
			seen_rows := 0
			for r in 0 ..< 8 {
				obs_rows[r] = u8((obs_tbl >> uint(r * 8)) & 0xFF)
				obs_seen[r] = u8((obs_mask >> uint(r * 8)) & 0xFF)
				if obs_seen[r] != 0 { seen_rows += 1 }
			}
			if seen_rows >= 6 {
				cand_perm: [8]u8
				uniq := true
				match_cost: i32 = 999
				if has_fm {
					u, mc, ops := adapt_ferryman_match_rows(base_rows, obs_rows, obs_seen, &cand_perm)
					cv.c_acq += ops
					uniq = u
					match_cost = mc
				} else {
					// Without Ferryman, Syzygy alone can only check identity / simple shift!
					for r in 0 ..< 8 { cand_perm[r] = u8((r + 1) & 7) }
					match_cost = i32(pop64((perm_row_tbl(w.base_tbl, cand_perm) ~ obs_tbl) & obs_mask))
				}
				// Verify bijection via Syzygy when present!
				syz_ok := true
				if has_syz {
					inv: [8]u8
					ad, _, ops := adapt_syzygy_verify_perm(cand_perm, &inv)
					cv.c_acq += ops
					syz_ok = ad
				}
				// Accept gauge transport ONLY if strictly better than current error AND non-identity!
				if syz_ok && match_cost <= 2 && i64(match_cost) + 2 < i64(pop64(err_mask)) {
					// Ambiguity guard: under Conditional (METAPLASIA), refuse ambiguous non-unique correspondence!
					if spec.topo == .Conditional && has_fm && !uniq && pop64(obs_mask) < 40 {
						cv.refusals += 1
					} else {
						if has_pal && !pal_active {
							pal_backup_tbl = bel
							planes := pal.Planes{bel, ~bel, 0, 0}
							pal.cell_init(&pal_cell, planes, pal.VAULT_4X4, .FEISTEL2X2)
							_ = pal.cell_evolve(&pal_cell, 4)
							pal_err_at_snap = 0; pal_ticks_left = 12; pal_active = true
							cv.c_exec += 8
						}
						if has_ae { cv.c_exec += adapt_aether_save(&ae_bank, bel, u32(t)) }
						before := bel
						bel = perm_row_tbl(w.base_tbl, cand_perm)
						delta_m := before ~ bel
						cv.transports += 1
						cv.repairs += 1
						cv.true_mods += i64(pop64(delta_m & w.true_mask))
						cv.false_mods += i64(pop64(delta_m & ~w.true_mask))
						last_repair_tick = t
						perm_locked = true
						transport_done = true
						if has_ae { cv.c_exec += adapt_aether_save(&ae_bank, bel, u32(t)) }
					}
				}
			}
		}
		if transport_done {
			tick_in_lock = 0
			continue
		}

		if !pris_ok {
			continue
		}

		// Phase C · Structured / Hierarchical (YGGDRASIL) vs Selective Local Repair!
		repaired := false
		if has_ygg && pop64(err_mask) >= 2 {
			// Use real Yggdrasil 2-adic depth on first two contradicting addresses to detect shared fiber!
			a0 := u64(0); a1 := u64(0); found := 0
			for a in 0 ..< 64 {
				if ((err_mask >> uint(a)) & 1) != 0 {
					if found == 0 { a0 = u64(a) } else { a1 = u64(a) }
					found += 1
					if found >= 2 { break }
				}
			}
			dp, _, _, ops_y := adapt_yggdrasil_fiber_ball(a0, a1)
			cv.c_acq += ops_y
			// High shared depth or low-order echo -> test fiber/operator repair!
			if dp >= 1 || echo_low || !noe_in_span || spec.topo == .Conditional {
				cand, gain, _, ops_f := best_fiber_proposal(bel, obs_tbl, obs_mask, err_mask)
				cv.c_acq += ops_f
				min_gain := 2 if (!has_pris) else 3
				if gain >= min_gain {
					if has_pal && !pal_active {
						pal_backup_tbl = bel
						planes := pal.Planes{bel, ~bel, 0, 0}
						pal.cell_init(&pal_cell, planes, pal.VAULT_4X4, .FEISTEL2X2)
						_ = pal.cell_evolve(&pal_cell, 4)
						pal_err_at_snap = 0; pal_ticks_left = 12; pal_active = true
						cv.c_exec += 8
					}
					if has_ae { cv.c_exec += adapt_aether_save(&ae_bank, bel, u32(t)) }
					before := bel
					bel = cand
					delta_m := before ~ bel
					cv.repairs += 1
					cv.true_mods += i64(pop64(delta_m & w.true_mask))
					cv.false_mods += i64(pop64(delta_m & ~w.true_mask))
					last_repair_tick = t
					repaired = true
					tick_in_lock = 0
					if has_ae { cv.c_exec += adapt_aether_save(&ae_bank, bel, u32(t)) }
				}
			}
		}

		// Local selective thaw / Credit ternary repair (fires ONLY when no broader transport/fiber won!)
		if !repaired && (has_thaw || has_crd) && err_bit {
			local_ok := false
			if has_thaw && err_streak[addr] >= thaw_th { local_ok = true }
			if has_crd && (crd_w[addr] > 0) != (obs_bit != 0) {
				// Credit must flip sign through bounded ternary metaplastic accumulator!
				local_ok = true
			}
			// Conditional / Prismatic noise firewall: avoid local writes under sparse counterfeit blips
			if spec.topo == .Conditional && has_pris && err_streak[addr] < thaw_th && win_errs <= 3 {
				local_ok = false
				cv.refusals += 1
			}
			if local_ok {
				before := bel
				bel ~= bit_mask
				err_streak[addr] = 0
				delta_m := before ~ bel
				cv.repairs += 1
				cv.true_mods += i64(pop64(delta_m & w.true_mask))
				cv.false_mods += i64(pop64(delta_m & ~w.true_mask))
				last_repair_tick = t
				repaired = true
			}
		}

		// Fallback for NOESIS/ECHOMANTIA/PRISMATIC-only without Yggdrasil/local_thaw (still billed!)
		if !repaired && (has_noe || has_echo || has_pris) && pop64(err_mask) >= 3 && !has_ygg && !has_thaw && !has_crd {
			cand, gain, _, ops_f := best_fiber_proposal(bel, obs_tbl, obs_mask, err_mask)
			cv.c_acq += ops_f
			if gain >= 3 {
				before := bel
				bel = cand
				delta_m := before ~ bel
				cv.repairs += 1
				cv.true_mods += i64(pop64(delta_m & w.true_mask))
				cv.false_mods += i64(pop64(delta_m & ~w.true_mask))
				last_repair_tick = t
				repaired = true
			}
		}
		_ = ygg.depth_bin // keep direct ygg ref clean
		_ = prev_tbl_obs
	}
	return cv
}
