package lacey_a005

// ============================================================================
// PANTHEON-LACEY-a005 · MEMBRANA Engine with E61 WITNESS Checkpoint/Restart
// Exact tick semantics, separate proposed/speculative/auth/reverted accounting,
// total persistent+temp+growth state accounting, zero-float/zero-do/ZERO-DIV!
// ============================================================================

best_fiber :: proc "contextless" (cur_tbl, ot, om, em: u64) -> (cand: u64, gain: int, ops: i64) {
	ce := pop64(em); be := ce; cand = cur_tbl
	for r in 0 ..< 8 { m := row_mask_of(r); e := pop64(((cur_tbl ~ m) ~ ot) & om); ops += 2; if e < be { be = e; cand = cur_tbl ~ m } }
	for c in 0 ..< 8 { m := col_mask_of(c); e := pop64(((cur_tbl ~ m) ~ ot) & om); ops += 2; if e < be { be = e; cand = cur_tbl ~ m } }
	otbl := [3]u64{0x55AA_55AA_55AA_55AA, 0x33CC_33CC_33CC_33CC, ~u64(0)}
	for oi in 0 ..< 3 { e := pop64(((cur_tbl ~ otbl[oi]) ~ ot) & om); ops += 2; if e < be { be = e; cand = cur_tbl ~ otbl[oi] } }
	return cand, ce - be, ops
}

// Complete resumable state for E61 WITNESS exact checkpoint/restart verification!
Engine_State :: struct {
	es:           Env_Stream,
	mv:           Metrics_V5,
	bel:          u64,
	ot:           u64,
	om:           u64,
	streak:       [64]i32,
	refract:      [64]i64,
	reg_mat:      [256]u8, // Up to 256 regions (E56 SOMATICS!)
	ad_split:     u64,     // E56 Adaptive_P per-address split mask (0=row-aligned, 1=fine)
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
	mslot:        Membrane_Slot,
	mslot_cost:   i64,
	hgov:         Homeo_Gov,
	cb:           Ctx_Bank,
	rng:          Rng,
	err_ema:      i32,
	bc_s:         i32,
	eff_th:       i32,
	perm_locked:  bool,
	post_tr_e:    int,
	post_tr_ok:   int,
	last_rep:     i64,
	energy:       i64,
	bif_phase:    u8, // 0=acq, 1=maint
	first_err:    i64,
	chg_seen:     bool,
	t_next:       i64,
	obs_err_cnt:  i64, // Strictly causal observable stream counters (E57 SOLVENT)
	obs_rep_err:  i64,
	obs_burst_mx: i64,
	obs_cur_run:  i64,
	obs_seen_m:   u64,
	obs_err_m:    u64,
}

engine_region_of :: #force_inline proc "contextless" (st: ^Engine_State, addr: int, n_reg: u16, pm: Part_Mode) -> (r0: int, r1: int) {
	if pm == .Adaptive_P {
		if ((st.ad_split >> uint(addr)) & 1) == 0 {
			return (addr >> 3) & (int(max(n_reg, 1)) - 1), -1
		}
		return addr & (int(max(n_reg, 1)) - 1), -1
	}
	return region_of(addr, n_reg, pm)
}

region_collat_mask :: #force_inline proc "contextless" (st: ^Engine_State, r0, r1: int, n_reg: u16, pm: Part_Mode) -> u64 {
	nr := int(n_reg)
	if nr <= 1 { return ~u64(0) }
	if pm == .Contiguous {
		if nr == 2  { return u64(0xFFFF_FFFF) << uint(r0 * 32) }
		if nr == 4  { return u64(0xFFFF) << uint(r0 * 16) }
		if nr == 8  { return row_mask_of(r0) }
		if nr == 16 { return u64(0x0F) << uint(r0 * 4) }
		if nr == 32 { return u64(0x03) << uint(r0 * 2) }
		return u64(0)
	}
	if pm == .Dep_Aware {
		if nr <= 8  { return row_mask_of(r0) }
		if nr == 16 { return u64(0x0F) << uint(r0 * 4) }
		if nr == 32 { return u64(0x03) << uint(r0 * 2) }
		return u64(0)
	}
	if pm == .Adaptive_P {
		if r0 < 8 { return row_mask_of(r0) }
		return u64(0)
	}
	m: u64 = 0
	for a in 0 ..< 64 {
		a0, a1 := engine_region_of(st, a, n_reg, pm)
		if a0 == r0 || (r1 >= 0 && (a0 == r1 || a1 == r0 || a1 == r1)) {
			m |= u64(1) << uint(a)
		}
	}
	return m
}

