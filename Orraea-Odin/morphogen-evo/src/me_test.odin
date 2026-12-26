package morphogen_evo

import "core:mem"
import "core:testing"

@(test)
test_me_atomic_rollback_on_overflow :: proc(t: ^testing.T) {
	testing.expect_value(t, size_of(Me_Receipt_64), 64)
	testing.expect_value(t, align_of(Me_Receipt_64), 64)

	// Force a real i16 overflow in me_absorb_organ AND me_reverse_organ!
	org: Me_Organism
	me_observe(&org, 0, 0, 32767)
	org.e.val[0] = 32767
	snap_e := org.e
	snap_organs := org.organs
	snap_seq := org.next_seq

	bad_cand := Me_Organ{prim = .ULTRA_2ADIC, lut = {-5, -5, -5, -5, -5, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0}, pack_b = 5}
	ok_abs := me_absorb_organ(&org, &bad_cand)
	testing.expect(t, !ok_abs, "absorb must fail cleanly on i16 overflow")
	testing.expect_value(t, org.e, snap_e)
	testing.expect_value(t, org.organs, snap_organs)
	testing.expect_value(t, org.next_seq, snap_seq)
	testing.expect_value(t, org.births, u32(0))
	testing.expect_value(t, org.rollback_count, u32(1))

	// Now force overflow inside me_reverse_organ!
	org.organs[0] = Me_Organ{active = true, prim = .ULTRA_2ADIC, lut = {5, 5, 5, 5, 5, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0}, pack_b = 5}
	snap_org2 := org.organs
	ok_rev := me_reverse_organ(&org, 0)
	testing.expect(t, !ok_rev, "reverse must fail cleanly on i16 overflow")
	testing.expect_value(t, org.e, snap_e)
	testing.expect_value(t, org.organs, snap_org2)
	testing.expect_value(t, org.reversals, u32(0))
	testing.expect_value(t, org.rollback_count, u32(2))
}

@(test)
test_me_noise_refusal_and_zero_warm_allocs :: proc(t: ^testing.T) {
	track: mem.Tracking_Allocator
	mem.tracking_allocator_init(&track, context.allocator)
	defer mem.tracking_allocator_destroy(&track)
	orig := context.allocator
	context.allocator = mem.tracking_allocator(&track)
	defer { context.allocator = orig }

	base := track.total_allocation_count
	r0, rep0 := me_run_row(.W0_PURE_NOISE, 1, 1, true, 0x1111, nil, 0xAAAA)
	testing.expect_value(t, track.total_allocation_count - base, 0)
	testing.expect_value(t, len(track.bad_free_array), 0)
	testing.expect_value(t, r0.drifts_sum, u64(0))
	testing.expect_value(t, r0.births_sum, u64(0))
	testing.expect_value(t, r0.new_sp_sum, u64(0))
	testing.expect_value(t, rep0.count, u8(4))
}

@(test)
test_me_gen1_speciation_beats_static4 :: proc(t: ^testing.T) {
	rs, _ := me_run_row(.W5_R1_MASK_2A, 0, 0, false, 0x2222, nil, 0xBBBB)
	re, rep_e := me_run_row(.W5_R1_MASK_2A, 1, 1, true, 0x2222, nil, 0xCCCC)
	testing.expect_value(t, re.drifts_sum, u64(0))
	testing.expect(t, re.gen1_sum > 0, "expected Gen-1 offspring births on W5_R1_MASK_2A")
	testing.expect(t, rep_e.count > 4, "expected new species promoted into heritable repertoire")
	testing.expect(t, re.un_ne_ok > rs.un_ne_ok, "Gen-1 offspring must beat STATIC_4")
}
