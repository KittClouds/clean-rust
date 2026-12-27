package seven_law_minds_a002

import "core:testing"

@(test)
test_single_world_organism_and_six_causal_ablations :: proc(t: ^testing.T) {
	s := run_seven_law_minds_a002()
	testing.expect_value(t, s.a0_full.forage_a1_poison_leaked, u32(0))
	testing.expect_value(t, s.a0_full.act_a1_unseen_l1, i64(0))
	testing.expect_value(t, s.a0_full.act_a2_unseen_l1, i64(0))
	testing.expect_value(t, s.a0_full.mm_gw_a_sure_wires, u32(3))
	testing.expect_value(t, s.a0_full.mm_gw_b_sure_wires, u32(3))
	testing.expect_value(t, s.a0_full.cbwa_reg_a_models, u64(2))
	testing.expect_value(t, s.a0_full.cbwa_mixed_ab_models, u64(0))
	testing.expect_value(t, s.a0_full.graph_post_repair_l1, i64(0))
	testing.expect(t, s.a0_full.forage_post_verify_ok, "FORAGE must verify repaired graph")
	testing.expect_value(t, s.gates_ok, u32(7))
	testing.expect(t, s.all_ok, "Full organism + all 6 leave-one-organ-out ablations must pass")
}

@(test)
test_single_world_organism_determinism :: proc(t: ^testing.T) {
	s1 := run_seven_law_minds_a002()
	s2 := run_seven_law_minds_a002()
	testing.expect_value(t, s1.origin_root, s2.origin_root)
	testing.expect_value(t, s1.a0_full.origin_root, s2.a0_full.origin_root)
}
