package syn2_tests

import "core:testing"
import syn "../src"

@(test)
test_pass_b_exact_bv_0_0_14 :: proc(t: ^testing.T) {
	env := syn.syn2_env_init(7, 7, -7)
	bill: syn.Syn2_Bill
	b0 := syn.syn2_sign_probe(&env, 1, &bill)
	b1 := syn.syn2_sign_probe(&env, 2, &bill)
	bx := syn.syn2_sign_probe(&env, 3, &bill)
	testing.expect_value(t, b0, i64(0))
	testing.expect_value(t, b1, i64(0))
	testing.expect_value(t, bx, i64(14))
	v_hat, ok := syn.syn2_reconstruct_v([3]i64{b0, b1, bx}, &bill)
	testing.expect(t, ok)
	testing.expect_value(t, v_hat, [3]i64{7, 7, -7})
	testing.expect(t, syn.syn2_check_live_walshveil(7))
}

@(test)
test_pass_c_witness_and_mutations :: proc(t: ^testing.T) {
	caught, total, _ := syn.syn2_run_mutation_tests()
	testing.expect_value(t, caught, total)
	ambig, h := syn.syn2_incomplete_has_nullspace_ambiguity([3]i64{1, 1, 1})
	testing.expect(t, ambig)
	testing.expect_value(t, h, [3]i64{1, 1, -1})
}

@(test)
test_pass_h_coldh_full_diag_continuation :: proc(t: ^testing.T) {
	st := syn.Syn2_Diag_State{adj_mask = 0x2, colors = {0, 1, 0, 0}, b_vec = {0, 0, 14}, v_hat = {7, 7, -7}, basis_mask = 0x7, epoch = 3, pending_probe = 0, rng_state = 999, op_calls = 6}
	ch := syn.syn2_run_coldh_continuation(&st)
	testing.expect(t, ch.verified)
}
