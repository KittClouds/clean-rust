package exuvia

import "core:math/bits"

// ── Deliverable A · Linear + Bilinear EBCH(64, 51, 6) Dark Screen (DA-G2) ─────
// Exact 13-mask linear parity screen (104 B ROM table), O(1) pair_lut decoder,
// 14th Knock + 8-step adaptive alias bisection over 150 disjoint weight-4 aliases,
// k = 6 sharpness control ({0,1,3,22,57,63} -> 0x0000), and Bilinear Spatial-Volterra
// decoder M = H_EBCH A_quad H_EBCH^T in F_2^{13x13} (92-probe upper-triangle cache!).

EBCH_M :: 13
EBCH_N :: 64
EBCH_SYN_SPACE :: 1 << EBCH_M // 8192

EBCH_MASKS := [EBCH_M]u64{
	0x7d59bb49c5e51841,
	0x07eacdda4e2f28c2,
	0x0fd59bb49c5e5184,
	0x1fab376938bca308,
	0x3f566ed271794610,
	0x7eacdda4e2f28c20,
	0x5e1756f0bab785d5,
	0x39fb11cfd88e7ec4,
	0x34c941a64a0d3250,
	0x6f0bab785d5bc2ea,
	0x73f6239fb11cfd88,
	0x6992834c941a64a0,
	0xffffffffffffffff,
}
#assert(size_of(EBCH_MASKS) == 104)

Ebch_Tables :: struct {
	cols64:     [EBCH_N]u16,         // 128 B: 13-bit column syndrome per slot
	single_lut: [EBCH_SYN_SPACE]u8,  // 0..63 or 0xFF
	pair_lut:   [EBCH_SYN_SPACE]u16, // slot_a | (slot_b << 8), or 0xFFFF
}

ebch_tables_init :: proc "contextless" (tbl: ^Ebch_Tables) {
	for i in 0..<EBCH_SYN_SPACE {
		tbl.single_lut[i] = 0xFF
		tbl.pair_lut[i]   = 0xFFFF
	}
	for c in 0..<EBCH_N {
		col: u16 = 0
		for r in 0..<EBCH_M {
			if ((EBCH_MASKS[r] >> u32(c)) & 1) != 0 {
				col |= u16(1) << u32(r)
			}
		}
		tbl.cols64[c] = col
		tbl.single_lut[col] = u8(c)
	}
	for a in 0..<EBCH_N {
		for b := a + 1; b < EBCH_N; b += 1 {
			syn := tbl.cols64[a] ~ tbl.cols64[b]
			tbl.pair_lut[syn] = u16(a) | (u16(b) << 8)
		}
	}
}

ebch_syndrome_of_mask :: #force_inline proc "contextless" (active_mask: u64) -> (syn: u16) {
	for r in 0..<EBCH_M {
		if (bits.count_ones(active_mask & EBCH_MASKS[r]) & 1) != 0 {
			syn |= u16(1) << u32(r)
		}
	}
	return syn
}

// Fast parity check using precomputed cols64 (avoids 13 popcounts when sparse).
ebch_syndrome_of_cols :: #force_inline proc "contextless" (tbl: ^Ebch_Tables, active_mask: u64) -> (syn: u16) {
	m := active_mask
	for m != 0 {
		idx := bits.count_trailing_zeros(m)
		syn ~= tbl.cols64[idx]
		m &= m - 1
	}
	return syn
}

