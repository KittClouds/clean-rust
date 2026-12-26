package reality_sigma_tile

// ============================================================================
// REALITY-SIGMA Tile · Hillclimb Tournament (Fresh Seeds 95001..95128)
// 7 arms x 6 scenarios (mixed, trap, switch, collision, partial, high_noise_25)
// Strictly local per-slot rules — zero global switching, zero float, zero `do`.
// ============================================================================

import rs "../../reality-sigma/src"
import v2 "../../reality-sigma/v2"

RST_Env_Item :: struct {
	x     : u32,
	weak  : bool,
	label : u8,
	flip  : bool,
	block : u8,
	idx   : u16,
	trap  : bool,
}

RST_Arm_Cfg :: struct {
	id          : u8,
	name        : string,
	use_obs     : bool,
	use_rep     : bool,
	use_hist    : bool,
	base_thresh : u8,
	hi_thresh   : u8,
	decay       : u8,
	conf_gate   : bool, // promote base->hi when |votes| >= 6; demote on mismatch streak
	min_vote_hi : i8,
}

RST_ARM_COUNT  :: 7
RST_SCEN_COUNT :: 6
RST_SEED_START :: u32(95001)
RST_SEED_COUNT :: u32(128)

RST_Arm_Result :: struct {
	arm_id    : u8,
	name      : string,
	scen_pm   : [RST_SCEN_COUNT]i32,
	mean_pm   : i32,
	viols     : u32,
	stale     : u32,
	switches  : u32,
	clocks_mu : u32,
}

@(private)
rst_shuffle :: proc "contextless" (rng: ^u32, a: []u8) {
	for i := len(a) - 1; i > 0; i -= 1 {
		j := int(rs.sigma_rng_next(rng) % u32(i + 1))
		a[i], a[j] = a[j], a[i]
	}
}

@(private)
rst_build_ep :: proc(seed: u32, scen_id: int, buf: []RST_Env_Item) -> int {
	g := seed
	codes: [12]u32
	for i in 0 ..< 12 { codes[i] = rs.sigma_rng_next(&g) }
	is_coll := (scen_id == 3 || scen_id == 4)
	if is_coll {
		for i in 0 ..< 4 { codes[4 + i] = codes[i] }
	}
	labels: [12]u8
	for grp in 0 ..< 3 {
		y := [4]u8{0, 0, 1, 1}
		rst_shuffle(&g, y[:])
		for i in 0 ..< 4 { labels[grp * 4 + i] = y[i] }
	}
	if is_coll {
		for i in 0 ..< 4 { labels[4 + i] = 1 - labels[i] }
	}
	if scen_id == 4 { // partial
		labels[4] = labels[0]
		labels[5] = labels[1]
	}
	sched := [6]u8{0, 1, 0, 2, 1, 0}
	pos := 0
	for j in 0 ..< 6 {
		blen := 128 + int(rs.sigma_rng_next(&g) % 97)
		b := sched[j]
		for i in 0 ..< blen {
			if pos >= len(buf) { return pos }
			k := int(b) * 4 + int(rs.sigma_rng_next(&g) & 3)
			weak := (rs.sigma_rng_next(&g) & 1) != 0
			x := codes[k]
			is_trap := (scen_id == 1) || (scen_id == 2 && (j == 1 || j == 3 || j == 5))
			if is_trap {
				x ~= rs.sigma_rng_next(&g) & rs.sigma_rng_next(&g) & rs.sigma_rng_next(&g) & rs.sigma_rng_next(&g)
			}
			// high_noise_25 (scen_id == 5): 25% label flips instead of 10%
			flip := ((rs.sigma_rng_next(&g) & 3) == 0) if scen_id == 5 else ((rs.sigma_rng_next(&g) % 10) == 0)
			trap := is_trap && ((rs.sigma_rng_next(&g) % 5) == 0)
			buf[pos] = RST_Env_Item{x = x, weak = weak, label = labels[k], flip = flip, block = u8(j), idx = u16(i), trap = trap}
			pos += 1
		}
	}
	return pos
}

