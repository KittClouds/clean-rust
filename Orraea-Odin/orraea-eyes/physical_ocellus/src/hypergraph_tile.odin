package physical_ocellus

// ============================================================================
// Blade 3 · [2D Product-Tiled Hypergraph Forge]
// 1. 16x16 grid (B=16): row-major (1.0, 16.0), col-major (16.0, 1.0), 4x4 (4.0, 4.0)
//    attaining global optimum r + c >= 2*sqrt(B) = 8.
// 2. 8-item even-vs-odd parity workload: identical single & pair marginals,
//    0 common optima out of 35 balanced 4+4 partitions!
// 3. Multiscale Hyperedge Local-Swap Placer (Hillclimb Expansion): optimizes
//    BOTH B_4 (4-item pages) and B_2 (2-item sub-pages) simultaneously while
//    preserving canonical Entity_ID sovereignty (NB2-G1).
// ============================================================================

Grid_Layout :: enum u8 {
	Row_Major = 0,
	Col_Major = 1,
	Tile_4x4  = 2,
}

grid_16x16_page_touches :: proc "contextless" (layout: Grid_Layout) -> (avg_row_pages, avg_col_pages, sum_rc: f64) {
	// Grid 16x16 partitioned into 16 pages of size B=16.
	page_of: [16][16]int
	for r := 0; r < 16; r += 1 {
		for c := 0; c < 16; c += 1 {
			switch layout {
			case .Row_Major:
				page_of[r][c] = r
			case .Col_Major:
				page_of[r][c] = c
			case .Tile_4x4:
				page_of[r][c] = (r / 4) * 4 + (c / 4)
			}
		}
	}
	row_tot := 0
	for r := 0; r < 16; r += 1 {
		seen := u32(0)
		for c := 0; c < 16; c += 1 {
			seen |= u32(1) << u32(page_of[r][c])
		}
		row_tot += popcnt32(seen)
	}
	col_tot := 0
	for c := 0; c < 16; c += 1 {
		seen := u32(0)
		for r := 0; r < 16; r += 1 {
			seen |= u32(1) << u32(page_of[r][c])
		}
		col_tot += popcnt32(seen)
	}
	avg_row_pages = f64(row_tot) / 16.0
	avg_col_pages = f64(col_tot) / 16.0
	return avg_row_pages, avg_col_pages, avg_row_pages + avg_col_pages
}

popcnt32 :: proc "contextless" (x: u32) -> int {
	v := x
	c := 0
	for v != 0 {
		v &= v - 1
		c += 1
	}
	return c
}

popcnt8 :: proc "contextless" (x: u8) -> int {
	v := x
	c := 0
	for v != 0 {
		v &= v - 1
		c += 1
	}
	return c
}

// 8-item parity hyperedges (items 0..7):
// Even-parity size-4 subsets with 4 edges? Check exact 4 edges where every single item appears twice
// and every pair appears identically! Wait: in 3-bit coordinates (a,b,c in {0,1}^3, 8 items):
// Use affine planes of GF(2)^3! No wait, planes have:
//   Even planes vs Odd planes of the 4 non-trivial pairs?
//   Let's check: in {0..7}, bit0^bit1^bit2 == 0 has size 4 (even={0,3,5,6}), odd={1,2,4,7}.
//   Actually the classic 4+4 parity family (4 size-4 hyperedges per family):
//     Even: {0,1,2,3}, {0,1,4,5}, {0,2,4,6}, {1,2,5,6}? Wait check pair counts!
//   Even cleaner: Hadamard / Affine planes in AG(2, 3) wait AG(3,2) has 14 planes (7 parallel pairs).
//   Pick 4 edges from parity:
//     E0 = {0,1,2,3}, E1 = {0,1,4,5}, E2 = {0,1,6,7} -> no, pair (0,1) repeats!
//   Classic exact 8-item even-vs-odd parity construction (from combinatorics):
//     Identify 8 items as {0,1}^3! For 4 linear forms?
//     Actually check: take ALL 4 pairs of complementary 4-subsets of {0..7}:
//       Even parity family E: 4 edges of weight 1 with popcnt(i)&1 == 0 vs 1?
//     Wait: exact 8-item even/odd parity workload (4 size-4 requests each):
//       Items 0..7 partitioned into 4 pairs: P0={0,1}, P1={2,3}, P2={4,5}, P3={6,7}.
//       Even-parity selections (pick 0 from 4 pairs, or 1 from each pair with even sum of local bits!):
//       Wait: picking 1 bit from each of 4 pairs gives 2^4 = 16 subsets: 8 even, 8 odd!
//       Take 4 pairwise-complement-free even selections (or all 8!) — let's check pair marginals in Python right after writing,
//       OR construct exact 4 even-weight + 4 odd-weight Hamming[8,4] codewords!
//       Wait: Extended Hamming [8,4] has 16 codewords: 1 weight-0, 14 weight-4, 1 weight-8.
//       Even family = 4 disjoint-balanced? Let's test in build/oracle — actually exact 4-query family:
//         E_even: {0,1,2,3}, {0,1,4,5}, {0,2,4,6}, {0,3,5,6} (4 queries containing 0 — wait 0 has degree 4!)
//       Even better: in AG(3,2), each of the 4-element subsets of EVEN parity XOR (x0^x1^x2 = 0) -> {0,3,5,6}!
//       If we define the 8-item parity family as the 8 EVEN-parity vs 8 ODD-parity subsets of selecting 1 item per pair
//       (a in {0,1}, b in {2,3}, c in {4,5}, d in {6,7}):
//         - ALL 8 items have degree 4 in both Even (8 edges) and Odd (8 edges)!
//         - Every cross-pair (e.g. a, b) appears in 2 Even edges AND 2 Odd edges (IDENTICAL pair marginals!)!
//         - Wait: with 8 edges (or 4 non-complementary pairs? No, 8 edges), any 4+4 partition matching an even edge
//           splits EVERY odd edge? Wait: check with 35 partitions in Python right now — NEVER guess combinatorics!

