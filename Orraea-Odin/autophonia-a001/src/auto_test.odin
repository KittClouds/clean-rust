package autophonia_a001

import "core:testing"

@(test)
test_autophonia_all_6_crucibles :: proc(t: ^testing.T) {
	rep := run_autophonia_a001()
	testing.expect(t, rep.core_bytes <= 65536, "Autophonia_Core exceeded 64 KiB budget")
	testing.expect(t, rep.a1.ok, "A1 Sparse Modular World failed")
	testing.expect(t, rep.a2.ok, "A2 Local Law Shift failed")
	testing.expect(t, rep.a3.ok, "A3 Cyclic Frustration failed")
	testing.expect(t, rep.a4.ok, "A4 Emergent Recurrence Under Occlusion failed")
	testing.expect(t, rep.a5.ok, "A5 Skewed Clocks & Topology Transfer failed")
	testing.expect(t, rep.a6.ok, "A6 Dense K_8 Achilles' Heel Boundary failed")
	testing.expect(t, rep.all_ok && rep.passed_cnt == 6, "AUTOPHONIA-A001 expected 6/6 crucibles ok")
}

@(test)
test_autophonia_determinism_and_conservation :: proc(t: ^testing.T) {
	r1 := run_autophonia_a001()
	r2 := run_autophonia_a001()
	testing.expect(t, r1.origin_root == r2.origin_root, "AUTOPHONIA-A001 origin_root not deterministic")
	testing.expect(t, r1.a1.max_ledger_err == 0 && r1.a4.max_ledger_err == 0, "Energy conservation ledger drift non-zero")
	testing.expect(t, r1.a3.auto_false_certs == 0, "False global certification detected")
}
