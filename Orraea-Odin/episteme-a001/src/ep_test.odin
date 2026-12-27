package episteme_a001

import "core:testing"

@(test)
test_episteme_all_8_campaigns :: proc(t: ^testing.T) {
	rep := run_episteme_a001()
	testing.expect(t, rep.e01.ok, "E01 ACULEUS failed")
	testing.expect(t, rep.e02.ok, "E02 PROGNOSIS failed")
	testing.expect(t, rep.e03.ok, "E03 RETROGNOSIS failed")
	testing.expect(t, rep.e04.ok, "E04 MENDACIUM failed")
	testing.expect(t, rep.e05.ok, "E05 CHRONOTOPIA failed")
	testing.expect(t, rep.e06.ok, "E06 JURISDICTION failed")
	testing.expect(t, rep.e07.ok, "E07 ECONOMIA failed")
	testing.expect(t, rep.e08.ok, "E08 LYING WORLD failed")
	testing.expect(t, rep.all_ok && rep.passed_cnt == 8, "EPISTEME-A001 expected 8/8 campaigns ok")
}

@(test)
test_episteme_determinism :: proc(t: ^testing.T) {
	r1 := run_episteme_a001()
	r2 := run_episteme_a001()
	testing.expect(t, r1.origin_root == r2.origin_root, "EPISTEME-A001 origin_root not deterministic")
	testing.expect(t, r1.e05.q8_camo_mutated == r2.e05.q8_camo_mutated, "E05 camo determinism mismatch")
	testing.expect(t, r1.e08.n2_multi_tile.l1_qst_deception_pm == r2.e08.n2_multi_tile.l1_qst_deception_pm, "E08 QST determinism mismatch")
}
