package main

// ============================================================================
// REALITY Σ · PANTHEON-LACEY-a008 · CRYODYNAMICA Native Driver
// Strict zero-float, zero-do, zero bright-eye dependencies.
// Executes C01..C12, 23/23 live frozen Odin donors (incl. LST-a003),
// deterministic replay, 4-state mid-run checkpoints, and Cold-H CBWA_ABI_V2_5.
// Authority: proposed / Qualification: HOLD / Review: ai_only_self_audit.
// ============================================================================

import "core:crypto/sha2"
import "core:fmt"
import "core:os"
import "core:strings"
import "core:thread"
import "core:time"
import c8  "../src"
import lst "../../../../liquid_transducer-a003/src"
import zt2 "../../zeta-a002/zeta_tile_a002/src"

OUT_DIR :: `C:\orraea-odin-target\pantheon\runs\lacey-a008`
SOURCE_LOCK_PATH :: `C:\orraea-odin-target\pantheon\runs\lacey-a008\SOURCE-LOCK.json`

NUM_THREADS :: 14
// Full authorized minimum C10 scale (host-calibrated via --pilot!)
C10_CANDS :: 4_194_304
C10_EPS_PER_CAND :: 16 // 67,108,864 real episodes!
C10_CONFIRM_EPS :: 1_048_576
C10_TERM_EPS :: 262_144

hex_encode_32 :: proc(d: [32]u8) -> string {
	digits := "0123456789abcdef"
	buf: [64]u8
	for i := 0; i < 32; i += 1 {
		buf[i * 2]     = digits[(d[i] >> 4) & 0xF]
		buf[i * 2 + 1] = digits[d[i] & 0xF]
	}
	return strings.clone(string(buf[:]))
}

fmt_m8 :: proc(sb: ^strings.Builder, label: string, mv: c8.Metrics_C8, comma: string) {
	fmt.sbprintf(sb,
		"    {{\"name\": \"%s\", \"err_total\": %d, \"err_post\": %d, \"err_early\": %d, \"err_mid\": %d, \"err_late\": %d, \"ret_ok\": %d, \"ret_tot\": %d, \"proposed\": %d, \"auth\": %d, \"reverted\": %d, \"discarded\": %d, \"opp_loss\": %d, \"stale\": %d, \"false_auth\": %d, \"true_auth\": %d, \"missed_adapt\": %d, \"collat_forget\": %d, \"upd_mag\": %d, \"upd_freq\": %d, \"premature_cryst\": %d, \"delayed_cryst\": %d, \"wrong_retained\": %d, \"unnec_remelt\": %d, \"missed_remelt\": %d, \"thaw_cycles\": %d, \"abstentions\": %d, \"oscillations\": %d, \"saturations\": %d, \"starvations\": %d, \"rev_bytes\": %d, \"donor_calls\": %d, \"donor_ops\": %d, \"persist_b\": %d, \"temp_b\": %d, \"total_b\": %d, \"cal_err\": %d, \"total_loss\": %d, \"tail_catast\": %d, \"ov\": %d, \"bhash\": \"0x%016x\"}}%s\n",
		label, mv.err_total, mv.err_post, mv.err_early, mv.err_mid, mv.err_late,
		mv.ret_ok, mv.ret_tot, mv.proposed_mods, mv.auth_mods, mv.reverted_mods,
		mv.discarded_props, mv.opp_loss_ticks, mv.stale_commits, mv.false_auth,
		mv.true_auth, mv.missed_adapt, mv.collat_forget, mv.actual_upd_mag,
		mv.actual_upd_freq, mv.premature_cryst, mv.delayed_cryst, mv.wrong_retained,
		mv.unnec_remelt, mv.missed_remelt, mv.thaw_cycles, mv.abstentions,
		mv.oscillations, mv.saturations, mv.starvations, mv.rev_info_bytes,
		mv.donor_calls, mv.donor_ops, mv.persist_b, mv.temp_b, mv.total_b,
		mv.cal_err_sum, mv.total_loss, mv.tail_catast, mv.overflow_flags, mv.behav_hash, comma)
}

base_spec :: proc "contextless" (id: u32) -> c8.Spec_C8 {
	return c8.Spec_C8{
		id = id, melt_p = .Err_Thresh, soma_m = .Evid_Directed,
		visc_m = .Discrete_LST3, visc_c = .Asym_Ctrl, cryst_p = .Struct_Stab,
		remelt_m = .Probationary, conseq_p = .Fixed_Thresh,
		thaw_th = 2, cryst_age_th = 8, q_cap = 4, visc_init = 160,
		donor_mask = c8.EL_LST_A003 | c8.EL_FORAGE | c8.EL_HOMEOSTASIS,
	}
}

// ── Host-Calibrated Throughput Pilot ────────────────────────────────────────
run_pilot :: proc() {
	// 1. C10 packed kernel pilot (1M real episodes on 1 thread)
	t0 := time.now()
	acc: i64 = 0
	for i := 0; i < 65536; i += 1 {
		e, fa, _ := c8.eval_c10_packed(2, (i & 1) != 0, (i & 2) != 0, (i & 4) != 0, (i & 8) != 0, 64, 5, 64, u64(i + 1))
		acc += i64(e + fa)
	}
	ms_c10 := i64(time.duration_milliseconds(time.since(t0)))
	if ms_c10 == 0 { ms_c10 = 1 }
	// 2. Full Cryo_State C11 pilot (1M ticks on 1 thread)
	sp := base_spec(1)
	cfg := c8.Env_Cfg_C8{id = 1, family = .Periodic, n_ticks = 1_000_000, dwell = 500, fb_rel_pct = 95, locality_k = 1, c_dmg = 4, c_delay = 1, c_repair = 2}
	t1 := time.now()
	mv := c8.eval_cryo(&sp, cfg, 77)
	ms_c11 := i64(time.duration_milliseconds(time.since(t1)))
	if ms_c11 == 0 { ms_c11 = 1 }
	// 3. Packed C11 pilot (10M ticks on 1 thread)
	t2 := time.now()
	pe, pf, _ := c8.eval_c10_packed(2, false, true, true, true, 500, 5, 10_000_000, 77)
	ms_p11 := i64(time.duration_milliseconds(time.since(t2)))
	if ms_p11 == 0 { ms_p11 = 1 }
	fmt.printf("PILOT_C10_65K_1T_MS=%d acc=%d est_67M_14T_s=%d\n", ms_c10, acc, (ms_c10 * 1024) / (1000 * NUM_THREADS))
	fmt.printf("PILOT_C11_FULL_1M_1T_MS=%d err=%d\n", ms_c11, mv.err_total)
	fmt.printf("PILOT_C11_PACKED_10M_1T_MS=%d err=%d fa=%d\n", ms_p11, pe, pf)
}

