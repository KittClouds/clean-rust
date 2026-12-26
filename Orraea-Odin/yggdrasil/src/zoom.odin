package yggdrasil

// ZOOM: exact top-k. The unexplored part with the lowest bound is opened first; the search ends once that bound is
// above the k-th best distance. Equal distances are ordered by point number, exactly like an exhaustive scan.

Hit :: struct {
	dist_sq: i64,
	id:      i32,
}

Front :: struct {
	bound:       i64,
	depth, node: i32,
}

Zoom_Result :: struct {
	count, pt_evals, bound_evals: int,
	unexplored: i64, // lowest bound among everything skipped, max(i64) if nothing was; above the last distance
}

@(private)
worse :: #force_inline proc(a, b: Hit) -> bool { return a.dist_sq > b.dist_sq || (a.dist_sq == b.dist_sq && a.id > b.id) }

// Among equal bounds the deeper node goes first. Inside a cluster many bounds are 0, and this dives straight to a leaf.
@(private)
sooner :: #force_inline proc(a, b: Front) -> bool {
	if a.bound != b.bound { return a.bound < b.bound }
	if a.depth != b.depth { return a.depth > b.depth }
	return a.node < b.node
}

@(private)
heap_sift_down :: proc(h: []$T, $above: proc(a, b: T) -> bool) {
	at := 0
	for {
		child := at * 2 + 1
		if child >= len(h) { return }
		if child + 1 < len(h) && above(h[child + 1], h[child]) { child += 1 }
		if !above(h[child], h[at]) { return }
		h[at], h[child] = h[child], h[at]
		at = child
	}
}

// The new item is already in the last place.
@(private)
heap_sift_up :: proc(h: []$T, $above: proc(a, b: T) -> bool) {
	at := len(h) - 1
	for at > 0 {
		up := (at - 1) >> 1
		if !above(h[at], h[up]) { return }
		h[at], h[up] = h[up], h[at]
		at = up
	}
}

@(private)
hits_offer :: #force_inline proc(out: []Hit, count: ^int, x: Hit) {
	if count^ < len(out) {
		out[count^] = x
		count^ += 1
		heap_sift_up(out[:count^], worse)
	} else if worse(out[0], x) {
		out[0] = x
		heap_sift_down(out, worse)
	}
}

@(private)
hits_sort :: proc(out: []Hit) {
	for n := len(out) - 1; n > 0; n -= 1 {
		out[0], out[n] = out[n], out[0]
		heap_sift_down(out[:n], worse)
	}
}

@(private)
query_admitted :: proc(p: Points, q: []i32, k, room: int) -> bool {
	return p.dim >= 1 && len(q) == p.dim && k >= 0 && room >= min(k, p.n) && coords_admitted(q)
}

flat_topk :: proc(p: Points, q: []i32, k: int, out: []Hit) -> (r: Zoom_Result, ok: bool) {
	if !query_admitted(p, q, k, len(out)) { return {}, false }
	r.unexplored = max(i64)
	best := out[:min(k, p.n)]
	if len(best) == 0 { return r, true }
	for i in 0..<p.n { hits_offer(best, &r.count, {dist_sq(q, point(p, i)), i32(i)}) }
	hits_sort(best)
	r.pt_evals = p.n
	return r, true
}

