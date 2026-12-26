package lacey_a003

// ============================================================================
// PANTHEON-LACEY-a003 · Complete Biochemical Evaluation Engine
// Strict zero-float, zero-do, ZERO-DIV, O(1) memory (scales cleanly to 1B ticks!),
// zero hidden labels, explicit reaction order, 13 controls, E41..E46 support!
// ============================================================================

best_fiber :: proc "contextless" (cur_tbl, ot, om, em: u64) -> (cand: u64, gain: int, ops: i64) {
	ce := pop64(em); be := ce; cand = cur_tbl
	for r in 0 ..< 8 {
		m := row_mask_of(r); e := pop64(((cur_tbl ~ m) ~ ot) & om); ops += 2
		if e < be { be = e; cand = cur_tbl ~ m }
	}
	for c in 0 ..< 8 {
		m := col_mask_of(c); e := pop64(((cur_tbl ~ m) ~ ot) & om); ops += 2
		if e < be { be = e; cand = cur_tbl ~ m }
	}
	ops_t := [3]u64{0x55AA_55AA_55AA_55AA, 0x33CC_33CC_33CC_33CC, ~u64(0)}
	for oi in 0 ..< 3 {
		e := pop64(((cur_tbl ~ ops_t[oi]) ~ ot) & om); ops += 2
		if e < be { be = e; cand = cur_tbl ~ ops_t[oi] }
	}
	return cand, ce - be, ops
}

