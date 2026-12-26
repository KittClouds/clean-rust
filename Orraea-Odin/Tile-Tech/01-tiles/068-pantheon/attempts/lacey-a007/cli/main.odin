package main

// ============================================================================
// REALITY Σ · PANTHEON-LACEY-a007 · KINETICA Native Driver
// Strict zero-float, zero-do, zero bright-eye dependencies.
// Executes:
//   - 19/19 live frozen Odin donor verification
//   - K01 TEMPORA (dwell/obs_delay/noise sweep + held-out counterexample grid)
//   - K02 FIDES (10 policies x 5 unannounced regimes x 64 dev + 64 confirm seeds)
//   - K03 EQUIVALENTIA II (N=64..16,384 x 5 modes + empty-intersection refusal)
//   - K05 REVERSIBILIA (all 8 Rev_Modes with full opportunity/stale accounting)
//   - K06 CONSILIUM II (all 6 repaired somatic modes + 9 arbitration modes)
//   - K07 REACTION LAW SEARCH (524,288 candidates x 16 eps = 8,388,608 live eps)
//   - K08 LIFETIME (65,536 unseen terminal eps + 3-chunk ckpt + 1M..1B ticks)
//   - Cold-H CBWA_ABI_V2_5 (0x00020500) crystal seal / verify / tamper test
//   - Deterministic dual-replay check (RUN-01 == RUN-02)
// Authority: proposed / Qualification: HOLD / Review: ai_only_self_audit.
// ============================================================================

import "core:crypto/sha2"
import "core:fmt"
import "core:os"
import "core:strings"
import "core:thread"
import "core:time"
import k7 "../src"
import zt2 "../../zeta-a002/zeta_tile_a002/src"

OUT_DIR :: `C:\orraea-odin-target\pantheon\runs\lacey-a007`
SOURCE_LOCK_PATH :: `C:\orraea-odin-target\pantheon\runs\lacey-a007\SOURCE-LOCK.json`

BASE_MASK :: k7.EL_PRISMATIC | k7.EL_ECHOMANTIA | k7.EL_NOESIS | k7.EL_FERRYMAN | k7.EL_SYZYGY | k7.EL_GLASSWING | k7.EL_CREDIT | k7.EL_PALINDROMIA | k7.EL_YGGDRASIL | k7.EL_AETHER | k7.EL_LOCAL_THAW | k7.EL_HOMEOSTASIS

NUM_THREADS :: 14
SEARCH_CANDS :: 524_288
SEARCH_EPS_PER_CAND :: 16
TERM_CAMS :: 8
TERM_EPS_TOTAL :: 65_536

make_a003_incumbent :: proc "contextless" (id: u32) -> k7.Spec_K7 {
	return k7.Spec_K7{
		id = id, name = "A003_ENZYME_INH_RES", mask = BASE_MASK,
		thaw_thresh = 3, win_len = 24, corr_mode = 2,
		rev_m = .Write_Rollback, soma_m = .Dep_Row_8,
		use_a003_inh = true, dual_op = true, homeo_target = 1200, queue_cap = 1,
	}
}

make_a005_perm :: proc "contextless" (id: u32) -> k7.Spec_K7 {
	return k7.Spec_K7{
		id = id, name = "A005_SELECTIVE_PERM", mask = BASE_MASK,
		thaw_thresh = 3, win_len = 24, corr_mode = 2,
		rev_m = .Membrana_1Slot, soma_m = .Dep_Row_8,
		use_a003_inh = true, dual_op = true, homeo_target = 1200,
		need_agree = 2, ttl = 16, allow_dis = 1, queue_cap = 1,
	}
}

make_k7_spec :: proc "contextless" (
	id: u32,
	name: string,
	rm: k7.Rev_Mode,
	sm: k7.Soma_Mode,
	qcap, need, dis, ttl: i32,
	frg_on, zt2_on, az_on, dual_on, sel_abs: bool,
) -> k7.Spec_K7 {
	msk := BASE_MASK | k7.EL_AXON_TILE | k7.EL_CHRONOCYTE | k7.EL_CHRONOSPINDLE | k7.EL_SPECTRE | k7.EL_PHANTOMWING
	if frg_on { msk |= k7.EL_FORAGE }
	if zt2_on { msk |= k7.EL_ZETA_A002 }
	if az_on  { msk |= k7.EL_AZOTH_DERIV }
	return k7.Spec_K7{
		id = id, name = name, mask = msk,
		thaw_thresh = 3, win_len = 24, corr_mode = 2,
		rev_m = rm, soma_m = sm,
		use_a003_inh = true, use_forage = frg_on, use_zeta2 = zt2_on, use_azoth = az_on,
		dual_op = dual_on, homeo_target = 1200,
		need_agree = need, ttl = ttl, allow_dis = dis, queue_cap = qcap,
		selective_abs = sel_abs,
	}
}

fmt_k7 :: proc(sb: ^strings.Builder, name: string, mv: k7.Metrics_K7, comma: string) {
	fmt.sbprintf(sb,
		"    {{\"name\": \"%s\", \"err_post\": %d, \"err_cum_all\": %d, \"err_early\": %d, \"err_late\": %d, \"err_novel_late\": %d, \"ret_ok\": %d, \"ret_tot\": %d, \"proposed\": %d, \"speculative\": %d, \"auth\": %d, \"reverted\": %d, \"discarded\": %d, \"contention_drops\": %d, \"opp_loss_ticks\": %d, \"stale_commits\": %d, \"false_auth\": %d, \"true_auth\": %d, \"unres\": %d, \"collat_forget\": %d, \"rev_info_bytes\": %d, \"abstentions\": %d, \"transports\": %d, \"recalls\": %d, \"perm_unlocks\": %d, \"shifts\": %d, \"donor_calls\": %d, \"donor_ops\": %d, \"adapter_ops\": %d, \"reg_ops\": %d, \"forage_alarms\": %d, \"persist_b\": %d, \"temp_b\": %d, \"growth_b\": %d, \"total_b\": %d, \"ov\": %d, \"bhash\": \"0x%016x\"}}%s\n",
		name, mv.err_post, mv.err_cum_all, mv.err_early, mv.err_late, mv.err_novel_late,
		mv.ret_ok, mv.ret_tot, mv.proposed_mods, mv.speculative_mods, mv.auth_mods,
		mv.reverted_mods, mv.discarded_props, mv.contention_drops, mv.opp_loss_ticks,
		mv.stale_commits, mv.false_auth_mods, mv.true_auth_mods, mv.unres,
		mv.collat_forget, mv.rev_info_bytes, mv.abstentions, mv.transports, mv.recalls,
		mv.perm_unlocks, mv.shifts_seen, mv.donor_calls, mv.donor_ops, mv.adapter_ops,
		mv.reg_ops, mv.forage_alarms, mv.persist_state_b, mv.temp_state_b,
		mv.repr_growth_b, mv.total_state_b, mv.overflow_flags, mv.behav_hash, comma,
	)
}

hex_encode_32 :: proc(d: [32]u8) -> string {
	digits := "0123456789abcdef"
	buf: [64]u8
	for i := 0; i < 32; i += 1 {
		buf[i * 2]     = digits[(d[i] >> 4) & 0xF]
		buf[i * 2 + 1] = digits[d[i] & 0xF]
	}
	return strings.clone(string(buf[:]))
}

