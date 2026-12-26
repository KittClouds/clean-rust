package synaptogenesis_a003

import "core:mem"
import "core:testing"

@(test)
test_cap_struct_layouts :: proc(t: ^testing.T) {
	testing.expect_value(t, size_of(Cap_Factor), 26)
	testing.expect_value(t, size_of(Cap_Sparse_E), 770)
	testing.expect_value(t, size_of(Cap_Omega), 32)
	testing.expect_value(t, size_of(Cap_Joint_LR), 192)
	testing.expect_value(t, size_of(Cap_Receipt_64), 64)
	testing.expect_value(t, align_of(Cap_Receipt_64), 64)
	// Confirm total Cap_Model stays compact (no hidden dense matrix).
	testing.expect(t, size_of(Cap_Model) < 1100, "Cap_Model should be compact without dense matrix")
}

@(test)
test_cap_exact_conservation_roundtrip :: proc(t: ^testing.T) {
	w: Cap_World
	cap_build_world(&w, .S1_SHARED_LAW_EXC, 0xCAFE_BEEF_1234)
	m: Cap_Model
	for a in 0..<CAP_N {
		for b in 0..<CAP_N {
			if !w.is_test[a][b] {
				cap_observe_online(&m, a, b, i32(w.c_p1[a][b]), false)
			}
		}
	}
	snap0: [CAP_N][CAP_N]i32
	cap_snapshot_omega(&m, &snap0)
	e_count_0 := m.e.count

	// Crystallize up to 2 factors and verify exact 0 drift on Omega.
	c1 := cap_try_crystallize_step(&m, true, false)
	testing.expect(t, c1, "expected at least 1 factor crystallized on S1")
	testing.expect_value(t, cap_verify_omega(&m, &snap0), u32(0))
	_ = cap_try_crystallize_step(&m, true, false)
	testing.expect_value(t, cap_verify_omega(&m, &snap0), u32(0))

	// Reverse ALL active factors back into E on Omega — must restore exact initial count & 0 drift!
	for i in 0..<CAP_MAX_F {
		if Cap_Factor_State(m.factors[i].state) == .ACTIVE {
			testing.expect(t, cap_reverse_factor(&m, i), "reverse must succeed")
		}
	}
	testing.expect_value(t, cap_verify_omega(&m, &snap0), u32(0))
	testing.expect_value(t, m.e.count, e_count_0)
	for a in 0..<CAP_N {
		for b in 0..<CAP_N {
			if cap_omega_has(&m.omega, a, b) {
				testing.expect_value(t, cap_e_get(&m.e, a, b), w.c_p1[a][b])
			}
		}
	}

	// Re-awaken sheltered factors and verify 0 drift again!
	testing.expect(t, cap_try_wake_sheltered(&m), "expected sheltered factor wake")
	testing.expect_value(t, cap_verify_omega(&m, &snap0), u32(0))
	testing.expect_value(t, m.conserve_drifts, u32(0))
}

@(test)
test_cap_pure_noise_refusal :: proc(t: ^testing.T) {
	// Across 8 random noise matrices, ONLINE_CAP_FULL must refuse spurious crystallization!
	total_births: u32 = 0
	for si in 0..<8 {
		w: Cap_World
		cap_build_world(&w, .S2_PURE_NOISE_REFUSE, 0x9999_0001 + u64(si) * 77)
		m: Cap_Model
		jlr: Cap_Joint_LR
		cap_run_one_phase_stream(&m, &jlr, .ONLINE_CAP_FULL, &w.c_p1, &w.is_test, 0x42 + u64(si), 2, false)
		total_births += m.births
		testing.expect_value(t, m.conserve_drifts, u32(0))
	}
	testing.expect_value(t, total_births, u32(0))
}

@(test)
test_cap_zero_warm_allocs_and_recurring_wake :: proc(t: ^testing.T) {
	// Zero heap allocations during 10,000 online prediction/observation calls!
	track: mem.Tracking_Allocator
	mem.tracking_allocator_init(&track, context.allocator)
	defer mem.tracking_allocator_destroy(&track)
	orig := context.allocator
	context.allocator = mem.tracking_allocator(&track)
	defer { context.allocator = orig }

	allocs_before := track.total_allocation_count
	w: Cap_World
	cap_build_world(&w, .S6_RECURRING_LAW_WAKE, 0xA003_5EED)
	m: Cap_Model
	jlr: Cap_Joint_LR
	cap_run_one_phase_stream(&m, &jlr, .ONLINE_CAP_FULL, &w.c_p1, &w.is_test, 0x11, 3, false)
	cap_run_one_phase_stream(&m, &jlr, .ONLINE_CAP_FULL, &w.c_p2, &w.is_test, 0x22, 3, false)
	cap_run_one_phase_stream(&m, &jlr, .ONLINE_CAP_FULL, &w.c_p3, &w.is_test, 0x33, 1, false)
	acc: i32 = 0
	for i in 0..<10000 {
		acc ~= cap_pred(&m, i & 15, (i >> 4) & 15)
	}
	_ = acc

	testing.expect_value(t, track.total_allocation_count - allocs_before, 0)
	testing.expect_value(t, len(track.allocation_map), 0)
	testing.expect_value(t, len(track.bad_free_array), 0)
	testing.expect_value(t, m.conserve_drifts, u32(0))
	testing.expect(t, m.reversals >= 1, "expected at least 1 conservation-exact reversal on F1->F2")
	testing.expect(t, m.wakes >= 1, "expected at least 1 sheltered wake on F2->F1")
}
