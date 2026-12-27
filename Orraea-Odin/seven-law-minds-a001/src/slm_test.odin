package seven_law_minds_a001

import "core:testing"

@(test)
test_seven_law_minds_all_10_reactions :: proc(t: ^testing.T) {
	r := run_seven_law_minds_a001()
	testing.expect(t, r.r01.ok, "R01 FORAGE->ACT failed")
	testing.expect(t, r.r02.ok, "R02 ACT<->MIMESIS failed")
	testing.expect(t, r.r03.ok, "R03 GWxACT failed")
	testing.expect(t, r.r04.ok, "R04 CREDIT Shapley failed")
	testing.expect(t, r.r05.ok, "R05 CREDIT repair -> FORAGE failed")
	testing.expect(t, r.r06.ok, "R06 CBWA x Quantum Mind bridge failed")
	testing.expect(t, r.r07.ok, "R07 Forensic audit GW+MM+CREDIT failed")
	testing.expect(t, r.r08.ok, "R08 Full 7-organ closed loop failed")
	testing.expect(t, r.r09.ok, "R09 Organ ablations failed")
	testing.expect(t, r.r10.ok, "R10 Five honest walls failed")
	testing.expect(t, r.all_ok, "All 10 reactions must pass")
}

@(test)
test_seven_law_minds_determinism :: proc(t: ^testing.T) {
	r1 := run_seven_law_minds_a001()
	r2 := run_seven_law_minds_a001()
	testing.expect_value(t, r1.origin_root, r2.origin_root)
	testing.expect_value(t, r1.r08.provenance_root, r2.r08.provenance_root)
}
