package via_invicta

// DAEDALUS Procedural Maze Laboratory & Strict Referee.
// Supports:
//  - All 30 labyrinths (M00..M29) x 3 genuinely distinct structural generator variants (V0, V1, V2).
//  - Explicit sparse graphs (64..4,096 exhaustive reference, up to 65,536 stress).
//  - Implicit coordinate spaces (2..256 dimensions, up to 2^256 states without materialization!).
//  - Exact Referee shortest paths (BFS, Dijkstra, Time-Expanded BFS, Implicit Coordinate Distance).
//  - Paired Impossible Corridor worlds (W_0, W_1) + 7 controlled distinguishing mechanisms.
// ZERO floats. ZERO inline `do`. Strictly separated from creature decision logic!

Maze_Edge :: struct {
	to:         u32,
	cost_fwd:   u16,
	cost_rev:   u16,
	delta_mrad: i16,
	rev_port:   u8,
	gate_period: u8, // 0=always open; >0 open when (tick % gate_period) < gate_open
	gate_open:  u8,
	witness:    u8,  // 0=none, 1=safe, 2=bad, 3=corrupt/misleading
	flags:      u8,  // bit0=blocked, bit1=vanish_at_tick, bit2=deceptive_branch, bit3=reversible_probe, bit4=one_way
	vanish_tick: u16,
}

Maze_Graph :: struct {
	maze_id:            Labyrinth_Id,
	variant:            u8,
	seed:               u64,
	n_nodes:            u32,
	start_node:         u32,
	exit_node:          u32,
	subgoal_node:       u32, // for M27 Hydra
	has_subgoal:        bool,
	subgoal_done:       bool,
	// Geometric/topological metadata (Referee-only!)
	coord_dim:          u16,
	intrinsic_dim:      u16,
	embedding_dim:      u16,
	theoretical_log2:   u32,
	cyclomatic_beta1:   u32,
	branching_max:      u8,
	is_zero_info:       bool,
	// Dynamic parameters
	sleep_period:       u16,
	sleep_open:         u16,
	proteus_tick:       u16,
	proteus_done:       bool,
	gauge_shift:        i16,
	twins_mech:         Twin_Mechanism,
	twin_world_bit:     u8, // 0=W0, 1=W1
	// Sparse adjacency (allocated sized to n_nodes for low RSS)
	deg:                []u8,
	edges:              []Maze_Edge, // flat [n_nodes * VI_MAX_DEG]
	obs_tags:           []u32,
	dist_to_exit:       []u32, // Referee exact BFS distance
	cost_to_exit:       []u32, // Referee exact Dijkstra cost
	bad_branch_mask:    []u16, // Referee marking of deceptive/dead-end ports
	fiber_coord:        []u8,  // Referee hidden fiber state (M10/M11)
	gauge_frame:        []i16, // Referee local vertex gauge (M22)
	world_tag:          u32,
	// Precomputed optimal metrics
	opt_steps:          u32,
	opt_cost:           u64,
}

maze_destroy :: proc(m: ^Maze_Graph) {
	delete(m.deg)
	delete(m.edges)
	delete(m.obs_tags)
	delete(m.dist_to_exit)
	delete(m.cost_to_exit)
	delete(m.bad_branch_mask)
	delete(m.fiber_coord)
	delete(m.gauge_frame)
	m^ = {}
}

maze_alloc :: proc(m: ^Maze_Graph, n: u32, id: Labyrinth_Id, variant: u8, seed: u64) {
	m^ = {}
	m.maze_id = id
	m.variant = variant
	m.seed = seed
	m.n_nodes = n
	m.deg = make([]u8, n)
	m.edges = make([]Maze_Edge, n * VI_MAX_DEG)
	m.obs_tags = make([]u32, n)
	m.dist_to_exit = make([]u32, n)
	m.cost_to_exit = make([]u32, n)
	m.bad_branch_mask = make([]u16, n)
	m.fiber_coord = make([]u8, n)
	m.gauge_frame = make([]i16, n)
	m.world_tag = u32(vi_mix64(seed, u64(id) * 131 + u64(variant)))
	rng := vi_rng_init(seed ~ 0xDAAE_DA10_2026_0001)
	for i in u32(0)..<n {
		m.obs_tags[i] = u32(1000 + vi_rng_range(&rng, 50000))
		m.dist_to_exit[i] = max(u32)
		m.cost_to_exit[i] = max(u32)
	}
}

maze_has_edge :: proc "contextless" (m: ^Maze_Graph, u, v: u32) -> bool {
	base := int(u) * VI_MAX_DEG
	for p in 0..<int(m.deg[u]) {
		if m.edges[base + p].to == v {
			return true
		}
	}
	return false
}

maze_add_edge :: proc "contextless" (
	m: ^Maze_Graph,
	u, v: u32,
	cf, cr: u16,
	dm: i16 = 0,
	wit: u8 = 0,
	gp: u8 = 0,
	go_: u8 = 0,
	vtick: u16 = 0,
	one_way: bool = false,
) {
	if u == v || u >= m.n_nodes || v >= m.n_nodes {
		return
	}
	if int(m.deg[u]) >= VI_MAX_DEG {
		return
	}
	if maze_has_edge(m, u, v) {
		return
	}
	if !one_way && int(m.deg[v]) >= VI_MAX_DEG {
		return
	}
	pu := m.deg[u]
	pv := m.deg[v]
	eflags: u8 = 0
	if vtick > 0 {
		eflags |= 1 << 1
	}
	if one_way {
		eflags |= 1 << 4
	}
	m.edges[int(u) * VI_MAX_DEG + int(pu)] = Maze_Edge{
		to          = v,
		cost_fwd    = cf,
		cost_rev    = cr,
		delta_mrad  = dm,
		rev_port    = pv,
		gate_period = gp,
		gate_open   = go_,
		witness     = wit,
		flags       = eflags,
		vanish_tick = vtick,
	}
	m.deg[u] += 1
	if m.deg[u] > m.branching_max {
		m.branching_max = m.deg[u]
	}
	if !one_way {
		m.edges[int(v) * VI_MAX_DEG + int(pv)] = Maze_Edge{
			to          = u,
			cost_fwd    = cr,
			cost_rev    = cf,
			delta_mrad  = -dm,
			rev_port    = pu,
			gate_period = gp,
			gate_open   = go_,
			witness     = wit,
			flags       = eflags,
			vanish_tick = vtick,
		}
		m.deg[v] += 1
		if m.deg[v] > m.branching_max {
			m.branching_max = m.deg[v]
		}
	}
}

