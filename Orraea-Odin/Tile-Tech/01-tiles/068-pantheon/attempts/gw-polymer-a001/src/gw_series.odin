package pantheon_gw_polymer

// ============================================================================
// Topology 1: Conflict-Gated Series Cascade (Zero donor edits!)
// Wraps real gw.GW_SupportLut6 with sibling cnt: [64]u16 (128 B overhead).
// 1/2 noise-safe gate: |bal| << 1 < cnt
// 7/8 strict control : (|bal| << 3) < (cnt << 3) - cnt
// ============================================================================

import gw "../../../../glasswing-tempest-a002/src"

Gw_Series_Stage :: struct {
	lut:     gw.GW_SupportLut6,
	cnt:     [64]u16,
	m1:      [gw.GW_D]i32,
	trained: bool,
}

Gw_Series_Cascade :: struct {
	stages:   [3]Gw_Series_Stage,
	n_stages: u8,
	strict78: bool,
}

gwp_stage_row_conflict :: #force_inline proc "contextless" (st: ^Gw_Series_Stage, x: u32, strict78: bool) -> bool {
	if !st.lut.valid { return true }
	k := gw.gw_lut6_key(&st.lut, x)
	c := u32(st.cnt[k])
	if c == 0 { return true }
	ab := u32(gwp_iabs32(i32(st.lut.bal[k])))
	if strict78 {
		return (ab << 3) < ((c << 3) - c)
	}
	return (ab << 1) < c
}

gwp_stage_observe :: proc "contextless" (st: ^Gw_Series_Stage, x: u32, y_pm1: int) {
	if !st.lut.valid { return }
	gw.gw_lut6_observe(&st.lut, x, y_pm1)
	k := gw.gw_lut6_key(&st.lut, x)
	if st.cnt[k] < 65535 { st.cnt[k] += 1 }
}

gwp_stage_m1_add :: #force_inline proc "contextless" (st: ^Gw_Series_Stage, x: u32, y_pm1: int) {
	for i in 0 ..< gw.GW_D {
		st.m1[i] += i32(gwp_bit_pm1(x, i) * y_pm1)
	}
}

gwp_series_reset :: proc "contextless" (cs: ^Gw_Series_Cascade, n_stages: int, strict78: bool) {
	cs^ = {}
	cs.n_stages = u8(n_stages)
	cs.strict78 = strict78
}

// Train up to n_stages sequentially (zero raw-example buffer — streaming passes generated deterministically by caller).
gwp_series_fit_stage_m1 :: proc "contextless" (st: ^Gw_Series_Stage) {
	vars: [6]u8
	gw.gw_select_top6_support(&st.m1, nil, 0, 6, &vars)
	gw.gw_lut6_init_support(&st.lut, vars[:], 6)
}

gwp_series_predict :: proc "contextless" (cs: ^Gw_Series_Cascade, x: u32) -> (pred: int, escalated: bool) {
	n := int(cs.n_stages)
	for s in 0 ..< n {
		st := &cs.stages[s]
		if !st.lut.valid { continue }
		if s + 1 < n && gwp_stage_row_conflict(st, x, cs.strict78) {
			escalated = true
			continue
		}
		return gw.gw_lut6_eval_pm1(&st.lut, x), escalated
	}
	return 1, escalated
}

// Clean OOV_7var_skew211111 target: 2*s0 + s1 + s2 + s3 + s4 + s5 + s6 >= 0
gwp_target_oov7 :: #force_inline proc "contextless" (x: u32) -> int {
	sum := 2 * gwp_bit_pm1(x, 0) +
		gwp_bit_pm1(x, 1) + gwp_bit_pm1(x, 2) + gwp_bit_pm1(x, 3) +
		gwp_bit_pm1(x, 4) + gwp_bit_pm1(x, 5) + gwp_bit_pm1(x, 6)
	return 1 if sum >= 0 else -1
}

