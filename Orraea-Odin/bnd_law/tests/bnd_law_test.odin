package bnd_law_test

import "core:mem"
import "core:testing"
import bl "../src"
import bc "../cold"

N_OBS :: 160

make_world :: proc(seed: u64) -> (xs0, xs1: [N_OBS]i32, ctxs: [N_OBS]u8, ia, ib: [N_OBS / 2]int, l0, l1, l2: bl.Law_Atom) {
	rng := bl.Rng{s = seed}
	for i in 0 ..< N_OBS {
		xs0[i] = bl.rng_range(&rng, -8, 8)
		xs1[i] = bl.rng_range(&rng, -8, 8)
		ctxs[i] = u8(bl.rng_below(&rng, 16))
	}
	for k in 0 ..< N_OBS / 2 { ia[k] = k * 2; ib[k] = k * 2 + 1 }
	l0 = bl.make_c0_law(0, 0, -9, 3, 4)
	l1 = bl.make_c0_law(0, 0, -9, -3, -2)
	l2 = bl.make_c2_law(0, 0b1011, 1, 0, 14)
	return
}

@(test)
test_abi_chain_and_cold_snapshot :: proc(t: ^testing.T) {
	testing.expect_value(t, size_of(bl.Law_Atom), 8)
	testing.expect_value(t, size_of(bl.Bnd_Atom), 8)
	testing.expect_value(t, size_of(bl.Bnd_Law_Receipt_64), 64)
	testing.expect_value(t, align_of(bl.Bnd_Law_Receipt_64), 64)

	led := bl.Ledger{root = bl.CHAIN_SEED}
	recs: [3]bl.Bnd_Law_Receipt_64
	recs[0] = {result_u64 = 1, organ = .BND_1LEVEL, status = .BOUNDARY_EXACT}
	bl.seal_receipt(&led, &recs[0])
	recs[1] = {result_u64 = 2, organ = .BND_TREE_2L, status = .TREE_2LEVEL_EXACT}
	bl.seal_receipt(&led, &recs[1])
	recs[2] = {result_u64 = 3, organ = .MARGIN_CAL, status = .BOUNDARY_EXACT}
	bl.seal_receipt(&led, &recs[2])

	buf := bc.encode_snapshot(recs[:])
	defer delete(buf)
	ok, nr, rt := bc.verify_snapshot_bytes(buf)
	testing.expect(t, ok && nr == 3 && rt == led.root)

	// Tamper 1 bit AND recompute SHA-256 -> receipt chain MUST still reject!
	buf[bc.HDR_BYTES + 4] ~= 0x01
	bc.recompute_digest(buf)
	ok_bad, _, _ := bc.verify_snapshot_bytes(buf)
	testing.expect(t, !ok_bad)
}

@(test)
test_bd_g1_all_six_grammars_and_cessation :: proc(t: ^testing.T) {
	xs0, xs1, ctxs, ia, ib, l0, l1, _ := make_world(20261224)
	bnds := [8]bl.Bnd_Atom{
		{grammar = bl.BND_B0_AXIS, p0 = 0, theta = 1},
		{grammar = bl.BND_B1_OBLIQUE, p0 = 1, p1 = 1, theta = 2},
		{grammar = bl.BND_B2_TEMPORAL, theta = 37},
		{grammar = bl.BND_B3_PARITY, p0 = 13, flag = 1},
		{grammar = bl.BND_B4_DIAMOND, p0 = 1, p1 = -1, theta = 5},
		{grammar = bl.BND_B5_CIRCLE, p0 = 0, p1 = 0, theta = 25},
		{grammar = bl.BND_B5_CIRCLE, p0 = 1, p1 = -2, theta = 20},
		{grammar = bl.BND_B4_DIAMOND, p0 = 0, p1 = 0, theta = 5, flag = 1},
	}
	ys: [N_OBS]i32; resid: [N_OBS]i32
	for gi in 0 ..< 8 {
		lb := bl.make_null_law() if gi == 7 else l1
		for i in 0 ..< N_OBS { ys[i] = bl.eval_partitioned(l0, lb, bnds[gi], i32(i), xs0[i], xs1[i], ctxs[i]) }
		dr := bl.discover_boundary_1level(l0, lb, xs0[:], xs1[:], ctxs[:], ys[:], ia[:], ib[:], true)
		testing.expect(t, dr.found)
		l1_rem: i64 = 0
		for i in 0 ..< N_OBS {
			e := ys[i] - bl.eval_partitioned(l0, lb, dr.bnd, i32(i), xs0[i], xs1[i], ctxs[i])
			resid[i] = e; l1_rem += i64(bl.iabs32(e))
		}
		testing.expect_value(t, l1_rem, i64(0))
		testing.expect_value(t, bl.verify_partition_conservation(l0, lb, dr.bnd, xs0[:], xs1[:], ctxs[:], ys[:], resid[:]), 0)
	}
}

