package walshveil

import "core:math/bits"

// Blocks i and j are joined when either may influence the other. Directed dependencies are stored both ways, because
// a shared label hides a leak in either direction.
Wv_Graph :: struct {
	n:   int,
	adj: [MAX_BLOCKS]Block_Set,
}

NO_COLOR :: u16(0xffff)

Wv_Coloring :: struct {
	color:  [MAX_BLOCKS]u16,
	colors: int,
	lower:  int, // size of a clique that was found; no colouring can use fewer
	proven: bool, // colors is the true minimum
	work:   u64,
}

graph_link :: proc "contextless" (g: ^Wv_Graph, i, j: int) -> bool {
	if i < 0 || j < 0 || i >= g.n || j >= g.n { return false }
	if i != j {
		set_put(&g.adj[i], j)
		set_put(&g.adj[j], i)
	}
	return true
}

graph_degree :: proc "contextless" (g: ^Wv_Graph, i: int) -> (d: int) {
	for w in g.adj[i] { d += int(bits.count_ones(w)) }
	return
}

// The lowest colour no neighbour uses.
@(private)
free_color :: proc "contextless" (g: ^Wv_Graph, c: ^Wv_Coloring, i: int) -> int {
	used: Block_Set
	for w, word in g.adj[i] {
		for rest := w; rest != 0; rest &= rest - 1 {
			q := c.color[word << 6 + int(bits.count_trailing_zeros(rest))]
			if q != NO_COLOR { set_put(&used, int(q)) }
			c.work += 1
		}
	}
	for w, word in used { if ~w != 0 { return word << 6 + int(bits.count_trailing_zeros(~w)) } }
	return MAX_BLOCKS
}

@(private)
color_count :: proc "contextless" (g: ^Wv_Graph, c: ^Wv_Coloring) {
	c.colors = 0
	for q in c.color[:g.n] { c.colors = max(c.colors, int(q) + 1) }
}

Color_Method :: enum u8 {
	GREEDY, // in block order
	BY_DEGREE, // busiest blocks first
	DSATUR, // the block with the most different neighbouring colours first
}

graph_color :: proc "contextless" (g: ^Wv_Graph, method: Color_Method, c: ^Wv_Coloring) {
	c^ = {}
	for &q in c.color { q = NO_COLOR }
	degree: [MAX_BLOCKS]int
	for i in 0 ..< g.n { degree[i] = graph_degree(g, i) }
	seen: [MAX_BLOCKS]Block_Set // colours next to each block, kept for DSATUR
	for step in 0 ..< g.n {
		pick := step
		if method != .GREEDY {
			best := -1
			for i in 0 ..< g.n {
				if c.color[i] != NO_COLOR { continue }
				key := degree[i]
				if method == .DSATUR { for w in seen[i] { key += int(bits.count_ones(w)) << 9 } }
				if key > best { best, pick = key, i }
			}
			c.work += u64(g.n)
		}
		q := free_color(g, c, pick)
		c.color[pick] = u16(q)
		if method == .DSATUR {
			for w, word in g.adj[pick] {
				for rest := w; rest != 0; rest &= rest - 1 { set_put(&seen[word << 6 + int(bits.count_trailing_zeros(rest))], q) }
			}
		}
	}
	color_count(g, c)
	c.lower = clique_found(g)
	c.proven = c.colors == c.lower
}

// Grows one clique from each block, taking the busiest common neighbour every time.
@(private)
clique_found :: proc "contextless" (g: ^Wv_Graph) -> (best: int) {
	for i in 0 ..< g.n {
		common := g.adj[i]
		size := 1
		for {
			pick, top := -1, -1
			for w, word in common {
				for rest := w; rest != 0; rest &= rest - 1 {
					j := word << 6 + int(bits.count_trailing_zeros(rest))
					shared := 0
					for x, k in g.adj[j] { shared += int(bits.count_ones(x & common[k])) }
					if shared > top { top, pick = shared, j }
				}
			}
			if pick < 0 { break }
			size += 1
			common &= g.adj[pick]
		}
		best = max(best, size)
	}
	return
}

