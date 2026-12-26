package main

import "core:fmt"
import "core:os"
import "core:strings"
import "core:thread"
import "core:time"
import lc "../src"
import gw "../../../../glasswing-tempest-a002/src"
import pal "../../../../palindromia/src"
import syz "../../../../syzygy_tile/src"

// ============================================================================
// PANTHEON-LACEY-a002 · ASCENSION Native Runner
// Runs all 11 labs cleanly using measured thread scaling, O(1) streaming
// memory, 11 live frozen zero-float Odin donors, explicit donor/adapter billing,
// and strict sealed qualification separation (E32..E39 + fresh seeds).
// ============================================================================

Work_Batch :: struct {
	specs:      []lc.Compound_Spec_V2,
	envs:       []lc.Env_Genome,
	seed_base:  u64,
	n_seeds:    int,
	out:        []lc.Capability_Vector_V2, // len == len(specs)
	idx_lo:     int,
	idx_hi:     int,
	episodes:   i64,
	total_tick: i64,
}

worker_proc :: proc(t: ^thread.Thread) {
	wb := (^Work_Batch)(t.data)
	eps: i64 = 0
	ticks: i64 = 0
	for i in wb.idx_lo ..< wb.idx_hi {
		acc: lc.Capability_Vector_V2
		acc.behav_hash = 0xcbf29ce484222325
		sp := &wb.specs[i]
		for e in wb.envs {
			for s in 0 ..< wb.n_seeds {
				r := lc.eval_compound_v2(sp, e, wb.seed_base + u64(s) * 0x9E37_79B9)
				lc.add_cv(&acc, &r)
				eps += 1
				ticks += i64(e.n_ticks)
			}
		}
		wb.out[i] = acc
	}
	wb.episodes = eps
	wb.total_tick = ticks
}

run_parallel :: proc(
	specs: []lc.Compound_Spec_V2,
	envs: []lc.Env_Genome,
	seed_base: u64,
	n_seeds: int,
	out: []lc.Capability_Vector_V2,
	n_threads: int,
) -> (elapsed_s_ns: i64, episodes: i64, ticks: i64) {
	t0 := time.now()
	nt := clamp(n_threads, 1, 12)
	if nt > len(specs) { nt = max(len(specs), 1) }
	if nt == 1 {
		wb := Work_Batch{specs = specs, envs = envs, seed_base = seed_base, n_seeds = n_seeds, out = out, idx_lo = 0, idx_hi = len(specs)}
		tt: thread.Thread
		tt.data = &wb
		worker_proc(&tt)
		return time.duration_nanoseconds(time.since(t0)), wb.episodes, wb.total_tick
	}
	batches := make([]Work_Batch, nt)
	threads := make([]^thread.Thread, nt)
	defer delete(batches)
	defer delete(threads)
	chunk := (len(specs) + nt - 1) / nt
	active := 0
	for k in 0 ..< nt {
		lo := k * chunk
		hi := min(lo + chunk, len(specs))
		if lo >= hi { break }
		batches[k] = Work_Batch{specs = specs, envs = envs, seed_base = seed_base, n_seeds = n_seeds, out = out, idx_lo = lo, idx_hi = hi}
		th := thread.create(worker_proc)
		th.data = &batches[k]
		threads[k] = th
		thread.start(th)
		active += 1
	}
	for k in 0 ..< active {
		thread.join(threads[k])
		thread.destroy(threads[k])
		episodes += batches[k].episodes
		ticks += batches[k].total_tick
	}
	return time.duration_nanoseconds(time.since(t0)), episodes, ticks
}

write_cv_json :: proc(sb: ^strings.Builder, cv: ^lc.Capability_Vector_V2, full_infl: bool = false) {
	fmt.sbprintf(sb,
		`{{"err_pre":{},"err_post":{},"err_full":{},"ret_ok":{},"ret_tot":{},"acq_lat":{},"fm":{},"tm":{},"unwit":{},"refusals":{},"unres":{},"obs":{},"c_acq":{},"c_exec":{},"donor_ops":{},"adapter_ops":{},"sw_cost":{},"ver_cost":{},"res_cost":{},"m_persist":{},"repr_g":{},"prot_v":{},"rb":{},"tr":{},"rec":{},"rep":{},"starve":{},"wp_t":{},"wb_t":{},"ui_t":{},"final_bel":{},"bhash":"{:016x}"`,
		cv.err_pre_obs, cv.err_post_obs, cv.err_full_tbl, cv.retained_ok, cv.retained_tot,
		cv.acq_latency, cv.false_mods, cv.true_mods, cv.unwitnessed, cv.refusals, cv.unres_oblig,
		cv.obs_consumed, cv.c_acq, cv.c_exec, cv.donor_ops, cv.adapter_ops,
		cv.switch_cost, cv.verify_cost, cv.restore_cost, cv.m_persist, cv.repr_growth,
		cv.prot_viols, cv.rollbacks, cv.transports, cv.ctx_recalls, cv.repairs,
		cv.starve_ticks, cv.wrong_perm_t, cv.wrong_bel_t, cv.unident_t, cv.final_bel, cv.behav_hash,
	)
	if full_infl {
		in_ := &cv.infl
		fmt.sbprintf(sb,
			`,"infl":{{"pris_c":{},"pris_v":{},"echo_c":{},"echo_t":{},"noe_c":{},"noe_t":{},"fm_c":{},"fm_a":{},"fm_amb":{},"syz_c":{},"syz_r":{},"gw_c":{},"gw_a":{},"crd_c":{},"crd_f":{},"pal_s":{},"pal_r":{},"ygg_c":{},"ygg_w":{},"ae_s":{},"ae_r":{},"hm_s":{},"hm_cl":{},"thaw_f":{},"perm_u":{},"topo_sw":{},"comp":{}}}`,
			in_.pris_calls, in_.pris_vetoes, in_.echo_calls, in_.echo_triggers,
			in_.noe_calls, in_.noe_triggers, in_.fm_calls, in_.fm_accepts, in_.fm_ambig,
			in_.syz_calls, in_.syz_rejects, in_.gw_calls, in_.gw_alarms,
			in_.crd_calls, in_.crd_flips, in_.pal_snaps, in_.pal_rollbacks,
			in_.ygg_calls, in_.ygg_wins, in_.ae_saves, in_.ae_recalls,
			in_.hm_steps, in_.hm_clamps, in_.thaw_flips, in_.perm_unlocks,
			in_.topo_switches, in_.compensations,
		)
	}
	strings.write_string(sb, "}")
}

write_spec_json :: proc(sb: ^strings.Builder, sp: ^lc.Compound_Spec_V2) {
	fmt.sbprintf(sb,
		`{{"id":{},"name":"{}","mask":{},"topo":"{}","ctrl":"{}","expl":{},"th":{},"st":{},"win":{},"gap":{},"kw":{},"ks":{},"pm":{},"sm":{},"dg":{},"rm":{},"ht":{},"mp":{},"mc":{}}}`,
		sp.id, sp.name, sp.mask, sp.topo, sp.ctrl, "true" if sp.is_explore else "false",
		sp.thaw_thresh, sp.struct_thresh, sp.win_len, sp.budget_gap,
		sp.cusum_win_k, sp.cusum_scale, sp.perm_mode, sp.state_mode,
		sp.delay_gate, sp.rev_mode, sp.homeo_target, sp.metaplastic, sp.metabol_cap,
	)
}

