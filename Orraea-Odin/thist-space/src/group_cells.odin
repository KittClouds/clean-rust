package thist_space

import "core:math"
import "core:mem"

// Sprint 3 group-envelope construction and allocation-free grouped top-k search.
// Construction owns allocations; every query uses only caller-owned fixed scratch.

GROUP_MAX_ITEMS :: 1024
GROUP_MAX_GROUPS :: 1024
GROUP_MAX_K :: 64
GROUP_MAX_SEM_CELLS :: 32
GROUP_SEM_DIM :: 16

Group_Semantic :: [GROUP_SEM_DIM]f64

Group_Build_Error :: enum u8 {
	None,
	Bad_Input,
	Bad_K,
	Capacity,
	Stale_Pathfinder,
	Bad_Semantics,
	Bad_Clustering,
	Bad_Tree_Cluster,
	Bad_Envelope,
}

Group_Cells :: struct {
	groups:      []PF_Group_Envelope,
	members:     []i32, // indices into the caller's item arrays; contiguous by group
	group_count: int,
	item_count:  int,
	stamp:       Three_Cursor_Stamp,
	allocator:   mem.Allocator,
}

group_cells_destroy :: proc(cells: ^Group_Cells) {
	if cells == nil do return
	a := cells.allocator
	delete(cells.groups, a)
	delete(cells.members, a)
	cells^ = {}
}

@(private)
group_sem_dot :: #force_inline proc "contextless" (a, b: ^Group_Semantic) -> f64 {
	s := 0.0
	for i in 0 ..< GROUP_SEM_DIM do s += a[i] * b[i]
	return s
}

@(private)
group_sem_normalize :: proc "contextless" (u: ^Group_Semantic) -> bool {
	n2 := 0.0
	for i in 0 ..< GROUP_SEM_DIM {
		if !is_finite_f64(u[i]) do return false
		n2 += u[i] * u[i]
	}
	if !(n2 > 1.0e-30) || !is_finite_f64(n2) do return false
	inv := 1.0 / math.sqrt(n2)
	for i in 0 ..< GROUP_SEM_DIM do u[i] *= inv
	return true
}

@(private)
group_sem_angle :: proc "contextless" (a, b: ^Group_Semantic) -> f64 {
	return math.acos(clamp(group_sem_dot(a,b),-1,1))
}

@(private)
group_sem_assign :: proc "contextless" (items: []int, semantics: []Group_Semantic, centers: ^[GROUP_MAX_SEM_CELLS]Group_Semantic, k: int, labels: ^[GROUP_MAX_ITEMS]int) {
	for item in items {
		best, best_dot := 0, -math.inf_f64(1)
		for c in 0 ..< k {
			d := group_sem_dot(&semantics[item], &centers[c])
			if d > best_dot { best, best_dot = c, d }
		}
		labels[item] = best
	}
}

@(private)
group_sem_cluster :: proc "contextless" (items: []int, semantics: []Group_Semantic, requested_k: int, labels: ^[GROUP_MAX_ITEMS]int) -> int {
	k := min(requested_k, len(items))
	if k <= 0 || k > GROUP_MAX_SEM_CELLS do return 0
	centers: [GROUP_MAX_SEM_CELLS]Group_Semantic
	centers[0] = semantics[items[0]] // stable first-item seed
	for c in 1 ..< k {
		chosen := -1
		chosen_nearest := math.inf_f64(-1)
		for item in items {
			nearest := 1.0
			for j in 0 ..< c {
				nearest = min(nearest, 1.0-clamp(group_sem_dot(&semantics[item],&centers[j]),-1,1))
			}
			if nearest > chosen_nearest || (nearest == chosen_nearest && (chosen < 0 || item < chosen)) {
				chosen, chosen_nearest = item, nearest
			}
		}
		if chosen < 0 do return 0
		centers[c] = semantics[chosen]
	}
	for _ in 0 ..< 5 {
		group_sem_assign(items, semantics, &centers, k, labels)
		sums: [GROUP_MAX_SEM_CELLS]Group_Semantic
		counts: [GROUP_MAX_SEM_CELLS]int
		for item in items {
			c := labels[item]
			counts[c] += 1
			for d in 0 ..< GROUP_SEM_DIM do sums[c][d] += semantics[item][d]
		}
		for c in 0 ..< k {
			if counts[c] == 0 do continue
			if group_sem_normalize(&sums[c]) do centers[c] = sums[c]
		}
	}
	group_sem_assign(items, semantics, &centers, k, labels)
	return k
}

