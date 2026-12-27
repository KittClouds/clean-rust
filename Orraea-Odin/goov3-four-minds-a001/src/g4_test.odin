package goov3_four_minds_a001

import "core:testing"

@(test)
test_goov3_four_minds_all_15_combos_and_conservation :: proc(t: ^testing.T) {
	r := run_goov3_four_minds_a001()
	testing.expect(t, r.c01.ok, "C01 GW->GOO_CLAD->PW failed")
	testing.expect(t, r.c02.ok, "C02 GW->GOO_PORE->MM failed")
	testing.expect(t, r.c03.ok, "C03 GW->GOO_CLAD->SL failed")
	testing.expect(t, r.c04.ok, "C04 PW<->GOO<->MM failed")
	testing.expect(t, r.c05.ok, "C05 PW->GOO_CLAD->SL failed")
	testing.expect(t, r.c06.ok, "C06 MM<->GOO_CLAD<->SL failed")
	testing.expect(t, r.c07.ok, "C07 (GW+PW)->GOO_CLAD->MM failed")
	testing.expect(t, r.c08.ok, "C08 GW->GOO_PORE->MM->SL failed")
	testing.expect(t, r.c09.ok, "C09 PW->GOO->MM->SL failed")
	testing.expect(t, r.c10.ok, "C10 (GW+PW)->GOO->SL_MoE failed")
	testing.expect(t, r.c11.ok, "C11 Full 4-Tile Diamond in GOO V3 failed")
	testing.expect(t, r.c12.ok, "C12 Order Reversal failed")
	testing.expect(t, r.c13.ok, "C13 Closed Ouroboros Loop failed")
	testing.expect(t, r.c14.ok, "C14 V3 Media & Fault Torture failed")
	testing.expect(t, r.c15.ok, "C15 Four Honest Adversarial Walls failed")
	testing.expect_value(t, r.max_abs_lerr, i64(0))
	testing.expect(t, r.all_ok, "Full 15-combo GOO V3 suite must pass")
}

@(test)
test_goov3_four_minds_determinism :: proc(t: ^testing.T) {
	r1 := run_goov3_four_minds_a001()
	r2 := run_goov3_four_minds_a001()
	testing.expect_value(t, r1.origin_root, r2.origin_root)
	testing.expect_value(t, r1.c11.v3_root, r2.c11.v3_root)
	testing.expect_value(t, r1.c07.pokes_with_borrow, r2.c07.pokes_with_borrow)
}
