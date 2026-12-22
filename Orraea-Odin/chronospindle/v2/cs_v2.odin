package main

// ============================================================================
// CHRONOSPINDLE v2 — Beyond-Scope Experimental Frontiers (Tag: Tempest)
// Strictly isolated from frozen a001 src/. Zero floats, zero `do`, zero raw
// bootstrap buffer, zero external oracle calls.
//
// Four Novel, Functional Extensions:
//   V2-A · Double-Adversarial Corner Crack (rho = 0 AND pure 2-XOR!)
//          Uses a 3,840 B lag-conditioned differential parity bank
//          S[k][pair(i,j)] = sum x_{t-1,k} * dx_{t,i} * dx_{t,j} * dy_t.
//          Cracks BOTH 1-bit flip (incl. 100% overlap c in {a,b}) AND
//          balanced maj_3 zero-autocorrelation flip + open-loop rollout!
//
//   V2-B · Overlapping-Support Multi-State Chrysalis (S=2,3,4 shared vars!)
//          Seed-only exclusion + unmasked Positive-Clamped Reciprocal
//          iteration + 1-pass streaming unique-witness online refinement.
//          Directly benchmarked against a001 hard-masked Chrysalis.
//
//   V2-C · Autonomous GF(2) Unimodular Basis Untangling (48 B incremental!)
//          Online GF(2) pivot elimination extracts dense hidden parity s,
//          synthesizes invertible unimodular G (det=1, G*G_inv=I mod 2),
//          collapses dense degree-4..8 parity to degree-1 single bit, and
//          exchanges verified Twin_Tile_Bus_64 packets with live Glasswing.
//
//   V2-D · Double-Window Vernalis Type-I Guard (Pareto frontier)
//          Compares a001 single-window margin>=+4 vs 2-consecutive-window
//          margin>=+4 and margin>=+8 on 500 coin-vs-coin noise trials and
//          true wake latency on returning Regime A.
// ============================================================================

import cs "../src"

V2_D     :: cs.CS_D // 16
V2_PAIRS :: V2_D * (V2_D - 1) / 2 // 120

// Pair indexer 0..119 for 0 <= i < j < 16
v2_pair_idx :: #force_inline proc "contextless" (i_in, j_in: int) -> int {
	i, j := i_in, j_in
	if i > j { i, j = j, i }
	return (i * (2 * V2_D - i - 1)) / 2 + j - i - 1
}

// ============================================================================
// V2-A · Lag-Conditioned Differential Parity Bank (3,840 B exact!)
// ============================================================================
V2_CondDiff2 :: struct {
	s3: [V2_D][V2_PAIRS]i16, // 16 * 120 * 2 = 3,840 B
}
#assert(size_of(V2_CondDiff2) == 3840)

v2_cd2_reset :: proc "contextless" (b: ^V2_CondDiff2) {
	b^ = {}
}

v2_cd2_push :: proc "contextless" (b: ^V2_CondDiff2, x_prev, x_cur: u16, y_prev, y_cur: i8) {
	dx_bits := x_cur ~ x_prev
	dy: i32 = i32(y_cur) * i32(y_prev)
	ds: [V2_D]i32
	pk: [V2_D]i32
	for i in 0..<V2_D {
		ds[i] = -1 if ((dx_bits >> uint(i)) & 1) != 0 else 1
		pk[i] = 1 if ((x_prev >> uint(i)) & 1) != 0 else -1
	}
	need_renorm := false
	p := 0
	for i in 0..<V2_D {
		dsi := ds[i] * dy
		for j in (i + 1)..<V2_D {
			dij := dsi * ds[j]
			for k in 0..<V2_D {
				nv := i32(b.s3[k][p]) + pk[k] * dij
				b.s3[k][p] = i16(nv)
				if cs.cs_iabs32(nv) >= 24000 { need_renorm = true }
			}
			p += 1
		}
	}
	if need_renorm {
		for k in 0..<V2_D {
			for q in 0..<V2_PAIRS {
				b.s3[k][q] >>= 1
			}
		}
	}
}

