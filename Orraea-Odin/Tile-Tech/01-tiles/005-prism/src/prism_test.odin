package prism

import "core:mem"
import "core:testing"
import gw "../../glasswing-tempest/src"
import cs "../../chronospindle/src"

@(test)
test_prism_abi_and_core_budget :: proc(t: ^testing.T) {
	testing.expect(t, size_of(PRISM_Profile_Receipt_64) == 64)
	testing.expect(t, align_of(PRISM_Profile_Receipt_64) == 64)
	testing.expect(t, size_of(PRISM_Thermo_Step_32) == 32)
	testing.expect(t, align_of(PRISM_Thermo_Step_32) == 16)
	testing.expect(t, size_of(Ocellus_Receipt) == 64)
	testing.expect(t, align_of(Ocellus_Receipt) == 64)
	testing.expect(t, size_of(PRISM_Observatory_Core) <= 32768)
}

@(test)
test_prism_chambers_p0_to_p6_and_live_non_mutation :: proc(t: ^testing.T) {
	mother := pr_make_mother()
	mh := pr_mother_sha256(&mother)
	core := new(PRISM_Observatory_Core)
	defer free(core)
	pr_core_reset(core, mh)

	p02 := pr_run_p0_p2(core)
	testing.expect(t, p02.all_ok)
	p3 := pr_run_p3(core)
	testing.expectf(t, p3.all_ok, "n6=(%d/%d, %d/%d, %d/%d, %d/%d) n8=(%d/%d, %d/%d, %d/%d) d=%v/%v",
		i64(p3.n6.r_mean.num), i64(p3.n6.r_mean.den),
		i64(p3.n6.d_opt.num), i64(p3.n6.d_opt.den),
		i64(p3.n6.a_seq.num), i64(p3.n6.a_seq.den),
		i64(p3.n6.a_rand.num), i64(p3.n6.a_rand.den),
		i64(p3.n8.d_opt.num), i64(p3.n8.d_opt.den),
		i64(p3.n8.a_seq.num), i64(p3.n8.a_seq.den),
		i64(p3.n8.a_rand.num), i64(p3.n8.a_rand.den),
		p3.n6.decouple_ok, p3.n8.decouple_ok)
	p4 := pr_run_p4(core)
	testing.expect(t, p4.all_ok)
	p56 := pr_run_p5_p6(core)
	testing.expect(t, p56.all_ok)

	tw := new(gw.GW_TinyWing)
	defer free(tw)
	gw.gw_tw_reset(tw, true, true, true, true)
	tile := new(cs.Chronospindle_Tile)
	defer free(tile)
	cs_m := cs.cs_make_mother()
	cs.cs_tile_reset(tile, &cs_m, cs.cs_mother_sha256(&cs_m))

	live := pr_run_live_adapters(core, tw, tile)
	testing.expect(t, live.all_ok && live.live_mutations == 0 && live.gw_sha_match && live.cs_sha_match)
	testing.expect(t, pr_mother_sha256(&mother) == mh)
}

@(test)
test_prism_zero_warm_allocs_128_sweeps :: proc(t: ^testing.T) {
	track: mem.Tracking_Allocator
	mem.tracking_allocator_init(&track, context.allocator)
	defer mem.tracking_allocator_destroy(&track)
	orig := context.allocator
	context.allocator = mem.tracking_allocator(&track)
	defer { context.allocator = orig }

	mother := pr_make_mother()
	mh := pr_mother_sha256(&mother)
	core := new(PRISM_Observatory_Core)
	defer free(core)
	pr_core_reset(core, mh)
	// Warmup once
	_ = pr_run_p0_p2(core)
	base := track.total_allocation_count
	for _ in 0..<128 {
		pr_core_reset(core, mh)
		_ = pr_run_p0_p2(core)
		_ = pr_run_p3(core)
		_ = pr_run_p4(core)
		_ = pr_run_p5_p6(core)
		core.sweep_count += 1
	}
	warm := track.total_allocation_count - base
	testing.expect(t, warm == 0)
	testing.expect(t, len(track.bad_free_array) == 0)
}
