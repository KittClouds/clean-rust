package zeta_tile_tests

import "core:mem"
import "core:testing"
import zt "../src"

Parity_Chi :: struct {
	n:    u64,
	neg:  u64,
	zero: u64,
}

PARITY_CHI_20 :: [20]Parity_Chi{
	{0, 0x0000000000000000, 0xffffffffffffffff},
	{1, 0x0000000000000000, 0x0000000000000000},
	{2, 0x3a91a9db4d23d55b, 0x0000000000000000},
	{3, 0x3da27857b3525b66, 0x0000000000000001},
	{5, 0xba62cc78b6aa74b5, 0x0000000000000002},
	{6, 0x0733d18cfe718e3c, 0x0000000000000001},
	{7, 0x90ed23dc25df18ba, 0x0000000000000004},
	{12, 0x3da27857b3525b66, 0x0000000000000001},
	{15, 0x87c0b42f05f82fd0, 0x0000000000000003},
	{21, 0xad4f5b8b968d43d8, 0x0000000000000005},
	{30, 0xbd511df448dbfa88, 0x0000000000000003},
	{35, 0x2a8fefa493756c09, 0x0000000000000006},
	{97, 0x477671cbe4268df6, 0x0000000000800000},
	{210, 0x2dbc3e286d04e230, 0x0000000000000007},
	{313, 0x1937e6a2694bfea6, 0x8000000000000000},
	{317, 0x018f3a15ac842973, 0x0000000000000000},
	{1009, 0x7667659244f9f2f8, 0x0000000000000000},
	{100489, 0x0000000000000000, 0x0000000000000000},
	{18480, 0x4137c9212b289cd0, 0x000000000000000f},
	{9239, 0x6a117b4c7111190d, 0x0000000000000000},
}

Parity_Val :: struct {
	n:        u64,
	exps:     [16]u8,
	cofactor: u64,
	sat:      u16,
	complete: bool,
}

PARITY_VAL_8 :: [8]Parity_Val{
	{1, {0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0}, 1, 0, true},
	{2, {1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0}, 1, 0, true},
	{12, {2, 1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0}, 1, 0, true},
	{18480, {4, 1, 1, 1, 1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0}, 1, 0, true},
	{9239, {0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0}, 9239, 0, false},
	{13188096, {10, 5, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1}, 1, 0, true},
	{9797, {0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0}, 9797, 0, false},
	{5000015, {0, 0, 1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0}, 1000003, 0, false},
}

@(test)
test_z01_character_parity_and_homomorphism :: proc(t: ^testing.T) {
	for pv in PARITY_CHI_20 {
		fp := zt.char_fp_compute(pv.n)
		testing.expect_value(t, fp.neg_mask, pv.neg)
		testing.expect_value(t, fp.zero_mask, pv.zero)
	}
	// Exact 4,000-pair multiplicative homomorphism check: a in [1..50], b in [1..80]
	for a: u64 = 1; a <= 50; a += 1 {
		fa := zt.char_fp_compute(a)
		for b: u64 = 1; b <= 80; b += 1 {
			fb := zt.char_fp_compute(b)
			fab := zt.char_fp_compute(a * b)
			mul := zt.char_fp_mul(fa, fb)
			testing.expect_value(t, mul.neg_mask, fab.neg_mask)
			testing.expect_value(t, mul.zero_mask, fab.zero_mask)
		}
	}
	// Adversarial 317^2 quadratic blind spot (200/200 identical)
	for x: u64 = 1; x <= 200; x += 1 {
		fx := zt.char_fp_compute(x)
		fy := zt.char_fp_compute(x * 317 * 317)
		testing.expect_value(t, fx.neg_mask, fy.neg_mask)
		testing.expect_value(t, fx.zero_mask, fy.zero_mask)
	}
}

