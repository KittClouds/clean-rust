package mallabor

import "core:mem"
import "core:testing"

@(test)
test_referee_and_abi :: proc(t: ^testing.T) {
	testing.expect_value(t, size_of(Habitat_Cell_32), 32)
	testing.expect_value(t, size_of(Ethogram_Event_32), 32)
	testing.expect_value(t, size_of(Referee_Diag_64), 64)
	testing.expect_value(t, size_of(Childhood_Capsule_64), 64)
	testing.expect_value(t, size_of(Mother_Constitutional_State), 64)
	testing.expect(t, size_of(Mallabor_Core_State) <= 32768, "Core state <= 32 KiB")

	ref := ml_run_referee_suite()
	testing.expect(t, ref.all_ok, "Referee suite ML1-G2 must pass")
	testing.expect(t, ref.outer_150_mrad >= -1573 && ref.outer_150_mrad <= -1569, "150-deg wrapped outer ~ -1571 mrad")
	testing.expect(t, ref.unwrapped_150_mrad >= 4710 && ref.unwrapped_150_mrad <= 4715, "150-deg unwrapped ~ +4712 mrad")
	testing.expect(t, ref.bump_eq_point_d2, "smooth_bump matches point_defect at d<=2")
	testing.expect(t, ref.bump_resolved_d3, "smooth_bump resolves to density 2 at d>=3")
	testing.expect(t, ref.h3_rat_exact_ok, "H^3 289-denominator exact rational transport")
	testing.expect(t, ref.s3_lasso_max_lsb <= 64, "S^3 4-tile Lasso Q28 residual <= 64 LSB")
	testing.expect(t, ref.h3_lasso_max_lsb <= 64, "H^3 4-tile Lasso Q28 residual <= 64 LSB")
	testing.expect(t, ref.wardrobe_loop_diff == 0, "Wardrobe exact SO(2) loop diff == 0")
	testing.expect_value(t, ref.bisim_classes, 3)
	testing.expect_value(t, ref.cyclic_h_ok, 32)
}

@(test)
test_mother_immutability_and_zero_warm_alloc :: proc(t: ^testing.T) {
	track: mem.Tracking_Allocator
	mem.tracking_allocator_init(&track, context.allocator)
	orig := context.allocator
	context.allocator = mem.tracking_allocator(&track)
	defer {
		context.allocator = orig
		mem.tracking_allocator_destroy(&track)
	}

	mother := ml_make_mother()
	sha_pre := ml_mother_sha256(&mother)
	gar := ml_run_garden(&mother)
	testing.expect(t, gar.all_hygiene_ok, "Garden hygiene & Mother immutability")
	testing.expect(t, gar.esh_vs_hse_diverged, "D_ESH != D_HSE developmental noncommutativity")

	rms := ml_run_seven_rooms(&mother, &gar.esh_cap)
	testing.expect(t, rms.all_mother_ok, "All Seven Rooms preserve immutable Mother")

	per := ml_run_perturbations(&mother, gar.esh_cap, gar.hse_cap)
	testing.expect(t, per.all_mother_ok, "All 7 Observatory Perturbations preserve immutable Mother")

	c0 := track.total_allocation_count
	b0 := track.total_memory_allocated
	sink: u64 = 0
	for _ in 0..<256 {
		w := ml_build_room01_d2(101001)
		s, _ := ml_run_episode(&mother, &gar.esh_cap, &w, "D_ESH", "Warm", "Natural", 0, 64, 20, 101001)
		sink += s.etho_digest
	}
	_ = sink
	testing.expect_value(t, track.total_allocation_count - c0, 0)
	testing.expect_value(t, track.total_memory_allocated - b0, 0)
	testing.expect_value(t, len(track.allocation_map), 0)
	testing.expect_value(t, len(track.bad_free_array), 0)
	testing.expect(t, ml_mother_sha256(&mother) == sha_pre, "Mother SHA-256 unchanged after all runs")
}

@(test)
test_determinism_two_pass :: proc(t: ^testing.T) {
	m1 := ml_make_mother()
	m2 := ml_make_mother()
	g1 := ml_run_garden(&m1)
	g2 := ml_run_garden(&m2)
	for i in 0..<6 {
		testing.expect_value(t, g1.runs[i].etho_digest, g2.runs[i].etho_digest)
		testing.expect_value(t, g1.runs[i].ticks, g2.runs[i].ticks)
		testing.expect_value(t, g1.runs[i].exited, g2.runs[i].exited)
	}
	p1 := ml_run_perturbations(&m1, g1.esh_cap, g1.hse_cap)
	p2 := ml_run_perturbations(&m2, g2.esh_cap, g2.hse_cap)
	testing.expect_value(t, p1.p4_shared_silk, p2.p4_shared_silk)
	testing.expect_value(t, p1.p6_mean_steps_q10, p2.p6_mean_steps_q10)
}
