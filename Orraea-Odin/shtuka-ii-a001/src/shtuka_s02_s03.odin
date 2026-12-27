package shtuka_ii

import "core:math/bits"

// ============================================================================
// STAGES S02 (Enablement Observatory) & S03 (Developmental Discovery)
// Exact exhaustive 4-bit Boolean universe (16 states), zero floats, zero `do`.
// ============================================================================

apply_prim :: #force_inline proc "contextless" (op: Prim_Op, x: u8) -> u8 {
	v := x & 0xF
	switch op {
	case .ID:
		return v
	case .SWAP_PAIRS:
		b0 := (v >> 0) & 1; b1 := (v >> 1) & 1
		b2 := (v >> 2) & 1; b3 := (v >> 3) & 1
		return (b1 << 0) | (b0 << 1) | (b3 << 2) | (b2 << 3)
	case .REV4:
		b0 := (v >> 0) & 1; b1 := (v >> 1) & 1
		b2 := (v >> 2) & 1; b3 := (v >> 3) & 1
		return (b3 << 0) | (b2 << 1) | (b1 << 2) | (b0 << 3)
	case .ROTL1:
		return ((v << 1) | (v >> 3)) & 0xF
	case .LEAK_INV:
		// Inverse of y = (x ^ (x << 1)) & 0xF (exact prefix XOR!)
		y := v
		y ~= (y << 1) & 0xF
		y ~= (y << 2) & 0xF
		return y & 0xF
	case .RUN_INV:
		// Forward leak / inverse of prefix XOR: x ^ (x << 1)
		return (v ~ (v << 1)) & 0xF
	case .QUAD_INV:
		// Exact acyclic triangular nonlinear peel (proven bijective for ALL w in S01_Foundations.lean!)
		y := v
		a2 := (y >> 1) & 1; b2 := (y >> 0) & 1
		y ~= (a2 & b2) << 2
		a3 := (y >> 2) & 1; b3 := (y >> 1) & 1
		y ~= (a3 & b3) << 3
		return y & 0xF
	case .MASK_A:
		return (v ~ 0xA) & 0xF
	}
	return v
}

// Forward nonlinear cascade (exact inverse of QUAD_INV!) for generating target channel worlds.
apply_quad_fwd :: #force_inline proc "contextless" (x: u8) -> u8 {
	v := x & 0xF
	y := v
	y ~= (((v >> 1) & 1) & ((v >> 0) & 1)) << 2
	y ~= (((v >> 2) & 1) & ((v >> 1) & 1)) << 3
	return y & 0xF
}

apply_expr :: #force_inline proc "contextless" (e: Expr3, x: u8) -> u8 {
	v := x & 0xF
	for i in 0 ..< int(e.len) { v = apply_prim(e.ops[i], v) }
	return v
}

// Exact 64-bit functional fingerprint of an Expr3 on all 16 inputs.
expr_to_map :: proc "contextless" (e: Expr3) -> (m: Map16) {
	u := u64(0)
	for x in u8(0) ..< 16 {
		u |= u64(apply_expr(e, x) & 0xF) << uint(x * 4)
	}
	return Map16(u)
}

map_eval :: #force_inline proc "contextless" (m: Map16, x: u8) -> u8 {
	return u8((u64(m) >> uint((x & 0xF) * 4)) & 0xF)
}

map_compose :: proc "contextless" (outer, inner: Map16) -> (out: Map16) {
	u := u64(0)
	for x in u8(0) ..< 16 {
		u |= u64(map_eval(outer, map_eval(inner, x))) << uint(x * 4)
	}
	return Map16(u)
}

map_invert :: proc "contextless" (m: Map16) -> (inv: Map16) {
	u := u64(0)
	for x in u8(0) ..< 16 {
		y := map_eval(m, x)
		u |= u64(x) << uint(y * 4)
	}
	return Map16(u)
}

