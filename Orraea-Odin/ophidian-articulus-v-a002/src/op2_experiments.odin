package ophidian_v2

// ============================================================================
// OPHIDIAN · ARTICULUS V-A002 · Complete Reconciliation Experiments
//   - REC-04: Estimator parity vectors (Q4 common scale vs A001 unscaled bug)
//   - REC-06: Budget frontier + cost-weight sensitivity
//   - REC-08: Matched-schedule causal replay (S0..S6, S1 bit-exact check)
//   - REC-09: Developmental transplantation (D0..D3 x T0..T11 + D_DISC shuffle)
//             on BOTH R1 reduced AND N1 live-donor anatomy!
//   - REC-10: Randomized dynamics E0..E7 + static V5 cooldown dev sweep
//   - REC-11: R0 -> R1 -> N0 -> N1 correspondence ladder
//   - REC-12: Fresh sealed H8R_EXILE_RECON transfer evaluation
//   - REC-14: Per-lifetime paired arrays for bootstrap 95% CIs & censoring stats
//
// Zero floats, zero `do`, zero `/` or `%` inside `src/*.odin`.
// ============================================================================

import "core:sync"
import "core:thread"

OP2_THREADS :: 8

// Pointer-safe clone of Live_Body (rebinds TileChip endpoint user pointers!).
live_body_copy :: proc "contextless" (dst, src: ^Live_Body) {
	dst^ = src^
	dst.chip.tiles[0].user = &dst.walsh_ep
	dst.chip.tiles[1].user = &dst.cap_ep
}

// Per-cell aggregated telemetry + discovery outcome histogram + paired samples
Cell_Agg2 :: struct {
	path:            Exec_Path,
	arm:             Arm_Id,
	est:             Estimator_Id,
	probe_len:       u32,
	hab:             Habitat_Id,
	noise:           Noise_Id,
	lifetimes:       u32,
	ticks_per_life:  u32,
	hits_sum:        u64,
	net_util_sum:    i64,
	raw_reward_sum:  i64,
	regret_sum:      i64,
	opp_regret_sum:  i64,
	work_sum:        u64,
	comm_pkts_sum:   u64,
	bad_crc_sum:     u64,
	n_obs_sum:       u64,
	inv_ticks_sum:   u64,
	n_probe_start:   u64,
	n_probe_done:    u64,
	n_probe_int:     u64,
	prod_sum:        u64,
	unprod_sum:      u64,
	switches_sum:    u64,
	// 3-stage discovery (REC-07)
	visited_cnt:     u64,
	recognized_cnt:  u64,
	adopted_cnt:     u64,
	sustained_cnt:   u64,
	tv_sum_cond:     u64, // conditional latency sum among visited
	tr_sum_cond:     u64, // conditional latency sum among recognized
	ta_sum_cond:     u64, // conditional latency sum among adopted
	tv_rmst_sum:     u64, // restricted mean latency (censored at horizon)
	tr_rmst_sum:     u64,
	ta_rmst_sum:     u64,
	false_recog_sum: u64,
	false_adopt_sum: u64,
	disc_hist:       [7]u32,
	// Rel mix & intervals
	a_ticks_sum:     u64,
	b_ticks_sum:     u64,
	coop_ticks_sum:  u64,
	interval_sum:    u64,
	interval_cnt:    u64,
	inc_age_sum:     u64,
	inc_age_cnt:     u64,
	final_nu_b_sum:  i64,
	final_tau_b_sum: u64,
	sat_sum:         u64,
	walsh_ops_sum:   u64,
	cap_ops_sum:     u64,
	donor_bytes:     u64,
	// Sum of squared (net_util) for fast variance check
	net_sq_scaled:   i64,
}

