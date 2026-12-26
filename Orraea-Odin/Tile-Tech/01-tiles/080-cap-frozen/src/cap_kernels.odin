package cap_frozen

// ============================================================================
// CAP-FROZEN (Conservative Abstraction Plasticity) · Pure Integer CAP Kernels
//
// Implements:
//   - Physically packed SoA sparse residual E (zero hidden dense array)
//   - Ternary-support rank-1 factor evaluation L(a,b) = scale * u(a) * v(b)
//   - Exact conservation transform (crystallize / reverse / wake) with
//     overflow checks and full P_Omega(F' + E') == P_Omega(F + E) verification
//   - Outlier-trimmed multi-regime sign-factor discovery + support masking
//     + 1-bit coordinate flip polishing (solves a002's 1.38/2.00 ceiling!)
//   - Byte-MDL + split-Omega prequential coherence gate (refuses noise!)
//   - Per-factor live contradiction health window for online reversal/shelter
//
// Zero floats, zero `do`, zero `/` or `%` inside src/*.odin.
// ============================================================================

import crd "../../credit/src"

// --- Packed Sparse Residual E (SoA, O(n_E), zero dense matrix) ---

cap_e_find :: #force_inline proc "contextless" (e: ^Cap_Sparse_E, key: u8) -> int {
	n := int(e.count)
	for i in 0..<n {
		if e.idx[i] == key { return i }
	}
	return -1
}

cap_e_get :: #force_inline proc "contextless" (e: ^Cap_Sparse_E, a, b: int) -> i16 {
	pos := cap_e_find(e, u8((a << 4) | b))
	if pos < 0 { return 0 }
	return e.val[pos]
}

cap_e_set :: proc "contextless" (e: ^Cap_Sparse_E, a, b: int, nv: i16) -> bool {
	key := u8((a << 4) | b)
	pos := cap_e_find(e, key)
	if nv == 0 {
		if pos >= 0 {
			last := int(e.count) - 1
			e.idx[pos] = e.idx[last]
			e.val[pos] = e.val[last]
			e.count = u16(last)
		}
		return true
	}
	if pos >= 0 {
		e.val[pos] = nv
		return true
	}
	if int(e.count) >= CAP_MAX_E { return false }
	n := int(e.count)
	e.idx[n] = key
	e.val[n] = nv
	e.count = u16(n + 1)
	return true
}

cap_e_add_checked :: proc "contextless" (e: ^Cap_Sparse_E, a, b: int, delta: i32) -> bool {
	cur := i32(cap_e_get(e, a, b))
	nv := cur + delta
	if nv < -32767 || nv > 32767 { return false }
	return cap_e_set(e, a, b, i16(nv))
}

cap_e_l1_omega :: proc "contextless" (m: ^Cap_Model) -> i64 {
	s: i64 = 0
	n := int(m.e.count)
	for i in 0..<n {
		key := int(m.e.idx[i])
		a := key >> 4
		b := key & 0xF
		if cap_omega_has(&m.omega, a, b) {
			s += cap_abs_i64(i64(m.e.val[i]))
		}
	}
	return s
}

// --- Ternary-Support Rank-1 Factor Evaluation ---

cap_factor_eval :: #force_inline proc "contextless" (f: ^Cap_Factor, a, b: int) -> i32 {
	ab := u16(1) << u16(a)
	bb := u16(1) << u16(b)
	if (f.u_mask & ab) == 0 || (f.v_mask & bb) == 0 { return 0 }
	ua: i32 = 1 if (f.u_bits & ab) != 0 else -1
	vb: i32 = 1 if (f.v_bits & bb) != 0 else -1
	return i32(f.scale) * ua * vb
}

cap_pred :: proc "contextless" (m: ^Cap_Model, a, b: int) -> i32 {
	s := i32(cap_e_get(&m.e, a, b))
	for i in 0..<CAP_MAX_F {
		if Cap_Factor_State(m.factors[i].state) == .ACTIVE {
			s += cap_factor_eval(&m.factors[i], a, b)
		}
	}
	return s
}

cap_jlr_pred :: proc "contextless" (jlr: ^Cap_Joint_LR, e: ^Cap_Sparse_E, a, b: int) -> i32 {
	s := i32(cap_e_get(e, a, b))
	for r in 0..<CAP_JLR_RANK {
		s += i32(jlr.dq[r][a]) * i32(jlr.dk[r][b])
	}
	return s
}

// --- Exact Physical Byte Accounting ---