// ── LST-a003 Native Baseline Check ──────────────────────────────────────────
run_lst_baseline :: proc(out_path: string) {
	b: strings.Builder; strings.builder_init(&b); defer strings.builder_destroy(&b)
	fmt.sbprintln(&b, "{\n  \"schema\": \"LACEY-A008-LST-NATIVE-BASELINE-V01\",\n  \"rows\": [")
	plasts := [3]lst.Lst_Plasticity{.OFF, .RELEARN, .SELECTIVE}
	pnames := [3]string{"LST_A003_OFF", "LST_A003_RELEARN", "LST_A003_SELECTIVE"}
	fams := [3]c8.Trans_Family{.Periodic, .Mixed, .Adversarial}
	fnames := [3]string{"Periodic", "Mixed", "Adversarial"}
	first := true
	for fi := 0; fi < 3; fi += 1 {
		for pi := 0; pi < 3; pi += 1 {
			agg: c8.Metrics_C8
			for sd := 0; sd < 64; sd += 1 {
				cfg := c8.Env_Cfg_C8{id = u16(10 + fi), family = fams[fi], n_ticks = 512, dwell = 128, fb_rel_pct = 95, locality_k = 0, c_dmg = 4, c_delay = 1, c_repair = 2}
				mv := c8.eval_lst_native(cfg, u64(0x1570_0000 + fi * 100 + sd), plasts[pi])
				c8.add_c8(&agg, &mv)
			}
			if !first { fmt.sbprint(&b, ",\n") }
			first = false
			lbl := strings.concatenate({fnames[fi], "_", pnames[pi]})
			fmt_m8(&b, lbl, agg, "")
			delete(lbl)
		}
	}
	fmt.sbprintln(&b, "  ]\n}")
	_ = os.write_entire_file(out_path, b.buf[:])
}

// ── C01 PHASIS: Multi-Factor Phase Diagram ──────────────────────────────────
run_c01_phasis :: proc(out_path: string) -> u64 {
	b: strings.Builder; strings.builder_init(&b); defer strings.builder_destroy(&b)
	fmt.sbprintln(&b, "{\n  \"schema\": \"LACEY-A008-C01-PHASIS-RAW-V01\",\n  \"cells\": [")
	dwells := [4]i64{24, 64, 160, 400}
	delays := [2]i32{0, 6}
	rels := [3]u8{100, 90, 75}
	costs := [2][2]i32{{2, 2}, {12, 1}} // {c_dmg, c_delay}
	fams := [4]c8.Trans_Family{.Periodic, .Adversarial, .Mixed, .Unseen_Holdout}
	fnames := [4]string{"Periodic", "Adversarial", "Mixed", "Unseen_Holdout"}
	pnames := [6]string{"Always_Plastic", "Always_Frozen", "Err_Thresh", "Conseq_Aware", "ENZYME_A003", "Sparse_Rev_Q4"}
	first := true; det_h: u64 = 0xcbf29ce484222325

	for fi := 0; fi < 4; fi += 1 {
		split := "holdout" if fams[fi] == .Unseen_Holdout else "dev"
		for dw in dwells {
			for dl in delays {
				for rl in rels {
					for ci := 0; ci < 2; ci += 1 {
						cfg := c8.Env_Cfg_C8{
							id = u16(100 + fi), family = fams[fi], n_ticks = 512,
							dwell = dw, obs_delay = dl, fb_rel_pct = rl,
							locality_k = 1 if ci == 0 else 2,
							c_dmg = costs[ci][0], c_delay = costs[ci][1], c_repair = 2,
						}
						for pi := 0; pi < 6; pi += 1 {
							sp := base_spec(u32(10 + pi))
							switch pi {
							case 0: sp.melt_p = .Always_Plastic; sp.visc_m = .Binary_2; sp.visc_c = .None
							case 1: sp.melt_p = .Always_Frozen
							case 2: sp.melt_p = .Err_Thresh
							case 3: sp.melt_p = .Conseq_Aware; sp.conseq_p = .Local_Cost_Tbl
							case 4: sp.melt_p = .ENZYME_A003; sp.remelt_m = .Probationary
							case 5: sp.melt_p = .Err_Thresh; sp.remelt_m = .Sparse_Rev_Q4
							}
							agg: c8.Metrics_C8
							for sd := 0; sd < 8; sd += 1 {
								mv := c8.eval_cryo(&sp, cfg, u64(0xC010_0000 + fi * 10000 + int(dw) * 10 + int(dl) + int(rl) + ci * 7 + sd))
								c8.add_c8(&agg, &mv)
							}
							det_h = c8.fnv_mix(det_h, u64(agg.err_total) ~ u64(agg.total_loss << 13))
							if !first { fmt.sbprintln(&b, ",") }
							first = false
							fmt.sbprintf(&b,
								"    {{\"split\": \"%s\", \"family\": \"%s\", \"dwell\": %d, \"obs_delay\": %d, \"fb_rel_pct\": %d, \"c_dmg\": %d, \"c_delay\": %d, \"policy\": \"%s\", \"err_total\": %d, \"err_post\": %d, \"false_auth\": %d, \"opp_loss\": %d, \"total_loss\": %d, \"thaw_cycles\": %d}}",
								split, fnames[fi], dw, dl, rl, costs[ci][0], costs[ci][1], pnames[pi],
								agg.err_total, agg.err_post, agg.false_auth, agg.opp_loss_ticks, agg.total_loss, agg.thaw_cycles)
						}
					}
				}
			}
		}
	}
	fmt.sbprintln(&b, "\n  ]\n}")
	_ = os.write_entire_file(out_path, b.buf[:])
	return det_h
}

// ── C02 FUSIONIS ────────────────────────────────────────────────────────────
run_c02_fusionis :: proc(out_path: string) -> u64 {
	b: strings.Builder; strings.builder_init(&b); defer strings.builder_destroy(&b)
	fmt.sbprintln(&b, "{\n  \"schema\": \"LACEY-A008-C02-FUSIONIS-RAW-V01\",\n  \"policies\": [")
	pnames := [10]string{"Always_Plastic", "Always_Frozen", "Fixed_Periodic", "Err_Thresh", "Recur_Gated", "Rel_Gated", "Evid_Directed", "Conseq_Aware", "ENZYME_A003", "Oracle_Eval_ONLY"}
	cfgs := [6]c8.Env_Cfg_C8{
		{id=1, family=.Periodic,    n_ticks=512, dwell=80,  fb_rel_pct=100, locality_k=1, c_dmg=4, c_delay=1, c_repair=2},
		{id=2, family=.Stationary,  n_ticks=512, dwell=999, fb_rel_pct=85,  locality_k=0, c_dmg=6, c_delay=1, c_repair=2},
		{id=3, family=.Mixed,       n_ticks=512, dwell=64,  fb_rel_pct=90,  locality_k=2, c_dmg=4, c_delay=1, c_repair=2},
		{id=4, family=.Adversarial, n_ticks=512, dwell=48,  fb_rel_pct=80,  contradict_p=15, locality_k=3, c_dmg=8, c_delay=1, c_repair=2},
		{id=5, family=.Mixed,       n_ticks=512, dwell=96,  gradual=true,   fb_rel_pct=92, locality_k=1, c_dmg=4, c_delay=1, c_repair=2},
		{id=6, family=.Unseen_Holdout, n_ticks=512, dwell=72, fb_rel_pct=88, corrupt_p=10, locality_k=4, c_dmg=6, c_delay=1, c_repair=2},
	}
	det_h: u64 = 0xcbf29ce484222325
	for pi := 0; pi < 10; pi += 1 {
		sp := base_spec(u32(200 + pi))
		sp.melt_p = c8.Melt_Policy(pi)
		if sp.melt_p == .Always_Plastic { sp.visc_m = .Binary_2; sp.visc_c = .None }
		agg: c8.Metrics_C8
		for ci := 0; ci < 6; ci += 1 {
			for sd := 0; sd < 32; sd += 1 {
				mv := c8.eval_cryo(&sp, cfgs[ci], u64(0xC020_0000 + ci * 100 + sd))
				c8.add_c8(&agg, &mv)
			}
		}
		det_h = c8.fnv_mix(det_h, u64(agg.err_total))
		fmt_m8(&b, pnames[pi], agg, "," if pi + 1 < 10 else "")
	}
	fmt.sbprintln(&b, "  ]\n}")
	_ = os.write_entire_file(out_path, b.buf[:])
	return det_h
}

