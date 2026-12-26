package glasswing_tempest_a002

// Glasswing v5 Frontiers Benchmark Harness (V5-1..V5-5 + Stretch MetaWingV5)
// Zero floats, zero heap allocation, zero raw example buffer, zero oracle.
// Fresh held-out seeds 701..732 for all v5 headline claims; paired seeds strictly for non-regression.
// Tag: Tempest.

import "core:fmt"
import "core:strings"

@(private) g_v5_X:     [8192]u32
@(private) g_v5_y:     [8192]i8
@(private) g_v5_bt3:   GW_BoolTensor3
@(private) g_v5_bt12:  GW_BoolTensor12
@(private) g_v5_tw4:   GW_TinyWing
@(private) g_v5_tw5a:  GW_TinyWingV5
@(private) g_v5_tw5b:  GW_TinyWingV5
@(private) g_v5_mw4:   GW_MetaWingV4
@(private) g_v5_mw5:   GW_MetaWingV5

GW_V5_Ocellus_Summary :: struct {
	receipts:                 [16]Ocellus_Receipt,
	count:                    int,
	gauge_13_tie_confirmed:   bool,
	gauge_swap_tie_confirmed: bool,
	causal_refused:           bool,
	missing_witness_refused:  bool,
	missing_hyp_contested:    bool,
	dormant_shelter_neither:  bool,
	s256_perm_invariant:      bool,
	cusum_settling_neither:   bool,
	lut6_escalation_witness:  bool,
}

GW_V5_Summary :: struct {
	rows:                  int,
	tw5_bytes:             int,
	tw4_bytes:             int,
	bt3_bytes:             int,
	t3bank_bytes:          int,
	lut6_bytes:            int,
	cusum_bytes:           int,
	tsc_bytes:             int,
	leakage_5k_ok:         int,
	stat_fa_single:        int,
	stat_fa_fast:          int,
	stat_fa_slow:          int,
	abrupt_det:            int,
	abrupt_mean_lat_x100:  int,
	ramp_a001_det:         int,
	ramp_a001_last256_bps: int,
	ramp_oneshot_last256:  int,
	ramp_v5_det:           int,
	ramp_v5_relock:        int,
	ramp_v5_last256_bps:   int,
	mild20_single_det:     int,
	mild20_tsc_det:        int,
	decoy_off_exact:       int,
	decoy_anti_exact:      int,
	decoy_dual_exact:      int,
	ov2_dual_exact:        int,
	t3_full_off_exact:     int,
	t3_full_anti_exact:    int,
	t3_full_dual_exact:    int,
	t3_full_total:         int,
	pure3xor_v4_last256:   int,
	pure3xor_v5_last256:   int,
	joint_v4_last256:      int,
	joint_v5_last256:      int,
	unbal_v4_last256:      int,
	unbal_v5_last256:      int,
	paired_v4_last256:     int,
	paired_v5_last256:     int,
	newsk_v4_last256:      int,
	newsk_v5_last256:      int,
	ltf_true_maj5_esc:     int,
	ltf_21111_bps:         int,
	ltf_321mm_bps:         int,
	ltf_42111_nores_bps:   int,
	ltf_42111_nores_sup:   int,
	ltf_42111_res_bps:     int,
	ltf_42111_res_sup:     int,
	nonmaj_mixed_bps:      int,
	v55_torture_last256:   int,
	v55_torture_stall_cnt: int,
	mw4_tail512_bps:       int,
	mw4_alarms:            i64,
	mw4_cost:              i64,
	mw5_tail512_bps:       int,
	mw5_alarms:            i64,
	mw5_cost:              i64,
	mw5_sh_hits:           i64,
	mw5_fresh_tail512_bps: int,
	mw5_fresh_alarms:      i64,
	mw5_fresh_cost:        i64,
	ocellus:               GW_V5_Ocellus_Summary,
	mother_sha256_hex:     [64]u8,
}

@(private)
v5_rand_x24 :: #force_inline proc "contextless" (r: ^GW_Rng) -> u32 {
	return gw_rng_next(r) & 0xFF_FFFF
}

@(private)
v5_pct_err :: #force_inline proc "contextless" (err, den: i64) -> int {
	return int(((den - err) * 10000) / den) if den != 0 else 0
}

@(private)
v5_pct_ok :: #force_inline proc "contextless" (ok, den: i64) -> int {
	return int((ok * 10000) / den) if den != 0 else 0
}

@(private)
v5_push_oc :: proc "contextless" (os: ^GW_V5_Ocellus_Summary, r: Ocellus_Receipt) {
	if os.count < len(os.receipts) {
		os.receipts[os.count] = r
		os.count += 1
	}
}

@(private)
v5_eval_triple :: #force_inline proc "contextless" (x: u32, a, b, c: GW_Maj) -> int {
	return gw_maj_eval_pm1(a, x) * gw_maj_eval_pm1(b, x) * gw_maj_eval_pm1(c, x)
}

@(private)
v5_binomial20 :: proc "contextless" (r: ^GW_Rng, p_pct: int) -> int {
	errs := 0
	for _ in 0..<20 {
		if gw_rng_pick(r, 100) < p_pct { errs += 1 }
	}
	return errs
}