rev_mode_name :: proc "contextless" (rm: k7.Rev_Mode) -> string {
	switch rm {
	case .Direct_Auth:      return "Direct_Auth"
	case .Write_Rollback:   return "Write_Rollback"
	case .Membrana_1Slot:   return "Membrana_1Slot"
	case .Sparse_Rev_Q4:    return "Sparse_Rev_Q4"
	case .Deferred_Commit:  return "Deferred_Commit"
	case .Adaptive_Timing:  return "Adaptive_Timing"
	case .MV4_MultiVersion: return "MV4_MultiVersion"
	case .Mixed_Imm_Queue:  return "Mixed_Imm_Queue"
	}
	return "Unknown"
}

soma_mode_name :: proc "contextless" (sm: k7.Soma_Mode) -> string {
	switch sm {
	case .Global_1:      return "Global_1"
	case .Chrono_Band:   return "Chrono_Band"
	case .Contiguous_8:  return "Contiguous_8"
	case .Random_8:      return "Random_8"
	case .Dep_Row_8:     return "Dep_Row_8"
	case .Evid_Directed: return "Evid_Directed"
	}
	return "Unknown"
}

// ── K01 TEMPORA ─────────────────────────────────────────────────────────────
run_k01_tempora :: proc(out_path: string) -> u64 {
	rms := [7]k7.Rev_Mode{.Direct_Auth, .Write_Rollback, .Sparse_Rev_Q4, .Deferred_Commit, .Adaptive_Timing, .MV4_MultiVersion, .Mixed_Imm_Queue}
	b: strings.Builder; strings.builder_init(&b); defer strings.builder_destroy(&b)
	fmt.sbprintln(&b, "{")
	fmt.sbprintln(&b, "  \"schema\": \"LACEY-A007-K01-TEMPORA-RAW-V01\",")
	fmt.sbprintln(&b, "  \"cells\": [")
	first := true
	det_h: u64 = 0xcbf29ce484222325

	run_grid :: proc(sb: ^strings.Builder, split: string, dwells: []i64, delays: []i32, noises: []u8, rms: []k7.Rev_Mode, first: ^bool, det_h: ^u64) {
		SEEDS :: 16
		for dw in dwells {
			for dl in delays {
				for nz in noises {
					g := k7.make_env(.E28_Long_MultiShift, 768)
					g.shift_period = dw
					g.obs_delay = dl
					g.noise_pct = nz
					g.change_tick = 64
					for rm in rms {
						sp := make_k7_spec(100 + u32(rm), rev_mode_name(rm), rm, .Evid_Directed, 4, 2, 2, 12, true, false, true, true, false)
						agg: k7.Metrics_K7
						for sd := 0; sd < SEEDS; sd += 1 {
							mv := k7.eval_k7(&sp, g, u64(0x7001_0000 + int(dw)*1000 + int(dl)*100 + int(nz)*10 + sd))
							k7.add_k7(&agg, &mv)
						}
						det_h^ = k7.fnv_mix(det_h^, u64(agg.err_post) ~ u64(agg.false_auth_mods << 17))
						// Nominal commit latency tau_commit estimate (integer ticks)
						tau_commit: i32 = 0
						switch rm {
						case .Direct_Auth:      tau_commit = 0
						case .Write_Rollback:   tau_commit = 1
						case .MV4_MultiVersion: tau_commit = 1
						case .Adaptive_Timing:  tau_commit = 2
						case .Mixed_Imm_Queue:  tau_commit = 3
						case .Sparse_Rev_Q4:    tau_commit = 4
						case .Membrana_1Slot:   tau_commit = 4
						case .Deferred_Commit:  tau_commit = 12
						}
						if !first^ { fmt.sbprintln(sb, ",") }
						first^ = false
						fmt.sbprintf(sb,
							"    {{\"split\": \"%s\", \"dwell\": %d, \"obs_delay\": %d, \"noise_pct\": %d, \"rev_mode\": \"%s\", \"tau_commit\": %d, \"seeds\": %d, \"err_post\": %d, \"err_cum_all\": %d, \"auth\": %d, \"false_auth\": %d, \"reverted\": %d, \"discarded\": %d, \"contention_drops\": %d, \"opp_loss_ticks\": %d, \"stale_commits\": %d, \"rev_info_bytes\": %d, \"ov\": %d}}",
							split, dw, dl, nz, rev_mode_name(rm), tau_commit, SEEDS,
							agg.err_post, agg.err_cum_all, agg.auth_mods, agg.false_auth_mods,
							agg.reverted_mods, agg.discarded_props, agg.contention_drops,
							agg.opp_loss_ticks, agg.stale_commits, agg.rev_info_bytes, agg.overflow_flags)
					}
				}
			}
		}
	}

	dev_dw := [4]i64{40, 80, 160, 400}
	dev_dl := [3]i32{0, 2, 6}
	dev_nz := [3]u8{0, 10, 20}
	run_grid(&b, "dev", dev_dw[:], dev_dl[:], dev_nz[:], rms[:], &first, &det_h)

	// Held-out counterexample grid (unseen dwells/delays/noise!)
	ho_dw := [5]i64{20, 60, 120, 250, 600}
	ho_dl := [3]i32{1, 4, 8}
	ho_nz := [3]u8{5, 15, 25}
	run_grid(&b, "holdout", ho_dw[:], ho_dl[:], ho_nz[:], rms[:], &first, &det_h)

	fmt.sbprintln(&b, "\n  ]")
	fmt.sbprintln(&b, "}")
	_ = os.write_entire_file(out_path, b.buf[:])
	return det_h
}

// ── K02 FIDES ───────────────────────────────────────────────────────────────
run_k02_fides :: proc(out_path: string) -> u64 {
	pnames := [10]string{"Fixed_R1", "Fixed_R2", "Opt_Sym", "Neut_Sym", "Pess_Asym", "Neut_Asym_Slow", "Forage_Bounded", "Local_Per_Slot", "Rx_Specific_Conf", "Oracle_Regime"}
	rnames := [5]string{"Abrupt_Switch", "Gradual_Deteriorate", "Intermittent_Corrupt", "Delayed_Feedback", "Misleading_Recur"}
	SEEDS :: 64
	b: strings.Builder; strings.builder_init(&b); defer strings.builder_destroy(&b)
	fmt.sbprintln(&b, "{")
	fmt.sbprintln(&b, "  \"schema\": \"LACEY-A007-K02-FIDES-RAW-V01\",")
	fmt.sbprintln(&b, "  \"seeds_per_split\": 64,")
	fmt.sbprintln(&b, "  \"rows\": [")
	first := true
	det_h: u64 = 0xcbf29ce484222325
	for sp_idx := 0; sp_idx < 2; sp_idx += 1 {
		split := "dev" if sp_idx == 0 else "confirm"
		base_seed := u64(0xF1DE_0000) if sp_idx == 0 else u64(0xF1DE_9999)
		for ri := 0; ri < 5; ri += 1 {
			reg := k7.Fides_Regime(ri)
			for pi := 0; pi < 10; pi += 1 {
				pol := k7.Fides_Policy(pi)
				agg: k7.Fides_Metrics
				for sd := 0; sd < SEEDS; sd += 1 {
					m := k7.fides_sim_600(pol, reg, base_seed + u64(ri * 1000 + sd * 17 + 1))
					agg.hits += m.hits; agg.tot += m.tot
					agg.dmg_admits += m.dmg_admits; agg.clean_loss += m.clean_loss
					agg.writes += m.writes; agg.retained_4 += m.retained_4
					agg.cal_err_bp += m.cal_err_bp
				}
				det_h = k7.fnv_mix(det_h, u64(agg.hits) ~ u64(agg.dmg_admits << 16))
				if !first { fmt.sbprintln(&b, ",") }
				first = false
				fmt.sbprintf(&b,
					"    {{\"split\": \"%s\", \"regime\": \"%s\", \"policy\": \"%s\", \"evaluator_only_oracle\": %v, \"hits\": %d, \"tot\": %d, \"dmg_admits\": %d, \"clean_loss\": %d, \"writes\": %d, \"retained_4\": %d, \"cal_err_bp\": %d}}",
					split, rnames[ri], pnames[pi], (pol == .Oracle_Regime),
					agg.hits, agg.tot, agg.dmg_admits, agg.clean_loss, agg.writes, agg.retained_4, agg.cal_err_bp)
			}
		}
	}
	fmt.sbprintln(&b, "\n  ]")
	fmt.sbprintln(&b, "}")
	_ = os.write_entire_file(out_path, b.buf[:])
	return det_h
}