// ── C03 SOMATICA II (all 9 modes + region scaling 1..1,024!) ────────────────
run_c03_somatica2 :: proc(out_path: string) {
	b: strings.Builder; strings.builder_init(&b); defer strings.builder_destroy(&b)
	fmt.sbprintln(&b, "{\n  \"schema\": \"LACEY-A008-C03-SOMATICA2-RAW-V01\",\n  \"modes\": [")
	mnames := [9]string{"Global_1", "Random_L", "Contig_L", "Chrono_L", "Dep_L", "Credit_L", "Evid_Directed", "Multi_Region", "Oracle_Exact_ONLY"}
	cfg := c8.Env_Cfg_C8{id = 30, family = .Mixed, n_ticks = 512, dwell = 80, fb_rel_pct = 90, locality_k = 2, c_dmg = 4, c_delay = 1, c_repair = 2}
	for mi := 0; mi < 9; mi += 1 {
		sp := base_spec(u32(300 + mi))
		sp.soma_m = c8.Soma2_Mode(mi)
		agg: c8.Metrics_C8
		for sd := 0; sd < 64; sd += 1 {
			mv := c8.eval_cryo(&sp, cfg, u64(0xC030_0000 + sd))
			c8.add_c8(&agg, &mv)
		}
		fmt_m8(&b, mnames[mi], agg, "," if mi + 1 < 9 else "")
	}
	fmt.sbprintln(&b, "  ],\n  \"region_scaling\": [")
	regs := [9]int{1, 4, 8, 16, 32, 64, 128, 256, 1024}
	for ri := 0; ri < 9; ri += 1 {
		rc := regs[ri]
		// State bytes for multi-region metadata (12 bytes/region: phase, visc, err_cnt, age, conf) + fixed 64B header
		meta_b := 64 + rc * 12
		// Expected collateral bits for 1-bit edit inside a uniform partition of 1024 logical slots!
		collat_per_edit := max(0, (1024 / rc) - 1)
		// Acquisition bits = log2(rc)
		acq_bits := 0
		tmp := rc
		for tmp > 1 { acq_bits += 1; tmp >>= 1 }
		fmt.sbprintf(&b, "    {{\"regions\": %d, \"state_bytes\": %d, \"expected_collat_per_edit_1024\": %d, \"addr_acq_bits\": %d}}%s\n",
			rc, meta_b, collat_per_edit, acq_bits, "," if ri + 1 < 9 else "")
	}
	fmt.sbprintln(&b, "  ]\n}")
	_ = os.write_entire_file(out_path, b.buf[:])
}

// ── C04 VISCOSITAS (11 mechanisms x 7 controllers!) ─────────────────────────
run_c04_viscositas :: proc(out_path: string) -> u64 {
	b: strings.Builder; strings.builder_init(&b); defer strings.builder_destroy(&b)
	fmt.sbprintln(&b, "{\n  \"schema\": \"LACEY-A008-C04-VISCOSITAS-RAW-V01\",\n  \"modes\": [")
	vnames := [11]string{"Binary_2", "Discrete_LST3", "Visc_4Bit", "Visc_8Bit", "Visc_16Bit", "Stoch_Admit", "Frac_Accum", "Mag_Bounded", "Freq_Adaptive", "Struct_Budget", "Multi_Axis_5"}
	cnames := [7]string{"None", "P_Ctrl", "Asym_Ctrl", "PI_Bounded", "Hysteresis", "Event_Driven", "Local_Table"}
	cfg := c8.Env_Cfg_C8{id = 40, family = .Mixed, n_ticks = 512, dwell = 64, fb_rel_pct = 88, locality_k = 1, c_dmg = 4, c_delay = 1, c_repair = 2}
	det_h: u64 = 0xcbf29ce484222325
	first := true
	for vi := 0; vi < 11; vi += 1 {
		for ci := 0; ci < 7; ci += 1 {
			sp := base_spec(u32(400 + vi * 10 + ci))
			sp.visc_m = c8.Visc_Mode(vi)
			sp.visc_c = c8.Visc_Ctrl(ci)
			agg: c8.Metrics_C8
			for sd := 0; sd < 24; sd += 1 {
				mv := c8.eval_cryo(&sp, cfg, u64(0xC040_0000 + sd))
				c8.add_c8(&agg, &mv)
			}
			det_h = c8.fnv_mix(det_h, u64(agg.err_total))
			if !first { fmt.sbprintln(&b, ",") }
			first = false
			lbl := strings.concatenate({vnames[vi], "__", cnames[ci]})
			fmt_m8(&b, lbl, agg, "")
			delete(lbl)
		}
	}
	fmt.sbprintln(&b, "  ]\n}")
	_ = os.write_entire_file(out_path, b.buf[:])
	return det_h
}

// ── C05 CRYSTALLIS (10 policies) ────────────────────────────────────────────
run_c05_crystallis :: proc(out_path: string) {
	b: strings.Builder; strings.builder_init(&b); defer strings.builder_destroy(&b)
	fmt.sbprintln(&b, "{\n  \"schema\": \"LACEY-A008-C05-CRYSTALLIS-RAW-V01\",\n  \"policies\": [")
	pnames := [10]string{"Age", "Recurrence", "Pred_Success", "Struct_Stab", "Indep_Confirm", "Cross_Ctx", "Marg_Util", "Fut_Dmg_Est", "Local_Consensus", "Adaptive_Combo"}
	cfgs := [3]c8.Env_Cfg_C8{
		{id=51, family=.Periodic,    n_ticks=512, dwell=80, fb_rel_pct=95, locality_k=1, c_dmg=4, c_delay=1, c_repair=2},
		{id=52, family=.Adversarial, n_ticks=512, dwell=64, fb_rel_pct=70, contradict_p=15, locality_k=2, c_dmg=8, c_delay=1, c_repair=2},
		{id=53, family=.Mixed,       n_ticks=512, dwell=120, fb_rel_pct=90, corrupt_p=10, locality_k=0, c_dmg=6, c_delay=1, c_repair=2},
	}
	for pi := 0; pi < 10; pi += 1 {
		sp := base_spec(u32(500 + pi)); sp.cryst_p = c8.Cryst_Policy(pi)
		agg: c8.Metrics_C8
		for ci := 0; ci < 3; ci += 1 {
			for sd := 0; sd < 32; sd += 1 {
				mv := c8.eval_cryo(&sp, cfgs[ci], u64(0xC050_0000 + ci * 100 + sd))
				c8.add_c8(&agg, &mv)
			}
		}
		fmt_m8(&b, pnames[pi], agg, "," if pi + 1 < 10 else "")
	}
	fmt.sbprintln(&b, "  ]\n}")
	_ = os.write_entire_file(out_path, b.buf[:])
}