// ============================================================================
// V5-1: Frontier 1 — Frozen-Baseline CUSUM + Rolling Settle-Gate
// ============================================================================
gw_v5_suite1_cusum :: proc(sb: ^strings.Builder, sum: ^GW_V5_Summary) {
	// 1a. Stationary control: 300 x 5,000 = 1,500,000 ticks across p0 in {1%, 3%, 5%}.
	lanes := [3]struct{ name: string, slack: i32, thresh: i32 }{
		{"single_512_6400", 512,  6400},
		{"fast_1024_4096",  1024, 4096},
		{"slow_384_7168",   384,  7168},
	}
	p0s := [3]int{1, 3, 5}
	for li in 0..<3 {
		fa := 0
		for pi in 0..<3 {
			p_pct := p0s[pi]
			for s in 0..<100 {
				r := GW_Rng{x = u32(10000 + pi * 1000 + s) * 2654435761}
				g: GW_Cusum_Gate
				gw_cusum_init(&g, lanes[li].slack, lanes[li].thresh, i32(p_pct * 20 * 256 / 100))
				for t in 0..<5000 {
					e := v5_binomial20(&r, p_pct)
					if gw_cusum_step(&g, e, 64, t) {
						fa += 1
						break
					}
				}
			}
		}
		if li == 0 { sum.stat_fa_single = fa }
		else if li == 1 { sum.stat_fa_fast = fa }
		else { sum.stat_fa_slow = fa }
		fmt.sbprintf(sb, "v5_1_cusum,stationary_1.5M_p1_3_5,%s,300,fa=%d,0,0,0,PASS_ZERO_FA=%v\n",
			lanes[li].name, fa, fa == 0)
		sum.rows += 1
	}

	// 1b. Mild 20% gradual drift ramp (32 fresh seeds 701..732, binomial p0=2% -> 20% over 512 ticks).
	{
		det_s, det_ts := 0, 0
		for seed in 701..<733 {
			r := GW_Rng{x = u32(seed) * 99991 + 2020}
			gs: GW_Cusum_Gate
			ts: GW_Two_Speed_Cusum
			gw_cusum_init(&gs, 512, 6400, 0)
			gw_tsc_init(&ts, 0)
			fs, fts := false, false
			for t in 0..<2560 {
				p_pct := 2 if t < 1024 else (20 if t >= 1536 else 2 + ((t - 1024) * 18) / 512)
				e := v5_binomial20(&r, p_pct)
				if !fs && gw_cusum_step(&gs, e, 64, t) { fs = true }
				if !fts {
					al, _ := gw_tsc_step(&ts, e, 64, t)
					if al { fts = true }
				}
			}
			if fs { det_s += 1 }
			if fts { det_ts += 1 }
		}
		sum.mild20_single_det = det_s
		sum.mild20_tsc_det = det_ts
		fmt.sbprintf(sb, "v5_1_cusum,mild_20pct_ramp,single_vs_twospeed,32,single=%d,twospeed=%d,0,0,p0_2_to_20pct_512t\n",
			det_s, det_ts)
		sum.rows += 1
	}

	// 1c. Real TinyWingV5 abrupt swap latency (32 fresh seeds 701..732, P0(A) -> P1(AB)).
	{
		det := 0
		lat_sum := 0
		for seed in 701..<733 {
			r := GW_Rng{x = u32(seed) * 775729 + 111}
			pa, pb: GW_Pool
			gw_pool_init(&pa, &r)
			gw_pool_init(&pb, &r)
			pp: [2][2]GW_Program
			for i in 0..<2 { for j in 0..<2 { gw_program_init(&pp[i][j], &r, false, 0) } }
			mix := gw_rng_next(&r) & 4095
			for gw_pop32(mix) != 6 { mix = gw_rng_next(&r) & 4095 }
			gw_tw5_reset(&g_v5_tw5a, true, true, true, true, true, true, false)
			for _ in 0..<2048 {
				x := v5_rand_x24(&r); c := gw_rng_pick(&r, 2)
				gw_tw5_step(&g_v5_tw5a, x, c, gw_program_label(&pp[0][c], x, &pa, &pb, 0))
			}
			a0 := g_v5_tw5a.cusum_alarms
			lat := -1
			for t in 1..=256 {
				x := v5_rand_x24(&r); c := gw_rng_pick(&r, 2)
				gw_tw5_step(&g_v5_tw5a, x, c, gw_program_label(&pp[1][c], x, &pa, &pb, mix))
				if lat < 0 && g_v5_tw5a.cusum_alarms > a0 { lat = t; break }
			}
			if lat > 0 { det += 1; lat_sum += lat }
		}
		mean_x100 := (lat_sum * 100) / det if det > 0 else 99999
		sum.abrupt_det = det
		sum.abrupt_mean_lat_x100 = mean_x100
		fmt.sbprintf(sb, "v5_1_cusum,abrupt_swap_P0A_to_P1AB,tinywing_v5_twospeed,32,det=%d,lat_x100=%d,0,0,fresh_701_732\n",
			det, mean_x100)
		sum.rows += 1
	}

	// 1d. Real gradual 512-tick ramp P0(A) -> P1(AB) + 2,048 post-ramp ticks (32 fresh seeds 701..732).
	// Compare: (0) a001 armed4, (1) v5 one-shot CUSUM (no settle-gate), (2) v5 CUSUM + Settle-Gate!
	mnames := [3]string{"a001_armed4", "v5_oneshot_cusum", "v5_cusum_settle_gate"}
	for mi in 0..<3 {
		det, relocks, flushes: i64
		e_l256, n_l256, e_all, n_all: i64
		for seed in 701..<733 {
			r := GW_Rng{x = u32(seed) * 775729}
			pa, pb: GW_Pool
			gw_pool_init(&pa, &r)
			gw_pool_init(&pb, &r)
			pp: [2][2]GW_Program
			for i in 0..<2 { for j in 0..<2 { gw_program_init(&pp[i][j], &r, false, 0) } }
			mix := gw_rng_next(&r) & 4095
			for gw_pop32(mix) != 6 { mix = gw_rng_next(&r) & 4095 }

			if mi == 0 {
				gw_tw_reset(&g_v5_tw4, true, true, true, true)
				for _ in 0..<2048 {
					x := v5_rand_x24(&r); c := gw_rng_pick(&r, 2)
					gw_tw_step(&g_v5_tw4, x, c, gw_program_label(&pp[0][c], x, &pa, &pb, 0))
				}
				sh0 := g_v5_tw4.shifts
				for t in 0..<512 {
					x := v5_rand_x24(&r); c := gw_rng_pick(&r, 2)
					use_new := gw_rng_pick(&r, 512) < t
					gw_tw_step(&g_v5_tw4, x, c, gw_program_label(&pp[1 if use_new else 0][c], x, &pa, &pb, mix if use_new else 0))
				}
				if g_v5_tw4.shifts > sh0 { det += 1 }
				for t in 0..<2048 {
					x := v5_rand_x24(&r); c := gw_rng_pick(&r, 2)
					y := gw_program_label(&pp[1][c], x, &pa, &pb, mix)
					pr := gw_tw_step(&g_v5_tw4, x, c, y)
					eb := i64(gw_pop32(pr.word ~ y))
					e_all += eb; n_all += 20
					if t >= 1792 { e_l256 += eb; n_l256 += 20 }
				}
			} else {
				use_sg := (mi == 2)
				gw_tw5_reset(&g_v5_tw5a, true, true, true, true, true, use_sg, false)
				for _ in 0..<2048 {
					x := v5_rand_x24(&r); c := gw_rng_pick(&r, 2)
					gw_tw5_step(&g_v5_tw5a, x, c, gw_program_label(&pp[0][c], x, &pa, &pb, 0))
				}
				a0 := g_v5_tw5a.cusum_alarms
				for t in 0..<512 {
					x := v5_rand_x24(&r); c := gw_rng_pick(&r, 2)
					use_new := gw_rng_pick(&r, 512) < t
					gw_tw5_step(&g_v5_tw5a, x, c, gw_program_label(&pp[1 if use_new else 0][c], x, &pa, &pb, mix if use_new else 0))
				}
				for t in 0..<2048 {
					x := v5_rand_x24(&r); c := gw_rng_pick(&r, 2)
					y := gw_program_label(&pp[1][c], x, &pa, &pb, mix)
					pr := gw_tw5_step(&g_v5_tw5a, x, c, y)
					eb := i64(gw_pop32(pr.word ~ y))
					e_all += eb; n_all += 20
					if t >= 1792 { e_l256 += eb; n_l256 += 20 }
				}
				if g_v5_tw5a.cusum_alarms > a0 { det += 1 }
				relocks += i64(g_v5_tw5a.relock_count)
				flushes += i64(g_v5_tw5a.flush_count)
			}
		}
		l256 := v5_pct_err(e_l256, n_l256)
		pall := v5_pct_err(e_all, n_all)
		if mi == 0 { sum.ramp_a001_det = int(det); sum.ramp_a001_last256_bps = l256 }
		else if mi == 1 { sum.ramp_oneshot_last256 = l256 }
		else { sum.ramp_v5_det = int(det); sum.ramp_v5_relock = int(relocks); sum.ramp_v5_last256_bps = l256 }
		fmt.sbprintf(sb, "v5_1_cusum,gradual_512_ramp,%s,32,det=%d,l256=%d,post_all=%d,relock=%d,flushes=%d\n",
			mnames[mi], det, l256, pall, relocks, flushes)
		sum.rows += 1
	}
}

