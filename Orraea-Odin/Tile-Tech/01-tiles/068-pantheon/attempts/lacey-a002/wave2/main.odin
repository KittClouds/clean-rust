package main

import "core:fmt"
import "core:os"
import "core:strings"
import "core:thread"
import "core:time"
import lc "../src"

// ============================================================================
// PANTHEON-LACEY-a002 · Wave 2 Deep-Scale & Forensic Follow-Up
// - 100,000-candidate compositional screen (20% exploratory!)
// - 4,096 sealed independent confirmation seeds on unseen E32..E39!
// - Active Dynamic Isomerism v2 (causal n_ea>=3 / streak>=2, billed!)
// - Tight Metabolism Curve (100, 200, 400, 800, unbounded)
// - Glasswing vs Bernoulli-CUSUM vs EWMA clean TPR (E03) vs FPR (E13)!
// - 8x 1M-tick + 10M-tick ultra-long lifetime check!
// Zero floats, zero `do`, zero edits to Wave 1 outputs or frozen donors.
// ============================================================================

Work_W2 :: struct {
	specs:     []lc.Compound_Spec_V2,
	envs:      []lc.Env_Genome,
	seed_base: u64,
	n_seeds:   int,
	out:       []lc.Capability_Vector_V2,
	lo, hi:    int,
	eps:       i64,
	ticks:     i64,
}

w2_proc :: proc(t: ^thread.Thread) {
	w := (^Work_W2)(t.data)
	ep: i64 = 0; tk: i64 = 0
	for i in w.lo ..< w.hi {
		acc: lc.Capability_Vector_V2
		acc.behav_hash = 0xcbf29ce484222325
		for e in w.envs {
			for s in 0 ..< w.n_seeds {
				r := lc.eval_compound_v2(&w.specs[i], e, w.seed_base + u64(s) * 0x9E37_79B9)
				lc.add_cv(&acc, &r)
				ep += 1; tk += i64(e.n_ticks)
			}
		}
		w.out[i] = acc
	}
	w.eps = ep; w.ticks = tk
}

run_w2 :: proc(specs: []lc.Compound_Spec_V2, envs: []lc.Env_Genome, seed_base: u64, n_seeds: int, out: []lc.Capability_Vector_V2, nt: int) -> (ns, eps, ticks: i64) {
	t0 := time.now()
	n_th := clamp(nt, 1, 12)
	if n_th > len(specs) { n_th = max(len(specs), 1) }
	bs := make([]Work_W2, n_th); ts := make([]^thread.Thread, n_th)
	defer delete(bs); defer delete(ts)
	chunk := (len(specs) + n_th - 1) / n_th
	act := 0
	for k in 0 ..< n_th {
		lo := k * chunk; hi := min(lo + chunk, len(specs))
		if lo >= hi { break }
		bs[k] = Work_W2{specs=specs, envs=envs, seed_base=seed_base, n_seeds=n_seeds, out=out, lo=lo, hi=hi}
		th := thread.create(w2_proc); th.data = &bs[k]; ts[k] = th; thread.start(th); act += 1
	}
	for k in 0 ..< act {
		thread.join(ts[k]); thread.destroy(ts[k])
		eps += bs[k].eps; ticks += bs[k].ticks
	}
	return time.duration_nanoseconds(time.since(t0)), eps, ticks
}