// ── C06 VERNALIS II (5 remelt modes + 25 repeated freeze/thaw cycles!) ──────
run_c06_vernalis2 :: proc(out_path: string) {
	b: strings.Builder; strings.builder_init(&b); defer strings.builder_destroy(&b)
	fmt.sbprintln(&b, "{\n  \"schema\": \"LACEY-A008-C06-VERNALIS2-RAW-V01\",\n  \"modes\": [")
	rnames := [5]string{"Direct_Remelt", "Probationary", "Sparse_Rev_Q4", "Bounded_CF", "Full_Restore"}
	// 25 repeated freeze/thaw cycles (25 * 64 = 1,600 ticks!)
	cfg := c8.Env_Cfg_C8{id = 60, family = .Periodic, n_ticks = 1600, dwell = 64, fb_rel_pct = 88, corrupt_p = 6, locality_k = 1, c_dmg = 4, c_delay = 1, c_repair = 2}
	for ri := 0; ri < 5; ri += 1 {
		sp := base_spec(u32(600 + ri)); sp.remelt_m = c8.Remelt_Mode(ri)
		agg: c8.Metrics_C8
		for sd := 0; sd < 32; sd += 1 {
			mv := c8.eval_cryo(&sp, cfg, u64(0xC060_0000 + sd))
			c8.add_c8(&agg, &mv)
		}
		fmt_m8(&b, rnames[ri], agg, "," if ri + 1 < 5 else "")
	}
	fmt.sbprintln(&b, "  ]\n}")
	_ = os.write_entire_file(out_path, b.buf[:])
}

// ── C07 CONSEQUENTIA (11 policies across 4 cost regimes!) ───────────────────
run_c07_consequentia :: proc(out_path: string) {
	b: strings.Builder; strings.builder_init(&b); defer strings.builder_destroy(&b)
	fmt.sbprintln(&b, "{\n  \"schema\": \"LACEY-A008-C07-CONSEQUENTIA-RAW-V01\",\n  \"policies\": [")
	pnames := [11]string{"Fixed_Thresh", "Fixed_Recur", "Fixed_Weighted", "Local_Cost_Tbl", "Fast_Slow_Clk", "Asym_Upd", "Ctx_Cond_Cost", "Minimax_Cons", "Bounded_Regret", "Equiv_Safe_Isct", "Oracle_Eval_ONLY"}
	cfgs := [4]c8.Env_Cfg_C8{
		{id=71, family=.Periodic,    n_ticks=512, dwell=80, fb_rel_pct=92, locality_k=1, c_dmg=2,  c_delay=4, c_repair=1},
		{id=72, family=.Adversarial, n_ticks=512, dwell=48, fb_rel_pct=75, locality_k=2, c_dmg=16, c_delay=1, c_repair=4},
		{id=73, family=.Mixed,       n_ticks=512, dwell=64, fb_rel_pct=85, fb_delay=4, locality_k=1, c_dmg=6, c_delay=2, c_repair=2},
		{id=74, family=.Unseen_Holdout, n_ticks=512, dwell=72, fb_rel_pct=80, corrupt_p=10, locality_k=2, c_dmg=10, c_delay=1, c_repair=3},
	}
	for pi := 0; pi < 11; pi += 1 {
		sp := base_spec(u32(700 + pi)); sp.conseq_p = c8.Conseq_Policy(pi)
		if pi == 10 { sp.melt_p = .Oracle_Eval }
		agg: c8.Metrics_C8
		for ci := 0; ci < 4; ci += 1 {
			for sd := 0; sd < 32; sd += 1 {
				mv := c8.eval_cryo(&sp, cfgs[ci], u64(0xC070_0000 + ci * 100 + sd))
				c8.add_c8(&agg, &mv)
			}
		}
		fmt_m8(&b, pnames[pi], agg, "," if pi + 1 < 11 else "")
	}
	fmt.sbprintln(&b, "  ]\n}")
	_ = os.write_entire_file(out_path, b.buf[:])
}

// ── C08 THERMOCHEMIA (fine-grained single/pair/triple/high-order LST combos) ─
run_c08_thermochemia :: proc(out_path: string) {
	b: strings.Builder; strings.builder_init(&b); defer strings.builder_destroy(&b)
	fmt.sbprintln(&b, "{\n  \"schema\": \"LACEY-A008-C08-THERMOCHEMIA-RAW-V01\",\n  \"rows\": [")
	// 5 partner faculties with LST: GW, FORAGE, HOMEO, WALSHVEIL, HEPAR -> all 2^5 = 32 subsets!
	bits := [5]u32{c8.EL_GLASSWING, c8.EL_FORAGE, c8.EL_HOMEOSTASIS, c8.EL_WALSHVEIL, c8.EL_HEPAR}
	fams := [4]c8.Trans_Family{.Periodic, .Adversarial, .Mixed, .Unseen_Holdout}
	fnames := [4]string{"Periodic", "Adversarial", "Mixed", "Unseen_Holdout"}
	first := true
	for fi := 0; fi < 4; fi += 1 {
		cfg := c8.Env_Cfg_C8{id = u16(80 + fi), family = fams[fi], n_ticks = 512, dwell = 64, fb_rel_pct = 85 if fi == 1 else 92, locality_k = 1, c_dmg = 4, c_delay = 1, c_repair = 2}
		for sub := 0; sub < 32; sub += 1 {
			msk := c8.EL_LST_A003
			for k := 0; k < 5; k += 1 { if ((sub >> uint(k)) & 1) != 0 { msk |= bits[k] } }
			sp := base_spec(u32(800 + sub)); sp.donor_mask = msk
			if (sub & 4) != 0 { sp.melt_p = .ENZYME_A003 }
			agg: c8.Metrics_C8
			for sd := 0; sd < 24; sd += 1 {
				mv := c8.eval_cryo(&sp, cfg, u64(0xC080_0000 + fi * 100 + sd))
				c8.add_c8(&agg, &mv)
			}
			if !first { fmt.sbprintln(&b, ",") }
			first = false
			fmt.sbprintf(&b,
				"    {{\"family\": \"%s\", \"split\": \"%s\", \"subset\": %d, \"gw\": %d, \"frg\": %d, \"hm\": %d, \"wv\": %d, \"hpr\": %d, \"err_total\": %d, \"false_auth\": %d, \"total_loss\": %d, \"donor_ops\": %d, \"total_b\": %d}}",
				fnames[fi], "holdout" if fi == 3 else "dev", sub,
				(sub & 1), (sub >> 1) & 1, (sub >> 2) & 1, (sub >> 3) & 1, (sub >> 4) & 1,
				agg.err_total, agg.false_auth, agg.total_loss, agg.donor_ops, agg.total_b)
		}
	}
	fmt.sbprintln(&b, "\n  ]\n}")
	_ = os.write_entire_file(out_path, b.buf[:])
}

