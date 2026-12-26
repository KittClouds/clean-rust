package jester_echo_v2

import "core:testing"

@(test)
test_je2_abi_and_suite :: proc(t: ^testing.T) {
	testing.expect(t, size_of(JE2_Mother_64) == 64 && align_of(JE2_Mother_64) == 64, "Mother")
	testing.expect(t, size_of(JE2_Law_Lease_64) == 64 && align_of(JE2_Law_Lease_64) == 64, "Lease")
	testing.expect(t, size_of(JE2_State_64) == 64 && align_of(JE2_State_64) == 64, "State")
	testing.expect(t, size_of(JE2_Receipt_64) == 64 && align_of(JE2_Receipt_64) == 64, "Receipt")
	_, r, _, _, _ := je2_run_suite(80001, 128)
	testing.expect(t, r.corrupt_writes == 0, "zero corrupt writes")
	testing.expect(t, r.aba_reauth_ok == 128 && r.aba_zero_relearn == 128, "ABA reauth")
	testing.expect(t, r.winner_blowups == 0, "winner zero blowups")
	testing.expect(t, r.winner_evals < r.always_echo_evals, "winner saves eval rent vs AlwaysEcho")
}
