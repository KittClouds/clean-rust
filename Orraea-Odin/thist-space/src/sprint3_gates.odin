package thist_space

import "core:math"
import "core:mem"

M4V2_N       :: 1024
M4V2_Q       :: 128
M4V2_K       :: 10
M4V2_TREE_N  :: 121
M4V2_HUB_N   :: 121
M4V2_SEED    :: u64(0x4d34563220261217)
M4V2_TOL     :: 2.0e-10

M4V2_Result :: struct {
	structured_exact:       [2][5]int,
	structured_false:        [2][5]int,
	structured_skip:         [2][5]f64,
	uniform_exact:           [2][2]int,
	uniform_false:           [2][2]int,
	uniform_skip:            [2][2]f64,
	enclosure_pairs:         int,
	theta_violations:        int,
	direct_violations:       int,
	full_violations:         int,
	box_strict_better:       int,
	cap_strict_better:       int,
	tree_stamp_invalidated:  bool,
	tree_gauge_preserved:    bool,
	tree_rebuild_exact:      int,
	tree_rebuild_false:      int,
	counter_violations:      int,
	warm_group_bound_calls:  int,
	warm_bnb_calls:          int,
	warm_bnb_successes:      int,
	warm_calls_per_base:     [2]int,
	warm_allocations:        i64,
	acct:                    Gate_Accounting,
	pass:                    bool,
}

@(private)
group_v2_random_dir :: proc "contextless" (rng: ^Rng, m: int) -> (u: Dir) {
	n2 := 0.0
	for i in 0 ..< m {
		u[i] = 2*rng_f64(rng)-1
		n2 += u[i]*u[i]
	}
	if n2 <= 1.0e-30 { u[0] = 1; return }
	inv := 1/math.sqrt(n2)
	for i in 0 ..< m do u[i] *= inv
	return
}

@(private)
group_v2_sem_normalize :: proc "contextless" (u: ^Group_Semantic) {
	n2 := 0.0
	for i in 0 ..< GROUP_SEM_DIM do n2 += u[i]*u[i]
	if n2 <= 1.0e-30 { u[0] = 1; return }
	inv := 1/math.sqrt(n2)
	for i in 0 ..< GROUP_SEM_DIM do u[i] *= inv
}

@(private)
group_v2_build_tree :: proc(rng: ^Rng, f: ^Forest) -> bool {
	if forest_init(f, 2, 1.0, M4V2_TREE_N) != .None do return false
	_, e := forest_add_root(f)
	if e != .None do return false
	for i in 1 ..< M4V2_TREE_N {
		p := i32((i-1)/3)
		_, e = forest_add_child(f,p,0.25*f64(1+rng_below(rng,4)),group_v2_random_dir(rng,2),rot_identity())
		if e != .None do return false
	}
	return forest_rebuild_euler(f)
}

@(private)
group_v2_build_hub :: proc(rng: ^Rng, f: ^Forest) -> bool {
	if forest_init(f, 8, 1.0, M4V2_HUB_N) != .None do return false
	_, e := forest_add_root(f)
	if e != .None do return false
	for i in 1 ..< M4V2_HUB_N {
		_, e = forest_add_child(f,i32(rng_below(rng,i)),rng_range(rng,0.12,0.9),group_v2_random_dir(rng,8),rot_identity())
		if e != .None do return false
	}
	return forest_rebuild_euler(f)
}