@(test)
test_z02_valuation_parity_and_bounds :: proc(t: ^testing.T) {
	for pv in PARITY_VAL_8 {
		v := zt.val_vec_extract(pv.n)
		testing.expect_value(t, v.cofactor, pv.cofactor)
		testing.expect_value(t, v.sat_mask, pv.sat)
		testing.expect_value(t, zt.val_vec_is_complete(v), pv.complete)
		for i := 0; i < 16; i += 1 {
			testing.expect_value(t, v.exps[i], pv.exps[i])
		}
	}
	// 2,500-pair additive homomorphism check: a, b in [1..50]
	for a: u64 = 1; a <= 50; a += 1 {
		va := zt.val_vec_extract(a)
		for b: u64 = 1; b <= 50; b += 1 {
			vb := zt.val_vec_extract(b)
			vab := zt.val_vec_extract(a * b)
			vm, ok := zt.val_vec_mul(va, vb)
			testing.expect(t, ok, "cofactor multiply must not overflow for [1..50]^2")
			testing.expect(t, zt.val_vec_equal(vm, vab), "val_vec_mul must match val_vec_extract(a*b)")
		}
	}
	// u8 exponent saturation on 2^127 and cofactor multiply overflow guard
	v_big, sat, fits, _ := zt.val_vec_extract_u128_check(u128(1) << 127)
	testing.expect_value(t, v_big[0], u8(127))
	testing.expect_value(t, sat, u16(0))
	testing.expect(t, fits, "cofactor 1 must fit in u64")
	v_hi := zt.Val_Vec_32{exps = {200, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0}, cofactor = max(u64), sat_mask = 0}
	v_hi_b := zt.Val_Vec_32{exps = {100, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0}, cofactor = 2, sat_mask = 0}
	v_res, cok := zt.val_vec_mul(v_hi, v_hi_b)
	testing.expect(t, !cok, "cofactor overflow must return cok == false")
	testing.expect_value(t, v_res.exps[0], u8(255))
	testing.expect_value(t, v_res.sat_mask, u16(1))
	// Large semiprime 1000000007 * 1000000009 preserved in cofactor
	sp: u64 = 1000000007 * 1000000009
	vs := zt.val_vec_extract(sp)
	testing.expect_value(t, vs.cofactor, sp)
	testing.expect(t, !zt.val_vec_is_complete(vs), "semiprime must not claim complete factorization")
}

@(test)
test_z03_fiber_minimax_parity :: proc(t: ^testing.T) {
	// dense_1_to_64 mixed adaptive minimax: 100% unique, sum=272 (mean 4.250), max=6
	entries: [64]zt.Fiber_Entry
	for i := 0; i < 64; i += 1 {
		entries[i] = zt.fiber_entry_build(u64(i + 1))
	}
	tot_q := 0
	max_q := 0
	for ti := 0; ti < 64; ti += 1 {
		q, rem := zt.fiber_reconstruct_minimax(entries[:], ti, .Mixed)
		testing.expect_value(t, rem, 1)
		tot_q += q
		if q > max_q {
			max_q = q
		}
	}
	testing.expect_value(t, tot_q, 272)
	testing.expect_value(t, max_q, 6)

	// smooth_2_3_5 (36 elements): chi_only leaves all 36 unresolved; mixed minimax hits 3.000 mean (sum=108)
	sm: [36]zt.Fiber_Entry
	idx := 0
	p2: u64 = 1
	for a := 0; a < 4; a += 1 {
		p3: u64 = 1
		for b := 0; b < 3; b += 1 {
			p5: u64 = 1
			for c := 0; c < 3; c += 1 {
				sm[idx] = zt.fiber_entry_build(p2 * p3 * p5)
				idx += 1
				p5 *= 5
			}
			p3 *= 3
		}
		p2 *= 2
	}
	sm_q := 0
	for ti := 0; ti < 36; ti += 1 {
		q, rem := zt.fiber_reconstruct_minimax(sm[:], ti, .Mixed)
		testing.expect_value(t, rem, 1)
		sm_q += q
		_, rem_chi := zt.fiber_reconstruct_minimax(sm[:], ti, .Chi_Only)
		testing.expect(t, rem_chi > 1, "chi_only must fail to uniquely resolve smooth_2_3_5")
	}
	testing.expect_value(t, sm_q, 108)

	// Adversarial cofactor separation on (2, 2 * 317^2)
	e2 := zt.fiber_entry_build(2)
	e2a := zt.fiber_entry_build(2 * 317 * 317)
	testing.expect(t, zt.fiber_cofactor_distinguishes(e2, e2a), "cofactor must distinguish quadratic alias")
}

