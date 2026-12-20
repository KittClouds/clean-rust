package dynamic_eye

import ar "../eye_arith"

MAX_BATTLE_CANDIDATES :: 64

Search_Item :: struct {
	entity_id: u64,
	occurrence_id: u64,
	lane_id: u8,
	upper_score: f64,
}

Search_Error :: enum u8 {
	None,
	Bad_K,
	Bad_Item,
	Bad_Workspace,
}

Search_Workspace :: struct {
	battle: [MAX_BATTLE_CANDIDATES]Search_Item,
	count:  int,
}

Search_Result :: struct {
	err:           Search_Error,
	count:         int,
	items_scanned: int,
	items_returned: int,
	unseen_floor:  f64,
}

search_item_better :: proc "contextless" (a, b: Search_Item) -> bool {
	return a.upper_score > b.upper_score ||
	       (a.upper_score == b.upper_score && (a.entity_id < b.entity_id || (a.entity_id == b.entity_id && a.lane_id < b.lane_id)))
}

search_insert_bounded :: proc "contextless" (item: Search_Item, k: int, workspace: ^Search_Workspace) {
	// Multiple lanes may surface the same canonical entity. Keep only its best
	// occurrence while retaining the winning occurrence identity in the result.
	for i in 0 ..< workspace.count {
		if workspace.battle[i].entity_id == item.entity_id {
			if !search_item_better(item, workspace.battle[i]) { return }
			for j in i ..< workspace.count-1 { workspace.battle[j] = workspace.battle[j+1] }
			workspace.count -= 1
			break
		}
	}
	insert_at := workspace.count
	if insert_at > k { insert_at = k }
	for insert_at > 0 {
		previous := insert_at - 1
		if !search_item_better(item, workspace.battle[previous]) { break }
		if insert_at < k { workspace.battle[insert_at] = workspace.battle[previous] }
		insert_at -= 1
	}
	if insert_at < k {
		workspace.battle[insert_at] = item
		if workspace.count < k { workspace.count += 1 }
	}
}

// A compact exact flat pre-screen. Every item is scored once; only the best
// 64 candidates enter the battle workspace. All storage is caller-owned.
search_topk_flat :: proc "contextless" (items: []Search_Item, k: int, workspace: ^Search_Workspace) -> Search_Result {
	result: Search_Result
	if workspace == nil {
		result.err = .Bad_Workspace
		return result
	}
	if k <= 0 || k > MAX_BATTLE_CANDIDATES {
		result.err = .Bad_K
		return result
	}
	workspace.count = 0
	for item in items {
		if item.entity_id == 0 || !ar.f64_is_finite_bits(item.upper_score) {
			result.err = .Bad_Item
			return result
		}
		result.items_scanned += 1
		search_insert_bounded(item, k, workspace)
	}
	result.count = workspace.count
	result.items_returned = workspace.count
	if workspace.count < k {
		result.unseen_floor = -1.0e300
	} else {
		result.unseen_floor = workspace.battle[workspace.count-1].upper_score
	}
	return result
}

search_topk_multilane :: proc "contextless" (lanes: [4][]Search_Item, k: int, workspace: ^Search_Workspace) -> Search_Result {
	result: Search_Result
	if workspace == nil { result.err = .Bad_Workspace; return result }
	if k <= 0 || k > MAX_BATTLE_CANDIDATES { result.err = .Bad_K; return result }
	workspace.count = 0
	for lane_index in 0 ..< len(lanes) {
		for item in lanes[lane_index] {
			if item.entity_id == 0 || !ar.f64_is_finite_bits(item.upper_score) { result.err = .Bad_Item; return result }
			candidate := item
			candidate.lane_id = u8(lane_index)
			search_insert_bounded(candidate, k, workspace)
			result.items_scanned += 1
		}
	}
	result.count = workspace.count
	result.items_returned = workspace.count
	if workspace.count < k { result.unseen_floor = -1.0e300 } else { result.unseen_floor = workspace.battle[workspace.count-1].upper_score }
	return result
}

Bypass_Decision :: struct {
	valid:          bool,
	bypass:         bool,
	predicted_wake: f64,
}

analytical_bypass :: proc "contextless" (predicted_wake_fraction, threshold: f64) -> Bypass_Decision {
	decision: Bypass_Decision
	if !ar.f64_is_finite_bits(predicted_wake_fraction) || !ar.f64_is_finite_bits(threshold) ||
	   predicted_wake_fraction < 0 || predicted_wake_fraction > 1 || threshold < 0 || threshold > 1 {
		return decision
	}
	decision.valid = true
	decision.predicted_wake = predicted_wake_fraction
	decision.bypass = predicted_wake_fraction > threshold
	return decision
}
