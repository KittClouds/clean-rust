package cap_a002

// ============================================================================
// CAP-a002 (PALINGENESIS) · Pure Integer Kernels
// - Exact sparse residual E (O(n_E), zero dense matrix)
// - Atomic crystallize / reverse / wake with complete rollback on overflow
// - Entropy-aware MDL bit-length gate (scales cleanly across N=16,32,64!)
// - Autonomous support discovery (NO scenario IDs, NO teacher hints!)
// - Exact P_Omega(F' + E') == P_Omega(F + E) conservation verifier
// Live donor: credit/src (crd_clamp)
// Zero floats, zero `do`, zero `/` or `%` inside src/*.odin.
// ============================================================================

import "core:math/bits"
import crd "../../credit/src"

cap2_e_find :: #force_inline proc "contextless" (e: ^Cap2_Sparse_E, a, b: int) -> int {
	ra := u8(a); cb := u8(b)
	for i in 0 ..< int(e.count) {
		if e.row[i] == ra && e.col[i] == cb { return i }
	}
	return -1
}

cap2_e_get :: #force_inline proc "contextless" (e: ^Cap2_Sparse_E, a, b: int) -> i16 {
	pos := cap2_e_find(e, a, b)
	if pos < 0 { return 0 }
	return e.val[pos]
}

cap2_e_set :: proc "contextless" (e: ^Cap2_Sparse_E, a, b: int, nv: i16) -> bool {
	pos := cap2_e_find(e, a, b)
	if nv == 0 {
		if pos >= 0 {
			last := int(e.count) - 1
			e.row[pos] = e.row[last]
			e.col[pos] = e.col[last]
			e.val[pos] = e.val[last]
			e.count = u16(last)
		}
		return true
	}
	if pos >= 0 {
		e.val[pos] = nv
		return true
	}
	if int(e.count) >= CAP2_MAX_E { return false }
	n := int(e.count)
	e.row[n] = u8(a)
	e.col[n] = u8(b)
	e.val[n] = nv
	e.count = u16(n + 1)
	return true
}

cap2_factor_eval :: #force_inline proc "contextless" (f: ^Cap2_Factor, a, b: int) -> i32 {
	ab := u64(1) << uint(a)
	bb := u64(1) << uint(b)
	if (f.u_mask & ab) == 0 || (f.v_mask & bb) == 0 { return 0 }
	ua: i32 = 1 if (f.u_bits & ab) != 0 else -1
	vb: i32 = 1 if (f.v_bits & bb) != 0 else -1
	return i32(f.scale) * ua * vb
}

cap2_pred :: proc "contextless" (m: ^Cap2_Model, a, b: int) -> i32 {
	s := i32(cap2_e_get(&m.e, a, b))
	for i in 0 ..< CAP2_MAX_F {
		if Cap2_Factor_State(m.factors[i].state) == .ACTIVE {
			s += cap2_factor_eval(&m.factors[i], a, b)
		}
	}
	return s
}

// Observe (a, b, target) online, updating E directly and recording Omega.
cap2_observe :: proc "contextless" (m: ^Cap2_Model, a, b: int, target: i32) -> (err: i32, ok: bool) {
	if a < 0 || b < 0 || a >= int(m.n_dim) || b >= int(m.n_dim) { return 0, false }
	cap2_omega_set(&m.omega, a, b)
	p := cap2_pred(m, a, b)
	err = target - p
	cur_e := i32(cap2_e_get(&m.e, a, b))
	ne := crd.crd_clamp(cur_e + err, -32767, 32767)
	ok = cap2_e_set(&m.e, a, b, i16(ne))
	m.tick += 1
	return err, ok
}

