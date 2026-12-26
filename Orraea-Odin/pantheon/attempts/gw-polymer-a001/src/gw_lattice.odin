package pantheon_gw_polymer

// ============================================================================
// Topology 2: Projective Fano PG(2,2) & Schonheim-Steiner Spatial Lattices
// Exact 24-bit leaf extraction via frozen gw.GW_BoolTensor12 + apex gw.GW_SupportLut6.
// Zero hidden intermediate labels, zero binary-real, zero division or remainder.
// ============================================================================

import "core:math/bits"
import gw "../../../../glasswing-tempest-a002/src"

// Exact Schonheim-optimal 11-tile 24-bit covering of 8 bytes (64 bits -> 2,016 pairs)
STEINER_11_BLOCKS := [11][3]u8{
	{0, 1, 3}, {1, 2, 4}, {2, 3, 5}, {3, 4, 6}, {4, 5, 0}, {5, 6, 1}, {6, 0, 2},
	{7, 0, 1}, {7, 2, 3}, {7, 4, 5}, {7, 6, 0},
}

// Exact Fano Plane PG(2,2) 7-tile covering of 7 bytes (56 bits -> 1,540 pairs)
FANO_7_BLOCKS := [7][3]u8{
	{0, 1, 3}, {1, 2, 4}, {2, 3, 5}, {3, 4, 6}, {4, 5, 0}, {5, 6, 1}, {6, 0, 2},
}

// Naive 3-leaf pyramid covering of 7 bytes (56 bits -> 708 / 1,540 = 46.0% pairs)
PYRAMID_3_BLOCKS := [3][3]u8{
	{0, 1, 2}, {3, 4, 5}, {6, 0, 1},
}

Gw_Fano_Lattice :: struct {
	leaves:       [7]gw.GW_BoolTensor12,
	pair_wires:   [7][2][2]u8, // local bit pair (a, b) in 0..23 for top-2 C2 wires per leaf
	pair_scores:  [7][2]i32,
	apex_m1:      [gw.GW_D]i32,
	apex_bt12:    gw.GW_BoolTensor12,
	apex_lut:     gw.GW_SupportLut6,
	n_leaves:     u8,
	wires_per_lf: u8,
}

gwp_count_pairs_bytes :: proc "contextless" (n_bytes: int, blocks: [][3]u8) -> (covered, total: u32) {
	n_bits := n_bytes * 8
	adj: [64]u64
	for blk in blocks {
		for a_i in 0 ..< 3 {
			ba := int(blk[a_i]) * 8
			for b_i in 0 ..< 3 {
				bb := int(blk[b_i]) * 8
				for oa in 0 ..< 8 {
					ua := ba + oa
					for ob in 0 ..< 8 {
						ub := bb + ob
						if ua != ub {
							adj[ua] |= u64(1) << uint(ub)
						}
					}
				}
			}
		}
	}
	sum: u64 = 0
	for u in 0 ..< n_bits {
		sum += u64(bits.count_ones(adj[u]))
	}
	covered = u32(sum >> 1)
	total = u32((n_bits * (n_bits - 1)) >> 1)
	return covered, total
}

gwp_cov_octant_2x2x2 :: proc "contextless" () -> (covered, total: u32) {
	// 8 disjoint 8-bit octants: 8 * C(8,2) = 8 * 28 = 224 / 2,016
	adj: [64]u64
	for g in 0 ..< 8 {
		base := g * 8
		for oa in 0 ..< 8 {
			for ob in 0 ..< 8 {
				if oa != ob { adj[base + oa] |= u64(1) << uint(base + ob) }
			}
		}
	}
	sum: u64 = 0
	for u in 0 ..< 64 { sum += u64(bits.count_ones(adj[u])) }
	return u32(sum >> 1), 2016
}

gwp_cov_axis_slice_4x4x4 :: proc "contextless" () -> (covered, total: u32) {
	// 4x4x4 cube (64 bits): 12 x 16-bit axis slices (4 XY + 4 XZ + 4 YZ) -> 1,152 / 2,016
	adj: [64]u64
	for z in 0 ..< 4 {
		for y in 0 ..< 4 {
			for x in 0 ..< 4 {
				u := x | (y << 2) | (z << 4)
				for k in 0 ..< 4 {
					for j in 0 ..< 4 {
						v_xy := j | (k << 2) | (z << 4)
						v_xz := j | (y << 2) | (k << 4)
						v_yz := x | (j << 2) | (k << 4)
						if v_xy != u { adj[u] |= u64(1) << uint(v_xy) }
						if v_xz != u { adj[u] |= u64(1) << uint(v_xz) }
						if v_yz != u { adj[u] |= u64(1) << uint(v_yz) }
					}
				}
			}
		}
	}
	sum: u64 = 0
	for u in 0 ..< 64 { sum += u64(bits.count_ones(adj[u])) }
	return u32(sum >> 1), 2016
}

