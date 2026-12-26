package main

import "core:fmt"
import "core:os"
import "core:strings"
import "core:thread"
import "core:time"
import lc "../src"

// ============================================================================
// PANTHEON-LACEY-a004 · Wave 1 Runner
// - Host scaling 1..12T + exact determinism
// - 2,097,152-eval search (524,288 cands, 25% exploratory = 131,072!)
// - E47 CHRONOS (paired matched histories across 384..262,144 ticks!)
// - E48 ONTOGENESIS & E49 NEOTENY
// - E50 CHIRALITY: ALL 40,320 = 8! EXHAUSTIVE ORDERINGS!!
// - E51 VALENCE: 256 subsets x 6 environmental contexts
// - E52 IMMUNIS (targeting >=50% fm cut vs Shelter)
// - E53 ALLOSTASIS (dense caps incl. MC100 repair audit!)
// - Nested DEV (4,096) / CONF (16,384) / TERM (32,768) seed populations!
// ============================================================================

WB :: struct {
	specs: []lc.Spec_V4, envs: []lc.Env_Genome, seed_base: u64, n_seeds: int,
	out: []lc.Metrics_V4, lo, hi: int, eps, ticks: i64,
}

wb_proc :: proc(t: ^thread.Thread) {
	w := (^WB)(t.data); ep: i64 = 0; tk: i64 = 0
	for i in w.lo ..< w.hi {
		acc: lc.Metrics_V4; acc.behav_hash = 0xcbf29ce484222325
		for e in w.envs {
			for s in 0 ..< w.n_seeds {
				r := lc.eval_v4(&w.specs[i], e, w.seed_base + u64(s) * 0x9E37_79B9)
				lc.add_m4(&acc, &r); ep += 1; tk += e.n_ticks
			}
		}
		w.out[i] = acc
	}
	w.eps = ep; w.ticks = tk
}

run_par :: proc(specs: []lc.Spec_V4, envs: []lc.Env_Genome, sb: u64, ns_cnt: int, out: []lc.Metrics_V4, nt: int) -> (ns, eps, ticks: i64) {
	t0 := time.now()
	n_th := clamp(nt, 1, 12); if n_th > len(specs) { n_th = max(len(specs), 1) }
	if n_th == 1 {
		b := WB{specs=specs, envs=envs, seed_base=sb, n_seeds=ns_cnt, out=out, lo=0, hi=len(specs)}
		tt: thread.Thread; tt.data = &b; wb_proc(&tt); return time.duration_nanoseconds(time.since(t0)), b.eps, b.ticks
	}
	bs := make([]WB, n_th); ts := make([]^thread.Thread, n_th); defer delete(bs); defer delete(ts)
	chunk := (len(specs) + n_th - 1) / n_th; act := 0
	for k in 0 ..< n_th {
		lo := k * chunk; hi := min(lo + chunk, len(specs)); if lo >= hi { break }
		bs[k] = WB{specs=specs, envs=envs, seed_base=sb, n_seeds=ns_cnt, out=out, lo=lo, hi=hi}
		th := thread.create(wb_proc); th.data = &bs[k]; ts[k] = th; thread.start(th); act += 1
	}
	for k in 0 ..< act { thread.join(ts[k]); thread.destroy(ts[k]); eps += bs[k].eps; ticks += bs[k].ticks }
	return time.duration_nanoseconds(time.since(t0)), eps, ticks
}

// Parallel wrapper over SEEDS (for high-seed CONF 16K & TERM 32K across few mechanisms!)
WS :: struct {
	sp: ^lc.Spec_V4, envs: []lc.Env_Genome, sb: u64, s_lo, s_hi: int, out: lc.Metrics_V4, eps, ticks: i64,
}
ws_proc :: proc(t: ^thread.Thread) {
	w := (^WS)(t.data); acc: lc.Metrics_V4; acc.behav_hash = 0xcbf29ce484222325
	ep: i64 = 0; tk: i64 = 0
	for e in w.envs {
		for s in w.s_lo ..< w.s_hi {
			r := lc.eval_v4(w.sp, e, w.sb + u64(s) * 0x9E37_79B9)
			lc.add_m4(&acc, &r); ep += 1; tk += e.n_ticks
		}
	}
	w.out = acc; w.eps = ep; w.ticks = tk
}
run_par_seeds :: proc(sp: ^lc.Spec_V4, envs: []lc.Env_Genome, sb: u64, n_seeds: int, nt: int) -> (res: lc.Metrics_V4, eps, ticks: i64) {
	n_th := clamp(nt, 1, 12)
	bs := make([]WS, n_th); ts := make([]^thread.Thread, n_th); defer delete(bs); defer delete(ts)
	chunk := (n_seeds + n_th - 1) / n_th; act := 0
	for k in 0 ..< n_th {
		lo := k * chunk; hi := min(lo + chunk, n_seeds); if lo >= hi { break }
		bs[k] = WS{sp=sp, envs=envs, sb=sb, s_lo=lo, s_hi=hi}
		th := thread.create(ws_proc); th.data = &bs[k]; ts[k] = th; thread.start(th); act += 1
	}
	res.behav_hash = 0xcbf29ce484222325
	for k in 0 ..< act { thread.join(ts[k]); thread.destroy(ts[k]); lc.add_m4(&res, &bs[k].out); eps += bs[k].eps; ticks += bs[k].ticks }
	return
}

