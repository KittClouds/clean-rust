package main

// ============================================================================
// OPHIDIAN · ARTICULUS V-A002 · RECONCILIATIO CLI Runner
// Executes all stages A002-B..A002-H cleanly and writes full JSON receipts.
// Zero floats in computation (timing in host reporting only), zero `do`.
// ============================================================================

import "core:fmt"
import "core:os"
import "core:strings"
import "core:time"
import op2 "../src"

ARM_NAMES := [op2.OP2_NUM_ARMS]string{
	"V0_FIXED", "V1_FIXED_RATE", "V2_COMPETENCE", "V3_CUM_UCB",
	"V4_FRESH_UCB", "V5_FIXED_VISC", "V6_ACQ_VISC", "V7_REL_CREDIT", "V8_DISC_UCB",
}
EST_NAMES := [op2.OP2_NUM_ESTS]string{"CUM_MEAN", "EMA_Q4"}
HAB_NAMES := [15]string{
	"H0_ECHO", "H1_SYNERGIA", "H2_VOID", "H3_METAMORPH", "H4_OUROBOROS",
	"H5_SILENT_BLOOM", "H6_FALSE_SPRING", "H7_SEASONS", "H8_EXILE_HIST",
	"H8R_EXILE_RECON", "D0_STILLWATER", "D1_TEMPEST", "D2_DESERT", "D3_DECEIVER", "D_DISC_REL_SHUFFLE",
}
TGEN_NAMES := [9]string{
	"HIST_FIXED", "E0_FIXED_PER", "E1_RAND_PHASE", "E2_RAND_DWELL",
	"E3_GEOMETRIC", "E4_CLUSTERED", "E5_SLOW_DRIFT", "E6_ABRUPT", "E7_STATIONARY",
}
REPLAY_NAMES := [op2.OP2_NUM_REPLAY_ARMS]string{
	"S0_NATURAL_V6", "S1_SELF_REPLAY", "S2_STATIC_TIMES", "S3_STATIC_TIME_ID",
	"S4_V6_STATIC_SCHED", "S5_RAND_MATCHED", "S6_SHUFFLED_MULTI",
}
TRANS_NAMES := [op2.OP2_NUM_TRANS_ARMS]string{
	"T0_NONE", "T1_COMPLETE", "T2_VISC_ONLY", "T3_UTIL_ONLY",
	"T4_TASK_K_ONLY", "T5_AGE_ONLY", "T6_VISC_PLUS_AGE", "T7_VISC_RESET",
	"T8_REL_SHUFFLE", "T9_RAND_VISC_MAG", "T10_SHAM", "T11_FIXED_CD",
}
DISC_NAMES := [7]string{
	"UNVISITED", "VISITED_UNRECOGNIZED", "RECOGNIZED_UNADOPTED",
	"ADOPTED_TRANSIENT", "ADOPTED_SUSTAINED", "FALSE_RECOGNITION", "FALSE_ADOPTION",
}

parse_u32_arg :: proc(s: string) -> u32 {
	v: u32 = 0
	for ch in s {
		if ch >= '0' && ch <= '9' { v = v * 10 + u32(ch - '0') }
	}
	return v
}

write_cell_json :: proc(sb: ^strings.Builder, c: ^op2.Cell_Agg2, p_name: string) {
	fmt.sbprintf(sb,
		"{{\"path\":\"%s\",\"arm\":\"%s\",\"est\":\"%s\",\"L\":%d,\"hab\":\"%s\",\"noise\":\"%s\",\"lives\":%d,\"ticks\":%d,\"hits\":%d,\"net\":%d,\"raw_r\":%d,\"regret\":%d,\"opp_regret\":%d,\"W\":%d,\"M\":%d,\"bad_crc\":%d,\"n_obs\":%d,\"T_probe\":%d,\"np_start\":%d,\"np_done\":%d,\"np_int\":%d,\"prod\":%d,\"unprod\":%d,\"sw\":%d,\"vis\":%d,\"rec\":%d,\"ado\":%d,\"sus\":%d,\"tv_c\":%d,\"tr_c\":%d,\"ta_c\":%d,\"tv_r\":%d,\"tr_r\":%d,\"ta_r\":%d,\"f_rec\":%d,\"f_ado\":%d,\"a_t\":%d,\"b_t\":%d,\"c_t\":%d,\"iv_sum\":%d,\"iv_cnt\":%d,\"inc_age_sum\":%d,\"inc_age_cnt\":%d,\"nu_b\":%d,\"tau_b\":%d,\"walsh_ops\":%d,\"cap_ops\":%d,\"donor_b\":%d,\"disc_hist\":[%d,%d,%d,%d,%d,%d,%d]}}",
		p_name, ARM_NAMES[int(c.arm)], EST_NAMES[int(c.est)], c.probe_len,
		HAB_NAMES[int(c.hab)], "CLEAN" if c.noise == .CLEAN else "CORRUPTED",
		c.lifetimes, c.ticks_per_life, c.hits_sum, c.net_util_sum, c.raw_reward_sum,
		c.regret_sum, c.opp_regret_sum, c.work_sum, c.comm_pkts_sum, c.bad_crc_sum,
		c.n_obs_sum, c.inv_ticks_sum, c.n_probe_start, c.n_probe_done, c.n_probe_int,
		c.prod_sum, c.unprod_sum, c.switches_sum,
		c.visited_cnt, c.recognized_cnt, c.adopted_cnt, c.sustained_cnt,
		c.tv_sum_cond, c.tr_sum_cond, c.ta_sum_cond,
		c.tv_rmst_sum, c.tr_rmst_sum, c.ta_rmst_sum,
		c.false_recog_sum, c.false_adopt_sum,
		c.a_ticks_sum, c.b_ticks_sum, c.coop_ticks_sum,
		c.interval_sum, c.interval_cnt, c.inc_age_sum, c.inc_age_cnt,
		c.final_nu_b_sum, c.final_tau_b_sum,
		c.walsh_ops_sum, c.cap_ops_sum, c.donor_bytes,
		c.disc_hist[0], c.disc_hist[1], c.disc_hist[2], c.disc_hist[3],
		c.disc_hist[4], c.disc_hist[5], c.disc_hist[6])
}

