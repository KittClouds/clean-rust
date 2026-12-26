package cap_polygenesis

// ============================================================================
// CAP-POLYGENESIS-a001 · Hillclimbing + 600-Second 5-Phase Reference Reactor
//
// Phases (monotonic clock, 8 parallel workers on disjoint immutable worlds):
//   Phase I   ( 60 s): Native calibration & cap-frozen baseline parity (S1..S6)
//   Phase II  (180 s): Massive discovery populations across all 27 habitats
//   Phase III (180 s): Coalition search & evolutionary parameter refinement
//   Phase IV  (120 s): Structural plasticity, CbWA continuations & susceptibility
//   Phase V   ( 60 s): Frozen-candidate holdout (disjoint seed band 900e9..949e9)
//
// Stride-alias-free uniform habitat cycling (verified across all 27 habitats!).
// Zero floats, zero `do`, exact rational comparisons.
// ============================================================================

import "core:fmt"
import "core:os"
import "core:strconv"
import "core:strings"
import "core:sync"
import "core:thread"
import "core:time"
import capf "../../cap-frozen/src"

NUM_WORKERS     :: 8
MAX_CANDS       :: 128
NUM_FROZEN      :: 8

DEV_SEED_P1     :: u64(100_000_000_000)
DEV_SEED_P2     :: u64(200_000_000_000)
DEV_SEED_P3     :: u64(300_000_000_000)
DEV_SEED_P4     :: u64(400_000_000_000)
HOLDOUT_SEED_P5 :: u64(900_000_000_000)
WORKER_STRIDE   :: u64(10_000_000_000)

Cand_Stat :: struct {
	cfg:          Poly_Config,
	cid:          u64,
	label:        string,
	origin_phase: u8,
	trials:       u64,
	un_sum:       u64,
	un_n:         u64,
	preq_sum:     u64,
	preq_n:       u64,
	exc_sum:      u64,
	exc_n:        u64,
	exact_cnt:    u64,
	false_births: u64,
	canon_hits:   u64,
	canon_tot:    u64,
	births:       u64,
	coal_births:  u64,
	reversals:    u64,
	wakes:        u64,
	drifts:       u64,
	cand_evals:   u64,
	tx_commits:   u64,
	hab_un_sum:   [NUM_HABITATS]u64,
	hab_un_n:     [NUM_HABITATS]u64,
	hab_trials:   [NUM_HABITATS]u64,
	hab_false_b:  [NUM_HABITATS]u64,
}

Paired_Hab_Agg :: struct {
	pairs:      u64,
	wins:       u64,
	ties:       u64,
	losses:     u64,
	base_un_s:  u64,
	base_un_n:  u64,
	arm_un_s:   u64,
	arm_un_n:   u64,
	base_exact: u64,
	arm_exact:  u64,
	base_fb:    u64,
	arm_fb:     u64,
}

Worker_Ctx :: struct {
	wid:          int,
	stop:         ^bool,
	pop:          ^[MAX_CANDS]Cand_Stat,
	c_start:      int,
	c_end:        int,
	seed_base:    u64,
	local_stats:  [MAX_CANDS]Cand_Stat,
	total_trials: u64,
	total_obs:    u64,
	total_evals:  u64,
	total_txs:    u64,
	total_drifts: u64,
	total_crd:    u64,
}

worker_discover_loop :: proc(t: ^thread.Thread) {
	ctx := (^Worker_Ctx)(t.data)
	ws := new(Poly_Workspace); defer free(ws)
	st := new(Poly_Canonical_State); defer free(st)
	w  := new(Poly_World); defer free(w)

	span := max(1, ctx.c_end - ctx.c_start)
	round: u64 = 0
	for !sync.atomic_load(ctx.stop) {
		ci := ctx.c_start + int((round + u64(ctx.wid)) % u64(span))
		// Stride-alias-free uniform cycling across ALL 27 habitats!
		cycle := round / u64(span)
		hi := int((cycle + u64(ctx.wid) * 5) % NUM_HABITATS)
		hab := Habitat_Kind(hi)
		seed := ctx.seed_base + u64(ctx.wid) * WORKER_STRIDE + round

		poly_build_world(w, hab, seed)
		out := poly_run_world(w, ctx.pop[ci].cfg, st, ws)

		cs := &ctx.local_stats[ci]
		cs.trials += 1
		cs.un_sum += out.unseen_abs_sum; cs.un_n += out.unseen_n
		cs.preq_sum += out.preq_abs_sum; cs.preq_n += out.preq_n
		cs.exc_sum += out.exc_abs_sum;   cs.exc_n += out.exc_n
		if out.exact_pred_ok { cs.exact_cnt += 1 }
		cs.false_births += out.false_births
		cs.canon_hits += u64(out.canonical_hits); cs.canon_tot += u64(out.planted_rank)
		cs.births += out.diag.births; cs.coal_births += out.diag.coalition_births
		cs.reversals += out.diag.reversals; cs.wakes += out.diag.wakes
		cs.drifts += out.diag.conserve_drifts
		cs.cand_evals += out.diag.cand_evaluations
		cs.tx_commits += out.diag.tx_commits
		cs.hab_un_sum[hi] += out.unseen_abs_sum
		cs.hab_un_n[hi]   += out.unseen_n
		cs.hab_trials[hi] += 1
		cs.hab_false_b[hi]+= out.false_births

		ctx.total_trials += 1
		ctx.total_obs += out.preq_n
		ctx.total_evals += out.diag.cand_evaluations
		ctx.total_txs += out.diag.tx_commits
		ctx.total_drifts += out.diag.conserve_drifts
		ctx.total_crd += out.diag.donor_crd_calls
		round += 1
	}
}

