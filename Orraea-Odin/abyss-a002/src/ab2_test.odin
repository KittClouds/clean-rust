package abyss_a002

import "core:mem"
import "core:testing"

@(test)
test_ab2_abi_and_crown :: proc(t: ^testing.T) {
	testing.expect_value(t, size_of(Knock_Code_64), 64)
	testing.expect_value(t, align_of(Knock_Code_64), 64)
	testing.expect_value(t, size_of(Hollow_Decoder_Tbl), 1024)
	testing.expect_value(t, align_of(Hollow_Decoder_Tbl), 64)
	testing.expect_value(t, size_of(Interrogator_Plan_32), 32)
	testing.expect_value(t, align_of(Interrogator_Plan_32), 32)
	testing.expect_value(t, size_of(Sleeping_Neuron_Diag_32), 32)
	testing.expect_value(t, align_of(Sleeping_Neuron_Diag_32), 32)
	testing.expect_value(t, size_of(Inheritance_Capsule_128), 128)
	testing.expect_value(t, align_of(Inheritance_Capsule_128), 64)
	testing.expect(t, size_of(Abyss_A002_Core) <= 32768, "core <= 32 KiB")

	c := ab2_run_crown_all()
	testing.expect(t, c.all_ok, "all Hollow Crown & Model B reference censuses exact")
	testing.expect_value(t, c.luz4.hollow, 0)
	testing.expect_value(t, c.luz4.err2.silent_wrong, 216)
	testing.expect_value(t, c.vac4.err2.unknown, 24)
	testing.expect_value(t, c.vac4.err2.silent_wrong, 168)
	testing.expect_value(t, c.paley5.hollow, 177)
	testing.expect_value(t, c.paley5.err1.ok, 60)
	testing.expect_value(t, c.paley5.err2.unknown, 240)
	testing.expect_value(t, c.paley5.err3.silent_wrong, 120)
	testing.expect_value(t, c.paley5.erasure_ok, 60)
	testing.expect_value(t, c.lin6.hollow, 612)
	testing.expect_value(t, c.lin6.err1.ok, 108)
	testing.expect_value(t, c.lin6.err2.unknown, 540)
	testing.expect_value(t, c.lin6.err3.silent_wrong, 144)
	testing.expect_value(t, c.lin6.erasure_ok, 180)
	testing.expect_value(t, c.plotkin_m_bound, 6)
	testing.expect(t, c.model_b_16_2.uniform_plus1_ok, "uniform +1 silently passes swap 3<->11")
	testing.expect(t, c.model_b_16_2.signed_caught, "signed masks catch swap")
	testing.expect(t, c.model_b_16_2.isolated_ok, "bisection isolates [3, 11]")
	testing.expect(t, c.curv_asym_ok, "SiLU curvature asymmetric, ReLU zero")
}

@(test)
test_ab2_interrogator_sleep_arch :: proc(t: ^testing.T) {
	ir := ab2_run_interrogator()
	testing.expect(t, ir.all_ok, "Interrogator 5r/12wt/0cliff vs naive 2 cliff hits")
	testing.expect_value(t, ir.rows[4].rounds, 5)
	testing.expect_value(t, ir.rows[4].w_touch, 12)
	testing.expect_value(t, ir.rows[1].cliff_hits, 2)

	sl := ab2_run_sleeping()
	testing.expect(t, sl.all_ok, "Sleeping neuron 3 cert_dead, 2 awakened, 1 shadowed, manifold solved")

	ar := ab2_run_arch_and_inherit(&ir)
	testing.expect(t, ar.all_ok, "iso-marginals & iso-accuracy controls")
	testing.expect_value(t, ar.iso_marg_hist_dist, u64(0))
	testing.expect(t, ar.iso_marg_homog_m_dist > 0, "I4_HomogM separates iso-marginal swap")
}

@(test)
test_ab2_zero_warm_alloc :: proc(t: ^testing.T) {
	track: mem.Tracking_Allocator
	mem.tracking_allocator_init(&track, context.allocator)
	defer mem.tracking_allocator_destroy(&track)
	orig := context.allocator
	context.allocator = mem.tracking_allocator(&track)
	defer { context.allocator = orig }

	sw := [1][2]int{{3, 11}}
	c0 := track.total_allocation_count
	b0 := track.total_memory_allocated
	sink: u64 = 0
	for _ in 0..<256 {
		mb := ab2_run_model_b(16, sw[:])
		sl := ab2_run_sleeping()
		sink += u64(mb.bisect_fwd) + u64(sl.awakened_cnt)
	}
	testing.expect(t, sink > 0, "sink alive")
	testing.expect_value(t, track.total_allocation_count - c0, i64(0))
	testing.expect_value(t, track.total_memory_allocated - b0, i64(0))
	testing.expect_value(t, len(track.bad_free_array), 0)
}
