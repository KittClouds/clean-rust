package phantomwing_a002

import "core:mem"
import "core:testing"
import pw "../../phantomwing/src"

@(test)
test_pw3_mobius_and_autocorr_exact :: proc(t: ^testing.T) {
	rng := pw3_rng_seed(2026122601)
	for _ in 0 ..< 64 {
		y := pw3_rng_u64(&rng)
		m := pw3_rng_u64(&rng)
		// Mobius involution: M(M(y)) == y
		testing.expect_value(t, pw3_mobius6(pw3_mobius6(y)), y)
		// Exact Wiener-Khinchin autocorrelation vs direct O(N^2) sum
		ac, w: [64]i32
		pw3_autocorr64(y & m, m, &ac, &w)
		for a in 0 ..< 64 {
			direct: i32 = 0
			for x in 0 ..< 64 {
				xa := x ~ a
				if ((m >> u64(x)) & 1) != 0 && ((m >> u64(xa)) & 1) != 0 {
					yx := (y >> u64(x)) & 1
					yxa := (y >> u64(xa)) & 1
					direct += 1 if yx == yxa else -1
				}
			}
			testing.expect_value(t, ac[a], direct)
		}
	}
	// Canonical 6-var bent function ((a|b)^(c&d))^(e&f) has exact algebraic degree 2!
	a, b, c, d, e, f := PW3_PINS6[0], PW3_PINS6[1], PW3_PINS6[2], PW3_PINS6[3], PW3_PINS6[4], PW3_PINS6[5]
	bent := ((a | b) ~ (c & d)) ~ (e & f)
	deg, _ := pw3_anf_degree6(bent)
	testing.expect_value(t, deg, 2)
}

@(test)
test_pw3_rm2_cracks_bent_and_rejects_random :: proc(t: ^testing.T) {
	a, b, c, d, e, f := PW3_PINS6[0], PW3_PINS6[1], PW3_PINS6[2], PW3_PINS6[3], PW3_PINS6[4], PW3_PINS6[5]
	bent := ((a | b) ~ (c & d)) ~ (e & f)
	mask: u64 = 0xF7EF_BDEF_7BDF_BD7E // 48 dispersed observed bits (full rank 22!)
	tbl := new(PW3_Table64); defer free(tbl)
	out := pw3_compile_6wire(bent & mask, mask, tbl)
	testing.expect_value(t, out.tt, bent)
	testing.expect_value(t, out.err, 0)
	testing.expect_value(t, out.method, PW3_METHOD_RM2)

	// Random 64-bit function must NOT claim exact RM(2,6)
	rng := pw3_rng_seed(99991)
	bas6: [PW3_RM2_MAX_BAS]u64
	k6 := pw3_build_rm2_basis(PW3_PINS6[:], 6, ~u64(0), &bas6)
	false_rm2 := 0
	for _ in 0 ..< 64 {
		rnd := pw3_rng_u64(&rng)
		rm := pw3_solve_rm2(rnd & mask, mask, bas6[:k6], k6)
		if rm.exact_unique { false_rm2 += 1 }
	}
	testing.expect_value(t, false_rm2, 0)
}

@(test)
test_pw3_label_isolation_fuzz_2000 :: proc(t: ^testing.T) {
	rng := pw3_rng_seed(2026122602)
	tbl := new(PW3_Table64); defer free(tbl)
	a5, b5, c5, d5, e5 := PW3_PINS5[0], PW3_PINS5[1], PW3_PINS5[2], PW3_PINS5[3], PW3_PINS5[4]
	law5 := (b5 ~ (a5 & (b5 ~ c5))) | (d5 & e5)
	a6, b6, c6, d6, e6, f6 := PW3_PINS6[0], PW3_PINS6[1], PW3_PINS6[2], PW3_PINS6[3], PW3_PINS6[4], PW3_PINS6[5]
	law6 := (f6 & ((a6 | b6) ~ (c6 & d6))) | (~f6 & ((a6 | e6) & (b6 ~ c6)))

	for _ in 0 ..< 1000 {
		m5 := pw3_rng_u32(&rng)
		if m5 == 0xFFFF_FFFF { m5 &= ~u32(1) }
		n5 := pw3_rng_u32(&rng) & ~m5
		o1 := pw3_compile_5wire(law5 & m5, m5, tbl)
		o2 := pw3_compile_5wire((law5 & m5) | n5, m5, tbl)
		testing.expect_value(t, o1.tt, o2.tt)
		testing.expect_value(t, o1.bill, o2.bill)

		m6 := pw3_rng_u64(&rng)
		if m6 == ~u64(0) { m6 &= ~u64(1) }
		n6 := pw3_rng_u64(&rng) & ~m6
		p1 := pw3_compile_6wire(law6 & m6, m6, tbl)
		p2 := pw3_compile_6wire((law6 & m6) | n6, m6, tbl)
		testing.expect_value(t, p1.tt, p2.tt)
		testing.expect_value(t, p1.bill, p2.bill)
	}
}