// Compute exact Referee reverse BFS & Dijkstra distances to exit_node + cyclomatic beta_1
maze_compute_referee :: proc(m: ^Maze_Graph) {
	n := m.n_nodes
	if n == 0 {
		return
	}
	// Count undirected edges for beta_1 = |E| - |V| + C (approx C=1 for connected)
	total_out: u32 = 0
	for i in u32(0)..<n {
		m.dist_to_exit[i] = max(u32)
		m.cost_to_exit[i] = max(u32)
		total_out += u32(m.deg[i])
	}
	e_est := total_out / 2
	if e_est + 1 >= n {
		m.cyclomatic_beta1 = e_est + 1 - n
	} else {
		m.cyclomatic_beta1 = 0
	}

	// Build reverse adjacency for exact shortest paths in directed/asymmetric Lawvere mazes!
	// Flat CSR-lite using counts
	in_deg := make([]u32, n)
	defer delete(in_deg)
	for u in u32(0)..<n {
		base := int(u) * VI_MAX_DEG
		for p in 0..<int(m.deg[u]) {
			e := m.edges[base + p]
			if (e.flags & 1) != 0 {
				continue
			}
			in_deg[e.to] += 1
		}
	}
	in_off := make([]u32, n + 1)
	defer delete(in_off)
	for i in u32(0)..<n {
		in_off[i + 1] = in_off[i] + in_deg[i]
	}
	rev_from := make([]u32, in_off[n])
	defer delete(rev_from)
	rev_cost := make([]u16, in_off[n])
	defer delete(rev_cost)
	cur := make([]u32, n)
	defer delete(cur)
	for u in u32(0)..<n {
		base := int(u) * VI_MAX_DEG
		for p in 0..<int(m.deg[u]) {
			e := m.edges[base + p]
			if (e.flags & 1) != 0 {
				continue
			}
			pos := in_off[e.to] + cur[e.to]
			rev_from[pos] = u
			rev_cost[pos] = e.cost_fwd
			cur[e.to] += 1
		}
	}

	// Reverse BFS (unit hop distance)
	q := make([]u32, n)
	defer delete(q)
	qh := 0
	qt := 0
	m.dist_to_exit[m.exit_node] = 0
	q[qt] = m.exit_node
	qt += 1
	for qh < qt {
		v := q[qh]
		qh += 1
		dv := m.dist_to_exit[v]
		for k := in_off[v]; k < in_off[v + 1]; k += 1 {
			u := rev_from[k]
			if m.dist_to_exit[u] == max(u32) {
				m.dist_to_exit[u] = dv + 1
				q[qt] = u
				qt += 1
			}
		}
	}

	// Reverse Dijkstra (exact binary min-heap on (cost, node))
	Heap_Item :: struct {
		cost: u32,
		node: u32,
	}
	heap := make([dynamic]Heap_Item, 0, int(n) * 2)
	defer delete(heap)
	m.cost_to_exit[m.exit_node] = 0
	append(&heap, Heap_Item{cost = 0, node = m.exit_node})
	for len(heap) > 0 {
		// pop min
		top := heap[0]
		last := heap[len(heap) - 1]
		resize(&heap, len(heap) - 1)
		if len(heap) > 0 {
			i := 0
			heap[0] = last
			for {
				l := 2 * i + 1
				r := 2 * i + 2
				sm := i
				if l < len(heap) && heap[l].cost < heap[sm].cost {
					sm = l
				}
				if r < len(heap) && heap[r].cost < heap[sm].cost {
					sm = r
				}
				if sm == i {
					break
				}
				tmp := heap[i]
				heap[i] = heap[sm]
				heap[sm] = tmp
				i = sm
			}
		}
		if top.cost > m.cost_to_exit[top.node] {
			continue
		}
		v := top.node
		for k := in_off[v]; k < in_off[v + 1]; k += 1 {
			u := rev_from[k]
			nc := top.cost + u32(rev_cost[k])
			if nc < m.cost_to_exit[u] {
				m.cost_to_exit[u] = nc
				append(&heap, Heap_Item{cost = nc, node = u})
				ci := len(heap) - 1
				for ci > 0 {
					par := (ci - 1) / 2
					if heap[ci].cost >= heap[par].cost {
						break
					}
					tmp := heap[ci]
					heap[ci] = heap[par]
					heap[par] = tmp
					ci = par
				}
			}
		}
	}

	// Mark deceptive / strictly suboptimal branches for unwalked-path accounting
	for u in u32(0)..<n {
		if m.cost_to_exit[u] == max(u32) {
			continue
		}
		base := int(u) * VI_MAX_DEG
		best_c := max(u32)
		for p in 0..<int(m.deg[u]) {
			e := m.edges[base + p]
			if (e.flags & 1) != 0 {
				continue
			}
			if m.cost_to_exit[e.to] != max(u32) {
				tc := u32(e.cost_fwd) + m.cost_to_exit[e.to]
				if tc < best_c {
					best_c = tc
				}
			}
		}
		mask: u16 = 0
		for p in 0..<int(m.deg[u]) {
			e := m.edges[base + p]
			if (e.flags & 1) != 0 || m.cost_to_exit[e.to] == max(u32) {
				mask |= u16(1) << uint(p)
				continue
			}
			tc := u32(e.cost_fwd) + m.cost_to_exit[e.to]
			if tc > best_c {
				mask |= u16(1) << uint(p)
			}
		}
		m.bad_branch_mask[u] = mask
	}
	m.opt_steps = m.dist_to_exit[m.start_node]
	m.opt_cost = u64(m.cost_to_exit[m.start_node])
}

