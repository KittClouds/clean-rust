package lacey_a004

// ============================================================================
// PANTHEON-LACEY-a004 · MORPHOGENESIS Evaluation Engine (Zero-Float/Do/Div!)
// Supports E47 CHRONOS, E48 ONTOGENESIS, E49 NEOTENY, E51 VALENCE,
// E52 IMMUNIS, E53 ALLOSTASIS, and E54 ÆTERNUM (1M..1B ticks, O(1) RAM!).
// ============================================================================

best_fiber :: proc "contextless" (cur_tbl, ot, om, em: u64) -> (cand: u64, gain: int, ops: i64) {
	ce := pop64(em); be := ce; cand = cur_tbl
	for r in 0 ..< 8 { m := row_mask_of(r); e := pop64(((cur_tbl ~ m) ~ ot) & om); ops += 2; if e < be { be = e; cand = cur_tbl ~ m } }
	for c in 0 ..< 8 { m := col_mask_of(c); e := pop64(((cur_tbl ~ m) ~ ot) & om); ops += 2; if e < be { be = e; cand = cur_tbl ~ m } }
	otbl := [3]u64{0x55AA_55AA_55AA_55AA, 0x33CC_33CC_33CC_33CC, ~u64(0)}
	for oi in 0 ..< 3 { e := pop64(((cur_tbl ~ otbl[oi]) ~ ot) & om); ops += 2; if e < be { be = e; cand = cur_tbl ~ otbl[oi] } }
	return cand, ce - be, ops
}

