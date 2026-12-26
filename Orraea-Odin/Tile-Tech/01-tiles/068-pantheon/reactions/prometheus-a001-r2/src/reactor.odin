package prometheus_r2

// ============================================================================
// PANTHEON-PROMETHEUS-a001-R2 · Layer I · The Living Wire
// Principal 600-Second Multi-Threaded Reactor + Fixed-Count Deterministic Replay
//
// Zero float, zero `do`, zero donor edits, strict multi-history retention,
// exact rational comparisons (u128 cross-multiply), strict holdout isolation.
// ============================================================================

import "core:fmt"
import "core:os"
import "core:strconv"
import "core:strings"
import "core:sync"
import "core:thread"
import "core:time"

DEV_SEED_BASE     :: u64(100_000_000_000)
PHASE2_SEED_BASE  :: u64(200_000_000_000)
PHASE3_SEED_BASE  :: u64(300_000_000_000)
PHASE4_SEED_BASE  :: u64(400_000_000_000)
HOLDOUT_SEED_BASE :: u64(900_000_000_000)
REPLAY_SEED_BASE  :: u64(950_000_000_000)
WORKER_SEED_STRIDE:: u64(10_000_000_000)

NUM_WORKERS       :: 8
MAX_POP_CONFIGS   :: 384
NUM_RETAINED      :: 12
NUM_ABLATION_ARMS :: 14

ABLATION_ARMS := [NUM_ABLATION_ARMS]Arm_Kind{
	.QST_ALONE,
	.WV_ALONE,
	.DIRECT_FUSION,
	.DIRECT_CALL,
	.NO_FEEDBACK,
	.STATIC_TOPO,
	.PREDET_TOPO,
	.OBS_A_REMOVED,
	.OBS_B_REMOVED,
	.NO_LINEAGE,
	.NO_RETRACT_EXPIRE,
	.QST_ONEHOT_CTRL,
	.SPSC_TRANSPORT,
	.AXON_C2,
}

Config_Record :: struct {
	cfg:              Reaction_Config,
	canon_id:         u64,
	origin_phase:     u8,
	label:            string,
	histories_eval:   u64,
	cnt:              Run_Counters,
	hab_corr_num:     [16]u64,
	hab_corr_den:     [16]u64,
	hab_hist_cnt:     [16]u64,
}

Paired_Record :: struct {
	specimen_idx:     int,
	arm:              Arm_Kind,
	habitat:          Habitat_Id,
	pairs:            u64,
	wins:             u64,
	ties:             u64,
	losses:           u64,
	base_corr_num:    u64,
	base_corr_den:    u64,
	arm_corr_num:     u64,
	arm_corr_den:     u64,
	base_wire_bytes:  u64,
	arm_wire_bytes:   u64,
	base_qst_tr:      u64,
	arm_qst_tr:       u64,
}

Habitat_Agg :: struct {
	trials:          u64,
	histories:       u64,
	err_a_ticks:     u64,
	err_b_ticks:     u64,
	both_err_ticks:  u64,
	shock_ticks:     u64,
	storm_ticks:     u64,
	storm_lag1_both: u64,
	delay_sum:       u64,
	reorder_ticks:   u64,
	dup_ticks:       u64,
	disconnect_ticks:u64,
	outage_a_ticks:  u64,
	outage_b_ticks:  u64,
	conflict_ticks:  u64,
	corrupt_ticks:   u64,
	retract_ticks:   u64,
	total_ticks:     u64,
	corr_num:        u64,
	corr_den:        u64,
}

Phase_Timing :: struct {
	phase_id:       int,
	name:           string,
	target_ms:      i64,
	actual_ms:      i64,
	trials:         u64,
	histories:      u64,
	configs_tested: u64,
	cnt:            Run_Counters,
}

// Exact rational > comparison (ZERO float, ZERO truncation!)
rat_gt :: #force_inline proc "contextless" (an, ad, bn, bd: u64) -> bool {
	if ad == 0 { return false }
	if bd == 0 { return an > 0 }
	return u128(an) * u128(bd) > u128(bn) * u128(ad)
}

// Exact basis-points integer formatting (0..10000, cold reporting only!)
rat_bp :: proc "contextless" (num, den: u64) -> u64 {
	if den == 0 { return 0 }
	return u64((u128(num) * 10000) / u128(den))
}

// ---- Build Initial Calibration & Exploration Candidate Population ----
build_initial_population :: proc(pop: ^[MAX_POP_CONFIGS]Config_Record) -> (n_pop: int) {
	add_cfg :: proc(pop: ^[MAX_POP_CONFIGS]Config_Record, n: ^int, cfg: Reaction_Config, phase: u8, lbl: string) {
		if n^ >= MAX_POP_CONFIGS { return }
		cid := config_canonical_id(cfg)
		for i in 0 ..< n^ {
			if pop[i].canon_id == cid { return }
		}
		pop[n^] = Config_Record{cfg = cfg, canon_id = cid, origin_phase = phase, label = lbl}
		n^ += 1
	}

	// 1. Canonical R01..R05 cores across C0, C1, C2 and QST K=16/64/256
	for r_i in 0 ..< 5 {
		rxn := Reaction_Id(r_i)
		base := default_full_config(rxn)
		for cp in 0 ..< 3 {
			c := base
			c.comm_policy = Comm_Policy(cp)
			add_cfg(pop, &n_pop, c, 1, fmt.aprintf("%s_%s_K%d", REACTION_NAMES[r_i], COMM_NAMES[cp], c.qst_k))
		}
		// SPSC transport variant
		cs := base; cs.transport = .SPSC_RING; cs.topo_mode = .STATIC
		add_cfg(pop, &n_pop, cs, 1, fmt.aprintf("%s_SPSC_K%d", REACTION_NAMES[r_i], cs.qst_k))
		// K=64 and K=256 variants
		c64 := base; c64.qst_k = 64
		add_cfg(pop, &n_pop, c64, 1, fmt.aprintf("%s_K64", REACTION_NAMES[r_i]))
		c256 := base; c256.qst_k = 256
		add_cfg(pop, &n_pop, c256, 1, fmt.aprintf("%s_K256", REACTION_NAMES[r_i]))
		// WALSHVEIL ODD_PARITY (8-probe) variant when B enabled
		if base.enable_obs_b {
			co := base; co.wv_label_odd = true
			add_cfg(pop, &n_pop, co, 1, fmt.aprintf("%s_WV_OddParity", REACTION_NAMES[r_i]))
		}
	}

	// 2. Key baseline & control configurations included in initial calibration
	b_r02 := default_full_config(.R02_DUAL_OBS)
	add_cfg(pop, &n_pop, make_arm_config(b_r02, .QST_ALONE), 1, "Ctrl_QST_Alone")
	add_cfg(pop, &n_pop, make_arm_config(b_r02, .WV_ALONE), 1, "Ctrl_WV_Alone")
	add_cfg(pop, &n_pop, make_arm_config(b_r02, .DIRECT_FUSION), 1, "Ctrl_Direct_Fusion")
	add_cfg(pop, &n_pop, make_arm_config(b_r02, .DIRECT_CALL), 1, "Ctrl_Direct_Call")
	add_cfg(pop, &n_pop, make_arm_config(b_r02, .QST_ONEHOT_CTRL), 1, "Ctrl_QST_OneHot")

	// 3. Phase II broad randomized single-factor variations across R01..R05 (up to 160 distinct configs!)
	rng := r2_rng_seed(0x5048_4153_4532_0001)
	ks := [3]u16{16, 64, 256}
	hbs := [4]u16{0, 8, 16, 32}
	ttls := [4]u16{12, 24, 48, 128}
	drains := [3]u8{2, 4, 8}

	for iter in 0 ..< 220 {
		if n_pop >= 160 { break }
		rxn := Reaction_Id(int(r2_rng_u64(&rng) % 5))
		c := default_full_config(rxn)
		c.qst_k = ks[int(r2_rng_u64(&rng) % 3)]
		c.qst_sign = .EITHER if ((r2_rng_u64(&rng) & 1) == 0) else .KNOWN
		c.qst_eager = ((r2_rng_u64(&rng) & 7) == 0)
		c.wv_label_odd = ((r2_rng_u64(&rng) & 3) == 0)
		c.comm_policy = Comm_Policy(int(r2_rng_u64(&rng) % 3))
		c.transport = .SPSC_RING if ((r2_rng_u64(&rng) & 3) == 0) else .XBAR_3VC
		if c.transport == .XBAR_3VC {
			c.topo_mode = Topology_Mode(int(r2_rng_u64(&rng) % 3))
		} else {
			c.topo_mode = .STATIC
		}
		c.heartbeat_ticks = hbs[int(r2_rng_u64(&rng) & 3)]
		c.expire_ttl = ttls[int(r2_rng_u64(&rng) & 3)]
		c.drain_cap = drains[int(r2_rng_u64(&rng) % 3)]
		c.use_gs_weight = ((r2_rng_u64(&rng) & 3) != 0)
		c.use_dendrite = ((r2_rng_u64(&rng) & 7) != 0)
		c.use_feedback = ((r2_rng_u64(&rng) & 7) != 0)
		c.use_lineage = ((r2_rng_u64(&rng) & 7) != 0)
		c.use_retract_exp = ((r2_rng_u64(&rng) & 7) != 0)
		c.adapt_err_thr = u8(3 + int(r2_rng_u64(&rng) % 5))
		c.adapt_conf_thr = u8(2 + int(r2_rng_u64(&rng) % 5))
		c.slot_switch_thr = u8(2 + int(r2_rng_u64(&rng) % 4))
		add_cfg(pop, &n_pop, c, 2, fmt.aprintf("P2_M%03d_%s", iter, REACTION_NAMES[int(rxn)]))
	}
	return n_pop
}

