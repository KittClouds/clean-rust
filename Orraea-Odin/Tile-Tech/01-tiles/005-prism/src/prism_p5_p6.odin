package prism

// ============================================================================
// Chambers P5 (Childhood & 4-Grade Reversibility) &
//          P6 (4-Stage Developmental Thermodynamics Atlas on F_2^6)
//   - Non-closure of involutions: G1^2=I, G2^2=I, order(G2*G1)=4!
//   - In-place composed (I -> G1 -> G2*G1 -> G3*G2*G1) vs Cold-H bank (c_tog=1)
//   - Non-monotonic renewal: T(S0, Gp*G1) = 2 < T(S0, G1) = 5!
//   - Exact hysteresis: twins with P_X(a_now)=P_Y(a_now)=1 diverge on 32/63 (L1=32)
//   - Directed triangle inequality verified over 1,000 random 5-step GL(6, F_2) paths
// Zero floats, zero heap allocs.
// ============================================================================

PRISM_P5P6_Report :: struct {
	g1_is_inv:          bool,
	g2_is_inv:          bool,
	comp_order:         int,
	ip_t_step:          [3]int,
	ip_t_cum:           [3]int,
	ip_t_sum:           [3]int,
	ip_pressure:        [3]u32,
	ip_v3:              [3]u32,
	ip_total:           [3]u32,
	ch_t_step:          [3]int,
	ch_t_cum:           [3]int,
	ch_t_sum:           [3]int,
	ch_pressure:        [3]u32,
	ch_v3:              [3]u32,
	ch_total:           [3]u32,
	ren_t01:            int,
	ren_t02:            int,
	hyst_a_now_eq:      bool,
	hyst_diffs:         int,
	hyst_l1:            int,
	tri_paths:          int,
	tri_violations:     int,
	all_ok:             bool,
}

pr_fill_profile6 :: proc "contextless" (g: PRISM_GF2_Mat, out_p: ^[64]u8) -> bool {
	inv, ok := pr_gf2_inv(g)
	if !ok { return false }
	git := pr_gf2_transpose(inv)
	out_p[0] = 0
	for a in 1..<64 {
		out_p[a] = u8(pr_pop16(pr_gf2_apply_vec(git, u16(a))))
	}
	return true
}

pr_tax6 :: proc "contextless" (p0, p1: ^[64]u8) -> int {
	mx := 0
	for a in 1..<64 {
		d := int(p1[a]) - int(p0[a])
		if d > mx { mx = d }
	}
	return mx
}

pr_pressure6 :: proc "contextless" (p0, p1: ^[64]u8) -> u32 {
	s: u32 = 0
	for a in 1..<64 {
		d := int(p1[a]) - int(p0[a])
		if d > 0 { s += u32(d) }
	}
	return s
}

pr_v3_and_tot6 :: proc "contextless" (p: ^[64]u8) -> (v3: u32, tot: u32, crc: u32) {
	h: u64 = 0x5036_0001
	for a in 1..<64 {
		w := u32(p[a])
		if w <= 3 { v3 += 1 }
		tot += w
		h = pr_mix64(h, u64(a) | (u64(w) << 8))
	}
	return v3, tot, u32(h)
}

