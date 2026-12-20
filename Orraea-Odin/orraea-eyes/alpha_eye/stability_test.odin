package alpha_eye

import "core:testing"
import "core:mem"
import cc "../chiasma_core"

@(test)
test_normal_fan_ball_and_10k_shift_containment :: proc(t: ^testing.T) {
	pairs := [?]Normal_Fan_Pair{
		{winner_id=4, challenger_id=7, margin_lower=0.5, difference_norm_hi=2.0},
		{winner_id=4, challenger_id=8, margin_lower=1.0, difference_norm_hi=1.0},
	}
	ball, err := normal_fan_stability_ball(pairs[:])
	testing.expect_value(t, err, Stability_Error.None)
	testing.expect(t, ball.valid && ball.radius < 0.25 && ball.radius > 0.249999, "radius is the conservative minimum margin-to-sensitivity ratio")
	testing.expect_value(t, ball.wall_winner_id, u64(4))
	testing.expect_value(t, ball.wall_challenger_id, u64(7))
	for i in 0 ..< 10_000 {
		delta := f64(i%2499+1)/10_000.0
		testing.expect(t, stability_ball_contains(ball, delta), "all sub-radius shifts remain inside the certified ball")
	}
	testing.expect(t, !stability_ball_contains(ball, ball.radius), "the open stability boundary fails closed")
	for i in 0 ..< 10_000 {
		step := ball.radius*f64(i)/10_000.0
		gap0 := pairs[0].margin_lower-pairs[0].difference_norm_hi*step
		gap1 := pairs[1].margin_lower-pairs[1].difference_norm_hi*step
		testing.expect(t, gap0 > 0 && gap1 > 0, "all sampled query shifts preserve the original winner inside the certified ball")
	}
	boundary_step := ball.radius+1.0e-6
	boundary_gap0 := pairs[0].margin_lower-pairs[0].difference_norm_hi*boundary_step
	boundary_gap1 := pairs[1].margin_lower-pairs[1].difference_norm_hi*boundary_step
	testing.expect(t, boundary_gap0 < 0 && boundary_gap1 > 0, "the recorded wall pair is the first pair crossed outside the stability ball")
	testing.expect_value(t, ball.wall_winner_id, u64(4))
	testing.expect_value(t, ball.wall_challenger_id, u64(7))
}

@(test)
test_sparse_frontier_survives_100_route_disjoint_changes :: proc(t: ^testing.T) {
	pair := [?]Normal_Fan_Pair{{winner_id=11, challenger_id=12, margin_lower=1.0, difference_norm_hi=4.0}}
	ball, ball_err := normal_fan_stability_ball(pair[:])
	testing.expect_value(t, ball_err, Stability_Error.None)
	frontier := Proof_Frontier{
		birth_epoch=0, winner_id=11, runner_up_id=12,
		active_route=Route_Key{kind=1,id=10}, stability=ball,
		fence=cc.Lens_Fence{guard_mask=0b1,collapsed_mask=0b10,authority_mark=99},
		retained_lower_bound=0.125,
	}
	journal: Change_Journal
	for i in 1 ..= 100 {
		change := Sparse_Change{epoch=u64(i), entity_id=u64(100+i), route=Route_Key{kind=1,id=20}, before_bits=u32(i), after_bits=u32(i+1)}
		testing.expect_value(t, journal_append(&journal, change), Change_Error.None)
	}
	for _ in 0 ..< 10_000 {
		verdict := frontier_validate(frontier, &journal, Route_Key{kind=1,id=10}, 0.1, 0, 99)
		testing.expect_value(t, verdict, Frontier_Verdict.Preserve)
	}
	testing.expect_value(t, journal.count, u16(100))
}

@(test)
test_relevant_change_watermark_and_collapsed_facet_fail_closed :: proc(t: ^testing.T) {
	pair := [?]Normal_Fan_Pair{{winner_id=21, challenger_id=22, margin_lower=1.0, difference_norm_hi=2.0}}
	ball, _ := normal_fan_stability_ball(pair[:])
	frontier := Proof_Frontier{
		birth_epoch=4, winner_id=21, runner_up_id=22,
		active_route=Route_Key{kind=2,id=7}, stability=ball,
		fence=cc.Lens_Fence{guard_mask=0b1,collapsed_mask=0b100,authority_mark=5}, retained_lower_bound=0.25,
	}
	journal: Change_Journal
	journal.current_epoch = 4
	testing.expect_value(t, journal_append(&journal, Sparse_Change{epoch=5,entity_id=21,route=Route_Key{kind=2,id=7}}), Change_Error.None)
	testing.expect_value(t, frontier_validate(frontier,&journal,frontier.active_route,0.1,0,5), Frontier_Verdict.Recompute)
	testing.expect_value(t, frontier_validate(frontier,&journal,frontier.active_route,0.1,0b100,5), Frontier_Verdict.Fail_Closed)
	journal.retraction_watermark = 6
	testing.expect_value(t, frontier_validate(frontier,&journal,frontier.active_route,0.1,0,5), Frontier_Verdict.Fail_Closed)
}

@(test)
test_bad_normal_fan_margin_and_full_journal_refuse :: proc(t: ^testing.T) {
	bad_pair := [?]Normal_Fan_Pair{{winner_id=1,challenger_id=2,margin_lower=0,difference_norm_hi=1}}
	_, bad_err := normal_fan_stability_ball(bad_pair[:])
	testing.expect_value(t, bad_err, Stability_Error.Non_Positive_Margin)
	journal: Change_Journal
	for i in 0 ..< MAX_CHANGE_JOURNAL {
		err := journal_append(&journal, Sparse_Change{epoch=u64(i+1),entity_id=u64(i+1),route=Route_Key{kind=1,id=1}})
		testing.expect_value(t, err, Change_Error.None)
	}
	full_err := journal_append(&journal, Sparse_Change{epoch=999,entity_id=999,route=Route_Key{kind=1,id=1}})
	testing.expect_value(t, full_err, Change_Error.Full)
}

@(test)
test_warm_frontier_validation_allocates_nothing :: proc(t: ^testing.T) {
	pair := [?]Normal_Fan_Pair{{winner_id=31,challenger_id=32,margin_lower=1.0,difference_norm_hi=4.0}}
	ball, _ := normal_fan_stability_ball(pair[:])
	frontier := Proof_Frontier{
		birth_epoch=0,winner_id=31,runner_up_id=32,active_route=Route_Key{kind=1,id=8},
		stability=ball,fence=cc.Lens_Fence{guard_mask=1,collapsed_mask=2,authority_mark=7},retained_lower_bound=0.125,
	}
	journal: Change_Journal
	track: mem.Tracking_Allocator
	mem.tracking_allocator_init(&track,context.allocator)
	old_context := context
	context.allocator = mem.tracking_allocator(&track)
	before := track.total_allocation_count
	for _ in 0 ..< 1_000 {
		verdict := frontier_validate(frontier,&journal,frontier.active_route,0.1,0,7)
		if verdict != .Preserve { break }
	}
	after := track.total_allocation_count
	context = old_context
	testing.expect_value(t,after-before,i64(0))
	testing.expect_value(t,len(track.bad_free_array),0)
	testing.expect_value(t,len(track.allocation_map),0)
	mem.tracking_allocator_destroy(&track)
}