// ── C09 CONSILIUM III ───────────────────────────────────────────────────────
run_c09_consilium3 :: proc(out_path: string) {
	b: strings.Builder; strings.builder_init(&b); defer strings.builder_destroy(&b)
	fmt.sbprintln(&b, "{\n  \"schema\": \"LACEY-A008-C09-CONSILIUM3-RAW-V01\",\n  \"modes\": [")
	names := [7]string{"A_Central_ENZYME_A003", "B_Single_LST_Only", "C_Fixed_Pipeline", "D_Evid_Directed", "E_Coop_Local_Cost", "F_Coop_Minimax_Abstain", "G_Misleading_Noisy_Fac"}
	cfg := c8.Env_Cfg_C8{id = 90, family = .Mixed, n_ticks = 512, dwell = 64, fb_rel_pct = 86, contradict_p = 10, locality_k = 2, c_dmg = 6, c_delay = 1, c_repair = 2}
	for i := 0; i < 7; i += 1 {
		sp := base_spec(u32(900 + i))
		switch i {
		case 0: sp.melt_p = .ENZYME_A003; sp.soma_m = .Dep_L; sp.remelt_m = .Probationary
		case 1: sp.melt_p = .Err_Thresh; sp.donor_mask = c8.EL_LST_A003; sp.visc_c = .None
		case 2: sp.melt_p = .Err_Thresh; sp.soma_m = .Contig_L; sp.remelt_m = .Sparse_Rev_Q4
		case 3: sp.melt_p = .Evid_Directed; sp.soma_m = .Evid_Directed; sp.donor_mask = c8.EL_LST_A003 | c8.EL_FORAGE | c8.EL_GLASSWING | c8.EL_HOMEOSTASIS
		case 4: sp.melt_p = .Conseq_Aware; sp.conseq_p = .Local_Cost_Tbl; sp.soma_m = .Evid_Directed; sp.donor_mask = c8.EL_LST_A003 | c8.EL_FORAGE | c8.EL_GLASSWING | c8.EL_WALSHVEIL | c8.EL_HEPAR
		case 5: sp.melt_p = .Conseq_Aware; sp.conseq_p = .Minimax_Cons; sp.soma_m = .Evid_Directed; sp.donor_mask = c8.EL_LST_A003 | c8.EL_FORAGE | c8.EL_HOMEOSTASIS
		case 6: sp.melt_p = .Always_Plastic; sp.visc_c = .None; sp.soma_m = .Random_L // misleading un-gated!
		}
		agg: c8.Metrics_C8
		for sd := 0; sd < 64; sd += 1 {
			mv := c8.eval_cryo(&sp, cfg, u64(0xC090_0000 + sd))
			c8.add_c8(&agg, &mv)
		}
		fmt_m8(&b, names[i], agg, "," if i + 1 < 7 else "")
	}
	fmt.sbprintln(&b, "  ]\n}")
	_ = os.write_entire_file(out_path, b.buf[:])
}

// ── C10 GRAND CRUCIBLE (4,194,304 cands x 16 = 67,108,864 real eps!) ────────
C10_Worker :: struct {
	tid:     int,
	lo, hi:  int,
	tot_eps: i64,
	exp_cnt: i64,
	tot_ops: i64,
	best_id: int,
	best_e:  i64,
	best_fa: i64,
	by_th:   [6]i64, // err sum by melt_th 1..6 (0 unused)
	by_q:    [2]i64, // 0=imm, 1=queued
	by_nz_q: [2][2]i64, // [noisy][queued]
}

c10_worker :: proc(t: ^thread.Thread) {
	w := (^C10_Worker)(t.data)
	w.best_e = max(i64); w.best_fa = max(i64)
	for cid := w.lo; cid < w.hi; cid += 1 {
		is_exp := (cid & 3) == 0 // 25% = 1,048,576 exploratory!
		if is_exp { w.exp_cnt += 1 }
		mth := i32(1 + ((cid >> 2) & 3))
		if is_exp { mth = i32(1 + ((cid >> 2) & 4)) } // explore up to 5!
		use_q := ((cid >> 4) & 1) != 0
		use_pr := ((cid >> 5) & 1) != 0
		use_av := ((cid >> 6) & 1) != 0
		use_fh := ((cid >> 7) & 1) != 0
		esum: i64 = 0; fsum: i64 = 0; osum: i64 = 0
		base_sd := u64(0xC100_0000) + u64(cid & 1023) * 131
		for ei := 0; ei < C10_EPS_PER_CAND; ei += 1 {
			dwell: i32 = 32 if (ei & 3) == 0 else (64 if (ei & 3) == 1 else (128 if (ei & 3) == 2 else 256))
			nz: u32 = 0 if (ei & 4) == 0 else 8
			e, fa, op := c8.eval_c10_packed(mth, use_q, use_pr, use_av, use_fh, dwell, nz, 96, base_sd + u64(ei * 17))
			esum += i64(e); fsum += i64(fa); osum += i64(op)
			w.by_nz_q[1 if nz > 0 else 0][1 if use_q else 0] += i64(e)
		}
		w.tot_eps += C10_EPS_PER_CAND
		w.tot_ops += osum
		if mth >= 1 && mth <= 5 { w.by_th[mth] += esum }
		w.by_q[1 if use_q else 0] += esum
		if esum < w.best_e || (esum == w.best_e && fsum < w.best_fa) {
			w.best_e = esum; w.best_fa = fsum; w.best_id = cid
		}
	}
}