@(private)
group_v2_build_items :: proc(
	rng: ^Rng,
	base: PF_Base,
	nodes: []i32,
	semantics: []Group_Semantic,
	uniform: bool,
) -> bool {
	if len(nodes) != M4V2_N || len(semantics) != M4V2_N do return false
	for i in 0 ..< M4V2_N {
		if base == .Tree_LCA {
			nodes[i] = i32((i*37 + 11) % M4V2_TREE_N)
		} else {
			nodes[i] = i32((i*53 + 7) % M4V2_HUB_N)
		}
		u: Group_Semantic
		if uniform {
			for d in 0 ..< GROUP_SEM_DIM do u[d] = (2*rng_f64(rng)-1) + (rng_f64(rng)-0.5)*0.3
		} else {
			topic := 0
			if base == .Tree_LCA {
				branch := int(nodes[i])
				for branch >= 0 && branch > 12 do branch = int((branch-1)/3)
				topic = (i*7 + branch*3 + i/9) % GROUP_SEM_DIM
			} else {
				topic = (i*11 + int(nodes[i])*3 + i/13) % GROUP_SEM_DIM
			}
			u[topic] = 1
			// Twelve centered uniforms give deterministic, near-Gaussian angular noise.
			for d in 0 ..< GROUP_SEM_DIM {
				noise := 0.0
				for _ in 0 ..< 12 do noise += rng_f64(rng)-0.5
				u[d] += 0.25*noise
			}
		}
		group_v2_sem_normalize(&u)
		semantics[i] = u
	}
	return true
}

@(private)
group_v2_make_query :: proc(rng: ^Rng, semantics: []Group_Semantic, q_index: int) -> Group_Semantic {
	u := semantics[q_index]
	for d in 0 ..< GROUP_SEM_DIM do u[d] += 0.025*(2*rng_f64(rng)-1)
	group_v2_sem_normalize(&u)
	return u
}

@(private)
group_v2_item_group :: proc(cells: ^Group_Cells, item_group_out: ^[M4V2_N]int) -> bool {
	for g in 0 ..< cells.group_count {
		for mi in 0 ..< cells.groups[g].count {
			item := int(cells.members[cells.groups[g].member_start+mi])
			if item < 0 || item >= M4V2_N do return false
			item_group_out[item] = g
		}
	}
	return true
}

@(private)
group_v2_top_equal :: proc(got: Group_Search_Result, want: Group_Oracle_Result) -> bool {
	if !got.ok || !want.ok || got.count != want.count do return false
	for i in 0 ..< want.count {
		if got.ids[i] != want.ids[i] || got.distances[i] != want.distances[i] do return false
	}
	return true
}

Group_V2_Query :: struct {
	q:  i32,
	sem: Group_Semantic,
}

@(private)
group_v2_build_queries :: proc(
	rng: ^Rng,
	pf: ^Pathfinder,
	semantics: []Group_Semantic,
	queries: ^[M4V2_Q]Group_V2_Query,
) {
	for qi in 0 ..< M4V2_Q {
		q_index := (qi*37+13)%M4V2_N
		queries[qi].q = i32((qi*29+5)%pf.forest.count)
		queries[qi].sem = group_v2_make_query(rng,semantics,q_index)
	}
}

@(private)
group_v2_run_lane :: proc(
	pf: ^Pathfinder,
	cells: ^Group_Cells,
	nodes: []i32,
	semantics: []Group_Semantic,
	queries: ^[M4V2_Q]Group_V2_Query,
	options: Group_Search_Options,
	exact_count, false_count: ^int,
	skip_sum: ^f64,
	counter_violations: ^int,
) {
	workspace: Group_Search_Workspace
	item_group: [M4V2_N]int
	_ = group_v2_item_group(cells,&item_group)
	for qi in 0 ..< M4V2_Q {
		query := &queries[qi]
		want := grouped_topk_exhaustive(pf,nodes,semantics,query.q,&query.sem,M4V2_K)
		got := pathfinder_search_grouped_topk(pf,cells,nodes,semantics,query.q,&query.sem,M4V2_K,options,&workspace)
		if group_v2_top_equal(got,want) do exact_count^ += 1
		excluded_count := 0
		for gi in 0 ..< cells.group_count do if got.excluded_groups[gi] do excluded_count += 1
		if got.groups_evaluated+got.groups_skipped != cells.group_count ||
		   got.items_evaluated+got.items_skipped != M4V2_N ||
		   excluded_count != got.groups_skipped {
			counter_violations^ += 1
		}
		was_excluded := false
		for i in 0 ..< want.count {
			item := int(want.ids[i])
			if item < 0 || item >= M4V2_N do continue
			if got.excluded_groups[item_group[item]] do was_excluded = true
		}
		if was_excluded do false_count^ += 1
		skip_sum^ += got.item_skip_ratio
	}
	skip_sum^ /= f64(M4V2_Q)
}