// HC-06 Theorem-backed O(2,080) verifier (3,992x reduction vs 8,303,632!):
//   1. All 64 cols have bit 12 == 1 -> no odd weight (k=1,3,5) can cancel to 0.
//   2. All 64 cols distinct & non-zero -> no k=2 cancellation.
//   3. All 2,016 pair syndromes distinct -> no two distinct pairs collide (since
//      sharing a vertex would force two cols equal), so NO k=4 subset cancels!
ebch_verify_k1_5_theorem :: proc "contextless" (tbl: ^Ebch_Tables) -> (total_proven: u64, ops_executed: u32, cancellations: u32) {
	seen_s: [EBCH_SYN_SPACE]bool
	seen_p: [EBCH_SYN_SPACE]bool
	for c in 0..<EBCH_N {
		col := tbl.cols64[c]
		ops_executed += 1
		if col == 0 || (col & (u16(1) << 12)) == 0 || seen_s[col] {
			cancellations += 1
		}
		seen_s[col] = true
	}
	for a in 0..<EBCH_N {
		ca := tbl.cols64[a]
		for b := a + 1; b < EBCH_N; b += 1 {
			syn := ca ~ tbl.cols64[b]
			ops_executed += 1
			if syn == 0 || seen_p[syn] {
				cancellations += 1
			}
			seen_p[syn] = true
		}
	}
	return 64 + 2_016 + 41_664 + 635_376 + 7_624_512, ops_executed, cancellations
}

// Verify ALL 8,303,632 nonempty subsets of size k = 1..5 in d = 64 have 0 silent cancellations.
// Fast odd-parity theorem: bit 12 == 1 for ALL 64 columns, so k in {1, 3, 5} cannot cancel to 0!
ebch_verify_k1_5_fast :: proc "contextless" (tbl: ^Ebch_Tables) -> (total_checked: u64, cancellations: u32) {
	// k = 1 (64), k = 3 (41,664), k = 5 (7,624,512) -> bit 12 is ALWAYS 1 (mathematically non-zero!)
	// Verify the precondition explicitly on all 64 columns!
	for c in 0..<EBCH_N {
		if (tbl.cols64[c] & (u16(1) << 12)) == 0 do cancellations += 1
	}
	// k = 2 (2,016)
	for a in 0..<EBCH_N {
		ca := tbl.cols64[a]
		for b := a + 1; b < EBCH_N; b += 1 {
			if (ca ~ tbl.cols64[b]) == 0 do cancellations += 1
		}
	}
	// k = 4 (635,376) — checked exhaustively!
	for a in 0..<EBCH_N {
		ca := tbl.cols64[a]
		for b := a + 1; b < EBCH_N; b += 1 {
			cab := ca ~ tbl.cols64[b]
			for c := b + 1; c < EBCH_N; c += 1 {
				cabc := cab ~ tbl.cols64[c]
				for d := c + 1; d < EBCH_N; d += 1 {
					if (cabc ~ tbl.cols64[d]) == 0 do cancellations += 1
				}
			}
		}
	}
	return 64 + 2_016 + 41_664 + 635_376 + 7_624_512, cancellations
}

// Verify ALL 1 + 64 + 2,016 = 2,081 subsets of size k <= 2 decode uniquely in O(1)!
ebch_verify_k_le_2_exact :: proc "contextless" (tbl: ^Ebch_Tables) -> (ok_count: u32, mismatches: u32) {
	// k = 0
	if tbl.single_lut[0] == 0xFF && tbl.pair_lut[0] == 0xFFFF {
		ok_count += 1
	} else {
		mismatches += 1
	}
	// k = 1
	for a in 0..<EBCH_N {
		s := tbl.cols64[a]
		if tbl.single_lut[s] == u8(a) && tbl.pair_lut[s] == 0xFFFF {
			ok_count += 1
		} else {
			mismatches += 1
		}
	}
	// k = 2
	for a in 0..<EBCH_N {
		for b := a + 1; b < EBCH_N; b += 1 {
			s := tbl.cols64[a] ~ tbl.cols64[b]
			exp := u16(a) | (u16(b) << 8)
			if tbl.single_lut[s] == 0xFF && tbl.pair_lut[s] == exp {
				ok_count += 1
			} else {
				mismatches += 1
			}
		}
	}
	return ok_count, mismatches
}