// ============================================================================
// V5-2: Frontier 2A — Dual-Track BoolTensor3 (0 Extra Bytes, 368 Full Problems)
// ============================================================================
gw_v5_suite2_dual_t3 :: proc(sb: ^strings.Builder, sum: ^GW_V5_Summary) {
	k5 := [1]int{5}
	k357 := [3]int{3, 5, 7}
	k_all := [5]int{1, 3, 5, 7, 9}
	mnames := [3]string{"off_diag_only", "anti_collapse_T3", "dual_track_T3"}
	tot_exact: [3]int
	tot_probs := 0

	// 2a. Tempest V2-1 exact seeds 301..316 (16 problems)
	{
		mk_v2_maj5 :: proc "contextless" (r: ^GW_Rng) -> GW_Maj {
			idx: [GW_D]int
			for i in 0..<GW_D { idx[i] = i }
			gw_rng_shuffle_v2_int(r, idx[:])
			m: GW_Maj
			for k in 0..<5 {
				bit := u32(1) << uint(idx[k])
				m.mask |= bit
				if 2 * gw_rng_pick(r, 2) - 1 < 0 { m.sgn |= bit }
			}
			gw_maj_fix(&m)
			return m
		}
		exact: [3]int
		for seed in 301..<317 {
			r := GW_Rng{x = u32(seed) * 19937111}
			z := [3]GW_Maj{mk_v2_maj5(&r), mk_v2_maj5(&r), mk_v2_maj5(&r)}
			gw_sort_maj_slice(z[:])
			gw_bt3_reset(&g_v5_bt3)
			for _ in 0..<4000 {
				x: u32 = 0
				for j in 0..<GW_D { if gw_rng_pick(&r, 2) != 0 { x |= u32(1) << uint(j) } }
				gw_bt3_add(&g_v5_bt3, x, v5_eval_triple(x, z[0], z[1], z[2]))
			}
			t_off := gw_discover_3xor(&g_v5_bt3, k5[:], 0, 0, 24)
			t_ant := gw_discover_3xor(&g_v5_bt3, k5[:], 0, 2, 24)
			t_dua := gw_discover_3xor_dual(&g_v5_bt3, k5[:], 0, 24)
			trs := [3]GW_Triple_Result{t_off, t_ant, t_dua}
			for m in 0..<3 {
				if trs[m].valid && gw_maj_eq(trs[m].a, z[0]) && gw_maj_eq(trs[m].b, z[1]) && gw_maj_eq(trs[m].c, z[2]) {
					exact[m] += 1; tot_exact[m] += 1
				}
			}
			tot_probs += 1
		}
		for m in 0..<3 {
			fmt.sbprintf(sb, "v5_2_dual_t3,tempest_v2_seeds_301_316,%s,16,%d,0,0,0,bytes=%d\n", mnames[m], exact[m], size_of(GW_BoolTensor3))
			sum.rows += 1
		}
	}

	// 2b. 9 regimes x 32 seeds = 288 problems
	reg_names := [9]string{
		"disjoint", "overlap_1", "overlap_2", "random_free",
		"triple_overlap_T4096", "triple_overlap_T2048", "mixed_width_357",
		"decoy_maj3_50pct", "paired_compl_ov1_C2zero",
	}
	reg_T := [9]int{4096, 4096, 4096, 4096, 4096, 2048, 6144, 6144, 4096}
	reg_pen := [9]int{0, 0, 0, 0, 0, 0, 80, 0, 0}
	for reg in 0..<9 {
		widths := k357[:] if reg == 6 else k5[:]
		T_tr := reg_T[reg]
		mdl_pen := reg_pen[reg]
		exact: [3]int
		for seed in 1001..<1033 {
			r := GW_Rng{x = u32(seed) * 775729 + u32(reg) * 99991}
			z: [3]GW_Maj
			p: [GW_D]int
			for i in 0..<GW_D { p[i] = i }
			gw_rng_shuffle_int(&r, p[:])
			fa :: proc "contextless" (rr: ^GW_Rng, arr: []int) -> GW_Maj {
				m: GW_Maj
				for idx in arr { m.mask |= u32(1) << uint(idx) }
				m.sgn = gw_rng_next(rr) & m.mask
				gw_maj_fix(&m)
				return m
			}
			switch reg {
			case 0: z = {fa(&r, p[0:5]), fa(&r, p[5:10]), fa(&r, p[10:15])}
			case 1:
				s1 := [5]int{p[0], p[5], p[6], p[7], p[8]}
				s2 := [5]int{p[5], p[9], p[10], p[11], p[12]}
				z = {fa(&r, p[0:5]), fa(&r, s1[:]), fa(&r, s2[:])}
			case 2:
				s1 := [5]int{p[0], p[1], p[5], p[6], p[7]}
				z = {fa(&r, p[0:5]), fa(&r, s1[:]), fa(&r, p[8:13])}
			case 3:
				for {
					z = {gw_maj_random_k(&r, 5), gw_maj_random_k(&r, 5), gw_maj_random_k(&r, 5)}
					if !gw_maj_eq(z[0], z[1]) && !gw_maj_eq(z[1], z[2]) && !gw_maj_eq(z[0], z[2]) { break }
				}
			case 4, 5:
				s1 := [5]int{p[0], p[5], p[6], p[7], p[8]}
				s2 := [5]int{p[0], p[9], p[10], p[11], p[12]}
				z = {fa(&r, p[0:5]), fa(&r, s1[:]), fa(&r, s2[:])}
			case 6: z = {fa(&r, p[0:3]), fa(&r, p[3:8]), fa(&r, p[8:15])}
			case 7:
				p2: [20]int; for i in 0..<20 { p2[i] = i }; gw_rng_shuffle_int(&r, p2[:])
				z = {fa(&r, p2[0:5]), fa(&r, p2[5:10]), fa(&r, p2[10:15])}
			case:
				s1 := [5]int{p[0], p[5], p[6], p[7], p[8]}
				z = {fa(&r, p[0:5]), fa(&r, s1[:]), fa(&r, p[9:14])}
			}
			gw_sort_maj_slice(z[:])
			decoy := GW_Maj{mask = (1 << 20) | (1 << 21) | (1 << 22), sgn = 0}
			gw_bt3_reset(&g_v5_bt3)
			last_x: u32 = 0
			for t in 0..<T_tr {
				x := v5_rand_x24(&r)
				if reg == 8 && (t & 1) != 0 { x = last_x ~ 0xFF_FFFF }
				last_x = x
				y := v5_eval_triple(x, z[0], z[1], z[2])
				if reg == 7 && ((x >> 23) & 1) == 0 { y = gw_maj_eval_pm1(decoy, x) }
				gw_bt3_add(&g_v5_bt3, x, y)
			}
			t_off := gw_discover_3xor(&g_v5_bt3, widths, mdl_pen, 0, 24)
			t_ant := gw_discover_3xor(&g_v5_bt3, widths, mdl_pen, 2, 24)
			t_dua := gw_discover_3xor_dual(&g_v5_bt3, widths, mdl_pen, 24)
			trs := [3]GW_Triple_Result{t_off, t_ant, t_dua}
			for m in 0..<3 {
				if trs[m].valid && gw_maj_eq(trs[m].a, z[0]) && gw_maj_eq(trs[m].b, z[1]) && gw_maj_eq(trs[m].c, z[2]) {
					exact[m] += 1; tot_exact[m] += 1
				}
			}
			tot_probs += 1
		}
		if reg == 2 { sum.ov2_dual_exact = exact[2] }
		if reg == 7 {
			sum.decoy_off_exact = exact[0]
			sum.decoy_anti_exact = exact[1]
			sum.decoy_dual_exact = exact[2]
		}
		for m in 0..<3 {
			fmt.sbprintf(sb, "v5_2_dual_t3,%s,%s,32,%d,0,0,0,T=%d_pen=%d\n", reg_names[reg], mnames[m], exact[m], T_tr, mdl_pen)
			sum.rows += 1
		}
	}

	// 2c. Mixed-width 3-XOR (1,3,5) & (5,7,9) -> 64 problems (total = 16 + 288 + 64 = 368!)
	w3_sets := [2][3]int{{1, 3, 5}, {5, 7, 9}}
	for ws in 0..<2 {
		exact: [3]int
		for seed in 3701..<3733 {
			r := GW_Rng{x = u32(seed) * 65521 + u32(ws) * 1013}
			p: [GW_D]int; for i in 0..<GW_D { p[i] = i }; gw_rng_shuffle_int(&r, p[:])
			fa :: proc "contextless" (rr: ^GW_Rng, pp: ^[GW_D]int, off, cnt: int) -> GW_Maj {
				m: GW_Maj
				for i in 0..<cnt { m.mask |= u32(1) << uint(pp[off + i]) }
				m.sgn = gw_rng_next(rr) & m.mask
				gw_maj_fix(&m)
				return m
			}
			a0, a1, a2 := w3_sets[ws][0], w3_sets[ws][1], w3_sets[ws][2]
			z := [3]GW_Maj{fa(&r, &p, 0, a0), fa(&r, &p, a0, a1), fa(&r, &p, a0 + a1, a2)}
			gw_sort_maj_slice(z[:])
			gw_bt3_reset(&g_v5_bt3)
			for _ in 0..<6144 {
				x := v5_rand_x24(&r)
				gw_bt3_add(&g_v5_bt3, x, v5_eval_triple(x, z[0], z[1], z[2]))
			}
			t_off := gw_discover_3xor(&g_v5_bt3, k_all[:], 80, 0, 24)
			t_ant := gw_discover_3xor(&g_v5_bt3, k_all[:], 80, 2, 24)
			t_dua := gw_discover_3xor_dual(&g_v5_bt3, k_all[:], 80, 24)
			trs := [3]GW_Triple_Result{t_off, t_ant, t_dua}
			for m in 0..<3 {
				if trs[m].valid && gw_maj_eq(trs[m].a, z[0]) && gw_maj_eq(trs[m].b, z[1]) && gw_maj_eq(trs[m].c, z[2]) {
					exact[m] += 1; tot_exact[m] += 1
				}
			}
			tot_probs += 1
		}
		for m in 0..<3 {
			fmt.sbprintf(sb, "v5_2_dual_t3,3xor_%d_%d_%d,%s,32,%d,0,0,0,T=6144_pen=80\n",
				w3_sets[ws][0], w3_sets[ws][1], w3_sets[ws][2], mnames[m], exact[m])
			sum.rows += 1
		}
	}
	sum.t3_full_off_exact = tot_exact[0]
	sum.t3_full_anti_exact = tot_exact[1]
	sum.t3_full_dual_exact = tot_exact[2]
	sum.t3_full_total = tot_probs
	fmt.sbprintf(sb, "v5_2_dual_t3,TOTAL_%d,summary,%d,off=%d,anti=%d,dual=%d,0,bytes=%d\n",
		tot_probs, tot_probs, tot_exact[0], tot_exact[1], tot_exact[2], size_of(GW_BoolTensor3))
	sum.rows += 1
}