@(private)
group_tree_branch_root :: proc "contextless" (f: ^Forest, node: i32) -> i32 {
	v := node
	for v >= 0 && f.depth[v] > 2 do v = f.parent[v]
	if v >= 0 && f.depth[v] < 2 do return 0
	return v
}

@(private)
group_hub_distance :: proc "contextless" (pf: ^Pathfinder, a, b: i32) -> (f64, bool) {
	d, _, st := pf_struct(pf,a,b)
	return d, st == .Present
}

@(private)
group_make_envelope :: proc "contextless" (
	pf: ^Pathfinder,
	nodes: []i32,
	semantics: []Group_Semantic,
	items: []int,
	tree_root: i32,
	member_start: int,
	out: ^PF_Group_Envelope,
) -> bool {
	if len(items) == 0 do return false
	out^ = {}
	out.center = nodes[items[0]]
	out.tree_root = tree_root
	out.member_start = member_start
	out.count = len(items)
	out.dimension = GROUP_SEM_DIM
	out.stamp = pf.forest.stamp
	out.ready = true
	for d in 0 ..< GROUP_SEM_DIM {
		out.box_min[d] = math.inf_f64(1)
		out.box_max[d] = math.inf_f64(-1)
	}
	for i in 0 ..< pf.nwells {
		out.well_min[i] = math.inf_f64(1)
		out.well_max[i] = math.inf_f64(-1)
	}
	for item in items {
		for d in 0 ..< GROUP_SEM_DIM {
			out.u[d] += semantics[item][d]
			out.box_min[d] = min(out.box_min[d], semantics[item][d])
			out.box_max[d] = max(out.box_max[d], semantics[item][d])
		}
		if pf.base == .Tree_LCA {
			if tree_root < 0 do return false
		}
		dc, ec, sc := pf_struct(pf,out.center,nodes[item])
		if sc != .Present do return false
		out.radius = max(out.radius,dc+ec)
		for j in 0 ..< pf.nwells {
			d, e, st := pf_struct(pf,pf.wells[j],nodes[item])
			if st != .Present do return false
			out.well_min[j] = min(out.well_min[j],max(0.0,d-e))
			out.well_max[j] = max(out.well_max[j],d+e)
		}
	}
	if pf.base == .Tree_LCA {
		// Recompute the root offset explicitly; this avoids a zero sentinel for a root member.
		out.root_h_min = math.inf_f64(1)
		for item in items {
			d,e,st := pf_struct(pf,tree_root,nodes[item])
			if st != .Present do return false
			out.root_h_min = min(out.root_h_min,max(0.0,d-e))
		}
	}
	if !group_sem_normalize(&out.u) do return false
	for item in items {
		angle := group_sem_angle(&out.u,&semantics[item])
		out.rho = max(out.rho,angle+32*U64_ROUNDOFF*(1+angle))
	}
	out.radius += 32*U64_ROUNDOFF*(1+out.radius)
	for j in 0 ..< pf.nwells {
		out.well_min[j] = max(0.0,out.well_min[j]-32*U64_ROUNDOFF*(1+out.well_min[j]))
		out.well_max[j] += 32*U64_ROUNDOFF*(1+out.well_max[j])
	}
	out.root_h_min = max(0.0,out.root_h_min-32*U64_ROUNDOFF*(1+out.root_h_min))
	return true
}

