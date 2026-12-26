package main

import "core:fmt"
import "core:os"
import "core:strings"
import "core:thread"
import "core:time"
import lc "../src"

// ============================================================================
// PANTHEON-LACEY-a003 · ENZYME Full Campaign Runner
// Branches E40..E46 + 262,144-cand (1,048,576-eval, 25% explore) search
// + 13 required controls + TERM 2,048 sealed unseen seeds + 1B-tick check!
// Zero floats, zero `do`, zero `/` `%` in src/*.odin!
// ============================================================================

Work_Batch :: struct {
	specs:     []lc.Spec_V3,
	envs:      []lc.Env_Genome,
	seed_base: u64,
	n_seeds:   int,
	out:       []lc.Metrics_V3,
	lo, hi:    int,
	eps:       i64,
	ticks:     i64,
}

w_proc :: proc(t: ^thread.Thread) {
	w := (^Work_Batch)(t.data)
	ep: i64 = 0; tk: i64 = 0
	for i in w.lo ..< w.hi {
		acc: lc.Metrics_V3; acc.behav_hash = 0xcbf29ce484222325
		for e in w.envs {
			for s in 0 ..< w.n_seeds {
				r := lc.eval_v3(&w.specs[i], e, w.seed_base + u64(s) * 0x9E37_79B9)
				lc.add_m3(&acc, &r)
				ep += 1; tk += e.n_ticks
			}
		}
		w.out[i] = acc
	}
	w.eps = ep; w.ticks = tk
}

run_par :: proc(specs: []lc.Spec_V3, envs: []lc.Env_Genome, seed_base: u64, n_seeds: int, out: []lc.Metrics_V3, nt: int) -> (ns, eps, ticks: i64) {
	t0 := time.now()
	n_th := clamp(nt, 1, 12)
	if n_th > len(specs) { n_th = max(len(specs), 1) }
	if n_th == 1 {
		b := Work_Batch{specs=specs, envs=envs, seed_base=seed_base, n_seeds=n_seeds, out=out, lo=0, hi=len(specs)}
		tt: thread.Thread; tt.data = &b; w_proc(&tt)
		return time.duration_nanoseconds(time.since(t0)), b.eps, b.ticks
	}
	bs := make([]Work_Batch, n_th); ts := make([]^thread.Thread, n_th)
	defer delete(bs); defer delete(ts)
	chunk := (len(specs) + n_th - 1) / n_th
	act := 0
	for k in 0 ..< n_th {
		lo := k * chunk; hi := min(lo + chunk, len(specs))
		if lo >= hi { break }
		bs[k] = Work_Batch{specs=specs, envs=envs, seed_base=seed_base, n_seeds=n_seeds, out=out, lo=lo, hi=hi}
		th := thread.create(w_proc); th.data = &bs[k]; ts[k] = th; thread.start(th); act += 1
	}
	for k in 0 ..< act {
		thread.join(ts[k]); thread.destroy(ts[k])
		eps += bs[k].eps; ticks += bs[k].ticks
	}
	return time.duration_nanoseconds(time.since(t0)), eps, ticks
}

w_m3 :: proc(sb: ^strings.Builder, m: ^lc.Metrics_V3) {
	fmt.sbprintf(sb,
		`{{"err_post":{},"err_early":{},"err_late":{},"ret_ok":{},"ret_tot":{},"acq_lat":{},"fm":{},"tm":{},"unres":{},"ref":{},"rep":{},"tr":{},"ulk":{},"rec":{},"rb":{},"prev":{},"rblk":{},"vblk":{},"ecat":{},"einh":{},"doh":{},"doa":{},"espt":{},"sblk":{},"d_ops":{},"a_ops":{},"sw_c":{},"mut_b":{},"tmp_b":{},"repr_g":{},"pv":{},"bhash":"{:016x}"}}`,
		m.err_post, m.err_early, m.err_late, m.ret_ok, m.ret_tot, m.acq_lat,
		m.fm, m.tm, m.unres, m.refusals, m.repairs, m.transports, m.perm_unlocks,
		m.recalls, m.rollbacks, m.prob_reverts, m.refract_blocks, m.veto_blocks,
		m.enz_catalyses, m.enz_inhibs, m.dual_op_hits, m.dual_op_ambig,
		m.energy_spent, m.starve_blocks, m.donor_ops, m.adapter_ops, m.switch_cost,
		m.mut_state_b, m.temp_state_b, m.repr_growth_b, m.prot_viols, m.behav_hash,
	)
}

save_str :: proc(dir, name, content: string) {
	p := fmt.tprintf("%s\\%s", dir, name)
	if err := os.write_entire_file(p, transmute([]u8)content); err != nil {
		fmt.eprintfln("write error %s: %v", p, err); os.exit(1)
	}
}

