package dynamic_eye

import "core:mem"
import "core:testing"

search_fixture_50k: [50_000]Search_Item

@(test)
test_multilane_screen_returns_exact_top_ten_from_50k :: proc(t: ^testing.T) {
	for i in 0 ..< len(search_fixture_50k) {
		search_fixture_50k[i] = {entity_id=u64(i+1), occurrence_id=u64(i+1), upper_score=f64((i*7_919)%50_000)}
	}
	lanes: [4][]Search_Item
	for lane in 0 ..< 4 {
		start := lane*12_500
		lanes[lane] = search_fixture_50k[start:start+12_500]
	}
	workspace: Search_Workspace
	result := search_topk_multilane(lanes, 10, &workspace)
	testing.expect_value(t, result.err, Search_Error.None)
	testing.expect_value(t, result.items_scanned, 50_000)
	testing.expect_value(t, result.count, 10)
	for i in 0 ..< 10 {
		testing.expect_value(t, workspace.battle[i].upper_score, f64(49_999-i))
		testing.expect_value(t, workspace.battle[i].lane_id, u8((int(workspace.battle[i].entity_id)-1)/12_500))
		if i > 0 { testing.expect(t, search_item_better(workspace.battle[i-1], workspace.battle[i]), "top-k is strictly ordered") }
	}
}

@(test)
test_bypass_is_explicit_and_bounded :: proc(t: ^testing.T) {
	clustered := analytical_bypass(0.18, 0.60)
	diffuse := analytical_bypass(0.82, 0.60)
	testing.expect(t, clustered.valid && !clustered.bypass, "clustered query stays on selective path")
	testing.expect(t, diffuse.valid && diffuse.bypass, "diffuse query takes analytical flat-scan bypass")
	testing.expect(t, !analytical_bypass(1.2, 0.6).valid, "invalid wake estimate fails closed")
}

@(test)
test_warm_search_uses_no_heap_allocations :: proc(t: ^testing.T) {
	track: mem.Tracking_Allocator
	mem.tracking_allocator_init(&track, context.allocator)
	old_context := context
	context.allocator = mem.tracking_allocator(&track)
	items: [2_048]Search_Item
	for i in 0 ..< len(items) {
		items[i] = {entity_id=u64(i+1), occurrence_id=u64(i+1), upper_score=f64((i*97)%2_048)}
	}
	lanes: [4][]Search_Item
	for lane in 0 ..< 4 { lanes[lane] = items[lane*512:(lane+1)*512] }
	workspace: Search_Workspace
	alloc_before := track.total_allocation_count
	for _ in 0 ..< 1_000 {
		result := search_topk_multilane(lanes, 32, &workspace)
		if result.err != .None || result.count != 32 { break }
	}
	alloc_after := track.total_allocation_count
	context = old_context
	testing.expect_value(t, alloc_after-alloc_before, i64(0))
	testing.expect_value(t, len(track.bad_free_array), 0)
	testing.expect_value(t, len(track.allocation_map), 0)
	mem.tracking_allocator_destroy(&track)
}

@(test)
test_multilane_canonical_entity_dedup_keeps_best_occurrence :: proc(t: ^testing.T) {
	a := [?]Search_Item{{entity_id=77, occurrence_id=1, upper_score=0.4},{entity_id=88, occurrence_id=2, upper_score=0.8}}
	b := [?]Search_Item{{entity_id=77, occurrence_id=3, upper_score=0.9}}
	lanes: [4][]Search_Item
	lanes[0] = a[:]
	lanes[1] = b[:]
	workspace: Search_Workspace
	result := search_topk_multilane(lanes, 2, &workspace)
	testing.expect_value(t, result.err, Search_Error.None)
	testing.expect_value(t, result.count, 2)
	testing.expect_value(t, workspace.battle[0].entity_id, u64(77))
	testing.expect_value(t, workspace.battle[0].occurrence_id, u64(3))
	testing.expect_value(t, workspace.battle[0].lane_id, u8(1))
	testing.expect_value(t, workspace.battle[1].entity_id, u64(88))
}

@(test)
test_search_rejects_invalid_candidates :: proc(t: ^testing.T) {
	items := [?]Search_Item{{entity_id=0,upper_score=1}}
	workspace: Search_Workspace
	result := search_topk_flat(items[:],1,&workspace)
	testing.expect_value(t, result.err, Search_Error.Bad_Item)
}