// ── K03 EQUIVALENTIA II ─────────────────────────────────────────────────────
run_k03_equiv2 :: proc(out_path: string) {
	ct: zt2.Char_Tables; vt: zt2.Val_Tables
	zt2.char_tables_init(&ct); zt2.val_tables_init(&vt)
	sizes := [5]int{64, 256, 1024, 4096, 16384}
	mnames := [5]string{"Hyp_Minimax", "Flat_Safe_Intersect", "Hier_Hyp_Minimax", "Hier_Safe_Intersect", "Hier_Bounded_Regret"}

	b: strings.Builder; strings.builder_init(&b); defer strings.builder_destroy(&b)
	fmt.sbprintln(&b, "{")
	fmt.sbprintln(&b, "  \"schema\": \"LACEY-A007-K03-EQUIV2-RAW-V01\",")
	fmt.sbprintln(&b, "  \"rows\": [")
	first := true

	for n in sizes {
		origins := make([]u64, n)
		codes   := make([]u8, zt2.OBS_FEAT_COUNT * n)
		b_idx   := make([]u32, n)
		ss      := make([]u8, n)
		for i := 0; i < n; i += 1 {
			origins[i] = u64(i + 1)
			ss[i] = k7.k03_safe_set_of(origins[i], &ct, &vt)
		}
		ws := zt2.Obs_Workspace{n = n, origins = origins, feat_codes = codes, b_idx = b_idx}
		zt2.obs_workspace_populate(&ws, &ct, &vt)

		// Eval count: all origins for 64/256; stratified 128/64 (including multiples of 97!) for larger N
		n_eval := n if n <= 256 else (128 if n <= 1024 else 64)
		step := 1 if n <= 256 else (n / n_eval)
		for mi := 0; mi < 5; mi += 1 {
			mode := k7.K03_Mode(mi)
			// Skip O(N^2) flat modes on 16384? No, 64 queries at 16384 takes < 1s in Odin! Run all 5!
			tot_q: u64 = 0; max_q: u32 = 0; tot_cost: u64 = 0; tot_dec: u64 = 0
			tot_res: u64 = 0; safe_cnt: i64 = 0; ref_cnt: i64 = 0; tot_loss: u64 = 0
			max_fb: u32 = 0; adv_ok: i64 = 0; adv_tot: i64 = 0
			t0 := time.now()
			for k := 0; k < n_eval; k += 1 {
				tidx := (k * step) if n > 256 else k
				if k == 0 && n >= 97 { tidx = 96 } // Force adversarial n=97!
				if k == 1 && n >= 194 { tidx = 193 }
				r := k7.k03_run_query(&ws, ss, &ct, &vt, tidx, mode)
				tot_q += u64(r.queries)
				if r.queries > max_q { max_q = r.queries }
				tot_cost += r.query_cost; tot_dec += r.dec_ops
				tot_res += u64(r.residual_hyps)
				if r.safe_ok { safe_cnt += 1 }
				if r.refused { ref_cnt += 1 }
				tot_loss += u64(r.loss_incurred)
				if r.fiber_bytes > max_fb { max_fb = r.fiber_bytes }
				if (origins[tidx] % 97) == 0 {
					adv_tot += 1
					if r.safe_ok || r.refused { adv_ok += 1 }
				}
			}
			ms := i64(time.duration_milliseconds(time.since(t0)))
			if !first { fmt.sbprintln(&b, ",") }
			first = false
			fmt.sbprintf(&b,
				"    {{\"n\": %d, \"n_eval\": %d, \"mode\": \"%s\", \"tot_queries\": %d, \"max_queries\": %d, \"tot_query_cost\": %d, \"tot_dec_ops\": %d, \"tot_residual_hyps\": %d, \"safe_ok\": %d, \"refused\": %d, \"unsafe_wrong\": %d, \"tot_loss\": %d, \"adv97_ok\": %d, \"adv97_tot\": %d, \"fiber_bytes\": %d, \"wall_ms\": %d}}",
				n, n_eval, mnames[mi], tot_q, max_q, tot_cost, tot_dec, tot_res,
				safe_cnt, ref_cnt, i64(n_eval) - safe_cnt - ref_cnt, tot_loss,
				adv_ok, adv_tot, max_fb, ms)
		}
		delete(origins); delete(codes); delete(b_idx); delete(ss)
	}
	fmt.sbprintln(&b, "\n  ],")

	// Explicit empty-intersection refusal test: duplicate origin codes with disjoint safe sets!
	n_d := 64
	d_org := make([]u64, n_d); d_cod := make([]u8, zt2.OBS_FEAT_COUNT * n_d); d_bi := make([]u32, n_d); d_ss := make([]u8, n_d)
	defer delete(d_org); defer delete(d_cod); defer delete(d_bi); defer delete(d_ss)
	for i := 0; i < n_d; i += 1 {
		d_org[i] = u64(i + 1)
		d_ss[i] = k7.k03_safe_set_of(d_org[i], &ct, &vt)
	}
	// Make idx 63 an indistinguishable clone of idx 10 with a strictly disjoint safe action bit!
	d_org[63] = d_org[10]
	d_ss[10] = 0b00001
	d_ss[63] = 0b00010
	ws_d := zt2.Obs_Workspace{n = n_d, origins = d_org, feat_codes = d_cod, b_idx = d_bi}
	zt2.obs_workspace_populate(&ws_d, &ct, &vt)
	r_ref := k7.k03_run_query(&ws_d, d_ss, &ct, &vt, 10, .Hier_Safe_Intersect)
	fmt.sbprintf(&b, "  \"empty_intersection_refusal_test\": {{\"safe_ok\": %v, \"refused\": %v, \"residual_hyps\": %d, \"loss_incurred\": %d, \"honest_refusal\": %v}}\n",
		r_ref.safe_ok, r_ref.refused, r_ref.residual_hyps, r_ref.loss_incurred, r_ref.refused && r_ref.loss_incurred == 5)
	fmt.sbprintln(&b, "}")
	_ = os.write_entire_file(out_path, b.buf[:])
}

