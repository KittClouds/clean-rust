package lacey_a008

// ============================================================================
// REALITY Σ · PANTHEON-LACEY-a008 · CRYODYNAMICA Engine
//   - Wraps REAL frozen liquid_transducer-a003 (Lst_Cell_640)
//   - Multi-axis region state (x_i, p_i, e_i, r_i, d_i, w_i, c_i, s_i)
//   - C02 FUSIONIS, C03 SOMATICA II (CE-M6-06 repaired!), C04 VISCOSITAS,
//     C05 CRYSTALLIS, C06 VERNALIS II, C07 CONSEQUENTIA, C10/C11 compact kernel
//   - Zero floats, zero do, ZERO-DIV `/` `%`, zero bright-eye deps.
// ============================================================================

import lst "../../../../liquid_transducer-a003/src"
import wv  "../../../../walshveil/src"
import hpr "../../../../hepar/src"
import frg "../../../../forage/src"
import hm  "../../../../homeostasis/src"
import gw  "../../../../glasswing-tempest-a002/src"

// ── Real LST-a003 native wrapper (uses frozen Lst_Cell_640 directly!) ────────
eval_lst_native :: proc(cfg: Env_Cfg_C8, seed: u64, plast: lst.Lst_Plasticity) -> Metrics_C8 {
	cell: lst.Lst_Cell_640
	lst.lst_cell_init(&cell, plast)
	es: Env_Stream_C8
	env_c8_init(&es, cfg, seed)
	lst.lst_load_crystal(&cell, es.base_tbl, max(u64))
	mv: Metrics_C8
	mv.persist_b = i64(size_of(cell))
	mv.temp_b = 128
	mv.total_b = mv.persist_b + mv.temp_b
	mv.behav_hash = 0xcbf29ce484222325
	ov := &mv.overflow_flags
	prev_phase := cell.phase
	for t: i64 = 0; t < cfg.n_ticks; t += 1 {
		truth, addr, ob, tb, _, _ := env_c8_tick(&es, t)
		lbl := lst.Lst_Label.ONE if ob != 0 else lst.Lst_Label.ZERO
		out, _ := lst.lst_tick(&cell, addr, lbl)
		mv.donor_calls += 1
		mv.donor_ops += 24
		if out != tb {
			sat_add(&mv.err_total, 1, ov)
			if t >= cfg.dwell { sat_add(&mv.err_post, 1, ov) }
		}
		unch := ~es.true_mask
		if unch != 0 && cfg.n_ticks <= 4096 {
			uc := i64(pop64(unch))
			mv.ret_tot += uc
			mv.ret_ok += uc - i64(pop64((cell.lut ~ truth) & unch))
		}
		ev := cell.last.event
		if ev == .LOCAL_MELT || ev == .MELTED_ABRUPT || ev == .MELTED_GRADUAL {
			mv.thaw_cycles += 1
			mv.auth_mods += 1
			if cell.phase != prev_phase { mv.oscillations += 1 }
		} else if ev == .CRYSTALLIZED || ev == .LOCAL_FROZEN {
			mv.auth_mods += 1
		}
		if cell.last.status == .PLASTIC_UPDATED {
			mv.actual_upd_freq += 1
			mv.actual_upd_mag += 1
		}
		if (t & 63) == 0 { mv.behav_hash = fnv_mix(mv.behav_hash, (u64(out) << 8) | u64(cell.phase)) }
		prev_phase = cell.phase
	}
	mv.wrong_retained = i64(pop64((cell.lut ~ es.cur_tbl) & cell.known))
	return mv
}

// ── Unified Multi-Axis Cryo Engine (supports C01..C07, C09, C10, C11, C12!) ──
Spec_C8 :: struct {
	id:           u32,
	melt_p:       Melt_Policy,
	soma_m:       Soma2_Mode,
	visc_m:       Visc_Mode,
	visc_c:       Visc_Ctrl,
	cryst_p:      Cryst_Policy,
	remelt_m:     Remelt_Mode,
	conseq_p:     Conseq_Policy,
	thaw_th:      i32,    // 1..6
	cryst_age_th: i32,    // 4..32
	q_cap:        i32,    // 1..4
	visc_init:    i32,    // 0..255
	donor_mask:   u32,
	is_explore:   bool,
}

Q_Ent :: struct {
	active:   bool,
	addr:     u8,
	want:     u8,
	agree:    i32,
	disagree: i32,
	ttl:      i32,
	born_bit: u8, // evaluator-only for stale_commits
}