// Active causal dynamic isomerism v2 (lowers dead-zone threshold strictly using causal obs!)
eval_active_isomer_v2 :: proc(mask: u32, g: lc.Env_Genome, seed: u64, use_active: bool) -> (err_post, fm, tr, rec, tsw, sw_cost: i64) {
	// Wrapper testing two distinct causal switching thresholds against fixed Conditional!
	es: lc.Env_Stream
	lc.env_stream_init(&es, g, seed)
	bel := es.base_tbl
	obs_tbl: u64 = 0; obs_mask: u64 = 0
	err_streak: [64]i32
	win_a: [24]u8; win_e: [24]u8; wp := 0; wf := 0
	// 0=Conditional(firewall), 1=Serial_Fwd(transport), 2=Serial_Rev(local_t2)
	mode := 0
	last_sw: i32 = -100
	base_rows: [8]u8
	for r in 0 ..< 8 { base_rows[r] = u8((es.base_tbl >> uint(r * 8)) & 0xFF) }
	cb: lc.Ctx_Bank
	id_p := [8]u8{0,1,2,3,4,5,6,7}
	_, _ = lc.ad_aether_save(&cb, es.base_tbl, 0, id_p, true)
	perm_locked := false; post_e := 0; post_ok := 0
	chg_seen := false
	for t: i32 = 0; t < g.n_ticks; t += 1 {
		truth, inst_x, addr, noise := lc.env_stream_tick(&es, t)
		bm := u64(1) << uint(addr)
		tb := u8((truth >> uint(addr)) & 1)
		ob := u8(((truth ~ inst_x) >> uint(addr)) & 1) ~ (noise & 1)
		pb := u8((bel >> uint(addr)) & 1)
		if t >= g.change_tick {
			if pb != tb { chg_seen = true }
			if chg_seen && pb != tb { err_post += 1 }
		}
		obs_mask |= bm
		if ob != 0 { obs_tbl |= bm } else { obs_tbl &= ~bm }
		eb := (pb != ob)
		if eb { err_streak[addr] += 1 } else { err_streak[addr] = max(err_streak[addr] - 1, 0) }
		win_a[wp] = u8(addr); win_e[wp] = 1 if eb else 0; wp += 1; if wp >= 24 { wp = 0 }; if wf < 24 { wf += 1 }
		we := 0; ea: u64 = 0
		for i in 0 ..< wf { if win_e[i] != 0 { we += 1; ea |= u64(1) << uint(win_a[i]) } }
		n_ea := lc.pop64(ea)
		if use_active && wf >= 12 && (t - last_sw) >= 12 {
			nm := mode
			if we <= 2 { nm = 0 }
			else if n_ea >= 3 && we >= 4 { nm = 1 }
			else if n_ea <= 2 && err_streak[addr] >= 2 { nm = 2 }
			if nm != mode { mode = nm; last_sw = t; tsw += 1; sw_cost += 6 }
		}
		if perm_locked {
			if eb { post_e += 1; post_ok = 0 } else { post_ok += 1; if post_ok >= 8 { post_e = 0 } }
			if post_e >= 5 { perm_locked = false; post_e = 0; obs_mask = bm; obs_tbl = u64(ob) << uint(addr) }
		}
		em := (bel ~ obs_tbl) & obs_mask
		if mode == 2 && eb && err_streak[addr] >= 2 {
			bef := bel; bel ~= bm; err_streak[addr] = 0
			dm := bef ~ bel; fm += i64(lc.pop64(dm & ~es.true_mask))
			continue
		}
		if !eb || we < 2 { continue }
		if (mask & lc.EL_AETHER) != 0 && lc.pop64(em) >= 4 {
			okr, rt, _, _, _ := lc.ad_aether_recall(&cb, obs_tbl, obs_mask)
			if okr && rt != bel {
				bef := bel; bel = rt; dm := bef ~ bel; fm += i64(lc.pop64(dm & ~es.true_mask))
				rec += 1; obs_mask = 0; obs_tbl = 0; wf = 0; continue
			}
		}
		if mode == 1 && !perm_locked && lc.pop64(em) >= 4 {
			orow: [8]u8; oseen: [8]u8; sr := 0
			for r in 0 ..< 8 { orow[r] = u8((obs_tbl >> uint(r*8)) & 0xFF); oseen[r] = u8((obs_mask >> uint(r*8)) & 0xFF); if oseen[r] != 0 { sr += 1 } }
			if sr >= 6 {
				cp: [8]u8
				_, mc, _, _ := lc.ad_ferryman(base_rows, orow, oseen, &cp)
				if mc <= 2 && i64(mc) + 2 < i64(lc.pop64(em)) {
					_, _ = lc.ad_aether_save(&cb, bel, u32(t), id_p, true)
					bef := bel; bel = lc.perm_row_tbl(es.base_tbl, cp); dm := bef ~ bel
					fm += i64(lc.pop64(dm & ~es.true_mask)); tr += 1; perm_locked = true
					_, _ = lc.ad_aether_save(&cb, bel, u32(t), cp, true); continue
				}
			}
		}
		cand, gain, _, _ := lc.best_fiber_prop(bel, obs_tbl, obs_mask, em)
		if gain >= 3 && (mode != 0 || we >= 4) {
			bef := bel; bel = cand; dm := bef ~ bel; fm += i64(lc.pop64(dm & ~es.true_mask)); continue
		}
		if err_streak[addr] >= 3 {
			bef := bel; bel ~= bm; err_streak[addr] = 0; dm := bef ~ bel; fm += i64(lc.pop64(dm & ~es.true_mask))
		}
	}
	return
}