map_match_count :: proc "contextless" (cand, target: Map16, mask16: u16 = 0xFFFF) -> (hits: int) {
	for x in u8(0) ..< 16 {
		if (mask16 >> uint(x)) & 1 == 0 { continue }
		if map_eval(cand, x) == map_eval(target, x) { hits += 1 }
	}
	return
}

// Restricted channel projections (observational quotient O(f)):
//   mode 0: full 16-input map
//   mode 1: restricted 8 even inputs {0,2,4,6,8,10,12,14}
//   mode 2: Hamming-weight-only channel (only popcount(f(x)) is observed!)
map_obs_key :: proc "contextless" (m: Map16, mode: int) -> (key: u64) {
	switch mode {
	case 0:
		return u64(m)
	case 1:
		for k in u8(0) ..< 8 {
			key |= u64(map_eval(m, k * 2)) << uint(k * 4)
		}
		return
	case:
		for x in u8(0) ..< 16 {
			hw := bits.count_ones(u8(map_eval(m, x)))
			key |= u64(hw & 0x7) << uint(x * 3)
		}
		return
	}
}

// Helper: count distinct elements and intersection size between two small u64 sets
set_overlap :: proc "contextless" (a: []u64, b: []u64) -> (ua, ub, inter: int) {
	da: [16]u64
	db: [16]u64
	for v in a {
		seen := false
		for k in 0 ..< ua { if da[k] == v { seen = true; break } }
		if !seen && ua < 16 { da[ua] = v; ua += 1 }
	}
	for v in b {
		seen := false
		for k in 0 ..< ub { if db[k] == v { seen = true; break } }
		if !seen && ub < 16 { db[ub] = v; ub += 1 }
	}
	for i in 0 ..< ua {
		for j in 0 ..< ub {
			if da[i] == db[j] { inter += 1; break }
		}
	}
	return
}

classify_regime :: proc "contextless" (ua, ub, inter: int) -> Normalizer_Regime {
	if inter == ua && inter == ub { return .IDENTICAL }
	if inter == 0 { return .DISJOINT }
	return .PARTIAL_OVERLAP
}