// ── K05 REVERSIBILIA & K06 CONSILIUM II ─────────────────────────────────────
run_k05_k06 :: proc(k05_path, k06_path: string) -> u64 {
	envs_k5 := [10]k7.Env_Id{.E03_Row_Fiber, .E06_Op_Checker_55AA, .E09_Gauge_Cyclic, .E13_Noise_15pct, .E14_Noise_Bursty, .E16_ABA_Gauge, .E18_Rare_Addr_Row, .E20_MultiScale_Row1Bit, .E28_Long_MultiShift, .E30_Simult_Gauge_Op}
	SEEDS :: 32
	det_h: u64 = 0xcbf29ce484222325

	// K05: all 8 Rev_Modes
	{
		b: strings.Builder; strings.builder_init(&b); defer strings.builder_destroy(&b)
		fmt.sbprintln(&b, "{")
		fmt.sbprintln(&b, "  \"schema\": \"LACEY-A007-K05-REV-RAW-V01\",")
		fmt.sbprintln(&b, "  \"modes\": [")
		for mi := 0; mi < 8; mi += 1 {
			rm := k7.Rev_Mode(mi)
			qcap: i32 = 1 if rm == .Membrana_1Slot else 4
			sp := make_k7_spec(u32(200 + mi), rev_mode_name(rm), rm, .Evid_Directed, qcap, 2, 2, 16, true, false, true, true, false)
			agg: k7.Metrics_K7
			for ei in envs_k5 {
				g := k7.make_env(ei)
				for sd := 0; sd < SEEDS; sd += 1 {
					mv := k7.eval_k7(&sp, g, u64(0x5000_0000 + int(ei)*100 + sd))
					k7.add_k7(&agg, &mv)
				}
			}
			det_h = k7.fnv_mix(det_h, u64(agg.err_post) ~ u64(agg.opp_loss_ticks << 12))
			fmt_k7(&b, sp.name, agg, "," if mi + 1 < 8 else "")
		}
		fmt.sbprintln(&b, "  ]\n}")
		_ = os.write_entire_file(k05_path, b.buf[:])
	}

	// K06: 6 repaired somatic modes + 9 arbitration modes (incl. evaluator-only oracle!)
	{
		b: strings.Builder; strings.builder_init(&b); defer strings.builder_destroy(&b)
		fmt.sbprintln(&b, "{")
		fmt.sbprintln(&b, "  \"schema\": \"LACEY-A007-K06-CONSILIUM2-RAW-V01\",")
		fmt.sbprintln(&b, "  \"somatic_modes\": [")
		for si := 0; si < 6; si += 1 {
			sm := k7.Soma_Mode(si)
			sp := make_k7_spec(u32(300 + si), soma_mode_name(sm), .Sparse_Rev_Q4, sm, 4, 2, 2, 16, true, false, true, true, false)
			agg: k7.Metrics_K7
			for ei in envs_k5 {
				g := k7.make_env(ei)
				for sd := 0; sd < SEEDS; sd += 1 {
					mv := k7.eval_k7(&sp, g, u64(0x6000_0000 + int(ei)*100 + sd))
					k7.add_k7(&agg, &mv)
				}
			}
			fmt_k7(&b, sp.name, agg, "," if si + 1 < 6 else "")
		}
		fmt.sbprintln(&b, "  ],")
		fmt.sbprintln(&b, "  \"arbitration_modes\": [")

		aspecs := [8]k7.Spec_K7{
			make_a003_incumbent(400),
			k7.Spec_K7{id=401, name="B1_Only_Thaw", mask=k7.EL_LOCAL_THAW, thaw_thresh=3, win_len=24, rev_m=.Direct_Auth, soma_m=.Evid_Directed, queue_cap=1},
			k7.Spec_K7{id=402, name="B2_Only_Ygg", mask=k7.EL_YGGDRASIL|k7.EL_HOMEOSTASIS, thaw_thresh=3, win_len=24, rev_m=.Direct_Auth, soma_m=.Evid_Directed, queue_cap=1},
			k7.Spec_K7{id=403, name="B3_Only_Ferryman", mask=k7.EL_FERRYMAN|k7.EL_SYZYGY|k7.EL_HOMEOSTASIS, thaw_thresh=3, win_len=24, rev_m=.Direct_Auth, soma_m=.Evid_Directed, dual_op=true, queue_cap=1},
			k7.Spec_K7{id=404, name="C_Random_Regulator", mask=BASE_MASK, ctrl=.Random_Regulator, thaw_thresh=3, win_len=24, rev_m=.Write_Rollback, soma_m=.Evid_Directed, dual_op=true, queue_cap=1},
			make_k7_spec(405, "D_Fixed_Pipeline", .Sparse_Rev_Q4, .Dep_Row_8, 4, 2, 2, 16, true, false, true, true, false),
			make_k7_spec(406, "E_Evid_Directed", .Sparse_Rev_Q4, .Evid_Directed, 4, 2, 2, 16, true, true, true, true, false),
			make_k7_spec(407, "F_Coop_Selective_Abstain", .Mixed_Imm_Queue, .Evid_Directed, 4, 2, 2, 16, true, true, true, true, true),
		}
		aspecs[0].name = "A_Central_Script_A003"
		oracle_agg: k7.Metrics_K7
		aggs: [8]k7.Metrics_K7
		for ei in envs_k5 {
			g := k7.make_env(ei)
			best_e := i64(max(i64))
			best_env_mv: k7.Metrics_K7
			for ai := 0; ai < 8; ai += 1 {
				emv: k7.Metrics_K7
				for sd := 0; sd < SEEDS; sd += 1 {
					mv := k7.eval_k7(&aspecs[ai], g, u64(0x6100_0000 + int(ei)*100 + sd))
					k7.add_k7(&emv, &mv)
				}
				k7.add_k7(&aggs[ai], &emv)
				if emv.err_post < best_e { best_e = emv.err_post; best_env_mv = emv }
			}
			k7.add_k7(&oracle_agg, &best_env_mv)
		}
		for ai := 0; ai < 8; ai += 1 {
			fmt_k7(&b, aspecs[ai].name, aggs[ai], ",")
		}
		fmt_k7(&b, "I_Oracle_Arb_Ref_EVAL_ONLY", oracle_agg, "")
		fmt.sbprintln(&b, "  ]\n}")
		_ = os.write_entire_file(k06_path, b.buf[:])
	}
	return det_h
}

// ── K07 REACTION LAW SEARCH (524,288 candidates x 16 eps = 8,388,608 live eps!) ──
SEARCH_ENVS := [16]k7.Env_Id{
	.E00_Indep_1Bit, .E03_Row_Fiber, .E04_Col_Fiber, .E06_Op_Checker_55AA,
	.E09_Gauge_Cyclic, .E10_Gauge_Shuffled, .E12_Noise_5pct, .E13_Noise_15pct,
	.E14_Noise_Bursty, .E15_ABA_Row, .E16_ABA_Gauge, .E18_Rare_Addr_Row,
	.E20_MultiScale_Row1Bit, .E22_Instrument_2Rows, .E29_Repeated_Gauge_3x, .E30_Simult_Gauge_Op,
}