// Single-parameter mutation of a high-performing parent (clean attribution, no coupled assignments!)
mutate_single_param :: proc(parent: Reaction_Config, rng: ^R2_Rng) -> (child: Reaction_Config, field_name: string) {
	child = parent
	which := int(r2_rng_u64(rng) % 10)
	switch which {
	case 0:
		hbs := [5]u16{0, 6, 12, 20, 32}
		child.heartbeat_ticks = hbs[int(r2_rng_u64(rng) % 5)]
		field_name = "heartbeat"
	case 1:
		ttls := [5]u16{8, 16, 24, 48, 128}
		child.expire_ttl = ttls[int(r2_rng_u64(rng) % 5)]
		field_name = "expire_ttl"
	case 2:
		drains := [4]u8{1, 2, 4, 8}
		child.drain_cap = drains[int(r2_rng_u64(rng) & 3)]
		field_name = "drain_cap"
	case 3:
		child.comm_policy = Comm_Policy(int(r2_rng_u64(rng) % 3))
		field_name = "comm_policy"
	case 4:
		if child.transport == .XBAR_3VC {
			child.topo_mode = Topology_Mode(int(r2_rng_u64(rng) % 3))
		}
		field_name = "topo_mode"
	case 5:
		child.adapt_err_thr = u8(3 + int(r2_rng_u64(rng) % 5))
		field_name = "adapt_err_thr"
	case 6:
		child.adapt_conf_thr = u8(2 + int(r2_rng_u64(rng) % 5))
		field_name = "adapt_conf_thr"
	case 7:
		child.slot_switch_thr = u8(1 + int(r2_rng_u64(rng) % 5))
		field_name = "slot_switch_thr"
	case 8:
		child.wv_label_odd = !child.wv_label_odd
		field_name = "wv_label_odd"
	case:
		child.use_gs_weight = !child.use_gs_weight
		field_name = "use_gs_weight"
	}
	return child, field_name
}

// ---- Multi-Threaded Worker Batch Execution (Disjoint Seed Space, Zero Data Races) ----
Worker_Phase_Ctx :: struct {
	worker_id:     int,
	phase_id:      int,
	stop_flag:     ^bool, // atomic-read monotonic deadline flag
	pop:           ^[MAX_POP_CONFIGS]Config_Record,
	cfg_start:     int,
	cfg_end:       int,
	seed_base:     u64,
	hist_len:      int,
	// Worker-local accumulators (merged deterministically after join!)
	local_cnt:     Run_Counters,
	local_habs:    [16]Habitat_Agg,
	cfg_corr_num:  [MAX_POP_CONFIGS]u64,
	cfg_corr_den:  [MAX_POP_CONFIGS]u64,
	cfg_hists:     [MAX_POP_CONFIGS]u64,
	cfg_hab_num:   [MAX_POP_CONFIGS][16]u64,
	cfg_hab_den:   [MAX_POP_CONFIGS][16]u64,
	cfg_hab_hists: [MAX_POP_CONFIGS][16]u64,
	cfg_cnts:      [MAX_POP_CONFIGS]Run_Counters,
	histories_run: u64,
}

accum_hab_stats :: proc "contextless" (ha: ^Habitat_Agg, hist: ^Env_History, corr_n, corr_d: u64) {
	ha.trials += 1
	ha.histories += 1
	ha.err_a_ticks += u64(hist.stats.err_a_ticks)
	ha.err_b_ticks += u64(hist.stats.err_b_ticks)
	ha.both_err_ticks += u64(hist.stats.both_err_ticks)
	ha.shock_ticks += u64(hist.stats.shock_ticks)
	ha.storm_ticks += u64(hist.stats.storm_ticks)
	ha.storm_lag1_both += u64(hist.stats.storm_lag1_both)
	ha.delay_sum += u64(hist.stats.delay_sum)
	ha.reorder_ticks += u64(hist.stats.reorder_ticks)
	ha.dup_ticks += u64(hist.stats.dup_ticks)
	ha.disconnect_ticks += u64(hist.stats.disconnect_ticks)
	ha.outage_a_ticks += u64(hist.stats.outage_a_ticks)
	ha.outage_b_ticks += u64(hist.stats.outage_b_ticks)
	ha.conflict_ticks += u64(hist.stats.conflict_ticks)
	ha.corrupt_ticks += u64(hist.stats.corrupt_ticks)
	ha.retract_ticks += u64(hist.stats.retract_ticks)
	ha.total_ticks += u64(hist.length)
	ha.corr_num += corr_n
	ha.corr_den += corr_d
}

worker_eval_loop :: proc(t: ^thread.Thread) {
	ctx := (^Worker_Phase_Ctx)(t.data)
	hist: Env_History
	span := max(1, ctx.cfg_end - ctx.cfg_start)
	round: u64 = 0
	for !sync.atomic_load(ctx.stop_flag) {
		ci := ctx.cfg_start + int((round + u64(ctx.worker_id)) % u64(span))
		cfg := ctx.pop[ci].cfg
		// Stride-alias-free uniform 16-habitat cycling across EVERY config regardless of span!
		cycle := round / u64(span)
		hab_i := int((cycle + u64(ctx.worker_id) * 3) & 15)
		hab := Habitat_Id(hab_i)
		seed := ctx.seed_base + u64(ctx.worker_id) * WORKER_SEED_STRIDE + round
		generate_history(&hist, hab, seed, ctx.hist_len, cfg.qst_k, cfg.qst_sign)
		rc := run_reaction_on_history(&hist, cfg, {})

		counters_add(&ctx.local_cnt, &rc)
		counters_add(&ctx.cfg_cnts[ci], &rc)
		ctx.cfg_corr_num[ci] += rc.correct_num
		ctx.cfg_corr_den[ci] += rc.correct_den
		ctx.cfg_hists[ci] += 1
		ctx.cfg_hab_num[ci][hab_i] += rc.correct_num
		ctx.cfg_hab_den[ci][hab_i] += rc.correct_den
		ctx.cfg_hab_hists[ci][hab_i] += 1
		accum_hab_stats(&ctx.local_habs[hab_i], &hist, rc.correct_num, rc.correct_den)
		ctx.histories_run += 1
		round += 1
	}
}

// ---- Phase IV Matched Paired Ablation Worker ----
Worker_Paired_Ctx :: struct {
	worker_id:     int,
	stop_flag:     ^bool,
	retained:      ^[NUM_RETAINED]Reaction_Config,
	seed_base:     u64,
	hist_len:      int,
	local_cnt:     Run_Counters,
	local_habs:    [16]Habitat_Agg,
	pairs:         [NUM_RETAINED][NUM_ABLATION_ARMS][16]Paired_Record,
	histories_run: u64,
}

