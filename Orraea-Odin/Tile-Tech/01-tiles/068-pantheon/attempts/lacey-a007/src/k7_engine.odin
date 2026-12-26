package lacey_a007

// ============================================================================
// REALITY Σ · PANTHEON-LACEY-a007 · KINETICA Lifetime & Reversibility Engine
//   - Complete repaired collat_forget across ALL 6 somatic modes (fixes CE-M6-06!)
//   - K05 MV4_MultiVersion & Mixed_Imm_Queue + Adaptive_Timing!
//   - Explicit opp_loss_ticks, stale_commits, abstentions!
//   - Exact checkpoint/restart & 1M..1B tick support (ov=0!)
// Zero floats, zero do, ZERO-DIV `/` `%`, zero bright-eye deps.
// ============================================================================

import frg "../../../../forage/src"
import axt "../../../../axon_tile/src"

best_fiber :: proc "contextless" (cur_tbl, ot, om, em: u64) -> (cand: u64, gain: int, ops: i64) {
	ce := pop64(em); be := ce; cand = cur_tbl
	for r in 0 ..< 8 { m := row_mask_of(r); e := pop64(((cur_tbl ~ m) ~ ot) & om); ops += 2; if e < be { be = e; cand = cur_tbl ~ m } }
	for c in 0 ..< 8 { m := col_mask_of(c); e := pop64(((cur_tbl ~ m) ~ ot) & om); ops += 2; if e < be { be = e; cand = cur_tbl ~ m } }
	otbl := [3]u64{0x55AA_55AA_55AA_55AA, 0x33CC_33CC_33CC_33CC, ~u64(0)}
	for oi in 0 ..< 3 { e := pop64(((cur_tbl ~ otbl[oi]) ~ ot) & om); ops += 2; if e < be { be = e; cand = cur_tbl ~ otbl[oi] } }
	return cand, ce - be, ops
}

Q_Slot :: struct {
	active:     bool,
	delta_mask: u64,
	born_mask:  u64, // Evaluator-only snapshot to detect stale commits!
	kind:       u8,
	ttl:        i32,
	agree:      i32,
	disagree:   i32,
	need_agree: i32,
	allow_dis:  i32,
}

MV_Snap :: struct {
	valid: bool,
	bel:   u64,
	tick:  i64,
}

Engine_State_K7 :: struct {
	es:           Env_Stream,
	mv:           Metrics_K7,
	bel:          u64,
	ot:           u64,
	om:           u64,
	streak:       [64]i32,
	refract:      [64]i64,
	win_a:        [32]u8,
	win_e:        [32]u8,
	wp:           int,
	wf:           int,
	prob_active:  bool,
	prob_bak:     u64,
	prob_left:    i32,
	prob_e:       i32,
	prob_ok:      i32,
	prob_rev:     i32,
	prob_cool:    i32,
	q:            [4]Q_Slot,
	q_cap:        int,
	mvs:          [4]MV_Snap,
	mv_head:      int,
	hgov:         Homeo_Gov,
	cb:           Ctx_Bank,
	fc:           frg.Frg_Cusum_64,
	aw:           axt.Axon_Window_16,
	rng:          Rng,
	err_ema:      i32,
	bc_s:         i32,
	eff_th:       i32,
	perm_locked:  bool,
	post_tr_e:    int,
	post_tr_ok:   int,
	last_rep:     i64,
	t_next:       i64,
	chg_seen:     bool,
	seq_ctr:      u32,
	// K01 observation delay ring
	d_addr:       [16]int,
	d_bit:        [16]u8,
}

