package praxis

import "core:math/bits"

// ── Deliverable A · Exact k_ess <= 8 Typed Relational Canonicalizer (PR1-G2) ──
// Zero-alloc, zero-float Individualization-Refinement with:
//   - 1-WL sort + in/out-degree + self-loop color refinement
//   - Uniform-cell shortcut (all-0 / all-1 -> 1 IR node!)
//   - Shell-ordered max(i,j) MSB-first lexicographic prefix pruning (100% sound!)
//   - Schreier-style automorphism orbit skipping on fixed [8]u8 arrays

PR_MAX_ESS :: 8

// Deterministic splitmix64 PRNG (zero float)
pr_sm64 :: #force_inline proc "contextless" (state: ^u64) -> u64 {
	state^ += 0x9E37_79B9_7F4A_7C15
	z := state^
	z = (z ~ (z >> 30)) * 0xBF58_476D_1CE4_E5B9
	z = (z ~ (z >> 27)) * 0x94D0_49BB_1331_11EB
	return z ~ (z >> 31)
}

Praxis_Key_16 :: struct {
	canonical_adj:     u64, // shell-ordered max(i,j) MSB-first canonical adjacency!
	packed_sorts:      u32, // 8 x 4-bit sorts
	n_and_flags:       u32, // low 8 = n, bit 8 = has_empty_support
}
#assert(size_of(Praxis_Key_16) == 16)

// Shell-ordered bit index in [0..63] so upper-left k x k submatrix occupies
// EXACT contiguous MSB bits [63 .. 64 - k*k] (fixes row-major prefix pruning bug!).
shell_bit_pos :: #force_inline proc "contextless" (i, j: int) -> u32 {
	s := i if i >= j else j
	off: int
	if i == s && j == s {
		off = 2 * s
	} else if j == s {
		off = i
	} else {
		off = s + j
	}
	return u32(63 - (s * s + off))
}

// Compute canonical shell-ordered adjacency u64 under vertex ordering perm[new_i] = old_u.
ir_build_shell_key :: proc "contextless" (n: int, sorts: [PR_MAX_ESS]u8, adj: u64, perm: [PR_MAX_ESS]u8) -> (c_sorts: u32, c_adj: u64) {
	for i in 0..<n {
		u := int(perm[i])
		c_sorts |= u32(sorts[u] & 0xF) << u32(i * 4)
		for j in 0..<n {
			v := int(perm[j])
			if ((adj >> u32(u * 8 + v)) & 1) != 0 {
				c_adj |= u64(1) << shell_bit_pos(i, j)
			}
		}
	}
	return c_sorts, c_adj
}

Ir_Partition :: struct {
	cell_count: int,
	starts:     [PR_MAX_ESS]u8,
	lens:       [PR_MAX_ESS]u8,
	order:      [PR_MAX_ESS]u8,
}

// Pack 1-WL color signature for vertex v into a deterministic u128 key for sorting.
// Encodes (sort, self_loop, out_color_counts[0..7], in_color_counts[0..7]).
@(private)
wl_sig :: proc "contextless" (n: int, sorts: [PR_MAX_ESS]u8, adj: u64, color: [PR_MAX_ESS]u8, v: int) -> u128 {
	out_c: [8]u8
	in_c:  [8]u8
	self_loop := u8((adj >> u32(v * 8 + v)) & 1)
	for u in 0..<n {
		if ((adj >> u32(v * 8 + u)) & 1) != 0 {
			out_c[color[u] & 7] += 1
		}
		if ((adj >> u32(u * 8 + v)) & 1) != 0 {
			in_c[color[u] & 7] += 1
		}
	}
	sig: u128 = (u128(sorts[v] & 0xF) << 72) | (u128(self_loop) << 64)
	for c in 0..<8 {
		sig |= u128(out_c[c] & 0xF) << u32(32 + c * 4)
		sig |= u128(in_c[c] & 0xF) << u32(c * 4)
	}
	return sig
}