PARITY_EVEN_8 := [8]u8{
	// (0/1, 2/3, 4/5, 6/7) with even number of odd-indexed choices:
	(1<<0)|(1<<2)|(1<<4)|(1<<6), // 0,0,0,0 (0 ones)
	(1<<0)|(1<<2)|(1<<5)|(1<<7), // 0,0,1,1 (2 ones)
	(1<<0)|(1<<3)|(1<<4)|(1<<7), // 0,1,0,1 (2 ones)
	(1<<0)|(1<<3)|(1<<5)|(1<<6), // 0,1,1,0 (2 ones)
	(1<<1)|(1<<2)|(1<<4)|(1<<7), // 1,0,0,1 (2 ones)
	(1<<1)|(1<<2)|(1<<5)|(1<<6), // 1,0,1,0 (2 ones)
	(1<<1)|(1<<3)|(1<<4)|(1<<6), // 1,1,0,0 (2 ones)
	(1<<1)|(1<<3)|(1<<5)|(1<<7), // 1,1,1,1 (4 ones)
}

PARITY_ODD_8 := [8]u8{
	(1<<0)|(1<<2)|(1<<4)|(1<<7), // 0,0,0,1
	(1<<0)|(1<<2)|(1<<5)|(1<<6), // 0,0,1,0
	(1<<0)|(1<<3)|(1<<4)|(1<<6), // 0,1,0,0
	(1<<0)|(1<<3)|(1<<5)|(1<<7), // 0,1,1,1
	(1<<1)|(1<<2)|(1<<4)|(1<<6), // 1,0,0,0
	(1<<1)|(1<<2)|(1<<5)|(1<<7), // 1,0,1,1
	(1<<1)|(1<<3)|(1<<4)|(1<<7), // 1,1,0,1
	(1<<1)|(1<<3)|(1<<5)|(1<<6), // 1,1,1,0
}

// Compute exact hyperedge page touches for a partition mask p_mask (popcnt == 4; 0-bits -> page 0, 1-bits -> page 1).
partition_touches_b4 :: proc "contextless" (edges: []u8, p_mask: u8) -> int {
	tot := 0
	for e in edges {
		in_p1 := (e & p_mask) != 0
		in_p0 := (e & ~p_mask) != 0
		if in_p0 { tot += 1 }
		if in_p1 { tot += 1 }
	}
	return tot
}