engine_init :: proc(st: ^Engine_State, sp: ^Spec_V5, g: Env_Genome, seed: u64) {
	st^ = {}
	env_init(&st.es, g, seed)
	pb, tb := total_state_sizes(sp)
	st.mv.persist_state_b = pb; st.mv.temp_state_b = tb; st.mv.total_state_b = pb + tb
	st.mv.behav_hash = 0xcbf29ce484222325
	st.bel = st.es.base_tbl
	st.rng = rng_seed(u64(sp.id) * 0x9E37 + seed + u64(g.id) * 131)
	init_th := sp.thaw_thresh if sp.thaw_thresh > 0 else 3
	hm_init(&st.hgov, init_th)
	st.eff_th = init_th
	st.last_rep = -1000
	st.energy = i64(sp.metabol_cap)
	st.first_err = -1
	if (sp.mask & EL_AETHER) != 0 {
		d_o, gr := ad_aether_save(&st.cb, st.es.base_tbl, 0, [8]u8{0,1,2,3,4,5,6,7})
		st.mv.donor_calls += 1; st.mv.donor_ops += d_o; st.mv.repr_growth_b += gr
	}
	// E60 init_state transplant (0=virgin, 1=mature, 2=rejuvenated, 3=part_injured)
	switch sp.init_state {
	case 1: for i in 0 ..< 256 { st.reg_mat[i] = 48 }
	case 2: for i in 0 ..< 256 { st.reg_mat[i] = 0 }
	case 3:
		for i in 0 ..< 256 { st.reg_mat[i] = 48 }
		for r in 0 ..< 8 { st.bel ~= (u64(1) << uint(r)) } // pre-injure row 0!
	}
}