// ============================================================================
// STAGE S02: Exhaustive Enablement Observatory + Normalizer 3-Regime Audit
// ============================================================================
run_s02_observatory :: proc() -> (rep: S02_Observatory_Report) {
	// 1. Canonical partition compression across depth 1 (8), depth 2 (64), depth 3 (512)
	seen: [600]Map16
	n_seen := 0
	add_unique :: proc "contextless" (seen: ^[600]Map16, n: ^int, m: Map16) -> bool {
		for i in 0 ..< n^ { if seen[i] == m { return false } }
		seen[n^] = m
		n^ += 1
		return true
	}

	prim_maps: [N_PRIMS]Map16
	for i in 0 ..< N_PRIMS {
		prim_maps[i] = expr_to_map({len = 1, ops = {0 = Prim_Op(i)}})
		rep.d1_raw += 1
		if add_unique(&seen, &n_seen, prim_maps[i]) { rep.d1_canon += 1 }
	}
	// Reset seen to measure exact depth-2 and depth-3 canonical sizes independently
	seen_d2: [64]Map16
	n_d2 := 0
	for a in 0 ..< N_PRIMS {
		for b in 0 ..< N_PRIMS {
			rep.d2_raw += 1
			m := map_compose(prim_maps[b], prim_maps[a])
			ok := true
			for k in 0 ..< n_d2 { if seen_d2[k] == m { ok = false; break } }
			if ok { seen_d2[n_d2] = m; n_d2 += 1 }
		}
	}
	rep.d2_canon = n_d2

	seen_d3: [512]Map16
	n_d3 := 0
	for a in 0 ..< N_PRIMS {
		for b in 0 ..< N_PRIMS {
			ab := map_compose(prim_maps[b], prim_maps[a])
			for c in 0 ..< N_PRIMS {
				rep.d3_raw += 1
				m := map_compose(prim_maps[c], ab)
				ok := true
				for k in 0 ..< n_d3 { if seen_d3[k] == m { ok = false; break } }
				if ok { seen_d3[n_d3] = m; n_d3 += 1 }
			}
		}
	}
	rep.d3_canon = n_d3

	// 2. Exhaustive enablement census over all 64 depth-2 targets `target = F o P`!
	// Remember: world applies channel = target^{-1}, learner must recover `target`!
	// Here we directly measure Q(g, target) = map_match_count(g, target) in [0..16].
	id_m := prim_maps[0]
	for p in 0 ..< N_PRIMS {
		for f in 0 ..< N_PRIMS {
			rep.total_d2_targets += 1
			fp := map_compose(prim_maps[f], prim_maps[p])
			pf := map_compose(prim_maps[p], prim_maps[f])
			q_id := map_match_count(id_m, fp)
			q_p  := map_match_count(prim_maps[p], fp)
			q_f  := map_match_count(prim_maps[f], fp)
			q_pf := map_match_count(pf, fp)
			// Check exact tau=16/16
			if q_id < 16 && q_p < 16 && q_f < 16 {
				rep.zero_standalone_enab += 1
				if q_pf < 16 { rep.order_dep_enab += 1 }
			}
			// Check strict zero-standalone at tau=12/16 (75%)
			if q_id < 12 && q_p < 12 && q_f < 12 {
				rep.zero_stand_tau12 += 1
				if q_pf < 12 { rep.order_dep_tau12 += 1 }
			}
		}
	}

	// 3. Normalizer 3-Regime Audit across 3 permutations x 3 families x 3 observation channels!
	perms := [3]Prim_Op{.SWAP_PAIRS, .REV4, .ROTL1}
	// Family 0: local nonlinear/linear {LEAK_INV, RUN_INV, QUAD_INV, MASK_A} (NON-NORMAL!)
	// Family 1: permutation-closed {ID, SWAP_PAIRS, REV4, ROTL1} (Wait: SWAP/REV/ROT generate D_4! Check closure!)
	// Family 2: global complement/identity {ID, x ^ 0xF} (100% NORMAL under EVERY bit permutation!)
	not4_m := Map16(0)
	{
		u := u64(0)
		for x in u8(0) ..< 16 { u |= u64((~x) & 0xF) << uint(x * 4) }
		not4_m = Map16(u)
	}
	// Also build exact S_4-closed weight-preserving family: {ID, NOT4} (normalized by every bit permutation!)
	// Family 1: {ID, MASK_A, x ^ 0x5} — SWAP_PAIRS swaps 0xA <-> 0x5, so {ID, 0xA, 0x5} IS normalized by SWAP_PAIRS & REV4 & ROTL1!
	mask5_m := Map16(0)
	{
		u := u64(0)
		for x in u8(0) ..< 16 { u |= u64((x ~ 0x5) & 0xF) << uint(x * 4) }
		mask5_m = Map16(u)
	}

	ridx := 0
	for pop, pi in perms {
		pm := prim_maps[int(pop)]
		for fid in 0 ..< 3 {
			fam: [4]Map16
			flen := 0
			switch fid {
			case 0: // Local non-normal family {LEAK_INV, RUN_INV, QUAD_INV} -> DISJOINT or PARTIAL!
				fam[0] = prim_maps[int(Prim_Op.LEAK_INV)]
				fam[1] = prim_maps[int(Prim_Op.RUN_INV)]
				fam[2] = prim_maps[int(Prim_Op.QUAD_INV)]
				flen = 3
			case 1: // Mixed partial-overlap family {ID, LEAK_INV, MASK_A} -> PARTIAL_OVERLAP (shares ID!)
				fam[0] = prim_maps[int(Prim_Op.ID)]
				fam[1] = prim_maps[int(Prim_Op.LEAK_INV)]
				fam[2] = prim_maps[int(Prim_Op.MASK_A)]
				flen = 3
			case 2: // Conjugation-closed family {ID, NOT4, MASK_A, MASK_5} -> IDENTICAL (normalized by SWAP/REV/ROT!)
				fam[0] = prim_maps[int(Prim_Op.ID)]
				fam[1] = not4_m
				fam[2] = prim_maps[int(Prim_Op.MASK_A)]
				fam[3] = mask5_m
				flen = 4
			}
			hdp, hpd: [4]Map16
			for k in 0 ..< flen {
				hdp[k] = map_compose(fam[k], pm)
				hpd[k] = map_compose(pm, fam[k])
			}
			row := S02_Normalizer_Row{perm_id = u8(pi), family_id = u8(fid)}
			for mode in 0 ..< 3 {
				ka, kb: [4]u64
				for k in 0 ..< flen {
					ka[k] = map_obs_key(hdp[k], mode)
					kb[k] = map_obs_key(hpd[k], mode)
				}
				ua, ub, inter := set_overlap(ka[:flen], kb[:flen])
				reg := classify_regime(ua, ub, inter)
				switch mode {
				case 0:
					row.h_dp_size = ua; row.h_pd_size = ub; row.overlap_full = inter; row.regime_full = reg
				case 1:
					row.overlap_restr8 = inter; row.regime_restr8 = reg
				case 2:
					row.overlap_hw_only = inter; row.regime_hw_only = reg
				}
			}
			rep.norm_rows[ridx] = row
			ridx += 1
		}
	}
	return
}

