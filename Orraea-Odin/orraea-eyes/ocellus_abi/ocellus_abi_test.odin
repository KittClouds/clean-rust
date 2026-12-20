package ocellus_abi

import "core:mem"
import "core:testing"

@(test)
test_ocellus_abi_layout :: proc(t: ^testing.T) {
	testing.expect_value(t, size_of(Ocellus_Receipt), 64)
	testing.expect_value(t, align_of(Ocellus_Receipt), 64)
	testing.expect_value(t, offset_of(Ocellus_Receipt, subject_a), 0)
	testing.expect_value(t, offset_of(Ocellus_Receipt, subject_b), 8)
	testing.expect_value(t, offset_of(Ocellus_Receipt, bound_lo), 16)
	testing.expect_value(t, offset_of(Ocellus_Receipt, bound_hi), 24)
	testing.expect_value(t, offset_of(Ocellus_Receipt, available_epoch), 32)
	testing.expect_value(t, offset_of(Ocellus_Receipt, origin_and_witness), 40)
	testing.expect_value(t, offset_of(Ocellus_Receipt, probe_cost), 48)
	testing.expect_value(t, offset_of(Ocellus_Receipt, consult_mask), 52)
	testing.expect_value(t, offset_of(Ocellus_Receipt, ocellus), 56)
	testing.expect_value(t, offset_of(Ocellus_Receipt, belnap), 57)
	testing.expect_value(t, offset_of(Ocellus_Receipt, identity), 58)
	testing.expect_value(t, offset_of(Ocellus_Receipt, gear), 59)
	testing.expect_value(t, offset_of(Ocellus_Receipt, flags), 60)
}

@(test)
test_belnap_four_valued_lattice :: proc(t: ^testing.T) {
	vals := [4]Belnap_Val{.Neither, .True, .False, .Contested}
	// Identity, idempotence, commutativity
	for a in vals {
		testing.expect_value(t, belnap_join(.Neither, a), a)
		testing.expect_value(t, belnap_join(a, .Neither), a)
		testing.expect_value(t, belnap_join(a, a), a)
		testing.expect_value(t, belnap_join(.Contested, a), .Contested)
		for b in vals {
			testing.expect_value(t, belnap_join(a, b), belnap_join(b, a))
			for c in vals {
				testing.expect_value(t, belnap_join(belnap_join(a, b), c), belnap_join(a, belnap_join(b, c)))
			}
		}
	}
	// Contradiction never averaged into Neither or True or False
	testing.expect_value(t, belnap_join(.True, .False), .Contested)
}

@(test)
test_nb2_g1_handle_permutation_and_epoch_reuse :: proc(t: ^testing.T) {
	// Deterministic LCG permutation over S_256
	make_perm :: proc(seed: u64) -> [256]u8 {
		p: [256]u8
		for i in 0 ..< 256 {
			p[i] = u8(i)
		}
		state := seed
		for i := 255; i > 0; i -= 1 {
			state = state * 6364136223846793005 + 1442695040888963407
			j := int((state >> 33) % u64(i + 1))
			p[i], p[j] = p[j], p[i]
		}
		return p
	}

	p1 := make_perm(0x1234_5678_9ABC_DEF0)
	p2 := make_perm(0xFEDC_BA98_7654_3210)
	epoch_offset :: u64(4096)

	causal := Causal_Stamp{source_epoch = 10, available_epoch = 12, origin_root = 0xAA55}
	action := Probe_Action{probe_cost = 7, is_perturbing = false, consult_region_r = 0x0F}

	// Test equal-score tie, overlapping unresolved, and witnessed distinct pairs across all 256 handles.
	for i in 0 ..< 256 {
		a0 := u64(i)
		b0 := u64((i + 13) % 256)
		a1 := u64(p1[i])
		b1 := u64(p1[(i + 13) % 256])
		a2 := u64(p2[i]) + epoch_offset
		b2 := u64(p2[(i + 13) % 256]) + epoch_offset

		// Exact tie: must remain Confirmed_Tie regardless of handle order/permutation.
		r0, ok0 := ocellus_compare_pair_epistemic(.Folded_Motion, a0, 1.5, 1.5, b0, 1.5, 1.5, causal, 0, action)
		r1, ok1 := ocellus_compare_pair_epistemic(.Folded_Motion, a1, 1.5, 1.5, b1, 1.5, 1.5, causal, 0, action)
		r2, ok2 := ocellus_compare_pair_epistemic(.Folded_Motion, a2, 1.5, 1.5, b2, 1.5, 1.5, causal, 0, action)
		testing.expect(t, ok0 && ok1 && ok2)
		testing.expect_value(t, r0.identity, .Confirmed_Tie)
		testing.expect_value(t, r0.belnap, .True)
		testing.expect(t, (r0.flags & OCELLUS_FLAG_EXACT_ZERO) != 0)
		testing.expect(t, ocellus_epistemic_equal(r0, r1))
		testing.expect(t, ocellus_epistemic_equal(r1, r2))

		// Explicit Delivery Layer is separate from Eye verdict.
		_, refused := delivery_break_tie(r0, .Refuse_Ambiguous)
		testing.expect(t, !refused)
		winner, picked := delivery_break_tie(r0, .Lower_Handle_First)
		testing.expect(t, picked)
		testing.expect_value(t, winner, min(a0, b0))

		// Witnessed distinct separation.
		wit := u64(0xCAFE_BABE_0000_0001)
		d0, dok0 := ocellus_compare_pair_epistemic(.Physical_Page, a0, 0.0, 1.0, b0, 2.0, 3.0, causal, wit, action)
		d1, dok1 := ocellus_compare_pair_epistemic(.Physical_Page, a1, 0.0, 1.0, b1, 2.0, 3.0, causal, wit, action)
		d2, dok2 := ocellus_compare_pair_epistemic(.Physical_Page, a2, 0.0, 1.0, b2, 2.0, 3.0, causal, wit, action)
		testing.expect(t, dok0 && dok1 && dok2)
		testing.expect_value(t, d0.identity, .Confirmed_Distinct)
		testing.expect(t, ocellus_epistemic_equal(d0, d1))
		testing.expect(t, ocellus_epistemic_equal(d1, d2))

		// Strictly separated WITHOUT witness stays Unresolved_Identity / Neither.
		u0, uok0 := ocellus_compare_pair_epistemic(.Horizon_Scale, a0, 0.0, 1.0, b0, 2.0, 3.0, causal, 0, action)
		testing.expect(t, uok0)
		testing.expect_value(t, u0.identity, .Unresolved_Identity)
		testing.expect_value(t, u0.belnap, .Neither)
	}
}

