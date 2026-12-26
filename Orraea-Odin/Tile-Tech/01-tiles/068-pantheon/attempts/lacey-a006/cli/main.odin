package main

import "core:fmt"
import "core:os"
import "core:strings"
import "core:thread"
import "core:time"
import m6 "../src"

OUT_DIR :: `C:\orraea-odin-target\pantheon\runs\lacey-a006`
BASE_MASK :: m6.EL_PRISMATIC | m6.EL_ECHOMANTIA | m6.EL_NOESIS | m6.EL_FERRYMAN | m6.EL_SYZYGY | m6.EL_GLASSWING | m6.EL_CREDIT | m6.EL_PALINDROMIA | m6.EL_YGGDRASIL | m6.EL_AETHER | m6.EL_LOCAL_THAW | m6.EL_HOMEOSTASIS

make_a003_incumbent :: proc "contextless" (id: u32) -> m6.Spec_M6 {
	return m6.Spec_M6{
		id = id, name = "A003_ENZYME_INH_RES", mask = BASE_MASK,
		thaw_thresh = 3, win_len = 24, corr_mode = 2,
		contra_m = .Write_Rollback, soma_m = .Dep_Row_8, cons_m = .C_Fixed_Pipeline,
		use_a003_inh = true, dual_op = true, homeo_target = 1200, queue_cap = 1,
	}
}

make_a005_perm :: proc "contextless" (id: u32) -> m6.Spec_M6 {
	return m6.Spec_M6{
		id = id, name = "A005_SELECTIVE_PERM", mask = BASE_MASK,
		thaw_thresh = 3, win_len = 24, corr_mode = 2,
		contra_m = .Membrana_1Slot, soma_m = .Dep_Row_8, cons_m = .C_Fixed_Pipeline,
		use_a003_inh = true, dual_op = true, homeo_target = 1200,
		need_agree = 2, ttl = 16, allow_dis = 1, queue_cap = 1,
	}
}

make_a006_morphosis :: proc "contextless" (id: u32, cm: m6.Contra_Mode, qcap: i32, need, dis: i32, frg_on, zeta_on, az_on, rx_on: bool, soma: m6.Soma_Mode) -> m6.Spec_M6 {
	msk := BASE_MASK | m6.EL_AXON_TILE
	if frg_on  { msk |= m6.EL_FORAGE }
	if zeta_on { msk |= m6.EL_ZETA_A001 }
	if az_on   { msk |= m6.EL_AZOTH_DERIV }
	if rx_on   { msk |= m6.EL_RX_EQUIV }
	if soma == .Evid_Directed { msk |= m6.EL_EVID_LOCAL }
	return m6.Spec_M6{
		id = id, name = "A006_MORPHOSIS", mask = msk,
		thaw_thresh = 3, win_len = 24, corr_mode = 2,
		contra_m = cm, soma_m = soma, cons_m = .D_Evid_Directed,
		use_a003_inh = true, use_forage = frg_on, use_zeta = zeta_on, use_azoth = az_on, use_rx_equiv = rx_on,
		use_evid_loc = (soma == .Evid_Directed), dual_op = true, homeo_target = 1200,
		need_agree = need, ttl = 16, allow_dis = dis, queue_cap = qcap,
	}
}

fmt_m6 :: proc(sb: ^strings.Builder, name: string, mv: m6.Metrics_M6, comma: string) {
	fmt.sbprintf(sb,
		"    {{\"name\": \"%s\", \"err_post\": %d, \"err_cum_all\": %d, \"err_early\": %d, \"err_late\": %d, \"err_novel_late\": %d, \"ret_ok\": %d, \"ret_tot\": %d, \"proposed\": %d, \"speculative\": %d, \"auth\": %d, \"reverted\": %d, \"discarded\": %d, \"contention_drops\": %d, \"false_auth\": %d, \"true_auth\": %d, \"collat_forget\": %d, \"rev_info_bytes\": %d, \"transports\": %d, \"recalls\": %d, \"donor_calls\": %d, \"donor_ops\": %d, \"adapter_ops\": %d, \"reg_ops\": %d, \"forage_alarms\": %d, \"persist_b\": %d, \"temp_b\": %d, \"growth_b\": %d, \"total_b\": %d, \"ov\": %d, \"bhash\": \"0x%016x\"}}%s\n",
		name, mv.err_post, mv.err_cum_all, mv.err_early, mv.err_late, mv.err_novel_late,
		mv.ret_ok, mv.ret_tot, mv.proposed_mods, mv.speculative_mods, mv.auth_mods,
		mv.reverted_mods, mv.discarded_props, mv.contention_drops, mv.false_auth_mods,
		mv.true_auth_mods, mv.collat_forget, mv.rev_info_bytes, mv.transports, mv.recalls,
		mv.donor_calls, mv.donor_ops, mv.adapter_ops, mv.reg_ops, mv.forage_alarms,
		mv.persist_state_b, mv.temp_state_b, mv.repr_growth_b, mv.total_state_b,
		mv.overflow_flags, mv.behav_hash, comma,
	)
}