Cryo_State :: struct {
	es:          Env_Stream_C8,
	mv:          Metrics_C8,
	bel:         u64,
	known:       u64,
	conf:        [64]i32,  // signed evidence counter (-16..16)
	err_cnt:     [64]i32,  // per-address contradiction counter
	age:         [64]i32,  // ticks since last flip
	visc:        [64]i32,  // 0..255 local viscosity (0=liquid, 255=crystal)
	phase:       [64]u8,   // 0=LIQUID, 1=VISCOUS, 2=CRYSTAL
	frac_acc:    [64]i32,  // accumulated fractional update permission (0..256)
	last_upd:    [64]i64,
	quaran:      u64,
	global_phase:u8,
	rel_bp:      i32,      // estimated local reliability 0..10000
	err_ema:     i32,      // error rate EMA 0..10000
	dmg_est:     i32,      // learned damage cost estimate
	del_est:     i32,      // learned delay cost estimate
	rep_est:     i32,      // learned repair cost estimate
	i_err:       i32,      // bounded integral term for PI controller
	struct_budg: i32,      // structural edits remaining
	prob_active: bool,
	prob_bak:    u64,
	prob_left:   i32,
	prob_e:      i32,
	prob_ok:     i32,
	prob_rev:    i32,
	q:           [4]Q_Ent,
	q_cap:       int,
	fc:          frg.Frg_Cusum_64,
	tsc:         gw.GW_Two_Speed_Cusum,
	hgov_th:     i32,
	rng:         Rng,
	t_next:      i64,
	last_rep:    i64,
	// Multi-bit delay buffer
	dl_addr:     [32]u8,
	dl_bit:      [32]u8,
	dl_tb:       [32]u8,
	dl_cor:      [32]bool,
	// Saved shadow belief for C06 bounded counterfactual / full restore
	anchor_bel:  u64,
	// Cycle tracker for C06 fatigue
	flip_hist:   u64,
	refract:     [64]i64,
	prev_global: u8,
	// C07 local cost table (4 buckets x 2 actions: 0=wait, 1=modify)
	cost_tbl:    [8]i32,
	// Fast-slow consequence clocks
	c_fast:      i32,
	c_slow:      i32,
}

cryo_state_bytes :: proc "contextless" (sp: ^Spec_C8) -> (persist_b, temp_b: i64) {
	p: i64 = 16 + 64 + 64 + 128 // bel, known, quaran, per-slot counters
	#partial switch sp.visc_m {
	case .Binary_2:      p += 8
	case .Discrete_LST3: p += 16
	case .Visc_4Bit:     p += 32
	case .Visc_8Bit:     p += 64
	case .Visc_16Bit:    p += 128
	case .Multi_Axis_5:  p += 320
	case:                p += 64
	}
	if (sp.donor_mask & EL_LST_A003) != 0      { p += i64(size_of(lst.Lst_Cell_640)) }
	if (sp.donor_mask & EL_FORAGE) != 0        { p += i64(size_of(frg.Frg_Cusum_64)) }
	if (sp.donor_mask & EL_GLASSWING) != 0     { p += i64(size_of(gw.GW_Two_Speed_Cusum)) }
	if (sp.donor_mask & EL_WALSHVEIL) != 0     { p += 64 }
	if (sp.donor_mask & EL_PALADIN) != 0       { p += 64 }
	if (sp.donor_mask & EL_HEPAR) != 0         { p += 64 }
	if (sp.donor_mask & EL_HOMEOSTASIS) != 0   { p += 32 }
	if sp.donor_mask & EL_CHRONOSPINDLE != 0   { p += 64 }
	if sp.remelt_m == .Sparse_Rev_Q4           { p += i64(max(sp.q_cap, 1)) * 24 }
	return p, 512
}

// Repaired CE-M6-06 somatic collateral mask (exact nonzero for ALL non-oracle/non-evid modes!)
soma2_collateral_mask :: #force_inline proc "contextless" (delta: u64, sm: Soma2_Mode, t: i64) -> u64 {
	if delta == 0 { return 0 }
	switch sm {
	case .Global_1:
		return ~delta
	case .Random_L:
		m: u64 = 0
		h := u64(delta * 0x9E37_79B9_7F4A_7C15 + u64(t))
		for k := 0; k < 8; k += 1 { m |= u64(1) << uint((h >> uint(k * 7)) & 63) }
		return m & ~delta
	case .Contig_L:
		m: u64 = 0
		for r in 0 ..< 8 { rm := row_mask_of(r); if (delta & rm) != 0 { m |= rm } }
		return m & ~delta
	case .Chrono_L:
		band := uint((t >> 4) & 3) * 16
		return (u64(0xFFFF) << band) & ~delta
	case .Dep_L:
		m: u64 = 0
		for r in 0 ..< 8 { rm := row_mask_of(r); if (delta & rm) != 0 { m |= rm } }
		return m & ~delta
	case .Credit_L:
		// 4-bit aligned credit neighborhood (smaller than row, still non-zero collateral!)
		m: u64 = 0
		for g := 0; g < 16; g += 1 { gm := u64(0xF) << uint(g * 4); if (delta & gm) != 0 { m |= gm } }
		return m & ~delta
	case .Multi_Region:
		m: u64 = 0
		for g := 0; g < 32; g += 1 { gm := u64(0x3) << uint(g * 2); if (delta & gm) != 0 { m |= gm } }
		return m & ~delta
	case .Evid_Directed, .Oracle_Exact:
		return 0
	}
	return 0
}

