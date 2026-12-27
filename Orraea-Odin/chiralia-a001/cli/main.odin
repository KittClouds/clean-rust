package main

import "core:fmt"
import "core:os"
import "core:strings"
import "core:time"
import chi "../src"

rng_next :: #force_inline proc "contextless" (s: ^u64) -> u64 {
	x := s^
	x ~= x >> 12
	x ~= x << 25
	x ~= x >> 27
	s^ = x
	return x * 2685821657736338717
}

main :: proc() {
	out_path := `C:\orraea-odin-target\chiralia-a001\chiralia_a001_run1.json`
	if len(os.args) >= 2 { out_path = os.args[1] }

	t0 := time.now()
	sb := strings.builder_make()
	defer strings.builder_destroy(&sb)

	fmt.println("=== CHIRALIA-A001: DISCRETE FLOQUET CHIRAL EDGE WIRE CONFIRMATION SUITE ===")
	strings.write_string(&sb, "{\n")
	strings.write_string(&sb, "  \"campaign\": \"chiralia-v01\",\n")
	strings.write_string(&sb, "  \"attempt\": \"chiralia-a001\",\n")
	fmt.sbprintf(&sb, "  \"abi\": {{ \"domain_map_bytes\": %d, \"wire_grid64_bytes\": %d, \"wave_grid_bytes\": %d, \"wave_shift\": %d }},\n",
		size_of(chi.Domain_Map), size_of(chi.Wire_Grid64), size_of(chi.Wave_Grid), chi.WAVE_SHIFT)

	// ---- CRUCIBLE 1: Multi-Crater 64-Bit Packet Wire (32x32) — Chiral (E->N->W->S) vs Reciprocal (E->W->N->S) ----
	{
		pkts: [16]u64
		for i in 0 ..< 16 { pkts[i] = u64(0xC0DE_0001) + u64(i * 0x101) }

		// 4 geometries on 32x32: Clean, Single 6x6 Crater, Deep 12x6 Canyon, Triple Craters (3 separate holes!)
		names := [4]string{"clean_32x32", "single_6x6_crater", "deep_12x6_canyon", "triple_craters"}
		doms: [4]chi.Domain_Map
		doms[0] = chi.build_crater_slab(32, 32, 0, 0, 0)
		doms[1] = chi.build_crater_slab(32, 32, 6, 12, 18)
		doms[2] = chi.build_crater_slab(32, 32, 12, 12, 18)
		doms[3] = chi.build_crater_slab(32, 32, 5, 6, 10)
		chi.domain_fill_rect(&doms[3], 0, 7, 13, 17, 0)
		chi.domain_fill_rect(&doms[3], 0, 4, 20, 24, 0)

		strings.write_string(&sb, "  \"c1_crater_packet_gauntlet\": [\n")
		for gi in 0 ..< 4 {
			rc := chi.chiral_stream_packets(&doms[gi], .CHIRAL_ENWS, 0, 29, 0, 3, 31, 29, pkts[:], 128)
			rr := chi.chiral_stream_packets(&doms[gi], .RECIPROCAL_EWNS, 0, 29, 0, 3, 31, 29, pkts[:], 128)
			fmt.printf("1. Crater %-18s| Chiral=%2d/16 (FIFO=%v, lat=%2d cyc, back=%d) | Reciprocal=%2d/16\n",
				names[gi], rc.delivered, rc.exact_order, rc.first_arrival, rc.backscattered, rr.delivered)
			comma := "," if gi < 3 else ""
			fmt.sbprintf(&sb, "    {{ \"name\": \"%s\", \"chiral_delivered\": %d, \"chiral_fifo_exact\": %v, \"chiral_latency_cyc\": %d, \"chiral_backscattered\": %d, \"reciprocal_delivered\": %d }}%s\n",
				names[gi], rc.delivered, rc.exact_order, rc.first_arrival, rc.backscattered, rr.delivered, comma)
		}
		strings.write_string(&sb, "  ],\n")
	}

	// ---- CRUCIBLE 2: Bulk Insulator Shield, Full-Duplex Edges & 1,000-Cycle Bit-Exact Reversibility ----
	{
		dom_clean := chi.build_crater_slab(32, 32, 0, 0, 0)
		bulk_inj, bulk_leaks, ret4 := chi.chiral_measure_bulk_crosstalk(&dom_clean, 32, 32, 100)

		// Simultaneous full-duplex on cratered 32x32 (Top Westbound + Bottom Eastbound, 16 packets each!)
		dom_fd := chi.build_crater_slab(32, 32, 6, 12, 18)
		chi.domain_fill_rect(&dom_fd, 26, 32, 12, 18, 0) // ALSO crater the bottom wire!
		g: chi.Wire_Grid64
		top_got, bot_got := 0, 0
		top_ok, bot_ok := true, true
		for cyc in 0 ..< 128 {
			if cyc < 16 {
				g[0][29] = u64(0xA000 + cyc + 1)
				g[31][3] = u64(0xB000 + cyc + 1)
			}
			chi.chiral_packet_step_fwd(&g, &dom_fd, .CHIRAL_ENWS)
			if g[0][3] != 0 {
				if top_got >= 16 || g[0][3] != u64(0xA000 + top_got + 1) { top_ok = false }
				g[0][3] = 0
				top_got += 1
			}
			if g[31][29] != 0 {
				if bot_got >= 16 || g[31][29] != u64(0xB000 + bot_got + 1) { bot_ok = false }
				g[31][29] = 0
				bot_got += 1
			}
		}

		// 1,000-cycle exact reversibility on cratered dual-domain 32x32 chip
		dom_rev := chi.build_interior_domain_wall(16, 12, 20, 12, 18)
		gr: chi.Wire_Grid64
		seed := u64(320202)
		for r in 0 ..< 32 {
			for c in 0 ..< 32 {
				if dom_rev[r][c] != 0 { gr[r][c] = rng_next(&seed) }
			}
		}
		gr_orig := gr
		chi.chiral_packet_evolve(&gr, &dom_rev, .CHIRAL_ENWS, 1000)
		chi.chiral_packet_rewind(&gr, &dom_rev, .CHIRAL_ENWS, 1000)
		rev_exact := (gr == gr_orig)

		fmt.printf("2. Shield/Duplex/Rev1000 | bulk_inj=%d edge_leaks=%d (ret1=%v) | dual-crater duplex: top=%d/16 bot=%d/16 | rev1000=%v\n",
			bulk_inj, bulk_leaks, ret4 == 1, top_got, bot_got, rev_exact)
		fmt.sbprintf(&sb, "  \"c2_shield_duplex_reversibility\": {{ \"bulk_injected\": %d, \"edge_leaks\": %d, \"bulk_1cyc_return\": %v, \"duplex_top_ok\": %d, \"duplex_bot_ok\": %d, \"duplex_fifo_exact\": %v, \"rev1000_exact\": %v }},\n",
			bulk_inj, bulk_leaks, ret4 == 1, top_got, bot_got, top_ok && bot_ok, rev_exact)
	}

	// ---- CRUCIBLE 3: Programmable Interior Domain-Wall Superhighways (Double-Lane Cratered & S-Bend) ----
	{
		pkts: [16]u64
		for i in 0 ..< 16 { pkts[i] = u64(0xD000 + i + 1) }

		dom_clean := chi.build_interior_domain_wall(16, 0, 0, 0, 0)
		dom_crat  := chi.build_interior_domain_wall(16, 13, 19, 12, 18) // 6x6 crater straddling both lanes!
		dom_sbend := chi.build_sbend_domain_wall()

		up_clean := chi.chiral_stream_packets(&dom_clean, .CHIRAL_ENWS, 15, 3, 15, 29, -1, -1, pkts[:], 128)
		up_crat  := chi.chiral_stream_packets(&dom_crat,  .CHIRAL_ENWS, 15, 3, 15, 29, -1, -1, pkts[:], 128)
		dn_crat  := chi.chiral_stream_packets(&dom_crat,  .CHIRAL_ENWS, 16, 2, 16, 28, -1, -1, pkts[:], 128)
		sb_up    := chi.chiral_stream_packets(&dom_sbend, .CHIRAL_ENWS,  9, 3, 11, 29, -1, -1, pkts[:], 128)
		sb_dn    := chi.chiral_stream_packets(&dom_sbend, .CHIRAL_ENWS, 10, 2, 12, 28, -1, -1, pkts[:], 128)

		fmt.printf("3. Interior Domain Walls | clean_lat=%d | 6x6 crater: lane+1=%d/16 (lat=%d) lane-1=%d/16 (lat=%d) | S-bend: up=%d/16 (lat=%d) dn=%d/16 (lat=%d)\n",
			up_clean.first_arrival, up_crat.delivered, up_crat.first_arrival, dn_crat.delivered, dn_crat.first_arrival,
			sb_up.delivered, sb_up.first_arrival, sb_dn.delivered, sb_dn.first_arrival)
		fmt.sbprintf(&sb, "  \"c3_interior_domain_walls\": {{ \"clean_latency\": %d, \"crater_lane_pos_delivered\": %d, \"crater_lane_pos_latency\": %d, \"crater_lane_neg_delivered\": %d, \"crater_lane_neg_latency\": %d, \"sbend_lane_pos_delivered\": %d, \"sbend_lane_pos_latency\": %d, \"sbend_lane_neg_delivered\": %d, \"sbend_lane_neg_latency\": %d }},\n",
			up_clean.first_arrival, up_crat.delivered, up_crat.first_arrival, dn_crat.delivered, dn_crat.first_arrival,
			sb_up.delivered, sb_up.first_arrival, sb_dn.delivered, sb_dn.first_arrival)
	}

	// ---- CRUCIBLE 4: Exact Percolation Cutoff & Detour Latency Tax (H=16 channel, crater depth d = 0..16) ----
	{
		pkts: [8]u64
		for i in 0 ..< 8 { pkts[i] = u64(0xE000 + i + 1) }
		depths := [10]int{0, 2, 4, 6, 8, 10, 12, 14, 15, 16}
		strings.write_string(&sb, "  \"c4_percolation_cutoff_h16\": [\n")
		for di in 0 ..< len(depths) {
			d := depths[di]
			dom := chi.build_crater_slab(16, 24, d, 10, 14)
			r := chi.chiral_stream_packets(&dom, .CHIRAL_ENWS, 0, 21, 0, 3, 15, 21, pkts[:], 128)
			fmt.printf("4. Percolation d=%2d/16   | delivered=%d/8  FIFO=%v  latency=%2d cyc  U-turn_backscatter=%d/8\n",
				d, r.delivered, r.exact_order, r.first_arrival, r.backscattered)
			comma := "," if di < len(depths) - 1 else ""
			fmt.sbprintf(&sb, "    {{ \"depth\": %d, \"delivered\": %d, \"fifo_exact\": %v, \"latency_cyc\": %d, \"uturn_backscattered\": %d }}%s\n",
				d, r.delivered, r.exact_order, r.first_arrival, r.backscattered, comma)
		}
		strings.write_string(&sb, "  ],\n")
	}

	// ---- CRUCIBLE 5: Zero-Float Pythagorean Interfering Waves (Q28) — Chiral W=1 vs Reciprocal W=0 ----
	{
		dom := chi.build_crater_slab(16, 24, 5, 9, 15)
		bonds := [5]chi.Pythag_Bond{chi.BOND_FIXED_PT, chi.BOND_5_12_13, chi.BOND_3_4_5, chi.BOND_4_3_5, chi.BOND_12_5_13}
		bnames := [5]string{"0_1_1", "5_12_13", "3_4_5", "4_3_5", "12_5_13"}
		dis: chi.Disorder_Map

		strings.write_string(&sb, "  \"c5_pythagorean_wave_crater\": [\n")
		for bi in 0 ..< 5 {
			wc, wr: chi.Wave_Grid
			wc[0][21] = {chi.WAVE_ONE, 0}
			wr[0][21] = {chi.WAVE_ONE, 0}
			for _ in 0 ..< 20 {
				chi.wave_step_floquet(&wc, &dom, .CHIRAL_ENWS, bonds[bi], false, &dis)
				chi.wave_step_floquet(&wr, &dom, .RECIPROCAL_EWNS, bonds[bi], false, &dis)
			}
			sc := chi.wave_measure_crater_transport(&wc, 16, 24, 9, 14)
			sr := chi.wave_measure_crater_transport(&wr, 16, 24, 9, 14)
			fmt.printf("5. Wave (%-7s) 20cyc  | Chiral past=%7d_ppm (norm=%d) | Recip past=%7d_ppm (norm=%d) | delta=%+d_ppm\n",
				bnames[bi], sc.past_crater_ppm, sc.total_norm_ppm, sr.past_crater_ppm, sr.total_norm_ppm,
				i64(sc.past_crater_ppm) - i64(sr.past_crater_ppm))
			comma := "," if bi < 4 else ""
			fmt.sbprintf(&sb, "    {{ \"bond\": \"%s\", \"p\": %d, \"q\": %d, \"s\": %d, \"chiral_past_ppm\": %d, \"chiral_norm_ppm\": %d, \"recip_past_ppm\": %d, \"recip_norm_ppm\": %d }}%s\n",
				bnames[bi], bonds[bi].p, bonds[bi].q, bonds[bi].s, sc.past_crater_ppm, sc.total_norm_ppm, sr.past_crater_ppm, sr.total_norm_ppm, comma)
		}
		strings.write_string(&sb, "  ],\n")
	}

	// ---- CRUCIBLE 6: Random Z_4 Anderson On-Site Phase Disorder (32 maps) — Chiral vs Reciprocal ----
	{
		dom := chi.build_crater_slab(16, 24, 5, 9, 15)
		bonds := [3]chi.Pythag_Bond{chi.BOND_FIXED_PT, chi.BOND_5_12_13, chi.BOND_3_4_5}
		bnames := [3]string{"0_1_1", "5_12_13", "3_4_5"}
		maps :: 32

		strings.write_string(&sb, "  \"c6_anderson_z4_disorder\": [\n")
		for bi in 0 ..< 3 {
			sum_c, sum_r: u64 = 0, 0
			min_c: u32 = 1_000_000
			max_norm_err: u32 = 0
			for m in 0 ..< maps {
				seed := u64(600600 + bi * 1000 + m)
				dis: chi.Disorder_Map
				for r in 0 ..< 16 {
					for c in 0 ..< 24 { dis[r][c] = u8(rng_next(&seed) & 3) }
				}
				wc, wr: chi.Wave_Grid
				wc[0][21] = {chi.WAVE_ONE, 0}
				wr[0][21] = {chi.WAVE_ONE, 0}
				for _ in 0 ..< 20 {
					chi.wave_step_floquet(&wc, &dom, .CHIRAL_ENWS, bonds[bi], true, &dis)
					chi.wave_step_floquet(&wr, &dom, .RECIPROCAL_EWNS, bonds[bi], true, &dis)
				}
				sc := chi.wave_measure_crater_transport(&wc, 16, 24, 9, 14)
				sr := chi.wave_measure_crater_transport(&wr, 16, 24, 9, 14)
				sum_c += u64(sc.past_crater_ppm)
				sum_r += u64(sr.past_crater_ppm)
				if sc.past_crater_ppm < min_c { min_c = sc.past_crater_ppm }
				err := sc.total_norm_ppm - 1_000_000 if sc.total_norm_ppm >= 1_000_000 else 1_000_000 - sc.total_norm_ppm
				if err > max_norm_err { max_norm_err = err }
			}
			mean_c := sum_c / maps
			mean_r := sum_r / maps
			fmt.printf("6. Z4 Disorder (%-7s) | 32 maps: Chiral mean=%7d_ppm (min=%7d) | Recip mean=%7d_ppm | max_norm_err=%d_ppm\n",
				bnames[bi], mean_c, min_c, mean_r, max_norm_err)
			comma := "," if bi < 2 else ""
			fmt.sbprintf(&sb, "    {{ \"bond\": \"%s\", \"maps\": %d, \"chiral_mean_past_ppm\": %d, \"chiral_min_past_ppm\": %d, \"recip_mean_past_ppm\": %d, \"max_norm_err_ppm\": %d }}%s\n",
				bnames[bi], maps, mean_c, min_c, mean_r, max_norm_err, comma)
		}
		strings.write_string(&sb, "  ]\n")
	}

	strings.write_string(&sb, "}\n")
	werr := os.write_entire_file(out_path, transmute([]u8)strings.to_string(sb))
	if werr != nil {
		fmt.eprintf("ERROR writing %s: %v\n", out_path, werr)
		os.exit(1)
	}
	fmt.printf("\nWrote deterministic CHIRALIA-A001 JSON -> %s (elapsed: %.3f s)\n", out_path, time.duration_seconds(time.since(t0)))
}
