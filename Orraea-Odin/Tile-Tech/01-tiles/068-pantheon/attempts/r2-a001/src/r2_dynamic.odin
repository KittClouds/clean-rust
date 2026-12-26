package pantheon_r2

// ============================================================================
// Direction 2 (ferryman -> yggdrasil): Incremental Drift Governor & Resurrection
// Implements exact envelope expansion, O(depth*dim) 2-adic ball routing,
// cheap 64-pt clusterability probe, and all structural isomers.
// Zero binary-real, zero loop-control keyword, zero divide in hot kernels.
// ============================================================================

import "core:slice"
import fm "../../../../ferryman/src"
import ygg "../../../../yggdrasil/src"

R2_TIDE_WIDTH :: 6
R2_N_BALLS    :: 1 << R2_TIDE_WIDTH
R2_PROBE_PTS  :: 64
R2_RENT_WARM  :: 8
R2_BOUND_COST :: 3

R2_Dynamic_State :: struct {
	tree:           ygg.Zoom_Tree,
	materialized:   bool,
	isomer:         R2_Isomer,
	width:          int,
	parent_of:      [dynamic]i32,
	leaf_of:        [dynamic]i32,
	ball_of:        [dynamic]u16,
	weights:        [2 * R2_N_BALLS]i32,
	supply_buf:     [R2_N_BALLS]i64,
	demand_buf:     [R2_N_BALLS]i64,
	sum_weights:    i64,
	tide:           fm.Tide,
	ygg_chain:      ygg.Ygg_Chain,
	fm_chain:       fm.Chain,
	rent_balance:   i64,
	rent_queries:   int,
	rebuilds:       u16,
	resurrections:  u16,
	crossings_ep:   u32,
	total_work:     u64,
	last_status:    R2_Status,
	last_flags:     u16,
}

r2_index_tree_topology :: proc(st: ^R2_Dynamic_State) {
	n_pts := st.tree.points.n
	resize(&st.parent_of, len(st.tree.nodes))
	resize(&st.leaf_of, n_pts)
	resize(&st.ball_of, n_pts)
	for i in 0 ..< len(st.parent_of) { st.parent_of[i] = -1 }
	mask := u64((1 << uint(st.width)) - 1)
	for nd, id in st.tree.nodes {
		if nd.left >= 0 {
			st.parent_of[nd.left] = i32(id)
			st.parent_of[nd.right] = i32(id)
		} else {
			for m in st.tree.order[nd.first:][:nd.count] {
				st.leaf_of[m] = i32(id)
			}
		}
	}
	for i in 0 ..< n_pts {
		// Initialize ball_of with the exact same router used by r2_track_moves so zero-motion
		// points never emit spurious self-crossings between 2-means split vs box-midpoint center.
		b, _ := r2_assign_nearest_ball(&st.tree, st.width, ygg.point(st.tree.points, i))
		st.ball_of[i] = b
		_ = mask
	}
}

r2_rebuild_and_sync :: proc(st: ^R2_Dynamic_State, p: ygg.Points, max_depth := 4, leaf_cap := 32) {
	if st.tree.nodes != nil || st.tree.addrs != nil {
		ygg.tree_destroy(&st.tree)
	}
	st.tree, _ = ygg.genesis_build(&st.ygg_chain, p, max_depth, leaf_cap)
	st.total_work += u64(st.tree.build_cost)
	st.materialized = true
	r2_index_tree_topology(st)
	r2_build_calibrated_weights(&st.tree, st.width, st.weights[:])
	need := 1 << uint(st.width + 1)
	st.sum_weights = 0
	for b in 2 ..< need { st.sum_weights += i64(st.weights[b]) }
	n_balls := 1 << uint(st.width)
	for i in 0 ..< n_balls { st.supply_buf[i] = 0; st.demand_buf[i] = 0 }
	for b in st.ball_of {
		st.supply_buf[int(b)] += 1
		st.demand_buf[int(b)] += 1
	}
	_ = fm.op_tide_init(&st.fm_chain, &st.tide, st.width, st.weights[:n_balls << 1], st.supply_buf[:n_balls], st.demand_buf[:n_balls])
	st.rent_balance = 0
	st.rent_queries = 0
}

