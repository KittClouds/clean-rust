package looking_glass_db

import "core:math"
import cbwa "../../cbwa-v2/src"

RDR_DEPTH :: 4
RDR_MAX_STATES :: 64
RDR_MAX_CANDIDATES :: 200
RDR_TEMPERATURE :: 0.05
RDR_MMR_WEIGHT :: 0.5
RDR_BETA_REM :: 0.85
RDR_BETA_HOP :: 0.75
RDR_COHERENCE_MIN :: 0.25

RDR_Workspace :: struct {
	union_ids: [RDR_MAX_CANDIDATES]u64,
	union_scores: [RDR_MAX_CANDIDATES]f64,
	used_pivots: [RDR_DEPTH]u64,
	used_pivot_count: int,
	state_logits: [RDR_MAX_STATES * RDR_MAX_CANDIDATES]f64,
	state_depths: [RDR_MAX_STATES]u8,
	state_count: int,
	readout: [RDR_MAX_CANDIDATES]f64,
	depth_accumulators: [RDR_DEPTH * RDR_MAX_CANDIDATES]cbwa.Double_Double,
	state_vectors: [3 * SEMANTIC_DIM]f64,
}

RDR_Status :: enum u8 { Ok, Invalid_Input, Degenerate_Vector, Capacity_Exceeded }

// Output is normalized once per active depth; several states at a depth are
// averaged within that depth before the depth-balanced mean is formed.
rdr_depth_balanced_readout :: proc(
	logits: []f64,
	state_depths: []u8,
	state_count, candidate_count: int,
	output: []f64,
	depth_accumulators: []cbwa.Double_Double,
) -> RDR_Status {
	if candidate_count <= 0 || candidate_count > RDR_MAX_CANDIDATES || state_count < 0 ||
		state_count > RDR_MAX_STATES || len(state_depths) < state_count || len(output) < candidate_count ||
		len(depth_accumulators) < RDR_DEPTH*RDR_MAX_CANDIDATES ||
		len(logits) < state_count*candidate_count {
		return .Invalid_Input
	}
	for i in 0..<candidate_count do output[i] = 0
	depth_state_counts: [RDR_DEPTH]int
	for s in 0..<state_count {
		depth := int(state_depths[s])
		if depth < 0 || depth >= RDR_DEPTH do return .Invalid_Input
		depth_state_counts[depth] += 1
	}
	active_depths := 0
	for count in depth_state_counts do if count > 0 do active_depths += 1
	if active_depths == 0 do return .Ok
	accumulators := depth_accumulators[:RDR_DEPTH*RDR_MAX_CANDIDATES]
	for &value in accumulators do value = {}
	for s in 0..<state_count {
		row := logits[s*candidate_count:(s+1)*candidate_count]
		m := row[0]
		for value in row[1:] do m = max(m, value)
		z := cbwa.Double_Double{}
		for value in row do z = cbwa.dd_add(z, math.exp((value-m)/RDR_TEMPERATURE))
		denom := z.hi+z.lo
		if denom <= 0 || math.is_nan(denom) || math.is_inf(denom) do return .Invalid_Input
		depth := int(state_depths[s])
		for c in 0..<candidate_count {
			p := math.exp((row[c]-m)/RDR_TEMPERATURE)/denom
			at := depth*RDR_MAX_CANDIDATES+c
			accumulators[at] = cbwa.dd_add(accumulators[at], p)
		}
	}
	for depth in 0..<RDR_DEPTH {
		count := depth_state_counts[depth]
		if count == 0 do continue
		for c in 0..<candidate_count {
			acc := accumulators[depth*RDR_MAX_CANDIDATES+c]
			value := (acc.hi+acc.lo)/f64(count)/f64(active_depths)
			out := cbwa.dd_add(cbwa.Double_Double{hi=output[c]}, value)
			output[c] = out.hi+out.lo
		}
	}
	return .Ok
}