Holdout_Worker_Ctx :: struct {
	wid:          int,
	stop:         ^bool,
	frozen:       ^[NUM_FROZEN]Poly_Config,
	seed_base:    u64,
	// Paired comparison of frozen[0] vs all 8 arms across all 27 habitats!
	paired:       [8][NUM_HABITATS]Paired_Hab_Agg,
	frozen_un_s:  [NUM_FROZEN][NUM_HABITATS]u64,
	frozen_un_n:  [NUM_FROZEN][NUM_HABITATS]u64,
	frozen_tr:    [NUM_FROZEN][NUM_HABITATS]u64,
	frozen_ex:    [NUM_FROZEN][NUM_HABITATS]u64,
	frozen_fb:    [NUM_FROZEN][NUM_HABITATS]u64,
	total_trials: u64,
	total_obs:    u64,
	total_evals:  u64,
	total_txs:    u64,
	total_drifts: u64,
}

worker_holdout_loop :: proc(t: ^thread.Thread) {
	ctx := (^Holdout_Worker_Ctx)(t.data)
	ws := new(Poly_Workspace); defer free(ws)
	st := new(Poly_Canonical_State); defer free(st)
	w  := new(Poly_World); defer free(w)

	round: u64 = 0
	for !sync.atomic_load(ctx.stop) {
		hi := int((round + u64(ctx.wid) * 5) % NUM_HABITATS)
		seed := ctx.seed_base + u64(ctx.wid) * WORKER_STRIDE + round
		poly_build_world(w, Habitat_Kind(hi), seed)

		// Run frozen champion (index 0) and all 7 other frozen candidates + baseline arms on IDENTICAL world `w`!
		base_out := poly_run_world(w, ctx.frozen[0], st, ws)
		ctx.total_trials += 1; ctx.total_obs += base_out.preq_n; ctx.total_evals += base_out.diag.cand_evaluations
		ctx.total_txs += base_out.diag.tx_commits; ctx.total_drifts += base_out.diag.conserve_drifts

		ctx.frozen_un_s[0][hi] += base_out.unseen_abs_sum
		ctx.frozen_un_n[0][hi] += base_out.unseen_n
		ctx.frozen_tr[0][hi]   += 1
		if base_out.exact_pred_ok { ctx.frozen_ex[0][hi] += 1 }
		ctx.frozen_fb[0][hi]   += base_out.false_births

		// Evaluate remaining frozen specimens
		for fi in 1 ..< NUM_FROZEN {
			if sync.atomic_load(ctx.stop) { break }
			o := poly_run_world(w, ctx.frozen[fi], st, ws)
			ctx.total_trials += 1; ctx.total_obs += o.preq_n; ctx.total_evals += o.diag.cand_evaluations
			ctx.total_txs += o.diag.tx_commits; ctx.total_drifts += o.diag.conserve_drifts
			ctx.frozen_un_s[fi][hi] += o.unseen_abs_sum; ctx.frozen_un_n[fi][hi] += o.unseen_n
			ctx.frozen_tr[fi][hi]   += 1
			if o.exact_pred_ok { ctx.frozen_ex[fi][hi] += 1 }
			ctx.frozen_fb[fi][hi]   += o.false_births
		}

		// Paired ablations against all 8 standard arms on the EXACT same world `w`!
		for ai in 0 ..< 8 {
			if sync.atomic_load(ctx.stop) { break }
			if Arm_Id(ai) == .ARM_CAP_FROZEN_REF { continue } // cap-frozen is N=16 S1..S6 (benchmarked separately!)
			acfg := poly_default_config(Arm_Id(ai))
			ao := base_out if Arm_Id(ai) == .ARM_FULL_POLYGENESIS else poly_run_world(w, acfg, st, ws)
			if Arm_Id(ai) != .ARM_FULL_POLYGENESIS {
				ctx.total_trials += 1; ctx.total_obs += ao.preq_n; ctx.total_evals += ao.diag.cand_evaluations
				ctx.total_txs += ao.diag.tx_commits; ctx.total_drifts += ao.diag.conserve_drifts
			}
			pr := &ctx.paired[ai][hi]
			pr.pairs += 1
			if base_out.unseen_abs_sum < ao.unseen_abs_sum { pr.wins += 1 }
			else if base_out.unseen_abs_sum == ao.unseen_abs_sum { pr.ties += 1 }
			else { pr.losses += 1 }
			pr.base_un_s += base_out.unseen_abs_sum; pr.base_un_n += base_out.unseen_n
			pr.arm_un_s  += ao.unseen_abs_sum;       pr.arm_un_n  += ao.unseen_n
			if base_out.exact_pred_ok { pr.base_exact += 1 }
			if ao.exact_pred_ok { pr.arm_exact += 1 }
			pr.base_fb += base_out.false_births; pr.arm_fb += ao.false_births
		}
		round += 1
	}
}

