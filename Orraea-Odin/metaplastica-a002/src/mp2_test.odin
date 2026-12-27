package metaplastica_a002

import "core:testing"

@(test)
test_metaplastica_a002_full_suite :: proc(t: ^testing.T) {
	rep := run_metaplastica_a002()
	testing.expect(t, rep.core_bytes <= 65536, "Core must fit strictly within 64 KiB")
	testing.expect(t, rep.mp2v2.ok, "MP2V2 governor cure + Damkohler grid + slow-boil cliff must pass")
	testing.expect(t, rep.mp3v2.ok, "MP3V2 Bayliss vasoconstriction + Trojan Achilles heel + Dual-Layer must pass")
	testing.expect(t, rep.mp6.ok, "MP6 unified 24-schedule ANTINOMIA developmental compiler must pass")
	testing.expect(t, rep.mp7.ok, "MP7 plasticity holonomy chiral scar + null control must pass")
	testing.expect(t, rep.all_ok && rep.passed_cnt == 4, "All 4 hillclimb crucibles must pass")
}

@(test)
test_metaplastica_a002_determinism_and_conservation :: proc(t: ^testing.T) {
	r1 := run_metaplastica_a002()
	r2 := run_metaplastica_a002()
	testing.expect_value(t, r1.origin_root, r2.origin_root)
	testing.expect_value(t, r1.mp2v2.max_ledger_err, i64(0))
	testing.expect_value(t, r1.mp3v2.max_ledger_err, i64(0))
	testing.expect_value(t, r1.mp6.max_ledger_err, i64(0))
	testing.expect_value(t, r1.mp7.max_ledger_err, i64(0))
	// Verify MP6 permutation table has 24 unique permutations of {0,1,2,3}
	seen: [256]bool
	for p in 0 ..< 24 {
		o := MP6_PERMS[p]
		mask := (u8(1) << o[0]) | (u8(1) << o[1]) | (u8(1) << o[2]) | (u8(1) << o[3])
		testing.expect_value(t, mask, u8(0x0F))
		code := int(o[0]) | (int(o[1]) << 2) | (int(o[2]) << 4) | (int(o[3]) << 6)
		testing.expect(t, !seen[code], "Duplicate permutation detected in MP6_PERMS")
		seen[code] = true
	}
}