// E50 CHIRALITY: exhaustive 8! = 40,320 permutations via Heap/factoradic generation!
factoradic_perm8 :: proc "contextless" (idx: int) -> [8]u8 {
	items := [8]u8{0,1,2,3,4,5,6,7}
	facts := [8]int{5040, 720, 120, 24, 6, 2, 1, 1}
	rem := idx
	out: [8]u8
	for pos in 0 ..< 8 {
		q := rem / facts[pos]
		rem = rem % facts[pos]
		out[pos] = items[q]
		for j := q; j < 7 - pos; j += 1 { items[j] = items[j+1] }
	}
	return out
}

WC :: struct {
	envs: []lc.Env_Genome, lo, hi: int,
	err_sum, fm_sum, tr_sum, rec_sum: []i64,
	e30_err, e30_tr: []i64,
	eps, ticks: i64,
}
wc_proc :: proc(t: ^thread.Thread) {
	w := (^WC)(t.data); ep: i64 = 0; tk: i64 = 0
	for idx in w.lo ..< w.hi {
		p := factoradic_perm8(idx)
		te: i64 = 0; tf: i64 = 0; tt: i64 = 0; trc: i64 = 0
		ee: i64 = 0; et: i64 = 0
		for e, ei in w.envs {
			r := lc.eval_order_8(p, e, 400_000_001)
			te += r.err_post; tf += r.fm; tt += r.tr; trc += r.rec
			if ei == 0 { ee = r.err_post; et = r.tr } // env 0 is E30_Simult_Gauge_Op!
			ep += 1; tk += e.n_ticks
		}
		w.err_sum[idx] = te; w.fm_sum[idx] = tf; w.tr_sum[idx] = tt; w.rec_sum[idx] = trc
		w.e30_err[idx] = ee; w.e30_tr[idx] = et
	}
	w.eps = ep; w.ticks = tk
}

w_m4 :: proc(sb: ^strings.Builder, m: ^lc.Metrics_V4) {
	fmt.sbprintf(sb,
		`{{"err_post":{},"err_early":{},"err_late":{},"err_start":{},"err_steady":{},"ret_ok":{},"ret_tot":{},"acq_lat":{},"acq_cens":{},"fm":{},"tm":{},"unres":{},"cf":{},"reop":{},"rep":{},"tr":{},"ulk":{},"rec":{},"prev":{},"veto":{},"rblk":{},"doh":{},"doa":{},"sblk":{},"espt":{},"ahld":{},"d_ops":{},"a_ops":{},"r_ops":{},"mut_b":{},"tmp_b":{},"repr_g":{},"pv":{},"bhash":"{:016x}"}}`,
		m.err_post, m.err_early, m.err_late, m.err_startup, m.err_steady, m.ret_ok, m.ret_tot,
		m.acq_lat, m.acq_censored, m.fm, m.tm, m.unres, m.collat_forget, m.reopens,
		m.repairs, m.transports, m.perm_unlocks, m.recalls, m.prob_reverts, m.imm_vetoes,
		m.refract_blk, m.dual_op_hits, m.dual_op_ambig, m.starve_blk, m.energy_spent,
		m.allo_holds, m.donor_ops, m.adapter_ops, m.reg_ops, m.mut_state_b, m.tmp_state_b,
		m.repr_growth_b, m.prot_viols, m.behav_hash,
	)
}

save_str :: proc(dir, name, content: string) {
	p := fmt.tprintf("%s\\%s", dir, name)
	if err := os.write_entire_file(p, transmute([]u8)content); err != nil { fmt.eprintfln("err %s: %v", p, err); os.exit(1) }
}