// ── Phase 1: M01 DIAGNOSIS (paired-cause worlds, 11 causes x 256 trials x 8 policies) ──
run_m01_diagnosis :: proc(out_path: string) {
	TRIALS :: 256
	pnames := [8]string{"C00_Error_Mag", "C01_Temporal_Accum", "C02_Surprise_Credit", "C03_Glasswing_Local", "C04_Struct_Witness", "C05_Compat_Fiber", "C06_Combined_Evidence", "C07_Oracle_Ref"}
	pols := [8]m6.Diag_Policy{.C00_Error_Mag, .C01_Temporal_Accum, .C02_Surprise_Credit, .C03_Glasswing_Local, .C04_Struct_Witness, .C05_Compat_Fiber, .C06_Combined_Evidence, .C07_Oracle_Ref}

	hits: [8]i64
	false_attr: [8]i64
	obs_cost: [8]i64
	unk_ok: [8]i64
	unk_tot: [8]i64
	rx_match: [8]i64
	per_cause_hit: [8][m6.CAUSE_COUNT]i64

	r := m6.rng_seed(0xD1A6_0006)
	for tr := 0; tr < TRIALS; tr += 1 {
		for ci := 0; ci < m6.CAUSE_COUNT; ci += 1 {
			tc := m6.Cause_Id(ci)
			// Paired-cause construction: ALL causes start with err_mag == 1 at t=0!
			o := m6.Diag_Obs{err_mag = 1, pal_ok = true, perm_cost = 6}
			noise_j := i32(m6.rng_bound(&r, 2))
			switch tc {
			case .Transient_Noise:
				o.win_errs = 1; o.repeat_hits = 0; o.distinct_addrs = 1
			case .Persistent_Shift:
				o.win_errs = 5 + noise_j; o.repeat_hits = 3; o.distinct_addrs = 3; o.forage_alarm = 3
			case .Abrupt_Circuit:
				o.win_errs = 4; o.repeat_hits = 3; o.distinct_addrs = 1 + noise_j; o.forage_alarm = 3
			case .Gradual_Circuit:
				o.win_errs = 3 + noise_j; o.repeat_hits = 1; o.distinct_addrs = 2; o.forage_alarm = 2; o.gradual_slope = 1
			case .Gauge_Transform:
				o.win_errs = 6; o.repeat_hits = 0; o.distinct_addrs = 6; o.perm_cost = 0; o.forage_alarm = 3
			case .Structural_Novelty:
				o.win_errs = 5; o.repeat_hits = 2; o.distinct_addrs = 4; o.anf_max_deg = 4; o.anf_high_terms = 3; o.zeta_novel = true
			case .Recurring_Struct:
				o.win_errs = 5; o.repeat_hits = 1; o.distinct_addrs = 5; o.aether_hit = true
			case .Competing_Interf:
				o.win_errs = 6; o.repeat_hits = 0; o.distinct_addrs = 6; o.forage_alarm = 3
			case .State_Corruption:
				o.win_errs = 4; o.repeat_hits = 2; o.distinct_addrs = 4; o.pal_ok = false
			case .Simult_Compound:
				o.win_errs = 8; o.repeat_hits = 2; o.distinct_addrs = 7; o.perm_cost = 0; o.multi_cause = true; o.forage_alarm = 3
			case .Unknown_Unseen:
				o.win_errs = 5; o.repeat_hits = 0; o.distinct_addrs = 5; o.anf_max_deg = 5; o.unseen_sig = true
			}
			for pi := 0; pi < 8; pi += 1 {
				pred, co := m6.diagnose_cause(pols[pi], o, tc)
				obs_cost[pi] += co
				if tc == .Unknown_Unseen {
					unk_tot[pi] += 1
					if pred == .Unknown_Unseen { unk_ok[pi] += 1 }
				}
				if pred == tc {
					hits[pi] += 1
					per_cause_hit[pi][ci] += 1
				} else {
					false_attr[pi] += 1
				}
				if m6.cause_to_rx(pred) == m6.cause_to_rx(tc) {
					rx_match[pi] += 1
				}
			}
		}
	}

	b: strings.Builder
	strings.builder_init(&b)
	defer strings.builder_destroy(&b)
	tot := TRIALS * m6.CAUSE_COUNT
	fmt.sbprintln(&b, "{")
	fmt.sbprintln(&b, `  "schema": "LACEY-A006-M01-DIAGNOSIS-RAW-V01",`)
	fmt.sbprintf(&b, "  \"total_paired_trials\": %d,\n", tot)
	fmt.sbprintln(&b, `  "policies": [`)
	for pi := 0; pi < 8; pi += 1 {
		comma := "," if pi + 1 < 8 else ""
		fmt.sbprintf(&b, "    {{\"name\": \"%s\", \"cause_hits\": %d, \"false_attr\": %d, \"rx_match\": %d, \"obs_cost\": %d, \"unknown_ok\": %d, \"unknown_tot\": %d, \"per_cause_hits\": [",
			pnames[pi], hits[pi], false_attr[pi], rx_match[pi], obs_cost[pi], unk_ok[pi], unk_tot[pi])
		for ci := 0; ci < m6.CAUSE_COUNT; ci += 1 {
			if ci > 0 { strings.write_string(&b, ", ") }
			fmt.sbprintf(&b, "%d", per_cause_hit[pi][ci])
		}
		fmt.sbprintf(&b, "]}}%s\n", comma)
	}
	fmt.sbprintln(&b, "  ]")
	fmt.sbprintln(&b, "}")
	_ = os.write_entire_file(out_path, b.buf[:])
}

