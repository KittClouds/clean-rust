package chiralia_a001_tests

import "core:testing"
import chi "../src"

@(test)
test_exact_4phase_time_reversal_1000_cycles :: proc(t: ^testing.T) {
	dom := chi.build_interior_domain_wall(16, 12, 20, 12, 18)
	g: chi.Wire_Grid64
	s := u64(0xCAFE_BABE_1234_5678)
	for r in 0 ..< chi.CHI_H {
		for c in 0 ..< chi.CHI_W {
			s = s * 6364136223846793005 + 1442695040888963407
			if dom[r][c] != 0 { g[r][c] = s }
		}
	}
	orig := g
	chi.chiral_packet_evolve(&g, &dom, .CHIRAL_ENWS, 1000)
	testing.expect(t, g != orig)
	chi.chiral_packet_rewind(&g, &dom, .CHIRAL_ENWS, 1000)
	testing.expect(t, g == orig)
}

@(test)
test_bulk_insulator_zero_crosstalk :: proc(t: ^testing.T) {
	dom := chi.build_crater_slab(16, 24, 0, 0, 0)
	inj, leaks, ret4 := chi.chiral_measure_bulk_crosstalk(&dom, 16, 24, 100)
	testing.expect_value(t, inj, 12 * 20)
	testing.expect_value(t, leaks, 0)
	testing.expect_value(t, ret4, 1)
}

@(test)
test_crater_detour_packet_train_vs_reciprocal :: proc(t: ^testing.T) {
	dom := chi.build_crater_slab(16, 24, 5, 9, 15)
	pkts := [8]u64{0x1111, 0x2222, 0x3333, 0x4444, 0x5555, 0x6666, 0x7777, 0x8888}
	// Top boundary B-site (0, 21) -> B-site (0, 3) past the 5x6 crater (r=0..4, c=9..14)
	res_chi := chi.chiral_stream_packets(&dom, .CHIRAL_ENWS, 0, 21, 0, 3, 15, 21, pkts[:], 64)
	testing.expect_value(t, res_chi.delivered, 8)
	testing.expect(t, res_chi.exact_order)
	testing.expect_value(t, res_chi.backscattered, 0)

	// Exact same 4 bonds in non-chiral reciprocal order (E->W->N->S): 0/8 delivered!
	res_rec := chi.chiral_stream_packets(&dom, .RECIPROCAL_EWNS, 0, 21, 0, 3, 15, 21, pkts[:], 64)
	testing.expect_value(t, res_rec.delivered, 0)
}

@(test)
test_full_duplex_top_and_bottom_no_crosstalk :: proc(t: ^testing.T) {
	dom := chi.build_crater_slab(16, 24, 5, 9, 15)
	top_pkts := [8]u64{0xA1, 0xA2, 0xA3, 0xA4, 0xA5, 0xA6, 0xA7, 0xA8}
	bot_pkts := [8]u64{0xB1, 0xB2, 0xB3, 0xB4, 0xB5, 0xB6, 0xB7, 0xB8}

	g: chi.Wire_Grid64
	top_got, bot_got := 0, 0
	top_ok, bot_ok := true, true
	// Top Westbound: B-site (0, 21) -> (0, 3); Bottom Eastbound: A-site (15, 3) -> (15, 21)
	for cyc in 0 ..< 64 {
		if cyc < 8 {
			g[0][21] = top_pkts[cyc]
			g[15][3] = bot_pkts[cyc]
		}
		chi.chiral_packet_step_fwd(&g, &dom, .CHIRAL_ENWS)
		if g[0][3] != 0 {
			if top_got >= 8 || g[0][3] != top_pkts[top_got] { top_ok = false }
			g[0][3] = 0
			top_got += 1
		}
		if g[15][21] != 0 {
			if bot_got >= 8 || g[15][21] != bot_pkts[bot_got] { bot_ok = false }
			g[15][21] = 0
			bot_got += 1
		}
	}
	testing.expect_value(t, top_got, 8)
	testing.expect_value(t, bot_got, 8)
	testing.expect(t, top_ok && bot_ok)
}

