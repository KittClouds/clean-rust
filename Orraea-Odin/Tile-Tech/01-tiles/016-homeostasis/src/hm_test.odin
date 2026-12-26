package homeostasis

import "core:testing"

@(test)
test_hm_rmsnorm_tiny_rescue_and_arbitrary_d :: proc(t: ^testing.T) {
	// D=256 tiny signal (values 1..3 in Q8.8): truncated MS destroys small sums!
	x: [256]i32; o_orig: [256]i32; o_def: [256]i32
	for i in 0 ..< 256 { x[i] = 2 if (i & 1) == 0 else -1 }
	hm_rmsnorm_truncated_orig(x[:], o_orig[:], 1)
	hm_rmsnorm_deferred(x[:], o_def[:], 1)
	// Exact true RMS(x) with eps=1: sqrt(mean(2.5) + 1) = sqrt(3.5) = 1.87083 => 2/1.87083 * 256 = 273.68 -> 274!
	// Truncated orig: ms = floor(640/256) = 2, denom = isqrt(2+1) = 1 -> 2*256/1 = 512 (238 ULP error!)
	diff_orig := o_orig[0] - 274; if diff_orig < 0 { diff_orig = -diff_orig }
	diff_def  := o_def[0]  - 274; if diff_def  < 0 { diff_def  = -diff_def  }
	testing.expect(t, diff_orig > 10, "original truncation exhibits large error on tiny signal")
	testing.expect(t, diff_def <= 1, "deferred-scale RMSNorm <= 1 ULP on tiny signal")

	// Odd power-of-2 D=128 exactness check (x = all 100 -> output == 256 exact!)
	x128: [128]i32; o128: [128]i32
	for i in 0 ..< 128 { x128[i] = 100 }
	hm_rmsnorm_deferred(x128[:], o128[:], 0)
	d128 := o128[0] - 256; if d128 < 0 { d128 = -d128 }
	testing.expect(t, d128 <= 1, "D=128 RMSNorm exact")

	// Zero vector safety
	xz: [64]i32; oz: [64]i32
	hm_rmsnorm_deferred(xz[:], oz[:], 0)
	testing.expect_value(t, oz[0], i32(0))
}

@(test)
test_hm_spatial_quota_temporal_corridors :: proc(t: ^testing.T) {
	gh, dh := hm_spatial_homeostasis_test()
	testing.expect_value(t, gh, u32(0))
	testing.expect_value(t, dh, u32(64))

	qs := hm_run_quota_bench(21, .QUOTA)
	testing.expect(t, qs.mse_x100 == 0 && qs.min_cnt == 24 && qs.max_cnt == 24 && qs.n_distinct == 384, "quota exact 24/24")

	eq_d, eq_dead, eq_stuck := hm_quota_equal_tie_counterexample()
	testing.expect(t, eq_d == 1 && eq_dead == 40 && eq_stuck == 24, "equal-tie obstruction preserved")

	bb := hm_run_temporal_ctrl(0)
	pi := hm_run_temporal_ctrl(1)
	rs := hm_run_temporal_ctrl(2)
	testing.expect(t, rs.final_err_bp <= 100 && rs.max_swing_bp < bb.max_swing_bp && rs.max_swing_bp < pi.max_swing_bp, "rescued temporal controller dominates bang-bang and unstable PI")

	cors := [2]Hm_Corridor_16{{rho_lo_bp = 50, rho_hi_bp = 200, role_id = 1}, {rho_lo_bp = 3000, rho_hi_bp = 5000, role_id = 0}}
	l_in, o_in := hm_corridor_loss([]u32{100, 4000}, cors[:])
	testing.expect(t, l_in == 0 && o_in == 0, "inside role corridor has zero loss")
}
