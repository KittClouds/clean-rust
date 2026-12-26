package mirrorveil

import "core:mem"
import "core:testing"
import pal "../../palindromia/src"
import cap "../../cap-frozen/src"

@(test)
test_mv_layouts_and_zero_warm_allocs :: proc(t: ^testing.T) {
	testing.expect_value(t, size_of(Mv_Receipt_64), 64)
	testing.expect_value(t, align_of(Mv_Receipt_64), 64)
	testing.expect_value(t, size_of(pal.Palindromia_Cell_128), 128)
	testing.expect_value(t, size_of(cap.Cap_Model), 1040)

	track: mem.Tracking_Allocator
	mem.tracking_allocator_init(&track, context.allocator)
	defer mem.tracking_allocator_destroy(&track)
	orig := context.allocator
	context.allocator = mem.tracking_allocator(&track)
	defer { context.allocator = orig }

	base := track.total_allocation_count
	r := mv_run_cell(0x0F, 0x1111)
	testing.expect_value(t, track.total_allocation_count - base, 0)
	testing.expect_value(t, len(track.bad_free_array), 0)
	testing.expect_value(t, r.conserve_drifts, u64(0))
	testing.expect_value(t, r.poison_quar, r.poison_seen)
	testing.expect_value(t, r.poison_admitted, u64(0))
	testing.expect_value(t, r.tamper_caught, u64(r.trials))
	testing.expect_value(t, r.clean_rewound, u64(r.trials))
}

@(test)
test_mv_yates_identity :: proc(t: ^testing.T) {
	// Verify pure main effect A (+10 whenever bit 0 is set): eff[1] == 8 * 10 = 80, all others 0!
	y: [16]i64
	for m in 0..<16 {
		y[m] = 10 if (m & 1) != 0 else 0
	}
	eff := mv_yates_i64(y)
	testing.expect_value(t, eff[0], i64(80))
	testing.expect_value(t, eff[1], i64(80))
	for s in 2..<16 {
		testing.expect_value(t, eff[s], i64(0))
	}
}

@(test)
test_mv_1111_beats_all_3factor_subsets :: proc(t: ^testing.T) {
	r1111 := mv_run_cell(0x0F, 0x2222)
	testing.expect(t, r1111.stellar_ok > 0, "1111 MIRRORVEIL must achieve non-vacuous stellar trials")
	for sub in ([]u8{0x07, 0x0B, 0x0D, 0x0E}) {
		rs := mv_run_cell(sub, 0x3333)
		testing.expect_value(t, rs.conserve_drifts, u64(0))
		testing.expect(t, r1111.stellar_ok > rs.stellar_ok, "1111 must beat every 3-factor subset on stellar joint metric")
	}
}