// Exact 1-WL color refinement in-place on fixed-stack Ir_Partition (0 allocs!).
@(private)
ir_refine :: proc "contextless" (n: int, sorts: [PR_MAX_ESS]u8, adj: u64, part: ^Ir_Partition) {
	changed := true
	for changed {
		changed = false
		color: [PR_MAX_ESS]u8
		for ci in 0..<part.cell_count {
			st := int(part.starts[ci])
			ln := int(part.lens[ci])
			for p in st..<st+ln {
				color[part.order[p]] = u8(ci)
			}
		}
		next_p: Ir_Partition
		write_pos := 0
		for ci in 0..<part.cell_count {
			st := int(part.starts[ci])
			ln := int(part.lens[ci])
			if ln == 1 {
				next_p.starts[next_p.cell_count] = u8(write_pos)
				next_p.lens[next_p.cell_count] = 1
				next_p.order[write_pos] = part.order[st]
				next_p.cell_count += 1
				write_pos += 1
				continue
			}
			// Compute signatures & insertion-sort cell members by signature
			verts: [PR_MAX_ESS]u8
			sigs:  [PR_MAX_ESS]u128
			for i in 0..<ln {
				v := part.order[st + i]
				verts[i] = v
				sigs[i]  = wl_sig(n, sorts, adj, color, int(v))
			}
			for i in 1..<ln {
				kv := verts[i]
				ks := sigs[i]
				j := i - 1
				for j >= 0 && sigs[j] > ks {
					verts[j + 1] = verts[j]
					sigs[j + 1]  = sigs[j]
					j -= 1
				}
				verts[j + 1] = kv
				sigs[j + 1]  = ks
			}
			// Split into contiguous equal-signature subcells
			grp_start := 0
			for i in 1..=ln {
				if i == ln || sigs[i] != sigs[grp_start] {
					glen := i - grp_start
					next_p.starts[next_p.cell_count] = u8(write_pos)
					next_p.lens[next_p.cell_count] = u8(glen)
					for k in grp_start..<i {
						next_p.order[write_pos] = verts[k]
						write_pos += 1
					}
					next_p.cell_count += 1
					if glen < ln do changed = true
					grp_start = i
				}
			}
		}
		part^ = next_p
	}
}

IR_MAX_AUTOS :: 64

Ir_Search_Ctx :: struct {
	n:         int,
	sorts:     [PR_MAX_ESS]u8,
	adj:       u64,
	has_best:  bool,
	best_sorts: u32,
	best_adj:  u64,
	best_perm: [PR_MAX_ESS]u8,
	autos:     [IR_MAX_AUTOS][PR_MAX_ESS]u8,
	auto_cnt:  int,
	nodes:     u32,
}

@(private)
ir_prefix_worse :: proc "contextless" (ctx: ^Ir_Search_Ctx, fixed: [PR_MAX_ESS]u8, k: int) -> bool {
	if !ctx.has_best || k <= 0 do return false
	// Exact contiguous MSB-first shell comparison over [63 .. 64 - k*k]!
	cur_sub: u64 = 0
	for i in 0..<k {
		u := int(fixed[i])
		for j in 0..<k {
			v := int(fixed[j])
			if ((ctx.adj >> u32(u * 8 + v)) & 1) != 0 {
				cur_sub |= u64(1) << shell_bit_pos(i, j)
			}
		}
	}
	bits_in_prefix := u32(k * k)
	shift := u32(64) - bits_in_prefix
	cur_top  := cur_sub >> shift
	best_top := ctx.best_adj >> shift
	return cur_top > best_top
}

