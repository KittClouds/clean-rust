package orbital_space

import "core:testing"

@(test)
test_o1_quaternion_fiber_and_identity :: proc(t: ^testing.T) {
	testing.expect(t, run_o1(), "O1 identity, exact fiber algebra, zero bias, invalid state and display-only Hopf map")
}

@(test)
test_o2_operators_and_directed_departure :: proc(t: ^testing.T) {
	testing.expect(t, run_o2(), "O2 inverse, directed departure, noncommutative composition, low-rank map and role/template control")
}

@(test)
test_o3_connection_gauge_and_sheaf :: proc(t: ^testing.T) {
	testing.expect(t, run_o3(), "O3 gauge-covariant transport, facet recruitment and sheaf consistency")
}

@(test)
test_o4_holonomy_and_tree_guard :: proc(t: ^testing.T) {
	testing.expect(t, run_o4(), "O4 twist, Bargmann orientation, loop commutator and tree honesty guard")
}

@(test)
test_o5_attractors_pack_and_warm_allocation :: proc(t: ^testing.T) {
	pass, corruptions, warm := run_o5()
	testing.expect(t, pass, "O5 four attractor regimes, pack integrity and warm allocations")
	testing.expect(t, corruptions == 7, "O5 all seven corruption/truncation/extension probes rejected")
	testing.expect(t, warm == 0, "O5 zero warm allocations")
}

