package reality_sigma_tile

import "core:testing"

@(test)
test_rst_abi_and_smoke :: proc(t: ^testing.T) {
	testing.expect(t, size_of(RSig_Mother_64) == 64 && align_of(RSig_Mother_64) == 64, "RSig_Mother_64")
	testing.expect(t, size_of(RSig_Frame_64) == 64 && align_of(RSig_Frame_64) == 64, "RSig_Frame_64")
	testing.expect(t, size_of(RSig_State_64) == 64 && align_of(RSig_State_64) == 64, "RSig_State_64")
	testing.expect(t, size_of(RSig_Receipt_64) == 64 && align_of(RSig_Receipt_64) == 64, "RSig_Receipt_64")

	_, r, _, _, _ := rst_run_hillclimb(95001, 8)
	testing.expect(t, r.budget_viols == 0, "zero budget viols")
	testing.expect(t, r.winner_mean_pm >= r.a0_mean_pm, "winner must not lose to A0_ref")
}