@(test)
test_interior_domain_wall_double_lane_with_crater :: proc(t: ^testing.T) {
	// 32x32 chip: r < 16 is W=+1, r >= 16 is W=-1, with a 6x6 dead crater (r=13..18, c=12..17) straddling BOTH lanes!
	dom := chi.build_interior_domain_wall(16, 13, 19, 12, 18)
	pkts := [8]u64{101, 102, 103, 104, 105, 106, 107, 108}
	// Upper lane (bottom of W=+1 domain at r=15, A-sites -> odd c): (15, 3) -> (15, 29)
	r_up := chi.chiral_stream_packets(&dom, .CHIRAL_ENWS, 15, 3, 15, 29, -1, -1, pkts[:], 80)
	// Lower lane (top of W=-1 domain at r=16, A-sites -> even c): (16, 2) -> (16, 28)
	r_dn := chi.chiral_stream_packets(&dom, .CHIRAL_ENWS, 16, 2, 16, 28, -1, -1, pkts[:], 80)
	testing.expect_value(t, r_up.delivered, 8)
	testing.expect(t, r_up.exact_order)
	testing.expect_value(t, r_dn.delivered, 8)
	testing.expect(t, r_dn.exact_order)
}

@(test)
test_sbend_programmable_interior_wire :: proc(t: ^testing.T) {
	dom := chi.build_sbend_domain_wall()
	pkts := [8]u64{201, 202, 203, 204, 205, 206, 207, 208}
	// Upper lane follows r=9 (c<12) -> down to r=17 (c=12..19) -> back up to r=11 (c>=20)!
	// Source A-site at (9, 3), Sink A-site at (11, 29)!
	res := chi.chiral_stream_packets(&dom, .CHIRAL_ENWS, 9, 3, 11, 29, -1, -1, pkts[:], 80)
	testing.expect_value(t, res.delivered, 8)
	testing.expect(t, res.exact_order)
}

@(test)
test_percolation_cutoff_guillotine :: proc(t: ^testing.T) {
	pkts := [4]u64{0xF1, 0xF2, 0xF3, 0xF4}
	// Depth 14 on H=16 (leaving 2 live rows underneath): 100% delivery!
	dom14 := chi.build_crater_slab(16, 24, 14, 10, 14)
	r14 := chi.chiral_stream_packets(&dom14, .CHIRAL_ENWS, 0, 21, 0, 3, 15, 21, pkts[:], 80)
	testing.expect_value(t, r14.delivered, 4)
	testing.expect_value(t, r14.backscattered, 0)

	// Depth 16 on H=16 (full guillotine cut connecting top and bottom boundaries): 0% delivery, 100% U-turn onto bottom edge!
	dom16 := chi.build_crater_slab(16, 24, 16, 10, 14)
	r16 := chi.chiral_stream_packets(&dom16, .CHIRAL_ENWS, 0, 21, 0, 3, 15, 21, pkts[:], 80)
	testing.expect_value(t, r16.delivered, 0)
	testing.expect_value(t, r16.backscattered, 4)
}

@(test)
test_pythagorean_wave_norm_and_chiral_advantage :: proc(t: ^testing.T) {
	dom := chi.build_crater_slab(16, 24, 5, 9, 15)
	w_chi, w_rec: chi.Wave_Grid
	w_chi[0][21] = {chi.WAVE_ONE, 0}
	w_rec[0][21] = {chi.WAVE_ONE, 0}
	dis: chi.Disorder_Map
	for _ in 0 ..< 20 {
		chi.wave_step_floquet(&w_chi, &dom, .CHIRAL_ENWS, chi.BOND_5_12_13, false, &dis)
		chi.wave_step_floquet(&w_rec, &dom, .RECIPROCAL_EWNS, chi.BOND_5_12_13, false, &dis)
	}
	sc := chi.wave_measure_crater_transport(&w_chi, 16, 24, 9, 14)
	sr := chi.wave_measure_crater_transport(&w_rec, 16, 24, 9, 14)
	testing.expect(t, sc.total_norm_ppm >= 999_998 && sc.total_norm_ppm <= 1_000_002)
	testing.expect(t, sr.total_norm_ppm >= 999_998 && sr.total_norm_ppm <= 1_000_002)
	testing.expect(t, sc.past_crater_ppm > sr.past_crater_ppm + 300_000)
}