// ── Phase 2: Parallel worker for M07 262,144-candidate search (4,194,304 real-donor eps!) ──
SEARCH_CANDS :: 262144
SEARCH_EPS_PER_CAND :: 16
NUM_THREADS :: 12

Search_Worker :: struct {
	tid:      int,
	lo:       int,
	hi:       int,
	best_err: i64,
	best_id:  u32,
	best_fa:  i64,
	best_mv:  m6.Metrics_M6,
	best_sp:  m6.Spec_M6,
	exp_cnt:  i64,
	tot_eps:  i64,
	donor_c:  i64,
}

build_search_spec :: proc "contextless" (idx: int) -> (sp: m6.Spec_M6, explore: bool) {
	r := m6.rng_seed(u64(idx) * 0x9E37_79B9_7F4A_7C15 + 0xA006_5EA7)
	explore = (idx & 3) == 0 // Exact 25% exploratory allocation!
	cm_list := [5]m6.Contra_Mode{.Write_Rollback, .Membrana_1Slot, .Sparse_Rev_Delta, .Palindromia_Rev, .Bounded_Counterfact}
	cm := cm_list[m6.rng_bound(&r, 5)]
	qcap: i32 = 1 if cm == .Membrana_1Slot else i32(1 + m6.rng_bound(&r, 4))
	need: i32 = i32(1 + m6.rng_bound(&r, 3))
	dis: i32 = i32(1 + m6.rng_bound(&r, 2))
	frg_on := (m6.rng_bound(&r, 2) == 1)
	az_on := (m6.rng_bound(&r, 2) == 1)
	rx_on := (m6.rng_bound(&r, 2) == 1)
	zeta_on := explore && (m6.rng_bound(&r, 4) == 0)
	sp = make_a006_morphosis(u32(idx), cm, qcap, need, dis, frg_on, zeta_on, az_on, rx_on, .Evid_Directed if m6.rng_bound(&r, 2) == 1 else .Dep_Row_8)
	sp.thaw_thresh = i32(2 + m6.rng_bound(&r, 3))
	sp.win_len = i32(12 + m6.rng_bound(&r, 13))
	sp.use_a003_inh = (m6.rng_bound(&r, 4) != 0)
	sp.dual_op = (m6.rng_bound(&r, 2) == 1)
	sp.is_explore = explore
	return
}

search_worker_proc :: proc(t: ^thread.Thread) {
	w := (^Search_Worker)(t.data)
	w.best_err = max(i64)
	envs := [8]m6.Env_Id{
		.E00_Indep_1Bit, .E03_Row_Fiber, .E09_Gauge_Cyclic, .E12_Noise_5pct,
		.E15_ABA_Row, .E20_MultiScale_Row1Bit, .E22_Instrument_2Rows, .E30_Simult_Gauge_Op,
	}
	for idx := w.lo; idx < w.hi; idx += 1 {
		sp, ex := build_search_spec(idx)
		if ex { w.exp_cnt += 1 }
		agg: m6.Metrics_M6
		for ei := 0; ei < 8; ei += 1 {
			g := m6.make_env(envs[ei], 192)
			for si := 0; si < 2; si += 1 {
				mv := m6.eval_m6(&sp, g, u64(0x6000_0000 + ei * 1009 + si * 31))
				m6.add_m6(&agg, &mv)
				w.tot_eps += 1
				w.donor_c += mv.donor_calls
			}
		}
		if agg.err_post < w.best_err || (agg.err_post == w.best_err && agg.false_auth_mods < w.best_fa) {
			w.best_err = agg.err_post
			w.best_fa = agg.false_auth_mods
			w.best_id = sp.id
			w.best_mv = agg
			w.best_sp = sp
		}
	}
}

// ── Phase 3: M08 Terminal worker (65,536 real-donor episodes across 8 unseen held-out envs!) ──
TERM_EPS_TOTAL :: 65536
TERM_CAMS :: 8

Term_Worker :: struct {
	tid:   int,
	lo:    int,
	hi:    int,
	specs: ^[TERM_CAMS]m6.Spec_M6,
	agg:   [TERM_CAMS]m6.Metrics_M6,
}

term_worker_proc :: proc(t: ^thread.Thread) {
	w := (^Term_Worker)(t.data)
	held := [8]m6.Env_Id{
		.E32_Unseen_Gauge_Noise10, .E33_Unseen_Rare_ABA_Op, .E34_Unseen_Op_Local2, .E35_Unseen_Gauge_Drift,
		.E36_Unseen_Burst_Inst, .E37_Unseen_MultiScale3, .E38_Unseen_Deceptive_ABA, .E39_Unseen_Nonlin_Gauge,
	}
	for epi := w.lo; epi < w.hi; epi += 1 {
		ei := epi & 7
		g := m6.make_env(held[ei], 384)
		seed := u64(0x7E20_0000 + epi * 131)
		for ci := 0; ci < TERM_CAMS; ci += 1 {
			mv := m6.eval_m6(&w.specs[ci], g, seed)
			m6.add_m6(&w.agg[ci], &mv)
		}
	}
}

