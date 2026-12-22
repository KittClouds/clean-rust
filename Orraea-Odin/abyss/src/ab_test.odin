package abyss

import "core:mem"
import "core:testing"

@(test)
test_ab_abi_and_first_stone :: proc(t: ^testing.T) {
	testing.expect_value(t, size_of(Format_Discovery_32), 32)
	testing.expect_value(t, align_of(Format_Discovery_32), 32)
	testing.expect_value(t, size_of(Conjecture_Q_32), 32)
	testing.expect_value(t, align_of(Conjecture_Q_32), 32)
	testing.expect_value(t, size_of(Lightning_Conjecture_16), 16)
	testing.expect_value(t, align_of(Lightning_Conjecture_16), 16)
	testing.expect(t, size_of(Abyss_Core_State) <= 32768, "core <= 32 KiB")

	r1 := ab1_run_all()
	testing.expect(t, r1.exact_6_of_6, "6/6 formats exact")
	testing.expect(t, r1.bf16_gt_fp16_bias, "BF16 biased bits > FP16")
	testing.expect(t, r1.container_trap_ok, "W0/W1/W3 all return k*=2")
	testing.expect(t, r1.order_key_ok, "bf16_order_key monotonic")
	testing.expect(t, r1.raw_u16_sort_wrong, "raw u16 sort fails negative")
	testing.expect(t, r1.neg_zero_canon_ok, "-0.0 canon to (0,0,0)")
	testing.expect_value(t, r1.holdout_exact_cnt, 36)
}

@(test)
test_ab2_philosopher_ab3_lightning_ab4_shape :: proc(t: ^testing.T) {
	r2 := ab2_run_all()
	testing.expect(t, r2.m_tiny_e115 > 0, "dynamic i128 > 0 at e1=e2=115")
	testing.expect_value(t, r2.b1_old_w2w1_dist, i128(0))
	testing.expect(t, r2.b1_homog_i4_dist > 0, "I4_HomogM catches b1 scramble")
	testing.expect(t, r2.all_4_tiers_exact, "all 4 tiers GL/PS/PD+/P-Only exact")
	testing.expect(t, r2.w4_monotone_ok, "W4 monotone & I1/I2 checks")

	r3 := ab3_run_all()
	testing.expect(t, r3.all_ok, "W5 5-clause gate all OK")
	testing.expect_value(t, r3.pow2_lora.verdict, Pair_Verdict.Verified)
	testing.expect_value(t, r3.nonpow2_lora.verdict, Pair_Verdict.Verified)
	testing.expect_value(t, r3.annihilator.verdict, Pair_Verdict.Degenerate_Annihilator)
	testing.expect_value(t, r3.distractor.verdict, Pair_Verdict.Vacuous_Untouched)
	testing.expect(t, r3.savings_pct_x10 >= 750, ">= 75% savings")

	r4 := ab4_run_all()
	testing.expect(t, r4.exact_ok, "exact (16x8, 4x16) + 16/16 pairing")
}

@(test)
test_ab_zero_warm_alloc :: proc(t: ^testing.T) {
	track: mem.Tracking_Allocator
	mem.tracking_allocator_init(&track, context.allocator)
	defer mem.tracking_allocator_destroy(&track)
	orig := context.allocator
	context.allocator = mem.tracking_allocator(&track)
	defer { context.allocator = orig }

	c0 := track.total_allocation_count
	b0 := track.total_memory_allocated
	sink: u64 = 0
	for _ in 0..<256 {
		r1 := ab1_run_all()
		r4 := ab4_run_all()
		sink += u64(r1.holdout_exact_cnt) + u64(r4.paired_ok_cnt)
	}
	testing.expect(t, sink > 0, "sink alive")
	testing.expect_value(t, track.total_allocation_count - c0, i64(0))
	testing.expect_value(t, track.total_memory_allocated - b0, i64(0))
	testing.expect_value(t, len(track.bad_free_array), 0)
}