// Entropy-aware MDL bit-length of sparse residual E on Omega (no fixed threshold!):
//   Each nonzero entry costs: 2*log2(N) address bits + bitlen(|v|) + 1 sign bit + 1 tag bit.
cap2_mdl_bits_e :: proc "contextless" (m: ^Cap2_Model) -> u64 {
	addr_b := cap2_bitlen_u64(u64(m.n_dim - 1)) * 2
	total: u64 = 0
	for i in 0 ..< int(m.e.count) {
		a := int(m.e.row[i]); b := int(m.e.col[i])
		if !cap2_omega_has(&m.omega, a, b) { continue }
		mag := u64(cap2_abs_i64(i64(m.e.val[i])))
		total += u64(addr_b) + u64(cap2_bitlen_u64(mag)) + 2
	}
	return total
}

// Factor description bit-length: support masks + sign bits + scale + metadata header
cap2_mdl_bits_factor :: proc "contextless" (f: ^Cap2_Factor) -> u64 {
	su := u64(bits.count_ones(f.u_mask))
	sv := u64(bits.count_ones(f.v_mask))
	addr_b := u64(cap2_bitlen_u64(u64(max(1, int(f.n_dim) - 1))))
	return (su + sv) * (addr_b + 1) + u64(cap2_bitlen_u64(u64(cap2_abs_i64(i64(f.scale))))) + 24
}

// Atomic shift of E on Omega by sign * L(a,b). Returns false cleanly with COMPLETE rollback on overflow/capacity!
cap2_atomic_shift_e :: proc "contextless" (m: ^Cap2_Model, f: ^Cap2_Factor, sign: i32) -> bool {
	backup := m.e
	n := int(m.n_dim)
	for a in 0 ..< n {
		row_m := m.omega.rows[a]
		if row_m == 0 { continue }
		for b in 0 ..< n {
			if ((row_m >> uint(b)) & 1) == 0 { continue }
			d := sign * cap2_factor_eval(f, a, b)
			if d == 0 { continue }
			cur := i32(cap2_e_get(&m.e, a, b))
			nv := cur + d
			if nv < -32767 || nv > 32767 {
				m.e = backup
				m.rollbacks += 1
				return false
			}
			if !cap2_e_set(&m.e, a, b, i16(nv)) {
				m.e = backup
				m.rollbacks += 1
				return false
			}
		}
	}
	return true
}

// Exact conservation check across all admitted (a,b) in Omega!
cap2_verify_conservation :: proc "contextless" (m: ^Cap2_Model, before_e: ^Cap2_Sparse_E, f: ^Cap2_Factor, sign: i32) -> u32 {
	drifts: u32 = 0
	n := int(m.n_dim)
	for a in 0 ..< n {
		row_m := m.omega.rows[a]
		if row_m == 0 { continue }
		for b in 0 ..< n {
			if ((row_m >> uint(b)) & 1) == 0 { continue }
			// Before: before_e(a,b); After: m.e(a,b) - sign*L(a,b) must equal before_e(a,b)
			diff := i32(cap2_e_get(&m.e, a, b)) - sign * cap2_factor_eval(f, a, b) - i32(cap2_e_get(before_e, a, b))
			if diff != 0 { drifts += 1 }
		}
	}
	m.conserve_checks += 1
	m.conserve_drifts += drifts
	return drifts
}

// Atomic Crystallize: F' = F + L, E' = E - P_Omega(L)
cap2_crystallize :: proc "contextless" (m: ^Cap2_Model, cand: Cap2_Factor) -> (slot: int, ok: bool) {
	free_idx := -1
	for i in 0 ..< CAP2_MAX_F {
		if Cap2_Factor_State(m.factors[i].state) == .FREE { free_idx = i; break }
	}
	if free_idx < 0 { m.refused += 1; return -1, false }
	before_e := m.e
	f := cand
	f.n_dim = m.n_dim
	if !cap2_atomic_shift_e(m, &f, -1) { m.refused += 1; return -1, false }
	drifts := cap2_verify_conservation(m, &before_e, &f, -1)
	if drifts != 0 {
		m.e = before_e
		m.rollbacks += 1
		return -1, false
	}
	f.state = u8(Cap2_Factor_State.ACTIVE)
	f.id = m.next_fac_id; m.next_fac_id += 1
	f.born_t = u16(m.tick & 0xFFFF)
	f.last_t = f.born_t
	m.factors[free_idx] = f
	m.births += 1
	return free_idx, true
}