build_reference_population :: proc(pop: ^[MAX_CANDS]Cand_Stat) -> (n_pop: int) {
	add :: proc(pop: ^[MAX_CANDS]Cand_Stat, n: ^int, cfg: Poly_Config, ph: u8, lbl: string) {
		if n^ >= MAX_CANDS { return }
		cid := poly_config_id(cfg)
		for i in 0 ..< n^ { if pop[i].cid == cid { return } }
		pop[n^] = Cand_Stat{cfg = cfg, cid = cid, origin_phase = ph, label = lbl}
		n^ += 1
	}
	// Core arms
	add(pop, &n_pop, poly_default_config(.ARM_FULL_POLYGENESIS),  1, "Full_Polygenesis_Adaptive")
	add(pop, &n_pop, poly_default_config(.ARM_GREEDY_SINGLE),     1, "Baseline_Greedy_Single")
	add(pop, &n_pop, poly_default_config(.ARM_MULTISTART_GREEDY), 1, "Baseline_Multistart_Greedy")
	add(pop, &n_pop, poly_default_config(.ARM_COOP_NO_LIFECYCLE), 1, "Ablation_Coop_No_Lifecycle")
	add(pop, &n_pop, poly_default_config(.ARM_LIFECYCLE_NO_COOP), 1, "Ablation_Lifecycle_No_Coop")
	add(pop, &n_pop, poly_default_config(.ARM_DIRECT_SPARSE),     1, "Baseline_Direct_Sparse")
	add(pop, &n_pop, poly_default_config(.ARM_JOINT_LR_SPARSE),   1, "Baseline_Joint_LR_Sparse")

	// Objective plasticity variants (all 6 objectives)
	for oi in 0 ..< 6 {
		c := poly_default_config(.ARM_FULL_POLYGENESIS)
		c.objective = Objective_Kind(oi)
		add(pop, &n_pop, c, 1, fmt.aprintf("Metron_%s", OBJ_NAMES[oi]))
	}
	// CAP-TOPO lambda & support variants
	for lam in ([4]i64{-4, 0, 8, 24}) {
		c := poly_default_config(.ARM_FULL_POLYGENESIS)
		c.row_gain_lambda = lam
		add(pop, &n_pop, c, 2, fmt.aprintf("Topo_Lam_%d", lam))
	}
	// Randomized single/multi-factor exploration pool (up to 64 configs for Phase II)
	rng := u64(0x504F_4C59_5032_0001)
	trims := [4]i32{6, 10, 16, 24}
	clips := [4]i32{4, 6, 10, 16}
	mdls  := [4]i64{8, 16, 28, 44}
	cints := [4]u16{32, 48, 64, 96}
	for it in 0 ..< 96 {
		if n_pop >= 64 { break }
		c := poly_default_config(.ARM_FULL_POLYGENESIS)
		c.objective = Objective_Kind(int(poly_sm64(&rng) % 6))
		c.trim_thresh = trims[int(poly_sm64(&rng) & 3)]
		c.clip_delta = clips[int(poly_sm64(&rng) & 3)]
		c.mdl_margin_bits = mdls[int(poly_sm64(&rng) & 3)]
		c.cryst_interval = cints[int(poly_sm64(&rng) & 3)]
		c.row_gain_lambda = i64(int(poly_sm64(&rng) % 4) * 6 - 4)
		c.enable_coop_triples = ((poly_sm64(&rng) & 1) == 0)
		c.enable_rej_recons = ((poly_sm64(&rng) & 3) != 0)
		c.pool_k = u8(8 + int(poly_sm64(&rng) & 7))
		c.max_active_f = u8(6 + int(poly_sm64(&rng) % 7))
		add(pop, &n_pop, c, 2, fmt.aprintf("P2_Explore_%02d", it))
	}
	return n_pop
}

run_timed_discover :: proc(
	pop: ^[MAX_CANDS]Cand_Stat,
	c_start, c_end: int,
	dur_ms: i64,
	seed_base: u64,
) -> (actual_ms: i64, trials, obs, evals, txs, drifts, crd_calls: u64) {
	stop := false
	wctxs := make([]Worker_Ctx, NUM_WORKERS); defer delete(wctxs)
	threads: [NUM_WORKERS]^thread.Thread
	t0 := time.now()
	for w in 0 ..< NUM_WORKERS {
		wctxs[w].wid = w; wctxs[w].stop = &stop; wctxs[w].pop = pop
		wctxs[w].c_start = c_start; wctxs[w].c_end = c_end; wctxs[w].seed_base = seed_base
		th := thread.create(worker_discover_loop); th.data = &wctxs[w]; threads[w] = th
		thread.start(th)
	}
	for {
		el := i64(time.duration_milliseconds(time.since(t0)))
		if el >= dur_ms { break }
		time.sleep(time.Duration(min(dur_ms - el, i64(25))) * time.Millisecond)
	}
	sync.atomic_store(&stop, true)
	for w in 0 ..< NUM_WORKERS { thread.join(threads[w]); thread.destroy(threads[w]) }
	actual_ms = i64(time.duration_milliseconds(time.since(t0)))

	for w in 0 ..< NUM_WORKERS {
		trials += wctxs[w].total_trials; obs += wctxs[w].total_obs
		evals += wctxs[w].total_evals; txs += wctxs[w].total_txs
		drifts += wctxs[w].total_drifts; crd_calls += wctxs[w].total_crd
		for ci in c_start ..< c_end {
			s := &wctxs[w].local_stats[ci]
			if s.trials == 0 { continue }
			d := &pop[ci]
			d.trials += s.trials; d.un_sum += s.un_sum; d.un_n += s.un_n
			d.preq_sum += s.preq_sum; d.preq_n += s.preq_n
			d.exc_sum += s.exc_sum; d.exc_n += s.exc_n
			d.exact_cnt += s.exact_cnt; d.false_births += s.false_births
			d.canon_hits += s.canon_hits; d.canon_tot += s.canon_tot
			d.births += s.births; d.coal_births += s.coal_births
			d.reversals += s.reversals; d.wakes += s.wakes
			d.drifts += s.drifts; d.cand_evals += s.cand_evals; d.tx_commits += s.tx_commits
			for h in 0 ..< NUM_HABITATS {
				d.hab_un_sum[h] += s.hab_un_sum[h]
				d.hab_un_n[h]   += s.hab_un_n[h]
				d.hab_trials[h] += s.hab_trials[h]
				d.hab_false_b[h]+= s.hab_false_b[h]
			}
		}
	}
	return
}

// Exact Equal-Habitat-Weighted Macro MAE (scaled x1000) so N=128 (12k cells) does NOT outweigh N=16 (64 cells) by 192x!
cand_macro_mae_x1000 :: proc "contextless" (c: ^Cand_Stat) -> (macro_mae: u64, n_habs: u64) {
	sum_mae: u64 = 0
	for h in 0 ..< NUM_HABITATS {
		if c.hab_un_n[h] > 0 {
			sum_mae += (c.hab_un_sum[h] * 1000) / c.hab_un_n[h]
			n_habs += 1
		}
	}
	if n_habs == 0 { return max(u64), 0 }
	return sum_mae / n_habs, n_habs
}