build_cfgs :: proc(path: op2.Exec_Path, windows: []u32, include_v8: bool = true) -> [dynamic]op2.Org2_Config {
	out := make([dynamic]op2.Org2_Config)
	max_arm := op2.OP2_NUM_ARMS if include_v8 else 8
	for ai in 0 ..< max_arm {
		arm := op2.Arm_Id(ai)
		for ei in 0 ..< op2.OP2_NUM_ESTS {
			est := op2.Estimator_Id(ei)
			// Skip redundant V8 x CUM_MEAN (V8 uses its own discounted estimator)
			if arm == .V8_DISC_UCB && est == .CUM_MEAN { continue }
			for w, wi in windows {
				// Skip redundant V0_FIXED across L > first window
				if arm == .V0_FIXED && wi > 0 { continue }
				append(&out, op2.default_cfg2(arm, est, path, w, .V_ASYM))
			}
		}
	}
	return out
}

main :: proc() {
	out_dir := "C:/orraea-odin-target/ophidian-articulus-v-a002/run1"
	r1_lives: u32 = 512
	n1_lives: u32 = 128
	n_ticks: u32 = 4096
	run_h8r := false
	for arg in os.args[1:] {
		if strings.has_prefix(arg, "--out=") { out_dir = arg[len("--out="):] }
		else if strings.has_prefix(arg, "--r1-lives=") { r1_lives = max(parse_u32_arg(arg[len("--r1-lives="):]), 16) }
		else if strings.has_prefix(arg, "--n1-lives=") { n1_lives = max(parse_u32_arg(arg[len("--n1-lives="):]), 16) }
		else if arg == "--with-h8r" { run_h8r = true }
	}

	t_all := time.now()
	fmt.printf("==========================================================================\n")
	fmt.printf("OPHIDIAN · ARTICULUS V-A002 · RECONCILIATIO (R1=%d, N1=%d, T=%d, H8R=%v)\n",
		r1_lives, n1_lives, n_ticks, run_h8r)
	fmt.printf("==========================================================================\n")

	led := op2.Ledger2{root = op2.OP2_CHAIN_SEED}
	recs: [24]op2.Ophidian2_Receipt_64
	n_recs := 0

	// ---- A002-B: Estimator Scale Parity Audit (REC-04) ----
	est_vecs := op2.run_estimator_parity_audit()
	fmt.printf("[A002-B · REC-04] Q4 scale vectors=%d | const+99: cum_q4=%d ema_q4=%d legacy_raw=%d (bonus=%d)\n",
		len(est_vecs), est_vecs[0].cum_q4, est_vecs[0].ema_q4, est_vecs[0].legacy_cum_raw, est_vecs[0].recon_bonus_q4)

	// ---- A002-C: Continuous Live-Donor Preflight PF-01..PF-15 (REC-02, REC-03) ----
	pf := op2.run_live_preflight()
	fmt.printf("[A002-C · PREFLIGHT] all_pass=%v | ECHO(W=%d C=%d) CAP_Y=%d | SYN(W=%d C=%d COOP=%d) | SEV=%d QUI=%d | FLIP=%d%% BADCRC=%d/%d | DELAY1=%d(%v) | NOFB=%d | PF09=%v PF11=%v PF12=%v PF13=%v PF15=%v\n",
		pf.all_passed, pf.pf04_walsh_echo_hits, pf.pf04_cap_echo_hits, pf.pf04_cap_yonly_hits,
		pf.pf05_walsh_syn_hits, pf.pf05_cap_syn_hits, pf.pf05_coop_syn_hits,
		pf.pf06_severed_syn_hits, pf.pf06_quiesced_syn_hits,
		pf.pf07_flip_match_pct, pf.pf07_bad_crc_drops, 384,
		pf.pf08_delay1_syn_hits, pf.pf08_delay1_ok, pf.pf10_feedback_off_hits,
		pf.pf09_inactive_e_zero, pf.pf11_replay_exact, pf.pf12_isolation_ok,
		pf.pf13_h5_obs_equiv, pf.pf15_drc_after_abl)
	recs[n_recs] = op2.Ophidian2_Receipt_64{
		result_u64 = u64(pf.pf05_coop_syn_hits), aux_u64 = u64(pf.pf06_severed_syn_hits),
		stage = 1, status = 0 if pf.all_passed else 1,
	}
	op2.seal_receipt2(&led, &recs[n_recs]); n_recs += 1

	dev_habs := [op2.OP2_NUM_DEV_HABS]op2.Habitat_Id{
		.H0_ECHO, .H1_SYNERGIA, .H2_VOID, .H3_METAMORPH,
		.H4_OUROBOROS, .H5_SILENT_BLOOM, .H6_FALSE_SPRING, .H7_SEASONS,
	}
	noises := [2]op2.Noise_Id{.CLEAN, .CORRUPTED}
	win_all := [3]u32{1, 8, 32}

	// ---- A002-E1: R1 Reconciled Reduced Tournament (V0..V8 x 2 ests x L={1,8,32} x 8 habs x 2 noise) ----
	t_r1 := time.now()
	r1_cfgs := build_cfgs(.R1_RECON, win_all[:], true)
	defer delete(r1_cfgs)
	r1_cells := op2.run_grid_parallel(r1_cfgs[:], dev_habs[:], noises[:], r1_lives, n_ticks, 0x5C00_0001)
	defer delete(r1_cells)
	r1_ms := max(i64(time.duration_milliseconds(time.since(t_r1))), 1)
	r1_tot_ticks := u64(len(r1_cells)) * u64(r1_lives) * u64(n_ticks)
	fmt.printf("[A002-E · R1] cells=%d ticks=%d ms=%d (%.1fM ticks/s)\n",
		len(r1_cells), r1_tot_ticks, r1_ms, f64(r1_tot_ticks) / (f64(r1_ms) * 1000.0))

	// ---- A002-E2: R0 Historical A001 Reference (EMA_Q4, L=8, CLEAN, correspondence check!) ----
	win_8 := [1]u32{8}
	r0_cfgs := build_cfgs(.R0_HIST, win_8[:], false)
	defer delete(r0_cfgs)
	r0_cells := op2.run_grid_parallel(r0_cfgs[:], dev_habs[:], noises[:1], min(r1_lives, 256), n_ticks, 0x5C00_0001)
	defer delete(r0_cells)

	// ---- A002-E3: N1 Continuous LIVE-DONOR Tournament (V0..V8 x 2 ests x L={1,8,32} x 8 habs x 2 noise) ----
	t_n1 := time.now()
	n1_cfgs := build_cfgs(.N1_LIVE_RECON, win_all[:], true)
	defer delete(n1_cfgs)
	n1_cells := op2.run_grid_parallel(n1_cfgs[:], dev_habs[:], noises[:], n1_lives, n_ticks, 0x5C00_0001)
	defer delete(n1_cells)
	n1_ms := max(i64(time.duration_milliseconds(time.since(t_n1))), 1)
	n1_tot_ticks := u64(len(n1_cells)) * u64(n1_lives) * u64(n_ticks)
	n1_pkts: u64 = 0; n1_wops: u64 = 0; n1_cops: u64 = 0
	for &c in n1_cells { n1_pkts += c.comm_pkts_sum; n1_wops += c.walsh_ops_sum; n1_cops += c.cap_ops_sum }
	fmt.printf("[A002-E · N1 LIVE] cells=%d ticks=%d ms=%d (%.1fM live-ticks/s, %.1fM pkts/s, wops=%d cops=%d)\n",
		len(n1_cells), n1_tot_ticks, n1_ms, f64(n1_tot_ticks) / (f64(n1_ms) * 1000.0),
		f64(n1_pkts) / (f64(n1_ms) * 1000.0), n1_wops, n1_cops)

	// Print headline N1 EMA_Q4 L=8 CLEAN table!
	fmt.printf("\n  [N1 LIVE · EMA_Q4 · L=8 · CLEAN] net/life & H5(vis/rec/ado/sus, Ta_rmst) & H2(T_probe)\n")
	for &c in n1_cells {
		if c.est == .EMA_Q4 && c.probe_len == 8 && c.noise == .CLEAN && c.hab == .H5_SILENT_BLOOM {
			fmt.printf("    %-14s | H5_net=%6d | v=%d%% r=%d%% a=%d%% s=%d%% Ta_rmst=%4d | f_rec=%d f_ado=%d\n",
				ARM_NAMES[int(c.arm)], c.net_util_sum / i64(n1_lives),
				(c.visited_cnt * 100) / u64(n1_lives), (c.recognized_cnt * 100) / u64(n1_lives),
				(c.adopted_cnt * 100) / u64(n1_lives), (c.sustained_cnt * 100) / u64(n1_lives),
				c.ta_rmst_sum / u64(n1_lives), c.false_recog_sum, c.false_adopt_sum)
		}
	}
	// Also print H7_SEASONS & H2_VOID for N1 L=8 CLEAN
	for &c in n1_cells {
		if c.est == .EMA_Q4 && c.probe_len == 8 && c.noise == .CLEAN && c.hab == .H7_SEASONS {
			fmt.printf("    %-14s | H7_net=%6d | inv=%4d | acc=%d%%\n",
				ARM_NAMES[int(c.arm)], c.net_util_sum / i64(n1_lives),
				c.inv_ticks_sum / u64(n1_lives),
				(c.hits_sum * 100) / (u64(n1_lives) * u64(n_ticks)))
		}
	}

	// ---- A002-E4: Matched-Resource Budget Frontier & Cost Sensitivity (REC-06) ----
	budgets := [3]u32{128, 256, 512}
	budget_arms := [5]op2.Arm_Id{.V1_FIXED_RATE, .V3_CUM_UCB, .V4_FRESH_UCB, .V5_FIXED_VISC, .V6_ACQ_VISC}
	b_rows := make([dynamic]op2.Cell_Agg2); defer delete(b_rows)
	for bgt in budgets {
		for arm in budget_arms {
			cfg := op2.default_cfg2(arm, .EMA_Q4, .N1_LIVE_RECON, 8, .V_ASYM)
			cfg.probe_budget = bgt
			c5 := op2.run_cell2(&cfg, .H5_SILENT_BLOOM, .CLEAN, n1_lives, n_ticks, 0xB600_0001)
			c7 := op2.run_cell2(&cfg, .H7_SEASONS, .CLEAN, n1_lives, n_ticks, 0xB700_0001, 192)
			append(&b_rows, c5); append(&b_rows, c7)
		}
	}
	cost_sets := [4]op2.Cost_Weights{{1, 2, 2}, {1, 0, 0}, {1, 4, 4}, {2, 2, 1}}
	cost_rows := make([dynamic]op2.Cell_Agg2); defer delete(cost_rows)
	cost_arms := [3]op2.Arm_Id{.V1_FIXED_RATE, .V5_FIXED_VISC, .V6_ACQ_VISC}
	for cw in cost_sets {
		for arm in cost_arms {
			cfg := op2.default_cfg2(arm, .EMA_Q4, .R1_RECON, 8, .V_ASYM)
			cfg.cost = cw
			append(&cost_rows, op2.run_cell2(&cfg, .H7_SEASONS, .CLEAN, 256, n_ticks, 0xC700_0001, 192))
		}
	}

	// ---- A002-F1: Matched-Schedule Causal Replay S0..S6 (REC-08) ----
	rep_r1, s1_r1_ok := op2.run_matched_schedule_replay(.R1_RECON, .H5_SILENT_BLOOM, 256, n_ticks, 0)
	rep_n1, s1_n1_ok := op2.run_matched_schedule_replay(.N1_LIVE_RECON, .H5_SILENT_BLOOM, 128, n_ticks, 0)
	rep_n1_h7, s1_h7_ok := op2.run_matched_schedule_replay(.N1_LIVE_RECON, .H7_SEASONS, 128, n_ticks, 192)
	fmt.printf("\n[A002-F · REC-08 REPLAY] S1_exact: R1_H5=%v N1_H5=%v N1_H7=%v\n", s1_r1_ok, s1_n1_ok, s1_h7_ok)
	for ri in 0 ..< op2.OP2_NUM_REPLAY_ARMS {
		fmt.printf("  %-18s | N1_H5 net=%6d pr=%3d ado=%3d | N1_H7 net=%6d pr=%3d\n",
			REPLAY_NAMES[ri], rep_n1[ri].net_util / 128, rep_n1[ri].probes_done / 128, rep_n1[ri].h5_ado_cnt,
			rep_n1_h7[ri].net_util / 128, rep_n1_h7[ri].probes_done / 128)
	}

	// ---- A002-F2: Developmental Transplantation T0..T11 across D1/D2/D3 + D_DISC (REC-09) ----
	tr_r1_d1, tr_r1_st, tr_r1_dt, _ := op2.run_transplant_suite(.R1_RECON, .D1_TEMPEST, 256)
	tr_n1_d1, tr_n1_st, tr_n1_dt, _ := op2.run_transplant_suite(.N1_LIVE_RECON, .D1_TEMPEST, 128)
	tr_n1_d2, _, tr_n1_d2t, _ := op2.run_transplant_suite(.N1_LIVE_RECON, .D2_DESERT, 128)
	tr_n1_d3, _, tr_n1_d3t, _ := op2.run_transplant_suite(.N1_LIVE_RECON, .D3_DECEIVER, 128)
	disc_r1 := op2.run_discriminating_rel_shuffle(.R1_RECON, 256)
	disc_n1 := op2.run_discriminating_rel_shuffle(.N1_LIVE_RECON, 128)
	fmt.printf("\n[A002-F · REC-09 TRANSPLANT N1 D1] dev_tauB: stat=%d fast=%d (D2=%d D3=%d)\n",
		tr_n1_st / 128, tr_n1_dt / 128, tr_n1_d2t / 128, tr_n1_d3t / 128)
	for ti in 0 ..< op2.OP2_NUM_TRANS_ARMS {
		fmt.printf("  %-17s | pr=%2d inv=%3d net=%6d sw=%2d\n",
			TRANS_NAMES[ti], tr_n1_d1[ti].probes_sum / 128, tr_n1_d1[ti].inv_sum / 128,
			tr_n1_d1[ti].net_sum / 128, tr_n1_d1[ti].switches_sum / 128)
	}
	fmt.printf("  [D_DISC SHUFFLE N1] dev_tauB=%d dev_tauCOOP=%d | unshuf_net=%d shuf_net=%d | unshuf_coop=%d shuf_coop=%d\n",
		disc_n1.dev_tau_b_sum / 128, disc_n1.dev_tau_coop_sum / 128,
		disc_n1.unshuf_net_sum / 128, disc_n1.shuf_net_sum / 128,
		disc_n1.unshuf_coop_t / 128, disc_n1.shuf_coop_t / 128)

	// ---- A002-G: Static V5 Sweep (dev only!) + Randomized E0..E7 Dynamics (REC-10) ----
	sw_nets_r1, best_tau_r1 := op2.run_v5_static_sweep(.R1_RECON, 256, n_ticks)
	sw_nets_n1, best_tau_n1 := op2.run_v5_static_sweep(.N1_LIVE_RECON, 64, n_ticks)
	e_rows_r1 := op2.run_randomized_seasons(.R1_RECON, 256, n_ticks, best_tau_r1)
	e_rows_n1 := op2.run_randomized_seasons(.N1_LIVE_RECON, 64, n_ticks, best_tau_n1)
	fmt.printf("\n[A002-G · REC-10] best_v5_tau: R1=%d N1=%d\n", best_tau_r1, best_tau_n1)
	for gi in 0 ..< op2.OP2_NUM_E_GENS {
		r := e_rows_n1[gi]
		fmt.printf("  %-14s | V1=%6d V3=%6d V4=%6d V5*=%6d V6=%6d V8=%6d\n",
			TGEN_NAMES[gi + 1], r.v1_net / 64, r.v3_net / 64, r.v4_net / 64, r.v5_net / 64, r.v6_net / 64, r.v8_net / 64)
	}

	// ---- Paired Lifetime Samples for Bootstrap 95% CIs (REC-14) on H7_SEASONS & H5_SILENT_BLOOM ----
	pair_n: u32 = 256
	p_h7_v6 := make([]i64, pair_n); defer delete(p_h7_v6)
	p_h7_v5 := make([]i64, pair_n); defer delete(p_h7_v5)
	p_h7_v1 := make([]i64, pair_n); defer delete(p_h7_v1)
	p_h7_v3 := make([]i64, pair_n); defer delete(p_h7_v3)
	p_h7_v4 := make([]i64, pair_n); defer delete(p_h7_v4)
	p_h7_v8 := make([]i64, pair_n); defer delete(p_h7_v8)
	p_h7_r1 := make([]i64, pair_n); defer delete(p_h7_r1)
	{
		c6 := op2.default_cfg2(.V6_ACQ_VISC, .EMA_Q4, .N1_LIVE_RECON, 8, .V_ASYM)
		c5 := op2.default_cfg2(.V5_FIXED_VISC, .EMA_Q4, .N1_LIVE_RECON, 8, .V_ASYM); c5.fixed_tau = best_tau_n1
		c1 := op2.default_cfg2(.V1_FIXED_RATE, .EMA_Q4, .N1_LIVE_RECON, 8, .V_ASYM)
		c3 := op2.default_cfg2(.V3_CUM_UCB, .EMA_Q4, .N1_LIVE_RECON, 8, .V_ASYM)
		c4 := op2.default_cfg2(.V4_FRESH_UCB, .EMA_Q4, .N1_LIVE_RECON, 8, .V_ASYM)
		c8 := op2.default_cfg2(.V8_DISC_UCB, .EMA_Q4, .N1_LIVE_RECON, 8, .V_ASYM)
		cr := op2.default_cfg2(.V6_ACQ_VISC, .EMA_Q4, .R1_RECON, 8, .V_ASYM)
		_ = op2.run_cell2(&c6, .H7_SEASONS, .CLEAN, pair_n, n_ticks, 0x9A17_0001, 0, .E2_RAND_DWELL, p_h7_v6)
		_ = op2.run_cell2(&c5, .H7_SEASONS, .CLEAN, pair_n, n_ticks, 0x9A17_0001, 0, .E2_RAND_DWELL, p_h7_v5)
		_ = op2.run_cell2(&c1, .H7_SEASONS, .CLEAN, pair_n, n_ticks, 0x9A17_0001, 0, .E2_RAND_DWELL, p_h7_v1)
		_ = op2.run_cell2(&c3, .H7_SEASONS, .CLEAN, pair_n, n_ticks, 0x9A17_0001, 0, .E2_RAND_DWELL, p_h7_v3)
		_ = op2.run_cell2(&c4, .H7_SEASONS, .CLEAN, pair_n, n_ticks, 0x9A17_0001, 0, .E2_RAND_DWELL, p_h7_v4)
		_ = op2.run_cell2(&c8, .H7_SEASONS, .CLEAN, pair_n, n_ticks, 0x9A17_0001, 0, .E2_RAND_DWELL, p_h7_v8)
		_ = op2.run_cell2(&cr, .H7_SEASONS, .CLEAN, pair_n, n_ticks, 0x9A17_0001, 0, .E2_RAND_DWELL, p_h7_r1)
	}

	// ---- A002-H: Fresh Sealed H8R_EXILE_RECON (ONLY when --with-h8r is passed AFTER freeze!) ----
	h8r_r1 := make([dynamic]op2.Cell_Agg2); defer delete(h8r_r1)
	h8r_n1 := make([dynamic]op2.Cell_Agg2); defer delete(h8r_n1)
	h8_hist_n1 := make([dynamic]op2.Cell_Agg2); defer delete(h8_hist_n1)
	if run_h8r {
		fmt.printf("\n[A002-H · SEALED H8R_EXILE_RECON (CORRUPTED, frozen candidate vlaw=V_ASYM, best_v5_tau=%d)]\n", best_tau_n1)
		for ai in 0 ..< op2.OP2_NUM_ARMS {
			arm := op2.Arm_Id(ai)
			cr := op2.default_cfg2(arm, .EMA_Q4, .R1_RECON, 8, .V_ASYM)
			cn := op2.default_cfg2(arm, .EMA_Q4, .N1_LIVE_RECON, 8, .V_ASYM)
			if arm == .V5_FIXED_VISC { cr.fixed_tau = best_tau_r1; cn.fixed_tau = best_tau_n1 }
			ar := op2.run_cell2(&cr, .H8R_EXILE_RECON, .CORRUPTED, 256, n_ticks, 0x88AA_0001)
			an := op2.run_cell2(&cn, .H8R_EXILE_RECON, .CORRUPTED, 128, n_ticks, 0x88AA_0001)
			ah := op2.run_cell2(&cn, .H8_EXILE_HIST, .CORRUPTED, 128, n_ticks, 0xE817_E001)
			append(&h8r_r1, ar); append(&h8r_n1, an); append(&h8_hist_n1, ah)
			fmt.printf("  %-14s | H8R_R1=%6d (sus=%3d%%) | H8R_N1=%6d (sus=%3d%%) | H8_HIST_N1=%6d\n",
				ARM_NAMES[ai], ar.net_util_sum / 256, (ar.sustained_cnt * 100) / 256,
				an.net_util_sum / 128, (an.sustained_cnt * 100) / 128, ah.net_util_sum / 128)
		}
	}

	// ---- Seal frozen candidate + receipts via live cbwa-v2 ----
	frozen_cfg := op2.default_cfg2(.V6_ACQ_VISC, .EMA_Q4, .N1_LIVE_RECON, 8, .V_ASYM)
	cfg_raw := transmute([size_of(op2.Org2_Config)]u8)frozen_cfg
	recs[n_recs] = op2.Ophidian2_Receipt_64{
		result_u64 = u64(best_tau_n1), aux_u64 = u64(len(n1_cells)),
		net_util_i64 = disc_n1.unshuf_net_sum - disc_n1.shuf_net_sum,
		lifetimes = n1_lives, stage = 4, arm = 6, hab = 9 if run_h8r else 7, status = 0,
	}
	op2.seal_receipt2(&led, &recs[n_recs]); n_recs += 1
	cok, cbytes, csha := op2.op2_cbwa_seal(cfg_raw[:], recs[:n_recs])
	total_ms := max(i64(time.duration_milliseconds(time.since(t_all))), 1)
	fmt.printf("\n[CBWA-V2] ok=%v bytes=%d | TOTAL_MS=%d | ROOT=%016x\n", cok, cbytes, total_ms, led.root)

	// ---- Write full deterministic JSON receipt ----
	sb: strings.Builder
	strings.builder_init(&sb); defer strings.builder_destroy(&sb)
	strings.write_string(&sb, "{\n  \"campaign\": \"ophidian-articulus-v-a002\",\n")
	fmt.sbprintf(&sb, "  \"final_chain_root\": \"%016x\",\n  \"total_ms\": %d,\n  \"r1_ms\": %d,\n  \"n1_ms\": %d,\n", led.root, total_ms, r1_ms, n1_ms)
	fmt.sbprintf(&sb, "  \"r1_lives\": %d,\n  \"n1_lives\": %d,\n  \"n_ticks\": %d,\n  \"run_h8r\": %v,\n", r1_lives, n1_lives, n_ticks, run_h8r)
	fmt.sbprintf(&sb, "  \"r1_total_ticks\": %d,\n  \"n1_total_ticks\": %d,\n  \"n1_total_pkts\": %d,\n  \"n1_walsh_ops\": %d,\n  \"n1_cap_ops\": %d,\n",
		r1_tot_ticks, n1_tot_ticks, n1_pkts, n1_wops, n1_cops)
	fmt.sbprintf(&sb, "  \"live_body_bytes\": %d,\n  \"reduced_k_bytes\": %d,\n  \"soma_core_bytes\": %d,\n",
		size_of(op2.Live_Body), size_of(op2.Reduced_Task_K), size_of(op2.Soma2_Core))
	fmt.sbprintf(&sb, "  \"cbwa_ok\": %v,\n  \"cbwa_bytes\": %d,\n  \"cbwa_sha256\": \"", cok, cbytes)
	for b in csha { fmt.sbprintf(&sb, "%02x", b) }
	strings.write_string(&sb, "\",\n")
	fmt.sbprintf(&sb, "  \"best_v5_tau_r1\": %d,\n  \"best_v5_tau_n1\": %d,\n", best_tau_r1, best_tau_n1)
	fmt.sbprintf(&sb, "  \"s1_exact_r1_h5\": %v,\n  \"s1_exact_n1_h5\": %v,\n  \"s1_exact_n1_h7\": %v,\n", s1_r1_ok, s1_n1_ok, s1_h7_ok)

	// Estimator parity vectors
	strings.write_string(&sb, "  \"est_vectors\": [\n")
	for v, i in est_vecs {
		fmt.sbprintf(&sb, "    {{\"name\":\"%s\",\"cum_sum\":%d,\"n\":%d,\"cum_q4\":%d,\"ema_q4\":%d,\"legacy_raw\":%d,\"legacy_bonus\":%d,\"recon_bonus_q4\":%d,\"exact_q4_ref\":%d}}%s\n",
			v.name, v.cum_sum, v.n_pulls, v.cum_q4, v.ema_q4, v.legacy_cum_raw, v.legacy_bonus, v.recon_bonus_q4, v.exact_q4_ref,
			"," if i < len(est_vecs) - 1 else "")
	}
	strings.write_string(&sb, "  ],\n")

	// Preflight
	fmt.sbprintf(&sb, "  \"preflight\": {{\"all_passed\":%v,\"pf02_walsh_ops\":%d,\"pf02_cap_ops\":%d,\"pf03_persistent_ok\":%v,\"pf04_walsh_echo\":%d,\"pf04_cap_echo\":%d,\"pf04_cap_yonly\":%d,\"pf05_walsh_syn\":%d,\"pf05_cap_syn\":%d,\"pf05_coop_syn\":%d,\"pf06_severed_syn\":%d,\"pf06_quiesced_syn\":%d,\"pf07_flip_pct\":%d,\"pf07_bad_crc_drops\":%d,\"pf07_bad_crc_hits\":%d,\"pf08_delay1_hits\":%d,\"pf08_delay1_ok\":%v,\"pf09_inactive_zero\":%v,\"pf10_nofb_hits\":%d,\"pf11_replay_exact\":%v,\"pf12_isolation_ok\":%v,\"pf13_h5_obs_equiv\":%v,\"pf14_pkts_sealed\":%d,\"pf14_pkts_delivered\":%d,\"pf15_drc_after_abl\":%v}},\n",
		pf.all_passed, pf.pf02_walsh_ops, pf.pf02_cap_ops, pf.pf03_persistent_ok,
		pf.pf04_walsh_echo_hits, pf.pf04_cap_echo_hits, pf.pf04_cap_yonly_hits,
		pf.pf05_walsh_syn_hits, pf.pf05_cap_syn_hits, pf.pf05_coop_syn_hits,
		pf.pf06_severed_syn_hits, pf.pf06_quiesced_syn_hits,
		pf.pf07_flip_match_pct, pf.pf07_bad_crc_drops, pf.pf07_bad_crc_hits,
		pf.pf08_delay1_syn_hits, pf.pf08_delay1_ok, pf.pf09_inactive_e_zero,
		pf.pf10_feedback_off_hits, pf.pf11_replay_exact, pf.pf12_isolation_ok,
		pf.pf13_h5_obs_equiv, pf.pf14_pkts_sealed, pf.pf14_pkts_delivered, pf.pf15_drc_after_abl)

	// R0, R1, N1 cells
	strings.write_string(&sb, "  \"r0_cells\": [\n")
	for &c, i in r0_cells { strings.write_string(&sb, "    "); write_cell_json(&sb, &c, "R0"); strings.write_string(&sb, ",\n" if i < len(r0_cells) - 1 else "\n") }
	strings.write_string(&sb, "  ],\n  \"r1_cells\": [\n")
	for &c, i in r1_cells { strings.write_string(&sb, "    "); write_cell_json(&sb, &c, "R1"); strings.write_string(&sb, ",\n" if i < len(r1_cells) - 1 else "\n") }
	strings.write_string(&sb, "  ],\n  \"n1_cells\": [\n")
	for &c, i in n1_cells { strings.write_string(&sb, "    "); write_cell_json(&sb, &c, "N1"); strings.write_string(&sb, ",\n" if i < len(n1_cells) - 1 else "\n") }
	strings.write_string(&sb, "  ],\n  \"budget_rows\": [\n")
	for &c, i in b_rows { strings.write_string(&sb, "    "); write_cell_json(&sb, &c, "N1_BGT"); strings.write_string(&sb, ",\n" if i < len(b_rows) - 1 else "\n") }
	strings.write_string(&sb, "  ],\n  \"cost_rows\": [\n")
	for &c, i in cost_rows { strings.write_string(&sb, "    "); write_cell_json(&sb, &c, "R1_COST"); strings.write_string(&sb, ",\n" if i < len(cost_rows) - 1 else "\n") }
	strings.write_string(&sb, "  ],\n")

	// Replay S0..S6
	write_rep :: proc(sb: ^strings.Builder, name: string, rows: []op2.Replay_Row) {
		fmt.sbprintf(sb, "  \"%s\": [\n", name)
		for r, i in rows {
			fmt.sbprintf(sb, "    {{\"arm\":\"%s\",\"net\":%d,\"pr\":%d,\"inv\":%d,\"rec\":%d,\"ado\":%d,\"sus\":%d,\"s1_ok\":%v}}%s\n",
				REPLAY_NAMES[i], r.net_util, r.probes_done, r.inv_ticks, r.h5_rec_cnt, r.h5_ado_cnt, r.h5_sus_cnt, r.s1_exact_ok,
				"," if i < len(rows) - 1 else "")
		}
		strings.write_string(sb, "  ],\n")
	}
	write_rep(&sb, "replay_r1_h5", rep_r1[:])
	write_rep(&sb, "replay_n1_h5", rep_n1[:])
	write_rep(&sb, "replay_n1_h7", rep_n1_h7[:])

	// Transplants T0..T11
	write_tr :: proc(sb: ^strings.Builder, name: string, rows: []op2.Trans_Row, st, dt: u64, n: u32) {
		fmt.sbprintf(sb, "  \"%s\": {{\"n\":%d,\"stat_tau_b\":%d,\"donor_tau_b\":%d,\"arms\":[\n", name, n, st, dt)
		for r, i in rows {
			fmt.sbprintf(sb, "    {{\"arm\":\"%s\",\"pr\":%d,\"inv\":%d,\"net\":%d,\"hits\":%d,\"iv_sum\":%d,\"iv_cnt\":%d,\"sw\":%d}}%s\n",
				TRANS_NAMES[i], r.probes_sum, r.inv_sum, r.net_sum, r.hits_sum, r.interval_sum, r.interval_cnt, r.switches_sum,
				"," if i < len(rows) - 1 else "")
		}
		strings.write_string(sb, "  ]},\n")
	}
	write_tr(&sb, "trans_r1_d1", tr_r1_d1[:], tr_r1_st, tr_r1_dt, 256)
	write_tr(&sb, "trans_n1_d1", tr_n1_d1[:], tr_n1_st, tr_n1_dt, 128)
	write_tr(&sb, "trans_n1_d2", tr_n1_d2[:], tr_n1_st, tr_n1_d2t, 128)
	write_tr(&sb, "trans_n1_d3", tr_n1_d3[:], tr_n1_st, tr_n1_d3t, 128)
	fmt.sbprintf(&sb, "  \"disc_shuffle_r1\": {{\"n\":%d,\"tau_b\":%d,\"tau_coop\":%d,\"nu_b\":%d,\"nu_coop\":%d,\"unshuf_net\":%d,\"shuf_net\":%d,\"unshuf_pr\":%d,\"shuf_pr\":%d,\"unshuf_coop\":%d,\"shuf_coop\":%d}},\n",
		disc_r1.n_lives, disc_r1.dev_tau_b_sum, disc_r1.dev_tau_coop_sum, disc_r1.dev_nu_b_sum, disc_r1.dev_nu_coop_sum,
		disc_r1.unshuf_net_sum, disc_r1.shuf_net_sum, disc_r1.unshuf_probes, disc_r1.shuf_probes, disc_r1.unshuf_coop_t, disc_r1.shuf_coop_t)
	fmt.sbprintf(&sb, "  \"disc_shuffle_n1\": {{\"n\":%d,\"tau_b\":%d,\"tau_coop\":%d,\"nu_b\":%d,\"nu_coop\":%d,\"unshuf_net\":%d,\"shuf_net\":%d,\"unshuf_pr\":%d,\"shuf_pr\":%d,\"unshuf_coop\":%d,\"shuf_coop\":%d}},\n",
		disc_n1.n_lives, disc_n1.dev_tau_b_sum, disc_n1.dev_tau_coop_sum, disc_n1.dev_nu_b_sum, disc_n1.dev_nu_coop_sum,
		disc_n1.unshuf_net_sum, disc_n1.shuf_net_sum, disc_n1.unshuf_probes, disc_n1.shuf_probes, disc_n1.unshuf_coop_t, disc_n1.shuf_coop_t)

	// V5 static sweep & E0..E7
	strings.write_string(&sb, "  \"v5_sweep_r1\": [")
	for v, i in sw_nets_r1 { fmt.sbprintf(&sb, "%d%s", v, "," if i < 9 else "") }
	strings.write_string(&sb, "],\n  \"v5_sweep_n1\": [")
	for v, i in sw_nets_n1 { fmt.sbprintf(&sb, "%d%s", v, "," if i < 9 else "") }
	strings.write_string(&sb, "],\n  \"e_gens_r1\": [\n")
	for r, i in e_rows_r1 {
		fmt.sbprintf(&sb, "    {{\"gen\":\"%s\",\"v1\":%d,\"v3\":%d,\"v4\":%d,\"v5\":%d,\"v6\":%d,\"v8\":%d,\"v5_inv\":%d,\"v6_inv\":%d,\"v8_inv\":%d}}%s\n",
			TGEN_NAMES[int(r.tgen)], r.v1_net, r.v3_net, r.v4_net, r.v5_net, r.v6_net, r.v8_net, r.v5_inv, r.v6_inv, r.v8_inv,
			"," if i < op2.OP2_NUM_E_GENS - 1 else "")
	}
	strings.write_string(&sb, "  ],\n  \"e_gens_n1\": [\n")
	for r, i in e_rows_n1 {
		fmt.sbprintf(&sb, "    {{\"gen\":\"%s\",\"v1\":%d,\"v3\":%d,\"v4\":%d,\"v5\":%d,\"v6\":%d,\"v8\":%d,\"v5_inv\":%d,\"v6_inv\":%d,\"v8_inv\":%d}}%s\n",
			TGEN_NAMES[int(r.tgen)], r.v1_net, r.v3_net, r.v4_net, r.v5_net, r.v6_net, r.v8_net, r.v5_inv, r.v6_inv, r.v8_inv,
			"," if i < op2.OP2_NUM_E_GENS - 1 else "")
	}
	strings.write_string(&sb, "  ],\n")

	// Paired bootstrap arrays (N1 E2_RAND_DWELL)
	write_i64_arr :: proc(sb: ^strings.Builder, name: string, arr: []i64) {
		fmt.sbprintf(sb, "  \"%s\": [", name)
		for v, i in arr { fmt.sbprintf(sb, "%d%s", v, "," if i < len(arr) - 1 else "") }
		strings.write_string(sb, "],\n")
	}
	write_i64_arr(&sb, "pair_e2_n1_v6", p_h7_v6)
	write_i64_arr(&sb, "pair_e2_n1_v5", p_h7_v5)
	write_i64_arr(&sb, "pair_e2_n1_v1", p_h7_v1)
	write_i64_arr(&sb, "pair_e2_n1_v3", p_h7_v3)
	write_i64_arr(&sb, "pair_e2_n1_v4", p_h7_v4)
	write_i64_arr(&sb, "pair_e2_n1_v8", p_h7_v8)
	write_i64_arr(&sb, "pair_e2_r1_v6", p_h7_r1)

	// H8R & H8_HIST
	strings.write_string(&sb, "  \"h8r_r1\": [\n")
	for &c, i in h8r_r1 { strings.write_string(&sb, "    "); write_cell_json(&sb, &c, "R1_H8R"); strings.write_string(&sb, ",\n" if i < len(h8r_r1) - 1 else "\n") }
	strings.write_string(&sb, "  ],\n  \"h8r_n1\": [\n")
	for &c, i in h8r_n1 { strings.write_string(&sb, "    "); write_cell_json(&sb, &c, "N1_H8R"); strings.write_string(&sb, ",\n" if i < len(h8r_n1) - 1 else "\n") }
	strings.write_string(&sb, "  ],\n  \"h8_hist_n1\": [\n")
	for &c, i in h8_hist_n1 { strings.write_string(&sb, "    "); write_cell_json(&sb, &c, "N1_H8_HIST"); strings.write_string(&sb, ",\n" if i < len(h8_hist_n1) - 1 else "\n") }
	strings.write_string(&sb, "  ]\n}\n")

	_ = os.write_entire_file(fmt.tprintf("%s/ophidian_a002_results.json", out_dir), transmute([]u8)strings.to_string(sb))
}
