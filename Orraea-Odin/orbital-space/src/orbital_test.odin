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

@(test)
test_o6_astrolabe_sextant_exactness_and_warm_allocation :: proc(t: ^testing.T) {
	r := run_o6()
	testing.expect(t, r.quotient_exact, "O6 train-only quotient math and dense whitening parity")
	testing.expect(t, r.role_lift_exact, "O6 entity-centered role subspace and strict B4 lift")
	testing.expect(t, r.astrolabe_exact, "O6 antipode-safe probes, unframed cosine floor, and full-pool weight gate")
	testing.expect(t, r.sextant_exact, "O6 exact Sextant top-10 parity on structured and isotropic DEV-shaped fixtures")
	testing.expect(t, r.u1_exact, "O6 exact U(1) top-10 on five phase/radius distributions")
	testing.expect(t, r.consensus_exact, "O6 multi-path attractor keeps coherent and contested evidence distinct")
	testing.expect(t, r.warm_allocations == 0 && r.bad_frees == 0, "O6 zero warm allocations and bad frees across five search entry points")
	testing.expect(t, r.false_exclusions == 0, "O6 no false exclusions")
	testing.expect(t, r.structured_skipped*2 >= r.structured_total, "O6 structured item skip ratio at least 0.50")
}

