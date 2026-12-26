package lacey_a009_tests

import "core:testing"
import h9 "../src"

@(test)
test_23_donors_and_transforms :: proc(t: ^testing.T) {
	cnt, ok := h9.verify_all_23_donors()
	testing.expect_value(t, cnt, 23)
	testing.expect(t, ok, "all 23 live frozen Odin donors must verify")

	f := u64(0x5A3C_96F0_A5C3_690F)
	// Cyclic C8 exact round-trip
	for sh in 0 ..< 8 {
		g := h9.apply_transform(f, .Cyclic_C8, u8(sh), 0)
		rt := h9.apply_inverse(g, .Cyclic_C8, u8(sh), 0)
		testing.expect_value(t, rt, f)
	}
	// GF(2) 6x6 basis involution
	for pm in 0 ..< 8 {
		g := h9.apply_transform(f, .GF2_Basis_6x6, u8(pm), 0)
		rt := h9.apply_inverse(g, .GF2_Basis_6x6, u8(pm), 0)
		testing.expect_value(t, rt, f)
	}
	// Affine XOR involution
	for mk in 0 ..< 64 {
		g := h9.apply_transform(f, .Affine_XOR, u8(mk), 0)
		rt := h9.apply_inverse(g, .Affine_XOR, u8(mk), 0)
		testing.expect_value(t, rt, f)
	}
	// Stabilizer orders
	testing.expect_value(t, h9.stabilizer_order_c8(0x5A5A_5A5A_5A5A_5A5A), 8)
	testing.expect_value(t, h9.stabilizer_order_c8(f), 1)
}