rdr_normalize :: proc(vector, output: []f64) -> bool {
	if len(vector) == 0 || len(output) < len(vector) do return false
	norm_sq := 0.0
	for value in vector do norm_sq += value*value
	if norm_sq <= 1.0e-24 || math.is_nan(norm_sq) || math.is_inf(norm_sq) do return false
	inv := 1.0/math.sqrt(norm_sq)
	for i in 0..<len(vector) do output[i] = vector[i]*inv
	return true
}

// Implements the continuation and exact Gram-Schmidt recovery updates.
rdr_update_state :: proc(
	state, pivot, bridge, output: []f64,
	coherent: bool,
) -> RDR_Status {
	dim := len(state)
	if dim == 0 || len(pivot) < dim || len(output) < dim || (coherent && len(bridge) < dim) do return .Invalid_Input
	dot := 0.0
	for i in 0..<dim do dot += state[i]*pivot[i]
	projection := max(0.0, dot)
	norm_sq := 0.0
	for i in 0..<dim {
		value := state[i] - RDR_BETA_REM*projection*pivot[i]
		if coherent do value += RDR_BETA_HOP*bridge[i]
		output[i] = value
		norm_sq += value*value
	}
	if norm_sq <= 1.0e-24 {
		if coherent { for i in 0..<dim do output[i] = bridge[i] }
		else { copy(output[:dim], state[:dim]) }
		return .Degenerate_Vector
	}
	inv := 1.0/math.sqrt(norm_sq)
	for i in 0..<dim do output[i] *= inv
	return .Ok
}

// Deterministic four-state algebraic candidate walk. Candidate and bridge
// vectors are row-major; all intermediate storage is caller-owned.
rdr_four_state_scores :: proc(
	query: []f64,
	entity_ids: []u64,
	candidate_vectors: []f64,
	bridge_vectors: []f64,
	coherent: []bool,
	dim: int,
	workspace: ^RDR_Workspace,
) -> (count: int, expanded: u32, status: RDR_Status) {
	count = len(entity_ids)
	if workspace == nil || dim <= 0 || count == 0 || count > RDR_MAX_CANDIDATES || len(query) < dim ||
		len(candidate_vectors) < count*dim || len(bridge_vectors) < count*dim || len(coherent) < count {
		return 0, 0, .Invalid_Input
	}
	state_storage := workspace.state_vectors[:]
	state, next_state, root := state_storage[:SEMANTIC_DIM], state_storage[SEMANTIC_DIM:2*SEMANTIC_DIM], state_storage[2*SEMANTIC_DIM:]
	if dim > len(state) || !rdr_normalize(query[:dim], root[:dim]) do return 0, 0, .Degenerate_Vector
	copy(state[:dim], root[:dim])
	for c in 0..<count {
		workspace.union_ids[c] = entity_ids[c]
		workspace.state_logits[c] = rdr_cosine(state[:dim], candidate_vectors[c*dim:(c+1)*dim], dim)
	}
	workspace.used_pivot_count = 0
	workspace.state_depths[0] = 0
	workspace.state_count = 1
	for c in 0..<count do workspace.state_logits[c] = rdr_cosine(state[:dim], candidate_vectors[c*dim:(c+1)*dim], dim)
	for step in 1..<RDR_DEPTH {
		prior_row := workspace.state_logits[(step-1)*count:step*count]
		pivot_index, pick_status := rdr_select_mmr_pivot(entity_ids, prior_row, candidate_vectors, dim, workspace.used_pivots[:workspace.used_pivot_count])
		if pick_status != .Ok do return count, expanded, pick_status
		workspace.used_pivots[workspace.used_pivot_count] = entity_ids[pivot_index]
		workspace.used_pivot_count += 1
		pivot := candidate_vectors[pivot_index*dim:(pivot_index+1)*dim]
		bridge := bridge_vectors[pivot_index*dim:(pivot_index+1)*dim]
		update_status := rdr_update_state(state[:dim], pivot, bridge, next_state[:dim], coherent[pivot_index])
		if update_status == .Invalid_Input do return count, expanded, update_status
		copy(state[:dim], next_state[:dim])
		row_start := step*count
		for c in 0..<count do workspace.state_logits[row_start+c] = rdr_cosine(state[:dim], candidate_vectors[c*dim:(c+1)*dim], dim)
		workspace.state_depths[step] = u8(step)
		workspace.state_count = step+1
		expanded += 1
	}
	for c in 0..<count do workspace.union_scores[c] = 0
	readout := workspace.readout[:count]
	status = rdr_depth_balanced_readout(workspace.state_logits[:RDR_DEPTH*count], workspace.state_depths[:RDR_DEPTH], RDR_DEPTH, count, readout, workspace.depth_accumulators[:])
	if status != .Ok do return count, expanded, status
	copy(workspace.union_scores[:count], readout)
	return count, expanded, .Ok
}