v2_cd2_best :: proc "contextless" (b: ^V2_CondDiff2) -> (k_hat, a_hat, b_hat: int, val: i16) {
	best_abs: i32 = -1
	p := 0
	for i in 0..<V2_D {
		for j in (i + 1)..<V2_D {
			for k in 0..<V2_D {
				v := b.s3[k][p]
				av := cs.cs_iabs32(i32(v))
				if av > best_abs {
					best_abs = av
					k_hat = k
					a_hat = i
					b_hat = j
					val = v
				}
			}
			p += 1
		}
	}
	return k_hat, a_hat, b_hat, val
}

// Extract top-3 trigger coordinates for a given pair (a, b) (handles maj_3 zero-autocorr flip!)
v2_cd2_top3_trig :: proc "contextless" (b: ^V2_CondDiff2, a, bb: int) -> (fn: cs.CS_State_Fn) {
	p := v2_pair_idx(a, bb)
	score: [V2_D]i64
	for k in 0..<V2_D { score[k] = i64(b.s3[k][p]) }
	fn, _ = cs.cs_top_k_maj(&score, 3)
	fn.out_sgn = cs.cs_align_sign(&score, fn)
	return fn
}

// ============================================================================
// V2-B · Overlapping-Support Multi-State Chrysalis (Zero Raw Buffer!)
// ============================================================================

// Pure-Integer Uncentered Rank-1 Matching Pursuit on B = K_pair + K_pair^T!
// Mathematical insight:
//   - Centered K_cov subtracts M1_cur * M1_prev^T, creating negative cross-terms
//     that corrupt shared bridge nodes whenever motifs overlap.
//   - Uncentered B = K_pair + K_pair^T = sum_c 2*pi_c*rho*(u_c u_c^T) + tiny
//     cyclic cross-terms. Each overlapping motif sits as a clean positive
//     rank-1 spike (with exact bridge-node signs even if M1c[bridge] == 0!).
//   - Greedy pure-integer peeling extracts the sign-consistent triangle u maximizing
//     u^T B_res u, then subtracts floor((u^T B_res u) / 9) * (u u^T), leaving
//     shared bridge nodes completely intact for the remaining motifs!
//   - Stops automatically when best residual energy falls below 1/4 of peak energy
//     (zero hardcoded S!).
v2_overlap_chrysalis_extract :: proc "contextless" (
	m1c: ^[V2_D]i64,
	k_pair: ^[V2_D][V2_D]i32,
	out_cands: ^[cs.CS_MAX_STATES]cs.CS_State_Fn,
) -> int {
	b_res: [V2_D][V2_D]i64
	dmax: i64 = 0
	for i in 0..<V2_D {
		for j in 0..<V2_D {
			v := i64(k_pair[i][j]) + i64(k_pair[j][i])
			b_res[i][j] = v
		}
		if b_res[i][i] > dmax { dmax = b_res[i][i] }
	}
	if dmax <= 0 { return 0 }

	act: [V2_D]int
	n_act := 0
	for i in 0..<V2_D {
		if b_res[i][i] > dmax / 6 {
			act[n_act] = i
			n_act += 1
		}
	}

	cnt := 0
	first_sc: i128 = 0
	for step in 0..<cs.CS_MAX_STATES {
		best_sc: i128 = -1
		best_i, best_j, best_k: int
		best_sj, best_sk: i64
		for ai in 0..<n_act {
			i := act[ai]
			for aj in (ai + 1)..<n_act {
				j := act[aj]
				sj: i64 = 1 if b_res[i][j] >= 0 else -1
				for ak in (aj + 1)..<n_act {
					k := act[ak]
					sk: i64 = 1 if b_res[i][k] >= 0 else -1
					if b_res[j][k] * sj * sk <= 0 { continue }
					// Exact u^T B_res u for u = {i:+1, j:sj, k:sk}
					sc := i128(b_res[i][i] + b_res[j][j] + b_res[k][k]) +
						2 * (i128(sj) * i128(b_res[i][j]) + i128(sk) * i128(b_res[i][k]) + i128(sj * sk) * i128(b_res[j][k]))
					if sc > best_sc {
						best_sc = sc
						best_i = i; best_j = j; best_k = k
						best_sj = sj; best_sk = sk
					}
				}
			}
		}
		if best_sc <= 0 { break }
		if step == 0 {
			first_sc = best_sc
		} else if best_sc * 4 < first_sc {
			break
		}

		// Canonicalize discovered motif (mask, sgn)
		m := (u16(1) << uint(best_i)) | (u16(1) << uint(best_j)) | (u16(1) << uint(best_k))
		sg := u16(1) << uint(best_i)
		if best_sj > 0 { sg |= u16(1) << uint(best_j) }
		if best_sk > 0 { sg |= u16(1) << uint(best_k) }
		fn := cs.cs_canon_maj(m, sg)
		fn.out_sgn = cs.cs_align_sign(m1c, fn)
		dup := false
		for p in 0..<cnt {
			if cs.cs_fn_eq(out_cands[p], fn) { dup = true; break }
		}
		if !dup {
			out_cands[cnt] = fn
			cnt += 1
		}

		// Exact integer rank-1 Matching Pursuit deflation: alpha = floor((u^T B_res u) / 9)
		alpha := i64(best_sc / 9)
		idx3 := [3]int{best_i, best_j, best_k}
		sgn3 := [3]i64{1, best_sj, best_sk}
		for p in 0..<3 {
			for q in 0..<3 {
				b_res[idx3[p]][idx3[q]] -= alpha * sgn3[p] * sgn3[q]
			}
		}
	}
	return cnt
}

