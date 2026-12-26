package symbiogenesis_p3

import "core:mem"
import "core:testing"
import kf "../../kintsugi-fano/src"
import q3 "../../qst-v3/src"

@(test)
test_p3_layouts_and_zero_warm_allocs :: proc(t: ^testing.T) {
	testing.expect_value(t, size_of(P3_Receipt_64), 64)
	testing.expect_value(t, align_of(P3_Receipt_64), 64)
	testing.expect_value(t, size_of(q3.Receipt_64), 64)
	testing.expect_value(t, size_of(kf.Sheet), 8192)

	track: mem.Tracking_Allocator
	mem.tracking_allocator_init(&track, context.allocator)
	defer mem.tracking_allocator_destroy(&track)
	orig := context.allocator
	context.allocator = mem.tracking_allocator(&track)
	defer { context.allocator = orig }

	base := track.total_allocation_count
	r := p3_run_harm_row(.HOLE, 12, 0x1111)
	testing.expect_value(t, track.total_allocation_count - base, 0)
	testing.expect_value(t, len(track.bad_free_array), 0)
	testing.expect_value(t, r.exact_cnt, r.trials)
	testing.expect_value(t, r.q3_false_alm, u32(0))
}

@(test)
test_p3_foreign_transplant_caught_by_q3 :: proc(t: ^testing.T) {
	// A 16x16 FOREIGN cut from another valid whole sheet heals silently (or mismatches);
	// QST-V3 must NEVER miss a silent false heal and have 0 false alarms on clean heal!
	r_hole := p3_run_harm_row(.HOLE, 8, 0x2222)
	testing.expect_value(t, r_hole.exact_cnt, r_hole.trials)
	testing.expect_value(t, r_hole.false_heal, u32(0))
	testing.expect_value(t, r_hole.q3_false_alm, u32(0))

	r_for := p3_run_harm_row(.FOREIGN, 20, 0x3333)
	testing.expect(t, r_for.exact_cnt < r_for.trials || r_for.false_heal > 0 || r_for.whole_cnt < r_for.trials,
		"oversized 20x20 FOREIGN transplant should stress repair horizon")
	testing.expect_value(t, r_for.q3_caught, r_for.false_heal)

	r_swap := p3_run_harm_row(.FOREIGN, 32, 0x5555)
	testing.expect_value(t, r_swap.whole_cnt, r_swap.trials)
	testing.expect_value(t, r_swap.exact_cnt, u32(0))
	testing.expect_value(t, r_swap.false_heal, r_swap.trials)
	testing.expect_value(t, r_swap.q3_caught, r_swap.trials)
	testing.expect_value(t, r_swap.q3_ans_caught, r_swap.trials)
}

@(test)
test_p3_stream_survives_shocks_and_tracks_real_shift :: proc(t: ^testing.T) {
	r := p3_run_stream_arm(2, 0x4444)
	testing.expect(t, r.shocks_healed > 0, "expected repeated damage shocks healed")
	testing.expect(t, r.q3_pre_match > r.pre_tot >> 1, "expected QST-V3 tracking pre-shift identity")
	testing.expect(t, r.q3_post_track > 0, "expected QST-V3 tracking post-shift genuine identity change")
}