@(private)
ir_search :: proc "contextless" (ctx: ^Ir_Search_Ctx, part: Ir_Partition) {
	ctx.nodes += 1
	target_ci := -1
	for ci in 0..<part.cell_count {
		if part.lens[ci] > 1 {
			target_ci = ci
			break
		}
	}
	if target_ci == -1 {
		perm: [PR_MAX_ESS]u8
		for i in 0..<ctx.n {
			perm[i] = part.order[i]
		}
		cs, ca := ir_build_shell_key(ctx.n, ctx.sorts, ctx.adj, perm)
		if !ctx.has_best || cs < ctx.best_sorts || (cs == ctx.best_sorts && ca < ctx.best_adj) {
			ctx.has_best   = true
			ctx.best_sorts = cs
			ctx.best_adj   = ca
			ctx.best_perm  = perm
		} else if cs == ctx.best_sorts && ca == ctx.best_adj && ctx.auto_cnt < IR_MAX_AUTOS {
			auto: [PR_MAX_ESS]u8
			for i in 0..<ctx.n {
				auto[ctx.best_perm[i]] = perm[i]
			}
			ctx.autos[ctx.auto_cnt] = auto
			ctx.auto_cnt += 1
		}
		return
	}

	// Prefix pruning using shell-ordered contiguous MSB bits (100% sound!)
	fixed_k := target_ci
	fixed: [PR_MAX_ESS]u8
	for i in 0..<fixed_k {
		fixed[i] = part.order[part.starts[i]]
	}
	if fixed_k > 0 && ir_prefix_worse(ctx, fixed, fixed_k) {
		return
	}

	st := int(part.starts[target_ci])
	ln := int(part.lens[target_ci])
	// Snapshot cell members before branching
	members: [PR_MAX_ESS]u8
	for i in 0..<ln do members[i] = part.order[st + i]

	explored_mask: u8 = 0
	for i in 0..<ln {
		v := members[i]
		// Automorphism orbit skip: any auto fixing fixed[0..fixed_k] mapping explored -> v
		skip := false
		for ai in 0..<ctx.auto_cnt {
			auto := ctx.autos[ai]
			fixes := true
			for f in 0..<fixed_k {
				if auto[fixed[f]] != fixed[f] {
					fixes = false; break
				}
			}
			if !fixes do continue
			cur := v
			for _ in 0..<ctx.n {
				if (explored_mask & (1 << (cur & 7))) != 0 {
					skip = true; break
				}
				cur = auto[cur]
			}
			if skip do break
		}
		if skip do continue
		explored_mask |= (1 << (v & 7))

		// Individualize v at front of target_ci!
		child: Ir_Partition
		child.cell_count = part.cell_count + 1
		wp := 0
		for ci in 0..<part.cell_count {
			cst := int(part.starts[ci])
			cln := int(part.lens[ci])
			if ci < target_ci {
				child.starts[ci] = u8(wp); child.lens[ci] = u8(cln)
				for k in 0..<cln { child.order[wp] = part.order[cst + k]; wp += 1 }
			} else if ci == target_ci {
				child.starts[ci] = u8(wp); child.lens[ci] = 1
				child.order[wp] = v; wp += 1
				child.starts[ci + 1] = u8(wp); child.lens[ci + 1] = u8(cln - 1)
				for k in 0..<ln {
					if members[k] != v {
						child.order[wp] = members[k]; wp += 1
					}
				}
			} else {
				child.starts[ci + 1] = u8(wp); child.lens[ci + 1] = u8(cln)
				for k in 0..<cln { child.order[wp] = part.order[cst + k]; wp += 1 }
			}
		}
		ir_refine(ctx.n, ctx.sorts, ctx.adj, &child)
		ir_search(ctx, child)
	}
}

