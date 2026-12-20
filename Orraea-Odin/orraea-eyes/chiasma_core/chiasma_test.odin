package chiasma_core

import "core:mem"
import "core:testing"

@(test)
test_sparse_transition_receipts_are_raw_bit_exact :: proc(t: ^testing.T) {
	before := [4]u32{0, 0x3f80_0000, 0x4000_0000, 0x4040_0000}
	after := [4]u32{0x8000_0000, 0x3f80_0000, 0x4040_0000, 0x4040_0000}
	edits := [2]Sparse_Edit{
		{index = 0, before = 0, after = 0x8000_0000},
		{index = 2, before = 0x4000_0000, after = 0x4040_0000},
	}
	receipt, err := certify_producer_receipt(before[:], after[:], edits[:])
	testing.expect_value(t, err, Transition_Error.None)
	testing.expect_value(t, receipt.mutation_count, u32(2))
	testing.expect(t, receipt.before_root != receipt.after_root && receipt.receipt_root != 0, "distinct transition roots")

	copy := before
	testing.expect_value(t, apply_sparse_in_place(copy[:], edits[:]), Transition_Error.None)
	testing.expect(t, copy == after, "sparse apply reproduces exact raw bits")

	scratch: [4]Sparse_Edit
	n, delta_err := read_only_slice_delta(before[:], after[:], scratch[:])
	testing.expect_value(t, delta_err, Transition_Error.None)
	testing.expect_value(t, n, 2)
	testing.expect(t, scratch[0] == edits[0] && scratch[1] == edits[1], "caller-owned sorted delta")
}

@(test)
test_five_frozen_malformed_transition_controls_refuse :: proc(t: ^testing.T) {
	before := [3]u32{0, 0x3f80_0000, 0x4000_0000}
	after := [3]u32{0x8000_0000, 0x3f80_0001, 0x4040_0000}
	good := [3]Sparse_Edit{
		{index = 0, before = 0, after = 0x8000_0000},
		{index = 1, before = 0x3f80_0000, after = 0x3f80_0001},
		{index = 2, before = 0x4000_0000, after = 0x4040_0000},
	}

	missing := good[:2]
	_, e0 := certify_producer_receipt(before[:], after[:], missing)
	duplicate := [4]Sparse_Edit{good[0], good[0], good[1], good[2]}
	_, e1 := certify_producer_receipt(before[:], after[:], duplicate[:])
	unsorted := [3]Sparse_Edit{good[1], good[0], good[2]}
	_, e2 := certify_producer_receipt(before[:], after[:], unsorted[:])
	nonfinite := [3]u32{0x7f80_0000, after[1], after[2]}
	_, e3 := certify_producer_receipt(before[:], nonfinite[:], good[:])
	stale := Motion_Stream{epoch = 12, anchor_epoch = 11}
	e4 := !motion_stream_is_current(stale)
	refused := [5]bool{e0 != .None, e1 != .None, e2 != .None, e3 != .None, e4}
	for value in refused {
		testing.expect(t, value, "frozen malformed/stale receipt control refusal")
	}
	wrong_before := good
	wrong_before[0].before = 0x8000_0000
	_, before_err := certify_producer_receipt(before[:], after[:], wrong_before[:])
	wrong_after := good
	wrong_after[1].after = 0x3f80_0002
	_, after_err := certify_producer_receipt(before[:], after[:], wrong_after[:])
	testing.expect(t, before_err != .None && after_err != .None, "wrong before/after payloads refuse")
}

@(test)
test_endpoint_factorization_requires_latent_anchor_and_contains_endpoints :: proc(t: ^testing.T) {
	_, missing_err := endpoint_factorized_interval(0, 0, 0, false, -1, 1, 1)
	testing.expect_value(t, missing_err, Motion_Error.Missing_Latent_Anchor)
	oscillation := [3]f64{0, 1, 0}
	path_allowance := abs(oscillation[1]-oscillation[0]) + abs(oscillation[2]-oscillation[1])
	endpoint, endpoint_err := endpoint_factorized_interval(oscillation[2], oscillation[0], 0, true, -1, 1, 1)
	testing.expect_value(t, path_allowance, 2.0)
	testing.expect(t, endpoint_err == .None && endpoint.lo == 0 && endpoint.hi == 0, "oscillating path retains zero live-endpoint bound")
	for a_now in -5 ..< 6 {
		for a_anchor in -5 ..< 6 {
			for b_anchor in -5 ..< 6 {
				for m in -3 ..< 4 {
					result, err := endpoint_factorized_interval(f64(a_now), f64(a_anchor), f64(b_anchor), true, -2, 3, f64(m))
					testing.expect_value(t, err, Motion_Error.None)
					for delta in -2 ..< 4 {
						direct := f64(a_now*m*(b_anchor+delta) - a_anchor*m*b_anchor)
						testing.expect(t, result.lo <= direct && direct <= result.hi, "endpoint factorization contains direct difference")
					}
				}
			}
		}
	}
}