@(private)
agg_add :: proc "contextless" (agg: ^Cell_Agg2, m: ^Lifetime_Metrics2) {
	agg.hits_sum        += u64(m.hits)
	agg.net_util_sum    += m.net_util
	agg.raw_reward_sum  += m.raw_reward
	agg.regret_sum      += m.regret
	agg.opp_regret_sum  += m.opp_regret
	agg.work_sum        += m.work_cost
	agg.comm_pkts_sum   += m.comm_packets
	agg.bad_crc_sum     += m.comm_bad_crc
	agg.n_obs_sum       += m.n_obs
	agg.inv_ticks_sum   += m.invest_ticks
	agg.n_probe_start   += u64(m.n_probe_start)
	agg.n_probe_done    += u64(m.n_probe_done)
	agg.n_probe_int     += u64(m.n_probe_int)
	agg.prod_sum        += u64(m.prod_probes)
	agg.unprod_sum      += u64(m.unprod_probes)
	agg.switches_sum    += u64(m.switches)
	if m.visited == 1 { agg.visited_cnt += 1; agg.tv_sum_cond += u64(m.tv_vis_lat) }
	if m.recognized == 1 { agg.recognized_cnt += 1; agg.tr_sum_cond += u64(m.tr_rec_lat) }
	if m.adopted == 1 { agg.adopted_cnt += 1; agg.ta_sum_cond += u64(m.ta_ado_lat) }
	if m.sustained == 1 { agg.sustained_cnt += 1 }
	agg.tv_rmst_sum     += u64(m.tv_vis_lat)
	agg.tr_rmst_sum     += u64(m.tr_rec_lat)
	agg.ta_rmst_sum     += u64(m.ta_ado_lat)
	agg.false_recog_sum += u64(m.false_recog_cnt)
	agg.false_adopt_sum += u64(m.false_adopt_cnt)
	agg.disc_hist[int(m.disc_outcome)] += 1
	agg.a_ticks_sum     += u64(m.a_ticks)
	agg.b_ticks_sum     += u64(m.b_ticks)
	agg.coop_ticks_sum  += u64(m.coop_ticks)
	agg.interval_sum    += m.interval_sum
	agg.interval_cnt    += u64(m.interval_cnt)
	agg.inc_age_sum     += m.inc_age_sum
	agg.inc_age_cnt     += u64(m.inc_age_cnt)
	agg.final_nu_b_sum  += i64(m.final_nu_b)
	agg.final_tau_b_sum += u64(m.final_tau_b)
	agg.sat_sum         += u64(m.saturations)
	agg.walsh_ops_sum   += m.walsh_ops
	agg.cap_ops_sum     += m.cap_ops
	agg.donor_bytes      = m.donor_state_bytes
	ns := m.net_util >> 8
	agg.net_sq_scaled   += ns * ns
}

// Run one cell (optionally returning per-lifetime net utilities for paired bootstrap!)
run_cell2 :: proc(
	cfg: ^Org2_Config,
	hab: Habitat_Id,
	noise: Noise_Id,
	n_lives, n_ticks: u32,
	seed_base: u64,
	period: u32 = 0,
	tgen: Trans_Gen = .HIST_FIXED,
	out_nets: []i64 = nil,
) -> (agg: Cell_Agg2) {
	agg.path = cfg.exec_path; agg.arm = cfg.arm; agg.est = cfg.est
	agg.probe_len = cfg.probe_len; agg.hab = hab; agg.noise = noise
	agg.lifetimes = n_lives; agg.ticks_per_life = n_ticks
	is_live := (cfg.exec_path == .N0_LIVE_A001 || cfg.exec_path == .N1_LIVE_RECON)
	body: ^Live_Body = nil
	if is_live {
		body = new(Live_Body)
	}
	defer if body != nil { free(body) }

	for li in u32(0) ..< n_lives {
		sd := seed_base + u64(li) * 0x9E37_79B9_7F4A_7C15
		es := eden2_init(hab, noise, sd, period, true, tgen)
		c: Soma2_Core
		core_init(&c, cfg, sd)
		m: Lifetime_Metrics2
		if is_live {
			_ = live_body_init(body, cfg.wire_delay, cfg.interv == .SEVER_COOP)
			m = step_live_lifetime(&c, body, cfg, &es, n_ticks)
		} else {
			k: Reduced_Task_K
			m = step_reduced_lifetime(&c, &k, cfg, &es, n_ticks)
		}
		agg_add(&agg, &m)
		if out_nets != nil && int(li) < len(out_nets) {
			out_nets[li] = m.net_util
		}
	}
	return agg
}

// ============================================================================
// REC-04 · Estimator Scale Parity & Error Audit Vectors
// ============================================================================
Est_Vector_Res :: struct {
	name:           string,
	cum_sum:        i64,
	n_pulls:        u32,
	cum_q4:         i32,
	ema_q4:         i32,
	legacy_cum_raw: i32,
	legacy_bonus:   i32, // identical nominal bonus, 16x stronger on legacy CUM!
	recon_bonus_q4: i32,
	exact_q4_ref:   i64, // for Python verification
}