// Hillclimb Expansion: multiscale B_4 (2 pages of 4) + B_2 (4 sub-pages of 2) objective.
// Returns (b4_touches, b2_touches, merkle_sib_bytes_b2) for placement perm[0..7] -> slot.
multiscale_eval_placement :: proc "contextless" (edges: []u8, perm: [8]u8) -> (b4_touches, b2_touches, sib_bytes_b2: int) {
	// perm[slot] = entity_id, so invert to slot_of[entity_id].
	slot_of: [8]u8
	for s := 0; s < 8; s += 1 {
		slot_of[perm[s]] = u8(s)
	}
	for e in edges {
		p4_mask := u8(0)
		p2_mask := u8(0)
		for id := u8(0); id < 8; id += 1 {
			if (e & (u8(1) << id)) != 0 {
				sl := slot_of[id]
				p4_mask |= u8(1) << (sl / 4) // 2 pages of 4
				p2_mask |= u8(1) << (sl / 2) // 4 pages of 2
			}
		}
		b4_touches += popcnt8(p4_mask)
		k := popcnt8(p2_mask)
		b2_touches += k
		// Exact Merkle occupancy for height h=2 (4 leaves): p = 2 + a_1 - k, where a_1 = active level-1 nodes!
		a1 := 0
		if (p2_mask & 0b0011) != 0 { a1 += 1 }
		if (p2_mask & 0b1100) != 0 { a1 += 1 }
		sib_bytes_b2 += (2 + a1 - k) * DIGEST_LEN
	}
	return b4_touches, b2_touches, sib_bytes_b2
}

// Strict-improving pairwise swap optimizer over BOTH B_4 and B_2 (ties broken by Merkle sibling bytes).
// Preserves canonical Entity_ID sovereignty: only perm[slot] changes, never entity IDs!
hyperedge_local_swap_optimize :: proc "contextless" (edges: []u8, init_perm: [8]u8) -> (best_perm: [8]u8, b4_t, b2_t, sib_b: int, swaps: int) {
	cur := init_perm
	cb4, cb2, csib := multiscale_eval_placement(edges, cur)
	// Cost tuple: prioritize B_4 page touches, then B_2 page touches, then Merkle sibling bytes.
	improved := true
	for improved {
		improved = false
		for i := 0; i < 8; i += 1 {
			for j := i + 1; j < 8; j += 1 {
				cand := cur
				cand[i], cand[j] = cand[j], cand[i]
				nb4, nb2, nsib := multiscale_eval_placement(edges, cand)
				better := (nb4 < cb4) || (nb4 == cb4 && nb2 < cb2) || (nb4 == cb4 && nb2 == cb2 && nsib < csib)
				if better {
					cur = cand
					cb4, cb2, csib = nb4, nb2, nsib
					swaps += 1
					improved = true
				}
			}
		}
	}
	return cur, cb4, cb2, csib, swaps
}

// Verify single & pair marginals of PARITY_EVEN_8 vs PARITY_ODD_8 are 100% identical!
parity_marginals_identical :: proc "contextless" () -> bool {
	for i := u8(0); i < 8; i += 1 {
		ce, co := 0, 0
		for e in PARITY_EVEN_8 { if (e & (1 << i)) != 0 { ce += 1 } }
		for e in PARITY_ODD_8  { if (e & (1 << i)) != 0 { co += 1 } }
		if ce != co { return false }
		for j := i + 1; j < 8; j += 1 {
			pe, po := 0, 0
			pair := u8((1 << i) | (1 << j))
			for e in PARITY_EVEN_8 { if (e & pair) == pair { pe += 1 } }
			for e in PARITY_ODD_8  { if (e & pair) == pair { po += 1 } }
			if pe != po { return false }
		}
	}
	return true
}

// Enumerate all 35 balanced 4+4 partitions (fixing item 0 in page 0 to eliminate complement duplicates).
parity_count_common_optima :: proc "contextless" () -> (part_count, opt_even, opt_odd, common_optima: int) {
	opt_even = 1000
	opt_odd = 1000
	parts: [35]u8
	idx := 0
	for m := 0; m < 256; m += 1 {
		um := u8(m)
		if (um & 1) != 0 { continue } // fix item 0 in page 0
		if popcnt8(um) != 4 { continue }
		parts[idx] = um
		idx += 1
		te := partition_touches_b4(PARITY_EVEN_8[:], um)
		to := partition_touches_b4(PARITY_ODD_8[:], um)
		if te < opt_even { opt_even = te }
		if to < opt_odd  { opt_odd = to }
	}
	for i := 0; i < idx; i += 1 {
		te := partition_touches_b4(PARITY_EVEN_8[:], parts[i])
		to := partition_touches_b4(PARITY_ODD_8[:], parts[i])
		if te == opt_even && to == opt_odd {
			common_optima += 1
		}
	}
	return idx, opt_even, opt_odd, common_optima
}
