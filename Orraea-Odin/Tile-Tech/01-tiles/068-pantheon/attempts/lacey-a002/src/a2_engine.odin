package lacey_a002

// ============================================================================
// PANTHEON-LACEY-a002 · ASCENSION Compositional Engine
// Streaming O(1) memory, zero floats, zero `do`, strict causal observation,
// real frozen donors (11), explicit donor vs adapter ops billing, dynamic
// isomerism, revisable correspondence + shelter, homeostasis, metabolism,
// metaplasticity, and compensatory adaptation!
// ============================================================================

import pal "../../../../palindromia/src"

best_fiber_prop :: proc "contextless" (
	cur_tbl, obs_tbl, obs_mask, err_mask: u64,
) -> (cand: u64, gain: int, kind: u8, ops: i64) {
	cur_err := pop64(err_mask)
	best_err := cur_err
	cand = cur_tbl
	kind = 0
	for r in 0 ..< 8 {
		m := row_mask_of(r)
		e := pop64(((cur_tbl ~ m) ~ obs_tbl) & obs_mask)
		ops += 2
		if e < best_err { best_err = e; cand = cur_tbl ~ m; kind = 1 }
	}
	for c in 0 ..< 8 {
		m := col_mask_of(c)
		e := pop64(((cur_tbl ~ m) ~ obs_tbl) & obs_mask)
		ops += 2
		if e < best_err { best_err = e; cand = cur_tbl ~ m; kind = 2 }
	}
	ops_tbl := [3]u64{0x55AA_55AA_55AA_55AA, 0x33CC_33CC_33CC_33CC, ~u64(0)}
	for oi in 0 ..< 3 {
		e := pop64(((cur_tbl ~ ops_tbl[oi]) ~ obs_tbl) & obs_mask)
		ops += 2
		if e < best_err { best_err = e; cand = cur_tbl ~ ops_tbl[oi]; kind = 3 }
	}
	return cand, cur_err - best_err, kind, ops
}