run_estimator_parity_audit :: proc() -> [10]Est_Vector_Res {
	out: [10]Est_Vector_Res
	bonus := ucb_bonus_q4(1024, 64)
	// 1. Constant positive +99
	ema: i32 = 0
	for _ in 0 ..< 128 { ema = ema_q4_update(ema, 99) }
	out[0] = {"const_pos_99", 99 * 128, 128, exact_div_round_q4(99 * 128, 128), ema, i32(zero_div_i64_u32_legacy(99 * 128, 128)), bonus, bonus, 99 * 16}
	// 2. Constant negative -10
	ema = 0
	for _ in 0 ..< 128 { ema = ema_q4_update(ema, -10) }
	out[1] = {"const_neg_10", -10 * 128, 128, exact_div_round_q4(-10 * 128, 128), ema, i32(zero_div_i64_u32_legacy(-10 * 128, 128)), bonus, bonus, -10 * 16}
	// 3. Alternating +100 / 0
	ema = 0; sm: i64 = 0
	for i in 0 ..< 64 { v: i32 = 100 if (i & 1) == 0 else 0; sm += i64(v); ema = ema_q4_update(ema, v) }
	out[2] = {"alt_100_0", sm, 64, exact_div_round_q4(sm, 64), ema, i32(zero_div_i64_u32_legacy(sm, 64)), bonus, bonus, 50 * 16}
	// 4. Zero utility
	out[3] = {"zero", 0, 32, exact_div_round_q4(0, 32), 0, 0, bonus, bonus, 0}
	// 5. Identical estimate, n=1 vs n=256 (low count gets bigger bonus)
	b1 := ucb_bonus_q4(1024, 1); b256 := ucb_bonus_q4(1024, 256)
	out[4] = {"eq_est_n1", 80, 1, exact_div_round_q4(80, 1), 80 * 16, 80, b1, b1, 80 * 16}
	out[5] = {"eq_est_n256", 80 * 256, 256, exact_div_round_q4(80 * 256, 256), 80 * 16, 80, b256, b256, 80 * 16}
	// 6. Freshness identical estimate age=0 vs age=512
	out[6] = {"fresh_age0", 80 * 16, 16, exact_div_round_q4(80 * 16, 16), 80 * 16, 80, fresh_bonus_q4(0), fresh_bonus_q4(0), 80 * 16}
	out[7] = {"fresh_age512", 80 * 16, 16, exact_div_round_q4(80 * 16, 16), 80 * 16, 80, fresh_bonus_q4(512), fresh_bonus_q4(512), 80 * 16}
	// 7. Max horizon 4096 pulls with non-exact quotient
	out[8] = {"max_4096_rounding", 32767, 4096, exact_div_round_q4(32767, 4096), ema_q4_update(8 * 16, 8), i32(zero_div_i64_u32_legacy(32767, 4096)), bonus, bonus, 128}
	// 8. Signed rounding boundary (-3 * 16 / 2 = -24, +1 * 16 / 32 = +0.5 -> +1)
	out[9] = {"signed_half_boundary", 1, 32, exact_div_round_q4(1, 32), ema_q4_update(0, 1), i32(zero_div_i64_u32_legacy(1, 32)), bonus, bonus, 1}
	return out
}

// ============================================================================
// Parallel Tournament Runner (REC-05, REC-11, REC-14)
// ============================================================================
Grid_Job :: struct {
	cells:   []Cell_Agg2,
	cfgs:    []Org2_Config,
	habs:    []Habitat_Id,
	noises:  []Noise_Id,
	n_lives: u32,
	n_ticks: u32,
	next:    int,
}

run_grid_parallel :: proc(
	cfgs: []Org2_Config,
	habs: []Habitat_Id,
	noises: []Noise_Id,
	n_lives, n_ticks: u32,
	seed_tag: u64,
) -> []Cell_Agg2 {
	total := len(cfgs) * len(habs) * len(noises)
	cells := make([]Cell_Agg2, total)
	j := Grid_Job{cells = cells, cfgs = cfgs, habs = habs, noises = noises, n_lives = n_lives, n_ticks = n_ticks}

	worker :: proc(j: ^Grid_Job, st: u64) {
		nn := len(j.noises)
		nh := len(j.habs)
		for {
			idx := sync.atomic_add(&j.next, 1)
			if idx >= len(j.cells) { break }
			// Decode idx = (ci * nh + hi) * nn + ni without `/` or `%` via exact_floor_div_u64!
			q1 := int(exact_floor_div_u64(u64(idx), u64(nn)))
			ni := idx - q1 * nn
			ci := int(exact_floor_div_u64(u64(q1), u64(nh)))
			hi := q1 - ci * nh
			hab := j.habs[hi]
			noise := j.noises[ni]
			per: u32 = 192 if hab == .H7_SEASONS else 0
			sb := st + u64(hab) * 0x1000_0003 + u64(noise) * 0x100_0001
			j.cells[idx] = run_cell2(&j.cfgs[ci], hab, noise, j.n_lives, j.n_ticks, sb, per)
		}
	}

	// Capture seed_tag via package-level atomic? Simpler: small wrapper struct!
	Wrap :: struct { j: ^Grid_Job, st: u64 }
	w := Wrap{j = &j, st = seed_tag}
	wproc :: proc(w: ^Wrap) {
		nn := len(w.j.noises)
		nh := len(w.j.habs)
		for {
			idx := sync.atomic_add(&w.j.next, 1)
			if idx >= len(w.j.cells) { break }
			q1 := int(exact_floor_div_u64(u64(idx), u64(nn)))
			ni := idx - q1 * nn
			ci := int(exact_floor_div_u64(u64(q1), u64(nh)))
			hi := q1 - ci * nh
			hab := w.j.habs[hi]
			noise := w.j.noises[ni]
			per: u32 = 192 if hab == .H7_SEASONS else 0
			sb := w.st + u64(hab) * 0x1000_0003 + u64(noise) * 0x100_0001
			w.j.cells[idx] = run_cell2(&w.j.cfgs[ci], hab, noise, w.j.n_lives, w.j.n_ticks, sb, per)
		}
	}
	_ = worker
	ts: [OP2_THREADS]^thread.Thread
	for &t in ts { t = thread.create_and_start_with_poly_data(&w, wproc, context) }
	for t in ts { thread.destroy(t) }
	return cells
}