worker_paired_loop :: proc(t: ^thread.Thread) {
	ctx := (^Worker_Paired_Ctx)(t.data)
	hist: Env_History
	round: u64 = 0
	for !sync.atomic_load(ctx.stop_flag) {
		si := int((round + u64(ctx.worker_id)) % NUM_RETAINED)
		hab_i := int((round / NUM_RETAINED + u64(ctx.worker_id) * 3) & 15)
		hab := Habitat_Id(hab_i)
		base_cfg := ctx.retained[si]
		seed := ctx.seed_base + u64(ctx.worker_id) * WORKER_SEED_STRIDE + round
		// Pre-generate ONE immutable history shared by base_cfg AND ALL 14 ablation arms!
		generate_history(&hist, hab, seed, ctx.hist_len, base_cfg.qst_k, base_cfg.qst_sign)
		ctx.histories_run += 1

		base_rc := run_reaction_on_history(&hist, base_cfg, {})
		counters_add(&ctx.local_cnt, &base_rc)
		accum_hab_stats(&ctx.local_habs[hab_i], &hist, base_rc.correct_num, base_rc.correct_den)

		for ai in 0 ..< NUM_ABLATION_ARMS {
			if sync.atomic_load(ctx.stop_flag) { break }
			arm_cfg := make_arm_config(base_cfg, ABLATION_ARMS[ai])
			arm_rc := run_reaction_on_history(&hist, arm_cfg, {})
			counters_add(&ctx.local_cnt, &arm_rc)

			pr := &ctx.pairs[si][ai][hab_i]
			pr.specimen_idx = si
			pr.arm = ABLATION_ARMS[ai]
			pr.habitat = hab
			pr.pairs += 1
			if base_rc.correct_num > arm_rc.correct_num {
				pr.wins += 1
			} else if base_rc.correct_num == arm_rc.correct_num {
				pr.ties += 1
			} else {
				pr.losses += 1
			}
			pr.base_corr_num += base_rc.correct_num
			pr.base_corr_den += base_rc.correct_den
			pr.arm_corr_num  += arm_rc.correct_num
			pr.arm_corr_den  += arm_rc.correct_den
			pr.base_wire_bytes += base_rc.wire_bytes
			pr.arm_wire_bytes  += arm_rc.wire_bytes
			pr.base_qst_tr     += base_rc.qst_transforms
			pr.arm_qst_tr      += arm_rc.qst_transforms
		}
		round += 1
	}
}

// ---- Phase V Frozen Holdout Worker (STRICTLY ISOLATED SEED BAND 90,000,000+) ----
HOLDOUT_ARMS :: 6
HOLDOUT_ARM_KINDS := [HOLDOUT_ARMS]Arm_Kind{
	.FULL_DENDRITE_AXON,
	.QST_ALONE,
	.WV_ALONE,
	.DIRECT_FUSION,
	.DIRECT_CALL,
	.STATIC_TOPO,
}

Worker_Holdout_Ctx :: struct {
	worker_id:     int,
	stop_flag:     ^bool,
	frozen:        ^[NUM_RETAINED]Reaction_Config,
	seed_base:     u64,
	hist_len:      int,
	local_cnt:     Run_Counters,
	corr_num:      [NUM_RETAINED][HOLDOUT_ARMS][16]u64,
	corr_den:      [NUM_RETAINED][HOLDOUT_ARMS][16]u64,
	trials_cnt:    [NUM_RETAINED][HOLDOUT_ARMS][16]u64,
	wire_bytes:    [NUM_RETAINED][HOLDOUT_ARMS][16]u64,
	histories_run: u64,
}

worker_holdout_loop :: proc(t: ^thread.Thread) {
	ctx := (^Worker_Holdout_Ctx)(t.data)
	hist: Env_History
	round: u64 = 0
	for !sync.atomic_load(ctx.stop_flag) {
		si := int((round + u64(ctx.worker_id)) % NUM_RETAINED)
		hab_i := int((round / NUM_RETAINED + u64(ctx.worker_id) * 5) & 15)
		hab := Habitat_Id(hab_i)
		base_cfg := ctx.frozen[si]
		seed := ctx.seed_base + u64(ctx.worker_id) * WORKER_SEED_STRIDE + round
		generate_history(&hist, hab, seed, ctx.hist_len, base_cfg.qst_k, base_cfg.qst_sign)
		ctx.histories_run += 1

		for ai in 0 ..< HOLDOUT_ARMS {
			if sync.atomic_load(ctx.stop_flag) { break }
			c := base_cfg if ai == 0 else make_arm_config(base_cfg, HOLDOUT_ARM_KINDS[ai])
			rc := run_reaction_on_history(&hist, c, {})
			counters_add(&ctx.local_cnt, &rc)
			ctx.corr_num[si][ai][hab_i] += rc.correct_num
			ctx.corr_den[si][ai][hab_i] += rc.correct_den
			ctx.trials_cnt[si][ai][hab_i] += 1
			ctx.wire_bytes[si][ai][hab_i] += rc.wire_bytes
		}
		round += 1
	}
}

// Run a timed parallel eval phase (Phases I, II, III)
run_eval_phase :: proc(
	phase_id: int,
	name: string,
	dur_ms: i64,
	pop: ^[MAX_POP_CONFIGS]Config_Record,
	cfg_start, cfg_end: int,
	seed_base: u64,
	hist_len: int,
	habs_global: ^[16]Habitat_Agg,
) -> (pt: Phase_Timing) {
	pt.phase_id = phase_id
	pt.name = name
	pt.target_ms = dur_ms
	pt.configs_tested = u64(max(0, cfg_end - cfg_start))

	stop_flag := false
	wctxs := make([]Worker_Phase_Ctx, NUM_WORKERS)
	defer delete(wctxs)
	threads: [NUM_WORKERS]^thread.Thread

	t0 := time.now()
	for w in 0 ..< NUM_WORKERS {
		wctxs[w].worker_id = w
		wctxs[w].phase_id = phase_id
		wctxs[w].stop_flag = &stop_flag
		wctxs[w].pop = pop
		wctxs[w].cfg_start = cfg_start
		wctxs[w].cfg_end = cfg_end
		wctxs[w].seed_base = seed_base
		wctxs[w].hist_len = hist_len
		th := thread.create(worker_eval_loop)
		th.data = &wctxs[w]
		threads[w] = th
		thread.start(th)
	}

	for {
		elapsed := time.duration_milliseconds(time.since(t0))
		if i64(elapsed) >= dur_ms { break }
		rem := dur_ms - i64(elapsed)
		sleep_ms := min(rem, i64(25))
		time.sleep(time.Duration(sleep_ms) * time.Millisecond)
	}
	sync.atomic_store(&stop_flag, true)

	for w in 0 ..< NUM_WORKERS {
		thread.join(threads[w])
		thread.destroy(threads[w])
	}
	pt.actual_ms = i64(time.duration_milliseconds(time.since(t0)))

	// Deterministic merge in worker order 0..NUM_WORKERS-1
	for w in 0 ..< NUM_WORKERS {
		counters_add(&pt.cnt, &wctxs[w].local_cnt)
		pt.trials += wctxs[w].local_cnt.trials
		pt.histories += wctxs[w].histories_run
		for ci in cfg_start ..< cfg_end {
			if wctxs[w].cfg_hists[ci] > 0 {
				counters_add(&pop[ci].cnt, &wctxs[w].cfg_cnts[ci])
				pop[ci].histories_eval += wctxs[w].cfg_hists[ci]
				for h in 0 ..< 16 {
					pop[ci].hab_corr_num[h] += wctxs[w].cfg_hab_num[ci][h]
					pop[ci].hab_corr_den[h] += wctxs[w].cfg_hab_den[ci][h]
					pop[ci].hab_hist_cnt[h] += wctxs[w].cfg_hab_hists[ci][h]
				}
			}
		}
		for h in 0 ..< 16 {
			dst := &habs_global[h]
			src := &wctxs[w].local_habs[h]
			dst.trials += src.trials
			dst.histories += src.histories
			dst.err_a_ticks += src.err_a_ticks
			dst.err_b_ticks += src.err_b_ticks
			dst.both_err_ticks += src.both_err_ticks
			dst.shock_ticks += src.shock_ticks
			dst.storm_ticks += src.storm_ticks
			dst.storm_lag1_both += src.storm_lag1_both
			dst.delay_sum += src.delay_sum
			dst.reorder_ticks += src.reorder_ticks
			dst.dup_ticks += src.dup_ticks
			dst.disconnect_ticks += src.disconnect_ticks
			dst.outage_a_ticks += src.outage_a_ticks
			dst.outage_b_ticks += src.outage_b_ticks
			dst.conflict_ticks += src.conflict_ticks
			dst.corrupt_ticks += src.corrupt_ticks
			dst.retract_ticks += src.retract_ticks
			dst.total_ticks += src.total_ticks
			dst.corr_num += src.corr_num
			dst.corr_den += src.corr_den
		}
	}
	return pt
}

