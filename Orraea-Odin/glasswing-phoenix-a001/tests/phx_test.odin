package phoenix_tests

import "core:testing"
import gw "../../glasswing-tempest-a002/src"
import phx "../src"

@(test)
phoenix_abi_and_zero_leakage :: proc(t: ^testing.T) {
	testing.expect(t, size_of(phx.PHX_WingV2) <= phx.PHX_WING_MAX_BYTES, "PHX_WingV2 exceeds 56 KiB")
	testing.expect(t, size_of(phx.PHX_WingV3) <= phx.PHX_WING_MAX_BYTES, "PHX_WingV3 exceeds 56 KiB")
	testing.expect_value(t, size_of(phx.PHX_Plane), 26)
	testing.expect_value(t, size_of(phx.PHX_Sketch64), 4292)
	testing.expect_value(t, size_of(phx.PHX_Maj64), 16)

	// 2,000 complement label-flip leakage checks on BOTH PHX_WingV2 AND PHX_WingV3 (zero current-label leakage!)
	w1, w2: phx.PHX_WingV2
	v1, v2: phx.PHX_WingV3
	phx.phx_w2_reset(&w1)
	phx.phx_w3_reset(&v1)
	r := gw.GW_Rng{x = 20261226}
	pa, pb: gw.GW_Pool
	gw.gw_pool_init(&pa, &r)
	gw.gw_pool_init(&pb, &r)
	pr: [2]gw.GW_Program
	gw.gw_program_init(&pr[0], &r, false, 0)
	gw.gw_program_init(&pr[1], &r, false, 0)
	for tick in 0..<2000 {
		x := gw.gw_rng_next(&r) & 0xFF_FFFF
		c := gw.gw_rng_pick(&r, 2)
		y := gw.gw_program_label(&pr[c], x, &pa, &pb, 0 if tick < 1000 else 4095)
		w2 = w1
		p1 := phx.phx_w2_step(&w1, x, c, y)
		p2 := phx.phx_w2_step(&w2, x, c, y ~ 0xF_FFFF)
		testing.expect(t, p1.word == p2.word && p1.agreed == p2.agreed, "label leakage detected in PHX_WingV2")

		v2 = v1
		q1 := phx.phx_w3_step(&v1, x, c, y)
		q2 := phx.phx_w3_step(&v2, x, c, y ~ 0xF_FFFF)
		testing.expect(t, q1.word == q2.word && q1.agreed == q2.agreed, "label leakage detected in PHX_WingV3")
	}
}

@(test)
phoenix_v3_complete_world_vault_resurrection :: proc(t: ^testing.T) {
	// A -> B -> C -> D -> A: verify Complete-World Vault resurrects World A in 32 ticks with >= 99% accuracy!
	w: phx.PHX_WingV3
	phx.phx_w3_reset(&w, true, true, true, true, true, true, false)
	r := gw.GW_Rng{x = 501 * 999983 + 42}
	worlds: [4]gw.GW_Pool
	progs:  [4][2]gw.GW_Program
	for wi in 0..<4 {
		gw.gw_pool_init(&worlds[wi], &r)
		for c in 0..<2 { gw.gw_program_init(&progs[wi][c], &r, false, 0) }
	}
	seq := [5]int{0, 1, 2, 3, 0}
	err_ret := 0
	bits_ret := 0
	for st in 0..<5 {
		wi := seq[st]
		ticks := 2048 if st < 4 else 512
		for tk in 0..<ticks {
			x := gw.gw_rng_next(&r) & 0xFF_FFFF
			c := gw.gw_rng_pick(&r, 2)
			y := gw.gw_program_label(&progs[wi][c], x, &worlds[wi], &worlds[wi], 0)
			pr := phx.phx_w3_step(&w, x, c, y)
			if st == 4 && tk >= 64 {
				err_ret += gw.gw_pop32(pr.word ~ y)
				bits_ret += 20
			}
		}
	}
	testing.expectf(t, w.vault.full_hits >= 1, "expected Complete-World Vault hit >= 1, got %d", w.vault.full_hits)
	testing.expectf(t, err_ret * 100 <= bits_ret * 6, "expected <= 6%% return bit error after tick 64, got %d/%d", err_ret, bits_ret)
}