// Tree cells first respect a depth-2 branch root, then use deterministic farthest-first semantic
// seeds and five spherical Lloyd passes. Hub cells use structural farthest-first medoids before
// the same semantic subpartition. Cell/membership arrays are immutable after construction.
build_product_cells :: proc(
	pf: ^Pathfinder,
	nodes: []i32,
	semantics: []Group_Semantic,
	structural_k, semantic_k: int,
	allocator := context.allocator,
) -> (cells: Group_Cells, err: Group_Build_Error) {
	if pf == nil || pf.forest == nil || len(nodes) == 0 || len(nodes) != len(semantics) || len(nodes) > GROUP_MAX_ITEMS do return {}, .Bad_Input
	if semantic_k <= 0 || semantic_k > GROUP_MAX_SEM_CELLS || structural_k <= 0 || structural_k > GROUP_MAX_GROUPS do return {}, .Bad_K
	if !stamp_fresh(pf.stamp,pf.forest.stamp) do return {}, .Stale_Pathfinder
	if pf.base == .Tree_LCA && !pf.forest.euler_valid && !forest_rebuild_euler(pf.forest) do return {}, .Bad_Input
	for i in 0 ..< len(nodes) {
		if nodes[i] < 0 || int(nodes[i]) >= pf.forest.count do return {}, .Bad_Input
		v := semantics[i]
		n2 := 0.0
		for x in v do n2 += x*x
		if !group_sem_normalize(&v) || abs(n2-1.0) > 1.0e-10 do return {}, .Bad_Semantics
	}
	labels: [GROUP_MAX_ITEMS]int
	semantic_labels: [GROUP_MAX_ITEMS]int
	roots: [GROUP_MAX_ITEMS]i32
	structural_count := 0
	if pf.base == .Tree_LCA {
		for i in 0 ..< len(nodes) {
			root := group_tree_branch_root(pf.forest,nodes[i])
			roots[i] = root
			found := false
			for j in 0 ..< structural_count do if roots[j] == root { found = true; break }
			if !found { roots[structural_count] = root; structural_count += 1 }
		}
		for i in 0 ..< len(nodes) {
			for j in 0 ..< structural_count do if roots[j] == group_tree_branch_root(pf.forest,nodes[i]) { labels[i] = j; break }
		}
	} else {
		kstruct := min(structural_k,len(nodes))
		medoids: [GROUP_MAX_GROUPS]int
		medoids[0] = 0
		for m in 1 ..< kstruct {
			chosen := -1
			farthest := -1.0
			for i in 0 ..< len(nodes) {
				nearest := math.inf_f64(1)
				for j in 0 ..< m {
					d,ok := group_hub_distance(pf,nodes[i],nodes[medoids[j]])
					if !ok do return {}, .Bad_Input
					nearest = min(nearest,d)
				}
				if nearest > farthest || (nearest == farthest && (chosen < 0 || i < chosen)) { chosen, farthest = i, nearest }
			}
			if chosen < 0 do return {}, .Bad_Input
			medoids[m] = chosen
		}
		structural_count = kstruct
		for i in 0 ..< len(nodes) {
			best,best_d := 0,math.inf_f64(1)
			for j in 0 ..< kstruct {
				d,ok := group_hub_distance(pf,nodes[i],nodes[medoids[j]])
				if !ok do return {}, .Bad_Input
				if d < best_d { best,best_d = j,d }
			}
			labels[i] = best
		}
	}
	max_groups := min(len(nodes),structural_count*semantic_k)
	if max_groups <= 0 || max_groups > GROUP_MAX_GROUPS do return {}, .Capacity
	cells.allocator = allocator
	cells.groups = make([]PF_Group_Envelope,max_groups,allocator)
	cells.members = make([]i32,len(nodes),allocator)
	cells.item_count = 0
	cells.stamp = pf.forest.stamp
	bucket: [GROUP_MAX_ITEMS]int
	for structural in 0 ..< structural_count {
		bucket_count := 0
		for i in 0 ..< len(nodes) {
			if labels[i] == structural { bucket[bucket_count] = i; bucket_count += 1 }
		}
		if bucket_count == 0 do continue
		k := group_sem_cluster(bucket[:bucket_count],semantics,semantic_k,&semantic_labels)
		if k <= 0 { group_cells_destroy(&cells); return {}, .Bad_Clustering }
		for sem_id in 0 ..< k {
			members_tmp: [GROUP_MAX_ITEMS]int
			member_count := 0
			for bi in 0 ..< bucket_count {
				item := bucket[bi]
				if semantic_labels[item] == sem_id { members_tmp[member_count] = item; member_count += 1 }
			}
			if member_count == 0 do continue
			if cells.group_count >= max_groups { group_cells_destroy(&cells); return {}, .Capacity }
			root := i32(-1)
			if pf.base == .Tree_LCA {
				root = group_tree_branch_root(pf.forest,nodes[members_tmp[0]])
				for i in 1 ..< member_count {
					if group_tree_branch_root(pf.forest,nodes[members_tmp[i]]) != root { group_cells_destroy(&cells); return {}, .Bad_Tree_Cluster }
				}
			}
			g := &cells.groups[cells.group_count]
			g.member_start = cells.item_count
			if !group_make_envelope(pf,nodes,semantics,members_tmp[:member_count],root,cells.item_count,g) {
				group_cells_destroy(&cells)
				return {}, .Bad_Envelope
			}
			for i in 0 ..< member_count {
				cells.members[g.member_start+i] = i32(members_tmp[i])
			}
			cells.item_count = g.member_start + member_count
			cells.group_count += 1
		}
	}
	if cells.item_count != len(nodes) || cells.group_count == 0 { group_cells_destroy(&cells); return {}, .Bad_Input }
	return cells, .None
}