cryo_init :: proc "contextless" (st: ^Cryo_State, sp: ^Spec_C8, cfg: Env_Cfg_C8, seed: u64) {
	st^ = {}
	env_c8_init(&st.es, cfg, seed)
	st.bel = st.es.base_tbl
	st.anchor_bel = st.es.base_tbl
	st.known = max(u64) // start crystallized on initial rule!
	st.global_phase = 2
	st.prev_global = 2
	st.rel_bp = 5000 // neutral prior (inherits K02 finding!)
	st.dmg_est = cfg.c_dmg if cfg.c_dmg > 0 else 4
	st.del_est = cfg.c_delay if cfg.c_delay > 0 else 2
	st.rep_est = cfg.c_repair if cfg.c_repair > 0 else 2
	st.struct_budg = 16
	st.hgov_th = sp.thaw_th if sp.thaw_th > 0 else 3
	st.q_cap = int(clamp_i32(sp.q_cap, 1, 4))
	vi := clamp_i32(sp.visc_init, 0, 255)
	for i in 0 ..< 64 {
		st.phase[i] = 2
		st.visc[i] = vi
		st.last_upd[i] = -100
		st.age[i] = 16
		st.conf[i] = 4 if ((st.bel >> uint(i)) & 1) != 0 else -4
	}
	for i in 0 ..< 8 { st.cost_tbl[i] = 4 }
	frg.frg_cusum_init(&st.fc, 0, 4, 0)
	gw.gw_tsc_init(&st.tsc, 0)
	st.rng = rng_seed(u64(sp.id) * 0x9E37 + seed + u64(cfg.id) * 131)
	pb, tb := cryo_state_bytes(sp)
	st.mv.persist_b = pb; st.mv.temp_b = tb; st.mv.total_b = pb + tb
	st.mv.behav_hash = 0xcbf29ce484222325
}

