package phantomwing_a003

import "core:mem"
import "core:testing"
import pw "../../phantomwing/src"

@(test)
test_pw4_noisy1_bent_and_2pin_neg_guard :: proc(t: ^testing.T) {
	tbl := new(PW4_Table64); defer free(tbl)
	a, b, c, d, e, f := PW4_PINS6[0], PW4_PINS6[1], PW4_PINS6[2], PW4_PINS6[3], PW4_PINS6[4], PW4_PINS6[5]
	bent := ((a | b) ~ (c & d)) ~ (e & f)
	mask: u64 = 0xF7EF_BDEF_7BDF_BD7E // 48 dispersed bits
	// Poison 1 observed bit!
	poisoned := (bent & mask) ~ (u64(1) << 1)
	out := pw4_compile_6wire(poisoned, mask, tbl)
	testing.expect_value(t, out.tt, bent)
	testing.expect_value(t, out.method, PW4_METHOD_RM2_NOISY)

	// Unseen 2-pin negated compound guard: (~(e&f)) & ((a^b)|(c&d))
	neg2 := (~(e & f)) & ((a ~ b) | (c & d))
	out2 := pw4_compile_6wire(neg2 & mask, mask, tbl)
	testing.expect_value(t, out2.tt, neg2)
	testing.expect_value(t, out2.err, 0)
}

@(test)
test_pw4_label_isolation_fuzz_2000 :: proc(t: ^testing.T) {
	rng := pw4_rng_seed(2026122603)
	tbl := new(PW4_Table64); defer free(tbl)
	a5, b5, c5, d5, e5 := PW4_PINS5[0], PW4_PINS5[1], PW4_PINS5[2], PW4_PINS5[3], PW4_PINS5[4]
	law5 := ((a5 & b5) | (a5 & c5) | (b5 & c5)) & (d5 ~ e5)
	a6, b6, c6, d6, e6, f6 := PW4_PINS6[0], PW4_PINS6[1], PW4_PINS6[2], PW4_PINS6[3], PW4_PINS6[4], PW4_PINS6[5]
	law6 := (f6 & ((a6 | b6) ~ (c6 & d6))) | (~f6 & ((a6 | e6) & (b6 ~ c6)))

	for _ in 0 ..< 1000 {
		m5 := pw4_rng_u32(&rng)
		if m5 == 0xFFFF_FFFF { m5 &= ~u32(1) }
		n5 := pw4_rng_u32(&rng) & ~m5
		o1 := pw4_compile_5wire(law5 & m5, m5, tbl)
		o2 := pw4_compile_5wire((law5 & m5) | n5, m5, tbl)
		testing.expect_value(t, o1.tt, o2.tt)
		testing.expect_value(t, o1.bill, o2.bill)

		m6 := pw4_rng_u64(&rng)
		if m6 == ~u64(0) { m6 &= ~u64(1) }
		n6 := pw4_rng_u64(&rng) & ~m6
		p1 := pw4_compile_6wire(law6 & m6, m6, tbl)
		p2 := pw4_compile_6wire((law6 & m6) | n6, m6, tbl)
		testing.expect_value(t, p1.tt, p2.tt)
		testing.expect_value(t, p1.bill, p2.bill)
	}
}

@(test)
test_pw4_zero_warm_allocs_and_donor_size :: proc(t: ^testing.T) {
	testing.expect_value(t, pw4_donor_core_bytes(), u32(448))
	tbl := new(PW4_Table64); defer free(tbl)

	track: mem.Tracking_Allocator
	mem.tracking_allocator_init(&track, context.allocator)
	defer mem.tracking_allocator_destroy(&track)
	context.allocator = mem.tracking_allocator(&track)

	a5, b5, c5, d5, e5 := PW4_PINS5[0], PW4_PINS5[1], PW4_PINS5[2], PW4_PINS5[3], PW4_PINS5[4]
	law5 := ((a5 & b5) | (a5 & c5) | (b5 & c5)) & (d5 ~ e5)
	m5: u32 = 0xF7EF_BDEF
	a6, b6, c6, d6, e6, f6 := PW4_PINS6[0], PW4_PINS6[1], PW4_PINS6[2], PW4_PINS6[3], PW4_PINS6[4], PW4_PINS6[5]
	law6 := (f6 & ((a6 | b6) ~ (c6 & d6))) | (~f6 & ((a6 | e6) & (b6 ~ c6)))
	m6: u64 = 0xF7EF_BDEF_7BDF_BD7E

	base := track.total_allocation_count
	for _ in 0 ..< 250 {
		r5 := pw4_compile_5wire(law5 & m5, m5, tbl)
		r6 := pw4_compile_6wire(law6 & m6, m6, tbl)
		testing.expect_value(t, r5.err, 0)
		testing.expect_value(t, r6.err, 0)
	}
	testing.expect_value(t, track.total_allocation_count - base, 0)
	testing.expect_value(t, len(track.allocation_map), 0)
	testing.expect_value(t, len(track.bad_free_array), 0)
}

@(test)
test_pw4_phase_flip_and_twostage_retina :: proc(t: ^testing.T) {
	st: PW4_Stream_Stats
	for s in 0 ..< 8 {
		pw4_run_phase_and_lag_world(u64(4600000 + s), &st)
	}
	// Phase-invariant energy mask + 1-tick flip lock must crush 50% coin flip (>80%!)
	testing.expect(t, st.v4_phase_hits > st.cum_phase_hits + 250, "phase-invariant tracker failed to beat cumulative")

	// Deception guard strictly abstains
	rng := pw4_rng_seed(888)
	os_s := pw4_arbitrate_pair_sprt(0x1111_1111, 0x2222_2222, 0xFFFF_FFFF, 0x2222_2222, 4, pw.PW_WIT_SHARED_SOURCE, 2, &rng)
	testing.expect(t, os_s.abstained && !os_s.promoted, "shared_source must abstain")
}
