package main

// Glasswing Phoenix V2 & V3 — Untouched Fresh Confirmation Suite!
// Evaluates frozen glasswing-tempest-a002 vs Phoenix V2 vs Phoenix V3 on TWO completely
// untouched confirmation seed sets:
//   - Set A: fresh seeds 701..732 (32 seeds)
//   - Set B: brand-new confirmation seeds 901..932 (32 seeds)
// (Discovery hillclimb used seeds 501..532 ONLY; neither 701..732 nor 901..932 was tuned on!)
// Emits deterministic JSON report to path passed via CLI arg (or default output path).

import "core:fmt"
import "core:os"
import "core:strings"
import "core:time"
import gw "../../glasswing-tempest-a002/src"
import phx "../src"

g_tw5: gw.GW_TinyWingV5
g_pw2: phx.PHX_WingV2
g_pw3: phx.PHX_WingV3

rand_x24 :: #force_inline proc "contextless" (r: ^gw.GW_Rng) -> u32 {
	return gw.gw_rng_next(r) & 0xFF_FFFF
}

rand_x64 :: #force_inline proc "contextless" (r: ^gw.GW_Rng) -> u64 {
	return u64(gw.gw_rng_next(r)) | (u64(gw.gw_rng_next(r)) << 32)
}

pct_err :: #force_inline proc "contextless" (err, den: i64) -> f64 {
	return 100.0 * f64(den - err) / f64(den) if den > 0 else 0.0
}

pct_ok :: #force_inline proc "contextless" (ok, den: i64) -> f64 {
	return 100.0 * f64(ok) / f64(den) if den > 0 else 0.0
}