// Deterministic multi-history candidate retention (Section 14: NEVER single-trial selection!)
select_retained_specimens :: proc(
	pop: ^[MAX_POP_CONFIGS]Config_Record,
	n_pop: int,
	out_indices: ^[NUM_RETAINED]int,
	out_roles: ^[NUM_RETAINED]string,
) -> (roster_digest: u64) {
	chosen := [NUM_RETAINED]int{-1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1}
	cnt := 0

	already :: proc(chosen: ^[NUM_RETAINED]int, cnt: int, idx: int) -> bool {
		for i in 0 ..< cnt { if chosen[i] == idx { return true } }
		return false
	}

	pick_best :: proc(
		pop: ^[MAX_POP_CONFIGS]Config_Record, n_pop: int, chosen: ^[NUM_RETAINED]int, cnt: int,
		filter_rxn: int, filter_hab: int, require_dendrite: bool, require_dual_obs: bool, require_adaptive: bool, require_spsc: bool, require_k256: bool,
	) -> int {
		best := -1
		for i in 0 ..< n_pop {
			if already(chosen, cnt, i) { continue }
			// Mandatory multi-history & cross-habitat coverage guard!
			if pop[i].histories_eval < 16 { continue }
			c := pop[i].cfg
			if c.transport == .DIRECT_CALL { continue } // retain genuine AXON living-wire specimens
			if filter_rxn >= 0 && int(c.reaction) != filter_rxn { continue }
			if require_dendrite && !c.use_dendrite { continue }
			if require_dual_obs && !(c.enable_obs_a && c.enable_obs_b) { continue }
			if require_adaptive && c.topo_mode != .ADAPTIVE { continue }
			if require_spsc && c.transport != .SPSC_RING { continue }
			if require_k256 && c.qst_k != 256 { continue }
			if filter_hab < 0 {
				all16 := true
				for h in 0 ..< 16 { if pop[i].hab_hist_cnt[h] == 0 { all16 = false; break } }
				if !all16 { continue }
			} else if pop[i].hab_hist_cnt[filter_hab] < 4 {
				continue
			}

			num := pop[i].hab_corr_num[filter_hab] if filter_hab >= 0 else pop[i].cnt.correct_num
			den := pop[i].hab_corr_den[filter_hab] if filter_hab >= 0 else pop[i].cnt.correct_den
			if den == 0 { continue }
			if best < 0 {
				best = i
			} else {
				bnum := pop[best].hab_corr_num[filter_hab] if filter_hab >= 0 else pop[best].cnt.correct_num
				bden := pop[best].hab_corr_den[filter_hab] if filter_hab >= 0 else pop[best].cnt.correct_den
				if rat_gt(num, den, bnum, bden) || (u128(num) * u128(bden) == u128(bnum) * u128(den) && pop[i].canon_id < pop[best].canon_id) {
					best = i
				}
			}
		}
		return best
	}

	add_slot :: proc(chosen: ^[NUM_RETAINED]int, roles: ^[NUM_RETAINED]string, cnt: ^int, idx: int, role: string) {
		if idx >= 0 && cnt^ < NUM_RETAINED {
			chosen[cnt^] = idx
			roles[cnt^] = role
			cnt^ += 1
		}
	}

	// 1. Overall 4-organ generalist champion (full AXON + DENDRITE + QST-V3 + WALSHVEIL)
	add_slot(&chosen, out_roles, &cnt, pick_best(pop, n_pop, &chosen, cnt, -1, -1, true, true, false, false, false), "Generalist_Champion")
	// 2..6. Best per reaction R01..R05
	add_slot(&chosen, out_roles, &cnt, pick_best(pop, n_pop, &chosen, cnt, 0, -1, true, false, false, false, false), "R01_Living_Wire_Champion")
	add_slot(&chosen, out_roles, &cnt, pick_best(pop, n_pop, &chosen, cnt, 1, -1, true, true,  false, false, false), "R02_Dual_Observation_Champion")
	add_slot(&chosen, out_roles, &cnt, pick_best(pop, n_pop, &chosen, cnt, 2, -1, true, true,  false, false, false), "R03_Competitive_Memory_Champion")
	add_slot(&chosen, out_roles, &cnt, pick_best(pop, n_pop, &chosen, cnt, 3, -1, true, true,  false, false, false), "R04_Lineage_Contradiction_Champion")
	add_slot(&chosen, out_roles, &cnt, pick_best(pop, n_pop, &chosen, cnt, 4, -1, true, true,  true,  false, false), "R05_Adaptive_Topology_Champion")
	// 7..12. Habitat & architectural specialists (Complementary, Disagreement, Outage, Recurring, SPSC, High-K256)
	add_slot(&chosen, out_roles, &cnt, pick_best(pop, n_pop, &chosen, cnt, -1, int(Habitat_Id.H07_COMPLEMENTARY), true, true,  false, false, false), "Specialist_H07_Complementary")
	add_slot(&chosen, out_roles, &cnt, pick_best(pop, n_pop, &chosen, cnt, -1, int(Habitat_Id.H08_OBSERVER_DISAGREE), true, true, false, false, false), "Specialist_H08_Disagreement")
	add_slot(&chosen, out_roles, &cnt, pick_best(pop, n_pop, &chosen, cnt, -1, int(Habitat_Id.H09_OBSERVER_OUTAGE), true, true, false, false, false), "Specialist_H09_Outage")
	add_slot(&chosen, out_roles, &cnt, pick_best(pop, n_pop, &chosen, cnt, -1, int(Habitat_Id.H15_RECURRING), true, true, false, false, false), "Specialist_H15_Recurring")
	add_slot(&chosen, out_roles, &cnt, pick_best(pop, n_pop, &chosen, cnt, -1, -1, true, true,  false, true,  false), "Specialist_AXON_SPSC")
	add_slot(&chosen, out_roles, &cnt, pick_best(pop, n_pop, &chosen, cnt, -1, -1, true, true,  false, false, true),  "Specialist_QST_K256")

	// Fill any remaining slot deterministically from best unchosen multi-history candidates
	for cnt < NUM_RETAINED {
		idx := pick_best(pop, n_pop, &chosen, cnt, -1, -1, false, false, false, false, false)
		if idx < 0 { idx = cnt % n_pop }
		add_slot(&chosen, out_roles, &cnt, idx, fmt.aprintf("Frontier_Specimen_%02d", cnt))
	}

	roster_digest = u64(0xF02E_57ED_2026_0001)
	for i in 0 ..< NUM_RETAINED {
		out_indices[i] = chosen[i]
		roster_digest = r2_mix64(roster_digest, pop[chosen[i]].canon_id)
	}
	return roster_digest
}

// ---- Fixed-Count Deterministic Replay Verification (Section 17) ----
run_deterministic_replay :: proc(
	out_dir: string,
	retained: ^[NUM_RETAINED]Reaction_Config,
	roles: ^[NUM_RETAINED]string,
) -> (all_match: bool, digest: u64) {
	all_match = true
	digest = u64(0xDE7E_2314_5232_0001)

	sb: strings.Builder
	strings.builder_init(&sb)
	strings.write_string(&sb, "{\n  \"campaign\": \"prometheus-a001-r2\",\n  \"mode\": \"fixed_count_deterministic_replay\",\n  \"histories_per_specimen\": 16,\n  \"history_length\": 128,\n  \"specimens\": [\n")

	for si in 0 ..< NUM_RETAINED {
		cfg := retained[si]
		c1, c2: Run_Counters
		h_dig1, h_dig2: u64 = 1, 1
		t_dig1, t_dig2: u64 = 1, 1
		hist: Env_History
		for hi in 0 ..< 16 {
			seed := REPLAY_SEED_BASE + u64(si) * 64 + u64(hi)
			generate_history(&hist, Habitat_Id(hi), seed, 128, cfg.qst_k, cfg.qst_sign)
			r1 := run_reaction_on_history(&hist, cfg, {})
			counters_add(&c1, &r1)
			h_dig1 = r2_mix64(h_dig1, hist.history_digest)
			t_dig1 = r2_mix64(t_dig1, r1.trajectory_digest)

			// Independent second clean execution from scratch
			generate_history(&hist, Habitat_Id(hi), seed, 128, cfg.qst_k, cfg.qst_sign)
			r2 := run_reaction_on_history(&hist, cfg, {})
			counters_add(&c2, &r2)
			h_dig2 = r2_mix64(h_dig2, hist.history_digest)
			t_dig2 = r2_mix64(t_dig2, r2.trajectory_digest)
		}
		match := (h_dig1 == h_dig2) && (t_dig1 == t_dig2) &&
			(c1.correct_num == c2.correct_num) && (c1.correct_den == c2.correct_den) &&
			(c1.axon_actual_enqueues == c2.axon_actual_enqueues) &&
			(c1.axon_actual_deliveries == c2.axon_actual_deliveries) &&
			(c1.conservation_violations == 0) && (c2.conservation_violations == 0)
		if !match { all_match = false }
		digest = r2_mix64(digest, t_dig1 ~ h_dig1)
		comma := "," if si < NUM_RETAINED - 1 else ""
		fmt.sbprintf(&sb, "    {{\"idx\": %d, \"role\": \"%s\", \"canon_id\": \"%016x\", \"exact_match\": %v, \"hist_digest\": \"%016x\", \"traj_digest\": \"%016x\", \"correct_num\": %d, \"correct_den\": %d, \"enqueued\": %d, \"delivered\": %d, \"pending\": %d, \"cons_viol\": %d}}%s\n",
			si, roles[si], config_canonical_id(cfg), match, h_dig1, t_dig1, c1.correct_num, c1.correct_den, c1.axon_actual_enqueues, c1.axon_actual_deliveries, c1.axon_pending_at_end, c1.conservation_violations, comma)
	}
	fmt.sbprintf(&sb, "  ],\n  \"all_exact_match\": %v,\n  \"replay_suite_digest\": \"%016x\"\n}}\n", all_match, digest)
	path := fmt.tprintf("%s/DETERMINISTIC-REPLAY.json", out_dir)
	_ = os.write_entire_file(path, transmute([]u8)strings.to_string(sb))
	strings.builder_destroy(&sb)
	return all_match, digest
}