eval_v4 :: proc(sp: ^Spec_V4, g: Env_Genome, seed: u64) -> Metrics_V4 {
	mv: Metrics_V4
	es: Env_Stream
	env_init(&es, g, seed)
	mv.mut_state_b = mutable_bytes_v4(sp)
	mv.tmp_state_b = 512
	mv.behav_hash = 0xcbf29ce484222325

	bel := es.base_tbl
	ot: u64 = 0; om: u64 = 0
	streak: [64]i32
	refract: [64]i64
	win_a: [32]u8; win_e: [32]u8; wp := 0; wf := 0
	wcap := int(sp.win_len); if wcap < 8 { wcap = 8 }; if wcap > 32 { wcap = 32 }

	ds: Dev_State
	// Start mature if comparing neoteny reopening on already-settled memory? Keep endogenous from 0!
	prob: Prob_V4
	allo: Allo_State
	hgov: Homeo_Gov
	init_th := sp.thaw_thresh if sp.thaw_thresh > 0 else 3
	hm_init(&hgov, init_th)
	eff_th := init_th

	cb: Ctx_Bank
	if (sp.mask & EL_AETHER) != 0 {
		d_o, gr := ad_aether_save(&cb, es.base_tbl, 0, [8]u8{0,1,2,3,4,5,6,7})
		mv.donor_ops += d_o; mv.repr_growth_b += gr
	}
	br: [8]u8; for r in 0 ..< 8 { br[r] = u8((es.base_tbl >> uint(r*8)) & 0xFF) }
	rng := rng_seed(u64(sp.id) * 0x9E37 + seed + u64(g.id) * 131)
	bc_s: i32 = 0

	perm_locked := false; post_tr_e := 0; post_tr_ok := 0
	last_rep: i64 = -1000; min_gap := i64(g.min_gap)
	energy := i64(sp.metabol_cap); cap_e := i64(sp.metabol_cap)
	use_allo := sp.allo_mode != .Unbounded && cap_e > 0
	active_topo := sp.topo; if active_topo == .Dynamic_Isomer { active_topo = .Conditional }
	last_sw: i64 = -100

	has_pris := (sp.mask & EL_PRISMATIC)   != 0
	has_noe  := (sp.mask & EL_NOESIS)      != 0
	has_fm   := (sp.mask & EL_FERRYMAN)    != 0
	has_syz  := (sp.mask & EL_SYZYGY)      != 0
	has_pal  := (sp.mask & EL_PALINDROMIA) != 0
	has_ygg  := (sp.mask & EL_YGGDRASIL)   != 0
	has_ae   := (sp.mask & EL_AETHER)      != 0
	has_thaw := (sp.mask & EL_LOCAL_THAW)  != 0
	has_hm   := (sp.mask & EL_HOMEOSTASIS) != 0

	half_post := g.change_tick + ((g.n_ticks - g.change_tick) >> 1)
	start_end := g.change_tick + 64
	first_err: i64 = -1; cok := 0; acq_done := false; chg_seen := false
	track_ret := (g.n_ticks <= 4096)

	for t: i64 = 0; t < g.n_ticks; t += 1 {
		truth, inst_x, addr, noise := env_tick(&es, t)
		bm := u64(1) << uint(addr)
		tb := u8((truth >> uint(addr)) & 1)
		ob := u8(((truth ~ inst_x) >> uint(addr)) & 1) ~ (noise & 1)
		pb := u8((bel >> uint(addr)) & 1)

		if t >= g.change_tick {
			if pb != tb { chg_seen = true }
			if chg_seen {
				if pb != tb {
					mv.err_post += 1
					if t < half_post { mv.err_early += 1 } else { mv.err_late += 1 }
					if t < start_end { mv.err_startup += 1 } else { mv.err_steady += 1 }
					if first_err < 0 { first_err = t }; cok = 0
				} else if !acq_done {
					cok += 1
					if cok >= 4 { mv.acq_lat = t - first_err + 1; acq_done = true }
				}
			}
		}
		if track_ret {
			unch := ~es.true_mask
			if unch != 0 { uc := i64(pop64(unch)); mv.ret_tot += uc; mv.ret_ok += uc - i64(pop64((bel ~ truth) & unch)) }
			if t < 64 || (t & 63) == 0 { mv.behav_hash = fnv_mix(mv.behav_hash, (u64(pb) << 8) | u64(t & 0xFF)) }
		}

		om |= bm
		if ob != 0 { ot |= bm } else { ot &= ~bm }
		eb := (pb != ob)
		if eb { streak[addr] += 1 } else { streak[addr] = max(streak[addr] - 1, 0) }
		win_a[wp] = u8(addr); win_e[wp] = 1 if eb else 0; wp += 1; if wp >= wcap { wp = 0 }; if wf < wcap { wf += 1 }
		if sp.allo_mode != .Unbounded { allo_update(&allo, eb) }

		// Controls
		if sp.ctrl == .Frozen { if pb != tb && t >= g.change_tick { mv.unres += 1 }; continue }
		if sp.ctrl == .Local_T1 || sp.ctrl == .Local_T2 || sp.ctrl == .Local_T3 {
			lth: i32 = 1 if sp.ctrl == .Local_T1 else (2 if sp.ctrl == .Local_T2 else 3)
			if streak[addr] >= lth && (t - last_rep) >= min_gap {
				bef := bel; bel ~= bm; streak[addr] = 0; dm := bef ~ bel
				mv.repairs += 1; mv.tm += i64(pop64(dm & es.true_mask)); mv.fm += i64(pop64(dm & ~es.true_mask)); last_rep = t
			} else if pb != tb && t >= g.change_tick { mv.unres += 1 }
			continue
		}
		if sp.ctrl == .Bernoulli_Cusum_Conv {
			bc_s += 693 if eb else -86; if bc_s < 0 { bc_s = 0 }
			if bc_s >= 1280 && (t - last_rep) >= min_gap {
				bc_s = 0; em := (bel ~ ot) & om
				cand, gain, ops := best_fiber(bel, ot, om, em); mv.adapter_ops += ops
				if gain >= 1 {
					bef := bel; bel = cand; dm := bef ~ bel
					mv.repairs += 1; mv.tm += i64(pop64(dm & es.true_mask)); mv.fm += i64(pop64(dm & ~es.true_mask)); last_rep = t
				}
			} else if pb != tb && t >= g.change_tick { mv.unres += 1 }
			continue
		}

		// Quick window count
		we := 0; ea: u64 = 0
		for i in 0 ..< wf { if win_e[i] != 0 { we += 1; ea |= u64(1) << uint(win_a[i]) } }
		n_ea := i32(pop64(ea))

		if sp.ctrl == .Full_Relearn {
			if we >= 6 && (t - last_rep) >= min_gap {
				bef := bel; bel = (bel & ~om) | ot; ot = bel; om = 0; wf = 0; dm := bef ~ bel
				mv.repairs += 1; mv.tm += i64(pop64(dm & es.true_mask)); mv.fm += i64(pop64(dm & ~es.true_mask)); last_rep = t
			}
			continue
		}

		// E48 ONTOGENESIS + E49 NEOTENY update
		if sp.mat_mode != .None || sp.neo_mode != .None {
			reop, ro := dev_step(&ds, sp.mat_mode, sp.neo_mode, addr, eb, streak[addr], i32(we))
			mv.reg_ops += ro
			if reop { mv.reopens += 1 }
		}

		// E52 Probation monitor
		if prob.cool > 0 { prob.cool -= 1; if prob.cool == 0 && prob.recent_rev > 0 { prob.recent_rev -= 1 } }
		if prob.active {
			prob.left -= 1; if eb { prob.errs += 1 } else { prob.oks += 1 }
			if prob.errs >= 3 && prob.errs >= prob.oks {
				bel = prob.backup_bel; prob.active = false; prob.recent_rev = min(prob.recent_rev + 1, 4); prob.cool = 32
				mv.prob_reverts += 1; mv.donor_ops += 16
				if has_pal { _, pd := ad_pal_rt(bel); mv.donor_ops += pd }
				om = bm; ot = u64(ob) << uint(addr)
			} else if prob.left <= 0 { prob.active = false }
		}

		// Correspondence unlock
		if perm_locked {
			if eb { post_tr_e += 1; post_tr_ok = 0 } else { post_tr_ok += 1; if post_tr_ok >= 8 { post_tr_e = 0 } }
			if sp.perm_mode >= 1 && post_tr_e >= 5 {
				perm_locked = false; post_tr_e = 0; mv.perm_unlocks += 1
				om = bm; ot = u64(ob) << uint(addr)
			}
		}

		// Homeostasis governor
		if has_hm && sp.ctrl != .Fixed_Regulator && sp.ctrl != .Ungated_Network {
			tbp := sp.homeo_target if sp.homeo_target > 0 else i32(1200)
			nt, d_o := hm_step(&hgov, eb, prob.recent_rev > 0, tbp)
			eff_th = nt; mv.donor_ops += d_o
		}

		// Dynamic Isomerism
		if sp.topo == .Dynamic_Isomer && wf >= 12 && (t - last_sw) >= 12 {
			d := active_topo
			if we <= 2 { d = .Conditional } else if n_ea >= 3 && we >= 4 { d = .Serial_Fwd } else if n_ea <= 2 && streak[addr] >= 2 { d = .Serial_Rev }
			if d != active_topo { active_topo = d; last_sw = t; mv.reg_ops += 6 }
		} else if sp.ctrl == .Random_Regulator && (t & 15) == 0 {
			pk := rng_bound(&rng, 3); active_topo = .Conditional if pk == 0 else (.Serial_Fwd if pk == 1 else .Serial_Rev); mv.reg_ops += 6
		}

		if !eb { continue }
		if (t - last_rep) < min_gap { if pb != tb { mv.unres += 1 }; continue }
		if (sp.imm_mode == .Combined_A003 || sp.imm_mode == .Reaction_Prob || sp.imm_mode == .Strict_Immunis) && t < refract[addr] {
			mv.refract_blk += 1; if pb != tb { mv.unres += 1 }; continue
		}

		// Compute effective developmental threshold!
		ez_th, ro2 := dev_eff_thresh(&ds, sp.mat_mode, sp.neo_mode, eff_th, addr, t, &rng)
		mv.reg_ops += ro2
		if sp.use_enz_coop && we >= 4 && n_ea >= 2 && prob.recent_rev == 0 { ez_th = max(ez_th - 1, 1) }
		if sp.ctrl == .Ungated_Network { ez_th = 1 }

		veto := imm_veto_local(sp.imm_mode, i32(we), n_ea, streak[addr], ez_th, ds.loc_mat[addr])
		if veto { mv.imm_vetoes += 1 }

		em := (bel ~ ot) & om

		// Helper macro-like inline logic for Serial_Rev
		if active_topo == .Serial_Rev && has_thaw && !veto && streak[addr] >= ez_th {
			adm, hld, ao := allo_admit(sp.allo_mode, &allo, energy, cap_e, 4, 0, &rng); mv.reg_ops += ao
			if !adm { if hld { mv.allo_holds += 1; mv.starve_blk += 1 }; if pb != tb { mv.unres += 1 }; continue }
			if use_allo { energy -= 4; mv.energy_spent += 4 }
			if sp.imm_mode != .None && sp.imm_mode != .Competitive_Only { prob = Prob_V4{active=true, backup_bel=bel, left=sp.prob_t if sp.prob_t > 0 else 8, recent_rev=prob.recent_rev, cool=prob.cool} }
			bef := bel; bel ~= bm; streak[addr] = 0; dm := bef ~ bel
			f_cnt := i64(pop64(dm & ~es.true_mask))
			mv.repairs += 1; mv.tm += i64(pop64(dm & es.true_mask)); mv.fm += f_cnt
			if (ds.reopen_mask & ~es.true_mask) != 0 { mv.collat_forget += f_cnt }
			last_rep = t
			if sp.imm_mode != .None && sp.imm_mode != .Competitive_Only { refract[addr] = t + i64(sp.refract_t if sp.refract_t > 0 else 8) }
			continue
		}

		if we < 2 && streak[addr] < ez_th { if pb != tb { mv.unres += 1 }; continue }

		pris_ok := true
		if has_pris && wf >= 4 && sp.ctrl != .Ungated_Network {
			pm: [12]u64; pp: [12]u8; pc := 0
			for wi in 0 ..< min(wf, 12) { idx := wp - 1 - wi; if idx < 0 { idx += wcap }; aa := int(win_a[idx]); pm[pc] = u64(1) << uint(aa); pp[pc] = u8((ot >> uint(aa)) & 1); pc += 1 }
			contr, _, d_o, a_o := ad_prismatic(pm[:pc], pp[:pc], 64)
			mv.donor_ops += d_o; mv.adapter_ops += a_o
			if contr == 0 && we <= 2 && streak[addr] < ez_th { pris_ok = false }
		}
		if has_noe {
			rb := [8]u64{row_mask_of(0),row_mask_of(1),row_mask_of(2),row_mask_of(3),row_mask_of(4),row_mask_of(5),row_mask_of(6),row_mask_of(7)}
			_, d_o, a_o := ad_noesis(rb[:], em, 64); mv.donor_ops += d_o; mv.adapter_ops += a_o
		}

		if has_ae && pop64(em) >= 4 {
			ok_r, rt, d_o := ad_aether_recall(&cb, ot, om); mv.donor_ops += d_o
			if ok_r && rt != bel {
				adm, hld, ao := allo_admit(sp.allo_mode, &allo, energy, cap_e, 4, 3, &rng); mv.reg_ops += ao
				if !adm { if hld { mv.allo_holds += 1; mv.starve_blk += 1 }; continue }
				if use_allo { energy -= 4; mv.energy_spent += 4 }
				bef := bel; bel = rt; dm := bef ~ bel
				mv.recalls += 1; mv.repairs += 1; mv.tm += i64(pop64(dm & es.true_mask)); mv.fm += i64(pop64(dm & ~es.true_mask))
				last_rep = t; om = 0; ot = 0; wf = 0; continue
			}
		}

		// Ferryman + Syzygy (+ Dual-Op E30!)
		tr_done := false
		if has_fm && pop64(em) >= 4 && !perm_locked && active_topo != .Serial_Rev {
			sr := 0; orow: [8]u8; oseen: [8]u8
			for r in 0 ..< 8 { orow[r] = u8((ot >> uint(r*8)) & 0xFF); oseen[r] = u8((om >> uint(r*8)) & 0xFF); if oseen[r] != 0 { sr += 1 } }
			if sr >= 6 {
				cp: [8]u8; mc: i32 = 999; uq := true; bmask: u64 = 0
				if sp.dual_op {
					b_m, bp, bc_o, u_o, d_o, a_o := ad_ferryman_dual(es.base_tbl, ot, om)
					bmask = b_m; cp = bp; mc = bc_o; uq = u_o
					mv.donor_ops += d_o; mv.adapter_ops += a_o
					if !u_o && bc_o <= 2 { mv.dual_op_ambig += 1 }
				} else {
					u, m_c, d_o, a_o := ad_ferryman(br, orow, oseen, &cp)
					mc = m_c; uq = u; mv.donor_ops += d_o; mv.adapter_ops += a_o
				}
				syz_ok := true
				if has_syz {
					inv: [8]u8; ok_s, d_o, a_o := ad_syzygy(cp, &inv); syz_ok = ok_s
					mv.donor_ops += d_o; mv.adapter_ops += a_o
				}
				if syz_ok && mc <= 2 && i64(mc) + 2 < i64(pop64(em)) && (uq || pop64(om) >= 40) {
					adm, hld, ao := allo_admit(sp.allo_mode, &allo, energy, cap_e, 8, 2, &rng); mv.reg_ops += ao
					if adm {
						if use_allo { energy -= 8; mv.energy_spent += 8 }
						if sp.imm_mode != .None && sp.imm_mode != .Competitive_Only { prob = Prob_V4{active=true, backup_bel=bel, left=sp.prob_t if sp.prob_t > 0 else 8, recent_rev=prob.recent_rev, cool=prob.cool} }
						if has_ae { d_o, gr := ad_aether_save(&cb, bel, u32(t), cp); mv.donor_ops += d_o; mv.repr_growth_b += gr }
						bef := bel; bel = perm_row_tbl(es.base_tbl, cp) ~ bmask; dm := bef ~ bel
						mv.transports += 1; mv.repairs += 1; if bmask != 0 { mv.dual_op_hits += 1 }
						mv.tm += i64(pop64(dm & es.true_mask)); mv.fm += i64(pop64(dm & ~es.true_mask))
						last_rep = t; perm_locked = true; post_tr_e = 0; post_tr_ok = 0; tr_done = true
						if has_ae { d_o, gr := ad_aether_save(&cb, bel, u32(t), cp); mv.donor_ops += d_o; mv.repr_growth_b += gr }
					} else if hld { mv.allo_holds += 1; mv.starve_blk += 1 }
				}
			}
		}
		if tr_done { continue }
		if !pris_ok { if pb != tb { mv.unres += 1 }; continue }

		repaired := false
		if has_ygg && pop64(em) >= 2 && !(sp.imm_mode == .Strict_Immunis && we <= 3) {
			a0 := u64(0); a1 := u64(0); fc := 0
			for a in 0 ..< 64 { if ((em >> uint(a)) & 1) != 0 { if fc == 0 { a0 = u64(a) } else { a1 = u64(a) }; fc += 1; if fc >= 2 { break } } }
			_, d_o, a_o := ad_ygg(a0, a1); mv.donor_ops += d_o; mv.adapter_ops += a_o
			cand, gain, ops := best_fiber(bel, ot, om, em); mv.adapter_ops += ops
			mg := 2 if (!has_pris || sp.ctrl == .Ungated_Network) else (4 if sp.imm_mode == .Strict_Immunis else 3)
			if gain >= mg {
				adm, hld, ao := allo_admit(sp.allo_mode, &allo, energy, cap_e, 6, 1, &rng); mv.reg_ops += ao
				if adm {
					if use_allo { energy -= 6; mv.energy_spent += 6 }
					if sp.imm_mode != .None && sp.imm_mode != .Competitive_Only { prob = Prob_V4{active=true, backup_bel=bel, left=sp.prob_t if sp.prob_t > 0 else 8, recent_rev=prob.recent_rev, cool=prob.cool} }
					if has_ae { idp := [8]u8{0,1,2,3,4,5,6,7}; d_o2, gr2 := ad_aether_save(&cb, bel, u32(t), idp); mv.donor_ops += d_o2; mv.repr_growth_b += gr2 }
					bef := bel; bel = cand; dm := bef ~ bel
					f_cnt := i64(pop64(dm & ~es.true_mask))
					mv.repairs += 1; mv.tm += i64(pop64(dm & es.true_mask)); mv.fm += f_cnt
					if (ds.reopen_mask & ~es.true_mask) != 0 { mv.collat_forget += f_cnt }
					last_rep = t; repaired = true
					if has_ae { idp := [8]u8{0,1,2,3,4,5,6,7}; d_o2, gr2 := ad_aether_save(&cb, bel, u32(t), idp); mv.donor_ops += d_o2; mv.repr_growth_b += gr2 }
				} else if hld { mv.allo_holds += 1; mv.starve_blk += 1 }
			}
		}

		if !repaired && has_thaw && !veto && streak[addr] >= ez_th {
			adm, hld, ao := allo_admit(sp.allo_mode, &allo, energy, cap_e, 4, 0, &rng); mv.reg_ops += ao
			if adm {
				if use_allo { energy -= 4; mv.energy_spent += 4 }
				if sp.imm_mode != .None && sp.imm_mode != .Competitive_Only { prob = Prob_V4{active=true, backup_bel=bel, left=sp.prob_t if sp.prob_t > 0 else 8, recent_rev=prob.recent_rev, cool=prob.cool} }
				bef := bel; bel ~= bm; streak[addr] = 0; dm := bef ~ bel
				f_cnt := i64(pop64(dm & ~es.true_mask))
				mv.repairs += 1; mv.tm += i64(pop64(dm & es.true_mask)); mv.fm += f_cnt
				if (ds.reopen_mask & ~es.true_mask) != 0 { mv.collat_forget += f_cnt }
				last_rep = t; repaired = true
				if sp.imm_mode != .None && sp.imm_mode != .Competitive_Only { refract[addr] = t + i64(sp.refract_t if sp.refract_t > 0 else 8) }
			} else if hld { mv.allo_holds += 1; mv.starve_blk += 1 }
		}
		if !repaired && pb != tb { mv.unres += 1 }
	}
	if !acq_done && chg_seen { mv.acq_censored += 1 }
	mv.mat_mean_sum = i64(ds.g_mat)
	return mv
}