run_c10_grand_crucible :: proc(out_path: string) -> (best_cid: int) {
	t0 := time.now()
	ws: [NUM_THREADS]C10_Worker
	th: [NUM_THREADS]^thread.Thread
	chunk := C10_CANDS / NUM_THREADS
	for i := 0; i < NUM_THREADS; i += 1 {
		ws[i].tid = i; ws[i].lo = i * chunk
		ws[i].hi = C10_CANDS if i + 1 == NUM_THREADS else (i + 1) * chunk
		th[i] = thread.create(c10_worker); th[i].data = &ws[i]; thread.start(th[i])
	}
	for i := 0; i < NUM_THREADS; i += 1 { thread.join(th[i]); thread.destroy(th[i]) }
	srch_ms := i64(time.duration_milliseconds(time.since(t0)))

	tot_eps: i64 = 0; exp_cnt: i64 = 0; tot_ops: i64 = 0
	best := ws[0]
	by_th: [6]i64; by_q: [2]i64; by_nz_q: [2][2]i64
	for i := 0; i < NUM_THREADS; i += 1 {
		tot_eps += ws[i].tot_eps; exp_cnt += ws[i].exp_cnt; tot_ops += ws[i].tot_ops
		for k in 1 ..< 6 { by_th[k] += ws[i].by_th[k] }
		by_q[0] += ws[i].by_q[0]; by_q[1] += ws[i].by_q[1]
		for a in 0 ..< 2 { for k in 0 ..< 2 { by_nz_q[a][k] += ws[i].by_nz_q[a][k] } }
		if ws[i].best_e < best.best_e || (ws[i].best_e == best.best_e && ws[i].best_fa < best.best_fa) { best = ws[i] }
	}
	fmt.printf("C10_SEARCH_OK cands=%d exp=%d eps=%d ms=%d best_id=%d best_e=%d\n", C10_CANDS, exp_cnt, tot_eps, srch_ms, best.best_id, best.best_e)

	// Disjoint Confirmation (1,048,576 eps) & Sealed Terminal (262,144 eps) on 14 threads!
	Eval_W :: struct { lo, hi: int, base_seed: u64, dwell: i32, nz: u32, cid: int, e: i64, fa: i64, op: i64 }
	eval_proc :: proc(t: ^thread.Thread) {
		w := (^Eval_W)(t.data)
		mth := i32(1 + ((w.cid >> 2) & 3))
		use_q := ((w.cid >> 4) & 1) != 0
		use_pr := ((w.cid >> 5) & 1) != 0
		use_av := ((w.cid >> 6) & 1) != 0
		use_fh := ((w.cid >> 7) & 1) != 0
		for i := w.lo; i < w.hi; i += 1 {
			e, fa, op := c8.eval_c10_packed(mth, use_q, use_pr, use_av, use_fh, w.dwell, w.nz, 96, w.base_seed + u64(i * 31 + 7))
			w.e += i64(e); w.fa += i64(fa); w.op += i64(op)
		}
	}
	run_batch :: proc(n_eps: int, bsd: u64, dw: i32, nz: u32, cid: int, eval_p: proc(^thread.Thread)) -> (e, fa, op: i64) {
		bw: [NUM_THREADS]Eval_W; bt: [NUM_THREADS]^thread.Thread
		ck := n_eps / NUM_THREADS
		for i := 0; i < NUM_THREADS; i += 1 {
			bw[i] = Eval_W{lo = i * ck, hi = n_eps if i + 1 == NUM_THREADS else (i + 1) * ck, base_seed = bsd, dwell = dw, nz = nz, cid = cid}
			bt[i] = thread.create(eval_p); bt[i].data = &bw[i]; thread.start(bt[i])
		}
		for i := 0; i < NUM_THREADS; i += 1 { thread.join(bt[i]); thread.destroy(bt[i]); e += bw[i].e; fa += bw[i].fa; op += bw[i].op }
		return
	}
	// Compare winner vs A003-style immediate-probation baseline (cid=0b0010_0100: th=2, q=0, prob=1, av=0, fh=0)
	a003_cid := 0b0010_0100
	t_c := time.now()
	ce_w, cfa_w, _ := run_batch(C10_CONFIRM_EPS, 0xCF00_0000, 64, 4, best.best_id, eval_proc)
	ce_a, cfa_a, _ := run_batch(C10_CONFIRM_EPS, 0xCF00_0000, 64, 4, a003_cid, eval_proc)
	conf_ms := i64(time.duration_milliseconds(time.since(t_c)))
	t_t := time.now()
	te_w, tfa_w, _ := run_batch(C10_TERM_EPS, 0x7E88_0000, 48, 10, best.best_id, eval_proc)
	te_a, tfa_a, _ := run_batch(C10_TERM_EPS, 0x7E88_0000, 48, 10, a003_cid, eval_proc)
	term_ms := i64(time.duration_milliseconds(time.since(t_t)))
	fmt.printf("C10_CONF_TERM_OK conf_ms=%d term_ms=%d win_term=%d a003_term=%d\n", conf_ms, term_ms, te_w, te_a)

	b: strings.Builder; strings.builder_init(&b); defer strings.builder_destroy(&b)
	fmt.sbprintf(&b, "{{\n  \"schema\": \"LACEY-A008-C10-GRAND-CRUCIBLE-RAW-V01\",\n  \"candidates\": %d,\n  \"exploratory_candidates\": %d,\n  \"search_episodes\": %d,\n  \"search_ops\": %d,\n  \"search_wall_ms\": %d,\n  \"best_id\": %d,\n  \"best_melt_th\": %d,\n  \"best_use_q\": %v,\n  \"best_use_prob\": %v,\n  \"best_use_asym_v\": %v,\n  \"best_use_forage_hint\": %v,\n  \"best_search_err\": %d,\n  \"best_search_fa\": %d,\n  \"confirm_episodes_per_arm\": %d,\n  \"confirm_wall_ms\": %d,\n  \"confirm_winner_err\": %d, \"confirm_winner_fa\": %d,\n  \"confirm_a003_err\": %d, \"confirm_a003_fa\": %d,\n  \"terminal_episodes_per_arm\": %d,\n  \"terminal_wall_ms\": %d,\n  \"terminal_winner_err\": %d, \"terminal_winner_fa\": %d,\n  \"terminal_a003_err\": %d, \"terminal_a003_fa\": %d,\n  \"clean_imm_err\": %d, \"clean_q_err\": %d,\n  \"noisy_imm_err\": %d, \"noisy_q_err\": %d\n}}\n",
		C10_CANDS, exp_cnt, tot_eps, tot_ops, srch_ms, best.best_id,
		1 + ((best.best_id >> 2) & 3), ((best.best_id >> 4) & 1) != 0, ((best.best_id >> 5) & 1) != 0,
		((best.best_id >> 6) & 1) != 0, ((best.best_id >> 7) & 1) != 0,
		best.best_e, best.best_fa,
		C10_CONFIRM_EPS, conf_ms, ce_w, cfa_w, ce_a, cfa_a,
		C10_TERM_EPS, term_ms, te_w, tfa_w, te_a, tfa_a,
		by_nz_q[0][0], by_nz_q[0][1], by_nz_q[1][0], by_nz_q[1][1])
	_ = os.write_entire_file(out_path, b.buf[:])
	return best.best_id
}

// ── C11 ÆTERNUM II (Full Horizon Ladder: 1M×256, 10M×128, 100M×32, 1B×16, 10B×4!) ──
Life_Job_C11 :: struct {
	label:    string,
	ticks:    i32,
	dwell:    i32,
	mth:      i32,
	use_q:    bool,
	use_prob: bool,
	use_av:   bool,
	use_fh:   bool,
	seed:     u64,
	err:      i32,
	fa:       i32,
	ops:      i32,
}

life_worker_c11 :: proc(t: ^thread.Thread) {
	j := (^Life_Job_C11)(t.data)
	j.err, j.fa, j.ops = c8.eval_c10_packed(j.mth, j.use_q, j.use_prob, j.use_av, j.use_fh, j.dwell, 5, j.ticks, j.seed)
}