// ---- Principal 600-Second Reactor Orchestrator ----
run_principal_reactor :: proc(out_dir: string, total_seconds: i64) -> bool {
	// 0. Mandatory Preflight Gate (BLOCKS reactor if ANY PF00..PF17 fails!)
	pf := run_full_preflight(out_dir)
	fmt.printf("[PREFLIGHT] %d/%d passed | negative controls %d/%d detected | adapter ~%d ns/conv\n",
		pf.pf_passed, pf.pf_count, pf.neg_caught, pf.neg_count, pf.adapter_ns_per_conv)
	for i in 0 ..< 18 {
		r := pf.results[i]
		fmt.printf("  %-4s %-38s %-4s | %s\n", r.id, r.name, "PASS" if r.passed else "FAIL", r.observed)
	}
	if !pf.all_pf_pass || !pf.all_neg_ctrl_caught {
		fmt.println("[BLOCKED] Mandatory causal preflight failed. Principal reactor will NOT start.")
		return false
	}

	// Phase durations scaled from 600 s (default 60/180/180/120/60 s)
	p1_ms := (total_seconds * 1000 * 10) / 100 // 60 s at 600 s
	p2_ms := (total_seconds * 1000 * 30) / 100 // 180 s at 600 s
	p3_ms := (total_seconds * 1000 * 30) / 100 // 180 s at 600 s
	p4_ms := (total_seconds * 1000 * 20) / 100 // 120 s at 600 s
	p5_ms := (total_seconds * 1000) - (p1_ms + p2_ms + p3_ms + p4_ms) // 60 s at 600 s

	pop := new([MAX_POP_CONFIGS]Config_Record)
	defer free(pop)
	n_pop := build_initial_population(pop)
	n_p1_end := min(n_pop, 48) // initial calibration set
	habs_global: [16]Habitat_Agg
	phases: [5]Phase_Timing

	t_reactor_start := time.now()

	// ---- PHASE I: Calibration & Initial Population (60 s) ----
	fmt.printf("[PHASE I]   Starting (%d ms, %d initial configs, %d workers)...\n", p1_ms, n_p1_end, NUM_WORKERS)
	phases[0] = run_eval_phase(1, "Phase_I_Calibration", p1_ms, pop, 0, n_p1_end, DEV_SEED_BASE, 128, &habs_global)
	fmt.printf("[PHASE I]   Done in %d ms | trials=%d histories=%d cons_viol=%d\n",
		phases[0].actual_ms, phases[0].trials, phases[0].histories, phases[0].cnt.conservation_violations)

	// ---- PHASE II: Broad Exploration within R01-R05 (180 s) ----
	fmt.printf("[PHASE II]  Starting (%d ms, %d broad configs, %d workers)...\n", p2_ms, n_pop, NUM_WORKERS)
	phases[1] = run_eval_phase(2, "Phase_II_Broad_Exploration", p2_ms, pop, 0, n_pop, PHASE2_SEED_BASE, 128, &habs_global)
	fmt.printf("[PHASE II]  Done in %d ms | trials=%d histories=%d cons_viol=%d\n",
		phases[1].actual_ms, phases[1].trials, phases[1].histories, phases[1].cnt.conservation_violations)

	// ---- PHASE III: Single-Parameter Mutation & Adaptive Comm Exploration (180 s) ----
	// Generate up to 128 single-parameter mutants from top Phase I+II parents!
	mut_start := n_pop
	mut_rng := r2_rng_seed(0x5048_4153_4533_0001)
	// Pick top 16 parents across reactions & habitats
	top_parents: [NUM_RETAINED]int
	tmp_roles: [NUM_RETAINED]string
	_ = select_retained_specimens(pop, n_pop, &top_parents, &tmp_roles)
	for m in 0 ..< 160 {
		if n_pop >= MAX_POP_CONFIGS { break }
		pi := top_parents[m % NUM_RETAINED]
		child, fname := mutate_single_param(pop[pi].cfg, &mut_rng)
		cid := config_canonical_id(child)
		dup := false
		for j in 0 ..< n_pop { if pop[j].canon_id == cid { dup = true; break } }
		if !dup {
			pop[n_pop] = Config_Record{cfg = child, canon_id = cid, origin_phase = 3, label = fmt.aprintf("P3_Mut_%s_%03d", fname, m)}
			n_pop += 1
		}
	}
	fmt.printf("[PHASE III] Starting (%d ms, %d mutants + %d total configs)...\n", p3_ms, n_pop - mut_start, n_pop)
	phases[2] = run_eval_phase(3, "Phase_III_Mutation_And_Adaptive", p3_ms, pop, mut_start, n_pop, PHASE3_SEED_BASE, 128, &habs_global)
	fmt.printf("[PHASE III] Done in %d ms | trials=%d histories=%d cons_viol=%d\n",
		phases[2].actual_ms, phases[2].trials, phases[2].histories, phases[2].cnt.conservation_violations)

	// ---- RETAIN & FREEZE CANDIDATE ROSTER BEFORE PHASE IV/V ----
	ret_indices: [NUM_RETAINED]int
	ret_roles: [NUM_RETAINED]string
	roster_digest := select_retained_specimens(pop, n_pop, &ret_indices, &ret_roles)
	retained_cfgs: [NUM_RETAINED]Reaction_Config
	for i in 0 ..< NUM_RETAINED { retained_cfgs[i] = pop[ret_indices[i]].cfg }
	fmt.printf("[ROSTER]    Selected %d multi-history specimens (digest=%016x)\n", NUM_RETAINED, roster_digest)

	// ---- PHASE IV: Hostile Habitats & Matched Paired Ablations (120 s) ----
	fmt.printf("[PHASE IV]  Starting (%d ms, %d specimens x %d matched ablation arms)...\n", p4_ms, NUM_RETAINED, NUM_ABLATION_ARMS)
	p4_stop := false
	p4_ctxs := make([]Worker_Paired_Ctx, NUM_WORKERS)
	defer delete(p4_ctxs)
	p4_threads: [NUM_WORKERS]^thread.Thread
	t4 := time.now()
	for w in 0 ..< NUM_WORKERS {
		p4_ctxs[w].worker_id = w
		p4_ctxs[w].stop_flag = &p4_stop
		p4_ctxs[w].retained = &retained_cfgs
		p4_ctxs[w].seed_base = PHASE4_SEED_BASE
		p4_ctxs[w].hist_len = 128
		th := thread.create(worker_paired_loop)
		th.data = &p4_ctxs[w]
		p4_threads[w] = th
		thread.start(th)
	}
	for {
		el := i64(time.duration_milliseconds(time.since(t4)))
		if el >= p4_ms { break }
		time.sleep(time.Duration(min(p4_ms - el, i64(25))) * time.Millisecond)
	}
	sync.atomic_store(&p4_stop, true)
	for w in 0 ..< NUM_WORKERS {
		thread.join(p4_threads[w])
		thread.destroy(p4_threads[w])
	}
	phases[3].phase_id = 4
	phases[3].name = "Phase_IV_Hostile_Paired_Ablations"
	phases[3].target_ms = p4_ms
	phases[3].actual_ms = i64(time.duration_milliseconds(time.since(t4)))
	phases[3].configs_tested = u64(NUM_RETAINED * (NUM_ABLATION_ARMS + 1))

	paired_agg := new([NUM_RETAINED][NUM_ABLATION_ARMS][16]Paired_Record)
	defer free(paired_agg)
	for w in 0 ..< NUM_WORKERS {
		counters_add(&phases[3].cnt, &p4_ctxs[w].local_cnt)
		phases[3].trials += p4_ctxs[w].local_cnt.trials
		phases[3].histories += p4_ctxs[w].histories_run
		for si in 0 ..< NUM_RETAINED {
			for ai in 0 ..< NUM_ABLATION_ARMS {
				for hi in 0 ..< 16 {
					s := &p4_ctxs[w].pairs[si][ai][hi]
					d := &paired_agg[si][ai][hi]
					d.specimen_idx = si; d.arm = ABLATION_ARMS[ai]; d.habitat = Habitat_Id(hi)
					d.pairs += s.pairs; d.wins += s.wins; d.ties += s.ties; d.losses += s.losses
					d.base_corr_num += s.base_corr_num; d.base_corr_den += s.base_corr_den
					d.arm_corr_num  += s.arm_corr_num;  d.arm_corr_den  += s.arm_corr_den
					d.base_wire_bytes += s.base_wire_bytes; d.arm_wire_bytes += s.arm_wire_bytes
					d.base_qst_tr += s.base_qst_tr; d.arm_qst_tr += s.arm_qst_tr
				}
			}
		}
		for hi in 0 ..< 16 {
			dst := &habs_global[hi]; src := &p4_ctxs[w].local_habs[hi]
			dst.trials += src.trials; dst.histories += src.histories
			dst.err_a_ticks += src.err_a_ticks; dst.err_b_ticks += src.err_b_ticks; dst.both_err_ticks += src.both_err_ticks
			dst.shock_ticks += src.shock_ticks; dst.storm_ticks += src.storm_ticks; dst.storm_lag1_both += src.storm_lag1_both
			dst.delay_sum += src.delay_sum; dst.reorder_ticks += src.reorder_ticks; dst.dup_ticks += src.dup_ticks
			dst.disconnect_ticks += src.disconnect_ticks; dst.outage_a_ticks += src.outage_a_ticks; dst.outage_b_ticks += src.outage_b_ticks
			dst.conflict_ticks += src.conflict_ticks; dst.corrupt_ticks += src.corrupt_ticks; dst.retract_ticks += src.retract_ticks
			dst.total_ticks += src.total_ticks; dst.corr_num += src.corr_num; dst.corr_den += src.corr_den
		}
	}
	fmt.printf("[PHASE IV]  Done in %d ms | trials=%d histories=%d cons_viol=%d\n",
		phases[3].actual_ms, phases[3].trials, phases[3].histories, phases[3].cnt.conservation_violations)

	// ---- PHASE V: Frozen Holdout Evaluation (60 s, STRICTLY ISOLATED SEED BAND 90,000,000+) ----
	fmt.printf("[PHASE V]   Starting FROZEN HOLDOUT (%d ms, digest=%016x)...\n", p5_ms, roster_digest)
	p5_stop := false
	p5_ctxs := make([]Worker_Holdout_Ctx, NUM_WORKERS)
	defer delete(p5_ctxs)
	p5_threads: [NUM_WORKERS]^thread.Thread
	t5 := time.now()
	for w in 0 ..< NUM_WORKERS {
		p5_ctxs[w].worker_id = w
		p5_ctxs[w].stop_flag = &p5_stop
		p5_ctxs[w].frozen = &retained_cfgs
		p5_ctxs[w].seed_base = HOLDOUT_SEED_BASE
		p5_ctxs[w].hist_len = 128
		th := thread.create(worker_holdout_loop)
		th.data = &p5_ctxs[w]
		p5_threads[w] = th
		thread.start(th)
	}
	for {
		el := i64(time.duration_milliseconds(time.since(t5)))
		if el >= p5_ms { break }
		time.sleep(time.Duration(min(p5_ms - el, i64(25))) * time.Millisecond)
	}
	sync.atomic_store(&p5_stop, true)
	for w in 0 ..< NUM_WORKERS {
		thread.join(p5_threads[w])
		thread.destroy(p5_threads[w])
	}
	phases[4].phase_id = 5
	phases[4].name = "Phase_V_Frozen_Holdout"
	phases[4].target_ms = p5_ms
	phases[4].actual_ms = i64(time.duration_milliseconds(time.since(t5)))
	phases[4].configs_tested = u64(NUM_RETAINED * HOLDOUT_ARMS)

	ho_num := new([NUM_RETAINED][HOLDOUT_ARMS][16]u64); defer free(ho_num)
	ho_den := new([NUM_RETAINED][HOLDOUT_ARMS][16]u64); defer free(ho_den)
	ho_tr  := new([NUM_RETAINED][HOLDOUT_ARMS][16]u64); defer free(ho_tr)
	ho_wb  := new([NUM_RETAINED][HOLDOUT_ARMS][16]u64); defer free(ho_wb)
	for w in 0 ..< NUM_WORKERS {
		counters_add(&phases[4].cnt, &p5_ctxs[w].local_cnt)
		phases[4].trials += p5_ctxs[w].local_cnt.trials
		phases[4].histories += p5_ctxs[w].histories_run
		for si in 0 ..< NUM_RETAINED {
			for ai in 0 ..< HOLDOUT_ARMS {
				for hi in 0 ..< 16 {
					ho_num[si][ai][hi] += p5_ctxs[w].corr_num[si][ai][hi]
					ho_den[si][ai][hi] += p5_ctxs[w].corr_den[si][ai][hi]
					ho_tr[si][ai][hi]  += p5_ctxs[w].trials_cnt[si][ai][hi]
					ho_wb[si][ai][hi]  += p5_ctxs[w].wire_bytes[si][ai][hi]
				}
			}
		}
	}
	total_reactor_ms := i64(time.duration_milliseconds(time.since(t_reactor_start)))
	fmt.printf("[PHASE V]   Done in %d ms | trials=%d histories=%d cons_viol=%d | TOTAL=%d ms\n",
		phases[4].actual_ms, phases[4].trials, phases[4].histories, phases[4].cnt.conservation_violations, total_reactor_ms)

	// ---- Fixed-Count Deterministic Replay ----
	rep_ok, rep_dig := run_deterministic_replay(out_dir, &retained_cfgs, &ret_roles)
	fmt.printf("[REPLAY]    all_exact_match=%v digest=%016x\n", rep_ok, rep_dig)

	// ---- Emit ALL Machine-Readable CSV & JSON Deliverables (Section 21) ----
	grand: Run_Counters
	total_histories: u64 = 0
	for p in 0 ..< 5 {
		counters_add(&grand, &phases[p].cnt)
		total_histories += phases[p].histories
	}
	grand.adapter_overhead_ns = (grand.abi_axt_to_da_calls + grand.abi_da_to_axt_calls) * pf.adapter_ns_per_conv

	// 1. REACTION-POPULATION.csv
	{
		sb: strings.Builder; strings.builder_init(&sb)
		strings.write_string(&sb, "idx,canon_id,origin_phase,label,reaction,qst_k,qst_sign,qst_eager,wv_odd,transport,comm_policy,topo_mode,use_dendrite,use_gs,use_feedback,use_lineage,use_retract,heartbeat,expire_ttl,drain_cap,histories,correct_num,correct_den,acc_bp,post_shift_num,post_shift_den,conflict_num,conflict_den,return_num,return_den,outage_num,outage_den,wire_bytes,qst_transforms,qst_skips,cons_viol\n")
		for i in 0 ..< n_pop {
			r := &pop[i]; c := r.cfg
			fmt.sbprintf(&sb, "%d,%016x,%d,%s,%s,%d,%d,%v,%v,%s,%s,%s,%v,%v,%v,%v,%v,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d\n",
				i, r.canon_id, r.origin_phase, r.label, REACTION_NAMES[int(c.reaction)], c.qst_k, int(c.qst_sign), c.qst_eager, c.wv_label_odd,
				TRANSPORT_NAMES[int(c.transport)], COMM_NAMES[int(c.comm_policy)], TOPO_NAMES[int(c.topo_mode)],
				c.use_dendrite, c.use_gs_weight, c.use_feedback, c.use_lineage, c.use_retract_exp,
				c.heartbeat_ticks, c.expire_ttl, c.drain_cap, r.histories_eval,
				r.cnt.correct_num, r.cnt.correct_den, rat_bp(r.cnt.correct_num, r.cnt.correct_den),
				r.cnt.post_shift_num, r.cnt.post_shift_den, r.cnt.conflict_handled_num, r.cnt.conflict_handled_den,
				r.cnt.retained_return_num, r.cnt.retained_return_den, r.cnt.outage_survive_num, r.cnt.outage_survive_den,
				r.cnt.wire_bytes, r.cnt.qst_transforms, r.cnt.qst_skips, r.cnt.conservation_violations)
		}
		_ = os.write_entire_file(fmt.tprintf("%s/REACTION-POPULATION.csv", out_dir), transmute([]u8)strings.to_string(sb))
		strings.builder_destroy(&sb)
	}

	// 2. FUNCTIONAL-FRONTIERS.csv
	{
		sb: strings.Builder; strings.builder_init(&sb)
		strings.write_string(&sb, "specimen_idx,role,canon_id,reaction,qst_k,transport,comm_policy,topo_mode,dev_histories,dev_corr_num,dev_corr_den,dev_acc_bp,holdout_corr_num,holdout_corr_den,holdout_acc_bp,h07_comp_holdout_bp,h08_disagree_holdout_bp,h09_outage_holdout_bp,h15_return_holdout_bp,dev_wire_bytes,dev_qst_transforms,dev_qst_skips\n")
		for si in 0 ..< NUM_RETAINED {
			r := &pop[ret_indices[si]]; c := r.cfg
			hn, hd: u64 = 0, 0
			for hi in 0 ..< 16 { hn += ho_num[si][0][hi]; hd += ho_den[si][0][hi] }
			fmt.sbprintf(&sb, "%d,%s,%016x,%s,%d,%s,%s,%s,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d\n",
				si, ret_roles[si], r.canon_id, REACTION_NAMES[int(c.reaction)], c.qst_k,
				TRANSPORT_NAMES[int(c.transport)], COMM_NAMES[int(c.comm_policy)], TOPO_NAMES[int(c.topo_mode)],
				r.histories_eval, r.cnt.correct_num, r.cnt.correct_den, rat_bp(r.cnt.correct_num, r.cnt.correct_den),
				hn, hd, rat_bp(hn, hd),
				rat_bp(ho_num[si][0][7], ho_den[si][0][7]),
				rat_bp(ho_num[si][0][8], ho_den[si][0][8]),
				rat_bp(ho_num[si][0][9], ho_den[si][0][9]),
				rat_bp(ho_num[si][0][15], ho_den[si][0][15]),
				r.cnt.wire_bytes, r.cnt.qst_transforms, r.cnt.qst_skips)
		}
		_ = os.write_entire_file(fmt.tprintf("%s/FUNCTIONAL-FRONTIERS.csv", out_dir), transmute([]u8)strings.to_string(sb))
		strings.builder_destroy(&sb)
	}

	// 3. PAIRED-ABLATIONS.csv
	{
		sb: strings.Builder; strings.builder_init(&sb)
		strings.write_string(&sb, "specimen_idx,role,ablation_arm,habitat,pairs,wins,ties,losses,base_corr_num,base_corr_den,base_bp,arm_corr_num,arm_corr_den,arm_bp,delta_bp,base_wire_bytes,arm_wire_bytes,base_qst_tr,arm_qst_tr\n")
		for si in 0 ..< NUM_RETAINED {
			for ai in 0 ..< NUM_ABLATION_ARMS {
				for hi in 0 ..< 16 {
					p := &paired_agg[si][ai][hi]
					if p.pairs == 0 { continue }
					bbp := i64(rat_bp(p.base_corr_num, p.base_corr_den))
					abp := i64(rat_bp(p.arm_corr_num, p.arm_corr_den))
					fmt.sbprintf(&sb, "%d,%s,%s,%s,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d\n",
						si, ret_roles[si], ARM_NAMES[int(p.arm)], HABITAT_NAMES[hi],
						p.pairs, p.wins, p.ties, p.losses,
						p.base_corr_num, p.base_corr_den, bbp,
						p.arm_corr_num, p.arm_corr_den, abp, bbp - abp,
						p.base_wire_bytes, p.arm_wire_bytes, p.base_qst_tr, p.arm_qst_tr)
				}
			}
		}
		_ = os.write_entire_file(fmt.tprintf("%s/PAIRED-ABLATIONS.csv", out_dir), transmute([]u8)strings.to_string(sb))
		strings.builder_destroy(&sb)
	}

	// 4. HABITAT-RESULTS.csv
	{
		sb: strings.Builder; strings.builder_init(&sb)
		strings.write_string(&sb, "habitat_id,habitat_name,trials,histories,total_ticks,corr_num,corr_den,acc_bp,err_a_ticks,err_b_ticks,both_err_ticks,shock_ticks,storm_ticks,storm_lag1_both,delay_sum,reorder_ticks,dup_ticks,disconnect_ticks,outage_a_ticks,outage_b_ticks,conflict_ticks,corrupt_ticks,retract_ticks\n")
		for hi in 0 ..< 16 {
			h := &habs_global[hi]
			fmt.sbprintf(&sb, "%d,%s,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d\n",
				hi, HABITAT_NAMES[hi], h.trials, h.histories, h.total_ticks,
				h.corr_num, h.corr_den, rat_bp(h.corr_num, h.corr_den),
				h.err_a_ticks, h.err_b_ticks, h.both_err_ticks, h.shock_ticks,
				h.storm_ticks, h.storm_lag1_both, h.delay_sum, h.reorder_ticks,
				h.dup_ticks, h.disconnect_ticks, h.outage_a_ticks, h.outage_b_ticks,
				h.conflict_ticks, h.corrupt_ticks, h.retract_ticks)
		}
		_ = os.write_entire_file(fmt.tprintf("%s/HABITAT-RESULTS.csv", out_dir), transmute([]u8)strings.to_string(sb))
		strings.builder_destroy(&sb)
	}

	// 5. HOLDOUT-RESULTS.csv
	{
		sb: strings.Builder; strings.builder_init(&sb)
		strings.write_string(&sb, "specimen_idx,role,arm,habitat,trials,corr_num,corr_den,acc_bp,wire_bytes\n")
		for si in 0 ..< NUM_RETAINED {
			for ai in 0 ..< HOLDOUT_ARMS {
				for hi in 0 ..< 16 {
					if ho_tr[si][ai][hi] == 0 { continue }
					fmt.sbprintf(&sb, "%d,%s,%s,%s,%d,%d,%d,%d,%d\n",
						si, ret_roles[si], ARM_NAMES[int(HOLDOUT_ARM_KINDS[ai])], HABITAT_NAMES[hi],
						ho_tr[si][ai][hi], ho_num[si][ai][hi], ho_den[si][ai][hi],
						rat_bp(ho_num[si][ai][hi], ho_den[si][ai][hi]), ho_wb[si][ai][hi])
				}
			}
		}
		_ = os.write_entire_file(fmt.tprintf("%s/HOLDOUT-RESULTS.csv", out_dir), transmute([]u8)strings.to_string(sb))
		strings.builder_destroy(&sb)
	}

	// 6. RETAINED-SPECIMENS.json
	{
		sb: strings.Builder; strings.builder_init(&sb)
		fmt.sbprintf(&sb, "{{\n  \"campaign\": \"prometheus-a001-r2\",\n  \"frozen_roster_digest\": \"%016x\",\n  \"dev_seed_band\": \"100000000000..499999999999\",\n  \"holdout_seed_band\": \"900000000000..949999999999\",\n  \"specimens\": [\n", roster_digest)
		for si in 0 ..< NUM_RETAINED {
			r := &pop[ret_indices[si]]; c := r.cfg
			hn, hd: u64 = 0, 0
			for hi in 0 ..< 16 { hn += ho_num[si][0][hi]; hd += ho_den[si][0][hi] }
			comma := "," if si < NUM_RETAINED - 1 else ""
			fmt.sbprintf(&sb, "    {{\"idx\": %d, \"role\": \"%s\", \"label\": \"%s\", \"canon_id\": \"%016x\", \"reaction\": \"%s\", \"qst_k\": %d, \"transport\": \"%s\", \"comm_policy\": \"%s\", \"topo_mode\": \"%s\", \"use_dendrite\": %v, \"use_gs\": %v, \"use_feedback\": %v, \"use_lineage\": %v, \"heartbeat\": %d, \"expire_ttl\": %d, \"drain_cap\": %d, \"dev_histories\": %d, \"dev_correct_num\": %d, \"dev_correct_den\": %d, \"holdout_correct_num\": %d, \"holdout_correct_den\": %d}}%s\n",
				si, ret_roles[si], r.label, r.canon_id, REACTION_NAMES[int(c.reaction)], c.qst_k,
				TRANSPORT_NAMES[int(c.transport)], COMM_NAMES[int(c.comm_policy)], TOPO_NAMES[int(c.topo_mode)],
				c.use_dendrite, c.use_gs_weight, c.use_feedback, c.use_lineage,
				c.heartbeat_ticks, c.expire_ttl, c.drain_cap,
				r.histories_eval, r.cnt.correct_num, r.cnt.correct_den, hn, hd, comma)
		}
		strings.write_string(&sb, "  ]\n}\n")
		_ = os.write_entire_file(fmt.tprintf("%s/RETAINED-SPECIMENS.json", out_dir), transmute([]u8)strings.to_string(sb))
		strings.builder_destroy(&sb)
	}

	// 7. DONOR-INVOCATION-ACCOUNTING.json
	{
		sb: strings.Builder; strings.builder_init(&sb)
		fmt.sbprintf(&sb, "{{\n  \"campaign\": \"prometheus-a001-r2\",\n  \"trials\": %d,\n  \"env_ticks\": %d,\n  \"distinct_configs\": %d,\n  \"independent_histories\": %d,\n  \"qst_v3_calls\": %d,\n  \"qst_v3_transforms\": %d,\n  \"qst_v3_skips\": %d,\n  \"walshveil_calls\": %d,\n  \"walshveil_probes\": %d,\n  \"walshveil_parseval_ok\": %d,\n  \"dendrite_slot_preds\": %d,\n  \"dendrite_slot_learns\": %d,\n  \"dendrite_gs_adds\": %d,\n  \"dendrite_gs_projs\": %d,\n  \"dendrite_dup_prunes\": %d,\n  \"axon_send_attempts\": %d,\n  \"axon_accepted_ops\": %d,\n  \"axon_ctrl_ops\": %d,\n  \"axon_actual_enqueues\": %d,\n  \"axon_actual_deliveries\": %d,\n  \"axon_pending_at_termination\": %d,\n  \"axon_discarded_queued\": %d,\n  \"axon_wire_dups_injected\": %d,\n  \"suppressed_observations\": %d,\n  \"dropped_messages\": %d,\n  \"dormant_suppressed\": %d,\n  \"dup_rejects\": %d,\n  \"seq_rejects\": %d,\n  \"epoch_rejects\": %d,\n  \"integrity_rejects\": %d,\n  \"lineage_cycle_hits\": %d,\n  \"lineage_ambig_contested\": %d,\n  \"lineage_retract_hits\": %d,\n  \"feedback_events\": %d,\n  \"topo_changes\": %d,\n  \"abi_axt_to_da_calls\": %d,\n  \"abi_da_to_axt_calls\": %d,\n  \"adapter_ns_per_conversion\": %d,\n  \"estimated_adapter_overhead_ns\": %d,\n  \"evidence_states\": {{\"NONE\": %d, \"NEW\": %d, \"HELD\": %d, \"REPEATED\": %d, \"DELAYED\": %d, \"EXPIRED\": %d, \"RETRACTED\": %d, \"CONTESTED\": %d}}\n}}\n",
			grand.trials, grand.env_ticks, n_pop, total_histories,
			grand.qst_calls, grand.qst_transforms, grand.qst_skips,
			grand.wv_calls, grand.wv_probes, grand.wv_parseval_ok,
			grand.dendrite_slot_preds, grand.dendrite_slot_learns, grand.dendrite_gs_adds, grand.dendrite_gs_projs, grand.dendrite_dup_prunes,
			grand.axon_send_attempts, grand.axon_accepted_ops, grand.axon_ctrl_ops,
			grand.axon_actual_enqueues, grand.axon_actual_deliveries, grand.axon_pending_at_end, grand.axon_discarded_queued, grand.axon_wire_dups_injected,
			grand.suppressed_observations, grand.dropped_messages, grand.dormant_suppressed,
			grand.dup_rejects, grand.seq_rejects, grand.epoch_rejects, grand.integrity_rejects,
			grand.lineage_cycle_hits, grand.lineage_ambig_contested, grand.lineage_retract_hits,
			grand.feedback_events, grand.topo_changes,
			grand.abi_axt_to_da_calls, grand.abi_da_to_axt_calls, pf.adapter_ns_per_conv, grand.adapter_overhead_ns,
			grand.evid_counts[0], grand.evid_counts[1], grand.evid_counts[2], grand.evid_counts[3],
			grand.evid_counts[4], grand.evid_counts[5], grand.evid_counts[6], grand.evid_counts[7])
		_ = os.write_entire_file(fmt.tprintf("%s/DONOR-INVOCATION-ACCOUNTING.json", out_dir), transmute([]u8)strings.to_string(sb))
		strings.builder_destroy(&sb)
	}

	// 8. TRANSPORT-CONSERVATION.json
	{
		sb: strings.Builder; strings.builder_init(&sb)
		lhs := grand.axon_actual_enqueues
		rhs := grand.axon_actual_deliveries + grand.axon_pending_at_end + grand.axon_discarded_queued
		fmt.sbprintf(&sb, "{{\n  \"campaign\": \"prometheus-a001-r2\",\n  \"equation\": \"actual_enqueues == delivered_primary + pending_at_termination + discarded_queued\",\n  \"actual_enqueues\": %d,\n  \"delivered_primary\": %d,\n  \"pending_at_termination\": %d,\n  \"discarded_queued\": %d,\n  \"rhs_sum\": %d,\n  \"residual\": %d,\n  \"per_trial_conservation_violations\": %d,\n  \"exact_conserved\": %v,\n  \"separately_tracked_ctrl_ops\": %d,\n  \"separately_tracked_dormant_suppressed\": %d,\n  \"separately_tracked_wire_dups_injected\": %d\n}}\n",
			lhs, grand.axon_actual_deliveries, grand.axon_pending_at_end, grand.axon_discarded_queued,
			rhs, i64(lhs) - i64(rhs), grand.conservation_violations, (lhs == rhs && grand.conservation_violations == 0),
			grand.axon_ctrl_ops, grand.dormant_suppressed, grand.axon_wire_dups_injected)
		_ = os.write_entire_file(fmt.tprintf("%s/TRANSPORT-CONSERVATION.json", out_dir), transmute([]u8)strings.to_string(sb))
		strings.builder_destroy(&sb)
	}

	// 9. RUNTIME-ACCOUNTING.json
	{
		sb: strings.Builder; strings.builder_init(&sb)
		fmt.sbprintf(&sb, "{{\n  \"campaign\": \"prometheus-a001-r2\",\n  \"workers\": %d,\n  \"target_principal_seconds\": %d,\n  \"actual_principal_ms\": %d,\n  \"total_trials\": %d,\n  \"total_env_ticks\": %d,\n  \"total_histories\": %d,\n  \"distinct_configs\": %d,\n  \"phases\": [\n",
			NUM_WORKERS, total_seconds, total_reactor_ms, grand.trials, grand.env_ticks, total_histories, n_pop)
		for p in 0 ..< 5 {
			ph := &phases[p]
			comma := "," if p < 4 else ""
			fmt.sbprintf(&sb, "    {{\"phase\": %d, \"name\": \"%s\", \"target_ms\": %d, \"actual_ms\": %d, \"trials\": %d, \"histories\": %d, \"configs\": %d, \"cons_viol\": %d}}%s\n",
				ph.phase_id, ph.name, ph.target_ms, ph.actual_ms, ph.trials, ph.histories, ph.configs_tested, ph.cnt.conservation_violations, comma)
		}
		strings.write_string(&sb, "  ]\n}\n")
		_ = os.write_entire_file(fmt.tprintf("%s/RUNTIME-ACCOUNTING.json", out_dir), transmute([]u8)strings.to_string(sb))
		strings.builder_destroy(&sb)
	}

	return true
}