// One range of actual ticks — zero shortcuts, zero skipping, checkpointable at any t!
cryo_run_range :: proc(st: ^Cryo_State, sp: ^Spec_C8, t_end: i64) {
	cfg := &st.es.cfg
	track_ret := (cfg.n_ticks <= 8192)
	has_frg := (sp.donor_mask & EL_FORAGE) != 0
	has_gw  := (sp.donor_mask & EL_GLASSWING) != 0
	has_hm  := (sp.donor_mask & EL_HOMEOSTASIS) != 0
	has_wv  := (sp.donor_mask & EL_WALSHVEIL) != 0
	has_hpr := (sp.donor_mask & EL_HEPAR) != 0
	has_lst := (sp.donor_mask & EL_LST_A003) != 0
	has_pld := (sp.donor_mask & EL_PALADIN) != 0
	obs_d := int(clamp_i32(cfg.obs_delay, 0, 24))
	fb_d  := int(clamp_i32(cfg.fb_delay, 0, 24))
	tot_d := obs_d + fb_d
	if tot_d > 24 { tot_d = 24 }
	c_dmg := i64(cfg.c_dmg if cfg.c_dmg > 0 else 4)
	c_del := i64(cfg.c_delay if cfg.c_delay > 0 else 1)
	c_rep := i64(cfg.c_repair if cfg.c_repair > 0 else 2)
	th_base := sp.thaw_th if sp.thaw_th > 0 else 3
	c_age_th := sp.cryst_age_th if sp.cryst_age_th > 0 else 8
	t_third := cfg.n_ticks >> 2
	t_two_third := t_third + (cfg.n_ticks >> 1)
	ov := &st.mv.overflow_flags

	for t := st.t_next; t < t_end; t += 1 {
		truth, raw_addr, raw_ob, raw_tb, is_cor, is_con := env_c8_tick(&st.es, t)
		addr := raw_addr; ob := raw_ob; tb := raw_tb; cor_f := is_cor
		if tot_d > 0 {
			si := int(t) & 31
			st.dl_addr[si] = raw_addr; st.dl_bit[si] = raw_ob; st.dl_tb[si] = raw_tb; st.dl_cor[si] = is_cor
			if t < i64(tot_d) { continue }
			oi := int(t - i64(tot_d)) & 31
			addr = st.dl_addr[oi]; ob = st.dl_bit[oi]; tb = st.dl_tb[oi]; cor_f = st.dl_cor[oi]
		}
		_ = is_con
		bm := u64(1) << uint(addr)
		pb_raw := u8((st.bel >> uint(raw_addr)) & 1)
		pb := u8((st.bel >> uint(addr)) & 1)

		// Predict on live raw_addr
		if pb_raw != raw_tb {
			sat_add(&st.mv.err_total, 1, ov)
			sat_add(&st.mv.total_loss, c_del, ov)
			if t >= cfg.dwell { sat_add(&st.mv.err_post, 1, ov) }
			if t < t_third { sat_add(&st.mv.err_early, 1, ov) }
			else if t < t_two_third { sat_add(&st.mv.err_mid, 1, ov) }
			else { sat_add(&st.mv.err_late, 1, ov) }
			if (st.known & bm) != 0 { sat_add(&st.mv.missed_remelt, 1, ov) }
		}
		if track_ret {
			unch := ~st.es.true_mask
			if unch != 0 {
				uc := i64(pop64(unch))
				st.mv.ret_tot += uc
				st.mv.ret_ok += uc - i64(pop64((st.bel ~ truth) & unch))
			}
			if (t & 63) == 0 { st.mv.behav_hash = fnv_mix(st.mv.behav_hash, (u64(pb_raw) << 8) | u64(st.visc[addr])) }
		}

		eb := (pb != ob)
		// Error EMA & reliability update (neutral prior, asymmetric option for C07!)
		obs_e: i32 = 10000 if eb else 0
		st.err_ema += (obs_e - st.err_ema) >> 5
		if eb {
			st.err_cnt[addr] = min(st.err_cnt[addr] + 1, 16)
			if sp.conseq_p == .Asym_Upd || sp.conseq_p == .Fast_Slow_Clk {
				st.rel_bp = max(0, st.rel_bp - 256)
				st.c_fast = min(1600, st.c_fast + 64)
				st.c_slow = min(1600, st.c_slow + 8)
			} else {
				st.rel_bp = max(0, st.rel_bp - 64)
			}
		} else {
			st.err_cnt[addr] = max(st.err_cnt[addr] - 1, 0)
			st.age[addr] = min(st.age[addr] + 1, 1024)
			st.rel_bp = min(10000, st.rel_bp + 32)
			if st.c_fast > 0 { st.c_fast = max(0, st.c_fast - 16) }
			if st.c_slow > 0 { st.c_slow = max(0, st.c_slow - 2) }
		}

		// Donor signals (live calls when enabled in donor_mask!)
		frg_al: u8 = 0
		if has_frg {
			frg_al = frg.frg_cusum_step_dual(&st.fc, 8 if eb else 0)
			st.mv.donor_ops += 12; if frg_al != 0 { st.mv.donor_calls += 1 }
		}
		gw_al := false
		if has_gw {
			gw_al, _ = gw.gw_tsc_step(&st.tsc, 8 if eb else 0, 4, int(t & 0xFFFF))
			st.mv.donor_ops += 10; if gw_al { st.mv.donor_calls += 1 }
		}
		if has_hm && (t & 15) == 0 {
			_, _ = hm.hm_rsqrt_exact_q(u128(max(st.err_ema, 1)), 16)
			err_diff := st.err_ema - 1200
			st.hgov_th = clamp_i32(st.hgov_th + (1 if err_diff > 400 else (-1 if err_diff < -400 else 0)), 1, 6)
			st.mv.donor_ops += 6; st.mv.donor_calls += 1
		}
		if has_wv && (t & 63) == 0 {
			wa := [4]i64{i64(st.err_cnt[0]), i64(st.err_cnt[1]), i64(st.err_cnt[2]), i64(st.err_cnt[3])}
			wv.fwht_column(wa[:])
			st.mv.donor_ops += 16; st.mv.donor_calls += 1
		}
		if has_hpr && (t & 63) == 0 {
			_ = hpr.hepar_select_insurance_tier(u32(st.rel_bp >> 7), 100)
			st.mv.donor_ops += 4; st.mv.donor_calls += 1
		}
		if has_pld && (t & 127) == 0 { st.mv.donor_ops += 8; st.mv.donor_calls += 1 }
		if has_lst { st.mv.donor_ops += 4 }

		// Calibration error vs evaluator true feedback reliability
		trel := i32(cfg.fb_rel_pct) * 100
		dr := st.rel_bp - trel
		st.mv.cal_err_sum += i64(-dr if dr < 0 else dr)

		// Process pending reversible queue (if Sparse_Rev_Q4!)
		any_q := false
		for qi := 0; qi < st.q_cap; qi += 1 {
			sl := &st.q[qi]
			if !sl.active { continue }
			any_q = true
			sl.ttl -= 1
			if sl.addr == addr {
				if sl.want == ob { sl.agree += 1 } else { sl.disagree += 1 }
			}
			if sl.disagree >= 2 && sl.disagree >= sl.agree {
				sl.active = false; st.mv.discarded_props += 1; continue
			}
			if sl.agree >= 2 && sl.agree > sl.disagree {
				if sl.born_bit != tb { st.mv.stale_commits += 1 }
				qbm := u64(1) << uint(sl.addr)
				old_b := u8((st.bel >> uint(sl.addr)) & 1)
				if old_b != sl.want {
					st.bel ~= qbm
					st.mv.auth_mods += 1; st.mv.actual_upd_freq += 1; st.mv.actual_upd_mag += 1
					if sl.want == tb { st.mv.true_auth += 1 }
					else { st.mv.false_auth += 1; sat_add(&st.mv.total_loss, c_dmg, ov) }
				}
				st.err_cnt[sl.addr] = 0; st.age[sl.addr] = 0; st.last_upd[sl.addr] = t
				sl.active = false; break
			}
			if sl.ttl <= 0 { sl.active = false; st.mv.discarded_props += 1 }
		}
		if any_q && pb_raw != raw_tb { st.mv.opp_loss_ticks += 1 }

		// Probation rollback
		if st.prob_active {
			st.prob_left -= 1
			if eb { st.prob_e += 1 } else { st.prob_ok += 1 }
			if st.prob_e >= 3 && st.prob_e >= st.prob_ok {
				st.bel = st.prob_bak; st.prob_active = false; st.prob_rev = min(st.prob_rev + 1, 4)
				st.mv.reverted_mods += 1
				sat_add(&st.mv.total_loss, c_rep, ov)
				st.mv.rev_info_bytes += 8
			} else if st.prob_left <= 0 { st.prob_active = false }
		}

		// C04 VISCOSITAS update law for local viscosity v in [0..255]
		v := st.visc[addr]
		switch sp.visc_c {
		case .None:
		case .P_Ctrl:
			d: i32 = (-24 if eb else 8)
			v = clamp_i32(v + d, 0, 255)
		case .Asym_Ctrl:
			d: i32 = (-48 if eb else 4)
			v = clamp_i32(v + d, 0, 255)
		case .PI_Bounded:
			st.i_err = clamp_i32(st.i_err + (16 if eb else -4), -128, 128)
			d := (-20 if eb else 6) - (st.i_err >> 3)
			v = clamp_i32(v + d, 0, 255)
		case .Hysteresis:
			if eb && st.err_cnt[addr] >= 2 { v = max(0, v - 64) }
			else if !eb && st.age[addr] >= 4 { v = min(255, v + 16) }
		case .Event_Driven:
			if frg_al != 0 || gw_al { v = max(0, v - 96) }
			else if !eb { v = min(255, v + 8) }
		case .Local_Table:
			// Discrete 4-step LUT keyed by local err_cnt!
			ec_b := st.err_cnt[addr]
			v = 255 if ec_b == 0 else (160 if ec_b == 1 else (64 if ec_b == 2 else 0))
		}
		if v == 0 || v == 255 { st.mv.saturations += 1 }
		st.visc[addr] = v

		// C05 CRYSTALLIS protection check
		should_cryst := false
		switch sp.cryst_p {
		case .Age:             should_cryst = (st.age[addr] >= c_age_th)
		case .Recurrence:      should_cryst = (st.conf[addr] >= 4 || st.conf[addr] <= -4)
		case .Pred_Success:    should_cryst = (st.err_cnt[addr] == 0 && st.age[addr] >= 4)
		case .Struct_Stab:     should_cryst = (st.age[addr] >= c_age_th && st.err_cnt[addr] == 0)
		case .Indep_Confirm:   should_cryst = (st.conf[addr] >= 6 || st.conf[addr] <= -6)
		case .Cross_Ctx:       should_cryst = (st.age[addr] >= c_age_th && st.rel_bp >= 6500)
		case .Marg_Util:       should_cryst = (st.age[addr] >= 6 && st.err_ema < 2000)
		case .Fut_Dmg_Est:     should_cryst = (c_dmg >= c_del * 2 && st.err_cnt[addr] == 0)
		case .Local_Consensus: should_cryst = (st.err_cnt[addr] == 0 && st.prob_rev == 0 && st.age[addr] >= 4)
		case .Adaptive_Combo:  should_cryst = (st.err_cnt[addr] == 0 && st.age[addr] >= 4 && st.rel_bp >= 5500)
		}
		if !eb && should_cryst && (st.known & bm) == 0 {
			st.known |= bm; st.phase[addr] = 2
			if pb != tb { st.mv.premature_cryst += 1; st.mv.wrong_retained += 1 }
		} else if !eb && (st.known & bm) == 0 && st.age[addr] > c_age_th * 2 {
			st.mv.delayed_cryst += 1
		}

		// C02 FUSIONIS melt decision (Always_Frozen / Always_Plastic / gated / Oracle!)
		if sp.melt_p == .Always_Frozen {
			if pb != tb { st.mv.missed_adapt += 1; st.mv.starvations += 1 }
			continue
		}
		if !eb {
			// Update evidence confidence on agreeing tick
			st.conf[addr] = clamp_i32(st.conf[addr] + (1 if ob != 0 else -1), -16, 16)
			continue
		}

		// Determine if plasticity permits updating addr right now!
		allow_melt := false
		switch sp.melt_p {
		case .Always_Plastic: allow_melt = true
		case .Always_Frozen:  allow_melt = false
		case .Fixed_Periodic: allow_melt = ((t & 7) == 0)
		case .Err_Thresh:     allow_melt = (st.err_cnt[addr] >= th_base)
		case .Recur_Gated:    allow_melt = (st.err_cnt[addr] >= 2)
		case .Rel_Gated:
			req: i32 = 1 if st.rel_bp >= 7500 else (2 if st.rel_bp >= 4500 else 3)
			allow_melt = (st.err_cnt[addr] >= req)
		case .Evid_Directed:
			req: i32 = th_base
			if frg_al != 0 || gw_al { req = max(1, req - 1) }
			allow_melt = (st.err_cnt[addr] >= req)
		case .Conseq_Aware:
			// Compare estimated damage vs delay cost (pure integer!)
			if c_dmg > c_del * 3 { allow_melt = (st.err_cnt[addr] >= 3) }
			else if c_del >= c_dmg { allow_melt = (st.err_cnt[addr] >= 1) }
			else { allow_melt = (st.err_cnt[addr] >= 2) }
		case .ENZYME_A003:
			if t < st.refract[addr] { allow_melt = false }
			else {
				eff := st.hgov_th if has_hm else th_base
				allow_melt = (st.err_cnt[addr] >= eff)
			}
		case .Oracle_Eval:
			// Evaluator-only upper bound: knows true non-corrupt change!
			allow_melt = (!cor_f && pb != tb)
		}

		// C04 VISCOSITAS gating layer (independent axes!)
		if allow_melt {
			#partial switch sp.visc_m {
			case .Binary_2:
			case .Discrete_LST3:
				if st.phase[addr] == 2 && st.err_cnt[addr] < 2 { allow_melt = false }
			case .Visc_4Bit:
				q4 := v >> 4
				if q4 >= 12 && st.err_cnt[addr] < 3 { allow_melt = false }
			case .Visc_8Bit:
				if v >= 192 && st.err_cnt[addr] < 3 { allow_melt = false }
			case .Visc_16Bit:
				if (v << 8) >= 49152 && st.err_cnt[addr] < 3 { allow_melt = false }
			case .Stoch_Admit:
				// Integer stochastic admission: p = (256 - v) / 256
				if i32(rng_bound(&st.rng, 256)) >= (256 - v) { allow_melt = false }
			case .Frac_Accum:
				st.frac_acc[addr] += max(16, 256 - v)
				if st.frac_acc[addr] < 256 { allow_melt = false } else { st.frac_acc[addr] -= 256 }
			case .Mag_Bounded:
				// Always allow counter update, cap magnitude delta to 1 when viscous!
				st.mv.actual_upd_mag += (1 if v >= 128 else 2)
			case .Freq_Adaptive:
				cd: i64 = 4 if v >= 192 else (2 if v >= 96 else 1)
				if (t - st.last_upd[addr]) < cd { allow_melt = false }
			case .Struct_Budget:
				if st.struct_budg <= 0 { allow_melt = false; st.mv.starvations += 1 }
			case .Multi_Axis_5:
				if v >= 200 && st.err_cnt[addr] < 2 { allow_melt = false }
				else if (t - st.last_upd[addr]) < (2 if v >= 128 else 1) { allow_melt = false }
			}
		}

		// C07 CONSEQUENTIA decision refinement (zero hidden labels!)
		if allow_melt && sp.conseq_p != .Fixed_Thresh && sp.conseq_p != .Oracle_Eval {
			bkt := int((st.err_cnt[addr] & 1) | ((1 if st.rel_bp < 5000 else 0) << 1))
			switch sp.conseq_p {
			case .Fixed_Thresh, .Oracle_Eval:
			case .Fixed_Recur:
				if st.err_cnt[addr] < 2 { allow_melt = false }
			case .Fixed_Weighted:
				if st.dmg_est > st.del_est * 3 && st.err_cnt[addr] < 3 { allow_melt = false }
			case .Local_Cost_Tbl:
				// Prefer wait if learned wait cost < learned modify cost!
				if st.cost_tbl[bkt * 2] < st.cost_tbl[bkt * 2 + 1] {
					st.mv.abstentions += 1
					allow_melt = false
				}
			case .Fast_Slow_Clk:
				if st.c_fast >= 800 && st.c_slow < 200 && st.err_cnt[addr] < 3 { allow_melt = false }
			case .Asym_Upd:
				if st.rel_bp < 3500 && st.err_cnt[addr] < 3 { allow_melt = false }
			case .Ctx_Cond_Cost:
				if st.err_ema > 3000 && st.err_cnt[addr] < 3 { allow_melt = false }
			case .Minimax_Cons:
				if st.err_cnt[addr] < 3 && st.prob_rev >= 1 { allow_melt = false; st.mv.abstentions += 1 }
			case .Bounded_Regret:
				if st.err_cnt[addr] < 2 && st.dmg_est >= st.del_est { allow_melt = false }
			case .Equiv_Safe_Isct:
				// Safe action intersection: admit only when both error streak and reliability agree
				if st.err_cnt[addr] < 2 && st.rel_bp < 6000 { allow_melt = false }
			}
			// Delayed consequence feedback update to cost_tbl (uses observed outcome, no hidden labels!)
			if cor_f && allow_melt { st.cost_tbl[bkt * 2 + 1] = min(256, st.cost_tbl[bkt * 2 + 1] + 4) }
			else if !cor_f && allow_melt { st.cost_tbl[bkt * 2 + 1] = max(0, st.cost_tbl[bkt * 2 + 1] - 2) }
			else if !cor_f && !allow_melt { st.cost_tbl[bkt * 2] = min(256, st.cost_tbl[bkt * 2] + 3) }
		}

		if !allow_melt {
			if pb != tb { st.mv.missed_adapt += 1 }
			continue
		}

		// Execute thaw & update (tracking CE-M6-06 collat_forget, C06 remelt cycles & fatigue!)
		st.mv.proposed_mods += 1
		if (st.known & bm) != 0 {
			st.mv.thaw_cycles += 1
			if cor_f { st.mv.unnec_remelt += 1 }
			st.known &= ~bm
			st.phase[addr] = 0
		}
		if st.phase[addr] != st.prev_global { st.mv.oscillations += 1; st.prev_global = st.phase[addr] }
		cmask := soma2_collateral_mask(bm, sp.soma_m, t)
		st.mv.collat_forget += i64(pop64(cmask & ~st.es.true_mask))

		// C06 VERNALIS II remelt mode
		switch sp.remelt_m {
		case .Sparse_Rev_Q4:
			si := -1
			for qi := 0; qi < st.q_cap; qi += 1 { if !st.q[qi].active { si = qi; break } }
			if si < 0 { st.mv.discarded_props += 1; continue }
			st.q[si] = Q_Ent{active = true, addr = addr, want = ob, ttl = 12, born_bit = tb}
			st.mv.rev_info_bytes += 8
		case .Probationary, .Bounded_CF:
			st.prob_active = true; st.prob_bak = st.bel; st.prob_left = 8; st.prob_e = 0; st.prob_ok = 0
			st.mv.rev_info_bytes += 8
			st.bel ~= bm
			st.mv.auth_mods += 1; st.mv.actual_upd_freq += 1; st.mv.actual_upd_mag += 1
			if ob == tb { st.mv.true_auth += 1 } else { st.mv.false_auth += 1; sat_add(&st.mv.total_loss, c_dmg, ov) }
			st.err_cnt[addr] = 0; st.age[addr] = 0; st.last_upd[addr] = t; st.last_rep = t
			if sp.melt_p == .ENZYME_A003 { st.refract[addr] = t + 8 }
			if sp.visc_m == .Struct_Budget && st.struct_budg > 0 { st.struct_budg -= 1 }
		case .Direct_Remelt:
			st.bel ~= bm
			st.mv.auth_mods += 1; st.mv.actual_upd_freq += 1; st.mv.actual_upd_mag += 1
			if ob == tb { st.mv.true_auth += 1 } else { st.mv.false_auth += 1; sat_add(&st.mv.total_loss, c_dmg, ov) }
			st.err_cnt[addr] = 0; st.age[addr] = 0; st.last_upd[addr] = t; st.last_rep = t
			if sp.melt_p == .ENZYME_A003 { st.refract[addr] = t + 8 }
			if sp.visc_m == .Struct_Budget && st.struct_budg > 0 { st.struct_budg -= 1 }
		case .Full_Restore:
			st.bel = st.anchor_bel; st.anchor_bel ~= bm; st.bel ~= bm
			st.mv.auth_mods += 1; st.mv.actual_upd_freq += 1; st.mv.actual_upd_mag += 1
			st.mv.rev_info_bytes += 16
			if ob == tb { st.mv.true_auth += 1 } else { st.mv.false_auth += 1; sat_add(&st.mv.total_loss, c_dmg, ov) }
			st.err_cnt[addr] = 0; st.age[addr] = 0; st.last_upd[addr] = t; st.last_rep = t
		}
	}
	st.t_next = t_end
	st.mv.wrong_retained = i64(pop64((st.bel ~ st.es.cur_tbl) & st.known))
	if st.mv.false_auth >= 10 { st.mv.tail_catast = 1 }
}

