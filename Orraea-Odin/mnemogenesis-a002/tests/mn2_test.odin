package mnemogenesis_a002_test

import "core:testing"
import mn2 "../src"

@(test)
test_i1_i5_investigations :: proc(t: ^testing.T) {
	rep := mn2.mn2_run_all()
	testing.expect(t, !rep.i1.a001_repro_f1_ok && !rep.i1.a001_repro_f2_ok, "I1 must reproduce Luz's a001 unmigrated bug")
	testing.expect(t, rep.i1.all_ok, "I1 coordinate migration & atomic rollback must pass")
	testing.expect(t, rep.i2.all_ok, "I2 full-payload seal must catch 6/6 tampers")
	testing.expect(t, rep.i3.all_ok, "I3 inductive-bias tax decomposition & EROTESIS must pass")
	testing.expect(t, rep.i4.all_ok, "I4 full lifecycle break-even & dead-end eviction must pass")
	testing.expect(t, rep.i5.all_ok, "I5 autonomous non-degenerate composition must pass")
	testing.expect(t, rep.all_ok, "all 5 MNEMOGENESIS-A002 investigations must pass")
}
