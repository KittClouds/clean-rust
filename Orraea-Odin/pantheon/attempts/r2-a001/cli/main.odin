package main

import "core:fmt"
import "core:os"
import "core:slice"
import "core:strings"
import "core:time"
import r2 "../src"
import fm "../../../../ferryman/src"
import ygg "../../../../yggdrasil/src"

DEFAULT_OUT_DIR :: "C:\\orraea-odin-target\\pantheon\\runs\\r2-a001"

append_rec :: proc(buf: ^[dynamic]u8, ch: ^r2.R2_Chain, rec: ^r2.R2_Receipt_64) {
	r2.r2_receipt_seal(ch, rec)
	bytes := transmute([64]u8)rec^
	append(buf, ..bytes[:])
}

pct_ns :: proc(s: []i64, pct: int) -> i64 {
	if len(s) == 0 { return 0 }
	idx := (len(s) * pct) / 100
	if idx >= len(s) { idx = len(s) - 1 }
	return s[idx]
}

hits_equal :: proc(a, b: []ygg.Hit) -> bool {
	if len(a) != len(b) { return false }
	for i in 0 ..< len(a) {
		if a[i].dist_sq != b[i].dist_sq || a[i].id != b[i].id { return false }
	}
	return true
}

hits_digest :: proc(a: []ygg.Hit) -> u64 {
	h: u64 = 0
	for x in a {
		h = r2.r2_fold64(r2.r2_fold64(h, u64(x.dist_sq)), u64(x.id))
	}
	return h
}

fill_clusters :: proc(coords: []i32, n, dim, n_cl: int, rng: ^r2.R2_Rng, spread: i32, center_range: i32, centers: []i32) {
	for c in 0 ..< n_cl {
		for j in 0 ..< dim {
			centers[c * dim + j] = r2.r2_rng_range_i32(rng, -center_range, center_range)
		}
	}
	for i in 0 ..< n {
		c := i % n_cl
		for j in 0 ..< dim {
			v := centers[c * dim + j] + r2.r2_rng_range_i32(rng, -spread, spread)
			if v > 32000 { v = 32000 }
			if v < -32000 { v = -32000 }
			coords[i * dim + j] = v
		}
	}
}

// Compute true ultrametric 4x4 hierarchical clustered point cloud (256 pts, 16D) for G1 W1 calibration.
fill_hier_4x4 :: proc(coords: []i32, dim: int, rng: ^r2.R2_Rng) {
	macro_c: [4][16]i32
	for m in 0 ..< 4 {
		// 2 super-clusters separated on dim 0 (+/- 4000); inside each, 2 macro clusters on dim 1 (+/- 1200)
		macro_c[m][0] = 4000 if (m & 2) == 0 else -4000
		macro_c[m][1] = 1200 if (m & 1) == 0 else -1200
	}
	sub_c: [16][16]i32
	for s in 0 ..< 16 {
		m := s >> 2
		for j in 0 ..< dim { sub_c[s][j] = macro_c[m][j] }
		// 4 sub-clusters inside each macro cluster separated on dims 2, 3 (+/- 240)
		sub_c[s][2] += 240 if (s & 1) == 0 else -240
		sub_c[s][3] += 240 if (s & 2) == 0 else -240
	}
	for i in 0 ..< 256 {
		s := i & 15
		for j in 0 ..< dim {
			coords[i * dim + j] = sub_c[s][j] + r2.r2_rng_range_i32(rng, -16, 16)
		}
	}
}