// ============================================================================
// STAGE S03: Autonomous Developmental Discovery Under Charged C_lifecycle!
// World generates corrupted input `y = channel(x)` on 8 training inputs (mask
// TRAIN_MASK = 0x5555 -> even inputs? Better: fixed split TRAIN_MASK = 0x00FF
// or interleaved 0x5555 so train and holdout are strictly disjoint 8 + 8!).
// ============================================================================

TRAIN_MASK :: u16(0x5555) // 8 training inputs: {0,2,4,6,8,10,12,14}
HOLD_MASK  :: u16(0xAAAA) // 8 sealed holdout inputs: {1,3,5,7,9,11,13,15}

// Blind permutation-invariant accessibility score of a depth-1 transform `cand` applied to
// observed inputs `obs_y[x]` on TRAIN_MASK: measures how closely the Hamming-weight distribution
// and pairwise Hamming distances of `cand(obs_y)` match the true clean inputs `x`!
// Requires ZERO knowledge of the outer permutation and ZERO held-out access!
blind_accessibility_err :: proc "contextless" (cand_op: Prim_Op, chan_map: Map16) -> (err: int) {
	// Observe 8 training pairs (x, y = chan(x))
	ys: [8]u8
	xs: [8]u8
	k := 0
	for x in u8(0) ..< 16 {
		if (TRAIN_MASK >> uint(x)) & 1 == 0 { continue }
		xs[k] = x
		ys[k] = apply_prim(cand_op, map_eval(chan_map, x))
		k += 1
	}
	// Compare Hamming weight mismatch |popcount(ys[i]) - popcount(xs[i])| + pairwise distance mismatch!
	// Both are 100% INVARIANT to any bit permutation applied AFTER cand_op!
	for i in 0 ..< 8 {
		err += abs(int(bits.count_ones(ys[i])) - int(bits.count_ones(xs[i]))) * 4
		for j in i + 1 ..< 8 {
			dx := int(bits.count_ones(xs[i] ~ xs[j]))
			dy := int(bits.count_ones(ys[i] ~ ys[j]))
			err += abs(dy - dx)
		}
	}
	return
}

