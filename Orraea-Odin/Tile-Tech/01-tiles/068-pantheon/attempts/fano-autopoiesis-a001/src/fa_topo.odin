package fano_autopoiesis

// Exact 7-Node Wiring Topologies & Hypergraph Geometry Metrics.
// Proves mathematically WHY Fano PG(2,2) / STS(7) is special:
//   - 7 triples of size 3 (same room count as T4_Sparse3_7!)
//   - 21/21 (100.0%) pair coverage with lambda = 1 (EXACTLY ONE shared triple per pair!)
//   - Every node sits in EXACTLY 3 triples (zero bottleneck hub, perfect load balance!)
//   - 5x fewer triple rooms than K7_Full (7 vs 35) with IDENTICAL 100% pair coverage!

Topo_Spec :: struct {
	id:            Topo_Id,
	n_triples:     u8,
	triples:       [35][3]u8,
	adj:           [FA_N_NODES]u8, // bit j set iff nodes i,j share a wire/triple
	pair_covered:  u8, // of C(7,2) = 21
	pair_total:    u8, // 21
	max_load:      u8, // max triples containing any single node
	min_load:      u8,
	lambda_min:    u8, // min shared triples across all 21 pairs
	lambda_max:    u8, // max shared triples across all 21 pairs
	diameter:      u8, // pairwise graph diameter (255 if disconnected)
}

// Exact Fano Plane PG(2,2) triples (matches gw_lattice.odin FANO_7_BLOCKS verbatim!)
FA_FANO_TRIPLES := [7][3]u8{
	{0, 1, 3}, {1, 2, 4}, {2, 3, 5}, {3, 4, 6}, {4, 5, 0}, {5, 6, 1}, {6, 0, 2},
}

// Non-Steiner 7-triple control: same 7 rooms of size 3, clustered near node 0 (uneven load, missing pairs!)
FA_SPARSE3_TRIPLES := [7][3]u8{
	{0, 1, 2}, {0, 1, 3}, {0, 2, 3}, {0, 3, 4}, {1, 4, 5}, {2, 4, 5}, {0, 5, 6},
}