@(private)
group_v2_check_enclosures :: proc(
	pf: ^Pathfinder,
	cells: ^Group_Cells,
	nodes: []i32,
	semantics: []Group_Semantic,
	queries: ^[M4V2_Q]Group_V2_Query,
	res: ^M4V2_Result,
) {
	for qi in 0 ..< M4V2_Q {
		query := &queries[qi]
		frame_query: PF_Group_Query
		query_ptr: ^PF_Group_Query
		if pathfinder_group_query_init(pf,query.q,&frame_query) do query_ptr = &frame_query
		for gi in 0 ..< cells.group_count {
			g := &cells.groups[gi]
			detail := pathfinder_group_bound_detail(pf,query.q,query.sem[:],g,query_ptr,true,true)
			if !detail.valid { res.full_violations += 1; continue }
			min_theta := math.inf_f64(1)
			min_struct := math.inf_f64(1)
			min_full := math.inf_f64(1)
			for mi in 0 ..< g.count {
				item := int(cells.members[g.member_start+mi])
				theta,_,ok := pf_angle(query.sem[:],semantics[item][:])
				if !ok { res.theta_violations += 1; continue }
				min_theta = min(min_theta,theta)
				d,_,st := pf_struct(pf,query.q,nodes[item])
				if st != .Present { res.direct_violations += 1; continue }
				min_struct = min(min_struct,d)
				r := pathfinder_distance(pf,query.q,query.sem[:],nodes[item],semantics[item][:])
				if r.status != .Present { res.full_violations += 1; continue }
				min_full = min(min_full,r.D)
			}
			res.enclosure_pairs += 1
			if detail.theta_lower > min_theta+M4V2_TOL*(1+abs(min_theta)) do res.theta_violations += 1
			if detail.direct_lower > min_struct+M4V2_TOL*(1+abs(min_struct)) do res.direct_violations += 1
			if detail.lower > min_full+M4V2_TOL*(1+abs(min_full)) do res.full_violations += 1
			if detail.box_score < detail.cap_score-1.0e-13 do res.box_strict_better += 1
			if detail.cap_score < detail.box_score-1.0e-13 do res.cap_strict_better += 1
		}
	}
}