@(test)
test_async_microzonotope_and_exhaustive_corners :: proc(t: ^testing.T) {
	z := Micro_Zonotope{center = 4.0, count = 4}
	z.generators[0] = 0.5
	z.generators[1] = -0.25
	z.generators[2] = 0.75
	z.generators[3] = -0.125
	lower, err := zonotope_gap_lower_batch4(z)
	testing.expect_value(t, err, Motion_Error.None)
	minimum := 1.0e100
	for mask in 0 ..< 16 {
		value := z.center
		for i in 0 ..< 4 {
			sign := -1.0
			if ((mask >> u64(i)) & 1) != 0 {
				sign = 1.0
			}
			value += sign * z.generators[i]
		}
		minimum = min(minimum, value)
	}
	testing.expect(t, lower <= minimum, "zonotope lower bound encloses every sign corner")

	radius, radius_err := asynchronous_shared_radius(-2, 3, -1, 1, 4, 7, 0.25, 0.5)
	testing.expect_value(t, radius_err, Motion_Error.None)
	expected := abs(-2.0)*(4-1) + abs(3.0-(-1.0))*(7-4) + 0.25 + 0.5
	testing.expect(t, radius >= expected, "asynchronous shared radius outward")

	coeff: [32]f64
	radii: [32]f64
	for i := 0; i < 32; i += 1 {
		coeff[i] = f64(i - 13) / 7.0
		radii[i] = f64((i % 5) + 1) / 9.0
	}
	box_radius, box_err := rectangular_support_radius(coeff[:], radii[:])
	testing.expect_value(t, box_err, Motion_Error.None)
	analytic := 0.0
	for i := 0; i < 32; i += 1 {
		analytic += abs(coeff[i]) * radii[i]
	}
	testing.expect(t, box_radius >= analytic, "32-generator extremal corner")
}

@(test)
test_farkas_union_and_corruption_controls :: proc(t: ^testing.T) {
	lo := [FARKAS_MAX_DIMENSIONS]i64{-5, -2, 0, 0}
	hi := [FARKAS_MAX_DIMENSIONS]i64{-4, 3, 0, 0}
	poly, empty_cert := box_cube_empty_certificate(lo, hi, 2)
	testing.expect_value(t, farkas_verify(poly, empty_cert), Farkas_Error.None)

	box_lo := [FARKAS_MAX_DIMENSIONS]i64{-2, -1, 0, 0}
	box_hi := [FARKAS_MAX_DIMENSIONS]i64{3, 2, 0, 0}
	box := box_polytope(box_lo, box_hi, 2)
	c := [FARKAS_MAX_DIMENSIONS]i64{2, -1, 0, 0}
	cert := box_support_certificate(box, c)
	testing.expect_value(t, farkas_verify(box, cert), Farkas_Error.None)

	bad := cert
	bad.multipliers[0] = -1
	testing.expect(t, farkas_verify(box, bad) != .None, "negative multiplier refused")
	bad = cert
	bad.objective[0] += 1
	testing.expect(t, farkas_verify(box, bad) != .None, "wrong support vector refused")
	bad = cert
	bad.bound -= 1
	testing.expect(t, farkas_verify(box, bad) != .None, "understated support bound refused")

	left_lo := [FARKAS_MAX_DIMENSIONS]i64{-5, 0, 0, 0}
	left_hi := [FARKAS_MAX_DIMENSIONS]i64{-4, 1, 0, 0}
	right_lo := [FARKAS_MAX_DIMENSIONS]i64{4, 0, 0, 0}
	right_hi := [FARKAS_MAX_DIMENSIONS]i64{5, 1, 0, 0}
	left_poly, left_cert := box_cube_empty_certificate(left_lo, left_hi, 2)
	right_poly, right_cert := box_cube_empty_certificate(right_lo, right_hi, 2)
	testing.expect_value(t, farkas_verify(left_poly, left_cert), Farkas_Error.None)
	testing.expect_value(t, farkas_verify(right_poly, right_cert), Farkas_Error.None)
	testing.expect(t, left_hi[0] < -1 && right_lo[0] > 1, "disjoint-hull negative control")
}

@(test)
test_two_sided_lens_fence_refuses_guarded_access :: proc(t: ^testing.T) {
	fence := Lens_Fence{guard_mask = 0b1010, collapsed_mask = 0b0100, authority_mark = 77}
	for bit in 0 ..< 64 {
		mask := u64(1) << u64(bit)
		if (mask & fence.guard_mask) != 0 {
			testing.expect(t, !lens_upstream_write_allowed(fence, mask, 77), "guarded upstream write refused")
		}
		if (mask & fence.collapsed_mask) != 0 {
			testing.expect(t, !lens_downstream_query_allowed(fence, mask, 77), "collapsed downstream query refused")
		}
	}
	testing.expect(t, lens_upstream_write_allowed(fence, 1, 77), "unprotected authorized write")
	testing.expect(t, !lens_downstream_query_allowed(fence, 1, 76), "wrong authority mark refused")
}