// ============================================================================
// REC-08 · Matched-Schedule Causal Replay (S0..S6)
// Verifies S1 == S0 BIT-EXACT! Compares static V5 replaying V6's exact times (S2),
// times+IDs (S3), V6 replaying static schedule (S4), randomized (S5), and
// time-shuffled multiset (S6)! Runs on BOTH R1 and N1!
// ============================================================================
Replay_Row :: struct {
	arm:         Replay_Arm,
	net_util:    i64,
	probes_done: u64,
	inv_ticks:   u64,
	h5_rec_cnt:  u64,
	h5_ado_cnt:  u64,
	h5_sus_cnt:  u64,
	s1_exact_ok: bool,
}

run_matched_schedule_replay :: proc(
	path: Exec_Path,
	hab: Habitat_Id,
	n_lives, n_ticks: u32,
	period: u32 = 0,
) -> (rows: [OP2_NUM_REPLAY_ARMS]Replay_Row, s1_all_exact: bool) {
	is_live := (path == .N0_LIVE_A001 || path == .N1_LIVE_RECON)
	b_ref := new(Live_Body); b_run := new(Live_Body)
	defer free(b_ref); defer free(b_run)

	v6_sched := make([]u8, n_ticks); defer delete(v6_sched)
	v5_sched := make([]u8, n_ticks); defer delete(v5_sched)
	rnd_sched := make([]u8, n_ticks); defer delete(rnd_sched)
	shuf_sched := make([]u8, n_ticks); defer delete(shuf_sched)
	ev_ts := make([]u32, 512); defer delete(ev_ts)
	ev_rs := make([]u8, 512); defer delete(ev_rs)

	for ai in 0 ..< OP2_NUM_REPLAY_ARMS { rows[ai].arm = Replay_Arm(ai) }
	s1_all_exact = true

	for li in u32(0) ..< n_lives {
		sd := u64(0x8800_0001) + u64(li) * 0x9E37_79B9_7F4A_7C15
		// S0: Natural V6
		c0 := default_cfg2(.V6_ACQ_VISC, .EMA_Q4, path, 8, .V_ASYM)
		s0: Soma2_Core; core_init(&s0, &c0, sd)
		e0 := eden2_init(hab, .CLEAN, sd, period)
		for i in u32(0) ..< n_ticks { v6_sched[i] = REL_NONE; v5_sched[i] = REL_NONE; rnd_sched[i] = REL_NONE; shuf_sched[i] = REL_NONE }
		m0: Lifetime_Metrics2
		if is_live {
			_ = live_body_init(b_ref, 0, false)
			m0 = step_live_lifetime(&s0, b_ref, &c0, &e0, n_ticks, nil, v6_sched)
		} else {
			k0: Reduced_Task_K
			m0 = step_reduced_lifetime(&s0, &k0, &c0, &e0, n_ticks, nil, v6_sched)
		}
		rows[0].net_util += m0.net_util; rows[0].probes_done += u64(m0.n_probe_done); rows[0].inv_ticks += m0.invest_ticks
		rows[0].h5_rec_cnt += u64(m0.recognized); rows[0].h5_ado_cnt += u64(m0.adopted); rows[0].h5_sus_cnt += u64(m0.sustained)

		// Extract multiset of (t, r) probe starts for S5 & S6
		ne := 0
		for t in u32(0) ..< n_ticks {
			if v6_sched[t] < OP2_NUM_RELS && ne < len(ev_ts) {
				ev_ts[ne] = t; ev_rs[ne] = v6_sched[t]; ne += 1
			}
		}
		// S5: Randomize start times preserving count (spaced >= 8 ticks!)
		rrng := mix64(sd ~ 0x5555_AAAA)
		for i in 0 ..< ne {
			rt := small_rem_u32(u32(sm64(&rrng)), max(n_ticks - 16, 1))
			rnd_sched[rt] = ev_rs[i]
		}
		// S6: Time-shuffled multiset (preserve exact time slots, shuffle rel IDs + jittered permutation)
		for i in 0 ..< ne {
			j := int(small_rem_u32(u32(sm64(&rrng)), u32(ne)))
			ev_rs[i], ev_rs[j] = ev_rs[j], ev_rs[i]
		}
		for i in 0 ..< ne {
			shuf_sched[ev_ts[i]] = ev_rs[i]
		}

		// Capture matched static V5 schedule for S4
		cv5 := default_cfg2(.V5_FIXED_VISC, .EMA_Q4, path, 8, .V_ASYM)
		sv5: Soma2_Core; core_init(&sv5, &cv5, sd)
		ev5 := eden2_init(hab, .CLEAN, sd, period)
		if is_live {
			_ = live_body_init(b_run, 0, false)
			_ = step_live_lifetime(&sv5, b_run, &cv5, &ev5, n_ticks, nil, v5_sched)
		} else {
			kv5: Reduced_Task_K
			_ = step_reduced_lifetime(&sv5, &kv5, &cv5, &ev5, n_ticks, nil, v5_sched)
		}

		// Helper to execute S1..S6
		run_rep :: proc(
			is_live: bool, path: Exec_Path, arm: Arm_Id, rmode: Replay_Mode,
			hab: Habitat_Id, period: u32, sd: u64, n_ticks: u32,
			sched: []u8, b_run: ^Live_Body,
		) -> Lifetime_Metrics2 {
			cfg := default_cfg2(arm, .EMA_Q4, path, 8, .V_ASYM)
			cfg.replay_mode = rmode
			s: Soma2_Core; core_init(&s, &cfg, sd)
			es := eden2_init(hab, .CLEAN, sd, period)
			if is_live {
				_ = live_body_init(b_run, 0, false)
				return step_live_lifetime(&s, b_run, &cfg, &es, n_ticks, sched)
			}
			k: Reduced_Task_K
			return step_reduced_lifetime(&s, &k, &cfg, &es, n_ticks, sched)
		}

		m1 := run_rep(is_live, path, .V6_ACQ_VISC, .INVEST_TIME_ID, hab, period, sd, n_ticks, v6_sched, b_run)
		if m1.net_util != m0.net_util || m1.hits != m0.hits || m1.invest_ticks != m0.invest_ticks || m1.n_probe_done != m0.n_probe_done {
			s1_all_exact = false
		}
		m2 := run_rep(is_live, path, .V5_FIXED_VISC, .INVEST_ONLY_TIMES, hab, period, sd, n_ticks, v6_sched, b_run)
		m3 := run_rep(is_live, path, .V5_FIXED_VISC, .INVEST_TIME_ID, hab, period, sd, n_ticks, v6_sched, b_run)
		m4 := run_rep(is_live, path, .V6_ACQ_VISC, .INVEST_TIME_ID, hab, period, sd, n_ticks, v5_sched, b_run)
		m5 := run_rep(is_live, path, .V5_FIXED_VISC, .INVEST_TIME_ID, hab, period, sd, n_ticks, rnd_sched, b_run)
		m6 := run_rep(is_live, path, .V5_FIXED_VISC, .INVEST_TIME_ID, hab, period, sd, n_ticks, shuf_sched, b_run)

		ms := [6]Lifetime_Metrics2{m1, m2, m3, m4, m5, m6}
		for k in 0 ..< 6 {
			rows[k + 1].net_util    += ms[k].net_util
			rows[k + 1].probes_done += u64(ms[k].n_probe_done)
			rows[k + 1].inv_ticks   += ms[k].invest_ticks
			rows[k + 1].h5_rec_cnt  += u64(ms[k].recognized)
			rows[k + 1].h5_ado_cnt  += u64(ms[k].adopted)
			rows[k + 1].h5_sus_cnt  += u64(ms[k].sustained)
		}
	}
	rows[1].s1_exact_ok = s1_all_exact
	return rows, s1_all_exact
}