// `front` needs room for every node of the tree. Nothing is allocated.
zoom_topk :: proc(t: ^Zoom_Tree, q: []i32, k: int, front: []Front, out: []Hit) -> (r: Zoom_Result, ok: bool) {
	if !query_admitted(t.points, q, k, len(out)) || len(front) < len(t.nodes) || (len(t.nodes) == 0 && t.points.n > 0) { return {}, false }
	r.unexplored = max(i64)
	best := out[:min(k, t.points.n)]
	if len(best) == 0 { return r, true }
	front[0] = {node_bound(t, 0, q), 0, 0}
	r.bound_evals = 1
	for waiting := 1; waiting > 0; {
		top := front[0]
		if r.count == len(best) && top.bound > best[0].dist_sq {
			r.unexplored = min(r.unexplored, top.bound)
			break
		}
		waiting -= 1
		front[0] = front[waiting]
		heap_sift_down(front[:waiting], sooner)
		node := t.nodes[top.node]
		if node.left < 0 {
			for m in t.order[node.first:][:node.count] { hits_offer(best, &r.count, {dist_sq(q, point(t.points, int(m))), m}) }
			r.pt_evals += int(node.count)
			continue
		}
		for child in ([2]i32{node.left, node.right}) {
			bound := node_bound(t, int(child), q)
			r.bound_evals += 1
			if r.count == len(best) && bound > best[0].dist_sq {
				r.unexplored = min(r.unexplored, bound)
				continue
			}
			front[waiting] = {bound, node.depth + 1, child}
			waiting += 1
			heap_sift_up(front[:waiting], sooner)
		}
	}
	hits_sort(best)
	return r, true
}

// RENT: the hierarchy must earn its keep. Costs are in coordinate operations: a distance is dim, a bound 3*dim
// (two box sides and one centre). The balance is what searching the hierarchy has saved against flat scans. It is
// never allowed above one flat scan, so old savings cannot carry a hierarchy that has stopped paying. Once the
// balance is negative after the warm-up, the nodes are freed and later queries scan. Addresses stay valid.
// The cost of building is already spent, so it does not enter the balance; it is reported as tree.build_cost.

RENT_WARMUP :: 8
BOUND_COST  :: 3

Forest :: struct {
	tree:         Zoom_Tree,
	materialized: bool,
	epoch:        u64, // 1 while the hierarchy stands, 2 after it was given up
	queries:      int,
	balance:      i64,
	flat_cost:    i64, // what flat scans would have cost so far
	spent:        i64, // what was spent
	gave_up_at:   int, // number of the query after which the hierarchy went; 0 if it stands
}

// Takes over the tree.
forest_make :: proc(t: Zoom_Tree) -> Forest { return {tree = t, materialized = true, epoch = 1} }

forest_destroy :: proc(f: ^Forest, allocator := context.allocator) {
	tree_destroy(&f.tree, allocator)
	f^ = {}
}

// result is a digest of the hits, aux the lowest bound among everything skipped.
forest_query :: proc(c: ^Ygg_Chain, f: ^Forest, q: []i32, k: int, front: []Front, out: []Hit) -> (z: Zoom_Result, r: Ygg_Receipt_64) {
	ok: bool
	standing := f.materialized
	if standing { z, ok = zoom_topk(&f.tree, q, k, front, out) } else { z, ok = flat_topk(f.tree.points, q, k, out) }
	if !ok { return {}, refuse(c, .ZOOM) }
	dim := i64(f.tree.points.dim)
	flat := i64(f.tree.points.n) * dim if z.count > 0 else 0
	cost := i64(z.pt_evals + z.bound_evals * BOUND_COST) * dim
	f.queries += 1
	f.flat_cost += flat
	f.spent += cost
	h := u64(0)
	for x in out[:z.count] { h = fold64(fold64(h, u64(x.dist_sq)), u64(x.id)) }
	work := Work{pt = z.pt_evals, bound = z.bound_evals, rent = flat - cost}
	if !standing { return z, seal(c, .RENT, .DEMATERIALIZED_FALLBACK, .CERTIFIED, h, u64(z.unexplored), f.epoch, work) }
	r = seal(c, .ZOOM, .CERTIFIED_EXACT, .CERTIFIED, h, u64(z.unexplored), f.epoch, work)
	f.balance = min(f.balance + flat - cost, flat)
	if f.queries >= RENT_WARMUP && f.balance < 0 {
		delete(f.tree.nodes)
		delete(f.tree.envelopes)
		f.tree.nodes, f.tree.envelopes = nil, nil
		f.materialized = false
		f.epoch += 1
		f.gave_up_at = f.queries
	}
	return z, r
}