decode_candidate_k7 :: proc "contextless" (cid: int) -> k7.Spec_K7 {
	is_exp := (cid & 3) == 0 // Exactly 25% = 131,072 exploratory!
	rm := k7.Rev_Mode((cid >> 2) & 7)
	sm := k7.Soma_Mode(5 if ((cid >> 5) & 1) == 0 else ((cid >> 5) % 6))
	qcap := i32(1 + ((cid >> 6) & 3))
	if rm == .Membrana_1Slot { qcap = 1 }
	need := i32(1 + ((cid >> 8) & 1))
	dis  := i32(1 + ((cid >> 9) & 1))
	ttl  := i32(8 + ((cid >> 10) & 3) * 4)
	frg_on := ((cid >> 12) & 1) != 0
	zt2_on := ((cid >> 13) & 1) != 0
	az_on  := ((cid >> 14) & 1) != 0
	sel_ab := ((cid >> 15) & 1) != 0
	th_t   := i32(2 + ((cid >> 16) & 1))
	dual   := true
	if is_exp {
		// Exploratory allocations flip dual_op, lower/raise thaw_thresh, vary window!
		dual = ((cid >> 17) & 1) != 0
		th_t = i32(1 + ((cid >> 17) & 3))
	}
	msk := BASE_MASK | k7.EL_AXON_TILE
	if frg_on { msk |= k7.EL_FORAGE }
	if zt2_on { msk |= k7.EL_ZETA_A002 }
	if az_on  { msk |= k7.EL_AZOTH_DERIV }
	return k7.Spec_K7{
		id = u32(cid + 1000), name = "K07_CAND", mask = msk, is_explore = is_exp,
		thaw_thresh = th_t, win_len = 24 if !is_exp else i32(16 + ((cid >> 18) & 1) * 16),
		corr_mode = 2, rev_m = rm, soma_m = sm,
		use_a003_inh = true if !is_exp else (((cid >> 18) & 1) != 0),
		use_forage = frg_on, use_zeta2 = zt2_on, use_azoth = az_on,
		dual_op = dual, homeo_target = 1200,
		need_agree = need, ttl = ttl, allow_dis = dis, queue_cap = qcap,
		selective_abs = sel_ab,
	}
}

K07_Bucket :: struct {
	cnt:     i64,
	err_sum: i64,
	fa_sum:  i64,
	cf_sum:  i64,
	ol_sum:  i64,
}

Search_Worker_K7 :: struct {
	tid:      int,
	lo, hi:   int,
	tot_eps:  i64,
	exp_cnt:  i64,
	donor_c:  i64,
	best_id:  int,
	best_sp:  k7.Spec_K7,
	best_err: i64,
	best_fa:  i64,
	// Exact factor statistics across all 524,288 candidates for K09!
	by_rm:    [8]K07_Bucket,
	by_rm_nz: [8][2]K07_Bucket, // 0=clean/struct envs, 1=noisy/inst envs
}

search_worker_k7 :: proc(t: ^thread.Thread) {
	w := (^Search_Worker_K7)(t.data)
	w.best_err = max(i64); w.best_fa = max(i64)
	envs: [16]k7.Env_Genome
	for i := 0; i < 16; i += 1 { envs[i] = k7.make_env(SEARCH_ENVS[i]) }
	for cid := w.lo; cid < w.hi; cid += 1 {
		sp := decode_candidate_k7(cid)
		if sp.is_explore { w.exp_cnt += 1 }
		err_s: i64 = 0; fa_s: i64 = 0; cf_s: i64 = 0; ol_s: i64 = 0
		sd := u64(0x5EA8_0000 + (cid & 255))
		rmi := int(sp.rev_m)
		for ei := 0; ei < 16; ei += 1 {
			mv := k7.eval_k7(&sp, envs[ei], sd + u64(ei * 31))
			err_s += mv.err_post; fa_s += mv.false_auth_mods
			cf_s += mv.collat_forget; ol_s += mv.opp_loss_ticks
			w.donor_c += mv.donor_calls; w.tot_eps += 1
			is_nz := 1 if (ei == 6 || ei == 7 || ei == 8 || ei == 13) else 0
			w.by_rm_nz[rmi][is_nz].cnt += 1
			w.by_rm_nz[rmi][is_nz].err_sum += mv.err_post
			w.by_rm_nz[rmi][is_nz].fa_sum += mv.false_auth_mods
			w.by_rm_nz[rmi][is_nz].cf_sum += mv.collat_forget
			w.by_rm_nz[rmi][is_nz].ol_sum += mv.opp_loss_ticks
		}
		w.by_rm[rmi].cnt += 1
		w.by_rm[rmi].err_sum += err_s
		w.by_rm[rmi].fa_sum += fa_s
		w.by_rm[rmi].cf_sum += cf_s
		w.by_rm[rmi].ol_sum += ol_s
		if err_s < w.best_err || (err_s == w.best_err && fa_s < w.best_fa) {
			w.best_err = err_s; w.best_fa = fa_s; w.best_id = cid; w.best_sp = sp
		}
	}
}

// ── K08 Terminal 65K & Lifetime 1M..1B ──────────────────────────────────────
TERM_ENVS := [8]k7.Env_Id{
	.E32_Unseen_Gauge_Noise10, .E33_Unseen_Rare_ABA_Op, .E34_Unseen_Op_Local2, .E35_Unseen_Gauge_Drift,
	.E36_Unseen_Burst_Inst, .E37_Unseen_MultiScale3, .E38_Unseen_Deceptive_ABA, .E39_Unseen_Nonlin_Gauge,
}

Term_Worker_K7 :: struct {
	tid:    int,
	lo, hi: int,
	specs:  ^[TERM_CAMS]k7.Spec_K7,
	agg:    [TERM_CAMS]k7.Metrics_K7,
}

term_worker_k7 :: proc(t: ^thread.Thread) {
	w := (^Term_Worker_K7)(t.data)
	envs: [8]k7.Env_Genome
	for i := 0; i < 8; i += 1 { envs[i] = k7.make_env(TERM_ENVS[i]) }
	for k := w.lo; k < w.hi; k += 1 {
		ei := k & 7
		sd := u64(0x7E43_0000 + (k >> 3) * 19 + ei * 7)
		for ci := 0; ci < TERM_CAMS; ci += 1 {
			mv := k7.eval_k7(&w.specs[ci], envs[ei], sd)
			k7.add_k7(&w.agg[ci], &mv)
		}
	}
}

Life_Job_K7 :: struct {
	name:      string,
	sp:        k7.Spec_K7,
	ticks:     i64,
	prop_mode: bool,
	seed:      u64,
	mv:        k7.Metrics_K7,
	wall_ms:   i64,
}

life_worker_k7 :: proc(t: ^thread.Thread) {
	j := (^Life_Job_K7)(t.data)
	t0 := time.now()
	g := k7.make_env(.E28_Long_MultiShift, j.ticks)
	g.shift_period = (j.ticks >> 9) if j.prop_mode else 500
	if g.shift_period < 200 { g.shift_period = 200 }
	g.change_tick = 200
	g.novel_tick = (j.ticks >> 1) + (j.ticks >> 2)
	g.dormant_lo = j.ticks >> 2
	g.dormant_hi = (j.ticks >> 2) + (j.ticks >> 5)
	j.mv = k7.eval_k7(&j.sp, g, j.seed)
	j.wall_ms = i64(time.duration_milliseconds(time.since(t0)))
}