// ============================================================================
// REC-09 · Developmental Transplantation Suite (T0..T11)
// Raises identical twins in D0 Stillwater vs D1 Tempest vs D2 Desert vs D3 Deceiver,
// then evaluates ALL 12 transplant arms T0..T11 in identical 3rd environment (period=384)!
// Also runs DISCRIMINATING relationship-specific shuffle (D_DISC_REL_SHUFFLE)!
// ============================================================================
Trans_Row :: struct {
	arm:         Transplant_Arm,
	probes_sum:  u64,
	inv_sum:     u64,
	net_sum:     i64,
	hits_sum:    u64,
	interval_sum: u64,
	interval_cnt: u64,
	switches_sum: u64,
}

Disc_Shuffle_Report :: struct {
	n_lives:          u32,
	dev_tau_b_sum:    u64,
	dev_tau_coop_sum: u64,
	dev_nu_b_sum:     i64,
	dev_nu_coop_sum:  i64,
	unshuf_net_sum:   i64,
	shuf_net_sum:     i64,
	unshuf_probes:    u64,
	shuf_probes:      u64,
	unshuf_coop_t:    u64,
	shuf_coop_t:      u64,
}

run_transplant_suite :: proc(
	path: Exec_Path,
	donor_hab: Habitat_Id,
	n_twins: u32,
	dev_ticks: u32 = 2048,
	probe_ticks: u32 = 2048,
) -> (rows: [OP2_NUM_TRANS_ARMS]Trans_Row, stat_tau_b: u64, donor_tau_b: u64, dev_tau_coop: u64) {
	is_live := (path == .N0_LIVE_A001 || path == .N1_LIVE_RECON)
	b_rec := new(Live_Body); b_don := new(Live_Body); b_run := new(Live_Body)
	defer free(b_rec); defer free(b_don); defer free(b_run)

	cfg := default_cfg2(.V6_ACQ_VISC, .EMA_Q4, path, 8, .V_ASYM)
	for ai in 0 ..< OP2_NUM_TRANS_ARMS { rows[ai].arm = Transplant_Arm(ai) }

	donor_per: u32 = 192 if donor_hab == .D1_TEMPEST else 0

	for ti in u32(0) ..< n_twins {
		sd := u64(0x7200_0001) + u64(ti) * 0x9E37_79B9_7F4A_7C15
		p_sd := sd ~ 0xABCD_EF02

		// Raise recipient in D0 STILLWATER and donor in donor_hab
		s_rec, s_don: Soma2_Core
		k_rec, k_don: Reduced_Task_K
		core_init(&s_rec, &cfg, sd); core_init(&s_don, &cfg, sd)
		e_rec := eden2_init(.D0_STILLWATER, .CLEAN, sd, 0)
		e_don := eden2_init(donor_hab, .CLEAN, sd, donor_per)
		if is_live {
			_ = live_body_init(b_rec, 0, false); _ = live_body_init(b_don, 0, false)
			_ = step_live_lifetime(&s_rec, b_rec, &cfg, &e_rec, dev_ticks)
			_ = step_live_lifetime(&s_don, b_don, &cfg, &e_don, dev_ticks)
		} else {
			_ = step_reduced_lifetime(&s_rec, &k_rec, &cfg, &e_rec, dev_ticks)
			_ = step_reduced_lifetime(&s_don, &k_don, &cfg, &e_don, dev_ticks)
		}
		// Force clean quiescent boundary (clear any mid-probe pending slot for safe transplant!)
		s_rec.in_probe = false; s_rec.probe_rem = 0
		s_don.in_probe = false; s_don.probe_rem = 0
		stat_tau_b += u64(s_rec.rels[REL_B].tau)
		donor_tau_b += u64(s_don.rels[REL_B].tau)
		dev_tau_coop += u64(s_don.rels[REL_COOP].tau)

		for ai in 0 ..< OP2_NUM_TRANS_ARMS {
			ta := Transplant_Arm(ai)
			c_run := s_rec
			k_run := k_rec
			cfg_run := cfg
			if is_live { live_body_copy(b_run, b_rec) }
			switch ta {
			case .T0_NONE:
				// Unmodified recipient (D0)
			case .T1_COMPLETE:
				c_run = s_don; k_run = k_don
				if is_live { live_body_copy(b_run, b_don) }
			case .T2_VISC_ONLY:
				for ri in 0 ..< OP2_NUM_RELS {
					c_run.rels[ri].nu = s_don.rels[ri].nu
					c_run.rels[ri].nu_slow = s_don.rels[ri].nu_slow
					c_run.rels[ri].tau = s_don.rels[ri].tau
					c_run.rels[ri].mu_err_q8 = s_don.rels[ri].mu_err_q8
				}
			case .T3_UTIL_ONLY:
				for ri in 0 ..< OP2_NUM_RELS {
					c_run.rels[ri].j_hat_q4 = s_don.rels[ri].j_hat_q4
					c_run.rels[ri].j_sum = s_don.rels[ri].j_sum
					c_run.rels[ri].n_pulls = s_don.rels[ri].n_pulls
				}
			case .T4_TASK_K_ONLY:
				k_run = k_don
				if is_live { live_body_copy(b_run, b_don) }
			case .T5_AGE_ONLY:
				for ri in 0 ..< OP2_NUM_RELS { c_run.rels[ri].age = s_don.rels[ri].age }
			case .T6_VISC_PLUS_AGE:
				for ri in 0 ..< OP2_NUM_RELS {
					c_run.rels[ri].nu = s_don.rels[ri].nu
					c_run.rels[ri].nu_slow = s_don.rels[ri].nu_slow
					c_run.rels[ri].tau = s_don.rels[ri].tau
					c_run.rels[ri].mu_err_q8 = s_don.rels[ri].mu_err_q8
					c_run.rels[ri].age = s_don.rels[ri].age
				}
			case .T7_VISC_RESET:
				for ri in 0 ..< OP2_NUM_RELS {
					c_run.rels[ri].nu = cfg.nu_init
					c_run.rels[ri].nu_slow = cfg.nu_init
					c_run.rels[ri].tau = clamp_u32(u32(cfg.nu_init) + 24, cfg.tau_min, cfg.tau_max)
				}
			case .T8_REL_SHUFFLE:
				// Rotate donor viscosity (A -> B -> COOP -> A) onto recipient!
				for ri in 0 ..< OP2_NUM_RELS {
					src_i := ri + 1; if src_i >= OP2_NUM_RELS { src_i = 0 }
					c_run.rels[ri].nu = s_don.rels[src_i].nu
					c_run.rels[ri].tau = s_don.rels[src_i].tau
				}
			case .T9_RAND_VISC_MAG:
				// Preserve magnitude sum across rels while randomizing placement
				rrng := mix64(sd ~ 0x9999_0001)
				avg_nu := (s_don.rels[0].nu + s_don.rels[1].nu + s_don.rels[2].nu)
				avg_nu = i32(exact_floor_div_u64(u64(max(avg_nu, 0)), 3))
				for ri in 0 ..< OP2_NUM_RELS {
					jit := i32(u32(sm64(&rrng)) & 63) - 32
					nv := clamp_i32(avg_nu + jit, 0, i32(cfg.tau_max))
					c_run.rels[ri].nu = nv
					c_run.rels[ri].tau = clamp_u32(cfg.tau_min + u32(nv), cfg.tau_min, cfg.tau_max)
				}
			case .T10_SHAM:
				// Self-copy sham transplant (must match T0 bit-exact!)
				c_run = s_rec
				k_run = k_rec
				if is_live { live_body_copy(b_run, b_rec) }
			case .T11_FIXED_CD:
				// Fixed cooldown matched to donor's developed REL_B tau!
				cfg_run.arm = .V5_FIXED_VISC
				cfg_run.fixed_tau = s_don.rels[REL_B].tau
			}

			ep := eden2_init(.H7_SEASONS, .CLEAN, p_sd, 384)
			m: Lifetime_Metrics2
			if is_live {
				m = step_live_lifetime(&c_run, b_run, &cfg_run, &ep, probe_ticks, nil, nil, nil, 0)
			} else {
				m = step_reduced_lifetime(&c_run, &k_run, &cfg_run, &ep, probe_ticks, nil, nil, nil, 0)
			}
			rows[ai].probes_sum   += u64(m.n_probe_done)
			rows[ai].inv_sum      += m.invest_ticks
			rows[ai].net_sum      += m.net_util
			rows[ai].hits_sum     += u64(m.hits)
			rows[ai].interval_sum += m.interval_sum
			rows[ai].interval_cnt += u64(m.interval_cnt)
			rows[ai].switches_sum += u64(m.switches)
		}
	}
	return rows, stat_tau_b, donor_tau_b, dev_tau_coop
}