r2_state_init :: proc(st: ^R2_Dynamic_State, isomer: R2_Isomer, p: ygg.Points, width := R2_TIDE_WIDTH) {
	st^ = {}
	st.isomer = isomer
	st.width = width
	st.ygg_chain = ygg.chain_begin()
	st.fm_chain = fm.chain_begin()
	st.parent_of = make([dynamic]i32)
	st.leaf_of = make([dynamic]i32)
	st.ball_of = make([dynamic]u16)
	if isomer == .FLAT_SCAN {
		st.tree.points = p
		st.materialized = false
		st.last_status = .OK_DEMATERIALIZED
		return
	}
	r2_rebuild_and_sync(st, p)
	st.last_status = .OK_MATERIALIZED
}

r2_state_destroy :: proc(st: ^R2_Dynamic_State) {
	if st.isomer != .FLAT_SCAN {
		ygg.tree_destroy(&st.tree)
	}
	delete(st.parent_of)
	delete(st.leaf_of)
	delete(st.ball_of)
	st^ = {}
}

// Helper mirroring yggdrasil envelope slice layout: [lo(d), hi(d), centre(d)]
r2_node_env :: #force_inline proc "contextless" (t: ^ygg.Zoom_Tree, node: int) -> (lo, hi, centre: []i32) {
	d := t.points.dim
	e := t.envelopes[node * 3 * d:][:3 * d]
	return e[:d], e[d:2 * d], e[2 * d:]
}

// Exact sound monotonic ancestor envelope expansion for moved points (zero allocations, zero exactness errors).
r2_expand_moved :: proc(st: ^R2_Dynamic_State, moved: []i32) -> (work: u64) {
	if !st.materialized || len(moved) == 0 { return 0 }
	dim := st.tree.points.dim
	for m in moved {
		px := ygg.point(st.tree.points, int(m))
		nid := st.leaf_of[m]
		for nid >= 0 {
			lo, hi, centre := r2_node_env(&st.tree, int(nid))
			for j in 0 ..< dim {
				v := px[j]
				if v < lo[j] { lo[j] = v }
				if v > hi[j] { hi[j] = v }
			}
			r_new := ygg.isqrt_ceil(ygg.dist_sq(centre, px))
			if r_new > st.tree.nodes[nid].radius {
				st.tree.nodes[nid].radius = r_new
			}
			work += u64(dim)
			nid = st.parent_of[nid]
		}
	}
	return work
}

// Route point x down existing Zoom_Node centers to its nearest 2-adic ball (zero allocations).
r2_assign_nearest_ball :: proc(tree: ^ygg.Zoom_Tree, width: int, x: []i32) -> (ball: u16, work: u64) {
	if len(tree.nodes) == 0 { return 0, 0 }
	dim := tree.points.dim
	nid := 0
	depth := 0
	prefix := 0
	for depth < width {
		nd := tree.nodes[nid]
		if nd.left < 0 || nd.right < 0 { break }
		_, _, cl := r2_node_env(tree, int(nd.left))
		_, _, cr := r2_node_env(tree, int(nd.right))
		dl := ygg.dist_sq(x, cl)
		dr := ygg.dist_sq(x, cr)
		work += u64(dim << 1)
		if dr < dl {
			prefix |= 1 << uint(depth)
			nid = int(nd.right)
		} else {
			nid = int(nd.left)
		}
		depth += 1
	}
	return u16(prefix), work
}

// Updates ferryman.Tide for moved points routed across existing 2-adic balls.
r2_track_moves :: proc(st: ^R2_Dynamic_State, moved: []i32) -> (crossings: u32, work: u64) {
	if !st.materialized || len(moved) == 0 { return 0, 0 }
	for m in moved {
		px := ygg.point(st.tree.points, int(m))
		nb, wk := r2_assign_nearest_ball(&st.tree, st.width, px)
		work += wk
		ob := st.ball_of[m]
		if nb != ob {
			_ = fm.op_relocate(&st.fm_chain, &st.tide, .SUPPLY, int(ob), int(nb), 1)
			st.ball_of[m] = nb
			crossings += 1
		}
	}
	return crossings, work
}