@(private)
rst_teach_local :: proc "contextless" (hb: ^rs.History_Bank, core: ^rs.Sigma_Core_State, slot: u8, label: u8, cfg: RST_Arm_Cfg) -> bool {
	k := int(slot)
	v := label & 1
	switched := false
	abs_v := rs.sigma_iabs_i8(core.votes[k])
	if abs_v >= 3 {
		pred := (u8(1) if core.votes[k] > 0 else u8(0)) ~ hb.s_sign[k]
		wrong := pred ~ v
		if wrong != 0 {
			hb.s_cnt[k] += 1
		} else {
			if hb.s_cnt[k] <= cfg.decay { hb.s_cnt[k] = 0 }
			else { hb.s_cnt[k] -= cfg.decay }
		}
		th := cfg.base_thresh
		if cfg.conf_gate && abs_v >= int(cfg.min_vote_hi) {
			th = cfg.hi_thresh
		}
		if hb.s_cnt[k] >= th {
			hb.s_sign[k] ~= 1
			hb.s_cnt[k] = 0
			hb.switches += 1
			switched = true
		} else if wrong != 0 {
			return false
		}
	}
	tv := v ~ hb.s_sign[k]
	core.votes[k] = rs.sigma_sat_i8_7(int(core.votes[k]) + 2 * int(tv) - 1)
	return switched
}

rst_get_arms :: proc "contextless" () -> [RST_ARM_COUNT]RST_Arm_Cfg {
	return [RST_ARM_COUNT]RST_Arm_Cfg{
		{0, "A0_ref",           false, false, false, 2, 2, 2, false, 6},
		{1, "A8_clean_t3",      true,  true,  true,  3, 3, 2, false, 6},
		{2, "H1_t4_decay2",     true,  true,  true,  4, 4, 2, false, 6},
		{3, "H2_t3_decay1",     true,  true,  true,  3, 3, 1, false, 6},
		{4, "H3_t4_decay1",     true,  true,  true,  4, 4, 1, false, 6},
		{5, "H4_conf_t3_t4",    true,  true,  true,  3, 4, 1, true,  6},
		{6, "H5_conf_t3_t5_v7", true,  true,  true,  3, 5, 1, true,  7},
	}
}

rst_scen_names :: proc "contextless" () -> [RST_SCEN_COUNT]string {
	return [RST_SCEN_COUNT]string{"mixed", "trap", "switch", "collision", "partial", "high_noise_25"}
}