@(test)
test_bd_g2_g3_noisy_and_margin :: proc(t: ^testing.T) {
	xs0, xs1, ctxs, ia, ib, l0, l1, _ := make_world(20261224)
	rng := bl.Rng{s = 0xBD20_0001}
	bt := bl.Bnd_Atom{grammar = bl.BND_B2_TEMPORAL, theta = 29}
	ys: [N_OBS]i32
	for i in 0 ..< N_OBS {
		nz := (i32(-40) if bl.rng_below(&rng, 2) == 0 else i32(40)) if bl.rng_below(&rng, 10) == 0 else bl.rng_range(&rng, -2, 2)
		ys[i] = bl.eval_partitioned(l0, l1, bt, i32(i), xs0[i], xs1[i], ctxs[i]) + nz
	}
	dt := bl.discover_boundary_1level(l0, l1, xs0[:], xs1[:], ctxs[:], ys[:], ia[:], ib[:], true)
	testing.expect(t, dt.found && dt.bnd.grammar == bl.BND_B2_TEMPORAL && bl.iabs32(dt.bnd.theta - 29) <= 1)

	ob := bl.Bnd_Atom{grammar = bl.BND_B1_OBLIQUE, p0 = 2, p1 = -1, theta = 3}
	for i in 0 ..< N_OBS {
		nz := (i32(-50) if bl.rng_below(&rng, 2) == 0 else i32(50)) if bl.rng_below(&rng, 10) == 0 else bl.rng_range(&rng, -2, 2)
		ys[i] = bl.eval_partitioned(l0, l1, ob, i32(i), xs0[i], xs1[i], ctxs[i]) + nz
	}
	dob := bl.discover_boundary_1level(l0, l1, xs0[:], xs1[:], ctxs[:], ys[:], ia[:], ib[:], true)
	testing.expect(t, dob.found && dob.bnd.grammar == bl.BND_B1_OBLIQUE && dob.bnd.p0 == 2 && dob.bnd.p1 == -1 && bl.iabs32(dob.bnd.theta - 3) <= 1)
}

@(test)
test_bd_g4_trees_and_g5_closed_loop :: proc(t: ^testing.T) {
	xs0, xs1, ctxs, ia, ib, l0, l1, l2 := make_world(20261224)
	laws3 := [3]bl.Law_Atom{l0, l1, l2}
	laws2 := [2]bl.Law_Atom{l0, l1}
	ys: [N_OBS]i32; resid: [N_OBS]i32

	// 3-way temporal
	for i in 0 ..< N_OBS { ys[i] = bl.eval_law(l0 if i < 45 else (l1 if i < 105 else l2), xs0[i], xs1[i], ctxs[i]) }
	r3 := bl.discover_boundary_tree_2level(laws3[:], xs0[:], xs1[:], ctxs[:], ys[:], ia[:], ib[:], 2, resid[:])
	testing.expect(t, r3.status == .TREE_2LEVEL_EXACT && r3.rem_l1 == 0)

	// Nested circle + oblique
	for i in 0 ..< N_OBS {
		if xs0[i] * xs0[i] + xs1[i] * xs1[i] > 36 { ys[i] = bl.eval_law(l2, xs0[i], xs1[i], ctxs[i]) }
		else { ys[i] = bl.eval_law(l0 if (xs0[i] + xs1[i] < 1) else l1, xs0[i], xs1[i], ctxs[i]) }
	}
	rn := bl.discover_boundary_tree_2level(laws3[:], xs0[:], xs1[:], ctxs[:], ys[:], ia[:], ib[:], 2, resid[:])
	testing.expect(t, rn.status == .TREE_2LEVEL_EXACT && rn.rem_l1 == 0)

	// 2D Sign-XOR
	for i in 0 ..< N_OBS { ys[i] = bl.eval_law(l1 if ((xs0[i] >= 0) != (xs1[i] >= 0)) else l0, xs0[i], xs1[i], ctxs[i]) }
	rx := bl.discover_boundary_tree_2level(laws2[:], xs0[:], xs1[:], ctxs[:], ys[:], ia[:], ib[:], 2, resid[:])
	testing.expect(t, rx.status == .TREE_2LEVEL_EXACT && rx.rem_l1 == 0)

	// Zero heap allocations across 10,000 hot calls
	track: mem.Tracking_Allocator
	mem.tracking_allocator_init(&track, context.allocator)
	defer mem.tracking_allocator_destroy(&track)
	b_ob := bl.Bnd_Atom{grammar = bl.BND_B1_OBLIQUE, p0 = 1, p1 = 1, theta = 2}
	acc: i64 = 0
	prev := context.allocator
	context.allocator = mem.tracking_allocator(&track)
	for k in 0 ..< 10000 { i := k & 127; acc += i64(bl.eval_boundary_signed_dist(b_ob, i32(i), xs0[i], xs1[i], ctxs[i])) }
	context.allocator = prev
	testing.expect_value(t, track.total_allocation_count, 0)
	_ = acc
}