// ============================================================================
// V5-3: Frontier 2B — TinyWingV5 pure3xor_gates + Non-Regression + 5,000 Leakage
// ============================================================================
gw_v5_suite3_tinywing_v5 :: proc(sb: ^strings.Builder, sum: ^GW_V5_Summary) {
	// 5,000 complement label-flip leakage checks on TinyWingV5
	{
		gw_tw5_reset(&g_v5_tw5a, true, true, true, true, true, true, true)
		r := GW_Rng{x = 4182026}
		a0, b0: GW_Pool
		gw_pool_init(&a0, &r)
		gw_pool_init(&b0, &r)
		p: [2]GW_Program
		gw_program_init(&p[0], &r, false, 0)
		gw_program_init(&p[1], &r, false, 0)
		ok_cnt := 0
		for t in 0..<5000 {
			x := v5_rand_x24(&r); c := gw_rng_pick(&r, 2)
			y := gw_program_label(&p[c], x, &a0, &b0, 0 if t < 2500 else 4095)
			g_v5_tw5b = g_v5_tw5a
			pa := gw_tw5_step(&g_v5_tw5a, x, c, y)
			pb := gw_tw5_step(&g_v5_tw5b, x, c, y ~ 0xF_FFFF)
			assert(pa.word == pb.word && pa.agreed == pb.agreed && pa.missing_hyp == pb.missing_hyp)
			ok_cnt += 1
		}
		sum.leakage_5k_ok = ok_cnt
		fmt.sbprintf(sb, "v5_3_leakage,5000_label_flips,tinywing_v5,5000,%d,5000,10000,10000,sizeof=%d\n", ok_cnt, size_of(GW_TinyWingV5))
		sum.rows += 1
	}

	// Head-to-head TinyWing (a001) vs TinyWingV5 on 32 FRESH held-out seeds 701..732!
	scens := [5]int{0, 6, 8, 9, 10}
	snames := [5]string{"joint", "unbalanced", "pairedEven", "newSkills", "pure3xor_gates"}
	for si in 0..<5 {
		scen := scens[si]
		bal_init := false if scen == 10 else true
		for ver in 0..<2 { // 0 = TinyWing (a001), 1 = TinyWingV5
			e_l256, n_l256, e_all, n_all, t3_trig, t3_feat, shifts_t: i64
			for seed in 701..<733 {
				r := GW_Rng{x = u32(seed) * 775729}
				a, b: GW_Pool
				gw_pool_init(&a, &r)
				gw_pool_init(&b, &r)
				p: [2][2]GW_Program
				tk := 4 if scen == 8 else (3 if scen == 10 else 0)
				for i in 0..<2 { for j in 0..<2 { gw_program_init(&p[i][j], &r, false, tk) } }
				if scen == 6 {
					for j in 0..<2 { for g in 0..<GW_L { for z in 0..<8 { p[1][j].g[g].tab[z] = u8(gw_rng_pick(&r, 4)) } } }
				}
				lens := [4]int{2891 + gw_rng_pick(&r, 733), 2917 + gw_rng_pick(&r, 733), 2841 + gw_rng_pick(&r, 733), 2701 + gw_rng_pick(&r, 733)}
				other := GW_Rng{x = u32(seed) * 155093}
				fresh: GW_Pool
				gw_pool_init(&fresh, &other)
				mix := gw_rng_next(&r) & 4095
				for gw_pop32(mix) != 6 { mix = gw_rng_next(&r) & 4095 }

				if ver == 0 {
					gw_tw_reset(&g_v5_tw4, bal_init, true, true, true)
				} else {
					gw_tw5_reset(&g_v5_tw5a, bal_init, true, true, true, true, true, true)
				}
				for ep in 0..<4 {
					which := [4]u32{0, 4095, mix, 4095 ~ mix}
					newp := 1 if (ep == 2 || ep == 3) else 0
					if scen == 9 && ep == 2 { a = fresh; which[2] = 0 }
					last: u32 = 0
					ctx := 0
					for i in 0..<lens[ep] {
						x := v5_rand_x24(&r); c := gw_rng_pick(&r, 2)
						if scen == 8 {
							if (i & 1) != 0 { x = last ~ 0xFF_FFFF; c = ctx }
							else { last = x; ctx = c }
						}
						y := gw_program_label(&p[newp][c], x, &a, &b, which[ep])
						pr := gw_tw_step(&g_v5_tw4, x, c, y) if ver == 0 else gw_tw5_step(&g_v5_tw5a, x, c, y)
						if ep == 2 {
							eb := i64(gw_pop32(pr.word ~ y))
							e_all += eb; n_all += 20
							if i >= lens[ep] - 256 { e_l256 += eb; n_l256 += 20 }
						}
					}
				}
				if ver == 0 {
					shifts_t += i64(g_v5_tw4.shifts)
				} else {
					t3_trig += i64(g_v5_tw5a.t3_triggers)
					t3_feat += i64(g_v5_tw5a.t3_features_add)
					shifts_t += i64(g_v5_tw5a.shifts)
				}
			}
			l256 := v5_pct_err(e_l256, n_l256)
			pall := v5_pct_err(e_all, n_all)
			if si == 0 { if ver == 0 { sum.joint_v4_last256 = l256 } else { sum.joint_v5_last256 = l256 } }
			if si == 1 { if ver == 0 { sum.unbal_v4_last256 = l256 } else { sum.unbal_v5_last256 = l256 } }
			if si == 2 { if ver == 0 { sum.paired_v4_last256 = l256 } else { sum.paired_v5_last256 = l256 } }
			if si == 3 { if ver == 0 { sum.newsk_v4_last256 = l256 } else { sum.newsk_v5_last256 = l256 } }
			if si == 4 { if ver == 0 { sum.pure3xor_v4_last256 = l256 } else { sum.pure3xor_v5_last256 = l256 } }
			fmt.sbprintf(sb, "v5_3_tinywing,%s,%s,32,l256=%d,all=%d,t3_trig=%d,t3_feat=%d,shifts=%d_sz=%d\n",
				snames[si], "tinywing_a001" if ver == 0 else "tinywing_v5",
				l256, pall, t3_trig, t3_feat, shifts_t, size_of(GW_TinyWing) if ver == 0 else size_of(GW_TinyWingV5))
			sum.rows += 1
		}
	}
}