run_confirm_block :: proc(sb: ^strings.Builder, label: string, seed_start: int, is_last: bool) {
	seed_end := seed_start + 32
	fmt.printf("\n================ CONFIRMATION BLOCK: %s (seeds %d..%d) ================\n", label, seed_start, seed_end - 1)
	fmt.sbprintf(sb, "  \"%s\": {{\n", label)
	fmt.sbprintf(sb, "    \"seed_start\": %d, \"seed_end\": %d,\n", seed_start, seed_end - 1)

	// ---- 1. ABRUPT SWAP & GRADUAL 512-TICK RAMP ----
	{
		det_a, det_p2, det_p3 := 0, 0, 0
		lat_a, lat_p2, lat_p3 := 0, 0, 0
		for seed in seed_start..<seed_end {
			for ver in 0..<3 {
				r := gw.GW_Rng{x = u32(seed) * 775729 + 111}
				pa, pb: gw.GW_Pool
				gw.gw_pool_init(&pa, &r); gw.gw_pool_init(&pb, &r)
				pp: [2][2]gw.GW_Program
				for i in 0..<2 { for j in 0..<2 { gw.gw_program_init(&pp[i][j], &r, false, 0) } }
				mix := gw.gw_rng_next(&r) & 4095
				for gw.gw_pop32(mix) != 6 { mix = gw.gw_rng_next(&r) & 4095 }
				if ver == 0 {
					gw.gw_tw5_reset(&g_tw5, true, true, true, true, true, true, false)
					for _ in 0..<2048 {
						x := rand_x24(&r); c := gw.gw_rng_pick(&r, 2)
						gw.gw_tw5_step(&g_tw5, x, c, gw.gw_program_label(&pp[0][c], x, &pa, &pb, 0))
					}
					a0 := g_tw5.cusum_alarms
					for t in 1..=256 {
						x := rand_x24(&r); c := gw.gw_rng_pick(&r, 2)
						gw.gw_tw5_step(&g_tw5, x, c, gw.gw_program_label(&pp[1][c], x, &pa, &pb, mix))
						if g_tw5.cusum_alarms > a0 { det_a += 1; lat_a += t; break }
					}
				} else if ver == 1 {
					phx.phx_w2_reset(&g_pw2, true, true, true, true, true, true, false, true)
					for _ in 0..<2048 {
						x := rand_x24(&r); c := gw.gw_rng_pick(&r, 2)
						phx.phx_w2_step(&g_pw2, x, c, gw.gw_program_label(&pp[0][c], x, &pa, &pb, 0))
					}
					a0 := g_pw2.cusum_alarms
					for t in 1..=256 {
						x := rand_x24(&r); c := gw.gw_rng_pick(&r, 2)
						phx.phx_w2_step(&g_pw2, x, c, gw.gw_program_label(&pp[1][c], x, &pa, &pb, mix))
						if g_pw2.cusum_alarms > a0 { det_p2 += 1; lat_p2 += t; break }
					}
				} else {
					phx.phx_w3_reset(&g_pw3, true, true, true, true, true, true, false)
					for _ in 0..<2048 {
						x := rand_x24(&r); c := gw.gw_rng_pick(&r, 2)
						phx.phx_w3_step(&g_pw3, x, c, gw.gw_program_label(&pp[0][c], x, &pa, &pb, 0))
					}
					a0 := g_pw3.cusum_alarms
					for t in 1..=256 {
						x := rand_x24(&r); c := gw.gw_rng_pick(&r, 2)
						phx.phx_w3_step(&g_pw3, x, c, gw.gw_program_label(&pp[1][c], x, &pa, &pb, mix))
						if g_pw3.cusum_alarms > a0 { det_p3 += 1; lat_p3 += t; break }
					}
				}
			}
		}
		fmt.printf("  abrupt_swap      | a002=%2d/32 (%.2ft) | V2=%2d/32 (%.2ft) | V3=%2d/32 (%.2ft)\n",
			det_a, f64(lat_a)/f64(max(det_a,1)),
			det_p2, f64(lat_p2)/f64(max(det_p2,1)),
			det_p3, f64(lat_p3)/f64(max(det_p3,1)))
		fmt.sbprintf(sb, "    \"abrupt_swap\": {{ \"a002_det\": %d, \"a002_lat\": %.4f, \"v2_det\": %d, \"v2_lat\": %.4f, \"v3_det\": %d, \"v3_lat\": %.4f }},\n",
			det_a, f64(lat_a)/f64(max(det_a,1)),
			det_p2, f64(lat_p2)/f64(max(det_p2,1)),
			det_p3, f64(lat_p3)/f64(max(det_p3,1)))

		gdet: [3]i64
		gl256: [3]f64
		gall: [3]f64
		for ver in 0..<3 {
			det, e_l256, n_l256, e_all, n_all: i64
			for seed in seed_start..<seed_end {
				r := gw.GW_Rng{x = u32(seed) * 775729}
				pa, pb: gw.GW_Pool
				gw.gw_pool_init(&pa, &r); gw.gw_pool_init(&pb, &r)
				pp: [2][2]gw.GW_Program
				for i in 0..<2 { for j in 0..<2 { gw.gw_program_init(&pp[i][j], &r, false, 0) } }
				mix := gw.gw_rng_next(&r) & 4095
				for gw.gw_pop32(mix) != 6 { mix = gw.gw_rng_next(&r) & 4095 }
				if ver == 0 {
					gw.gw_tw5_reset(&g_tw5, true, true, true, true, true, true, false)
					for _ in 0..<2048 {
						x := rand_x24(&r); c := gw.gw_rng_pick(&r, 2)
						gw.gw_tw5_step(&g_tw5, x, c, gw.gw_program_label(&pp[0][c], x, &pa, &pb, 0))
					}
					a0 := g_tw5.cusum_alarms
					for t in 0..<512 {
						x := rand_x24(&r); c := gw.gw_rng_pick(&r, 2)
						un := gw.gw_rng_pick(&r, 512) < t
						gw.gw_tw5_step(&g_tw5, x, c, gw.gw_program_label(&pp[1 if un else 0][c], x, &pa, &pb, mix if un else 0))
					}
					for t in 0..<2048 {
						x := rand_x24(&r); c := gw.gw_rng_pick(&r, 2)
						y := gw.gw_program_label(&pp[1][c], x, &pa, &pb, mix)
						pr := gw.gw_tw5_step(&g_tw5, x, c, y)
						eb := i64(gw.gw_pop32(pr.word ~ y))
						e_all += eb; n_all += 20
						if t >= 1792 { e_l256 += eb; n_l256 += 20 }
					}
					if g_tw5.cusum_alarms > a0 { det += 1 }
				} else if ver == 1 {
					phx.phx_w2_reset(&g_pw2, true, true, true, true, true, true, false, true)
					for _ in 0..<2048 {
						x := rand_x24(&r); c := gw.gw_rng_pick(&r, 2)
						phx.phx_w2_step(&g_pw2, x, c, gw.gw_program_label(&pp[0][c], x, &pa, &pb, 0))
					}
					a0 := g_pw2.cusum_alarms
					for t in 0..<512 {
						x := rand_x24(&r); c := gw.gw_rng_pick(&r, 2)
						un := gw.gw_rng_pick(&r, 512) < t
						phx.phx_w2_step(&g_pw2, x, c, gw.gw_program_label(&pp[1 if un else 0][c], x, &pa, &pb, mix if un else 0))
					}
					for t in 0..<2048 {
						x := rand_x24(&r); c := gw.gw_rng_pick(&r, 2)
						y := gw.gw_program_label(&pp[1][c], x, &pa, &pb, mix)
						pr := phx.phx_w2_step(&g_pw2, x, c, y)
						eb := i64(gw.gw_pop32(pr.word ~ y))
						e_all += eb; n_all += 20
						if t >= 1792 { e_l256 += eb; n_l256 += 20 }
					}
					if g_pw2.cusum_alarms > a0 { det += 1 }
				} else {
					phx.phx_w3_reset(&g_pw3, true, true, true, true, true, true, false)
					for _ in 0..<2048 {
						x := rand_x24(&r); c := gw.gw_rng_pick(&r, 2)
						phx.phx_w3_step(&g_pw3, x, c, gw.gw_program_label(&pp[0][c], x, &pa, &pb, 0))
					}
					a0 := g_pw3.cusum_alarms
					for t in 0..<512 {
						x := rand_x24(&r); c := gw.gw_rng_pick(&r, 2)
						un := gw.gw_rng_pick(&r, 512) < t
						phx.phx_w3_step(&g_pw3, x, c, gw.gw_program_label(&pp[1 if un else 0][c], x, &pa, &pb, mix if un else 0))
					}
					for t in 0..<2048 {
						x := rand_x24(&r); c := gw.gw_rng_pick(&r, 2)
						y := gw.gw_program_label(&pp[1][c], x, &pa, &pb, mix)
						pr := phx.phx_w3_step(&g_pw3, x, c, y)
						eb := i64(gw.gw_pop32(pr.word ~ y))
						e_all += eb; n_all += 20
						if t >= 1792 { e_l256 += eb; n_l256 += 20 }
					}
					if g_pw3.cusum_alarms > a0 { det += 1 }
				}
			}
			gdet[ver] = det
			gl256[ver] = pct_err(e_l256, n_l256)
			gall[ver] = pct_err(e_all, n_all)
		}
		fmt.printf("  gradual_512_ramp | a002=%2d/32 %6.2f%% | V2=%2d/32 %6.2f%% | V3=%2d/32 %6.2f%% (all %6.2f%%)\n",
			gdet[0], gl256[0], gdet[1], gl256[1], gdet[2], gl256[2], gall[2])
		fmt.sbprintf(sb, "    \"gradual_512_ramp\": {{ \"a002_det\": %d, \"a002_l256_pct\": %.4f, \"a002_all_pct\": %.4f, \"v2_det\": %d, \"v2_l256_pct\": %.4f, \"v2_all_pct\": %.4f, \"v3_det\": %d, \"v3_l256_pct\": %.4f, \"v3_all_pct\": %.4f }},\n",
			gdet[0], gl256[0], gall[0], gdet[1], gl256[1], gall[1], gdet[2], gl256[2], gall[2])
	}

	// ---- 2. ALL 5 MULTI-OUTPUT REGIMES ----
	{
		scens := [5]int{0, 6, 8, 9, 10}
		snames := [5]string{"joint", "unbalanced", "pairedEven", "newSkills", "pure3xor_gates"}
		strings.write_string(sb, "    \"multi_output\": {\n")
		for si in 0..<5 {
			scen := scens[si]
			bal_init := false if scen == 10 else true
			l256_v: [3]f64
			all_v: [3]f64
			vh2, vh3: i64
			for ver in 0..<3 {
				e_l256, n_l256, e_all, n_all: i64
				for seed in seed_start..<seed_end {
					r := gw.GW_Rng{x = u32(seed) * 775729}
					a, b: gw.GW_Pool
					gw.gw_pool_init(&a, &r); gw.gw_pool_init(&b, &r)
					p: [2][2]gw.GW_Program
					tk := 4 if scen == 8 else (3 if scen == 10 else 0)
					for i in 0..<2 { for j in 0..<2 { gw.gw_program_init(&p[i][j], &r, false, tk) } }
					if scen == 6 {
						for j in 0..<2 { for g in 0..<gw.GW_L { for z in 0..<8 { p[1][j].g[g].tab[z] = u8(gw.gw_rng_pick(&r, 4)) } } }
					}
					lens := [4]int{2891 + gw.gw_rng_pick(&r, 733), 2917 + gw.gw_rng_pick(&r, 733), 2841 + gw.gw_rng_pick(&r, 733), 2701 + gw.gw_rng_pick(&r, 733)}
					other := gw.GW_Rng{x = u32(seed) * 155093}
					fresh: gw.GW_Pool
					gw.gw_pool_init(&fresh, &other)
					mix := gw.gw_rng_next(&r) & 4095
					for gw.gw_pop32(mix) != 6 { mix = gw.gw_rng_next(&r) & 4095 }
					if ver == 0 { gw.gw_tw5_reset(&g_tw5, bal_init, true, true, true, true, true, true) }
					else if ver == 1 { phx.phx_w2_reset(&g_pw2, bal_init, true, true, true, true, true, true, true) }
					else { phx.phx_w3_reset(&g_pw3, bal_init, true, true, true, true, true, true) }
					for ep in 0..<4 {
						which := [4]u32{0, 4095, mix, 4095 ~ mix}
						newp := 1 if (ep == 2 || ep == 3) else 0
						if scen == 9 && ep == 2 { a = fresh; which[2] = 0 }
						last: u32 = 0
						ctx := 0
						for i in 0..<lens[ep] {
							x := rand_x24(&r); c := gw.gw_rng_pick(&r, 2)
							if scen == 8 {
								if (i & 1) != 0 { x = last ~ 0xFF_FFFF; c = ctx }
								else { last = x; ctx = c }
							}
							y := gw.gw_program_label(&p[newp][c], x, &a, &b, which[ep])
							pr: gw.GW_Pred
							if ver == 0 { pr = gw.gw_tw5_step(&g_tw5, x, c, y) }
							else if ver == 1 { pr = phx.phx_w2_step(&g_pw2, x, c, y) }
							else { pr = phx.phx_w3_step(&g_pw3, x, c, y) }
							if ep == 2 {
								eb := i64(gw.gw_pop32(pr.word ~ y))
								e_all += eb; n_all += 20
								if i >= lens[ep] - 256 { e_l256 += eb; n_l256 += 20 }
							}
						}
					}
					if ver == 1 { vh2 += i64(g_pw2.vault.vault_hits) }
					if ver == 2 { vh3 += i64(g_pw3.vault.full_hits) }
				}
				l256_v[ver] = pct_err(e_l256, n_l256)
				all_v[ver] = pct_err(e_all, n_all)
			}
			fmt.printf("  %-16s | a002=%6.2f%% (all %5.2f) | V2=%6.2f%% | V3=%6.2f%% (all %5.2f, vh=%2d)\n",
				snames[si], l256_v[0], all_v[0], l256_v[1], l256_v[2], all_v[2], vh3)
			comma := "," if si < 4 else ""
			fmt.sbprintf(sb, "      \"%s\": {{ \"a002_l256_pct\": %.4f, \"a002_all_pct\": %.4f, \"v2_l256_pct\": %.4f, \"v2_all_pct\": %.4f, \"v2_vhits\": %d, \"v3_l256_pct\": %.4f, \"v3_all_pct\": %.4f, \"v3_vhits\": %d }}%s\n",
				snames[si], l256_v[0], all_v[0], l256_v[1], all_v[1], vh2, l256_v[2], all_v[2], vh3, comma)
		}
		strings.write_string(sb, "    },\n")
	}

	// ---- 3. 6-STAGE MULTI-WORLD CONTINUAL RETURN A->B->C->D->A->B (32 seeds!) ----
	{
		early_v, tail_v: [3]f64
		hits_v: [3]i64
		for ver in 0..<3 {
			e_ret_early, n_ret_early, e_ret_l256, n_ret_l256, vhits: i64
			for seed in seed_start..<seed_end {
				r := gw.GW_Rng{x = u32(seed) * 999983 + 42}
				worlds: [4]gw.GW_Pool
				progs:  [4][2]gw.GW_Program
				for wi in 0..<4 {
					gw.gw_pool_init(&worlds[wi], &r)
					for c in 0..<2 { gw.gw_program_init(&progs[wi][c], &r, false, 0) }
				}
				seq := [6]int{0, 1, 2, 3, 0, 1}
				if ver == 0 { gw.gw_tw5_reset(&g_tw5, true, true, true, true, true, true, false) }
				else if ver == 1 { phx.phx_w2_reset(&g_pw2, true, true, true, true, true, true, false, true) }
				else { phx.phx_w3_reset(&g_pw3, true, true, true, true, true, true, false) }
				for stage in 0..<6 {
					wi := seq[stage]
					ticks := 2048 if stage < 4 else 512
					for t in 0..<ticks {
						x := rand_x24(&r); c := gw.gw_rng_pick(&r, 2)
						y := gw.gw_program_label(&progs[wi][c], x, &worlds[wi], &worlds[wi], 0)
						pr: gw.GW_Pred
						if ver == 0 { pr = gw.gw_tw5_step(&g_tw5, x, c, y) }
						else if ver == 1 { pr = phx.phx_w2_step(&g_pw2, x, c, y) }
						else { pr = phx.phx_w3_step(&g_pw3, x, c, y) }
						if stage >= 4 {
							eb := i64(gw.gw_pop32(pr.word ~ y))
							if t >= 64 && t < 384 { e_ret_early += eb; n_ret_early += 20 }
							if t >= 256 { e_ret_l256 += eb; n_ret_l256 += 20 }
						}
					}
				}
				if ver == 1 { vhits += i64(g_pw2.vault.vault_hits) }
				if ver == 2 { vhits += i64(g_pw3.vault.full_hits) }
			}
			early_v[ver] = pct_err(e_ret_early, n_ret_early)
			tail_v[ver] = pct_err(e_ret_l256, n_ret_l256)
			hits_v[ver] = vhits
		}
		fmt.printf("  continual_6stage | a002=%6.2f%%/%6.2f%% | V2=%6.2f%%/%6.2f%% | V3=%6.2f%%/%6.2f%% (hits=%d/64)\n",
			early_v[0], tail_v[0], early_v[1], tail_v[1], early_v[2], tail_v[2], hits_v[2])
		fmt.sbprintf(sb, "    \"continual_6stage\": {{ \"a002_early_pct\": %.4f, \"a002_tail_pct\": %.4f, \"v2_early_pct\": %.4f, \"v2_tail_pct\": %.4f, \"v2_hits\": %d, \"v3_early_pct\": %.4f, \"v3_tail_pct\": %.4f, \"v3_hits\": %d }},\n",
			early_v[0], tail_v[0], early_v[1], tail_v[1], hits_v[1], early_v[2], tail_v[2], hits_v[2])
	}

	// ---- 4. POLYMORPHIC 3-TYPE CRYSTAL (a002 vs V2 vs V3) ----
	{
		Case :: struct { name: string, k: int, w: [11]int }
		cases := [7]Case{
			{"true_maj5_ctrl",       5, {1, 1, 1, 1, 1, 0, 0, 0, 0, 0, 0}},
			{"skew_21111",           5, {2, 1, 1, 1, 1, 0, 0, 0, 0, 0, 0}},
			{"skew_321mm",           5, {3, 2, 1, -1, -1, 0, 0, 0, 0, 0, 0}},
			{"skew_42111",           5, {4, 2, 1, 1, 1, 0, 0, 0, 0, 0, 0}},
			{"OOV_skew_43211",       5, {4, 3, 2, 1, 1, 0, 0, 0, 0, 0, 0}},
			{"OOV_7var_skew211111",  7, {2, 1, 1, 1, 1, 1, 1, 0, 0, 0, 0}},
			{"OOV_11var_skew321..", 11, {3, 2, 2, 1, 1, 1, 1, 1, -1, -1, -1}},
		}
		strings.write_string(sb, "    \"poly_crystal\": {\n")
		for ci in 0..<7 {
			cs := cases[ci]
			a_ok, v2_ok, v3_ok, n_tot: i64
			v3_sup, v3_maj, v3_pln, v3_lut, warm_sum := 0, 0, 0, 0, 0
			for seed in seed_start..<seed_end {
				r := gw.GW_Rng{x = u32(seed) * 1000003 + u32(ci) * 7919}
				perm: [gw.GW_D]int
				for i in 0..<gw.GW_D { perm[i] = i }
				gw.gw_rng_shuffle_int(&r, perm[:])
				tmask: u32 = 0
				for i in 0..<cs.k { tmask |= u32(1) << uint(perm[i]) }
				eval_k :: proc "contextless" (x: u32, pp: ^[gw.GW_D]int, wt: ^[11]int, k: int) -> int {
					s := 0
					for i in 0..<k { s += wt[i] * (1 if ((x >> uint(pp[i])) & 1) != 0 else -1) }
					return 1 if s >= 0 else -1
				}
				ltfe: gw.GW_Ltf_Escalator
				gw.gw_ltfe_reset(&ltfe, true, 3, 512, 512)
				pe2: phx.PHX_Poly_Escalator
				phx.phx_pe_reset(&pe2, true, 512, 512)
				pe3: phx.PHX_Poly_Escalator_V3
				phx.phx_pe3_reset(&pe3, true, 512, 640)
				for _ in 0..<1536 {
					x := rand_x24(&r)
					y := eval_k(x, &perm, &cs.w, cs.k)
					gw.gw_ltfe_step(&ltfe, x, y)
					phx.phx_pe_step(&pe2, x, y)
					phx.phx_pe3_step(&pe3, x, y)
				}
				warm_sum += int(pe3.warm_ticks_used)
				if phx.phx_pc_support_mask(&pe3.locked) == tmask { v3_sup += 1 }
				switch pe3.locked.kind {
				case .Maj:   v3_maj += 1
				case .Plane: v3_pln += 1
				case .Lut6:  v3_lut += 1
				case .None:
				}
				for _ in 0..<512 {
					x := rand_x24(&r)
					y := eval_k(x, &perm, &cs.w, cs.k)
					if gw.gw_ltfe_predict_pm1(&ltfe, x) == y { a_ok += 1 }
					if phx.phx_pe_predict_pm1(&pe2, x) == y { v2_ok += 1 }
					if phx.phx_pe3_predict_pm1(&pe3, x) == y { v3_ok += 1 }
					n_tot += 1
				}
			}
			fmt.printf("  poly %-20s | a002=%6.2f%% | V2=%6.2f%% | V3=%6.2f%% (sup=%2d/32 warm=%.0ft M=%2d P=%2d L=%2d)\n",
				cs.name, pct_ok(a_ok, n_tot), pct_ok(v2_ok, n_tot), pct_ok(v3_ok, n_tot),
				v3_sup, f64(warm_sum)/32.0, v3_maj, v3_pln, v3_lut)
			comma := "," if ci < 6 else ""
			fmt.sbprintf(sb, "      \"%s\": {{ \"a002_pct\": %.4f, \"v2_pct\": %.4f, \"v3_pct\": %.4f, \"v3_exact_sup\": %d, \"v3_warm_ticks\": %.2f, \"v3_maj\": %d, \"v3_plane\": %d, \"v3_lut6\": %d }}%s\n",
				cs.name, pct_ok(a_ok, n_tot), pct_ok(v2_ok, n_tot), pct_ok(v3_ok, n_tot),
				v3_sup, f64(warm_sum)/32.0, v3_maj, v3_pln, v3_lut, comma)
		}
		strings.write_string(sb, "    },\n")
	}

	// ---- 5. NON-MAJORITY GATES (V3) ----
	{
		gnames := [4]string{"AND_3", "MUX_3_sab", "DNF_ab_or_cd", "even_maj_4"}
		eval_nm :: proc "contextless" (fk: int, x: u32, p: ^[gw.GW_D]int, s: ^[4]int) -> int {
			b :: #force_inline proc "contextless" (i: int, x: u32, p: ^[gw.GW_D]int, s: ^[4]int) -> int {
				return (1 if ((x >> uint(p[i])) & 1) != 0 else -1) * s[i]
			}
			switch fk {
			case 0: return 1 if (b(0, x, p, s) > 0 && b(1, x, p, s) > 0 && b(2, x, p, s) > 0) else -1
			case 1: return b(1, x, p, s) if b(0, x, p, s) > 0 else b(2, x, p, s)
			case 2: return 1 if ((b(0, x, p, s) > 0 && b(1, x, p, s) > 0) || (b(2, x, p, s) > 0 && b(3, x, p, s) > 0)) else -1
			case:   return 1 if (b(0, x, p, s) + b(1, x, p, s) + b(2, x, p, s) + b(3, x, p, s) >= 0) else -1
			}
		}
		strings.write_string(sb, "    \"nonmaj_gates\": {\n")
		for fk in 0..<4 {
			ok, tot: i64
			lut_c, pln_c := 0, 0
			for seed in seed_start..<seed_end {
				r := gw.GW_Rng{x = u32(seed) * 775729 + u32(fk) * 4099}
				p: [gw.GW_D]int; for i in 0..<gw.GW_D { p[i] = i }; gw.gw_rng_shuffle_int(&r, p[:])
				s: [4]int; for i in 0..<4 { s[i] = 2 * gw.gw_rng_pick(&r, 2) - 1 }
				pe: phx.PHX_Poly_Escalator_V3
				phx.phx_pe3_reset(&pe, true, 512, 768)
				for _ in 0..<1792 {
					x := rand_x24(&r)
					phx.phx_pe3_step(&pe, x, eval_nm(fk, x, &p, &s))
				}
				if pe.locked.kind == .Lut6 { lut_c += 1 }
				if pe.locked.kind == .Plane { pln_c += 1 }
				for _ in 0..<512 {
					x := rand_x24(&r)
					if phx.phx_pe3_predict_pm1(&pe, x) == eval_nm(fk, x, &p, &s) { ok += 1 }
					tot += 1
				}
			}
			fmt.printf("  nonmaj %-14s | V3=%6.2f%% (Plane=%2d Lut6=%2d)\n", gnames[fk], pct_ok(ok, tot), pln_c, lut_c)
			comma := "," if fk < 3 else ""
			fmt.sbprintf(sb, "      \"%s\": {{ \"v3_pct\": %.4f, \"plane\": %d, \"lut6\": %d }}%s\n",
				gnames[fk], pct_ok(ok, tot), pln_c, lut_c, comma)
		}
		strings.write_string(sb, "    },\n")
	}

	// ---- 6. D=64 SPARSE RETINA V3 + SHIFTING-SUPPORT DRIFT + HIER2 4-XOR ----
	{
		r64_names := [4]string{"D64_Maj5", "D64_Skew7_2111111", "D64_MUX3", "D64_Blind_2XOR_Maj5"}
		strings.write_string(sb, "    \"retina64_v3\": {\n")
		for kind in 0..<4 {
			ok, tot: i64
			locked := 0
			for seed in seed_start..<seed_end {
				r := gw.GW_Rng{x = u32(seed) * 65521 + u32(kind) * 4099}
				perm: [phx.PHX_D64]int
				for i in 0..<phx.PHX_D64 { perm[i] = i }
				gw.gw_rng_shuffle_int(&r, perm[:])
				f0 := phx.phx_maj64_random_k(&r, 5)
				f1 := phx.phx_maj64_random_k(&r, 5)
				eval64 :: proc "contextless" (kind: int, x: u64, p: ^[phx.PHX_D64]int, f0, f1: phx.PHX_Maj64) -> int {
					switch kind {
					case 0: return phx.phx_maj64_eval_pm1(f0, x)
					case 1:
						s := 0
						for i in 0..<7 { s += (2 if i == 0 else 1) * (1 if ((x >> uint(p[i])) & 1) != 0 else -1) }
						return 1 if s >= 0 else -1
					case 2:
						bs := 1 if ((x >> uint(p[0])) & 1) != 0 else -1
						ba := 1 if ((x >> uint(p[1])) & 1) != 0 else -1
						bb := 1 if ((x >> uint(p[2])) & 1) != 0 else -1
						return ba if bs > 0 else bb
					case:
						return phx.phx_maj64_eval_pm1(f0, x) * phx.phx_maj64_eval_pm1(f1, x)
					}
				}
				rt: phx.PHX_Retina64_V3
				phx.phx_ret64_v3_reset(&rt, 1024 if kind == 3 else 512)
				tr_ticks := 1280 if kind == 3 else 2048
				for _ in 0..<tr_ticks {
					x := rand_x64(&r)
					phx.phx_ret64_v3_step(&rt, x, eval64(kind, x, &perm, f0, f1))
				}
				if rt.phase == 3 { locked += 1 }
				for _ in 0..<512 {
					x := rand_x64(&r)
					if phx.phx_ret64_v3_predict_pm1(&rt, x) == eval64(kind, x, &perm, f0, f1) { ok += 1 }
					tot += 1
				}
			}
			fmt.printf("  %-22s | locked=%2d/32  acc=%6.2f%%\n", r64_names[kind], locked, pct_ok(ok, tot))
			fmt.sbprintf(sb, "      \"%s\": {{ \"locked\": %d, \"acc_pct\": %.4f }},\n", r64_names[kind], locked, pct_ok(ok, tot))
		}

		// D=64 Shifting-Support Continual Drift (disjoint 5-bit active subsets in 64-bit input!)
		d_ok, d_tot: i64
		d_refoc := 0
		for seed in seed_start..<seed_end {
			r := gw.GW_Rng{x = u32(seed) * 99991 + 777}
			fA := phx.phx_maj64_random_k(&r, 5)
			fB := phx.phx_maj64_random_k(&r, 5)
			for (fA.mask & fB.mask) != 0 { fB = phx.phx_maj64_random_k(&r, 5) }
			rt: phx.PHX_Retina64_V3
			phx.phx_ret64_v3_reset(&rt, 512)
			for _ in 0..<1280 {
				x := rand_x64(&r)
				phx.phx_ret64_v3_step(&rt, x, phx.phx_maj64_eval_pm1(fA, x))
			}
			for _ in 0..<1280 {
				x := rand_x64(&r)
				phx.phx_ret64_v3_step(&rt, x, phx.phx_maj64_eval_pm1(fB, x))
			}
			if rt.refocus_count >= 1 { d_refoc += 1 }
			for _ in 0..<512 {
				x := rand_x64(&r)
				if phx.phx_ret64_v3_predict_pm1(&rt, x) == phx.phx_maj64_eval_pm1(fB, x) { d_ok += 1 }
				d_tot += 1
			}
		}
		fmt.printf("  %-22s | refocused=%2d/32  post_shift_acc=%6.2f%%\n", "D64_ShiftingSupport", d_refoc, pct_ok(d_ok, d_tot))
		fmt.sbprintf(sb, "      \"D64_ShiftingSupport\": {{ \"refocused\": %d, \"acc_pct\": %.4f }},\n", d_refoc, pct_ok(d_ok, d_tot))

		// Depth-2 Hierarchical D=64 4-XOR
		ok4, tot4: i64
		l4 := 0
		for seed in seed_start..<seed_end {
			r := gw.GW_Rng{x = u32(seed) * 19937111 + 888}
			fs: [4]phx.PHX_Maj64
			for i in 0..<4 { fs[i] = phx.phx_maj64_random_k(&r, 5) }
			h2: phx.PHX_Hier2_Composer
			phx.phx_h2_reset(&h2)
			pos0 := gw.gw_rng_pick(&r, 16)
			pos1 := (pos0 + 1 + gw.gw_rng_pick(&r, 15)) % 16
			for slot in 0..<16 {
				if slot == pos0 { phx.phx_h2_add_l1_xor(&h2, fs[0], fs[1]) }
				else if slot == pos1 { phx.phx_h2_add_l1_xor(&h2, fs[2], fs[3]) }
				else { phx.phx_h2_add_l1_xor(&h2, phx.phx_maj64_random_k(&r, 5), phx.phx_maj64_random_k(&r, 5)) }
			}
			for _ in 0..<640 {
				x := rand_x64(&r)
				y := phx.phx_maj64_eval_pm1(fs[0], x) * phx.phx_maj64_eval_pm1(fs[1], x) *
				     phx.phx_maj64_eval_pm1(fs[2], x) * phx.phx_maj64_eval_pm1(fs[3], x)
				phx.phx_h2_step(&h2, x, y)
			}
			if h2.locked { l4 += 1 }
			for _ in 0..<512 {
				x := rand_x64(&r)
				y := phx.phx_maj64_eval_pm1(fs[0], x) * phx.phx_maj64_eval_pm1(fs[1], x) *
				     phx.phx_maj64_eval_pm1(fs[2], x) * phx.phx_maj64_eval_pm1(fs[3], x)
				if phx.phx_h2_predict_pm1(&h2, x) == y { ok4 += 1 }
				tot4 += 1
			}
		}
		fmt.printf("  %-22s | locked=%2d/32  acc=%6.2f%%\n", "D64_Hier2_4XOR_16L1", l4, pct_ok(ok4, tot4))
		fmt.sbprintf(sb, "      \"D64_Hier2_4XOR_16L1\": {{ \"locked\": %d, \"acc_pct\": %.4f }}\n    }},\n", l4, pct_ok(ok4, tot4))
	}

	// ---- 7. STATIONARY ZERO-FALSE-ALARM CHECK (32 seeds x 16,384t = 524,288 ticks!) ----
	{
		fa := 0
		total_ticks := 32 * 16384
		for seed in seed_start..<seed_end {
			r := gw.GW_Rng{x = u32(seed) * 1337133 + 7}
			pa: gw.GW_Pool
			gw.gw_pool_init(&pa, &r)
			pr: [2]gw.GW_Program
			gw.gw_program_init(&pr[0], &r, false, 0)
			gw.gw_program_init(&pr[1], &r, false, 0)
			phx.phx_w3_reset(&g_pw3, true, true, true, true, true, true, false)
			for _ in 0..<16384 {
				x := rand_x24(&r); c := gw.gw_rng_pick(&r, 2)
				phx.phx_w3_step(&g_pw3, x, c, gw.gw_program_label(&pr[c], x, &pa, &pa, 0))
			}
			fa += int(g_pw3.cusum_alarms)
		}
		fmt.printf("  stationary_fa    | V3=%d / %d ticks\n", fa, total_ticks)
		fmt.sbprintf(sb, "    \"stationary\": {{ \"v3_false_alarms\": %d, \"total_ticks\": %d }}\n", fa, total_ticks)
	}

	fmt.sbprintf(sb, "  }}%s\n", "" if is_last else ",")
}