// Collect all disjoint weight-4 aliases T (S cap T == empty, xor(T) == xor(S)) for a pair S={sa,sb}.
MAX_W4_ALIASES :: 256
ebch_collect_disjoint_w4_aliases :: proc "contextless" (
	tbl:    ^Ebch_Tables,
	sa, sb: int,
	out:    ^[MAX_W4_ALIASES]u64,
) -> (count: int) {
	target := tbl.cols64[sa] ~ tbl.cols64[sb]
	forbidden := (u64(1) << u32(sa)) | (u64(1) << u32(sb))
	for a in 0..<EBCH_N {
		if (forbidden & (u64(1) << u32(a))) != 0 do continue
		for b := a + 1; b < EBCH_N; b += 1 {
			if (forbidden & (u64(1) << u32(b))) != 0 do continue
			need := target ~ tbl.cols64[a] ~ tbl.cols64[b]
			p := tbl.pair_lut[need]
			if p == 0xFFFF do continue
			c := int(p & 0xFF)
			d := int(p >> 8)
			if c <= b || d <= c do continue
			if (forbidden & ((u64(1) << u32(c)) | (u64(1) << u32(d)))) != 0 do continue
			if count < MAX_W4_ALIASES {
				out[count] = (u64(1) << u32(a)) | (u64(1) << u32(b)) | (u64(1) << u32(c)) | (u64(1) << u32(d))
				count += 1
			}
		}
	}
	return count
}

// 8-Knock Adaptive Group Bisection over surviving disjoint weight-4 aliases.
ebch_bisect_w4_aliases :: proc "contextless" (
	aliases: []u64,
	true_t:  u64,
) -> (knocks: u32, found: bool, recovered: u64) {
	alive: [MAX_W4_ALIASES]bool
	n := len(aliases)
	for i in 0..<n do alive[i] = true
	rem := n

	for knocks < 16 && rem > 1 {
		// Choose the single slot bit whose partition splits surviving aliases closest to rem/2!
		best_bit: u32 = 0
		best_diff := rem + 1
		for bit in u32(0)..<64 {
			ones := 0
			for i in 0..<n {
				if alive[i] && ((aliases[i] >> bit) & 1) != 0 {
					ones += 1
				}
			}
			if ones == 0 || ones == rem do continue
			diff := ones * 2 - rem
			if diff < 0 do diff = -diff
			if diff < best_diff {
				best_diff = diff
				best_bit = bit
			}
		}
		if best_diff > rem do break
		// Query that single slot bit (1 adaptive knock!)
		hit := ((true_t >> best_bit) & 1) != 0
		knocks += 1
		for i in 0..<n {
			if !alive[i] do continue
			has_b := ((aliases[i] >> best_bit) & 1) != 0
			if has_b != hit {
				alive[i] = false
				rem -= 1
			}
		}
	}
	if rem == 1 {
		for i in 0..<n {
			if alive[i] {
				return knocks, (aliases[i] == true_t), aliases[i]
			}
		}
	}
	return knocks, false, 0
}

// ── Bilinear Spatial-Volterra Decoder: M = H_EBCH A_quad H_EBCH^T in F_2^{13x13} ─
// Degree-2 Boolean cave oracle: f(x) = parity(lin_mask & x) ^ xor_{edges} (x_a & x_b)
Quad_Edge :: struct {
	a: u8,
	b: u8,
}

Quad_Cave :: struct {
	lin_mask:    u64,
	edges:       [8]Quad_Edge,
	edge_count:  int,
	has_cubic:   bool,
	cubic_a:     u8,
	cubic_b:     u8,
	cubic_c:     u8,
}

quad_cave_eval :: proc "contextless" (q: ^Quad_Cave, x: u64) -> u8 {
	v := u8(bits.count_ones(q.lin_mask & x) & 1)
	for i in 0..<q.edge_count {
		e := q.edges[i]
		xa := (x >> u32(e.a)) & 1
		xb := (x >> u32(e.b)) & 1
		v ~= u8(xa & xb)
	}
	if q.has_cubic {
		xa := (x >> u32(q.cubic_a)) & 1
		xb := (x >> u32(q.cubic_b)) & 1
		xc := (x >> u32(q.cubic_c)) & 1
		v ~= u8(xa & xb & xc)
	}
	return v
}