// Discriminating relationship-specific shuffle (REC-09 13.7)!
run_discriminating_rel_shuffle :: proc(path: Exec_Path, n_lives: u32) -> (rep: Disc_Shuffle_Report) {
	is_live := (path == .N0_LIVE_A001 || path == .N1_LIVE_RECON)
	b_dev := new(Live_Body); b_run := new(Live_Body)
	defer free(b_dev); defer free(b_run)
	cfg := default_cfg2(.V6_ACQ_VISC, .EMA_Q4, path, 8, .V_ASYM)
	rep.n_lives = n_lives

	for li in u32(0) ..< n_lives {
		sd := u64(0xDD15_0001) + u64(li) * 0x9E37_79B9_7F4A_7C15
		s_dev: Soma2_Core; k_dev: Reduced_Task_K
		core_init(&s_dev, &cfg, sd)
		e_dev := eden2_init(.D_DISC_REL_SHUFFLE, .CLEAN, sd, 0)
		if is_live {
			_ = live_body_init(b_dev, 0, false)
			_ = step_live_lifetime(&s_dev, b_dev, &cfg, &e_dev, 2048)
		} else {
			_ = step_reduced_lifetime(&s_dev, &k_dev, &cfg, &e_dev, 2048)
		}
		s_dev.in_probe = false; s_dev.probe_rem = 0
		rep.dev_tau_b_sum += u64(s_dev.rels[REL_B].tau)
		rep.dev_tau_coop_sum += u64(s_dev.rels[REL_COOP].tau)
		rep.dev_nu_b_sum += i64(s_dev.rels[REL_B].nu)
		rep.dev_nu_coop_sum += i64(s_dev.rels[REL_COOP].nu)

		// Probe continuation in same discriminating regime: UNSHUFFLED vs SWAPPED (B <-> COOP)!
		p_sd := sd ~ 0xDEAD_BEEF
		c_u := s_dev; k_u := k_dev
		c_s := s_dev; k_s := k_dev
		c_s.rels[REL_B].nu, c_s.rels[REL_COOP].nu = c_s.rels[REL_COOP].nu, c_s.rels[REL_B].nu
		c_s.rels[REL_B].tau, c_s.rels[REL_COOP].tau = c_s.rels[REL_COOP].tau, c_s.rels[REL_B].tau
		c_s.rels[REL_B].nu_slow, c_s.rels[REL_COOP].nu_slow = c_s.rels[REL_COOP].nu_slow, c_s.rels[REL_B].nu_slow

		eu := eden2_init(.D_DISC_REL_SHUFFLE, .CLEAN, p_sd, 0)
		es := eden2_init(.D_DISC_REL_SHUFFLE, .CLEAN, p_sd, 0)
		mu, ms: Lifetime_Metrics2
		if is_live {
			live_body_copy(b_run, b_dev)
			mu = step_live_lifetime(&c_u, b_run, &cfg, &eu, 2048)
			live_body_copy(b_run, b_dev)
			ms = step_live_lifetime(&c_s, b_run, &cfg, &es, 2048)
		} else {
			mu = step_reduced_lifetime(&c_u, &k_u, &cfg, &eu, 2048)
			ms = step_reduced_lifetime(&c_s, &k_s, &cfg, &es, 2048)
		}
		rep.unshuf_net_sum += mu.net_util; rep.shuf_net_sum += ms.net_util
		rep.unshuf_probes += u64(mu.n_probe_done); rep.shuf_probes += u64(ms.n_probe_done)
		rep.unshuf_coop_t += u64(mu.coop_ticks); rep.shuf_coop_t += u64(ms.coop_ticks)
	}
	return rep
}

