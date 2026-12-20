package dynamic_eye

import "core:fmt"
import "core:os"
import "core:strings"

search_corpus_50k: [50_000]Search_Item

CUT_CORPUS_SEED :: u64(0x9e3779b97f4a7c15)
CUT_CORPUS_CASES :: 576

Cut_Rng :: struct {
	state: u64,
}

cut_rng_next :: proc "contextless" (rng: ^Cut_Rng) -> u64 {
	value := rng.state
	value = value ~ (value << 13)
	value = value ~ (value >> 7)
	value = value ~ (value << 17)
	rng.state = value
	return value
}

Cut_Corpus_Case :: proc "contextless" (rng: ^Cut_Rng, ordinal: int) -> Bipartite_Instance {
	instance: Bipartite_Instance
	instance.left_count = u8(1 + cut_rng_next(rng)%MAX_CUT_SIDE)
	instance.right_count = u8(1 + cut_rng_next(rng)%MAX_CUT_SIDE)
	for i in 0 ..< int(instance.left_count) { instance.left_cost[i] = 1+cut_rng_next(rng)%101 }
	for i in 0 ..< int(instance.right_count) { instance.right_cost[i] = 1+cut_rng_next(rng)%101 }
	for left in 0 ..< int(instance.left_count) {
		for right in 0 ..< int(instance.right_count) {
			roll := cut_rng_next(rng)
			if (roll+u64(ordinal+left*7+right*13))%5 == 0 {
				instance.edges[instance.edge_count] = {left=u8(left),right=u8(right)}
				instance.edge_count += 1
			}
		}
	}
	if instance.edge_count == 0 {
		instance.edges[0] = {left=0,right=0}
		instance.edge_count = 1
	}
	return instance
}

write_cut_corpus_candidate :: proc(output_path: string) -> (bool, int) {
	builder: strings.Builder
	strings.builder_init(&builder)
	defer strings.builder_destroy(&builder)
	fmt.sbprintf(&builder, "#E1CUTV1\tseed=%016x\tcases=%d\n", CUT_CORPUS_SEED, CUT_CORPUS_CASES)
	rng := Cut_Rng{state=CUT_CORPUS_SEED}
	for case_id in 0 ..< CUT_CORPUS_CASES {
		instance := Cut_Corpus_Case(&rng, case_id)
		result := minimum_weight_vertex_cover(&instance)
		if result.err != .None { return false, case_id }
		fmt.sbprintf(&builder, "CUT\t%d\t%d\t%d\t%d\t", case_id, instance.left_count, instance.right_count, instance.edge_count)
		for i in 0 ..< int(instance.left_count) {
			if i > 0 { strings.write_byte(&builder, ',') }
			fmt.sbprintf(&builder, "%d", instance.left_cost[i])
		}
		strings.write_byte(&builder, '\t')
		for i in 0 ..< int(instance.right_count) {
			if i > 0 { strings.write_byte(&builder, ',') }
			fmt.sbprintf(&builder, "%d", instance.right_cost[i])
		}
		strings.write_byte(&builder, '\t')
		for i in 0 ..< int(instance.edge_count) {
			if i > 0 { strings.write_byte(&builder, ',') }
			fmt.sbprintf(&builder, "%d:%d", instance.edges[i].left, instance.edges[i].right)
		}
		fmt.sbprintf(&builder, "\t%d\t%04x\t%04x\t%d\n", result.cost, result.left_mask, result.right_mask, result.augmentations)
	}
	data := strings.to_string(builder)
	write_err := os.write_entire_file(output_path, data)
	return write_err == nil, CUT_CORPUS_CASES
}

append_constellation_case :: proc(builder: ^strings.Builder, name: string, problem: Constellation_Problem) {
	full, deltas := constellation_leave_one_out(problem)
	fmt.sbprintf(builder, "CONST\t%s\t%d\t", name, 0b111)
	for lane in 0 ..< 3 {
		for outcome in 0 ..< 3 {
			if lane != 0 || outcome != 0 { strings.write_byte(builder, ',') }
			fmt.sbprintf(builder, "%.17g", problem.lane_payoff[lane][outcome])
		}
	}
	fmt.sbprintf(builder, "\t%.17g\t%.17g,%.17g,%.17g\t%.17g,%.17g,%.17g\n",
		full.gamma, full.weights[0], full.weights[1], full.weights[2], deltas[0], deltas[1], deltas[2])
}

write_constellation_candidate :: proc(output_path: string) -> (bool, int) {
	cyclic := Constellation_Problem{lane_payoff = [3][3]f64{{0.85,0.85,0},{0,0.85,0.85},{0.85,0,0.85}}}
	clone := Constellation_Problem{lane_payoff = [3][3]f64{{0.85,0.85,0},{0.85,0.85,0},{0,0.85,0.85}}}
	two_lane := Constellation_Problem{lane_payoff = [3][3]f64{{1,0,0.5},{0,1,0.5},{0.2,0.2,0.2}}}
	builder: strings.Builder
	strings.builder_init(&builder)
	defer strings.builder_destroy(&builder)
	fmt.sbprintf(&builder, "#E1CONSTV1\tcases=3\n")
	append_constellation_case(&builder, "cyclic", cyclic)
	append_constellation_case(&builder, "clone", clone)
	full_two := constellation_solve(two_lane, 0b011)
	fmt.sbprintf(&builder, "CONST\ttwo_lane\t%d\t", 0b011)
	for lane in 0 ..< 3 {
		for outcome in 0 ..< 3 {
			if lane != 0 || outcome != 0 { strings.write_byte(&builder, ',') }
			fmt.sbprintf(&builder, "%.17g", two_lane.lane_payoff[lane][outcome])
		}
	}
	fmt.sbprintf(&builder, "\t%.17g\t%.17g,%.17g,%.17g\t0,0,0\n",
		full_two.gamma, full_two.weights[0], full_two.weights[1], full_two.weights[2])
	data := strings.to_string(builder)
	write_err := os.write_entire_file(output_path, data)
	return write_err == nil, 3
}

write_search_candidate :: proc(output_path: string) -> (bool, int) {
	builder: strings.Builder
	strings.builder_init(&builder)
	defer strings.builder_destroy(&builder)
	fmt.sbprintf(&builder, "#E1SEARCHV1\titems=50000\tlanes=4\tk=10\n")
	for i in 0 ..< len(search_corpus_50k) {
		search_corpus_50k[i] = {entity_id=u64(i+1), occurrence_id=u64(i+1), upper_score=f64((i*7_919)%50_000)}
	}
	lanes: [4][]Search_Item
	for lane in 0 ..< 4 { lanes[lane] = search_corpus_50k[lane*12_500:(lane+1)*12_500] }
	workspace: Search_Workspace
	result := search_topk_multilane(lanes, 10, &workspace)
	if result.err != .None || result.items_scanned != len(search_corpus_50k) || result.count != 10 { return false, result.items_scanned }
	fmt.sbprintf(&builder, "SEARCH\t%d\t%d\t", result.items_scanned, result.count)
	for i in 0 ..< result.count {
		if i > 0 { strings.write_byte(&builder, ',') }
		fmt.sbprintf(&builder, "%d:%d:%d", workspace.battle[i].entity_id, int(workspace.battle[i].upper_score), workspace.battle[i].lane_id)
	}
	strings.write_byte(&builder, '\n')
	data := strings.to_string(builder)
	write_err := os.write_entire_file(output_path, data)
	return write_err == nil, result.items_scanned
}

