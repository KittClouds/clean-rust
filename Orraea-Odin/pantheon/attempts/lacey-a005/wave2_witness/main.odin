package main

import "core:fmt"
import "core:os"
import "core:strings"
import "core:thread"
import "core:time"
import lc "../src"

// ============================================================================
// PANTHEON-LACEY-a005 · E61 WITNESS Dedicated Lifetime Runner
// Runs BOTH:
//   - fixed_500:  shift_period scaled with H so ~500 shifts total (controls!)
//   - prop_2000:  shift_period = 2,000 CONSTANT across 1M..1B (proportional rate!)
// Plus novel late-life shift (0.85*H) and extended dormancy [0.40*H, 0.45*H).
// Tracks FULL err_cum_all, err_post, err_early, err_late, err_novel_late,
// separate prop/spec/auth/rev/disc/false_auth, actual donor_calls, shifts_seen,
// persist/temp/growth/total state, overflow_flags, and min/max per history!
// Checkpoints JSON after every horizon+regime. Zero-float, zero-do!
// ============================================================================

Job :: struct { sp: ^lc.Spec_V5, e: lc.Env_Genome, seed: u64, res: lc.Metrics_V5, pend: bool }
W_AE :: struct { jobs: []Job, lo, hi: int }
wae_proc :: proc(t: ^thread.Thread) {
	w := (^W_AE)(t.data)
	for i in w.lo ..< w.hi {
		st: lc.Engine_State
		lc.engine_init(&st, w.jobs[i].sp, w.jobs[i].e, w.jobs[i].seed)
		lc.engine_run_range(&st, w.jobs[i].sp, w.jobs[i].e.n_ticks)
		w.jobs[i].res = st.mv
		w.jobs[i].pend = st.mslot.active
	}
}

run_jobs :: proc(jobs: []Job, nt: int) -> i64 {
	t0 := time.now()
	n_th := clamp(nt, 1, 12); if n_th > len(jobs) { n_th = max(len(jobs), 1) }
	bs := make([]W_AE, n_th); ts := make([]^thread.Thread, n_th); defer delete(bs); defer delete(ts)
	chunk := (len(jobs) + n_th - 1) / n_th; act := 0
	for k in 0 ..< n_th {
		lo := k * chunk; hi := min(lo + chunk, len(jobs)); if lo >= hi { break }
		bs[k] = W_AE{jobs=jobs, lo=lo, hi=hi}
		th := thread.create(wae_proc); th.data = &bs[k]; ts[k] = th; thread.start(th); act += 1
	}
	for k in 0 ..< act { thread.join(ts[k]); thread.destroy(ts[k]) }
	return time.duration_nanoseconds(time.since(t0)) / 1_000_000
}