// Tries to empty the highest colour: move each of its blocks to a lower colour, if need be by first moving the single
// neighbour that stands in the way. Repeats while whole colours disappear.
color_recolor :: proc "contextless" (g: ^Wv_Graph, c: ^Wv_Coloring) {
	for c.colors > c.lower {
		trial := c^
		top := u16(c.colors - 1)
		cleared := true
		blocks: for i in 0 ..< g.n {
			if trial.color[i] != top { continue }
			if q := free_color(g, &trial, i); q < int(top) {
				trial.color[i] = u16(q)
				continue
			}
			for q in 0 ..< top {
				blocker, count := -1, 0
				for w, word in g.adj[i] {
					for rest := w; rest != 0; rest &= rest - 1 {
						j := word << 6 + int(bits.count_trailing_zeros(rest))
						if trial.color[j] == q { blocker, count = j, count + 1 }
					}
				}
				trial.work += 1
				if count != 1 { continue }
				trial.color[i] = q
				trial.color[blocker] = NO_COLOR
				if r := free_color(g, &trial, blocker); r < int(top) {
					trial.color[blocker] = u16(r)
					continue blocks
				}
				trial.color[blocker] = q
				trial.color[i] = top
			}
			cleared = false
			break
		}
		if !cleared {
			c.work = trial.work
			break
		}
		color_count(g, &trial)
		c^ = trial
	}
	c.proven = c.colors == c.lower
}

// Backtracking for small graphs. Lowers colors to the true minimum and sets proven, or gives up after node_budget
// placements and leaves the best colouring found.
color_exact :: proc "contextless" (g: ^Wv_Graph, node_budget: int, c: ^Wv_Coloring) -> (nodes: int) {
	if g.n > 64 { return 0 }
	order: [64]int
	for i in 0 ..< g.n {
		at := i
		for at > 0 && graph_degree(g, order[at - 1]) < graph_degree(g, i) {
			order[at] = order[at - 1]
			at -= 1
		}
		order[at] = i
	}
	for !c.proven && c.colors > max(c.lower, 1) {
		limit := c.colors - 1
		color, next, high: [65]int // high[d] = colours used by the first d blocks
		depth := 0
		for depth >= 0 && depth < g.n {
			if nodes >= node_budget { return }
			nodes += 1
			i := order[depth]
			found := false
			for q := next[depth]; q < min(limit, high[depth] + 1); q += 1 {
				clash := false
				for e in 0 ..< depth {
					if color[e] == q && set_has(g.adj[i], order[e]) { clash = true; break }
				}
				if clash { continue }
				color[depth], next[depth] = q, q + 1
				high[depth + 1] = max(high[depth], q + 1)
				found = true
				break
			}
			if found {
				depth += 1
				next[depth] = 0
			} else {
				depth -= 1
			}
		}
		if depth < 0 {
			c.lower = c.colors
			break
		}
		for i, d in order[:g.n] { c.color[i] = u16(color[d]) }
		color_count(g, c)
	}
	c.proven = c.colors == c.lower
	return
}

// A new edge between two blocks of one colour: moves one end to a free colour, if there is one below the limit.
color_add_edge :: proc "contextless" (g: ^Wv_Graph, c: ^Wv_Coloring, i, j: int) -> bool {
	if i == j || !graph_link(g, i, j) { return false }
	c.lower = max(c.lower, 2)
	c.proven = false
	if c.color[i] == c.color[j] {
		a, b := free_color(g, c, i), free_color(g, c, j)
		if a <= b { c.color[i] = u16(a) } else { c.color[j] = u16(b) }
		color_count(g, c)
	}
	c.proven = c.colors == c.lower
	return true
}

coloring_clashes :: proc "contextless" (g: ^Wv_Graph, color: []u16) -> (n: int) {
	for i in 0 ..< g.n {
		for j in 0 ..< i { n += int(set_has(g.adj[i], j) && color[i] == color[j]) }
	}
	return
}

// Colours become labels. Refuses a colouring that joins two linked blocks.
schedule_from_coloring :: proc "contextless" (g: ^Wv_Graph, c: ^Wv_Coloring, s: ^Wv_Label_Schedule) -> Wv_Status {
	if g.n < 1 || g.n > MAX_BLOCKS { return .REFUSED_CAPACITY }
	if coloring_clashes(g, c.color[:g.n]) != 0 { return .REFUSED_GRAPH_MISMATCH }
	return labels_from(s, .COLORS, c.color[:g.n], next_log(c.colors))
}