rst_run_hillclimb :: proc(seed_start: u32, seed_count: u32) -> (m: RSig_Mother_64, r: RSig_Receipt_64, st: RSig_State_64, results: [RST_ARM_COUNT]RST_Arm_Result, winner_idx: int) {
	arms := rst_get_arms()
	buf := make([]RST_Env_Item, 1600)
	defer delete(buf)

	tot_eps: u32 = 0
	for ai in 0 ..< RST_ARM_COUNT {
		cfg := arms[ai]
		res := RST_Arm_Result{arm_id = cfg.id, name = cfg.name}
		pm_sum: i64 = 0
		clk_sum: i64 = 0
		n_all: i64 = 0
		for sc_i in 0 ..< RST_SCEN_COUNT {
			tot_n: i64 = 0; tot_h: i64 = 0
			for off in u32(0) ..< seed_count {
				s := seed_start + off
				n := rst_build_ep(s, sc_i, buf)
				blk: rs.Sigma_Block
				rs.sigma_block_init(&blk, .Cap, .Wide, 8, s, u64(s), true)
				v2.v2_init_prime_stride_res(&blk.core.residuals)
				sel: v2.V2_Obs_Selector; v2.v2_sel_init(&sel)
				dmeta: v2.V2_Dual_Meta
				hb: rs.History_Bank
				rs.hist_init(&hb, .Per_Slot_Reversible if cfg.use_hist else .Single_Destructive)
				srng := s * 5003 + 13
				q_s: [9]u8; q_p: [9]u8; q_y: [9]u8; q_g: [9]u16
				qh := 0; qt := 0; qlen := 0
				for t in 0 ..< n {
					it := buf[t]
					use_c := v2.v2_sel_choose(&sel, -1 if cfg.use_obs else 0)
					pw := it.weak != it.trap
					p0, p1: u32
					if use_c {
						p0 = rs.sigma_sense_carry_mod32(it.x, pw, &blk.core.residuals)
						p1 = rs.sigma_sense_carry_mod32(it.x, pw, &blk.core.residuals)
					} else {
						p0 = rs.sigma_sense_stochastic_xorshift(it.x, pw, &srng)
						p1 = rs.sigma_sense_stochastic_xorshift(it.x, pw, &srng)
					}
					d := rs.sigma_disagreement(p0, p1)
					exp_n: u8 = 16 if (d > 7 && blk.core.credit >= 7) else 2
					if !rs.sigma_charge_budget(.Cap, &blk.core.credit, exp_n, &blk.core.clocks_spent) {
						blk.counters.budget_viols += 1
					}
					pulses: [16]u32; pulses[0] = p0; pulses[1] = p1
					for k := 2; k < int(exp_n); k += 1 {
						pulses[k] = rs.sigma_sense_carry_mod32(it.x, it.weak, &blk.core.residuals) if use_c else rs.sigma_sense_stochastic_xorshift(it.x, it.weak, &srng)
					}
					z := p0 if exp_n == 2 else rs.sigma_majority_integrate(pulses[:], int(exp_n))
					slot: u8
					if cfg.use_rep {
						slot, _, _ = v2.v2_dual_observe(&blk.core, &dmeta, z, 12, &blk.counters)
					} else {
						slot, _ = rs.sigma_bank_observe(&blk.core, z, .Wide, &blk.counters)
					}
					pred := rs.hist_predict(&hb, &blk.core, slot)
					if pred == it.label { tot_h += 1 }
					tot_n += 1; clk_sum += i64(exp_n); n_all += 1
					noisy := it.label ~ (u8(1) if it.flip else u8(0))
					v2.v2_sel_record(&sel, use_c, u8(d))
					q_s[qt] = slot; q_p[qt] = pred; q_y[qt] = noisy; q_g[qt] = blk.core.slot_gen[slot]
					qt = (qt + 1) % 9; qlen += 1
					if qlen > 8 {
						qs := q_s[qh]; qg := q_g[qh]
						if qg != blk.core.slot_gen[qs] {
							blk.counters.stale_rejected += 1
						} else if cfg.use_hist {
							_ = rst_teach_local(&hb, &blk.core, qs, q_y[qh], cfg)
						} else {
							_ = rs.hist_teach(&hb, &blk.core, qs, q_y[qh])
						}
						if cfg.use_rep { v2.v2_dual_release_pin(&dmeta, qs) }
						v2.v2_sel_feedback(&sel, q_p[qh] == q_y[qh], 0)
						qh = (qh + 1) % 9; qlen -= 1
					}
				}
				res.viols += u32(blk.counters.budget_viols)
				res.stale += u32(blk.counters.stale_rejected)
				res.switches += u32(hb.switches)
				tot_eps += 1
			}
			pm := i32((tot_h * 1000) / max(1, tot_n))
			res.scen_pm[sc_i] = pm
			pm_sum += i64(pm)
		}
		res.mean_pm = i32(pm_sum / RST_SCEN_COUNT)
		res.clocks_mu = u32((clk_sum * 100) / max(1, n_all))
		results[ai] = res
	}

	winner_idx = 0
	for ai in 1 ..< RST_ARM_COUNT {
		if results[ai].mean_pm > results[winner_idx].mean_pm {
			winner_idx = ai
		}
	}
	wcfg := arms[winner_idx]
	wres := results[winner_idx]
	m = RSig_Mother_64{
		magic = RST_MAGIC, abi_version = RST_ABI_VER, ocellus_slots_added = 0,
		winner_arm_id = wcfg.id, winner_flip_thresh = wcfg.base_thresh,
		winner_decay = wcfg.decay, winner_conf_gate = 1 if wcfg.conf_gate else 0,
		num_arms = RST_ARM_COUNT, num_scenarios = RST_SCEN_COUNT,
		seed_start = seed_start, seed_count = seed_count,
	}
	st = RSig_State_64{
		ticks_total = u64(tot_eps), hits_total = u64(wres.mean_pm),
		clocks_total = u64(wres.clocks_mu), switches_total = wres.switches,
		stale_rejected = wres.stale, budget_viols = wres.viols, active_arm = wcfg.id,
	}
	r = RSig_Receipt_64{
		magic = RST_MAGIC, abi_version = RST_ABI_VER, winner_arm_id = wcfg.id,
		a0_mean_pm = results[0].mean_pm, a8_mean_pm = results[1].mean_pm,
		winner_mean_pm = wres.mean_pm,
		winner_mixed_pm = wres.scen_pm[0], winner_trap_pm = wres.scen_pm[1],
		winner_switch_pm = wres.scen_pm[2], winner_coll_pm = wres.scen_pm[3],
		winner_partial_pm = wres.scen_pm[4], winner_noise25_pm = wres.scen_pm[5],
		budget_viols = wres.viols, total_episodes = tot_eps,
	}
	raw_r := ([^]u8)(&r)[:64]
	r.checksum_crc32 = rst_crc32(raw_r[0:56])
	return m, r, st, results, winner_idx
}