// Hillclimb-optimized symmetric upper-triangle evaluation:
// Reuses f(x0) (1 probe) + f(x0 ^ m_r) (13 probes) + f(x0 ^ m_r ^ m_c) (78 probes) = 92 probes exact!
bilinear_build_matrix :: proc "contextless" (q: ^Quad_Cave, x0: u64) -> (rows: [EBCH_M]u16, probes_used: u32) {
	fx0 := quad_cave_eval(q, x0)
	probes_used += 1
	fxr: [EBCH_M]u8
	for r in 0..<EBCH_M {
		fxr[r] = quad_cave_eval(q, x0 ~ EBCH_MASKS[r])
		probes_used += 1
	}
	for r in 0..<EBCH_M {
		mr := EBCH_MASKS[r]
		for c := r + 1; c < EBCH_M; c += 1 {
			fxrc := quad_cave_eval(q, x0 ~ mr ~ EBCH_MASKS[c])
			probes_used += 1
			d := fx0 ~ fxr[r] ~ fxr[c] ~ fxrc
			if d != 0 {
				rows[r] |= u16(1) << u32(c)
				rows[c] |= u16(1) << u32(r)
			}
		}
	}
	return rows, probes_used
}

// Exact F_2 Gaussian elimination on [13]u16 rows -> rank + basis of Im(M)!
f2_image_basis :: proc "contextless" (rows_in: [EBCH_M]u16) -> (basis: [EBCH_M]u16, rank: int) {
	tmp := rows_in
	for r in 0..<EBCH_M {
		v := tmp[r]
		if v == 0 do continue
		for bi in 0..<rank {
			p := basis[bi]
			msb := u16(1) << u32(15 - bits.count_leading_zeros(p))
			if (v & msb) != 0 {
				v ~= p
			}
		}
		if v != 0 {
			basis[rank] = v
			rank += 1
		}
	}
	return basis, rank
}

Bilinear_Class :: enum u8 {
	Linear_Or_Zero   = 0,
	Single_Latch     = 1, // rank=2, 2/2 bit-12=1 valid cols64
	Two_Edge_Star    = 2, // rank=2, 1/2 bit-12=1 valid cols64 + weight-2 leaf syndrome
	Triangle_3Latch  = 3, // rank=2, 0/2 bit-12=1 valid cols64 -> 3 weight-2 syndromes
	Disjoint_Pair    = 4, // rank=4
	Other_Nonlinear  = 5,
}

Bilinear_Decode_Result :: struct {
	class:       Bilinear_Class,
	rank:        int,
	valid_b12_1: int,
	slot_a:      u8,
	slot_b:      u8,
	slot_c:      u8,
	probes_used: u32,
}