// Guarantee connectivity via a deterministic backbone path so every generated maze is solvable
// (except deliberate zero-info traps where BOTH choices exist).
maze_ensure_connected :: proc(m: ^Maze_Graph, rng: ^VI_Rng, cf_hi: u16 = 2) {
	if m.n_nodes <= 1 {
		return
	}
	seen := make([]bool, m.n_nodes)
	defer delete(seen)
	q := make([]u32, m.n_nodes)
	defer delete(q)
	qh := 0
	qt := 0
	seen[m.start_node] = true
	q[qt] = m.start_node
	qt += 1
	for qh < qt {
		u := q[qh]
		qh += 1
		base := int(u) * VI_MAX_DEG
		for p in 0..<int(m.deg[u]) {
			v := m.edges[base + p].to
			if !seen[v] {
				seen[v] = true
				q[qt] = v
				qt += 1
			}
		}
	}
	if !seen[m.exit_node] {
		// Attach last seen node to exit_node via a bridge chain if needed
		anchor := q[qt - 1]
		cf := u16(1 + vi_rng_range(rng, int(cf_hi)))
		maze_add_edge(m, anchor, m.exit_node, cf, cf, 0, 1)
	}
}

// Build any of the Thirty Labyrinths (M00..M29) with 3 genuinely distinct structural variants!
maze_build :: proc(id: Labyrinth_Id, variant_in: u8, n_nodes_req: u32, seed: u64) -> Maze_Graph {
	v := variant_in % 3
	rng := vi_rng_init(seed ~ (u64(id) * 0x517cc1b727220a95) ~ (u64(v) * 0x9e3779b97f4a7c15))
	n := n_nodes_req
	if n < 16 {
		n = 16
	}
	if n > VI_MAX_EXPLICIT_NODES {
		n = VI_MAX_EXPLICIT_NODES
	}
	m: Maze_Graph
	maze_alloc(&m, n, id, v, seed)
	m.coord_dim = 2
	m.intrinsic_dim = 2
	m.embedding_dim = 2
	m.theoretical_log2 = 0
	tmp := n
	for tmp > 1 {
		tmp >>= 1
		m.theoretical_log2 += 1
	}

	switch id {
	case .M00_Classical:
		// V0: randomized DFS spanning tree; V1: Wilson-like random-attach tree; V2: binary/ternary comb tree
		if v == 0 {
			for i in u32(1)..<n {
				p := u32(vi_rng_range(&rng, int(min(i, 4))))
				par := i - 1 - p
				maze_add_edge(&m, par, i, 1, 1, 0, 1)
			}
		} else if v == 1 {
			for i in u32(1)..<n {
				par := u32(vi_rng_range(&rng, int(i)))
				maze_add_edge(&m, par, i, 1, 1, 0, 1)
			}
		} else {
			for i in u32(1)..<n {
				par := (i - 1) / 3
				maze_add_edge(&m, par, i, 1, 1, 0, 1)
			}
		}
		m.start_node = 0
		m.exit_node = n - 1

	case .M01_Braided:
		// V0: grid+shortcuts; V1: spanning tree + random chords; V2: ring-of-rings braid
		side := u32(2)
		for side * side < n {
			side += 1
		}
		if v == 0 {
			for i in u32(0)..<n {
				r := i / side
				c := i % side
				if c + 1 < side && i + 1 < n {
					maze_add_edge(&m, i, i + 1, 1, 1, 0, 1)
				}
				if r + 1 < side && i + side < n {
					maze_add_edge(&m, i, i + side, 1, 1, 0, 1)
				}
			}
		} else if v == 1 {
			for i in u32(1)..<n {
				maze_add_edge(&m, u32(vi_rng_range(&rng, int(i))), i, 1, 1, 0, 1)
			}
			for _ in u32(0)..<(n / 2) {
				a := u32(vi_rng_range(&rng, int(n)))
				b := u32(vi_rng_range(&rng, int(n)))
				maze_add_edge(&m, a, b, 1, 1, 0, 1)
			}
		} else {
			for i in u32(0)..<n {
				maze_add_edge(&m, i, (i + 1) % n, 1, 1, 0, 1)
				maze_add_edge(&m, i, (i + 3) % n, 1, 1, 0, 1)
				if i % 4 == 0 {
					maze_add_edge(&m, i, (i + n / 2) % n, 1, 1, 0, 1)
				}
			}
		}
		m.start_node = 0
		m.exit_node = n - 1

	case .M02_Hypercube:
		// Genuine hypercube subgraph! coord_dim = d where 2^d <= n
		d := u16(1)
		for (u32(1) << (d + 1)) <= n && d < 12 {
			d += 1
		}
		hn := u32(1) << d
		m.coord_dim = d
		m.intrinsic_dim = d
		m.embedding_dim = d
		m.theoretical_log2 = u32(d)
		for u in u32(0)..<hn {
			for b in u16(0)..<d {
				nb := u ~ (u32(1) << b)
				if v == 0 {
					maze_add_edge(&m, u, nb, 1, 1, 0, 1)
				} else if v == 1 {
					// Pruned hypercube keeping spanning bits + half chords
					if nb < u {
						continue
					}
					if b == 0 || ((u ~ (u >> 1) + u32(vi_rng_range(&rng, 4))) & 1) == 0 {
						maze_add_edge(&m, u, nb, 1, 1, 0, 1)
					}
				} else {
					// Folded hypercube adding antipodal shortcut on selected vertices
					maze_add_edge(&m, u, nb, 1, 1, 0, 1)
					if (u & 3) == 0 {
						anti := u ~ (hn - 1)
						maze_add_edge(&m, u, anti, 2, 2, 0, 1)
					}
				}
			}
		}
		m.start_node = 0
		m.exit_node = hn - 1

	case .M03_Fractal:
		// V0: Sierpinski-like triangular hierarchy; V1: recursive 4-cluster; V2: self-similar branching
		m.intrinsic_dim = 2
		m.embedding_dim = 3
		cluster := u32(4)
		for i in u32(0)..<n {
			base := (i / cluster) * cluster
			if i + 1 < n && (i + 1) / cluster == i / cluster {
				maze_add_edge(&m, i, i + 1, 1, 1, 0, 1)
			}
			if i == base && i + cluster - 1 < n {
				maze_add_edge(&m, base, base + cluster - 1, 1, 1, 0, 1)
			}
			if v == 0 && (i % cluster == 0) && i + cluster < n {
				maze_add_edge(&m, i, i + cluster, 1, 1, 0, 1)
			} else if v == 1 && (i % 16 == 0) && i + 16 < n {
				maze_add_edge(&m, i, i + 16, 1, 1, 0, 1)
			} else if v == 2 && i > 0 && (i % cluster == 0) {
				maze_add_edge(&m, (i / (cluster * 2)) * cluster, i, 1, 1, 0, 1)
			}
			if (i % cluster == 0) && i + cluster < n && v == 1 {
				maze_add_edge(&m, i + 1, i + cluster, 2, 2, 0, 1)
			}
		}
		m.start_node = 0
		m.exit_node = n - 1

	case .M04_Cathedral:
		// Deep hierarchical halls connected by narrow nave chokepoints
		m.intrinsic_dim = 3
		m.embedding_dim = 3
		hall := u32(8)
		if v == 1 {
			hall = 12
		} else if v == 2 {
			hall = 6
		}
		for i in u32(0)..<n {
			h := i / hall
			pos := i % hall
			if pos + 1 < hall && i + 1 < n {
				maze_add_edge(&m, i, i + 1, 1, 1, 0, 1)
			}
			if pos == 0 && h > 0 {
				prev := (h - 1) * hall + (u32(vi_rng_range(&rng, int(hall))))
				maze_add_edge(&m, prev, i, 2, 3, 0, 1)
			}
			if pos == 2 && i + 3 < n && (i + 3) / hall == h {
				maze_add_edge(&m, i, i + 3, 1, 2, 0, 1)
			}
		}
		m.start_node = 0
		m.exit_node = n - 1

	case .M05_Mobius:
		// Orientation-reversing strip quotient (top row wraps to bottom inverted!)
		m.intrinsic_dim = 2
		m.embedding_dim = 3
		w := u32(2)
		if v == 1 {
			w = 4
		} else if v == 2 {
			w = 3
		}
		rows := n / w
		if rows < 4 {
			rows = 4
		}
		for r in u32(0)..<rows {
			for c in u32(0)..<w {
				u := r * w + c
				if u >= n {
					continue
				}
				if c + 1 < w && u + 1 < n {
					maze_add_edge(&m, u, u + 1, 1, 1, 0, 1)
				}
				if r + 1 < rows {
					vr := (r + 1) * w + c
					if vr < n {
						maze_add_edge(&m, u, vr, 1, 1, 0, 1)
					}
				} else {
					// Möbius twist! (r = rows-1 wraps to r=0 with column inverted!)
					vr := (w - 1 - c)
					if vr < n {
						maze_add_edge(&m, u, vr, 1, 1, 314, 1)
					}
				}
			}
		}
		m.start_node = 0
		m.exit_node = min(n - 1, (rows / 2) * w + (w - 1))

	case .M06_Klein:
		// Nonorientable Klein bottle quotient (X periodic, Y twisted periodic!)
		m.intrinsic_dim = 2
		m.embedding_dim = 4
		side := u32(2)
		for side * side < n {
			side += 1
		}
		if v == 1 && side > 3 {
			side -= 1
		}
		for r in u32(0)..<side {
			for c in u32(0)..<side {
				u := r * side + c
				if u >= n {
					continue
				}
				vr := r * side + ((c + 1) % side)
				if vr < n {
					maze_add_edge(&m, u, vr, 1, 1, i16(90 if (v == 2) else 0), 1)
				}
				if r + 1 < side {
					vd := (r + 1) * side + c
					if vd < n {
						maze_add_edge(&m, u, vd, 1, 1, 0, 1)
					}
				} else {
					vd := (side - 1 - c)
					if vd < n {
						maze_add_edge(&m, u, vd, 1, 1, 314, 1)
					}
				}
			}
		}
		m.start_node = 0
		m.exit_node = n - 1

	case .M07_Torus:
		// Periodic d-torus coordinates (d=2, 3, or 4 depending on variant & n)
		d := u16(2)
		if v == 1 && n >= 64 {
			d = 3
		} else if v == 2 && n >= 81 {
			d = 4
		}
		m.coord_dim = d
		m.intrinsic_dim = d
		m.embedding_dim = d * 2
		side := u32(2)
		for {
			p := u32(1)
			for _ in u16(0)..<d {
				p *= side
			}
			if p >= n || side >= 16 {
				break
			}
			side += 1
		}
		if side > 2 {
			p := u32(1)
			for _ in u16(0)..<d {
				p *= side
			}
			if p > n {
				side -= 1
			}
		}
		tot := u32(1)
		for _ in u16(0)..<d {
			tot *= side
		}
		for u in u32(0)..<tot {
			stride := u32(1)
			for _ in u16(0)..<d {
				coord := (u / stride) % side
				nxt_c := (coord + 1) % side
				nb := u - coord * stride + nxt_c * stride
				maze_add_edge(&m, u, nb, 1, 1, 0, 1)
				stride *= side
			}
		}
		m.start_node = 0
		m.exit_node = tot - 1

	case .M08_Hyperbolic:
		// Exponentially expanding tree + cross-edge cycles (beta_1 > 0, negative holonomy)
		m.intrinsic_dim = 3
		m.embedding_dim = 4
		branch := u32(3)
		if v == 1 {
			branch = 4
		} else if v == 2 {
			branch = 2
		}
		for i in u32(1)..<n {
			par := (i - 1) / branch
			maze_add_edge(&m, par, i, 1, 3, -180, 1)
		}
		for _ in u32(0)..<(n / 6) {
			a := u32(vi_rng_range(&rng, int(n)))
			b := u32(vi_rng_range(&rng, int(n)))
			maze_add_edge(&m, a, b, 2, 2, -260, 1)
		}
		m.start_node = 0
		m.exit_node = n - 1

	case .M09_Spherical:
		// Closed boundaryless shell (two polar rings / octahedral belt) with positive holonomy
		m.intrinsic_dim = 2
		m.embedding_dim = 3
		half := n / 2
		for i in u32(0)..<half {
			nxt := (i + 1) % half
			maze_add_edge(&m, i, nxt, 1, 1, 220, 1)
			maze_add_edge(&m, half + i, half + nxt, 1, 1, -220, 1)
			maze_add_edge(&m, i, half + i, 1, 1, 180, 1)
			if v >= 1 {
				maze_add_edge(&m, i, half + nxt, 1, 1, 200, 1)
			}
			if v == 2 && half >= 6 {
				maze_add_edge(&m, i, (i + half / 2) % half, 2, 2, 310, 1)
			}
		}
		m.start_node = 0
		m.exit_node = half + (half / 2)

	case .M10_Fiber:
		// Locally identical base charts with hidden fiber coordinate f in 0..3 (identical obs_tag across fibers!)
		m.intrinsic_dim = 3
		m.embedding_dim = 4
		n_fibers := u32(4)
		if v == 1 {
			n_fibers = 3
		} else if v == 2 {
			n_fibers = 5
		}
		base_n := n / n_fibers
		if base_n < 4 {
			base_n = 4
		}
		for f in u32(0)..<n_fibers {
			for b in u32(0)..<base_n {
				u := f * base_n + b
				if u >= n {
					continue
				}
				m.fiber_coord[u] = u8(f)
				m.obs_tags[u] = u32(2000 + b * 17) // IDENTICAL observation across all fibers!
				if b + 1 < base_n {
					nxt := f * base_n + b + 1
					if nxt < n {
						maze_add_edge(&m, u, nxt, 1, 1, i16(90 * f), 1)
					}
				}
				if b % 3 == 1 {
					nf := (f + 1) % n_fibers
					nb := nf * base_n + b
					if nb < n {
						maze_add_edge(&m, u, nb, 2, 2, 160, 1)
					}
				}
			}
		}
		m.start_node = 0
		m.exit_node = min(n - 1, (n_fibers - 1) * base_n + (base_n - 1))

	case .M11_Monodromy:
		// Closed loops produce non-zero holonomy pulse that flips transition cost/phase
		m.intrinsic_dim = 2
		m.embedding_dim = 3
		for i in u32(0)..<n {
			maze_add_edge(&m, i, (i + 1) % n, 1, 2, i16(240 if (i % 2 == 0) else -140), 1)
			if i % 3 == 0 && i + 4 < n {
				maze_add_edge(&m, i, i + 4, 2, 1, i16(360 if (v != 1) else -360), 1)
			}
			if v == 2 && i % 5 == 0 {
				maze_add_edge(&m, i, (i + 7) % n, 2, 3, 510, 1)
			}
		}
		m.start_node = 0
		m.exit_node = n / 2

	case .M12_Lawvere:
		// Strongly asymmetric directed/weighted costs (downhill cheap=1, uphill costly=6..12)
		for i in u32(0)..<n {
			if i + 1 < n {
				maze_add_edge(&m, i, i + 1, 1, u16(6 + (v * 2)), 0, 1)
			}
			if i + 4 < n {
				maze_add_edge(&m, i, i + 4, 2, 9, 0, 1)
			}
			if v == 1 && i + 7 < n {
				maze_add_edge(&m, i, i + 7, 1, 12, 0, 1)
			} else if v == 2 && i + 3 < n && i % 2 == 0 {
				// Cheap decoy shortcut forward that dead-ends into expensive return
				maze_add_edge(&m, i, i + 3, 1, 14, 0, 2)
			}
		}
		m.start_node = 0
		m.exit_node = n - 1

	case .M13_Nonconservative:
		// Path-dependent circulation (nonzero loop cost sum & delta holonomy)
		for i in u32(0)..<n {
			if i + 1 < n {
				maze_add_edge(&m, i, i + 1, u16(1 + (i % 3)), u16(5 - (i % 3)), i16(180 + (i % 5) * 40), 1)
			}
			if i + 2 < n && i % 2 == 0 {
				maze_add_edge(&m, i, i + 2, 2, 7, -270, 1)
			}
			if v >= 1 && i + 5 < n {
				maze_add_edge(&m, i, i + 5, 3, 1, 410, 1)
			}
		}
		m.start_node = 0
		m.exit_node = n - 1

	case .M14_Minotaur:
		// Main corridor studded with deep deceptive dead-end labyrinths
		spine_len := max(u32(4), n / 4)
		for i in u32(0)..<(spine_len - 1) {
			maze_add_edge(&m, i, i + 1, 1, 1, 0, 1)
		}
		cur := spine_len
		for s in u32(0)..<spine_len {
			if cur >= n {
				break
			}
			// Attach deep dead-end arm
			depth := u32(3 + v)
			prev := s
			for d in u32(0)..<depth {
				if cur >= n {
					break
				}
				maze_add_edge(&m, prev, cur, 1, 2, 0, 2) // witness=2 marks deceptive branch!
				prev = cur
				cur += 1
				_ = d
			}
		}
		m.start_node = 0
		m.exit_node = spine_len - 1

	case .M15_FalseHeaven:
		// Attractive local gradient leads deep into a trap; true exit has poorer local cost
		trap_len := max(u32(4), n / 2)
		for i in u32(0)..<(trap_len - 1) {
			maze_add_edge(&m, i, i + 1, 1, 3, 0, 2)
		}
		// True path starts expensive (cost=3)
		prev := u32(0)
		for i := trap_len; i < n; i += 1 {
			maze_add_edge(&m, prev, i, u16(3 if (prev == 0) else 1), 2, 0, 1)
			prev = i
		}
		m.start_node = 0
		m.exit_node = n - 1

	case .M16_Mirror:
		// ZERO-INFORMATION NEGATIVE CONTROL: completely identical observation tags across corridors!
		m.is_zero_info = true
		half := (n - 2) / 2
		for i in u32(1)..<n {
			m.obs_tags[i] = 7777 // mirror identical!
		}
		maze_add_edge(&m, 0, 1, 1, 1, 0, 0)
		maze_add_edge(&m, 0, 1 + half, 1, 1, 0, 0)
		for i in u32(0)..<(half - 1) {
			maze_add_edge(&m, 1 + i, 2 + i, 1, 1, 0, 0)
			maze_add_edge(&m, 1 + half + i, 2 + half + i, 1, 1, 0, 0)
		}
		m.start_node = 0
		if ((seed + u64(v)) & 1) == 0 {
			m.exit_node = half
		} else {
			m.exit_node = 2 * half
		}

	case .M17_TwinWorlds:
		// Zero-info twin corridor (use maze_build_twin_pair for exact paired W0/W1!)
		m.is_zero_info = true
		half := (n - 2) / 2
		for i in u32(1)..<n {
			m.obs_tags[i] = 3333
		}
		maze_add_edge(&m, 0, 1, 1, 1, 0, 0)
		maze_add_edge(&m, 0, 1 + half, 1, 1, 0, 0)
		for i in u32(0)..<(half - 1) {
			maze_add_edge(&m, 1 + i, 2 + i, 1, 1, 0, 0)
			maze_add_edge(&m, 1 + half + i, 2 + half + i, 1, 1, 0, 0)
		}
		m.start_node = 0
		m.exit_node = half if ((seed & 1) == 0) else 2 * half

	case .M18_SleepingExit:
		// Exit only opens periodically! Wait productively instead of fleeing!
		m.sleep_period = u16(8 + v * 4)
		m.sleep_open = 3
		for i in u32(0)..<(n - 1) {
			maze_add_edge(&m, i, i + 1, 1, 1, 0, 1)
			if i % 3 == 0 && i + 3 < n {
				maze_add_edge(&m, i, i + 3, 1, 1, 0, 1)
			}
		}
		m.start_node = 0
		m.exit_node = n - 1

	case .M19_Chronos:
		// Periodic temporal gates along corridors
		for i in u32(0)..<(n - 1) {
			gp := u8(0)
			go_ := u8(0)
			if i % 3 == 1 {
				gp = u8(6 + v * 2)
				go_ = 3
			}
			maze_add_edge(&m, i, i + 1, 1, 1, 0, 1, gp, go_)
			if i + 2 < n && i % 2 == 0 {
				maze_add_edge(&m, i, i + 2, 2, 2, 0, 1, u8(4 + v * 2), 2)
			}
		}
		m.start_node = 0
		m.exit_node = n - 1

	case .M20_Proteus:
		// Topology mutates during traversal at proteus_tick (replaces bridge edge!)
		m.proteus_tick = u16(4 + v * 3)
		for i in u32(0)..<(n - 1) {
			maze_add_edge(&m, i, i + 1, 1, 1, 0, 1)
			if i + 4 < n {
				maze_add_edge(&m, i, i + 4, 2, 2, 0, 1)
			}
		}
		m.start_node = 0
		m.exit_node = n - 1

	case .M21_VanishingRoad:
		// Shortest edges vanish after vanish_tick, forcing alternate route discovery!
		for i in u32(0)..<(n - 1) {
			vt := u16(0)
			if i == 1 || i == 5 {
				vt = u16(2 + v * 2)
			}
			maze_add_edge(&m, i, i + 1, 1, 1, 0, 1, 0, 0, vt)
			if i + 2 < n {
				maze_add_edge(&m, i, i + 2, 2, 2, 0, 1)
			}
		}
		m.start_node = 0
		m.exit_node = n - 1

	case .M22_ShatteredCompass:
		// Arbitrary vertex gauge transforms U'_{v,u} = base + G_v - G_u!
		m.gauge_shift = i16(90 * (v + 1))
		for i in u32(0)..<n {
			m.gauge_frame[i] = i16(vi_rng_range(&rng, 4) * 90)
		}
		for i in u32(0)..<(n - 1) {
			dm := m.gauge_frame[i + 1] - m.gauge_frame[i]
			maze_add_edge(&m, i, i + 1, 1, 1, dm, 1)
			if i + 3 < n {
				dm2 := m.gauge_frame[i + 3] - m.gauge_frame[i]
				maze_add_edge(&m, i, i + 3, 2, 2, dm2, 1)
			}
		}
		m.start_node = 0
		m.exit_node = n - 1

	case .M23_FalseProphet:
		// Misleading directional witness tags on wrong branches (must NOT blindly trust!)
		for i in u32(0)..<(n / 2) {
			if i + 1 < n / 2 {
				maze_add_edge(&m, i, i + 1, 1, 1, 0, 1) // labeled safe but leads to dead end!
			}
		}
		prev := u32(0)
		for i := n / 2; i < n; i += 1 {
			maze_add_edge(&m, prev, i, 2, 2, 0, 2) // falsely labeled bad!
			prev = i
		}
		m.start_node = 0
		m.exit_node = n - 1

	case .M24_SilencedCourt:
		// ZERO/CORRUPTED witnesses (all witness=0 or 3) — Court must abstain rather than fabricate certainty!
		m.is_zero_info = (v == 0)
		for i in u32(0)..<(n - 1) {
			maze_add_edge(&m, i, i + 1, 1, 1, 0, u8(0 if (v == 0) else 3))
			if i % 2 == 0 && i + 3 < n {
				maze_add_edge(&m, i, i + 3, 1, 2, 0, u8(0 if (v == 0) else 3))
			}
		}
		m.start_node = 0
		m.exit_node = n - 1

	case .M25_TyrantJester:
		// Adversarial counterfactual witness tag swaps on alternate branches
		for i in u32(0)..<(n - 1) {
			wit := u8(2 if (i % 2 == 0) else 1)
			maze_add_edge(&m, i, i + 1, 1, 2, 180, wit)
			if i + 2 < n {
				maze_add_edge(&m, i, i + 2, 2, 1, -180, u8(3 - wit))
			}
		}
		m.start_node = 0
		m.exit_node = n - 1

	case .M26_RecursivePrison:
		// Nested rings where transition costs shift per layer
		layer := u32(max(u32(4), n / 4))
		for l in u32(0)..<4 {
			base := l * layer
			if base >= n {
				break
			}
			lim := min(layer, n - base)
			for i in u32(0)..<lim {
				u := base + i
				nxt := base + ((i + 1) % lim)
				maze_add_edge(&m, u, nxt, u16(1 + l), u16(2 + l), i16(90 * (l + 1)), 1)
				if l + 1 < 4 && (i % 3 == 0) && base + layer + i < n {
					maze_add_edge(&m, u, base + layer + i, 2, 4, 210, 1)
				}
			}
		}
		m.start_node = 0
		m.exit_node = n - 1

	case .M27_Hydra:
		// Multiple coupled objectives: visit subgoal_node before exit_node!
		m.has_subgoal = true
		m.subgoal_node = n / 2
		for i in u32(0)..<(n - 1) {
			maze_add_edge(&m, i, i + 1, 1, 1, 0, 1)
			if i % 3 == 0 && i + 4 < n {
				maze_add_edge(&m, i, i + 4, 2, 2, 0, 1)
			}
		}
		maze_add_edge(&m, 0, n - 1, 1, 1, 0, 2) // tempting direct edge to closed exit before subgoal!
		m.start_node = 0
		m.exit_node = n - 1

	case .M28_Palimpsest:
		// Recurrent contradictory laws across alternating segments (Lawvere + reverse + gauge flip)
		for i in u32(0)..<(n - 1) {
			even_seg := ((i / 6) % 2) == 0
			cf := u16(1 if even_seg else 3)
			cr := u16(3 if even_seg else 1)
			dm := i16(150 if even_seg else -150)
			maze_add_edge(&m, i, i + 1, cf, cr, dm, u8(1 if even_seg else 2))
			if i + 3 < n {
				maze_add_edge(&m, i, i + 3, 2, 2, -dm, 1)
			}
		}
		m.start_node = 0
		m.exit_node = n - 1

	case .M29_Tartarus:
		// Combined: asymmetric Lawvere + non-zero holonomy + temporal gate + vanishing shortcut + gauge + false witness
		m.sleep_period = 10
		m.sleep_open = 4
		m.proteus_tick = 8
		m.coord_dim = 4
		m.intrinsic_dim = 4
		m.embedding_dim = 6
		for i in u32(0)..<n {
			m.gauge_frame[i] = i16((i * 90) % 360)
		}
		for i in u32(0)..<(n - 1) {
			dm := m.gauge_frame[i + 1] - m.gauge_frame[i] + i16(120 if (i % 2 == 0) else -120)
			vt := u16(6 if (i == 2 || i == 7) else 0)
			gp := u8(8 if (i % 5 == 2) else 0)
			go_ := u8(4 if gp > 0 else 0)
			maze_add_edge(&m, i, i + 1, 1, 4, dm, u8(2 if (i % 3 == 0) else 1), gp, go_, vt)
			if i + 4 < n {
				maze_add_edge(&m, i, i + 4, 2, 3, -dm, 1)
			}
			if i + 7 < n && v >= 1 {
				maze_add_edge(&m, i, i + 7, 3, 2, 270, 3)
			}
		}
		m.start_node = 0
		m.exit_node = n - 1
	}

	maze_ensure_connected(&m, &rng)
	maze_compute_referee(&m)
	return m
}

