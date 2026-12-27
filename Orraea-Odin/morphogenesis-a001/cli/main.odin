package main

// ============================================================================
// MORPH-00A · The Multicellular Observatory CLI Runner (Basecamp I)
//   Executes M00..M07, P0..P6, T0..T7, Scaling N in {4..1024}, PF1..PF5,
//   live unmodified GMN-A001 & CAP Ex-Nihilo probes, and real-state trace
//   export for the Live HTML5 Canvas Observatory.
//
// Authority: proposed · Qualification: HOLD · Review: ai_only_self_audit
// ============================================================================

import "core:fmt"
import "core:os"
import "core:strings"
import "core:time"
import m "../src"

pct_f :: proc(x100: u64) -> f64 {
	return f64(x100) / 100.0
}

main :: proc() {
	out_dir := "C:\\orraea-odin-target\\morphogenesis\\a001\\sealed"
	cohort := "sealed"
	seed_base: u64 = 0x5EA1_0000
	n_seeds := 32
	emit_trace := false

	for i := 1; i < len(os.args); i += 1 {
		arg := os.args[i]
		if arg == "--out" && i + 1 < len(os.args) { out_dir = os.args[i + 1]; i += 1 }
		else if arg == "--cohort" && i + 1 < len(os.args) {
			cohort = os.args[i + 1]; i += 1
			if cohort == "dev" { seed_base = 0x1001_0000; n_seeds = 16 }
			else if cohort == "val" { seed_base = 0x2002_0000; n_seeds = 16 }
			else { seed_base = 0x5EA1_0000; n_seeds = 32 }
		} else if arg == "--trace" { emit_trace = true }
	}
	if !os.exists(out_dir) { _ = os.make_directory_all(out_dir) }

	t0 := time.now()
	w  := new(m.Morph_World); defer free(w)
	w2 := new(m.Morph_World); defer free(w2)
	wb := new(m.Morph_World); defer free(wb)

	sb: strings.Builder
	defer strings.builder_destroy(&sb)
	fmt.sbprintf(&sb, "{{\n  \"campaign\": \"morphogenesis\",\n  \"instrument\": \"MORPH-00A\",\n  \"run_id\": \"morphogenesis-a001\",\n  \"cohort\": \"%s\",\n  \"n_seeds\": %d,\n  \"authority\": \"proposed\",\n  \"qualification\": \"HOLD\",\n", cohort, n_seeds)

	max_cons_err: i64 = 0
	tot_neg_clamps: u64 = 0
	check_cons :: proc(w: ^m.Morph_World, mx: ^i64, nc: ^u64) {
		e := m.morph_conservation_error(w)
		if e > mx^ { mx^ = e }
		nc^ += w.ledger.neg_clamps
	}

	// ---- Live Unmodified Donor Probes (GMN-A001 & CAP Ex-Nihilo) ----
	dp: m.Donor_Probe_Report
	m.run_live_donor_probes(&dp)
	fmt.sbprintf(&sb, "  \"live_donors\": {{\n")
	fmt.sbprintf(&sb, "    \"gmn_a001\": {{\"all_pass\":%v,\"max_lerr\":%d,\"neg_clamps\":%d,\"cap_drifts\":%d,\"b1_pre_rx\":%d,\"b1_pre_scars\":%d,\"b1_failover_rx\":%d,\"b1_healed\":%d,\"b1_post_rx\":%d,\"b2_bypass_ok\":%v,\"b3_2d_ok\":%v,\"b3_3d_ok\":%v,\"b4_crc_refused\":%d,\"b4_noise_fb\":%d}},\n",
		dp.gmn_all_pass, dp.gmn_max_lerr, dp.gmn_neg_clamps, dp.gmn_cap_drifts,
		dp.gmn_b1_pre_rx, dp.gmn_b1_pre_scars, dp.gmn_b1_failover_rx, dp.gmn_b1_healed_edges, dp.gmn_b1_post_rx,
		dp.gmn_b2_bypass_ok, dp.gmn_b3_2d_rehyd_ok, dp.gmn_b3_3d_rehyd_ok, dp.gmn_b4_crc_refused, dp.gmn_b4_noise_fb)
	fmt.sbprintf(&sb, "    \"cap_ex_nihilo\": {{\"cryst_ok\":%v,\"active_atoms\":%d,\"omega_drifts\":%d}}\n  }},\n",
		dp.ex_cryst_ok, dp.ex_active_atoms, dp.ex_omega_drifts)

	// ---- M00 · Constituent Competence (Isolated Baseline, Zero Hidden Roles) ----
	m.morph_world_init(w, 8, .P0_INDEPENDENT, seed_base + 1, 500)
	roles_nonzero := 0
	for i in 0 ..< w.n { if w.cells[i].role_hint != 0 { roles_nonzero += 1 } }
	m.morph_run_pop(w, 128, 0x0F, 64, 24)
	check_cons(w, &max_cons_err, &tot_neg_clamps)
	pc0, pe0, pcm0, ptot0 := m.morph_memory_bytes(w)
	fmt.sbprintf(&sb, "  \"M00_constituent\": {{\"n\":8,\"roles_nonzero\":%d,\"iso_acc_pct\":%.2f,\"exec_e\":%d,\"exec_comm_b\":%d,\"bytes_per_cell\":%d,\"bytes_per_edge\":%d,\"bytes_per_comm_bank\":%d,\"total_bytes\":%d}},\n",
		roles_nonzero, pct_f(m.morph_acc_x100(w)), w.ledger.exec_work_e, w.ledger.exec_comm_bytes, pc0, pe0, pcm0, ptot0)

	// ---- M01 · Birth of Association (P0..P6, useful vs spurious, interruption, reversal) ----
	fmt.sbprintf(&sb, "  \"M01_association\": [\n")
	for pi in 0 ..< 7 {
		pop := m.Population_Kind(pi)
		s_acc, s_ku, s_ks, s_f1, s_rev_ku, s_int_ku, s_exec_e, s_dev_e, s_comm_e, s_dev_b: u64
		s_dexec: u64
		s_local: u64
		for si in 0 ..< n_seeds {
			seed := seed_base + u64(si * 37 + pi * 1009)
			m.morph_world_init(w, 16, pop, seed, 600)
			m.morph_run_pop(w, 160, 0x0F, 64, 24)
			check_cons(w, &max_cons_err, &tot_neg_clamps)
			s_acc += m.morph_acc_x100(w)
			s_ku += u64(m.morph_mean_k_by_kind(w, 1))
			s_ks += u64(m.morph_mean_k_by_kind(w, 2))
			s_f1 += m.morph_boundary_f1_x100(w)
			s_exec_e += u64(w.ledger.exec_work_e)
			s_comm_e += u64(w.ledger.exec_comm_e)
			s_dev_e  += u64(w.ledger.dev_perm_e + w.ledger.dev_comm_e + w.ledger.dev_struct_e)
			s_dev_b  += w.ledger.dev_comm_bytes
			s_dexec  += w.ledger.exec_intervene
			s_local  += w.ledger.local_events

			// Interruption (24 ticks zero-coop) -> return check on P4/P2
			w2^ = w^
			m.morph_run_pop(w2, 24, 0x00, 64, 24)
			s_int_ku += u64(m.morph_mean_k_by_kind(w2, 1))
			check_cons(w2, &max_cons_err, &tot_neg_clamps)

			// Reversal test: formerly useful links turn harmful!
			w2^ = w^
			w2.reversed = true
			m.morph_run_pop(w2, 64, 0x0F, 64, 24)
			s_rev_ku += u64(m.morph_mean_k_by_kind(w2, 1))
			check_cons(w2, &max_cons_err, &tot_neg_clamps)
		}
		ns := u64(n_seeds)
		comma := "," if pi < 6 else ""
		fmt.sbprintf(&sb, "    {{\"pop\":\"%s\",\"acc_pct\":%.2f,\"k_useful\":%.2f,\"k_spurious\":%.2f,\"k_interrupt\":%.2f,\"k_reversed\":%.2f,\"boundary_f1_pct\":%.2f,\"exec_e\":%d,\"comm_e\":%d,\"dev_e\":%d,\"dev_comm_b\":%d,\"exec_intervene\":%d,\"local_events\":%d}}%s\n",
			m.POP_NAMES[pi], f64(s_acc)/(f64(ns)*100.0), f64(s_ku)/f64(ns), f64(s_ks)/f64(ns),
			f64(s_int_ku)/f64(ns), f64(s_rev_ku)/f64(ns), f64(s_f1)/(f64(ns)*100.0),
			s_exec_e/ns, s_comm_e/ns, s_dev_e/ns, s_dev_b/ns, s_dexec, s_local, comma)
	}
	fmt.sbprintf(&sb, "  ],\n")

	// ---- MP-06 Fast vs Moderate Permeability Adaptation Interference ----
	s_fast, s_med: u64
	for si in 0 ..< n_seeds {
		seed := seed_base + 5000 + u64(si)
		m.morph_world_init(w, 16, .P4_MORPHOGENESIS, seed, 600)
		w.k_lr = 32; w.k_decay = 16 // Excessively rapid, unstable anatomical churn!
		m.morph_run_pop(w, 128, 0x0F, 80, 12)
		s_fast += m.morph_acc_x100(w)
		check_cons(w, &max_cons_err, &tot_neg_clamps)

		m.morph_world_init(w, 16, .P4_MORPHOGENESIS, seed, 600)
		w.k_lr = 4; w.k_decay = 1 // Moderate stable adaptation!
		m.morph_run_pop(w, 128, 0x0F, 80, 12)
		s_med += m.morph_acc_x100(w)
		check_cons(w, &max_cons_err, &tot_neg_clamps)
	}
	fmt.sbprintf(&sb, "  \"MP06_rate_interference\": {{\"fast_k_lr_acc_pct\":%.2f,\"med_k_lr_acc_pct\":%.2f}},\n",
		f64(s_fast)/(f64(n_seeds)*100.0), f64(s_med)/(f64(n_seeds)*100.0))

	// ---- M02 · Developmental Phase Transitions (Native Integer Hysteresis Sweep) ----
	R1S := [5]i32{32, 96, 160, 224, 320}
	BETAS := [4]i32{16, 32, 48, 64}
	fmt.sbprintf(&sb, "  \"M02_phase_sweep\": [\n")
	m2_i := 0
	for r1 in R1S {
		for bt in BETAS {
			pt := m.run_m02_phase_point(2, r1, bt, 2, 110, 256)
			comma := "," if m2_i + 1 < len(R1S) * len(BETAS) else ""
			fmt.sbprintf(&sb, "    {{\"r1\":%d,\"beta\":%d,\"final_low\":%d,\"final_high\":%d,\"hyst_gap\":%d,\"osc_flips\":%d}}%s\n",
				pt.r1, pt.beta, pt.final_low, pt.final_high, pt.hyst_gap, pt.osc_flips, comma)
			m2_i += 1
		}
	}
	fmt.sbprintf(&sb, "  ],\n")

	// ---- M03 · Natural Size of a Community J(n) = A/n + B*n ----
	M03_CASES := [4][2]u64{{64, 4}, {256, 1}, {512, 2}, {1024, 1}}
	fmt.sbprintf(&sb, "  \"M03_scale_law\": [\n")
	for ci in 0 ..< len(M03_CASES) {
		aw := M03_CASES[ci][0]; bc := M03_CASES[ci][1]
		rs := m.run_m03_scale(64, aw, bc, seed_base + 7000 + u64(ci))
		comma := "," if ci + 1 < len(M03_CASES) else ""
		fmt.sbprintf(&sb, "    {{\"A\":%d,\"B\":%d,\"n_star\":%d,\"j_n1\":%d,\"best_mid_n\":%d,\"j_mid\":%d,\"j_full64\":%d,\"p4_discovered\":%d,\"p4_j\":%d}}%s\n",
			rs.a_work, rs.b_coord, rs.n_star_approx, rs.j_n1, rs.best_mid_n, rs.j_n_mid, rs.j_n_full, rs.p4_discovered, rs.p4_j, comma)
	}
	fmt.sbprintf(&sb, "  ],\n")

	// ---- M04 · Differentiation & Acquired Interdependence (P0 vs P4) ----
	s_p0_spec, s_p4_spec, s_p0_drop, s_p4_drop, s_p0_j, s_p4_j, s_regen_gain: u64
	for si in 0 ..< n_seeds {
		seed := seed_base + 8000 + u64(si)
		// P0 isolated
		m.morph_world_init(w, 16, .P0_INDEPENDENT, seed, 600)
		m.morph_run_pop(w, 160, 0x0F, 72, 24)
		s_p0_spec += m.morph_spec_index_x100(w)
		p0_before := m.morph_acc_x100(w)
		s_p0_j += u64(w.ledger.exec_work_e)
		// Partner removal on P0
		w2^ = w^
		for i := 1; i < w2.n; i += 2 { w2.cells[i].alive = 0 }
		for i in 0 ..< w2.n { w2.cells[i].tasks_ok = 0; w2.cells[i].tasks_tot = 0 }
		m.morph_run_pop(w2, 32, 0x0F, 72, 24)
		p0_after := m.morph_acc_x100(w2)
		s_p0_drop += (p0_before - p0_after) if p0_before > p0_after else 0

		// P4 morphogenesis (identical initial cells, ZERO role labels!)
		m.morph_world_init(w, 16, .P4_MORPHOGENESIS, seed, 600)
		m.morph_run_pop(w, 160, 0x0F, 72, 24)
		s_p4_spec += m.morph_spec_index_x100(w)
		p4_before := m.morph_acc_x100(w)
		s_p4_j += u64(w.ledger.exec_work_e)
		// Partner removal on P4 (measures acquired interdependence!)
		w2^ = w^
		for i := 1; i < w2.n; i += 2 { w2.cells[i].alive = 0 }
		for i in 0 ..< w2.n { w2.cells[i].tasks_ok = 0; w2.cells[i].tasks_tot = 0 }
		m.morph_run_pop(w2, 32, 0x0F, 72, 24)
		p4_after := m.morph_acc_x100(w2)
		s_p4_drop += (p4_before - p4_after) if p4_before > p4_after else 0

		// Measure developmental shadow advantage (dormant_skill - expressed skill mean!)
		sg: u64 = 0
		for i in 0 ..< w.n {
			for ch in 0 ..< m.MORPH_NUM_CH {
				d := w.cells[i].dormant_skill[ch] - w.cells[i].skill[ch]
				if d > 0 { sg += u64(d) }
			}
		}
		s_regen_gain += sg
	}
	ns := u64(n_seeds)
	fmt.sbprintf(&sb, "  \"M04_differentiation\": {{\"p0_spec_idx\":%.2f,\"p4_spec_idx\":%.2f,\"p0_j_exec\":%d,\"p4_j_exec\":%d,\"p0_removal_drop_pp\":%.2f,\"p4_removal_drop_pp\":%.2f,\"dormant_shadow_gap_per_ep\":%.2f}},\n",
		f64(s_p0_spec)/(f64(ns)*100.0), f64(s_p4_spec)/(f64(ns)*100.0), s_p0_j/ns, s_p4_j/ns,
		f64(s_p0_drop)/(f64(ns)*100.0), f64(s_p4_drop)/(f64(ns)*100.0), f64(s_regen_gain)/f64(ns))

	// ---- M05 · Collective Theseus Experiment (T0..T6 + T7 Sham) ----
	fmt.sbprintf(&sb, "  \"M05_theseus\": [\n")
	for ai in 0 ..< 8 {
		arm := m.Theseus_Arm(ai)
		s_imm, s_rec, s_adp, s_rt: u64
		s_cost: i64
		for si in 0 ..< n_seeds {
			seed := seed_base + 9000 + u64(si)
			m.morph_world_init(w, 16, .P4_MORPHOGENESIS, seed, 600)
			m.morph_run_pop(w, 160, 0x0F, 64, 24)
			ar := m.run_m05_theseus_arm(w, w2, arm)
			s_imm += ar.imm_acc_x100
			s_rec += ar.rec_acc_x100
			s_adp += ar.adapt_acc_x100
			s_rt  += u64(ar.recovery_ticks)
			s_cost += ar.reacq_cost_e
			if ar.cons_err > max_cons_err { max_cons_err = ar.cons_err }
		}
		comma := "," if ai < 7 else ""
		fmt.sbprintf(&sb, "    {{\"arm\":\"%s\",\"imm_pct\":%.2f,\"rec_pct\":%.2f,\"adapt_pct\":%.2f,\"rec_ticks\":%.2f,\"reacq_cost_e\":%d}}%s\n",
			m.THESEUS_NAMES[ai], f64(s_imm)/(f64(ns)*100.0), f64(s_rec)/(f64(ns)*100.0),
			f64(s_adp)/(f64(ns)*100.0), f64(s_rt)/f64(ns), s_cost/i64(ns), comma)
	}
	fmt.sbprintf(&sb, "  ],\n")

	// ---- M06 · Homeostasis Without a Throne (Famine -> Link-Cut -> Partition -> Reunion) ----
	m.morph_world_init(w, 16, .P4_MORPHOGENESIS, seed_base + 11001, 600)
	m.morph_run_pop(w, 80, 0x0F, 64, 24)
	acc_pre := m.morph_acc_x100(w)
	w.famine = true; m.morph_run_pop(w, 32, 0x0F, 64, 24); w.famine = false
	acc_fam := m.morph_acc_x100(w)
	w.link_cut = true; m.morph_run_pop(w, 32, 0x0F, 64, 24); w.link_cut = false
	acc_cut := m.morph_acc_x100(w)
	w.partition = true; m.morph_run_pop(w, 32, 0x0F, 64, 24); w.partition = false
	acc_part := m.morph_acc_x100(w)
	m.morph_run_pop(w, 48, 0x0F, 64, 24)
	acc_reun := m.morph_acc_x100(w)
	check_cons(w, &max_cons_err, &tot_neg_clamps)
	d_exec_x10000 := m.morph_udiv(w.ledger.exec_intervene * 10000, max(u64(1), w.ledger.local_events))
	fmt.sbprintf(&sb, "  \"M06_homeostasis\": {{\"pre_pct\":%.2f,\"famine_pct\":%.2f,\"cut_pct\":%.2f,\"partition_pct\":%.2f,\"reunion_pct\":%.2f,\"exec_intervene\":%d,\"local_events\":%d,\"d_exec\":%.6f}},\n",
		pct_f(acc_pre), pct_f(acc_fam), pct_f(acc_cut), pct_f(acc_part), pct_f(acc_reun),
		w.ledger.exec_intervene, w.ledger.local_events, f64(d_exec_x10000)/10000.0)

	// ---- M07 · Discovery of Individuality (REAL Predictive Info + REAL Perturbation!) ----
	fmt.sbprintf(&sb, "  \"M07_individuality\": [\n")
	m7_cases := [4]struct{name: string, ext: bool, pop: m.Population_Kind}{
		{"INDEPENDENT_P0", false, .P0_INDEPENDENT},
		{"EXTERNALLY_SYNC_CLK", true, .P0_INDEPENDENT},
		{"COOPERATIVE_COLONY_P1", false, .P1_FIXED_ANATOMY},
		{"INTERDEPENDENT_P4", false, .P4_MORPHOGENESIS},
	}
	for ci in 0 ..< len(m7_cases) {
		mc := m7_cases[ci]
		rm := m.run_m07_individuality_real(mc.name, mc.ext, mc.pop, seed_base + 12000 + u64(ci), w, wb)
		comma := "," if ci + 1 < len(m7_cases) else ""
		fmt.sbprintf(&sb, "    {{\"case\":\"%s\",\"mi_proxy\":%.3f,\"causal_in\":%.2f,\"causal_out\":%.2f,\"class\":\"%s\"}}%s\n",
			rm.case_name, f64(rm.mi_raw_x1000)/1000.0, pct_f(rm.causal_in_x100), pct_f(rm.causal_out_x100),
			m.IND_CLASS_NAMES[rm.ind_class], comma)
	}
	fmt.sbprintf(&sb, "  ],\n")

	// ---- Scaling Sweep: N in {4, 8, 16, 32, 64, 128, 256, 1024} ----
	SCALES := [8]int{4, 8, 16, 32, 64, 128, 256, 1024}
	fmt.sbprintf(&sb, "  \"scaling\": [\n")
	for si in 0 ..< len(SCALES) {
		sc_n := SCALES[si]
		ts := time.now()
		m.morph_world_init(w, sc_n, .P4_MORPHOGENESIS, seed_base + 15000 + u64(sc_n), 400)
		ticks_sc := 16 if sc_n >= 1024 else 48
		m.morph_run_pop(w, ticks_sc, 0x0F, 64, 24)
		dt_ms := time.duration_milliseconds(time.since(ts))
		ce := m.morph_conservation_error(w)
		if ce > max_cons_err { max_cons_err = ce }
		_, _, _, tot_b := m.morph_memory_bytes(w)
		comma := "," if si + 1 < len(SCALES) else ""
		fmt.sbprintf(&sb, "    {{\"n\":%d,\"ticks\":%d,\"ms\":%.2f,\"acc_pct\":%.2f,\"comms\":%d,\"total_bytes\":%d,\"ops\":%d,\"cons_err\":%d}}%s\n",
			sc_n, ticks_sc, dt_ms, pct_f(m.morph_acc_x100(w)), m.morph_count_communities(w), tot_b, w.ledger.ops_count, ce, comma)
	}
	fmt.sbprintf(&sb, "  ],\n")

	// ---- Planted-Fault Verification Suite (PF1..PF5) ----
	// PF1: Inject +10 energy leak -> conservation watchdog MUST detect != 0!
	m.morph_world_init(w, 8, .P4_MORPHOGENESIS, seed_base + 19001, 400)
	w.cells[0].energy += 10
	pf1_caught := (m.morph_conservation_error(w) == 10)
	// PF2: Direct payload shortcut check (verify msg_in_buf stays 0 under P0!)
	m.morph_world_init(w, 8, .P0_INDEPENDENT, seed_base + 19002, 400)
	m.morph_run_pop(w, 16, 0x0F, 64, 24)
	pf2_sum: i32 = 0
	for i in 0 ..< w.n { for ch in 0 ..< m.MORPH_NUM_CH { pf2_sum += w.cells[i].msg_in_buf[ch] } }
	pf2_ok := (pf2_sum == 0)
	// PF3: External common-cause clock rejected by M07!
	pf3 := m.run_m07_individuality_real("PF3_CLK", true, .P0_INDEPENDENT, seed_base + 19003, w, wb)
	pf3_ok := (pf3.mi_raw_x1000 >= 900 && pf3.ind_class == .NO_IDENTIFIABLE_INDIVIDUAL)
	// PF4: Sham P5 shows ~0 useful-vs-spurious separation!
	m.morph_world_init(w, 16, .P5_SHAM_DEV, seed_base + 19004, 600)
	m.morph_run_pop(w, 128, 0x0F, 64, 24)
	pf4_sep := m.morph_mean_k_by_kind(w, 1) - m.morph_mean_k_by_kind(w, 2)
	pf4_ok := (pf4_sep < 16 && pf4_sep > -16)
	// PF5: Live GMN-A001 rejects 16/16 Byzantine CRC bad packets + 0 noise false births!
	pf5_ok := (dp.gmn_b4_crc_refused == 16 && dp.gmn_b4_noise_fb == 0)
	fmt.sbprintf(&sb, "  \"planted_faults\": {{\"PF1_energy_leak_caught\":%v,\"PF2_p0_zero_leak_inbox\":%v,\"PF3_ext_sync_rejected\":%v,\"PF4_sham_no_sep\":%v,\"PF4_sep\":%d,\"PF5_gmn_crc_and_noise_ok\":%v}},\n",
		pf1_caught, pf2_ok, pf3_ok, pf4_ok, pf4_sep, pf5_ok)

	wall_ms := time.duration_milliseconds(time.since(t0))
	fmt.sbprintf(&sb, "  \"conservation\": {{\"max_cons_err\":%d,\"neg_clamps\":%d,\"elapsed_ms\":%.2f}}\n}}\n",
		max_cons_err, tot_neg_clamps, wall_ms)

	_ = os.write_entire_file(fmt.tprintf("%s\\morph_results.json", out_dir), transmute([]u8)strings.to_string(sb))
	fmt.printf("[MORPH-00A · %s] DONE in %.1f ms | cons_err=%d | GMN=%v | ExN=%v\n",
		cohort, wall_ms, max_cons_err, dp.gmn_all_pass, dp.ex_cryst_ok)

	// ---- Optional Real-State Observatory Trace (ZERO influence on simulation!) ----
	if emit_trace {
		tb: strings.Builder
		defer strings.builder_destroy(&tb)
		m.morph_world_init(w, 16, .P4_MORPHOGENESIS, seed_base + 777, 600)
		fmt.sbprintf(&tb, "{{\"n\":16,\"pop\":\"P4_MORPHOGENESIS\",\"frames\":[\n")
		FRAMES :: 48
		for fi in 0 ..< FRAMES {
			if fi == 24 { w.famine = true }
			if fi == 30 { w.famine = false; w.partition = true }
			if fi == 36 { w.partition = false }
			m.morph_run_pop(w, 4, 0x0F, 64, 24)
			if fi > 0 { fmt.sbprintf(&tb, ",\n") }
			fmt.sbprintf(&tb, "  {{\"t\":%d,\"famine\":%v,\"part\":%v,\"acc\":%.2f,\"comms\":%d,\"cells\":[",
				w.tick, w.famine, w.partition, pct_f(m.morph_acc_x100(w)), m.morph_count_communities(w))
			for i in 0 ..< 16 {
				c := &w.cells[i]
				if i > 0 { fmt.sbprintf(&tb, ",") }
				fmt.sbprintf(&tb, "{{\"id\":%d,\"c\":%d,\"e\":%d,\"s\":[%d,%d,%d,%d],\"k\":[%d,%d,%d,%d]}}",
					c.id, c.comm_id, c.energy, c.skill[0], c.skill[1], c.skill[2], c.skill[3],
					c.k_perm[0], c.k_perm[1], c.k_perm[2], c.k_perm[3])
			}
			fmt.sbprintf(&tb, "]}}")
		}
		fmt.sbprintf(&tb, "\n]}}\n")
		_ = os.write_entire_file(fmt.tprintf("%s\\observatory_trace.json", out_dir), transmute([]u8)strings.to_string(tb))
	}
}