@(test)
test_e0_core_gate_executes_all_declared_controls :: proc(t: ^testing.T) {
	r := run_e0_core_gate()
	testing.expect_value(t, r.endpoint_cases, 58_310)
	testing.expect_value(t, r.endpoint_violations, 0)
	testing.expect(t, r.oscillation_exact && r.missing_anchor_refused && r.revoked_anchor_refused, "endpoint and anchor controls")
	testing.expect(t, r.fresh_suffix_zero, "fresh-anchor empty suffix contributes exactly zero")
	testing.expect(t, r.opposing_sensitivity_not_cancelled, "opposing sensitivities cannot cancel shared uncertainty")
	testing.expect(t, r.corner_cases >= 65_550 && r.corner_violations == 0, "exhaustive zonotope corners")
	testing.expect_value(t, r.boundary_violations, 0)
	testing.expect_value(t, r.farkas_valid, 1_024)
	testing.expect_value(t, r.corruptions, 1_280)
	testing.expect_value(t, r.corruptions_refused, 1_280)
	testing.expect(t, r.disjoint_hull_refused, "disjoint union hull control")
	testing.expect(t, r.lens_guard_cases == 32 && r.lens_guard_refused == 32, "guard fence refusals")
	testing.expect(t, r.lens_collapse_cases == 32 && r.lens_collapse_refused == 32, "collapsed fence refusals")
	testing.expect(t, r.pass, "all executable E0 core gates")
}

@(test)
test_warm_core_primitives_have_no_tracked_allocations :: proc(t: ^testing.T) {
	track: mem.Tracking_Allocator
	mem.tracking_allocator_init(&track, context.allocator)
	old_context := context
	context.allocator = mem.tracking_allocator(&track)
	before := [4]u32{0x3f80_0000, 0x4000_0000, 0x4040_0000, 0x4080_0000}
	after := [4]u32{0x3f80_0001, 0x4000_0000, 0x4040_0000, 0x4080_0000}
	edits := [1]Sparse_Edit{{index = 0, before = before[0], after = after[0]}}
	scratch: [4]Sparse_Edit
	z := Micro_Zonotope{center = 3.0, count = 4}
	z.generators[0] = 0.25
	z.generators[1] = -0.125
	z.generators[2] = 0.5
	z.generators[3] = -0.0625
	coefficients := [4]f64{0.5, -0.25, 0.125, -0.75}
	radii := [4]f64{0.25, 0.5, 0.125, 0.0625}
	lo := [FARKAS_MAX_DIMENSIONS]i64{-2, -1, 0, 0}
	hi := [FARKAS_MAX_DIMENSIONS]i64{2, 1, 0, 0}
	poly := box_polytope(lo, hi, 2)
	objective := [FARKAS_MAX_DIMENSIONS]i64{1, -1, 0, 0}
	cert := box_support_certificate(poly, objective)
	fence := Lens_Fence{guard_mask = 2, collapsed_mask = 4, authority_mark = 9}
	alloc_before := track.total_allocation_count
	for _ in 0 ..< 1000 {
		receipt, receipt_err := certify_producer_receipt(before[:], after[:], edits[:])
		working := before
		apply_err := apply_sparse_in_place(working[:], edits[:])
		delta_count, delta_err := read_only_slice_delta(before[:], after[:], scratch[:])
		_, interval_err := endpoint_factorized_interval(1, 0, 2, true, -0.25, 0.25, 0.5)
		_, support_err := rectangular_support_radius(coefficients[:], radii[:])
		_, bound_err := zonotope_gap_lower_batch4(z)
		_, radius_err := asynchronous_shared_radius(1, -0.5, 0.25, 1, 2, 3, 0.125, 0.25)
		if receipt_err != .None || receipt.mutation_count != 1 || apply_err != .None || delta_err != .None || delta_count != 1 ||
		   interval_err != .None || support_err != .None || bound_err != .None || radius_err != .None ||
		   farkas_verify(poly, cert) != .None || lens_upstream_write_allowed(fence, 2, 9) ||
		   lens_downstream_query_allowed(fence, 4, 9) {
			break
		}
	}
	alloc_after := track.total_allocation_count
	context = old_context
	testing.expect_value(t, alloc_after-alloc_before, i64(0))
	testing.expect_value(t, len(track.bad_free_array), 0)
	testing.expect_value(t, len(track.allocation_map), 0)
	mem.tracking_allocator_destroy(&track)
}