build_topo :: proc "contextless" (id: Topo_Id) -> Topo_Spec {
	t := Topo_Spec{
		id         = id,
		pair_total = 21,
		lambda_min = 255,
		min_load   = 255,
	}

	switch id {
	case .T0_Solo_7:
		t.n_triples = 0

	case .T1_Chain_7:
		for i in 0..<6 {
			u := u8(i)
			v := u8(i + 1)
			t.adj[u] |= u8(1) << v
			t.adj[v] |= u8(1) << u
		}
		// 5 sliding 3-node windows
		for i in 0..<5 {
			t.triples[i] = {u8(i), u8(i + 1), u8(i + 2)}
		}
		t.n_triples = 5

	case .T2_Ring_7:
		for i in 0..<7 {
			u := u8(i)
			v := u8((i + 1) % 7)
			t.adj[u] |= u8(1) << v
			t.adj[v] |= u8(1) << u
			t.triples[i] = {u, v, u8((i + 2) % 7)}
		}
		t.n_triples = 7

	case .T3_Star_7:
		for i in 1..<7 {
			u := u8(i)
			t.adj[0] |= u8(1) << u
			t.adj[u] |= u8(1)
		}
		// 6 triples anchored at hub 0
		for i in 0..<6 {
			t.triples[i] = {0, u8(i + 1), u8(((i + 1) % 6) + 1)}
		}
		t.n_triples = 6

	case .T4_Sparse3_7:
		t.n_triples = 7
		for i in 0..<7 {
			t.triples[i] = FA_SPARSE3_TRIPLES[i]
		}

	case .T5_Fano_PG22:
		t.n_triples = 7
		for i in 0..<7 {
			t.triples[i] = FA_FANO_TRIPLES[i]
		}

	case .T6_K7_Full:
		k := 0
		for a in 0..<7 {
			for b in (a + 1)..<7 {
				for c in (b + 1)..<7 {
					t.triples[k] = {u8(a), u8(b), u8(c)}
					k += 1
				}
			}
		}
		t.n_triples = u8(k) // 35
	}

	// Build pairwise collinearity graph from triples (for triple-defined topologies)
	for ti in 0..<int(t.n_triples) {
		tr := t.triples[ti]
		for a in 0..<3 {
			for b in 0..<3 {
				if a != b {
					t.adj[tr[a]] |= u8(1) << tr[b]
				}
			}
		}
	}
	// Restore exact pairwise adjacency for Chain/Ring/Star (so Star stays hub-only!)
	if id == .T1_Chain_7 {
		t.adj = {}
		for i in 0..<6 {
			t.adj[i] |= u8(1) << u8(i + 1)
			t.adj[i + 1] |= u8(1) << u8(i)
		}
	} else if id == .T2_Ring_7 {
		t.adj = {}
		for i in 0..<7 {
			v := u8((i + 1) % 7)
			t.adj[i] |= u8(1) << v
			t.adj[v] |= u8(1) << u8(i)
		}
	} else if id == .T3_Star_7 {
		t.adj = {}
		for i in 1..<7 {
			t.adj[0] |= u8(1) << u8(i)
			t.adj[i] |= 1
		}
	}

	// Count pair coverage & lambda distribution strictly across triples!
	load: [FA_N_NODES]u8
	for ti in 0..<int(t.n_triples) {
		tr := t.triples[ti]
		load[tr[0]] += 1
		load[tr[1]] += 1
		load[tr[2]] += 1
	}
	for n in 0..<FA_N_NODES {
		if load[n] > t.max_load { t.max_load = load[n] }
		if load[n] < t.min_load { t.min_load = load[n] }
	}
	if t.n_triples == 0 {
		t.min_load = 0
		t.lambda_min = 0
	} else {
		for a in 0..<7 {
			for b in (a + 1)..<7 {
				cnt := u8(0)
				for ti in 0..<int(t.n_triples) {
					tr := t.triples[ti]
					has_a := (int(tr[0]) == a || int(tr[1]) == a || int(tr[2]) == a)
					has_b := (int(tr[0]) == b || int(tr[1]) == b || int(tr[2]) == b)
					if has_a && has_b {
						cnt += 1
					}
				}
				if cnt > 0 { t.pair_covered += 1 }
				if cnt < t.lambda_min { t.lambda_min = cnt }
				if cnt > t.lambda_max { t.lambda_max = cnt }
			}
		}
	}

	// Compute pairwise graph diameter via BFS
	diam := u8(0)
	for s in 0..<7 {
		dist: [7]u8
		for i in 0..<7 { dist[i] = 255 }
		dist[s] = 0
		q: [7]u8
		qh := 0
		qt := 1
		q[0] = u8(s)
		for qh < qt {
			u := q[qh]
			qh += 1
			for v in 0..<7 {
				if ((t.adj[u] >> u8(v)) & 1) != 0 && dist[v] == 255 {
					dist[v] = dist[u] + 1
					q[qt] = u8(v)
					qt += 1
				}
			}
		}
		for i in 0..<7 {
			if dist[i] == 255 {
				diam = 255
			} else if diam != 255 && dist[i] > diam {
				diam = dist[i]
			}
		}
	}
	t.diameter = diam
	return t
}

// Check if nodes (a, b) share a direct wire OR a 3-node triple room!
topo_pair_in_same_triple :: proc "contextless" (t: ^Topo_Spec, a, b: u8) -> (ok: bool, triple_idx: int) {
	for ti in 0..<int(t.n_triples) {
		tr := t.triples[ti]
		has_a := (tr[0] == a || tr[1] == a || tr[2] == a)
		has_b := (tr[0] == b || tr[1] == b || tr[2] == b)
		if has_a && has_b {
			return true, ti
		}
	}
	return false, -1
}

// Shortest hop distance between a and b in pairwise graph (255 = unreachable)
topo_hop_dist :: proc "contextless" (t: ^Topo_Spec, a, b: u8) -> u8 {
	if a == b {
		return 0
	}
	dist: [7]u8
	for i in 0..<7 { dist[i] = 255 }
	dist[a] = 0
	q: [7]u8
	qh := 0
	qt := 1
	q[0] = a
	for qh < qt {
		u := q[qh]
		qh += 1
		if u == b {
			return dist[u]
		}
		for v in 0..<7 {
			if ((t.adj[u] >> u8(v)) & 1) != 0 && dist[v] == 255 {
				dist[v] = dist[u] + 1
				q[qt] = u8(v)
				qt += 1
			}
		}
	}
	return 255
}