@(test)
test_z05_exterior_and_overflow_guard :: proc(t: ^testing.T) {
	m1: [6][6]i128
	m1[0][0] = 2; m1[0][1] = 3; m1[0][2] = 1
	m1[1][0] = 1; m1[1][1] = 4; m1[1][2] = 2
	m1[2][0] = 5; m1[2][1] = 1; m1[2][2] = 3
	b1 := zt.bareiss_det_i128(m1, 3)
	testing.expect(t, b1.ok && !b1.overflow, "m1 must succeed")
	testing.expect_value(t, b1.det, i128(22))
	testing.expect_value(t, zt.gf2_rank_mat(m1, 3, 3), u8(2))

	m2: [6][6]i128
	m2[0][0] = 1; m2[0][1] = 2; m2[0][2] = 3
	m2[1][0] = 4; m2[1][1] = 5; m2[1][2] = 6
	m2[2][0] = 7; m2[2][1] = 8; m2[2][2] = 9
	b2 := zt.bareiss_det_i128(m2, 3)
	testing.expect(t, b2.ok && !b2.overflow, "m2 must succeed")
	testing.expect_value(t, b2.det, i128(0))
	testing.expect_value(t, zt.gf2_rank_mat(m2, 3, 3), u8(2))

	m3: [6][6]i128
	m3[0][0] = 3; m3[0][1] = -2; m3[0][2] = 1; m3[0][3] = 4
	m3[1][0] = 1; m3[1][1] = 0; m3[1][2] = 2; m3[1][3] = -1
	m3[2][0] = -2; m3[2][1] = 5; m3[2][2] = 1; m3[2][3] = 3
	m3[3][0] = 4; m3[3][1] = 1; m3[3][2] = -3; m3[3][3] = 2
	b3 := zt.bareiss_det_i128(m3, 4)
	testing.expect(t, b3.ok && !b3.overflow, "m3 must succeed")
	testing.expect_value(t, b3.det, i128(357))
	testing.expect_value(t, zt.gf2_rank_mat(m3, 4, 4), u8(4))

	// Adversarial GF(2) false rank zero on diag(2, 2)
	mgf: [6][6]i128
	mgf[0][0] = 2; mgf[1][1] = 2
	bgf := zt.bareiss_det_i128(mgf, 2)
	testing.expect(t, bgf.ok && bgf.det == 4, "diag(2,2) true det is 4")
	testing.expect_value(t, zt.gf2_rank_mat(mgf, 2, 2), u8(0))

	// Genuine i128 overflow guard: diag(10^11, 10^11, 10^11, 10^11) -> det = 10^44 > 2^127
	mov: [6][6]i128
	v11: i128 = 100_000_000_000
	mov[0][0] = v11; mov[1][1] = v11; mov[2][2] = v11; mov[3][3] = v11
	bov := zt.bareiss_det_i128(mov, 4)
	testing.expect(t, !bov.ok && bov.overflow, "diag(10^11 x 4) must trigger i128 overflow guard")

	// Exact wedge^2 Plucker novelty + p-adic minor valuation
	u := [4]i128{1, 2, 3, 5}
	vr := [4]i128{2, 4, 6, 10}
	vn := [4]i128{1, 3, 7, 11}
	vm := [4]i128{1, 2, 3, 5 + 97}
	wr, okr := zt.wedge2_d4(u, vr)
	wn, okn := zt.wedge2_d4(u, vn)
	wm, okm := zt.wedge2_d4(u, vm)
	testing.expect(t, okr && okn && okm, "wedge2 must succeed")
	testing.expect(t, zt.wedge2_is_zero(wr), "2u must have zero wedge2")
	testing.expect_value(t, wn, [6]i128{1, 4, 6, 5, 7, -2})
	testing.expect_value(t, zt.wedge2_max_abs(wn), u128(7))
	testing.expect_value(t, wm, [6]i128{0, 0, 97, 0, 194, 291})
	testing.expect_value(t, zt.wedge2_vp_max_minor(wm, 97), i16(1))
	testing.expect_value(t, zt.wedge2_vp_max_minor(wr, 97), i16(-1))
}

@(test)
test_zero_warm_allocs_and_receipt_layout :: proc(t: ^testing.T) {
	track: mem.Tracking_Allocator
	mem.tracking_allocator_init(&track, context.allocator)
	defer mem.tracking_allocator_destroy(&track)
	orig := context.allocator
	context.allocator = mem.tracking_allocator(&track)
	defer {
		context.allocator = orig
	}

	m3: [6][6]i128
	m3[0][0] = 3; m3[0][1] = -2; m3[0][2] = 1; m3[0][3] = 4
	m3[1][0] = 1; m3[1][1] = 0; m3[1][2] = 2; m3[1][3] = -1
	m3[2][0] = -2; m3[2][1] = 5; m3[2][2] = 1; m3[2][3] = 3
	m3[3][0] = 4; m3[3][1] = 1; m3[3][2] = -3; m3[3][3] = 2
	u := [4]i128{1, 2, 3, 5}
	vm := [4]i128{1, 2, 3, 102}

	acc := zt.char_fp_compute(1)
	for i: u64 = 1; i <= 10000; i += 1 {
		fp := zt.char_fp_compute(i)
		acc = zt.char_fp_mul(acc, fp)
		vv := zt.val_vec_extract(i)
		_, _ = zt.val_vec_mul(vv, vv)
		if (i & 63) == 0 {
			br := zt.bareiss_det_i128(m3, 4)
			wm, _ := zt.wedge2_d4(u, vm)
			_ = zt.pack_zeta_receipt(acc, vv, zt.gf2_rank_mat(m3, 4, 4), br, zt.wedge2_max_abs(wm), zt.wedge2_vp_max_minor(wm, 97), false)
		}
	}
	testing.expect_value(t, len(track.allocation_map), 0)
	testing.expect_value(t, len(track.bad_free_array), 0)
	testing.expect_value(t, track.total_allocation_count, 0)
}
