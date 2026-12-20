package dynamic_eye

import "core:testing"

cover_is_valid :: proc(instance: Bipartite_Instance, result: Vertex_Cover_Result) -> bool {
	cost: u64 = 0
	for i in 0 ..< int(instance.left_count) {
		if (result.left_mask & (u16(1) << u16(i))) != 0 { cost += instance.left_cost[i] }
	}
	for i in 0 ..< int(instance.right_count) {
		if (result.right_mask & (u16(1) << u16(i))) != 0 { cost += instance.right_cost[i] }
	}
	if cost != result.cost { return false }
	for i in 0 ..< int(instance.edge_count) {
		edge := instance.edges[i]
		left := (result.left_mask & (u16(1) << u16(edge.left))) != 0
		right := (result.right_mask & (u16(1) << u16(edge.right))) != 0
		if !left && !right { return false }
	}
	return true
}

@(test)
test_weighted_cover_known_cases :: proc(t: ^testing.T) {
	instance: Bipartite_Instance
	instance.left_count = 2
	instance.right_count = 2
	instance.edge_count = 3
	instance.left_cost[0] = 8
	instance.left_cost[1] = 2
	instance.right_cost[0] = 3
	instance.right_cost[1] = 7
	instance.edges[0] = {left=0,right=0}
	instance.edges[1] = {left=0,right=1}
	instance.edges[2] = {left=1,right=1}
	result := minimum_weight_vertex_cover(&instance)
	testing.expect_value(t, result.err, Cut_Error.None)
	testing.expect_value(t, result.cost, u64(10))
	testing.expect(t, cover_is_valid(instance, result), "returned cut covers every unresolved pair")

	empty: Bipartite_Instance
	empty.left_count = 2
	empty.right_count = 2
	empty.left_cost[0] = 4
	empty.left_cost[1] = 6
	empty.right_cost[0] = 5
	empty.right_cost[1] = 7
	empty_result := minimum_weight_vertex_cover(&empty)
	testing.expect_value(t, empty_result.err, Cut_Error.None)
	testing.expect_value(t, empty_result.cost, u64(0))
}

@(test)
test_weighted_cut_576_prospective_cases :: proc(t: ^testing.T) {
	rng := Cut_Rng{state=CUT_CORPUS_SEED}
	for case_id in 0 ..< 576 {
		instance := Cut_Corpus_Case(&rng, case_id)
		result := minimum_weight_vertex_cover(&instance)
		greedy := greedy_vertex_cover(&instance)
		testing.expect_value(t, result.err, Cut_Error.None)
		testing.expect(t, cover_is_valid(instance, result), "exact min cut returns a valid cover")
		testing.expect(t, cover_is_valid(instance, greedy), "greedy proposal returns a valid cover")
	}
}

@(test)
test_weighted_cut_rejects_bad_edge :: proc(t: ^testing.T) {
	instance: Bipartite_Instance
	instance.left_count = 1
	instance.right_count = 1
	instance.edge_count = 1
	instance.edges[0] = {left=1,right=0}
	result := minimum_weight_vertex_cover(&instance)
	testing.expect_value(t, result.err, Cut_Error.Bad_Edge)
}