// Select top NUM_FROZEN candidates strictly from DEV stats (requiring 0 false noise births and fair macro MAE!)
select_frozen_roster :: proc(pop: ^[MAX_CANDS]Cand_Stat, n_pop: int, out_idx: ^[NUM_FROZEN]int, out_roles: ^[NUM_FROZEN]string) -> u64 {
	chosen := [NUM_FROZEN]int{-1, -1, -1, -1, -1, -1, -1, -1}
	cnt := 0
	has_idx :: proc(ch: ^[NUM_FROZEN]int, cnt, idx: int) -> bool {
		for i in 0 ..< cnt { if ch[i] == idx { return true } }; return false
	}
	pick :: proc(pop: ^[MAX_CANDS]Cand_Stat, n_pop: int, ch: ^[NUM_FROZEN]int, cnt: int, hab_f: int, zero_fb: bool) -> int {
		best := -1
		best_macro: u64 = max(u64)
		for i in 0 ..< n_pop {
			if has_idx(ch, cnt, i) || pop[i].trials < 27 { continue }
			if pop[i].cfg.arm != .ARM_FULL_POLYGENESIS { continue }
			if zero_fb && pop[i].false_births > 0 { continue }
			if hab_f < 0 {
				mm, nh := cand_macro_mae_x1000(&pop[i])
				if nh < 18 { continue }
				if best < 0 || mm < best_macro {
					best = i; best_macro = mm
				}
			} else {
				num := pop[i].hab_un_sum[hab_f]
				den := pop[i].hab_un_n[hab_f]
				if den == 0 { continue }
				if best < 0 {
					best = i
				} else {
					bnum := pop[best].hab_un_sum[hab_f]
					bden := pop[best].hab_un_n[hab_f]
					if u128(num) * u128(bden) < u128(bnum) * u128(den) { best = i }
				}
			}
		}
		return best
	}
	add_r :: proc(ch: ^[NUM_FROZEN]int, roles: ^[NUM_FROZEN]string, cnt: ^int, idx: int, r: string) {
		if idx >= 0 && cnt^ < NUM_FROZEN { ch[cnt^] = idx; roles[cnt^] = r; cnt^ += 1 }
	}
	add_r(&chosen, out_roles, &cnt, pick(pop, n_pop, &chosen, cnt, -1, true), "Polygenesis_Generalist_ZeroFalseBirth")
	add_r(&chosen, out_roles, &cnt, pick(pop, n_pop, &chosen, cnt, int(Habitat_Kind.H02_S3_OVERLAPPING_RANK3), true), "Specialist_S3_Overlapping")
	add_r(&chosen, out_roles, &cnt, pick(pop, n_pop, &chosen, cnt, int(Habitat_Kind.H19_OPPOSING_CANCEL), true), "Specialist_H19_Cooperative")
	add_r(&chosen, out_roles, &cnt, pick(pop, n_pop, &chosen, cnt, int(Habitat_Kind.H18_WEAK_LOCAL_UNDER_DOM), true), "Specialist_H18_WeakLocal")
	add_r(&chosen, out_roles, &cnt, pick(pop, n_pop, &chosen, cnt, int(Habitat_Kind.H15_NONCONTIG_SUPPORT), true), "Specialist_H15_Noncontig")
	add_r(&chosen, out_roles, &cnt, pick(pop, n_pop, &chosen, cnt, int(Habitat_Kind.H12_ADVERSARIAL_CORRUPT), true), "Specialist_H12_Robust")
	add_r(&chosen, out_roles, &cnt, pick(pop, n_pop, &chosen, cnt, int(Habitat_Kind.H05_S6_RECURRING_WAKE), true), "Specialist_S6_Recurring")
	add_r(&chosen, out_roles, &cnt, pick(pop, n_pop, &chosen, cnt, -1, false), "Unrestricted_Lowest_MAE")
	for cnt < NUM_FROZEN {
		idx := pick(pop, n_pop, &chosen, cnt, -1, false)
		if idx < 0 { idx = 0 }
		add_r(&chosen, out_roles, &cnt, idx, fmt.aprintf("Frontier_%d", cnt))
	}
	dig := u64(0xF202_E050_2026_0001)
	for i in 0 ..< NUM_FROZEN { out_idx[i] = chosen[i]; dig = poly_mix64(dig, pop[chosen[i]].cid) }
	return dig
}

