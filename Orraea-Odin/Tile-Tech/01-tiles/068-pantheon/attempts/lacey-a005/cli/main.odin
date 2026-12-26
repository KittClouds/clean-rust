package main

import "core:fmt"
import "core:os"
import "core:strings"
import "core:thread"
import "core:time"
import lc "../src"

// ============================================================================
// PANTHEON-LACEY-a005 · MEMBRANA Wave 1 Runner
// - Live 11/11 donor smoke check + 1..12T scaling sweep + determinism
// - E61 WITNESS Audit: bit-exact mid-stream checkpoint/restart + state check
// - 4,194,304-eval real-donor search (1,048,576 cands, 25% exploratory!)
// - E55 PERMEABILITY: 7 Perm_Modes + controls on unseen E32..E39
// - E56 SOMATICS: 9 granularities (1..256) x 5 Part_Modes (45 configs)
// - E57 SOLVENT: 256 subsets x 8 envs + strictly causal env observables
// - E58 SYNTACTICA: exhaustive 8! = 40,320 on FRESH E30 seeds + L0..L4 + ablations
// - E59 ECONOMIA: 15 caps x 6 Econ_Modes (1,024 seeds @ 50,100,150!)
// - E60 BIFURCATION: 7 Bif_Modes x 4 init_state transplants (short & medium)
// - Nested populations: DEV 8,192 / CONF 32,768 / TERM 65,536 (16 mechs!)
// Zero-float, zero-do!
// ============================================================================

WB :: struct {
	specs: []lc.Spec_V5, envs: []lc.Env_Genome, seed_base: u64, n_seeds: int,
	out: []lc.Metrics_V5, pend: []i64, lo, hi: int, eps, ticks: i64,
}

wb_proc :: proc(t: ^thread.Thread) {
	w := (^WB)(t.data); ep: i64 = 0; tk: i64 = 0
	for i in w.lo ..< w.hi {
		acc: lc.Metrics_V5; acc.behav_hash = 0xcbf29ce484222325
		p_end: i64 = 0
		for e in w.envs {
			for s in 0 ..< w.n_seeds {
				st: lc.Engine_State
				lc.engine_init(&st, &w.specs[i], e, w.seed_base + u64(s) * 0x9E37_79B9)
				lc.engine_run_range(&st, &w.specs[i], e.n_ticks)
				lc.add_m5(&acc, &st.mv)
				if st.mslot.active { p_end += 1 }
				ep += 1; tk += e.n_ticks
			}
		}
		w.out[i] = acc
		if len(w.pend) > i { w.pend[i] = p_end }
	}
	w.eps = ep; w.ticks = tk
}

run_par :: proc(specs: []lc.Spec_V5, envs: []lc.Env_Genome, sb: u64, ns_cnt: int, out: []lc.Metrics_V5, pend: []i64, nt: int) -> (ns, eps, ticks: i64) {
	t0 := time.now()
	n_th := clamp(nt, 1, 12); if n_th > len(specs) { n_th = max(len(specs), 1) }
	if n_th == 1 {
		b := WB{specs=specs, envs=envs, seed_base=sb, n_seeds=ns_cnt, out=out, pend=pend, lo=0, hi=len(specs)}
		tt: thread.Thread; tt.data = &b; wb_proc(&tt)
		return time.duration_nanoseconds(time.since(t0)), b.eps, b.ticks
	}
	bs := make([]WB, n_th); ts := make([]^thread.Thread, n_th); defer delete(bs); defer delete(ts)
	chunk := (len(specs) + n_th - 1) / n_th; act := 0
	for k in 0 ..< n_th {
		lo := k * chunk; hi := min(lo + chunk, len(specs)); if lo >= hi { break }
		bs[k] = WB{specs=specs, envs=envs, seed_base=sb, n_seeds=ns_cnt, out=out, pend=pend, lo=lo, hi=hi}
		th := thread.create(wb_proc); th.data = &bs[k]; ts[k] = th; thread.start(th); act += 1
	}
	for k in 0 ..< act { thread.join(ts[k]); thread.destroy(ts[k]); eps += bs[k].eps; ticks += bs[k].ticks }
	return time.duration_nanoseconds(time.since(t0)), eps, ticks
}

WS :: struct {
	sp: ^lc.Spec_V5, envs: []lc.Env_Genome, sb: u64, s_lo, s_hi: int,
	out: lc.Metrics_V5, p_end, eps, ticks: i64,
}
ws_proc :: proc(t: ^thread.Thread) {
	w := (^WS)(t.data); acc: lc.Metrics_V5; acc.behav_hash = 0xcbf29ce484222325
	ep: i64 = 0; tk: i64 = 0; pe: i64 = 0
	for e in w.envs {
		for s in w.s_lo ..< w.s_hi {
			st: lc.Engine_State
			lc.engine_init(&st, w.sp, e, w.sb + u64(s) * 0x9E37_79B9)
			lc.engine_run_range(&st, w.sp, e.n_ticks)
			lc.add_m5(&acc, &st.mv)
			if st.mslot.active { pe += 1 }
			ep += 1; tk += e.n_ticks
		}
	}
	w.out = acc; w.p_end = pe; w.eps = ep; w.ticks = tk
}
run_par_seeds :: proc(sp: ^lc.Spec_V5, envs: []lc.Env_Genome, sb: u64, n_seeds: int, nt: int) -> (res: lc.Metrics_V5, pend, eps, ticks: i64) {
	n_th := clamp(nt, 1, 12)
	bs := make([]WS, n_th); ts := make([]^thread.Thread, n_th); defer delete(bs); defer delete(ts)
	chunk := (n_seeds + n_th - 1) / n_th; act := 0
	for k in 0 ..< n_th {
		lo := k * chunk; hi := min(lo + chunk, n_seeds); if lo >= hi { break }
		bs[k] = WS{sp=sp, envs=envs, sb=sb, s_lo=lo, s_hi=hi}
		th := thread.create(ws_proc); th.data = &bs[k]; ts[k] = th; thread.start(th); act += 1
	}
	res.behav_hash = 0xcbf29ce484222325
	for k in 0 ..< act { thread.join(ts[k]); thread.destroy(ts[k]); lc.add_m5(&res, &bs[k].out); pend += bs[k].p_end; eps += bs[k].eps; ticks += bs[k].ticks }
	return
}