gwp_cov_steiner11 :: proc "contextless" () -> (covered, total: u32) {
	blks := STEINER_11_BLOCKS
	return gwp_count_pairs_bytes(8, blks[:])
}

gwp_cov_fano7 :: proc "contextless" () -> (covered, total: u32) {
	blks := FANO_7_BLOCKS
	return gwp_count_pairs_bytes(7, blks[:])
}

gwp_cov_pyramid3 :: proc "contextless" () -> (covered, total: u32) {
	blks := PYRAMID_3_BLOCKS
	return gwp_count_pairs_bytes(7, blks[:])
}

gwp_pack_3bytes :: #force_inline proc "contextless" (x64: u64, blk: [3]u8) -> u32 {
	b0 := u32((x64 >> uint(blk[0] * 8)) & 0xFF)
	b1 := u32((x64 >> uint(blk[1] * 8)) & 0xFF)
	b2 := u32((x64 >> uint(blk[2] * 8)) & 0xFF)
	return b0 | (b1 << 8) | (b2 << 16)
}

gwp_extract_top2_c2_pairs :: proc "contextless" (bt: ^gw.GW_BoolTensor12) -> (pairs: [2][2]u8, scores: [2]i32) {
	scores = {-1, -1}
	for i in 0 ..< gw.GW_D {
		for j in (i + 1) ..< gw.GW_D {
			sc := i32(gwp_iabs64(gw.gw_bt12_get_c2_off(bt, i, j)))
			if sc > scores[0] {
				scores[1] = scores[0]; pairs[1] = pairs[0]
				scores[0] = sc; pairs[0] = {u8(i), u8(j)}
			} else if sc > scores[1] {
				scores[1] = sc; pairs[1] = {u8(i), u8(j)}
			}
		}
	}
	return pairs, scores
}

gwp_leaf_wire_bus :: proc "contextless" (lat: ^Gw_Fano_Lattice, x56: u64, blks: [][3]u8) -> u32 {
	bus: u32 = 0
	w_idx: uint = 0
	nl := int(lat.n_leaves)
	nw := int(lat.wires_per_lf)
	for li in 0 ..< nl {
		xl := gwp_pack_3bytes(x56, blks[li])
		for wi in 0 ..< nw {
			pr := lat.pair_wires[li][wi]
			ba := (xl >> uint(pr[0])) & 1
			bb := (xl >> uint(pr[1])) & 1
			if w_idx < 24 {
				bus |= (ba ~ bb) << w_idx
				w_idx += 1
			}
		}
	}
	return bus
}