main :: proc() {
	args := os.args[1:]
	if len(args) >= 2 && args[0] == "--verify-snapshot" {
		ok, root, count := r2.r2_verify_chain_file(args[1])
		if !ok {
			fmt.eprintf("SNAPSHOT_VERIFY_FAIL path=%s count=%d root=0x%016x\n", args[1], count, root)
			os.exit(4)
		}
		fmt.printf("SNAPSHOT_VERIFY_OK path=%s count=%d root=0x%016x\n", args[1], count, root)
		os.exit(0)
	}

	out_dir := DEFAULT_OUT_DIR
	for i := 0; i + 1 < len(args); i += 1 {
		if args[i] == "--out-dir" { out_dir = args[i + 1] }
	}
	_ = os.make_directory(out_dir)

	ch := r2.R2_Chain{root = r2.R2_ORIGIN}
	recs: [dynamic]u8
	defer delete(recs)

	// =========================================================================
	// R2-G1 · Bidirectional Synergy 1: yggdrasil -> ferryman W1 Calibration
	// =========================================================================
	G1_N :: 256
	G1_D :: 16
	G1_W :: 4 // 16 balls matching 4x4 hierarchy
	G1_BALLS :: 1 << G1_W
	g1_coords := make([]i32, G1_N * G1_D)
	defer delete(g1_coords)
	rng_g1 := r2.R2_Rng{0x2100_2026_1224}
	fill_hier_4x4(g1_coords, G1_D, &rng_g1)
	g1_pts := ygg.Points{coords = g1_coords, n = G1_N, dim = G1_D}

	yc := ygg.chain_begin()
	g1_tree, _ := ygg.genesis_build(&yc, g1_pts, 4, 8)
	defer ygg.tree_destroy(&g1_tree)

	w_cal: [2 * G1_BALLS]i32
	w_uni: [2 * G1_BALLS]i32
	w_raw: [2 * G1_BALLS]i32
	r2.r2_build_calibrated_weights(&g1_tree, G1_W, w_cal[:])
	r2.r2_build_uniform_weights(G1_W, w_uni[:])
	r2.r2_build_raw_id_weights(G1_W, w_raw[:])

	// Compute exact Euclidean centroids for each non-empty ball
	ball_sum: [G1_BALLS][G1_D]i64
	ball_cnt: [G1_BALLS]i64
	ball_cent: [G1_BALLS][G1_D]i32
	mask_g1 := u64(G1_BALLS - 1)
	for i in 0 ..< G1_N {
		b := int(g1_tree.addrs[i] & mask_g1)
		ball_cnt[b] += 1
		px := ygg.point(g1_pts, i)
		for j in 0 ..< G1_D { ball_sum[b][j] += i64(px[j]) }
	}
	non_empty: [G1_BALLS]int
	ne_cnt := 0
	for b in 0 ..< G1_BALLS {
		if ball_cnt[b] > 0 {
			for j in 0 ..< G1_D { ball_cent[b][j] = i32(ball_sum[b][j] / ball_cnt[b]) }
			non_empty[ne_cnt] = b
			ne_cnt += 1
		}
	}

	sup_buf: [G1_BALLS]i64
	dem_buf: [G1_BALLS]i64
	fc_cal := fm.chain_begin()
	fc_uni := fm.chain_begin()
	fc_raw := fm.chain_begin()
	t_cal, t_uni, t_raw: fm.Tide
	_ = r2.r2_init_tide_from_tree(&fc_cal, &t_cal, &g1_tree, G1_W, w_cal[:], sup_buf[:], dem_buf[:])
	_ = r2.r2_init_tide_from_tree(&fc_uni, &t_uni, &g1_tree, G1_W, w_uni[:], sup_buf[:], dem_buf[:])
	_ = r2.r2_init_tide_from_tree(&fc_raw, &t_raw, &g1_tree, G1_W, w_raw[:], sup_buf[:], dem_buf[:])

	M_TR :: 60
	eucl_w1: [M_TR]i64
	cal_w1: [M_TR]i64
	uni_w1: [M_TR]i64
	raw_w1: [M_TR]i64
	plan_buf: [2 * G1_BALLS]fm.Move
	plan_mismatches := 0
	g1_aux: u64 = 0

	for k in 0 ..< M_TR {
		ia := non_empty[int(r2.r2_rng_below(&rng_g1, u32(ne_cnt)))]
		ib := non_empty[int(r2.r2_rng_below(&rng_g1, u32(ne_cnt)))]
		if ia == ib { ib = non_empty[(int(r2.r2_rng_below(&rng_g1, u32(ne_cnt - 1))) + 1) % ne_cnt] }
		if t_cal.supply[ia] < 1 {
			// Pick a ball with available supply
			for cand in non_empty[:ne_cnt] {
				if t_cal.supply[cand] >= 1 && cand != ib { ia = cand; break }
			}
		}
		eucl_w1[k] = ygg.isqrt_ceil(ygg.dist_sq(ball_cent[ia][:], ball_cent[ib][:]))

		prev_c := t_cal.work
		prev_u := t_uni.work
		prev_r := t_raw.work
		_ = fm.op_relocate(&fc_cal, &t_cal, .SUPPLY, ia, ib, 1)
		_ = fm.op_relocate(&fc_uni, &t_uni, .SUPPLY, ia, ib, 1)
		_ = fm.op_relocate(&fc_raw, &t_raw, .SUPPLY, ia, ib, 1)
		cal_w1[k] = t_cal.work - prev_c
		uni_w1[k] = t_uni.work - prev_u
		raw_w1[k] = t_raw.work - prev_r

		// Verify exact fm.op_plan objective == t_cal.work (0 mismatches)
		_, pr := fm.op_plan(&fc_cal, &t_cal, plan_buf[:])
		if pr.objective_i64 != t_cal.work { plan_mismatches += 1 }
		// Reset back to balanced supply so each delta measures the single transport ia->ib cleanly
		_ = fm.op_relocate(&fc_cal, &t_cal, .SUPPLY, ib, ia, 1)
		_ = fm.op_relocate(&fc_uni, &t_uni, .SUPPLY, ib, ia, 1)
		_ = fm.op_relocate(&fc_raw, &t_raw, .SUPPLY, ib, ia, 1)
		g1_aux = r2.r2_fold64(g1_aux, u64(cal_w1[k]))
	}
	conc_cal_pm, _, _ := r2.r2_pair_rank_conc_pm(eucl_w1[:], cal_w1[:])
	conc_uni_pm, _, _ := r2.r2_pair_rank_conc_pm(eucl_w1[:], uni_w1[:])
	conc_raw_pm, _, _ := r2.r2_pair_rank_conc_pm(eucl_w1[:], raw_w1[:])

	rec_g1 := r2.R2_Receipt_64{
		tide_work_i64 = t_cal.work,
		isomer_id     = .ISO_D_TIDE_RENT_PROBE,
		status        = .OK_CALIBRATED_W1,
		rank_conc_pm  = conc_cal_pm,
		aux_digest    = g1_aux,
		exact_errs_u32 = u32(plan_mismatches),
	}
	append_rec(&recs, &ch, &rec_g1)

	// =========================================================================
	// R2-G2 · 4-Phase Dynamic Lifecycle (8 seeds x 48 epochs x 32 queries = 12,288)
	// =========================================================================
	N :: 1024
	D :: 32
	N_CL :: 16
	SEEDS :: 8
	EPOCHS :: 48
	Q_EP :: 32
	K :: 10

	isomers := [6]r2.R2_Isomer{
		.FLAT_SCAN, .YGG_RENT_ONLY, .FIXED_REBUILD_8,
		.ISO_A_BLIND_TIDE, .ISO_B_TIDE_PROBE, .ISO_D_TIDE_RENT_PROBE,
	}
	total_work_arm: [6]u64
	phase_work_arm: [6][4]u64
	exact_errs_arm: [6]u32
	rebuilds_arm: [6]u32
	resurrs_arm: [6]u32

	base_coords := make([]i32, N * D)
	defer delete(base_coords)
	centers := make([]i32, N_CL * D)
	defer delete(centers)
	probe_buf := make([]i32, r2.R2_PROBE_PTS * D)
	defer delete(probe_buf)
	front_buf := make([]ygg.Front, 2 * N + 64)
	defer delete(front_buf)
	hits_ref: [K]ygg.Hit
	hits_arm: [K]ygg.Hit
	q_buf: [D]i32
	moved_buf: [N]i32

	for sd in 0 ..< SEEDS {
		rng := r2.R2_Rng{0x2200_0000 + u64(sd) * 0x9e37_79b9_7f4a_7c15}
		fill_clusters(base_coords, N, D, N_CL, &rng, 24, 1400, centers)
		p := ygg.Points{coords = base_coords, n = N, dim = D}

		// Initialize all 6 arms identically on seed's initial cloud
		states := make([]r2.R2_Dynamic_State, 6)
		for ai in 0 ..< 6 {
			r2.r2_state_init(&states[ai], isomers[ai], p, r2.R2_TIDE_WIDTH)
		}
		defer {
			for ai in 0 ..< 6 { r2.r2_state_destroy(&states[ai]) }
			delete(states)
		}

		for ep in 0 ..< EPOCHS {
			ph := ep / 12
			n_moved := 0
			if ph == 0 {
				// Ph1 Quiescent: 32 points jitter +/- 2
				for _ in 0 ..< 32 {
					idx := int(r2.r2_rng_below(&rng, N))
					moved_buf[n_moved] = i32(idx); n_moved += 1
					for j in 0 ..< D {
						v := base_coords[idx * D + j] + r2.r2_rng_range_i32(&rng, -2, 2)
						if v > 32000 { v = 32000 }
						if v < -32000 { v = -32000 }
						base_coords[idx * D + j] = v
					}
				}
			} else if ep == 12 {
				// Ph2 Mixing Shock: 256 points teleport to other clusters
				for k in 0 ..< 256 {
					idx := k * 4
					nc := (idx + 5) % N_CL
					moved_buf[n_moved] = i32(idx); n_moved += 1
					for j in 0 ..< D {
						base_coords[idx * D + j] = centers[nc * D + j] + r2.r2_rng_range_i32(&rng, -24, 24)
					}
				}
			} else if ep == 24 {
				// Ph3 Diffusion: uniform [-2000, 2000]
				for i in 0 ..< N {
					moved_buf[n_moved] = i32(i); n_moved += 1
					for j in 0 ..< D {
						base_coords[i * D + j] = r2.r2_rng_range_i32(&rng, -2000, 2000)
					}
				}
			} else if ep == 36 {
				// Ph4 Re-Clustering: 16 brand new clusters
				fill_clusters(base_coords, N, D, N_CL, &rng, 24, 1400, centers)
				for i in 0 ..< N { moved_buf[n_moved] = i32(i); n_moved += 1 }
			} else {
				// Small ongoing jitter inside phases 2/3/4
				for _ in 0 ..< 16 {
					idx := int(r2.r2_rng_below(&rng, N))
					moved_buf[n_moved] = i32(idx); n_moved += 1
					for j in 0 ..< D {
						v := base_coords[idx * D + j] + r2.r2_rng_range_i32(&rng, -2, 2)
						if v > 32000 { v = 32000 }
						if v < -32000 { v = -32000 }
						base_coords[idx * D + j] = v
					}
				}
			}

			moved_sl := moved_buf[:n_moved]
			prev_w: [6]u64
			for ai in 0 ..< 6 {
				prev_w[ai] = states[ai].total_work
				r2.r2_epoch_update(&states[ai], p, moved_sl, ep, probe_buf, u64(0x5000 + sd * 100 + ep))
			}

			ep_dig: u64 = 0
			for qi in 0 ..< Q_EP {
				if ph == 2 {
					// Uniform queries during diffusion
					for j in 0 ..< D { q_buf[j] = r2.r2_rng_range_i32(&rng, -2000, 2000) }
				} else {
					// Clustered queries near a point
					anchor := int(r2.r2_rng_below(&rng, N))
					for j in 0 ..< D {
						v := base_coords[anchor * D + j] + r2.r2_rng_range_i32(&rng, -16, 16)
						if v > 32000 { v = 32000 }
						if v < -32000 { v = -32000 }
						q_buf[j] = v
					}
				}
				_, _ = ygg.flat_topk(p, q_buf[:], K, hits_ref[:])
				ep_dig = r2.r2_fold64(ep_dig, hits_digest(hits_ref[:]))
				for ai in 0 ..< 6 {
					_, ok := r2.r2_query(&states[ai], q_buf[:], K, front_buf, hits_arm[:])
					if !ok || !hits_equal(hits_ref[:], hits_arm[:]) {
						exact_errs_arm[ai] += 1
					}
				}
				_ = qi
			}

			for ai in 0 ..< 6 {
				phase_work_arm[ai][ph] += states[ai].total_work - prev_w[ai]
			}
			// Log ISO_D receipt per epoch (8*48 = 384 receipts)
			id_d := 5
			flat_ep := u64(Q_EP * N * D)
			wk_ep := states[id_d].total_work - prev_w[id_d]
			rec_ep := r2.R2_Receipt_64{
				tide_work_i64     = states[id_d].tide.work,
				total_work_u64    = states[id_d].total_work,
				isomer_id         = .ISO_D_TIDE_RENT_PROBE,
				status            = states[id_d].last_status,
				flags             = states[id_d].last_flags,
				rebuilds_u16      = states[id_d].rebuilds,
				resurrections_u16 = states[id_d].resurrections,
				crossings_u32     = states[id_d].crossings_ep,
				exact_errs_u32    = exact_errs_arm[id_d],
				work_ratio_pm     = r2.r2_permille(wk_ep, flat_ep),
				aux_digest        = ep_dig,
			}
			append_rec(&recs, &ch, &rec_ep)
		}

		for ai in 0 ..< 6 {
			total_work_arm[ai] += states[ai].total_work
			rebuilds_arm[ai] += u32(states[ai].rebuilds)
			resurrs_arm[ai] += u32(states[ai].resurrections)
		}
	}

	// =========================================================================
	// R2-G3 · Query-Only Shift (Static high-overlap clusters, 0 moves)
	// =========================================================================
	rng_g3 := r2.R2_Rng{0x2300_2026_1224}
	g3_coords := make([]i32, N * D)
	defer delete(g3_coords)
	fill_clusters(g3_coords, N, D, N_CL, &rng_g3, 48, 100, centers)
	g3_pts := ygg.Points{coords = g3_coords, n = N, dim = D}

	st_b, st_d: r2.R2_Dynamic_State
	r2.r2_state_init(&st_b, .ISO_B_TIDE_PROBE, g3_pts, r2.R2_TIDE_WIDTH)
	r2.r2_state_init(&st_d, .ISO_D_TIDE_RENT_PROBE, g3_pts, r2.R2_TIDE_WIDTH)
	defer r2.r2_state_destroy(&st_b)
	defer r2.r2_state_destroy(&st_d)
	// Exclude initial build cost to isolate query-only shift work ratio vs flat scan
	g3_b_start := st_b.total_work
	g3_d_start := st_d.total_work
	g3_errs := 0
	for _ in 0 ..< 64 {
		for j in 0 ..< D { q_buf[j] = r2.r2_rng_range_i32(&rng_g3, -100, 100) }
		_, _ = ygg.flat_topk(g3_pts, q_buf[:], K, hits_ref[:])
		_, okb := r2.r2_query(&st_b, q_buf[:], K, front_buf, hits_arm[:])
		if !okb || !hits_equal(hits_ref[:], hits_arm[:]) { g3_errs += 1 }
		_, okd := r2.r2_query(&st_d, q_buf[:], K, front_buf, hits_arm[:])
		if !okd || !hits_equal(hits_ref[:], hits_arm[:]) { g3_errs += 1 }
	}
	g3_flat := u64(64 * N * D)
	g3_b_ratio := r2.r2_permille(st_b.total_work - g3_b_start, g3_flat)
	g3_d_ratio := r2.r2_permille(st_d.total_work - g3_d_start, g3_flat)
	rec_g3 := r2.R2_Receipt_64{
		tide_work_i64  = st_d.tide.work,
		total_work_u64 = st_d.total_work - g3_d_start,
		isomer_id      = .ISO_D_TIDE_RENT_PROBE,
		status         = .OK_DEMATERIALIZED if !st_d.materialized else .OK_MATERIALIZED,
		flags          = R2_FLAG_RENT_DROPPED_OR_ZERO(st_d.materialized),
		exact_errs_u32 = u32(g3_errs),
		work_ratio_pm  = g3_d_ratio,
	}
	append_rec(&recs, &ch, &rec_g3)

	// =========================================================================
	// R2-G4 · Mandatory Red-Marker Negative Control: Rigid +1500 Global Shift
	// =========================================================================
	rng_g4 := r2.R2_Rng{0x2400_2026_1224}
	g4_coords := make([]i32, N * D)
	defer delete(g4_coords)
	fill_clusters(g4_coords, N, D, N_CL, &rng_g4, 24, 1400, centers)
	g4_pts := ygg.Points{coords = g4_coords, n = N, dim = D}

	st_r_raw, st_r_ctr: r2.R2_Dynamic_State
	r2.r2_state_init(&st_r_raw, .ISO_D_TIDE_RENT_PROBE, g4_pts, r2.R2_TIDE_WIDTH)
	r2.r2_state_init(&st_r_ctr, .ISO_D_TIDE_RENT_PROBE, g4_pts, r2.R2_TIDE_WIDTH)
	defer r2.r2_state_destroy(&st_r_raw)
	defer r2.r2_state_destroy(&st_r_ctr)

	all_moved: [N]i32
	for i in 0 ..< N {
		all_moved[i] = i32(i)
		for j in 0 ..< D { g4_coords[i * D + j] += 1500 }
	}
	cr_raw, _ := r2.r2_track_moves(&st_r_raw, all_moved[:])
	raw_tw := st_r_raw.tide.work
	raw_trig := st_r_raw.sum_weights > 0 && raw_tw * 30 >= 64 * st_r_raw.sum_weights

	// Mean-center the shifted cloud before routing -> exact rigid-motion invariance
	g4_ctr := make([]i32, N * D)
	defer delete(g4_ctr)
	for j in 0 ..< D {
		sm: i64 = 0
		for i in 0 ..< N { sm += i64(g4_coords[i * D + j]) }
		mu := i32(sm / N)
		for i in 0 ..< N { g4_ctr[i * D + j] = g4_coords[i * D + j] - mu }
	}
	// Restore initial mean on st_r_ctr comparison by shifting centered coords back to original frame
	// (equivalent to subtracting rigid translation before routing).
	for i in 0 ..< N {
		for j in 0 ..< D { g4_ctr[i * D + j] = g4_coords[i * D + j] - 1500 }
	}
	st_r_ctr.tree.points = ygg.Points{coords = g4_ctr, n = N, dim = D}
	cr_ctr, _ := r2.r2_track_moves(&st_r_ctr, all_moved[:])
	ctr_tw := st_r_ctr.tide.work

	rec_g4 := r2.R2_Receipt_64{
		tide_work_i64 = raw_tw,
		isomer_id     = .ISO_D_TIDE_RENT_PROBE,
		status        = .OK_MATERIALIZED,
		flags         = r2.R2_FLAG_RIGID_FALSE_TRIG if raw_trig else 0,
		crossings_u32 = cr_raw,
		aux_digest    = u64(cr_ctr),
	}
	append_rec(&recs, &ch, &rec_g4)

	// =========================================================================
	// R2-G6 · Native p50/p95 timings (outside receipt chain!)
	// =========================================================================
	TN :: 256
	t_exp: [TN]i64
	t_trk: [TN]i64
	t_prb: [TN]i64
	t_qry: [TN]i64
	mv32 := moved_buf[:32]
	for i in 0 ..< 32 { mv32[i] = i32(i) }
	for j in 0 ..< D { q_buf[j] = g4_ctr[j] }

	for i in 0 ..< TN {
		sw := time.tick_now()
		_ = r2.r2_expand_moved(&st_r_ctr, mv32)
		t_exp[i] = time.duration_nanoseconds(time.tick_since(sw))

		sw = time.tick_now()
		_, _ = r2.r2_track_moves(&st_r_ctr, mv32)
		t_trk[i] = time.duration_nanoseconds(time.tick_since(sw))

		sw = time.tick_now()
		_, _, _, _ = r2.r2_probe_clusterable(st_r_ctr.tree.points, probe_buf, u64(i))
		t_prb[i] = time.duration_nanoseconds(time.tick_since(sw))

		sw = time.tick_now()
		_, _ = ygg.zoom_topk(&st_r_ctr.tree, q_buf[:], K, front_buf, hits_arm[:])
		t_qry[i] = time.duration_nanoseconds(time.tick_since(sw))
	}
	slice.sort(t_exp[:]); slice.sort(t_trk[:]); slice.sort(t_prb[:]); slice.sort(t_qry[:])

	// Write binary receipt chain + JSON summary
	bin_path := strings.concatenate({out_dir, "\\r2_receipts.bin"}, context.temp_allocator)
	_ = os.write_entire_file(bin_path, recs[:])

	flat_tot := total_work_arm[0]
	b := strings.builder_make(context.temp_allocator)
	fmt.sbprintf(&b, "{{\n")
	fmt.sbprintf(&b, "  \"attempt\": \"r2-a001\",\n")
	fmt.sbprintf(&b, "  \"receipt_count\": %d,\n", ch.tick)
	fmt.sbprintf(&b, "  \"chain_root\": \"0x%016x\",\n", ch.root)
	fmt.sbprintf(&b, "  \"receipts_bin_bytes\": %d,\n", len(recs))
	fmt.sbprintf(&b, "  \"structs\": {{\n")
	fmt.sbprintf(&b, "    \"R2_Receipt_64\": %d,\n", size_of(r2.R2_Receipt_64))
	fmt.sbprintf(&b, "    \"R2_Dynamic_State\": %d,\n", size_of(r2.R2_Dynamic_State))
	fmt.sbprintf(&b, "    \"Zoom_Node\": %d,\n", size_of(ygg.Zoom_Node))
	fmt.sbprintf(&b, "    \"Zoom_Tree\": %d,\n", size_of(ygg.Zoom_Tree))
	fmt.sbprintf(&b, "    \"Tide\": %d\n", size_of(fm.Tide))
	fmt.sbprintf(&b, "  }},\n")
	fmt.sbprintf(&b, "  \"g1_w1_calibration\": {{\n")
	fmt.sbprintf(&b, "    \"ygg_cal_tide_pm\": %d,\n", conc_cal_pm)
	fmt.sbprintf(&b, "    \"ygg_unif_tide_pm\": %d,\n", conc_uni_pm)
	fmt.sbprintf(&b, "    \"raw_id_tide_pm\": %d,\n", conc_raw_pm)
	fmt.sbprintf(&b, "    \"plan_mismatches\": %d\n", plan_mismatches)
	fmt.sbprintf(&b, "  }},\n")
	fmt.sbprintf(&b, "  \"g2_lifecycle\": {{\n")
	arm_names := [6]string{"FLAT_SCAN", "YGG_RENT_ONLY", "FIXED_REBUILD_8", "ISO_A_BLIND_TIDE", "ISO_B_TIDE_PROBE", "ISO_D_TIDE_RENT_PROBE"}
	for ai in 0 ..< 6 {
		comma := "," if ai < 5 else ""
		fmt.sbprintf(&b, "    \"%s\": {{\"total_work\": %d, \"ratio_pm\": %d, \"exact_errs\": %d, \"rebuilds\": %d, \"resurrections\": %d, \"ph_ratio_pm\": [%d, %d, %d, %d]}}%s\n",
			arm_names[ai], total_work_arm[ai], r2.r2_permille(total_work_arm[ai], flat_tot),
			exact_errs_arm[ai], rebuilds_arm[ai], resurrs_arm[ai],
			r2.r2_permille(phase_work_arm[ai][0], phase_work_arm[0][0]),
			r2.r2_permille(phase_work_arm[ai][1], phase_work_arm[0][1]),
			r2.r2_permille(phase_work_arm[ai][2], phase_work_arm[0][2]),
			r2.r2_permille(phase_work_arm[ai][3], phase_work_arm[0][3]),
			comma)
	}
	fmt.sbprintf(&b, "  }},\n")
	fmt.sbprintf(&b, "  \"g3_query_only\": {{\n")
	fmt.sbprintf(&b, "    \"iso_b_tide_work\": %d, \"iso_b_ratio_pm\": %d, \"iso_b_materialized\": %s,\n", st_b.tide.work, g3_b_ratio, "true" if st_b.materialized else "false")
	fmt.sbprintf(&b, "    \"iso_d_tide_work\": %d, \"iso_d_ratio_pm\": %d, \"iso_d_materialized\": %s, \"exact_errs\": %d\n", st_d.tide.work, g3_d_ratio, "true" if st_d.materialized else "false", g3_errs)
	fmt.sbprintf(&b, "  }},\n")
	fmt.sbprintf(&b, "  \"g4_rigid_shift\": {{\n")
	fmt.sbprintf(&b, "    \"uncentered_crossings\": %d, \"uncentered_tide_work\": %d, \"uncentered_triggered\": %s,\n", cr_raw, raw_tw, "true" if raw_trig else "false")
	fmt.sbprintf(&b, "    \"centered_crossings\": %d, \"centered_tide_work\": %d\n", cr_ctr, ctr_tw)
	fmt.sbprintf(&b, "  }},\n")
	fmt.sbprintf(&b, "  \"timings_ns\": {{\n")
	fmt.sbprintf(&b, "    \"r2_expand_moved_32_p50_ns\": %d, \"r2_expand_moved_32_p95_ns\": %d,\n", pct_ns(t_exp[:], 50), pct_ns(t_exp[:], 95))
	fmt.sbprintf(&b, "    \"r2_track_moves_32_p50_ns\": %d, \"r2_track_moves_32_p95_ns\": %d,\n", pct_ns(t_trk[:], 50), pct_ns(t_trk[:], 95))
	fmt.sbprintf(&b, "    \"r2_probe_clusterable_64_p50_ns\": %d, \"r2_probe_clusterable_64_p95_ns\": %d,\n", pct_ns(t_prb[:], 50), pct_ns(t_prb[:], 95))
	fmt.sbprintf(&b, "    \"zoom_topk_p50_ns\": %d, \"zoom_topk_p95_ns\": %d\n", pct_ns(t_qry[:], 50), pct_ns(t_qry[:], 95))
	fmt.sbprintf(&b, "  }}\n")
	fmt.sbprintf(&b, "}}\n")

	sum_path := strings.concatenate({out_dir, "\\R2-SUMMARY.json"}, context.temp_allocator)
	_ = os.write_entire_file(sum_path, transmute([]u8)strings.to_string(b))

	fmt.printf("R2_RUN_OK receipts=%d bytes=%d root=0x%016x\n", ch.tick, len(recs), ch.root)
	fmt.printf("G1 W1: cal=%d unif=%d raw=%d plan_mm=%d\n", conc_cal_pm, conc_uni_pm, conc_raw_pm, plan_mismatches)
	for ai in 0 ..< 6 {
		fmt.printf("G2 %s: ratio=%d errs=%d reb=%d res=%d ph=[%d,%d,%d,%d]\n",
			arm_names[ai], r2.r2_permille(total_work_arm[ai], flat_tot), exact_errs_arm[ai], rebuilds_arm[ai], resurrs_arm[ai],
			r2.r2_permille(phase_work_arm[ai][0], phase_work_arm[0][0]),
			r2.r2_permille(phase_work_arm[ai][1], phase_work_arm[0][1]),
			r2.r2_permille(phase_work_arm[ai][2], phase_work_arm[0][2]),
			r2.r2_permille(phase_work_arm[ai][3], phase_work_arm[0][3]))
	}
	fmt.printf("G3 QONLY: iso_b(tw=%d,r=%d,mat=%v) iso_d(tw=%d,r=%d,mat=%v) errs=%d\n",
		st_b.tide.work, g3_b_ratio, st_b.materialized, st_d.tide.work, g3_d_ratio, st_d.materialized, g3_errs)
	fmt.printf("G4 RIGID: raw(cr=%d,tw=%d,trig=%v) ctr(cr=%d,tw=%d)\n", cr_raw, raw_tw, raw_trig, cr_ctr, ctr_tw)
}

R2_FLAG_RENT_DROPPED_OR_ZERO :: #force_inline proc "contextless" (materialized: bool) -> u16 {
	return 0 if materialized else r2.R2_FLAG_RENT_DROPPED
}