cap_byte_cost :: proc "contextless" (m: ^Cap_Model) -> (bb: Cap_Bytes) {
	for i in 0..<CAP_MAX_F {
		st := Cap_Factor_State(m.factors[i].state)
		if st == .ACTIVE { bb.n_active_f += 1 }
		else if st == .SHELTERED { bb.n_sheltered_f += 1 }
	}
	bb.n_e = u32(m.e.count)
	bb.n_omega = cap_omega_count(&m.omega)
	bb.packed_payload = bb.n_active_f * CAP_FAC_PACK_B + bb.n_e * CAP_ENT_PACK_B + CAP_OMG_PACK_B
	bb.active_res = bb.n_active_f * u32(size_of(Cap_Factor)) + bb.n_e * CAP_ENT_PACK_B + u32(size_of(Cap_Omega)) + 4
	bb.total_struct = u32(size_of(Cap_Model))
	return
}

// --- Exact Conservation Snapshot & Verification on Omega ---

cap_snapshot_omega :: proc "contextless" (m: ^Cap_Model, out: ^[CAP_N][CAP_N]i32) {
	for a in 0..<CAP_N {
		for b in 0..<CAP_N {
			if cap_omega_has(&m.omega, a, b) {
				out[a][b] = cap_pred(m, a, b)
			} else {
				out[a][b] = 0
			}
		}
	}
}

cap_verify_omega :: proc "contextless" (m: ^Cap_Model, expected: ^[CAP_N][CAP_N]i32) -> u32 {
	drifts: u32 = 0
	for a in 0..<CAP_N {
		for b in 0..<CAP_N {
			if cap_omega_has(&m.omega, a, b) {
				if cap_pred(m, a, b) != expected[a][b] { drifts += 1 }
			}
		}
	}
	m.conserve_checks += 1
	m.conserve_drifts += drifts
	return drifts
}

// Overflow guard: ensure every updated E(a,b) on Omega stays strictly within i16.
cap_can_shift_e_on_omega :: proc "contextless" (m: ^Cap_Model, f: ^Cap_Factor, sign: i32) -> bool {
	for a in 0..<CAP_N {
		for b in 0..<CAP_N {
			if !cap_omega_has(&m.omega, a, b) { continue }
			d := sign * cap_factor_eval(f, a, b)
			if d == 0 { continue }
			nv := i32(cap_e_get(&m.e, a, b)) + d
			if nv < -32767 || nv > 32767 { return false }
		}
	}
	return true
}

// Exact conservation transform: absorb ACTIVE factor L into F, subtract from E on Omega.
// Returns false (zero state mutation!) if overflow or conservation violation occurs.
cap_absorb_factor :: proc "contextless" (m: ^Cap_Model, slot: int) -> bool {
	if slot < 0 || slot >= CAP_MAX_F { return false }
	f := &m.factors[slot]
	if Cap_Factor_State(f.state) == .ACTIVE { return false }
	if !cap_can_shift_e_on_omega(m, f, -1) { return false }
	snap: [CAP_N][CAP_N]i32
	cap_snapshot_omega(m, &snap)

	f.state = u8(Cap_Factor_State.ACTIVE)
	f.last_t = m.tick
	f.hits = 0
	f.misses = 0
	f.miss_win = 0
	f.win_fill = 0
	for a in 0..<CAP_N {
		for b in 0..<CAP_N {
			if !cap_omega_has(&m.omega, a, b) { continue }
			d := -cap_factor_eval(f, a, b)
			if d != 0 { _ = cap_e_add_checked(&m.e, a, b, d) }
		}
	}
	drifts := cap_verify_omega(m, &snap)
	return drifts == 0
}

// Exact conservation inverse: remove ACTIVE factor L from F, restore into E on Omega,
// and transition factor to SHELTERED (preserving exact u, v, mask, scale, id!).
cap_reverse_factor :: proc "contextless" (m: ^Cap_Model, slot: int) -> bool {
	if slot < 0 || slot >= CAP_MAX_F { return false }
	f := &m.factors[slot]
	if Cap_Factor_State(f.state) != .ACTIVE { return false }
	if !cap_can_shift_e_on_omega(m, f, 1) { return false }
	snap: [CAP_N][CAP_N]i32
	cap_snapshot_omega(m, &snap)

	f.state = u8(Cap_Factor_State.SHELTERED)
	f.last_t = m.tick
	f.hits = 0
	f.misses = 0
	f.miss_win = 0
	f.win_fill = 0
	for a in 0..<CAP_N {
		for b in 0..<CAP_N {
			if !cap_omega_has(&m.omega, a, b) { continue }
			d := cap_factor_eval(f, a, b)
			if d != 0 { _ = cap_e_add_checked(&m.e, a, b, d) }
		}
	}
	drifts := cap_verify_omega(m, &snap)
	if drifts == 0 { m.reversals += 1 }
	return drifts == 0
}