main :: proc() {
	out_dir := `C:\orraea-odin-target\pantheon\runs\lacey-a004`
	t0 := time.now(); tot_ep: i64 = 0; tot_tk: i64 = 0

	ok11 := lc.verify_all_11_donors()
	fmt.printfln("DONORS_LIVE_11_OF_11=%v", ok11)
	if !ok11 { os.exit(2) }

	all_envs: [lc.ENV_TOTAL_COUNT]lc.Env_Genome
	for i in 0 ..< lc.ENV_TOTAL_COUNT { all_envs[i] = lc.make_env(lc.Env_Id(i)) }
	dev_envs := all_envs[:lc.ENV_DEV_COUNT]
	unseen := all_envs[lc.ENV_DEV_COUNT:]

	meta_m  := lc.EL_PRISMATIC | lc.EL_NOESIS | lc.EL_FERRYMAN | lc.EL_LOCAL_THAW
	grand_m := meta_m | lc.EL_SYZYGY | lc.EL_YGGDRASIL | lc.EL_PALINDROMIA | lc.EL_AETHER
	hm_m    := grand_m | lc.EL_HOMEOSTASIS

	// ── 0. Scaling Sweep (1, 2, 4, 8, 12T) ──
	sc_sp := make([]lc.Spec_V4, 48); sc_out := make([]lc.Metrics_V4, 48); defer delete(sc_sp); defer delete(sc_out)
	for i in 0 ..< 48 {
		sc_sp[i] = lc.Spec_V4{id=u32(i), mask=hm_m, topo=lc.Topo_V4(i&7), thaw_thresh=3, perm_mode=2, mat_mode=lc.Mat_Mode(i%5), neo_mode=lc.Neo_Mode(i&3), imm_mode=lc.Imm_Mode(i%5)}
	}
	sb_sc := strings.builder_make(); defer strings.builder_destroy(&sb_sc)
	strings.write_string(&sb_sc, `{"schema":"PANTHEON-LACEY-A004-SCALING-RAW-V01","sweeps":[`)
	best_nt := 12; best_rate: i64 = 0; h0: u64 = 0; det_ok := true
	for nt, ti in ([5]int{1, 2, 4, 8, 12}) {
		ns, ep, tk := run_par(sc_sp, dev_envs[:16], 100_000_001, 2, sc_out, nt)
		tot_ep += ep; tot_tk += tk
		rate := (ep * 1_000_000_000) / max(ns, 1); trate := (tk * 1_000_000_000) / max(ns, 1)
		h := u64(0xcbf29ce484222325); for k in 0 ..< 48 { h = lc.fnv_mix(h, sc_out[k].behav_hash) }
		if ti == 0 { h0 = h } else if h != h0 { det_ok = false }
		if ti > 0 { strings.write_string(&sb_sc, ",") }
		fmt.sbprintf(&sb_sc, `{{"threads":{},"ns":{},"eps":{},"ticks":{},"eps_per_s":{},"ticks_per_s":{},"det":{}}}`, nt, ns, ep, tk, rate, trate, "true" if h==h0 else "false")
		fmt.printfln("SCALE T=%d eps/s=%d ticks/s=%d det=%v", nt, rate, trate, h==h0)
		if rate > best_rate { best_rate = rate; best_nt = nt }
	}
	fmt.sbprintf(&sb_sc, `],"selected_workers":{},"determinism_all_t":{}}}`, best_nt, "true" if det_ok else "false")
	save_str(out_dir, "RAW-SCALING.json", strings.to_string(sb_sc))

	// ── 1. 2.1M Real-Donor Candidate Search (524,288 cands, 25% exploratory = 131,072!) x 4 envs ──
	N_C :: 524288
	N_EX :: 131072
	cands := make([]lc.Spec_V4, N_C); c_out := make([]lc.Metrics_V4, N_C); defer delete(cands); defer delete(c_out)
	rs := lc.rng_seed(0xA400_2026_1223)
	for i in 0 ..< N_C {
		m := lc.rng_bound(&rs, 1 << 12); if m == 0 { m = lc.EL_PRISMATIC }
		cands[i] = lc.Spec_V4{
			id=u32(i), mask=m, topo=lc.Topo_V4(lc.rng_bound(&rs, 8)), is_explore=(i >= N_C - N_EX),
			thaw_thresh=i32(1 + lc.rng_bound(&rs, 6)), win_len=16 if (lc.rng_bound(&rs, 2)==0) else 32,
			perm_mode=u8(lc.rng_bound(&rs, 3)), mat_mode=lc.Mat_Mode(lc.rng_bound(&rs, 6)),
			neo_mode=lc.Neo_Mode(lc.rng_bound(&rs, 4)), imm_mode=lc.Imm_Mode(lc.rng_bound(&rs, 5)),
			use_enz_coop=(lc.rng_bound(&rs, 2)==1), prob_t=i32(4 << lc.rng_bound(&rs, 3)),
			refract_t=i32(2 << lc.rng_bound(&rs, 4)), homeo_target=i32(800 + lc.rng_bound(&rs, 4)*400),
		}
	}
	scr_envs := [4]lc.Env_Genome{all_envs[0], all_envs[3], all_envs[10], all_envs[13]}
	ns_s, ep_s, tk_s := run_par(cands, scr_envs[:], 101_000_001, 1, c_out, best_nt)
	tot_ep += ep_s; tot_tk += tk_s
	bs_s := max(i64); bi_s := 0; bs_e := max(i64); bi_e := 0
	for i in 0 ..< N_C {
		sc := c_out[i].err_post + 2 * c_out[i].fm
		if cands[i].is_explore { if sc < bs_e { bs_e = sc; bi_e = i } }
		else { if sc < bs_s { bs_s = sc; bi_s = i } }
	}
	fmt.printfln("SEARCH_2M cands=%d expl=%d eps=%d ticks=%d ms=%d best_s=%d best_e=%d", N_C, N_EX, ep_s, tk_s, ns_s/1_000_000, bs_s, bs_e)

	// ── 2. E47 CHRONOS (paired nested histories: 384, 1K, 4K, 16K, 64K, 256K on E32..E39 vs E28!) ──
	e47_sp := [6]lc.Spec_V4{
		{id=0, name="CTRL_LOCAL_T2",        mask=lc.EL_LOCAL_THAW, ctrl=.Local_T2},
		{id=1, name="A001_META_LOCKED",     mask=meta_m, topo=.Conditional, thaw_thresh=3, perm_mode=0},
		{id=2, name="A002_G8_SHELTER_HM",   mask=hm_m, topo=.Homeostatic_Net, thaw_thresh=3, perm_mode=2, homeo_target=1200},
		{id=3, name="A003_ENZYME_INH_RES",  mask=hm_m, topo=.Homeostatic_Net, thaw_thresh=3, perm_mode=2, imm_mode=.Combined_A003, use_enz_coop=true, prob_t=8, refract_t=8, homeo_target=1200},
		{id=4, name="A004_MORPHO_LOC_NEO",  mask=hm_m, topo=.Homeostatic_Net, thaw_thresh=3, perm_mode=2, mat_mode=.Localized_64, neo_mode=.Localized_Reopen, imm_mode=.Strict_Immunis, prob_t=8, refract_t=8, homeo_target=1200},
		{id=5, name="A004_MORPHO_DUAL_E30", mask=hm_m, topo=.Homeostatic_Net, thaw_thresh=3, perm_mode=2, mat_mode=.Localized_64, neo_mode=.Localized_Reopen, imm_mode=.Strict_Immunis, dual_op=true, prob_t=8, refract_t=8, homeo_target=1200},
	}
	sb_47 := strings.builder_make(); defer strings.builder_destroy(&sb_47)
	strings.write_string(&sb_47, `{"schema":"PANTHEON-LACEY-A004-E47-RAW-V01","runs":[`)
	f47 := true
	for h in ([6]i64{384, 1024, 4096, 16384, 65536, 262144}) {
		e_ms := lc.make_env(.E28_Long_MultiShift, h); e_ms.shift_period = 160 if h <= 4096 else (512 if h <= 65536 else 2048)
		e_ng := lc.make_env(.E35_Unseen_Gauge_Drift, h); e_ng.shift_period = 160 if h <= 4096 else (512 if h <= 65536 else 2048)
		ns_cnt := 16 if h <= 16384 else 4
		for e in ([2]lc.Env_Genome{e_ms, e_ng}) {
			oo := make([]lc.Metrics_V4, 6)
			_, ep, tk := run_par(e47_sp[:], []lc.Env_Genome{e}, 110_000_001, ns_cnt, oo, 6)
			tot_ep += ep; tot_tk += tk
			for i in 0 ..< 6 {
				if !f47 { strings.write_string(&sb_47, ",") }; f47 = false
				fmt.sbprintf(&sb_47, `{{"horizon":{},"env":"{}","seeds":{},"name":"{}","cv":`, h, e.family, ns_cnt, e47_sp[i].name); w_m4(&sb_47, &oo[i]); strings.write_string(&sb_47, "}")
			}
			delete(oo)
		}
	}
	strings.write_string(&sb_47, "]}")
	save_str(out_dir, "RAW-E47-CHRONOS.json", strings.to_string(sb_47))
	fmt.printfln("E47_OK")

	// ── 3. E48 ONTOGENESIS & E49 NEOTENY ──
	e48_sp := [10]lc.Spec_V4{
		{id=0, name="MAT_NONE_BASE",     mask=hm_m, topo=.Homeostatic_Net, thaw_thresh=3, perm_mode=2, mat_mode=.None},
		{id=1, name="MAT_GLOBAL_ENDOG",  mask=hm_m, topo=.Homeostatic_Net, thaw_thresh=3, perm_mode=2, mat_mode=.Global_Endog},
		{id=2, name="MAT_PER_REACTION",  mask=hm_m, topo=.Homeostatic_Net, thaw_thresh=3, perm_mode=2, mat_mode=.Per_Reaction},
		{id=3, name="MAT_LOCALIZED_64",  mask=hm_m, topo=.Homeostatic_Net, thaw_thresh=3, perm_mode=2, mat_mode=.Localized_64},
		{id=4, name="MAT_CHRONOLOGICAL", mask=hm_m, topo=.Homeostatic_Net, thaw_thresh=3, perm_mode=2, mat_mode=.Chronological},
		{id=5, name="MAT_RANDOM_CTRL",   mask=hm_m, topo=.Homeostatic_Net, thaw_thresh=3, perm_mode=2, mat_mode=.Random_Mat},
		{id=6, name="NEO_LOCAL_REOPEN",  mask=hm_m, topo=.Homeostatic_Net, thaw_thresh=3, perm_mode=2, mat_mode=.Localized_64, neo_mode=.Localized_Reopen},
		{id=7, name="NEO_GLOBAL_REJUV",  mask=hm_m, topo=.Homeostatic_Net, thaw_thresh=3, perm_mode=2, mat_mode=.Localized_64, neo_mode=.Global_Rejuvenate},
		{id=8, name="NEO_PERM_HIGHPLAS", mask=hm_m, topo=.Homeostatic_Net, thaw_thresh=3, perm_mode=2, mat_mode=.Localized_64, neo_mode=.Permanent_HighPlas},
		{id=9, name="CTRL_FROZEN",       ctrl=.Frozen},
	}
	e48_out := make([]lc.Metrics_V4, 10); defer delete(e48_out)
	e48_envs := [4]lc.Env_Genome{all_envs[28], all_envs[29], all_envs[32], all_envs[35]}
	_, ep48, tk48 := run_par(e48_sp[:], e48_envs[:], 120_000_001, 256, e48_out, best_nt)
	tot_ep += ep48; tot_tk += tk48
	sb_48 := strings.builder_make(); defer strings.builder_destroy(&sb_48)
	strings.write_string(&sb_48, `{"schema":"PANTHEON-LACEY-A004-E48-E49-RAW-V01","items":[`)
	for i in 0 ..< 10 {
		if i > 0 { strings.write_string(&sb_48, ",") }
		fmt.sbprintf(&sb_48, `{{"name":"{}","cv":`, e48_sp[i].name); w_m4(&sb_48, &e48_out[i]); strings.write_string(&sb_48, "}")
	}
	strings.write_string(&sb_48, "]}")
	save_str(out_dir, "RAW-E48-E49.json", strings.to_string(sb_48))
	fmt.printfln("E48_E49_OK")

	// ── 4. E50 CHIRALITY: ALL 40,320 = 8! EXHAUSTIVE ORDERINGS!! ──
	N_P :: 40320
	chi_envs := [4]lc.Env_Genome{all_envs[30], all_envs[3], all_envs[10], all_envs[13]} // env[0] = E30!
	err_sum := make([]i64, N_P); fm_sum := make([]i64, N_P); tr_sum := make([]i64, N_P); rec_sum := make([]i64, N_P)
	e30_err := make([]i64, N_P); e30_tr := make([]i64, N_P)
	defer delete(err_sum); defer delete(fm_sum); defer delete(tr_sum); defer delete(rec_sum)
	defer delete(e30_err); defer delete(e30_tr)
	t_ch := time.now()
	nt_c := 12
	wcs := make([]WC, nt_c); wct := make([]^thread.Thread, nt_c); defer delete(wcs); defer delete(wct)
	chk_c := (N_P + nt_c - 1) / nt_c
	for k in 0 ..< nt_c {
		lo := k * chk_c; hi := min(lo + chk_c, N_P)
		wcs[k] = WC{envs=chi_envs[:], lo=lo, hi=hi, err_sum=err_sum, fm_sum=fm_sum, tr_sum=tr_sum, rec_sum=rec_sum, e30_err=e30_err, e30_tr=e30_tr}
		th := thread.create(wc_proc); th.data = &wcs[k]; wct[k] = th; thread.start(th)
	}
	for k in 0 ..< nt_c { thread.join(wct[k]); thread.destroy(wct[k]); tot_ep += wcs[k].eps; tot_tk += wcs[k].ticks }
	ch_ms := time.duration_nanoseconds(time.since(t_ch)) / 1_000_000
	// Compute exact pairwise precedence commutator statistics directly across ALL 40,320 permutations!
	prec_cnt: [8][8]i64; prec_err: [8][8]i64; prec_e30: [8][8]i64; prec_e30_tr: [8][8]i64
	best_ci := 0; worst_ci := 0; e30_fwd_tr: i64 = 0; e30_rev_tr: i64 = 0; e30_fwd_n: i64 = 0; e30_rev_n: i64 = 0
	for idx in 0 ..< N_P {
		if err_sum[idx] < err_sum[best_ci] { best_ci = idx }
		if err_sum[idx] > err_sum[worst_ci] { worst_ci = idx }
		p := factoradic_perm8(idx)
		pos: [8]int; for k in 0 ..< 8 { pos[p[k]] = k }
		if pos[3] < pos[6] { e30_fwd_tr += e30_tr[idx]; e30_fwd_n += 1 } else { e30_rev_tr += e30_tr[idx]; e30_rev_n += 1 }
		for a in 0 ..< 8 {
			for b in 0 ..< 8 {
				if a != b && pos[a] < pos[b] {
					prec_cnt[a][b] += 1; prec_err[a][b] += err_sum[idx]
					prec_e30[a][b] += e30_err[idx]; prec_e30_tr[a][b] += e30_tr[idx]
				}
			}
		}
	}
	sb_50 := strings.builder_make(); defer strings.builder_destroy(&sb_50)
	fmt.sbprintf(&sb_50, `{{"schema":"PANTHEON-LACEY-A004-E50-RAW-V01","total_orderings":{},"wall_ms":{},"best_idx":{},"best_perm":"{}","best_err":{},"best_fm":{},"best_tr":{},"worst_idx":{},"worst_perm":"{}","worst_err":{},"worst_fm":{},"worst_tr":{},"e30_ferry_before_thaw_n":{},"e30_ferry_before_thaw_tr_sum":{},"e30_thaw_before_ferry_n":{},"e30_thaw_before_ferry_tr_sum":{},"commutators":[`,
		N_P, ch_ms, best_ci, factoradic_perm8(best_ci), err_sum[best_ci], fm_sum[best_ci], tr_sum[best_ci],
		worst_ci, factoradic_perm8(worst_ci), err_sum[worst_ci], fm_sum[worst_ci], tr_sum[worst_ci],
		e30_fwd_n, e30_fwd_tr, e30_rev_n, e30_rev_tr)
	f50 := true
	for a in 0 ..< 8 {
		for b in a+1 ..< 8 {
			if !f50 { strings.write_string(&sb_50, ",") }; f50 = false
			fmt.sbprintf(&sb_50, `{{"a":{},"b":{},"ab_err":{},"ba_err":{},"ab_e30_err":{},"ba_e30_err":{},"ab_e30_tr":{},"ba_e30_tr":{},"n_half":{}}}`,
				a, b, prec_err[a][b], prec_err[b][a], prec_e30[a][b], prec_e30[b][a], prec_e30_tr[a][b], prec_e30_tr[b][a], prec_cnt[a][b])
		}
	}
	strings.write_string(&sb_50, `],"sample_200":[`)
	for k in 0 ..< 200 {
		idx := k * 201
		if k > 0 { strings.write_string(&sb_50, ",") }
		fmt.sbprintf(&sb_50, `{{"idx":{},"perm":"{}","err":{},"fm":{},"tr":{},"e30_err":{},"e30_tr":{}}}`,
			idx, factoradic_perm8(idx), err_sum[idx], fm_sum[idx], tr_sum[idx], e30_err[idx], e30_tr[idx])
	}
	strings.write_string(&sb_50, "]}")
	save_str(out_dir, "RAW-E50-CHIRALITY.json", strings.to_string(sb_50))
	fmt.printfln("E50_40320_OK ms=%d best_err=%d worst_err=%d e30_fwd_tr=%d e30_rev_tr=%d", ch_ms, err_sum[best_ci], err_sum[worst_ci], e30_fwd_tr, e30_rev_tr)

	// ── 5. E51 VALENCE: 256 subsets x 6 environmental contexts! ──
	val_bits := [8]u32{lc.EL_PRISMATIC, lc.EL_NOESIS, lc.EL_FERRYMAN, lc.EL_SYZYGY, lc.EL_YGGDRASIL, lc.EL_AETHER, lc.EL_LOCAL_THAW, lc.EL_HOMEOSTASIS}
	val_envs := [6]lc.Env_Genome{all_envs[0], all_envs[3], all_envs[10], all_envs[13], all_envs[30], all_envs[28]}
	sb_51 := strings.builder_make(); defer strings.builder_destroy(&sb_51)
	strings.write_string(&sb_51, `{"schema":"PANTHEON-LACEY-A004-E51-RAW-V01","rows":[`)
	f51 := true
	vsp := make([]lc.Spec_V4, 256); vo := make([]lc.Metrics_V4, 256); defer delete(vsp); defer delete(vo)
	for s in 0 ..< 256 {
		m: u32 = 0; for b in 0 ..< 8 { if ((s >> uint(b)) & 1) != 0 { m |= val_bits[b] } }
		vsp[s] = lc.Spec_V4{id=u32(s), mask=m, topo=.Conditional, thaw_thresh=3, perm_mode=2, dual_op=true}
	}
	for ve in val_envs {
		_, ep, tk := run_par(vsp, []lc.Env_Genome{ve}, 150_000_001, 4, vo, best_nt)
		tot_ep += ep; tot_tk += tk
		for s in 0 ..< 256 {
			if !f51 { strings.write_string(&sb_51, ",") }; f51 = false
			fmt.sbprintf(&sb_51, `{{"ctx":"{}","idx":{},"err":{},"fm":{}}}`, ve.family, s, vo[s].err_post, vo[s].fm)
		}
	}
	strings.write_string(&sb_51, "]}")
	save_str(out_dir, "RAW-E51-VALENCE.json", strings.to_string(sb_51))
	fmt.printfln("E51_OK")

	// ── 6. E52 IMMUNIS (targeting >=50% fm cut vs Shelter!) ──
	e52_sp := [6]lc.Spec_V4{
		{id=0, name="SHELTER_BASE_A002", mask=hm_m, topo=.Homeostatic_Net, thaw_thresh=3, perm_mode=2, homeo_target=1200},
		{id=1, name="IMM_REACTION_PROB", mask=hm_m, topo=.Homeostatic_Net, thaw_thresh=3, perm_mode=2, imm_mode=.Reaction_Prob, prob_t=8, refract_t=8},
		{id=2, name="IMM_STRICT_ONLY",   mask=hm_m, topo=.Homeostatic_Net, thaw_thresh=3, perm_mode=2, imm_mode=.Strict_Immunis, prob_t=8, refract_t=16},
		{id=3, name="IMM_STRICT_LOCMAT", mask=hm_m, topo=.Homeostatic_Net, thaw_thresh=3, perm_mode=2, mat_mode=.Localized_64, neo_mode=.Localized_Reopen, imm_mode=.Strict_Immunis, prob_t=8, refract_t=16},
		{id=4, name="IMM_COMB_A003",     mask=hm_m, topo=.Homeostatic_Net, thaw_thresh=3, perm_mode=2, imm_mode=.Combined_A003, prob_t=8, refract_t=8},
		{id=5, name="CTRL_LOCAL_T2",     mask=lc.EL_LOCAL_THAW, ctrl=.Local_T2},
	}
	e52_out := make([]lc.Metrics_V4, 6); defer delete(e52_out)
	_, ep52, tk52 := run_par(e52_sp[:], unseen, 200_000_001, 512, e52_out, 6)
	tot_ep += ep52; tot_tk += tk52
	sb_52 := strings.builder_make(); defer strings.builder_destroy(&sb_52)
	strings.write_string(&sb_52, `{"schema":"PANTHEON-LACEY-A004-E52-RAW-V01","items":[`)
	for i in 0 ..< 6 {
		if i > 0 { strings.write_string(&sb_52, ",") }
		fmt.sbprintf(&sb_52, `{{"name":"{}","cv":`, e52_sp[i].name); w_m4(&sb_52, &e52_out[i]); strings.write_string(&sb_52, "}")
	}
	strings.write_string(&sb_52, "]}")
	save_str(out_dir, "RAW-E52-IMMUNIS.json", strings.to_string(sb_52))
	fmt.printfln("E52_OK")

	// ── 7. E53 ALLOSTASIS (MC100 repair audit + dense caps!) ──
	caps := [11]i32{25, 50, 75, 100, 125, 150, 200, 300, 400, 600, 800}
	ams := [4]lc.Allo_Mode{.Hard_Cap_Fixed, .Reserve_A003, .Allostatic_Pred, .Random_Allo}
	amn := [4]string{"HARD_FIXED", "RESERVE_A003", "ALLO_PRED", "RANDOM_ALLO"}
	sb_53 := strings.builder_make(); defer strings.builder_destroy(&sb_53)
	strings.write_string(&sb_53, `{"schema":"PANTHEON-LACEY-A004-E53-RAW-V01","grid":[`)
	f53 := true
	for cp in caps {
		as := [4]lc.Spec_V4{}
		for ai in 0 ..< 4 {
			as[ai] = lc.Spec_V4{id=u32(ai), mask=hm_m, topo=.Homeostatic_Net, thaw_thresh=3, perm_mode=2, mat_mode=.Localized_64, neo_mode=.Localized_Reopen, imm_mode=.Strict_Immunis, allo_mode=ams[ai], metabol_cap=cp}
		}
		ao := make([]lc.Metrics_V4, 4)
		_, epa, tka := run_par(as[:], unseen, 210_000_001, 128, ao, 4)
		tot_ep += epa; tot_tk += tka
		for ai in 0 ..< 4 {
			if !f53 { strings.write_string(&sb_53, ",") }; f53 = false
			fmt.sbprintf(&sb_53, `{{"cap":{},"mode":"{}","cv":`, cp, amn[ai]); w_m4(&sb_53, &ao[ai]); strings.write_string(&sb_53, "}")
		}
		delete(ao)
	}
	strings.write_string(&sb_53, "]}")
	save_str(out_dir, "RAW-E53-ALLOSTASIS.json", strings.to_string(sb_53))
	fmt.printfln("E53_OK")

	// ── 8. Nested Seed Populations: DEV (4,096), CONF (16,384), TERM (32,768)!! ──
	// To keep wall time sharp & honest, run fast exact seed-parallel batches!
	pop_sp := [10]lc.Spec_V4{
		{id=0, name="CTRL_FROZEN",          ctrl=.Frozen},
		{id=1, name="CTRL_LOCAL_T1",        mask=lc.EL_LOCAL_THAW, ctrl=.Local_T1},
		{id=2, name="CTRL_LOCAL_T2",        mask=lc.EL_LOCAL_THAW, ctrl=.Local_T2},
		{id=3, name="CTRL_LOCAL_T3",        mask=lc.EL_LOCAL_THAW, ctrl=.Local_T3},
		{id=4, name="CTRL_FULL_RELEARN",    ctrl=.Full_Relearn},
		{id=5, name="CTRL_BERNOULLI_CUSUM", ctrl=.Bernoulli_Cusum_Conv},
		{id=6, name="A001_META_LOCKED",     mask=meta_m, topo=.Conditional, thaw_thresh=3, perm_mode=0},
		{id=7, name="A002_G8_SHELTER_HM",   mask=hm_m, topo=.Homeostatic_Net, thaw_thresh=3, perm_mode=2, homeo_target=1200},
		{id=8, name="A003_ENZYME_INH_RES",  mask=hm_m, topo=.Homeostatic_Net, thaw_thresh=3, perm_mode=2, imm_mode=.Combined_A003, use_enz_coop=true, prob_t=8, refract_t=8},
		{id=9, name="A004_MORPHO_IMMUNIS",  mask=hm_m, topo=.Homeostatic_Net, thaw_thresh=3, perm_mode=2, mat_mode=.Localized_64, neo_mode=.Localized_Reopen, imm_mode=.Strict_Immunis, prob_t=8, refract_t=16},
	}
	sb_pp := strings.builder_make(); defer strings.builder_destroy(&sb_pp)
	fmt.sbprintf(&sb_pp, `{{"schema":"PANTHEON-LACEY-A004-POPS-RAW-V01","search_2m":{{"cands":{},"expl":{},"eps":{},"ticks":{},"ms":{},"best_s_mask":{},"best_s_topo":"{}","best_s_mat":"{}","best_s_imm":"{}","best_s_score":{},"best_e_score":{}}},"dev_4096":[`,
		N_C, N_EX, ep_s, tk_s, ns_s/1_000_000, cands[bi_s].mask, cands[bi_s].topo, cands[bi_s].mat_mode, cands[bi_s].imm_mode, bs_s, bs_e)
	for i in 0 ..< 10 {
		r, ep, tk := run_par_seeds(&pop_sp[i], scr_envs[:], 100_000_001, 4096, best_nt); tot_ep += ep; tot_tk += tk
		if i > 0 { strings.write_string(&sb_pp, ",") }
		fmt.sbprintf(&sb_pp, `{{"name":"{}","cv":`, pop_sp[i].name); w_m4(&sb_pp, &r); strings.write_string(&sb_pp, "}")
	}
	fmt.printfln("DEV_4096_OK")
	strings.write_string(&sb_pp, `],"conf_16384":[`)
	conf_envs := [4]lc.Env_Genome{all_envs[32], all_envs[35], all_envs[36], all_envs[38]}
	for i in 0 ..< 10 {
		r, ep, tk := run_par_seeds(&pop_sp[i], conf_envs[:], 200_000_001, 16384, best_nt); tot_ep += ep; tot_tk += tk
		if i > 0 { strings.write_string(&sb_pp, ",") }
		fmt.sbprintf(&sb_pp, `{{"name":"{}","cv":`, pop_sp[i].name); w_m4(&sb_pp, &r); strings.write_string(&sb_pp, "}")
	}
	fmt.printfln("CONF_16384_OK")
	strings.write_string(&sb_pp, `],"term_32768":[`)
	term_envs := [4]lc.Env_Genome{all_envs[32], all_envs[35], all_envs[36], all_envs[38]}
	for i in 0 ..< 10 {
		r, ep, tk := run_par_seeds(&pop_sp[i], term_envs[:], 300_000_001, 32768, best_nt); tot_ep += ep; tot_tk += tk
		if i > 0 { strings.write_string(&sb_pp, ",") }
		fmt.sbprintf(&sb_pp, `{{"name":"{}","cv":`, pop_sp[i].name); w_m4(&sb_pp, &r); strings.write_string(&sb_pp, "}")
	}
	fmt.printfln("TERM_32768_OK")
	strings.write_string(&sb_pp, "]}")
	save_str(out_dir, "RAW-POPULATIONS.json", strings.to_string(sb_pp))

	w1_ms := time.duration_nanoseconds(time.since(t0)) / 1_000_000
	sb_mt := strings.builder_make(); defer strings.builder_destroy(&sb_mt)
	fmt.sbprintf(&sb_mt, `{{"schema":"PANTHEON-LACEY-A004-W1-META-V01","donors_live_11_of_11":true,"selected_workers":{},"determinism_all_t":{},"wave1_episodes":{},"wave1_ticks":{},"wave1_wall_ms":{}}}`,
		best_nt, "true" if det_ok else "false", tot_ep, tot_tk, w1_ms)
	save_str(out_dir, "RAW-W1-META.json", strings.to_string(sb_mt))
	fmt.printfln("W1_DONE episodes=%d ticks=%d wall_ms=%d", tot_ep, tot_tk, w1_ms)
}