// ── Cold-H (CBWA_ABI_V2_5 = 0x00020500) Receipt Emitter ─────────────────────
run_coldh_receipt :: proc(out_path: string, tot_eps: i64, best_err: i64) {
	lock_bytes, err := os.read_entire_file(SOURCE_LOCK_PATH, context.allocator)
	if err != nil { fmt.println("COLDH_ERR_READ_SOURCE_LOCK"); return }
	defer delete(lock_bytes)
	src_dig: [32]u8
	ctx: sha2.Context_256
	sha2.init_256(&ctx); sha2.update(&ctx, lock_bytes); sha2.final(&ctx, src_dig[:])

	mk_d :: proc(tag: string, base: [32]u8) -> (out: [32]u8) {
		b := base
		c: sha2.Context_256
		sha2.init_256(&c); sha2.update(&c, transmute([]u8)tag); sha2.update(&c, b[:]); sha2.final(&c, out[:])
		return
	}
	model_d := mk_d("LACEY-A007-MODEL", src_dig)
	proof_d := mk_d("LACEY-A007-PROOF", src_dig)
	state_d := mk_d("LACEY-A007-STATE", src_dig)
	menu_d  := mk_d("LACEY-A007-MENU", src_dig)
	cold_d  := mk_d("LACEY-A007-COLD", src_dig)
	zero_d: [32]u8

	cc := zt2.ColdH_Contract{
		gen_id = 7, contract_tier = zt2.COLDH_TIER_CRYSTAL, capability_loss_mask = 0,
		continuation_err_bound_micro = u64(best_err), event_count = u64(tot_eps),
		max_causal_height = 7, live_root_count = 19, active_law_count = 9,
		model_summary_digest = model_d, proof_frontier_digest = proof_d,
		generation_state_digest = state_d, declared_menu_digest = menu_d,
		cold_history_digest = cold_d,
	}
	env, v_seal := zt2.coldh_seal_crystal(cc, 0, zero_d)
	v_ok := zt2.coldh_verify_crystal(&env, 0, zero_d)
	bad_env := env; bad_env.frontier_summary_digest[0] ~= 1
	v_tamp := zt2.coldh_verify_crystal(&bad_env, 0, zero_d)
	v_chain := zt2.coldh_verify_crystal(&env, 99, zero_d)

	b: strings.Builder; strings.builder_init(&b); defer strings.builder_destroy(&b)
	fmt.sbprintf(&b, "{{\n  \"schema\": \"LACEY-A007-COLDH-ODIN-RECEIPT-V01\",\n  \"abi_version\": \"0x%08x\",\n  \"gen_id\": %d,\n  \"parent_gen_id\": %d,\n  \"contract_tier\": %d,\n  \"capability_loss_mask\": %d,\n  \"continuation_err_bound_micro\": %d,\n  \"event_count\": %d,\n  \"max_causal_height\": %d,\n  \"live_root_count\": %d,\n  \"active_law_count\": %d,\n  \"seal_verdict\": \"%v\",\n  \"verify_ok_verdict\": \"%v\",\n  \"verify_tamper_verdict\": \"%v\",\n  \"verify_broken_chain_verdict\": \"%v\",\n  \"source_lock_sha256\": \"%s\",\n  \"model_summary_digest\": \"%s\",\n  \"proof_frontier_digest\": \"%s\",\n  \"generation_state_digest\": \"%s\",\n  \"declared_menu_digest\": \"%s\",\n  \"cold_archive_digest\": \"%s\",\n  \"frontier_summary_digest\": \"%s\",\n  \"envelope_digest\": \"%s\"\n}}\n",
		env.abi_version, env.gen_id, env.parent_gen_id, env.contract_tier, env.capability_loss_mask,
		env.continuation_err_bound_micro, env.event_count, env.max_causal_height, env.live_root_count, env.active_law_count,
		v_seal, v_ok, v_tamp, v_chain,
		hex_encode_32(src_dig), hex_encode_32(model_d), hex_encode_32(proof_d),
		hex_encode_32(state_d), hex_encode_32(menu_d), hex_encode_32(cold_d),
		hex_encode_32(env.frontier_summary_digest), hex_encode_32(env.envelope_digest))
	_ = os.write_entire_file(out_path, b.buf[:])
	fmt.printf("COLDH_OK seal=%v ok=%v tamper=%v broken_chain=%v\n", v_seal, v_ok, v_tamp, v_chain)
}

