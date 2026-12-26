package epigenesis_a001

import "core:mem"
import "core:testing"

@(test)
test_epi_immutable_genome_and_zero_warm_allocs :: proc(t: ^testing.T) {
	testing.expect_value(t, size_of(Epi_Receipt_64), 64)
	testing.expect_value(t, align_of(Epi_Receipt_64), 64)

	track: mem.Tracking_Allocator
	mem.tracking_allocator_init(&track, context.allocator)
	defer mem.tracking_allocator_destroy(&track)
	orig := context.allocator
	context.allocator = mem.tracking_allocator(&track)
	defer { context.allocator = orig }

	base := track.total_allocation_count
	r3 := epi_run_field_row(.E2_NOISY_CYCLE, .A3_EPI_GLOBAL, 0xE100_0001, 0xAAAA)
	r4 := epi_run_field_row(.E3_CHIMERA_XOR, .A4_EPI_COND, 0xE100_0001, 0xBBBB)
	testing.expect_value(t, track.total_allocation_count - base, 0)
	testing.expect_value(t, len(track.bad_free_array), 0)
	testing.expect_value(t, r3.frozen_edits, u64(0))
	testing.expect_value(t, r4.frozen_edits, u64(0))
	testing.expect(t, r3.ret_ok * 10 > r3.ret_tot * 8, "Epi_Global must preserve return-to-G0 under 12.5% noise")
	testing.expect(t, r4.chi_ok * 10 > r4.chi_tot * 8, "Epi_Cond must discover XOR parity promoter without editing genes")
}

@(test)
test_epi_novel_d_falsification_and_growth :: proc(t: ^testing.T) {
	r4 := epi_run_field_row(.E5_NOVEL_D, .A4_EPI_COND, 0xE200_0001, 0xCCCC)
	r5 := epi_run_field_row(.E5_NOVEL_D, .A5_EPI_GROW, 0xE200_0001, 0xDDDD)
	testing.expect_value(t, r4.frozen_edits, u64(0))
	testing.expect_value(t, r5.frozen_edits, u64(0))
	// Regulation alone cannot solve absent DNA (NOVEL_D), whereas A5 grows G4 cleanly!
	testing.expect(t, r5.nov_ok > r4.nov_ok, "A5_EPI_GROW must beat frozen-only A4 on NOVEL_D")
	testing.expect(t, r5.births_sum > 0, "A5_EPI_GROW must birth immutable G4")
	testing.expect(t, r5.ret_ok * 10 > r5.ret_tot * 8, "A5_EPI_GROW must retain G0 with zero forgetting")
}

@(test)
test_epi_transform_context_branching :: proc(t: ^testing.T) {
	t3 := epi_run_tr_row(.T2_CONTEXT_BRANCH, .A3_EPI_GLOBAL, 0xE300_0001, 0x1111)
	t4 := epi_run_tr_row(.T2_CONTEXT_BRANCH, .A4_EPI_COND, 0xE300_0001, 0x2222)
	testing.expect_value(t, t3.frozen_edits, u64(0))
	testing.expect_value(t, t4.frozen_edits, u64(0))
	testing.expect(t, t4.ret_ok * 10 > t4.ret_tot * 9, "Epi_Cond must discover even_sublattice_parity promoter on 256-bit pal.Planes")
	testing.expect(t, t4.ret_ok > t3.ret_ok + (t3.ret_tot >> 2), "Epi_Cond must decisively beat global-only A3 on chimera branching")
}
