package main

import "core:fmt"
import "core:os"
import "core:strings"
import "core:time"
import mg4 "../src"

OUT_DIR :: "C:/orraea-odin-target/pantheon/runs/morphogeometria-a004"

write_file_str :: proc(path: string, content: string) {
	if os.write_entire_file(path, transmute([]u8)content) != nil {
		fmt.eprintfln("WRITE_ERR %s", path); os.exit(1)
	}
}

main :: proc() {
	os.make_directory(OUT_DIR)
	disc_s: i64 = 45
	hill_s: i64 = 45
	if len(os.args) == 2 && os.args[1] == "--smoke" {
		disc_s = 2; hill_s = 2
	}
	t_start := time.tick_now()
	gs := mg4.mg4_build_geoms(0x2026_A004)

	// Phase 1: Broad 10-Geometry x 8-Faculty Discovery Sweep
	sum_sc:   [mg4.MG4_NUM_FACS][mg4.MG4_NUM_GEOMS]u64
	sum_util: [mg4.MG4_NUM_FACS][mg4.MG4_NUM_GEOMS]i64
	sum_work: [mg4.MG4_NUM_FACS][mg4.MG4_NUM_GEOMS]u64
	cnt_sw: u64 = 0
	t_d := time.tick_now()
	for {
		sd := u64(0xD000_0000 + cnt_sw * 137)
		for fi in 0 ..< mg4.MG4_NUM_FACS {
			for gi in 0 ..< mg4.MG4_NUM_GEOMS {
				c := mg4.mg4_eval_faculty(fi, &gs[gi], sd)
				sum_sc[fi][gi] += u64(c.score_pm)
				sum_util[fi][gi] += i64(c.net_utility)
				sum_work[fi][gi] += c.work_ops
			}
		}
		cnt_sw += 1
		if i64(time.duration_nanoseconds(time.tick_since(t_d))) >= disc_s * 1_000_000_000 { break }
	}

	// Build discovered Pareto-best heterogeneous assignment (zero scenario IDs!)
	disc_assign: [mg4.MG4_NUM_FACS]int
	disc_raw_assign: [mg4.MG4_NUM_FACS]int
	mb := strings.builder_make(); defer strings.builder_destroy(&mb)
	fmt.sbprintf(&mb, "faculty,geometry,edges,diameter,mean_deg_x100,mean_score_pm,mean_net_util,mean_work_ops\n")
	pb := strings.builder_make(); defer strings.builder_destroy(&pb)
	fmt.sbprintf(&pb, "faculty,best_raw_geom,best_raw_pm,best_util_geom,best_util,fano_pm,delta_vs_fano_pm\n")

	for fi in 0 ..< mg4.MG4_NUM_FACS {
		best_u := i64(-999999); best_ug := 0
		best_s := u64(0); best_sg := 0
		for gi in 0 ..< mg4.MG4_NUM_GEOMS {
			ms := sum_sc[fi][gi] / max(cnt_sw, 1)
			mu := sum_util[fi][gi] / i64(max(cnt_sw, 1))
			mw := sum_work[fi][gi] / max(cnt_sw, 1)
			fmt.sbprintf(&mb, "%s,%s,%d,%d,%d,%d,%d,%d\n",
				mg4.MG4_FAC_NAMES[fi], mg4.MG4_GEOM_NAMES[gi],
				gs[gi].n_edges, gs[gi].diameter, gs[gi].mean_deg, ms, mu, mw)
			if mu > best_u { best_u = mu; best_ug = gi }
			if ms > best_s { best_s = ms; best_sg = gi }
		}
		disc_assign[fi] = best_ug
		disc_raw_assign[fi] = best_sg
		fano_pm := sum_sc[fi][0] / max(cnt_sw, 1)
		fmt.sbprintf(&pb, "%s,%s,%d,%s,%d,%d,%d\n",
			mg4.MG4_FAC_NAMES[fi], mg4.MG4_GEOM_NAMES[best_sg], best_s,
			mg4.MG4_GEOM_NAMES[best_ug], best_u, fano_pm, i64(best_s) - i64(fano_pm))
	}
	write_file_str(OUT_DIR + "/FACULTY-GEOMETRY-MATRIX.csv", strings.to_string(mb))
	write_file_str(OUT_DIR + "/GEOMETRY-PARETO-FRONTS.csv", strings.to_string(pb))

	// Phase 2: Rapid Targeted Hillclimbing over heterogeneous anatomies!
	rng_h := mg4.mg4_rng_init(0x4849_4C4C)
	cur_a := [mg4.MG4_NUM_FACS]int{0, 0, 0, 0, 0, 0, 0, 0} // start from ALL_FANO
	_, cur_u, _ := mg4.mg4_eval_anatomy(cur_a, &gs, 0xE000_0001)
	hc_iters: u64 = 0; hc_accepts: u64 = 0
	t_h := time.tick_now()
	for {
		cand := cur_a
		f_mut := int(mg4.mg4_rng_u64(&rng_h) % mg4.MG4_NUM_FACS)
		cand[f_mut] = int(mg4.mg4_rng_u64(&rng_h) % mg4.MG4_NUM_GEOMS)
		// Evaluate across 4 paired refinement seeds
		u_sum := 0
		for k in 0 ..< 4 {
			_, uk, _ := mg4.mg4_eval_anatomy(cand, &gs, u64(0xE100_0000 + k * 97))
			u_sum += uk
		}
		mu := u_sum / 4
		if mu > cur_u {
			cur_a = cand; cur_u = mu; hc_accepts += 1
		}
		hc_iters += 1
		if (hc_iters & 15) == 0 && i64(time.duration_nanoseconds(time.tick_since(t_h))) >= hill_s * 1_000_000_000 { break }
	}

	// Phase 3: Fresh Untouched 64-Seed Confirmation!
	CONF_SEEDS :: 64
	eval_conf :: proc(assign: [mg4.MG4_NUM_FACS]int, gs: ^[mg4.MG4_NUM_GEOMS]mg4.Mg4_Geom) -> (mp, mu: int, mc: u64) {
		ps, us: int
		for s in 0 ..< CONF_SEEDS {
			p, u, c := mg4.mg4_eval_anatomy(assign, gs, u64(0xCAFE_A004_0000 + s * 223))
			ps += p; us += u; mc += u64(c)
		}
		return ps / CONF_SEEDS, us / CONF_SEEDS, mc / CONF_SEEDS
	}
	all_fano := [8]int{0,0,0,0,0,0,0,0}
	all_ring := [8]int{1,1,1,1,1,1,1,1}
	all_star := [8]int{2,2,2,2,2,2,2,2}
	all_comp := [8]int{7,7,7,7,7,7,7,7}
	rand_het := [8]int{8,5,3,9,0,1,7,4}

	fp, fu, fc := eval_conf(all_fano, &gs)
	rp, ru, rc := eval_conf(all_ring, &gs)
	sp, su, sc := eval_conf(all_star, &gs)
	cp, cu, cc := eval_conf(all_comp, &gs)
	xp, xu, xc := eval_conf(rand_het, &gs)
	dp, du, dc := eval_conf(disc_assign, &gs)
	hp, hu, hc := eval_conf(cur_a, &gs)

	tot_ms := u64(time.duration_milliseconds(time.tick_since(t_start)))
	ab := strings.builder_make(); defer strings.builder_destroy(&ab)
	fmt.sbprintf(&ab,
		"{{\n  \"schema\": \"MORPHOGEOMETRIA-A004-ANATOMY-V01\",\n  \"elapsed_ms\": %d,\n  \"disc_sweeps\": %d,\n  \"hc_iters\": %d,\n  \"hc_accepts\": %d,\n  \"confirm_seeds\": %d,\n  \"anatomies\": {{\n    \"ALL_FANO\": {{\"mean_pm\": %d, \"net_util\": %d, \"total_comm\": %d}},\n    \"ALL_RING\": {{\"mean_pm\": %d, \"net_util\": %d, \"total_comm\": %d}},\n    \"ALL_STAR\": {{\"mean_pm\": %d, \"net_util\": %d, \"total_comm\": %d}},\n    \"ALL_COMPLETE\": {{\"mean_pm\": %d, \"net_util\": %d, \"total_comm\": %d}},\n    \"RANDOM_HETERO\": {{\"mean_pm\": %d, \"net_util\": %d, \"total_comm\": %d}},\n    \"DISCOVERED_HETERO\": {{\"mean_pm\": %d, \"net_util\": %d, \"total_comm\": %d, \"assign\": [%d,%d,%d,%d,%d,%d,%d,%d]}},\n    \"HILLCLIMBED_HETERO\": {{\"mean_pm\": %d, \"net_util\": %d, \"total_comm\": %d, \"assign\": [%d,%d,%d,%d,%d,%d,%d,%d]}}\n  }}\n}}\n",
		tot_ms, cnt_sw, hc_iters, hc_accepts, CONF_SEEDS,
		fp, fu, fc, rp, ru, rc, sp, su, sc, cp, cu, cc, xp, xu, xc,
		dp, du, dc, disc_assign[0], disc_assign[1], disc_assign[2], disc_assign[3], disc_assign[4], disc_assign[5], disc_assign[6], disc_assign[7],
		hp, hu, hc, cur_a[0], cur_a[1], cur_a[2], cur_a[3], cur_a[4], cur_a[5], cur_a[6], cur_a[7])
	write_file_str(OUT_DIR + "/ANATOMY-COMPARISON.json", strings.to_string(ab))

	fmt.printfln("MG4_OK elapsed_ms=%d disc_sw=%d hc=%d(%d) ALL_FANO=%d(u=%d) ALL_RING=%d(u=%d) ALL_STAR=%d(u=%d) ALL_COMP=%d(u=%d) DISC_HET=%d(u=%d) HC_HET=%d(u=%d)",
		tot_ms, cnt_sw, hc_iters, hc_accepts, fp, fu, rp, ru, sp, su, cp, cu, dp, du, hp, hu)
}