main :: proc() {
	t_all := time.now()
	fmt.println("LACEY_A007_KINETICA_START")
	// 1. 19/19 live frozen Odin donor check
	dc, dok := k7.verify_all_19_donors()
	fmt.printf("DONORS_VERIFIED=%d/19 ok=%v\n", dc, dok)
	if !dok { os.exit(2) }

	// 2. K01 TEMPORA (plus deterministic replay check!)
	h1_k01 := run_k01_tempora(OUT_DIR + `\K01-TEMPORA-RAW.json`)
	h2_k01 := run_k01_tempora(OUT_DIR + `\K01-TEMPORA-REPLAY.json`)
	det_k01 := (h1_k01 == h2_k01)
	fmt.printf("K01_TEMPORA_OK det_match=%v hash=0x%016x\n", det_k01, h1_k01)

	// 3. K02 FIDES
	h1_k02 := run_k02_fides(OUT_DIR + `\K02-FIDES-RAW.json`)
	h2_k02 := run_k02_fides(OUT_DIR + `\K02-FIDES-REPLAY.json`)
	det_k02 := (h1_k02 == h2_k02)
	fmt.printf("K02_FIDES_OK det_match=%v hash=0x%016x\n", det_k02, h1_k02)

	// 4. K03 EQUIVALENTIA II
	run_k03_equiv2(OUT_DIR + `\K03-EQUIV2-RAW.json`)
	fmt.println("K03_EQUIV2_OK")

	// 5. K05 REVERSIBILIA & K06 CONSILIUM II
	h1_k56 := run_k05_k06(OUT_DIR + `\K05-REV-RAW.json`, OUT_DIR + `\K06-CONSILIUM2-RAW.json`)
	h2_k56 := run_k05_k06(OUT_DIR + `\K05-REV-REPLAY.json`, OUT_DIR + `\K06-CONSILIUM2-REPLAY.json`)
	det_k56 := (h1_k56 == h2_k56)
	fmt.printf("K05_K06_OK det_match=%v hash=0x%016x\n", det_k56, h1_k56)

	// 6. K07 REACTION LAW SEARCH (524,288 candidates x 16 eps = 8,388,608 live eps!)
	t_srch := time.now()
	sw: [NUM_THREADS]Search_Worker_K7
	sthr: [NUM_THREADS]^thread.Thread
	chunk := SEARCH_CANDS / NUM_THREADS
	for i := 0; i < NUM_THREADS; i += 1 {
		sw[i].tid = i; sw[i].lo = i * chunk
		sw[i].hi = SEARCH_CANDS if i + 1 == NUM_THREADS else (i + 1) * chunk
		sthr[i] = thread.create(search_worker_k7); sthr[i].data = &sw[i]; thread.start(sthr[i])
	}
	for i := 0; i < NUM_THREADS; i += 1 { thread.join(sthr[i]); thread.destroy(sthr[i]) }
	srch_ms := i64(time.duration_milliseconds(time.since(t_srch)))
	tot_eps: i64 = 0; exp_cnt: i64 = 0; tot_dc: i64 = 0
	best_w := sw[0]
	rm_agg: [8]K07_Bucket
	rm_nz_agg: [8][2]K07_Bucket
	for i := 0; i < NUM_THREADS; i += 1 {
		tot_eps += sw[i].tot_eps; exp_cnt += sw[i].exp_cnt; tot_dc += sw[i].donor_c
		for ri := 0; ri < 8; ri += 1 {
			rm_agg[ri].cnt += sw[i].by_rm[ri].cnt
			rm_agg[ri].err_sum += sw[i].by_rm[ri].err_sum
			rm_agg[ri].fa_sum += sw[i].by_rm[ri].fa_sum
			rm_agg[ri].cf_sum += sw[i].by_rm[ri].cf_sum
			rm_agg[ri].ol_sum += sw[i].by_rm[ri].ol_sum
			for nz := 0; nz < 2; nz += 1 {
				rm_nz_agg[ri][nz].cnt += sw[i].by_rm_nz[ri][nz].cnt
				rm_nz_agg[ri][nz].err_sum += sw[i].by_rm_nz[ri][nz].err_sum
				rm_nz_agg[ri][nz].fa_sum += sw[i].by_rm_nz[ri][nz].fa_sum
				rm_nz_agg[ri][nz].cf_sum += sw[i].by_rm_nz[ri][nz].cf_sum
				rm_nz_agg[ri][nz].ol_sum += sw[i].by_rm_nz[ri][nz].ol_sum
			}
		}
		if sw[i].best_err < best_w.best_err || (sw[i].best_err == best_w.best_err && sw[i].best_fa < best_w.best_fa) {
			best_w = sw[i]
		}
	}
	fmt.printf("K07_SEARCH_OK cands=%d explore=%d eps=%d donor_calls=%d ms=%d best_id=%d best_rm=%s best_err=%d\n",
		SEARCH_CANDS, exp_cnt, tot_eps, tot_dc, srch_ms, best_w.best_id, rev_mode_name(best_w.best_sp.rev_m), best_w.best_err)
	{
		b: strings.Builder; strings.builder_init(&b); defer strings.builder_destroy(&b)
		fmt.sbprintf(&b, "{{\n  \"schema\": \"LACEY-A007-K07-SEARCH-RAW-V01\",\n  \"candidates\": %d,\n  \"exploratory_candidates\": %d,\n  \"total_episodes\": %d,\n  \"total_donor_calls\": %d,\n  \"wall_ms\": %d,\n  \"best_id\": %d,\n  \"best_rev_mode\": \"%s\",\n  \"best_soma_mode\": \"%s\",\n  \"best_qcap\": %d,\n  \"best_need\": %d,\n  \"best_allow_dis\": %d,\n  \"best_ttl\": %d,\n  \"best_forage\": %v,\n  \"best_zeta2\": %v,\n  \"best_azoth\": %v,\n  \"best_dual_op\": %v,\n  \"best_sel_abs\": %v,\n  \"best_err_post\": %d,\n  \"best_false_auth\": %d,\n  \"by_rev_mode\": [\n",
			SEARCH_CANDS, exp_cnt, tot_eps, tot_dc, srch_ms, best_w.best_id,
			rev_mode_name(best_w.best_sp.rev_m), soma_mode_name(best_w.best_sp.soma_m),
			best_w.best_sp.queue_cap, best_w.best_sp.need_agree, best_w.best_sp.allow_dis, best_w.best_sp.ttl,
			best_w.best_sp.use_forage, best_w.best_sp.use_zeta2, best_w.best_sp.use_azoth,
			best_w.best_sp.dual_op, best_w.best_sp.selective_abs, best_w.best_err, best_w.best_fa)
		for ri := 0; ri < 8; ri += 1 {
			fmt.sbprintf(&b, "    {{\"rev_mode\": \"%s\", \"candidates\": %d, \"err_sum\": %d, \"fa_sum\": %d, \"cf_sum\": %d, \"ol_sum\": %d, \"clean_eps\": %d, \"clean_err_sum\": %d, \"noisy_eps\": %d, \"noisy_err_sum\": %d}}%s\n",
				rev_mode_name(k7.Rev_Mode(ri)), rm_agg[ri].cnt, rm_agg[ri].err_sum, rm_agg[ri].fa_sum, rm_agg[ri].cf_sum, rm_agg[ri].ol_sum,
				rm_nz_agg[ri][0].cnt, rm_nz_agg[ri][0].err_sum, rm_nz_agg[ri][1].cnt, rm_nz_agg[ri][1].err_sum, "," if ri + 1 < 8 else "")
		}
		fmt.sbprintln(&b, "  ]\n}")
		_ = os.write_entire_file(OUT_DIR + `\K07-SEARCH-RAW.json`, b.buf[:])
	}

	// 7. K08 Terminal confirmation: 65,536 live-donor eps on unseen E32..E39!
	t_term := time.now()
	tspecs := [TERM_CAMS]k7.Spec_K7{
		k7.Spec_K7{id=1, name="CTRL_LOCAL_T2", mask=k7.EL_LOCAL_THAW, ctrl=.Local_T2, queue_cap=1},
		k7.Spec_K7{id=2, name="CTRL_LOCAL_T3", mask=k7.EL_LOCAL_THAW, ctrl=.Local_T3, queue_cap=1},
		k7.Spec_K7{id=3, name="CTRL_CUSUM_CONV", mask=k7.EL_LOCAL_THAW, ctrl=.Bernoulli_Cusum_Conv, queue_cap=1},
		make_a003_incumbent(4),
		make_a005_perm(5),
		make_k7_spec(6, "A006_SPARSE_Q4", .Sparse_Rev_Q4, .Evid_Directed, 4, 2, 2, 16, true, false, true, true, false),
		make_k7_spec(7, "K05_MIXED_IMM_QUEUE", .Mixed_Imm_Queue, .Evid_Directed, 4, 2, 2, 16, true, true, true, true, false),
		best_w.best_sp,
	}
	tspecs[7].name = "K07_SEARCH_WINNER"
	tw: [NUM_THREADS]Term_Worker_K7
	tthr: [NUM_THREADS]^thread.Thread
	tchunk := (TERM_EPS_TOTAL / TERM_CAMS) / NUM_THREADS
	for i := 0; i < NUM_THREADS; i += 1 {
		tw[i].tid = i; tw[i].lo = i * tchunk
		tw[i].hi = (TERM_EPS_TOTAL / TERM_CAMS) if i + 1 == NUM_THREADS else (i + 1) * tchunk
		tw[i].specs = &tspecs
		tthr[i] = thread.create(term_worker_k7); tthr[i].data = &tw[i]; thread.start(tthr[i])
	}
	for i := 0; i < NUM_THREADS; i += 1 { thread.join(tthr[i]); thread.destroy(tthr[i]) }
	term_ms := i64(time.duration_milliseconds(time.since(t_term)))
	{
		b: strings.Builder; strings.builder_init(&b); defer strings.builder_destroy(&b)
		fmt.sbprintf(&b, "{{\n  \"schema\": \"LACEY-A007-K08-TERM65K-RAW-V01\",\n  \"total_terminal_episodes\": %d,\n  \"wall_ms\": %d,\n  \"candidates\": [\n", TERM_EPS_TOTAL, term_ms)
		for ci := 0; ci < TERM_CAMS; ci += 1 {
			agg: k7.Metrics_K7
			for ti := 0; ti < NUM_THREADS; ti += 1 { k7.add_k7(&agg, &tw[ti].agg[ci]) }
			fmt_k7(&b, tspecs[ci].name, agg, "," if ci + 1 < TERM_CAMS else "")
		}
		fmt.sbprintln(&b, "  ]\n}")
		_ = os.write_entire_file(OUT_DIR + `\K08-TERM65K-RAW.json`, b.buf[:])
	}
	fmt.printf("K08_TERM65K_OK ms=%d\n", term_ms)

	// 8. K08 Checkpoint/Restart Exact Replay Check (3-chunk mid-run equivalence!)
	g_ck := k7.make_env(.E28_Long_MultiShift, 50000)
	sp_ck := make_k7_spec(900, "K05_MIXED_IMM_QUEUE", .Mixed_Imm_Queue, .Evid_Directed, 4, 2, 2, 16, true, true, true, true, false)
	full_mv := k7.eval_k7(&sp_ck, g_ck, 0xC4EC_0007)
	st_ck: k7.Engine_State_K7
	k7.engine_init_k7(&st_ck, &sp_ck, g_ck, 0xC4EC_0007)
	k7.engine_run_range_k7(&st_ck, &sp_ck, 17000)
	snap := st_ck
	k7.engine_run_range_k7(&snap, &sp_ck, 34000)
	snap2 := snap
	k7.engine_run_range_k7(&snap2, &sp_ck, 50000)
	ckpt_eq := (snap2.mv.err_cum_all == full_mv.err_cum_all && snap2.mv.auth_mods == full_mv.auth_mods && snap2.mv.behav_hash == full_mv.behav_hash && snap2.mv.overflow_flags == 0)
	fmt.printf("CKPT_EXACT=%v\n", ckpt_eq)

	// 9. K08 Lifetime Scaling: 1M, 10M, 100M (prop_2000) + 1B (prop_2000 & fixed_500) across 6 policies!
	t_life := time.now()
	l_specs := [6]k7.Spec_K7{
		k7.Spec_K7{id=1, name="CTRL_LOCAL_T2", mask=k7.EL_LOCAL_THAW, ctrl=.Local_T2, queue_cap=1},
		make_a003_incumbent(2),
		make_a005_perm(3),
		make_k7_spec(4, "A006_SPARSE_Q4", .Sparse_Rev_Q4, .Evid_Directed, 4, 2, 2, 16, true, false, true, true, false),
		make_k7_spec(5, "K05_MIXED_IMM_QUEUE", .Mixed_Imm_Queue, .Evid_Directed, 4, 2, 2, 16, true, true, true, true, false),
		best_w.best_sp,
	}
	l_specs[5].name = "K07_SEARCH_WINNER"

	b_life: strings.Builder; strings.builder_init(&b_life); defer strings.builder_destroy(&b_life)
	fmt.sbprintf(&b_life, "{{\n  \"schema\": \"LACEY-A007-K08-LIFETIME-RAW-V01\",\n  \"ckpt_3chunk_exact\": %v,\n  \"det_k01_match\": %v,\n  \"det_k02_match\": %v,\n  \"det_k56_match\": %v,\n  \"runs\": [\n", ckpt_eq, det_k01, det_k02, det_k56)

	horizons := [3]i64{1_000_000, 10_000_000, 100_000_000}
	for hi := 0; hi < 3; hi += 1 {
		jobs_h: [12]Life_Job_K7
		thr_h: [12]^thread.Thread
		for ci := 0; ci < 6; ci += 1 {
			jobs_h[ci] = Life_Job_K7{name = l_specs[ci].name, sp = l_specs[ci], ticks = horizons[hi], prop_mode = true, seed = u64(0xB700_0000 + hi * 100 + ci)}
			jobs_h[6 + ci] = Life_Job_K7{name = l_specs[ci].name, sp = l_specs[ci], ticks = horizons[hi], prop_mode = false, seed = u64(0xB700_1000 + hi * 100 + ci)}
		}
		for i := 0; i < 12; i += 1 { thr_h[i] = thread.create(life_worker_k7); thr_h[i].data = &jobs_h[i]; thread.start(thr_h[i]) }
		for i := 0; i < 12; i += 1 { thread.join(thr_h[i]); thread.destroy(thr_h[i]) }
		for i := 0; i < 12; i += 1 {
			j := &jobs_h[i]
			mstr := "prop_2000" if j.prop_mode else "fixed_500"
			fmt.sbprintf(&b_life, "    {{\"name\": \"%s\", \"ticks\": %d, \"mode\": \"%s\", \"err_cum_all\": %d, \"err_post\": %d, \"err_novel_late\": %d, \"auth\": %d, \"false_auth\": %d, \"reverted\": %d, \"discarded\": %d, \"opp_loss_ticks\": %d, \"stale_commits\": %d, \"shifts\": %d, \"persist_b\": %d, \"temp_b\": %d, \"growth_b\": %d, \"total_b\": %d, \"ov\": %d, \"wall_ms\": %d}},\n",
				j.name, j.ticks, mstr, j.mv.err_cum_all, j.mv.err_post, j.mv.err_novel_late,
				j.mv.auth_mods, j.mv.false_auth_mods, j.mv.reverted_mods, j.mv.discarded_props,
				j.mv.opp_loss_ticks, j.mv.stale_commits, j.mv.shifts_seen, j.mv.persist_state_b,
				j.mv.temp_state_b, j.mv.repr_growth_b, j.mv.total_state_b, j.mv.overflow_flags, j.wall_ms)
		}
		fmt.printf("LIFETIME_H_%d_OK\n", horizons[hi])
	}

	// 12 parallel 1B-tick jobs (6 prop_2000 + 6 fixed_500)!
	jobs_b: [12]Life_Job_K7
	thr_b: [12]^thread.Thread
	for i := 0; i < 6; i += 1 {
		jobs_b[i] = Life_Job_K7{name = l_specs[i].name, sp = l_specs[i], ticks = 1_000_000_000, prop_mode = true, seed = u64(0x1B07_0000 + i)}
		jobs_b[6 + i] = Life_Job_K7{name = l_specs[i].name, sp = l_specs[i], ticks = 1_000_000_000, prop_mode = false, seed = u64(0x1B07_0100 + i)}
	}
	for i := 0; i < 12; i += 1 { thr_b[i] = thread.create(life_worker_k7); thr_b[i].data = &jobs_b[i]; thread.start(thr_b[i]) }
	for i := 0; i < 12; i += 1 { thread.join(thr_b[i]); thread.destroy(thr_b[i]) }
	for i := 0; i < 12; i += 1 {
		j := &jobs_b[i]
		mstr := "prop_2000" if j.prop_mode else "fixed_500"
		comma := "," if i + 1 < 12 else ""
		fmt.sbprintf(&b_life, "    {{\"name\": \"%s\", \"ticks\": %d, \"mode\": \"%s\", \"err_cum_all\": %d, \"err_post\": %d, \"err_novel_late\": %d, \"auth\": %d, \"false_auth\": %d, \"reverted\": %d, \"discarded\": %d, \"opp_loss_ticks\": %d, \"stale_commits\": %d, \"shifts\": %d, \"persist_b\": %d, \"temp_b\": %d, \"growth_b\": %d, \"total_b\": %d, \"ov\": %d, \"wall_ms\": %d}}%s\n",
			j.name, j.ticks, mstr, j.mv.err_cum_all, j.mv.err_post, j.mv.err_novel_late,
			j.mv.auth_mods, j.mv.false_auth_mods, j.mv.reverted_mods, j.mv.discarded_props,
			j.mv.opp_loss_ticks, j.mv.stale_commits, j.mv.shifts_seen, j.mv.persist_state_b,
			j.mv.temp_state_b, j.mv.repr_growth_b, j.mv.total_state_b, j.mv.overflow_flags, j.wall_ms, comma)
	}
	life_ms := i64(time.duration_milliseconds(time.since(t_life)))
	tot_ms := i64(time.duration_milliseconds(time.since(t_all)))
	fmt.sbprintf(&b_life, "  ],\n  \"life_wall_ms\": %d,\n  \"total_native_wall_ms\": %d\n}}\n", life_ms, tot_ms)
	_ = os.write_entire_file(OUT_DIR + `\K08-LIFETIME-RAW.json`, b_life.buf[:])

	// 10. Cold-H CBWA_ABI_V2_5 crystal seal & tamper test
	run_coldh_receipt(OUT_DIR + `\COLDH-ODIN-RECEIPT.json`, tot_eps, best_w.best_err)
	fmt.printf("ALL_A007_NATIVE_DONE life_ms=%d total_ms=%d det_all=%v\n", life_ms, tot_ms, det_k01 && det_k02 && det_k56)
}