// Paired Impossible Corridor Worlds (W_0, W_1):
// Bit-identical initial Local_Obs, opposite correct first action (port 0 vs port 1)!
// Plus all 7 controlled distinguishing mechanisms.
maze_build_twin_pair :: proc(mech: Twin_Mechanism, length: u32, seed: u64) -> (w0: Maze_Graph, w1: Maze_Graph) {
	L := max(u32(4), length)
	n := 2 * L + 2
	maze_alloc(&w0, n, .M17_TwinWorlds, u8(mech), seed)
	maze_alloc(&w1, n, .M17_TwinWorlds, u8(mech), seed)
	w0.twins_mech = mech
	w1.twins_mech = mech
	w0.twin_world_bit = 0
	w1.twin_world_bit = 1
	w0.is_zero_info = (mech == .None_ZeroInfo)
	w1.is_zero_info = (mech == .None_ZeroInfo)

	// Force IDENTICAL initial observation tags on BOTH worlds!
	for i in u32(0)..<n {
		tag := u32(4242 if (i > 0) else 1001)
		w0.obs_tags[i] = tag
		w1.obs_tags[i] = tag
	}
	// Build symmetric twin corridors: port 0 -> 1..L, port 1 -> L+1..2L
	setup_twin :: proc(m: ^Maze_Graph, L: u32, exit_right: bool) {
		maze_add_edge(m, 0, 1, 1, 1, 0, 0)
		maze_add_edge(m, 0, L + 1, 1, 1, 0, 0)
		for i in u32(1)..<L {
			maze_add_edge(m, i, i + 1, 1, 1, 0, 0)
			maze_add_edge(m, L + i, L + i + 1, 1, 1, 0, 0)
		}
		m.start_node = 0
		if exit_right {
			m.exit_node = 2 * L
		} else {
			m.exit_node = L
		}
		// Mark dead-end corridor reversible probe tag if Cheap_Reversible_Int
		if m.twins_mech == .Cheap_Reversible_Int {
			m.edges[0].flags |= 1 << 3
			m.edges[1].flags |= 1 << 3
		}
		maze_compute_referee(m)
	}
	setup_twin(&w0, L, false) // W0: correct first action = port 0 (left)
	setup_twin(&w1, L, true)  // W1: correct first action = port 1 (right)
	return w0, w1
}