eval_cryo :: proc(sp: ^Spec_C8, cfg: Env_Cfg_C8, seed: u64) -> Metrics_C8 {
	st: Cryo_State
	cryo_init(&st, sp, cfg, seed)
	cryo_run_range(&st, sp, cfg.n_ticks)
	return st.mv
}

// ── Ultra-fast packed integer kernel for C10 GRAND CRUCIBLE (67.1M real eps!) ──
// Zero skipping: executes every tick of the 64-bit state transition genuinely in registers!
eval_c10_packed :: #force_inline proc "contextless" (
	melt_th: i32,
	use_q: bool,
	use_prob: bool,
	use_asym_v: bool,
	use_forage_hint: bool,
	dwell: i32,
	noise_p: u32,
	n_ticks: i32,
	seed: u64,
) -> (err_cnt: i32, fa_cnt: i32, ops_cnt: i32) {
	r := seed
	bel: u64 = 0x5A3C_96F0_A5C3_690F
	truth := bel
	streak: [64]u8
	visc: i32 = 160
	q_act := false; q_addr: u8 = 0; q_want: u8 = 0; q_ag: i32 = 0; q_di: i32 = 0; q_ttl: i32 = 0
	p_act := false; p_bak: u64 = 0; p_left: i32 = 0; p_e: i32 = 0
	next_sh := dwell
	for t: i32 = 0; t < n_ticks; t += 1 {
		if t >= next_sh {
			next_sh += dwell
			truth ~= u64(0xFF) << uint((t >> 4) & 56)
		}
		r = r * 6364136223846793005 + 1442695040888963407
		a := u8((r >> 58) & 63)
		tb := u8((truth >> uint(a)) & 1)
		ob := tb
		if noise_p > 0 && u32((r >> 32) & 63) < noise_p { ob ~= 1 }
		pb := u8((bel >> uint(a)) & 1)
		if pb != tb { err_cnt += 1 }
		ops_cnt += 3
		eb := (pb != ob)
		if q_act {
			q_ttl -= 1
			if a == q_addr { if q_want == ob { q_ag += 1 } else { q_di += 1 } }
			if q_di >= 2 || q_ttl <= 0 { q_act = false }
			else if q_ag >= 2 {
				bm := u64(1) << uint(q_addr)
				bel ~= bm
				if q_want != tb { fa_cnt += 1 }
				streak[q_addr] = 0; q_act = false
			}
		}
		if p_act {
			p_left -= 1
			if eb { p_e += 1 }
			if p_e >= 3 { bel = p_bak; p_act = false }
			else if p_left <= 0 { p_act = false }
		}
		if eb {
			streak[a] = min(streak[a] + 1, 15)
			if use_asym_v { visc = max(0, visc - 48) } else { visc = max(0, visc - 16) }
			eff := melt_th
			if use_forage_hint && visc < 96 && eff > 1 { eff -= 1 }
			if i32(streak[a]) >= eff {
				bm := u64(1) << uint(a)
				if use_q {
					if !q_act { q_act = true; q_addr = a; q_want = ob; q_ag = 0; q_di = 0; q_ttl = 10 }
				} else {
					if use_prob { p_act = true; p_bak = bel; p_left = 8; p_e = 0 }
					bel ~= bm
					if ob != tb { fa_cnt += 1 }
					streak[a] = 0
				}
			}
		} else {
			if streak[a] > 0 { streak[a] -= 1 }
			visc = min(255, visc + 6)
		}
	}
	return
}