// ── Phase 4: M08 1M / 10M / 100M / 1B Lifetime scaling (fixed & proportional!) ──
Life_Job :: struct {
	name:      string,
	sp:        m6.Spec_M6,
	ticks:     i64,
	prop_mode: bool,
	seed:      u64,
	mv:        m6.Metrics_M6,
	wall_ms:   i64,
}

life_worker_proc :: proc(t: ^thread.Thread) {
	j := (^Life_Job)(t.data)
	t0 := time.now()
	g := m6.make_env(.E28_Long_MultiShift, j.ticks)
	if j.prop_mode {
		g.shift_period = 2000 // Constant period => 500x more shifts at 1B than 1M!
	} else {
		g.shift_period = j.ticks / 500 if j.ticks >= 500 else 10
		if g.shift_period < 200 { g.shift_period = 200 }
	}
	g.novel_tick = (j.ticks * 7) / 10
	g.dormant_lo = (j.ticks * 4) / 10
	g.dormant_hi = (j.ticks * 5) / 10
	j.mv = m6.eval_m6(&j.sp, g, j.seed)
	j.wall_ms = i64(time.duration_milliseconds(time.since(t0)))
}

run_suite_eval :: proc(sp: ^m6.Spec_M6, n_seeds: int, base_seed: u64) -> m6.Metrics_M6 {
	envs := [8]m6.Env_Id{
		.E00_Indep_1Bit, .E03_Row_Fiber, .E09_Gauge_Cyclic, .E12_Noise_5pct,
		.E15_ABA_Row, .E20_MultiScale_Row1Bit, .E22_Instrument_2Rows, .E30_Simult_Gauge_Op,
	}
	agg: m6.Metrics_M6
	for ei := 0; ei < 8; ei += 1 {
		g := m6.make_env(envs[ei], 384)
		for si := 0; si < n_seeds; si += 1 {
			mv := m6.eval_m6(sp, g, base_seed + u64(ei * 997 + si * 37))
			m6.add_m6(&agg, &mv)
		}
	}
	return agg
}