main :: proc() {
	mode := "preflight"
	out_dir := "C:/code land/clean-rust/Orraea-Odin/pantheon/reactions/prometheus-a001-r2"
	seconds: i64 = 600

	for arg in os.args[1:] {
		if strings.has_prefix(arg, "--mode=") {
			mode = arg[len("--mode="):]
		} else if strings.has_prefix(arg, "--out=") {
			out_dir = arg[len("--out="):]
		} else if strings.has_prefix(arg, "--seconds=") {
			v, ok := strconv.parse_i64(arg[len("--seconds="):])
			if ok && v > 0 { seconds = v }
		}
	}

	switch mode {
	case "preflight":
		rep := run_full_preflight(out_dir)
		fmt.printf("PROMETHEUS-a001-R2 PREFLIGHT: %d/%d PASS | NEGATIVE CONTROLS: %d/%d DETECTED | adapter=%d ns/conv\n",
			rep.pf_passed, rep.pf_count, rep.neg_caught, rep.neg_count, rep.adapter_ns_per_conv)
		for i in 0 ..< 18 {
			r := rep.results[i]
			fmt.printf("  %-4s %-38s %-4s | %s\n", r.id, r.name, "PASS" if r.passed else "FAIL", r.observed)
		}
		for i in 0 ..< 6 {
			n := rep.neg_results[i]
			fmt.printf("  NEG%-d %-32s %-9s clean=%v fault_fail=%v detected=%v\n",
				i + 1, n.fault_name, n.target_pf, n.clean_passed, n.fault_failed, n.detected)
		}
		if !rep.all_pf_pass || !rep.all_neg_ctrl_caught {
			os.exit(1)
		}
	case "reactor":
		ok := run_principal_reactor(out_dir, seconds)
		if !ok { os.exit(1) }
	case:
		fmt.printf("Unknown mode: %s (use --mode=preflight or --mode=reactor)\n", mode)
		os.exit(2)
	}
}
