package mnemosyne_bc01

import "core:testing"

@(test)
test_a003_revision02_rat128_selective_suffix_matches_cold_replay :: proc(t: ^testing.T) {
	history := [2]i8{0, 1}
	selective := rat128_replay_with_retraction(history[:], 1, 1)
	cold := rat128_replay_with_retraction(history[:], 1, 0)
	testing.expect(t, selective.status == .Ok && cold.status == .Ok, "selective and cold replay both complete")
	testing.expect(t, rat_equal(selective.prediction, Rat128{15, 32}), "selective suffix replay yields exact 15/32 after retracting the second observation")
	testing.expect(t, rat_equal(selective.posterior_z1, cold.posterior_z1) && rat_equal(selective.prediction, cold.prediction), "retained prefix plus replayed suffix equals cold full-history recomputation")
	before, _ := rat_cmp(Rat128{15, 28}, Rat128{1, 2})
	after, _ := rat_cmp(selective.prediction, Rat128{1, 2})
	testing.expect(t, before > 0 && after < 0, "selective retraction flips viability across one half")
}
