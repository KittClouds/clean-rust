package metaplastica_a003

import "core:testing"

@(test)
test_palingenesis_full_suite :: proc(t: ^testing.T) {
	rep := run_metaplastica_a003()
	testing.expect(t, rep.core_bytes <= 65536, "Charged core must fit strictly within 64 KiB")
	testing.expect(t, rep.mp8.ok,  "MP8 Anchor Succession must pass")
	testing.expect(t, rep.mp9.ok,  "MP9 False Metamorphosis (5 populations + twins) must pass")
	testing.expect(t, rep.mp10.ok, "MP10 Selective Membrane (signed leases + 10 controls) must pass")
	testing.expect(t, rep.mp11.ok, "MP11 Acquired Immune Memory (4 arms + net win) must pass")
	testing.expect(t, rep.mp12.ok, "MP12 Developmental Algebra (A/B/C + Kahn savings) must pass")
	testing.expect(t, rep.mp13.ok, "MP13 Reversible Commutators + Irreversible Scars must pass")
	testing.expect(t, rep.mp14.ok, "MP14 EXUVIA Bridge (0xA5 molt under live attack) must pass")
	testing.expect(t, rep.all_ok && rep.passed_cnt == 7, "All 7 PALINGENESIS crucibles must pass")
}

@(test)
test_palingenesis_determinism_and_conservation :: proc(t: ^testing.T) {
	r1 := run_metaplastica_a003()
	r2 := run_metaplastica_a003()
	testing.expect_value(t, r1.origin_root, r2.origin_root)
	testing.expect_value(t, r1.mp10.max_ledger_err, i64(0))
	testing.expect_value(t, r1.mp13.track_b_max_led_err, i64(0))
	testing.expect_value(t, r1.mp14.max_ledger_err, i64(0))
	testing.expect_value(t, r1.mp9.pop4_obs_identical, true)
	testing.expect_value(t, r1.mp14.workspace_wiped_exact, true)
}