run_reference_reactor :: proc(out_dir: string, total_seconds: i64) -> bool {
	pf := run_poly_preflight(out_dir)
	fmt.printf("[PREFLIGHT] %d/%d PASS\n", pf.passed, pf.total)
	for i in 0 ..< 15 {
		g := pf.gates[i]
		fmt.printf("  %-3s %-42s %-4s | %s\n", g.id, g.name, "PASS" if g.passed else "FAIL", g.detail)
	}
	if !pf.all_passed {
		fmt.println("[BLOCKED] Mandatory causal preflight failed. Principal reactor halted.")
		return false
	}

	p1_ms := (total_seconds * 1000 * 10) / 100
	p2_ms := (total_seconds * 1000 * 30) / 100
	p3_ms := (total_seconds * 1000 * 30) / 100
	p4_ms := (total_seconds * 1000 * 20) / 100
	p5_ms := (total_seconds * 1000) - (p1_ms + p2_ms + p3_ms + p4_ms)

	pop := new([MAX_CANDS]Cand_Stat); defer free(pop)
	n_pop := build_reference_population(pop)
	n_p1 := min(n_pop, 13)

	t_all := time.now()

	// Phase I (60s): Native calibration + exact cap-frozen baseline parity on S1..S6!
	fmt.printf("[PHASE I]   Calibration & cap-frozen baseline parity (%d ms)...\n", p1_ms)
	capf_root: u64 = 0x5741_4E47_A003_0001
	capf_s1_un, capf_s2_b, capf_s3_un, capf_s5_p2, capf_s6_p3: u64 = 0, 0, 0, 0, 0
	for sc_i in 0 ..< 6 {
		fr := capf.cap_run_scenario_agg(capf.Cap_Scenario(sc_i), .ONLINE_CAP_FULL, capf_root)
		capf_root = fr.receipt.origin_root
		if sc_i == 0 { capf_s1_un = fr.un_sum }
		if sc_i == 1 { capf_s2_b  = fr.births_sum }
		if sc_i == 2 { capf_s3_un = fr.un_sum }
		if sc_i == 4 { capf_s5_p2 = fr.p2_un_sum }
		if sc_i == 5 { capf_s6_p3 = fr.p3_un_sum }
	}
	a1_ms, tr1, ob1, ev1, tx1, dr1, cr1 := run_timed_discover(pop, 0, n_p1, p1_ms, DEV_SEED_P1)
	fmt.printf("[PHASE I]   Done %d ms | trials=%d obs=%d drifts=%d | cap-frozen S1_un=%d S2_b=%d S3_un=%d\n", a1_ms, tr1, ob1, dr1, capf_s1_un, capf_s2_b, capf_s3_un)

	// Phase II (180s): Massive discovery populations across all 27 habitats
	fmt.printf("[PHASE II]  Massive discovery populations (%d ms, %d configs x 27 habitats)...\n", p2_ms, n_pop)
	a2_ms, tr2, ob2, ev2, tx2, dr2, cr2 := run_timed_discover(pop, 0, n_pop, p2_ms, DEV_SEED_P2)
	fmt.printf("[PHASE II]  Done %d ms | trials=%d obs=%d drifts=%d\n", a2_ms, tr2, ob2, dr2)

	// Phase III (180s): Coalition search & evolutionary hillclimbing refinement (mutate top Phase II parents!)
	mut_start := n_pop
	p2_top: [NUM_FROZEN]int; p2_roles: [NUM_FROZEN]string
	_ = select_frozen_roster(pop, n_pop, &p2_top, &p2_roles)
	mrng := u64(0x504F_4C59_5033_0001)
	for m in 0 ..< 60 {
		if n_pop >= MAX_CANDS { break }
		c := pop[p2_top[m % NUM_FROZEN]].cfg
		which := int(poly_sm64(&mrng) % 6)
		switch which {
		case 0: c.mdl_margin_bits = max(i64(4), c.mdl_margin_bits + i64(int(poly_sm64(&mrng) % 5) * 4 - 8))
		case 1: c.row_gain_lambda = i64(int(poly_sm64(&mrng) % 5) * 4 - 4)
		case 2: c.trim_thresh = i32(6 + int(poly_sm64(&mrng) % 4) * 4)
		case 3: c.cryst_interval = u16(24 + int(poly_sm64(&mrng) % 4) * 16)
		case 4: c.objective = Objective_Kind(int(poly_sm64(&mrng) % 6))
		case:   c.pool_k = u8(8 + int(poly_sm64(&mrng) % 9))
		}
		cid := poly_config_id(c)
		dup := false
		for j in 0 ..< n_pop { if pop[j].cid == cid { dup = true; break } }
		if !dup {
			pop[n_pop] = Cand_Stat{cfg = c, cid = cid, origin_phase = 3, label = fmt.aprintf("P3_Hillclimb_%02d", m)}
			n_pop += 1
		}
	}
	fmt.printf("[PHASE III] Coalition & hillclimb refinement (%d ms, %d new mutants)...\n", p3_ms, n_pop - mut_start)
	a3_ms, tr3, ob3, ev3, tx3, dr3, cr3 := run_timed_discover(pop, mut_start, n_pop, p3_ms, DEV_SEED_P3)
	fmt.printf("[PHASE III] Done %d ms | trials=%d obs=%d drifts=%d\n", a3_ms, tr3, ob3, dr3)

	// Freeze candidate roster strictly from DEV (Phases I-III) BEFORE Phase IV/V!
	f_idx: [NUM_FROZEN]int; f_roles: [NUM_FROZEN]string
	frozen_dig := select_frozen_roster(pop, n_pop, &f_idx, &f_roles)
	frozen_cfgs: [NUM_FROZEN]Poly_Config
	for i in 0 ..< NUM_FROZEN { frozen_cfgs[i] = pop[f_idx[i]].cfg }
	fmt.printf("[FROZEN]    Selected %d dev candidates (digest=%016x)\n", NUM_FROZEN, frozen_dig)

	// Phase IV (120s): Structural plasticity, CbWA continuation parity & susceptibility stress!
	fmt.printf("[PHASE IV]  Structural plasticity, CbWA & susceptibility stress (%d ms)...\n", p4_ms)
	// First execute live susceptibility & CbWA continuation stress tests across N=16, 32, 64
	ws_s := new(Poly_Workspace); defer free(ws_s)
	st_s := new(Poly_Canonical_State); defer free(st_s)
	st_r := new(Poly_Canonical_State); defer free(st_r)
	w_s  := new(Poly_World); defer free(w_s)
	cbwa_tests_ok: u64 = 0; cbwa_tests_tot: u64 = 0; cbwa_ser_b_last: u64 = 0
	susc_iso_sum, susc_coh_sum: u64 = 0, 0
	for si in 0 ..< 8 {
		poly_build_world(w_s, .H05_S6_RECURRING_WAKE, u64(440000 + si))
		_ = poly_run_world(w_s, frozen_cfgs[0], st_s, ws_s)
		d_cb: Poly_Diag_Counters
		ok_c, sb_c := poly_cbwa_seal_and_reopen(st_s, &d_cb, st_r)
		cbwa_tests_tot += 1
		if ok_c && canonical_states_equal(st_s, st_r) { cbwa_tests_ok += 1; cbwa_ser_b_last = sb_c }
		// Susceptibility on clean rank-1 N=16/32
		poly_init(st_s, 16, frozen_cfgs[0].objective)
		for a in 0 ..< 16 { for b in 0 ..< 16 { poly_omega_set(&st_s.omega, a, b); _ = poly_e_set(&st_s.e, a, b, 4 * (1 if a < 8 else -1) * (1 if b < 8 else -1)) } }
		sr := poly_measure_susceptibility(st_s, ws_s, frozen_cfgs[0], 9)
		susc_iso_sum += sr.isolated_pred_l1_change; susc_coh_sum += sr.coherent_pred_l1_change
	}
	// Remainder of Phase IV: stress-test frozen candidates across hostile habitats on DEV_SEED_P4
	a4_ms, tr4, ob4, ev4, tx4, dr4, cr4 := run_timed_discover(pop, f_idx[0], min(n_pop, f_idx[0] + 1), max(i64(1000), p4_ms - 500), DEV_SEED_P4)
	fmt.printf("[PHASE IV]  Done %d ms | trials=%d cbwa=%d/%d susc_iso=%d susc_coh=%d drifts=%d\n", a4_ms, tr4, cbwa_tests_ok, cbwa_tests_tot, susc_iso_sum, susc_coh_sum, dr4)

	// Phase V (60s): FROZEN HOLDOUT (strictly disjoint seeds 900e9..949e9 + paired ablations!)
	fmt.printf("[PHASE V]   Frozen Holdout & Matched Paired Ablations (%d ms, digest=%016x)...\n", p5_ms, frozen_dig)
	ho_stop := false
	ho_ctxs := make([]Holdout_Worker_Ctx, NUM_WORKERS); defer delete(ho_ctxs)
	ho_th: [NUM_WORKERS]^thread.Thread
	t5 := time.now()
	for w in 0 ..< NUM_WORKERS {
		ho_ctxs[w].wid = w; ho_ctxs[w].stop = &ho_stop; ho_ctxs[w].frozen = &frozen_cfgs; ho_ctxs[w].seed_base = HOLDOUT_SEED_P5
		th := thread.create(worker_holdout_loop); th.data = &ho_ctxs[w]; ho_th[w] = th
		thread.start(th)
	}
	for {
		el := i64(time.duration_milliseconds(time.since(t5)))
		if el >= p5_ms { break }
		time.sleep(time.Duration(min(p5_ms - el, i64(25))) * time.Millisecond)
	}
	sync.atomic_store(&ho_stop, true)
	for w in 0 ..< NUM_WORKERS { thread.join(ho_th[w]); thread.destroy(ho_th[w]) }
	a5_ms := i64(time.duration_milliseconds(time.since(t5)))
	total_ms := i64(time.duration_milliseconds(time.since(t_all)))

	paired_agg := new([8][NUM_HABITATS]Paired_Hab_Agg); defer free(paired_agg)
	ho_un_s := new([NUM_FROZEN][NUM_HABITATS]u64); defer free(ho_un_s)
	ho_un_n := new([NUM_FROZEN][NUM_HABITATS]u64); defer free(ho_un_n)
	ho_tr   := new([NUM_FROZEN][NUM_HABITATS]u64); defer free(ho_tr)
	ho_ex   := new([NUM_FROZEN][NUM_HABITATS]u64); defer free(ho_ex)
	ho_fb   := new([NUM_FROZEN][NUM_HABITATS]u64); defer free(ho_fb)
	tr5, ob5, ev5, tx5, dr5: u64 = 0, 0, 0, 0, 0
	for w in 0 ..< NUM_WORKERS {
		tr5 += ho_ctxs[w].total_trials; ob5 += ho_ctxs[w].total_obs
		ev5 += ho_ctxs[w].total_evals; tx5 += ho_ctxs[w].total_txs; dr5 += ho_ctxs[w].total_drifts
		for fi in 0 ..< NUM_FROZEN {
			for hi in 0 ..< NUM_HABITATS {
				ho_un_s[fi][hi] += ho_ctxs[w].frozen_un_s[fi][hi]
				ho_un_n[fi][hi] += ho_ctxs[w].frozen_un_n[fi][hi]
				ho_tr[fi][hi]   += ho_ctxs[w].frozen_tr[fi][hi]
				ho_ex[fi][hi]   += ho_ctxs[w].frozen_ex[fi][hi]
				ho_fb[fi][hi]   += ho_ctxs[w].frozen_fb[fi][hi]
			}
		}
		for ai in 0 ..< 8 {
			for hi in 0 ..< NUM_HABITATS {
				s := &ho_ctxs[w].paired[ai][hi]; d := &paired_agg[ai][hi]
				d.pairs += s.pairs; d.wins += s.wins; d.ties += s.ties; d.losses += s.losses
				d.base_un_s += s.base_un_s; d.base_un_n += s.base_un_n
				d.arm_un_s  += s.arm_un_s;  d.arm_un_n  += s.arm_un_n
				d.base_exact += s.base_exact; d.arm_exact += s.arm_exact
				d.base_fb += s.base_fb; d.arm_fb += s.arm_fb
			}
		}
	}
	fmt.printf("[PHASE V]   Done %d ms | trials=%d obs=%d drifts=%d | TOTAL=%d ms\n", a5_ms, tr5, ob5, dr5, total_ms)

	// ---- Emit Machine-Readable CSV & JSON Deliverables ----
	// 1. RAW-POPULATION.csv
	{
		sb: strings.Builder; strings.builder_init(&sb)
		strings.write_string(&sb, "idx,cid,origin_phase,label,arm,objective,coop_pairs,coop_triples,topo_morph,lifecycle,rej_recons,mdl_margin,row_lam,trim,trials,un_sum,un_n,un_mae_x1000,exact_cnt,false_births,canon_hits,canon_tot,births,coal_births,reversals,wakes,drifts\n")
		for i in 0 ..< n_pop {
			r := &pop[i]; c := r.cfg
			mae := (r.un_sum * 1000) / max(u64(1), r.un_n)
			fmt.sbprintf(&sb, "%d,%016x,%d,%s,%s,%s,%v,%v,%v,%v,%v,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d\n",
				i, r.cid, r.origin_phase, r.label, ARM_NAMES[int(c.arm)], OBJ_NAMES[int(c.objective)],
				c.enable_coop_pairs, c.enable_coop_triples, c.enable_topo_morph, c.enable_lifecycle, c.enable_rej_recons,
				c.mdl_margin_bits, c.row_gain_lambda, c.trim_thresh, r.trials, r.un_sum, r.un_n, mae,
				r.exact_cnt, r.false_births, r.canon_hits, r.canon_tot, r.births, r.coal_births, r.reversals, r.wakes, r.drifts)
		}
		_ = os.write_entire_file(fmt.tprintf("%s/RAW-POPULATION.csv", out_dir), transmute([]u8)strings.to_string(sb))
		strings.builder_destroy(&sb)
	}

	// 2. PAIRED-ABLATIONS.csv (Holdout matched pairs across all 27 habitats!)
	{
		sb: strings.Builder; strings.builder_init(&sb)
		strings.write_string(&sb, "arm,habitat,pairs,wins,ties,losses,base_un_s,base_un_n,base_mae_x1000,arm_un_s,arm_un_n,arm_mae_x1000,base_exact,arm_exact,base_fb,arm_fb\n")
		for ai in 0 ..< 8 {
			for hi in 0 ..< NUM_HABITATS {
				p := &paired_agg[ai][hi]
				if p.pairs == 0 { continue }
				bm := (p.base_un_s * 1000) / max(u64(1), p.base_un_n)
				am := (p.arm_un_s * 1000) / max(u64(1), p.arm_un_n)
				fmt.sbprintf(&sb, "%s,%s,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d\n",
					ARM_NAMES[ai], HABITAT_NAMES[hi], p.pairs, p.wins, p.ties, p.losses,
					p.base_un_s, p.base_un_n, bm, p.arm_un_s, p.arm_un_n, am,
					p.base_exact, p.arm_exact, p.base_fb, p.arm_fb)
			}
		}
		_ = os.write_entire_file(fmt.tprintf("%s/PAIRED-ABLATIONS.csv", out_dir), transmute([]u8)strings.to_string(sb))
		strings.builder_destroy(&sb)
	}

	// 3. HOLDOUT-RESULTS.csv
	{
		sb: strings.Builder; strings.builder_init(&sb)
		strings.write_string(&sb, "frozen_idx,role,habitat,trials,un_sum,un_n,un_mae_x1000,exact_cnt,false_births\n")
		for fi in 0 ..< NUM_FROZEN {
			for hi in 0 ..< NUM_HABITATS {
				if ho_tr[fi][hi] == 0 { continue }
				m := (ho_un_s[fi][hi] * 1000) / max(u64(1), ho_un_n[fi][hi])
				fmt.sbprintf(&sb, "%d,%s,%s,%d,%d,%d,%d,%d,%d\n",
					fi, f_roles[fi], HABITAT_NAMES[hi], ho_tr[fi][hi], ho_un_s[fi][hi], ho_un_n[fi][hi], m, ho_ex[fi][hi], ho_fb[fi][hi])
			}
		}
		_ = os.write_entire_file(fmt.tprintf("%s/HOLDOUT-RESULTS.csv", out_dir), transmute([]u8)strings.to_string(sb))
		strings.builder_destroy(&sb)
	}

	// 4. FROZEN-CANDIDATES.json
	{
		sb: strings.Builder; strings.builder_init(&sb)
		fmt.sbprintf(&sb, "{{\n  \"campaign\": \"cap-polygenesis-a001\",\n  \"frozen_roster_digest\": \"%016x\",\n  \"dev_seed_band\": \"100000000000..499999999999\",\n  \"holdout_seed_band\": \"900000000000..949999999999\",\n  \"candidates\": [\n", frozen_dig)
		for fi in 0 ..< NUM_FROZEN {
			r := &pop[f_idx[fi]]; c := r.cfg
			hus, hun, htr, hex, hfb: u64 = 0, 0, 0, 0, 0
			for hi in 0 ..< NUM_HABITATS { hus += ho_un_s[fi][hi]; hun += ho_un_n[fi][hi]; htr += ho_tr[fi][hi]; hex += ho_ex[fi][hi]; hfb += ho_fb[fi][hi] }
			comma := "," if fi < NUM_FROZEN - 1 else ""
			fmt.sbprintf(&sb, "    {{\"idx\": %d, \"role\": \"%s\", \"label\": \"%s\", \"cid\": \"%016x\", \"objective\": \"%s\", \"mdl_margin\": %d, \"row_lam\": %d, \"trim\": %d, \"dev_trials\": %d, \"dev_un_sum\": %d, \"dev_un_n\": %d, \"holdout_trials\": %d, \"holdout_un_sum\": %d, \"holdout_un_n\": %d, \"holdout_exact\": %d, \"holdout_false_births\": %d}}%s\n",
				fi, f_roles[fi], r.label, r.cid, OBJ_NAMES[int(c.objective)], c.mdl_margin_bits, c.row_gain_lambda, c.trim_thresh,
				r.trials, r.un_sum, r.un_n, htr, hus, hun, hex, hfb, comma)
		}
		strings.write_string(&sb, "  ]\n}\n")
		_ = os.write_entire_file(fmt.tprintf("%s/FROZEN-CANDIDATES.json", out_dir), transmute([]u8)strings.to_string(sb))
		strings.builder_destroy(&sb)
	}

	// 5. MEMORY-ACCOUNTING.json (Section 2.5: all 10 categories separately on N=16, 32, 64, 128!)
	{
		sb: strings.Builder; strings.builder_init(&sb)
		strings.write_string(&sb, "{\n  \"campaign\": \"cap-polygenesis-a001\",\n  \"note\": \"Logical payload is separated from physical allocated capacity and transient workspace.\",\n  \"profiles\": [\n")
		dims := [4]Habitat_Kind{.H00_S1_SHARED_LAW_EXC, .H06_N32_RANK4_MIXED, .H07_N64_RANK6_LOCAL_GLOB, .H08_N128_RANK4_SPARSE25}
		for dh, di in dims {
			poly_build_world(w_s, dh, u64(88000 + di))
			_ = poly_run_world(w_s, frozen_cfgs[0], st_s, ws_s)
			d_m: Poly_Diag_Counters
			_, sb_m := poly_cbwa_seal_and_reopen(st_s, &d_m, st_r)
			mm := poly_mem_accounting(st_s, sb_m)
			comma := "," if di < 3 else ""
			fmt.sbprintf(&sb, "    {{\"habitat\": \"%s\", \"n_dim\": %d, \"active_logical_payload_b\": %d, \"sheltered_knowledge_b\": %d, \"residual_storage_b\": %d, \"observation_metadata_b\": %d, \"candidate_populations_b\": %d, \"temporary_workspace_b\": %d, \"allocated_capacity_b\": %d, \"actual_resident_structures_b\": %d, \"serialized_continuation_b\": %d, \"peak_working_memory_b\": %d}}%s\n",
				HABITAT_NAMES[int(dh)], w_s.n_dim, mm.active_logical_payload_b, mm.sheltered_knowledge_b,
				mm.residual_storage_b, mm.observation_metadata_b, mm.candidate_populations_b, mm.temporary_workspace_b,
				mm.allocated_capacity_b, mm.actual_resident_structures_b, mm.serialized_continuation_b, mm.peak_working_memory_b, comma)
		}
		strings.write_string(&sb, "  ]\n}\n")
		_ = os.write_entire_file(fmt.tprintf("%s/MEMORY-ACCOUNTING.json", out_dir), transmute([]u8)strings.to_string(sb))
		strings.builder_destroy(&sb)
	}

	// 6. RUNTIME-ACCOUNTING.json + SUSCEPTIBILITY + CBWA + CAP-FROZEN PARITY RECEIPT
	{
		tot_tr := tr1 + tr2 + tr3 + tr4 + tr5
		tot_ob := ob1 + ob2 + ob3 + ob4 + ob5
		tot_ev := ev1 + ev2 + ev3 + ev4 + ev5
		tot_tx := tx1 + tx2 + tx3 + tx4 + tx5
		tot_dr := dr1 + dr2 + dr3 + dr4 + dr5
		tot_cr := cr1 + cr2 + cr3 + cr4
		sb: strings.Builder; strings.builder_init(&sb)
		fmt.sbprintf(&sb, "{{\n  \"campaign\": \"cap-polygenesis-a001\",\n  \"workers\": %d,\n  \"target_seconds\": %d,\n  \"actual_principal_ms\": %d,\n  \"total_trials\": %d,\n  \"total_observations\": %d,\n  \"total_candidate_evals\": %d,\n  \"total_transactions\": %d,\n  \"total_conservation_drifts\": %d,\n  \"total_credit_donor_calls\": %d,\n  \"distinct_configs\": %d,\n  \"cbwa_continuation_parity\": {{\"passed\": %d, \"total\": %d, \"serialized_bytes\": %d}},\n  \"susceptibility_stress\": {{\"isolated_l1_sum\": %d, \"coherent_l1_sum\": %d}},\n  \"cap_frozen_baseline_s1_s6\": {{\"s1_un_sum\": %d, \"s2_births\": %d, \"s3_un_sum\": %d, \"s5_p2_un_sum\": %d, \"s6_p3_un_sum\": %d, \"root\": \"%016x\"}},\n  \"phases\": [\n",
			NUM_WORKERS, total_seconds, total_ms, tot_tr, tot_ob, tot_ev, tot_tx, tot_dr, tot_cr, n_pop,
			cbwa_tests_ok, cbwa_tests_tot, cbwa_ser_b_last, susc_iso_sum, susc_coh_sum,
			capf_s1_un, capf_s2_b, capf_s3_un, capf_s5_p2, capf_s6_p3, capf_root)
		fmt.sbprintf(&sb, "    {{\"phase\": 1, \"name\": \"Calibration_And_Baseline_Parity\", \"ms\": %d, \"trials\": %d, \"drifts\": %d}},\n", a1_ms, tr1, dr1)
		fmt.sbprintf(&sb, "    {{\"phase\": 2, \"name\": \"Massive_Discovery_Populations\", \"ms\": %d, \"trials\": %d, \"drifts\": %d}},\n", a2_ms, tr2, dr2)
		fmt.sbprintf(&sb, "    {{\"phase\": 3, \"name\": \"Coalition_And_Evolutionary_Refinement\", \"ms\": %d, \"trials\": %d, \"drifts\": %d}},\n", a3_ms, tr3, dr3)
		fmt.sbprintf(&sb, "    {{\"phase\": 4, \"name\": \"Plasticity_CbWA_And_Susceptibility\", \"ms\": %d, \"trials\": %d, \"drifts\": %d}},\n", a4_ms, tr4, dr4)
		fmt.sbprintf(&sb, "    {{\"phase\": 5, \"name\": \"Frozen_Candidate_Holdout\", \"ms\": %d, \"trials\": %d, \"drifts\": %d}}\n  ]\n}}\n", a5_ms, tr5, dr5)
		_ = os.write_entire_file(fmt.tprintf("%s/RUNTIME-ACCOUNTING.json", out_dir), transmute([]u8)strings.to_string(sb))
		strings.builder_destroy(&sb)
	}
	return true
}