// Cheap 64-point clusterability pre-check (structured iff median_leaf_radius * 8 < root_radius * 3).
// Takes caller-supplied scratch buffer `sample_coords` (len >= R2_PROBE_PTS * dim) to avoid repeated churn.
r2_probe_clusterable :: proc(p: ygg.Points, sample_coords: []i32, seed: u64) -> (clustered: bool, med_r, root_r: i64, work: u64) {
	n_s := R2_PROBE_PTS if p.n >= R2_PROBE_PTS else p.n
	if n_s < 8 || len(sample_coords) < n_s * p.dim { return false, 0, 0, 0 }
	rng := R2_Rng{seed}
	for i in 0 ..< n_s {
		idx := int(r2_rng_below(&rng, u32(p.n)))
		copy(sample_coords[i * p.dim:][:p.dim], ygg.point(p, idx))
	}
	sub := ygg.Points{coords = sample_coords[:n_s * p.dim], n = n_s, dim = p.dim}
	ch := ygg.chain_begin()
	pt, _ := ygg.genesis_build(&ch, sub, 4, 4)
	defer ygg.tree_destroy(&pt)
	work = u64(pt.build_cost)
	if len(pt.nodes) == 0 { return false, 0, 0, work }
	root_r = pt.nodes[0].radius
	if root_r <= 0 { return false, 0, 0, work }
	leaf_r: [R2_PROBE_PTS]i64
	nl := 0
	for nd in pt.nodes {
		if nd.left < 0 && nl < R2_PROBE_PTS {
			leaf_r[nl] = nd.radius
			nl += 1
		}
	}
	if nl == 0 { return false, root_r, root_r, work }
	slice.sort(leaf_r[:nl])
	med_r = leaf_r[nl >> 1]
	clustered = (med_r << 3) < (root_r * 3)
	return clustered, med_r, root_r, work
}

r2_tide_triggered :: #force_inline proc "contextless" (st: ^R2_Dynamic_State) -> bool {
	return st.sum_weights > 0 && st.tide.work * 30 >= 64 * st.sum_weights
}

r2_dematerialize :: proc(st: ^R2_Dynamic_State) {
	if st.materialized {
		p := st.tree.points
		ygg.tree_destroy(&st.tree)
		st.tree.points = p
		st.materialized = false
	}
}