@(private)
group_v2_run_case :: proc(
	pf: ^Pathfinder,
	base_idx: int,
	uniform: bool,
	res: ^M4V2_Result,
	seed: u64,
	track: ^mem.Tracking_Allocator,
) -> bool {
	rng := Rng{seed}
	nodes := make([]i32,M4V2_N)
	defer delete(nodes)
	semantics := make([]Group_Semantic,M4V2_N)
	defer delete(semantics)
	if !group_v2_build_items(&rng,pf.base,nodes,semantics,uniform) do return false
	queries: [M4V2_Q]Group_V2_Query
	group_v2_build_queries(&rng,pf,semantics,&queries)
	labels: [M4V2_N]int
	label_count := 10
	if pf.base == .Tree_LCA {
		for i in 0 ..< M4V2_N {
			root := group_tree_branch_root(pf.forest,nodes[i])
			labels[i] = root == 0 ? 0 : int(root)-3
		}
	} else {
		label_count = 12
		for i in 0 ..< M4V2_N do labels[i] = min(11,int(nodes[i])*12/M4V2_HUB_N)
	}
	structural, e0 := build_labelled_structural_cells(pf,nodes,semantics,labels[:],label_count)
	if e0 != .None do return false
	defer group_cells_destroy(&structural)
	structural_k := pf.base == .Hyperbolic_Hub ? 64 : 1
	joint, e1 := build_product_cells(pf,nodes,semantics,structural_k,8)
	if e1 != .None do return false
	defer group_cells_destroy(&joint)
	group_v2_check_enclosures(pf,&joint,nodes,semantics,&queries,res)
	options := [5]Group_Search_Options{
		{best_first = false, exact_floor = false, use_dual = false},
		{best_first = true,  exact_floor = false, use_dual = false},
		{best_first = true,  exact_floor = true,  use_dual = false},
		{best_first = true,  exact_floor = true,  use_dual = false},
		{best_first = true,  exact_floor = true,  use_dual = true},
	}
	if !uniform {
		for lane in 0 ..< 3 {
			group_v2_run_lane(pf,&structural,nodes,semantics,&queries,options[lane],
				&res.structured_exact[base_idx][lane],&res.structured_false[base_idx][lane],
				&res.structured_skip[base_idx][lane],&res.counter_violations)
		}
		for lane in 3 ..< 5 {
			group_v2_run_lane(pf,&joint,nodes,semantics,&queries,options[lane],
				&res.structured_exact[base_idx][lane],&res.structured_false[base_idx][lane],
				&res.structured_skip[base_idx][lane],&res.counter_violations)
		}
	} else {
		for lane in 0 ..< 2 {
			selected := lane == 0 ? &structural : &joint
			opt := lane == 0 ? options[0] : options[4]
			group_v2_run_lane(pf,selected,nodes,semantics,&queries,opt,
				&res.uniform_exact[base_idx][lane],&res.uniform_false[base_idx][lane],
				&res.uniform_skip[base_idx][lane],&res.counter_violations)
		}
	}
	if !uniform {
		// Warm group bounds and B&B run against fresh cells before any relocation.
		workspace: Group_Search_Workspace
		before := track.total_allocation_count
		for i in 0 ..< 500 {
			query := &queries[i % M4V2_Q]
			_ = pathfinder_group_lower_bound(pf,query.q,query.sem[:],&joint.groups[i%joint.group_count])
			res.warm_group_bound_calls += 1
			got := pathfinder_search_grouped_topk(pf,&joint,nodes,semantics,query.q,&query.sem,M4V2_K,
				Group_Search_Options{best_first = true, exact_floor = true, use_dual = true},&workspace)
			res.warm_bnb_calls += 1
			if got.ok {
				res.warm_bnb_successes += 1
				res.warm_calls_per_base[base_idx] += 1
			}
		}
		res.warm_allocations += i64(track.total_allocation_count-before)
	}
	return true
}

@(private)
group_v2_relocation_check :: proc(
	pf: ^Pathfinder,
	res: ^M4V2_Result,
) -> bool {
	rng := Rng{M4V2_SEED+1}
	nodes := make([]i32,M4V2_N)
	defer delete(nodes)
	semantics := make([]Group_Semantic,M4V2_N)
	defer delete(semantics)
	if !group_v2_build_items(&rng,.Tree_LCA,nodes,semantics,false) do return false
	queries: [M4V2_Q]Group_V2_Query
	group_v2_build_queries(&rng,pf,semantics,&queries)
	cached, e := build_product_cells(pf,nodes,semantics,1,8)
	if e != .None do return false
	defer group_cells_destroy(&cached)
	stamp_before_gauge := pf.forest.stamp
	if apply_passive_gauge(pf.forest,8,mat_identity()) != .None do return false
	res.tree_gauge_preserved = stamp_fresh(stamp_before_gauge,pf.forest.stamp)
	stamp_before_move := cached.stamp
	move_dir: Dir
	move_dir[0] = 1
	if cut_and_link(pf.forest,1,2,0.625,move_dir,rot_identity()) != .None do return false
	res.tree_stamp_invalidated = !stamp_fresh(stamp_before_move,pf.forest.stamp)
	if !forest_rebuild_euler(pf.forest) do return false
	rates := [5]f64{0.35,0.5,0.65,0.8,0.95}
	if pf_init_tree(pf,pf.forest,1.0,rates[:]) != .None do return false
	rebuilt, er := build_product_cells(pf,nodes,semantics,1,8)
	if er != .None do return false
	defer group_cells_destroy(&rebuilt)
	item_group: [M4V2_N]int
	if !group_v2_item_group(&rebuilt,&item_group) do return false
	workspace: Group_Search_Workspace
	for qi in 0 ..< M4V2_Q {
		query := &queries[qi]
		want := grouped_topk_exhaustive(pf,nodes,semantics,query.q,&query.sem,M4V2_K)
		got := pathfinder_search_grouped_topk(pf,&rebuilt,nodes,semantics,query.q,&query.sem,M4V2_K,
			Group_Search_Options{best_first = true, exact_floor = true, use_dual = true},&workspace)
		if group_v2_top_equal(got,want) do res.tree_rebuild_exact += 1
		excluded_count := 0
		for gi in 0 ..< rebuilt.group_count do if got.excluded_groups[gi] do excluded_count += 1
		if excluded_count != got.groups_skipped || got.groups_evaluated+got.groups_skipped != rebuilt.group_count ||
		   got.items_evaluated+got.items_skipped != M4V2_N {
			res.counter_violations += 1
		}
		for i in 0 ..< want.count {
			item := int(want.ids[i])
			if item >= 0 && item < M4V2_N && got.excluded_groups[item_group[item]] do res.tree_rebuild_false += 1
		}
	}
	return res.tree_stamp_invalidated && res.tree_gauge_preserved
}