main :: proc() {
	mode := "preflight"
	out_dir := "C:/code land/clean-rust/Orraea-Odin/cap-polygenesis-a001"
	seconds: i64 = 600
	for arg in os.args[1:] {
		if strings.has_prefix(arg, "--mode=") { mode = arg[len("--mode="):] }
		else if strings.has_prefix(arg, "--out=") { out_dir = arg[len("--out="):] }
		else if strings.has_prefix(arg, "--seconds=") {
			v, ok := strconv.parse_i64(arg[len("--seconds="):])
			if ok && v > 0 { seconds = v }
		}
	}
	switch mode {
	case "preflight":
		pf := run_poly_preflight(out_dir)
		fmt.printf("CAP-POLYGENESIS-a001 PREFLIGHT: %d/%d PASS\n", pf.passed, pf.total)
		for i in 0 ..< 15 {
			g := pf.gates[i]
			fmt.printf("  %-3s %-42s %-4s | %s\n", g.id, g.name, "PASS" if g.passed else "FAIL", g.detail)
		}
		if !pf.all_passed { os.exit(1) }
	case "reactor":
		if !run_reference_reactor(out_dir, seconds) { os.exit(1) }
	case:
		fmt.printf("Unknown mode: %s\n", mode); os.exit(2)
	}
}
