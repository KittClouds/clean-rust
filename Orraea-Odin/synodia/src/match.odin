// The matching healer: a repair with as few steps as possible. Particles are matched in pairs or sent over the rim. With
// b(i) the way from particle i to the rim and d(i,j) the way between two, pairing saves b(i) + b(j) - d(i,j). So the
// lightest repair is a matching with the greatest saving, found with Edmonds' blossoms in whole numbers.
//
// Vertices are numbered from 1; 0 means none. Numbers above n are blossoms: odd rings that act as one vertex.
package synodia

MAX_PARTICLES :: 255
@(private)
V :: MAX_PARTICLES + 1
@(private)
VV :: 2 * V

Pair_Edge :: struct {
	u, v: i16,
	w:    i32,
}

Match :: struct {
	// Ways through the sheet.
	rim_way:   [MAX_NODES]i16,
	rim_edge:  [MAX_NODES]i16, // the first step towards the rim
	way:       [MAX_NODES]i16,
	towards:   [V][MAX_NODES]i16, // the first step back towards particle i
	ring:      [2 * MAX_EDGES + MAX_NODES + 1]i16, // places still to visit: short ways to the front, others to the back
	at:        [V]i16,
	// The matching.
	g:         [VV][VV]Pair_Edge,
	from:      [VV][V]i16, // the member of blossom b that holds vertex x
	members:   [VV][V]i16,
	count:     [VV]int,
	label:     [VV]i32,
	mate:      [VV]i16,
	slack:     [VV]i16,
	top:       [VV]i16, // the outermost blossom around a vertex
	parent:    [VV]i16,
	side:      [VV]i8, // 0 outer, 1 inner, -1 free
	visited:   [VV]int,
	visit:     int,
	queue:     [V * V]i16,
	head, tail: int,
	n, n_x:    int,
	steps:     int, // of the last repair, lost cells not counted
}

FAR :: i16(max(i16))

// Shortest ways from everything already in the ring. Lost cells cost nothing.
@(private)
spread :: proc "contextless" (m: ^Match, g: ^Graph, lost: []bool, way, back: []i16, first, last: int, limit: i16) {
	lo, hi := first, last
	for lo < hi {
		v := m.ring[lo]
		lo += 1
		for i in g.first[v] ..< g.first[v + 1] {
			e := g.around[i]
			if g.b[e] == RIM {continue}
			far := g.a[e] if g.b[e] == v else g.b[e]
			free := lost != nil && lost[e]
			next := way[v] + (0 if free else 1)
			if next >= way[far] || next > limit {continue}
			way[far], back[far] = next, e
			if free && lo > 0 {
				lo -= 1
				m.ring[lo] = far
			} else {
				m.ring[hi] = far
				hi += 1
			}
		}
	}
}

// Writes a lightest repair. False when there are more than MAX_PARTICLES particles; then nothing is written.
heal_match :: proc "contextless" (m: ^Match, g: ^Graph, marks, lost, fix: []bool) -> bool {
	n := 0
	for v in 0 ..< g.n_nodes {
		if !marks[v] {continue}
		if n == MAX_PARTICLES {return false}
		n += 1
		m.at[n] = i16(v)
	}
	for e in 0 ..< g.n_edges {fix[e] = false}
	m.n, m.steps = n, 0
	if n == 0 {return true}

	// From the rim inward. Places beside a lost rim cell are at no distance and go first.
	k := 0
	for v in 0 ..< g.n_nodes {m.rim_way[v] = FAR}
	for pass in 0 ..< 2 {
		for e in 0 ..< g.n_edges {
			if g.b[e] != RIM {continue}
			free := lost != nil && lost[e]
			if free != (pass == 0) || m.rim_way[g.a[e]] <= i16(pass) {continue}
			m.rim_way[g.a[e]], m.rim_edge[g.a[e]] = i16(pass), i16(e)
			m.ring[k] = g.a[e]
			k += 1
		}
	}
	spread(m, g, lost, m.rim_way[:], m.rim_edge[:], 0, k, FAR - 1)

	longest: i16
	for i in 1 ..= n {longest = max(longest, m.rim_way[m.at[i]])}
	for i in 1 ..= n {
		for v in 0 ..< g.n_nodes {m.way[v] = FAR}
		s := m.at[i]
		m.way[s], m.towards[i][s], m.ring[0] = 0, RIM, s
		spread(m, g, lost, m.way[:], m.towards[i][:], 0, 1, m.rim_way[s] + longest - 1)
		for j in 1 ..= n {
			d := m.way[m.at[j]]
			saved := i32(m.rim_way[s]) + i32(m.rim_way[m.at[j]]) - i32(d)
			m.g[i][j] = {i16(i), i16(j), saved if i != j && d != FAR && saved > 0 else 0}
		}
	}
	greatest_matching(m)

	for i in 1 ..= n {
		v := m.at[i]
		if j := m.mate[i]; j != 0 {
			if int(j) > i {continue}
			for v != m.at[j] {
				e := m.towards[j][v]
				fix[e] ~= true
				v = g.a[e] if g.b[e] == v else g.b[e]
			}
			continue
		}
		for v != RIM {
			e := m.rim_edge[v]
			fix[e] ~= true
			v = RIM if g.b[e] == RIM else g.a[e] if g.b[e] == v else g.b[e]
		}
	}
	for e in 0 ..< g.n_edges {m.steps += int(fix[e] && (lost == nil || !lost[e]))}
	return true
}