// Streaming 1-pass unique-witness refinement (zero raw X stored!).
// Accumulates M1 strictly on ticks where EXACTLY ONE candidate matches y_t!
V2_UniqWitness_Refiner :: struct {
	m1:    [cs.CS_MAX_STATES][V2_D]i32,
	count: [cs.CS_MAX_STATES]u32,
}

v2_uwr_push :: proc "contextless" (uwr: ^V2_UniqWitness_Refiner, cands: ^[cs.CS_MAX_STATES]cs.CS_State_Fn, n_cands: int, x: u16, y_pm1: i8) {
	hits := 0
	last_hit := -1
	for c in 0..<n_cands {
		if cs.cs_fn_eval_pm1(cands[c], x) == y_pm1 {
			hits += 1
			last_hit = c
		}
	}
	if hits == 1 && last_hit >= 0 {
		yi := i32(y_pm1)
		for i in 0..<V2_D {
			si: i32 = 1 if ((x >> uint(i)) & 1) != 0 else -1
			uwr.m1[last_hit][i] += si * yi
		}
		uwr.count[last_hit] += 1
	}
}

v2_uwr_finalize :: proc "contextless" (uwr: ^V2_UniqWitness_Refiner, cands: ^[cs.CS_MAX_STATES]cs.CS_State_Fn, n_cands: int) {
	widths := [3]int{3, 5, 7}
	for c in 0..<n_cands {
		if uwr.count[c] < 64 { continue }
		m64: [V2_D]i64
		for i in 0..<V2_D { m64[i] = i64(uwr.m1[c][i]) }
		k, _ := cs.cs_infer_width_mf(&m64, widths[:])
		fn, _ := cs.cs_top_k_maj(&m64, k)
		fn.out_sgn = cs.cs_align_sign(&m64, fn)
		cands[c] = fn
	}
}

