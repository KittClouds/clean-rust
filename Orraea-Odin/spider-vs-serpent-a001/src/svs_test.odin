package svs_a001

import "core:mem"
import "core:testing"

@(test)
test_svs_symmetry_budget_and_zero_warm_allocs :: proc(t: ^testing.T) {
	testing.expect_value(t, size_of(Svs_Receipt_64), 64)
	testing.expect_value(t, align_of(Svs_Receipt_64), 64)

	qs := svs_all_quartets()
	testing.expect_value(t, len(qs), SVS_N_QUARTS)
	ps := svs_all_perms4(qs[0])
	testing.expect_value(t, len(ps), 24)

	hb := svs_build_holo_basis()

	track: mem.Tracking_Allocator
	mem.tracking_allocator_init(&track, context.allocator)
	defer mem.tracking_allocator_destroy(&track)
	orig := context.allocator
	context.allocator = mem.tracking_allocator(&track)
	defer { context.allocator = orig }

	base := track.total_allocation_count
	q1 := [4]Svs_Organ_Kind{.CAP, .WALSH, .YGG, .QST}
	q2 := [4]Svs_Organ_Kind{.QST, .YGG, .WALSH, .CAP}
	sp1 := svs_eval_creature(&hb, .SPIDER, q1, .H3_COMP_RESIDUAL, 4, 0x5150_0001)
	sp2 := svs_eval_creature(&hb, .SPIDER, q2, .H3_COMP_RESIDUAL, 4, 0x5150_0001)
	sr1 := svs_eval_creature(&hb, .SERPENT, q1, .H3_COMP_RESIDUAL, 4, 0x5150_0001)

	testing.expect_value(t, track.total_allocation_count - base, 0)
	testing.expect_value(t, len(track.bad_free_array), 0)
	// Hard contract: SPIDER MUST be 100% permutation-invariant!
	testing.expect_value(t, sp1.abs_err_sum, sp2.abs_err_sum)
	testing.expect_value(t, sp1.near_ok, sp2.near_ok)
	testing.expect_value(t, sp1.exact_ok, sp2.exact_ok)
	// Hard contract: SPIDER and SERPENT exchange EXACTLY 6 messages per tick!
	testing.expect_value(t, sp1.msgs_sent, sr1.msgs_sent)
	testing.expect_value(t, sp1.msgs_sent, sp1.total * 6)
}

@(test)
test_svs_real_learning_beats_zero_baseline :: proc(t: ^testing.T) {
	hb := svs_build_holo_basis()
	q := [4]Svs_Organ_Kind{.CAP, .WALSH, .YGG, .CREDIT}
	sp := svs_eval_creature(&hb, .SPIDER, q, .H3_COMP_RESIDUAL, 4, 0x5150_0002)
	sr := svs_eval_creature(&hb, .SERPENT, q, .H3_COMP_RESIDUAL, 4, 0x5150_0002)
	// On H3_COMP_RESIDUAL (scale ~3+2.5+3), zero predictor averages MAE ~4.8 (~6100 over 1280 ticks).
	testing.expect(t, sp.abs_err_sum < 4200, "Spider must learn H3_COMP_RESIDUAL well below zero-predictor MAE")
	testing.expect(t, sr.abs_err_sum < 4200, "Serpent must learn H3_COMP_RESIDUAL well below zero-predictor MAE")
}