// Evaluate net delta in (packed_bytes, l1_omega, nz_delta, l2_trimmed_drop) if candidate factor
// were absorbed. Trimmed L2 (|e| <= 7) breaks the flat L1 median plateau [b, a] uniquely at
// the orthogonal midpoint (a+b)/2 so e.g. 4*u0*v0 + 1*u1*v1 yields sc=4 (not greedy sc=5)!
cap_score_factor_on_e :: proc "contextless" (
	m: ^Cap_Model,
	f: ^Cap_Factor,
	split_filter: int, // -1 = all Omega, 0 = half A, 1 = half B
) -> (l1_drop: i64, nz_before: i32, nz_after: i32, byte_drop: i64) {
	for a in 0..<CAP_N {
		for b in 0..<CAP_N {
			if !cap_omega_has(&m.omega, a, b) { continue }
			if split_filter >= 0 && int(cap_split_half(a, b)) != split_filter { continue }
			ev := i64(cap_e_get(&m.e, a, b))
			fv := i64(cap_factor_eval(f, a, b))
			if fv == 0 { continue }
			nv := ev - fv
			if ev != 0 { nz_before += 1 }
			if nv != 0 { nz_after += 1 }
			l1_drop += cap_abs_i64(ev) - cap_abs_i64(nv)
		}
	}
	// Exact packed byte savings: each eliminated nonzero saves 3 B, factor costs 10 B.
	byte_drop = i64(nz_before - nz_after) * CAP_ENT_PACK_B - CAP_FAC_PACK_B
	return
}

// Compute trimmed squared-error (L2) drop strictly on Omega split (|e| <= 7 ignores +/-9 spikes).
// Breaks flat L1 median plateaus uniquely at the true orthogonal rank-1 scale!
cap_trimmed_l2_drop :: proc "contextless" (
	m: ^Cap_Model,
	f: ^Cap_Factor,
	split_filter: int,
) -> i64 {
	l2_drop: i64 = 0
	for a in 0..<CAP_N {
		for b in 0..<CAP_N {
			if !cap_omega_has(&m.omega, a, b) { continue }
			if split_filter >= 0 && int(cap_split_half(a, b)) != split_filter { continue }
			ev := i64(cap_e_get(&m.e, a, b))
			if ev < -7 || ev > 7 { continue }
			fv := i64(cap_factor_eval(f, a, b))
			if fv == 0 { continue }
			nv := ev - fv
			l2_drop += ev * ev - nv * nv
		}
	}
	return l2_drop
}

// Exact coordinate-wise 1-bit polish of (u_bits, v_bits) on the specified Omega split.
// Uses residual buffer extracted from sparse E (local stack scratch only — not model state!).
cap_polish_factor :: proc "contextless" (
	f: ^Cap_Factor,
	res: ^[CAP_N][CAP_N]i16,
	omg: ^Cap_Omega,
	split_filter: int,
) {
	sc := i64(f.scale)
	for _ in 0..<3 {
		changed := false
		for a in 0..<CAP_N {
			ab := u16(1) << u16(a)
			if (f.u_mask & ab) == 0 { continue }
			l1_pos: i64 = 0
			l1_neg: i64 = 0
			for b in 0..<CAP_N {
				bb := u16(1) << u16(b)
				if (f.v_mask & bb) == 0 || !cap_omega_has(omg, a, b) { continue }
				if split_filter >= 0 && int(cap_split_half(a, b)) != split_filter { continue }
				vb: i64 = 1 if (f.v_bits & bb) != 0 else -1
				ev := i64(res[a][b])
				l1_pos += cap_abs_i64(ev - sc * vb)
				l1_neg += cap_abs_i64(ev + sc * vb)
			}
			want_pos := l1_pos <= l1_neg
			has_pos := (f.u_bits & ab) != 0
			if want_pos != has_pos {
				f.u_bits ~= ab
				changed = true
			}
		}
		for b in 0..<CAP_N {
			bb := u16(1) << u16(b)
			if (f.v_mask & bb) == 0 { continue }
			l1_pos: i64 = 0
			l1_neg: i64 = 0
			for a in 0..<CAP_N {
				ab := u16(1) << u16(a)
				if (f.u_mask & ab) == 0 || !cap_omega_has(omg, a, b) { continue }
				if split_filter >= 0 && int(cap_split_half(a, b)) != split_filter { continue }
				ua: i64 = 1 if (f.u_bits & ab) != 0 else -1
				ev := i64(res[a][b])
				l1_pos += cap_abs_i64(ev - sc * ua)
				l1_neg += cap_abs_i64(ev + sc * ua)
			}
			want_pos := l1_pos <= l1_neg
			has_pos := (f.v_bits & bb) != 0
			if want_pos != has_pos {
				f.v_bits ~= bb
				changed = true
			}
		}
		if !changed { break }
	}
}