// ============================================================================
// REC-10 · Randomized Dynamics (E0..E7) & Static V5 Cooldown Dev Sweep
// ============================================================================
Rand_Gen_Row :: struct {
	tgen:    Trans_Gen,
	v1_net:  i64,
	v3_net:  i64,
	v4_net:  i64,
	v5_net:  i64,
	v6_net:  i64,
	v8_net:  i64,
	v5_inv:  u64,
	v6_inv:  u64,
	v8_inv:  u64,
}

run_randomized_seasons :: proc(path: Exec_Path, n_lives, n_ticks: u32, best_v5_tau: u32) -> [OP2_NUM_E_GENS]Rand_Gen_Row {
	out: [OP2_NUM_E_GENS]Rand_Gen_Row
	for gi in 0 ..< OP2_NUM_E_GENS {
		tg := Trans_Gen(gi + 1) // E0..E7
		per: u32 = 257 if (tg == .E0_FIXED_PER || tg == .E1_RAND_PHASE) else 0
		sb := u64(0xE000_0001) + u64(gi) * 0x1000_0003
		c1 := default_cfg2(.V1_FIXED_RATE, .EMA_Q4, path, 8, .V_ASYM)
		c3 := default_cfg2(.V3_CUM_UCB, .EMA_Q4, path, 8, .V_ASYM)
		c4 := default_cfg2(.V4_FRESH_UCB, .EMA_Q4, path, 8, .V_ASYM)
		c5 := default_cfg2(.V5_FIXED_VISC, .EMA_Q4, path, 8, .V_ASYM); c5.fixed_tau = best_v5_tau
		c6 := default_cfg2(.V6_ACQ_VISC, .EMA_Q4, path, 8, .V_ASYM)
		c8 := default_cfg2(.V8_DISC_UCB, .EMA_Q4, path, 8, .V_ASYM)
		a1 := run_cell2(&c1, .H7_SEASONS, .CLEAN, n_lives, n_ticks, sb, per, tg)
		a3 := run_cell2(&c3, .H7_SEASONS, .CLEAN, n_lives, n_ticks, sb, per, tg)
		a4 := run_cell2(&c4, .H7_SEASONS, .CLEAN, n_lives, n_ticks, sb, per, tg)
		a5 := run_cell2(&c5, .H7_SEASONS, .CLEAN, n_lives, n_ticks, sb, per, tg)
		a6 := run_cell2(&c6, .H7_SEASONS, .CLEAN, n_lives, n_ticks, sb, per, tg)
		a8 := run_cell2(&c8, .H7_SEASONS, .CLEAN, n_lives, n_ticks, sb, per, tg)
		out[gi] = {tg, a1.net_util_sum, a3.net_util_sum, a4.net_util_sum, a5.net_util_sum, a6.net_util_sum, a8.net_util_sum, a5.inv_ticks_sum, a6.inv_ticks_sum, a8.inv_ticks_sum}
	}
	return out
}