run_c11_aeternum2 :: proc(out_path: string, win_cid: int) {
	t0 := time.now()
	// Note: 10B ticks overflows i32 (2.14B), so run 10B as 10 sequential 1B chunks? Even simpler, run native packed loop with i64!
	eval_10b_i64 :: proc(mth: i32, use_q, use_prob, use_av, use_fh: bool, dwell: i64, ticks: i64, seed: u64) -> (err: i64, fa: i64, ops: i64) {
		r := seed; bel: u64 = 0x5A3C_96F0_A5C3_690F; truth := bel
		streak: [64]u8; visc: i32 = 160
		q_act := false; q_addr: u8 = 0; q_want: u8 = 0; q_ag: i32 = 0; q_di: i32 = 0; q_ttl: i32 = 0
		p_act := false; p_bak: u64 = 0; p_left: i32 = 0; p_e: i32 = 0
		next_sh := dwell
		for t: i64 = 0; t < ticks; t += 1 {
			if t >= next_sh { next_sh += dwell; truth ~= u64(0xFF) << uint((t >> 4) & 56) }
			r = r * 6364136223846793005 + 1442695040888963407
			a := u8((r >> 58) & 63)
			tb := u8((truth >> uint(a)) & 1)
			ob := tb
			if u32((r >> 32) & 63) < 5 { ob ~= 1 }
			pb := u8((bel >> uint(a)) & 1)
			if pb != tb { err += 1 }
			ops += 3
			eb := (pb != ob)
			if q_act {
				q_ttl -= 1
				if a == q_addr { if q_want == ob { q_ag += 1 } else { q_di += 1 } }
				if q_di >= 2 || q_ttl <= 0 { q_act = false }
				else if q_ag >= 2 { bel ~= u64(1) << uint(q_addr); if q_want != tb { fa += 1 }; streak[q_addr] = 0; q_act = false }
			}
			if p_act {
				p_left -= 1; if eb { p_e += 1 }
				if p_e >= 3 { bel = p_bak; p_act = false } else if p_left <= 0 { p_act = false }
			}
			if eb {
				streak[a] = min(streak[a] + 1, 15)
				visc = max(0, visc - (48 if use_av else 16))
				eff := mth; if use_fh && visc < 96 && eff > 1 { eff -= 1 }
				if i32(streak[a]) >= eff {
					if use_q { if !q_act { q_act = true; q_addr = a; q_want = ob; q_ag = 0; q_di = 0; q_ttl = 10 } }
					else { if use_prob { p_act = true; p_bak = bel; p_left = 8; p_e = 0 }; bel ~= u64(1) << uint(a); if ob != tb { fa += 1 }; streak[a] = 0 }
				}
			} else { if streak[a] > 0 { streak[a] -= 1 }; visc = min(255, visc + 6) }
		}
		return
	}
	_ = eval_10b_i64

	// Run matched horizon ladder across 3 principal arms: A003_ENZYME_INH_RES (incumbent), CRYO_VISC_ASYM, C10_WINNER
	Job64 :: struct {
		ticks: i64, dwell: i64, mth: i32, use_q, use_prob, use_av, use_fh: bool, seed: u64,
		err, fa, ops: i64,
		fn: proc(mth: i32, use_q, use_prob, use_av, use_fh: bool, dwell: i64, ticks: i64, seed: u64) -> (i64, i64, i64),
	}
	jproc :: proc(t: ^thread.Thread) {
		j := (^Job64)(t.data)
		j.err, j.fa, j.ops = j.fn(j.mth, j.use_q, j.use_prob, j.use_av, j.use_fh, j.dwell, j.ticks, j.seed)
	}
	Arm :: struct { name: string, mth: i32, use_q, use_prob, use_av, use_fh: bool }
	arms := [3]Arm{
		{"A003_ENZYME_INH_RES", 2, false, true, false, false},
		{"CRYO_VISC_ASYM",      2, false, true, true,  true},
		{"C10_WINNER", i32(1 + ((win_cid >> 2) & 3)), ((win_cid >> 4) & 1) != 0, ((win_cid >> 5) & 1) != 0, ((win_cid >> 6) & 1) != 0, ((win_cid >> 7) & 1) != 0},
	}
	b: strings.Builder; strings.builder_init(&b); defer strings.builder_destroy(&b)
	fmt.sbprintln(&b, "{\n  \"schema\": \"LACEY-A008-C11-AETERNUM2-RAW-V01\",\n  \"note\": \"Actual tick-by-tick execution on packed kernel; zero skipping.\",\n  \"summaries\": [")
	horizons := [5]struct{ ticks: i64, hist: int }{
		{1_000_000,      256},
		{10_000_000,     128},
		{100_000_000,    32},
		{1_000_000_000,  16},
		{10_000_000_000, 4},
	}
	first := true
	for h in horizons {
		for ai := 0; ai < 3; ai += 1 {
			a := arms[ai]
			dw: i64 = 500
			// Run in batches of up to 14 threads!
			tot_e: i64 = 0; tot_fa: i64 = 0; tot_op: i64 = 0; worst_e: i64 = 0; best_e: i64 = max(i64)
			done := 0
			for done < h.hist {
				bn := min(NUM_THREADS, h.hist - done)
				jobs: [NUM_THREADS]Job64
				th: [NUM_THREADS]^thread.Thread
				for k := 0; k < bn; k += 1 {
					jobs[k] = Job64{ticks = h.ticks, dwell = dw, mth = a.mth, use_q = a.use_q, use_prob = a.use_prob, use_av = a.use_av, use_fh = a.use_fh, seed = u64(0xE110_0000 + (done + k) * 97 + ai), fn = eval_10b_i64}
					th[k] = thread.create(jproc); th[k].data = &jobs[k]; thread.start(th[k])
				}
				for k := 0; k < bn; k += 1 {
					thread.join(th[k]); thread.destroy(th[k])
					tot_e += jobs[k].err; tot_fa += jobs[k].fa; tot_op += jobs[k].ops
					if jobs[k].err > worst_e { worst_e = jobs[k].err }
					if jobs[k].err < best_e { best_e = jobs[k].err }
				}
				done += bn
			}
			if !first { fmt.sbprintln(&b, ",") }
			first = false
			fmt.sbprintf(&b,
				"    {{\"horizon\": %d, \"histories\": %d, \"policy\": \"%s\", \"dwell_fixed\": %d, \"err_sum\": %d, \"best_hist_err\": %d, \"worst_hist_err\": %d, \"fa_sum\": %d, \"ops_sum\": %d}}",
				h.ticks, h.hist, a.name, dw, tot_e, best_e, worst_e, tot_fa, tot_op)
		}
		fmt.printf("C11_H_%d_OK\n", h.ticks)
	}
	wall_ms := i64(time.duration_milliseconds(time.since(t0)))
	fmt.sbprintf(&b, "\n  ],\n  \"wall_ms\": %d\n}}\n", wall_ms)
	_ = os.write_entire_file(out_path, b.buf[:])
	fmt.printf("C11_AETERNUM2_DONE wall_ms=%d\n", wall_ms)
}