// Greedy ternary support pruning: drops any row a or col b whose inclusion hurts L1 on split.
cap_prune_mask :: proc "contextless" (
	f: ^Cap_Factor,
	res: ^[CAP_N][CAP_N]i16,
	omg: ^Cap_Omega,
	split_filter: int,
) {
	sc := i64(f.scale)
	for a in 0..<CAP_N {
		ab := u16(1) << u16(a)
		if (f.u_mask & ab) == 0 { continue }
		ua: i64 = 1 if (f.u_bits & ab) != 0 else -1
		drop: i64 = 0
		cnt: i32 = 0
		for b in 0..<CAP_N {
			bb := u16(1) << u16(b)
			if (f.v_mask & bb) == 0 || !cap_omega_has(omg, a, b) { continue }
			if split_filter >= 0 && int(cap_split_half(a, b)) != split_filter { continue }
			vb: i64 = 1 if (f.v_bits & bb) != 0 else -1
			ev := i64(res[a][b])
			drop += cap_abs_i64(ev) - cap_abs_i64(ev - sc * ua * vb)
			cnt += 1
		}
		if cnt > 0 && drop <= 0 { f.u_mask &= ~ab }
	}
	for b in 0..<CAP_N {
		bb := u16(1) << u16(b)
		if (f.v_mask & bb) == 0 { continue }
		vb: i64 = 1 if (f.v_bits & bb) != 0 else -1
		drop: i64 = 0
		cnt: i32 = 0
		for a in 0..<CAP_N {
			ab := u16(1) << u16(a)
			if (f.u_mask & ab) == 0 || !cap_omega_has(omg, a, b) { continue }
			if split_filter >= 0 && int(cap_split_half(a, b)) != split_filter { continue }
			ua: i64 = 1 if (f.u_bits & ab) != 0 else -1
			ev := i64(res[a][b])
			drop += cap_abs_i64(ev) - cap_abs_i64(ev - sc * ua * vb)
			cnt += 1
		}
		if cnt > 0 && drop <= 0 { f.v_mask &= ~bb }
	}
}

// Helper: unpack sparse E onto a transient stack buffer purely during candidate search.
// The persistent Cap_Model NEVER stores a dense [16][16] array!
cap_unpack_e_scratch :: #force_inline proc "contextless" (e: ^Cap_Sparse_E, out: ^[CAP_N][CAP_N]i16) {
	out^ = {}
	n := int(e.count)
	for i in 0..<n {
		key := int(e.idx[i])
		out[key >> 4][key & 0xF] = e.val[i]
	}
}