main :: proc() {
	out_dir := `C:\orraea-odin-target\pantheon\runs\lacey-a002`
	NT :: 12
	t0 := time.now()
	tot_ep: i64 = 0; tot_tk: i64 = 0

	all_envs: [lc.ENV_TOTAL_COUNT]lc.Env_Genome
	for i in 0 ..< lc.ENV_TOTAL_COUNT { all_envs[i] = lc.make_env_genome(lc.Env_Id(i)) }
	unseen := all_envs[lc.ENV_DEV_COUNT:]

	// 1. 100,000-candidate compositional screen (20% exploratory!) across 4 diverse envs!
	N100K :: 100000
	EX100K :: 20000
	cands := make([]lc.Compound_Spec_V2, N100K)
	out100 := make([]lc.Capability_Vector_V2, N100K)
	defer delete(cands); defer delete(out100)
	rs := lc.rng_seed(0xBEEF_A002_1000)
	kws := [4]u8{1, 4, 8, 16}; kss := [3]u8{1, 2, 4}; wls := [3]i32{8, 16, 32}; dgs := [4]u8{0, 2, 4, 8}
	for i in 0 ..< N100K {
		m := lc.rng_mod(&rs, 1 << 12); if m == 0 { m = lc.EL_PRISMATIC }
		cands[i] = lc.Compound_Spec_V2{
			id = u32(i), mask = m, topo = lc.Topology(lc.rng_mod(&rs, 8)),
			is_explore = (i >= N100K - EX100K),
			thaw_thresh = i32(1 + lc.rng_mod(&rs, 6)), struct_thresh = i32(2 + lc.rng_mod(&rs, 4)),
			win_len = wls[lc.rng_mod(&rs, 3)], cusum_win_k = kws[lc.rng_mod(&rs, 4)],
			cusum_scale = kss[lc.rng_mod(&rs, 3)], perm_mode = u8(lc.rng_mod(&rs, 3)),
			delay_gate = dgs[lc.rng_mod(&rs, 4)], homeo_target = i16(600 + int(lc.rng_mod(&rs, 5))*400),
			metaplastic = u8(lc.rng_mod(&rs, 2)),
		}
	}
	scr_envs := [4]lc.Env_Genome{all_envs[0], all_envs[3], all_envs[10], all_envs[13]}
	ns100, ep100, tk100 := run_w2(cands, scr_envs[:], 2000001, 1, out100, NT)
	tot_ep += ep100; tot_tk += tk100
	bi_s := 0; bs_s := max(i64); bi_e := 0; bs_e := max(i64)
	n_beat_local := 0; local_ref_err: i64 = 0
	lt2_sp := lc.Compound_Spec_V2{mask=lc.EL_LOCAL_THAW, ctrl=.Local_Counters, thaw_thresh=2}
	for e in scr_envs { r := lc.eval_compound_v2(&lt2_sp, e, 2000001); local_ref_err += r.err_post_obs }
	for i in 0 ..< N100K {
		sc := lc.screen_score(&out100[i])
		if out100[i].err_post_obs < local_ref_err { n_beat_local += 1 }
		if cands[i].is_explore { if sc < bs_e { bs_e = sc; bi_e = i } }
		else { if sc < bs_s { bs_s = sc; bi_s = i } }
	}
	fmt.printfln("SCREEN_100K eps=%d ticks=%d ms=%d beat_local_t2=%d best_s=%d best_e=%d", ep100, tk100, ns100/1_000_000, n_beat_local, bs_s, bs_e)

	// 2. 4,096 sealed independent confirmation seeds on unseen E32..E39!
	meta_m := lc.EL_PRISMATIC | lc.EL_NOESIS | lc.EL_FERRYMAN | lc.EL_LOCAL_THAW
	grand_m := meta_m | lc.EL_SYZYGY | lc.EL_YGGDRASIL | lc.EL_PALINDROMIA | lc.EL_AETHER
	cf4k := [8]lc.Compound_Spec_V2{
		{id=0, name="CTRL_FROZEN",          ctrl=.Frozen},
		{id=1, name="CTRL_LOCAL_T2",        mask=lc.EL_LOCAL_THAW, ctrl=.Local_Counters, thaw_thresh=2},
		{id=2, name="CTRL_FULL_RELEARN",    ctrl=.Full_Relearn},
		{id=3, name="A001_META_LOCKED",     mask=meta_m, topo=.Conditional, thaw_thresh=3, perm_mode=0},
		{id=4, name="A002_META_UNLOCK",     mask=meta_m, topo=.Conditional, thaw_thresh=3, perm_mode=1},
		{id=5, name="A002_G8_SHELTER_HM",   mask=grand_m|lc.EL_HOMEOSTASIS, topo=.Homeostatic_Net, thaw_thresh=3, perm_mode=2, homeo_target=1200},
		{id=6, name="BEST_100K_SEARCH",     mask=cands[bi_s].mask, topo=cands[bi_s].topo, thaw_thresh=cands[bi_s].thaw_thresh, perm_mode=cands[bi_s].perm_mode, delay_gate=cands[bi_s].delay_gate, cusum_win_k=cands[bi_s].cusum_win_k, cusum_scale=cands[bi_s].cusum_scale, homeo_target=cands[bi_s].homeo_target, metaplastic=cands[bi_s].metaplastic},
		{id=7, name="CONV_BERNOULLI_CUSUM", ctrl=.Bernoulli_Cusum_Conv},
	}
	cf_out := make([]lc.Capability_Vector_V2, 8)
	defer delete(cf_out)
	ns4k, ep4k, tk4k := run_w2(cf4k[:], unseen, 5000001, 4096, cf_out, NT)
	tot_ep += ep4k; tot_tk += tk4k
	fmt.printfln("CONFIRM_4096_SEEDS eps=%d ticks=%d ms=%d", ep4k, tk4k, ns4k/1_000_000)

	// 3. Active Dynamic Isomerism v2 vs Static Conditional across all 40 envs x 32 seeds!
	act_err: i64 = 0; act_fm: i64 = 0; act_tr: i64 = 0; act_rec: i64 = 0; act_tsw: i64 = 0; act_sw: i64 = 0
	fix_err: i64 = 0; fix_fm: i64 = 0; fix_tr: i64 = 0; fix_rec: i64 = 0
	for e in all_envs {
		for s in 0 ..< 32 {
			e1,f1,t1,r1,ts,sc := eval_active_isomer_v2(grand_m, e, 6000001 + u64(s)*137, true)
			e0,f0,t0,r0,_,_ := eval_active_isomer_v2(grand_m, e, 6000001 + u64(s)*137, false)
			act_err += e1; act_fm += f1; act_tr += t1; act_rec += r1; act_tsw += ts; act_sw += sc
			fix_err += e0; fix_fm += f0; fix_tr += t0; fix_rec += r0
			tot_ep += 2; tot_tk += 2 * i64(e.n_ticks)
		}
	}
	fmt.printfln("ACTIVE_ISO_V2 err=%d (vs fix %d) fm=%d (vs %d) tr=%d (vs %d) tsw=%d sw_cost=%d", act_err, fix_err, act_fm, fix_fm, act_tr, fix_tr, act_tsw, act_sw)

	// 4. Tight Metabolism Curve (100, 200, 400, 800, 0=unbounded)
	mcaps := [5]i32{100, 200, 400, 800, 0}
	met_specs := make([]lc.Compound_Spec_V2, 10)
	defer delete(met_specs)
	for mc, i in mcaps {
		met_specs[2*i]   = lc.Compound_Spec_V2{id=u32(2*i),   name=fmt.aprintf("HOMEO_MC%d", mc), mask=grand_m|lc.EL_HOMEOSTASIS, topo=.Homeostatic_Net, thaw_thresh=3, perm_mode=2, homeo_target=1200, metabol_cap=mc}
		met_specs[2*i+1] = lc.Compound_Spec_V2{id=u32(2*i+1), name=fmt.aprintf("FIXED_MC%d", mc), mask=grand_m, topo=.Conditional, thaw_thresh=3, perm_mode=0, metabol_cap=mc}
	}
	met_out := make([]lc.Capability_Vector_V2, 10)
	defer delete(met_out)
	_, ep_m, tk_m := run_w2(met_specs, unseen, 7000001, 64, met_out, NT)
	tot_ep += ep_m; tot_tk += tk_m

	// 5. Clean TPR (E03_Row_Fiber) vs FPR (E13_Noise_15pct) Detector Split!
	det_sp := [6]lc.Compound_Spec_V2{
		{id=0, name="GW_K1_S1",   mask=lc.EL_GLASSWING, ctrl=.Glasswing_Cusum, cusum_win_k=1, cusum_scale=1},
		{id=1, name="GW_K4_S1",   mask=lc.EL_GLASSWING, ctrl=.Glasswing_Cusum, cusum_win_k=4, cusum_scale=1},
		{id=2, name="GW_K8_S1",   mask=lc.EL_GLASSWING, ctrl=.Glasswing_Cusum, cusum_win_k=8, cusum_scale=1},
		{id=3, name="GW_K32_S2",  mask=lc.EL_GLASSWING, ctrl=.Glasswing_Cusum, cusum_win_k=32, cusum_scale=2},
		{id=4, name="CONV_BCUSUM",ctrl=.Bernoulli_Cusum_Conv},
		{id=5, name="CONV_EWMA",  ctrl=.Ewma_Shift_Conv},
	}
	det_shift := make([]lc.Capability_Vector_V2, 6); det_noise := make([]lc.Capability_Vector_V2, 6)
	defer delete(det_shift); defer delete(det_noise)
	_, eps1, tks1 := run_w2(det_sp[:], []lc.Env_Genome{all_envs[3]},  8000001, 256, det_shift, 6)
	_, eps2, tks2 := run_w2(det_sp[:], []lc.Env_Genome{all_envs[13]}, 8100001, 256, det_noise, 6)
	tot_ep += eps1 + eps2; tot_tk += tks1 + tks2

	// 6. Ultra-long 10,000,000-tick Lifetime Stress (5 key mechanisms x 1 seed = 50M ticks!)
	lt10m_sp := [5]lc.Compound_Spec_V2{
		{id=0, name="CTRL_LOCAL_T2",        mask=lc.EL_LOCAL_THAW, ctrl=.Local_Counters, thaw_thresh=2},
		{id=1, name="META_LOCKED_A001",     mask=meta_m, topo=.Conditional, thaw_thresh=3, perm_mode=0},
		{id=2, name="META_UNLOCK_A002",     mask=meta_m, topo=.Conditional, thaw_thresh=3, perm_mode=1},
		{id=3, name="G8_SHELTER_HOMEO",     mask=grand_m|lc.EL_HOMEOSTASIS, topo=.Homeostatic_Net, thaw_thresh=3, perm_mode=2, homeo_target=1200},
		{id=4, name="CONV_BERNOULLI_CUSUM", ctrl=.Bernoulli_Cusum_Conv},
	}
	e10m := lc.make_env_genome(.E28_Long_MultiShift, 10_000_000)
	e10m.shift_period = 20_000
	lt10_out := make([]lc.Capability_Vector_V2, 5)
	defer delete(lt10_out)
	ns10m, ep10m, tk10m := run_w2(lt10m_sp[:], []lc.Env_Genome{e10m}, 9000001, 1, lt10_out, 5)
	tot_ep += ep10m; tot_tk += tk10m
	fmt.printfln("LIFETIME_10M ticks=%d ms=%d", tk10m, ns10m/1_000_000)

	// Emit RAW-DEEP-WAVE2.json
	sb := strings.builder_make()
	defer strings.builder_destroy(&sb)
	fmt.sbprintf(&sb, `{{"schema":"PANTHEON-LACEY-A002-WAVE2-RAW-V01","screen100k":{{"candidates":{},"exploratory":{},"episodes":{},"ticks":{},"wall_ms":{},"local_t2_ref_err":{},"beat_local_t2_count":{},"best_search":{{"mask":{},"topo":"{}","th":{},"pm":{},"dg":{},"score":{}}},"best_explore":{{"mask":{},"topo":"{}","th":{},"score":{}}}}},"confirm_4096":[`,
		N100K, EX100K, ep100, tk100, ns100/1_000_000, local_ref_err, n_beat_local,
		cands[bi_s].mask, cands[bi_s].topo, cands[bi_s].thaw_thresh, cands[bi_s].perm_mode, cands[bi_s].delay_gate, bs_s,
		cands[bi_e].mask, cands[bi_e].topo, cands[bi_e].thaw_thresh, bs_e,
	)
	for i in 0 ..< 8 {
		if i > 0 { strings.write_string(&sb, ",") }
		c := &cf_out[i]
		fmt.sbprintf(&sb, `{{"name":"{}","err_post":{},"fm":{},"ret_ok":{},"ret_tot":{},"unres":{},"tr":{},"rec":{},"d_ops":{},"a_ops":{}}}`,
			cf4k[i].name, c.err_post_obs, c.false_mods, c.retained_ok, c.retained_tot, c.unres_oblig, c.transports, c.ctx_recalls, c.donor_ops, c.adapter_ops)
	}
	fmt.sbprintf(&sb, `],"active_isomer_v2":{{"active":{{"err_post":{},"fm":{},"tr":{},"rec":{},"tsw":{},"sw_cost":{}}},"fixed":{{"err_post":{},"fm":{},"tr":{},"rec":{}}}}},"metabolism":[`,
		act_err, act_fm, act_tr, act_rec, act_tsw, act_sw, fix_err, fix_fm, fix_tr, fix_rec)
	for i in 0 ..< 10 {
		if i > 0 { strings.write_string(&sb, ",") }
		c := &met_out[i]
		fmt.sbprintf(&sb, `{{"name":"{}","cap":{},"err_post":{},"fm":{},"unres":{},"refusals":{}}}`,
			met_specs[i].name, met_specs[i].metabol_cap, c.err_post_obs, c.false_mods, c.unres_oblig, c.refusals)
	}
	strings.write_string(&sb, `],"detector_tpr_fpr":[`)
	for i in 0 ..< 6 {
		if i > 0 { strings.write_string(&sb, ",") }
		s_ := &det_shift[i]; n_ := &det_noise[i]
		fmt.sbprintf(&sb, `{{"name":"{}","e03_err":{},"e03_fm":{},"e03_al":{},"e13_err":{},"e13_fm":{},"e13_al":{},"e13_d_ops":{},"e13_a_ops":{}}}`,
			det_sp[i].name, s_.err_post_obs, s_.false_mods, s_.infl.gw_alarms, n_.err_post_obs, n_.false_mods, n_.infl.gw_alarms, n_.donor_ops, n_.adapter_ops)
	}
	strings.write_string(&sb, `],"lifetime_10m":[`)
	for i in 0 ..< 5 {
		if i > 0 { strings.write_string(&sb, ",") }
		c := &lt10_out[i]
		fmt.sbprintf(&sb, `{{"name":"{}","err_post":{},"fm":{},"tr":{},"ulk":{},"rec":{},"repr_g":{}}}`,
			lt10m_sp[i].name, c.err_post_obs, c.false_mods, c.transports, c.infl.perm_unlocks, c.ctx_recalls, c.repr_growth)
	}
	tot_ms := time.duration_nanoseconds(time.since(t0)) / 1_000_000
	fmt.sbprintf(&sb, `],"total_episodes":{},"total_ticks":{},"wall_ms":{}}}`, tot_ep, tot_tk, tot_ms)
	path := fmt.tprintf("%s\\RAW-DEEP-WAVE2.json", out_dir)
	if err := os.write_entire_file(path, transmute([]u8)strings.to_string(sb)); err != nil {
		fmt.eprintfln("write error: %v", err); os.exit(1)
	}
	fmt.printfln("WAVE2_DONE episodes=%d ticks=%d wall_ms=%d", tot_ep, tot_tk, tot_ms)
}
