package pantheon_gw_polymer

// ============================================================================
// Topology 3: Blind vs Coupled-Bank Degree-Doubling Stack on pure i.i.d. XOR_4
// Clearly labels coupled-bank auxiliary supervision (GWP_FLAG_AUX_SUPERVISED).
// Zero binary-real, zero loop-control keyword, zero division or remainder.
// ============================================================================

import gw "../../../../glasswing-tempest-a002/src"

gwp_best_m1_c2 :: proc "contextless" (bt: ^gw.GW_BoolTensor12) -> (max_m1: i32, max_c2: i32, best_a, best_b: u8) {
	for i in 0 ..< gw.GW_D {
		v := gwp_iabs32(bt.m1[i])
		if v > max_m1 { max_m1 = v }
	}
	for i in 0 ..< gw.GW_D {
		for j in (i + 1) ..< gw.GW_D {
			v := i32(gwp_iabs64(gw.gw_bt12_get_c2_off(bt, i, j)))
			if v > max_c2 { max_c2 = v; best_a = u8(i); best_b = u8(j) }
		}
	}
	return max_m1, max_c2, best_a, best_b
}

// Blind 2-layer stack on pure i.i.d. XOR_4(a, b, c, d): honest no-free-lunch wall (~50%).
gwp_run_stack_blind_xor4 :: proc "contextless" (a, b, c, d: u8, seed: u64) -> (acc_pm: u32, max_m1, max_c2: i32, work: u64) {
	bt: gw.GW_BoolTensor12
	lut: gw.GW_SupportLut6
	rng := Gw_Rng{seed}
	for _ in 0 ..< 4096 {
		x := u32(gwp_rng_next(&rng)) & 0x00FF_FFFF
		t := ((x >> uint(a)) ~ (x >> uint(b)) ~ (x >> uint(c)) ~ (x >> uint(d))) & 1
		y := 1 if t == 1 else -1
		gw.gw_bt12_add(&bt, x, y)
		work += 24
	}
	max_m1, max_c2, _, _ = gwp_best_m1_c2(&bt)
	vars: [6]u8
	gw.gw_lut6_propose_support(&bt, 6, &vars)
	gw.gw_lut6_init_support(&lut, vars[:], 6)
	rng2 := Gw_Rng{seed ~ 0xB11D_0001}
	for _ in 0 ..< 2048 {
		x := u32(gwp_rng_next(&rng2)) & 0x00FF_FFFF
		t := ((x >> uint(a)) ~ (x >> uint(b)) ~ (x >> uint(c)) ~ (x >> uint(d))) & 1
		gw.gw_lut6_observe(&lut, x, 1 if t == 1 else -1)
		work += 2
	}
	rng_t := Gw_Rng{seed ~ 0xB11D_7E57}
	ok_cnt: u64 = 0
	for _ in 0 ..< 1024 {
		x := u32(gwp_rng_next(&rng_t)) & 0x00FF_FFFF
		t := ((x >> uint(a)) ~ (x >> uint(b)) ~ (x >> uint(c)) ~ (x >> uint(d))) & 1
		y := 1 if t == 1 else -1
		if gw.gw_lut6_eval_pm1(&lut, x) == y { ok_cnt += 1 }
	}
	return gwp_permille(ok_cnt, 1024), max_m1, max_c2, work
}

// Coupled-bank degree-doubling stack (AUX_BANK_SUPERVISED): Layer 0 sibling tiles learn
// auxiliary 2-XOR concepts (a^b, c^d) and route onto Layer 1 bits 22, 23; Layer 1 locks (22, 23).
gwp_run_stack_coupled_xor4 :: proc "contextless" (a, b, c, d: u8, seed: u64) -> (exact: bool, acc_pm: u32, best_p0, best_p1: u8, work: u64) {
	l0_a, l0_b, l1: gw.GW_BoolTensor12
	rng := Gw_Rng{seed}
	for _ in 0 ..< 2048 {
		x := u32(gwp_rng_next(&rng)) & 0x003F_FFFF // bits 0..21 free
		ya := 1 if (((x >> uint(a)) ~ (x >> uint(b))) & 1) == 1 else -1
		yb := 1 if (((x >> uint(c)) ~ (x >> uint(d))) & 1) == 1 else -1
		gw.gw_bt12_add(&l0_a, x, ya)
		gw.gw_bt12_add(&l0_b, x, yb)
		work += 48
	}
	_, _, a0, a1 := gwp_best_m1_c2(&l0_a)
	_, _, b0, b1 := gwp_best_m1_c2(&l0_b)
	sa := gw.gw_bt12_get_c2_off(&l0_a, int(a0), int(a1))
	sb := gw.gw_bt12_get_c2_off(&l0_b, int(b0), int(b1))

	// Layer 1 receives Layer 0 binary outputs on bits 22 and 23
	rng2 := Gw_Rng{seed ~ 0xC091_0001}
	for _ in 0 ..< 2048 {
		x := u32(gwp_rng_next(&rng2)) & 0x003F_FFFF
		ha := u32(1 if gwp_pair_bit(x, a0, a1) * (1 if sa >= 0 else -1) > 0 else 0)
		hb := u32(1 if gwp_pair_bit(x, b0, b1) * (1 if sb >= 0 else -1) > 0 else 0)
		bus := x | (ha << 22) | (hb << 23)
		y := 1 if (((x >> uint(a)) ~ (x >> uint(b)) ~ (x >> uint(c)) ~ (x >> uint(d))) & 1) == 1 else -1
		gw.gw_bt12_add(&l1, bus, y)
		work += 24
	}
	_, _, best_p0, best_p1 = gwp_best_m1_c2(&l1)
	s1 := gw.gw_bt12_get_c2_off(&l1, int(best_p0), int(best_p1))

	rng_t := Gw_Rng{seed ~ 0xC091_7E57}
	ok_cnt: u64 = 0
	for _ in 0 ..< 1024 {
		x := u32(gwp_rng_next(&rng_t)) & 0x003F_FFFF
		ha := u32(1 if gwp_pair_bit(x, a0, a1) * (1 if sa >= 0 else -1) > 0 else 0)
		hb := u32(1 if gwp_pair_bit(x, b0, b1) * (1 if sb >= 0 else -1) > 0 else 0)
		bus := x | (ha << 22) | (hb << 23)
		y := 1 if (((x >> uint(a)) ~ (x >> uint(b)) ~ (x >> uint(c)) ~ (x >> uint(d))) & 1) == 1 else -1
		pred := gwp_pair_bit(bus, best_p0, best_p1) * (1 if s1 >= 0 else -1)
		if pred == y { ok_cnt += 1 }
	}
	return ok_cnt == 1024, gwp_permille(ok_cnt, 1024), best_p0, best_p1, work
}