main :: proc() {
	out_dir := `C:\orraea-odin-target\pantheon\runs\lacey-a005`
	t_all := time.now()
	meta_m  := lc.EL_PRISMATIC | lc.EL_NOESIS | lc.EL_FERRYMAN | lc.EL_LOCAL_THAW
	grand_m := meta_m | lc.EL_SYZYGY | lc.EL_YGGDRASIL | lc.EL_PALINDROMIA | lc.EL_AETHER
	hm_m    := grand_m | lc.EL_HOMEOSTASIS

	specs := [4]lc.Spec_V5{
		{id=0, name="CTRL_LOCAL_T2",       mask=lc.EL_LOCAL_THAW, ctrl=.Local_T2},
		{id=1, name="A002_G8_SHELTER_HM",  mask=hm_m, topo=.Homeostatic_Net, thaw_thresh=3, corr_mode=2, perm_m=.Direct_Auth, homeo_target=1200},
		{id=2, name="A003_ENZYME_INH_RES", mask=hm_m, topo=.Homeostatic_Net, thaw_thresh=3, corr_mode=2, perm_m=.Write_Rollback, use_a003_inh=true, homeo_target=1200},
		{id=3, name="A005_SELECTIVE_PERM", mask=hm_m, topo=.Homeostatic_Net, thaw_thresh=3, corr_mode=2, perm_m=.Selective_Perm, use_a003_inh=true, commit_ttl=16, commit_need=2, homeo_target=1200},
	}

	sb := strings.builder_make(); defer strings.builder_destroy(&sb)
	strings.write_string(&sb, `{"schema":"PANTHEON-LACEY-A005-E61-WITNESS-RAW-V01","runs":[`)
	horizons := [4]i64{1_000_000, 10_000_000, 100_000_000, 1_000_000_000}
	h_hist   := [4]int{128, 64, 16, 4}
	h_fix_p  := [4]i64{2_000, 20_000, 200_000, 2_000_000}

	tot_tk: i64 = 0; tot_ep: i64 = 0; first := true
	for hi in 0 ..< 4 {
		H := horizons[hi]; NH := h_hist[hi]
		// At 1M, fixed_500 == prop_2000 (both period=2000); still emit explicit regime tags!
		regimes := [2]string{"fixed_500", "prop_2000"}
		periods := [2]i64{h_fix_p[hi], 2_000}
		n_reg := 1 if hi == 0 else 2
		for ri in 0 ..< n_reg {
			e := lc.make_env(.E28_Long_MultiShift, H)
			e.shift_period = periods[ri]
			e.novel_tick   = (H * 85) / 100
			e.dormant_lo   = (H * 40) / 100
			e.dormant_hi   = (H * 45) / 100
			NM := 4
			jobs := make([]Job, NH * NM)
			for s in 0 ..< NH {
				for mi in 0 ..< NM {
					jobs[s*NM + mi] = Job{sp=&specs[mi], e=e, seed=950_000_001 + u64(hi)*100_000 + u64(ri)*10_000 + u64(s)*0x9E37_79B9}
				}
			}
			ms := run_jobs(jobs, 12)
			tot_ep += i64(len(jobs)); tot_tk += i64(len(jobs)) * H
			if !first { strings.write_string(&sb, ",") }; first = false
			fmt.sbprintf(&sb, `{{"horizon":{},"regime":"{}","shift_period":{},"histories":{},"wall_ms":{},"mechs":[`, H, regimes[ri], periods[ri], NH, ms)
			for mi in 0 ..< NM {
				acc: lc.Metrics_V5; min_e := max(i64); max_e: i64 = 0; min_c := max(i64); max_c: i64 = 0; pend_n: i64 = 0
				for s in 0 ..< NH {
					r := &jobs[s*NM + mi].res
					lc.add_m5(&acc, r)
					if r.err_post < min_e { min_e = r.err_post }
					if r.err_post > max_e { max_e = r.err_post }
					if r.err_cum_all < min_c { min_c = r.err_cum_all }
					if r.err_cum_all > max_c { max_c = r.err_cum_all }
					if jobs[s*NM + mi].pend { pend_n += 1 }
				}
				if mi > 0 { strings.write_string(&sb, ",") }
				fmt.sbprintf(&sb,
					`{{"name":"{}","err_post_sum":{},"err_post_min":{},"err_post_max":{},"err_cum_sum":{},"err_cum_min":{},"err_cum_max":{},"err_early":{},"err_late":{},"err_novel":{},"prop":{},"spec":{},"auth":{},"rev":{},"disc":{},"false_auth":{},"true_auth":{},"tr":{},"ulk":{},"rec":{},"reop":{},"shifts_seen":{},"d_calls":{},"pers_b":{},"tmp_b":{},"growth_b":{},"tot_b":{},"ov":{},"pend_n":{}}}`,
					specs[mi].name, acc.err_post, min_e, max_e, acc.err_cum_all, min_c, max_c,
					acc.err_early, acc.err_late, acc.err_novel_late,
					acc.proposed_mods, acc.speculative_mods, acc.auth_mods, acc.reverted_mods, acc.discarded_props,
					acc.false_auth_mods, acc.true_auth_mods, acc.transports, acc.perm_unlocks, acc.recalls, acc.reopens,
					acc.shifts_seen, acc.donor_calls, acc.persist_state_b, acc.temp_state_b, acc.repr_growth_b, acc.total_state_b,
					acc.overflow_flags, pend_n)
			}
			strings.write_string(&sb, "]}")
			delete(jobs)
			fmt.printfln("WITNESS H=%d regime=%s histories=%d wall_ms=%d", H, regimes[ri], NH, ms)
			ckpt := fmt.tprintf("%s\\RAW-E61-CKPT.json", out_dir)
			_ = os.write_entire_file(ckpt, transmute([]u8)fmt.tprintf(`{{"completed_horizon":{},"regime":"{}","cum_ticks":{},"wall_ms":{}}}`, H, regimes[ri], tot_tk, ms))
		}
	}
	tot_ms := time.duration_nanoseconds(time.since(t_all)) / 1_000_000
	fmt.sbprintf(&sb, `],"total_episodes":{},"total_ticks":{},"total_wall_ms":{}}}`, tot_ep, tot_tk, tot_ms)
	path := fmt.tprintf("%s\\RAW-E61-WITNESS.json", out_dir)
	if err := os.write_entire_file(path, transmute([]u8)strings.to_string(sb)); err != nil { fmt.eprintfln("err: %v", err); os.exit(1) }
	fmt.printfln("WITNESS_ALL_DONE episodes=%d ticks=%d wall_ms=%d", tot_ep, tot_tk, tot_ms)
}