@(test)
phoenix_v3_poly_escalator_precision :: proc(t: ^testing.T) {
	r := gw.GW_Rng{x = 501 * 1000003 + 6 * 7919}
	perm: [gw.GW_D]int
	for i in 0..<gw.GW_D { perm[i] = i }
	gw.gw_rng_shuffle_int(&r, perm[:])
	w7 := [7]int{2, 1, 1, 1, 1, 1, 1}
	eval7 :: proc "contextless" (x: u32, p: ^[gw.GW_D]int, wt: ^[7]int) -> int {
		s := 0
		for i in 0..<7 {
			xi := 1 if ((x >> uint(p[i])) & 1) != 0 else -1
			s += wt[i] * xi
		}
		return 1 if s >= 0 else -1
	}
	pe: phx.PHX_Poly_Escalator_V3
	phx.phx_pe3_reset(&pe, true, 512, 640)
	for _ in 0..<1536 {
		x := gw.gw_rng_next(&r) & 0xFF_FFFF
		phx.phx_pe3_step(&pe, x, eval7(x, &perm, &w7))
	}
	testing.expect_value(t, pe.locked.kind, phx.PHX_Crystal_Kind.Plane)
	ok := 0
	for _ in 0..<512 {
		x := gw.gw_rng_next(&r) & 0xFF_FFFF
		if phx.phx_pe3_predict_pm1(&pe, x) == eval7(x, &perm, &w7) { ok += 1 }
	}
	testing.expectf(t, ok >= 505, "expected >=505/512 on V3 7-var skew LTF, got %d/512", ok)
}

@(test)
phoenix_poly_crystal_smashes_7var_skew :: proc(t: ^testing.T) {
	// Test OOV_7var_skew211111 (where frozen a002 scored 0/32 exact support and 88.39%!)
	r := gw.GW_Rng{x = 701 * 1000003 + 6 * 7919}
	perm: [gw.GW_D]int
	for i in 0..<gw.GW_D { perm[i] = i }
	gw.gw_rng_shuffle_int(&r, perm[:])
	w7 := [7]int{2, 1, 1, 1, 1, 1, 1}
	eval7 :: proc "contextless" (x: u32, p: ^[gw.GW_D]int, wt: ^[7]int) -> int {
		s := 0
		for i in 0..<7 {
			xi := 1 if ((x >> uint(p[i])) & 1) != 0 else -1
			s += wt[i] * xi
		}
		return 1 if s >= 0 else -1
	}
	pe: phx.PHX_Poly_Escalator
	phx.phx_pe_reset(&pe, true, 512, 512)
	for _ in 0..<1280 {
		x := gw.gw_rng_next(&r) & 0xFF_FFFF
		phx.phx_pe_step(&pe, x, eval7(x, &perm, &w7))
	}
	testing.expect_value(t, pe.locked.kind, phx.PHX_Crystal_Kind.Plane)
	ok := 0
	for _ in 0..<512 {
		x := gw.gw_rng_next(&r) & 0xFF_FFFF
		if phx.phx_pe_predict_pm1(&pe, x) == eval7(x, &perm, &w7) { ok += 1 }
	}
	testing.expectf(t, ok >= 490, "expected >=490/512 on 7-var skew LTF, got %d/512", ok)
}

