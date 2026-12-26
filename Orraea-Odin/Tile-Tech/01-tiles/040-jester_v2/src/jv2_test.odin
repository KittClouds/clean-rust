package jester_v2

import "core:testing"

@(test)
test_jv2_abi_and_aculeus :: proc(t: ^testing.T) {
	testing.expect(t, size_of(JV2_Mother_64) == 64 && align_of(JV2_Mother_64) == 64, "Mother")
	testing.expect(t, size_of(JV2_Probe_Frame_64) == 64 && align_of(JV2_Probe_Frame_64) == 64, "Frame")
	testing.expect(t, size_of(JV2_State_64) == 64 && align_of(JV2_State_64) == 64, "State")
	testing.expect(t, size_of(JV2_Receipt_64) == 64 && align_of(JV2_Receipt_64) == 64, "Receipt")
	testing.expect(t, size_of(JV2_Question_Seed_16) == 16, "QSeed")
	_, r, _, arms, win := jv2_run_suite(70001, 64)
	testing.expect(t, r.comm_false_uniq_v2 == 0, "zero false uniqueness under eps cert")
	testing.expect(t, arms[win].ghosts_caught == 192, "all 3 ghost families caught")
	testing.expect(t, arms[win].clean_overref == 0, "zero clean over-refusal")
}