@(private)
rdr_cosine :: #force_inline proc(a, b: []f64, dim: int) -> f64 {
	dot, an, bn := 0.0, 0.0, 0.0
	for i in 0..<dim { dot += a[i]*b[i]; an += a[i]*a[i]; bn += b[i]*b[i] }
	if an <= 1.0e-24 || bn <= 1.0e-24 do return 0
	return dot/math.sqrt(an*bn)
}

rdr_select_mmr_pivot :: proc(
	entity_ids: []u64,
	logits: []f64,
	embeddings: []f64,
	dim: int,
	used_pivots: []u64,
) -> (index: int, status: RDR_Status) {
	if dim <= 0 || len(entity_ids) == 0 || len(entity_ids) > RDR_MAX_CANDIDATES || len(logits) < len(entity_ids) ||
		len(embeddings) < len(entity_ids)*dim {
		return -1, .Invalid_Input
	}
	best, best_score := -1, -math.inf_f64(1)
	for c in 0..<len(entity_ids) {
		used := false
		for id in used_pivots { if entity_ids[c] == id { used = true; break } }
		if used do continue
		max_sim := 0.0
		for pivot_id in used_pivots {
			pivot_index := -1
			for j in 0..<len(entity_ids) { if entity_ids[j] == pivot_id { pivot_index = j; break } }
			if pivot_index < 0 do continue
			dot := 0.0
			for d in 0..<dim do dot += embeddings[c*dim+d]*embeddings[pivot_index*dim+d]
			max_sim = max(max_sim, dot)
		}
		score := (1.0-RDR_MMR_WEIGHT)*logits[c] - RDR_MMR_WEIGHT*max_sim
		if score > best_score || (score == best_score && (best < 0 || entity_ids[c] < entity_ids[best])) {
			best, best_score = c, score
		}
	}
	if best < 0 do return -1, .Capacity_Exceeded
	return best, .Ok
}

belnap_priority :: #force_inline proc(label: Belnap_4Val) -> u8 {
	switch label {
	case .Supported: return 0
	case .Contested: return 1
	case .Opposed: return 2
	case .Unknown: return 3
	}
	return 4
}

// Stable insertion sort: label priority, descending support, then entity ID.
rdr_sort_belnap :: proc(labels: []Belnap_4Val, support_scores, oppose_scores: []f64, ids: []u64, count: int) -> RDR_Status {
	if count < 0 || count > len(labels) || count > len(ids) || count > len(support_scores) || count > len(oppose_scores) do return .Invalid_Input
	for i in 1..<count {
		label, support, oppose, id := labels[i], support_scores[i], oppose_scores[i], ids[i]
		j := i
		for j > 0 && rdr_before(label, support, id, labels[j-1], support_scores[j-1], ids[j-1]) {
			labels[j], support_scores[j], oppose_scores[j], ids[j] = labels[j-1], support_scores[j-1], oppose_scores[j-1], ids[j-1]
			j -= 1
		}
		labels[j], support_scores[j], oppose_scores[j], ids[j] = label, support, oppose, id
	}
	return .Ok
}

@(private)
rdr_before :: #force_inline proc(a_label: Belnap_4Val, a_score: f64, a_id: u64, b_label: Belnap_4Val, b_score: f64, b_id: u64) -> bool {
	pa, pb := belnap_priority(a_label), belnap_priority(b_label)
	if pa != pb do return pa < pb
	if a_score != b_score do return a_score > b_score
	return a_id < b_id
}
