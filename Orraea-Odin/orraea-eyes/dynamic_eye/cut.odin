package dynamic_eye

MAX_CUT_SIDE :: 8
MAX_CUT_EDGES :: MAX_CUT_SIDE * MAX_CUT_SIDE
MAX_CUT_NODES :: 2 + MAX_CUT_SIDE * 2
CUT_SOURCE :: 0
CUT_LEFT_BASE :: 1
CUT_RIGHT_BASE :: 1 + MAX_CUT_SIDE
CUT_SINK :: MAX_CUT_NODES - 1

Cut_Error :: enum u8 {
	None,
	Bad_Size,
	Bad_Edge,
	Cost_Overflow,
}

Bipartite_Edge :: struct {
	left:  u8,
	right: u8,
}

Bipartite_Instance :: struct {
	left_count:  u8,
	right_count: u8,
	edge_count:  u8,
	left_cost:   [MAX_CUT_SIDE]u64,
	right_cost:  [MAX_CUT_SIDE]u64,
	edges:       [MAX_CUT_EDGES]Bipartite_Edge,
}

Vertex_Cover_Result :: struct {
	err:        Cut_Error,
	cost:       u64,
	left_mask:  u16,
	right_mask: u16,
	augmentations: u16,
}

cut_instance_valid :: proc "contextless" (instance: ^Bipartite_Instance) -> Cut_Error {
	if instance == nil || instance.left_count > MAX_CUT_SIDE || instance.right_count > MAX_CUT_SIDE || instance.edge_count > MAX_CUT_EDGES {
		return .Bad_Size
	}
	for edge in instance.edges[:instance.edge_count] {
		if edge.left >= instance.left_count || edge.right >= instance.right_count {
			return .Bad_Edge
		}
	}
	return .None
}

// Exact minimum-weight bipartite vertex cover via the integral max-flow/min-cut theorem.
// Fixed storage bounds this solver to an 8x8 unresolved-pair graph without allocation.
minimum_weight_vertex_cover :: proc "contextless" (instance: ^Bipartite_Instance) -> Vertex_Cover_Result {
	result: Vertex_Cover_Result
	result.err = cut_instance_valid(instance)
	if result.err != .None {
		return result
	}
	capacity: [MAX_CUT_NODES][MAX_CUT_NODES]u64
	total_cost: u64 = 0
	for i in 0 ..< int(instance.left_count) {
		cost := instance.left_cost[i]
		if cost > 1_000_000_000_000 || total_cost > 1_000_000_000_000 - cost {
			result.err = .Cost_Overflow
			return result
		}
		total_cost += cost
		capacity[CUT_SOURCE][CUT_LEFT_BASE+i] = cost
	}
	for i in 0 ..< int(instance.right_count) {
		cost := instance.right_cost[i]
		if cost > 1_000_000_000_000 || total_cost > 1_000_000_000_000 - cost {
			result.err = .Cost_Overflow
			return result
		}
		total_cost += cost
		capacity[CUT_RIGHT_BASE+i][CUT_SINK] = cost
	}
	inf := total_cost + 1
	for edge in instance.edges[:instance.edge_count] {
		left := CUT_LEFT_BASE + int(edge.left)
		right := CUT_RIGHT_BASE + int(edge.right)
		capacity[left][right] = inf
	}

	flow: u64 = 0
	for {
		parent: [MAX_CUT_NODES]int
		for i in 0 ..< MAX_CUT_NODES { parent[i] = -1 }
		queue: [MAX_CUT_NODES]int
		read := 0
		write := 0
		queue[write] = CUT_SOURCE
		write += 1
		parent[CUT_SOURCE] = CUT_SOURCE
		for read < write && parent[CUT_SINK] < 0 {
			node := queue[read]
			read += 1
			for next in 0 ..< MAX_CUT_NODES {
				if parent[next] < 0 && capacity[node][next] > 0 {
					parent[next] = node
					queue[write] = next
					write += 1
				}
			}
		}
		if parent[CUT_SINK] < 0 { break }
		bottleneck := u64(0xffff_ffff_ffff_ffff)
		node := CUT_SINK
		for node != CUT_SOURCE {
			previous := parent[node]
			bottleneck = min(bottleneck, capacity[previous][node])
			node = previous
		}
		node = CUT_SINK
		for node != CUT_SOURCE {
			previous := parent[node]
			capacity[previous][node] -= bottleneck
			capacity[node][previous] += bottleneck
			node = previous
		}
		flow += bottleneck
		result.augmentations += 1
	}

	// The final residual source side determines the minimum cut and cover.
	reachable: [MAX_CUT_NODES]bool
	queue: [MAX_CUT_NODES]int
	read := 0
	write := 0
	reachable[CUT_SOURCE] = true
	queue[write] = CUT_SOURCE
	write += 1
	for read < write {
		node := queue[read]
		read += 1
		for next in 0 ..< MAX_CUT_NODES {
			if !reachable[next] && capacity[node][next] > 0 {
				reachable[next] = true
				queue[write] = next
				write += 1
			}
		}
	}
	for i in 0 ..< int(instance.left_count) {
		if !reachable[CUT_LEFT_BASE+i] { result.left_mask |= u16(1) << u16(i) }
	}
	for i in 0 ..< int(instance.right_count) {
		if reachable[CUT_RIGHT_BASE+i] { result.right_mask |= u16(1) << u16(i) }
	}
	result.cost = flow
	return result
}

// Deterministic executable heuristic: repeatedly choose the cheaper endpoint per
// uncovered degree. It is useful as a practical proposal, but never a certificate.
greedy_vertex_cover :: proc "contextless" (instance: ^Bipartite_Instance) -> Vertex_Cover_Result {
	result: Vertex_Cover_Result
	result.err = cut_instance_valid(instance)
	if result.err != .None { return result }
	covered: [MAX_CUT_EDGES]bool
	remaining := int(instance.edge_count)
	for remaining > 0 {
		for edge, edge_index in instance.edges[:instance.edge_count] {
			if covered[edge_index] { continue }
			left_selected := (result.left_mask & (u16(1) << u16(edge.left))) != 0
			right_selected := (result.right_mask & (u16(1) << u16(edge.right))) != 0
			if left_selected || right_selected { covered[edge_index] = true; remaining -= 1; continue }
			left_degree := 0
			right_degree := 0
			for candidate, j in instance.edges[:instance.edge_count] {
				if !covered[j] && candidate.left == edge.left { left_degree += 1 }
				if !covered[j] && candidate.right == edge.right { right_degree += 1 }
			}
			left_cost := instance.left_cost[edge.left]
			right_cost := instance.right_cost[edge.right]
			choose_left := left_cost * u64(max(1, right_degree)) <= right_cost * u64(max(1, left_degree))
			if choose_left {
				result.left_mask |= u16(1) << u16(edge.left)
				result.cost += left_cost
			} else {
				result.right_mask |= u16(1) << u16(edge.right)
				result.cost += right_cost
			}
			for candidate, j in instance.edges[:instance.edge_count] {
				if (result.left_mask & (u16(1) << u16(candidate.left))) != 0 || (result.right_mask & (u16(1) << u16(candidate.right))) != 0 {
					if !covered[j] { covered[j] = true; remaining -= 1 }
				}
			}
			break
		}
	}
	return result
}