@(private)
gap :: #force_inline proc "contextless" (m: ^Match, e: Pair_Edge) -> i32 {
	return m.label[e.u] + m.label[e.v] - m.g[e.u][e.v].w * 2
}
@(private)
closer :: proc "contextless" (m: ^Match, u, x: i16) {
	if m.slack[x] == 0 || gap(m, m.g[u][x]) < gap(m, m.g[m.slack[x]][x]) {m.slack[x] = u}
}
@(private)
set_slack :: proc "contextless" (m: ^Match, x: i16) {
	m.slack[x] = 0
	for u in 1 ..= i16(m.n) {
		if m.g[u][x].w > 0 && m.top[u] != x && m.side[m.top[u]] == 0 {closer(m, u, x)}
	}
}
@(private)
push :: proc "contextless" (m: ^Match, x: i16) {
	if int(x) <= m.n {
		m.queue[m.tail] = x
		m.tail += 1
		return
	}
	for i in 0 ..< m.count[x] {push(m, m.members[x][i])}
}
@(private)
set_top :: proc "contextless" (m: ^Match, x, b: i16) {
	m.top[x] = b
	if int(x) > m.n {
		for i in 0 ..< m.count[x] {set_top(m, m.members[x][i], b)}
	}
}
@(private)
flip_order :: proc "contextless" (list: []i16) {
	for i, j := 0, len(list) - 1; i < j; i, j = i + 1, j - 1 {list[i], list[j] = list[j], list[i]}
}
// The place of xr in the ring of b, on the side where the way from the base is even.
@(private)
place_in :: proc "contextless" (m: ^Match, b, xr: i16) -> int {
	k := 0
	for m.members[b][k] != xr {k += 1}
	if k & 1 == 0 {return k}
	flip_order(m.members[b][1:m.count[b]])
	return m.count[b] - k
}
@(private)
set_mate :: proc "contextless" (m: ^Match, u, v: i16) {
	e := m.g[u][v]
	m.mate[u] = e.v
	if int(u) <= m.n {return}
	xr := m.from[u][e.u]
	k := place_in(m, u, xr)
	for i in 0 ..< k {set_mate(m, m.members[u][i], m.members[u][i ~ 1])}
	set_mate(m, xr, v)
	list := m.members[u][:m.count[u]]
	flip_order(list[:k])
	flip_order(list[k:])
	flip_order(list)
}
@(private)
augment :: proc "contextless" (m: ^Match, u, v: i16) {
	u, v := u, v
	for {
		next := m.top[m.mate[u]]
		set_mate(m, u, v)
		if next == 0 {return}
		set_mate(m, next, m.top[m.parent[next]])
		u, v = m.top[m.parent[next]], next
	}
}
@(private)
meeting :: proc "contextless" (m: ^Match, u, v: i16) -> i16 {
	u, v := u, v
	m.visit += 1
	for u != 0 || v != 0 {
		if u != 0 {
			if m.visited[u] == m.visit {return u}
			m.visited[u] = m.visit
			u = m.top[m.mate[u]]
			if u != 0 {u = m.top[m.parent[u]]}
		}
		u, v = v, u
	}
	return 0
}
@(private)
add_blossom :: proc "contextless" (m: ^Match, u, base, v: i16) {
	b := i16(m.n + 1)
	for int(b) <= m.n_x && m.top[b] != 0 {b += 1}
	if int(b) > m.n_x {m.n_x += 1}
	m.label[b], m.side[b], m.mate[b] = 0, 0, m.mate[base]
	m.members[b][0] = base
	k := 1
	for start, half in ([2]i16{u, v}) {
		for x := start; x != base; {
			y := m.top[m.mate[x]]
			m.members[b][k], m.members[b][k + 1] = x, y
			k += 2
			push(m, y)
			x = m.top[m.parent[y]]
		}
		if half == 0 {flip_order(m.members[b][1:k])}
	}
	m.count[b] = k
	set_top(m, b, b)
	for x in 1 ..= m.n_x {m.g[b][x].w, m.g[x][b].w = 0, 0}
	for x in 1 ..= m.n {m.from[b][x] = 0}
	for i in 0 ..< k {
		xs := m.members[b][i]
		for x in 1 ..= m.n_x {
			if m.g[b][x].w == 0 || gap(m, m.g[xs][x]) < gap(m, m.g[b][x]) {m.g[b][x], m.g[x][b] = m.g[xs][x], m.g[x][xs]}
		}
		for x in 1 ..= m.n {
			if m.from[xs][x] != 0 {m.from[b][x] = xs}
		}
	}
	set_slack(m, b)
}
@(private)
open_blossom :: proc "contextless" (m: ^Match, b: i16) {
	for i in 0 ..< m.count[b] {set_top(m, m.members[b][i], m.members[b][i])}
	xr := m.from[b][m.g[b][m.parent[b]].u]
	k := place_in(m, b, xr)
	for i := 0; i < k; i += 2 {
		xs, next := m.members[b][i], m.members[b][i + 1]
		m.parent[xs] = m.g[next][xs].u
		m.side[xs], m.side[next] = 1, 0
		m.slack[xs] = 0
		set_slack(m, next)
		push(m, next)
	}
	m.side[xr], m.parent[xr] = 1, m.parent[b]
	for i in k + 1 ..< m.count[b] {
		xs := m.members[b][i]
		m.side[xs] = -1
		set_slack(m, xs)
	}
	m.top[b] = 0
}
// A tight edge was found. True when it completes a way that makes the matching larger.
@(private)
found :: proc "contextless" (m: ^Match, e: Pair_Edge) -> bool {
	u, v := m.top[e.u], m.top[e.v]
	if m.side[v] == -1 {
		m.parent[v], m.side[v] = e.u, 1
		next := m.top[m.mate[v]]
		m.slack[v], m.slack[next], m.side[next] = 0, 0, 0
		push(m, next)
	} else if m.side[v] == 0 {
		base := meeting(m, u, v)
		if base == 0 {
			augment(m, u, v)
			augment(m, v, u)
			return true
		}
		add_blossom(m, u, base, v)
	}
	return false
}
@(private)
enlarge :: proc "contextless" (m: ^Match) -> bool {
	for x in 0 ..= m.n_x {m.side[x], m.slack[x] = -1, 0}
	m.head, m.tail = 0, 0
	for x in 1 ..= i16(m.n_x) {
		if m.top[x] == x && m.mate[x] == 0 {
			m.parent[x], m.side[x] = 0, 0
			push(m, x)
		}
	}
	if m.tail == 0 {return false}
	for {
		for m.head < m.tail {
			u := m.queue[m.head]
			m.head += 1
			if m.side[m.top[u]] == 1 {continue}
			for v in 1 ..= i16(m.n) {
				if m.g[u][v].w <= 0 || m.top[u] == m.top[v] {continue}
				if gap(m, m.g[u][v]) != 0 {
					closer(m, u, m.top[v])
				} else if found(m, m.g[u][v]) {
					return true
				}
			}
		}
		d := max(i32)
		for b in m.n + 1 ..= m.n_x {
			if int(m.top[b]) == b && m.side[b] == 1 {d = min(d, m.label[b] >> 1)}
		}
		for x in 1 ..= m.n_x {
			if int(m.top[x]) != x || m.slack[x] == 0 {continue}
			room := gap(m, m.g[m.slack[x]][x])
			if m.side[x] == -1 {d = min(d, room)} else if m.side[x] == 0 {d = min(d, room >> 1)}
		}
		for u in 1 ..= m.n {
			switch m.side[m.top[u]] {
			case 0:
				if m.label[u] <= d {return false}
				m.label[u] -= d
			case 1:
				m.label[u] += d
			}
		}
		for b in m.n + 1 ..= m.n_x {
			if int(m.top[b]) != b {continue}
			if m.side[b] == 0 {m.label[b] += d * 2} else if m.side[b] == 1 {m.label[b] -= d * 2}
		}
		m.head, m.tail = 0, 0
		for x in 1 ..= i16(m.n_x) {
			if m.top[x] != x || m.slack[x] == 0 || m.top[m.slack[x]] == x {continue}
			if e := m.g[m.slack[x]][x]; gap(m, e) == 0 && found(m, e) {return true}
		}
		for b in i16(m.n + 1) ..= i16(m.n_x) {
			if m.top[b] == b && m.side[b] == 1 && m.label[b] == 0 {open_blossom(m, b)}
		}
	}
}
@(private)
greatest_matching :: proc "contextless" (m: ^Match) {
	m.n_x = m.n
	most: i32
	m.mate = {}
	m.top = {}
	m.count = {}
	m.visited = {}
	m.visit = 0
	for u in 1 ..= m.n {
		m.top[u] = i16(u)
		for v in 1 ..= m.n {
			m.from[u][v] = i16(u) if u == v else 0
			most = max(most, m.g[u][v].w)
		}
	}
	// Edges to blossoms carry the pair of particles they stand for; a fresh one stands for none.
	for u in 1 ..= m.n {m.label[u] = most}
	if most == 0 {return}
	for enlarge(m) {}
}