// ============================================================================
// V5-4: Frontier 3 — Residual-Gated SupportLut6 Escalation + Weak-Bit Booster
//       + Non-Majority Gates + Honest OOV Boundaries (32 fresh seeds 701..732)
// ============================================================================
gw_v5_suite4_ltf_escalation :: proc(sb: ^strings.Builder, sum: ^GW_V5_Summary) {
	// 4a. LTF families (true_maj5 control, skew_21111, skew_321mm, skew_42111 w/ & w/o booster, OOV skew_61111 & maj7_7var)
	Case :: struct {
		name:     string,
		k:        int,
		w:        [7]int,
		res_b:    bool,
		res_gain: int,
		lut_tr:   int,
	}
	cases := [8]Case{
		{"true_maj5_ctrl",      5, {1, 1, 1, 1, 1, 0, 0}, true,  3, 512},
		{"skew_21111",          5, {2, 1, 1, 1, 1, 0, 0}, true,  3, 512},
		{"skew_321mm",          5, {3, 2, 1, -1, -1, 0, 0}, true, 3, 512},
		{"skew_42111_no_boost", 5, {4, 2, 1, 1, 1, 0, 0}, false, 0, 512},
		{"skew_42111_res_m1",   5, {4, 2, 1, 1, 1, 0, 0}, true,  3, 512},
		{"OOV_skew_43211",      5, {4, 3, 2, 1, 1, 0, 0}, true,  3, 512},
		{"OOV_7var_skew211111", 7, {2, 1, 1, 1, 1, 1, 1}, true,  3, 512},
		{"skew_42111_lut1024",  5, {4, 2, 1, 1, 1, 0, 0}, true,  3, 1024},
	}
	for ci in 0..<8 {
		cs := cases[ci]
		esc_cnt, sup_exact := 0, 0
		ok_tot, n_tot, maj_ok_tot: i64
		for seed in 701..<733 {
			r := GW_Rng{x = u32(seed) * 1000003 + u32(ci) * 7919}
			p: [GW_D]int
			for i in 0..<GW_D { p[i] = i }
			gw_rng_shuffle_int(&r, p[:])
			true_mask: u32 = 0
			for i in 0..<cs.k { true_mask |= u32(1) << uint(p[i]) }
			eval_ltf :: proc "contextless" (x: u32, pp: ^[GW_D]int, wt: ^[7]int, k: int) -> int {
				s := 0
				for i in 0..<k {
					xi := 1 if ((x >> uint(pp[i])) & 1) != 0 else -1
					s += wt[i] * xi
				}
				return 1 if s >= 0 else -1
			}
			ltfe: GW_Ltf_Escalator
			gw_ltfe_reset(&ltfe, cs.res_b, cs.res_gain, 512, cs.lut_tr)
			total_tr := 512 + 256 + cs.lut_tr
			for _ in 0..<total_tr {
				x := v5_rand_x24(&r)
				gw_ltfe_step(&ltfe, x, eval_ltf(x, &p, &cs.w, cs.k))
			}
			if ltfe.escalated {
				esc_cnt += 1
				if gw_lut6_support_mask(&ltfe.lut) == true_mask { sup_exact += 1 }
			} else {
				if ltfe.maj.mask == true_mask { sup_exact += 1 }
			}
			for _ in 0..<512 {
				x := v5_rand_x24(&r)
				y := eval_ltf(x, &p, &cs.w, cs.k)
				if gw_ltfe_predict_pm1(&ltfe, x) == y { ok_tot += 1 }
				if gw_maj_eval_pm1(ltfe.maj, x) == y { maj_ok_tot += 1 }
				n_tot += 1
			}
		}
		acc := v5_pct_ok(ok_tot, n_tot)
		macc := v5_pct_ok(maj_ok_tot, n_tot)
		switch ci {
		case 0: sum.ltf_true_maj5_esc = esc_cnt
		case 1: sum.ltf_21111_bps = acc
		case 2: sum.ltf_321mm_bps = acc
		case 3: sum.ltf_42111_nores_bps = acc; sum.ltf_42111_nores_sup = sup_exact
		case 4: sum.ltf_42111_res_bps = acc; sum.ltf_42111_res_sup = sup_exact
		}
		fmt.sbprintf(sb, "v5_4_ltf_esc,%s,ltf_escalator,32,esc=%d,sup_exact=%d,acc=%d,maj_acc=%d,res_b=%v_lutT=%d\n",
			cs.name, esc_cnt, sup_exact, acc, macc, cs.res_b, cs.lut_tr)
		sum.rows += 1
	}

	// 4b. Non-majority mixed gates (AND_3, MUX_3_sab, DNF_ab_or_cd, even_maj_4) via streaming M1+C2_off -> SupportLut6!
	gnames := [4]string{"AND_3", "MUX_3_sab", "DNF_ab_or_cd", "even_maj_4"}
	eval_nm :: proc "contextless" (fk: int, x: u32, p: ^[GW_D]int, s: ^[4]int) -> int {
		b :: #force_inline proc "contextless" (i: int, x: u32, p: ^[GW_D]int, s: ^[4]int) -> int {
			return (1 if ((x >> uint(p[i])) & 1) != 0 else -1) * s[i]
		}
		switch fk {
		case 0: return 1 if (b(0, x, p, s) > 0 && b(1, x, p, s) > 0 && b(2, x, p, s) > 0) else -1
		case 1: return b(1, x, p, s) if b(0, x, p, s) > 0 else b(2, x, p, s)
		case 2: return 1 if ((b(0, x, p, s) > 0 && b(1, x, p, s) > 0) || (b(2, x, p, s) > 0 && b(3, x, p, s) > 0)) else -1
		case:   return 1 if (b(0, x, p, s) + b(1, x, p, s) + b(2, x, p, s) + b(3, x, p, s) >= 0) else -1
		}
	}
	mix_ok, mix_tot: i64
	for fk in 0..<4 {
		fk_ok, fk_tot: i64
		for seed in 701..<733 {
			r := GW_Rng{x = u32(seed) * 775729 + u32(fk) * 4099}
			p: [GW_D]int; for i in 0..<GW_D { p[i] = i }; gw_rng_shuffle_int(&r, p[:])
			s: [4]int; for i in 0..<4 { s[i] = 2 * gw_rng_pick(&r, 2) - 1 }
			gw_bt12_reset(&g_v5_bt12)
			for _ in 0..<1024 {
				x := v5_rand_x24(&r)
				gw_bt12_add(&g_v5_bt12, x, eval_nm(fk, x, &p, &s))
			}
			vars: [6]u8
			gw_lut6_propose_support(&g_v5_bt12, 6, &vars)
			lut: GW_SupportLut6
			gw_lut6_init_support(&lut, vars[:], 6)
			for _ in 0..<1024 {
				x := v5_rand_x24(&r)
				gw_lut6_observe(&lut, x, eval_nm(fk, x, &p, &s))
			}
			gw_lut6_prune_irrelevant(&lut)
			for _ in 0..<512 {
				x := v5_rand_x24(&r)
				if gw_lut6_eval_pm1(&lut, x) == eval_nm(fk, x, &p, &s) { fk_ok += 1; mix_ok += 1 }
				fk_tot += 1; mix_tot += 1
			}
		}
		fmt.sbprintf(sb, "v5_4_nonmaj,%s,bt12_to_lut6,32,acc=%d,0,0,0,fresh_701_732\n", gnames[fk], v5_pct_ok(fk_ok, fk_tot))
		sum.rows += 1
	}
	sum.nonmaj_mixed_bps = v5_pct_ok(mix_ok, mix_tot)
}