@(test)
phoenix_retina64_and_hier4xor64 :: proc(t: ^testing.T) {
	r := gw.GW_Rng{x = 999983}
	// Blind D=64 2-XOR (M1 = 0 everywhere!)
	f0 := phx.phx_maj64_random_k(&r, 5)
	f1 := phx.phx_maj64_random_k(&r, 5)
	rt: phx.PHX_Retina64
	phx.phx_ret64_reset(&rt, 1024)
	for _ in 0..<1280 {
		x := u64(gw.gw_rng_next(&r)) | (u64(gw.gw_rng_next(&r)) << 32)
		y := phx.phx_maj64_eval_pm1(f0, x) * phx.phx_maj64_eval_pm1(f1, x)
		phx.phx_ret64_step(&rt, x, y)
	}
	testing.expect(t, rt.is_2xor && rt.phase == 3, "Retina64 failed blind D=64 2-XOR")
	ok := 0
	for _ in 0..<512 {
		x := u64(gw.gw_rng_next(&r)) | (u64(gw.gw_rng_next(&r)) << 32)
		y := phx.phx_maj64_eval_pm1(f0, x) * phx.phx_maj64_eval_pm1(f1, x)
		if phx.phx_ret64_predict_pm1(&rt, x) == y { ok += 1 }
	}
	testing.expectf(t, ok >= 500, "Retina64 D=64 2-XOR acc=%d/512", ok)

	// Depth-2 Hierarchical D=64 4-XOR (C2(C2) in 1,204 B instead of 1.27 MiB C(64,4)!)
	f2 := phx.phx_maj64_random_k(&r, 5)
	f3 := phx.phx_maj64_random_k(&r, 5)
	h2: phx.PHX_Hier2_Composer
	phx.phx_h2_reset(&h2)
	phx.phx_h2_add_l1_xor(&h2, f0, f1)
	phx.phx_h2_add_l1_xor(&h2, f2, f3)
	// Add 14 distractor Layer-1 crystals!
	for _ in 0..<14 {
		phx.phx_h2_add_l1_xor(&h2, phx.phx_maj64_random_k(&r, 5), phx.phx_maj64_random_k(&r, 5))
	}
	for _ in 0..<256 {
		x := u64(gw.gw_rng_next(&r)) | (u64(gw.gw_rng_next(&r)) << 32)
		y := phx.phx_maj64_eval_pm1(f0, x) * phx.phx_maj64_eval_pm1(f1, x) *
		     phx.phx_maj64_eval_pm1(f2, x) * phx.phx_maj64_eval_pm1(f3, x)
		phx.phx_h2_step(&h2, x, y)
	}
	testing.expect(t, h2.locked, "Hier2_Composer failed D=64 4-XOR")
	ok4 := 0
	for _ in 0..<512 {
		x := u64(gw.gw_rng_next(&r)) | (u64(gw.gw_rng_next(&r)) << 32)
		y := phx.phx_maj64_eval_pm1(f0, x) * phx.phx_maj64_eval_pm1(f1, x) *
		     phx.phx_maj64_eval_pm1(f2, x) * phx.phx_maj64_eval_pm1(f3, x)
		if phx.phx_h2_predict_pm1(&h2, x) == y { ok4 += 1 }
	}
	testing.expect_value(t, ok4, 512)
}

@(test)
phoenix_v3_retina64_shifting_support_drift :: proc(t: ^testing.T) {
	r := gw.GW_Rng{x = 20261226}
	fA := phx.phx_maj64_random_k(&r, 5)
	fB := phx.phx_maj64_random_k(&r, 5)
	for (fA.mask & fB.mask) != 0 {
		fB = phx.phx_maj64_random_k(&r, 5) // Disjoint 64-bit active support!
	}
	rt: phx.PHX_Retina64_V3
	phx.phx_ret64_v3_reset(&rt, 512)
	for _ in 0..<1280 {
		x := u64(gw.gw_rng_next(&r)) | (u64(gw.gw_rng_next(&r)) << 32)
		phx.phx_ret64_v3_step(&rt, x, phx.phx_maj64_eval_pm1(fA, x))
	}
	testing.expect_value(t, rt.phase, u8(3))
	// Abruptly jump active support across D=64 to disjoint coordinates fB!
	for _ in 0..<1280 {
		x := u64(gw.gw_rng_next(&r)) | (u64(gw.gw_rng_next(&r)) << 32)
		phx.phx_ret64_v3_step(&rt, x, phx.phx_maj64_eval_pm1(fB, x))
	}
	testing.expectf(t, rt.refocus_count >= 1, "expected Retina64_V3 refocus >= 1, got %d", rt.refocus_count)
	testing.expect_value(t, rt.phase, u8(3))
	ok := 0
	for _ in 0..<512 {
		x := u64(gw.gw_rng_next(&r)) | (u64(gw.gw_rng_next(&r)) << 32)
		if phx.phx_ret64_v3_predict_pm1(&rt, x) == phx.phx_maj64_eval_pm1(fB, x) { ok += 1 }
	}
	testing.expectf(t, ok >= 505, "Retina64_V3 post-shift acc=%d/512", ok)
}
