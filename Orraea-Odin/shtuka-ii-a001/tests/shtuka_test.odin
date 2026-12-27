package shtuka_test

import s2 "../src"
import "core:testing"

@(test)
test_triangular_quad_exact_bijection_16 :: proc(t: ^testing.T) {
	for x in u8(0) ..< 16 {
		y := s2.apply_quad_fwd(x)
		rec := s2.apply_prim(.QUAD_INV, y)
		testing.expect_value(t, rec, x)
	}
}

@(test)
test_sole_palindromia_fossil_no_shadow_exact_roundtrip :: proc(t: ^testing.T) {
	e := s2.Expr3{len = 3, ops = {.QUAD_INV, .SWAP_PAIRS, .MASK_A}}
	slot := s2.sole_fossil_seal(e, 32)
	testing.expect(t, slot.valid, "sole fossil must be valid")
	// Verify size: ONLY valid + horizon + 32 B planes (ZERO plaintext Expr3 fields!)
	testing.expect(t, size_of(s2.Sole_Pal_Fossil) <= 48, "sole fossil must hold no shadow copy")
	rec, berr, ok := s2.sole_fossil_rewind(&slot)
	testing.expect(t, ok, "sole fossil rewind must succeed")
	testing.expect_value(t, berr, 0)
	testing.expect_value(t, rec, e)
	// Tampering 1 bit in evolved planes MUST be detected by CRC!
	slot.evolved[0] ~= 1
	_, berr2, ok2 := s2.sole_fossil_rewind(&slot)
	testing.expect(t, !ok2 && berr2 > 0, "1-bit tamper in evolved planes must fail CRC")
}

@(test)
test_s02_normalizer_all_three_regimes_present :: proc(t: ^testing.T) {
	rep := s2.run_s02_observatory()
	has_id, has_part, has_disj := false, false, false
	for r in rep.norm_rows {
		switch r.regime_full {
		case .IDENTICAL:       has_id = true
		case .PARTIAL_OVERLAP: has_part = true
		case .DISJOINT:        has_disj = true
		}
	}
	testing.expect(t, has_id && has_part && has_disj, "all 3 normalizer regimes (IDENTICAL, PARTIAL, DISJOINT) must be witnessed")
	testing.expect(t, rep.order_dep_enab > 0, "must find strict order-dependent enablement targets")
}

@(test)
test_s05_factorial_invariants :: proc(t: ^testing.T) {
	tx := [5]u8{3, 3, 2, 3, 1}
	rel := [5]bool{true, true, true, true, false}
	for sg in 0 ..< 4 {
		for m in 0 ..< 8 {
			row := s2.run_s05_bus_arm(0, s2.Bus_Siege4(sg), u8(m), tx, rel, 100, 900, u64(sg * 8 + m + 1))
			testing.expect_value(t, row.gel_ledger_err, i64(0))
			testing.expect_value(t, row.backscattered, 0)
			testing.expect_value(t, row.elz_prob_ppm, u32(1_000_000))
			if m == 0 { testing.expect_value(t, row.delivered, 0) }
		}
	}
}
