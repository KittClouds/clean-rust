package pantheon_r2

// ============================================================================
// Direction 1 (yggdrasil -> ferryman): Geometric Weight Calibration for Tide
// Maps Zoom_Node radii at (depth, prefix) onto ferryman.Tide's 2^k + prefix
// ball indices. Zero binary-real, zero loop-control keyword, zero divide.
// ============================================================================

import fm "../../../../ferryman/src"
import ygg "../../../../yggdrasil/src"

r2_fill_weights_walk :: proc "contextless" (
	tree: ^ygg.Zoom_Tree,
	node_id: int,
	depth: int,
	prefix: int,
	width: int,
	out_weights: []i32,
) {
	if depth >= width || node_id < 0 || node_id >= len(tree.nodes) { return }
	nd := tree.nodes[node_id]
	par_r := nd.radius
	if nd.left < 0 || nd.right < 0 {
		// Leaf above max width: leave remaining descendant edges at baseline >= 1
		return
	}
	for side in 0 ..< 2 {
		child_id := int(nd.left) if side == 0 else int(nd.right)
		child_prefix := prefix | (side << uint(depth))
		ball := (1 << uint(depth + 1)) + child_prefix
		my_r := tree.nodes[child_id].radius
		w: i64
		if par_r > my_r {
			w = par_r - my_r
		} else {
			w = par_r >> 1
		}
		if w < 1 { w = 1 }
		if w > 1_000_000 { w = 1_000_000 }
		out_weights[ball] = i32(w)
		r2_fill_weights_walk(tree, child_id, depth + 1, child_prefix, width, out_weights)
	}
}

// Builds calibrated edge weights w[2..2*(1<<width)] from Zoom_Tree radii (zero division).
r2_build_calibrated_weights :: proc "contextless" (tree: ^ygg.Zoom_Tree, width: int, out_weights: []i32) {
	n := 1 << uint(width)
	need := n << 1
	if len(out_weights) < need { return }
	out_weights[0] = 0
	out_weights[1] = 0
	for b in 2 ..< need {
		out_weights[b] = 1
	}
	if len(tree.nodes) == 0 { return }
	r2_fill_weights_walk(tree, 0, 0, 0, width, out_weights[:need])
}

// Builds uniform unit weights (ablation baseline YGG_UNIF_TIDE)
r2_build_uniform_weights :: proc "contextless" (width: int, out_weights: []i32) {
	need := 1 << uint(width + 1)
	if len(out_weights) < need { return }
	out_weights[0] = 0
	out_weights[1] = 0
	for b in 2 ..< need {
		out_weights[b] = 1
	}
}

// Builds raw-ID exponential weights (uncalibrated RAW_ID_TIDE baseline)
r2_build_raw_id_weights :: proc "contextless" (width: int, out_weights: []i32) {
	need := 1 << uint(width + 1)
	if len(out_weights) < need { return }
	out_weights[0] = 0
	out_weights[1] = 0
	for k in 1 ..= width {
		base := 1 << uint(k)
		// Deeper levels shrink by half, ignoring actual geometry
		w := i32(1 << uint(width - k))
		if w < 1 { w = 1 }
		for p in 0 ..< base {
			out_weights[base + p] = w
		}
	}
}

// Initializes ferryman.Tide from tree leaf occupancy (supply == demand).
r2_init_tide_from_tree :: proc(
	fm_chain: ^fm.Chain,
	tide: ^fm.Tide,
	tree: ^ygg.Zoom_Tree,
	width: int,
	weights: []i32,
	supply_buf: []i64,
	demand_buf: []i64,
) -> fm.Ferryman_Receipt_64 {
	n := 1 << uint(width)
	mask := u64(n - 1)
	for i in 0 ..< n {
		supply_buf[i] = 0
		demand_buf[i] = 0
	}
	for a in tree.addrs {
		ball := int(a & mask)
		supply_buf[ball] += 1
		demand_buf[ball] += 1
	}
	return fm.op_tide_init(fm_chain, tide, width, weights[:n << 1], supply_buf[:n], demand_buf[:n])
}

// Exact pairwise rank concordance permille between candidate scores and ground-truth scores.
r2_pair_rank_conc_pm :: proc "contextless" (truth: []i64, cand: []i64) -> (conc_pm: u32, conc_pairs, total_pairs: u64) {
	m := len(truth)
	if m < 2 || len(cand) != m { return 0, 0, 0 }
	for i in 0 ..< m {
		for j in (i + 1) ..< m {
			dt := truth[i] - truth[j]
			if dt == 0 { continue }
			dc := cand[i] - cand[j]
			total_pairs += 1
			if (dt > 0 && dc > 0) || (dt < 0 && dc < 0) {
				conc_pairs += 1
			}
		}
	}
	return r2_permille(conc_pairs, total_pairs), conc_pairs, total_pairs
}
