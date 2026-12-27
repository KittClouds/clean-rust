package main

import "core:fmt"
import "core:os"
import "core:strings"
import "core:time"
import hol "../src"

main :: proc() {
	out_path := `C:\orraea-odin-target\holonomia-a001\holonomia_a001_run1.json`
	if len(os.args) >= 2 { out_path = os.args[1] }

	t0 := time.now()
	sb := strings.builder_make()
	defer strings.builder_destroy(&sb)

	fmt.println("=== HOLONOMIA-A001: AHARONOV-BOHM DISCRETE LATTICE GAUGE MEMORY CONFIRMATION SUITE ===")
	strings.write_string(&sb, "{\n")
	strings.write_string(&sb, "  \"campaign\": \"holonomia-v01\",\n")
	strings.write_string(&sb, "  \"attempt\": \"holonomia-a001\",\n")
	fmt.sbprintf(&sb, "  \"abi\": {{ \"grid_n\": %d, \"gauge_z256_bytes\": %d, \"gauge_q8_bytes\": %d }},\n",
		hol.HOLO_N, size_of(hol.Gauge_Z256), size_of(hol.Gauge_Q8))

	// ---- CRUCIBLE 1: Zero-Key Self-Camouflaging Memory (1,000 Full-Grid Vertex Gauge Ticks) ----
	{
		g: hol.Gauge_Z256
		secrets: [16]u8
		for i in 0 ..< 16 {
			secrets[i] = u8(0x1D * (i + 1) + 5)
			hol.z256_plant_flux(&g, 4 + i, 10, 30, secrets[i])
		}
		hol.z256_plant_torus_homology(&g, 0xAB, 0xCD)

		seed := u64(1001001)
		ticks :: 1000
		flux_ok_ticks, torus_ok_ticks := 0, 0
		sum_changed: u64 = 0
		hist: [256]u64
		prev := g
		for _ in 0 ..< ticks {
			hol.z256_camouflage_tick(&g, &seed)
			sum_changed += u64(hol.z256_count_changed_edges(&prev, &g))
			prev = g

			f_ok := true
			for i in 0 ..< 16 {
				if hol.z256_plaquette(&g, 4 + i, 10) != secrets[i] { f_ok = false; break }
			}
			if f_ok { flux_ok_ticks += 1 }
			if hol.z256_torus_cycle_x(&g, 0) == 0xAB && hol.z256_torus_cycle_y(&g, 0) == 0xCD {
				torus_ok_ticks += 1
			}
			for r in 0 ..< hol.HOLO_N {
				for c in 0 ..< hol.HOLO_N {
					hist[g.hx[r][c]] += 1
					hist[g.vy[r][c]] += 1
				}
			}
		}
		// Total byte observations = 1000 * 2048 = 2,048,000 -> expected per bucket = 8,000.
		min_bin, max_bin := hist[0], hist[0]
		for b in 0 ..< 256 {
			if hist[b] < min_bin { min_bin = hist[b] }
			if hist[b] > max_bin { max_bin = hist[b] }
		}
		changed_ppm := u32((sum_changed * 1_000_000) / (u64(ticks) * 2048))
		fmt.printf("1. Zero-Key Camouflage   | 1000 ticks: flux=%d/1000 torus=%d/1000 | RAM mutated/tick=%d_ppm | hist=[%d..%d] (exp 8000)\n",
			flux_ok_ticks, torus_ok_ticks, changed_ppm, min_bin, max_bin)
		fmt.sbprintf(&sb, "  \"c1_zero_key_camouflage\": {{ \"ticks\": %d, \"flux_16b_ok_ticks\": %d, \"torus_2b_ok_ticks\": %d, \"ram_mutated_per_tick_ppm\": %d, \"hist_min\": %d, \"hist_max\": %d, \"hist_expected\": 8000 }},\n",
			ticks, flux_ok_ticks, torus_ok_ticks, changed_ppm, min_bin, max_bin)
	}

	// ---- CRUCIBLE 2: Constructive Spanning-Tree Zero-Information Proof (1,023 / 1,023 Tree Edges Zeroed!) ----
	{
		seed := u64(2002002)
		trials :: 128
		tree_zeroed_ok, secrets_intact_ok := 0, 0
		for tr in 0 ..< trials {
			g: hol.Gauge_Z256
			secrets: [16]u8
			for i in 0 ..< 16 {
				secrets[i] = u8(hol.holo_rng_next(&seed) >> 56)
				hol.z256_plant_flux(&g, 4 + i, 10, 30, secrets[i])
			}
			sx := u8(hol.holo_rng_next(&seed) >> 56)
			sy := u8(hol.holo_rng_next(&seed) >> 56)
			hol.z256_plant_torus_homology(&g, sx, sy)
			hol.z256_camouflage_tick(&g, &seed)

			z := hol.z256_gauge_fix_spanning_tree_zero(&g)
			if z == 1023 { tree_zeroed_ok += 1 }
			ok := (hol.z256_torus_cycle_x(&g, 0) == sx) && (hol.z256_torus_cycle_y(&g, 0) == sy)
			for i in 0 ..< 16 {
				if hol.z256_plaquette(&g, 4 + i, 10) != secrets[i] { ok = false }
			}
			if ok { secrets_intact_ok += 1 }
		}
		fmt.printf("2. Spanning-Tree 0-Leak  | 1023/1023 tree edges zeroed=%d/%d | all 18B secrets intact=%d/%d\n",
			tree_zeroed_ok, trials, secrets_intact_ok, trials)
		fmt.sbprintf(&sb, "  \"c2_spanning_tree_zero_leak\": {{ \"trials\": %d, \"tree_edges_total\": 1023, \"tree_zeroed_ok\": %d, \"secrets_intact_ok\": %d }},\n",
			trials, tree_zeroed_ok, secrets_intact_ok)
	}

	// ---- CRUCIBLE 3: Dead-Crater Perimeter-Only Readout (Discrete Stokes' Theorem + Honest Aggregate Nullspace) ----
	{
		seed := u64(3003003)
		trials :: 256
		stokes_exact, wiped_edges_ref, nullspace_indist := 0, 0, 0
		for _ in 0 ..< trials {
			g1, g2: hol.Gauge_Z256
			f1 := u8(hol.holo_rng_next(&seed) >> 56)
			f2 := u8(hol.holo_rng_next(&seed) >> 56)
			f3 := u8(hol.holo_rng_next(&seed) >> 56)
			tot := u8(f1 + f2 + f3)
			// Plant 3 fluxes inside [10, 16) x [10, 16)
			hol.z256_plant_flux(&g1, 11, 12, 30, f1)
			hol.z256_plant_flux(&g1, 13, 14, 30, f2)
			hol.z256_plant_flux(&g1, 14, 11, 30, f3)
			// Distinct internal decomposition with IDENTICAL sum (Stokes nullspace witness!)
			hol.z256_plant_flux(&g2, 11, 12, 30, u8(f1 + 37))
			hol.z256_plant_flux(&g2, 13, 14, 30, u8(f2 - 37))
			hol.z256_plant_flux(&g2, 14, 11, 30, f3)

			hol.z256_camouflage_tick(&g1, &seed)
			hol.z256_camouflage_tick(&g2, &seed)
			fill := u8(hol.holo_rng_next(&seed) >> 56)
			wiped_edges_ref = hol.z256_wipe_crater_interior(&g1, 10, 16, 10, 16, fill)
			_ = hol.z256_wipe_crater_interior(&g2, 10, 16, 10, 16, fill ~ 0xFF)

			r1 := hol.z256_perimeter_wilson_loop(&g1, 10, 16, 10, 16)
			r2 := hol.z256_perimeter_wilson_loop(&g2, 10, 16, 10, 16)
			if r1 == tot { stokes_exact += 1 }
			if r1 == r2 { nullspace_indist += 1 }
		}
		fmt.printf("3. Dead-Crater Stokes    | 60 interior edges wiped: perimeter_exact=%d/%d | same-sum nullspace=%d/%d\n",
			stokes_exact, trials, nullspace_indist, trials)
		fmt.sbprintf(&sb, "  \"c3_dead_crater_stokes\": {{ \"trials\": %d, \"interior_edges_wiped\": %d, \"perimeter_exact\": %d, \"same_sum_nullspace_indist\": %d }},\n",
			trials, wiped_edges_ref, stokes_exact, nullspace_indist)
	}

	// ---- CRUCIBLE 4: Non-Abelian Q_8 Conjugacy Invariance, Route-Proving & Two-Flux Order Sensitivity ----
	{
		seed := u64(4004004)
		trials :: 500
		conj_ok, route_ok, order_comm_m1 := 0, 0, 0
		g: hol.Gauge_Q8
		hol.q8_plant_flux(&g, 10, 12, 28, hol.Q8_PI)
		hol.q8_plant_flux(&g, 14, 12, 28, hol.Q8_PJ)
		d_dn := [4]u8{1, 1, 1, 1}
		for _ in 0 ..< trials {
			hol.q8_camouflage_tick(&g, &seed)
			wi := hol.q8_plaquette(&g, 10, 12)
			wj := hol.q8_plaquette(&g, 14, 12)
			if hol.q8_conj_class(wi) == hol.q8_conj_class(hol.Q8_PI) && hol.q8_conj_class(wj) == hol.q8_conj_class(hol.Q8_PJ) {
				conj_ok += 1
			}
			// Route proving around i-flux at (10, 12)
			hn, hs, hdiff := hol.q8_route_compare_north_south(&g, 10, 8, 12, 9, 15)
			if hn != hs && hol.q8_conj_class(hdiff) == hol.q8_conj_class(hol.Q8_PI) {
				route_ok += 1
			}
			// Two-flux order sensitivity from shared basepoint (10, 10): loop_i * loop_j != loop_j * loop_i, commutator == -1!
			li := hol.q8_rect_wilson_loop(&g, 10, 12, 10, 14)
			td, _, _ := hol.q8_transport_path(&g, 10, 10, d_dn[:])
			lj := hol.q8_mul(hol.q8_mul(td, hol.q8_rect_wilson_loop(&g, 14, 16, 10, 14)), hol.q8_inv(td))
			ij := hol.q8_mul(li, lj)
			ji := hol.q8_mul(lj, li)
			if ij != ji && hol.q8_mul(ij, hol.q8_inv(ji)) == hol.Q8_M1 {
				order_comm_m1 += 1
			}
		}
		fmt.printf("4. Non-Abelian Q_8       | 500 scrambles: conj_inv=%d/500 route_proved=%d/500 order_comm(-1)=%d/500\n",
			conj_ok, route_ok, order_comm_m1)
		fmt.sbprintf(&sb, "  \"c4_nonabelian_q8\": {{ \"trials\": %d, \"conj_class_preserved\": %d, \"route_proved\": %d, \"order_commutator_m1\": %d }},\n",
			trials, conj_ok, route_ok, order_comm_m1)
	}

	// ---- CRUCIBLE 5: Instant Single-Edge Forgery Localization vs Honest Gauge-Star & Logical-String Limits ----
	{
		seed := u64(5005005)
		trials :: 500
		z256_loc_ok, q8_loc_ok, torus_string_local_detect, vertex_star_local_detect := 0, 0, 0, 0
		exp_zero: [hol.HOLO_N][hol.HOLO_N]u8
		for tr in 0 ..< trials {
			// Z_256 single-edge forgery after random camouflage
			gz: hol.Gauge_Z256
			hol.z256_camouflage_tick(&gz, &seed)
			r := int(hol.holo_rng_next(&seed) & 31)
			c := int(hol.holo_rng_next(&seed) & 31)
			is_v := (tr & 1) == 1
			delta := u8(1 + (hol.holo_rng_next(&seed) % 255))
			if is_v { gz.vy[r][c] += delta } else { gz.hx[r][c] += delta }
			lz := hol.z256_localize_single_edge_forgery(&gz, &exp_zero)
			if lz.found && lz.is_vert == is_v && lz.r == r && lz.c == c && lz.delta == delta {
				z256_loc_ok += 1
			}

			// Q_8 single-edge forgery after random camouflage
			gq: hol.Gauge_Q8
			hol.q8_camouflage_tick(&gq, &seed)
			qf := u8(1 + (hol.holo_rng_next(&seed) % 7))
			if is_v { gq.vy[r][c] = hol.q8_mul(gq.vy[r][c], qf) } else { gq.hx[r][c] = hol.q8_mul(gq.hx[r][c], qf) }
			lq := hol.q8_localize_single_edge_forgery_flat(&gq)
			if lq.found && lq.is_vert == is_v && lq.r == r && lq.c == c {
				q8_loc_ok += 1
			}

			// Honest boundary A: 32-edge logical torus string -> 0 local curvature!
			gt: hol.Gauge_Z256
			hol.z256_plant_torus_homology(&gt, delta, 0)
			if hol.z256_localize_single_edge_forgery(&gt, &exp_zero).nonzero_plaquettes > 0 {
				torus_string_local_detect += 1
			}
			// Honest boundary B: single-vertex star gauge flip -> 0 local curvature!
			gs: hol.Gauge_Z256
			v: hol.Vertex_Z256
			v[r][c] = delta
			hol.z256_apply_vertex_gauge(&gs, &v)
			if hol.z256_localize_single_edge_forgery(&gs, &exp_zero).nonzero_plaquettes > 0 {
				vertex_star_local_detect += 1
			}
		}
		fmt.printf("5. Curvature Syndrome    | single-edge localized: Z256=%d/500 Q8=%d/500 | limits: torus_str=%d/500 star=%d/500\n",
			z256_loc_ok, q8_loc_ok, torus_string_local_detect, vertex_star_local_detect)
		fmt.sbprintf(&sb, "  \"c5_curvature_forgery_syndrome\": {{ \"trials\": %d, \"z256_localized_exact\": %d, \"q8_localized_exact\": %d, \"torus_string_local_detect\": %d, \"vertex_star_local_detect\": %d }},\n",
			trials, z256_loc_ok, q8_loc_ok, torus_string_local_detect, vertex_star_local_detect)
	}

	// ---- CRUCIBLE 6: Gauge-Covariant Multi-Tile Frame Sync (1,024 Randomized Q_8 Tile Frames) ----
	{
		seed := u64(6006006)
		trials :: 256
		path_agree_ok, miscal_caught := 0, 0
		for _ in 0 ..< trials {
			g: hol.Gauge_Q8
			// 1,024 tiles each pick an independent random local Q_8 coordinate frame!
			hol.q8_camouflage_tick(&g, &seed)
			// In a flat region, ANY two paths from A=(10, 8) to B=(10, 16) agree 100% on transported frame!
			hn, hs, hdiff := hol.q8_route_compare_north_south(&g, 10, 6, 14, 8, 16)
			if hn == hs && hdiff == hol.Q8_P1 { path_agree_ok += 1 }
			// Now poison ONE link on the North path (hx[6][12]) -> North != South AND curvature pinpoints (6, 12)!
			g.hx[6][12] = hol.q8_mul(g.hx[6][12], hol.Q8_PK)
			hn2, hs2, _ := hol.q8_route_compare_north_south(&g, 10, 6, 14, 8, 16)
			loc := hol.q8_localize_single_edge_forgery_flat(&g)
			if hn2 != hs2 && loc.found && !loc.is_vert && loc.r == 6 && loc.c == 12 {
				miscal_caught += 1
			}
		}
		fmt.printf("6. Q_8 Tile Frame Sync   | 1024 randomized frames: path_agreement=%d/256 | single_miscal_pinpointed=%d/256\n",
			path_agree_ok, miscal_caught)
		fmt.sbprintf(&sb, "  \"c6_q8_frame_sync\": {{ \"trials\": %d, \"flat_path_agreement\": %d, \"miscalibration_pinpointed\": %d }}\n",
			trials, path_agree_ok, miscal_caught)
	}

	strings.write_string(&sb, "}\n")
	werr := os.write_entire_file(out_path, transmute([]u8)strings.to_string(sb))
	if werr != nil {
		fmt.eprintf("ERROR writing %s: %v\n", out_path, werr)
		os.exit(1)
	}
	fmt.printf("\nWrote deterministic HOLONOMIA-A001 JSON -> %s (elapsed: %.3f s)\n", out_path, time.duration_seconds(time.since(t0)))
}