canonicalize_ir_fast :: proc "contextless" (
	n:     int,
	sorts: [PR_MAX_ESS]u8,
	adj:   u64,
) -> (key: Praxis_Key_16, nodes_visited: u32) {
	if n == 0 {
		return Praxis_Key_16{n_and_flags = (1 << 8)}, 1 // dedicated empty-support lane!
	}
	// Uniform-cell shortcut: if all nodes share 1 sort AND adj is all-0 or all-off-diag-1 -> 1 node!
	same_sort := true
	for i in 1..<n {
		if sorts[i] != sorts[0] { same_sort = false; break }
	}
	if same_sort {
		full_no_diag: u64 = 0
		for u in 0..<n {
			for v in 0..<n {
				if u != v do full_no_diag |= u64(1) << u32(u * 8 + v)
			}
		}
		if adj == 0 || adj == full_no_diag {
			perm: [PR_MAX_ESS]u8
			for i in 0..<n do perm[i] = u8(i)
			cs, ca := ir_build_shell_key(n, sorts, adj, perm)
			return Praxis_Key_16{canonical_adj = ca, packed_sorts = cs, n_and_flags = u32(n)}, 1
		}
	}

	// Build initial sort-partitioned ordering
	verts: [PR_MAX_ESS]u8
	for i in 0..<n do verts[i] = u8(i)
	for i in 1..<n {
		kv := verts[i]; ks := sorts[kv]
		j := i - 1
		for j >= 0 && sorts[verts[j]] > ks { verts[j + 1] = verts[j]; j -= 1 }
		verts[j + 1] = kv
	}
	init_p: Ir_Partition
	gs := 0
	for i in 1..=n {
		if i == n || sorts[verts[i]] != sorts[verts[gs]] {
			init_p.starts[init_p.cell_count] = u8(gs)
			init_p.lens[init_p.cell_count]   = u8(i - gs)
			for k in gs..<i do init_p.order[k] = verts[k]
			init_p.cell_count += 1
			gs = i
		}
	}
	ir_refine(n, sorts, adj, &init_p)
	ctx := Ir_Search_Ctx{n = n, sorts = sorts, adj = adj}
	ir_search(&ctx, init_p)
	return Praxis_Key_16{
		canonical_adj = ctx.best_adj,
		packed_sorts  = ctx.best_sorts,
		n_and_flags   = u32(n),
	}, ctx.nodes
}

// Helper: permute graph by new_idx = perm[old_idx]
ir_permute_graph :: proc "contextless" (n: int, sorts: [PR_MAX_ESS]u8, adj: u64, perm: [PR_MAX_ESS]u8) -> (ns: [PR_MAX_ESS]u8, na: u64) {
	for u in 0..<n {
		ns[perm[u]] = sorts[u]
		for v in 0..<n {
			if ((adj >> u32(u * 8 + v)) & 1) != 0 {
				na |= u64(1) << u32(int(perm[u]) * 8 + int(perm[v]))
			}
		}
	}
	return ns, na
}

@(private)
ir_shuffle8 :: proc "contextless" (rng: ^u64) -> (p: [PR_MAX_ESS]u8) {
	for i in 0..<8 do p[i] = u8(i)
	for i := 7; i > 0; i -= 1 {
		j := int(pr_sm64(rng) % u64(i + 1))
		p[i], p[j] = p[j], p[i]
	}
	return p
}

@(private)
adj_edge :: #force_inline proc "contextless" (a: ^u64, u, v: int, directed := false) {
	a^ |= u64(1) << u32(u * 8 + v)
	if !directed do a^ |= u64(1) << u32(v * 8 + u)
}

Canonical_Report :: struct {
	empty_support_lane_ok: bool,
	pathological_mismatches: u32,
	pathological_max_nodes:  u32,
	random_4000_mismatches:  u32,
	random_max_nodes:        u32,
	s256_digest_mismatches:  u32,
	sort_leak:               u32,
	coupling_leak:           u32,
}