// Frozen Sprint-2 comparison partition: top tree nodes share one cell, the nine depth-2
// subtrees remain separate, and hub nodes occupy twelve stable ordinal ranges.
build_labelled_structural_cells :: proc(
	pf: ^Pathfinder,
	nodes: []i32,
	semantics: []Group_Semantic,
	labels: []int,
	label_count: int,
	allocator := context.allocator,
) -> (cells: Group_Cells, err: Group_Build_Error) {
	if pf == nil || pf.forest == nil || len(nodes) == 0 || len(nodes) != len(semantics) ||
	   len(nodes) != len(labels) || len(nodes) > GROUP_MAX_ITEMS || label_count <= 0 ||
	   label_count > GROUP_MAX_GROUPS {
		return {}, .Bad_Input
	}
	if !stamp_fresh(pf.stamp,pf.forest.stamp) do return {}, .Stale_Pathfinder
	if pf.base == .Tree_LCA && !pf.forest.euler_valid && !forest_rebuild_euler(pf.forest) do return {}, .Bad_Input
	cells.allocator = allocator
	cells.groups = make([]PF_Group_Envelope,min(len(nodes),label_count),allocator)
	cells.members = make([]i32,len(nodes),allocator)
	cells.stamp = pf.forest.stamp
	bucket: [GROUP_MAX_ITEMS]int
	for label in 0 ..< label_count {
		count := 0
		for i in 0 ..< len(nodes) {
			if labels[i] == label { bucket[count] = i; count += 1 }
		}
		if count == 0 do continue
		root := i32(-1)
		if pf.base == .Tree_LCA {
			root = group_tree_branch_root(pf.forest,nodes[bucket[0]])
			for i in 1 ..< count {
				if group_tree_branch_root(pf.forest,nodes[bucket[i]]) != root {
					group_cells_destroy(&cells)
					return {}, .Bad_Tree_Cluster
				}
			}
		}
		g := &cells.groups[cells.group_count]
		g.member_start = cells.item_count
		if !group_make_envelope(pf,nodes,semantics,bucket[:count],root,cells.item_count,g) {
			group_cells_destroy(&cells)
			return {}, .Bad_Envelope
		}
		for i in 0 ..< count do cells.members[cells.item_count+i] = i32(bucket[i])
		cells.item_count += count
		cells.group_count += 1
	}
	if cells.item_count != len(nodes) || cells.group_count == 0 {
		group_cells_destroy(&cells)
		return {}, .Bad_Input
	}
	return cells, .None
}

Group_Search_Options :: struct {
	best_first:  bool,
	exact_floor: bool,
	use_dual:    bool,
}

Group_Bound_Candidate :: struct {
	group_idx: int,
	lower:     f64,
}

Group_Top_Candidate :: struct {
	item_idx: i32,
	distance: f64,
	hi:       f64,
}

Group_Search_Workspace :: struct {
	bounds: [GROUP_MAX_GROUPS]Group_Bound_Candidate,
	top:    [GROUP_MAX_K]Group_Top_Candidate,
}

Group_Search_Result :: struct {
	ids:             [GROUP_MAX_K]i32,
	distances:       [GROUP_MAX_K]f64,
	excluded_groups: [GROUP_MAX_GROUPS]bool,
	count:            int,
	groups_evaluated: int,
	groups_skipped:   int,
	items_evaluated:  int,
	items_skipped:    int,
	item_skip_ratio:  f64,
	ok:               bool,
}

