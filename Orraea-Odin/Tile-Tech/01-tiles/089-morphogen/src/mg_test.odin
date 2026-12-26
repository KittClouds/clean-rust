package morphogen

import "core:mem"
import "core:testing"

@(test)
test_mg_layouts_and_zero_warm_allocs :: proc(t: ^testing.T) {
	testing.expect_value(t, size_of(Mg_Receipt_64), 64)
	testing.expect_value(t, align_of(Mg_Receipt_64), 64)

	track: mem.Tracking_Allocator
	mem.tracking_allocator_init(&track, context.allocator)
	defer mem.tracking_allocator_destroy(&track)
	orig := context.allocator
	context.allocator = mem.tracking_allocator(&track)
	defer { context.allocator = orig }

	base := track.total_allocation_count
	r := mg_run_cell(.W5_TRIPLE_COMPOUND, .MORPH_FULL, 0x1111)
	testing.expect_value(t, track.total_allocation_count - base, 0)
	testing.expect_value(t, len(track.bad_free_array), 0)
	testing.expect_value(t, r.drifts_sum, u64(0))
	testing.expect(t, r.births_sum > 0, "expected organogenesis births on W5_TRIPLE_COMPOUND")
}

@(test)
test_mg_pure_noise_refusal_and_species_diagnosis :: proc(t: ^testing.T) {
	r0 := mg_run_cell(.W0_PURE_NOISE, .MORPH_FULL, 0x2222)
	testing.expect_value(t, r0.drifts_sum, u64(0))
	testing.expect_value(t, r0.births_sum, u64(0))

	r1 := mg_run_cell(.W1_RANK1, .MORPH_FULL, 0x3333)
	testing.expect_value(t, r1.drifts_sum, u64(0))
	testing.expect(t, r1.born_by_kind[u8(Mg_Kind.RANK1)] == u64(r1.trials), "W1 must grow RANK1 organ")

	r2 := mg_run_cell(.W2_XOR_DYADIC, .MORPH_FULL, 0x4444)
	testing.expect(t, r2.born_by_kind[u8(Mg_Kind.XOR_DYADIC)] == u64(r2.trials), "W2 must grow XOR_DYADIC organ")
	testing.expect(t, r2.xor_spec_nz_sum > 0, "XOR_DYADIC must invoke live wv.fwht_column spectrum")

	r3 := mg_run_cell(.W3_CIRCULANT, .MORPH_FULL, 0x5555)
	testing.expect(t, r3.born_by_kind[u8(Mg_Kind.CIRCULANT)] == u64(r3.trials), "W3 must grow CIRCULANT organ")

	r4 := mg_run_cell(.W4_2ADIC_ULTRA, .MORPH_FULL, 0x6666)
	testing.expect(t, r4.born_by_kind[u8(Mg_Kind.ULTRA_2ADIC)] == u64(r4.trials), "W4 must grow ULTRA_2ADIC via Occam Byte-MDL")
}