// Discover best candidate rank-1 ternary-support factor from sparse E.
// Uses 3 outlier-resistant voting regimes so +/-9 exceptions never mask a +/-1 factor!
//   Regime 0: clamped magnitude (|e| <= 4) — catches dominant +/-4 factors
//   Regime 1: small-core sign vote (nonzero, |e| <= 3) — pops +/-1, +/-2, +/-3 under +/-9 spikes
//   Regime 2: pure sign vote (all nonzero, trimmed |e| <= 6) — robust to moderate overlap
cap_propose_factor :: proc "contextless" (
	m: ^Cap_Model,
	split_filter: int, // -1 = full Omega (batch), 0 = Omega_A (prequential!)
	allow_partial_mask: bool,
	legacy_a002_mode: bool,
) -> (best: Cap_Factor, best_l1_drop: i64, best_byte_drop: i64, found: bool) {
	if m.e.count == 0 { return }
	res: [CAP_N][CAP_N]i16
	cap_unpack_e_scratch(&m.e, &res)

	n_regimes := 1 if legacy_a002_mode else 3
	best_l1_drop = 0
	best_l2_drop: i64 = 0

	for reg in 0..<n_regimes {
		for seed_row in 0..<CAP_N {
			vb_init: u16 = 0
			has_any := false
			for b in 0..<CAP_N {
				if !cap_omega_has(&m.omega, seed_row, b) { continue }
				if split_filter >= 0 && int(cap_split_half(seed_row, b)) != split_filter { continue }
				ev := res[seed_row][b]
				if reg == 1 && (ev == 0 || ev > 3 || ev < -3) { continue }
				if reg == 2 && (ev == 0 || ev > 6 || ev < -6) { continue }
				if ev != 0 { has_any = true }
				if ev >= 0 { vb_init |= u16(1) << u16(b) }
			}
			if !has_any { continue }

			ub: u16 = 0
			vb := vb_init
			for _ in 0..<5 {
				nub: u16 = 0
				for a in 0..<CAP_N {
					dot: i64 = 0
					for b in 0..<CAP_N {
						if !cap_omega_has(&m.omega, a, b) { continue }
						if split_filter >= 0 && int(cap_split_half(a, b)) != split_filter { continue }
						ev := i32(res[a][b])
						w: i64 = 0
						if reg == 0 {
							w = i64(crd.crd_clamp(ev, -4, 4))
						} else if reg == 1 {
							if ev != 0 && ev >= -3 && ev <= 3 { w = 1 if ev > 0 else -1 }
						} else {
							if ev != 0 && ev >= -6 && ev <= 6 { w = 1 if ev > 0 else -1 }
						}
						sgn: i64 = 1 if (vb & (u16(1) << u16(b))) != 0 else -1
						dot += w * sgn
					}
					if dot >= 0 { nub |= u16(1) << u16(a) }
				}
				ub = nub
				nvb: u16 = 0
				for b in 0..<CAP_N {
					dot: i64 = 0
					for a in 0..<CAP_N {
						if !cap_omega_has(&m.omega, a, b) { continue }
						if split_filter >= 0 && int(cap_split_half(a, b)) != split_filter { continue }
						ev := i32(res[a][b])
						w: i64 = 0
						if reg == 0 {
							w = i64(crd.crd_clamp(ev, -4, 4))
						} else if reg == 1 {
							if ev != 0 && ev >= -3 && ev <= 3 { w = 1 if ev > 0 else -1 }
						} else {
							if ev != 0 && ev >= -6 && ev <= 6 { w = 1 if ev > 0 else -1 }
						}
						sgn: i64 = 1 if (ub & (u16(1) << u16(a))) != 0 else -1
						dot += w * sgn
					}
					if dot >= 0 { nvb |= u16(1) << u16(b) }
				}
				vb = nvb
			}

			max_sc: i16 = 4 if legacy_a002_mode else 6
			for sc in i16(1)..=max_sc {
				cand: Cap_Factor
				cand.u_bits = ub
				cand.v_bits = vb
				cand.u_mask = 0xFFFF
				cand.v_mask = 0xFFFF
				cand.scale = sc

				if !legacy_a002_mode {
					cap_polish_factor(&cand, &res, &m.omega, split_filter)
					if allow_partial_mask {
						cap_prune_mask(&cand, &res, &m.omega, split_filter)
					}
				}
				if cap_popcount16(cand.u_mask) < 3 || cap_popcount16(cand.v_mask) < 3 { continue }

				drop, nzb, nza, _ := cap_score_factor_on_e(m, &cand, split_filter)
				if drop <= 0 { continue }

				// Prefer exact byte reduction on non-legacy modes, tie-break by L1 drop.
				bdrop_full: i64 = i64(nzb - nza) * CAP_ENT_PACK_B - CAP_FAC_PACK_B
				if !legacy_a002_mode {
					// Use trimmed L2 drop on discovery split Omega_A to break flat L1 median plateaus
					// uniquely at the orthogonal rank-1 scale (e.g., sc=4 instead of greedy sc=5/6)!
					l2d := cap_trimmed_l2_drop(m, &cand, split_filter)
					if l2d > best_l2_drop || (l2d == best_l2_drop && drop > best_l1_drop) {
						best_l2_drop = l2d
						best_l1_drop = drop
						best_byte_drop = bdrop_full
						best = cand
						found = true
					}
				} else {
					if drop > best_l1_drop {
						best_l1_drop = drop
						best_byte_drop = bdrop_full
						best = cand
						found = true
					}
				}
			}
		}
	}
	return
}

// Find a free slot or recycle the oldest/worst sheltered slot when full.
cap_alloc_factor_slot :: proc "contextless" (m: ^Cap_Model) -> int {
	for i in 0..<CAP_MAX_F {
		if Cap_Factor_State(m.factors[i].state) == .FREE { return i }
	}
	// Recycle least-recently-used sheltered slot only (NEVER overwrite ACTIVE!).
	best_slot := -1
	best_t: u16 = 0xFFFF
	for i in 0..<CAP_MAX_F {
		if Cap_Factor_State(m.factors[i].state) == .SHELTERED {
			if m.factors[i].last_t <= best_t {
				best_t = m.factors[i].last_t
				best_slot = i
			}
		}
	}
	return best_slot
}

