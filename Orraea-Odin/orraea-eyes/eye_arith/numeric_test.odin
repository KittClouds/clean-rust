package eye_arith

import "core:mem"
import "core:testing"

@(test)
test_fixed_640_rounds_binary32_ties_to_even :: proc(t: ^testing.T) {
	q := [2]u32{0x3f80_0000, 0x3380_0000} // 1 + half of one binary32 ULP
	x := [2]u32{0x3f80_0000, 0x3f80_0000}
	score, err := dot_f32_bits(q[:], x[:])
	testing.expect_value(t, err, Arithmetic_Error.None)
	testing.expect_value(t, round_to_f32_bits(score), u32(0x3f80_0000))
	hex := fixed_hex(score)
	testing.expect_value(t, len(hex), 160)
	delete(hex)

	q_odd := [2]u32{0x3f80_0001, 0x3380_0000}
	odd, odd_err := dot_f32_bits(q_odd[:], x[:])
	testing.expect_value(t, odd_err, Arithmetic_Error.None)
	testing.expect_value(t, round_to_f32_bits(odd), u32(0x3f80_0002))
}

@(test)
test_fixed_640_handles_subnormal_sign_and_overflow :: proc(t: ^testing.T) {
	q := [1]u32{1}
	one := [1]u32{0x3f80_0000}
	sub, err := dot_f32_bits(q[:], one[:])
	testing.expect_value(t, err, Arithmetic_Error.None)
	testing.expect_value(t, round_to_f32_bits(sub), u32(1))

	neg_q := [1]u32{0x8000_0001}
	neg, neg_err := dot_f32_bits(neg_q[:], one[:])
	testing.expect_value(t, neg_err, Arithmetic_Error.None)
	testing.expect_value(t, round_to_f32_bits(neg), u32(0x8000_0001))

	max := [1]u32{0x7f7f_ffff}
	two := [1]u32{0x4000_0000}
	over, over_err := dot_f32_bits(max[:], two[:])
	testing.expect_value(t, over_err, Arithmetic_Error.None)
	testing.expect_value(t, round_to_f32_bits(over), u32(0x7f80_0000))

	bad := [1]u32{0x7fc0_0001}
	_, bad_err := dot_f32_bits(bad[:], one[:])
	testing.expect_value(t, bad_err, Arithmetic_Error.Non_Finite_Input)
}

@(test)
test_f64_next_and_simd_product_enclosures :: proc(t: ^testing.T) {
	up0 := f64_next_up(0.0)
	down0 := f64_next_down(0.0)
	testing.expect_value(t, transmute(u64)up0, u64(1))
	testing.expect_value(t, transmute(u64)down0, u64(0x8000_0000_0000_0001))

	as := [?]f64{-17.25, -0.125, 0.1, 1.0, 9.75}
	bs := [?]f64{-3.5, -0.25, 0.3, 2.0}
	for a in as {
		for b in bs {
			p := product_interval(a, b)
			exact_rounded := a * b
			testing.expect(t, p.lo <= exact_rounded && exact_rounded <= p.hi, "product enclosure")
		}
	}
	tiny := transmute(f64)u64(1)
	half_subnormal := product_interval(tiny, 0.5)
	testing.expect(t, interval_valid(half_subnormal) && half_subnormal.lo < 0 && half_subnormal.hi >= tiny, "underflowing product remains enclosed")
	max_f64 := transmute(f64)u64(0x7fef_ffff_ffff_ffff)
	overflow_interval := product_interval(max_f64, 2.0)
	testing.expect(t, !interval_valid(overflow_interval), "overflowed product is invalid and fail-closed")

	dot := simd_dot4_f64([4]f64{1, 2, 3, 4}, [4]f64{1, 2, 3, 4})
	testing.expect_value(t, dot, 30.0)
	testing.expect(t, strict_rn32_order_guard(Interval_F64{4.0, 4.0}, Interval_F64{1.0, 1.0}), "strict order")
	testing.expect(t, !strict_rn32_order_guard(Interval_F64{1.0, 1.0}, Interval_F64{1.0, 1.0}), "tie is not strict")
	one_ulp := f64(transmute(f32)u32(0x3f80_0001))
	two_ulp := f64(transmute(f32)u32(0x3f80_0002))
	testing.expect(t, !strict_rn32_order_guard(Interval_F64{one_ulp, one_ulp}, Interval_F64{1.0, 1.0}), "one binary32 ulp is not strict")
	testing.expect(t, strict_rn32_order_guard(Interval_F64{two_ulp, two_ulp}, Interval_F64{1.0, 1.0}), "two binary32 ulps clear strict guard")
	min_f32_sub := f64(transmute(f32)u32(1))
	testing.expect(t, !strict_rn32_order_guard(Interval_F64{min_f32_sub, min_f32_sub}, Interval_F64{0, 0}), "one subnormal ulp is not strict")
	testing.expect(t, strict_rn32_order_guard(Interval_F64{min_f32_sub*2, min_f32_sub*2}, Interval_F64{0, 0}), "two subnormal ulps clear strict guard")
}

@(test)
test_exact_hot_path_has_no_tracked_allocations :: proc(t: ^testing.T) {
	track: mem.Tracking_Allocator
	mem.tracking_allocator_init(&track, context.allocator)
	old_context := context
	context.allocator = mem.tracking_allocator(&track)
	q := [4]u32{0x3f80_0000, 0x4000_0000, 0x4040_0000, 0x4080_0000}
	x := [4]u32{0x3f80_0000, 0x4000_0000, 0x4040_0000, 0x4080_0000}
	before := track.total_allocation_count
	for _ in 0 ..< 1000 {
		score, err := dot_f32_bits(q[:], x[:])
		if err != .None || round_to_f32_bits(score) != 0x41f0_0000 {
			break
		}
	}
	after := track.total_allocation_count
	context = old_context
	testing.expect_value(t, after-before, i64(0))
	testing.expect_value(t, len(track.bad_free_array), 0)
	testing.expect_value(t, len(track.allocation_map), 0)
	mem.tracking_allocator_destroy(&track)
}