engine_init_k7 :: proc(st: ^Engine_State_K7, sp: ^Spec_K7, g: Env_Genome, seed: u64) {
	st^ = {}
	env_init(&st.es, g, seed)
	pb, tb := total_state_sizes_k7(sp)
	st.mv.persist_state_b = pb; st.mv.temp_state_b = tb; st.mv.total_state_b = pb + tb
	st.mv.behav_hash = 0xcbf29ce484222325
	st.bel = st.es.base_tbl
	st.rng = rng_seed(u64(sp.id) * 0x9E37 + seed + u64(g.id) * 131)
	init_th := sp.thaw_thresh if sp.thaw_thresh > 0 else 3
	hm_init(&st.hgov, init_th)
	st.eff_th = init_th
	st.last_rep = -1000
	qc := int(sp.queue_cap); if qc < 1 { qc = 1 }; if qc > 4 { qc = 4 }
	if sp.rev_m == .Membrana_1Slot { qc = 1 }
	st.q_cap = qc
	frg.frg_cusum_init(&st.fc, 0, 4, 0)
	if (sp.mask & EL_AETHER) != 0 {
		d_o, gr := ad_aether_save(&st.cb, st.es.base_tbl, 0, [8]u8{0,1,2,3,4,5,6,7})
		st.mv.donor_calls += 1; st.mv.donor_ops += d_o; st.mv.repr_growth_b += gr
	}
}

