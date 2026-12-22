package ocellus_abi_v2

import "core:math"
import "core:mem"
import "core:testing"

@(test)
test_ocellus_abi_v2_layout_and_wave2_kinds :: proc(t: ^testing.T) {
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

	testing.expect_value(t, u8(Ocellus_Kind.Folded_Motion), u8(0))
	testing.expect_value(t, u8(Ocellus_Kind.Physical_Page), u8(6))
	testing.expect_value(t, u8(Ocellus_Kind.Bionic_Chronos), u8(7))
	testing.expect_value(t, u8(Ocellus_Kind.Bionic_Penumbra), u8(8))
	testing.expect_value(t, u8(Ocellus_Kind.Bionic_Metasurface), u8(9))
	testing.expect_value(t, u8(Ocellus_Kind.Quantum_Mind), u8(10))
}

@(test)
test_ocellus_abi_v2_inf_nan_and_causal_guards :: proc(t: ^testing.T) {
	pos_inf := math.inf_f64(1)
	neg_inf := math.inf_f64(-1)
	nan_v   := math.nan_f64()
	causal  := Causal_Stamp{source_epoch = 5, available_epoch = 5, origin_root = 0x55}
	action  := Probe_Action{probe_cost = 11, is_perturbing = false, consult_region_r = 0x07}

	bad_pairs := [][2]f64{
		{pos_inf, pos_inf},
		{neg_inf, neg_inf},
		{neg_inf, pos_inf},
		{0.0, pos_inf},
		{neg_inf, 0.0},
		{nan_v, 1.0},
		{1.0, nan_v},
		{2.0, 1.0},
	}
	for p in bad_pairs {
		r, ok := ocellus_make_receipt(.Quantum_Mind, 1, 2, p[0], p[1], causal, 99, .True, .Confirmed_Distinct, .Iron_Exact, action)
		testing.expect(t, !ok)
		testing.expect_value(t, r.identity, .Refused_Fail_Closed)
		testing.expect_value(t, r.belnap, .Neither)
		testing.expect_value(t, r.probe_cost, u32(11))
		testing.expect(t, (r.flags & OCELLUS_FLAG_SLIP_QUARANTINED) != 0)
	}

	// Overflow on subtraction in compare_pair_epistemic must also fail closed.
	max_f := math.F64_MAX
	r_ov, ok_ov := ocellus_compare_pair_epistemic(.Quantum_Mind, 1, -max_f, -max_f, 2, max_f, max_f, causal, 77, action)
	testing.expect(t, !ok_ov)
	testing.expect_value(t, r_ov.identity, .Refused_Fail_Closed)

	// Valid finite Quantum_Mind receipt passes cleanly.
	r_ok, ok_ok := ocellus_make_receipt(.Quantum_Mind, 10, 20, 0.0, 0.77, causal, 0xABCD, .Contested, .Confirmed_Distinct, .Iron_Exact, action)
	testing.expect(t, ok_ok)
	testing.expect_value(t, r_ok.ocellus, Ocellus_Kind.Quantum_Mind)
	testing.expect_value(t, r_ok.belnap, Belnap_Val.Contested)
}

@(test)
test_ocellus_abi_v2_belnap_and_nb2_g1 :: proc(t: ^testing.T) {
	vals := [4]Belnap_Val{.Neither, .True, .False, .Contested}
	for a in vals {
		testing.expect_value(t, belnap_join(.Neither, a), a)
		testing.expect_value(t, belnap_join(a, a), a)
		testing.expect_value(t, belnap_join(.Contested, a), .Contested)
		for b in vals {
			testing.expect_value(t, belnap_join(a, b), belnap_join(b, a))
		}
	}
	testing.expect_value(t, belnap_join(.True, .False), .Contested)

	make_perm :: proc(seed: u64) -> [256]u8 {
		p: [256]u8
		for i in 0 ..< 256 {
			p[i] = u8(i)
		}
		s := seed
		for i := 255; i > 0; i -= 1 {
			s = s * 6364136223846793005 + 1442695040888963407
			j := int((s >> 33) % u64(i + 1))
			p[i], p[j] = p[j], p[i]
		}
		return p
	}
	p1 := make_perm(0x2026_1221_0000_0001)
	p2 := make_perm(0x2026_1221_0000_0002)
	causal := Causal_Stamp{source_epoch = 3, available_epoch = 4, origin_root = 0xAA}
	action := Probe_Action{probe_cost = 5, is_perturbing = false, consult_region_r = 0x0F}
	for i in 0 ..< 256 {
		r0, ok0 := ocellus_compare_pair_epistemic(.Quantum_Mind, u64(i), 0.5, 0.5, u64((i + 7) % 256), 0.5, 0.5, causal, 0, action)
		r1, ok1 := ocellus_compare_pair_epistemic(.Quantum_Mind, u64(p1[i]), 0.5, 0.5, u64(p1[(i + 7) % 256]), 0.5, 0.5, causal, 0, action)
		r2, ok2 := ocellus_compare_pair_epistemic(.Quantum_Mind, u64(p2[i]) + 4096, 0.5, 0.5, u64(p2[(i + 7) % 256]) + 4096, 0.5, 0.5, causal, 0, action)
		testing.expect(t, ok0 && ok1 && ok2)
		testing.expect_value(t, r0.identity, .Confirmed_Tie)
		testing.expect(t, ocellus_epistemic_equal(r0, r1) && ocellus_epistemic_equal(r1, r2))
	}
}

@(test)
test_ocellus_abi_v2_zero_alloc :: proc(t: ^testing.T) {
	track: mem.Tracking_Allocator
	mem.tracking_allocator_init(&track, context.allocator)
	defer mem.tracking_allocator_destroy(&track)
	context.allocator = mem.tracking_allocator(&track)

	causal := Causal_Stamp{source_epoch = 1, available_epoch = 2, origin_root = 7}
	action := Probe_Action{probe_cost = 1, is_perturbing = false, consult_region_r = 1}
	acc: u64
	for i in 0 ..< 10000 {
		r, ok := ocellus_compare_pair_epistemic(.Quantum_Mind, u64(i), 0.5, 1.5, u64(i + 1), 0.5, 1.5, causal, 0, action)
		if ok {
			acc ~= u64(r.belnap) ~ r.origin_and_witness
		}
	}
	testing.expect_value(t, acc, u64(0))
	testing.expect_value(t, track.total_allocation_count, 0)
	testing.expect_value(t, len(track.allocation_map), 0)
	testing.expect_value(t, len(track.bad_free_array), 0)
}