eval_compound_v2 :: proc(
	spec: ^Compound_Spec_V2,
	g:    Env_Genome,
	seed: u64,
	lightweight_screen: bool = false, // skips Palindromia Feistel trace when screening? NO — keep real!
) -> Capability_Vector_V2 {
	_ = lightweight_screen
	cv: Capability_Vector_V2
	es: Env_Stream
	env_stream_init(&es, g, seed)

	cv.m_persist = donor_state_bytes(spec.mask, spec.perm_mode, spec.state_mode)
	cv.behav_hash = 0xcbf29ce484222325

	bel := es.base_tbl
	obs_tbl: u64 = 0
	obs_mask: u64 = 0
	err_streak: [64]i32
	crd_w: [64]i8
	crd_m: [64]i8
	for a in 0 ..< 64 { crd_w[a] = 4 if ((bel >> uint(a)) & 1) != 0 else -4 }

	win_addr: [32]u8
	win_err:  [32]u8
	win_pos := 0
	win_fill := 0
	win_cap := int(spec.win_len)
	if win_cap < 8 { win_cap = 8 }
	if win_cap > 32 { win_cap = 32 }

	gwa: GW_Win_Adapter
	ad_gw_init(&gwa, spec.cusum_win_k if spec.cusum_win_k > 0 else 1, spec.cusum_scale if spec.cusum_scale > 0 else 1)

	bcusum: Conv_Bernoulli_Cusum
	conv_bcusum_init(&bcusum, 1280)
	ewma: Conv_Ewma
	ewma.thresh = 3500

	cb: Ctx_Bank
	if (spec.mask & EL_AETHER) != 0 {
		id_p := [8]u8{0, 1, 2, 3, 4, 5, 6, 7}
		d_o, gr := ad_aether_save(&cb, es.base_tbl, 0, id_p, true)
		cv.donor_ops += d_o; cv.c_exec += d_o; cv.repr_growth += gr
		cv.infl.ae_saves += 1
	}

	hgov: Homeo_Gov
	init_th := spec.thaw_thresh if spec.thaw_thresh > 0 else 2
	ad_homeo_init(&hgov, init_th)
	eff_thaw_th := init_th
	struct_th := spec.struct_thresh if spec.struct_thresh > 0 else 3
	min_gap := i32(max(int(spec.budget_gap), int(g.min_gap)))

	pal_cell: pal.Palindromia_Cell_128
	pal_active := false
	pal_backup := bel
	pal_errs := 0
	pal_left := 0

	echo_ring: [16]u16
	echo_len := 0

	base_rows: [8]u8
	for r in 0 ..< 8 { base_rows[r] = u8((es.base_tbl >> uint(r * 8)) & 0xFF) }

	// Dynamic isomerism causal state (ZERO hidden env labels!)
	// 0=Serial_Fwd (cautious/transport), 1=Serial_Rev (fast local), 2=Conditional (multi-hyp)
	active_topo := spec.topo
	if active_topo == .Dynamic_Isomer { active_topo = .Conditional }
	last_switch_tick: i32 = -1000
	bandit_scores: [3]i32 = {0, 0, 0} // for Bandit_Topo_Conv baseline
	bandit_arm := 2
	bandit_win_err: i32 = 0
	bandit_cnt: i32 = 0

	// Correspondence lock & revisable unlock state
	perm_locked := false
	post_tr_errs := 0
	post_tr_ok := 0
	active_perm := [8]u8{0, 1, 2, 3, 4, 5, 6, 7}
	rng := rng_seed(u64(spec.id) * 0x9E37 + seed + u64(g.id) * 131)

	// Energy budget (metabolism!)
	energy := i64(spec.metabol_cap)
	use_metabol := spec.metabol_cap > 0

	// Dropout / Compensatory tracking
	dropout_t := g.dropout_tick if g.dropout_tick > 0 else spec.dropout_tick
	dropout_b := g.dropout_bit if g.dropout_bit != 0 else spec.dropout_bit
	comp_active := false
	comp_errs := 0

	// Latency & error metrics
	first_err_t: i32 = -1
	consec_ok := 0
	acq_done := false
	change_seen := false
	last_rep_t: i32 = -1000
	delay_cnt: i32 = 0

	for t: i32 = 0; t < g.n_ticks; t += 1 {
		truth, inst_xor, addr, noise := env_stream_tick(&es, t)
		obs_world := truth ~ inst_xor
		bmask := u64(1) << uint(addr)
		true_bit := u8((truth >> uint(addr)) & 1)
		obs_bit := u8((obs_world >> uint(addr)) & 1) ~ (noise & 1)
		pred_bit := u8((bel >> uint(addr)) & 1)
		cv.obs_consumed += 1

		// Strict prequential scoring!
		full_diff := bel ~ truth
		if t >= g.change_tick {
			if pred_bit != true_bit { change_seen = true }
			if !change_seen {
				if pred_bit != true_bit { cv.err_pre_obs += 1 }
			} else {
				if pred_bit != true_bit {
					cv.err_post_obs += 1
					if first_err_t < 0 { first_err_t = t }
					consec_ok = 0
					if perm_locked && es.genome.true_scale == 4 { cv.wrong_perm_t += 1 }
					else if es.genome.ambig_mode != 0 && t < g.change_tick + 40 { cv.unident_t += 1 }
					else { cv.wrong_bel_t += 1 }
				} else if !acq_done {
					consec_ok += 1
					if consec_ok >= 4 {
						cv.acq_latency = i64(t - first_err_t + 1)
						acq_done = true
					}
				}
			}
		}
		cv.err_full_tbl += i64(pop64(full_diff))
		unchanged := ~es.true_mask
		if unchanged != 0 {
			u_cnt := i64(pop64(unchanged))
			cv.retained_tot += u_cnt
			cv.retained_ok += u_cnt - i64(pop64(full_diff & unchanged))
		}
		if t < 64 || (t & 63) == 0 {
			cv.behav_hash = fnv_mix(cv.behav_hash, (u64(pred_bit) << 8) | u64(t & 0xFF))
		}

		// Update strictly causal observation history
		obs_mask |= bmask
		if obs_bit != 0 { obs_tbl |= bmask } else { obs_tbl &= ~bmask }
		err_bit := (pred_bit != obs_bit)
		if err_bit { err_streak[addr] += 1 } else { err_streak[addr] = max(err_streak[addr] - 1, 0) }
		win_addr[win_pos] = u8(addr)
		win_err[win_pos] = 1 if err_bit else 0
		win_pos += 1
		if win_pos >= win_cap { win_pos = 0 }
		if win_fill < win_cap { win_fill += 1 }

		if (spec.mask & EL_ECHOMANTIA) != 0 {
			if echo_len < 16 {
				echo_ring[echo_len] = 1 if err_bit else 0
				echo_len += 1
			} else {
				for ei in 0 ..< 15 { echo_ring[ei] = echo_ring[ei + 1] }
				echo_ring[15] = 1 if err_bit else 0
			}
		}

		win_errs := 0
		for wi in 0 ..< win_fill { win_errs += int(win_err[wi]) }
		err_mask := (bel ~ obs_tbl) & obs_mask
		can_write := (t - last_rep_t) >= min_gap
		if !can_write && err_bit { cv.starve_ticks += 1 }

		cv.c_exec += 1

		// Effective element mask (with mid-stream dropout + optional compensation!)
		eff_mask := spec.mask
		if dropout_t > 0 && t >= dropout_t {
			eff_mask &= ~dropout_b
			if err_bit { comp_errs += 1 } else if comp_errs > 0 { comp_errs -= 1 }
			// Compensatory adaptation (ONLY in Homeostatic_Net when dropout kills primary repair!)
			if spec.topo == .Homeostatic_Net && !comp_active && comp_errs >= 6 {
				comp_active = true
				cv.infl.compensations += 1
				cv.switch_cost += 12
			}
			if comp_active {
				eff_mask |= EL_LOCAL_THAW
			}
		}

		has_pris := (eff_mask & EL_PRISMATIC)   != 0
		has_echo := (eff_mask & EL_ECHOMANTIA)  != 0
		has_noe  := (eff_mask & EL_NOESIS)      != 0
		has_fm   := (eff_mask & EL_FERRYMAN)    != 0
		has_syz  := (eff_mask & EL_SYZYGY)      != 0
		has_gw   := (eff_mask & EL_GLASSWING)   != 0
		has_crd  := (eff_mask & EL_CREDIT)      != 0
		has_pal  := (eff_mask & EL_PALINDROMIA) != 0
		has_ygg  := (eff_mask & EL_YGGDRASIL)   != 0
		has_ae   := (eff_mask & EL_AETHER)      != 0
		has_thaw := (eff_mask & EL_LOCAL_THAW)  != 0
		has_hm   := (eff_mask & EL_HOMEOSTASIS) != 0

		// Post-transport contradiction tracking for revisable perm_mode >= 1!
		if perm_locked {
			if err_bit { post_tr_errs += 1; post_tr_ok = 0 } else { post_tr_ok += 1; if post_tr_ok >= 8 { post_tr_errs = 0 } }
			if spec.perm_mode >= 1 && post_tr_errs >= 5 {
				perm_locked = false
				post_tr_errs = 0
				cv.infl.perm_unlocks += 1
				cv.verify_cost += 8
				// Reset stale observation mask when reopening correspondence!
				obs_mask = bmask
				obs_tbl = u64(obs_bit) << uint(addr)
				err_mask = (bel ~ obs_tbl) & obs_mask
			}
		}

		// Palindromia speculative rollback monitor
		if has_pal && pal_active {
			pal_left -= 1
			if err_bit { pal_errs += 1 }
			if pal_left <= 0 {
				if pal_errs >= 4 {
					rc := pal.cell_reverse(&pal_cell, 4)
					if rc.status == .OK_REVERSED { bel = pal_backup }
					cv.rollbacks += 1; cv.infl.pal_rollbacks += 1
					cv.restore_cost += 16; cv.c_exec += 16; cv.donor_ops += 16
				}
				pal_active = false
			}
		}

		// Homeostasis live threshold regulation (ASCENSION III!)
		if has_hm {
			t_bp := i32(spec.homeo_target) if spec.homeo_target > 0 else i32(1200)
			new_th, d_o, cl := ad_homeo_step(&hgov, 1 if err_bit else 0, 1 if (pal_active && pal_errs >= 3) else 0, t_bp)
			eff_thaw_th = new_th
			cv.donor_ops += d_o; cv.c_acq += d_o; cv.infl.hm_steps += 1
			if cl { cv.infl.hm_clamps += 1 }
		} else if spec.metaplastic != 0 && win_fill >= 16 && (t & 15) == 0 {
			// Simple bounded integer metaplasticity from recent error density
			if win_errs >= 8 && eff_thaw_th > 1 { eff_thaw_th -= 1 }
			else if win_errs <= 2 && eff_thaw_th < 5 { eff_thaw_th += 1 }
		}

		// ── Controls ────────────────────────────────────────────────────────
		switch spec.ctrl {
		case .None:
		case .Frozen:
			if pred_bit != true_bit && t >= g.change_tick { cv.unres_oblig += 1 }
			continue
		case .Sham_Transform:
			cv.adapter_ops += 8; cv.c_acq += 8
			if pred_bit != true_bit && t >= g.change_tick { cv.unres_oblig += 1 }
			continue
		case .Oracle_Granularity:
			if err_bit {
				switch es.genome.true_scale {
				case 1: bel ~= bmask; cv.repairs += 1; cv.true_mods += 1
				case 2:
					m := row_mask_of(addr / 8)
					if pop64(((bel ~ m) ~ truth) & bmask) == 0 { bel ~= m } else { bel ~= bmask }
					cv.repairs += 1
				case 3: bel = truth; cv.repairs += 1
				case 4: bel = perm_row_tbl(es.base_tbl, es.true_perm); cv.transports += 1; cv.repairs += 1
				case 5: cv.refusals += 1; if pred_bit != true_bit { cv.unres_oblig += 1 }
				case 6, 7: bel ~= bmask; cv.repairs += 1
				}
			}
			continue
		case .Oracle_Topology:
			// Hidden-label topology ceiling (picks best fixed mode for true_scale!)
			switch es.genome.true_scale {
			case 1: active_topo = .Serial_Rev
			case 4: active_topo = .Serial_Fwd
			case 5: active_topo = .Conditional
			case:   active_topo = .Conditional
			}
		case .Random_Repair:
			if err_bit && can_write && rng_mod(&rng, 4) == 0 {
				ra := rng_mod(&rng, 64)
				before := bel; bel ~= (u64(1) << ra)
				dm := before ~ bel
				cv.repairs += 1; cv.unwitnessed += 1
				cv.true_mods += i64(pop64(dm & es.true_mask))
				cv.false_mods += i64(pop64(dm & ~es.true_mask))
				last_rep_t = t
			}
			continue
		case .Full_Relearn:
			if win_errs >= 6 && can_write {
				before := bel; bel = (bel & ~obs_mask) | obs_tbl
				obs_tbl = bel; obs_mask = 0; win_fill = 0
				dm := before ~ bel
				cv.repairs += 1
				cv.true_mods += i64(pop64(dm & es.true_mask))
				cv.false_mods += i64(pop64(dm & ~es.true_mask))
				cv.c_exec += 16; last_rep_t = t
			}
			continue
		case .Local_Counters:
			if err_streak[addr] >= eff_thaw_th && can_write {
				before := bel; bel ~= bmask; err_streak[addr] = 0
				dm := before ~ bel
				cv.repairs += 1; cv.infl.thaw_flips += 1
				cv.true_mods += i64(pop64(dm & es.true_mask))
				cv.false_mods += i64(pop64(dm & ~es.true_mask))
				last_rep_t = t
			} else if err_bit { cv.refusals += 1; if pred_bit != true_bit { cv.unres_oblig += 1 } }
			continue
		case .Structured_Only:
			if i32(win_errs) >= struct_th && can_write {
				cand, gain, _, ops := best_fiber_prop(bel, obs_tbl, obs_mask, err_mask)
				cv.adapter_ops += ops; cv.c_acq += ops
				if gain >= 2 {
					before := bel; bel = cand
					dm := before ~ bel
					cv.repairs += 1; cv.true_mods += i64(pop64(dm & es.true_mask))
					cv.false_mods += i64(pop64(dm & ~es.true_mask))
					last_rep_t = t
				}
			}
			continue
		case .Glasswing_Cusum:
			al, _, d_o, a_o := ad_gw_step(&gwa, 1 if err_bit else 0, 16)
			cv.donor_ops += d_o; cv.adapter_ops += a_o; cv.c_acq += d_o + a_o
			cv.infl.gw_calls += 1 if d_o > 0 else 0
			if al { cv.infl.gw_alarms += 1 }
			if al && can_write {
				cand, gain, _, ops2 := best_fiber_prop(bel, obs_tbl, obs_mask, err_mask)
				cv.adapter_ops += ops2; cv.c_acq += ops2
				if gain >= 1 {
					before := bel; bel = cand
					dm := before ~ bel
					cv.repairs += 1; cv.true_mods += i64(pop64(dm & es.true_mask))
					cv.false_mods += i64(pop64(dm & ~es.true_mask))
					last_rep_t = t
				} else if err_bit {
					bel ~= bmask; cv.repairs += 1; last_rep_t = t
				}
			} else if pred_bit != true_bit && t >= g.change_tick { cv.unres_oblig += 1 }
			continue
		case .Bernoulli_Cusum_Conv:
			al, ops := conv_bcusum_step(&bcusum, 1 if err_bit else 0)
			cv.adapter_ops += ops; cv.c_acq += ops
			if al { cv.infl.gw_alarms += 1 }
			if al && can_write {
				cand, gain, _, ops2 := best_fiber_prop(bel, obs_tbl, obs_mask, err_mask)
				cv.adapter_ops += ops2; cv.c_acq += ops2
				if gain >= 1 {
					before := bel; bel = cand; dm := before ~ bel
					cv.repairs += 1; cv.true_mods += i64(pop64(dm & es.true_mask))
					cv.false_mods += i64(pop64(dm & ~es.true_mask))
					last_rep_t = t
				}
			} else if pred_bit != true_bit && t >= g.change_tick { cv.unres_oblig += 1 }
			continue
		case .Ewma_Shift_Conv:
			al, ops := conv_ewma_step(&ewma, 1 if err_bit else 0)
			cv.adapter_ops += ops; cv.c_acq += ops
			if al { cv.infl.gw_alarms += 1 }
			if al && can_write {
				cand, gain, _, ops2 := best_fiber_prop(bel, obs_tbl, obs_mask, err_mask)
				cv.adapter_ops += ops2; cv.c_acq += ops2
				if gain >= 1 {
					before := bel; bel = cand; dm := before ~ bel
					cv.repairs += 1; cv.true_mods += i64(pop64(dm & es.true_mask))
					cv.false_mods += i64(pop64(dm & ~es.true_mask))
					last_rep_t = t
				}
			} else if pred_bit != true_bit && t >= g.change_tick { cv.unres_oblig += 1 }
			continue
		case .Bandit_Topo_Conv:
			bandit_cnt += 1
			if err_bit { bandit_win_err += 1 }
			if bandit_cnt >= 32 {
				reward := 32 - bandit_win_err
				bandit_scores[bandit_arm] = (bandit_scores[bandit_arm] + reward) >> 1
				best_a := 0
				for k in 1 ..< 3 { if bandit_scores[k] > bandit_scores[best_a] { best_a = k } }
				if rng_mod(&rng, 5) == 0 { best_a = int(rng_mod(&rng, 3)) }
				if best_a != bandit_arm {
					bandit_arm = best_a
					cv.infl.topo_switches += 1; cv.switch_cost += 6; cv.c_acq += 6
				}
				active_topo = .Serial_Fwd if bandit_arm == 0 else (.Serial_Rev if bandit_arm == 1 else .Conditional)
				bandit_cnt = 0; bandit_win_err = 0
			}
		case .Random_Topo_Switch:
			if t > 0 && (t & 31) == 0 {
				pick := rng_mod(&rng, 3)
				nt := Topology.Serial_Fwd if pick == 0 else (Topology.Serial_Rev if pick == 1 else Topology.Conditional)
				if nt != active_topo {
					active_topo = nt
					cv.infl.topo_switches += 1; cv.switch_cost += 6; cv.c_acq += 6
				}
			}
		}

		// ── Dynamic Isomerism causal evidence router (ZERO hidden env labels!) ──
		if spec.topo == .Dynamic_Isomer && spec.ctrl == .None && (t - last_switch_tick) >= 16 && win_fill >= 12 {
			// Count unique erroneous addresses vs total errors in recent window
			seen_ea: u64 = 0
			for wi in 0 ..< win_fill {
				if win_err[wi] != 0 { seen_ea |= u64(1) << uint(win_addr[wi]) }
			}
			n_ea := pop64(seen_ea)
			desired := active_topo
			if win_errs <= 2 {
				desired = .Conditional // Quiet or sparse noise -> firewall!
			} else if n_ea >= 5 {
				desired = .Serial_Fwd  // Broad distributed shift -> transport first!
			} else if n_ea <= 2 && err_streak[addr] >= 2 {
				desired = .Serial_Rev  // Localized repeated injury -> local repair first!
			}
			if desired != active_topo {
				active_topo = desired
				last_switch_tick = t
				cv.infl.topo_switches += 1
				cv.switch_cost += 6; cv.c_acq += 6
			}
		}

		// Metabolism gate: if finite budget exhausted, abstain honestly!
		if use_metabol && energy <= 0 {
			cv.refusals += 1
			if pred_bit != true_bit && t >= g.change_tick { cv.unres_oblig += 1 }
			continue
		}

		// ── Order-Dependent Serial_Rev (clean thresh vs a001 immediate-flip quirk!) ──
		if active_topo == .Serial_Rev && has_thaw && err_bit && can_write {
			rev_fire := (spec.rev_mode == 1) || (err_streak[addr] >= eff_thaw_th)
			if rev_fire {
				before := bel; bel ~= bmask; err_streak[addr] = 0
				dm := before ~ bel
				cv.repairs += 1; cv.infl.thaw_flips += 1
				cv.true_mods += i64(pop64(dm & es.true_mask))
				cv.false_mods += i64(pop64(dm & ~es.true_mask))
				if use_metabol { energy -= 4 }
				last_rep_t = t
				err_mask = (bel ~ obs_tbl) & obs_mask
				if spec.rev_mode == 1 { continue } // Forensic a001 mode skips downstream completely!
			}
		}

		// ── Phase A · Diagnosis ──
		gw_alarm := false
		if has_gw {
			al, _, d_o, a_o := ad_gw_step(&gwa, 1 if err_bit else 0, 8)
			cv.donor_ops += d_o; cv.adapter_ops += a_o; cv.c_acq += d_o + a_o
			if d_o > 0 { cv.infl.gw_calls += 1 }
			if al { cv.infl.gw_alarms += 1; gw_alarm = true }
		}
		if has_crd {
			_, _, _, d_o := ad_credit_surp(bel, obs_tbl, obs_mask)
			cv.donor_ops += d_o; cv.c_acq += d_o; cv.infl.crd_calls += 1
			d_c: i32 = 4 if obs_bit != 0 else -4
			stiff: u8 = 2 if (has_pris && win_errs <= 2) else 0
			nw, nm := ad_credit_step(crd_w[addr], crd_m[addr], d_c, stiff, u32(t))
			crd_w[addr] = nw; crd_m[addr] = nm
		}

		trig := (err_bit && win_errs >= 2) || gw_alarm || (has_thaw && err_streak[addr] >= eff_thaw_th)
		if !trig || !can_write {
			if err_bit { cv.refusals += 1; if pred_bit != true_bit { cv.unres_oblig += 1 } }
			delay_cnt = 0
			continue
		}
		if spec.delay_gate > 0 && delay_cnt < i32(spec.delay_gate) {
			delay_cnt += 1
			cv.refusals += 1
			if pred_bit != true_bit { cv.unres_oblig += 1 }
			continue
		}
		delay_cnt = 0

		if use_metabol { energy -= 2 }

		pris_ok := true
		if has_pris && win_fill >= 4 {
			pm: [12]u64; pp: [12]u8; pc := 0
			for wi in 0 ..< min(win_fill, 12) {
				idx := win_pos - 1 - wi
				if idx < 0 { idx += win_cap }
				aa := int(win_addr[idx])
				pm[pc] = u64(1) << uint(aa)
				pp[pc] = u8((obs_tbl >> uint(aa)) & 1)
				pc += 1
			}
			contr, _, d_o, a_o := ad_prismatic(pm[:pc], pp[:pc], 64)
			cv.donor_ops += d_o; cv.adapter_ops += a_o; cv.c_acq += d_o + a_o
			cv.infl.pris_calls += 1
			if contr == 0 && win_errs <= 2 && err_streak[addr] < eff_thaw_th {
				pris_ok = false; cv.infl.pris_vetoes += 1; cv.refusals += 1
				if pred_bit != true_bit { cv.unres_oblig += 1 }
			}
		}

		echo_low := false
		if has_echo && echo_len >= 8 {
			_, low, d_o, a_o := ad_echomantia(echo_ring[:echo_len])
			cv.donor_ops += d_o; cv.adapter_ops += a_o; cv.c_acq += d_o + a_o
			cv.infl.echo_calls += 1
			if low { echo_low = true; cv.infl.echo_triggers += 1 }
		}

		noe_in_span := true
		if has_noe {
			rb := [8]u64{row_mask_of(0), row_mask_of(1), row_mask_of(2), row_mask_of(3), row_mask_of(4), row_mask_of(5), row_mask_of(6), row_mask_of(7)}
			in_s, _, _, d_o, a_o := ad_noesis(rb[:], err_mask, 64)
			cv.donor_ops += d_o; cv.adapter_ops += a_o; cv.c_acq += d_o + a_o
			cv.infl.noe_calls += 1
			noe_in_span = in_s
			if !in_s { cv.infl.noe_triggers += 1 }
		}

		// Aether-Mnemosyne historical shelter recall (P06 / ABA / ABCA / repeated gauge!)
		if has_ae && pop64(err_mask) >= 4 {
			ok_r, rtbl, rperm, hp, d_o := ad_aether_recall(&cb, obs_tbl, obs_mask)
			cv.donor_ops += d_o; cv.c_acq += d_o
			if ok_r && rtbl != bel {
				before := bel; bel = rtbl
				if hp { active_perm = rperm }
				dm := before ~ bel
				cv.ctx_recalls += 1; cv.infl.ae_recalls += 1; cv.repairs += 1
				cv.true_mods += i64(pop64(dm & es.true_mask))
				cv.false_mods += i64(pop64(dm & ~es.true_mask))
				cv.restore_cost += 4
				if use_metabol { energy -= 4 }
				last_rep_t = t
				obs_mask = 0; obs_tbl = 0; win_fill = 0
				continue
			}
		}

		// ── Phase B · Correspondence Transport (FERRYMAN + SYZYGY) ──
		tr_done := false
		if (has_fm || has_syz) && pop64(err_mask) >= 4 && !perm_locked && active_topo != .Serial_Rev {
			obs_rows: [8]u8; obs_seen: [8]u8; seen_r := 0
			for r in 0 ..< 8 {
				obs_rows[r] = u8((obs_tbl >> uint(r * 8)) & 0xFF)
				obs_seen[r] = u8((obs_mask >> uint(r * 8)) & 0xFF)
				if obs_seen[r] != 0 { seen_r += 1 }
			}
			if seen_r >= 6 {
				cand_p: [8]u8; uniq := true; mc: i32 = 999
				if has_fm {
					u, m_c, d_o, a_o := ad_ferryman(base_rows, obs_rows, obs_seen, &cand_p)
					cv.donor_ops += d_o; cv.adapter_ops += a_o; cv.c_acq += d_o + a_o
					cv.infl.fm_calls += 1
					if !u { cv.infl.fm_ambig += 1 }
					uniq = u; mc = m_c
				} else {
					for r in 0 ..< 8 { cand_p[r] = u8((r + 1) & 7) }
					mc = i32(pop64((perm_row_tbl(es.base_tbl, cand_p) ~ obs_tbl) & obs_mask))
				}
				syz_ok := true
				if has_syz {
					inv: [8]u8
					ad, _, d_o, a_o := ad_syzygy(cand_p, &inv)
					cv.donor_ops += d_o; cv.adapter_ops += a_o; cv.c_acq += d_o + a_o
					cv.verify_cost += d_o; cv.infl.syz_calls += 1
					syz_ok = ad
					if !ad { cv.infl.syz_rejects += 1 }
				}
				if syz_ok && mc <= 2 && i64(mc) + 2 < i64(pop64(err_mask)) {
					if active_topo == .Conditional && has_fm && !uniq && pop64(obs_mask) < 40 {
						cv.refusals += 1
						if pred_bit != true_bit { cv.unres_oblig += 1 }
					} else {
						if has_pal && !pal_active {
							pal_backup = bel
							pal.cell_init(&pal_cell, pal.Planes{bel, ~bel, 0, 0}, pal.VAULT_4X4, .FEISTEL2X2)
							_ = pal.cell_evolve(&pal_cell, 4)
							pal_errs = 0; pal_left = 12; pal_active = true
							cv.infl.pal_snaps += 1; cv.donor_ops += 8; cv.c_exec += 8
						}
						if has_ae {
							d_o, gr := ad_aether_save(&cb, bel, u32(t), active_perm, spec.perm_mode == 2)
							cv.donor_ops += d_o; cv.c_exec += d_o; cv.repr_growth += gr; cv.infl.ae_saves += 1
						}
						before := bel; bel = perm_row_tbl(es.base_tbl, cand_p)
						active_perm = cand_p
						dm := before ~ bel
						cv.transports += 1; cv.infl.fm_accepts += 1; cv.repairs += 1
						cv.true_mods += i64(pop64(dm & es.true_mask))
						cv.false_mods += i64(pop64(dm & ~es.true_mask))
						if use_metabol { energy -= 8 }
						last_rep_t = t; perm_locked = true; post_tr_errs = 0; post_tr_ok = 0; tr_done = true
						if has_ae {
							d_o, gr := ad_aether_save(&cb, bel, u32(t), active_perm, spec.perm_mode == 2)
							cv.donor_ops += d_o; cv.c_exec += d_o; cv.repr_growth += gr; cv.infl.ae_saves += 1
						}
					}
				}
			}
		}
		if tr_done { continue }
		if !pris_ok { continue }

		// ── Phase C · Structured Repair (YGGDRASIL) vs Local Thaw / Credit ──
		repaired := false
		if has_ygg && pop64(err_mask) >= 2 {
			a0 := u64(0); a1 := u64(0); fc := 0
			for a in 0 ..< 64 {
				if ((err_mask >> uint(a)) & 1) != 0 {
					if fc == 0 { a0 = u64(a) } else { a1 = u64(a) }
					fc += 1; if fc >= 2 { break }
				}
			}
			dp, _, _, d_o, a_o := ad_yggdrasil(a0, a1)
			cv.donor_ops += d_o; cv.adapter_ops += a_o; cv.c_acq += d_o + a_o
			cv.infl.ygg_calls += 1
			if dp >= 1 || echo_low || !noe_in_span || active_topo == .Conditional || active_topo == .Homeostatic_Net {
				cand, gain, _, ops_f := best_fiber_prop(bel, obs_tbl, obs_mask, err_mask)
				cv.adapter_ops += ops_f; cv.c_acq += ops_f
				min_gain := 2 if !has_pris else 3
				if gain >= min_gain {
					if has_pal && !pal_active {
						pal_backup = bel
						pal.cell_init(&pal_cell, pal.Planes{bel, ~bel, 0, 0}, pal.VAULT_4X4, .FEISTEL2X2)
						_ = pal.cell_evolve(&pal_cell, 4)
						pal_errs = 0; pal_left = 12; pal_active = true
						cv.infl.pal_snaps += 1; cv.donor_ops += 8; cv.c_exec += 8
					}
					if has_ae {
						d_o2, gr2 := ad_aether_save(&cb, bel, u32(t), active_perm, spec.perm_mode == 2)
						cv.donor_ops += d_o2; cv.c_exec += d_o2; cv.repr_growth += gr2; cv.infl.ae_saves += 1
					}
					before := bel; bel = cand; dm := before ~ bel
					cv.repairs += 1; cv.infl.ygg_wins += 1
					cv.true_mods += i64(pop64(dm & es.true_mask))
					cv.false_mods += i64(pop64(dm & ~es.true_mask))
					if use_metabol { energy -= 6 }
					last_rep_t = t; repaired = true
					if has_ae {
						d_o2, gr2 := ad_aether_save(&cb, bel, u32(t), active_perm, spec.perm_mode == 2)
						cv.donor_ops += d_o2; cv.c_exec += d_o2; cv.repr_growth += gr2; cv.infl.ae_saves += 1
					}
				}
			}
		}

		if !repaired && (has_thaw || has_crd) && err_bit {
			local_ok := false
			if has_thaw && err_streak[addr] >= eff_thaw_th { local_ok = true }
			if has_crd && (crd_w[addr] > 0) != (obs_bit != 0) { local_ok = true; cv.infl.crd_flips += 1 }
			if (active_topo == .Conditional || active_topo == .Homeostatic_Net) && has_pris && err_streak[addr] < eff_thaw_th && win_errs <= 3 {
				local_ok = false; cv.infl.pris_vetoes += 1; cv.refusals += 1
				if pred_bit != true_bit { cv.unres_oblig += 1 }
			}
			if local_ok {
				before := bel; bel ~= bmask; err_streak[addr] = 0
				dm := before ~ bel
				cv.repairs += 1; cv.infl.thaw_flips += 1
				cv.true_mods += i64(pop64(dm & es.true_mask))
				cv.false_mods += i64(pop64(dm & ~es.true_mask))
				if use_metabol { energy -= 4 }
				last_rep_t = t; repaired = true
			}
		}

		if !repaired && (has_noe || has_echo || has_pris) && pop64(err_mask) >= 3 && !has_ygg && !has_thaw && !has_crd {
			cand, gain, _, ops_f := best_fiber_prop(bel, obs_tbl, obs_mask, err_mask)
			cv.adapter_ops += ops_f; cv.c_acq += ops_f
			if gain >= 3 {
				before := bel; bel = cand; dm := before ~ bel
				cv.repairs += 1
				cv.true_mods += i64(pop64(dm & es.true_mask))
				cv.false_mods += i64(pop64(dm & ~es.true_mask))
				if use_metabol { energy -= 6 }
				last_rep_t = t; repaired = true
			}
		}
		if !repaired && pred_bit != true_bit && t >= g.change_tick {
			cv.unres_oblig += 1
		}
	}
	cv.final_bel = bel
	return cv
}