// Run one autonomous developmental learner on channel `chan_map` (learner must find `G`
// such that `G(chan_map(x)) == x` on TRAIN_MASK, then gets judged on sealed HOLD_MASK!).
// Every single candidate evaluation is strictly billed to `c_lifecycle`!
run_s03_learner :: proc "contextless" (
	learner: Learner_Kind,
	chan_map: Map16,
	canon_d2: []Expr3,
) -> (best_e: Expr3, holdout_right: int, c_lifecycle: int) {
	target := map_invert(chan_map)
	eval_train :: proc "contextless" (e: Expr3, target: Map16, cost: ^int) -> int {
		cost^ += 8 // 8 charged training input evaluations!
		return map_match_count(expr_to_map(e), target, TRAIN_MASK)
	}

	best_e = {len = 1, ops = {0 = .ID}}
	best_tr := eval_train(best_e, target, &c_lifecycle)

	switch learner {
	case .GREEDY_ACC:
		// Step 1: test all 8 depth-1 primitives; ONLY keep those strictly beating `id` on accuracy!
		id_tr := best_tr
		keep: [N_PRIMS]Prim_Op
		nk := 0
		for i in 1 ..< N_PRIMS {
			e := Expr3{len = 1, ops = {0 = Prim_Op(i)}}
			sc := eval_train(e, target, &c_lifecycle)
			if sc > best_tr { best_tr = sc; best_e = e }
			if sc > id_tr { keep[nk] = Prim_Op(i); nk += 1 }
			if best_tr == 8 { break }
		}
		// Step 2: extend only the accuracy-improving depth-1 survivors
		if best_tr < 8 {
			outer: for ki in 0 ..< nk {
				for j in 1 ..< N_PRIMS {
					e := Expr3{len = 2, ops = {0 = keep[ki], 1 = Prim_Op(j)}}
					sc := eval_train(e, target, &c_lifecycle)
					if sc > best_tr { best_tr = sc; best_e = e }
					if best_tr == 8 { break outer }
				}
			}
		}

	case .BRUTE_ENUM:
		// Exhaustively test all depth-1 (8) then all depth-2 (64) raw expressions
		for i in 1 ..< N_PRIMS {
			e := Expr3{len = 1, ops = {0 = Prim_Op(i)}}
			sc := eval_train(e, target, &c_lifecycle)
			if sc > best_tr { best_tr = sc; best_e = e }
			if best_tr == 8 { break }
		}
		if best_tr < 8 {
			outer2: for a in 0 ..< N_PRIMS {
				for b in 0 ..< N_PRIMS {
					e := Expr3{len = 2, ops = {0 = Prim_Op(a), 1 = Prim_Op(b)}}
					sc := eval_train(e, target, &c_lifecycle)
					if sc > best_tr { best_tr = sc; best_e = e }
					if best_tr == 8 { break outer2 }
				}
			}
		}

	case .DIOSCURI_ENUM:
		// Search ONLY the exact Dioscuri-deduplicated canonical depth-1..2 library!
		for e in canon_d2 {
			sc := eval_train(e, target, &c_lifecycle)
			if sc > best_tr { best_tr = sc; best_e = e }
			if best_tr == 8 { break }
		}

	case .ENABLEMENT_SEEKER:
		// Phase 1: check depth-1 primitives (cheap) AND compute blind permutation-invariant
		// accessibility error for every primitive (billed +2 per primitive)!
		acc_err: [N_PRIMS]int
		order: [N_PRIMS]Prim_Op
		for i in 0 ..< N_PRIMS {
			op := Prim_Op(i)
			order[i] = op
			acc_err[i] = blind_accessibility_err(op, chan_map)
			c_lifecycle += 2 // honest charge for blind accessibility scan!
			if i > 0 && best_tr < 8 {
				e := Expr3{len = 1, ops = {0 = op}}
				sc := eval_train(e, target, &c_lifecycle)
				if sc > best_tr { best_tr = sc; best_e = e }
			}
		}
		if best_tr < 8 {
			// Sort primitives by LOWEST blind accessibility error (top enabling preprocessors first!)
			for i in 0 ..< N_PRIMS {
				for j in i + 1 ..< N_PRIMS {
					if acc_err[j] < acc_err[i] {
						acc_err[i], acc_err[j] = acc_err[j], acc_err[i]
						order[i], order[j] = order[j], order[i]
					}
				}
			}
			// Expand top-ranked accessibility enablers `P` FIRST with outer `F` (testing F o P),
			// skipping duplicates already tested via tiny canonical table!
			tested: [64]Map16
			nt := 0
			outer3: for pi in 0 ..< N_PRIMS {
				p_op := order[pi]
				// Prioritize outer permutations when blind accessibility error dropped to 0!
				for fi in 0 ..< N_PRIMS {
					f_op := Prim_Op(fi)
					e := Expr3{len = 2, ops = {0 = p_op, 1 = f_op}}
					m := expr_to_map(e)
					dup := false
					for t in 0 ..< nt { if tested[t] == m { dup = true; break } }
					if dup { continue }
					if nt < 64 { tested[nt] = m; nt += 1 }
					sc := eval_train(e, target, &c_lifecycle)
					if sc > best_tr { best_tr = sc; best_e = e }
					if best_tr == 8 { break outer3 }
				}
			}
		}
	}

	// Add modest expression-length maintenance rent (2 per op in final anatomy)
	c_lifecycle += int(best_e.len) * 2
	// Evaluate strictly on SEALED holdout mask!
	holdout_right = map_match_count(expr_to_map(best_e), target, HOLD_MASK)
	return
}