// ============================================================================
// V5-5: Unified Torture (512-tick ramp -> skewed LTFs + pure 3-XOR output gate)
//       + Stretch Shot MetaWingV5 (37,888 continuous ticks x 32 seeds)
// ============================================================================
gw_v5_suite5_torture_and_metawing :: proc(sb: ^strings.Builder, sum: ^GW_V5_Summary) {
	// 5a. V5-5 Unified Torture (32 fresh seeds 701..732, 0 boundaries, 0 task IDs, 0 oracle, 0 raw buffer):
	//     5-bit output word:
	//       bit 0: true_maj5
	//       bit 1: skew_21111
	//       bit 2: skew_321mm
	//       bit 3: MUX_3(s,a,b)
	//       bit 4: pure 3-XOR(5,5,5)
	//     Schedule: Ep0 (1,024t) old P0 -> 512t linear ramp -> Ep1 (2,816t) new P1 (total 4,352t!).
	{
		e_l256, n_l256: i64
		bit_ok, bit_n: [5]i64
		stalls := 0
		cusum_det := 0
		for seed in 701..<733 {
			r := GW_Rng{x = u32(seed) * 2654435761 + 5555}
			// Build P0 (initial 5 independent rules) and P1 (all 5 replaced!)
			mk_perm :: proc "contextless" (rr: ^GW_Rng, p: ^[GW_D]int) {
				for i in 0..<GW_D { p[i] = i }
				gw_rng_shuffle_int(rr, p[:])
			}
			eval_5bit :: proc "contextless" (x: u32, m0: GW_Maj, p1, p2, pm: ^[GW_D]int, sm: ^[3]int, z3: ^[3]GW_Maj) -> u32 {
				y: u32 = 0
				if gw_maj_eval_pm1(m0, x) > 0 { y |= 1 }
				s1 := 0
				for i in 0..<5 { s1 += (2 if i == 0 else 1) * (1 if ((x >> uint(p1[i])) & 1) != 0 else -1) }
				if s1 >= 0 { y |= 2 }
				w3 := [5]int{3, 2, 1, -1, -1}
				s2 := 0
				for i in 0..<5 { s2 += w3[i] * (1 if ((x >> uint(p2[i])) & 1) != 0 else -1) }
				if s2 >= 0 { y |= 4 }
				bs := (1 if ((x >> uint(pm[0])) & 1) != 0 else -1) * sm[0]
				ba := (1 if ((x >> uint(pm[1])) & 1) != 0 else -1) * sm[1]
				bb := (1 if ((x >> uint(pm[2])) & 1) != 0 else -1) * sm[2]
				if (ba if bs > 0 else bb) > 0 { y |= 8 }
				if v5_eval_triple(x, z3[0], z3[1], z3[2]) > 0 { y |= 16 }
				return y
			}
			m0_a := gw_maj_random_k(&r, 5); m0_b := gw_maj_random_k(&r, 5)
			p1a, p1b, p2a, p2b, pma, pmb, pt3: [GW_D]int
			mk_perm(&r, &p1a); mk_perm(&r, &p1b)
			mk_perm(&r, &p2a); mk_perm(&r, &p2b)
			mk_perm(&r, &pma); mk_perm(&r, &pmb)
			sma := [3]int{2*gw_rng_pick(&r,2)-1, 2*gw_rng_pick(&r,2)-1, 2*gw_rng_pick(&r,2)-1}
			smb := [3]int{2*gw_rng_pick(&r,2)-1, 2*gw_rng_pick(&r,2)-1, 2*gw_rng_pick(&r,2)-1}
			mk_t3 :: proc "contextless" (rr: ^GW_Rng, p: ^[GW_D]int) -> [3]GW_Maj {
				mk_perm_l :: proc "contextless" (r2: ^GW_Rng, arr: ^[GW_D]int) {
					for i in 0..<GW_D { arr[i] = i }
					gw_rng_shuffle_int(r2, arr[:])
				}
				mk_perm_l(rr, p)
				fa :: proc "contextless" (r2: ^GW_Rng, sl: []int) -> GW_Maj {
					m: GW_Maj
					for idx in sl { m.mask |= u32(1) << uint(idx) }
					m.sgn = gw_rng_next(r2) & m.mask
					gw_maj_fix(&m)
					return m
				}
				z := [3]GW_Maj{fa(rr, p[0:5]), fa(rr, p[5:10]), fa(rr, p[10:15])}
				gw_sort_maj_slice(z[:])
				return z
			}
			z3a := mk_t3(&r, &pt3)
			z3b := mk_t3(&r, &pt3)

			// Pure streaming learner for V5-5 (Two-Speed CUSUM + Settle-Gate per word + per-bit M1/C2/LUT6 or Dual-Track T3!).
			// Zero boundaries, zero task IDs, zero oracle, zero raw buffers!
			bt12s: [4]GW_BoolTensor12
			luts:  [4]GW_SupportLut6
			majs:  [4]GW_Maj
			is_lut: [4]bool
			bit_age: [4]int
			bit_err256: [4]int
			bit_phase: [4]u8 // 0=bt12, 1=maj_val256, 2=lut_train, 3=locked
			gw_bt3_reset(&g_v5_bt3)
			t3_age := 0
			t3_rule: GW_Triple_Result
			t3_flip := 1
			t3_cal := 0
			t3_phase: u8 = 0 // 0=accum_1536, 1=cal_64, 2=locked
			bit_r64: [5][64]u8
			bit_rpos: [5]int
			bit_rfill: [5]int
			bit_rsum: [5]int

			tsc: GW_Two_Speed_Cusum
			settle: GW_Settle_Gate
			gw_tsc_init(&tsc, 0)
			gw_settle_reset(&settle)
			gw_cusum_init(&tsc.fast, 256, 1536, 0)
			gw_cusum_init(&tsc.slow, 128, 2048, 0)
			lock_t := 0
			detected_ramp := false

			seed_l256_err: i64 = 0
			k_all := [5]int{1, 3, 5, 7, 9}
			k5 := [1]int{5}
			total_t := 1024 + 512 + 3072
			for t in 0..<total_t {
				x := v5_rand_x24(&r)
				use_p1 := (t >= 1536) || (t >= 1024 && gw_rng_pick(&r, 512) < (t - 1024))
				y := eval_5bit(x, m0_b, &p1b, &p2b, &pmb, &smb, &z3b) if use_p1 else eval_5bit(x, m0_a, &p1a, &p2a, &pma, &sma, &z3a)

				// Predict BEFORE update!
				pred: u32 = 0
				for b in 0..<4 {
					bp := 1
					if bit_phase[b] == 3 {
						bp = gw_lut6_eval_pm1(&luts[b], x) if is_lut[b] else gw_maj_eval_pm1(majs[b], x)
					} else if bit_phase[b] == 2 && luts[b].valid {
						bp = gw_lut6_eval_pm1(&luts[b], x)
					} else if bit_phase[b] == 1 {
						bp = gw_maj_eval_pm1(majs[b], x)
					}
					if bp > 0 { pred |= u32(1) << uint(b) }
				}
				if t3_phase == 2 && t3_rule.valid {
					if v5_eval_triple(x, t3_rule.a, t3_rule.b, t3_rule.c) * t3_flip > 0 { pred |= 16 }
				}
				eb := gw_pop32(pred ~ y)
				if t >= total_t - 256 {
					e_l256 += i64(eb); n_l256 += 5
					seed_l256_err += i64(eb)
					for b in 0..<5 {
						if ((pred ~ y) & (u32(1) << uint(b))) == 0 { bit_ok[b] += 1 }
						bit_n[b] += 1
					}
				}
				// Track independent per-bit rolling 64-tick error (zero cross-bit sabotage!).
				for b in 0..<5 {
					bm := 1 if ((pred ~ y) & (u32(1) << uint(b))) != 0 else 0
					old := int(bit_r64[b][bit_rpos[b]])
					bit_r64[b][bit_rpos[b]] = u8(bm)
					bit_rpos[b] = (bit_rpos[b] + 1) & 63
					bit_rsum[b] += bm - old
					if bit_rfill[b] < 64 { bit_rfill[b] += 1 }
				}

				// Update per-bit escalators (bits 0..3: M1+C2 -> Maj check -> SupportLut6!)
				for b in 0..<4 {
					yb := 1 if ((y >> uint(b)) & 1) != 0 else -1
					switch bit_phase[b] {
					case 0:
						gw_bt12_add(&bt12s[b], x, yb)
						bit_age[b] += 1
						if bit_age[b] >= 512 {
							m1_64: [GW_D]i64
							for i in 0..<GW_D { m1_64[i] = i64(bt12s[b].m1[i]) }
							kh, _ := gw_infer_width_mf(&m1_64, k_all[:], 0)
							vv: [GW_D]i8
							majs[b] = gw_top_k_maj(&m1_64, kh, &vv)
							dot: i64 = 0
							for i in 0..<GW_D { dot += i64(vv[i]) * m1_64[i] }
							if dot < 0 { majs[b].sgn = (~majs[b].sgn) & majs[b].mask }
							bit_phase[b] = 1
							bit_age[b] = 0
							bit_err256[b] = 0
						}
					case 1:
						gw_bt12_add(&bt12s[b], x, yb)
						if gw_maj_eval_pm1(majs[b], x) != yb { bit_err256[b] += 1 }
						bit_age[b] += 1
						if bit_age[b] >= 256 {
							if bit_err256[b] < 8 {
								is_lut[b] = false
								bit_phase[b] = 3
								bit_rfill[b] = 0; bit_rsum[b] = 0; bit_r64[b] = {}; bit_rpos[b] = 0
							} else {
								vars: [6]u8
								gw_lut6_propose_support(&bt12s[b], 6, &vars)
								gw_lut6_init_support(&luts[b], vars[:], 6)
								is_lut[b] = true
								bit_phase[b] = 2
								bit_age[b] = 0
							}
						}
					case 2:
						gw_lut6_observe(&luts[b], x, yb)
						bit_age[b] += 1
						if bit_age[b] >= 512 {
							gw_lut6_prune_irrelevant(&luts[b])
							bit_phase[b] = 3
							bit_rfill[b] = 0; bit_rsum[b] = 0; bit_r64[b] = {}; bit_rpos[b] = 0
						}
					case 3:
						// Per-bit settle check: if a locked bit's own 64-tick error > 8/64 (>12.5%), it absorbed ramp drift -> flush ONLY this bit!
						if bit_rfill[b] == 64 && bit_rsum[b] > 8 {
							bt12s[b] = {}; luts[b] = {}; is_lut[b] = false
							bit_age[b] = 0; bit_phase[b] = 0; bit_err256[b] = 0
							bit_rfill[b] = 0; bit_rsum[b] = 0; bit_r64[b] = {}; bit_rpos[b] = 0
						}
					}
				}
				// Bit 4: shared Dual-Track BoolTensor3 (4,144 B)!
				y4 := 1 if (y & 16) != 0 else -1
				switch t3_phase {
				case 0:
					gw_bt3_add(&g_v5_bt3, x, y4)
					t3_age += 1
					if t3_age >= 1536 {
						t3_rule = gw_discover_3xor_dual(&g_v5_bt3, k5[:], 0, 24)
						t3_phase = 1; t3_age = 0; t3_cal = 0
					}
				case 1:
					if t3_rule.valid && v5_eval_triple(x, t3_rule.a, t3_rule.b, t3_rule.c) == y4 { t3_cal += 1 } else { t3_cal -= 1 }
					t3_age += 1
					if t3_age >= 64 {
						if gw_iabs32(i32(t3_cal)) < 40 {
							// Mid-ramp corruption caught immediately during calibration!
							gw_bt3_reset(&g_v5_bt3); t3_age = 0; t3_phase = 0; t3_rule = {}; t3_cal = 0
						} else {
							t3_flip = 1 if t3_cal >= 0 else -1
							t3_phase = 2
						}
						bit_rfill[4] = 0; bit_rsum[4] = 0; bit_r64[4] = {}; bit_rpos[4] = 0
					}
				case 2:
					if bit_rfill[4] == 64 && bit_rsum[4] > 12 {
						gw_bt3_reset(&g_v5_bt3); t3_age = 0; t3_phase = 0; t3_rule = {}
						bit_rfill[4] = 0; bit_rsum[4] = 0; bit_r64[4] = {}; bit_rpos[4] = 0
					}
				}

				// Word-level Frozen-Baseline Two-Speed CUSUM + Rolling Settle-Gate (detects the ramp cleanly without cross-bit sabotage!).
				all_settled := (bit_phase[0] == 3 && bit_phase[1] == 3 && bit_phase[2] == 3 && bit_phase[3] == 3 && t3_phase == 2)
				if settle.mode == .Plastic_Settling {
					if all_settled {
						_, do_relock, new_mu := gw_settle_observe(&settle, eb, 192, 0, 32)
						if do_relock {
							lock_t = 0
							gw_tsc_set_mu(&tsc, new_mu)
						}
					}
				} else if t >= 1024 {
					lock_t += 1
					al, _ := gw_tsc_step(&tsc, eb, 64, lock_t)
					if al {
						detected_ramp = true
						gw_settle_enter(&settle, 1)
						for b in 0..<4 {
							bt12s[b] = {}; luts[b] = {}; is_lut[b] = false
							bit_age[b] = 0; bit_phase[b] = 0; bit_err256[b] = 0
							bit_rfill[b] = 0; bit_rsum[b] = 0; bit_r64[b] = {}; bit_rpos[b] = 0
						}
						gw_bt3_reset(&g_v5_bt3); t3_age = 0; t3_phase = 0; t3_rule = {}
						bit_rfill[4] = 0; bit_rsum[4] = 0; bit_r64[4] = {}; bit_rpos[4] = 0
					}
				}
			}
			if detected_ramp { cusum_det += 1 }
			if v5_pct_err(seed_l256_err, 256 * 5) < 9000 { stalls += 1 }
		}
		l256 := v5_pct_err(e_l256, n_l256)
		sum.v55_torture_last256 = l256
		sum.v55_torture_stall_cnt = stalls
		fmt.sbprintf(sb, "v5_5_torture,ramp512_skew_mux_3xor,unified_v5,32,l256=%d,cusum_det=%d,stalls=%d,0,b0=%d_b1=%d_b2=%d_b3=%d_b4=%d\n",
			l256, cusum_det, stalls,
			v5_pct_ok(bit_ok[0], bit_n[0]), v5_pct_ok(bit_ok[1], bit_n[1]),
			v5_pct_ok(bit_ok[2], bit_n[2]), v5_pct_ok(bit_ok[3], bit_n[3]),
			v5_pct_ok(bit_ok[4], bit_n[4]))
		sum.rows += 1
	}

	// 5b. Stretch Shot: MetaWingV4 vs MetaWingV5 (32 paired seeds 1401..1432 + 32 fresh seeds 701..732) x 37,888 ticks!
	ep_len := [9]int{4096, 4096, 5120, 4096, 2048, 2048, 4096, 5120, 7168}
	mk_3s :: proc "contextless" (r: ^GW_Rng) -> GW_PolySkill {
		p: [GW_D]int; for i in 0..<GW_D { p[i] = i }; gw_rng_shuffle_int(r, p[:])
		s1 := [5]int{p[0], p[5], p[6], p[7], p[8]}
		fa :: proc "contextless" (rr: ^GW_Rng, arr: []int) -> GW_Maj {
			m: GW_Maj
			for idx in arr { m.mask |= u32(1) << uint(idx) }
			m.sgn = gw_rng_next(rr) & m.mask
			gw_maj_fix(&m)
			return m
		}
		sk := GW_PolySkill{kind = 1, k = 3}
		sk.f[0] = fa(r, p[0:5]); sk.f[1] = fa(r, s1[:]); sk.f[2] = fa(r, p[9:14])
		return sk
	}
	mk_4s :: proc "contextless" (r: ^GW_Rng) -> GW_PolySkill {
		p: [GW_D]int; for i in 0..<GW_D { p[i] = i }; gw_rng_shuffle_int(r, p[:])
		sk := GW_PolySkill{kind = 1, k = 4}
		for m in 0..<4 {
			for i in 0..<3 { sk.f[m].mask |= u32(1) << uint(p[m * 3 + i]) }
			sk.f[m].sgn = gw_rng_next(r) & sk.f[m].mask
			gw_maj_fix(&sk.f[m])
		}
		return sk
	}
	run_mw :: proc(sb: ^strings.Builder, sum: ^GW_V5_Summary, label: string, seed0: int, is_v5: bool, fresh_tag: bool, ep_len: [9]int, mk_3s: proc "contextless" (^GW_Rng) -> GW_PolySkill, mk_4s: proc "contextless" (^GW_Rng) -> GW_PolySkill) {
		tot_ok, tot_n, tail_ok, tail_n, tot_cost, tot_sh, tot_al: i64
		for seed in seed0..<(seed0 + 32) {
			r := GW_Rng{x = u32(seed) * 775729}
			f0 := gw_maj_random_k(&r, 5)
			f1a := gw_maj_random_k(&r, 5)
			f1b := gw_maj_random_k(&r, 5)
			for gw_maj_eq(f1a, f1b) { f1b = gw_maj_random_k(&r, 5) }
			s2 := mk_3s(&r)
			pmux: [3]int; { p: [GW_D]int; for i in 0..<GW_D { p[i] = i }; gw_rng_shuffle_int(&r, p[:]); pmux = {p[0], p[1], p[2]} }
			smux := [3]int{2 * gw_rng_pick(&r, 2) - 1, 2 * gw_rng_pick(&r, 2) - 1, 2 * gw_rng_pick(&r, 2) - 1}
			pltf: [5]int; { p: [GW_D]int; for i in 0..<GW_D { p[i] = i }; gw_rng_shuffle_int(&r, p[:]); for i in 0..<5 { pltf[i] = p[i] } }
			sltf: [5]int; for i in 0..<5 { sltf[i] = 2 * gw_rng_pick(&r, 2) - 1 }
			s7 := mk_3s(&r)
			s8 := mk_4s(&r)
			if is_v5 { gw_mw5_reset(&g_v5_mw5) } else { gw_mw_reset(&g_v5_mw4) }
			for ep in 0..<9 {
				last: u32 = 0
				for t in 0..<ep_len[ep] {
					x := v5_rand_x24(&r)
					if (ep == 1 || ep == 5) && (t & 1) != 0 { x = last ~ 0xFF_FFFF }
					last = x
					y := 1
					switch ep {
					case 0, 4: y = gw_maj_eval_pm1(f0, x)
					case 1, 5: y = gw_maj_eval_pm1(f1a, x) * gw_maj_eval_pm1(f1b, x)
					case 2:    y = gw_ps_eval_pm1(&s2, x)
					case 3:
						b0 := (1 if ((x >> uint(pmux[0])) & 1) != 0 else -1) * smux[0]
						b1 := (1 if ((x >> uint(pmux[1])) & 1) != 0 else -1) * smux[1]
						b2 := (1 if ((x >> uint(pmux[2])) & 1) != 0 else -1) * smux[2]
						y = b1 if b0 > 0 else b2
					case 6:
						b0 := (1 if ((x >> uint(pltf[0])) & 1) != 0 else -1) * sltf[0]
						b1 := (1 if ((x >> uint(pltf[1])) & 1) != 0 else -1) * sltf[1]
						b2 := (1 if ((x >> uint(pltf[2])) & 1) != 0 else -1) * sltf[2]
						b3 := (1 if ((x >> uint(pltf[3])) & 1) != 0 else -1) * sltf[3]
						b4 := (1 if ((x >> uint(pltf[4])) & 1) != 0 else -1) * sltf[4]
						y = 1 if (3*b0 + 2*b1 + b2 - b3 - b4 >= 0) else -1
					case 7: y = gw_ps_eval_pm1(&s7, x)
					case:   y = gw_ps_eval_pm1(&s8, x)
					}
					pr := gw_mw5_step(&g_v5_mw5, x, y) if is_v5 else gw_mw_step(&g_v5_mw4, x, y, 0)
					tot_n += 1; if pr == y { tot_ok += 1 }
					if t >= ep_len[ep] - 512 { tail_n += 1; if pr == y { tail_ok += 1 } }
				}
			}
			if is_v5 { tot_cost += g_v5_mw5.compute_cost; tot_sh += i64(g_v5_mw5.shelter_hits); tot_al += i64(g_v5_mw5.alarms) }
			else { tot_cost += g_v5_mw4.compute_cost; tot_sh += i64(g_v5_mw4.shelter_hits); tot_al += i64(g_v5_mw4.alarms) }
		}
		t512 := v5_pct_ok(tail_ok, tail_n)
		tall := v5_pct_ok(tot_ok, tot_n)
		mcost := tot_cost / 32
		if !is_v5 {
			sum.mw4_tail512_bps = t512; sum.mw4_alarms = tot_al; sum.mw4_cost = mcost
		} else if !fresh_tag {
			sum.mw5_tail512_bps = t512; sum.mw5_alarms = tot_al; sum.mw5_cost = mcost; sum.mw5_sh_hits = tot_sh
		} else {
			sum.mw5_fresh_tail512_bps = t512; sum.mw5_fresh_alarms = tot_al; sum.mw5_fresh_cost = mcost
		}
		fmt.sbprintf(sb, "v5_stretch_metawing,%s,%s,32,all=%d,tail512=%d,cost=%d,sh_hits=%d,alarms=%d\n",
			label, "MetaWingV5" if is_v5 else "MetaWingV4", tall, t512, mcost, tot_sh, tot_al)
		sum.rows += 1
	}
	run_mw(sb, sum, "paired_1401_1432", 1401, false, false, ep_len, mk_3s, mk_4s)
	run_mw(sb, sum, "paired_1401_1432", 1401, true,  false, ep_len, mk_3s, mk_4s)
	run_mw(sb, sum, "fresh_701_732",    701,  true,  true,  ep_len, mk_3s, mk_4s)
}