// Atomic Reverse / Shelter: F' = F - L, E' = E + P_Omega(L)
cap2_reverse :: proc "contextless" (m: ^Cap2_Model, slot: int) -> bool {
	if slot < 0 || slot >= CAP2_MAX_F { return false }
	if Cap2_Factor_State(m.factors[slot].state) != .ACTIVE { return false }
	before_e := m.e
	f := m.factors[slot]
	if !cap2_atomic_shift_e(m, &f, 1) { return false }
	if cap2_verify_conservation(m, &before_e, &f, 1) != 0 {
		m.e = before_e
		m.rollbacks += 1
		return false
	}
	m.factors[slot].state = u8(Cap2_Factor_State.SHELTERED)
	m.factors[slot].last_t = u16(m.tick & 0xFFFF)
	m.reversals += 1
	return true
}

// Atomic Wake: reactivate a sheltered factor with exact conservation!
cap2_wake :: proc "contextless" (m: ^Cap2_Model, slot: int) -> bool {
	if slot < 0 || slot >= CAP2_MAX_F { return false }
	if Cap2_Factor_State(m.factors[slot].state) != .SHELTERED { return false }
	before_e := m.e
	f := m.factors[slot]
	if !cap2_atomic_shift_e(m, &f, -1) { return false }
	if cap2_verify_conservation(m, &before_e, &f, -1) != 0 {
		m.e = before_e
		m.rollbacks += 1
		return false
	}
	m.factors[slot].state = u8(Cap2_Factor_State.ACTIVE)
	m.factors[slot].last_t = u16(m.tick & 0xFFFF)
	m.wakes += 1
	return true
}