pr_run_p5_p6 :: proc "contextless" (core: ^PRISM_Observatory_Core) -> (rep: PRISM_P5P6_Report) {
	i6 := pr_gf2_eye(6)
	g1 := pr_gf2_make_row_inv(0b111111, 6)
	g2 := pr_gf2_make_row_inv(0b111110, 6)
	g3 := pr_gf2_make_row_inv(0b001111, 6)
	gp := pr_gf2_make_row_inv(0b001111, 6)

	rep.g1_is_inv  = pr_gf2_eq(pr_gf2_mul(g1, g1), i6)
	rep.g2_is_inv  = pr_gf2_eq(pr_gf2_mul(g2, g2), i6)
	g2g1 := pr_gf2_mul(g2, g1)
	g3g2g1 := pr_gf2_mul(g3, g2g1)
	rep.comp_order = pr_gf2_order(g2g1, 64)

	// Stage profiles for In-Place Composed: I -> G1 -> G2*G1 -> G3*G2*G1
	pr_fill_profile6(i6, &core.p6_prof_a) // P0
	p0 := &core.p6_prof_a

	// In-place track
	p_prev: [64]u8 = p0^
	ip_mats := [3]PRISM_GF2_Mat{g1, g2g1, g3g2g1}
	run_sum := 0
	for k in 0..<3 {
		pr_fill_profile6(ip_mats[k], &core.p6_prof_b)
		tk := pr_tax6(&p_prev, &core.p6_prof_b)
		run_sum += tk
		tcum := pr_tax6(p0, &core.p6_prof_b)
		pr_v := pr_pressure6(&p_prev, &core.p6_prof_b)
		v3, tot, crc := pr_v3_and_tot6(&core.p6_prof_b)
		debt := pr_tax6(&core.p6_prof_b, p0)
		rep.ip_t_step[k]   = tk
		rep.ip_t_cum[k]    = tcum
		rep.ip_t_sum[k]    = run_sum
		rep.ip_pressure[k] = pr_v
		rep.ip_v3[k]       = v3
		rep.ip_total[k]    = tot
		pr_emit_thermo(core, PRISM_Thermo_Step_32{
			stage_idx      = u16(k + 1),
			regime_id      = u16(k + 1),
			mode_flags     = PRISM_MF_IN_PLACE_COMP,
			irrev_tax_step = u16(tk),
			irrev_tax_cum  = u16(tcum),
			irrev_tax_sum  = u16(run_sum),
			dev_debt       = u16(debt),
			hysteresis_l1  = 0,
			dev_pressure   = pr_v,
			vol_at_half_n  = v3,
			total_cost     = tot,
			atlas_crc      = crc,
		})
		p_prev = core.p6_prof_b
	}

	// Cold-H Lens Bank (c_tog = 1, individual involutions {I, G1, G2, G3}!)
	pr_fill_profile6(i6, &core.p6_lens_pool[0])
	pr_fill_profile6(g1, &core.p6_lens_pool[1])
	pr_fill_profile6(g2, &core.p6_lens_pool[2])
	pr_fill_profile6(g3, &core.p6_lens_pool[3])
	p_prev = p0^
	run_sum = 0
	for k in 0..<3 {
		cur_active := k + 1
		for a in 1..<64 {
			best := core.p6_lens_pool[cur_active][a]
			for li in 0..=cur_active {
				cand := core.p6_lens_pool[li][a]
				if li != cur_active { cand += 1 } // c_tog = 1
				if cand < best { best = cand }
			}
			core.p6_prof_c[a] = best
		}
		tk := pr_tax6(&p_prev, &core.p6_prof_c)
		run_sum += tk
		tcum := pr_tax6(p0, &core.p6_prof_c)
		pr_v := pr_pressure6(&p_prev, &core.p6_prof_c)
		v3, tot, crc := pr_v3_and_tot6(&core.p6_prof_c)
		debt := pr_tax6(&core.p6_prof_c, p0)
		rep.ch_t_step[k]   = tk
		rep.ch_t_cum[k]    = tcum
		rep.ch_t_sum[k]    = run_sum
		rep.ch_pressure[k] = pr_v
		rep.ch_v3[k]       = v3
		rep.ch_total[k]    = tot
		pr_emit_thermo(core, PRISM_Thermo_Step_32{
			stage_idx      = u16(k + 1),
			regime_id      = u16(k + 1),
			mode_flags     = PRISM_MF_COLD_H_BANK,
			irrev_tax_step = u16(tk),
			irrev_tax_cum  = u16(tcum),
			irrev_tax_sum  = u16(run_sum),
			dev_debt       = u16(debt),
			hysteresis_l1  = 0,
			dev_pressure   = pr_v,
			vol_at_half_n  = v3,
			total_cost     = tot,
			atlas_crc      = crc,
		})
		p_prev = core.p6_prof_c
	}

	// Non-monotonic renewal: I -> G1 -> Gp*G1
	pr_fill_profile6(g1, &core.p6_prof_b)
	rep.ren_t01 = pr_tax6(p0, &core.p6_prof_b)
	pr_fill_profile6(pr_gf2_mul(gp, g1), &core.p6_prof_c)
	rep.ren_t02 = pr_tax6(p0, &core.p6_prof_c)

	// Exact Developmental Hysteresis:
	//   G_X = G_now * G_aX (0b000111 * 0b111000)
	//   G_Y = G_now * G_aY (0b000111 * 0b101000)
	g_now := pr_gf2_make_row_inv(0b000111, 6)
	gx := pr_gf2_mul(g_now, pr_gf2_make_row_inv(0b111000, 6))
	gy := pr_gf2_mul(g_now, pr_gf2_make_row_inv(0b101000, 6))
	pr_fill_profile6(gx, &core.p6_prof_b)
	pr_fill_profile6(gy, &core.p6_prof_c)
	rep.hyst_a_now_eq = (core.p6_prof_b[0b000111] == 1 && core.p6_prof_c[0b000111] == 1)
	for a in 1..<64 {
		d := int(core.p6_prof_b[a]) - int(core.p6_prof_c[a])
		if d < 0 { d = -d }
		if d > 0 {
			rep.hyst_diffs += 1
			rep.hyst_l1 += d
		}
	}

	// Directed triangle inequality over 1,000 random 5-step GL(6, F_2) paths
	rng := pr_rng_seed(0x5036_7810)
	for _ in 0..<1000 {
		cur_m := i6
		pr_fill_profile6(cur_m, &core.p6_prof_b) // prev
		t_sum := 0
		for _ in 0..<5 {
			step_m := pr_gf2_rand_invertible(&rng, 6)
			cur_m = pr_gf2_mul(step_m, cur_m)
			pr_fill_profile6(cur_m, &core.p6_prof_d) // next
			t_sum += pr_tax6(&core.p6_prof_b, &core.p6_prof_d)
			core.p6_prof_b = core.p6_prof_d
		}
		t_cum := pr_tax6(p0, &core.p6_prof_b)
		rep.tri_paths += 1
		if t_cum > t_sum { rep.tri_violations += 1 }
	}

	ip_ok := (rep.ip_t_step == [3]int{5, 4, 3} && rep.ip_t_cum == [3]int{5, 4, 4} && rep.ip_t_sum == [3]int{5, 9, 12} && rep.ip_v3 == [3]u32{41, 41, 41} && rep.ip_total == [3]u32{192, 192, 192})
	ch_ok := (rep.ch_t_step == [3]int{1, 1, 1} && rep.ch_t_cum == [3]int{1, 1, 1} && rep.ch_v3 == [3]u32{47, 48, 52} && rep.ch_total == [3]u32{178, 176, 170})
	rep.all_ok = (rep.g1_is_inv && rep.g2_is_inv && rep.comp_order == 4 &&
		ip_ok && ch_ok &&
		rep.ren_t01 == 5 && rep.ren_t02 == 2 &&
		rep.hyst_a_now_eq && rep.hyst_diffs == 32 && rep.hyst_l1 == 32 &&
		rep.tri_paths == 1000 && rep.tri_violations == 0)

	pr_emit_profile(core, PRISM_Profile_Receipt_64{
		magic_ver        = PRISM_MAGIC,
		chamber_id       = PRISM_CH_P6,
		specimen_kind    = PRISM_SK_COLD_H_BANK,
		dim_n            = 6,
		belnap_status    = 1 if rep.all_ok else 2,
		pop_total        = 63,
		finite_reachable = 63,
		vol_b_low        = rep.ch_v3[2],
		vol_b_high       = rep.ip_v3[2],
		total_rep_cost   = u64(rep.ch_total[2]),
		total_dev_cost   = u64(rep.ip_total[2]),
		total_real_cost  = u64(rep.hyst_l1),
		irrev_tax_max    = u16(rep.ch_t_cum[2]),
		dev_pressure     = rep.ch_pressure[2],
		custody_digest   = pr_mix64(u64(rep.comp_order), u64(rep.hyst_l1)),
	})
	return rep
}