engine_run_range :: proc(st: ^Engine_State, sp: ^Spec_V5, t_end: i64) {
	g := &st.es.genome
	wcap := int(sp.win_len); if wcap < 8 { wcap = 8 }; if wcap > 32 { wcap = 32 }
	min_gap := i64(g.min_gap); cap_e := i64(sp.metabol_cap)
	use_econ := sp.econ_m != .Unbounded && cap_e > 0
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
	br: [8]u8; for r in 0 ..< 8 { br[r] = u8((st.es.base_tbl >> uint(r*8)) & 0xFF) }
	ov := &st.mv.overflow_flags

	for t := st.t_next; t < t_end; t += 1 {
		truth, inst_x, addr, noise := env_tick(&st.es, t)
		bm := u64(1) << uint(addr)
		tb := u8((truth >> uint(addr)) & 1)
		ob := u8(((truth ~ inst_x) >> uint(addr)) & 1) ~ (noise & 1)
		pb := u8((st.bel >> uint(addr)) & 1)

		if pb != tb { sat_add(&st.mv.err_cum_all, 1, ov) }
		if g.novel_tick > 0 && t >= g.novel_tick && t < g.novel_tick + 2000 && pb != tb {
			sat_add(&st.mv.err_novel_late, 1, ov)
		}
		if t >= g.change_tick {
			if pb != tb { st.chg_seen = true }
			if st.chg_seen && pb != tb {
				sat_add(&st.mv.err_post, 1, ov)
				if t < half_post { sat_add(&st.mv.err_early, 1, ov) } else { sat_add(&st.mv.err_late, 1, ov) }
				if st.first_err < 0 { st.first_err = t }
			}
		}
		if track_ret {
			unch := ~st.es.true_mask
			if unch != 0 {
				uc := i64(pop64(unch))
				st.mv.ret_tot += uc; st.mv.ret_ok += uc - i64(pop64((st.bel ~ truth) & unch))
			}
			if t < 64 || (t & 63) == 0 { st.mv.behav_hash = fnv_mix(st.mv.behav_hash, (u64(pb) << 8) | u64(t & 0xFF)) }
		}

		st.om |= bm; if ob != 0 { st.ot |= bm } else { st.ot &= ~bm }
		eb := (pb != ob)
		st.err_ema = ema_bp(st.err_ema, eb)
		st.obs_seen_m |= bm
		if eb {
			st.obs_err_cnt += 1; st.obs_err_m |= bm; st.obs_cur_run += 1
			if st.obs_cur_run > st.obs_burst_mx { st.obs_burst_mx = st.obs_cur_run }
			if st.streak[addr] >= 1 { st.obs_rep_err += 1 }
			st.streak[addr] += 1
		} else {
			st.obs_cur_run = 0
			st.streak[addr] = max(st.streak[addr] - 1, 0)
		}
		st.win_a[st.wp] = u8(addr); st.win_e[st.wp] = 1 if eb else 0
		st.wp += 1; if st.wp >= wcap { st.wp = 0 }; if st.wf < wcap { st.wf += 1 }

		// E55 · Prospective Membrane Check (zero authoritative rollback!)
		if sp.perm_m != .Direct_Auth && sp.perm_m != .Write_Rollback && st.mslot.active {
			cmt, dsc := memb_observe(&st.mslot, sp.perm_m, st.bel, addr, ob)
			st.mv.reg_ops += 3
			if cmt {
				if use_econ && st.energy < st.mslot_cost {
					st.mv.starve_blk += 1
					st.mv.discarded_props += 1
				} else {
					if use_econ { st.energy -= st.mslot_cost; st.mv.energy_spent += st.mslot_cost }
					bef := st.bel; st.bel ~= st.mslot.delta_mask; dm := bef ~ st.bel
					f_c := i64(pop64(dm & ~st.es.true_mask)); t_c := i64(pop64(dm & st.es.true_mask))
					st.mv.auth_mods += 1; st.mv.false_auth_mods += f_c; st.mv.true_auth_mods += t_c
					if st.mslot.kind == 2 {
						st.mv.transports += 1; st.perm_locked = true; st.post_tr_e = 0; st.post_tr_ok = 0
						st.om = 0; st.ot = 0; st.wf = 0
					} else if st.mslot.kind == 3 {
						st.mv.recalls += 1
						st.om = 0; st.ot = 0; st.wf = 0
					} else if st.mslot.kind == 0 {
						st.streak[addr] = 0
						if sp.use_a003_inh { st.refract[addr] = t + 8 }
					}
					if has_ae && (st.mslot.kind == 1 || st.mslot.kind == 2) {
						d_o2, gr2 := ad_aether_save(&st.cb, st.bel, u32(t), [8]u8{0,1,2,3,4,5,6,7})
						st.mv.donor_ops += d_o2; st.mv.repr_growth_b += gr2
					}
					st.last_rep = t
				}
			} else if dsc {
				st.mv.discarded_props += 1
			}
		}

		// Controls
		if sp.ctrl == .Frozen { if pb != tb && t >= g.change_tick { st.mv.unres += 1 }; continue }
		if sp.ctrl == .Local_T1 || sp.ctrl == .Local_T2 || sp.ctrl == .Local_T3 {
			lth: i32 = 1 if sp.ctrl == .Local_T1 else (2 if sp.ctrl == .Local_T2 else 3)
			if st.streak[addr] >= lth && (t - st.last_rep) >= min_gap {
				bef := st.bel; st.bel ~= bm; st.streak[addr] = 0; dm := bef ~ st.bel
				st.mv.proposed_mods += 1; st.mv.auth_mods += 1; st.mv.true_auth_mods += i64(pop64(dm & st.es.true_mask)); st.mv.false_auth_mods += i64(pop64(dm & ~st.es.true_mask)); st.last_rep = t
			} else if pb != tb && t >= g.change_tick { st.mv.unres += 1 }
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
			} else if pb != tb && t >= g.change_tick { st.mv.unres += 1 }
			continue
		}

		// E56 · Spatial region update (maturity + localized reopen + exact collateral exposure!)
		if sp.use_loc_mat || sp.n_regions > 1 {
			nr_eff := max(sp.n_regions, 1)
			r0, r1 := engine_region_of(st, addr, nr_eff, sp.part_m)
			if !eb {
				if st.reg_mat[r0] < 63 { st.reg_mat[r0] += 1 }
				if r1 >= 0 && st.reg_mat[r1] < 63 { st.reg_mat[r1] += 1 }
			} else if st.streak[addr] >= 2 && st.reg_mat[r0] >= 24 {
				was_true := ((st.es.true_mask >> uint(addr)) & 1) != 0
				cmask := region_collat_mask(st, r0, r1, nr_eff, sp.part_m) & ~bm
				st.mv.collat_forget += i64(pop64(cmask & ~st.es.true_mask))
				st.reg_mat[r0] = 0; if r1 >= 0 { st.reg_mat[r1] = 0 }
				if sp.part_m == .Adaptive_P { st.ad_split |= bm }
				st.mv.reopens += 1; if !was_true { st.mv.unnec_reopens += 1 }
			}
		}

		// Write-and-rollback probation (ONLY for Write_Rollback mode / a003 incumbent!)
		if st.prob_cool > 0 { st.prob_cool -= 1; if st.prob_cool == 0 && st.prob_rev > 0 { st.prob_rev -= 1 } }
		if st.prob_active {
			st.prob_left -= 1; if eb { st.prob_e += 1 } else { st.prob_ok += 1 }
			if st.prob_e >= 3 && st.prob_e >= st.prob_ok {
				st.bel = st.prob_bak; st.prob_active = false; st.prob_rev = min(st.prob_rev + 1, 4); st.prob_cool = 32
				st.mv.reverted_mods += 1; st.mv.adapter_ops += 16
				if has_pal { _, pd := ad_pal_rt(st.bel); st.mv.donor_calls += 1; st.mv.donor_ops += pd }
				st.om = bm; st.ot = u64(ob) << uint(addr)
			} else if st.prob_left <= 0 { st.prob_active = false }
		}

		// Correspondence unlock
		if st.perm_locked {
			if eb { st.post_tr_e += 1; st.post_tr_ok = 0 } else { st.post_tr_ok += 1; if st.post_tr_ok >= 8 { st.post_tr_e = 0 } }
			if sp.corr_mode >= 1 && st.post_tr_e >= 5 {
				st.perm_locked = false; st.post_tr_e = 0; st.mv.perm_unlocks += 1
				st.om = bm; st.ot = u64(ob) << uint(addr)
			}
		}

		// Homeostasis governor / Random regulator control
		if sp.ctrl == .Random_Regulator {
			if (t & 15) == 0 { st.eff_th = i32(1 + rng_bound(&st.rng, 5)); st.mv.reg_ops += 2 }
		} else if has_hm && sp.ctrl != .Fixed_Regulator && sp.ctrl != .Ungated_Network {
			tbp := sp.homeo_target if sp.homeo_target > 0 else i32(1200)
			nt, d_o := hm_step(&st.hgov, eb, st.prob_rev > 0, tbp)
			st.eff_th = nt; st.mv.donor_ops += d_o
		}

		// E60 BIFURCATION switching (shared-state!)
		if sp.bif_m == .Chrono_Switch {
			np: u8 = 0 if t < 256 else 1
			if np != st.bif_phase { st.bif_phase = np; st.mv.bif_switches += 1; st.mv.reg_ops += 4 }
		} else if sp.bif_m == .Evidence_Switch || sp.bif_m == .Shared_Regulated {
			np: u8 = 0 if st.err_ema >= 2200 else 1
			if np != st.bif_phase { st.bif_phase = np; st.mv.bif_switches += 1; st.mv.reg_ops += 4 }
		} else if sp.bif_m == .Fixed_Acq { st.bif_phase = 0 }
		else if sp.bif_m == .Fixed_Maint { st.bif_phase = 1 }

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

		if (t - st.last_rep) < min_gap { if pb != tb { st.mv.unres += 1 }; continue }
		if sp.use_a003_inh && t < st.refract[addr] { if pb != tb { st.mv.unres += 1 }; continue }

		em := (st.bel ~ st.ot) & st.om
		ez_th := st.eff_th
		if sp.bif_m != .None && sp.bif_m != .Fixed_Maint && st.bif_phase == 0 { ez_th = min(ez_th, 2) }
		if sp.bif_m == .Localized_Switch {
			r0, _ := region_of(addr, max(sp.n_regions, 64), .Dep_Aware)
			if st.reg_mat[r0] < 16 { ez_th = max(ez_th - 1, 1) } else if st.reg_mat[r0] >= 40 { ez_th = min(ez_th + 1, 5) }
		}
		if sp.ctrl == .Ungated_Network { ez_th = 1 }

		if we < 2 && st.streak[addr] < ez_th { if pb != tb { st.mv.unres += 1 }; continue }

		// A003 cooperative enzyme & competitive veto
		veto := false
		if sp.use_a003_inh {
			if we >= 4 && n_ea >= 2 && st.prob_rev == 0 { ez_th = max(ez_th - 1, 1) }
			if (n_ea >= 3 && st.streak[addr] < ez_th && we <= 4) || (st.streak[addr] <= 1 && we <= 3) { veto = true }
		}

		// Commit/propose helper inline via delta + kind!
		apply_delta :: proc(st: ^Engine_State, sp: ^Spec_V5, delta: u64, kind: u8, t: i64, use_econ: bool, cap_e: i64, cost: i64) -> bool {
			if delta == 0 { return false }
			est_g := i64(pop64(delta & ((st.bel ~ st.ot) & st.om)))
			adm, hld, ro := econ_admit(sp.econ_m, st.energy, cap_e, cost, est_g, st.err_ema, &st.rng)
			st.mv.reg_ops += ro
			if !adm { if hld { st.mv.starve_blk += 1 }; return false }
			st.mv.proposed_mods += 1
			if sp.perm_m != .Direct_Auth && sp.perm_m != .Write_Rollback {
				// Prospective overlay: NO authoritative mutation yet!
				if !st.mslot.active {
					memb_propose(&st.mslot, delta, kind, sp.commit_ttl if sp.commit_ttl > 0 else 16, sp.commit_need if sp.commit_need > 0 else 2)
					st.mslot_cost = cost
					st.mv.speculative_mods += 1
					if use_econ { st.energy -= 1; st.mv.energy_spent += 1 }
					return true
				}
				st.mv.discarded_props += 1
				return false
			}
			// Direct_Auth or Write_Rollback!
			if use_econ { st.energy -= cost; st.mv.energy_spent += cost }
			if sp.perm_m == .Write_Rollback {
				st.prob_active = true; st.prob_bak = st.bel; st.prob_left = 8; st.prob_e = 0; st.prob_ok = 0
				st.mv.speculative_mods += 1
			}
			bef := st.bel; st.bel ~= delta; dm := bef ~ st.bel
			st.mv.auth_mods += 1; st.mv.true_auth_mods += i64(pop64(dm & st.es.true_mask)); st.mv.false_auth_mods += i64(pop64(dm & ~st.es.true_mask))
			if kind == 2 { st.mv.transports += 1; st.perm_locked = true; st.post_tr_e = 0; st.post_tr_ok = 0 }
			st.last_rep = t
			return true
		}

		// PRISMATIC check
		pris_ok := true
		if has_pris && st.wf >= 4 && sp.ctrl != .Ungated_Network {
			pm: [12]u64; pp: [12]u8; pc := 0
			for wi in 0 ..< min(st.wf, 12) { idx := st.wp - 1 - wi; if idx < 0 { idx += wcap }; aa := int(st.win_a[idx]); pm[pc] = u64(1) << uint(aa); pp[pc] = u8((st.ot >> uint(aa)) & 1); pc += 1 }
			contr, _, d_o, a_o := ad_prismatic(pm[:pc], pp[:pc], 64)
			st.mv.donor_calls += 1; st.mv.donor_ops += d_o; st.mv.adapter_ops += a_o
			if contr == 0 && we <= 2 && st.streak[addr] < ez_th { pris_ok = false }
		}
		if has_noe {
			rb := [8]u64{row_mask_of(0),row_mask_of(1),row_mask_of(2),row_mask_of(3),row_mask_of(4),row_mask_of(5),row_mask_of(6),row_mask_of(7)}
			_, d_o, a_o := ad_noesis(rb[:], em, 64); st.mv.donor_calls += 1; st.mv.donor_ops += d_o; st.mv.adapter_ops += a_o
		}

		// Aether recall (direct high-leverage restore!)
		if has_ae && pop64(em) >= 4 {
			ok_r, rt, d_o := ad_aether_recall(&st.cb, st.ot, st.om); st.mv.donor_calls += 1; st.mv.donor_ops += d_o
			if ok_r && rt != st.bel {
				if apply_delta(st, sp, st.bel ~ rt, 3, t, use_econ, cap_e, 4) {
					if sp.perm_m == .Direct_Auth || sp.perm_m == .Write_Rollback {
						st.mv.recalls += 1
						st.om = 0; st.ot = 0; st.wf = 0
					}
					continue
				}
			}
		}

		// Ferryman + Syzygy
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
					if apply_delta(st, sp, st.bel ~ ntbl, 2, t, use_econ, cap_e, 8) {
						if has_ae { d_o, gr := ad_aether_save(&st.cb, ntbl, u32(t), cp); st.mv.donor_ops += d_o; st.mv.repr_growth_b += gr }
						continue
					}
				}
			}
		}
		if !pris_ok { if pb != tb { st.mv.unres += 1 }; continue }

		// Structured YGGDRASIL
		done := false
		if has_ygg && pop64(em) >= 2 {
			a0 := u64(0); a1 := u64(0); fc := 0
			for a in 0 ..< 64 { if ((em >> uint(a)) & 1) != 0 { if fc == 0 { a0 = u64(a) } else { a1 = u64(a) }; fc += 1; if fc >= 2 { break } } }
			_, d_o, a_o := ad_ygg(a0, a1); st.mv.donor_calls += 1; st.mv.donor_ops += d_o; st.mv.adapter_ops += a_o
			cand, gain, ops := best_fiber(st.bel, st.ot, st.om, em); st.mv.adapter_ops += ops
			if gain >= (2 if (!has_pris || sp.ctrl == .Ungated_Network) else 3) {
				if has_ae { d_o2, gr2 := ad_aether_save(&st.cb, st.bel, u32(t), [8]u8{0,1,2,3,4,5,6,7}); st.mv.donor_ops += d_o2; st.mv.repr_growth_b += gr2 }
				if apply_delta(st, sp, st.bel ~ cand, 1, t, use_econ, cap_e, 6) {
					if has_ae { d_o2, gr2 := ad_aether_save(&st.cb, cand, u32(t), [8]u8{0,1,2,3,4,5,6,7}); st.mv.donor_ops += d_o2; st.mv.repr_growth_b += gr2 }
					done = true
				}
			}
		}

		// Local thaw
		if !done && has_thaw && !veto && st.streak[addr] >= ez_th {
			if apply_delta(st, sp, bm, 0, t, use_econ, cap_e, 4) {
				st.streak[addr] = 0; done = true
				if sp.use_a003_inh { st.refract[addr] = t + 8 }
			}
		}
		if !done && pb != tb { st.mv.unres += 1 }
	}
	st.t_next = t_end
	st.mv.shifts_seen = st.es.shifts_cnt
	st.mv.total_state_b = st.mv.persist_state_b + st.mv.temp_state_b + st.mv.repr_growth_b
}

eval_v5 :: proc(sp: ^Spec_V5, g: Env_Genome, seed: u64) -> Metrics_V5 {
	st: Engine_State
	engine_init(&st, sp, g, seed)
	engine_run_range(&st, sp, g.n_ticks)
	return st.mv
}