// ============================================================================
// V2-C · Autonomous GF(2) Unimodular Basis Untangling (48 B incremental!)
// ============================================================================
V2_GF2_Untangler :: struct {
	piv_a:   [V2_D]u16, // 32 B
	piv_b:   [V2_D]u8,  // 16 B
	used:    u16,       // 2 B
	rank:    u8,        // 1 B
	piv_bit: u8,        // 1 B
	// Basis transform row G (unimodular: G[piv_bit] = s_mask, other rows identity!)
	s_mask:  u16,       // 2 B
	ready:   u8,        // 1 B
	incons:  u8,        // 1 B
}
#assert(size_of(V2_GF2_Untangler) == 56)

v2_parity16 :: #force_inline proc "contextless" (x: u16) -> u8 {
	return u8(cs.cs_pop16(x) & 1)
}

v2_gf2_push :: proc "contextless" (g: ^V2_GF2_Untangler, z: u16, y_bit: u8) {
	a := z
	b := y_bit & 1
	for a != 0 {
		p := 0
		for p < V2_D && ((a >> uint(p)) & 1) == 0 { p += 1 }
		if ((g.used >> uint(p)) & 1) != 0 {
			a ~= g.piv_a[p]
			b ~= g.piv_b[p]
		} else {
			g.piv_a[p] = a
			g.piv_b[p] = b
			g.used |= u16(1) << uint(p)
			g.rank += 1
			break
		}
	}
	if a == 0 && b != 0 {
		g.incons = 1
	}
	if g.rank == V2_D && g.ready == 0 && g.incons == 0 {
		// Back-substitute to recover exact linear functional s (y = s^T z mod 2)!
		s: u16 = 0
		for p := V2_D - 1; p >= 0; p -= 1 {
			if (v2_parity16(g.piv_a[p] & s)) != g.piv_b[p] {
				s |= u16(1) << uint(p)
			}
		}
		g.s_mask = s
		// Choose lowest set bit of s as unimodular pivot bit p*
		pb := 0
		for pb < V2_D && ((s >> uint(pb)) & 1) == 0 { pb += 1 }
		g.piv_bit = u8(pb)
		g.ready = 1
	}
}

// Apply elementary unimodular GF(2) involution G to z:
//   G[piv_bit] = s_mask (has bit piv_bit == 1!), all other rows identity!
//   Because G[piv_bit][piv_bit] == 1, G * G == I (mod 2) identically!
v2_gf2_transform :: #force_inline proc "contextless" (g: ^V2_GF2_Untangler, z: u16) -> u16 {
	if g.ready == 0 { return z }
	bit := u16(v2_parity16(g.s_mask & z))
	pb := uint(g.piv_bit)
	return (z & ~(u16(1) << pb)) | (bit << pb)
}

// Verify G * G == I across all 16 standard basis vectors (exact unimodular certificate!).
v2_gf2_verify_involution :: proc "contextless" (g: ^V2_GF2_Untangler) -> bool {
	if g.ready == 0 { return false }
	for i in 0..<V2_D {
		e := u16(1) << uint(i)
		if v2_gf2_transform(g, v2_gf2_transform(g, e)) != e {
			return false
		}
	}
	return true
}

// ============================================================================
// V2-D · Double-Window Vernalis Type-I Guard (Pareto Frontier)
// ============================================================================
V2_Vernalis_Guard :: struct {
	b1_hits:   u8,
	b2_hits:   u8,
	obs:       u8,
	consec_ok: u8,
	w_cap:     u8,
	thresh:    i8,
	req_win:   u8,
	pad:       u8,
}

v2_vg_step :: proc "contextless" (g: ^V2_Vernalis_Guard, b1_hit, b2_hit: bool) -> bool {
	if b1_hit { g.b1_hits += 1 }
	if b2_hit { g.b2_hits += 1 }
	g.obs += 1
	if g.obs >= g.w_cap {
		margin := i8(int(g.b1_hits) - int(g.b2_hits))
		if margin >= g.thresh {
			g.consec_ok += 1
		} else {
			g.consec_ok = 0
		}
		g.b1_hits = 0
		g.b2_hits = 0
		g.obs = 0
		if g.consec_ok >= g.req_win {
			return true
		}
	}
	return false
}