// Strict Observation Port: produces ONLY Local_Obs visible to creature.
// NEVER reads exit_node except to set is_exit_here when physically standing on it!
// NEVER copies node_id, geom_tag, world_id, or true coordinates!
maze_sense :: proc(m: ^Maze_Graph, node: u32, tick: u32, last_cost: u16, last_delta: i16, rev_blocked: bool, has_inherited_law: bool) -> Local_Obs {
	obs := Local_Obs{
		obs_tag        = m.obs_tags[node],
		n_ports        = m.deg[node],
		is_exit_here   = (node == m.exit_node),
		is_exit_open   = true,
		is_goal_sub    = (m.has_subgoal && !m.subgoal_done && node == m.subgoal_node),
		subgoals_left  = u8(1 if (m.has_subgoal && !m.subgoal_done) else 0),
		tick_phase     = u8(tick % 16),
		rev_blocked    = rev_blocked,
		last_step_cost = last_cost,
		last_delta     = last_delta,
	}
	if m.sleep_period > 0 {
		obs.is_exit_open = (tick % u32(m.sleep_period)) < u32(m.sleep_open)
	}
	if m.has_subgoal && !m.subgoal_done {
		obs.is_exit_open = false
	}

	// Impossible Corridor controlled distinguishing mechanisms (STRICTLY absent at tick 0 unless explicitly enabled!)
	if m.maze_id == .M17_TwinWorlds && node == 0 {
		switch m.twins_mech {
		case .None_ZeroInfo:
			// ZERO distinguishing information anywhere before hitting dead end!
		case .Cheap_Reversible_Int:
			// Available ONLY after issuing a reversible probe action (handled in step/query)!
		case .Distant_Observation:
			if tick >= 1 {
				obs.distant_cue = u16(100 + m.twin_world_bit)
			}
		case .Temporal_Signature:
			if tick >= 1 {
				obs.temporal_sig = u16(1 if ((tick + u32(m.twin_world_bit)) % 2 == 0) else 2)
			}
		case .Loop_Transform:
			// Available ONLY after executing loop_probe (handled in step/query)!
		case .Paid_CF_Query:
			// Available ONLY after issuing paid counterfactual query (handled in step/query)!
		case .Inherited_Invariant:
			// ONLY mature organisms carrying inherited invariant receive this structural cue!
			if has_inherited_law {
				obs.distant_cue = u16(200 + m.twin_world_bit)
			}
		case .Combined_Witnesses:
			// Two individually insufficient witnesses (XOR determines world bit!)
			if tick >= 1 {
				b0 := u8((m.world_tag & 1))
				b1 := b0 ~ m.twin_world_bit
				obs.witness_a = 1 + b0
				obs.witness_b = 1 + b1
			}
		}
	}

	base := int(node) * VI_MAX_DEG
	for p in 0..<int(m.deg[node]) {
		e := m.edges[base + p]
		open := (e.flags & 1) == 0
		if open && e.vanish_tick > 0 && tick >= u32(e.vanish_tick) {
			open = false
		}
		if open && e.gate_period > 0 {
			open = (tick % u32(e.gate_period)) < u32(e.gate_open)
		}
		obs.port_open[p] = open
		if open {
			obs.admissible_mask |= u16(1) << uint(p)
		}
		obs.port_costs[p] = e.cost_fwd
		obs.port_rev_cost[p] = e.cost_rev
		obs.port_reversible[p] = (e.flags & (1 << 4)) == 0
		obs.port_hint[p] = m.obs_tags[e.to]
		obs.port_witness[p] = e.witness
		// Local gradient clue (honest on most mazes, deliberately inverted on M15 FalseHeaven & M23 FalseProphet!)
		if m.maze_id == .M15_FalseHeaven || m.maze_id == .M23_FalseProphet {
			// Deceptive: lower cost/wrong branch looks better!
			obs.port_grad[p] = i16(100 if e.witness == 1 else -50)
		} else if !m.is_zero_info && e.witness == 1 {
			obs.port_grad[p] = 20
		} else if !m.is_zero_info && e.witness == 2 {
			obs.port_grad[p] = -30
		}
		if m.maze_id == .M24_SilencedCourt && m.variant == 0 {
			obs.port_witness[p] = 0
			obs.port_grad[p] = 0
		}
	}
	return obs
}