@(test)
test_fail_closed_causal_cost_and_flags :: proc(t: ^testing.T) {
	action := Probe_Action{probe_cost = 19, is_perturbing = true, consult_region_r = 0x1234}

	// Future state smuggling refused (source_epoch > available_epoch).
	bad_causal := Causal_Stamp{source_epoch = 20, available_epoch = 19, origin_root = 1}
	r_bad, ok_bad := ocellus_make_receipt(.Blind_Scout, 1, 2, 0.0, 1.0, bad_causal, 42, .True, .Confirmed_Distinct, .Iron_Exact, action)
	testing.expect(t, !ok_bad)
	testing.expect_value(t, r_bad.identity, .Refused_Fail_Closed)
	testing.expect_value(t, r_bad.belnap, .Neither)
	testing.expect_value(t, r_bad.probe_cost, 19)
	testing.expect(t, (r_bad.flags & OCELLUS_FLAG_SLIP_QUARANTINED) != 0)
	testing.expect(t, (r_bad.flags & OCELLUS_FLAG_PERTURBING_PROBE) != 0)

	// Missingness (Neither) must NOT set EXACT_ZERO even when bounds are 0.0.
	ok_causal := Causal_Stamp{source_epoch = 5, available_epoch = 5, origin_root = 9}
	r_miss, ok_miss := ocellus_make_receipt(.Dialectic, 3, 0, 0.0, 0.0, ok_causal, 0, .Neither, .Unresolved_Identity, .Iron_Exact, action, OCELLUS_FLAG_RESERVED_MASK | OCELLUS_FLAG_IS_PROVISIONAL)
	testing.expect(t, ok_miss)
	testing.expect_value(t, r_miss.flags & OCELLUS_FLAG_EXACT_ZERO, u32(0))
	testing.expect_value(t, r_miss.flags & OCELLUS_FLAG_RESERVED_MASK, u32(0))
	testing.expect(t, (r_miss.flags & OCELLUS_FLAG_IS_PROVISIONAL) != 0)

	// Confirmed_Distinct without witness hash refused fail-closed.
	r_nowit, ok_nowit := ocellus_make_receipt(.Fiber_Time, 1, 2, 1.0, 1.0, ok_causal, 0, .True, .Confirmed_Distinct, .Iron_Exact, action)
	testing.expect(t, !ok_nowit)
	testing.expect_value(t, r_nowit.identity, .Refused_Fail_Closed)

	// Inverted interval refused fail-closed.
	r_inv, ok_inv := ocellus_make_receipt(.Wavefront_Art, 1, 0, 2.0, 1.0, ok_causal, 99, .True, .Unresolved_Identity, .Razor_Conformal, action)
	testing.expect(t, !ok_inv)
	testing.expect_value(t, r_inv.identity, .Refused_Fail_Closed)
}

@(test)
test_zero_alloc_hot_path :: proc(t: ^testing.T) {
	track: mem.Tracking_Allocator
	mem.tracking_allocator_init(&track, context.allocator)
	defer mem.tracking_allocator_destroy(&track)
	context.allocator = mem.tracking_allocator(&track)

	causal := Causal_Stamp{source_epoch = 1, available_epoch = 2, origin_root = 7}
	action := Probe_Action{probe_cost = 1, is_perturbing = false, consult_region_r = 1}
	acc: u64
	for i in 0 ..< 10000 {
		r, ok := ocellus_compare_pair_epistemic(.Folded_Motion, u64(i), 0.5, 1.5, u64(i + 1), 0.5, 1.5, causal, 0, action)
		if ok {
			acc ~= u64(r.belnap) ~ r.origin_and_witness
		}
	}
	testing.expect(t, acc == 0)
	testing.expect_value(t, track.total_allocation_count, 0)
	testing.expect_value(t, len(track.allocation_map), 0)
	testing.expect_value(t, len(track.bad_free_array), 0)
}