// Clean OOV_9var target: 4*s0 + 3*s1 + 2*s2 + 2*s3 + s4 + s5 + s6 + s7 + s8 >= 0
gwp_target_oov9 :: #force_inline proc "contextless" (x: u32) -> int {
	sum := 4 * gwp_bit_pm1(x, 0) + 3 * gwp_bit_pm1(x, 1) +
		2 * gwp_bit_pm1(x, 2) + 2 * gwp_bit_pm1(x, 3) +
		gwp_bit_pm1(x, 4) + gwp_bit_pm1(x, 5) + gwp_bit_pm1(x, 6) +
		gwp_bit_pm1(x, 7) + gwp_bit_pm1(x, 8)
	return 1 if sum >= 0 else -1
}

// Train & evaluate a conflict-gated series cascade on OOV_7var or OOV_9var with optional label noise (permille).
gwp_run_series_trial :: proc "contextless" (
	n_stages: int,
	strict78: bool,
	is_oov9: bool,
	noise_pm: u32,
	seed: u64,
	test_ticks: int,
) -> (acc_pm, esc_pm: u32, work: u64, aux_dig: u64) {
	cs: Gw_Series_Cascade
	gwp_series_reset(&cs, n_stages, strict78)

	TRAIN_M1 :: 4096
	TRAIN_LUT :: 8192
	// Stage-by-stage streaming training (each stage reads only fresh i.i.d. draws where all prior stages conflict!)
	for s in 0 ..< n_stages {
		st := &cs.stages[s]
		// Pass A: M1 ranking over samples that reach stage s
		rng_a := Gw_Rng{seed ~ (u64(s) * 0x1000_0001_b3)}
		seen := 0
		guard := 0
		for seen < TRAIN_M1 && guard < TRAIN_M1 * 64 {
			guard += 1
			x := u32(gwp_rng_next(&rng_a)) & 0x00FF_FFFF
			reach := true
			for p in 0 ..< s {
				if !gwp_stage_row_conflict(&cs.stages[p], x, strict78) { reach = false; break }
			}
			if !reach { continue }
			y := gwp_target_oov9(x) if is_oov9 else gwp_target_oov7(x)
			if noise_pm > 0 && gwp_rng_below(&rng_a, 1000) < noise_pm { y = -y }
			gwp_stage_m1_add(st, x, y)
			seen += 1
			work += 24
		}
		gwp_series_fit_stage_m1(st)
		// Pass B: Populate exact 64-entry LUT + sibling cnt[64]
		rng_b := Gw_Rng{seed ~ 0xBEEF_0000 ~ (u64(s) * 0x1000_0001_b3)}
		seen = 0
		guard = 0
		for seen < TRAIN_LUT && guard < TRAIN_LUT * 64 {
			guard += 1
			x := u32(gwp_rng_next(&rng_b)) & 0x00FF_FFFF
			reach := true
			for p in 0 ..< s {
				if !gwp_stage_row_conflict(&cs.stages[p], x, strict78) { reach = false; break }
			}
			if !reach { continue }
			y := gwp_target_oov9(x) if is_oov9 else gwp_target_oov7(x)
			if noise_pm > 0 && gwp_rng_below(&rng_b, 1000) < noise_pm { y = -y }
			gwp_stage_observe(st, x, y)
			seen += 1
			work += 2
		}
		st.trained = true
		aux_dig = gwp_absorb(aux_dig, u64(gw.gw_lut6_support_mask(&st.lut)))
	}

	// Clean held-out evaluation (test_ticks fresh draws)
	rng_t := Gw_Rng{seed ~ 0xFEED_FACE_2026_0001}
	ok_cnt: u64 = 0
	esc_cnt: u64 = 0
	for _ in 0 ..< test_ticks {
		x := u32(gwp_rng_next(&rng_t)) & 0x00FF_FFFF
		y := gwp_target_oov9(x) if is_oov9 else gwp_target_oov7(x)
		pred, esc := gwp_series_predict(&cs, x)
		if pred == y { ok_cnt += 1 }
		if esc { esc_cnt += 1 }
		work += u64(n_stages)
	}
	return gwp_permille(ok_cnt, u64(test_ticks)), gwp_permille(esc_cnt, u64(test_ticks)), work, aux_dig
}