main :: proc() {
	_ = os.make_directory(OUT_DIR)
	t_all := time.now()

	// 0. Verify ALL 18 live frozen Odin donors!
	dok_cnt, dok_all := m6.verify_all_18_donors()
	fmt.printf("DONORS_LIVE=%d/18 ALL_OK=%v\n", dok_cnt, dok_all)
	if !dok_all { os.exit(3) }

	// 1. M01 Diagnosis
	run_m01_diagnosis(OUT_DIR + `\M01-DIAGNOSIS-RAW.json`)
	fmt.println("M01_DIAGNOSIS_OK")

	// 2. M04 Contrafactum (8 modes x 8 envs x 32 seeds = 2,048 real-donor eps!)
	{
		b: strings.Builder; strings.builder_init(&b); defer strings.builder_destroy(&b)
		fmt.sbprintln(&b, "{\n  \"schema\": \"LACEY-A006-M04-CONTRA-RAW-V01\",\n  \"modes\": [")
		mnames := [8]string{"Direct_Auth", "Write_Rollback_A003", "Membrana_1Slot_A005", "Full_State_Copy", "Sparse_Rev_Delta_Q4", "Palindromia_Rev_Q4", "Anamnesis_Recon_Q4", "Bounded_Counterfact_Q4"}
		modes := [8]m6.Contra_Mode{.Direct_Auth, .Write_Rollback, .Membrana_1Slot, .Full_State_Copy, .Sparse_Rev_Delta, .Palindromia_Rev, .Anamnesis_Recon, .Bounded_Counterfact}
		for i := 0; i < 8; i += 1 {
			qcap: i32 = 1 if (i == 2) else (4 if i >= 3 else 1)
			dis: i32 = 1 if (i == 2) else 2
			sp := make_a006_morphosis(u32(100 + i), modes[i], qcap, 2, dis, true, false, true, true, .Evid_Directed)
			mv := run_suite_eval(&sp, 32, 0x4000_0000)
			fmt_m6(&b, mnames[i], mv, "," if i + 1 < 8 else "")
		}
		fmt.sbprintln(&b, "  ]\n}")
		_ = os.write_entire_file(OUT_DIR + `\M04-CONTRA-RAW.json`, b.buf[:])
		fmt.println("M04_CONTRA_OK")
	}

	// 3. M05 Somatic Locality (6 modes x 8 envs x 16 seeds)
	{
		b: strings.Builder; strings.builder_init(&b); defer strings.builder_destroy(&b)
		fmt.sbprintln(&b, "{\n  \"schema\": \"LACEY-A006-M05-SOMA-RAW-V01\",\n  \"modes\": [")
		snames := [6]string{"Global_1", "Chrono_Band", "Contiguous_8", "Random_8", "Dep_Row_8", "Evid_Directed"}
		smodes := [6]m6.Soma_Mode{.Global_1, .Chrono_Band, .Contiguous_8, .Random_8, .Dep_Row_8, .Evid_Directed}
		for i := 0; i < 6; i += 1 {
			sp := make_a006_morphosis(u32(200 + i), .Sparse_Rev_Delta, 4, 2, 2, true, false, true, true, smodes[i])
			mv := run_suite_eval(&sp, 16, 0x5000_0000)
			fmt_m6(&b, snames[i], mv, "," if i + 1 < 6 else "")
		}
		fmt.sbprintln(&b, "  ]\n}")
		_ = os.write_entire_file(OUT_DIR + `\M05-SOMA-RAW.json`, b.buf[:])
		fmt.println("M05_SOMA_OK")
	}

	// 4. M06 CONSILIUM (A..G) & M07 Single/Pair/Triple Reaction Chemistry!
	{
		b: strings.Builder; strings.builder_init(&b); defer strings.builder_destroy(&b)
		fmt.sbprintln(&b, "{\n  \"schema\": \"LACEY-A006-M06-M07-RAW-V01\",\n  \"consilium\": [")
		c_specs := [7]m6.Spec_M6{
			m6.Spec_M6{id=1, name="A_Central_Script", mask=BASE_MASK, thaw_thresh=3, win_len=24, corr_mode=2, contra_m=.Write_Rollback, soma_m=.Dep_Row_8, cons_m=.A_Central_Script, use_a003_inh=true, dual_op=true, queue_cap=1},
			m6.Spec_M6{id=2, name="B_Single_Best_LocalT2", mask=m6.EL_LOCAL_THAW, ctrl=.Local_T2, thaw_thresh=2, win_len=16, contra_m=.Direct_Auth, soma_m=.Evid_Directed, cons_m=.B_Single_Best, queue_cap=1},
			m6.Spec_M6{id=3, name="C_Fixed_Pipeline_A005", mask=BASE_MASK, thaw_thresh=3, win_len=24, corr_mode=2, contra_m=.Membrana_1Slot, soma_m=.Dep_Row_8, cons_m=.C_Fixed_Pipeline, use_a003_inh=true, dual_op=true, need_agree=2, ttl=16, allow_dis=1, queue_cap=1},
			make_a006_morphosis(4, .Sparse_Rev_Delta, 4, 2, 2, true, false, true, true, .Evid_Directed),
			make_a006_morphosis(5, .Bounded_Counterfact, 4, 2, 2, true, true, true, true, .Evid_Directed),
			m6.Spec_M6{id=6, name="F_Monolith_Match_Cusum", mask=m6.EL_LOCAL_THAW, ctrl=.Bernoulli_Cusum_Conv, thaw_thresh=2, win_len=24, contra_m=.Direct_Auth, soma_m=.Global_1, cons_m=.F_Monolith_Match, queue_cap=1},
			m6.Spec_M6{id=7, name="G_Shuffled_Rand", mask=BASE_MASK, ctrl=.Random_Regulator, thaw_thresh=3, win_len=24, corr_mode=2, contra_m=.Direct_Auth, soma_m=.Random_8, cons_m=.G_Shuffled_Rand, queue_cap=1},
		}
		c_specs[3].name = "D_Evid_Directed_M6"
		c_specs[4].name = "E_Bounded_Coop_Zeta_M6"
		for i := 0; i < 7; i += 1 {
			mv := run_suite_eval(&c_specs[i], 32, 0x6100_0000)
			fmt_m6(&b, c_specs[i].name, mv, "," if i + 1 < 7 else "")
		}
		fmt.sbprintln(&b, "  ],\n  \"reactions\": [")
		rx_specs := [12]m6.Spec_M6{
			m6.Spec_M6{id=1, name="CTRL_FROZEN", mask=0, ctrl=.Frozen, queue_cap=1},
			m6.Spec_M6{id=2, name="CTRL_FULL_RELEARN", mask=0, ctrl=.Full_Relearn, win_len=16, queue_cap=1},
			m6.Spec_M6{id=3, name="CTRL_LOCAL_T1", mask=m6.EL_LOCAL_THAW, ctrl=.Local_T1, queue_cap=1},
			m6.Spec_M6{id=4, name="CTRL_LOCAL_T2", mask=m6.EL_LOCAL_THAW, ctrl=.Local_T2, queue_cap=1},
			m6.Spec_M6{id=5, name="CTRL_LOCAL_T3", mask=m6.EL_LOCAL_THAW, ctrl=.Local_T3, queue_cap=1},
			m6.Spec_M6{id=6, name="R_GW_PLUS_ZETA", mask=m6.EL_GLASSWING|m6.EL_ZETA_A001|m6.EL_LOCAL_THAW, thaw_thresh=2, win_len=24, use_zeta=true, queue_cap=1},
			m6.Spec_M6{id=7, name="R_GW_PLUS_AETHER", mask=m6.EL_GLASSWING|m6.EL_AETHER|m6.EL_LOCAL_THAW, thaw_thresh=2, win_len=24, queue_cap=1},
			m6.Spec_M6{id=8, name="R_ENZYME_PLUS_STRUCT", mask=BASE_MASK|m6.EL_ZETA_A001|m6.EL_AZOTH_DERIV, thaw_thresh=3, win_len=24, corr_mode=2, contra_m=.Write_Rollback, use_a003_inh=true, use_zeta=true, use_azoth=true, dual_op=true, queue_cap=1},
			m6.Spec_M6{id=9, name="R_ENZYME_PLUS_RX_EQUIV", mask=BASE_MASK|m6.EL_RX_EQUIV, thaw_thresh=3, win_len=24, corr_mode=2, contra_m=.Write_Rollback, use_a003_inh=true, use_rx_equiv=true, dual_op=true, queue_cap=1},
			m6.Spec_M6{id=10, name="R_FORAGE_PLUS_SPARSE_Q4", mask=BASE_MASK|m6.EL_FORAGE, thaw_thresh=3, win_len=24, corr_mode=2, contra_m=.Sparse_Rev_Delta, use_a003_inh=true, use_forage=true, dual_op=true, need_agree=2, ttl=16, allow_dis=2, queue_cap=4},
			m6.Spec_M6{id=11, name="R_REV_DELTA_PLUS_EVID_LOC", mask=BASE_MASK|m6.EL_EVID_LOCAL|m6.EL_AXON_TILE, thaw_thresh=3, win_len=24, corr_mode=2, contra_m=.Sparse_Rev_Delta, soma_m=.Evid_Directed, use_a003_inh=true, use_evid_loc=true, dual_op=true, need_agree=2, ttl=16, allow_dis=2, queue_cap=4},
			m6.Spec_M6{id=12, name="R_FULL_MORPHOSIS_Q4", mask=BASE_MASK|m6.EL_FORAGE|m6.EL_AZOTH_DERIV|m6.EL_RX_EQUIV|m6.EL_EVID_LOCAL|m6.EL_AXON_TILE, thaw_thresh=3, win_len=24, corr_mode=2, contra_m=.Sparse_Rev_Delta, soma_m=.Evid_Directed, use_a003_inh=true, use_forage=true, use_azoth=true, use_rx_equiv=true, use_evid_loc=true, dual_op=true, need_agree=2, ttl=16, allow_dis=2, queue_cap=4},
		}
		for i := 0; i < 12; i += 1 {
			mv := run_suite_eval(&rx_specs[i], 32, 0x6200_0000)
			fmt_m6(&b, rx_specs[i].name, mv, "," if i + 1 < 12 else "")
		}
		fmt.sbprintln(&b, "  ]\n}")
		_ = os.write_entire_file(OUT_DIR + `\M06-M07-RAW.json`, b.buf[:])
		fmt.println("M06_M07_OK")
	}

	// 5. M07 262,144-candidate search (4,194,304 real-donor episodes across 12 threads!)
	t_srch := time.now()
	sw: [NUM_THREADS]Search_Worker
	sthr: [NUM_THREADS]^thread.Thread
	chunk := SEARCH_CANDS / NUM_THREADS
	for i := 0; i < NUM_THREADS; i += 1 {
		sw[i].tid = i
		sw[i].lo = i * chunk
		sw[i].hi = SEARCH_CANDS if i + 1 == NUM_THREADS else (i + 1) * chunk
		sthr[i] = thread.create(search_worker_proc)
		sthr[i].data = &sw[i]
		thread.start(sthr[i])
	}
	for i := 0; i < NUM_THREADS; i += 1 { thread.join(sthr[i]); thread.destroy(sthr[i]) }
	srch_ms := i64(time.duration_milliseconds(time.since(t_srch)))
	tot_eps: i64 = 0; exp_cnt: i64 = 0; tot_dc: i64 = 0
	best_w := sw[0]
	for i := 0; i < NUM_THREADS; i += 1 {
		tot_eps += sw[i].tot_eps; exp_cnt += sw[i].exp_cnt; tot_dc += sw[i].donor_c
		if sw[i].best_err < best_w.best_err || (sw[i].best_err == best_w.best_err && sw[i].best_fa < best_w.best_fa) {
			best_w = sw[i]
		}
	}
	fmt.printf("SEARCH_OK cands=%d explore=%d eps=%d donor_calls=%d ms=%d best_id=%d best_err=%d\n",
		SEARCH_CANDS, exp_cnt, tot_eps, tot_dc, srch_ms, best_w.best_id, best_w.best_err)
	{
		b: strings.Builder; strings.builder_init(&b); defer strings.builder_destroy(&b)
		fmt.sbprintf(&b, "{{\n  \"schema\": \"LACEY-A006-SEARCH-RAW-V01\",\n  \"candidates\": %d,\n  \"exploratory_candidates\": %d,\n  \"total_episodes\": %d,\n  \"total_donor_calls\": %d,\n  \"wall_ms\": %d,\n  \"best_id\": %d,\n  \"best_contra_m\": %d,\n  \"best_qcap\": %d,\n  \"best_need\": %d,\n  \"best_allow_dis\": %d,\n  \"best_forage\": %v,\n  \"best_azoth\": %v,\n  \"best_rx_equiv\": %v,\n  \"best_err_post\": %d,\n  \"best_false_auth\": %d\n}}\n",
			SEARCH_CANDS, exp_cnt, tot_eps, tot_dc, srch_ms, best_w.best_id,
			int(best_w.best_sp.contra_m), best_w.best_sp.queue_cap, best_w.best_sp.need_agree, best_w.best_sp.allow_dis,
			best_w.best_sp.use_forage, best_w.best_sp.use_azoth, best_w.best_sp.use_rx_equiv,
			best_w.best_err, best_w.best_fa)
		_ = os.write_entire_file(OUT_DIR + `\SEARCH-RAW.json`, b.buf[:])
	}

	// 6. M08 Terminal confirmation: 65,536 real-donor episodes on unseen held-out regimes E32..E39!
	t_term := time.now()
	tspecs := [TERM_CAMS]m6.Spec_M6{
		m6.Spec_M6{id=1, name="CTRL_LOCAL_T2", mask=m6.EL_LOCAL_THAW, ctrl=.Local_T2, queue_cap=1},
		m6.Spec_M6{id=2, name="CTRL_LOCAL_T3", mask=m6.EL_LOCAL_THAW, ctrl=.Local_T3, queue_cap=1},
		m6.Spec_M6{id=3, name="CTRL_CUSUM_CONV", mask=m6.EL_LOCAL_THAW, ctrl=.Bernoulli_Cusum_Conv, queue_cap=1},
		make_a003_incumbent(4),
		make_a005_perm(5),
		make_a006_morphosis(6, .Sparse_Rev_Delta, 4, 2, 2, true, false, true, true, .Evid_Directed),
		make_a006_morphosis(7, .Bounded_Counterfact, 4, 2, 2, true, false, true, true, .Evid_Directed),
		best_w.best_sp,
	}
	tspecs[5].name = "A006_SPARSE_Q4"
	tspecs[6].name = "A006_BOUNDED_CF_Q4"
	tspecs[7].name = "A006_SEARCH_WINNER"
	tw: [NUM_THREADS]Term_Worker
	tthr: [NUM_THREADS]^thread.Thread
	tchunk := (TERM_EPS_TOTAL / TERM_CAMS) / NUM_THREADS // 8,192 distinct (env, seed) x 8 policies = 65,536 eps!
	for i := 0; i < NUM_THREADS; i += 1 {
		tw[i].tid = i; tw[i].lo = i * tchunk
		tw[i].hi = (TERM_EPS_TOTAL / TERM_CAMS) if i + 1 == NUM_THREADS else (i + 1) * tchunk
		tw[i].specs = &tspecs
		tthr[i] = thread.create(term_worker_proc); tthr[i].data = &tw[i]; thread.start(tthr[i])
	}
	for i := 0; i < NUM_THREADS; i += 1 { thread.join(tthr[i]); thread.destroy(tthr[i]) }
	term_ms := i64(time.duration_milliseconds(time.since(t_term)))
	{
		b: strings.Builder; strings.builder_init(&b); defer strings.builder_destroy(&b)
		fmt.sbprintf(&b, "{{\n  \"schema\": \"LACEY-A006-TERM65K-RAW-V01\",\n  \"total_terminal_episodes\": %d,\n  \"wall_ms\": %d,\n  \"candidates\": [\n", TERM_EPS_TOTAL, term_ms)
		for ci := 0; ci < TERM_CAMS; ci += 1 {
			agg: m6.Metrics_M6
			for ti := 0; ti < NUM_THREADS; ti += 1 { m6.add_m6(&agg, &tw[ti].agg[ci]) }
			fmt_m6(&b, tspecs[ci].name, agg, "," if ci + 1 < TERM_CAMS else "")
		}
		fmt.sbprintln(&b, "  ]\n}")
		_ = os.write_entire_file(OUT_DIR + `\TERM65K-RAW.json`, b.buf[:])
	}
	fmt.printf("TERM_65K_OK ms=%d\n", term_ms)

	// 7. M08 Checkpoint/Restart Exact Replay Check (3-chunk mid-run equivalence!)
	g_ck := m6.make_env(.E28_Long_MultiShift, 50000)
	sp_ck := make_a006_morphosis(900, .Sparse_Rev_Delta, 4, 2, 2, true, false, true, true, .Evid_Directed)
	full_mv := m6.eval_m6(&sp_ck, g_ck, 0xC4EC_0001)
	st_ck: m6.Engine_State_M6
	m6.engine_init_m6(&st_ck, &sp_ck, g_ck, 0xC4EC_0001)
	m6.engine_run_range_m6(&st_ck, &sp_ck, 17000)
	snap := st_ck // Exact value-copy checkpoint!
	m6.engine_run_range_m6(&snap, &sp_ck, 34000)
	snap2 := snap
	m6.engine_run_range_m6(&snap2, &sp_ck, 50000)
	ckpt_eq := (snap2.mv.err_cum_all == full_mv.err_cum_all && snap2.mv.auth_mods == full_mv.auth_mods && snap2.mv.behav_hash == full_mv.behav_hash && snap2.mv.overflow_flags == 0)
	fmt.printf("CKPT_EXACT=%v\n", ckpt_eq)

	// 8. M08 Lifetime Scaling: 1M, 10M, 100M (fixed+prop) and 4x1B (prop_2000!) + 4x1B (fixed!)
	// Run 12 parallel jobs (4x1M, 4x10M, 4x100M prop) -> then 8 parallel 1B jobs (4 prop + 4 fixed)!
	t_life := time.now()
	l_specs := [4]m6.Spec_M6{
		m6.Spec_M6{id=1, name="CTRL_LOCAL_T2", mask=m6.EL_LOCAL_THAW, ctrl=.Local_T2, queue_cap=1},
		make_a003_incumbent(2),
		make_a005_perm(3),
		make_a006_morphosis(4, .Sparse_Rev_Delta, 4, 2, 2, true, false, true, true, .Evid_Directed),
	}
	l_specs[3].name = "A006_SPARSE_Q4"

	b_life: strings.Builder; strings.builder_init(&b_life); defer strings.builder_destroy(&b_life)
	fmt.sbprintf(&b_life, "{{\n  \"schema\": \"LACEY-A006-LIFETIME-RAW-V01\",\n  \"ckpt_3chunk_exact\": %v,\n  \"runs\": [\n", ckpt_eq)

	horizons := [3]i64{1_000_000, 10_000_000, 100_000_000}
	jobs_s: [12]Life_Job
	thr_s: [12]^thread.Thread
	ji := 0
	for hi := 0; hi < 3; hi += 1 {
		for ci := 0; ci < 4; ci += 1 {
			jobs_s[ji] = Life_Job{name = l_specs[ci].name, sp = l_specs[ci], ticks = horizons[hi], prop_mode = true, seed = u64(0xB100_0000 + hi * 100 + ci)}
			thr_s[ji] = thread.create(life_worker_proc); thr_s[ji].data = &jobs_s[ji]; thread.start(thr_s[ji])
			ji += 1
		}
	}
	for i := 0; i < 12; i += 1 { thread.join(thr_s[i]); thread.destroy(thr_s[i]) }
	for i := 0; i < 12; i += 1 {
		j := &jobs_s[i]
		fmt.sbprintf(&b_life, "    {{\"name\": \"%s\", \"ticks\": %d, \"mode\": \"prop_2000\", \"err_cum_all\": %d, \"err_post\": %d, \"err_novel_late\": %d, \"auth\": %d, \"false_auth\": %d, \"reverted\": %d, \"discarded\": %d, \"shifts\": %d, \"persist_b\": %d, \"temp_b\": %d, \"growth_b\": %d, \"total_b\": %d, \"ov\": %d, \"wall_ms\": %d}},\n",
			j.name, j.ticks, j.mv.err_cum_all, j.mv.err_post, j.mv.err_novel_late,
			j.mv.auth_mods, j.mv.false_auth_mods, j.mv.reverted_mods, j.mv.discarded_props,
			j.mv.shifts_seen, j.mv.persist_state_b, j.mv.temp_state_b, j.mv.repr_growth_b, j.mv.total_state_b, j.mv.overflow_flags, j.wall_ms)
	}
	fmt.println("LIFETIME_1M_10M_100M_OK")

	// 8 parallel 1B-tick jobs (4 prop_2000 + 4 fixed_500)!
	jobs_b: [8]Life_Job
	thr_b: [8]^thread.Thread
	for i := 0; i < 4; i += 1 {
		jobs_b[i] = Life_Job{name = l_specs[i].name, sp = l_specs[i], ticks = 1_000_000_000, prop_mode = true, seed = u64(0x1B00_0000 + i)}
		jobs_b[4 + i] = Life_Job{name = l_specs[i].name, sp = l_specs[i], ticks = 1_000_000_000, prop_mode = false, seed = u64(0x1B00_0100 + i)}
	}
	for i := 0; i < 8; i += 1 { thr_b[i] = thread.create(life_worker_proc); thr_b[i].data = &jobs_b[i]; thread.start(thr_b[i]) }
	for i := 0; i < 8; i += 1 { thread.join(thr_b[i]); thread.destroy(thr_b[i]) }
	for i := 0; i < 8; i += 1 {
		j := &jobs_b[i]
		mstr := "prop_2000" if j.prop_mode else "fixed_500"
		comma := "," if i + 1 < 8 else ""
		fmt.sbprintf(&b_life, "    {{\"name\": \"%s\", \"ticks\": %d, \"mode\": \"%s\", \"err_cum_all\": %d, \"err_post\": %d, \"err_novel_late\": %d, \"auth\": %d, \"false_auth\": %d, \"reverted\": %d, \"discarded\": %d, \"shifts\": %d, \"persist_b\": %d, \"temp_b\": %d, \"growth_b\": %d, \"total_b\": %d, \"ov\": %d, \"wall_ms\": %d}}%s\n",
			j.name, j.ticks, mstr, j.mv.err_cum_all, j.mv.err_post, j.mv.err_novel_late,
			j.mv.auth_mods, j.mv.false_auth_mods, j.mv.reverted_mods, j.mv.discarded_props,
			j.mv.shifts_seen, j.mv.persist_state_b, j.mv.temp_state_b, j.mv.repr_growth_b, j.mv.total_state_b, j.mv.overflow_flags, j.wall_ms, comma)
	}
	life_ms := i64(time.duration_milliseconds(time.since(t_life)))
	tot_ms := i64(time.duration_milliseconds(time.since(t_all)))
	fmt.sbprintf(&b_life, "  ],\n  \"life_wall_ms\": %d,\n  \"total_native_wall_ms\": %d\n}}\n", life_ms, tot_ms)
	_ = os.write_entire_file(OUT_DIR + `\LIFETIME-RAW.json`, b_life.buf[:])
	fmt.printf("ALL_A006_NATIVE_DONE life_ms=%d total_ms=%d\n", life_ms, tot_ms)
}