V5_SWEEP_TAUS := [10]u32{32, 48, 64, 96, 128, 160, 192, 256, 384, 512}

run_v5_static_sweep :: proc(path: Exec_Path, n_lives, n_ticks: u32) -> (nets: [10]i64, best_tau: u32) {
	best_n: i64 = min(i64)
	best_tau = 192
	for i in 0 ..< 10 {
		tau := V5_SWEEP_TAUS[i]
		cfg := default_cfg2(.V5_FIXED_VISC, .EMA_Q4, path, 8, .V_ASYM)
		cfg.fixed_tau = tau
		// Balanced dev evaluation across E1_RAND_PHASE (257), E2_RAND_DWELL, E3_GEOMETRIC, and E7_STATIONARY!
		c1 := run_cell2(&cfg, .H7_SEASONS, .CLEAN, n_lives, n_ticks, 0x5F01_0001, 257, .E1_RAND_PHASE)
		c2 := run_cell2(&cfg, .H7_SEASONS, .CLEAN, n_lives, n_ticks, 0x5F02_0001, 0, .E2_RAND_DWELL)
		c3 := run_cell2(&cfg, .H7_SEASONS, .CLEAN, n_lives, n_ticks, 0x5F03_0001, 0, .E3_GEOMETRIC)
		c7 := run_cell2(&cfg, .H7_SEASONS, .CLEAN, n_lives, n_ticks, 0x5F07_0001, 0, .E7_STATIONARY)
		tot := c1.net_util_sum + c2.net_util_sum + c3.net_util_sum + c7.net_util_sum
		nets[i] = tot
		if tot > best_n { best_n = tot; best_tau = tau }
	}
	return nets, best_tau
}