main :: proc() {
	out_dir := `C:\orraea-odin-target\pantheon\runs\lacey-a003`
	if len(os.args) >= 2 { out_dir = os.args[1] }

	t_start := time.now()
	tot_ep: i64 = 0; tot_tk: i64 = 0

	ok11 := lc.verify_all_11_donors()
	fmt.printfln("DONORS_LIVE_11_OF_11=%v", ok11)
	if !ok11 { os.exit(2) }

	all_envs: [lc.ENV_TOTAL_COUNT]lc.Env_Genome
	for i in 0 ..< lc.ENV_TOTAL_COUNT { all_envs[i] = lc.make_env(lc.Env_Id(i)) }
	dev_envs := all_envs[:lc.ENV_DEV_COUNT]
	unseen := all_envs[lc.ENV_DEV_COUNT:]

	meta_m := lc.EL_PRISMATIC | lc.EL_NOESIS | lc.EL_FERRYMAN | lc.EL_LOCAL_THAW
	grand_m := meta_m | lc.EL_SYZYGY | lc.EL_YGGDRASIL | lc.EL_PALINDROMIA | lc.EL_AETHER
	hm_m := grand_m | lc.EL_HOMEOSTASIS

	// ── 0. Host-Calibrated Scaling Sweep (1, 2, 4, 8, 12 threads) ──
	sc_sp := make([]lc.Spec_V3, 48); sc_out := make([]lc.Metrics_V3, 48)
	defer delete(sc_sp); defer delete(sc_out)
	for i in 0 ..< 48 {
		sc_sp[i] = lc.Spec_V3{id=u32(i), mask=hm_m, topo=lc.Topology(i&7), thaw_thresh=3, perm_mode=2, enz_mode=lc.Enzyme_Mode(i%5), inh_mode=lc.Inhib_Mode(i%5), probation_t=8, refract_t=4}
	}
	sb_sc := strings.builder_make(); defer strings.builder_destroy(&sb_sc)
	strings.write_string(&sb_sc, `{"schema":"PANTHEON-LACEY-A003-SCALING-RAW-V01","sweeps":[`)
	best_nt := 12; best_rate: i64 = 0; h0: u64 = 0; det_ok := true
	for nt, ti in ([5]int{1, 2, 4, 8, 12}) {
		ns, ep, tk := run_par(sc_sp, dev_envs[:16], 30_000_001, 2, sc_out, nt)
		tot_ep += ep; tot_tk += tk
		rate := (ep * 1_000_000_000) / max(ns, 1)
		trate := (tk * 1_000_000_000) / max(ns, 1)
		h := u64(0xcbf29ce484222325)
		for k in 0 ..< 48 { h = lc.fnv_mix(h, sc_out[k].behav_hash) }
		if ti == 0 { h0 = h } else if h != h0 { det_ok = false }
		if ti > 0 { strings.write_string(&sb_sc, ",") }
		fmt.sbprintf(&sb_sc, `{{"threads":{},"ns":{},"eps":{},"ticks":{},"eps_per_s":{},"ticks_per_s":{},"det":{}}}`, nt, ns, ep, tk, rate, trate, "true" if h==h0 else "false")
		fmt.printfln("SCALE T=%d eps/s=%d ticks/s=%d det=%v", nt, rate, trate, h==h0)
		if rate > best_rate { best_rate = rate; best_nt = nt }
	}
	fmt.sbprintf(&sb_sc, `],"selected_workers":{},"determinism_all_t":{}}}`, best_nt, "true" if det_ok else "false")
	save_str(out_dir, "RAW-SCALING.json", strings.to_string(sb_sc))

	// ── 1. Massive Compositional Search: 262,144 candidates (25% exploratory = 65,536!) x 4 envs = 1,048,576 evals! ──
	N_C :: 262144
	N_EX :: 65536
	cands := make([]lc.Spec_V3, N_C); c_out := make([]lc.Metrics_V3, N_C)
	defer delete(cands); defer delete(c_out)
	rs := lc.rng_seed(0xE300_2026_1223)
	for i in 0 ..< N_C {
		m := lc.rng_bound(&rs, 1 << 12); if m == 0 { m = lc.EL_PRISMATIC }
		cands[i] = lc.Spec_V3{
			id = u32(i), mask = m, topo = lc.Topology(lc.rng_bound(&rs, 8)),
			is_explore = (i >= N_C - N_EX),
			thaw_thresh = i32(1 + lc.rng_bound(&rs, 6)), win_len = 16 if (lc.rng_bound(&rs, 2) == 0) else 32,
			perm_mode = u8(lc.rng_bound(&rs, 3)), enz_mode = lc.Enzyme_Mode(lc.rng_bound(&rs, 6)),
			inh_mode = lc.Inhib_Mode(lc.rng_bound(&rs, 5)),
			probation_t = i32(4 << lc.rng_bound(&rs, 3)), refract_t = i32(2 << lc.rng_bound(&rs, 4)),
			homeo_target = i32(800 + lc.rng_bound(&rs, 4) * 400),
		}
	}
	scr_envs := [4]lc.Env_Genome{all_envs[0], all_envs[3], all_envs[10], all_envs[13]}
	ns_s, ep_s, tk_s := run_par(cands, scr_envs[:], 30_100_001, 1, c_out, best_nt)
	tot_ep += ep_s; tot_tk += tk_s
	bs_s := max(i64); bi_s := 0; bs_e := max(i64); bi_e := 0
	for i in 0 ..< N_C {
		sc := c_out[i].err_post + 2 * c_out[i].fm
		if cands[i].is_explore { if sc < bs_e { bs_e = sc; bi_e = i } }
		else { if sc < bs_s { bs_s = sc; bi_s = i } }
	}
	fmt.printfln("SEARCH_1M_EVALS cands=%d expl=%d eps=%d ticks=%d ms=%d best_s=%d best_e=%d", N_C, N_EX, ep_s, tk_s, ns_s/1_000_000, bs_s, bs_e)

	// ── 2. E40 STOICHIOMETRY: Exhaustive 2^11 = 2,048 subsets under .Conditional + 28 Joint Lesions! ──
	// 11 core bits (exclude ECHO to test 2^11=2048 exact subsets; include all 10 others + HM!)
	st_bits := [11]u32{lc.EL_PRISMATIC, lc.EL_NOESIS, lc.EL_FERRYMAN, lc.EL_SYZYGY, lc.EL_GLASSWING, lc.EL_CREDIT, lc.EL_PALINDROMIA, lc.EL_YGGDRASIL, lc.EL_AETHER, lc.EL_LOCAL_THAW, lc.EL_HOMEOSTASIS}
	N_ST :: 2048
	st_sp := make([]lc.Spec_V3, N_ST); st_out := make([]lc.Metrics_V3, N_ST)
	defer delete(st_sp); defer delete(st_out)
	for s in 0 ..< N_ST {
		m: u32 = 0
		for b in 0 ..< 11 { if ((s >> uint(b)) & 1) != 0 { m |= st_bits[b] } }
		st_sp[s] = lc.Spec_V3{id=u32(s), mask=m, topo=.Conditional, thaw_thresh=3, perm_mode=2, homeo_target=1200}
	}
	st_envs := [4]lc.Env_Genome{all_envs[3], all_envs[10], all_envs[13], all_envs[28]}
	_, ep_st, tk_st := run_par(st_sp, st_envs[:], 60_000_001, 4, st_out, best_nt)
	tot_ep += ep_st; tot_tk += tk_st
	// Also GRAND-8 joint pairwise lesions (1 full + 8 single + 28 double = 37!)
	g8_b := [8]u32{lc.EL_PRISMATIC, lc.EL_NOESIS, lc.EL_FERRYMAN, lc.EL_LOCAL_THAW, lc.EL_SYZYGY, lc.EL_YGGDRASIL, lc.EL_PALINDROMIA, lc.EL_AETHER}
	jl_sp := make([dynamic]lc.Spec_V3); defer delete(jl_sp)
	append(&jl_sp, lc.Spec_V3{name="G8_FULL", mask=grand_m, topo=.Conditional, thaw_thresh=3, perm_mode=2})
	for i in 0 ..< 8 { append(&jl_sp, lc.Spec_V3{id=u32(i+1), name=fmt.aprintf("G8_KO_%d", i), mask=grand_m & ~g8_b[i], topo=.Conditional, thaw_thresh=3, perm_mode=2}) }
	for i in 0 ..< 8 {
		for j in i+1 ..< 8 {
			append(&jl_sp, lc.Spec_V3{id=u32(len(jl_sp)), name=fmt.aprintf("G8_DKO_%d_%d", i, j), mask=grand_m & ~(g8_b[i] | g8_b[j]), topo=.Conditional, thaw_thresh=3, perm_mode=2})
		}
	}
	jl_out := make([]lc.Metrics_V3, len(jl_sp)); defer delete(jl_out)
	_, ep_jl, tk_jl := run_par(jl_sp[:], unseen, 61_000_001, 32, jl_out, best_nt)
	tot_ep += ep_jl; tot_tk += tk_jl

	sb_e40 := strings.builder_make(); defer strings.builder_destroy(&sb_e40)
	strings.write_string(&sb_e40, `{"schema":"PANTHEON-LACEY-A003-STOICHIOMETRY-RAW-V01","exhaustive_2048":[`)
	for s in 0 ..< N_ST {
		if s > 0 { strings.write_string(&sb_e40, ",") }
		fmt.sbprintf(&sb_e40, `{{"idx":{},"mask":{},"err_post":{},"fm":{},"tr":{},"rec":{},"unres":{},"bhash":"{:016x}"}}`,
			s, st_sp[s].mask, st_out[s].err_post, st_out[s].fm, st_out[s].transports, st_out[s].recalls, st_out[s].unres, st_out[s].behav_hash)
	}
	strings.write_string(&sb_e40, `],"joint_lesions":[`)
	for i in 0 ..< len(jl_sp) {
		if i > 0 { strings.write_string(&sb_e40, ",") }
		fmt.sbprintf(&sb_e40, `{{"name":"{}","mask":{},"cv":`, jl_sp[i].name, jl_sp[i].mask)
		w_m3(&sb_e40, &jl_out[i])
		strings.write_string(&sb_e40, "}")
	}
	strings.write_string(&sb_e40, "]}")
	save_str(out_dir, "RAW-E40-STOICHIOMETRY.json", strings.to_string(sb_e40))
	fmt.printfln("E40_OK subsets=%d lesions=%d", N_ST, len(jl_sp))

	// ── 3. E41 CATALYSIS & E42 INHIBITION (with matched controls!) ──
	e41_sp := [10]lc.Spec_V3{
		{id=0, name="ENZ_NONE_BASE",     mask=hm_m, topo=.Homeostatic_Net, thaw_thresh=3, perm_mode=2, enz_mode=.None},
		{id=1, name="ENZ_MICHAELIS",     mask=hm_m, topo=.Homeostatic_Net, thaw_thresh=3, perm_mode=2, enz_mode=.Michaelis_Barrier},
		{id=2, name="ENZ_COMPETITIVE",   mask=hm_m, topo=.Homeostatic_Net, thaw_thresh=3, perm_mode=2, enz_mode=.Competitive_Inhib},
		{id=3, name="ENZ_COOP_HILL",     mask=hm_m, topo=.Homeostatic_Net, thaw_thresh=3, perm_mode=2, enz_mode=.Cooperative_Hill},
		{id=4, name="ENZ_ALLOSTERIC",    mask=hm_m, topo=.Homeostatic_Net, thaw_thresh=3, perm_mode=2, enz_mode=.Allosteric_Full},
		{id=5, name="ENZ_OVEREAGER_FAIL",mask=hm_m, topo=.Homeostatic_Net, thaw_thresh=3, perm_mode=2, enz_mode=.Overeager_Failed},
		{id=6, name="CTRL_UNGATED",      mask=hm_m, topo=.Conditional,     ctrl=.Ungated_Network, thaw_thresh=3, perm_mode=2},
		{id=7, name="CTRL_FIXED_REG",    mask=hm_m, topo=.Conditional,     ctrl=.Fixed_Regulator, thaw_thresh=3, perm_mode=2},
		{id=8, name="CTRL_RAND_REG",     mask=hm_m, topo=.Conditional,     ctrl=.Random_Regulator, thaw_thresh=3, perm_mode=2},
		{id=9, name="CTRL_FROZEN",       ctrl=.Frozen},
	}
	e41_out := make([]lc.Metrics_V3, len(e41_sp)); defer delete(e41_out)
	_, ep_41, tk_41 := run_par(e41_sp[:], unseen, 40_000_001, 128, e41_out, best_nt)
	tot_ep += ep_41; tot_tk += tk_41
	sb_41 := strings.builder_make(); defer strings.builder_destroy(&sb_41)
	strings.write_string(&sb_41, `{"schema":"PANTHEON-LACEY-A003-ENZYME-RAW-V01","items":[`)
	for i in 0 ..< len(e41_sp) {
		if i > 0 { strings.write_string(&sb_41, ",") }
		fmt.sbprintf(&sb_41, `{{"name":"{}","cv":`, e41_sp[i].name); w_m3(&sb_41, &e41_out[i]); strings.write_string(&sb_41, "}")
	}
	strings.write_string(&sb_41, "]}")
	save_str(out_dir, "RAW-E41-ENZYME.json", strings.to_string(sb_41))

	// E42 INHIBITION sweep (attacking CE-09 false_mods!)
	e42_sp := make([dynamic]lc.Spec_V3); defer delete(e42_sp)
	append(&e42_sp, lc.Spec_V3{name="INH_NONE_G8_HM", mask=hm_m, topo=.Homeostatic_Net, thaw_thresh=3, perm_mode=2})
	for pt in ([4]i32{4, 8, 16, 32}) { append(&e42_sp, lc.Spec_V3{id=u32(len(e42_sp)), name=fmt.aprintf("INH_PROB_P%d", pt), mask=hm_m, topo=.Homeostatic_Net, thaw_thresh=3, perm_mode=2, inh_mode=.Probation_Revert, probation_t=pt}) }
	for rt in ([5]i32{2, 4, 8, 16, 32}) { append(&e42_sp, lc.Spec_V3{id=u32(len(e42_sp)), name=fmt.aprintf("INH_REFR_R%d", rt), mask=hm_m, topo=.Homeostatic_Net, thaw_thresh=3, perm_mode=2, inh_mode=.Refractory_Timer, refract_t=rt}) }
	append(&e42_sp, lc.Spec_V3{id=u32(len(e42_sp)), name="INH_COMP_VETO", mask=hm_m, topo=.Homeostatic_Net, thaw_thresh=3, perm_mode=2, inh_mode=.Competitive_Veto})
	append(&e42_sp, lc.Spec_V3{id=u32(len(e42_sp)), name="INH_COMBINED_P8_R8", mask=hm_m, topo=.Homeostatic_Net, thaw_thresh=3, perm_mode=2, inh_mode=.Combined_All, probation_t=8, refract_t=8})
	append(&e42_sp, lc.Spec_V3{id=u32(len(e42_sp)), name="INH_COMBINED_P16_R16", mask=hm_m, topo=.Homeostatic_Net, thaw_thresh=3, perm_mode=2, inh_mode=.Combined_All, probation_t=16, refract_t=16})
	append(&e42_sp, lc.Spec_V3{id=u32(len(e42_sp)), name="INH_COMB_PLUS_ALLOST", mask=hm_m, topo=.Homeostatic_Net, thaw_thresh=3, perm_mode=2, enz_mode=.Allosteric_Full, inh_mode=.Combined_All, probation_t=8, refract_t=8})
	e42_out := make([]lc.Metrics_V3, len(e42_sp)); defer delete(e42_out)
	_, ep_42, tk_42 := run_par(e42_sp[:], unseen, 40_100_001, 128, e42_out, best_nt)
	tot_ep += ep_42; tot_tk += tk_42
	sb_42 := strings.builder_make(); defer strings.builder_destroy(&sb_42)
	strings.write_string(&sb_42, `{"schema":"PANTHEON-LACEY-A003-INHIB-RAW-V01","items":[`)
	for i in 0 ..< len(e42_sp) {
		if i > 0 { strings.write_string(&sb_42, ",") }
		fmt.sbprintf(&sb_42, `{{"name":"{}","cv":`, e42_sp[i].name); w_m3(&sb_42, &e42_out[i]); strings.write_string(&sb_42, "}")
	}
	strings.write_string(&sb_42, "]}")
	save_str(out_dir, "RAW-E42-INHIBITION.json", strings.to_string(sb_42))
	fmt.printfln("E41_E42_OK")

	// ── 4. E43 METABOLISM: Dense 14-cap x 4-allocator phase diagram! ──
	caps := [14]i32{25, 50, 75, 100, 125, 150, 175, 200, 250, 300, 400, 600, 800, 1200}
	mm_list := [4]lc.Metab_Mode{.Hard_Cap_Fixed, .Reserve_Allocator, .Volatility_Pacer, .Random_Allocator}
	mm_names := [4]string{"HARD_FIXED", "RESERVE_ALLOC", "VOLAT_PACER", "RANDOM_ALLOC"}
	sb_43 := strings.builder_make(); defer strings.builder_destroy(&sb_43)
	strings.write_string(&sb_43, `{"schema":"PANTHEON-LACEY-A003-METAB-RAW-V01","grid":[`)
	first_43 := true
	for cp in caps {
		ms := [4]lc.Spec_V3{}
		for mi in 0 ..< 4 {
			ms[mi] = lc.Spec_V3{id=u32(mi), mask=hm_m, topo=.Homeostatic_Net, thaw_thresh=3, perm_mode=2, metab_mode=mm_list[mi], metabol_cap=cp, inh_mode=.Combined_All, probation_t=8, refract_t=8}
		}
		mo := make([]lc.Metrics_V3, 4)
		_, epm, tkm := run_par(ms[:], unseen, 70_000_001, 64, mo, 4)
		tot_ep += epm; tot_tk += tkm
		for mi in 0 ..< 4 {
			if !first_43 { strings.write_string(&sb_43, ",") }; first_43 = false
			fmt.sbprintf(&sb_43, `{{"cap":{},"mode":"{}","cv":`, cp, mm_names[mi]); w_m3(&sb_43, &mo[mi]); strings.write_string(&sb_43, "}")
		}
		delete(mo)
	}
	strings.write_string(&sb_43, "]}")
	save_str(out_dir, "RAW-E43-METABOLISM.json", strings.to_string(sb_43))
	fmt.printfln("E43_OK")

	// ── 5. E44 ISOMERISM + E30 DUAL-SPACE ATTACK! ──
	e30_envs := [4]lc.Env_Genome{all_envs[30], all_envs[6], all_envs[10], all_envs[34]}
	e44_sp := [6]lc.Spec_V3{
		{id=0, name="STD_ROW_HAMMING",  mask=grand_m, topo=.Conditional,    thaw_thresh=3, perm_mode=2, dual_op=.Off},
		{id=1, name="DUAL_OP_SEARCH",   mask=grand_m, topo=.Conditional,    thaw_thresh=3, perm_mode=2, dual_op=.Dual_Op_Search},
		{id=2, name="DUAL_OP_PLUS_ENZ", mask=hm_m,    topo=.Homeostatic_Net,thaw_thresh=3, perm_mode=2, dual_op=.Dual_Op_Search, enz_mode=.Allosteric_Full, inh_mode=.Combined_All, probation_t=8, refract_t=8},
		{id=3, name="DUAL_OP_REV_ORD",  mask=grand_m, topo=.Serial_Rev,     thaw_thresh=3, perm_mode=2, dual_op=.Dual_Op_Search},
		{id=4, name="CTRL_LOCAL_T2",    mask=lc.EL_LOCAL_THAW, ctrl=.Local_T2},
		{id=5, name="ORACLE_GRAN",      ctrl=.Oracle_Granularity},
	}
	sb_44 := strings.builder_make(); defer strings.builder_destroy(&sb_44)
	strings.write_string(&sb_44, `{"schema":"PANTHEON-LACEY-A003-E44-RAW-V01","matrix":[`)
	first_44 := true
	for i in 0 ..< len(e44_sp) {
		for e in e30_envs {
			acc: lc.Metrics_V3; acc.behav_hash = 0xcbf29ce484222325
			for s in 0 ..< 64 {
				r := lc.eval_v3(&e44_sp[i], e, 75_000_001 + u64(s) * 197)
				lc.add_m3(&acc, &r); tot_ep += 1; tot_tk += e.n_ticks
			}
			if !first_44 { strings.write_string(&sb_44, ",") }; first_44 = false
			fmt.sbprintf(&sb_44, `{{"spec":"{}","env":"{}","cv":`, e44_sp[i].name, e.family); w_m3(&sb_44, &acc); strings.write_string(&sb_44, "}")
		}
	}
	strings.write_string(&sb_44, "]}")
	save_str(out_dir, "RAW-E44-ISOMERISM.json", strings.to_string(sb_44))
	fmt.printfln("E44_OK")

	// ── 6. E45 KINETICS (prospective prediction validation on E03 row shift & E08 global!) ──
	sb_45 := strings.builder_make(); defer strings.builder_destroy(&sb_45)
	strings.write_string(&sb_45, `{"schema":"PANTHEON-LACEY-A003-KINETICS-RAW-V01","points":[`)
	first_45 := true
	kin_envs := [2]lc.Env_Genome{all_envs[3], all_envs[8]} // p=1/8 row, p=1 global!
	for e in kin_envs {
		for th in ([6]i32{1, 2, 3, 4, 5, 6}) {
			c_kind := lc.Ctrl_Kind.Local_T1 if th == 1 else (lc.Ctrl_Kind.Local_T2 if th == 2 else (lc.Ctrl_Kind.Local_T3 if th == 3 else lc.Ctrl_Kind.None))
			sp := lc.Spec_V3{id=u32(th), mask=lc.EL_LOCAL_THAW, topo=.Serial_Rev, ctrl=c_kind, thaw_thresh=th}
			acc: lc.Metrics_V3
			for s in 0 ..< 256 {
				r := lc.eval_v3(&sp, e, 80_000_001 + u64(s) * 263)
				lc.add_m3(&acc, &r); tot_ep += 1; tot_tk += e.n_ticks
			}
			if !first_45 { strings.write_string(&sb_45, ",") }; first_45 = false
			fmt.sbprintf(&sb_45, `{{"env":"{}","th":{},"seeds":256,"acq_lat_sum":{},"err_post":{},"fm":{}}}`, e.family, th, acc.acq_lat, acc.err_post, acc.fm)
		}
	}
	strings.write_string(&sb_45, "]}")
	save_str(out_dir, "RAW-E45-KINETICS.json", strings.to_string(sb_45))

	// ── 7. Terminal Sealed Qualification (TERM: 2,048 unseen seeds, ALL 13 required controls + champions!) ──
	best_s_sp := cands[bi_s]; best_s_sp.name = "BEST_A003_1M_SEARCH"
	term_sp := [16]lc.Spec_V3{
		{id=0,  name="CTRL_FROZEN",          ctrl=.Frozen},
		{id=1,  name="CTRL_FULL_RELEARN",    ctrl=.Full_Relearn},
		{id=2,  name="CTRL_LOCAL_T1",        mask=lc.EL_LOCAL_THAW, ctrl=.Local_T1},
		{id=3,  name="CTRL_LOCAL_T2",        mask=lc.EL_LOCAL_THAW, ctrl=.Local_T2},
		{id=4,  name="CTRL_LOCAL_T3",        mask=lc.EL_LOCAL_THAW, ctrl=.Local_T3},
		{id=5,  name="CTRL_BERNOULLI_CUSUM", ctrl=.Bernoulli_Cusum_Conv},
		{id=6,  name="A001_META_LOCKED",     mask=meta_m, topo=.Conditional, thaw_thresh=3, perm_mode=0},
		{id=7,  name="A002_META_UNLOCK",     mask=meta_m, topo=.Conditional, thaw_thresh=3, perm_mode=1},
		{id=8,  name="A002_G8_SHELTER_HM",   mask=hm_m,   topo=.Homeostatic_Net, thaw_thresh=3, perm_mode=2, homeo_target=1200},
		{id=9,  name="A002_BEST_SEARCH",     mask=3344,   topo=.Dynamic_Isomer, thaw_thresh=4, perm_mode=2},
		{id=10, name="CTRL_UNGATED_NET",     mask=hm_m,   topo=.Conditional, ctrl=.Ungated_Network, thaw_thresh=3, perm_mode=2},
		{id=11, name="CTRL_FIXED_REG",       mask=hm_m,   topo=.Conditional, ctrl=.Fixed_Regulator, thaw_thresh=3, perm_mode=2},
		{id=12, name="CTRL_RAND_REG",        mask=hm_m,   topo=.Conditional, ctrl=.Random_Regulator, thaw_thresh=3, perm_mode=2},
		{id=13, name="A003_ENZYME_INH_RES",  mask=hm_m,   topo=.Homeostatic_Net, thaw_thresh=3, perm_mode=2, enz_mode=.Allosteric_Full, inh_mode=.Combined_All, probation_t=8, refract_t=8, homeo_target=1200},
		{id=14, name="A003_ENZYME_DUAL_E30", mask=hm_m,   topo=.Homeostatic_Net, thaw_thresh=3, perm_mode=2, enz_mode=.Allosteric_Full, inh_mode=.Combined_All, probation_t=8, refract_t=8, dual_op=.Dual_Op_Search, homeo_target=1200},
		best_s_sp,
	}
	term_out := make([]lc.Metrics_V3, 16); defer delete(term_out)
	ns_tm, ep_tm, tk_tm := run_par(term_sp[:], unseen, 50_000_001, 2048, term_out, best_nt)
	tot_ep += ep_tm; tot_tk += tk_tm
	sb_tm := strings.builder_make(); defer strings.builder_destroy(&sb_tm)
	fmt.sbprintf(&sb_tm, `{{"schema":"PANTHEON-LACEY-A003-TERM-RAW-V01","seeds":2048,"episodes":{},"ticks":{},"wall_ms":{},"search_1m":{{"cands":{},"expl":{},"eps":{},"ticks":{},"ms":{},"best_s_mask":{},"best_s_topo":"{}","best_s_enz":"{}","best_s_inh":"{}","best_s_score":{},"best_e_score":{}}},"results":[`,
		ep_tm, tk_tm, ns_tm/1_000_000, N_C, N_EX, ep_s, tk_s, ns_s/1_000_000,
		cands[bi_s].mask, cands[bi_s].topo, cands[bi_s].enz_mode, cands[bi_s].inh_mode, bs_s, bs_e)
	for i in 0 ..< 16 {
		if i > 0 { strings.write_string(&sb_tm, ",") }
		fmt.sbprintf(&sb_tm, `{{"name":"{}","cv":`, term_sp[i].name); w_m3(&sb_tm, &term_out[i]); strings.write_string(&sb_tm, "}")
	}
	strings.write_string(&sb_tm, "]}")
	save_str(out_dir, "RAW-TERM-2048.json", strings.to_string(sb_tm))
	fmt.printfln("TERM_2048_OK eps=%d ticks=%d ms=%d", ep_tm, tk_tm, ns_tm/1_000_000)

	// ── 8. E46 IMMORTALITY: 1M (8s), 10M (4s), 100M (2s), and 1B (1s x 4 core = 4 BILLION ticks!) ──
	lt_sp := [6]lc.Spec_V3{
		{id=0, name="CTRL_LOCAL_T2",        mask=lc.EL_LOCAL_THAW, ctrl=.Local_T2},
		{id=1, name="A001_META_LOCKED",     mask=meta_m, topo=.Conditional, thaw_thresh=3, perm_mode=0},
		{id=2, name="A002_META_UNLOCK",     mask=meta_m, topo=.Conditional, thaw_thresh=3, perm_mode=1},
		{id=3, name="A002_G8_SHELTER_HM",   mask=hm_m,   topo=.Homeostatic_Net, thaw_thresh=3, perm_mode=2, homeo_target=1200},
		{id=4, name="A003_ENZYME_INH_RES",  mask=hm_m,   topo=.Homeostatic_Net, thaw_thresh=3, perm_mode=2, enz_mode=.Allosteric_Full, inh_mode=.Combined_All, probation_t=8, refract_t=8, homeo_target=1200},
		{id=5, name="CONV_BERNOULLI_CUSUM", ctrl=.Bernoulli_Cusum_Conv},
	}
	sb_lt := strings.builder_make(); defer strings.builder_destroy(&sb_lt)
	strings.write_string(&sb_lt, `{"schema":"PANTHEON-LACEY-A003-IMMORTALITY-RAW-V01","runs":[`)
	first_lt := true
	horizons := [3]i64{1_000_000, 10_000_000, 100_000_000}
	h_seeds  := [3]int{8, 4, 2}
	h_per    := [3]i64{2_000, 20_000, 200_000}
	hundred_m_ns: i64 = 0
	for hi in 0 ..< 3 {
		he := lc.make_env(.E28_Long_MultiShift, horizons[hi]); he.shift_period = h_per[hi]
		lo := make([]lc.Metrics_V3, 6)
		ns_l, ep_l, tk_l := run_par(lt_sp[:], []lc.Env_Genome{he}, 90_000_001, h_seeds[hi], lo, 6)
		tot_ep += ep_l; tot_tk += tk_l
		if hi == 2 { hundred_m_ns = ns_l }
		for i in 0 ..< 6 {
			if !first_lt { strings.write_string(&sb_lt, ",") }; first_lt = false
			fmt.sbprintf(&sb_lt, `{{"horizon":{},"seeds":{},"name":"{}","wall_ms":{},"cv":`, horizons[hi], h_seeds[hi], lt_sp[i].name, ns_l/1_000_000)
			w_m3(&sb_lt, &lo[i]); strings.write_string(&sb_lt, "}")
		}
		delete(lo)
		fmt.printfln("IMMORTALITY h=%d seeds=%d ticks=%d ms=%d", horizons[hi], h_seeds[hi], tk_l, ns_l/1_000_000)
	}
	// Run 1 BILLION (10^9) ticks across 4 core mechanisms if 100M took <= 15 s!
	ran_1b := false
	if hundred_m_ns <= 15_000_000_000 {
		sp1b := [4]lc.Spec_V3{lt_sp[0], lt_sp[1], lt_sp[3], lt_sp[4]}
		e1b := lc.make_env(.E28_Long_MultiShift, 1_000_000_000); e1b.shift_period = 2_000_000
		o1b := make([]lc.Metrics_V3, 4)
		ns_1b, ep_1b, tk_1b := run_par(sp1b[:], []lc.Env_Genome{e1b}, 95_000_001, 1, o1b, 4)
		tot_ep += ep_1b; tot_tk += tk_1b; ran_1b = true
		for i in 0 ..< 4 {
			if !first_lt { strings.write_string(&sb_lt, ",") }; first_lt = false
			fmt.sbprintf(&sb_lt, `{{"horizon":1000000000,"seeds":1,"name":"{}","wall_ms":{},"cv":`, sp1b[i].name, ns_1b/1_000_000)
			w_m3(&sb_lt, &o1b[i]); strings.write_string(&sb_lt, "}")
		}
		delete(o1b)
		fmt.printfln("IMMORTALITY_1B_COMPLETE ticks=%d ms=%d", tk_1b, ns_1b/1_000_000)
	}
	fmt.sbprintf(&sb_lt, `],"ran_1b_ticks":{}}}`, "true" if ran_1b else "false")
	save_str(out_dir, "RAW-E46-IMMORTALITY.json", strings.to_string(sb_lt))

	tot_ns := time.duration_nanoseconds(time.since(t_start))
	sb_mt := strings.builder_make(); defer strings.builder_destroy(&sb_mt)
	fmt.sbprintf(&sb_mt,
		`{{"schema":"PANTHEON-LACEY-A003-NATIVE-META-V01","donors_live_11_of_11":{},"selected_workers":{},"determinism_all_t":{},"ran_1b_ticks":{},"total_episodes":{},"total_ticks":{},"total_wall_ms":{},"unavailable_elements":["ACULEUS","CRYOSTASIS"]}}`,
		"true" if ok11 else "false", best_nt, "true" if det_ok else "false", "true" if ran_1b else "false", tot_ep, tot_tk, tot_ns/1_000_000)
	save_str(out_dir, "NATIVE-RUN-META.json", strings.to_string(sb_mt))
	fmt.printfln("A003_ALL_DONE episodes=%d ticks=%d wall_ms=%d", tot_ep, tot_tk, tot_ns/1_000_000)
}