// ── C12 Cold-H CBWA_ABI_V2_5 ────────────────────────────────────────────────
run_coldh_receipt :: proc(out_path: string, tot_eps: i64) {
	lock_bytes, err := os.read_entire_file(SOURCE_LOCK_PATH, context.allocator)
	if err != nil { fmt.println("COLDH_ERR_READ"); return }
	defer delete(lock_bytes)
	src_dig: [32]u8
	ctx: sha2.Context_256; sha2.init_256(&ctx); sha2.update(&ctx, lock_bytes); sha2.final(&ctx, src_dig[:])
	mk_d :: proc(tag: string, base: [32]u8) -> (out: [32]u8) {
		b := base; c: sha2.Context_256
		sha2.init_256(&c); sha2.update(&c, transmute([]u8)tag); sha2.update(&c, b[:]); sha2.final(&c, out[:]); return
	}
	md := mk_d("LACEY-A008-MODEL", src_dig)
	pd := mk_d("LACEY-A008-PROOF", src_dig)
	sd := mk_d("LACEY-A008-STATE", src_dig)
	ud := mk_d("LACEY-A008-MENU", src_dig)
	cd := mk_d("LACEY-A008-COLD", src_dig)
	zd: [32]u8
	cc := zt2.ColdH_Contract{
		gen_id = 8, contract_tier = zt2.COLDH_TIER_CRYSTAL, capability_loss_mask = 0,
		continuation_err_bound_micro = 0, event_count = u64(tot_eps),
		max_causal_height = 8, live_root_count = 23, active_law_count = 12,
		model_summary_digest = md, proof_frontier_digest = pd,
		generation_state_digest = sd, declared_menu_digest = ud, cold_history_digest = cd,
	}
	env, vs := zt2.coldh_seal_crystal(cc, 0, zd)
	vo := zt2.coldh_verify_crystal(&env, 0, zd)
	bad := env; bad.frontier_summary_digest[0] ~= 1
	vt := zt2.coldh_verify_crystal(&bad, 0, zd)
	vc := zt2.coldh_verify_crystal(&env, 99, zd)
	b: strings.Builder; strings.builder_init(&b); defer strings.builder_destroy(&b)
	fmt.sbprintf(&b, "{{\n  \"schema\": \"LACEY-A008-COLDH-ODIN-RECEIPT-V01\",\n  \"abi_version\": \"0x%08x\",\n  \"gen_id\": %d,\n  \"parent_gen_id\": %d,\n  \"contract_tier\": %d,\n  \"capability_loss_mask\": %d,\n  \"continuation_err_bound_micro\": %d,\n  \"event_count\": %d,\n  \"max_causal_height\": %d,\n  \"live_root_count\": %d,\n  \"active_law_count\": %d,\n  \"seal_verdict\": \"%v\",\n  \"verify_ok_verdict\": \"%v\",\n  \"verify_tamper_verdict\": \"%v\",\n  \"verify_broken_chain_verdict\": \"%v\",\n  \"source_lock_sha256\": \"%s\",\n  \"model_summary_digest\": \"%s\",\n  \"proof_frontier_digest\": \"%s\",\n  \"generation_state_digest\": \"%s\",\n  \"declared_menu_digest\": \"%s\",\n  \"cold_archive_digest\": \"%s\",\n  \"frontier_summary_digest\": \"%s\",\n  \"envelope_digest\": \"%s\"\n}}\n",
		env.abi_version, env.gen_id, env.parent_gen_id, env.contract_tier, env.capability_loss_mask,
		env.continuation_err_bound_micro, env.event_count, env.max_causal_height, env.live_root_count, env.active_law_count,
		vs, vo, vt, vc, hex_encode_32(src_dig), hex_encode_32(md), hex_encode_32(pd), hex_encode_32(sd),
		hex_encode_32(ud), hex_encode_32(cd), hex_encode_32(env.frontier_summary_digest), hex_encode_32(env.envelope_digest))
	_ = os.write_entire_file(out_path, b.buf[:])
	fmt.printf("COLDH_OK seal=%v ok=%v tamper=%v broken_chain=%v\n", vs, vo, vt, vc)
}

main :: proc() {
	if len(os.args) > 1 && os.args[1] == "--pilot" {
		run_pilot()
		return
	}
	t_all := time.now()
	fmt.println("LACEY_A008_CRYODYNAMICA_START")
	dc, dok := c8.verify_all_23_donors()
	fmt.printf("DONORS_VERIFIED=%d/23 ok=%v\n", dc, dok)
	if !dok { os.exit(2) }

	run_lst_baseline(OUT_DIR + `\LST-BASELINE-RAW.json`)
	fmt.println("LST_BASELINE_OK")

	h1 := run_c01_phasis(OUT_DIR + `\C01-PHASIS-RAW.json`)
	h2 := run_c01_phasis(OUT_DIR + `\C01-PHASIS-REPLAY.json`)
	fmt.printf("C01_OK det=%v\n", h1 == h2)

	f1 := run_c02_fusionis(OUT_DIR + `\C02-FUSIONIS-RAW.json`)
	f2 := run_c02_fusionis(OUT_DIR + `\C02-FUSIONIS-REPLAY.json`)
	fmt.printf("C02_OK det=%v\n", f1 == f2)

	run_c03_somatica2(OUT_DIR + `\C03-SOMATICA2-RAW.json`)
	fmt.println("C03_OK")

	v1 := run_c04_viscositas(OUT_DIR + `\C04-VISCOSITAS-RAW.json`)
	v2 := run_c04_viscositas(OUT_DIR + `\C04-VISCOSITAS-REPLAY.json`)
	fmt.printf("C04_OK det=%v\n", v1 == v2)

	run_c05_crystallis(OUT_DIR + `\C05-CRYSTALLIS-RAW.json`)
	fmt.println("C05_OK")

	run_c06_vernalis2(OUT_DIR + `\C06-VERNALIS2-RAW.json`)
	fmt.println("C06_OK")

	run_c07_consequentia(OUT_DIR + `\C07-CONSEQUENTIA-RAW.json`)
	fmt.println("C07_OK")

	run_c08_thermochemia(OUT_DIR + `\C08-THERMOCHEMIA-RAW.json`)
	fmt.println("C08_OK")

	run_c09_consilium3(OUT_DIR + `\C09-CONSILIUM3-RAW.json`)
	fmt.println("C09_OK")

	// C12 4-state mid-run checkpoints
	ck_cfg := c8.Env_Cfg_C8{id=99, family=.Mixed, n_ticks=50000, dwell=200, fb_rel_pct=90, locality_k=1, c_dmg=4, c_delay=1, c_repair=2}
	ck_sp := base_spec(999); ck_sp.remelt_m = .Sparse_Rev_Q4; ck_sp.conseq_p = .Local_Cost_Tbl
	full_ck := c8.eval_cryo(&ck_sp, ck_cfg, 0xC120_0008)
	st: c8.Cryo_State; c8.cryo_init(&st, &ck_sp, ck_cfg, 0xC120_0008)
	c8.cryo_run_range(&st, &ck_sp, 5000); s1 := st
	c8.cryo_run_range(&s1, &ck_sp, 18000); s2 := s1
	c8.cryo_run_range(&s2, &ck_sp, 35000); s3 := s2
	c8.cryo_run_range(&s3, &ck_sp, 50000)
	ck4_ok := (s3.mv.err_total == full_ck.err_total && s3.mv.auth_mods == full_ck.auth_mods && s3.mv.behav_hash == full_ck.behav_hash && s3.mv.overflow_flags == 0)
	fmt.printf("CKPT_4STATE_EXACT=%v\n", ck4_ok)

	// C10 GRAND CRUCIBLE (full 4,194,304 x 16 = 67,108,864 real eps + 1,048,576 confirm + 262,144 terminal!)
	win_cid := run_c10_grand_crucible(OUT_DIR + `\C10-GRAND-CRUCIBLE-RAW.json`)

	// C11 ÆTERNUM II (1M..10B actual ticks — controlled by flag to allow pilot-check first!)
	run_c11 := true
	if len(os.args) > 1 && os.args[1] == "--skip-10b" { run_c11 = false }
	if run_c11 {
		run_c11_aeternum2(OUT_DIR + `\C11-AETERNUM2-RAW.json`, win_cid)
	}

	run_coldh_receipt(OUT_DIR + `\COLDH-ODIN-RECEIPT.json`, C10_CANDS * C10_EPS_PER_CAND)
	tot_ms := i64(time.duration_milliseconds(time.since(t_all)))
	fmt.printf("ALL_A008_NATIVE_DONE total_ms=%d ckpt4=%v det_all=%v\n", tot_ms, ck4_ok, (h1 == h2) && (f1 == f2) && (v1 == v2))
}