@(private)
m4v2_run_body :: proc(res: ^M4V2_Result, track: ^mem.Tracking_Allocator) {
	rng := Rng{M4V2_SEED}
	tree: Forest
	if !group_v2_build_tree(&rng,&tree) { res.pass = false; return }
	defer forest_destroy(&tree)
	hub: Forest
	if !group_v2_build_hub(&rng,&hub) { res.pass = false; return }
	defer forest_destroy(&hub)
	rates := [5]f64{0.35,0.5,0.65,0.8,0.95}
	ptree: Pathfinder
	hw := [8]i32{0,17,33,49,65,81,97,113}
	hr := [8]f64{0.25,0.30,0.35,0.40,0.45,0.50,0.55,0.60}
	phub: Pathfinder
	if pf_init_tree(&ptree,&tree,1.0,rates[:]) != .None ||
	   pf_init_hub(&phub,&hub,1.0,hw[:],hr[:]) != .None {
		res.pass = false
		return
	}
	if !group_v2_run_case(&ptree,0,false,res,M4V2_SEED+1,track) { res.pass = false; return }
	if !group_v2_run_case(&phub,1,false,res,M4V2_SEED+2,track) { res.pass = false; return }
	if !group_v2_run_case(&ptree,0,true,res,M4V2_SEED+3,track) { res.pass = false; return }
	if !group_v2_run_case(&phub,1,true,res,M4V2_SEED+4,track) { res.pass = false; return }
	if !group_v2_relocation_check(&ptree,res) { res.pass = false; return }
}

run_m4_v2 :: proc(res: ^M4V2_Result) {
	res^ = {}
	track: mem.Tracking_Allocator
	mem.tracking_allocator_init(&track,context.allocator)
	defer mem.tracking_allocator_destroy(&track)
	{
		context.allocator = mem.tracking_allocator(&track)
		m4v2_run_body(res,&track)
	}
	res.acct = {len(track.allocation_map),len(track.bad_free_array)}
	res.pass = true
	for base in 0 ..< 2 {
		for lane in 0 ..< 5 {
			if res.structured_exact[base][lane] != M4V2_Q || res.structured_false[base][lane] != 0 do res.pass = false
		}
		if res.structured_skip[base][4] < 0.50 || res.structured_skip[base][4] <= res.structured_skip[base][0] do res.pass = false
		for lane in 0 ..< 2 {
			if res.uniform_exact[base][lane] != M4V2_Q || res.uniform_false[base][lane] != 0 do res.pass = false
		}
	}
	res.pass = res.pass &&
		res.theta_violations == 0 && res.direct_violations == 0 && res.full_violations == 0 &&
		res.box_strict_better > 0 && res.cap_strict_better > 0 &&
		res.tree_stamp_invalidated && res.tree_gauge_preserved && res.tree_rebuild_exact == M4V2_Q && res.tree_rebuild_false == 0 &&
		res.counter_violations == 0 &&
		res.warm_group_bound_calls == 1000 && res.warm_bnb_calls == 1000 &&
		res.warm_bnb_successes == 1000 && res.warm_calls_per_base[0] == 500 && res.warm_calls_per_base[1] == 500 &&
		res.warm_allocations == 0 &&
		res.acct.leaks == 0 && res.acct.bad_frees == 0
}
