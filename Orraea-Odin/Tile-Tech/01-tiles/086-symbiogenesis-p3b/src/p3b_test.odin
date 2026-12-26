package symbiogenesis_p3b

import "core:mem"
import "core:testing"
import pal "../../palindromia/src"
import kf  "../../kintsugi-fano/src"
import q3  "../../qst-v3/src"

@(test)
test_p3b_layouts_and_zero_warm_allocs :: proc(t: ^testing.T) {
	testing.expect_value(t, size_of(P3B_Receipt_64), 64)
	testing.expect_value(t, align_of(P3B_Receipt_64), 64)
	testing.expect_value(t, size_of(pal.Palindromia_Cell_128), 128)
	testing.expect_value(t, size_of(kf.Sheet), 8192)
	testing.expect_value(t, size_of(q3.Tracker), 176)

	track: mem.Tracking_Allocator
	mem.tracking_allocator_init(&track, context.allocator)
	defer mem.tracking_allocator_destroy(&track)
	orig := context.allocator
	context.allocator = mem.tracking_allocator(&track)
	defer { context.allocator = orig }

	base := track.total_allocation_count
	r := p3b_run_avalanche(.FEISTEL2X2, 16, 0x1111)
	testing.expect_value(t, track.total_allocation_count - base, 0)
	testing.expect_value(t, len(track.bad_free_array), 0)
	testing.expect_value(t, r.exact_rewind, r.trials)
	testing.expect_value(t, r.journal_ok, r.trials)
	testing.expect_value(t, r.flip1_caught, r.trials)
}

@(test)
test_p3b_all_rules_exact_rewind :: proc(t: ^testing.T) {
	for rule in pal.Rule_Mode {
		r := p3b_run_avalanche(rule, 16, 0x2222)
		testing.expect_value(t, r.exact_rewind, r.trials)
		testing.expect_value(t, r.journal_ok, r.trials)
	}
}

@(test)
test_p3b_hybrid_rescues_or_detects :: proc(t: ^testing.T) {
	// Clean 12x12 hole: Fano heals 100%, hybrid confirms 100% unique origin, 0 false alarms!
	r_hole := p3b_run_hybrid(.FEISTEL2X2, 16, 2, 12, 0x3333)
	testing.expect_value(t, r_hole.fano_planes_ok, r_hole.trials)
	testing.expect_value(t, r_hole.hybrid_ok, r_hole.trials)
	testing.expect_value(t, r_hole.pal_false_alm, u32(0))
	testing.expect_value(t, r_hole.q3_false_alm, u32(0))

	// FOREIGN 32x32 valid-codeword swap: Fano says WHOLE 16/16, QST-V3 catches 16/16!
	r_swap := p3b_run_hybrid(.FEISTEL2X2, 16, 3, 32, 0x4444)
	testing.expect_value(t, r_swap.fano_whole, r_swap.trials)
	testing.expect_value(t, r_swap.fano_planes_ok, u32(0))
	testing.expect_value(t, r_swap.q3_caught_ne, r_swap.trials)
}