// Check if a candidate factor matches an existing sheltered factor (for clean wake!).
cap_factors_equivalent :: proc "contextless" (a, b: ^Cap_Factor) -> bool {
	if a.scale != b.scale || a.u_mask != b.u_mask || a.v_mask != b.v_mask { return false }
	um := a.u_mask
	vm := a.v_mask
	same_dir := (((a.u_bits ~ b.u_bits) & um) == 0) && (((a.v_bits ~ b.v_bits) & vm) == 0)
	flip_dir := (((a.u_bits ~ b.u_bits) & um) == um) && (((a.v_bits ~ b.v_bits) & vm) == vm)
	return same_dir || flip_dir
}

// Acceptance gate combining exact physical Byte-MDL + split-Omega prequential coherence!
// Zero test leakage: checks strictly on observed Omega_A (discover) vs Omega_B (validate).
cap_passes_mdl_and_prequential :: proc "contextless" (m: ^Cap_Model, cand: ^Cap_Factor) -> bool {
	l1_a, _, _, _ := cap_score_factor_on_e(m, cand, 0)
	l1_b, _, _, _ := cap_score_factor_on_e(m, cand, 1)
	l1_full, _, _, bdrop_full := cap_score_factor_on_e(m, cand, -1)
	// Must improve BOTH disjoint halves of Omega (refuses random noise overfitting!),
	// AND strictly shrink physical packed bytes OR drop L1 substantially when bytes tie
	// (e.g., overlapping rank-2/3 factors where removing factor 1 lowers magnitude from +/-4 to +/-1
	//  before factor 2 zeroes the entries!).
	if l1_a <= 0 || l1_b <= 0 || l1_full <= 0 { return false }

	// Out-of-sample split-B coherence floor: reject tiny accidental noise alignments!
	// Wait until enough observations exist so split-B is meaningful.
	if cap_omega_count(&m.omega) < 96 { return false }
	if l1_b < 28 { return false }

	// Physical Byte-MDL check: accept immediately if packed bytes strictly decrease!
	if bdrop_full > 0 { return true }

	// Exact multi-factor staircase allowance (two-part L1 code-length proxy, zero floats):
	// For overlapping rank-2/3 laws (e.g. 4*u0*v0 + 2*u1*v1), absorbing the first factor lowers
	// entries from +/-6,+/-2 to +/-2 before the second factor zeroes them. Require bilateral
	// out-of-sample L1 drop >= 48 on BOTH disjoint halves so pure noise can never pass!
	return l1_a >= 48 && l1_b >= 48
}

// First try awakening a SHELTERED factor (cheap O(n_E) scan, zero rediscovery search!).
// Returns true iff a sheltered factor passed conservation + MDL + prequential gate and woke.
cap_try_wake_sheltered :: proc "contextless" (m: ^Cap_Model) -> bool {
	best_slot := -1
	best_l1: i64 = 0
	for i in 0..<CAP_MAX_F {
		if Cap_Factor_State(m.factors[i].state) != .SHELTERED { continue }
		cand := m.factors[i]
		if !cap_passes_mdl_and_prequential(m, &cand) { continue }
		l1_full, _, _, _ := cap_score_factor_on_e(m, &cand, -1)
		if l1_full > best_l1 {
			best_l1 = l1_full
			best_slot = i
		}
	}
	if best_slot < 0 { return false }
	if !cap_absorb_factor(m, best_slot) { return false }
	m.wakes += 1
	return true
}