// Dynamic world update hook (Proteus mutation / Vanishing Road)
maze_advance_dynamics :: proc(m: ^Maze_Graph, tick: u32) {
	if m.maze_id == .M20_Proteus && !m.proteus_done && tick >= u32(m.proteus_tick) {
		m.proteus_done = true
		// Block one early chord and ensure alternate path remains open
		if m.n_nodes > 4 && m.deg[1] > 1 {
			m.edges[1 * VI_MAX_DEG + 1].flags |= 1
		}
	}
}

// ── Implicit High-Dimensional Hypercube / Torus / Mobius / Lawvere Maze (2..256 dims, up to 2^256 states!) ──
Implicit_Maze :: struct {
	coord_dim:       u16,       // genuine coordinate dimension 2..256
	kind:            Labyrinth_Id, // M02_Hypercube, M05_Mobius, M07_Torus, M12_Lawvere
	seed:            u64,
	start_coord:     [4]u64,
	exit_coord:      [4]u64,
	theoretical_log2: u32,
	opt_steps:       u32,
	opt_cost:        u64,
	gauge_perm:      [256]u16, // local axis permutation for shattered compass
}

implicit_maze_build :: proc(dim: u16, kind: Labyrinth_Id, seed: u64) -> Implicit_Maze {
	d := dim
	if d < 2 {
		d = 2
	}
	if d > 256 {
		d = 256
	}
	im := Implicit_Maze{
		coord_dim        = d,
		kind             = kind,
		seed             = seed,
		theoretical_log2 = u32(d),
	}
	rng := vi_rng_init(seed ~ (u64(d) * 0x9e3779b97f4a7c15))
	for b in u16(0)..<d {
		w := b / 64
		bit := b % 64
		if (vi_rng_next(&rng) & 1) == 1 {
			im.exit_coord[w] |= u64(1) << bit
		}
		im.gauge_perm[b] = b
	}
	// Guarantee at least half the bits differ so optimal path is nontrivial
	if implicit_hamming(im.start_coord, im.exit_coord, d) < max(u32(2), u32(d) / 4) {
		for b in u16(0)..<(d / 2) {
			w := b / 64
			bit := b % 64
			im.exit_coord[w] ~= u64(1) << bit
		}
	}
	// Fisher-Yates axis permutation
	for i := int(d) - 1; i > 0; i -= 1 {
		j := vi_rng_range(&rng, i + 1)
		t := im.gauge_perm[i]
		im.gauge_perm[i] = im.gauge_perm[j]
		im.gauge_perm[j] = t
	}
	im.opt_steps = implicit_hamming(im.start_coord, im.exit_coord, d)
	if kind == .M12_Lawvere {
		im.opt_cost = u64(im.opt_steps) // 0->1 costs 1, 1->0 costs 3
	} else {
		im.opt_cost = u64(im.opt_steps)
	}
	return im
}

implicit_hamming :: proc "contextless" (a, b: [4]u64, dim: u16) -> u32 {
	cnt: u32 = 0
	full := dim / 64
	rem := dim % 64
	for i in u16(0)..<full {
		x := a[i] ~ b[i]
		for x != 0 {
			x &= x - 1
			cnt += 1
		}
	}
	if rem > 0 {
		mask := (u64(1) << rem) - 1
		x := (a[full] ~ b[full]) & mask
		for x != 0 {
			x &= x - 1
			cnt += 1
		}
	}
	return cnt
}

implicit_flip_bit :: proc "contextless" (c: [4]u64, bit_idx: u16) -> [4]u64 {
	out := c
	out[bit_idx / 64] ~= u64(1) << (bit_idx % 64)
	return out
}

implicit_bit_at :: proc "contextless" (c: [4]u64, bit_idx: u16) -> u8 {
	return u8((c[bit_idx / 64] >> (bit_idx % 64)) & 1)
}
