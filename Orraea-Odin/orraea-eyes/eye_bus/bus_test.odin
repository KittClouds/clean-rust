package eye_bus

import "core:testing"
import ar "../eye_arith"

@(test)
test_complementary_intervals_certify_only_after_join :: proc(t: ^testing.T) {
	a := Eye_Batch{header = {source_id=1, generation=7, scope_id=9, query_id=11, provenance_id=101, k=2}, count=4}
	b := Eye_Batch{header = {source_id=1, generation=7, scope_id=9, query_id=11, provenance_id=202, k=2}, count=4}
	a.items[0] = {candidate_id=0, lower=10, upper=14}
	a.items[1] = {candidate_id=1, lower=8, upper=11}
	a.items[2] = {candidate_id=2, lower=7, upper=9}
	a.items[3] = {candidate_id=3, lower=-1, upper=1}
	b.items[0] = {candidate_id=0, lower=9.5, upper=12}
	b.items[1] = {candidate_id=1, lower=9, upper=13}
	b.items[2] = {candidate_id=2, lower=6, upper=9.2}
	b.items[3] = {candidate_id=3, lower=-1, upper=1}
	testing.expect(t, !certify_ordered_topk(a.items[:], 2), "lane A alone leaves top-k boundary unresolved")
	testing.expect(t, !certify_ordered_topk(b.items[:], 2), "lane B alone leaves top-k boundary unresolved")
	joined := cooperative_intersect(&a, &b)
	testing.expect_value(t, joined.error, Eye_Error.None)
	testing.expect(t, joined.certified, "intersection certifies deterministic ordered top-k")
	testing.expect_value(t, joined.items[0].lower, 10.0)
	testing.expect_value(t, joined.items[1].upper, 11.0)
}

@(test)
test_128_prospective_cooperation_controls :: proc(t: ^testing.T) {
	summary := run_prospective_cooperation_control()
	testing.expect_value(t, summary.cases, 128)
	testing.expect_value(t, summary.lane_a_accepts, 0)
	testing.expect_value(t, summary.lane_b_accepts, 0)
	testing.expect_value(t, summary.joint_accepts, 64)
	testing.expect_value(t, summary.false_certificates, 0)
	testing.expect_value(t, summary.missed_positive, 0)
}

@(test)
test_cooperative_bus_refuses_binding_drift_and_empty_intersection :: proc(t: ^testing.T) {
	a := Eye_Batch{header = {source_id=1, generation=3, scope_id=4, query_id=5, provenance_id=1, k=1}, count=2}
	b := Eye_Batch{header = {source_id=1, generation=4, scope_id=4, query_id=5, provenance_id=2, k=1}, count=2}
	a.items[0] = {candidate_id=1, lower=4, upper=6}
	a.items[1] = {candidate_id=2, lower=0, upper=1}
	b.items = a.items
	testing.expect_value(t, cooperative_intersect(&a, &b).error, Eye_Error.Bad_Binding)
	b.header.generation = a.header.generation
	b.items[0] = {candidate_id=1, lower=8, upper=9}
	testing.expect_value(t, cooperative_intersect(&a, &b).error, Eye_Error.Empty_Intersection)
	b.items = a.items
	b.items[1].candidate_id = 99
	testing.expect_value(t, cooperative_intersect(&a, &b).error, Eye_Error.Bad_Binding)
}

@(test)
test_martyria_narcissus_and_explicit_denial :: proc(t: ^testing.T) {
	block: MARTYRIA_Block
	testing.expect_value(t, martyria_add_positive(&block, 55, 0, 7), Eye_Error.None)
	testing.expect(t, martyria_positive(&block, 7), "positive witness retained")
	testing.expect_value(t, martyria_add_positive(&block, 55, 1, 7), Eye_Error.Duplicate_Origin)
	testing.expect_value(t, martyria_add_denial(&block, 7), Eye_Error.None)
	testing.expect(t, !martyria_positive(&block, 7), "explicit denial is not silently merged into positive support")
	testing.expect_value(t, martyria_add_positive(&block, 56, 1, 9), Eye_Error.None)
	testing.expect(t, martyria_positive(&block, 9), "independent origin remains admissible")
}

@(test)
test_transcript_guard_detects_four_secret_dependent_leaks :: proc(t: ^testing.T) {
	controls := [?]Transcript_Entry{
		{permitted_view=1, action_id=10, stopping_time=3, secret_tag=0},
		{permitted_view=1, action_id=11, stopping_time=3, secret_tag=1},
		{permitted_view=2, action_id=20, stopping_time=4, secret_tag=0},
		{permitted_view=2, action_id=20, stopping_time=5, secret_tag=1},
		{permitted_view=3, action_id=30, stopping_time=6, secret_tag=0},
		{permitted_view=3, action_id=31, stopping_time=7, secret_tag=1},
		{permitted_view=4, action_id=40, stopping_time=8, secret_tag=0},
		{permitted_view=4, action_id=41, stopping_time=9, secret_tag=1},
	}
	bad := public_transcript_guard(controls[:])
	testing.expect_value(t, bad.pairs_checked, 4)
	testing.expect_value(t, bad.violations, 4)
	clean := controls
	for i in 0 ..< len(clean) {
		if i%2 == 1 {
			clean[i].action_id = clean[i-1].action_id
			clean[i].stopping_time = clean[i-1].stopping_time
		}
	}
	good := public_transcript_guard(clean[:])
	testing.expect_value(t, good.violations, 0)
}

@(test)
test_duplicate_entity_handles_do_not_crowd_battle_slots :: proc(t: ^testing.T) {
	workspace: Eye_Workspace
	for i in 0 ..< 40 {
		entity := u64(i/2 + 1)
		occurrence := u64(i + 1)
		err := eye_workspace_offer(&workspace, entity, occurrence, u64(100+i))
		testing.expect_value(t, err, Eye_Error.None)
	}
	testing.expect_value(t, workspace.count, u8(20))
	for i in 0 ..< 20 {
		testing.expect_value(t, workspace.battle[i].occurrence_count, u8(2))
	}
	testing.expect_value(t, workspace.battle[0].occurrence_ids[1], u64(2))
	testing.expect_value(t, workspace.battle[0].witness_ids[1], u64(101))
}

@(test)
test_gear_stamp_does_not_promote_razor_to_iron :: proc(t: ^testing.T) {
	iron := ar.Gear_Stamp{mode=.Iron_Exact, calibration_id=0}
	razor := ar.Gear_Stamp{mode=.Razor_Conformal, calibration_id=77}
	testing.expect(t, ar.gear_stamp_may_authorize_exact(iron), "iron exact is authoritative by default")
	testing.expect(t, !ar.gear_stamp_may_authorize_exact(razor), "razor cannot impersonate iron exact")
	testing.expect(t, ar.gear_stamp_is_calibrated_razor(razor), "calibrated razor remains visibly stamped")
}