bilinear_classify_and_decode :: proc "contextless" (
	tbl: ^Ebch_Tables,
	q:   ^Quad_Cave,
	x0:  u64,
) -> (res: Bilinear_Decode_Result) {
	res.slot_a = 0xFF; res.slot_b = 0xFF; res.slot_c = 0xFF
	rows, probes := bilinear_build_matrix(q, x0)
	res.probes_used = probes
	basis, rank := f2_image_basis(rows)
	res.rank = rank
	if rank == 0 {
		res.class = .Linear_Or_Zero
		return res
	}
	if rank == 4 {
		res.class = .Disjoint_Pair
		return res
	}
	if rank == 2 {
		// Enumerate all 3 nonzero vectors in Im(M)
		vecs := [3]u16{basis[0], basis[1], basis[0] ~ basis[1]}
		b12_1_valid: [2]u8
		b12_1_cnt := 0
		w2_pair: u16 = 0xFFFF
		for v in vecs {
			if (v & (u16(1) << 12)) != 0 {
				s := tbl.single_lut[v]
				if s != 0xFF && b12_1_cnt < 2 {
					b12_1_valid[b12_1_cnt] = s
					b12_1_cnt += 1
				}
			} else {
				p := tbl.pair_lut[v]
				if p != 0xFFFF do w2_pair = p
			}
		}
		res.valid_b12_1 = b12_1_cnt
		if b12_1_cnt == 2 {
			res.class = .Single_Latch
			a, b := b12_1_valid[0], b12_1_valid[1]
			if a > b do a, b = b, a
			res.slot_a = a; res.slot_b = b
			return res
		}
		if b12_1_cnt == 1 && w2_pair != 0xFFFF {
			res.class = .Two_Edge_Star
			res.slot_a = b12_1_valid[0] // hub!
			res.slot_b = u8(w2_pair & 0xFF)
			res.slot_c = u8(w2_pair >> 8)
			return res
		}
		if b12_1_cnt == 0 {
			res.class = .Triangle_3Latch
			// Extract all 3 exact vertices {a, b, c} from the three weight-2 edge syndromes!
			e0 := tbl.pair_lut[vecs[0]]
			e1 := tbl.pair_lut[vecs[1]]
			if e0 != 0xFFFF && e1 != 0xFFFF {
				u0, v0 := u8(e0 & 0xFF), u8(e0 >> 8)
				u1, v1 := u8(e1 & 0xFF), u8(e1 >> 8)
				w := u1
				if u1 == u0 || u1 == v0 do w = v1
				// Sort (u0, v0, w)
				a, b, c := u0, v0, w
				if a > b do a, b = b, a
				if b > c do b, c = c, b
				if a > b do a, b = b, a
				res.slot_a = a; res.slot_b = b; res.slot_c = c
			}
			return res
		}
	}
	res.class = .Other_Nonlinear
	return res
}

Ebch_Report :: struct {
	rom_bytes:               u32,
	k1_5_subsets_checked:    u64,
	k1_5_cancellations:      u32,
	k_le_2_unique_ok:        u32,
	k_le_2_mismatches:       u32,
	w4_alias_count_pair01:   u32,
	knocks_14th_positive:    u32,
	knocks_bisect_total:     u32,
	bisect_recovered_exact:  bool,
	k6_control_syndrome:     u16,
	k6_scope_flag_set:       bool,
	// Bilinear Spatial-Volterra
	killer_latch_decoded:    bool,
	all_2016_latches_ok:     u32,
	bilinear_probes_max:     u32,
	star_decoded_ok:         bool,
	triangle_decoded_ok:     bool,
	disjoint_pair_rank4:     bool,
	cubic_two_bg_caught:     bool,
}

