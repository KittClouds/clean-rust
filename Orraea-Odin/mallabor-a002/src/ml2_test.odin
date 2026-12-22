package mallabor_a002

import "core:mem"
import "core:testing"

@(test)
test_ml2_fixtures_and_abi :: proc(t: ^testing.T) {
	testing.expect_value(t, size_of(Mother_Constitutional_State), 64)
	testing.expect_value(t, size_of(Childhood_Capsule_64), 64)
	testing.expect_value(t, size_of(ML2_Event_32), 32)
	testing.expect(t, size_of(Seeker_Core_State) <= 32768, "Core <= 32 KiB")

	exo := ml2_run_exosoma()
	testing.expect(t, exo.all_fixtures_ok, "EXOSOMA ML2-G2 exact fixtures")
	testing.expect_value(t, exo.solo_ticks, 8)
	testing.expect_value(t, exo.off2_shared.cross_reads, 2)
	testing.expect_value(t, exo.off4_shared.cross_reads, 1)
	testing.expect_value(t, exo.off4_tagged.cross_reads, 0)
	testing.expect_value(t, exo.adv_overwrites_60, 15)
	testing.expect_value(t, exo.ext_cheaper_max_d, 9)
	testing.expect_value(t, exo.int_cheaper_min_d, 10)

	clk := ml2_run_clocks()
	testing.expect(t, clk.all_fixtures_ok, "Sleeping Clocks ML2-G3 exact fixtures")
	testing.expect_value(t, clk.wolf_perm_distrust.total_cost, 22)
	testing.expect_value(t, clk.wolf_exp_backoff_2k.total_cost, 16)
	testing.expect_value(t, clk.wolf_exp_backoff_2k.cross_tick, 11)

	atl := ml2_run_atlas()
	testing.expect(t, atl.all_fixtures_ok, "Living Atlas ML2-G4 exact fixtures")
	testing.expect_value(t, atl.ref_world_classes, 6)
	testing.expect(t, atl.blind_leakage_audit_clean, "Blind fair coin audit clean")
}

@(test)
test_ml2_childhood_explore_and_zero_warm_alloc :: proc(t: ^testing.T) {
	track: mem.Tracking_Allocator
	mem.tracking_allocator_init(&track, context.allocator)
	orig := context.allocator
	context.allocator = mem.tracking_allocator(&track)
	defer { context.allocator = orig; mem.tracking_allocator_destroy(&track) }

	mother := ml_make_mother()
	sha0 := ml_mother_sha256(&mother)
	ch := ml2_run_childhood(&mother)
	testing.expect(t, ch.all_fixtures_ok, "Educated Childhood ML2-G5 exact fixtures & a001 replay")
	testing.expect_value(t, ch.greedy_tie_k, 8)
	testing.expect_value(t, ch.greedy_loss_k, 9)
	testing.expect_value(t, ch.quar_tie_k, 22)
	testing.expect_value(t, ch.quar_loss_k, 23)

	clk := ml2_run_clocks()
	ex := ml2_run_explore(&mother, &clk)
	testing.expect(t, ex.all_mother_ok, "Explore preserves Mother")
	testing.expect(t, ex.wall_invariance_ok, "ML2-G1 hidden metadata invariance")

	c_esh := ml2_make_base_cap(1, 0x4D4C_0E54_0001)
	c0 := track.total_allocation_count; b0 := track.total_memory_allocated
	sink: u64 = 0
	for _ in 0..<256 {
		w := hw_build_flat_cave(601111)
		ep := ml2_seeker_episode(&mother, &c_esh, &w, "Warm", "Warm", 0, 64, 20, false, 601111)
		sink += ep.etho_digest
	}
	_ = sink
	testing.expect_value(t, track.total_allocation_count - c0, 0)
	testing.expect_value(t, track.total_memory_allocated - b0, 0)
	testing.expect_value(t, len(track.allocation_map), 0)
	testing.expect_value(t, len(track.bad_free_array), 0)
	testing.expect(t, ml_mother_sha256(&mother) == sha0, "Mother immutable")
}

@(test)
test_ml2_determinism :: proc(t: ^testing.T) {
	e1 := ml2_run_exosoma(); e2 := ml2_run_exosoma()
	testing.expect_value(t, e1.off2_shared.trace_digest, e2.off2_shared.trace_digest)
	testing.expect_value(t, e1.natural_withheld.trace_digest, e2.natural_withheld.trace_digest)
	m1 := ml_make_mother(); m2 := ml_make_mother()
	ch1 := ml2_run_childhood(&m1); ch2 := ml2_run_childhood(&m2)
	for i in 0..<6 {
		testing.expect_value(t, ch1.a001_replay[i].etho_digest, ch2.a001_replay[i].etho_digest)
	}
}
