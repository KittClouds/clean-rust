package main

// Phoenix V3 Discovery Hillclimb Runner — DISCOVERY SEEDS 501..532 ONLY!
// Confirmation seeds 701..732 and 901..932 are NEVER touched during hillclimb.
import "core:fmt"
import "core:time"
import gw "../../glasswing-tempest-a002/src"
import phx "../src"

g_tw5: gw.GW_TinyWingV5
g_pw2: phx.PHX_WingV2
g_pw3: phx.PHX_WingV3

rand_x24 :: #force_inline proc "contextless" (r: ^gw.GW_Rng) -> u32 {
	return gw.gw_rng_next(r) & 0xFF_FFFF
}

pct_err :: #force_inline proc "contextless" (err, den: i64) -> f64 {
	return 100.0 * f64(den - err) / f64(den) if den > 0 else 0.0
}

pct_ok :: #force_inline proc "contextless" (ok, den: i64) -> f64 {
	return 100.0 * f64(ok) / f64(den) if den > 0 else 0.0
}

main :: proc() {
	t0 := time.now()
	fmt.printf("=== PHOENIX V3 DISCOVERY HILLCLIMB (seeds 501..532) ===\n")
	fmt.printf("Sizes: TinyWingV5=%d B | PHX_WingV2=%d B | PHX_WingV3=%d B (<= %d B) | VaultV3=%d B\n\n",
		size_of(gw.GW_TinyWingV5), size_of(phx.PHX_WingV2), size_of(phx.PHX_WingV3),
		phx.PHX_WING_MAX_BYTES, size_of(phx.PHX_Vault_V3))

	// Quick trace on seed 501 for A->B->C->D->A to see exact vault/drift dynamics
	{
		fmt.println("--- TRACE: seed 501 A->B->C->D->A ---")
		phx.phx_w3_reset(&g_pw3, true, true, true, true, true, true, false)
		r := gw.GW_Rng{x = 501 * 999983 + 42}
		worlds: [4]gw.GW_Pool
		progs:  [4][2]gw.GW_Program
		for wi in 0..<4 {
			gw.gw_pool_init(&worlds[wi], &r)
			for c in 0..<2 { gw.gw_program_init(&progs[wi][c], &r, false, 0) }
		}
		seq := [6]int{0, 1, 2, 3, 0, 1}
		for st in 0..<6 {
			wi := seq[st]
			ticks := 2048 if st < 4 else 512
			e_tail, n_tail: i64
			for tk in 0..<ticks {
				x := rand_x24(&r); c := gw.gw_rng_pick(&r, 2)
				y := gw.gw_program_label(&progs[wi][c], x, &worlds[wi], &worlds[wi], 0)
				pr := phx.phx_w3_step(&g_pw3, x, c, y)
				if tk >= ticks - 256 { e_tail += i64(gw.gw_pop32(pr.word ~ y)); n_tail += 20 }
			}
			fmt.printf("  stage %d (W%d): tail=%.2f%% shifts=%d armed=%v vn=[%d,%d] bn=%d vault_n=%d full_hits=%d sum32=%d\n",
				st, wi, pct_err(e_tail, n_tail), g_pw3.shifts, g_pw3.armed,
				g_pw3.view_n[0], g_pw3.view_n[1], g_pw3.bank_n, g_pw3.vault.world_n, g_pw3.vault.full_hits, g_pw3.sum32)
		}
		fmt.println()
	}

	// ---- 1. ABRUPT SWAP & GRADUAL 512-TICK RAMP (32 discovery seeds 501..532)
	{
		fmt.println("--- 1. ABRUPT SWAP & GRADUAL 512-TICK RAMP (501..532) ---")
		det_a, det_p2, det_p3 := 0, 0, 0
		lat_a, lat_p2, lat_p3 := 0, 0, 0
		for seed in 501..<533 {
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
		fmt.printf("  abrupt_swap: a002=%2d/32 (%.2ft) | V2=%2d/32 (%.2ft) | V3=%2d/32 (%.2ft)\n",
			det_a, f64(lat_a)/f64(max(det_a,1)),
			det_p2, f64(lat_p2)/f64(max(det_p2,1)),
			det_p3, f64(lat_p3)/f64(max(det_p3,1)))

		for ver in 0..<3 {
			det, e_l256, n_l256, e_all, n_all, ref_cnt: i64
			for seed in 501..<533 {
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
					ref_cnt += i64(g_pw2.ramp_refreshes)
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
					ref_cnt += i64(g_pw3.ramp_refreshes)
				}
			}
			vname := "a002_TW5" if ver == 0 else ("PhoenixV2" if ver == 1 else "PhoenixV3")
			fmt.printf("  gradual_512_ramp %-10s: det=%2d/32  l256=%6.2f%%  post_all=%6.2f%%  ref=%d\n",
				vname, det, pct_err(e_l256, n_l256), pct_err(e_all, n_all), ref_cnt)
		}
	}

	// ---- 2. ALL 5 MULTI-OUTPUT REGIMES (501..532)
	{
		fmt.println("\n--- 2. ALL 5 MULTI-OUTPUT REGIMES (501..532) ---")
		scens := [5]int{0, 6, 8, 9, 10}
		snames := [5]string{"joint", "unbalanced", "pairedEven", "newSkills", "pure3xor_gates"}
		for si in 0..<5 {
			scen := scens[si]
			bal_init := false if scen == 10 else true
			l256_v: [3]f64
			all_v: [3]f64
			vh2, vh3: i64
			for ver in 0..<3 {
				e_l256, n_l256, e_all, n_all: i64
				for seed in 501..<533 {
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
			fmt.printf("  %-15s | a002=%6.2f%% (all %5.2f) | V2=%6.2f%% (vh=%3d) | V3=%6.2f%% (all %5.2f, vh=%2d)\n",
				snames[si], l256_v[0], all_v[0], l256_v[1], vh2, l256_v[2], all_v[2], vh3)
		}
	}

	// ---- 3. 6-STAGE MULTI-WORLD CONTINUAL RETURN (16 discovery seeds 501..516)
	{
		fmt.println("\n--- 3. 6-STAGE CONTINUAL RETURN A->B->C->D->A->B (501..516) ---")
		for ver in 0..<3 {
			e_ret_early, n_ret_early, e_ret_l256, n_ret_l256, vhits: i64
			for seed in 501..<517 {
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
			vname := "a002_TW5" if ver == 0 else ("PhoenixV2" if ver == 1 else "PhoenixV3")
			fmt.printf("  %-10s | early(64..384)=%6.2f%%  tail(256..512)=%6.2f%%  hits=%d\n",
				vname, pct_err(e_ret_early, n_ret_early), pct_err(e_ret_l256, n_ret_l256), vhits)
		}
	}

	// ---- 4. POLYMORPHIC 3-TYPE CRYSTAL V2 vs V3 (501..532)
	{
		fmt.println("\n--- 4. POLYMORPHIC CRYSTAL V2 vs V3 (501..532) ---")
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
		for ci in 0..<7 {
			cs := cases[ci]
			v2_ok, v3_ok, n_tot: i64
			v3_sup, v3_maj, v3_pln, v3_lut, warm_sum := 0, 0, 0, 0, 0
			for seed in 501..<533 {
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
				pe2: phx.PHX_Poly_Escalator
				phx.phx_pe_reset(&pe2, true, 512, 512)
				pe3: phx.PHX_Poly_Escalator_V3
				phx.phx_pe3_reset(&pe3, true, 512, 640)
				for _ in 0..<1536 {
					x := rand_x24(&r)
					y := eval_k(x, &perm, &cs.w, cs.k)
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
					if phx.phx_pe_predict_pm1(&pe2, x) == y { v2_ok += 1 }
					if phx.phx_pe3_predict_pm1(&pe3, x) == y { v3_ok += 1 }
					n_tot += 1
				}
			}
			fmt.printf("  %-21s | V2=%6.2f%% -> V3=%6.2f%% (sup=%2d/32 warm=%.0ft Maj=%2d Pln=%2d Lut=%2d)\n",
				cs.name, pct_ok(v2_ok, n_tot), pct_ok(v3_ok, n_tot), v3_sup, f64(warm_sum)/32.0, v3_maj, v3_pln, v3_lut)
		}
	}

	// ---- 5. STATIONARY ZERO-FALSE-ALARM CHECK (32 seeds x 16,384 ticks = 524,288 ticks)
	{
		fmt.println("\n--- 5. STATIONARY ZERO-FALSE-ALARM CHECK (32 seeds x 16,384t = 524,288t) ---")
		fa := 0
		for seed in 501..<533 {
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
		fmt.printf("  PhoenixV3 stationary false alarms: %d / 524,288 ticks\n", fa)
	}

	fmt.printf("\nHillclimb Iter-0 elapsed: %.2f s\n", time.duration_seconds(time.since(t0)))
}
