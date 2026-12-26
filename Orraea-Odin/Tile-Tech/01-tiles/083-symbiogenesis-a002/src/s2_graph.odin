package symbiogenesis_a002

// ============================================================================
// SYMBIOGENESIS-a002 · Topology Builder with Cayley Local Port Labeling
// Fixes a001's node 0 / N-1 wrap-around port flip purely from graph orientation!
// Zero floats, zero `do`, zero `/` or `%`.
// ============================================================================

s2_add_edge :: #force_inline proc "contextless" (g: ^S2_Graph, u, v: int) {
	if u == v || u < 0 || v < 0 || u >= g.n || v >= g.n { return }
	g.adj[u] |= u64(1) << u64(v)
	g.adj[v] |= u64(1) << u64(u)
}

s2_grid_dims :: proc "contextless" (n: int) -> (r, c: int) {
	switch n {
	case 4:  return 2, 2
	case 8:  return 2, 4
	case 16: return 4, 4
	case 32: return 4, 8
	case 64: return 8, 8
	}
	return 1, n
}

s2_expander_stride :: proc "contextless" (n: int) -> int {
	switch n {
	case 8:  return 3
	case 16: return 5
	case 32: return 7
	case 64: return 19
	}
	return 1
}

s2_build_graph :: proc "contextless" (g: ^S2_Graph, topo: S2_Topology, n: int, seed: u64) {
	g^ = {}
	g.n = n
	for i in 0..<n {
		g.port_l[i] = 0xFF
		g.port_r[i] = 0xFF
		g.port_2[i] = 0xFF
		g.port_3[i] = 0xFF
		g.shuf[i] = u8(i)
		g.sweep[i] = u8(i)
	}
	rng := seed ~ u64(n * 131 + 17)

	// Random permutation for SHUFFLED_COMM (must be a non-identity derangement-biased shuffle!)
	for i := n - 1; i > 0; i -= 1 {
		j := s2_rand_lt(&rng, i + 1)
		g.shuf[i], g.shuf[j] = g.shuf[j], g.shuf[i]
	}
	rng_sw := seed ~ 0x9999_5A5A
	for i := n - 1; i > 0; i -= 1 {
		j := s2_rand_lt(&rng_sw, i + 1)
		g.sweep[i], g.sweep[j] = g.sweep[j], g.sweep[i]
	}

	switch topo {
	case .INDEPENDENT:

	case .RING:
		for i in 0..<n {
			l := s2_wrap_add(i, n - 1, n)
			r := s2_wrap_add(i, 1, n)
			s2_add_edge(g, i, r)
			g.port_l[i] = u8(l)
			g.port_r[i] = u8(r)
		}

	case .GRID:
		r, c := s2_grid_dims(n)
		for y in 0..<r {
			for x in 0..<c {
				u := y * c + x
				if x + 1 < c { s2_add_edge(g, u, y * c + (x + 1)) }
				if y + 1 < r { s2_add_edge(g, u, (y + 1) * c + x) }
				if c > 2 && x == c - 1 { s2_add_edge(g, u, y * c) }
				if r > 2 && y == r - 1 { s2_add_edge(g, u, x) }
				g.port_l[u] = u8(y * c + s2_wrap_add(x, c - 1, c))
				g.port_r[u] = u8(y * c + s2_wrap_add(x, 1, c))
				g.port_2[u] = u8(s2_wrap_add(y, r - 1, r) * c + x)
				g.port_3[u] = u8(s2_wrap_add(y, 1, r) * c + x)
			}
		}

	case .STAR:
		for i in 1..<n { s2_add_edge(g, 0, i) }

	case .HYPERCUBE:
		d := s2_ctz64(u64(n))
		for i in 0..<n {
			for b in 0..<d {
				s2_add_edge(g, i, i ~ (1 << u64(b)))
			}
			if d >= 1 { g.port_l[i] = u8(i ~ 1) }
			if d >= 2 { g.port_r[i] = u8(i ~ 2) }
			if d >= 3 { g.port_2[i] = u8(i ~ 4) }
			if d >= 4 { g.port_3[i] = u8(i ~ 8) }
		}

	case .EXPANDER:
		s := s2_expander_stride(n)
		for i in 0..<n {
			l := s2_wrap_add(i, n - 1, n)
			r := s2_wrap_add(i, 1, n)
			s2_add_edge(g, i, r)
			g.port_l[i] = u8(l)
			g.port_r[i] = u8(r)
			if n >= 8 && s > 1 {
				l2 := s2_wrap_add(i, n - s, n)
				r2 := s2_wrap_add(i, s, n)
				s2_add_edge(g, i, r2)
				g.port_2[i] = u8(l2)
				g.port_3[i] = u8(r2)
			}
		}

	case .RANDOM:
		target_deg := u32(2 if n <= 4 else 4)
		perm: [S2_MAX_N]int
		for i in 0..<n { perm[i] = i }
		for attempt in 0..<8 {
			for i in 0..<n { g.adj[i] = 0 }
			for i := n - 1; i > 0; i -= 1 {
				j := s2_rand_lt(&rng, i + 1)
				perm[i], perm[j] = perm[j], perm[i]
			}
			for i in 0..<n {
				s2_add_edge(g, perm[i], perm[s2_wrap_add(i, 1, n)])
			}
			if target_deg > 2 {
				tries := 0
				for tries < 20000 {
					tries += 1
					all_full := true
					for i in 0..<n {
						if s2_popcount64(g.adj[i]) < target_deg { all_full = false; break }
					}
					if all_full { break }
					u := s2_rand_lt(&rng, n)
					v := s2_rand_lt(&rng, n)
					if u == v || (g.adj[u] & (u64(1) << u64(v))) != 0 { continue }
					if s2_popcount64(g.adj[u]) >= target_deg || s2_popcount64(g.adj[v]) >= target_deg { continue }
					s2_add_edge(g, u, v)
				}
			}
			ok_all := true
			for i in 0..<n {
				if s2_popcount64(g.adj[i]) != target_deg { ok_all = false; break }
			}
			if ok_all { break }
			_ = attempt
		}

	case .ALL_TO_ALL:
		for i in 0..<n {
			for j in 0..<n { s2_add_edge(g, i, j) }
		}
	}

	// Fallback port assignment for STAR/RANDOM/ALL_TO_ALL strictly from active adjacency!
	for i in 0..<n {
		mask := g.adj[i]
		if mask == 0 { continue }
		if g.port_l[i] == 0xFF { g.port_l[i] = u8(s2_ctz64(mask)) }
		if g.port_r[i] == 0xFF { g.port_r[i] = u8(s2_msb64(mask)) }
	}

	// Exact graph invariants
	deg_sum: u32 = 0
	min_d: u32 = 0xFFFF
	max_d: u32 = 0
	for i in 0..<n {
		d := s2_popcount64(g.adj[i])
		deg_sum += d
		if d < min_d { min_d = d }
		if d > max_d { max_d = d }
	}
	g.edges = deg_sum >> 1
	g.min_deg = min_d if n > 0 else 0
	g.max_deg = max_d

	all_mask := ~u64(0) if n == 64 else ((u64(1) << u64(n)) - 1)
	worst: i32 = 0
	connected := true
	for s in 0..<n {
		seen := u64(1) << u64(s)
		frontier := seen
		dist: i32 = 0
		for seen != all_mask && frontier != 0 {
			nf: u64 = 0
			tmp := frontier
			for tmp != 0 {
				u := s2_ctz64(tmp)
				tmp &= tmp - 1
				nf |= g.adj[u]
			}
			nf &= ~seen
			if nf == 0 { break }
			seen |= nf
			frontier = nf
			dist += 1
		}
		if seen != all_mask { connected = false; break }
		if dist > worst { worst = dist }
	}
	g.diam = worst if connected else -1
}