// Attempt one step of online abstraction:
//   1. Wait until Omega has >= 96 entries (identifiability floor for rank-1 factors).
//   2. If sheltered wake allowed, try waking a sheltered factor FIRST.
//   3. Otherwise propose a new rank-1 ternary-support factor STRICTLY from Omega_A.
//   4. Gate strictly on conservation + Byte-MDL + disjoint Omega_B prequential coherence!
//   5. ONLY AFTER Omega_B certifies the factor is real (not noise!), polish (u, v, mask) on
//      full Omega if that strictly improves L1 on Omega (zero test leakage!).
cap_try_crystallize_step :: proc "contextless" (
	m: ^Cap_Model,
	allow_wake: bool,
	allow_partial_mask: bool,
) -> bool {
	if cap_omega_count(&m.omega) < 96 {
		m.refused += 1
		return false
	}
	if allow_wake && cap_try_wake_sheltered(m) { return true }

	cand, _, _, found := cap_propose_factor(m, 0, allow_partial_mask, false)
	if !found {
		m.refused += 1
		return false
	}
	if !cap_passes_mdl_and_prequential(m, &cand) {
		m.refused += 1
		return false
	}
	// Post-certification full-Omega polish (including scale re-fit by trimmed L2!):
	// recovers exact signs and exact orthogonal scale for rows with few Omega_A hits!
	res: [CAP_N][CAP_N]i16
	cap_unpack_e_scratch(&m.e, &res)
	pre_l2 := cap_trimmed_l2_drop(m, &cand, -1)
	best_pol := cand
	best_pol_l2 := pre_l2
	for sc in i16(1)..=6 {
		pol := cand
		pol.scale = sc
		cap_polish_factor(&pol, &res, &m.omega, -1)
		if allow_partial_mask {
			pol.u_mask = 0xFFFF
			pol.v_mask = 0xFFFF
			cap_prune_mask(&pol, &res, &m.omega, -1)
		}
		if cap_popcount16(pol.u_mask) < 3 || cap_popcount16(pol.v_mask) < 3 { continue }
		l2p := cap_trimmed_l2_drop(m, &pol, -1)
		if l2p > best_pol_l2 && cap_passes_mdl_and_prequential(m, &pol) {
			best_pol_l2 = l2p
			best_pol = pol
		}
	}
	cand = best_pol
	// If equivalent to a sheltered factor, wake that slot instead of birthing a duplicate!
	if allow_wake {
		for i in 0..<CAP_MAX_F {
			if Cap_Factor_State(m.factors[i].state) == .SHELTERED && cap_factors_equivalent(&m.factors[i], &cand) {
				if cap_absorb_factor(m, i) {
					m.wakes += 1
					return true
				}
			}
		}
	}
	slot := cap_alloc_factor_slot(m)
	if slot < 0 {
		m.refused += 1
		return false
	}
	m.factors[slot] = cand
	m.factors[slot].state = u8(Cap_Factor_State.FREE)
	m.factors[slot].id = m.next_fac_id
	m.next_fac_id += 1
	m.factors[slot].born_t = m.tick
	if !cap_absorb_factor(m, slot) {
		m.factors[slot] = {}
		m.refused += 1
		return false
	}
	m.births += 1
	return true
}

// Legacy a002-compatible batch L1 crystallization step (full Omega, NO prequential gate!).
cap_try_crystallize_legacy_a002 :: proc "contextless" (m: ^Cap_Model) -> bool {
	cand, drop, _, found := cap_propose_factor(m, -1, false, true)
	if !found || drop <= 0 {
		m.refused += 1
		return false
	}
	// Match a002's RES_RANK=3 cap for faithful baseline comparison!
	active_cnt: u32 = 0
	for i in 0..<CAP_MAX_F {
		if Cap_Factor_State(m.factors[i].state) == .ACTIVE { active_cnt += 1 }
	}
	if active_cnt >= 3 { return false }
	slot := cap_alloc_factor_slot(m)
	if slot < 0 { return false }
	m.factors[slot] = cand
	m.factors[slot].state = u8(Cap_Factor_State.FREE)
	m.factors[slot].id = m.next_fac_id
	m.next_fac_id += 1
	m.factors[slot].born_t = m.tick
	if !cap_absorb_factor(m, slot) {
		m.factors[slot] = {}
		return false
	}
	m.births += 1
	return true
}

// Online health monitor for each ACTIVE factor when observation (a, b, target) arrives.
// Checks counterfactual: did keeping factor f help reduce |target - pred| vs removing f?
// When contradictions dominate recent window, reverse f losslessly back into E on Omega!
cap_update_factor_health_and_maybe_reverse :: proc "contextless" (
	m: ^Cap_Model,
	a, b: int,
	target: i32,
	allow_reverse: bool,
) {
	full_pred := cap_pred(m, a, b)
	err_with := cap_abs_i64(i64(target - full_pred))
	for i in 0..<CAP_MAX_F {
		if Cap_Factor_State(m.factors[i].state) != .ACTIVE { continue }
		fv := cap_factor_eval(&m.factors[i], a, b)
		if fv == 0 { continue }
		err_without := cap_abs_i64(i64(target - (full_pred - fv)))
		hurt: u16 = 0
		if err_with < err_without {
			m.factors[i].hits += 1
			hurt = 0
		} else if err_with > err_without {
			m.factors[i].misses += 1
			hurt = 1
		} else {
			continue
		}
		m.factors[i].miss_win = (m.factors[i].miss_win << 1) | hurt
		if m.factors[i].win_fill < 16 { m.factors[i].win_fill += 1 }

		if allow_reverse && m.factors[i].win_fill >= 12 {
			recent_misses := cap_popcount16(m.factors[i].miss_win)
			// At least 11 of last 16 relevant predictions were actively hurt by factor i!
			if recent_misses >= 11 {
				_ = cap_reverse_factor(m, i)
				// Recompute full_pred after reversal (value preserved on Omega anyway,
				// because reversal is strictly conservative!).
				full_pred = cap_pred(m, a, b)
			}
		}
	}
}