// Build the exact Dioscuri-deduplicated canonical list of depth-1..2 expressions (shortest first!).
build_canon_d2 :: proc "contextless" (dst: ^[64]Expr3) -> (n: int) {
	seen: [64]Map16
	add :: proc "contextless" (dst: ^[64]Expr3, seen: ^[64]Map16, n: ^int, e: Expr3) {
		m := expr_to_map(e)
		for i in 0 ..< n^ { if seen[i] == m { return } }
		seen[n^] = m
		dst[n^] = e
		n^ += 1
	}
	for i in 0 ..< N_PRIMS { add(dst, &seen, &n, {len = 1, ops = {0 = Prim_Op(i)}}) }
	for a in 0 ..< N_PRIMS {
		for b in 0 ..< N_PRIMS {
			add(dst, &seen, &n, {len = 2, ops = {0 = Prim_Op(a), 1 = Prim_Op(b)}})
		}
	}
	return
}

// Run full Stage S03 across all canonical depth-2 targets (zero-standalone enablement + general!).
run_s03_discovery :: proc() -> []S03_Trial_Row {
	canon: [64]Expr3
	nc := build_canon_d2(&canon)
	rows := make([]S03_Trial_Row, nc * 4)
	id_m := expr_to_map({len = 1, ops = {0 = .ID}})
	idx := 0
	for wi in 0 ..< nc {
		target_e := canon[wi]
		target_m := expr_to_map(target_e)
		chan_m := map_invert(target_m)
		// Check whether this target is a genuine zero-standalone enablement problem (tau=8 on train)
		is_enab := false
		is_odep := false
		if target_e.len == 2 {
			p_m := expr_to_map({len = 1, ops = {0 = target_e.ops[0]}})
			f_m := expr_to_map({len = 1, ops = {0 = target_e.ops[1]}})
			pf_m := expr_to_map({len = 2, ops = {0 = target_e.ops[1], 1 = target_e.ops[0]}})
			q_id := map_match_count(id_m, target_m, TRAIN_MASK)
			q_p  := map_match_count(p_m, target_m, TRAIN_MASK)
			q_f  := map_match_count(f_m, target_m, TRAIN_MASK)
			q_pf := map_match_count(pf_m, target_m, TRAIN_MASK)
			is_enab = (q_id < 6 && q_p < 6 && q_f < 6)
			is_odep = is_enab && (q_pf < 8)
		}
		for li in 0 ..< 4 {
			lk := Learner_Kind(li)
			be, hold, cost := run_s03_learner(lk, chan_m, canon[:nc])
			rows[idx] = {
				world_idx     = wi,
				is_enablement = is_enab,
				is_order_dep  = is_odep,
				learner       = lk,
				holdout_right = hold,
				solved        = (hold == 8),
				c_lifecycle   = cost,
				found_len     = int(be.len),
			}
			idx += 1
		}
	}
	return rows
}