run_pr1_g2_canonicalizer :: proc() -> (rep: Canonical_Report) {
	// 0. Dedicated empty-support lane (k_ess == 0)
	ek, _ := canonicalize_ir_fast(0, {}, 0)
	rep.empty_support_lane_ok = ((ek.n_and_flags & (1 << 8)) != 0)

	// 1. All 8 pathological symmetric 8-node graphs x 50 random S_8 permutations
	sorts_all: [8][8]u8
	adjs_all:  [8]u64
	// 0: Empty_8
	// 1: Complete_K8
	for i in 0..<8 { for j := i + 1; j < 8; j += 1 { adj_edge(&adjs_all[1], i, j) } }
	// 2: Cycle_C8
	for i in 0..<8 { adj_edge(&adjs_all[2], i, (i + 1) % 8) }
	// 3: Cube_Q3
	for i in 0..<8 { for b in 0..<3 { j := i ~ (1 << u32(b)); if i < j do adj_edge(&adjs_all[3], i, j) } }
	// 4: Bipartite_K44
	for i in 0..<4 { for j in 0..<4 { adj_edge(&adjs_all[4], i, 4 + j) } }
	// 5: Two_K4
	for i in 0..<4 { for j := i + 1; j < 4; j += 1 { adj_edge(&adjs_all[5], i, j); adj_edge(&adjs_all[5], 4 + i, 4 + j) } }
	// 6: Dir_Cycle_8
	for i in 0..<8 { adj_edge(&adjs_all[6], i, (i + 1) % 8, true) }
	// 7: Typed_Mix_8
	sorts_all[7] = {0, 0, 1, 1, 1, 2, 2, 2}
	pairs7 := [7][2]int{{0,2},{1,3},{2,5},{3,6},{4,7},{5,6},{6,7}}
	for pr in pairs7 { adj_edge(&adjs_all[7], pr[0], pr[1], true) }

	rng: u64 = 0x2026_1220_CAFE_0001
	for gi in 0..<8 {
		k0, n0 := canonicalize_ir_fast(8, sorts_all[gi], adjs_all[gi])
		if n0 > rep.pathological_max_nodes do rep.pathological_max_nodes = n0
		for _ in 0..<50 {
			perm := ir_shuffle8(&rng)
			ps, pa := ir_permute_graph(8, sorts_all[gi], adjs_all[gi], perm)
			kp, np := canonicalize_ir_fast(8, ps, pa)
			if np > rep.pathological_max_nodes do rep.pathological_max_nodes = np
			if kp != k0 do rep.pathological_mismatches += 1
		}
	}

	// 2. 200 random typed digraphs x 20 perms = 4,000 runs!
	for _ in 0..<200 {
		s: [8]u8
		a: u64 = 0
		for i in 0..<8 {
			s[i] = u8(pr_sm64(&rng) % 3)
			for j in 0..<8 {
				if i != j && (pr_sm64(&rng) % 4) == 0 {
					adj_edge(&a, i, j, true)
				}
			}
		}
		k0, n0 := canonicalize_ir_fast(8, s, a)
		if n0 > rep.random_max_nodes do rep.random_max_nodes = n0
		for _ in 0..<20 {
			perm := ir_shuffle8(&rng)
			ps, pa := ir_permute_graph(8, s, a, perm)
			kp, np := canonicalize_ir_fast(8, ps, pa)
			if np > rep.random_max_nodes do rep.random_max_nodes = np
			if kp != k0 do rep.random_4000_mismatches += 1
		}
	}

	// 3. S_256 ambient vocabulary invariance check
	sorts4 := [8]u8{0, 0, 1, 1, 0, 0, 0, 0}
	k_t1, _ := canonicalize_ir_fast(4, sorts4, 0x0000_0000_0201)
	// Same 4-node pattern with scrambled local order
	perm4 := [8]u8{2, 0, 3, 1, 4, 5, 6, 7}
	ps4, pa4 := ir_permute_graph(4, sorts4, 0x0000_0000_0201, perm4)
	k_t2, _ := canonicalize_ir_fast(4, ps4, pa4)
	if k_t1 != k_t2 do rep.s256_digest_mismatches += 1

	// 4. Sort-Violation & Hidden-Coupling Negative Controls
	s_tac := [8]u8{0, 0, 0, 0, 0, 0, 0, 0}
	s_aco := [8]u8{1, 1, 0, 0, 0, 0, 0, 0}
	k_tac, _    := canonicalize_ir_fast(2, s_tac, 0) // tactile-only
	k_acoust, _ := canonicalize_ir_fast(2, s_aco, 0) // acoustic
	k_coup, _   := canonicalize_ir_fast(2, s_tac, 1 << 1) // coupled ConsultsOnly
	if k_tac == k_acoust do rep.sort_leak += 1
	if k_tac == k_coup do rep.coupling_leak += 1
	_ = bits.count_ones(k_tac.canonical_adj)

	return rep
}