engine_run_range_k7 :: proc(st: ^Engine_State_K7, sp: ^Spec_K7, t_end: i64) {
	g := &st.es.genome
	wcap := int(sp.win_len); if wcap < 8 { wcap = 8 }; if wcap > 32 { wcap = 32 }
	min_gap := i64(g.min_gap)
	half_post := g.change_tick + ((g.n_ticks - g.change_tick) >> 1)
	track_ret := (g.n_ticks <= 4096)
	has_pris := (sp.mask & EL_PRISMATIC) != 0
	has_noe  := (sp.mask & EL_NOESIS) != 0
	has_fm   := (sp.mask & EL_FERRYMAN) != 0
	has_syz  := (sp.mask & EL_SYZYGY) != 0
	has_pal  := (sp.mask & EL_PALINDROMIA) != 0
	has_ygg  := (sp.mask & EL_YGGDRASIL) != 0
	has_ae   := (sp.mask & EL_AETHER) != 0
	has_thaw := (sp.mask & EL_LOCAL_THAW) != 0
	has_hm   := (sp.mask & EL_HOMEOSTASIS) != 0
	has_frg  := sp.use_forage || (sp.mask & EL_FORAGE) != 0
	has_az   := sp.use_azoth || (sp.mask & EL_AZOTH_DERIV) != 0
	has_axon := (sp.mask & EL_AXON_TILE) != 0
	obs_del  := int(g.obs_delay); if obs_del > 12 { obs_del = 12 }
	prob_h   := sp.prob_horizon if sp.prob_horizon > 0 else 8
	prob_rl  := sp.prob_rev_lim if sp.prob_rev_lim > 0 else 3
	br: [8]u8; for r in 0 ..< 8 { br[r] = u8((st.es.base_tbl >> uint(r*8)) & 0xFF) }
	ov := &st.mv.overflow_flags

	for t := st.t_next; t < t_end; t += 1 {
		truth, inst_x, raw_addr, noise := env_tick(&st.es, t)
		raw_ob := u8(((truth ~ inst_x) >> uint(raw_addr)) & 1) ~ (noise & 1)
		addr := raw_addr; ob := raw_ob
		if obs_del > 0 {
			si := int(t) & 15
			st.d_addr[si] = raw_addr; st.d_bit[si] = raw_ob
			if t < i64(obs_del) { continue }
			oi := int(t - i64(obs_del)) & 15
			addr = st.d_addr[oi]; ob = st.d_bit[oi]
		}
		bm := u64(1) << uint(addr)
		tb := u8((truth >> uint(raw_addr)) & 1)
		pb_raw := u8((st.bel >> uint(raw_addr)) & 1)
		pb := u8((st.bel >> uint(addr)) & 1)

		if has_axon { _ = axt.axt_win_put(&st.aw, st.seq_ctr); st.seq_ctr += 1; st.mv.donor_ops += 4 }

		if pb_raw != tb { sat_add(&st.mv.err_cum_all, 1, ov) }
		if g.novel_tick > 0 && t >= g.novel_tick && t < g.novel_tick + 2000 && pb_raw != tb {
			sat_add(&st.mv.err_novel_late, 1, ov)
		}
		if t >= g.change_tick {
			if pb_raw != tb { st.chg_seen = true }
			if st.chg_seen && pb_raw != tb {
				sat_add(&st.mv.err_post, 1, ov)
				if t < half_post { sat_add(&st.mv.err_early, 1, ov) } else { sat_add(&st.mv.err_late, 1, ov) }
			}
		}
		if track_ret {
			unch := ~st.es.true_mask
			if unch != 0 {
				uc := i64(pop64(unch))
				st.mv.ret_tot += uc; st.mv.ret_ok += uc - i64(pop64((st.bel ~ truth) & unch))
			}
			if t < 64 || (t & 63) == 0 { st.mv.behav_hash = fnv_mix(st.mv.behav_hash, (u64(pb_raw) << 8) | u64(t & 0xFF)) }
		}

		st.om |= bm; if ob != 0 { st.ot |= bm } else { st.ot &= ~bm }
		eb := (pb != ob)
		st.err_ema = ema_bp(st.err_ema, eb)
		if eb { st.streak[addr] += 1 } else { st.streak[addr] = max(st.streak[addr] - 1, 0) }
		st.win_a[st.wp] = u8(addr); st.win_e[st.wp] = 1 if eb else 0
		st.wp += 1; if st.wp >= wcap { st.wp = 0 }; if st.wf < wcap { st.wf += 1 }

		frg_alarm: u8 = 0
		if has_frg {
			al := frg.frg_cusum_step_dual(&st.fc, 8 if eb else 0)
			st.mv.donor_ops += 12
			if al != 0 { frg_alarm = al; st.mv.forage_alarms += 1; st.mv.donor_calls += 1 }
		}

		// Queue observation for queued modes (tracks opp_loss_ticks & stale_commits!)
		any_q_active := false
		for qi := 0; qi < st.q_cap; qi += 1 {
			sl := &st.q[qi]
			if !sl.active { continue }
			any_q_active = true
			sl.ttl -= 1
			if (sl.delta_mask & bm) != 0 {
				cb := u8(((st.bel ~ sl.delta_mask) >> uint(addr)) & 1)
				if cb == ob { sl.agree += 1 } else { sl.disagree += 1 }
			}
			kill_l: i32 = 1 if sp.rev_m == .Membrana_1Slot else sl.allow_dis
			if sp.rev_m == .Deferred_Commit {
				if sl.disagree >= 1 { sl.active = false; st.mv.discarded_props += 1 }
				else if sl.ttl <= 0 {
					if sl.born_mask != st.es.true_mask { st.mv.stale_commits += 1 }
					bef := st.bel; st.bel ~= sl.delta_mask; dm := bef ~ st.bel
					st.mv.auth_mods += 1; st.mv.true_auth_mods += i64(pop64(dm & st.es.true_mask)); st.mv.false_auth_mods += i64(pop64(dm & ~st.es.true_mask))
					sl.active = false; st.last_rep = t
				}
				continue
			}
			if sl.disagree >= kill_l && sl.disagree >= sl.agree {
				sl.active = false; st.mv.discarded_props += 1; continue
			}
			if sl.agree >= sl.need_agree && sl.agree > sl.disagree {
				if sl.born_mask != st.es.true_mask { st.mv.stale_commits += 1 }
				bef := st.bel; st.bel ~= sl.delta_mask; dm := bef ~ st.bel
				st.mv.auth_mods += 1; st.mv.true_auth_mods += i64(pop64(dm & st.es.true_mask)); st.mv.false_auth_mods += i64(pop64(dm & ~st.es.true_mask))
				if sl.kind == 2 { st.mv.transports += 1; st.perm_locked = true; st.post_tr_e = 0; st.post_tr_ok = 0; st.om = 0; st.ot = 0; st.wf = 0 }
				else if sl.kind == 3 { st.mv.recalls += 1; st.om = 0; st.ot = 0; st.wf = 0 }
				else if sl.kind == 0 { st.streak[addr] = 0; if sp.use_a003_inh { st.refract[addr] = t + 8 } }
				sl.active = false; st.last_rep = t
				break
			}
			if sl.ttl <= 0 { sl.active = false; st.mv.discarded_props += 1 }
		}
		if any_q_active && pb_raw != tb { st.mv.opp_loss_ticks += 1 }

		// Controls
		if sp.ctrl == .Frozen { if pb_raw != tb && t >= g.change_tick { st.mv.unres += 1 }; continue }
		if sp.ctrl == .Local_T1 || sp.ctrl == .Local_T2 || sp.ctrl == .Local_T3 {
			lth: i32 = 1 if sp.ctrl == .Local_T1 else (2 if sp.ctrl == .Local_T2 else 3)
			if st.streak[addr] >= lth && (t - st.last_rep) >= min_gap {
				bef := st.bel; st.bel ~= bm; st.streak[addr] = 0; dm := bef ~ st.bel
				st.mv.proposed_mods += 1; st.mv.auth_mods += 1; st.mv.true_auth_mods += i64(pop64(dm & st.es.true_mask)); st.mv.false_auth_mods += i64(pop64(dm & ~st.es.true_mask)); st.last_rep = t
			} else if pb_raw != tb && t >= g.change_tick { st.mv.unres += 1 }
			continue
		}
		if sp.ctrl == .Bernoulli_Cusum_Conv {
			st.bc_s += 693 if eb else -86; if st.bc_s < 0 { st.bc_s = 0 }
			if st.bc_s >= 1280 && (t - st.last_rep) >= min_gap {
				st.bc_s = 0; em := (st.bel ~ st.ot) & st.om
				cand, gain, ops := best_fiber(st.bel, st.ot, st.om, em); st.mv.adapter_ops += ops
				if gain >= 1 {
					bef := st.bel; st.bel = cand; dm := bef ~ st.bel
					st.mv.proposed_mods += 1; st.mv.auth_mods += 1; st.mv.true_auth_mods += i64(pop64(dm & st.es.true_mask)); st.mv.false_auth_mods += i64(pop64(dm & ~st.es.true_mask)); st.last_rep = t
				}
			} else if pb_raw != tb && t >= g.change_tick { st.mv.unres += 1 }
			continue
		}

		// Probation rollback (for Write_Rollback / MV4 / Mixed / Adaptive!)
		if st.prob_cool > 0 { st.prob_cool -= 1; if st.prob_cool == 0 && st.prob_rev > 0 { st.prob_rev -= 1 } }
		if st.prob_active {
			st.prob_left -= 1; if eb { st.prob_e += 1 } else { st.prob_ok += 1 }
			if st.prob_e >= prob_rl && st.prob_e >= st.prob_ok {
				st.bel = st.prob_bak; st.prob_active = false; st.prob_rev = min(st.prob_rev + 1, 4); st.prob_cool = 32
				st.mv.reverted_mods += 1; st.mv.adapter_ops += 16
				if has_pal { _, pd := ad_pal_rt(st.bel); st.mv.donor_calls += 1; st.mv.donor_ops += pd }
				st.om = bm; st.ot = u64(ob) << uint(addr)
			} else if st.prob_left <= 0 { st.prob_active = false }
		}

		if st.perm_locked {
			if eb { st.post_tr_e += 1; st.post_tr_ok = 0 } else { st.post_tr_ok += 1; if st.post_tr_ok >= 8 { st.post_tr_e = 0 } }
			if sp.corr_mode >= 1 && st.post_tr_e >= 5 { st.perm_locked = false; st.post_tr_e = 0; st.mv.perm_unlocks += 1; st.om = bm; st.ot = u64(ob) << uint(addr) }
		}

		if sp.ctrl == .Random_Regulator {
			if (t & 15) == 0 { st.eff_th = i32(1 + rng_bound(&st.rng, 5)); st.mv.reg_ops += 2 }
		} else if has_hm && sp.ctrl != .Ungated_Network {
			nt, d_o := hm_step(&st.hgov, eb, st.prob_rev > 0, sp.homeo_target if sp.homeo_target > 0 else 1200)
			st.eff_th = nt; st.mv.donor_ops += d_o
		}

		if !eb { continue }

		we := 0; ea: u64 = 0
		for i in 0 ..< st.wf { if st.win_e[i] != 0 { we += 1; ea |= u64(1) << uint(st.win_a[i]) } }
		n_ea := i32(pop64(ea))

		if sp.ctrl == .Full_Relearn {
			if we >= 6 && (t - st.last_rep) >= min_gap {
				bef := st.bel; st.bel = (st.bel & ~st.om) | st.ot; st.ot = st.bel; st.om = 0; st.wf = 0; dm := bef ~ st.bel
				st.mv.proposed_mods += 1; st.mv.auth_mods += 1; st.mv.true_auth_mods += i64(pop64(dm & st.es.true_mask)); st.mv.false_auth_mods += i64(pop64(dm & ~st.es.true_mask)); st.last_rep = t
			}
			continue
		}

		if (t - st.last_rep) < min_gap { if pb_raw != tb { st.mv.unres += 1 }; continue }
		if sp.use_a003_inh && t < st.refract[addr] { if pb_raw != tb { st.mv.unres += 1 }; continue }

		em := (st.bel ~ st.ot) & st.om
		ez_th := st.eff_th
		if sp.ctrl == .Ungated_Network { ez_th = 1 }
		if frg_alarm == 3 && ez_th > 1 { ez_th -= 1 }
		if we < 2 && st.streak[addr] < ez_th { if pb_raw != tb { st.mv.unres += 1 }; continue }

		// K06 Selective Abstention under severe ambiguity!
		if sp.selective_abs && st.prob_rev >= 2 && we <= 3 {
			st.mv.abstentions += 1
			continue
		}

		veto := false
		if sp.use_a003_inh {
			if we >= 4 && n_ea >= 2 && st.prob_rev == 0 { ez_th = max(ez_th - 1, 1) }
			if (n_ea >= 3 && st.streak[addr] < ez_th && we <= 4) || (st.streak[addr] <= 1 && we <= 3) { veto = true }
		}

		commit_or_queue :: proc(st: ^Engine_State_K7, sp: ^Spec_K7, delta: u64, kind: u8, t: i64, prob_h: i32) -> bool {
			if delta == 0 { return false }
			st.mv.proposed_mods += 1
			cmask := soma_collateral_mask(delta, sp.soma_m, t)
			st.mv.collat_forget += i64(pop64(cmask & ~st.es.true_mask))

			should_queue := false
			switch sp.rev_m {
			case .Membrana_1Slot, .Sparse_Rev_Q4, .Deferred_Commit: should_queue = true
			case .Adaptive_Timing: should_queue = (st.err_ema < 2000 && st.prob_rev >= 1)
			case .Mixed_Imm_Queue: should_queue = (kind >= 2) // Local/fiber immediate; global transport queued!
			case .Direct_Auth, .Write_Rollback, .MV4_MultiVersion: should_queue = false
			}
			if should_queue {
				for i in 0 ..< st.q_cap {
					if st.q[i].active && st.q[i].delta_mask == delta { return false }
				}
				si := -1
				for i in 0 ..< st.q_cap { if !st.q[i].active { si = i; break } }
				if si < 0 { st.mv.contention_drops += 1; st.mv.discarded_props += 1; return false }
				st.q[si] = Q_Slot{active = true, delta_mask = delta, born_mask = st.es.true_mask, kind = kind, ttl = sp.ttl if sp.ttl > 0 else 16, need_agree = sp.need_agree if sp.need_agree > 0 else 2, allow_dis = sp.allow_dis if sp.allow_dis > 0 else 2}
				st.mv.speculative_mods += 1; st.mv.rev_info_bytes += 8
				return true
			}
			if sp.rev_m == .Write_Rollback || sp.rev_m == .Adaptive_Timing || sp.rev_m == .Mixed_Imm_Queue {
				st.prob_active = true; st.prob_bak = st.bel; st.prob_left = prob_h; st.prob_e = 0; st.prob_ok = 0
				st.mv.speculative_mods += 1; st.mv.rev_info_bytes += 8
			} else if sp.rev_m == .MV4_MultiVersion {
				st.mvs[st.mv_head] = MV_Snap{valid = true, bel = st.bel, tick = t}
				st.mv_head = (st.mv_head + 1) & 3
				st.prob_active = true; st.prob_bak = st.bel; st.prob_left = prob_h; st.prob_e = 0; st.prob_ok = 0
				st.mv.speculative_mods += 1; st.mv.rev_info_bytes += 16
			}
			bef := st.bel; st.bel ~= delta; dm := bef ~ st.bel
			st.mv.auth_mods += 1; st.mv.true_auth_mods += i64(pop64(dm & st.es.true_mask)); st.mv.false_auth_mods += i64(pop64(dm & ~st.es.true_mask))
			if kind == 2 { st.mv.transports += 1; st.perm_locked = true; st.post_tr_e = 0; st.post_tr_ok = 0 }
			st.last_rep = t
			return true
		}

		if has_az && pop64(em) >= 2 { _ = anf_u64(st.bel ~ ((st.bel & ~st.om) | st.ot)); st.mv.adapter_ops += 12 }

		pris_ok := true
		if has_pris && st.wf >= 4 && sp.ctrl != .Ungated_Network {
			pm: [12]u64; pp: [12]u8; pc := 0
			for wi in 0 ..< min(st.wf, 12) { idx := st.wp - 1 - wi; if idx < 0 { idx += wcap }; aa := int(st.win_a[idx]); pm[pc] = u64(1) << uint(aa); pp[pc] = u8((st.ot >> uint(aa)) & 1); pc += 1 }
			contr, _, d_o, a_o := ad_prismatic(pm[:pc], pp[:pc], 64); st.mv.donor_calls += 1; st.mv.donor_ops += d_o; st.mv.adapter_ops += a_o
			if contr == 0 && we <= 2 && st.streak[addr] < ez_th { pris_ok = false }
		}
		if has_noe {
			rb := [8]u64{row_mask_of(0),row_mask_of(1),row_mask_of(2),row_mask_of(3),row_mask_of(4),row_mask_of(5),row_mask_of(6),row_mask_of(7)}
			_, d_o, a_o := ad_noesis(rb[:], em, 64); st.mv.donor_calls += 1; st.mv.donor_ops += d_o; st.mv.adapter_ops += a_o
		}
		if has_ae && pop64(em) >= 4 {
			ok_r, rt, d_o := ad_aether_recall(&st.cb, st.ot, st.om); st.mv.donor_calls += 1; st.mv.donor_ops += d_o
			if ok_r && rt != st.bel {
				if commit_or_queue(st, sp, st.bel ~ rt, 3, t, prob_h) {
					if sp.rev_m == .Direct_Auth || sp.rev_m == .Write_Rollback || sp.rev_m == .MV4_MultiVersion { st.mv.recalls += 1; st.om = 0; st.ot = 0; st.wf = 0 }
					continue
				}
			}
		}
		if has_fm && pop64(em) >= 4 && !st.perm_locked {
			sr := 0; orow: [8]u8; oseen: [8]u8
			for r in 0 ..< 8 { orow[r] = u8((st.ot >> uint(r*8)) & 0xFF); oseen[r] = u8((st.om >> uint(r*8)) & 0xFF); if oseen[r] != 0 { sr += 1 } }
			if sr >= 6 {
				cp: [8]u8; mc: i32 = 999; uq := true; bmask: u64 = 0
				if sp.dual_op {
					b_m, bp, bc_o, u_o, d_o, a_o := ad_ferryman_dual(st.es.base_tbl, st.ot, st.om)
					bmask = b_m; cp = bp; mc = bc_o; uq = u_o; st.mv.donor_calls += 8; st.mv.donor_ops += d_o; st.mv.adapter_ops += a_o
				} else {
					u, m_c, d_o, a_o := ad_ferryman(br, orow, oseen, &cp)
					mc = m_c; uq = u; st.mv.donor_calls += 1; st.mv.donor_ops += d_o; st.mv.adapter_ops += a_o
				}
				syz_ok := true
				if has_syz { inv: [8]u8; sok, d_o, a_o := ad_syzygy(cp, &inv); syz_ok = sok; st.mv.donor_calls += 1; st.mv.donor_ops += d_o; st.mv.adapter_ops += a_o }
				if syz_ok && mc <= 2 && i64(mc) + 2 < i64(pop64(em)) && (uq || pop64(st.om) >= 40) {
					if has_ae { d_o, gr := ad_aether_save(&st.cb, st.bel, u32(t), cp); st.mv.donor_ops += d_o; st.mv.repr_growth_b += gr }
					ntbl := perm_row_tbl(st.es.base_tbl, cp) ~ bmask
					if commit_or_queue(st, sp, st.bel ~ ntbl, 2, t, prob_h) {
						if has_ae { d_o, gr := ad_aether_save(&st.cb, ntbl, u32(t), cp); st.mv.donor_ops += d_o; st.mv.repr_growth_b += gr }
						continue
					}
				}
			}
		}
		if !pris_ok { if pb_raw != tb { st.mv.unres += 1 }; continue }

		done := false
		if has_ygg && pop64(em) >= 2 {
			a0 := u64(0); a1 := u64(0); fc := 0
			for a in 0 ..< 64 { if ((em >> uint(a)) & 1) != 0 { if fc == 0 { a0 = u64(a) } else { a1 = u64(a) }; fc += 1; if fc >= 2 { break } } }
			_, d_o, a_o := ad_ygg(a0, a1); st.mv.donor_calls += 1; st.mv.donor_ops += d_o; st.mv.adapter_ops += a_o
			cand, gain, ops := best_fiber(st.bel, st.ot, st.om, em); st.mv.adapter_ops += ops
			if gain >= (2 if (!has_pris || sp.ctrl == .Ungated_Network) else 3) {
				if has_ae { d_o2, gr2 := ad_aether_save(&st.cb, st.bel, u32(t), [8]u8{0,1,2,3,4,5,6,7}); st.mv.donor_ops += d_o2; st.mv.repr_growth_b += gr2 }
				if commit_or_queue(st, sp, st.bel ~ cand, 1, t, prob_h) {
					if has_ae { d_o2, gr2 := ad_aether_save(&st.cb, cand, u32(t), [8]u8{0,1,2,3,4,5,6,7}); st.mv.donor_ops += d_o2; st.mv.repr_growth_b += gr2 }
					done = true
				}
			}
		}
		if !done && has_thaw && !veto && st.streak[addr] >= ez_th {
			if commit_or_queue(st, sp, bm, 0, t, prob_h) {
				st.streak[addr] = 0; done = true
				if sp.use_a003_inh { st.refract[addr] = t + 8 }
			}
		}
		if !done && pb_raw != tb { st.mv.unres += 1 }
	}
	st.t_next = t_end
	st.mv.shifts_seen = st.es.shifts_cnt
	st.mv.total_state_b = st.mv.persist_state_b + st.mv.temp_state_b + st.mv.repr_growth_b
}

eval_k7 :: proc(sp: ^Spec_K7, g: Env_Genome, seed: u64) -> Metrics_K7 {
	st: Engine_State_K7
	engine_init_k7(&st, sp, g, seed)
	engine_run_range_k7(&st, sp, g.n_ticks)
	return st.mv
}