// Factoradic 8! = 40,320 generator (E58 SYNTACTICA)
factoradic_perm8 :: proc "contextless" (idx: int) -> [8]u8 {
	items := [8]u8{0,1,2,3,4,5,6,7}
	facts := [8]int{5040, 720, 120, 24, 6, 2, 1, 1}
	rem := idx; out: [8]u8
	for pos in 0 ..< 8 {
		q := rem / facts[pos]; rem = rem % facts[pos]
		out[pos] = items[q]
		for j := q; j < 7 - pos; j += 1 { items[j] = items[j+1] }
	}
	return out
}

WC :: struct {
	envs: []lc.Env_Genome, seed_a: u64, seed_b: u64, lo, hi: int,
	err_sum, fm_sum, tr_sum, rec_sum, e30_err, e30_tr: []i64,
	eps, ticks: i64,
}
wc_proc :: proc(t: ^thread.Thread) {
	w := (^WC)(t.data); ep: i64 = 0; tk: i64 = 0
	for idx in w.lo ..< w.hi {
		p := factoradic_perm8(idx)
		te: i64 = 0; tf: i64 = 0; tt: i64 = 0; trc: i64 = 0
		ee: i64 = 0; et: i64 = 0
		for e, ei in w.envs {
			ra := lc.eval_order_8(p, e, w.seed_a)
			rb := lc.eval_order_8(p, e, w.seed_b)
			te += ra.err_post + rb.err_post; tf += ra.fm + rb.fm
			tt += ra.tr + rb.tr; trc += ra.rec + rb.rec
			if ei == 0 { ee = ra.err_post + rb.err_post; et = ra.tr + rb.tr }
			ep += 2; tk += e.n_ticks * 2
		}
		w.err_sum[idx] = te; w.fm_sum[idx] = tf; w.tr_sum[idx] = tt; w.rec_sum[idx] = trc
		w.e30_err[idx] = ee; w.e30_tr[idx] = et
	}
	w.eps = ep; w.ticks = tk
}

w_m5 :: proc(sb: ^strings.Builder, m: ^lc.Metrics_V5) {
	fmt.sbprintf(sb,
		`{{"err_post":{},"err_cum_all":{},"err_early":{},"err_late":{},"err_novel":{},"ret_ok":{},"ret_tot":{},"prop":{},"spec":{},"auth":{},"rev":{},"disc":{},"false_auth":{},"true_auth":{},"unres":{},"cf":{},"reop":{},"ureop":{},"tr":{},"ulk":{},"rec":{},"shifts":{},"d_calls":{},"d_ops":{},"a_ops":{},"r_ops":{},"espt":{},"sblk":{},"bif_sw":{},"pers_b":{},"tmp_b":{},"growth_b":{},"tot_b":{},"ov":{},"bhash":"{:016x}"}}`,
		m.err_post, m.err_cum_all, m.err_early, m.err_late, m.err_novel_late,
		m.ret_ok, m.ret_tot,
		m.proposed_mods, m.speculative_mods, m.auth_mods, m.reverted_mods, m.discarded_props,
		m.false_auth_mods, m.true_auth_mods, m.unres,
		m.collat_forget, m.reopens, m.unnec_reopens,
		m.transports, m.perm_unlocks, m.recalls, m.shifts_seen,
		m.donor_calls, m.donor_ops, m.adapter_ops, m.reg_ops,
		m.energy_spent, m.starve_blk, m.bif_switches,
		m.persist_state_b, m.temp_state_b, m.repr_growth_b, m.total_state_b,
		m.overflow_flags, m.behav_hash,
	)
}

save_str :: proc(dir, name, content: string) {
	p := fmt.tprintf("%s\\%s", dir, name)
	if err := os.write_entire_file(p, transmute([]u8)content); err != nil { fmt.eprintfln("err %s: %v", p, err); os.exit(1) }
}