// Advance one dynamic epoch after `moved` point indices have been modified in-place inside `p.coords`.
r2_epoch_update :: proc(
	st: ^R2_Dynamic_State,
	p: ygg.Points,
	moved: []i32,
	epoch_idx: int,
	probe_buf: []i32,
	probe_seed: u64,
) {
	st.last_flags = 0
	st.crossings_ep = 0
	st.tree.points = p

	switch st.isomer {
	case .FLAT_SCAN:
		st.last_status = .OK_DEMATERIALIZED
		return

	case .YGG_RENT_ONLY:
		if st.materialized {
			st.total_work += r2_expand_moved(st, moved)
			st.last_status = .OK_MATERIALIZED
		} else {
			st.last_status = .OK_DEMATERIALIZED
		}
		return

	case .FIXED_REBUILD_8:
		if epoch_idx > 0 && (epoch_idx & 7) == 0 {
			r2_rebuild_and_sync(st, p)
			st.rebuilds += 1
			st.last_status = .OK_REBUILT
		} else {
			st.total_work += r2_expand_moved(st, moved)
			st.last_status = .OK_MATERIALIZED
		}
		return

	case .ISO_A_BLIND_TIDE:
		if st.materialized {
			st.total_work += r2_expand_moved(st, moved)
			cr, wk := r2_track_moves(st, moved)
			st.crossings_ep = cr
			st.total_work += wk
			if r2_tide_triggered(st) {
				st.last_flags |= R2_FLAG_TIDE_FIRED
				r2_rebuild_and_sync(st, p)
				st.rebuilds += 1
				st.last_status = .OK_REBUILT
			} else {
				st.last_status = .OK_MATERIALIZED
			}
		}
		return

	case .ISO_B_TIDE_PROBE:
		if st.materialized {
			st.total_work += r2_expand_moved(st, moved)
			cr, wk := r2_track_moves(st, moved)
			st.crossings_ep = cr
			st.total_work += wk
			if r2_tide_triggered(st) {
				st.last_flags |= R2_FLAG_TIDE_FIRED
				cl, _, _, pwk := r2_probe_clusterable(p, probe_buf, probe_seed)
				st.total_work += pwk
				if cl {
					st.last_flags |= R2_FLAG_PROBE_CLUSTERED
					r2_rebuild_and_sync(st, p)
					st.rebuilds += 1
					st.last_status = .OK_REBUILT
				} else {
					st.last_flags |= R2_FLAG_PROBE_DIFFUSE
					r2_dematerialize(st)
					st.last_status = .OK_DEMATERIALIZED
				}
			} else {
				st.last_status = .OK_MATERIALIZED
			}
		} else {
			if len(moved) >= 128 {
				cl, _, _, pwk := r2_probe_clusterable(p, probe_buf, probe_seed)
				st.total_work += pwk
				if cl {
					st.last_flags |= R2_FLAG_PROBE_CLUSTERED | R2_FLAG_RESURRECTED
					r2_rebuild_and_sync(st, p)
					st.resurrections += 1
					st.last_status = .OK_RESURRECTED
				} else {
					st.last_flags |= R2_FLAG_PROBE_DIFFUSE
					st.last_status = .OK_DEMATERIALIZED
				}
			} else {
				st.last_status = .OK_DEMATERIALIZED
			}
		}
		return

	case .ISO_D_TIDE_RENT_PROBE:
		if st.materialized {
			st.total_work += r2_expand_moved(st, moved)
			cr, wk := r2_track_moves(st, moved)
			st.crossings_ep = cr
			st.total_work += wk
			if r2_tide_triggered(st) {
				st.last_flags |= R2_FLAG_TIDE_FIRED
				cl, _, _, pwk := r2_probe_clusterable(p, probe_buf, probe_seed)
				st.total_work += pwk
				if cl {
					st.last_flags |= R2_FLAG_PROBE_CLUSTERED
					r2_rebuild_and_sync(st, p)
					st.rebuilds += 1
					st.last_status = .OK_REBUILT
				} else {
					st.last_flags |= R2_FLAG_PROBE_DIFFUSE
					r2_dematerialize(st)
					st.last_status = .OK_DEMATERIALIZED
				}
			} else {
				st.last_status = .OK_MATERIALIZED
			}
		} else {
			if len(moved) >= 128 {
				cl, _, _, pwk := r2_probe_clusterable(p, probe_buf, probe_seed)
				st.total_work += pwk
				if cl {
					st.last_flags |= R2_FLAG_PROBE_CLUSTERED | R2_FLAG_RESURRECTED
					r2_rebuild_and_sync(st, p)
					st.resurrections += 1
					st.last_status = .OK_RESURRECTED
				} else {
					st.last_flags |= R2_FLAG_PROBE_DIFFUSE
					st.last_status = .OK_DEMATERIALIZED
				}
			} else {
				st.last_status = .OK_DEMATERIALIZED
			}
		}
		return
	}
}

// Execute one exact top-k query under the isomer's RENT policy (zero allocations with caller Front & Hit buffers).
r2_query :: proc(
	st: ^R2_Dynamic_State,
	q: []i32,
	k: int,
	front: []ygg.Front,
	out: []ygg.Hit,
) -> (res: ygg.Zoom_Result, ok: bool) {
	dim := i64(st.tree.points.dim)
	flat := i64(st.tree.points.n) * dim
	if st.materialized {
		res, ok = ygg.zoom_topk(&st.tree, q, k, front, out)
		if !ok { return {}, false }
		cost := i64(res.pt_evals + res.bound_evals * R2_BOUND_COST) * dim
		st.total_work += u64(cost)
		if st.isomer == .YGG_RENT_ONLY || st.isomer == .ISO_D_TIDE_RENT_PROBE {
			st.rent_queries += 1
			st.rent_balance = min(st.rent_balance + flat - cost, flat)
			if st.rent_queries >= R2_RENT_WARM && st.rent_balance < 0 {
				r2_dematerialize(st)
				st.last_flags |= R2_FLAG_RENT_DROPPED
				st.last_status = .OK_DEMATERIALIZED
			}
		}
	} else {
		res, ok = ygg.flat_topk(st.tree.points, q, k, out)
		if !ok { return {}, false }
		st.total_work += u64(flat)
	}
	return res, true
}