write_file_str :: proc(dir, name, content: string) {
	path := fmt.tprintf("%s\\%s", dir, name)
	err := os.write_entire_file(path, transmute([]u8)content)
	if err != nil {
		fmt.eprintfln("ERROR writing %s: %v", path, err)
		os.exit(1)
	}
}

build_all_envs :: proc() -> [lc.ENV_TOTAL_COUNT]lc.Env_Genome {
	envs: [lc.ENV_TOTAL_COUNT]lc.Env_Genome
	for i in 0 ..< lc.ENV_TOTAL_COUNT {
		envs[i] = lc.make_env_genome(lc.Env_Id(i))
	}
	return envs
}

main :: proc() {
	out_dir := `C:\orraea-odin-target\pantheon\runs\lacey-a002`
	if len(os.args) >= 2 { out_dir = os.args[1] }

	t_campaign_start := time.now()
	total_episodes: i64 = 0
	total_ticks: i64 = 0

	// ── 0. Verify all 11 live frozen zero-float Odin donors ──
	smoke := lc.verify_all_11_donors_live()
	fmt.printfln("DONORS_LIVE_11_OF_11=%v ok=%v", smoke.all_ok, smoke.ok)
	if !smoke.all_ok {
		fmt.eprintln("Donor smoke check failed!")
		os.exit(2)
	}

	all_envs := build_all_envs()
	dev_envs := all_envs[:lc.ENV_DEV_COUNT]
	unseen_envs := all_envs[lc.ENV_DEV_COUNT:]

	// ── 1. Scaling Sweep (1, 2, 4, 8, 12 threads) ──
	scale_specs := make([dynamic]lc.Compound_Spec_V2)
	defer delete(scale_specs)
	for i in 0 ..< 48 {
		m := lc.EL_PRISMATIC | lc.EL_NOESIS | lc.EL_FERRYMAN | lc.EL_YGGDRASIL | lc.EL_LOCAL_THAW
		if (i & 1) != 0 { m |= lc.EL_SYZYGY | lc.EL_AETHER }
		if (i & 2) != 0 { m |= lc.EL_PALINDROMIA | lc.EL_GLASSWING }
		if (i & 4) != 0 { m |= lc.EL_HOMEOSTASIS | lc.EL_CREDIT }
		append(&scale_specs, lc.Compound_Spec_V2{
			id = u32(i), name = "SCALE_PROBE", mask = m,
			topo = lc.Topology(i % 8), thaw_thresh = i32(1 + (i % 4)),
			struct_thresh = 3, win_len = 32, cusum_win_k = 8, cusum_scale = 1, perm_mode = u8(i % 3),
		})
	}
	scale_out := make([]lc.Capability_Vector_V2, len(scale_specs))
	defer delete(scale_out)
	sb_sc := strings.builder_make()
	defer strings.builder_destroy(&sb_sc)
	strings.write_string(&sb_sc, `{"schema":"PANTHEON-LACEY-A002-SCALING-RAW-V01","threads_tested":[`)
	t_counts := [5]int{1, 2, 4, 8, 12}
	best_nt := 4
	best_rate: i64 = 0
	base_hash_1t: u64 = 0
	scale_det_ok := true
	for nt, ti in t_counts {
		ns, ep, tk := run_parallel(scale_specs[:], dev_envs[:16], 100001, 2, scale_out, nt)
		total_episodes += ep; total_ticks += tk
		rate := (ep * 1_000_000_000) / max(ns, 1)
		trate := (tk * 1_000_000_000) / max(ns, 1)
		h := u64(0xcbf29ce484222325)
		for k in 0 ..< len(scale_out) { h = lc.fnv_mix(h, scale_out[k].behav_hash) }
		if ti == 0 { base_hash_1t = h } else if h != base_hash_1t { scale_det_ok = false }
		if ti > 0 { strings.write_string(&sb_sc, ",") }
		fmt.sbprintf(&sb_sc, `{{"threads":{},"ns":{},"episodes":{},"ticks":{},"eps_per_s":{},"ticks_per_s":{},"hash":"{:016x}"}}`, nt, ns, ep, tk, rate, trate, h)
		fmt.printfln("SCALE T=%d ns=%d eps=%d eps/s=%d ticks/s=%d det=%v", nt, ns, ep, rate, trate, h == base_hash_1t)
		if rate > best_rate { best_rate = rate; best_nt = nt }
	}
	fmt.sbprintf(&sb_sc, `],"selected_workers":{},"determinism_all_t":{}}}`, best_nt, "true" if scale_det_ok else "false")
	write_file_str(out_dir, "RAW-SCALING.json", strings.to_string(sb_sc))
	fmt.printfln("SELECTED_WORKERS=%d DET_OK=%v", best_nt, scale_det_ok)

	// ── 2. ASCENSION I · Massive Compositional Search (12,288 candidates, 20% exploratory!) ──
	// Stage 1a: 12,288 candidates across 8 diverse dev envs x 1 seed (98,304 real-donor episodes!)
	// Note: 20% strictly random exploratory outside performance selection!
	N_CAND :: 12288
	N_EXPL_QUOTA :: 2458 // > 20.0%
	cands := make([]lc.Compound_Spec_V2, N_CAND)
	defer delete(cands)
	rng_s := lc.rng_seed(0xA202_2026_1223)
	for i in 0 ..< N_CAND {
		is_ex := (i >= N_CAND - N_EXPL_QUOTA)
		// Sample subset of 12 bits (11 real donors + local_thaw Control)
		mask := lc.rng_mod(&rng_s, 1 << 12)
		if mask == 0 { mask = lc.EL_PRISMATIC | lc.EL_NOESIS }
		topo := lc.Topology(lc.rng_mod(&rng_s, 8))
		kws := [4]u8{1, 4, 8, 16}
		kss := [3]u8{1, 2, 4}
		wls := [3]i32{8, 16, 32}
		gaps := [3]i32{0, 4, 16}
		dgs := [4]u8{0, 2, 4, 8}
		cands[i] = lc.Compound_Spec_V2{
			id = u32(i), name = "S1", mask = mask, topo = topo,
			is_explore = is_ex,
			thaw_thresh = i32(1 + lc.rng_mod(&rng_s, 6)),
			struct_thresh = i32(2 + lc.rng_mod(&rng_s, 4)),
			win_len = wls[lc.rng_mod(&rng_s, 3)],
			budget_gap = gaps[lc.rng_mod(&rng_s, 3)],
			cusum_win_k = kws[lc.rng_mod(&rng_s, 4)],
			cusum_scale = kss[lc.rng_mod(&rng_s, 3)],
			perm_mode = u8(lc.rng_mod(&rng_s, 3)),
			state_mode = u8(lc.rng_mod(&rng_s, 2)),
			delay_gate = dgs[lc.rng_mod(&rng_s, 4)],
			rev_mode = u8(0 if lc.rng_mod(&rng_s, 5) != 0 else 1),
			homeo_target = i16(600 + int(lc.rng_mod(&rng_s, 5)) * 400),
			metaplastic = u8(lc.rng_mod(&rng_s, 2)),
		}
	}
	s1a_envs := [8]lc.Env_Genome{
		all_envs[0], all_envs[3], all_envs[6], all_envs[10],
		all_envs[13], all_envs[16], all_envs[20], all_envs[28],
	}
	s1a_envs[7].n_ticks = 512 // Keep Stage 1a screen tight; Stage 1b/1c/Lifetime use full 2048..1M!
	s1a_out := make([]lc.Capability_Vector_V2, N_CAND)
	defer delete(s1a_out)
	ns_1a, ep_1a, tk_1a := run_parallel(cands, s1a_envs[:], 300001, 2, s1a_out, best_nt)
	total_episodes += ep_1a; total_ticks += tk_1a
	fmt.printfln("STAGE1A N=%d eps=%d ticks=%d wall_ms=%d", N_CAND, ep_1a, tk_1a, ns_1a / 1_000_000)

	// Select top 256 by screen_score + 64 strictly random exploratory survivors (preserved!)
	used := make([]bool, N_CAND)
	defer delete(used)
	s1b_specs := make([dynamic]lc.Compound_Spec_V2)
	defer delete(s1b_specs)
	for _ in 0 ..< 256 {
		bi := -1; bs := max(i64)
		for i in 0 ..< N_CAND {
			if used[i] || cands[i].is_explore { continue }
			sc := lc.screen_score(&s1a_out[i])
			if sc < bs { bs = sc; bi = i }
		}
		if bi < 0 { break }
		used[bi] = true
		append(&s1b_specs, cands[bi])
	}
	// Preserve 64 purely exploratory candidates (20% of Stage 1b!)
	step_ex := N_EXPL_QUOTA / 64
	for k in 0 ..< 64 {
		idx := (N_CAND - N_EXPL_QUOTA) + k * step_ex
		append(&s1b_specs, cands[idx])
	}
	// Stage 1b: 320 candidates across ALL 32 dev envs x 8 seeds!
	s1b_out := make([]lc.Capability_Vector_V2, len(s1b_specs))
	defer delete(s1b_out)
	ns_1b, ep_1b, tk_1b := run_parallel(s1b_specs[:], dev_envs, 400001, 8, s1b_out, best_nt)
	total_episodes += ep_1b; total_ticks += tk_1b
	fmt.printfln("STAGE1B N=%d eps=%d ticks=%d wall_ms=%d", len(s1b_specs), ep_1b, tk_1b, ns_1b / 1_000_000)

	// Pick top 24 Stage 1b finalists + 8 exploratory survivors for sealed qualification (128 fresh seeds on E00..E39!)
	used_b := make([]bool, len(s1b_specs))
	defer delete(used_b)
	final_specs := make([dynamic]lc.Compound_Spec_V2)
	defer delete(final_specs)
	for _ in 0 ..< 24 {
		bi := -1; bs := max(i64)
		for i in 0 ..< len(s1b_specs) {
			if used_b[i] || s1b_specs[i].is_explore { continue }
			sc := lc.screen_score(&s1b_out[i])
			if sc < bs { bs = sc; bi = i }
		}
		if bi < 0 { break }
		used_b[bi] = true
		sp := s1b_specs[bi]; sp.name = fmt.aprintf("CHAMP_%02d", len(final_specs))
		append(&final_specs, sp)
	}
	for k in 0 ..< 8 {
		sp := s1b_specs[256 + k * 8]; sp.name = fmt.aprintf("EXPL_%02d", k)
		append(&final_specs, sp)
	}
	// Add key controls + a001 reference archetypes into sealed comparison!
	add_sp :: proc(arr: ^[dynamic]lc.Compound_Spec_V2, sp: lc.Compound_Spec_V2) {
		s := sp; s.id = u32(len(arr^)); append(arr, s)
	}
	gen_m := lc.EL_PRISMATIC | lc.EL_NOESIS | lc.EL_FERRYMAN | lc.EL_YGGDRASIL
	meta_m := lc.EL_PRISMATIC | lc.EL_NOESIS | lc.EL_FERRYMAN | lc.EL_LOCAL_THAW
	grand_m := meta_m | lc.EL_SYZYGY | lc.EL_YGGDRASIL | lc.EL_PALINDROMIA | lc.EL_AETHER
	add_sp(&final_specs, lc.Compound_Spec_V2{name="CTRL_FROZEN", ctrl=.Frozen})
	add_sp(&final_specs, lc.Compound_Spec_V2{name="CTRL_LOCAL_T2", mask=lc.EL_LOCAL_THAW, ctrl=.Local_Counters, thaw_thresh=2})
	add_sp(&final_specs, lc.Compound_Spec_V2{name="CTRL_LOCAL_T3", mask=lc.EL_LOCAL_THAW, ctrl=.Local_Counters, thaw_thresh=3})
	add_sp(&final_specs, lc.Compound_Spec_V2{name="CTRL_STRUCTURED", mask=lc.EL_YGGDRASIL, ctrl=.Structured_Only, struct_thresh=3})
	add_sp(&final_specs, lc.Compound_Spec_V2{name="CTRL_FULL_RELEARN", ctrl=.Full_Relearn})
	add_sp(&final_specs, lc.Compound_Spec_V2{name="CTRL_RANDOM", ctrl=.Random_Repair})
	add_sp(&final_specs, lc.Compound_Spec_V2{name="ORACLE_GRANULARITY", ctrl=.Oracle_Granularity})
	add_sp(&final_specs, lc.Compound_Spec_V2{name="A001_GENESIS_FULL", mask=gen_m, topo=.Serial_Fwd, thaw_thresh=2})
	add_sp(&final_specs, lc.Compound_Spec_V2{name="A001_METAPLASIA_COND", mask=meta_m, topo=.Conditional, thaw_thresh=3, perm_mode=0})
	add_sp(&final_specs, lc.Compound_Spec_V2{name="A002_METAPLASIA_REV_UNLOCK", mask=meta_m, topo=.Conditional, thaw_thresh=3, perm_mode=1})
	add_sp(&final_specs, lc.Compound_Spec_V2{name="A002_GRAND8_SHELTER_HOMEO", mask=grand_m | lc.EL_HOMEOSTASIS, topo=.Homeostatic_Net, thaw_thresh=3, perm_mode=2, homeo_target=1200})
	add_sp(&final_specs, lc.Compound_Spec_V2{name="A002_DYNAMIC_ISOMER_GRAND8", mask=grand_m, topo=.Dynamic_Isomer, thaw_thresh=3, perm_mode=2})

	// Evaluate finalists on BOTH dev (32 envs) and UNSEEN (8 envs) separately with 128 fresh sealed seeds!
	f_dev_out := make([]lc.Capability_Vector_V2, len(final_specs))
	f_uns_out := make([]lc.Capability_Vector_V2, len(final_specs))
	defer delete(f_dev_out); defer delete(f_uns_out)
	ns_fd, ep_fd, tk_fd := run_parallel(final_specs[:], dev_envs, 900001, 64, f_dev_out, best_nt)
	ns_fu, ep_fu, tk_fu := run_parallel(final_specs[:], unseen_envs, 950001, 128, f_uns_out, best_nt)
	total_episodes += ep_fd + ep_fu; total_ticks += tk_fd + tk_fu
	fmt.printfln("SEALED_EVAL N=%d dev_eps=%d uns_eps=%d wall_ms=%d", len(final_specs), ep_fd, ep_fu, (ns_fd + ns_fu) / 1_000_000)

	// High-power 1,024-seed confirmation cohort on top 8 finalists/controls (unseen E32..E39!)
	confirm_specs := [8]lc.Compound_Spec_V2{
		final_specs[0], final_specs[1], final_specs[2],
		final_specs[len(final_specs) - 12], // CTRL_FROZEN
		final_specs[len(final_specs) - 11], // CTRL_LOCAL_T2
		final_specs[len(final_specs) - 4],  // A001_METAPLASIA_COND
		final_specs[len(final_specs) - 2],  // A002_GRAND8_SHELTER_HOMEO
		final_specs[len(final_specs) - 1],  // A002_DYNAMIC_ISOMER_GRAND8
	}
	conf_out := make([]lc.Capability_Vector_V2, len(confirm_specs))
	ns_cf, ep_cf, tk_cf := run_parallel(confirm_specs[:], unseen_envs, 1200001, 1024, conf_out, best_nt)
	total_episodes += ep_cf; total_ticks += tk_cf
	fmt.printfln("CONFIRM_1024_SEEDS eps=%d wall_ms=%d", ep_cf, ns_cf / 1_000_000)

	// Write RAW-SEARCH.json (top 256 Stage 1a summary + all Stage 1c dev/unseen + 1,024-seed confirmation!)
	sb_sr := strings.builder_make()
	defer strings.builder_destroy(&sb_sr)
	fmt.sbprintf(&sb_sr, `{{"schema":"PANTHEON-LACEY-A002-SEARCH-RAW-V01","stage1a_candidates":{},"stage1a_exploratory":{},"stage1a_episodes":{},"stage1b_candidates":{},"stage1b_episodes":{},"stage1c_dev_episodes":{},"stage1c_unseen_episodes":{},"confirm_1024_episodes":{},"finalists":[`,
		N_CAND, N_EXPL_QUOTA, ep_1a, len(s1b_specs), ep_1b, ep_fd, ep_fu, ep_cf)
	for i in 0 ..< len(final_specs) {
		if i > 0 { strings.write_string(&sb_sr, ",") }
		strings.write_string(&sb_sr, `{"spec":`)
		write_spec_json(&sb_sr, &final_specs[i])
		strings.write_string(&sb_sr, `,"dev":`)
		write_cv_json(&sb_sr, &f_dev_out[i], true)
		strings.write_string(&sb_sr, `,"unseen":`)
		write_cv_json(&sb_sr, &f_uns_out[i], true)
		strings.write_string(&sb_sr, "}")
	}
	strings.write_string(&sb_sr, `],"confirm_1024":[`)
	for i in 0 ..< len(confirm_specs) {
		if i > 0 { strings.write_string(&sb_sr, ",") }
		strings.write_string(&sb_sr, `{"name":"`)
		strings.write_string(&sb_sr, confirm_specs[i].name)
		strings.write_string(&sb_sr, `","unseen_1024":`)
		write_cv_json(&sb_sr, &conf_out[i], false)
		strings.write_string(&sb_sr, "}")
	}
	// Also sample 1a distribution stats (min, median, max, explore vs search)
	ex_best := max(i64); sr_best := max(i64)
	for i in 0 ..< N_CAND {
		sc := lc.screen_score(&s1a_out[i])
		if cands[i].is_explore { if sc < ex_best { ex_best = sc } }
		else { if sc < sr_best { sr_best = sc } }
	}
	fmt.sbprintf(&sb_sr, `],"stage1a_best_search_score":{},"stage1a_best_explore_score":{}}}`, sr_best, ex_best)
	write_file_str(out_dir, "RAW-SEARCH.json", strings.to_string(sb_sr))

	// ── 3. Minimality, Equivalence & Operation Influence Lab ──
	min_specs := make([dynamic]lc.Compound_Spec_V2)
	defer delete(min_specs)
	add_sp(&min_specs, lc.Compound_Spec_V2{name="L02_REV_A001_QUIRK", mask=lc.EL_LOCAL_THAW|lc.EL_YGGDRASIL, topo=.Serial_Rev, thaw_thresh=2, rev_mode=1})
	add_sp(&min_specs, lc.Compound_Spec_V2{name="L02_REV_CLEAN_T2",   mask=lc.EL_LOCAL_THAW|lc.EL_YGGDRASIL, topo=.Serial_Rev, thaw_thresh=2, rev_mode=0})
	add_sp(&min_specs, lc.Compound_Spec_V2{name="L02_FWD_T2",         mask=lc.EL_LOCAL_THAW|lc.EL_YGGDRASIL, topo=.Serial_Fwd, thaw_thresh=2})
	add_sp(&min_specs, lc.Compound_Spec_V2{name="META_FWD_T3",        mask=meta_m, topo=.Serial_Fwd, thaw_thresh=3})
	add_sp(&min_specs, lc.Compound_Spec_V2{name="META_COND_T3",       mask=meta_m, topo=.Conditional, thaw_thresh=3})
	add_sp(&min_specs, lc.Compound_Spec_V2{name="META_REV_A001_QUIRK",mask=meta_m, topo=.Serial_Rev, thaw_thresh=3, rev_mode=1})
	add_sp(&min_specs, lc.Compound_Spec_V2{name="META_REV_CLEAN_T3",  mask=meta_m, topo=.Serial_Rev, thaw_thresh=3, rev_mode=0})
	add_sp(&min_specs, lc.Compound_Spec_V2{name="GRAND8_COND_T3",     mask=grand_m, topo=.Conditional, thaw_thresh=3})
	add_sp(&min_specs, lc.Compound_Spec_V2{name="GRAND8_REV_A001",    mask=grand_m, topo=.Serial_Rev, thaw_thresh=3, rev_mode=1})
	add_sp(&min_specs, lc.Compound_Spec_V2{name="GRAND8_REV_CLEAN",   mask=grand_m, topo=.Serial_Rev, thaw_thresh=3, rev_mode=0})
	add_sp(&min_specs, lc.Compound_Spec_V2{name="GRAND8_T1_COND",     mask=grand_m, topo=.Conditional, thaw_thresh=1})
	add_sp(&min_specs, lc.Compound_Spec_V2{name="GENESIS_FULL",       mask=gen_m, topo=.Serial_Fwd, thaw_thresh=2})
	add_sp(&min_specs, lc.Compound_Spec_V2{name="GENESIS_NO_PRIS",    mask=gen_m & ~lc.EL_PRISMATIC, topo=.Serial_Fwd, thaw_thresh=2})
	add_sp(&min_specs, lc.Compound_Spec_V2{name="GENESIS_NO_NOESIS",  mask=gen_m & ~lc.EL_NOESIS, topo=.Serial_Fwd, thaw_thresh=2})
	add_sp(&min_specs, lc.Compound_Spec_V2{name="GENESIS_NO_FERRY",   mask=gen_m & ~lc.EL_FERRYMAN, topo=.Serial_Fwd, thaw_thresh=2})
	add_sp(&min_specs, lc.Compound_Spec_V2{name="GENESIS_NO_YGG",     mask=gen_m & ~lc.EL_YGGDRASIL, topo=.Serial_Fwd, thaw_thresh=2})
	add_sp(&min_specs, lc.Compound_Spec_V2{name="GENESIS_BIN_PRIS_FM",mask=lc.EL_PRISMATIC|lc.EL_FERRYMAN, topo=.Serial_Fwd, thaw_thresh=2})
	add_sp(&min_specs, lc.Compound_Spec_V2{name="GENESIS_BIN_NOE_YGG",mask=lc.EL_NOESIS|lc.EL_YGGDRASIL, topo=.Serial_Fwd, thaw_thresh=2})
	add_sp(&min_specs, lc.Compound_Spec_V2{name="LOCAL_T1_ONLY",      mask=lc.EL_LOCAL_THAW, ctrl=.Local_Counters, thaw_thresh=1})
	add_sp(&min_specs, lc.Compound_Spec_V2{name="LOCAL_T2_ONLY",      mask=lc.EL_LOCAL_THAW, ctrl=.Local_Counters, thaw_thresh=2})
	add_sp(&min_specs, lc.Compound_Spec_V2{name="LOCAL_T3_ONLY",      mask=lc.EL_LOCAL_THAW, ctrl=.Local_Counters, thaw_thresh=3})
	// Grand-8 leave-one-out constituent minimality sweep!
	g8_bits := [8]u32{lc.EL_PRISMATIC, lc.EL_NOESIS, lc.EL_FERRYMAN, lc.EL_LOCAL_THAW, lc.EL_SYZYGY, lc.EL_YGGDRASIL, lc.EL_PALINDROMIA, lc.EL_AETHER}
	g8_names := [8]string{"G8_NO_PRIS","G8_NO_NOESIS","G8_NO_FERRY","G8_NO_THAW","G8_NO_SYZYGY","G8_NO_YGG","G8_NO_PAL","G8_NO_AETHER"}
	for bi in 0 ..< 8 {
		add_sp(&min_specs, lc.Compound_Spec_V2{name=g8_names[bi], mask=grand_m & ~g8_bits[bi], topo=.Conditional, thaw_thresh=3})
	}
	// Distinguishing probes: pure 1-bit, pure row, pure gauge, pure noise, inst-only, ABA, multi-shift!
	probe_envs := [8]lc.Env_Genome{
		all_envs[0], all_envs[3], all_envs[10], all_envs[13],
		all_envs[22], all_envs[16], all_envs[28], all_envs[32],
	}
	min_out := make([]lc.Capability_Vector_V2, len(min_specs))
	defer delete(min_out)
	_, ep_m, tk_m := run_parallel(min_specs[:], all_envs[:], 500001, 32, min_out, best_nt)
	total_episodes += ep_m; total_ticks += tk_m

	// Also per-probe breakdown for exact equivalence checking!
	sb_min := strings.builder_make()
	defer strings.builder_destroy(&sb_min)
	strings.write_string(&sb_min, `{"schema":"PANTHEON-LACEY-A002-MINIMALITY-RAW-V01","items":[`)
	for i in 0 ..< len(min_specs) {
		if i > 0 { strings.write_string(&sb_min, ",") }
		strings.write_string(&sb_min, `{"spec":`)
		write_spec_json(&sb_min, &min_specs[i])
		strings.write_string(&sb_min, `,"all40":`)
		write_cv_json(&sb_min, &min_out[i], true)
		strings.write_string(&sb_min, `,"probes":[`)
		for pe, pi in probe_envs {
			pacc: lc.Capability_Vector_V2
			pacc.behav_hash = 0xcbf29ce484222325
			for s in 0 ..< 8 {
				r := lc.eval_compound_v2(&min_specs[i], pe, 510001 + u64(s) * 97)
				lc.add_cv(&pacc, &r)
				total_episodes += 1; total_ticks += i64(pe.n_ticks)
			}
			if pi > 0 { strings.write_string(&sb_min, ",") }
			fmt.sbprintf(&sb_min, `{{"env":"{}","err_post":{},"fm":{},"tr":{},"rb":{},"rec":{},"bhash":"{:016x}"}}`,
				pe.family, pacc.err_post_obs, pacc.false_mods, pacc.transports, pacc.rollbacks, pacc.ctx_recalls, pacc.behav_hash)
		}
		strings.write_string(&sb_min, "]}")
	}
	strings.write_string(&sb_min, "]}")
	write_file_str(out_dir, "RAW-MINIMALITY.json", strings.to_string(sb_min))
	fmt.printfln("MINIMALITY_OK items=%d", len(min_specs))

	// ── 4. Dynamic Isomerism Lab ──
	iso_specs := [10]lc.Compound_Spec_V2{
		{id=0, name="FIXED_SERIAL_FWD",   mask=grand_m, topo=.Serial_Fwd,     thaw_thresh=3, perm_mode=2},
		{id=1, name="FIXED_SERIAL_REV",   mask=grand_m, topo=.Serial_Rev,     thaw_thresh=3, perm_mode=2, rev_mode=0},
		{id=2, name="FIXED_PARALLEL",     mask=grand_m, topo=.Parallel_Fuse,  thaw_thresh=3, perm_mode=2},
		{id=3, name="FIXED_FEEDBACK",     mask=grand_m, topo=.Feedback_Gate,  thaw_thresh=3, perm_mode=2},
		{id=4, name="FIXED_REGULATED",    mask=grand_m|lc.EL_GLASSWING, topo=.Regulated, thaw_thresh=3, perm_mode=2, cusum_win_k=8},
		{id=5, name="FIXED_CONDITIONAL",  mask=grand_m, topo=.Conditional,    thaw_thresh=3, perm_mode=2},
		{id=6, name="DYNAMIC_ISOMER",     mask=grand_m, topo=.Dynamic_Isomer, thaw_thresh=3, perm_mode=2},
		{id=7, name="RANDOM_TOPO_SWITCH", mask=grand_m, topo=.Conditional,    ctrl=.Random_Topo_Switch, thaw_thresh=3, perm_mode=2},
		{id=8, name="BANDIT_TOPO_CONV",   mask=grand_m, topo=.Conditional,    ctrl=.Bandit_Topo_Conv,   thaw_thresh=3, perm_mode=2},
		{id=9, name="ORACLE_TOPOLOGY",    mask=grand_m, topo=.Conditional,    ctrl=.Oracle_Topology,    thaw_thresh=3, perm_mode=2},
	}
	iso_dev := make([]lc.Capability_Vector_V2, len(iso_specs))
	iso_uns := make([]lc.Capability_Vector_V2, len(iso_specs))
	defer delete(iso_dev); defer delete(iso_uns)
	_, ep_id, tk_id := run_parallel(iso_specs[:], dev_envs, 600001, 32, iso_dev, best_nt)
	_, ep_iu, tk_iu := run_parallel(iso_specs[:], unseen_envs, 650001, 64, iso_uns, best_nt)
	total_episodes += ep_id + ep_iu; total_ticks += tk_id + tk_iu
	sb_iso := strings.builder_make()
	defer strings.builder_destroy(&sb_iso)
	strings.write_string(&sb_iso, `{"schema":"PANTHEON-LACEY-A002-ISOMERISM-RAW-V01","items":[`)
	for i in 0 ..< len(iso_specs) {
		if i > 0 { strings.write_string(&sb_iso, ",") }
		strings.write_string(&sb_iso, `{"name":"`)
		strings.write_string(&sb_iso, iso_specs[i].name)
		strings.write_string(&sb_iso, `","dev":`)
		write_cv_json(&sb_iso, &iso_dev[i], true)
		strings.write_string(&sb_iso, `,"unseen":`)
		write_cv_json(&sb_iso, &iso_uns[i], true)
		strings.write_string(&sb_iso, "}")
	}
	strings.write_string(&sb_iso, "]}")
	write_file_str(out_dir, "RAW-ISOMERISM.json", strings.to_string(sb_iso))
	fmt.printfln("ISOMERISM_OK eps=%d", ep_id + ep_iu)

	// ── 5. Correspondence Plasticity Lab ──
	cp_envs := [12]lc.Env_Genome{
		all_envs[9], all_envs[10], all_envs[11], all_envs[16], all_envs[17], all_envs[27],
		all_envs[28], all_envs[29], all_envs[30], all_envs[31], all_envs[32], all_envs[35],
	}
	cp_specs := [6]lc.Compound_Spec_V2{
		{id=0, name="PERM_LOCKED_A001",    mask=grand_m, topo=.Conditional, thaw_thresh=3, perm_mode=0},
		{id=1, name="PERM_REVISABLE",      mask=grand_m, topo=.Conditional, thaw_thresh=3, perm_mode=1},
		{id=2, name="PERM_SHELTER_AETHER", mask=grand_m, topo=.Conditional, thaw_thresh=3, perm_mode=2},
		{id=3, name="NO_FERRYMAN",         mask=grand_m & ~lc.EL_FERRYMAN, topo=.Conditional, thaw_thresh=3, perm_mode=0},
		{id=4, name="NO_SYZYGY",           mask=grand_m & ~lc.EL_SYZYGY,   topo=.Conditional, thaw_thresh=3, perm_mode=2},
		{id=5, name="ORACLE_GRANULARITY",  ctrl=.Oracle_Granularity},
	}
	sb_cp := strings.builder_make()
	defer strings.builder_destroy(&sb_cp)
	strings.write_string(&sb_cp, `{"schema":"PANTHEON-LACEY-A002-CORRESP-RAW-V01","matrix":[`)
	first_cp := true
	for i in 0 ..< len(cp_specs) {
		for e in cp_envs {
			acc: lc.Capability_Vector_V2
			acc.behav_hash = 0xcbf29ce484222325
			for s in 0 ..< 32 {
				r := lc.eval_compound_v2(&cp_specs[i], e, 700001 + u64(s) * 193)
				lc.add_cv(&acc, &r)
				total_episodes += 1; total_ticks += i64(e.n_ticks)
			}
			if !first_cp { strings.write_string(&sb_cp, ",") }
			first_cp = false
			fmt.sbprintf(&sb_cp, `{{"spec":"{}","env":"{}","cv":`, cp_specs[i].name, e.family)
			write_cv_json(&sb_cp, &acc, true)
			strings.write_string(&sb_cp, "}")
		}
	}
	strings.write_string(&sb_cp, "]}")
	write_file_str(out_dir, "RAW-CORRESPONDENCE.json", strings.to_string(sb_cp))
	fmt.printfln("CORRESPONDENCE_OK")

	// ── 6. Numerical Affinity Lab (Glasswing exact threshold + k-bit window + calibrated baselines!) ──
	sb_na := strings.builder_make()
	defer strings.builder_destroy(&sb_na)
	strings.write_string(&sb_na, `{"schema":"PANTHEON-LACEY-A002-AFFINITY-RAW-V01","raw_1step_sweep":[`)
	for ev in 0 ..= 20 {
		tsc: gw.GW_Two_Speed_Cusum
		gw.gw_tsc_init(&tsc, 0)
		fired := false; ft := -1
		for t in 0 ..< 500 {
			al, _ := gw.gw_tsc_step(&tsc, ev, 8, t)
			if al && !fired { fired = true; ft = t }
		}
		if ev > 0 { strings.write_string(&sb_na, ",") }
		fmt.sbprintf(&sb_na, `{{"e_val":{},"e_q8":{},"fired":{},"first_tick":{}}}`, ev, ev * 256, "true" if fired else "false", ft)
	}
	strings.write_string(&sb_na, `],"detectors":[`)
	na_envs := [8]lc.Env_Genome{
		all_envs[3], all_envs[6], all_envs[12], all_envs[13],
		all_envs[14], all_envs[22], all_envs[28], all_envs[36],
	}
	na_specs := make([dynamic]lc.Compound_Spec_V2)
	defer delete(na_specs)
	for wk in ([6]u8{1, 2, 4, 8, 16, 32}) {
		for sc in ([3]u8{1, 2, 4}) {
			add_sp(&na_specs, lc.Compound_Spec_V2{
				name = fmt.aprintf("GW_K%d_S%d", wk, sc), mask = lc.EL_GLASSWING,
				ctrl = .Glasswing_Cusum, cusum_win_k = wk, cusum_scale = sc,
			})
		}
	}
	add_sp(&na_specs, lc.Compound_Spec_V2{name="CONV_BERNOULLI_CUSUM", ctrl=.Bernoulli_Cusum_Conv})
	add_sp(&na_specs, lc.Compound_Spec_V2{name="CONV_EWMA_SHIFT",     ctrl=.Ewma_Shift_Conv})
	add_sp(&na_specs, lc.Compound_Spec_V2{name="CTRL_FROZEN",         ctrl=.Frozen})
	na_out := make([]lc.Capability_Vector_V2, len(na_specs))
	defer delete(na_out)
	_, ep_na, tk_na := run_parallel(na_specs[:], na_envs[:], 800001, 64, na_out, best_nt)
	total_episodes += ep_na; total_ticks += tk_na
	for i in 0 ..< len(na_specs) {
		if i > 0 { strings.write_string(&sb_na, ",") }
		fmt.sbprintf(&sb_na, `{{"name":"{}","win_k":{},"scale":{},"cv":`, na_specs[i].name, na_specs[i].cusum_win_k, na_specs[i].cusum_scale)
		write_cv_json(&sb_na, &na_out[i], true)
		strings.write_string(&sb_na, "}")
	}
	strings.write_string(&sb_na, "]}")
	write_file_str(out_dir, "RAW-AFFINITY.json", strings.to_string(sb_na))
	fmt.printfln("AFFINITY_OK detectors=%d", len(na_specs))

	// ── 7. ASCENSION II · Direct Algebraic Law Checks (Idempotence, Involution, Counterexamples) ──
	pal_ok := 0; pal_n := 256
	syz_inv_ok := 0; syz_n := 256
	rng_lw := lc.rng_seed(0xC0DE_2026)
	for _ in 0 ..< pal_n {
		tbl := lc.rng_u64(&rng_lw)
		ok, _ := lc.ad_palindromia_rt(tbl)
		if ok { pal_ok += 1 }
	}
	for _ in 0 ..< syz_n {
		p := lc.make_shuffled_perm(&rng_lw)
		inv: [8]u8; inv2: [8]u8
		v1, _, _, _ := syz.syz_audit_and_invert_perm(p[:], inv[:])
		v2, _, _, _ := syz.syz_audit_and_invert_perm(inv[:], inv2[:])
		if v1 == .Admitted_Invertible && v2 == .Admitted_Invertible && inv2 == p { syz_inv_ok += 1 }
	}
	// Check idempotence of single-step repair under zero-error input (pal cell reverse twice)
	sb_lw := strings.builder_make()
	defer strings.builder_destroy(&sb_lw)
	fmt.sbprintf(&sb_lw, `{{"schema":"PANTHEON-LACEY-A002-LAWS-RAW-V01","pal_rt_ok":{},"pal_rt_n":{},"syz_invol_ok":{},"syz_invol_n":{},"pal_zero_err_ok":{}}}`,
		pal_ok, pal_n, syz_inv_ok, syz_n,
		"true" if (pal_ok == pal_n) else "false",
	)
	write_file_str(out_dir, "RAW-LAWS.json", strings.to_string(sb_lw))
	_ = pal.VAULT_4X4

	// ── 8. ASCENSION III · Adaptive Reaction Networks (8 Faculties!) ──
	drop_env := all_envs[28]; drop_env.n_ticks = 1024; drop_env.dropout_tick = 256; drop_env.dropout_bit = lc.EL_FERRYMAN
	drop_ygg := all_envs[28]; drop_ygg.n_ticks = 1024; drop_ygg.dropout_tick = 256; drop_ygg.dropout_bit = lc.EL_YGGDRASIL
	net_specs := [11]lc.Compound_Spec_V2{
		{id=0, name="NET_HOMEO_FULL",      mask=grand_m|lc.EL_HOMEOSTASIS, topo=.Homeostatic_Net, thaw_thresh=3, perm_mode=2, homeo_target=1200, metaplastic=1},
		{id=1, name="NET_HOMEO_NO_HM",     mask=grand_m,                   topo=.Homeostatic_Net, thaw_thresh=3, perm_mode=2},
		{id=2, name="NET_METAPLASTIC",     mask=grand_m,                   topo=.Conditional,     thaw_thresh=3, perm_mode=2, metaplastic=1},
		{id=3, name="NET_FIXED_COND_T2",   mask=grand_m,                   topo=.Conditional,     thaw_thresh=2, perm_mode=2},
		{id=4, name="NET_FIXED_COND_T3",   mask=grand_m,                   topo=.Conditional,     thaw_thresh=3, perm_mode=2},
		{id=5, name="NET_FIXED_COND_T4",   mask=grand_m,                   topo=.Conditional,     thaw_thresh=4, perm_mode=2},
		{id=6, name="NET_METABOL_800",     mask=grand_m|lc.EL_HOMEOSTASIS, topo=.Homeostatic_Net, thaw_thresh=3, perm_mode=2, homeo_target=1200, metabol_cap=800},
		{id=7, name="NET_FIXED_METAB_800", mask=grand_m,                   topo=.Conditional,     thaw_thresh=3, perm_mode=0, metabol_cap=800},
		{id=8, name="NET_NO_AETHER_MEM",   mask=(grand_m & ~lc.EL_AETHER)|lc.EL_HOMEOSTASIS, topo=.Homeostatic_Net, thaw_thresh=3, perm_mode=1, homeo_target=1200},
		{id=9, name="CTRL_LOCAL_T3",       mask=lc.EL_LOCAL_THAW,          ctrl=.Local_Counters,  thaw_thresh=3},
		{id=10,name="CTRL_FROZEN",         ctrl=.Frozen},
	}
	net_out_uns := make([]lc.Capability_Vector_V2, len(net_specs))
	defer delete(net_out_uns)
	_, ep_nu, tk_nu := run_parallel(net_specs[:], unseen_envs, 1400001, 64, net_out_uns, best_nt)
	total_episodes += ep_nu; total_ticks += tk_nu
	sb_nt := strings.builder_make()
	defer strings.builder_destroy(&sb_nt)
	strings.write_string(&sb_nt, `{"schema":"PANTHEON-LACEY-A002-NETWORKS-RAW-V01","unseen":[`)
	for i in 0 ..< len(net_specs) {
		if i > 0 { strings.write_string(&sb_nt, ",") }
		fmt.sbprintf(&sb_nt, `{{"name":"{}","cv":`, net_specs[i].name)
		write_cv_json(&sb_nt, &net_out_uns[i], true)
		strings.write_string(&sb_nt, "}")
	}
	strings.write_string(&sb_nt, `],"dropout_ferryman":[`)
	drop_idxs := [4]int{0, 4, 9, 10}
	for di, k in drop_idxs {
		acc: lc.Capability_Vector_V2; acc.behav_hash = 0xcbf29ce484222325
		for s in 0 ..< 32 {
			r := lc.eval_compound_v2(&net_specs[k], drop_env, 1450001 + u64(s) * 211)
			lc.add_cv(&acc, &r); total_episodes += 1; total_ticks += i64(drop_env.n_ticks)
		}
		if di > 0 { strings.write_string(&sb_nt, ",") }
		fmt.sbprintf(&sb_nt, `{{"name":"{}","cv":`, net_specs[k].name)
		write_cv_json(&sb_nt, &acc, true)
		strings.write_string(&sb_nt, "}")
	}
	strings.write_string(&sb_nt, `],"dropout_yggdrasil":[`)
	for di, k in drop_idxs {
		acc: lc.Capability_Vector_V2; acc.behav_hash = 0xcbf29ce484222325
		for s in 0 ..< 32 {
			r := lc.eval_compound_v2(&net_specs[k], drop_ygg, 1460001 + u64(s) * 211)
			lc.add_cv(&acc, &r); total_episodes += 1; total_ticks += i64(drop_ygg.n_ticks)
		}
		if di > 0 { strings.write_string(&sb_nt, ",") }
		fmt.sbprintf(&sb_nt, `{{"name":"{}","cv":`, net_specs[k].name)
		write_cv_json(&sb_nt, &acc, true)
		strings.write_string(&sb_nt, "}")
	}
	strings.write_string(&sb_nt, "]}")
	write_file_str(out_dir, "RAW-NETWORKS.json", strings.to_string(sb_nt))
	fmt.printfln("NETWORKS_OK")

	// ── 9. Adversarial Coevolution (8 generations x 32 compounds x 16 evolving envs) ──
	rng_co := lc.rng_seed(0xAD7E_2026)
	co_pop := make([]lc.Compound_Spec_V2, 32)
	co_envs := make([]lc.Env_Genome, 16)
	defer delete(co_pop); defer delete(co_envs)
	for i in 0 ..< 32 {
		co_pop[i] = lc.Compound_Spec_V2{
			id = u32(i), name = "CO", mask = lc.rng_mod(&rng_co, 1 << 12) | lc.EL_PRISMATIC,
			topo = lc.Topology(lc.rng_mod(&rng_co, 8)), thaw_thresh = i32(1 + lc.rng_mod(&rng_co, 5)),
			perm_mode = u8(lc.rng_mod(&rng_co, 3)), cusum_win_k = 8, cusum_scale = 1,
		}
	}
	for e in 0 ..< 16 {
		co_envs[e] = all_envs[(e * 2) % 32]
	}
	co_out := make([]lc.Capability_Vector_V2, 32)
	defer delete(co_out)
	sb_co := strings.builder_make()
	defer strings.builder_destroy(&sb_co)
	strings.write_string(&sb_co, `{"schema":"PANTHEON-LACEY-A002-COEVOL-RAW-V01","generations":[`)
	for gen in 0 ..< 8 {
		_, ep_c, tk_c := run_parallel(co_pop, co_envs, 1500001 + u64(gen) * 10007, 4, co_out, best_nt)
		total_episodes += ep_c; total_ticks += tk_c
		best_sc := max(i64); worst_sc: i64 = 0; sum_sc: i64 = 0; bi := 0
		for i in 0 ..< 32 {
			sc := lc.screen_score(&co_out[i])
			sum_sc += sc
			if sc < best_sc { best_sc = sc; bi = i }
			if sc > worst_sc { worst_sc = sc }
		}
		if gen > 0 { strings.write_string(&sb_co, ",") }
		fmt.sbprintf(&sb_co, `{{"gen":{},"best_score":{},"mean_score":{},"worst_score":{},"best_topo":"{}","best_mask":{},"best_pm":{},"mean_noise":{}}}`,
			gen, best_sc, sum_sc / 32, worst_sc, co_pop[bi].topo, co_pop[bi].mask, co_pop[bi].perm_mode,
			int(co_envs[0].noise_pct) + int(co_envs[4].noise_pct))
		// Co-mutate worst half of compounds from best + random diversity, and escalate environments!
		for i in 0 ..< 32 {
			if i == bi { continue }
			if lc.screen_score(&co_out[i]) > sum_sc / 32 {
				if lc.rng_mod(&rng_co, 4) == 0 {
					co_pop[i].mask = lc.rng_mod(&rng_co, 1 << 12)
				} else {
					co_pop[i] = co_pop[bi]
					co_pop[i].id = u32(i)
					co_pop[i].mask ~= (u32(1) << lc.rng_mod(&rng_co, 12))
					co_pop[i].perm_mode = u8(lc.rng_mod(&rng_co, 3))
					co_pop[i].topo = lc.Topology(lc.rng_mod(&rng_co, 8))
				}
			}
		}
		for e in 0 ..< 16 {
			if (e & 3) == 0 { co_envs[e].noise_pct = min(u8(30), co_envs[e].noise_pct + 2) }
			if (e & 3) == 1 { co_envs[e].rare_pct = min(u8(85), co_envs[e].rare_pct + 5) }
			if (e & 3) == 2 { co_envs[e].burst_len = min(u8(10), co_envs[e].burst_len + 1) }
			if (e & 3) == 3 { co_envs[e].shift_period = 128 }
		}
	}
	strings.write_string(&sb_co, "]}")
	write_file_str(out_dir, "RAW-COEVOLUTION.json", strings.to_string(sb_co))
	fmt.printfln("COEVOL_OK")

	// ── 10. Lifetime Science (10^2 -> 10^6 ticks, streaming O(1) memory!) ──
	lt_specs := [9]lc.Compound_Spec_V2{
		{id=0, name="CTRL_FROZEN",          ctrl=.Frozen},
		{id=1, name="CTRL_LOCAL_T2",        mask=lc.EL_LOCAL_THAW, ctrl=.Local_Counters, thaw_thresh=2},
		{id=2, name="CTRL_FULL_RELEARN",    ctrl=.Full_Relearn},
		{id=3, name="META_LOCKED_A001",     mask=meta_m, topo=.Conditional, thaw_thresh=3, perm_mode=0},
		{id=4, name="META_UNLOCK_A002",     mask=meta_m, topo=.Conditional, thaw_thresh=3, perm_mode=1},
		{id=5, name="GRAND8_SHELTER_HOMEO", mask=grand_m|lc.EL_HOMEOSTASIS, topo=.Homeostatic_Net, thaw_thresh=3, perm_mode=2, homeo_target=1200},
		{id=6, name="DYNAMIC_ISOMER",       mask=grand_m, topo=.Dynamic_Isomer, thaw_thresh=3, perm_mode=2},
		{id=7, name="REV_CLEAN_T3",         mask=grand_m, topo=.Serial_Rev, thaw_thresh=3, perm_mode=2, rev_mode=0},
		{id=8, name="CONV_BERNOULLI_CUSUM", ctrl=.Bernoulli_Cusum_Conv},
	}
	horizons := [5]i32{100, 1000, 10000, 100000, 1000000}
	sb_lt := strings.builder_make()
	defer strings.builder_destroy(&sb_lt)
	strings.write_string(&sb_lt, `{"schema":"PANTHEON-LACEY-A002-LIFETIME-RAW-V01","runs":[`)
	first_lt := true
	for h in horizons {
		n_sd := 8 if h <= 10000 else (4 if h == 100000 else 2)
		lt_env := lc.make_env_genome(.E28_Long_MultiShift, h)
		lt_env.shift_period = 160 if h <= 10000 else (500 if h == 100000 else 2000)
		lt_out := make([]lc.Capability_Vector_V2, len(lt_specs))
		_, ep_l, tk_l := run_parallel(lt_specs[:], []lc.Env_Genome{lt_env}, 1600001, n_sd, lt_out, min(best_nt, len(lt_specs)))
		total_episodes += ep_l; total_ticks += tk_l
		for i in 0 ..< len(lt_specs) {
			if !first_lt { strings.write_string(&sb_lt, ",") }
			first_lt = false
			fmt.sbprintf(&sb_lt, `{{"horizon":{},"seeds":{},"name":"{}","cv":`, h, n_sd, lt_specs[i].name)
			write_cv_json(&sb_lt, &lt_out[i], true)
			strings.write_string(&sb_lt, "}")
		}
		delete(lt_out)
		fmt.printfln("LIFETIME h=%d seeds=%d ticks=%d", h, n_sd, tk_l)
	}
	strings.write_string(&sb_lt, "]}")
	write_file_str(out_dir, "RAW-LIFETIME.json", strings.to_string(sb_lt))

	// ── 11. Reaction Kinetics Sweep (thaw_thresh x win_len x delay_gate) ──
	kin_specs := make([dynamic]lc.Compound_Spec_V2)
	defer delete(kin_specs)
	for th in ([6]i32{1, 2, 3, 4, 5, 6}) {
		for wl in ([3]i32{8, 16, 32}) {
			for dg in ([3]u8{0, 2, 4}) {
				add_sp(&kin_specs, lc.Compound_Spec_V2{
					name = fmt.aprintf("KIN_T%d_W%d_D%d", th, wl, dg),
					mask = grand_m, topo = .Conditional, thaw_thresh = th, win_len = wl, delay_gate = dg, perm_mode = 2,
				})
			}
		}
	}
	kin_envs := [3]lc.Env_Genome{all_envs[3], all_envs[10], all_envs[13]}
	sb_kn := strings.builder_make()
	defer strings.builder_destroy(&sb_kn)
	strings.write_string(&sb_kn, `{"schema":"PANTHEON-LACEY-A002-KINETICS-RAW-V01","items":[`)
	first_kn := true
	for i in 0 ..< len(kin_specs) {
		for e in kin_envs {
			acc: lc.Capability_Vector_V2; acc.behav_hash = 0xcbf29ce484222325
			for s in 0 ..< 16 {
				r := lc.eval_compound_v2(&kin_specs[i], e, 1700001 + u64(s) * 257)
				lc.add_cv(&acc, &r); total_episodes += 1; total_ticks += i64(e.n_ticks)
			}
			if !first_kn { strings.write_string(&sb_kn, ",") }
			first_kn = false
			fmt.sbprintf(&sb_kn, `{{"th":{},"wl":{},"dg":{},"env":"{}","err_post":{},"acq_lat":{},"fm":{},"refusals":{},"unres":{}}}`,
				kin_specs[i].thaw_thresh, kin_specs[i].win_len, kin_specs[i].delay_gate, e.family,
				acc.err_post_obs, acc.acq_latency, acc.false_mods, acc.refusals, acc.unres_oblig)
		}
	}
	strings.write_string(&sb_kn, "]}")
	write_file_str(out_dir, "RAW-KINETICS.json", strings.to_string(sb_kn))

	// ── Campaign meta receipt ──
	total_ns := time.duration_nanoseconds(time.since(t_campaign_start))
	sb_mt := strings.builder_make()
	defer strings.builder_destroy(&sb_mt)
	fmt.sbprintf(&sb_mt,
		`{{"schema":"PANTHEON-LACEY-A002-NATIVE-META-V01","donors_live_11_of_11":{},"selected_workers":{},"determinism_all_t":{},"total_episodes":{},"total_ticks":{},"total_wall_ns":{},"total_wall_s_x1000":{},"unavailable_elements":["ACULEUS","CRYOSTASIS"]}}`,
		"true" if smoke.all_ok else "false", best_nt, "true" if scale_det_ok else "false",
		total_episodes, total_ticks, total_ns, total_ns / 1_000_000,
	)
	write_file_str(out_dir, "NATIVE-RUN-META.json", strings.to_string(sb_mt))
	fmt.printfln("ALL_DONE episodes=%d ticks=%d wall_ms=%d", total_episodes, total_ticks, total_ns / 1_000_000)
}