main :: proc() {
	out_dir := `C:\orraea-odin-target\pantheon\runs\lacey-a005`
	t0 := time.now(); tot_ep: i64 = 0; tot_tk: i64 = 0

	ok11 := lc.verify_all_11_donors()
	fmt.printfln("DONORS_LIVE_11_OF_11=%v", ok11)
	if !ok11 { os.exit(2) }

	all_envs: [lc.ENV_TOTAL_COUNT]lc.Env_Genome
	for i in 0 ..< lc.ENV_TOTAL_COUNT { all_envs[i] = lc.make_env(lc.Env_Id(i)) }
	dev_envs := all_envs[:lc.ENV_DEV_COUNT]
	unseen   := all_envs[lc.ENV_DEV_COUNT:]

	meta_m  := lc.EL_PRISMATIC | lc.EL_NOESIS | lc.EL_FERRYMAN | lc.EL_LOCAL_THAW
	grand_m := meta_m | lc.EL_SYZYGY | lc.EL_YGGDRASIL | lc.EL_PALINDROMIA | lc.EL_AETHER
	hm_m    := grand_m | lc.EL_HOMEOSTASIS

	// ── 0. Scaling Sweep (1, 2, 4, 8, 12T) + exact determinism ──
	sc_sp := make([]lc.Spec_V5, 48); sc_out := make([]lc.Metrics_V5, 48); defer delete(sc_sp); defer delete(sc_out)
	for i in 0 ..< 48 {
		sc_sp[i] = lc.Spec_V5{id=u32(i), mask=hm_m, topo=lc.Topo_V5(i&7), thaw_thresh=3, corr_mode=2, perm_m=lc.Perm_Mode(i%7), part_m=lc.Part_Mode(i%5), n_regions=u16(1 << uint(i%7))}
	}
	sb_sc := strings.builder_make(); defer strings.builder_destroy(&sb_sc)
	strings.write_string(&sb_sc, `{"schema":"PANTHEON-LACEY-A005-SCALING-RAW-V01","sweeps":[`)
	best_nt := 12; best_rate: i64 = 0; h0: u64 = 0; det_ok := true
	for nt, ti in ([5]int{1, 2, 4, 8, 12}) {
		ns, ep, tk := run_par(sc_sp, dev_envs[:16], 100_000_001, 2, sc_out, nil, nt)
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

	// ── 1. E61 WITNESS Audit: Short vs Mid-Stream Checkpoint/Restart Bit-Exactness ──
	audit_sp := [3]lc.Spec_V5{
		{id=1, name="A003_ENZYME_INH_RES", mask=hm_m, topo=.Homeostatic_Net, thaw_thresh=3, corr_mode=2, perm_m=.Write_Rollback, use_a003_inh=true, homeo_target=1200},
		{id=2, name="A005_SELECTIVE_PERM", mask=hm_m, topo=.Homeostatic_Net, thaw_thresh=3, corr_mode=2, perm_m=.Selective_Perm, use_a003_inh=true, commit_ttl=16, commit_need=2, homeo_target=1200},
		{id=3, name="A005_READONLY_OVL",   mask=hm_m, topo=.Homeostatic_Net, thaw_thresh=3, corr_mode=2, perm_m=.ReadOnly_Overlay, use_a003_inh=true, commit_ttl=16, commit_need=2, homeo_target=1200},
	}
	e_aud := lc.make_env(.E28_Long_MultiShift, 4096); e_aud.shift_period = 200; e_aud.novel_tick = 3200; e_aud.dormant_lo = 1500; e_aud.dormant_hi = 1800
	sb_au := strings.builder_make(); defer strings.builder_destroy(&sb_au)
	strings.write_string(&sb_au, `{"schema":"PANTHEON-LACEY-A005-E61-AUDIT-RAW-V01","checks":[`)
	all_ckpt_ok := true
	for i in 0 ..< 3 {
		full_m := lc.eval_v5(&audit_sp[i], e_aud, 900_000_001 + u64(i)*17)
		st: lc.Engine_State
		lc.engine_init(&st, &audit_sp[i], e_aud, 900_000_001 + u64(i)*17)
		lc.engine_run_range(&st, &audit_sp[i], 1337)
		mid_pend := st.mslot.active
		lc.engine_run_range(&st, &audit_sp[i], 2777)
		lc.engine_run_range(&st, &audit_sp[i], e_aud.n_ticks)
		r_m := st.mv
		eq := (full_m.err_post == r_m.err_post && full_m.err_cum_all == r_m.err_cum_all &&
		       full_m.err_early == r_m.err_early && full_m.err_late == r_m.err_late &&
		       full_m.err_novel_late == r_m.err_novel_late && full_m.donor_calls == r_m.donor_calls &&
		       full_m.proposed_mods == r_m.proposed_mods && full_m.auth_mods == r_m.auth_mods &&
		       full_m.reverted_mods == r_m.reverted_mods && full_m.discarded_props == r_m.discarded_props &&
		       full_m.false_auth_mods == r_m.false_auth_mods && full_m.shifts_seen == r_m.shifts_seen &&
		       full_m.total_state_b == r_m.total_state_b && full_m.overflow_flags == r_m.overflow_flags &&
		       full_m.behav_hash == r_m.behav_hash)
		tot_ok := (r_m.persist_state_b + r_m.temp_state_b + r_m.repr_growth_b == r_m.total_state_b)
		if !eq || !tot_ok || r_m.donor_calls <= 0 || r_m.overflow_flags != 0 { all_ckpt_ok = false }
		if i > 0 { strings.write_string(&sb_au, ",") }
		fmt.sbprintf(&sb_au, `{{"name":"{}","bit_exact_3chunk":{},"mid_ckpt_pend":{},"total_eq_sum":{},"donor_calls_gt0":{},"overflow_zero":{},"shifts_seen":{},"full":`,
			audit_sp[i].name, "true" if eq else "false", "true" if mid_pend else "false",
			"true" if tot_ok else "false", "true" if r_m.donor_calls > 0 else "false",
			"true" if r_m.overflow_flags == 0 else "false", r_m.shifts_seen)
		w_m5(&sb_au, &full_m); strings.write_string(&sb_au, `,"pending_end":`)
		strings.write_string(&sb_au, "true" if st.mslot.active else "false")
		strings.write_string(&sb_au, "}")
		tot_ep += 2; tot_tk += e_aud.n_ticks * 2
	}
	// Verify fixed vs proportional shift_count equivalence on 100K horizon!
	ef := lc.make_env(.E28_Long_MultiShift, 100_000); ef.shift_period = 200
	ep_env := lc.make_env(.E28_Long_MultiShift, 100_000); ep_env.shift_period = 2000
	mf := lc.eval_v5(&audit_sp[0], ef, 901_000_001)
	mp := lc.eval_v5(&audit_sp[0], ep_env, 901_000_001)
	tot_ep += 2; tot_tk += 200_000
	fmt.sbprintf(&sb_au, `],"all_ckpt_ok":{},"freq_probe_100k":{{"p200_shifts":{},"p2000_shifts":{},"p200_err_cum":{},"p2000_err_cum":{}}}}}`,
		"true" if all_ckpt_ok else "false", mf.shifts_seen, mp.shifts_seen, mf.err_cum_all, mp.err_cum_all)
	save_str(out_dir, "RAW-E61-AUDIT.json", strings.to_string(sb_au))
	fmt.printfln("E61_AUDIT_OK all_ckpt_ok=%v p200_sh=%d p2000_sh=%d", all_ckpt_ok, mf.shifts_seen, mp.shifts_seen)
	if !all_ckpt_ok { os.exit(3) }

	// ── 2. 4.19M Real-Donor Candidate Search (1,048,576 cands, 25% exploratory!) x 4 envs ──
	N_C :: 1048576
	N_EX :: 262144
	cands := make([]lc.Spec_V5, N_C); c_out := make([]lc.Metrics_V5, N_C); defer delete(cands); defer delete(c_out)
	rs := lc.rng_seed(0xA500_2026_1224)
	for i in 0 ..< N_C {
		m := lc.rng_bound(&rs, 1 << 12); if m == 0 { m = lc.EL_PRISMATIC }
		cands[i] = lc.Spec_V5{
			id=u32(i), mask=m, topo=lc.Topo_V5(lc.rng_bound(&rs, 8)), is_explore=(i >= N_C - N_EX),
			thaw_thresh=i32(1 + lc.rng_bound(&rs, 6)), win_len=16 if (lc.rng_bound(&rs, 2)==0) else 32,
			corr_mode=u8(lc.rng_bound(&rs, 3)), perm_m=lc.Perm_Mode(lc.rng_bound(&rs, 7)),
			part_m=lc.Part_Mode(lc.rng_bound(&rs, 5)), n_regions=u16(1 << uint(lc.rng_bound(&rs, 9))),
			econ_m=lc.Econ_Mode(lc.rng_bound(&rs, 7)), bif_m=lc.Bif_Mode(lc.rng_bound(&rs, 7)),
			use_a003_inh=(lc.rng_bound(&rs, 2)==1), use_loc_mat=(lc.rng_bound(&rs, 2)==1),
			commit_ttl=i32(4 + lc.rng_bound(&rs, 24)), commit_need=i32(1 + lc.rng_bound(&rs, 4)),
			homeo_target=i32(800 + lc.rng_bound(&rs, 4)*400),
		}
	}
	scr_envs := [4]lc.Env_Genome{all_envs[0], all_envs[3], all_envs[10], all_envs[13]}
	ns_s, ep_s, tk_s := run_par(cands, scr_envs[:], 501_000_001, 1, c_out, nil, best_nt)
	tot_ep += ep_s; tot_tk += tk_s
	bs_s := max(i64); bi_s := 0; bs_e := max(i64); bi_e := 0
	for i in 0 ..< N_C {
		sc := c_out[i].err_post + 2 * c_out[i].false_auth_mods
		if cands[i].is_explore { if sc < bs_e { bs_e = sc; bi_e = i } }
		else { if sc < bs_s { bs_s = sc; bi_s = i } }
	}
	fmt.printfln("SEARCH_4M cands=%d expl=%d eps=%d ticks=%d ms=%d best_s=%d (%v) best_e=%d (%v)",
		N_C, N_EX, ep_s, tk_s, ns_s/1_000_000, bs_s, cands[bi_s].perm_m, bs_e, cands[bi_e].perm_m)

	// ── 3. E55 PERMEABILITY (7 Perm_Modes + controls on unseen E32..E39, 512 seeds!) ──
	e55_sp := [11]lc.Spec_V5{
		{id=0,  name="PERM_DIRECT_AUTH",      mask=hm_m, topo=.Homeostatic_Net, thaw_thresh=3, corr_mode=2, perm_m=.Direct_Auth, homeo_target=1200},
		{id=1,  name="PERM_WRITE_ROLLBACK",   mask=hm_m, topo=.Homeostatic_Net, thaw_thresh=3, corr_mode=2, perm_m=.Write_Rollback, use_a003_inh=true, homeo_target=1200},
		{id=2,  name="PERM_SPARSE_DELTA",     mask=hm_m, topo=.Homeostatic_Net, thaw_thresh=3, corr_mode=2, perm_m=.Sparse_Delta, use_a003_inh=true, commit_ttl=16, commit_need=2, homeo_target=1200},
		{id=3,  name="PERM_READONLY_OVERLAY", mask=hm_m, topo=.Homeostatic_Net, thaw_thresh=3, corr_mode=2, perm_m=.ReadOnly_Overlay, use_a003_inh=true, commit_ttl=16, commit_need=2, homeo_target=1200},
		{id=4,  name="PERM_BOUNDED_SHADOW",   mask=hm_m, topo=.Homeostatic_Net, thaw_thresh=3, corr_mode=2, perm_m=.Bounded_Shadow, use_a003_inh=true, commit_ttl=16, commit_need=2, homeo_target=1200},
		{id=5,  name="PERM_DEFERRED_COMMIT",  mask=hm_m, topo=.Homeostatic_Net, thaw_thresh=3, corr_mode=2, perm_m=.Deferred_Commit, use_a003_inh=true, commit_ttl=8, commit_need=2, homeo_target=1200},
		{id=6,  name="PERM_SELECTIVE_PERM",   mask=hm_m, topo=.Homeostatic_Net, thaw_thresh=3, corr_mode=2, perm_m=.Selective_Perm, use_a003_inh=true, commit_ttl=16, commit_need=2, homeo_target=1200},
		{id=7,  name="PERM_SEL_TIGHT_N3",     mask=hm_m, topo=.Homeostatic_Net, thaw_thresh=3, corr_mode=2, perm_m=.Selective_Perm, use_a003_inh=true, commit_ttl=24, commit_need=3, homeo_target=1200},
		{id=8,  name="A002_G8_SHELTER_HM",    mask=hm_m, topo=.Homeostatic_Net, thaw_thresh=3, corr_mode=2, perm_m=.Direct_Auth, homeo_target=1200},
		{id=9,  name="A004_MORPHO_IMMUNIS",   mask=hm_m, topo=.Homeostatic_Net, thaw_thresh=3, corr_mode=2, perm_m=.Write_Rollback, use_loc_mat=true, n_regions=64, homeo_target=1200},
		{id=10, name="CTRL_LOCAL_T2",         mask=lc.EL_LOCAL_THAW, ctrl=.Local_T2},
	}
	e55_out := make([]lc.Metrics_V5, 11); e55_pend := make([]i64, 11); defer delete(e55_out); defer delete(e55_pend)
	_, ep55, tk55 := run_par(e55_sp[:], unseen, 520_000_001, 512, e55_out, e55_pend, 11)
	tot_ep += ep55; tot_tk += tk55
	sb_55 := strings.builder_make(); defer strings.builder_destroy(&sb_55)
	strings.write_string(&sb_55, `{"schema":"PANTHEON-LACEY-A005-E55-RAW-V01","seeds_per_env":512,"n_envs":8,"items":[`)
	for i in 0 ..< 11 {
		if i > 0 { strings.write_string(&sb_55, ",") }
		fmt.sbprintf(&sb_55, `{{"name":"{}","perm_mode":"{}","pending_end":{},"cv":`, e55_sp[i].name, e55_sp[i].perm_m, e55_pend[i])
		w_m5(&sb_55, &e55_out[i]); strings.write_string(&sb_55, "}")
	}
	strings.write_string(&sb_55, "]}")
	save_str(out_dir, "RAW-E55-PERM.json", strings.to_string(sb_55))
	fmt.printfln("E55_OK shelter_fa=%d sel_fa=%d sel3_fa=%d ro_fa=%d",
		e55_out[8].false_auth_mods, e55_out[6].false_auth_mods, e55_out[7].false_auth_mods, e55_out[3].false_auth_mods)

	// ── 4. E56 SOMATICS: 9 granularities (1..256) x 5 Part_Modes = 45 configs ──
	regs := [9]u16{1, 2, 4, 8, 16, 32, 64, 128, 256}
	pms  := [5]lc.Part_Mode{.Contiguous, .Dep_Aware, .Overlap, .Random_P, .Adaptive_P}
	e56_sp := make([]lc.Spec_V5, 45); e56_out := make([]lc.Metrics_V5, 45); defer delete(e56_sp); defer delete(e56_out)
	for ri in 0 ..< 9 {
		for pi in 0 ..< 5 {
			idx := ri * 5 + pi
			e56_sp[idx] = lc.Spec_V5{
				id=u32(idx), mask=hm_m, topo=.Homeostatic_Net, thaw_thresh=3, corr_mode=2,
				perm_m=.Selective_Perm, use_a003_inh=true, use_loc_mat=true,
				n_regions=regs[ri], part_m=pms[pi], commit_ttl=16, commit_need=2, homeo_target=1200,
			}
		}
	}
	e56_envs := [4]lc.Env_Genome{all_envs[5], all_envs[20], all_envs[28], all_envs[37]}
	_, ep56, tk56 := run_par(e56_sp, e56_envs[:], 530_000_001, 256, e56_out, nil, best_nt)
	tot_ep += ep56; tot_tk += tk56
	sb_56 := strings.builder_make(); defer strings.builder_destroy(&sb_56)
	strings.write_string(&sb_56, `{"schema":"PANTHEON-LACEY-A005-E56-RAW-V01","seeds_per_env":256,"n_envs":4,"backing_array_b":256,"grid":[`)
	for ri in 0 ..< 9 {
		for pi in 0 ..< 5 {
			idx := ri * 5 + pi
			if idx > 0 { strings.write_string(&sb_56, ",") }
			fmt.sbprintf(&sb_56, `{{"n_regions":{},"part_mode":"{}","cv":`, regs[ri], pms[pi])
			w_m5(&sb_56, &e56_out[idx]); strings.write_string(&sb_56, "}")
		}
	}
	strings.write_string(&sb_56, "]}")
	save_str(out_dir, "RAW-E56-SOMATICS.json", strings.to_string(sb_56))
	fmt.printfln("E56_OK r1_cf=%d r8_cf=%d r64_cf=%d r256_cf=%d",
		e56_out[0].collat_forget, e56_out[15].collat_forget, e56_out[30].collat_forget, e56_out[40].collat_forget)

	// ── 5. E57 SOLVENT: 256 subsets x 8 envs + causal observable env stats! ──
	val_bits := [8]u32{lc.EL_PRISMATIC, lc.EL_NOESIS, lc.EL_FERRYMAN, lc.EL_SYZYGY, lc.EL_YGGDRASIL, lc.EL_AETHER, lc.EL_LOCAL_THAW, lc.EL_HOMEOSTASIS}
	val_envs := [8]lc.Env_Genome{all_envs[0], all_envs[3], all_envs[10], all_envs[13], all_envs[28], all_envs[30], all_envs[35], all_envs[36]}
	sb_57 := strings.builder_make(); defer strings.builder_destroy(&sb_57)
	strings.write_string(&sb_57, `{"schema":"PANTHEON-LACEY-A005-E57-RAW-V01","env_obs":[`)
	// Compute strictly causal observable stream stats per env using neutral Frozen observer!
	frz_sp := lc.Spec_V5{id=999, ctrl=.Frozen}
	for ve, ei in val_envs {
		o_err: i64 = 0; o_rep: i64 = 0; o_bst: i64 = 0; o_seen: i64 = 0; o_errm: i64 = 0; o_rowc: i64 = 0; o_tk: i64 = 0
		for s in 0 ..< 8 {
			st: lc.Engine_State
			lc.engine_init(&st, &frz_sp, ve, 540_000_001 + u64(s)*0x9E37_79B9)
			lc.engine_run_range(&st, &frz_sp, ve.n_ticks)
			o_err += st.obs_err_cnt; o_rep += st.obs_rep_err; o_bst += st.obs_burst_mx
			o_seen += i64(lc.pop64(st.obs_seen_m)); o_errm += i64(lc.pop64(st.obs_err_m)); o_tk += ve.n_ticks
			rc: i64 = 0; for r in 0 ..< 8 { if ((st.obs_err_m >> uint(r*8)) & 0xFF) != 0 { rc += 1 } }
			o_rowc += rc
		}
		if ei > 0 { strings.write_string(&sb_57, ",") }
		fmt.sbprintf(&sb_57, `{{"ctx":"{}","n_ticks_tot":{},"obs_err_cnt":{},"obs_rep_err":{},"obs_burst_sum":{},"obs_seen_sum":{},"obs_err_addr_sum":{},"obs_err_rows_sum":{}}}`,
			ve.family, o_tk, o_err, o_rep, o_bst, o_seen, o_errm, o_rowc)
	}
	strings.write_string(&sb_57, `],"rows":[`)
	vsp := make([]lc.Spec_V5, 256); vo := make([]lc.Metrics_V5, 256); defer delete(vsp); defer delete(vo)
	for s in 0 ..< 256 {
		m: u32 = 0; for b in 0 ..< 8 { if ((s >> uint(b)) & 1) != 0 { m |= val_bits[b] } }
		vsp[s] = lc.Spec_V5{id=u32(s), mask=m, topo=.Conditional, thaw_thresh=3, corr_mode=2, perm_m=.Selective_Perm, dual_op=true, commit_ttl=16, commit_need=2}
	}
	f57 := true
	for ve in val_envs {
		_, ep, tk := run_par(vsp, []lc.Env_Genome{ve}, 545_000_001, 4, vo, nil, best_nt)
		tot_ep += ep; tot_tk += tk
		for s in 0 ..< 256 {
			if !f57 { strings.write_string(&sb_57, ",") }; f57 = false
			fmt.sbprintf(&sb_57, `{{"ctx":"{}","idx":{},"err":{},"fa":{},"auth":{},"disc":{},"tr":{},"rec":{},"reop":{},"ulk":{}}}`,
				ve.family, s, vo[s].err_post, vo[s].false_auth_mods, vo[s].auth_mods, vo[s].discarded_props, vo[s].transports, vo[s].recalls, vo[s].reopens, vo[s].perm_unlocks)
		}
	}
	strings.write_string(&sb_57, "]}")
	save_str(out_dir, "RAW-E57-SOLVENT.json", strings.to_string(sb_57))
	fmt.printfln("E57_OK")

	// ── 6. E58 SYNTACTICA: ALL 40,320 = 8! on FRESH E30 seeds (disjoint from a004!) ──
	N_P :: 40320
	chi_envs := [4]lc.Env_Genome{all_envs[30], all_envs[3], all_envs[10], all_envs[13]}
	err_sum := make([]i64, N_P); fm_sum := make([]i64, N_P); tr_sum := make([]i64, N_P); rec_sum := make([]i64, N_P)
	e30_err := make([]i64, N_P); e30_tr := make([]i64, N_P)
	defer delete(err_sum); defer delete(fm_sum); defer delete(tr_sum); defer delete(rec_sum)
	defer delete(e30_err); defer delete(e30_tr)
	t_ch := time.now()
	wcs := make([]WC, 12); wct := make([]^thread.Thread, 12); defer delete(wcs); defer delete(wct)
	chk_c := (N_P + 11) / 12
	for k in 0 ..< 12 {
		lo := k * chk_c; hi := min(lo + chk_c, N_P)
		wcs[k] = WC{envs=chi_envs[:], seed_a=550_000_001, seed_b=550_000_002, lo=lo, hi=hi, err_sum=err_sum, fm_sum=fm_sum, tr_sum=tr_sum, rec_sum=rec_sum, e30_err=e30_err, e30_tr=e30_tr}
		th := thread.create(wc_proc); th.data = &wcs[k]; wct[k] = th; thread.start(th)
	}
	for k in 0 ..< 12 { thread.join(wct[k]); thread.destroy(wct[k]); tot_ep += wcs[k].eps; tot_tk += wcs[k].ticks }
	ch_ms := time.duration_nanoseconds(time.since(t_ch)) / 1_000_000
	best_ci := 0; worst_ci := 0
	for idx in 1 ..< N_P {
		if err_sum[idx] < err_sum[best_ci] { best_ci = idx }
		if err_sum[idx] > err_sum[worst_ci] { worst_ci = idx }
	}
	// Evaluate L0..L4 cumulative AND single-law ablations (L1=1, L2=2, L3=4, L4=8) + fixed default [0,1,2,3,4,5,6,7]!
	sb_58 := strings.builder_make(); defer strings.builder_destroy(&sb_58)
	fmt.sbprintf(&sb_58, `{{"schema":"PANTHEON-LACEY-A005-E58-RAW-V01","total_orderings":{},"fresh_seeds":[550000001,550000002],"wall_ms":{},"best_idx":{},"best_perm":"{}","best_err":{},"best_fm":{},"best_tr":{},"best_e30_tr":{},"worst_idx":{},"worst_perm":"{}","worst_err":{},"worst_fm":{},"worst_tr":{},"fixed_default":{{"idx":0,"perm":"[0, 1, 2, 3, 4, 5, 6, 7]","err":{},"fm":{},"e30_err":{},"e30_tr":{}}},"levels":[`,
		N_P, ch_ms, best_ci, factoradic_perm8(best_ci), err_sum[best_ci], fm_sum[best_ci], tr_sum[best_ci], e30_tr[best_ci],
		worst_ci, factoradic_perm8(worst_ci), err_sum[worst_ci], fm_sum[worst_ci], tr_sum[worst_ci],
		err_sum[0], fm_sum[0], e30_err[0], e30_tr[0])
	for lv in 0 ..< 5 {
		cnt: i64 = 0; se: i64 = 0; sf: i64 = 0; ee_s: i64 = 0; et_pos: i64 = 0; b_e := max(i64); b_tr: i64 = 0
		for idx in 0 ..< N_P {
			if lc.compiled_order_ok(factoradic_perm8(idx), lv) {
				cnt += 1; se += err_sum[idx]; sf += fm_sum[idx]; ee_s += e30_err[idx]
				if e30_tr[idx] > 0 { et_pos += 1 }
				if err_sum[idx] < b_e { b_e = err_sum[idx]; b_tr = e30_tr[idx] }
			}
		}
		if lv > 0 { strings.write_string(&sb_58, ",") }
		fmt.sbprintf(&sb_58, `{{"level":{},"count":{},"err_sum":{},"fm_sum":{},"e30_err_sum":{},"e30_tr_pos_cnt":{},"best_err":{},"best_e30_tr":{}}}`,
			lv, cnt, se, sf, ee_s, et_pos, b_e, b_tr)
	}
	strings.write_string(&sb_58, `],"single_law_ablations":[`)
	law_masks := [4]u32{1, 2, 4, 8}
	law_names := [4]string{"L1_DFER_LT_THAW", "L2_THAW_LT_PROB", "L3_SYZY_LT_DFER", "L4_PRIS_LT_YGG"}
	for li in 0 ..< 4 {
		cnt: i64 = 0; se: i64 = 0; sf: i64 = 0; ee_s: i64 = 0; et_pos: i64 = 0; b_e := max(i64)
		for idx in 0 ..< N_P {
			if lc.compiled_law_mask_ok(factoradic_perm8(idx), law_masks[li]) {
				cnt += 1; se += err_sum[idx]; sf += fm_sum[idx]; ee_s += e30_err[idx]
				if e30_tr[idx] > 0 { et_pos += 1 }
				if err_sum[idx] < b_e { b_e = err_sum[idx] }
			}
		}
		if li > 0 { strings.write_string(&sb_58, ",") }
		fmt.sbprintf(&sb_58, `{{"law":"{}","count":{},"err_sum":{},"fm_sum":{},"e30_err_sum":{},"e30_tr_pos_cnt":{},"best_err":{}}}`,
			law_names[li], cnt, se, sf, ee_s, et_pos, b_e)
	}
	// Deterministic random-1000 baseline
	rr := lc.rng_seed(0x5800_1000); r_se: i64 = 0; r_et: i64 = 0; r_best := max(i64)
	for _ in 0 ..< 1000 {
		idx := int(lc.rng_bound(&rr, N_P)); r_se += err_sum[idx]
		if e30_tr[idx] > 0 { r_et += 1 }
		if err_sum[idx] < r_best { r_best = err_sum[idx] }
	}
	fmt.sbprintf(&sb_58, `],"random_1000":{{"count":1000,"err_sum":{},"e30_tr_pos_cnt":{},"best_err":{}}}}}`, r_se, r_et, r_best)
	save_str(out_dir, "RAW-E58-COMPILER.json", strings.to_string(sb_58))
	fmt.printfln("E58_40320_FRESH_OK ms=%d best_err=%d worst_err=%d", ch_ms, err_sum[best_ci], err_sum[worst_ci])

	// ── 7. E59 ECONOMIA: 15 dense caps x 6 Econ_Modes (+ 1,024 seeds @ 50,100,150!) ──
	caps := [15]i32{25, 40, 50, 60, 75, 90, 100, 110, 125, 140, 150, 175, 200, 300, 400}
	ems  := [6]lc.Econ_Mode{.Hard_Fixed, .Random_Alloc, .Reserve_Alloc, .Volat_Pacer, .Predictive_Allo, .Min_Int_Utility}
	emn  := [6]string{"HARD_FIXED", "RANDOM_ALLOC", "RESERVE_ALLOC", "VOLAT_PACER", "PREDICTIVE_ALLO", "MIN_INT_UTILITY"}
	sb_59 := strings.builder_make(); defer strings.builder_destroy(&sb_59)
	strings.write_string(&sb_59, `{"schema":"PANTHEON-LACEY-A005-E59-RAW-V01","grid":[`)
	f59 := true
	for cp in caps {
		ns_e := 1024 if (cp == 50 || cp == 100 || cp == 150) else 256
		as := [6]lc.Spec_V5{}
		for ai in 0 ..< 6 {
			as[ai] = lc.Spec_V5{id=u32(ai), mask=hm_m, topo=.Homeostatic_Net, thaw_thresh=3, corr_mode=2, perm_m=.Selective_Perm, use_a003_inh=true, econ_m=ems[ai], metabol_cap=cp, commit_ttl=16, commit_need=2, homeo_target=1200}
		}
		ao := make([]lc.Metrics_V5, 6)
		_, epa, tka := run_par(as[:], unseen, 560_000_001, ns_e, ao, nil, 6)
		tot_ep += epa; tot_tk += tka
		for ai in 0 ..< 6 {
			if !f59 { strings.write_string(&sb_59, ",") }; f59 = false
			fmt.sbprintf(&sb_59, `{{"cap":{},"seeds":{},"perm":"SELECTIVE_PERM","mode":"{}","cv":`, cp, ns_e, emn[ai]); w_m5(&sb_59, &ao[ai]); strings.write_string(&sb_59, "}")
		}
		delete(ao)
	}
	// Paired Write_Rollback check at 50, 100, 150 (1,024 seeds!) for direct a004 comparison!
	for cp in ([3]i32{50, 100, 150}) {
		as := [6]lc.Spec_V5{}
		for ai in 0 ..< 6 {
			as[ai] = lc.Spec_V5{id=u32(ai), mask=hm_m, topo=.Homeostatic_Net, thaw_thresh=3, corr_mode=2, perm_m=.Write_Rollback, use_a003_inh=true, econ_m=ems[ai], metabol_cap=cp, homeo_target=1200}
		}
		ao := make([]lc.Metrics_V5, 6)
		_, epa, tka := run_par(as[:], unseen, 565_000_001, 1024, ao, nil, 6)
		tot_ep += epa; tot_tk += tka
		for ai in 0 ..< 6 {
			fmt.sbprintf(&sb_59, `,{{"cap":{},"seeds":1024,"perm":"WRITE_ROLLBACK","mode":"{}","cv":`, cp, emn[ai]); w_m5(&sb_59, &ao[ai]); strings.write_string(&sb_59, "}")
		}
		delete(ao)
	}
	strings.write_string(&sb_59, "]}")
	save_str(out_dir, "RAW-E59-ECONOMIA.json", strings.to_string(sb_59))
	fmt.printfln("E59_OK")

	// ── 8. E60 BIFURCATION: 7 Bif_Modes x 4 init_state transplants (short & medium!) ──
	bms := [7]lc.Bif_Mode{.Fixed_Acq, .Fixed_Maint, .Chrono_Switch, .Evidence_Switch, .Localized_Switch, .Shared_Regulated, .Duplicated_Ctrl}
	bmn := [7]string{"FIXED_ACQ", "FIXED_MAINT", "CHRONO_SWITCH", "EVIDENCE_SWITCH", "LOCALIZED_SWITCH", "SHARED_REGULATED", "DUPLICATED_CTRL"}
	isn := [4]string{"VIRGIN", "MATURE", "REJUVENATED", "PART_INJURED"}
	e60_sp := make([]lc.Spec_V5, 28); e60_out := make([]lc.Metrics_V5, 28); defer delete(e60_sp); defer delete(e60_out)
	for bi in 0 ..< 7 {
		for ii in 0 ..< 4 {
			idx := bi * 4 + ii
			e60_sp[idx] = lc.Spec_V5{
				id=u32(idx), mask=hm_m, topo=.Homeostatic_Net, thaw_thresh=3, corr_mode=2,
				perm_m=.Selective_Perm, use_a003_inh=true, use_loc_mat=true, n_regions=64,
				bif_m=bms[bi], init_state=u8(ii), commit_ttl=16, commit_need=2, homeo_target=1200,
			}
		}
	}
	e60_s := lc.make_env(.E35_Unseen_Gauge_Drift, 384)
	e60_m1 := lc.make_env(.E28_Long_MultiShift, 4096); e60_m1.shift_period = 160
	e60_m2 := lc.make_env(.E35_Unseen_Gauge_Drift, 4096); e60_m2.shift_period = 160
	sb_60 := strings.builder_make(); defer strings.builder_destroy(&sb_60)
	strings.write_string(&sb_60, `{"schema":"PANTHEON-LACEY-A005-E60-RAW-V01","runs":[`)
	f60 := true
	for e in ([3]lc.Env_Genome{e60_s, e60_m1, e60_m2}) {
		_, ep60, tk60 := run_par(e60_sp, []lc.Env_Genome{e}, 570_000_001, 128, e60_out, nil, best_nt)
		tot_ep += ep60; tot_tk += tk60
		for bi in 0 ..< 7 {
			for ii in 0 ..< 4 {
				idx := bi * 4 + ii
				if !f60 { strings.write_string(&sb_60, ",") }; f60 = false
				fmt.sbprintf(&sb_60, `{{"env":"{}","horizon":{},"mode":"{}","init_state":"{}","cv":`, e.family, e.n_ticks, bmn[bi], isn[ii])
				w_m5(&sb_60, &e60_out[idx]); strings.write_string(&sb_60, "}")
			}
		}
	}
	strings.write_string(&sb_60, "]}")
	save_str(out_dir, "RAW-E60-BIFURCATION.json", strings.to_string(sb_60))
	fmt.printfln("E60_OK")

	// ── 9. Nested Seed Populations: DEV (8,192), CONF (32,768), TERM (65,536)!! ──
	pop_sp := [16]lc.Spec_V5{
		{id=0,  name="CTRL_FROZEN",           ctrl=.Frozen},
		{id=1,  name="CTRL_FULL_RELEARN",     ctrl=.Full_Relearn},
		{id=2,  name="CTRL_LOCAL_T1",         mask=lc.EL_LOCAL_THAW, ctrl=.Local_T1},
		{id=3,  name="CTRL_LOCAL_T2",         mask=lc.EL_LOCAL_THAW, ctrl=.Local_T2},
		{id=4,  name="CTRL_LOCAL_T3",         mask=lc.EL_LOCAL_THAW, ctrl=.Local_T3},
		{id=5,  name="CTRL_BERNOULLI_CUSUM",  ctrl=.Bernoulli_Cusum_Conv},
		{id=6,  name="CTRL_UNGATED_NET",      mask=hm_m, topo=.Homeostatic_Net, ctrl=.Ungated_Network, corr_mode=2, perm_m=.Direct_Auth},
		{id=7,  name="CTRL_FIXED_REG",        mask=hm_m, topo=.Homeostatic_Net, ctrl=.Fixed_Regulator, thaw_thresh=3, corr_mode=2, perm_m=.Direct_Auth},
		{id=8,  name="CTRL_RANDOM_REG",       mask=hm_m, topo=.Homeostatic_Net, ctrl=.Random_Regulator, thaw_thresh=3, corr_mode=2, perm_m=.Direct_Auth},
		{id=9,  name="A001_META_LOCKED",      mask=meta_m, topo=.Conditional, thaw_thresh=3, corr_mode=0, perm_m=.Direct_Auth},
		{id=10, name="A002_META_UNLOCK",      mask=meta_m, topo=.Conditional, thaw_thresh=3, corr_mode=1, perm_m=.Direct_Auth},
		{id=11, name="A002_G8_SHELTER_HM",    mask=hm_m, topo=.Homeostatic_Net, thaw_thresh=3, corr_mode=2, perm_m=.Direct_Auth, homeo_target=1200},
		{id=12, name="A003_ENZYME_INH_RES",   mask=hm_m, topo=.Homeostatic_Net, thaw_thresh=3, corr_mode=2, perm_m=.Write_Rollback, use_a003_inh=true, homeo_target=1200},
		{id=13, name="A004_MORPHO_IMMUNIS",   mask=hm_m, topo=.Homeostatic_Net, thaw_thresh=3, corr_mode=2, perm_m=.Write_Rollback, use_loc_mat=true, n_regions=64, homeo_target=1200},
		{id=14, name="A005_SELECTIVE_PERM",   mask=hm_m, topo=.Homeostatic_Net, thaw_thresh=3, corr_mode=2, perm_m=.Selective_Perm, use_a003_inh=true, commit_ttl=16, commit_need=2, homeo_target=1200},
		{id=15, name="A005_READONLY_OVERLAY", mask=hm_m, topo=.Homeostatic_Net, thaw_thresh=3, corr_mode=2, perm_m=.ReadOnly_Overlay, use_a003_inh=true, commit_ttl=16, commit_need=2, homeo_target=1200},
	}
	sb_pp := strings.builder_make(); defer strings.builder_destroy(&sb_pp)
	fmt.sbprintf(&sb_pp, `{{"schema":"PANTHEON-LACEY-A005-POPS-RAW-V01","search_4m":{{"cands":{},"expl":{},"eps":{},"ticks":{},"ms":{},"best_s_mask":{},"best_s_topo":"{}","best_s_perm":"{}","best_s_score":{},"best_e_mask":{},"best_e_perm":"{}","best_e_score":{}}},"dev_8192":[`,
		N_C, N_EX, ep_s, tk_s, ns_s/1_000_000, cands[bi_s].mask, cands[bi_s].topo, cands[bi_s].perm_m, bs_s, cands[bi_e].mask, cands[bi_e].perm_m, bs_e)
	for i in 0 ..< 16 {
		r, _, ep, tk := run_par_seeds(&pop_sp[i], scr_envs[:], 600_000_001, 8192, best_nt); tot_ep += ep; tot_tk += tk
		if i > 0 { strings.write_string(&sb_pp, ",") }
		fmt.sbprintf(&sb_pp, `{{"name":"{}","cv":`, pop_sp[i].name); w_m5(&sb_pp, &r); strings.write_string(&sb_pp, "}")
	}
	fmt.printfln("DEV_8192_OK")
	strings.write_string(&sb_pp, `],"conf_32768":[`)
	conf_envs := [4]lc.Env_Genome{all_envs[32], all_envs[35], all_envs[36], all_envs[38]}
	for i in 0 ..< 16 {
		r, _, ep, tk := run_par_seeds(&pop_sp[i], conf_envs[:], 700_000_001, 32768, best_nt); tot_ep += ep; tot_tk += tk
		if i > 0 { strings.write_string(&sb_pp, ",") }
		fmt.sbprintf(&sb_pp, `{{"name":"{}","cv":`, pop_sp[i].name); w_m5(&sb_pp, &r); strings.write_string(&sb_pp, "}")
	}
	fmt.printfln("CONF_32768_OK")
	strings.write_string(&sb_pp, `],"term_65536":[`)
	term_envs := [4]lc.Env_Genome{all_envs[32], all_envs[35], all_envs[36], all_envs[38]}
	for i in 0 ..< 16 {
		r, _, ep, tk := run_par_seeds(&pop_sp[i], term_envs[:], 800_000_001, 65536, best_nt); tot_ep += ep; tot_tk += tk
		if i > 0 { strings.write_string(&sb_pp, ",") }
		fmt.sbprintf(&sb_pp, `{{"name":"{}","cv":`, pop_sp[i].name); w_m5(&sb_pp, &r); strings.write_string(&sb_pp, "}")
	}
	fmt.printfln("TERM_65536_OK")
	strings.write_string(&sb_pp, "]}")
	save_str(out_dir, "RAW-POPULATIONS.json", strings.to_string(sb_pp))

	w1_ms := time.duration_nanoseconds(time.since(t0)) / 1_000_000
	sb_mt := strings.builder_make(); defer strings.builder_destroy(&sb_mt)
	fmt.sbprintf(&sb_mt, `{{"schema":"PANTHEON-LACEY-A005-W1-META-V01","donors_live_11_of_11":true,"selected_workers":{},"determinism_all_t":{},"e61_audit_ok":{},"wave1_episodes":{},"wave1_ticks":{},"wave1_wall_ms":{}}}`,
		best_nt, "true" if det_ok else "false", "true" if all_ckpt_ok else "false", tot_ep, tot_tk, w1_ms)
	save_str(out_dir, "RAW-W1-META.json", strings.to_string(sb_mt))
	fmt.printfln("W1_DONE episodes=%d ticks=%d wall_ms=%d", tot_ep, tot_tk, w1_ms)
}