gw_run_v5_all :: proc(sb: ^strings.Builder, mother: ^GW_Mother_Constitutional_State) -> GW_V5_Summary {
	sum: GW_V5_Summary
	sum.tw5_bytes = size_of(GW_TinyWingV5)
	sum.tw4_bytes = size_of(GW_TinyWing)
	sum.bt3_bytes = size_of(GW_BoolTensor3)
	sum.t3bank_bytes = size_of(GW_T3Bank10_I8)
	sum.lut6_bytes = size_of(GW_SupportLut6)
	sum.cusum_bytes = size_of(GW_Cusum_Gate)
	sum.tsc_bytes = size_of(GW_Two_Speed_Cusum)
	sum.mother_sha256_hex = gw_hex32(gw_mother_sha256(mother))

	strings.write_string(sb, "suite,regime,method,n_seeds,c1,c2,c3,c4,notes\n")
	gw_v5_suite1_cusum(sb, &sum)
	gw_v5_suite2_dual_t3(sb, &sum)
	gw_v5_suite3_tinywing_v5(sb, &sum)
	gw_v5_suite4_ltf_escalation(sb, &sum)
	gw_v5_suite5_torture_and_metawing(sb, &sum)

	// Emit & verify all 9 Ocellus ABI v2 checks (7 a001 + 2 v5!).
	cs_ok := Causal_Stamp{source_epoch = 10, available_epoch = 10, origin_root = 0x55AA}
	cs_bad := Causal_Stamp{source_epoch = 10, available_epoch = 9, origin_root = 1}

	r_g13, ok_g13 := gw_ocellus_compare_gauge_pair(0x13_0001, 10000, 10000, 0x13_0002, 10000, 10000, cs_ok, 0, 8)
	sum.ocellus.gauge_13_tie_confirmed = ok_g13 && r_g13.identity == .Confirmed_Tie && r_g13.belnap == .True
	v5_push_oc(&sum.ocellus, r_g13)

	r_gs, ok_gs := gw_ocellus_compare_gauge_pair(0x6A09_E667, 10000, 10000, 0xBB67_AE85, 10000, 10000, cs_ok, 0, 4096)
	sum.ocellus.gauge_swap_tie_confirmed = ok_gs && r_gs.identity == .Confirmed_Tie && r_gs.belnap == .True
	v5_push_oc(&sum.ocellus, r_gs)

	r_c, ok_c := gw_ocellus_emit_discovery(1, 0, 100, cs_bad, 0x1234, 1, 1, true)
	sum.ocellus.causal_refused = !ok_c && r_c.identity == .Refused_Fail_Closed
	v5_push_oc(&sum.ocellus, r_c)

	r_mw, ok_mw := ocellus_make_receipt(.Glasswing_Moment, 2, 0, 0, 100, cs_ok, 0, .True, .Confirmed_Distinct, .Iron_Exact, Probe_Action{probe_cost = 1, consult_region_r = 1})
	sum.ocellus.missing_witness_refused = !ok_mw && r_mw.identity == .Refused_Fail_Closed
	v5_push_oc(&sum.ocellus, r_mw)

	r_sh, ok_sh := gw_ocellus_emit_shortlist(3, 0, 1, false, true, true, cs_ok, 56)
	sum.ocellus.missing_hyp_contested = !ok_sh && r_sh.belnap == .Contested && r_sh.identity == .Refused_Fail_Closed
	v5_push_oc(&sum.ocellus, r_sh)

	r_dorm, ok_dorm := gw_ocellus_emit_shelter(4, false, true, cs_ok, 12)
	sum.ocellus.dormant_shelter_neither = ok_dorm && r_dorm.belnap == .Neither && (r_dorm.flags & OCELLUS_FLAG_TOMBSTONED) == 0 && (r_dorm.flags & OCELLUS_FLAG_IS_PROVISIONAL) != 0
	v5_push_oc(&sum.ocellus, r_dorm)

	r_cs, ok_cs := gw_ocellus_emit_cusum_settling(0xC050_0001, 6400, 6656, cs_ok, 16, true)
	sum.ocellus.cusum_settling_neither = ok_cs && r_cs.belnap == .Neither && r_cs.identity == .Unresolved_Identity && (r_cs.flags & OCELLUS_FLAG_IS_PROVISIONAL) != 0
	v5_push_oc(&sum.ocellus, r_cs)

	r_ltf, ok_ltf := gw_ocellus_emit_lut6_escalated(0x1076_0001, 32, 0x1076_0000_0001, cs_ok, 202, true)
	sum.ocellus.lut6_escalation_witness = ok_ltf && r_ltf.belnap == .True && r_ltf.identity == .Confirmed_Distinct
	v5_push_oc(&sum.ocellus, r_ltf)

	r_m, ok_m := gw_ocellus_emit_meta(5, 1800, 32, cs_ok, true, true)
	if ok_m { v5_push_oc(&sum.ocellus, r_m) }

	s256_ok := true
	for perm in u64(0)..<256 {
		ha := (perm * 0x9E37_79B9_7F4A_7C15) | 1
		hb := ((perm + 17) * 0xBF58_476D_1CE4_E5B9) | 2
		r1, ok1 := gw_ocellus_compare_gauge_pair(ha, 10000, 10000, hb, 10000, 10000, cs_ok, 0, 8)
		r2, ok2 := gw_ocellus_compare_gauge_pair(hb, 10000, 10000, ha, 10000, 10000, cs_ok, 0, 8)
		if !ok1 || !ok2 || !ocellus_epistemic_equal(r1, r2) || r1.identity != .Confirmed_Tie {
			s256_ok = false; break
		}
	}
	sum.ocellus.s256_perm_invariant = s256_ok
	return sum
}