// Train and evaluate a 56-bit lattice (Pyramid-3, Fano-7 1-wire, or Fano-7 2-wire) with ZERO hidden intermediate labels!
gwp_run_lattice56_trial :: proc "contextless" (
	use_fano: bool,
	wires_per_leaf: int,
	is_deg4_and: bool,
	bits_target: [4]u8, // [a, b, c, d] in 0..55 (for 2-XOR uses a, b)
	seed: u64,
) -> (exact: bool, acc_pm: u32, cov_n, cov_d: u32, work: u64, aux_dig: u64) {
	lat: Gw_Fano_Lattice
	p_blks := PYRAMID_3_BLOCKS
	f_blks := FANO_7_BLOCKS
	blks: [][3]u8 = f_blks[:] if use_fano else p_blks[:]
	lat.n_leaves = u8(len(blks))
	lat.wires_per_lf = u8(wires_per_leaf)
	cov_n, cov_d = gwp_count_pairs_bytes(7, blks)

	target_fn :: #force_inline proc "contextless" (x: u64, bt: [4]u8, deg4: bool) -> int {
		a := (x >> uint(bt[0])) & 1
		b := (x >> uint(bt[1])) & 1
		if !deg4 { return 1 if (a ~ b) == 1 else -1 }
		c := (x >> uint(bt[2])) & 1
		d := (x >> uint(bt[3])) & 1
		return 1 if ((a ~ b) & (c ~ d)) == 1 else -1
	}

	// Pass 1: Train all leaves in parallel on raw 56-bit input + global target label ONLY
	TRAIN_L :: 4096
	rng1 := Gw_Rng{seed}
	for _ in 0 ..< TRAIN_L {
		x := gwp_rng_next(&rng1)
		y := target_fn(x, bits_target, is_deg4_and)
		for li in 0 ..< int(lat.n_leaves) {
			xl := gwp_pack_3bytes(x, blks[li])
			gw.gw_bt12_add(&lat.leaves[li], xl, y)
			work += 24
		}
	}
	for li in 0 ..< int(lat.n_leaves) {
		lat.pair_wires[li], lat.pair_scores[li] = gwp_extract_top2_c2_pairs(&lat.leaves[li])
		aux_dig = gwp_absorb(aux_dig, u64(lat.pair_wires[li][0][0]) | (u64(lat.pair_wires[li][0][1]) << 8) | (u64(lat.pair_scores[li][0]) << 16))
	}

	// Pass 2: Feed extracted C2 wires (7b or 14b <= 24b) into single 24-bit Apex GW_BoolTensor12 + SupportLut6
	TRAIN_A :: 2048
	rng2 := Gw_Rng{seed ~ 0xA9E1_0001}
	for _ in 0 ..< TRAIN_A {
		x := gwp_rng_next(&rng2)
		y := target_fn(x, bits_target, is_deg4_and)
		bus := gwp_leaf_wire_bus(&lat, x, blks)
		gw.gw_bt12_add(&lat.apex_bt12, bus, y)
		for i in 0 ..< gw.GW_D {
			lat.apex_m1[i] += i32(gwp_bit_pm1(bus, i) * y)
		}
		work += 24
	}
	vars: [6]u8
	bus_bits := int(lat.n_leaves) * int(lat.wires_per_lf)
	gwp_propose_support_masked(&lat.apex_bt12, bus_bits, 6, &vars)
	gw.gw_lut6_init_support(&lat.apex_lut, vars[:], 6 if bus_bits >= 6 else bus_bits)

	rng3 := Gw_Rng{seed ~ 0xA9E1_0002}
	for _ in 0 ..< 2048 {
		x := gwp_rng_next(&rng3)
		y := target_fn(x, bits_target, is_deg4_and)
		bus := gwp_leaf_wire_bus(&lat, x, blks)
		gw.gw_lut6_observe(&lat.apex_lut, bus, y)
		work += 2
	}

	// Held-out evaluation (1,024 clean draws)
	TEST_N :: 1024
	rng_t := Gw_Rng{seed ~ 0xDEAD_BEEF_56}
	ok_cnt: u64 = 0
	for _ in 0 ..< TEST_N {
		x := gwp_rng_next(&rng_t)
		y := target_fn(x, bits_target, is_deg4_and)
		bus := gwp_leaf_wire_bus(&lat, x, blks)
		pred := gw.gw_lut6_eval_pm1(&lat.apex_lut, bus)
		if pred == y { ok_cnt += 1 }
		work += u64(lat.n_leaves) + 1
	}
	acc_pm = gwp_permille(ok_cnt, TEST_N)
	exact = (ok_cnt == TEST_N)
	return exact, acc_pm, cov_n, cov_d, work, aux_dig
}

// Verify Steiner-11 solves 64-bit cross-world 2-XOR (a, b anywhere in 0..63)
gwp_run_steiner11_xor2 :: proc "contextless" (bit_a, bit_b: u8, seed: u64) -> (exact: bool, acc_pm: u32, work: u64) {
	blks := STEINER_11_BLOCKS
	leaves: [11]gw.GW_BoolTensor12
	TRAIN :: 2048
	rng := Gw_Rng{seed}
	for _ in 0 ..< TRAIN {
		x := gwp_rng_next(&rng)
		y := 1 if (((x >> uint(bit_a)) & 1) ~ ((x >> uint(bit_b)) & 1)) == 1 else -1
		for li in 0 ..< 11 {
			gw.gw_bt12_add(&leaves[li], gwp_pack_3bytes(x, blks[li]), y)
			work += 24
		}
	}
	// Select winning leaf & pair by strongest global |C2| off-diagonal score
	best_li := 0
	best_p: [2]u8
	best_sc: i32 = -1
	for li in 0 ..< 11 {
		ps, scs := gwp_extract_top2_c2_pairs(&leaves[li])
		if scs[0] > best_sc { best_sc = scs[0]; best_li = li; best_p = ps[0] }
	}
	// Evaluate winning pair on 1,024 held-out 64-bit samples
	rng_t := Gw_Rng{seed ~ 0x5711_64}
	ok_cnt: u64 = 0
	for _ in 0 ..< 1024 {
		x := gwp_rng_next(&rng_t)
		y := 1 if (((x >> uint(bit_a)) & 1) ~ ((x >> uint(bit_b)) & 1)) == 1 else -1
		xl := gwp_pack_3bytes(x, blks[best_li])
		pred := gwp_pair_bit(xl, best_p[0], best_p[1])
		// Resolve global polarity via sign of C2 coefficient
		c2v := gw.gw_bt12_get_c2_off(&leaves[best_li], int(best_p[0]), int(best_p[1]))
		if c2v < 0 { pred = -pred }
		if pred == y { ok_cnt += 1 }
	}
	return ok_cnt == 1024, gwp_permille(ok_cnt, 1024), work
}