main :: proc() {
	t0 := time.now()
	out_path := "C:\\orraea-odin-target\\glasswing-phoenix-a001\\phoenix_confirm_run1.json"
	if len(os.args) >= 2 {
		out_path = os.args[1]
	}

	sb: strings.Builder
	strings.builder_init(&sb)
	defer strings.builder_destroy(&sb)

	fmt.printf("=== GLASSWING PHOENIX V2 & V3 UNTOUCHED CONFIRMATION SUITE ===\n")
	fmt.printf("ABI: TinyWingV5=%d B | WingV2=%d B | WingV3=%d B (<= %d B) | VaultV3=%d B | Plane=%d B | Sketch64=%d B | Retina64V3=%d B\n",
		size_of(gw.GW_TinyWingV5), size_of(phx.PHX_WingV2), size_of(phx.PHX_WingV3), phx.PHX_WING_MAX_BYTES,
		size_of(phx.PHX_Vault_V3), size_of(phx.PHX_Plane), size_of(phx.PHX_Sketch64), size_of(phx.PHX_Retina64_V3))

	strings.write_string(&sb, "{\n")
	strings.write_string(&sb, "  \"campaign\": \"glasswing-phoenix-v01\",\n")
	strings.write_string(&sb, "  \"attempt\": \"phoenix-a001\",\n")
	strings.write_string(&sb, "  \"abi\": {\n")
	fmt.sbprintf(&sb, "    \"tinywing_v5_bytes\": %d,\n", size_of(gw.GW_TinyWingV5))
	fmt.sbprintf(&sb, "    \"phx_wing_v2_bytes\": %d,\n", size_of(phx.PHX_WingV2))
	fmt.sbprintf(&sb, "    \"phx_wing_v3_bytes\": %d,\n", size_of(phx.PHX_WingV3))
	fmt.sbprintf(&sb, "    \"phx_vault_v3_bytes\": %d,\n", size_of(phx.PHX_Vault_V3))
	fmt.sbprintf(&sb, "    \"phx_plane_bytes\": %d,\n", size_of(phx.PHX_Plane))
	fmt.sbprintf(&sb, "    \"phx_sketch64_bytes\": %d,\n", size_of(phx.PHX_Sketch64))
	fmt.sbprintf(&sb, "    \"phx_maj64_bytes\": %d,\n", size_of(phx.PHX_Maj64))
	fmt.sbprintf(&sb, "    \"phx_retina64_v3_bytes\": %d\n", size_of(phx.PHX_Retina64_V3))
	strings.write_string(&sb, "  },\n")

	run_confirm_block(&sb, "confirm_701_732", 701, false)
	run_confirm_block(&sb, "confirm_901_932", 901, true)
	strings.write_string(&sb, "}\n")

	werr := os.write_entire_file(out_path, transmute([]u8)strings.to_string(sb))
	if werr != nil {
		fmt.eprintf("ERROR: failed to write %s: %v\n", out_path, werr)
		os.exit(1)
	}
	fmt.printf("\nWrote deterministic confirmation JSON -> %s (elapsed: %.2f s)\n", out_path, time.duration_seconds(time.since(t0)))
}
