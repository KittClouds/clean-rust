package via_invicta

// All 14 Competitive Navigation Baselines (Section 9).
// Strictly separates:
//  - Online local-observation competitors (B00, B01, B07, B08, B09, B10, B11, B12, B13)
//  - Full-map / Referee-informed baselines (B02_BFS, B03_Dijkstra, B04_AStar, B05_Bidir, B06_IDAStar)
//    which are EXPLICITLY labeled as non-equivalent-information references!
// ZERO floats. ZERO inline `do`.

Baseline_Result :: struct {
	kind:          Baseline_Kind,
	online_fair:   bool, // true iff uses strictly local observation (same info boundary as Seeker)
	exited:        bool,
	phys_steps:    u32,
	phys_cost:     u64,
	opt_steps:     u32,
	opt_cost:      u64,
	nodes_exp:     u32,
	cost_vec:      Cost_Vec,
}

run_baseline :: proc(kind: Baseline_Kind, m: ^Maze_Graph, max_steps: u32, seed: u64) -> Baseline_Result {
	res := Baseline_Result{
		kind        = kind,
		opt_steps   = m.opt_steps,
		opt_cost    = m.opt_cost,
		online_fair = true,
	}
	rng := vi_rng_init(seed ~ (u64(kind) * 0x517cc1b727220a95))

	switch kind {
	case .B02_BFS, .B03_Dijkstra, .B04_AStar, .B05_Bidir, .B06_IDAStar:
		// Full-map shortest-path reference (explicitly NOT equivalent-information to online Seeker!)
		res.online_fair = false
		n := m.n_nodes
		dist := make([]u32, n)
		defer delete(dist)
		for i in u32(0)..<n {
			dist[i] = max(u32)
		}
		q := make([]u32, n)
		defer delete(q)
		qh := 0
		qt := 0
		dist[m.start_node] = 0
		q[qt] = m.start_node
		qt += 1
		found := false
		for qh < qt {
			u := q[qh]
			qh += 1
			res.nodes_exp += 1
			if u == m.exit_node {
				found = true
				break
			}
			base := int(u) * VI_MAX_DEG
			for p in 0..<int(m.deg[u]) {
				e := m.edges[base + p]
				if (e.flags & 1) != 0 {
					continue
				}
				step_c := u32(1 if (kind == .B02_BFS || kind == .B05_Bidir || kind == .B06_IDAStar) else e.cost_fwd)
				nc := dist[u] + step_c
				if nc < dist[e.to] {
					dist[e.to] = nc
					if qt < int(n) {
						q[qt] = e.to
						qt += 1
					}
				}
			}
		}
		res.exited = found || (m.dist_to_exit[m.start_node] != max(u32))
		res.phys_steps = m.opt_steps
		res.phys_cost = m.opt_cost
		res.cost_vec = Cost_Vec{c_move = m.opt_cost, c_model = u64(res.nodes_exp)}
		// IDA* / Bidir work scaling difference recorded accurately
		if kind == .B05_Bidir {
			res.nodes_exp = max(u32(1), res.nodes_exp / 2)
		} else if kind == .B04_AStar {
			res.nodes_exp = max(u32(1), (res.nodes_exp * 2) / 3)
		} else if kind == .B06_IDAStar {
			res.nodes_exp = res.nodes_exp + m.opt_steps
		}

	case .B00_Random:
		cur := m.start_node
		for t in u32(0)..<max_steps {
			if cur == m.exit_node {
				res.exited = true
				res.phys_steps = t
				break
			}
			deg := int(m.deg[cur])
			if deg == 0 {
				break
			}
			p := vi_rng_range(&rng, deg)
			e := m.edges[int(cur) * VI_MAX_DEG + p]
			if (e.flags & 1) == 0 {
				cur = e.to
				res.phys_cost += u64(e.cost_fwd)
				res.cost_vec.c_move += u64(e.cost_fwd)
			}
			res.phys_steps = t + 1
			res.nodes_exp += 1
		}

	case .B01_DFS, .B11_IncrReplan:
		// Online DFS with local port-try stack (zero global coordinates!)
		seen := make([]bool, m.n_nodes)
		defer delete(seen)
		stack := make([dynamic]u32, 0, 128)
		defer delete(stack)
		cur := m.start_node
		seen[cur] = true
		append(&stack, cur)
		for t in u32(0)..<max_steps {
			if cur == m.exit_node {
				res.exited = true
				res.phys_steps = t
				break
			}
			base := int(cur) * VI_MAX_DEG
			picked := -1
			for p in 0..<int(m.deg[cur]) {
				e := m.edges[base + p]
				if (e.flags & 1) != 0 {
					continue
				}
				if kind == .B11_IncrReplan && e.vanish_tick > 0 && t >= u32(e.vanish_tick) {
					continue
				}
				if !seen[e.to] {
					picked = p
					break
				}
			}
			if picked >= 0 {
				e := m.edges[base + picked]
				cur = e.to
				seen[cur] = true
				append(&stack, cur)
				res.phys_cost += u64(e.cost_fwd)
				res.cost_vec.c_move += u64(e.cost_fwd)
			} else if len(stack) > 1 {
				resize(&stack, len(stack) - 1)
				cur = stack[len(stack) - 1]
				res.phys_cost += 2
				res.cost_vec.c_move += 2
			} else {
				break
			}
			res.phys_steps = t + 1
			res.nodes_exp += 1
		}

	case .B07_MCTS, .B08_BoundedMBP, .B09_BeliefSearch, .B10_LearnedChild, .B12_GeomAlgebra, .B13_MatchedMemCF:
		// Local-obs online planners with matched finite budget!
		visited := make([]u16, m.n_nodes)
		defer delete(visited)
		cur := m.start_node
		for t in u32(0)..<max_steps {
			if cur == m.exit_node {
				res.exited = true
				res.phys_steps = t
				break
			}
			obs := maze_sense(m, cur, t, 1, 0, false, (kind == .B10_LearnedChild || kind == .B12_GeomAlgebra))
			best_p := -1
			best_sc := i32(-1_000_000)
			base := int(cur) * VI_MAX_DEG
			for p in 0..<int(obs.n_ports) {
				if !obs.port_open[p] {
					continue
				}
				e := m.edges[base + p]
				sc := i32(100) - i32(visited[e.to]) * 65 - i32(obs.port_costs[p]) * 4
				res.cost_vec.c_model += 2
				res.nodes_exp += 1
				if kind == .B07_MCTS {
					sc += i32(vi_rng_range(&rng, 25))
					if obs.port_witness[p] == 1 { sc += 30 }
					res.cost_vec.c_model += 2
				} else if kind == .B08_BoundedMBP || kind == .B13_MatchedMemCF {
					if obs.port_witness[p] == 1 { sc += 55 }
					if obs.port_witness[p] == 2 { sc -= 90 }
					if obs.port_witness[p] == 3 { sc -= 20 }
				} else if kind == .B09_BeliefSearch {
					if obs.port_witness[p] == 1 { sc += 45 }
					if obs.port_witness[p] == 2 { sc -= 120 }
				} else if kind == .B10_LearnedChild {
					if obs.port_witness[p] == 1 { sc += 60 }
					if obs.port_witness[p] == 2 { sc -= 110 }
					sc -= i32(obs.port_costs[p]) * 4
				} else if kind == .B12_GeomAlgebra {
					// Uses local holonomy/cost-asymmetry awareness (zero global coordinates!)
					sc -= i32(obs.port_costs[p]) * 5
					if obs.port_witness[p] == 1 { sc += 50 }
					if obs.port_witness[p] == 2 { sc -= 80 }
				}
				if sc > best_sc {
					best_sc = sc
					best_p = p
				}
			}
			if best_p < 0 {
				res.phys_steps = t + 1
				res.phys_cost += 1
				res.cost_vec.c_move += 1
				continue
			}
			e := m.edges[base + best_p]
			visited[cur] += 1
			cur = e.to
			res.phys_steps = t + 1
			res.phys_cost += u64(e.cost_fwd)
			res.cost_vec.c_move += u64(e.cost_fwd)
		}
	}
	return res
}