eval_v3 :: proc(sp: ^Spec_V3, g: Env_Genome, seed: u64) -> Metrics_V3 {
	mv: Metrics_V3
	es: Env_Stream
	env_init(&es, g, seed)
	mv.mut_state_b = mutable_state_bytes(sp.mask, sp.perm_mode, sp.inh_mode, sp.metab_mode)
	mv.temp_state_b = 512
	mv.behav_hash = 0xcbf29ce484222325

	bel := es.base_tbl
	obs_tbl: u64 = 0; obs_mask: u64 = 0
	err_streak: [64]i32
	refract_until: [64]i64
	win_a: [32]u8; win_e: [32]u8; wp := 0; wf := 0
	win_cap := int(sp.win_len); if win_cap < 8 { win_cap = 8 }; if win_cap > 32 { win_cap = 32 }

	prob: Probation_State
	hgov: Homeo_Gov_Z
	init_th := sp.thaw_thresh if sp.thaw_thresh > 0 else 3
	ad_homeo_init(&hgov, init_th)
	eff_th := init_th
	err_ema_bp: i32 = 0

	cb: Ctx_Bank
	if (sp.mask & EL_AETHER) != 0 {
		id_p := [8]u8{0,1,2,3,4,5,6,7}
		do_, gr := ad_aether_save(&cb, es.base_tbl, 0, id_p, 0)
		mv.donor_ops += do_; mv.repr_growth_b += gr
	}

	echo_ring: [16]u16; echo_len := 0
	crd_w: [64]i8; crd_m: [64]i8
	for a in 0 ..< 64 { crd_w[a] = 4 if ((bel >> uint(a)) & 1) != 0 else -4 }
	base_r: [8]u8
	for r in 0 ..< 8 { base_r[r] = u8((es.base_tbl >> uint(r*8)) & 0xFF) }

	bc := Conv_BCusum{thresh = 1280, llr_e = 693, llr_o = -86}
	rng := rng_seed(u64(sp.id) * 0x9E37 + seed + u64(g.id) * 131)

	active_topo := sp.topo
	if active_topo == .Dynamic_Isomer { active_topo = .Conditional }
	last_sw: i64 = -100
	perm_locked := false
	post_tr_e := 0; post_tr_ok := 0
	last_rep: i64 = -1000
	min_gap := i64(g.min_gap)
	energy := i64(sp.metabol_cap)
	cap_e := i64(sp.metabol_cap)
	use_metab := sp.metab_mode != .Unbounded && cap_e > 0

	has_pris := (sp.mask & EL_PRISMATIC)   != 0
	has_echo := (sp.mask & EL_ECHOMANTIA)  != 0
	has_noe  := (sp.mask & EL_NOESIS)      != 0
	has_fm   := (sp.mask & EL_FERRYMAN)    != 0
	has_syz  := (sp.mask & EL_SYZYGY)      != 0
	has_crd  := (sp.mask & EL_CREDIT)      != 0
	has_pal  := (sp.mask & EL_PALINDROMIA) != 0
	has_ygg  := (sp.mask & EL_YGGDRASIL)   != 0
	has_ae   := (sp.mask & EL_AETHER)      != 0
	has_thaw := (sp.mask & EL_LOCAL_THAW)  != 0
	has_hm   := (sp.mask & EL_HOMEOSTASIS) != 0

	half_post := g.change_tick + ((g.n_ticks - g.change_tick) >> 1)
	first_err: i64 = -1; consec_ok := 0; acq_done := false; chg_seen := false
	track_ret := (g.n_ticks <= 10000)

	// Fast inner loop optimization for 100M/1B ticks: skip unused full-diff popcount when frozen?
	// Keep EXACT semantics everywhere!
	for t: i64 = 0; t < g.n_ticks; t += 1 {
		truth, inst_xor, addr, noise := env_tick(&es, t)
		bm := u64(1) << uint(addr)
		tb := u8((truth >> uint(addr)) & 1)
		ob := u8(((truth ~ inst_xor) >> uint(addr)) & 1) ~ (noise & 1)
		pb := u8((bel >> uint(addr)) & 1)

		if t >= g.change_tick {
			if pb != tb { chg_seen = true }
			if chg_seen {
				if pb != tb {
					mv.err_post += 1
					if t < half_post { mv.err_early += 1 } else { mv.err_late += 1 }
					if first_err < 0 { first_err = t }; consec_ok = 0
				} else if !acq_done {
					consec_ok += 1
					if consec_ok >= 4 { mv.acq_lat = t - first_err + 1; acq_done = true }
				}
			}
		}
		if track_ret {
			unch := ~es.true_mask
			if unch != 0 {
				uc := i64(pop64(unch))
				mv.ret_tot += uc
				mv.ret_ok += uc - i64(pop64((bel ~ truth) & unch))
			}
			if t < 64 || (t & 63) == 0 {
				mv.behav_hash = fnv_mix(mv.behav_hash, (u64(pb) << 8) | u64(t & 0xFF))
			}
		}

		obs_mask |= bm
		if ob != 0 { obs_tbl |= bm } else { obs_tbl &= ~bm }
		eb := (pb != ob)
		err_ema_bp = ema_bp_step(err_ema_bp, eb)
		if eb { err_streak[addr] += 1 } else { err_streak[addr] = max(err_streak[addr] - 1, 0) }
		win_a[wp] = u8(addr); win_e[wp] = 1 if eb else 0; wp += 1; if wp >= win_cap { wp = 0 }; if wf < win_cap { wf += 1 }

		// Controls (strict fast paths!)
		if sp.ctrl == .Frozen {
			if pb != tb && t >= g.change_tick { mv.unres += 1 }
			continue
		}
		if sp.ctrl == .Oracle_Granularity {
			if eb {
				switch es.genome.true_scale {
				case 1: bel ~= bm; mv.repairs += 1; mv.tm += 1
				case 2:
					m := row_mask_of(addr >> 3)
					if pop64(((bel ~ m) ~ truth) & bm) == 0 { bel ~= m } else { bel ~= bm }
					mv.repairs += 1
				case 3: bel = truth; mv.repairs += 1
				case 4: bel = perm_row_tbl(es.base_tbl, es.true_perm); mv.transports += 1; mv.repairs += 1
				case 5: mv.refusals += 1; if pb != tb { mv.unres += 1 }
				case 6, 7: bel ~= bm; mv.repairs += 1
				}
			}
			continue
		}
		if sp.ctrl == .Local_T1 || sp.ctrl == .Local_T2 || sp.ctrl == .Local_T3 {
			lth: i32 = 1 if sp.ctrl == .Local_T1 else (2 if sp.ctrl == .Local_T2 else 3)
			if err_streak[addr] >= lth && (t - last_rep) >= min_gap {
				bef := bel; bel ~= bm; err_streak[addr] = 0; dm := bef ~ bel
				mv.repairs += 1; mv.tm += i64(pop64(dm & es.true_mask)); mv.fm += i64(pop64(dm & ~es.true_mask))
				last_rep = t
			} else if pb != tb && t >= g.change_tick { mv.unres += 1 }
			continue
		}
		if sp.ctrl == .Bernoulli_Cusum_Conv {
			if bcusum_step(&bc, eb) && (t - last_rep) >= min_gap {
				em := (bel ~ obs_tbl) & obs_mask
				cand, gain, ops := best_fiber(bel, obs_tbl, obs_mask, em)
				mv.adapter_ops += ops
				if gain >= 1 {
					bef := bel; bel = cand; dm := bef ~ bel
					mv.repairs += 1; mv.tm += i64(pop64(dm & es.true_mask)); mv.fm += i64(pop64(dm & ~es.true_mask))
					last_rep = t
				}
			} else if pb != tb && t >= g.change_tick { mv.unres += 1 }
			continue
		}

		// Compute causal window stats ONLY when needed (huge 1B-tick speed boost without changing semantics!)
		we := 0; ea: u64 = 0
		for i in 0 ..< wf {
			if win_e[i] != 0 { we += 1; ea |= u64(1) << uint(win_a[i]) }
		}
		n_ea := i32(pop64(ea))

		if sp.ctrl == .Full_Relearn {
			if we >= 6 && (t - last_rep) >= min_gap {
				bef := bel; bel = (bel & ~obs_mask) | obs_tbl
				obs_tbl = bel; obs_mask = 0; wf = 0; dm := bef ~ bel
				mv.repairs += 1; mv.tm += i64(pop64(dm & es.true_mask)); mv.fm += i64(pop64(dm & ~es.true_mask))
				last_rep = t
			}
			continue
		}

		// E42 · Probation step (auto-reverts bad speculative writes!)
		if sp.inh_mode == .Probation_Revert || sp.inh_mode == .Combined_All {
			if prob_step(&prob, eb, &bel) {
				mv.prob_reverts += 1; mv.rollbacks += 1
				mv.donor_ops += 16
				if has_pal {
					_, pd := ad_pal_rt(bel); mv.donor_ops += pd
				}
				obs_mask = bm; obs_tbl = u64(ob) << uint(addr)
			}
		}

		// Correspondence unlock (perm_mode >= 1)
		if perm_locked {
			if eb { post_tr_e += 1; post_tr_ok = 0 } else { post_tr_ok += 1; if post_tr_ok >= 8 { post_tr_e = 0 } }
			if sp.perm_mode >= 1 && post_tr_e >= 5 {
				perm_locked = false; post_tr_e = 0; mv.perm_unlocks += 1
				obs_mask = bm; obs_tbl = u64(ob) << uint(addr)
			}
		}

		// Homeostasis regulation (zero-div!)
		if has_hm && sp.ctrl != .Fixed_Regulator && sp.ctrl != .Ungated_Network {
			tbp := sp.homeo_target if sp.homeo_target > 0 else i32(1200)
			nt, d_o := ad_homeo_step(&hgov, eb, prob.recent_rev > 0, tbp)
			eff_th = nt; mv.donor_ops += d_o
		}

		// Dynamic Isomerism causal switcher (zero hidden labels!)
		if sp.topo == .Dynamic_Isomer && wf >= 12 && (t - last_sw) >= 12 {
			desired := active_topo
			if we <= 2 { desired = .Conditional }
			else if n_ea >= 3 && we >= 4 { desired = .Serial_Fwd }
			else if n_ea <= 2 && err_streak[addr] >= 2 { desired = .Serial_Rev }
			if desired != active_topo { active_topo = desired; last_sw = t; mv.switch_cost += 6 }
		} else if sp.ctrl == .Oracle_Topology {
			active_topo = .Serial_Rev if es.genome.true_scale == 1 else (.Serial_Fwd if es.genome.true_scale == 4 else .Conditional)
		} else if sp.ctrl == .Random_Regulator && (t & 15) == 0 {
			p := rng_bound(&rng, 3)
			active_topo = .Conditional if p == 0 else (.Serial_Fwd if p == 1 else .Serial_Rev)
			mv.switch_cost += 6
		}

		if !eb { continue }
		if (t - last_rep) < min_gap { mv.refusals += 1; if pb != tb { mv.unres += 1 }; continue }

		// E42 · Refractory cooldown block!
		if (sp.inh_mode == .Refractory_Timer || sp.inh_mode == .Combined_All) && t < refract_until[addr] {
			mv.refract_blocks += 1; mv.refusals += 1
			if pb != tb { mv.unres += 1 }
			continue
		}

		em := (bel ~ obs_tbl) & obs_mask

		// Echo ring & Credit updates (only on error ticks when present)
		if has_echo {
			if echo_len < 16 { echo_ring[echo_len] = 1; echo_len += 1 }
			else { for ei in 0 ..< 15 { echo_ring[ei] = echo_ring[ei+1] }; echo_ring[15] = 1 }
		}
		if has_crd {
			_, cd := ad_credit_surp(bel, obs_tbl, obs_mask); mv.donor_ops += cd
			dc: i32 = 4 if ob != 0 else -4
			stiff: u8 = 2 if (has_pris && we <= 2) else 0
			nw, nm := ad_credit_step(crd_w[addr], crd_m[addr], dc, stiff, u32(t))
			crd_w[addr] = nw; crd_m[addr] = nm
		}

		// E41 · Witness tally + Zero-Div Enzyme Barrier!
		wcnt: i32 = 0
		if has_pris && we >= 3 { wcnt += 1 }
		if has_ygg && pop64(em) >= 2 { wcnt += 1 }
		if has_noe && pop64(em) >= 2 { wcnt += 1 }
		if has_echo && echo_len >= 8 { wcnt += 1 }
		ez_th, cat, inh_f, eops := enzyme_eval_barrier(sp.enz_mode, eff_th, i32(we), n_ea, err_streak[addr], wcnt, prob.recent_rev)
		mv.adapter_ops += eops
		if cat { mv.enz_catalyses += 1 }
		if inh_f { mv.enz_inhibs += 1 }
		if sp.ctrl == .Ungated_Network { ez_th = 1 }

		// E42 · Competitive Local Veto check!
		veto := inh_local_veto(sp.inh_mode, i32(we), n_ea, err_streak[addr], ez_th)
		if veto { mv.veto_blocks += 1 }

		// Serial_Rev path
		if active_topo == .Serial_Rev && has_thaw && !veto && err_streak[addr] >= ez_th {
			adm, rh := metab_admit(sp.metab_mode, energy, cap_e, 4, 0, err_ema_bp, &rng)
			if !adm { if rh { mv.starve_blocks += 1 }; mv.refusals += 1; if pb != tb { mv.unres += 1 }; continue }
			if use_metab { energy -= 4; mv.energy_spent += 4 }
			if sp.inh_mode == .Probation_Revert || sp.inh_mode == .Combined_All { prob_begin(&prob, bel, sp.probation_t) }
			bef := bel; bel ~= bm; err_streak[addr] = 0; dm := bef ~ bel
			mv.repairs += 1; mv.tm += i64(pop64(dm & es.true_mask)); mv.fm += i64(pop64(dm & ~es.true_mask))
			last_rep = t
			if sp.inh_mode == .Refractory_Timer || sp.inh_mode == .Combined_All { refract_until[addr] = t + i64(sp.refract_t) }
			continue
		}

		if we < 2 && err_streak[addr] < ez_th {
			mv.refusals += 1; if pb != tb { mv.unres += 1 }; continue
		}

		// Real PRISMATIC GF(2) contradiction check
		pris_ok := true
		if has_pris && wf >= 4 && sp.ctrl != .Ungated_Network {
			pm: [12]u64; pp: [12]u8; pc := 0
			for wi in 0 ..< min(wf, 12) {
				idx := wp - 1 - wi; if idx < 0 { idx += win_cap }
				aa := int(win_a[idx])
				pm[pc] = u64(1) << uint(aa); pp[pc] = u8((obs_tbl >> uint(aa)) & 1); pc += 1
			}
			contr, _, d_o, a_o := ad_prismatic(pm[:pc], pp[:pc], 64)
			mv.donor_ops += d_o; mv.adapter_ops += a_o
			if contr == 0 && we <= 2 && err_streak[addr] < ez_th { pris_ok = false; mv.refusals += 1 }
		}

		// Real NOESIS & ECHOMANTIA calls when present
		noe_in_s := true
		if has_noe {
			rb := [8]u64{row_mask_of(0),row_mask_of(1),row_mask_of(2),row_mask_of(3),row_mask_of(4),row_mask_of(5),row_mask_of(6),row_mask_of(7)}
			ins, d_o, a_o := ad_noesis(rb[:], em, 64); noe_in_s = ins; mv.donor_ops += d_o; mv.adapter_ops += a_o
		}
		echo_low := false
		if has_echo && echo_len >= 8 {
			_, lw, d_o, a_o := ad_echomantia(echo_ring[:echo_len]); echo_low = lw; mv.donor_ops += d_o; mv.adapter_ops += a_o
		}

		// Aether-Mnemosyne historical shelter recall (high-leverage metab kind=3!)
		if has_ae && pop64(em) >= 4 {
			ok_r, rt, d_o := ad_aether_recall(&cb, obs_tbl, obs_mask); mv.donor_ops += d_o
			if ok_r && rt != bel {
				adm, rh := metab_admit(sp.metab_mode, energy, cap_e, 4, 3, err_ema_bp, &rng)
				if !adm { if rh { mv.starve_blocks += 1 }; mv.refusals += 1; continue }
				if use_metab { energy -= 4; mv.energy_spent += 4 }
				bef := bel; bel = rt; dm := bef ~ bel
				mv.recalls += 1; mv.repairs += 1
				mv.tm += i64(pop64(dm & es.true_mask)); mv.fm += i64(pop64(dm & ~es.true_mask))
				last_rep = t; obs_mask = 0; obs_tbl = 0; wf = 0; continue
			}
		}

		// Ferryman + Syzygy (+ E44 Dual-Space XOR attack on E30!)
		tr_done := false
		if (has_fm || has_syz) && pop64(em) >= 4 && !perm_locked && active_topo != .Serial_Rev {
			sr := 0; orow: [8]u8; oseen: [8]u8
			for r in 0 ..< 8 {
				orow[r] = u8((obs_tbl >> uint(r*8)) & 0xFF)
				oseen[r] = u8((obs_mask >> uint(r*8)) & 0xFF)
				if oseen[r] != 0 { sr += 1 }
			}
			if sr >= 6 {
				cp: [8]u8; mc: i32 = 999; uq := true; best_m: u64 = 0
				if sp.dual_op == .Dual_Op_Search && has_fm {
					bm_op, bp, bc_op, u_op, d_o, a_o := ad_ferryman_dual_op(es.base_tbl, obs_tbl, obs_mask)
					best_m = bm_op; cp = bp; mc = bc_op; uq = u_op
					mv.donor_ops += d_o; mv.adapter_ops += a_o
					if !u_op && bc_op <= 2 { mv.dual_op_ambig += 1 }
				} else if has_fm {
					u, m_c, d_o, a_o := ad_ferryman(base_r, orow, oseen, &cp)
					mc = m_c; uq = u; mv.donor_ops += d_o; mv.adapter_ops += a_o
				}
				syz_ok := true
				if has_syz && has_fm {
					inv: [8]u8; ok_s, d_o, a_o := ad_syzygy(cp, &inv); syz_ok = ok_s
					mv.donor_ops += d_o; mv.adapter_ops += a_o
				}
				if has_fm && syz_ok && mc <= 2 && i64(mc) + 2 < i64(pop64(em)) && (uq || pop64(obs_mask) >= 40) {
					adm, rh := metab_admit(sp.metab_mode, energy, cap_e, 8, 2, err_ema_bp, &rng)
					if adm {
						if use_metab { energy -= 8; mv.energy_spent += 8 }
						if sp.inh_mode == .Probation_Revert || sp.inh_mode == .Combined_All { prob_begin(&prob, bel, sp.probation_t) }
						if has_ae { d_o, gr := ad_aether_save(&cb, bel, u32(t), cp, best_m); mv.donor_ops += d_o; mv.repr_growth_b += gr }
						bef := bel; bel = perm_row_tbl(es.base_tbl, cp) ~ best_m; dm := bef ~ bel
						mv.transports += 1; mv.repairs += 1
						if best_m != 0 { mv.dual_op_hits += 1 }
						mv.tm += i64(pop64(dm & es.true_mask)); mv.fm += i64(pop64(dm & ~es.true_mask))
						last_rep = t; perm_locked = true; post_tr_e = 0; post_tr_ok = 0; tr_done = true
						if has_ae { d_o, gr := ad_aether_save(&cb, bel, u32(t), cp, best_m); mv.donor_ops += d_o; mv.repr_growth_b += gr }
					} else if rh { mv.starve_blocks += 1 }
				}
			}
		}
		if tr_done { continue }
		if !pris_ok { if pb != tb { mv.unres += 1 }; continue }

		// Structured (YGGDRASIL) repair
		repaired := false
		if has_ygg && pop64(em) >= 2 {
			a0 := u64(0); a1 := u64(0); fc := 0
			for a in 0 ..< 64 {
				if ((em >> uint(a)) & 1) != 0 {
					if fc == 0 { a0 = u64(a) } else { a1 = u64(a) }; fc += 1; if fc >= 2 { break }
				}
			}
			dp, d_o, a_o := ad_ygg(a0, a1); mv.donor_ops += d_o; mv.adapter_ops += a_o
			if dp >= 1 || echo_low || !noe_in_s || active_topo == .Conditional || active_topo == .Homeostatic_Net {
				cand, gain, ops := best_fiber(bel, obs_tbl, obs_mask, em); mv.adapter_ops += ops
				mg := 2 if (!has_pris || sp.ctrl == .Ungated_Network) else 3
				if gain >= mg {
					adm, rh := metab_admit(sp.metab_mode, energy, cap_e, 6, 1, err_ema_bp, &rng)
					if adm {
						if use_metab { energy -= 6; mv.energy_spent += 6 }
						if sp.inh_mode == .Probation_Revert || sp.inh_mode == .Combined_All { prob_begin(&prob, bel, sp.probation_t) }
						if has_ae { idp := [8]u8{0,1,2,3,4,5,6,7}; d_o2, gr2 := ad_aether_save(&cb, bel, u32(t), idp, 0); mv.donor_ops += d_o2; mv.repr_growth_b += gr2 }
						bef := bel; bel = cand; dm := bef ~ bel
						mv.repairs += 1; mv.tm += i64(pop64(dm & es.true_mask)); mv.fm += i64(pop64(dm & ~es.true_mask))
						last_rep = t; repaired = true
						if has_ae { idp := [8]u8{0,1,2,3,4,5,6,7}; d_o2, gr2 := ad_aether_save(&cb, bel, u32(t), idp, 0); mv.donor_ops += d_o2; mv.repr_growth_b += gr2 }
					} else if rh { mv.starve_blocks += 1 }
				}
			}
		}

		// Local thaw / Credit fallback (gated by E42 veto + refractory!)
		if !repaired && (has_thaw || has_crd) && !veto {
			loc_ok := (has_thaw && err_streak[addr] >= ez_th) || (has_crd && (crd_w[addr] > 0) != (ob != 0))
			if loc_ok && (active_topo == .Conditional || active_topo == .Homeostatic_Net) && has_pris && err_streak[addr] < ez_th && we <= 3 {
				loc_ok = false; mv.refusals += 1
			}
			if loc_ok {
				adm, rh := metab_admit(sp.metab_mode, energy, cap_e, 4, 0, err_ema_bp, &rng)
				if adm {
					if use_metab { energy -= 4; mv.energy_spent += 4 }
					if sp.inh_mode == .Probation_Revert || sp.inh_mode == .Combined_All { prob_begin(&prob, bel, sp.probation_t) }
					bef := bel; bel ~= bm; err_streak[addr] = 0; dm := bef ~ bel
					mv.repairs += 1; mv.tm += i64(pop64(dm & es.true_mask)); mv.fm += i64(pop64(dm & ~es.true_mask))
					last_rep = t; repaired = true
					if sp.inh_mode == .Refractory_Timer || sp.inh_mode == .Combined_All { refract_until[addr] = t + i64(sp.refract_t) }
				} else if rh { mv.starve_blocks += 1 }
			}
		}
		if !repaired && pb != tb { mv.unres += 1 }
	}
	return mv
}
