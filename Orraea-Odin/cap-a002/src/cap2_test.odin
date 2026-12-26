package cap_a002

import "core:testing"

@(test)
test_cap2_exact_conservation_and_reversal :: proc(t: ^testing.T) {
	dims := [3]u8{16, 32, 64}
	for nd in dims {
		m: Cap2_Model
		cap2_init(&m, nd)
		for a in 0 ..< 8 {
			for b in 0 ..< 8 {
				ua: i32 = 1 if (a & 1) == 0 else -1
				vb: i32 = 1 if (b < 4) else -1
				_, ok := cap2_observe(&m, a, b, 10 * ua * vb)
				testing.expect(t, ok, "observe must succeed")
			}
		}
		acc, saved := cap2_try_autonomous_crystallize(&m)
		testing.expect(t, acc, "rank-1 law must be autonomously crystallized")
		testing.expect(t, saved > 0, "MDL must save positive bits")
		testing.expect_value(t, m.conserve_drifts, u32(0))
		testing.expect_value(t, m.e.count, u16(0))

		testing.expect(t, cap2_reverse(&m, 0), "reverse must succeed")
		testing.expect_value(t, m.conserve_drifts, u32(0))
		testing.expect_value(t, m.e.count, u16(64))

		testing.expect(t, cap2_wake(&m, 0), "wake must succeed")
		testing.expect_value(t, m.conserve_drifts, u32(0))
		testing.expect_value(t, m.e.count, u16(0))
	}
}

@(test)
test_cap2_noise_refusal_and_overflow_rollback :: proc(t: ^testing.T) {
	m: Cap2_Model
	cap2_init(&m, 16)
	s: u64 = 0x1234_5678
	for a in 0 ..< 8 {
		for b in 0 ..< 8 {
			s += 0x9E37_79B9_7F4A_7C15
			z := s
			z = (z ~ (z >> 30)) * 0xBF58_476D_1CE4_E5B9
			z = (z ~ (z >> 27)) * 0x94D0_49BB_1331_11EB
			z = z ~ (z >> 31)
			v := i32(1) if (z & 1) == 0 else i32(-1)
			_, _ = cap2_observe(&m, a, b, v)
		}
	}
	acc, _ := cap2_try_autonomous_crystallize(&m)
	testing.expect(t, !acc, "noise must be refused by MDL gate")
	testing.expect_value(t, m.births, u32(0))

	m2: Cap2_Model
	cap2_init(&m2, 16)
	_, _ = cap2_observe(&m2, 0, 0, 32700)
	before := m2.e
	bad_f := Cap2_Factor{u_mask = 1, u_bits = 0, v_mask = 1, v_bits = 1, scale = 1000, n_dim = 16}
	_, ok := cap2_crystallize(&m2, bad_f)
	testing.expect(t, !ok, "overflowing factor must be rejected")
	testing.expect(t, m2.rollbacks > 0, "rollback counter must increment")
	testing.expect_value(t, cap2_e_get(&m2.e, 0, 0), cap2_e_get(&before, 0, 0))
}