// Autonomous MDL-gated candidate factor discovery (ZERO scenario IDs, ZERO teacher hints!)
cap2_try_autonomous_crystallize :: proc "contextless" (m: ^Cap2_Model) -> (accepted: bool, mdl_saved_bits: i64) {
	if m.e.count < 4 { m.refused += 1; return false, 0 }
	n := int(m.n_dim)
	// 1. Find seed row with largest absolute residual sum on Omega
	best_r := -1
	best_rs: i64 = 0
	for a in 0 ..< n {
		rs: i64 = 0
		for i in 0 ..< int(m.e.count) {
			if int(m.e.row[i]) == a && cap2_omega_has(&m.omega, a, int(m.e.col[i])) {
				rs += cap2_abs_i64(i64(m.e.val[i]))
			}
		}
		if rs > best_rs { best_rs = rs; best_r = a }
	}
	if best_r < 0 { m.refused += 1; return false, 0 }

	// 2. Build candidate ternary v from seed row signs on Omega
	cand: Cap2_Factor
	cand.n_dim = m.n_dim
	mag_sum: i64 = 0
	mag_cnt: i64 = 0
	for i in 0 ..< int(m.e.count) {
		if int(m.e.row[i]) != best_r { continue }
		b := int(m.e.col[i])
		if !cap2_omega_has(&m.omega, best_r, b) { continue }
		v := i64(m.e.val[i])
		if v == 0 { continue }
		cand.v_mask |= u64(1) << uint(b)
		if v > 0 { cand.v_bits |= u64(1) << uint(b) }
		mag_sum += cap2_abs_i64(v)
		mag_cnt += 1
	}
	if mag_cnt < 2 { m.refused += 1; return false, 0 }
	// Median-like scale via shift (zero division!)
	sh := cap2_bitlen_u64(u64(mag_cnt)) - 1
	sc := crd.crd_clamp(i32(mag_sum >> sh), 1, 16384)
	cand.scale = i16(sc)

	// 3. Infer ternary u from row-correlation with v (zero teacher hints!)
	for a in 0 ..< n {
		dot: i64 = 0
		hits: int = 0
		for b in 0 ..< n {
			if ((cand.v_mask >> uint(b)) & 1) == 0 || !cap2_omega_has(&m.omega, a, b) { continue }
			ev := i64(cap2_e_get(&m.e, a, b))
			if ev == 0 { continue }
			vb: i64 = 1 if ((cand.v_bits >> uint(b)) & 1) != 0 else -1
			dot += ev * vb
			hits += 1
		}
		if hits >= 2 {
			if dot > 0 { cand.u_mask |= u64(1) << uint(a); cand.u_bits |= u64(1) << uint(a) }
			else if dot < 0 { cand.u_mask |= u64(1) << uint(a) }
		}
	}
	if bits.count_ones(cand.u_mask) < 2 { m.refused += 1; return false, 0 }

	// 4. Evaluate exact Entropy-Aware MDL bit-length savings + sign-coherence gate (refuses random noise!)
	agree: u64 = 0
	tot_sup: u64 = 0
	for a in 0 ..< n {
		if ((cand.u_mask >> uint(a)) & 1) == 0 { continue }
		for b in 0 ..< n {
			if ((cand.v_mask >> uint(b)) & 1) == 0 || !cap2_omega_has(&m.omega, a, b) { continue }
			ev := i32(cap2_e_get(&m.e, a, b))
			lv := cap2_factor_eval(&cand, a, b)
			if ev == 0 { continue }
			tot_sup += 1
			if (ev > 0 && lv > 0) || (ev < 0 && lv < 0) { agree += 1 }
		}
	}
	obs_rows: u32 = 0
	for a in 0 ..< n { if m.omega.rows[a] != 0 { obs_rows += 1 } }
	// Require >= 75% sign agreement on active support AND >= 50% of observed rows explained!
	if tot_sup < 4 || (agree * 4) < (tot_sup * 3) || (u32(bits.count_ones(cand.u_mask)) * 2) < obs_rows {
		m.refused += 1
		return false, 0
	}
	l1_before: i64 = 0
	for i in 0 ..< int(m.e.count) {
		if cap2_omega_has(&m.omega, int(m.e.row[i]), int(m.e.col[i])) {
			l1_before += cap2_abs_i64(i64(m.e.val[i]))
		}
	}
	bits_before := cap2_mdl_bits_e(m)
	tmp := m^
	if !cap2_atomic_shift_e(&tmp, &cand, -1) { m.refused += 1; return false, 0 }
	l1_after: i64 = 0
	for i in 0 ..< int(tmp.e.count) {
		if cap2_omega_has(&tmp.omega, int(tmp.e.row[i]), int(tmp.e.col[i])) {
			l1_after += cap2_abs_i64(i64(tmp.e.val[i]))
		}
	}
	if (l1_after * 5) >= (l1_before * 2) {
		m.refused += 1
		return false, 0
	}
	bits_after := cap2_mdl_bits_e(&tmp) + cap2_mdl_bits_factor(&cand)
	saved := i64(bits_before) - i64(bits_after)
	if saved <= 0 {
		m.refused += 1
		return false, saved
	}
	_, ok := cap2_crystallize(m, cand)
	return ok, saved
}

// Physical resident & packed byte accounting
cap2_byte_cost :: proc "contextless" (m: ^Cap2_Model) -> (bb: Cap2_Bytes) {
	for i in 0 ..< CAP2_MAX_F {
		st := Cap2_Factor_State(m.factors[i].state)
		if st == .ACTIVE { bb.n_active_f += 1 }
		else if st == .SHELTERED { bb.n_sheltered_f += 1 }
	}
	bb.n_e = u32(m.e.count)
	bb.n_omega = cap2_omega_count(&m.omega)
	bb.packed_payload = bb.n_active_f * 34 + bb.n_e * 4 + u32(m.n_dim) * 8
	bb.resident_total = u32(size_of(Cap2_Model))
	return
}
