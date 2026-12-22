package jesternomics_a002

import "core:mem"
import "core:testing"

@(test)
test_jn2_struct_abi :: proc(t: ^testing.T) {
	testing.expect(t, size_of(Shock_Echo_State_32) == 32 && align_of(Shock_Echo_State_32) == 32)
	testing.expect(t, size_of(Warper_Guard_Desc_32) == 32 && align_of(Warper_Guard_Desc_32) == 32)
	testing.expect(t, size_of(Eighth_Chair_State_256) <= 256 && align_of(Eighth_Chair_State_256) == 64)
	testing.expect(t, size_of(Question_Seed_16) == 16 && align_of(Question_Seed_16) == 16)
	testing.expect(t, size_of(Jester_A002_Core) <= 32768)
}

@(test)
test_jn2_warper_and_foreign_basics :: proc(t: ^testing.T) {
	ws := new(JN2_Math_WS)
	defer free(ws)
	jn2_build_math_ws(ws)
	w := jn2_run_trial2_warper(ws)
	testing.expect(t, w.hom_and_admitted && w.hom_or_refused)
	testing.expect(t, w.deep_solved == 120 && w.deep_total == 120 && w.combined_270 == 270)
	testing.expect(t, w.recover_errors == 0)

	bank := jn2_build_j06_bank()
	testing.expect(t, len(bank) == 96)
	j6_s := [2]u64{75000, 75001}
	st6 := jn2_run_j06_seeds(j6_s[:])
	testing.expect(t, st6.errors == 0)
}

@(test)
test_jn2_zero_warm_alloc_256_cycles :: proc(t: ^testing.T) {
	track: mem.Tracking_Allocator
	mem.tracking_allocator_init(&track, context.allocator)
	defer mem.tracking_allocator_destroy(&track)
	alloc := mem.tracking_allocator(&track)

	ws := new(JN2_Math_WS, alloc)
	defer free(ws, alloc)
	jn2_build_math_ws(ws)

	c0 := track.total_allocation_count
	b0 := track.total_memory_allocated
	sink: u64 = 0
	for i in 0..<256 {
		sink += jn2_shock_episode(u64(117000 + i), u64(200000 + i), 6, .Blind_Hitset_V2).full_cpu_cost
	}
	testing.expect(t, sink > 0)
	testing.expect(t, track.total_allocation_count == c0)
	testing.expect(t, track.total_memory_allocated == b0)
	testing.expect(t, len(track.bad_free_array) == 0)
}