@(test)
test_pw3_zero_warm_allocs_and_donor_size :: proc(t: ^testing.T) {
	testing.expect_value(t, pw3_donor_core_bytes(), u32(448))
	tbl := new(PW3_Table64); defer free(tbl)

	track: mem.Tracking_Allocator
	mem.tracking_allocator_init(&track, context.allocator)
	defer mem.tracking_allocator_destroy(&track)
	context.allocator = mem.tracking_allocator(&track)

	a5, b5, c5, d5, e5 := PW3_PINS5[0], PW3_PINS5[1], PW3_PINS5[2], PW3_PINS5[3], PW3_PINS5[4]
	law5 := ((a5 & b5) | (a5 & c5) | (b5 & c5)) & (d5 ~ e5)
	m5: u32 = 0x0FFF_FFF0
	a6, b6, c6, d6, e6, f6 := PW3_PINS6[0], PW3_PINS6[1], PW3_PINS6[2], PW3_PINS6[3], PW3_PINS6[4], PW3_PINS6[5]
	law6 := ((a6 | b6) ~ (c6 & d6)) ~ (e6 & f6)
	m6: u64 = 0xF7EF_BDEF_7BDF_BD7E

	base := track.total_allocation_count
	for _ in 0 ..< 250 {
		r5 := pw3_compile_5wire(law5 & m5, m5, tbl)
		r6 := pw3_compile_6wire(law6 & m6, m6, tbl)
		testing.expect_value(t, r5.err, 0)
		testing.expect_value(t, r6.err, 0)
	}
	testing.expect_value(t, track.total_allocation_count - base, 0)
	testing.expect_value(t, len(track.allocation_map), 0)
	testing.expect_value(t, len(track.bad_free_array), 0)
}

@(test)
test_pw3_autonomous_macro_mining_and_deception_guard :: proc(t: ^testing.T) {
	tbl := new(PW3_Table64); defer free(tbl)
	a, b, c, d, e, f := PW3_PINS6[0], PW3_PINS6[1], PW3_PINS6[2], PW3_PINS6[3], PW3_PINS6[4], PW3_PINS6[5]
	true_mux := (a & b) | (~a & c)

	miner: PW3_Macro_Miner
	pw3_miner_reset(&miner)
	bill: u64 = 0
	m: u64 = 0xF7EF_BDEF_7BDF_BD7E
	laws := [3]u64{
		true_mux ~ (d & e),
		true_mux & (d | f),
		true_mux | (e & f),
	}
	for lw in laws {
		pw3_wake_harvest_task(&miner, lw & m, m, tbl, &bill)
	}
	pw3_sleep_consolidate(&miner)
	found_mux := false
	for i in 0 ..< miner.n_bank {
		if miner.bank[i] == true_mux || miner.bank[i] == ~true_mux {
			found_mux = true
		}
	}
	testing.expect(t, found_mux, "autonomous wake-sleep miner failed to discover hidden MUX macro")

	// Deception guard must strictly abstain on shared_source & closed
	rng := pw3_rng_seed(777)
	out_s := pw3_arbitrate_pair_strict(0x1111_1111, 0x2222_2222, 0xFFFF_FFFF, 0x2222_2222, 4, pw.PW_WIT_SHARED_SOURCE, 2, &rng)
	testing.expect(t, out_s.abstained && !out_s.promoted, "shared_source must abstain")
	out_c := pw3_arbitrate_pair_strict(0x1111_1111, 0x2222_2222, 0xFFFF_FFFF, 0x2222_2222, 4, pw.PW_WIT_CLOSED, 2, &rng)
	testing.expect(t, out_c.abstained && !out_c.promoted, "closed must abstain")
}