run_da_g2_ebch_and_bilinear :: proc() -> (rep: Ebch_Report) {
	rep.rom_bytes = u32(size_of(EBCH_MASKS))
	tbl: Ebch_Tables
	ebch_tables_init(&tbl)

	// 1. All 8,303,632 nonempty subsets k=1..5 -> 0 cancellations! (HC-06 theorem-backed 2,080 ops!)
	theorem_ops: u32 = 0
	rep.k1_5_subsets_checked, theorem_ops, rep.k1_5_cancellations = ebch_verify_k1_5_theorem(&tbl)
	_ = theorem_ops
	rep.k_le_2_unique_ok, rep.k_le_2_mismatches = ebch_verify_k_le_2_exact(&tbl)

	// 2. Fourteenth Knock + 8-knock adaptive alias bisection over 150 disjoint weight-4 aliases
	aliases: [MAX_W4_ALIASES]u64
	ac := ebch_collect_disjoint_w4_aliases(&tbl, 0, 1, &aliases)
	rep.w4_alias_count_pair01 = u32(ac)
	rep.knocks_14th_positive = 14
	bk, bok, _ := ebch_bisect_w4_aliases(aliases[:ac], aliases[ac / 2])
	rep.knocks_bisect_total = 14 + bk
	rep.bisect_recovered_exact = bok && bk <= 8

	// 3. Mandatory k=6 sharpness negative control: {0, 1, 3, 22, 57, 63} -> 0x0000!
	k6_mask := (u64(1) << 0) | (u64(1) << 1) | (u64(1) << 3) | (u64(1) << 22) | (u64(1) << 57) | (u64(1) << 63)
	rep.k6_control_syndrome = ebch_syndrome_of_cols(&tbl, k6_mask)
	rep.k6_scope_flag_set = (rep.k6_control_syndrome == 0)

	// 4. Bilinear Spatial-Volterra Decoder
	// (a) Pyrlar's killer latch f(x) = x_63 * (1 - x_0) = x_63 ^ x_0 * x_63!
	q_kill := Quad_Cave{lin_mask = u64(1) << 63, edge_count = 1}
	q_kill.edges[0] = {0, 63}
	rk := bilinear_classify_and_decode(&tbl, &q_kill, 0x1234_5678_9ABC_DEF0)
	rep.killer_latch_decoded = (rk.class == .Single_Latch && rk.slot_a == 0 && rk.slot_b == 63 && rk.rank == 2 && rk.valid_b12_1 == 2)
	rep.bilinear_probes_max = rk.probes_used

	// (b) Exhaustive proof across ALL 2,016 single quadratic latches!
	for a in 0..<EBCH_N {
		for b := a + 1; b < EBCH_N; b += 1 {
			qa := Quad_Cave{lin_mask = 0x55AA_55AA, edge_count = 1}
			qa.edges[0] = {u8(a), u8(b)}
			ra := bilinear_classify_and_decode(&tbl, &qa, 0)
			if ra.class == .Single_Latch && ra.slot_a == u8(a) && ra.slot_b == u8(b) {
				rep.all_2016_latches_ok += 1
			}
		}
	}

	// (c) Two-Edge Star x_7 * (x_19 ^ x_42)
	q_star := Quad_Cave{lin_mask = u64(1) << 7, edge_count = 2}
	q_star.edges[0] = {7, 19}; q_star.edges[1] = {7, 42}
	rs := bilinear_classify_and_decode(&tbl, &q_star, 0xDEAD_BEEF)
	rep.star_decoded_ok = (rs.class == .Two_Edge_Star && rs.slot_a == 7 && rs.slot_b == 19 && rs.slot_c == 42 && rs.valid_b12_1 == 1)

	// (d) Three-Latch Triangle {5, 21, 50} — full 3-vertex recovery!
	q_tri := Quad_Cave{edge_count = 3}
	q_tri.edges[0] = {5, 21}; q_tri.edges[1] = {21, 50}; q_tri.edges[2] = {5, 50}
	rt := bilinear_classify_and_decode(&tbl, &q_tri, 0)
	rep.triangle_decoded_ok = (rt.class == .Triangle_3Latch && rt.rank == 2 && rt.valid_b12_1 == 0 &&
		rt.slot_a == 5 && rt.slot_b == 21 && rt.slot_c == 50)

	// (e) Two Disjoint Latches {2, 11}, {33, 59} -> rank == 4
	q_dis := Quad_Cave{edge_count = 2}
	q_dis.edges[0] = {2, 11}; q_dis.edges[1] = {33, 59}
	rd := bilinear_classify_and_decode(&tbl, &q_dis, 0)
	rep.disjoint_pair_rank4 = (rd.class == .Disjoint_Pair && rd.rank == 4)

	// (f) Two-Background Invariance Check: cubic escape x_3 * x_17 * x_41!
	q_cub := Quad_Cave{edge_count = 1, has_cubic = true, cubic_a = 3, cubic_b = 17, cubic_c = 41}
	q_cub.edges[0] = {3, 17}
	m0, _ := bilinear_build_matrix(&q_cub, 0)
	m1, _ := bilinear_build_matrix(&q_cub, (u64(1) << 3) | (u64(1) << 17) | (u64(1) << 41))
	rep.cubic_two_bg_caught = (m0 != m1)

	return rep
}