// Exact best-first group branch-and-bound. No heap allocation is performed during the query.
pathfinder_search_grouped_topk :: proc(
	pf: ^Pathfinder,
	cells: ^Group_Cells,
	nodes: []i32,
	semantics: []Group_Semantic,
	q: i32,
	uq: ^Group_Semantic,
	k: int,
	options: Group_Search_Options,
	workspace: ^Group_Search_Workspace,
) -> Group_Search_Result {
	result: Group_Search_Result
	if pf == nil || cells == nil || workspace == nil || len(nodes) != cells.item_count || len(semantics) != len(nodes) ||
	   q < 0 || int(q) >= pf.forest.count || k <= 0 || k > GROUP_MAX_K || cells.group_count > GROUP_MAX_GROUPS ||
	   !stamp_fresh(cells.stamp,pf.forest.stamp) { return result }
	query: PF_Group_Query
	query_ptr: ^PF_Group_Query
	if pathfinder_group_query_init(pf,q,&query) { query_ptr = &query }
	workspace^ = {}
	for gi in 0 ..< cells.group_count {
		detail := pathfinder_group_bound_detail(pf,q,uq[:],&cells.groups[gi],query_ptr,options.exact_floor,options.use_dual)
		if !detail.valid do return result
		at := gi
		candidate := Group_Bound_Candidate{gi,detail.lower}
		if options.best_first {
			for at > 0 && candidate.lower < workspace.bounds[at-1].lower {
				workspace.bounds[at] = workspace.bounds[at-1]
				at -= 1
			}
		}
		workspace.bounds[at] = candidate
	}
	for order in 0 ..< cells.group_count {
		candidate := workspace.bounds[order]
		g := &cells.groups[candidate.group_idx]
		if result.count == k && candidate.lower > workspace.top[k-1].hi {
			if options.best_first {
				for rest in order ..< cells.group_count {
					idx := workspace.bounds[rest].group_idx
					result.excluded_groups[idx] = true
					result.groups_skipped += 1
					result.items_skipped += cells.groups[idx].count
				}
				break
			}
			result.excluded_groups[candidate.group_idx] = true
			result.groups_skipped += 1
			result.items_skipped += g.count
			continue
		}
		result.groups_evaluated += 1
		for mi in 0 ..< g.count {
			item_idx := cells.members[g.member_start+mi]
			if item_idx < 0 || int(item_idx) >= len(nodes) do return Group_Search_Result{}
			r := pathfinder_distance(pf,q,uq[:],nodes[item_idx],semantics[item_idx][:])
			if r.status != .Present do return Group_Search_Result{}
			result.items_evaluated += 1
			pos := result.count
			if result.count == k && !(r.D < workspace.top[k-1].distance || (r.D == workspace.top[k-1].distance && item_idx < workspace.top[k-1].item_idx)) do continue
			if pos >= k do pos = k-1
			for pos > 0 && (workspace.top[pos-1].distance > r.D || (workspace.top[pos-1].distance == r.D && workspace.top[pos-1].item_idx > item_idx)) {
				if pos < k { workspace.top[pos] = workspace.top[pos-1] }
				pos -= 1
			}
			workspace.top[pos] = Group_Top_Candidate{item_idx,r.D,r.hi}
			if result.count < k do result.count += 1
		}
	}
	for i in 0 ..< result.count {
		result.ids[i] = workspace.top[i].item_idx
		result.distances[i] = workspace.top[i].distance
	}
	result.items_skipped = len(nodes)-result.items_evaluated
	result.item_skip_ratio = f64(result.items_skipped)/f64(len(nodes))
	result.ok = result.count == k
	return result
}

Group_Oracle_Result :: struct {
	ids:       [GROUP_MAX_K]i32,
	distances: [GROUP_MAX_K]f64,
	count:     int,
	ok:        bool,
}

grouped_topk_exhaustive :: proc(pf: ^Pathfinder,nodes: []i32,semantics: []Group_Semantic,q: i32,uq: ^Group_Semantic,k: int) -> Group_Oracle_Result {
	out: Group_Oracle_Result
	if k <= 0 || k > GROUP_MAX_K || len(nodes) != len(semantics) do return out
	top: [GROUP_MAX_K]Group_Top_Candidate
	for item in 0 ..< len(nodes) {
		r := pathfinder_distance(pf,q,uq[:],nodes[item],semantics[item][:])
		if r.status != .Present do return out
		pos := out.count
		if out.count == k && !(r.D < top[k-1].distance || (r.D == top[k-1].distance && i32(item) < top[k-1].item_idx)) do continue
		if pos >= k do pos = k-1
		for pos > 0 && (top[pos-1].distance > r.D || (top[pos-1].distance == r.D && top[pos-1].item_idx > i32(item))) {
			if pos < k do top[pos] = top[pos-1]
			pos -= 1
		}
		top[pos] = Group_Top_Candidate{i32(item),r.D,r.hi}
		if out.count < k do out.count += 1
	}
	for i in 0 ..< out.count {
		out.ids[i] = top[i].item_idx
		out.distances[i] = top[i].distance
	}
	out.ok = out.count == k
	return out
}
