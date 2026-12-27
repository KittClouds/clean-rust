// The union-find healer (after Delfosse and Nickerson). Every particle is the seed of a cluster. Clusters with an odd number
// of particles grow by half an edge at a time in all directions; clusters that touch become one. A cluster rests when it
// is even or has reached the rim. Then each cluster is healed inside itself.
//
// Lost cells are edges that are grown from the start. This variant looks at every edge in every round, which is slower for
// very large sheets than the published bookkeeping and gives the same clusters.
package synodia

Union :: struct {
	up:     [MAX_NODES]i16, // the cluster each place belongs to
	size:   [MAX_NODES]i16,
	odd:    [MAX_NODES]bool, // of the cluster
	rim:    [MAX_NODES]bool, // the cluster has reached the rim
	grown:  [MAX_EDGES]u8, // 0, 1 or 2 halves
	marks:  [MAX_NODES]bool,
	seen:   [MAX_NODES]bool,
	parent: [MAX_NODES]i16, // the edge towards the root of the tree, RIM for none
	order:  [MAX_NODES]i16,
	rounds: int, // of growth, for the last healing
}

@(private)
root :: proc "contextless" (u: ^Union, v: i16) -> i16 {
	v := v
	for u.up[v] != v {
		u.up[v] = u.up[u.up[v]]
		v = u.up[v]
	}
	return v
}

@(private)
join :: proc "contextless" (u: ^Union, g: ^Graph, e: int) {
	a := root(u, g.a[e])
	if g.b[e] == RIM {
		u.rim[a] = true
		return
	}
	b := root(u, g.b[e])
	if a == b {return}
	if u.size[a] < u.size[b] {a, b = b, a}
	u.up[b] = a
	u.size[a] += u.size[b]
	u.odd[a] ~= u.odd[b]
	u.rim[a] |= u.rim[b]
}

// Writes a repair that removes every particle in marks. `lost` may be nil.
heal_union :: proc "contextless" (u: ^Union, g: ^Graph, marks, lost, fix: []bool) {
	for v in 0 ..< g.n_nodes {
		u.up[v], u.size[v] = i16(v), 1
		u.odd[v], u.rim[v] = marks[v], false
		u.marks[v], u.seen[v], u.parent[v] = marks[v], false, RIM
	}
	for e in 0 ..< g.n_edges {
		fix[e] = false
		u.grown[e] = 2 if lost != nil && lost[e] else 0
	}
	for e in 0 ..< g.n_edges {
		if u.grown[e] == 2 {join(u, g, e)}
	}
	u.rounds = 0
	for {
		restless: [MAX_NODES]bool
		any := false
		for v in 0 ..< g.n_nodes {
			r := root(u, i16(v))
			restless[v] = u.odd[r] && !u.rim[r]
			any ||= restless[v]
		}
		if !any {break}
		u.rounds += 1
		for e in 0 ..< g.n_edges {
			if u.grown[e] == 2 {continue}
			by := u8(restless[g.a[e]]) + (0 if g.b[e] == RIM else u8(restless[g.b[e]]))
			u.grown[e] = min(u.grown[e] + by, 2)
		}
		for e in 0 ..< g.n_edges {
			if u.grown[e] == 2 {join(u, g, e)}
		}
	}

	// A tree through every cluster, from the rim where it is reached. Then from the leaves inward: a particle steps
	// over its edge to the parent, where it meets another one, moves on or leaves over the rim.
	n := 0
	for e in 0 ..< g.n_edges {
		if u.grown[e] == 2 && g.b[e] == RIM && !u.seen[g.a[e]] {
			u.seen[g.a[e]], u.parent[g.a[e]] = true, i16(e)
			u.order[n] = g.a[e]
			n += 1
		}
	}
	from := 0
	for v in 0 ..= g.n_nodes {
		for ; from < n; from += 1 {
			w := u.order[from]
			for i in g.first[w] ..< g.first[w + 1] {
				e := g.around[i]
				if u.grown[e] != 2 || g.b[e] == RIM {continue}
				far := g.a[e] if g.b[e] == w else g.b[e]
				if u.seen[far] {continue}
				u.seen[far], u.parent[far] = true, e
				u.order[n] = far
				n += 1
			}
		}
		if v == g.n_nodes {break}
		if !u.seen[v] {
			u.seen[v] = true
			u.order[n] = i16(v)
			n += 1
		}
	}
	for i := n - 1; i >= 0; i -= 1 {
		v := u.order[i]
		e := u.parent[v]
		if !u.marks[v] || e == RIM {continue}
		fix[e] = true
		u.marks[v] = false
		if g.b[e] != RIM {u.marks[g.a[e] if g.b[e] == v else g.b[e]] ~= true}
	}
}