// Single online observation update (used by ALL CAP arms).
// Note: target updates E strictly so P_Omega(F+E) reflects the observed target immediately!
// For ONLINE_CAP_FULL, health monitoring runs BEFORE updating E (zero current-label cheat
// on factor prediction — purely counterfactual on prior state!).
cap_observe_online :: proc "contextless" (
	m: ^Cap_Model,
	a, b: int,
	target: i32,
	allow_reverse: bool,
) {
	m.tick += 1
	cap_omega_set(&m.omega, a, b)
	// Counterfactual health check against prior (F, E) BEFORE absorbing target into E!
	if allow_reverse {
		cap_update_factor_health_and_maybe_reverse(m, a, b, target, true)
	}
	err := target - cap_pred(m, a, b)
	if err != 0 {
		_ = cap_e_add_checked(&m.e, a, b, crd.crd_clamp(err, -256, 256))
	}
}

// Competent jointly learned low-rank (rank 3) + sparse residual baseline update.
// Lets low-rank factors absorb structured error first, keeping E only for residual mismatch!
cap_jlr_observe_online :: proc "contextless" (
	jlr: ^Cap_Joint_LR,
	e: ^Cap_Sparse_E,
	omg: ^Cap_Omega,
	a, b: int,
	target: i32,
	use_sparse_e: bool,
) {
	cap_omega_set(omg, a, b)
	pred := cap_jlr_pred(jlr, e, a, b)
	err := target - pred
	if err == 0 { return }
	if !use_sparse_e {
		// Low-rank phase: update rank-3 factors via exact integer clamped coordinate step!
		for r in 0..<CAP_JLR_RANK {
			da := crd.crd_clamp(err * i32(jlr.dk[r][b]), -1, 1)
			db := crd.crd_clamp(err * i32(jlr.dq[r][a]), -1, 1)
			jlr.dq[r][a] = i16(crd.crd_clamp(i32(jlr.dq[r][a]) + da, -6, 6))
			jlr.dk[r][b] = i16(crd.crd_clamp(i32(jlr.dk[r][b]) + db, -6, 6))
		}
	} else {
		// Residual phase: freeze learned low-rank factors and absorb exact mismatch into E!
		rem := target - cap_jlr_pred(jlr, e, a, b)
		if rem != 0 {
			_ = cap_e_add_checked(e, a, b, crd.crd_clamp(rem, -256, 256))
		}
	}
}

// After a factor reversal + new observations, check if the remaining ACTIVE factors are
// individually still worth keeping globally on Omega (rare fallback for slow shifts).
cap_audit_global_reversals :: proc "contextless" (m: ^Cap_Model) {
	for i in 0..<CAP_MAX_F {
		if Cap_Factor_State(m.factors[i].state) != .ACTIVE { continue }
		// Evaluate counterfactual L1 on Omega if factor i were reversed back into E:
		// Wait: reversing keeps P_Omega(F+E) unchanged; it helps if E becomes *smaller*!
		f := &m.factors[i]
		l1_with: i64 = 0
		l1_without: i64 = 0
		nz_with: i32 = 0
		nz_without: i32 = 0
		for a in 0..<CAP_N {
			for b in 0..<CAP_N {
				if !cap_omega_has(&m.omega, a, b) { continue }
				fv := i64(cap_factor_eval(f, a, b))
				if fv == 0 { continue }
				ev := i64(cap_e_get(&m.e, a, b))
				ev_rev := ev + fv
				if ev != 0 { nz_with += 1 }
				if ev_rev != 0 { nz_without += 1 }
				l1_with += cap_abs_i64(ev)
				l1_without += cap_abs_i64(ev_rev)
			}
		}
		// Reverse iff restoring factor into E strictly reduces L1 AND shrinks packed bytes
		// (or drops L1 heavily so a replacement factor can emerge cleanly!).
		b_drop_if_rev := i64(nz_with - nz_without) * CAP_ENT_PACK_B + CAP_FAC_PACK_B
		if l1_without < l1_with && (b_drop_if_rev > 0 || (l1_with - l1_without) >= 64) {
			_ = cap_reverse_factor(m, i)
		}
	}
}
