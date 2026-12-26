package cap_polygenesis

// ============================================================================
// CAP-POLYGENESIS-a001 · All 5 Prescribed CAP Scientific Branches
//   3.1 CAP-POLY   : Dual candidate pools, top-K, pair & triple coalitions,
//                    exact interaction identity Delta2(A+B) = Delta2(A)+Delta2(B)-2<A,B>,
//                    joint scale optimization, backtracking, rejected reconsideration,
//                    canonical prediction deduplication.
//   3.2 CAP-TOPO   : Ternary support morphogenesis (h_i, n_i, G_i = 2s|h_i| - s^2 n_i),
//                    noncontiguous support, grow/retract/split/merge/recover.
//   3.3 CAP-SUSCEPT: Perturbation susceptibility Delta_ij(delta), gauge-invariant
//                    (invariant under factor permutation & (-u, -v) sign flips).
//   3.4 CAP-CUSTOS : Atomic transactional conservation + exact rollback on injected
//                    mid-tx failures + full lifecycle + LIVE CbWA serialization/reopen!
//   3.5 CAP-METRON : L1, L2, Trimmed-L2, Clipped-Huber, Hybrid-Robust, Causal
//                    Adaptive selection on consistent observation sets (zero priv labels!).
//
// Live frozen donors consumed:
//   - credit/src (crd_clamp, crd_bitlen_u64, crd_sgn)
//   - cbwa-v2/src (seal_generation_envelope, verify_gen_chain_handoff,
//                  reconstitute_from_sealed_generation)
//
// Zero floats, zero `do`, zero scenario-ID leakage into learner!
// ============================================================================

import "core:crypto/sha2"
import "core:math/bits"
import crd  "../../credit/src"
import cbwa "../../cbwa-v2/src"

// ---- O(1) Sparse Residual E with Open-Addressed Hash Index ----

@(private)
e_hash :: #force_inline proc "contextless" (key: u16) -> u32 {
	x := u32(key) * 2654435761
	return (x >> 17) & POLY_HASH_MSK
}

poly_e_find :: #force_inline proc "contextless" (e: ^Poly_Sparse_E, key: u16) -> int {
	slot := e_hash(key)
	for _ in 0 ..< 64 {
		p1 := e.ht_pos_p1[slot]
		if p1 == 0 { return -1 }
		if e.ht_key[slot] == key { return int(p1) - 1 }
		slot = (slot + 1) & POLY_HASH_MSK
	}
	// Fallback exact scan if probe chain ever exceeds 64
	for i in 0 ..< int(e.count) {
		if e.key[i] == key { return i }
	}
	return -1
}

poly_e_get :: #force_inline proc "contextless" (e: ^Poly_Sparse_E, a, b: int) -> i32 {
	pos := poly_e_find(e, u16((a << 7) | b))
	if pos < 0 { return 0 }
	return e.val[pos]
}

@(private)
e_ht_rebuild :: proc "contextless" (e: ^Poly_Sparse_E) {
	e.ht_pos_p1 = {}
	for i in 0 ..< int(e.count) {
		k := e.key[i]
		slot := e_hash(k)
		for e.ht_pos_p1[slot] != 0 { slot = (slot + 1) & POLY_HASH_MSK }
		e.ht_key[slot] = k
		e.ht_pos_p1[slot] = u16(i + 1)
	}
}

poly_e_set :: proc "contextless" (e: ^Poly_Sparse_E, a, b: int, nv: i32) -> bool {
	key := u16((a << 7) | b)
	pos := poly_e_find(e, key)
	if nv == 0 {
		if pos >= 0 {
			last := int(e.count) - 1
			e.key[pos] = e.key[last]
			e.val[pos] = e.val[last]
			e.count = u32(last)
			// Keep hash index exact after swap-delete
			e_ht_rebuild(e)
		}
		return true
	}
	if pos >= 0 {
		e.val[pos] = nv
		return true
	}
	if int(e.count) >= POLY_MAX_E { return false }
	n := int(e.count)
	e.key[n] = key
	e.val[n] = nv
	e.count = u32(n + 1)
	slot := e_hash(key)
	for e.ht_pos_p1[slot] != 0 { slot = (slot + 1) & POLY_HASH_MSK }
	e.ht_key[slot] = key
	e.ht_pos_p1[slot] = u16(n + 1)
	return true
}

poly_omega_has :: #force_inline proc "contextless" (o: ^Poly_Omega, a, b: int) -> bool {
	return mask_get(o.rows[a], b)
}

poly_omega_set :: #force_inline proc "contextless" (o: ^Poly_Omega, a, b: int) {
	if !mask_get(o.rows[a], b) {
		mask_set(&o.rows[a], b)
		o.count += 1
	}
}

poly_init :: proc "contextless" (st: ^Poly_Canonical_State, n_dim: u16, obj: Objective_Kind) {
	st^ = {}
	st.n_dim = n_dim
	st.omega.n_dim = n_dim
	st.active_obj = obj if obj != .OBJ_ADAPTIVE_AUTO else .OBJ_HYBRID_ROBUST
	st.next_fac_id = 1
}

// ---- Ternary Factor Evaluation & Canonical Gauge Normalization ----

poly_factor_eval :: #force_inline proc "contextless" (f: ^Poly_Factor, a, b: int) -> i32 {
	if !mask_get(f.u_mask, a) || !mask_get(f.v_mask, b) { return 0 }
	ua: i32 = 1 if mask_get(f.u_bits, a) else -1
	vb: i32 = 1 if mask_get(f.v_bits, b) else -1
	return f.scale * ua * vb
}

// Canonical sign gauge: scale > 0, and lowest active bit of u_mask has u_bits = 1!
// Guarantees (-u, -v, s) and (u, v, s) map to the EXACT same canonical representation.
poly_canonicalize_factor :: proc "contextless" (f: ^Poly_Factor) {
	if f.scale < 0 {
		f.scale = -f.scale
		f.u_bits[0] = (~f.u_bits[0]) & f.u_mask[0]
		f.u_bits[1] = (~f.u_bits[1]) & f.u_mask[1]
	}
	f.u_bits[0] &= f.u_mask[0]; f.u_bits[1] &= f.u_mask[1]
	f.v_bits[0] &= f.v_mask[0]; f.v_bits[1] &= f.v_mask[1]
	// Find lowest active row index
	first_r := -1
	if f.u_mask[0] != 0 { first_r = int(bits.count_trailing_zeros(f.u_mask[0])) }
	else if f.u_mask[1] != 0 { first_r = 64 + int(bits.count_trailing_zeros(f.u_mask[1])) }
	if first_r >= 0 && !mask_get(f.u_bits, first_r) {
		f.u_bits[0] = (~f.u_bits[0]) & f.u_mask[0]
		f.u_bits[1] = (~f.u_bits[1]) & f.u_mask[1]
		f.v_bits[0] = (~f.v_bits[0]) & f.v_mask[0]
		f.v_bits[1] = (~f.v_bits[1]) & f.v_mask[1]
	}
}

poly_factors_equiv :: proc "contextless" (a_in, b_in: Poly_Factor) -> bool {
	a, b := a_in, b_in
	poly_canonicalize_factor(&a)
	poly_canonicalize_factor(&b)
	return a.scale == b.scale && a.u_mask == b.u_mask && a.v_mask == b.v_mask &&
		a.u_bits == b.u_bits && a.v_bits == b.v_bits
}

poly_pred :: proc "contextless" (st: ^Poly_Canonical_State, a, b: int) -> i32 {
	s := poly_e_get(&st.e, a, b)
	for i in 0 ..< POLY_MAX_F {
		if st.factors[i].state == .ACTIVE {
			s += poly_factor_eval(&st.factors[i], a, b)
		}
	}
	return s
}

poly_unpack_e :: proc "contextless" (st: ^Poly_Canonical_State, out: ^[POLY_MAX_N][POLY_MAX_N]i32) {
	n := int(st.n_dim)
	for a in 0 ..< n {
		for b in 0 ..< n { out[a][b] = 0 }
	}
	for i in 0 ..< int(st.e.count) {
		k := int(st.e.key[i])
		out[k >> 7][k & 0x7F] = st.e.val[i]
	}
}

// ============================================================================
// 3.4 CAP-CUSTOS · Atomic Transactional Conservation & Rollback (Section 2.3)
// ============================================================================

POLY_RES_LIMIT :: i32(1_000_000) // Wide i32 residual guard (explicitly refuses overflow!)

poly_snapshot_omega :: proc "contextless" (st: ^Poly_Canonical_State, out: ^[POLY_MAX_N][POLY_MAX_N]i32) {
	n := int(st.n_dim)
	for a in 0 ..< n {
		for b in 0 ..< n {
			if poly_omega_has(&st.omega, a, b) {
				out[a][b] = poly_pred(st, a, b)
			} else {
				out[a][b] = 0
			}
		}
	}
}

poly_verify_omega :: proc "contextless" (
	st: ^Poly_Canonical_State,
	expected: ^[POLY_MAX_N][POLY_MAX_N]i32,
	diag: ^Poly_Diag_Counters,
) -> u64 {
	drifts: u64 = 0
	n := int(st.n_dim)
	for a in 0 ..< n {
		for b in 0 ..< n {
			if poly_omega_has(&st.omega, a, b) {
				if poly_pred(st, a, b) != expected[a][b] { drifts += 1 }
			}
		}
	}
	diag.conserve_checks += 1
	diag.conserve_drifts += drifts
	return drifts
}

// Atomic multi-factor delta transaction on Omega!
// Applies `delta_f` factors (each with +1 to absorb/crystallize or -1 to reverse/demote).
// `inject_fail_step`: if > 0, simulates a failure AFTER mutating `inject_fail_step` entries of E
// to prove exact atomic rollback restores canonical state bit-for-bit!
poly_tx_apply_factors :: proc "contextless" (
	st: ^Poly_Canonical_State,
	ws: ^Poly_Workspace,
	diag: ^Poly_Diag_Counters,
	facs: []Poly_Factor,
	signs: []i32, // +1 = add to F (subtract from E), -1 = remove from F (add to E)
	slots: []int,
	new_states: []Factor_State,
	inject_fail_step: int = 0,
	max_e_cap: int = POLY_MAX_E,
) -> bool {
	// Save exact canonical state for atomic rollback
	ws.backup_e = st.e
	ws.backup_facs = st.factors
	saved_next_id := st.next_fac_id
	poly_snapshot_omega(st, &ws.snap_omega)

	n := int(st.n_dim)
	mutations := 0
	for k in 0 ..< len(facs) {
		slot := slots[k]
		if slot < 0 || slot >= POLY_MAX_F {
			st.e = ws.backup_e; st.factors = ws.backup_facs; st.next_fac_id = saved_next_id
			diag.tx_capacity_refusals += 1; diag.tx_rollbacks += 1
			return false
		}
		f := facs[k]
		sgn := signs[k] // +1: subtract f from E; -1: add f to E
		for a in 0 ..< n {
			if !mask_get(f.u_mask, a) { continue }
			for b in 0 ..< n {
				if !mask_get(f.v_mask, b) || !poly_omega_has(&st.omega, a, b) { continue }
				lv := poly_factor_eval(&f, a, b)
				if lv == 0 { continue }
				cur := i64(poly_e_get(&st.e, a, b))
				nv := cur - i64(sgn) * i64(lv)
				if nv < -i64(POLY_RES_LIMIT) || nv > i64(POLY_RES_LIMIT) {
					st.e = ws.backup_e; st.factors = ws.backup_facs; st.next_fac_id = saved_next_id
					diag.tx_overflow_refusals += 1; diag.tx_rollbacks += 1
					return false
				}
				if nv != 0 && poly_e_find(&st.e, u16((a << 7) | b)) < 0 && int(st.e.count) >= max_e_cap {
					st.e = ws.backup_e; st.factors = ws.backup_facs; st.next_fac_id = saved_next_id
					diag.tx_capacity_refusals += 1; diag.tx_rollbacks += 1
					return false
				}
				if !poly_e_set(&st.e, a, b, i32(nv)) {
					st.e = ws.backup_e; st.factors = ws.backup_facs; st.next_fac_id = saved_next_id
					diag.tx_capacity_refusals += 1; diag.tx_rollbacks += 1
					return false
				}
				mutations += 1
				if inject_fail_step > 0 && mutations >= inject_fail_step {
					// Injected mid-transaction fault -> MUST restore canonical state identically!
					st.e = ws.backup_e; st.factors = ws.backup_facs; st.next_fac_id = saved_next_id
					diag.tx_rollbacks += 1
					return false
				}
			}
		}
		// Update factor slot state
		st.factors[slot] = f
		st.factors[slot].state = new_states[k]
		st.factors[slot].last_t = st.tick
		st.factors[slot].miss_win = 0
		st.factors[slot].win_fill = 0
		if st.factors[slot].id == 0 {
			st.factors[slot].id = st.next_fac_id
			st.next_fac_id += 1
			st.factors[slot].born_t = st.tick
		}
	}

	// Verify exact conservation P_Omega(F' + E') == P_Omega(F + E)!
	if poly_verify_omega(st, &ws.snap_omega, diag) != 0 {
		st.e = ws.backup_e; st.factors = ws.backup_facs; st.next_fac_id = saved_next_id
		diag.tx_rollbacks += 1
		return false
	}
	diag.tx_commits += 1
	return true
}

// Allocate free or LRU-evicted sheltered slot (NEVER overwrites ACTIVE!)
poly_alloc_slot :: proc "contextless" (st: ^Poly_Canonical_State, diag: ^Poly_Diag_Counters, max_active: int) -> int {
	act_cnt := 0
	for i in 0 ..< POLY_MAX_F {
		if st.factors[i].state == .ACTIVE { act_cnt += 1 }
	}
	if act_cnt >= max_active { return -1 }
	for i in 0 ..< POLY_MAX_F {
		if st.factors[i].state == .FREE || st.factors[i].state == .EVICTED { return i }
	}
	// Evict least-recently-used SHELTERED slot
	best := -1
	best_t := max(u64)
	for i in 0 ..< POLY_MAX_F {
		if st.factors[i].state == .SHELTERED && st.factors[i].last_t <= best_t {
			best_t = st.factors[i].last_t
			best = i
		}
	}
	if best >= 0 {
		st.factors[best] = {}
		st.factors[best].state = .EVICTED
		diag.evictions += 1
	}
	return best
}

// Lifecycle Op: Promotion (crystallize)
poly_op_promote :: proc "contextless" (st: ^Poly_Canonical_State, ws: ^Poly_Workspace, diag: ^Poly_Diag_Counters, cand: Poly_Factor, max_active: int, inject_fail := 0) -> (slot: int, ok: bool) {
	f := cand
	poly_canonicalize_factor(&f)
	f.n_dim = st.n_dim
	slot = poly_alloc_slot(st, diag, max_active)
	if slot < 0 { diag.refused += 1; return -1, false }
	fs := [1]Poly_Factor{f}
	sg := [1]i32{1}
	sl := [1]int{slot}
	ns := [1]Factor_State{.ACTIVE}
	if !poly_tx_apply_factors(st, ws, diag, fs[:], sg[:], sl[:], ns[:], inject_fail) {
		return -1, false
	}
	diag.births += 1
	return slot, true
}

// Lifecycle Op: Demotion / Sheltering (losslessly reverse back into E on Omega!)
poly_op_shelter :: proc "contextless" (st: ^Poly_Canonical_State, ws: ^Poly_Workspace, diag: ^Poly_Diag_Counters, slot: int, inject_fail := 0) -> bool {
	if slot < 0 || slot >= POLY_MAX_F || st.factors[slot].state != .ACTIVE { return false }
	fs := [1]Poly_Factor{st.factors[slot]}
	sg := [1]i32{-1}
	sl := [1]int{slot}
	ns := [1]Factor_State{.SHELTERED}
	if !poly_tx_apply_factors(st, ws, diag, fs[:], sg[:], sl[:], ns[:], inject_fail) { return false }
	diag.reversals += 1
	return true
}

// Lifecycle Op: Awakening a sheltered factor
poly_op_wake :: proc "contextless" (st: ^Poly_Canonical_State, ws: ^Poly_Workspace, diag: ^Poly_Diag_Counters, slot: int, max_active: int, inject_fail := 0) -> bool {
	if slot < 0 || slot >= POLY_MAX_F || st.factors[slot].state != .SHELTERED { return false }
	act := 0
	for i in 0 ..< POLY_MAX_F { if st.factors[i].state == .ACTIVE { act += 1 } }
	if act >= max_active { return false }
	fs := [1]Poly_Factor{st.factors[slot]}
	sg := [1]i32{1}
	sl := [1]int{slot}
	ns := [1]Factor_State{.ACTIVE}
	if !poly_tx_apply_factors(st, ws, diag, fs[:], sg[:], sl[:], ns[:], inject_fail) { return false }
	diag.wakes += 1
	return true
}

// Lifecycle Op: Atomic Replacement (shelter old_slot and promote new_f in ONE atomic transaction!)
poly_op_replace :: proc "contextless" (st: ^Poly_Canonical_State, ws: ^Poly_Workspace, diag: ^Poly_Diag_Counters, old_slot: int, new_f_in: Poly_Factor, max_active: int, inject_fail := 0) -> bool {
	if old_slot < 0 || old_slot >= POLY_MAX_F || st.factors[old_slot].state != .ACTIVE { return false }
	new_f := new_f_in; poly_canonicalize_factor(&new_f); new_f.n_dim = st.n_dim
	new_slot := poly_alloc_slot(st, diag, max_active + 1) // net active count stays unchanged!
	if new_slot < 0 || new_slot == old_slot { return false }
	fs := [2]Poly_Factor{st.factors[old_slot], new_f}
	sg := [2]i32{-1, 1}
	sl := [2]int{old_slot, new_slot}
	ns := [2]Factor_State{.SHELTERED, .ACTIVE}
	if !poly_tx_apply_factors(st, ws, diag, fs[:], sg[:], sl[:], ns[:], inject_fail) { return false }
	diag.replacements += 1
	return true
}

// Lifecycle Op: Atomic Split (split active factor `slot` along disjoint row partition into 2 factors!)
poly_op_split :: proc "contextless" (st: ^Poly_Canonical_State, ws: ^Poly_Workspace, diag: ^Poly_Diag_Counters, slot: int, split_u_mask: Mask128, max_active: int, inject_fail := 0) -> bool {
	if slot < 0 || slot >= POLY_MAX_F || st.factors[slot].state != .ACTIVE { return false }
	old := st.factors[slot]
	u1 := Mask128{old.u_mask[0] & split_u_mask[0], old.u_mask[1] & split_u_mask[1]}
	u2 := Mask128{old.u_mask[0] & ~split_u_mask[0], old.u_mask[1] & ~split_u_mask[1]}
	if mask_pop(u1) < 2 || mask_pop(u2) < 2 { return false }
	s2 := poly_alloc_slot(st, diag, max_active)
	if s2 < 0 || s2 == slot { return false }
	f1 := old; f1.u_mask = u1; f1.id = 0; f1.flags |= 2; poly_canonicalize_factor(&f1)
	f2 := old; f2.u_mask = u2; f2.id = 0; f2.flags |= 2; poly_canonicalize_factor(&f2)
	// Remove old, add f1 and f2 atomically (exact identity f1 + f2 == old -> 0 change to E!)
	fs := [3]Poly_Factor{old, f1, f2}
	sg := [3]i32{-1, 1, 1}
	sl := [3]int{slot, slot, s2}
	ns := [3]Factor_State{.SHELTERED, .ACTIVE, .ACTIVE}
	// Note: slot reused for f1 so old is replaced by f1 and f2 takes s2
	if !poly_tx_apply_factors(st, ws, diag, fs[:], sg[:], sl[:], ns[:], inject_fail) { return false }
	diag.splits += 1
	return true
}

// Lifecycle Op: Atomic Merge (merge two active factors with identical v_mask/v_bits/scale & disjoint u_mask!)
poly_op_merge :: proc "contextless" (st: ^Poly_Canonical_State, ws: ^Poly_Workspace, diag: ^Poly_Diag_Counters, slot_a, slot_b: int, inject_fail := 0) -> bool {
	if slot_a < 0 || slot_b < 0 || slot_a == slot_b || slot_a >= POLY_MAX_F || slot_b >= POLY_MAX_F { return false }
	if st.factors[slot_a].state != .ACTIVE || st.factors[slot_b].state != .ACTIVE { return false }
	fa := st.factors[slot_a]; fb := st.factors[slot_b]
	if fa.scale != fb.scale || fa.v_mask != fb.v_mask || fa.v_bits != fb.v_bits { return false }
	// Disjoint u_mask required for exact lossless merge without changing support!
	if ((fa.u_mask[0] & fb.u_mask[0]) | (fa.u_mask[1] & fb.u_mask[1])) != 0 { return false }
	fm := fa
	fm.u_mask = {fa.u_mask[0] | fb.u_mask[0], fa.u_mask[1] | fb.u_mask[1]}
	fm.u_bits = {fa.u_bits[0] | fb.u_bits[0], fa.u_bits[1] | fb.u_bits[1]}
	fm.id = 0; fm.flags |= 4
	poly_canonicalize_factor(&fm)
	fs := [3]Poly_Factor{fa, fb, fm}
	sg := [3]i32{-1, -1, 1}
	sl := [3]int{slot_a, slot_b, slot_a}
	ns := [3]Factor_State{.FREE, .FREE, .ACTIVE}
	if !poly_tx_apply_factors(st, ws, diag, fs[:], sg[:], sl[:], ns[:], inject_fail) { return false }
	diag.merges += 1
	return true
}

// ---- Live CbWA Serialization, Envelope Sealing & Reconstitution (Section 3.4 & Preflight 8) ----

@(private)
put_u16_le :: #force_inline proc "contextless" (b: []u8, off: ^int, v: u16) {
	b[off^] = u8(v & 0xFF); b[off^ + 1] = u8((v >> 8) & 0xFF); off^ += 2
}
@(private)
put_u32_le :: #force_inline proc "contextless" (b: []u8, off: ^int, v: u32) {
	for i in 0 ..< 4 { b[off^ + i] = u8((v >> uint(i * 8)) & 0xFF) }; off^ += 4
}
@(private)
put_u64_le :: #force_inline proc "contextless" (b: []u8, off: ^int, v: u64) {
	for i in 0 ..< 8 { b[off^ + i] = u8((v >> uint(i * 8)) & 0xFF) }; off^ += 8
}
@(private)
get_u16_le :: #force_inline proc "contextless" (b: []u8, off: ^int) -> (v: u16) {
	v = u16(b[off^]) | (u16(b[off^ + 1]) << 8); off^ += 2; return
}
@(private)
get_u32_le :: #force_inline proc "contextless" (b: []u8, off: ^int) -> (v: u32) {
	for i in 0 ..< 4 { v |= u32(b[off^ + i]) << uint(i * 8) }; off^ += 4; return
}
@(private)
get_u64_le :: #force_inline proc "contextless" (b: []u8, off: ^int) -> (v: u64) {
	for i in 0 ..< 8 { v |= u64(b[off^ + i]) << uint(i * 8) }; off^ += 8; return
}

poly_sha256 :: proc(data: []u8) -> (d: [32]u8) {
	ctx: sha2.Context_256
	sha2.init_256(&ctx)
	if len(data) > 0 { sha2.update(&ctx, data) }
	sha2.final(&ctx, d[:])
	return d
}

// Compact canonical binary serialization of Poly_Canonical_State (explicit little-endian, zero struct padding!)
poly_serialize_state :: proc(st: ^Poly_Canonical_State, buf: []u8) -> (n_bytes: int, ok: bool) {
	need := 64 + POLY_MAX_F * 112 + int(st.n_dim) * 16 + int(st.e.count) * 6
	if len(buf) < need { return 0, false }
	off := 0
	put_u32_le(buf, &off, POLY_MAGIC)
	put_u16_le(buf, &off, st.n_dim)
	buf[off] = u8(st.active_obj); off += 1
	buf[off] = 0; off += 1
	put_u64_le(buf, &off, st.tick)
	put_u64_le(buf, &off, st.next_fac_id)
	put_u32_le(buf, &off, st.e.count)
	put_u32_le(buf, &off, st.omega.count)
	for i in 0 ..< 5 { put_u64_le(buf, &off, st.obj_preq_err[i]); put_u64_le(buf, &off, st.obj_preq_cnt[i]) }
	for i in 0 ..< POLY_MAX_F {
		f := &st.factors[i]
		put_u64_le(buf, &off, f.u_mask[0]); put_u64_le(buf, &off, f.u_mask[1])
		put_u64_le(buf, &off, f.u_bits[0]); put_u64_le(buf, &off, f.u_bits[1])
		put_u64_le(buf, &off, f.v_mask[0]); put_u64_le(buf, &off, f.v_mask[1])
		put_u64_le(buf, &off, f.v_bits[0]); put_u64_le(buf, &off, f.v_bits[1])
		put_u32_le(buf, &off, u32(f.scale))
		buf[off] = u8(f.state); off += 1
		buf[off] = f.flags; off += 1
		buf[off] = f.win_fill; off += 1
		buf[off] = 0; off += 1
		put_u64_le(buf, &off, f.id); put_u64_le(buf, &off, f.born_t); put_u64_le(buf, &off, f.last_t)
		put_u64_le(buf, &off, f.hits); put_u64_le(buf, &off, f.misses)
		put_u32_le(buf, &off, f.miss_win); put_u16_le(buf, &off, f.n_dim)
	}
	for a in 0 ..< int(st.n_dim) {
		put_u64_le(buf, &off, st.omega.rows[a][0])
		put_u64_le(buf, &off, st.omega.rows[a][1])
	}
	for i in 0 ..< int(st.e.count) {
		put_u16_le(buf, &off, st.e.key[i])
		put_u32_le(buf, &off, u32(st.e.val[i]))
	}
	return off, true
}

poly_deserialize_state :: proc(buf: []u8, st: ^Poly_Canonical_State) -> bool {
	if len(buf) < 64 { return false }
	st^ = {}
	off := 0
	if get_u32_le(buf, &off) != POLY_MAGIC { return false }
	st.n_dim = get_u16_le(buf, &off)
	st.omega.n_dim = st.n_dim
	st.active_obj = Objective_Kind(buf[off]); off += 1
	off += 1
	st.tick = get_u64_le(buf, &off)
	st.next_fac_id = get_u64_le(buf, &off)
	e_cnt := get_u32_le(buf, &off)
	st.omega.count = get_u32_le(buf, &off)
	for i in 0 ..< 5 { st.obj_preq_err[i] = get_u64_le(buf, &off); st.obj_preq_cnt[i] = get_u64_le(buf, &off) }
	for i in 0 ..< POLY_MAX_F {
		f := &st.factors[i]
		f.u_mask[0] = get_u64_le(buf, &off); f.u_mask[1] = get_u64_le(buf, &off)
		f.u_bits[0] = get_u64_le(buf, &off); f.u_bits[1] = get_u64_le(buf, &off)
		f.v_mask[0] = get_u64_le(buf, &off); f.v_mask[1] = get_u64_le(buf, &off)
		f.v_bits[0] = get_u64_le(buf, &off); f.v_bits[1] = get_u64_le(buf, &off)
		f.scale = i32(get_u32_le(buf, &off))
		f.state = Factor_State(buf[off]); off += 1
		f.flags = buf[off]; off += 1
		f.win_fill = buf[off]; off += 1
		off += 1
		f.id = get_u64_le(buf, &off); f.born_t = get_u64_le(buf, &off); f.last_t = get_u64_le(buf, &off)
		f.hits = get_u64_le(buf, &off); f.misses = get_u64_le(buf, &off)
		f.miss_win = get_u32_le(buf, &off); f.n_dim = get_u16_le(buf, &off)
	}
	for a in 0 ..< int(st.n_dim) {
		st.omega.rows[a][0] = get_u64_le(buf, &off)
		st.omega.rows[a][1] = get_u64_le(buf, &off)
	}
	if e_cnt > POLY_MAX_E { return false }
	st.e.count = e_cnt
	for i in 0 ..< int(e_cnt) {
		st.e.key[i] = get_u16_le(buf, &off)
		st.e.val[i] = i32(get_u32_le(buf, &off))
	}
	e_ht_rebuild(&st.e)
	return true
}

// ACTUAL LIVE CbWA CONTINUATION SEAL & REOPEN ROUND-TRIP!
poly_cbwa_seal_and_reopen :: proc(
	st: ^Poly_Canonical_State,
	diag: ^Poly_Diag_Counters,
	out_st: ^Poly_Canonical_State,
) -> (ok: bool, ser_bytes: u64) {
	buf := make([]u8, 131072)
	defer delete(buf)
	n_b, sok := poly_serialize_state(st, buf)
	if !sok { return false, 0 }
	ser_bytes = u64(n_b)
	payload := buf[:n_b]
	dig := poly_sha256(payload)

	act_cnt: u32 = 0
	for i in 0 ..< POLY_MAX_F { if st.factors[i].state == .ACTIVE { act_cnt += 1 } }

	contract := cbwa.Continuation_Contract{
		gen_id                       = 1,
		contract_tier                = .Revision_Capable_Crystal,
		capability_loss_mask         = 0,
		continuation_err_bound_micro = 0,
		event_count                  = st.tick,
		max_causal_height            = u32(min(st.tick, u64(0xFFFF_FFFF))),
		live_root_count              = st.omega.count,
		active_law_count             = act_cnt,
		model_summary_digest         = dig,
		proof_frontier_digest        = dig,
		generation_state_digest      = dig,
		declared_menu_digest         = dig,
		cold_history_digest          = dig,
	}
	zero_dig: [32]u8
	sealed, sv := cbwa.seal_generation_envelope(contract, 0, zero_dig)
	diag.donor_cbwa_calls += 1
	if sv != .Ok { return false, ser_bytes }

	hv := cbwa.verify_gen_chain_handoff(&sealed, .Revision_Capable_Crystal, 0, zero_dig)
	diag.donor_cbwa_calls += 1
	if hv != .Ok { return false, ser_bytes }

	rec := [1]cbwa.Cold_History_Record{
		{event_id = 1, causal_height = 1, offset = 0, byte_count = u32(n_b), digest = dig},
	}
	crystal := cbwa.Cold_History_Crystal_View{
		gen_id         = 1,
		archive_digest = dig,
		bytes          = payload,
		records        = rec[:],
	}
	ev_ids := [1]u64{1}
	views: [1]cbwa.History_Record_View
	written, rst := cbwa.reconstitute_from_sealed_generation(&sealed, &crystal, ev_ids[:], views[:])
	diag.donor_cbwa_calls += 1
	if rst != .Ok || written != 1 { return false, ser_bytes }

	ok = poly_deserialize_state(views[0].bytes, out_st)
	return ok, ser_bytes
}

// ============================================================================
// 3.5 CAP-METRON · Consistent-Support Objectives (L1, L2, TrimL2, Clipped, Hybrid)
// ============================================================================

// Pointwise loss on ONE residual r under objective `obj`.
// CRITICAL (Section 3.5): Every candidate comparison evaluates ALL points in the
// SAME observation set Omega_S (never dropping points between candidates!).
// Trimmed/Clipped objectives cap per-point penalty at a constant ceiling `trim^2`
// rather than excluding points from the sum!
poly_point_loss :: #force_inline proc "contextless" (
	r: i64,
	obj: Objective_Kind,
	trim_thr: i64,
	clip_d: i64,
) -> i64 {
	ar := poly_abs64(r)
	switch obj {
	case .OBJ_L1:
		return ar
	case .OBJ_L2:
		return ar * ar
	case .OBJ_TRIMMED_L2:
		// Consistent-support Winsorized/capped L2: saturates at trim_thr^2 for |r| > trim_thr!
		c := trim_thr if ar > trim_thr else ar
		return c * c
	case .OBJ_CLIPPED_HUBER:
		// Exact integer Huber (scaled by 2): r^2 for |r| <= d, 2*d*|r| - d^2 for |r| > d
		if ar <= clip_d { return ar * ar }
		return 2 * clip_d * ar - clip_d * clip_d
	case .OBJ_HYBRID_ROBUST, .OBJ_ADAPTIVE_AUTO:
		// Hybrid robust: exact Huber core + Winsorized outer cap at 2*trim_thr
		c := (2 * trim_thr) if ar > (2 * trim_thr) else ar
		if c <= clip_d { return c * c }
		return 2 * clip_d * c - clip_d * clip_d
	}
	return ar
}

// Score objective drop on consistent observation set (split_filter: -1=all, 0=Omega_A, 1=Omega_B)
poly_score_obj_drop :: proc "contextless" (
	res: ^[POLY_MAX_N][POLY_MAX_N]i32,
	omg: ^Poly_Omega,
	f: ^Poly_Factor,
	obj: Objective_Kind,
	trim_thr, clip_d: i64,
	split_filter: int,
) -> (obj_drop: i64, l1_drop: i64, l2_drop: i64, nz_delta: i64, active_obs: u32) {
	n := int(omg.n_dim)
	for a in 0 ..< n {
		if !mask_get(f.u_mask, a) { continue }
		ua: i64 = 1 if mask_get(f.u_bits, a) else -1
		for b in 0 ..< n {
			if !mask_get(f.v_mask, b) || !poly_omega_has(omg, a, b) { continue }
			if split_filter >= 0 && int(poly_split_half(a, b)) != split_filter { continue }
			vb: i64 = 1 if mask_get(f.v_bits, b) else -1
			ev := i64(res[a][b])
			fv := i64(f.scale) * ua * vb
			nv := ev - fv
			active_obs += 1
			if ev != 0 && nv == 0 { nz_delta += 1 }
			else if ev == 0 && nv != 0 { nz_delta -= 1 }
			l1_drop += poly_abs64(ev) - poly_abs64(nv)
			l2_drop += ev * ev - nv * nv
			obj_drop += poly_point_loss(ev, obj, trim_thr, clip_d) - poly_point_loss(nv, obj, trim_thr, clip_d)
		}
	}
	return
}

// Exact interaction identity (Section 3.1):
//   Delta_2(A + B) = Delta_2(A) + Delta_2(B) - 2 * <A, B>_Omega
poly_inner_product_omega :: proc "contextless" (
	omg: ^Poly_Omega,
	fa, fb: ^Poly_Factor,
	split_filter: int,
) -> (ip: i64) {
	n := int(omg.n_dim)
	um := Mask128{fa.u_mask[0] & fb.u_mask[0], fa.u_mask[1] & fb.u_mask[1]}
	vm := Mask128{fa.v_mask[0] & fb.v_mask[0], fa.v_mask[1] & fb.v_mask[1]}
	if (um[0] | um[1]) == 0 || (vm[0] | vm[1]) == 0 { return 0 }
	for a in 0 ..< n {
		if !mask_get(um, a) { continue }
		ua: i64 = 1 if mask_get(fa.u_bits, a) else -1
		ub: i64 = 1 if mask_get(fb.u_bits, a) else -1
		for b in 0 ..< n {
			if !mask_get(vm, b) || !poly_omega_has(omg, a, b) { continue }
			if split_filter >= 0 && int(poly_split_half(a, b)) != split_filter { continue }
			va: i64 = 1 if mask_get(fa.v_bits, b) else -1
			vb: i64 = 1 if mask_get(fb.v_bits, b) else -1
			ip += (i64(fa.scale) * ua * va) * (i64(fb.scale) * ub * vb)
		}
	}
	return ip
}

// Exact cooperative pair score (for L2: matches Delta2(A)+Delta2(B)-2<A,B>_Omega; also computes exact obj_drop!)
poly_score_pair_exact :: proc "contextless" (
	res: ^[POLY_MAX_N][POLY_MAX_N]i32,
	omg: ^Poly_Omega,
	fa, fb: ^Poly_Factor,
	obj: Objective_Kind,
	trim_thr, clip_d: i64,
	split_filter: int,
) -> (obj_drop: i64, l1_drop: i64, l2_drop: i64, nz_delta: i64) {
	n := int(omg.n_dim)
	um := Mask128{fa.u_mask[0] | fb.u_mask[0], fa.u_mask[1] | fb.u_mask[1]}
	vm := Mask128{fa.v_mask[0] | fb.v_mask[0], fa.v_mask[1] | fb.v_mask[1]}
	for a in 0 ..< n {
		if !mask_get(um, a) { continue }
		for b in 0 ..< n {
			if !mask_get(vm, b) || !poly_omega_has(omg, a, b) { continue }
			if split_filter >= 0 && int(poly_split_half(a, b)) != split_filter { continue }
			fv := i64(poly_factor_eval(fa, a, b)) + i64(poly_factor_eval(fb, a, b))
			if fv == 0 { continue }
			ev := i64(res[a][b])
			nv := ev - fv
			if ev != 0 && nv == 0 { nz_delta += 1 }
			else if ev == 0 && nv != 0 { nz_delta -= 1 }
			l1_drop += poly_abs64(ev) - poly_abs64(nv)
			l2_drop += ev * ev - nv * nv
			obj_drop += poly_point_loss(ev, obj, trim_thr, clip_d) - poly_point_loss(nv, obj, trim_thr, clip_d)
		}
	}
	return
}

// Exact cooperative triple score on consistent Omega split
poly_score_triple_exact :: proc "contextless" (
	res: ^[POLY_MAX_N][POLY_MAX_N]i32,
	omg: ^Poly_Omega,
	fa, fb, fc: ^Poly_Factor,
	obj: Objective_Kind,
	trim_thr, clip_d: i64,
	split_filter: int,
) -> (obj_drop: i64, l1_drop: i64, l2_drop: i64) {
	n := int(omg.n_dim)
	um := Mask128{fa.u_mask[0] | fb.u_mask[0] | fc.u_mask[0], fa.u_mask[1] | fb.u_mask[1] | fc.u_mask[1]}
	vm := Mask128{fa.v_mask[0] | fb.v_mask[0] | fc.v_mask[0], fa.v_mask[1] | fb.v_mask[1] | fc.v_mask[1]}
	for a in 0 ..< n {
		if !mask_get(um, a) { continue }
		for b in 0 ..< n {
			if !mask_get(vm, b) || !poly_omega_has(omg, a, b) { continue }
			if split_filter >= 0 && int(poly_split_half(a, b)) != split_filter { continue }
			fv := i64(poly_factor_eval(fa, a, b)) + i64(poly_factor_eval(fb, a, b)) + i64(poly_factor_eval(fc, a, b))
			if fv == 0 { continue }
			ev := i64(res[a][b])
			nv := ev - fv
			l1_drop += poly_abs64(ev) - poly_abs64(nv)
			l2_drop += ev * ev - nv * nv
			obj_drop += poly_point_loss(ev, obj, trim_thr, clip_d) - poly_point_loss(nv, obj, trim_thr, clip_d)
		}
	}
	return
}

// ============================================================================
// 3.2 CAP-TOPO · Support Morphogenesis (Exact Support-Relative Gain G_i!)
//   h_i = sum_{j in Omega_i} E_{ij} v_j
//   n_i = sum_{j in Omega_i} v_j^2
//   G_i = 2 * s * |h_i| - s^2 * n_i
// Allows rows/cols to GROW, RETRACT, and RECOVER noncontiguous support!
// ============================================================================
poly_topo_morph_step :: proc "contextless" (
	f: ^Poly_Factor,
	res: ^[POLY_MAX_N][POLY_MAX_N]i32,
	omg: ^Poly_Omega,
	cfg: Poly_Config,
	split_filter: int,
	allow_support_change: bool,
) {
	n := int(omg.n_dim)
	s := i64(f.scale)
	lam := cfg.row_gain_lambda
	trim := i64(cfg.trim_thresh)

	for _ in 0 ..< 3 {
		changed := false
		// Update row signs & ternary support via exact G_i = 2*s*|h_i| - s^2*n_i!
		for a in 0 ..< n {
			h_i: i64 = 0
			n_i: i64 = 0
			for b in 0 ..< n {
				if !mask_get(f.v_mask, b) || !poly_omega_has(omg, a, b) { continue }
				if split_filter >= 0 && int(poly_split_half(a, b)) != split_filter { continue }
				ev := i64(res[a][b])
				// Robust outlier clamp when using robust objective
				if cfg.objective != .OBJ_L2 && trim > 0 {
					ev = i64(crd.crd_clamp(i32(ev), i32(-2 * trim), i32(2 * trim)))
				}
				vb: i64 = 1 if mask_get(f.v_bits, b) else -1
				h_i += ev * vb
				n_i += 1
			}
			if n_i == 0 {
				if allow_support_change && mask_get(f.u_mask, a) { mask_clr(&f.u_mask, a); changed = true }
				continue
			}
			g_i := 2 * s * poly_abs64(h_i) - s * s * n_i
			if allow_support_change {
				want_on := g_i > lam
				if want_on != mask_get(f.u_mask, a) {
					if want_on { mask_set(&f.u_mask, a) } else { mask_clr(&f.u_mask, a) }
					changed = true
				}
			}
			if mask_get(f.u_mask, a) {
				want_pos := h_i >= 0
				if want_pos != mask_get(f.u_bits, a) {
					if want_pos { mask_set(&f.u_bits, a) } else { mask_clr(&f.u_bits, a) }
					changed = true
				}
			}
		}

		// Update column signs & ternary support symmetrically via G_j = 2*s*|h_j| - s^2*n_j!
		for b in 0 ..< n {
			h_j: i64 = 0
			n_j: i64 = 0
			for a in 0 ..< n {
				if !mask_get(f.u_mask, a) || !poly_omega_has(omg, a, b) { continue }
				if split_filter >= 0 && int(poly_split_half(a, b)) != split_filter { continue }
				ev := i64(res[a][b])
				if cfg.objective != .OBJ_L2 && trim > 0 {
					ev = i64(crd.crd_clamp(i32(ev), i32(-2 * trim), i32(2 * trim)))
				}
				ua: i64 = 1 if mask_get(f.u_bits, a) else -1
				h_j += ev * ua
				n_j += 1
			}
			if n_j == 0 {
				if allow_support_change && mask_get(f.v_mask, b) { mask_clr(&f.v_mask, b); changed = true }
				continue
			}
			g_j := 2 * s * poly_abs64(h_j) - s * s * n_j
			if allow_support_change {
				want_on := g_j > lam
				if want_on != mask_get(f.v_mask, b) {
					if want_on { mask_set(&f.v_mask, b) } else { mask_clr(&f.v_mask, b) }
					changed = true
				}
			}
			if mask_get(f.v_mask, b) {
				want_pos := h_j >= 0
				if want_pos != mask_get(f.v_bits, b) {
					if want_pos { mask_set(&f.v_bits, b) } else { mask_clr(&f.v_bits, b) }
					changed = true
				}
			}
		}

		// Joint scale re-estimate on current support: s* = round(sum(E_ij u_i v_j) / n_obs)!
		num: i64 = 0
		den: i64 = 0
		for a in 0 ..< n {
			if !mask_get(f.u_mask, a) { continue }
			ua: i64 = 1 if mask_get(f.u_bits, a) else -1
			for b in 0 ..< n {
				if !mask_get(f.v_mask, b) || !poly_omega_has(omg, a, b) { continue }
				if split_filter >= 0 && int(poly_split_half(a, b)) != split_filter { continue }
				ev := i64(res[a][b])
				if cfg.objective != .OBJ_L2 && trim > 0 && poly_abs64(ev) > 2 * trim { continue }
				vb: i64 = 1 if mask_get(f.v_bits, b) else -1
				num += ev * ua * vb
				den += 1
			}
		}
		if den > 0 {
			an := poly_abs64(num)
			ns := i32((an + (den >> 1)) / den)
			ns = crd.crd_clamp(ns, 1, cfg.max_scale)
			if ns != f.scale {
				f.scale = ns
				s = i64(ns)
				changed = true
			}
		}
		if !changed { break }
	}
	poly_canonicalize_factor(f)
}

// ============================================================================
// Support-Relative MDL + Disjoint-Split Prequential Admission Gate!
// NO fixed global threshold like l1_b < 28 that kills weak local blocks!
// Scales automatically with support size (su, sv) AND matrix dimension N!
// ============================================================================
poly_factor_mdl_bits :: proc "contextless" (f: ^Poly_Factor, n_dim: u16) -> i64 {
	su := i64(mask_pop(f.u_mask))
	sv := i64(mask_pop(f.v_mask))
	// Each active row/col index + sign costs ~log2(N)+1 bits (or 2 bits if dense full mask)
	n_i := i64(n_dim)
	bits_u := 2 * n_i if su * 2 >= n_i else su * (i64(crd.crd_bitlen_u64(u64(n_dim))) + 1)
	bits_v := 2 * n_i if sv * 2 >= n_i else sv * (i64(crd.crd_bitlen_u64(u64(n_dim))) + 1)
	return bits_u + bits_v + i64(crd.crd_bitlen_u64(u64(max(i32(1), f.scale)))) + 16
}

// Support-relative exact integer binomial tail gate on out-of-sample Omega_B!
// Counts EVERY Omega_B cell where pred != 0 (so predicting nonzero on E==0 counts as mismatch!).
// Requires >= 65% sign agreement AND z^2 = (2*agree - tot)^2 / tot >= 15 (>= 3.87 sigma against p=0.5,
// >= 4.5 sigma on S2 pure noise where P(E==0)=1/9!), refusing noise while passing small true blocks!
poly_coherence_gate_b :: proc "contextless" (agree_b, tot_b: u64) -> bool {
	if tot_b < 8 { return false }
	if agree_b * 2 <= tot_b { return false }
	if agree_b * 20 < tot_b * 13 { return false }
	d := 2 * agree_b - tot_b
	if d * d >= 15 * tot_b { return true }
	// Exact small-support binomial tail (near p=1 where Gaussian d^2/n underestimates exact KL!):
	// tot>=11 with 0 mismatches -> exact p <= 2^-11 = 0.00049 (on S2 with p=4/9: 0.00013!)
	// tot>=14 with <=1 mismatch -> exact p <= 15*2^-14 = 0.00092 (on S2: 0.00020!)
	if tot_b >= 11 && agree_b == tot_b { return true }
	if tot_b >= 14 && (tot_b - agree_b) <= 1 { return true }
	return false
}

// Admission gate for a single factor on observed Omega_A vs disjoint Omega_B!
// Purely evidence-driven (ZERO scenario IDs, ZERO planted rank!).
poly_admits_single :: proc "contextless" (
	res: ^[POLY_MAX_N][POLY_MAX_N]i32,
	omg: ^Poly_Omega,
	f: ^Poly_Factor,
	cfg: Poly_Config,
	obj: Objective_Kind,
) -> (admitted: bool, score_full: i64) {
	su := mask_pop(f.u_mask)
	sv := mask_pop(f.v_mask)
	if su < u32(cfg.min_support) || sv < u32(cfg.min_support) { return false, 0 }
	if f.scale <= 0 { return false, 0 }

	da, l1a, _, _, obs_a := poly_score_obj_drop(res, omg, f, obj, i64(cfg.trim_thresh), i64(cfg.clip_delta), 0)
	db, l1b, _, _, obs_b := poly_score_obj_drop(res, omg, f, obj, i64(cfg.trim_thresh), i64(cfg.clip_delta), 1)
	if obs_a < 6 || obs_b < 8 { return false, 0 }
	if da <= 0 || db <= 0 || l1a <= 0 || l1b <= 0 { return false, 0 }

	n := int(omg.n_dim)
	agree_b: u64 = 0
	tot_b: u64 = 0
	for a in 0 ..< n {
		if !mask_get(f.u_mask, a) { continue }
		ua: i32 = 1 if mask_get(f.u_bits, a) else -1
		for b in 0 ..< n {
			if !mask_get(f.v_mask, b) || !poly_omega_has(omg, a, b) { continue }
			if poly_split_half(a, b) != 1 { continue }
			vb: i32 = 1 if mask_get(f.v_bits, b) else -1
			lv := f.scale * ua * vb
			tot_b += 1
			ev := res[a][b]
			if (ev > 0 && lv > 0) || (ev < 0 && lv < 0) { agree_b += 1 }
		}
	}
	if !poly_coherence_gate_b(agree_b, tot_b) { return false, 0 }

	// Scale-invariant support-relative L1 reduction floor on Omega_B
	if l1b * 4 < i64(f.scale) * i64(tot_b) { return false, 0 }
	min_l1_b := max(i64(su + sv) / 2, i64(tot_b) / 3)
	if l1b < min_l1_b { return false, 0 }

	// Approximate integer MDL check: bits saved from normalized L1 reduction vs factor description bits
	fac_bits := poly_factor_mdl_bits(f, omg.n_dim)
	est_saved_bits := (l1a + l1b) * 2 - fac_bits
	if est_saved_bits <= cfg.mdl_margin_bits { return false, 0 }

	return true, da + db
}

// ============================================================================
// 3.1 CAP-POLY · Dual Candidate Pools + Cooperative Pair & Triple Coalitions
// ============================================================================

@(private)
pool_insert :: proc "contextless" (arr: []Poly_Candidate, cnt: ^int, cap: int, c: Poly_Candidate) {
	// Canonical deduplication inside pool
	for i in 0 ..< cnt^ {
		if poly_factors_equiv(arr[i].f, c.f) {
			if c.score_a > arr[i].score_a { arr[i] = c }
			return
		}
	}
	if cnt^ < cap {
		arr[cnt^] = c
		cnt^ += 1
		return
	}
	worst := 0
	for i in 1 ..< cnt^ {
		if arr[i].score_a < arr[worst].score_a { worst = i }
	}
	if c.score_a > arr[worst].score_a { arr[worst] = c }
}

// Check if candidate's prediction on Omega is already identically covered by an existing active factor
poly_is_redundant_prediction :: proc "contextless" (st: ^Poly_Canonical_State, cand: ^Poly_Factor) -> bool {
	for i in 0 ..< POLY_MAX_F {
		if st.factors[i].state == .ACTIVE && poly_factors_equiv(st.factors[i], cand^) { return true }
	}
	return false
}

// Build Dual Candidate Pools strictly from Omega_A (Pool A: global/dominant; Pool B: local/small-core!)
poly_populate_dual_pools :: proc "contextless" (
	st: ^Poly_Canonical_State,
	ws: ^Poly_Workspace,
	diag: ^Poly_Diag_Counters,
	cfg: Poly_Config,
	obj: Objective_Kind,
) {
	ws.pools.cnt_a = 0
	ws.pools.cnt_b = 0
	n := int(st.n_dim)
	full := mask_full(n)
	cap_k := clamp(int(cfg.pool_k), 4, POLY_POOL_CAP)

	// Subsample seed rows cleanly (~16 seeds across N=16,32,64,128; deterministic stride!)
	r_step := 1 if n <= 16 else (2 if n <= 32 else (4 if n <= 64 else 8))

	for regime in 0 ..< 3 {
		// regime 0 -> Pool A (dominant/global); regime 1 -> Pool B (local/small-core); regime 2 -> Pool B (pure sign)
		for seed_r := 0; seed_r < n; seed_r += r_step {
			vb: Mask128
			vm: Mask128
			nz_cnt := 0
			mag_sum: i64 = 0
			for b in 0 ..< n {
				if !poly_omega_has(&st.omega, seed_r, b) || poly_split_half(seed_r, b) != 0 { continue }
				ev := ws.res[seed_r][b]
				if ev == 0 { continue }
				if regime == 1 && poly_abs64(i64(ev)) > i64(cfg.trim_thresh) { continue }
				mask_set(&vm, b)
				if ev > 0 { mask_set(&vb, b) }
				nz_cnt += 1
				mag_sum += poly_abs64(i64(ev))
			}
			if nz_cnt < int(cfg.min_support) { continue }

			cand: Poly_Factor
			cand.n_dim = st.n_dim
			cand.u_mask = full
			cand.v_mask = full if regime == 0 else vm
			cand.v_bits = vb
			sc := i32(max(i64(1), mag_sum / i64(nz_cnt)))
			cand.scale = crd.crd_clamp(sc, 1, cfg.max_scale)
			diag.donor_crd_calls += 1

			// Run CAP-TOPO alternating coordinate & support morphogenesis on Omega_A!
			allow_morph := cfg.enable_topo_morph && (regime != 0)
			poly_topo_morph_step(&cand, &ws.res, &st.omega, cfg, 0, allow_morph)
			if mask_pop(cand.u_mask) < u32(cfg.min_support) || mask_pop(cand.v_mask) < u32(cfg.min_support) { continue }

			da, _, l2a, _, _ := poly_score_obj_drop(&ws.res, &st.omega, &cand, obj, i64(cfg.trim_thresh), i64(cfg.clip_delta), 0)
			db, _, _, _, _   := poly_score_obj_drop(&ws.res, &st.omega, &cand, obj, i64(cfg.trim_thresh), i64(cfg.clip_delta), 1)
			diag.cand_evaluations += 1

			pc := Poly_Candidate{f = cand, score_a = da, score_b = db, l2_drop_a = l2a, pool_id = 0 if regime == 0 else 1}
			if regime == 0 {
				pool_insert(ws.pools.pool_a[:], &ws.pools.cnt_a, cap_k, pc)
			} else {
				pool_insert(ws.pools.pool_b[:], &ws.pools.cnt_b, cap_k, pc)
			}

			// Also generate a local-morphed variant of global candidates in Pool B (for weak local blocks!)
			if regime == 0 && cfg.enable_topo_morph {
				loc := cand
				poly_topo_morph_step(&loc, &ws.res, &st.omega, cfg, 0, true)
				if mask_pop(loc.u_mask) >= u32(cfg.min_support) && mask_pop(loc.v_mask) >= u32(cfg.min_support) && !poly_factors_equiv(loc, cand) {
					dla, _, ll2a, _, _ := poly_score_obj_drop(&ws.res, &st.omega, &loc, obj, i64(cfg.trim_thresh), i64(cfg.clip_delta), 0)
					dlb, _, _, _, _    := poly_score_obj_drop(&ws.res, &st.omega, &loc, obj, i64(cfg.trim_thresh), i64(cfg.clip_delta), 1)
					diag.cand_evaluations += 1
					pool_insert(ws.pools.pool_b[:], &ws.pools.cnt_b, cap_k, Poly_Candidate{f = loc, score_a = dla, score_b = dlb, l2_drop_a = ll2a, pool_id = 1})
				}
			}
		}
	}

	// Reconsider previously rejected candidates in Pool B for cooperative coalitions!
	if cfg.enable_rej_recons {
		for i in 0 ..< ws.pools.rej_cnt {
			rc := ws.pools.rej_cache[i]
			rc.was_rej = true
			da, _, l2a, _, _ := poly_score_obj_drop(&ws.res, &st.omega, &rc.f, obj, i64(cfg.trim_thresh), i64(cfg.clip_delta), 0)
			db, _, _, _, _   := poly_score_obj_drop(&ws.res, &st.omega, &rc.f, obj, i64(cfg.trim_thresh), i64(cfg.clip_delta), 1)
			rc.score_a = da; rc.score_b = db; rc.l2_drop_a = l2a
			pool_insert(ws.pools.pool_b[:], &ws.pools.cnt_b, cap_k, rc)
			diag.rejected_reconsidered += 1
		}
	}
}

// Out-of-sample Omega_B binomial coherence gate for a pair coalition (A + B)!
@(private)
poly_pair_coherence_ok :: proc "contextless" (
	res: ^[POLY_MAX_N][POLY_MAX_N]i32,
	omg: ^Poly_Omega,
	fa, fb: ^Poly_Factor,
) -> bool {
	n := int(omg.n_dim)
	agree_b: u64 = 0
	tot_b: u64 = 0
	for a in 0 ..< n {
		has_a := mask_get(fa.u_mask, a)
		has_b := mask_get(fb.u_mask, a)
		if !has_a && !has_b { continue }
		ua: i32 = (1 if mask_get(fa.u_bits, a) else -1) if has_a else 0
		ub: i32 = (1 if mask_get(fb.u_bits, a) else -1) if has_b else 0
		for b in 0 ..< n {
			if !poly_omega_has(omg, a, b) || poly_split_half(a, b) != 1 { continue }
			lv: i32 = 0
			if has_a && mask_get(fa.v_mask, b) { lv += fa.scale * ua * (1 if mask_get(fa.v_bits, b) else -1) }
			if has_b && mask_get(fb.v_mask, b) { lv += fb.scale * ub * (1 if mask_get(fb.v_bits, b) else -1) }
			if lv == 0 { continue }
			tot_b += 1
			ev := res[a][b]
			if (ev > 0 && lv > 0) || (ev < 0 && lv < 0) { agree_b += 1 }
		}
	}
	return poly_coherence_gate_b(agree_b, tot_b)
}

// Helper: extract best single rank-1 factor from a virtual residual `vres` on Omega_A!
@(private)
poly_extract_rank1_from_vres :: proc "contextless" (
	vres: ^[POLY_MAX_N][POLY_MAX_N]i32,
	omg: ^Poly_Omega,
	cfg: Poly_Config,
) -> (f: Poly_Factor, ok: bool) {
	n := int(omg.n_dim)
	full := mask_full(n)
	// Pick seed row with maximum L1 energy on Omega_A
	best_r := -1
	best_e: i64 = 0
	for a in 0 ..< n {
		e_r: i64 = 0
		for b in 0 ..< n {
			if !poly_omega_has(omg, a, b) || poly_split_half(a, b) != 0 { continue }
			e_r += poly_abs64(i64(vres[a][b]))
		}
		if e_r > best_e { best_e = e_r; best_r = a }
	}
	if best_r < 0 || best_e == 0 { return f, false }
	f.n_dim = omg.n_dim
	f.u_mask = full
	f.v_mask = full
	mag_sum: i64 = 0; nz := 0
	for b in 0 ..< n {
		if !poly_omega_has(omg, best_r, b) || poly_split_half(best_r, b) != 0 { continue }
		ev := vres[best_r][b]
		if ev != 0 {
			if ev > 0 { mask_set(&f.v_bits, b) }
			mag_sum += poly_abs64(i64(ev)); nz += 1
		}
	}
	if nz == 0 { return f, false }
	f.scale = crd.crd_clamp(i32(max(i64(1), mag_sum / i64(nz))), 1, cfg.max_scale)
	poly_topo_morph_step(&f, vres, omg, cfg, 0, cfg.enable_topo_morph)
	return f, (mask_pop(f.u_mask) >= u32(cfg.min_support) && mask_pop(f.v_mask) >= u32(cfg.min_support))
}

// Helper: Exact 4-State Joint Coupled Alternating Optimization for a Pair Coalition (A, B) on Omega_A!
// For each row a, tests all 4 sign combinations (u_A[a], u_B[a]) in {-1,+1}^2 simultaneously;
// for each col b, tests all 4 sign combinations (v_A[b], v_B[b]) in {-1,+1}^2 simultaneously;
// then solves exact integer 2x2 Cramer's rule for (s_A, s_B). Immune to cancellation & correlation traps!
@(private)
poly_joint_pair_opt_omega_a :: proc "contextless" (
	res: ^[POLY_MAX_N][POLY_MAX_N]i32,
	omg: ^Poly_Omega,
	fa, fb: ^Poly_Factor,
	cfg: Poly_Config,
	obj: Objective_Kind,
) {
	n := int(omg.n_dim)
	trim := i64(cfg.trim_thresh)
	clip := i64(cfg.clip_delta)

	for _ in 0 ..< 4 {
		changed := false
		sa := fa.scale; sb := fb.scale
		// Row sweep: exact 4-state joint (u_A[a], u_B[a]) optimization on Omega_A
		for a in 0 ..< n {
			if !mask_get(fa.u_mask, a) && !mask_get(fb.u_mask, a) { continue }
			best_loss: i64 = max(i64)
			best_ua: i32 = 1; best_ub: i32 = 1
			for comb in 0 ..< 4 {
				ua: i32 = 1 if (comb & 1) != 0 else -1
				ub: i32 = 1 if (comb & 2) != 0 else -1
				loss: i64 = 0
				for b in 0 ..< n {
					if !poly_omega_has(omg, a, b) || poly_split_half(a, b) != 0 { continue }
					pred: i32 = 0
					if mask_get(fa.u_mask, a) && mask_get(fa.v_mask, b) { pred += sa * ua * (1 if mask_get(fa.v_bits, b) else -1) }
					if mask_get(fb.u_mask, a) && mask_get(fb.v_mask, b) { pred += sb * ub * (1 if mask_get(fb.v_bits, b) else -1) }
					loss += poly_point_loss(i64(res[a][b]) - i64(pred), obj, trim, clip)
				}
				if loss < best_loss { best_loss = loss; best_ua = ua; best_ub = ub }
			}
			if mask_get(fa.u_mask, a) && ((best_ua > 0) != mask_get(fa.u_bits, a)) {
				if best_ua > 0 { mask_set(&fa.u_bits, a) } else { mask_clr(&fa.u_bits, a) }
				changed = true
			}
			if mask_get(fb.u_mask, a) && ((best_ub > 0) != mask_get(fb.u_bits, a)) {
				if best_ub > 0 { mask_set(&fb.u_bits, a) } else { mask_clr(&fb.u_bits, a) }
				changed = true
			}
		}

		// Column sweep: exact 4-state joint (v_A[b], v_B[b]) optimization on Omega_A
		for b in 0 ..< n {
			if !mask_get(fa.v_mask, b) && !mask_get(fb.v_mask, b) { continue }
			best_loss: i64 = max(i64)
			best_va: i32 = 1; best_vb: i32 = 1
			for comb in 0 ..< 4 {
				va: i32 = 1 if (comb & 1) != 0 else -1
				vb: i32 = 1 if (comb & 2) != 0 else -1
				loss: i64 = 0
				for a in 0 ..< n {
					if !poly_omega_has(omg, a, b) || poly_split_half(a, b) != 0 { continue }
					pred: i32 = 0
					if mask_get(fa.u_mask, a) && mask_get(fa.v_mask, b) { pred += sa * (1 if mask_get(fa.u_bits, a) else -1) * va }
					if mask_get(fb.u_mask, a) && mask_get(fb.v_mask, b) { pred += sb * (1 if mask_get(fb.u_bits, a) else -1) * vb }
					loss += poly_point_loss(i64(res[a][b]) - i64(pred), obj, trim, clip)
				}
				if loss < best_loss { best_loss = loss; best_va = va; best_vb = vb }
			}
			if mask_get(fa.v_mask, b) && ((best_va > 0) != mask_get(fa.v_bits, b)) {
				if best_va > 0 { mask_set(&fa.v_bits, b) } else { mask_clr(&fa.v_bits, b) }
				changed = true
			}
			if mask_get(fb.v_mask, b) && ((best_vb > 0) != mask_get(fb.v_bits, b)) {
				if best_vb > 0 { mask_set(&fb.v_bits, b) } else { mask_clr(&fb.v_bits, b) }
				changed = true
			}
		}

		// Exact integer 2x2 Cramer's rule joint scale optimization on Omega_A!
		g00, g01, g11, r0, r1: i64 = 0, 0, 0, 0, 0
		for a in 0 ..< n {
			ha := mask_get(fa.u_mask, a); hb := mask_get(fb.u_mask, a)
			if !ha && !hb { continue }
			ua: i64 = (1 if mask_get(fa.u_bits, a) else -1) if ha else 0
			ub: i64 = (1 if mask_get(fb.u_bits, a) else -1) if hb else 0
			for b in 0 ..< n {
				if !poly_omega_has(omg, a, b) || poly_split_half(a, b) != 0 { continue }
				pa: i64 = ua * (1 if mask_get(fa.v_bits, b) else -1) if (ha && mask_get(fa.v_mask, b)) else 0
				pb: i64 = ub * (1 if mask_get(fb.v_bits, b) else -1) if (hb && mask_get(fb.v_mask, b)) else 0
				if pa == 0 && pb == 0 { continue }
				ev := i64(res[a][b])
				if cfg.objective != .OBJ_L2 && trim > 0 && poly_abs64(ev) > 2 * trim { continue }
				g00 += pa * pa; g01 += pa * pb; g11 += pb * pb
				r0 += ev * pa; r1 += ev * pb
			}
		}
		det := g00 * g11 - g01 * g01
		if det > 0 {
			num_a := g11 * r0 - g01 * r1
			num_b := g00 * r1 - g01 * r0
			if num_a < 0 {
				num_a = -num_a
				fa.u_bits[0] = ~fa.u_bits[0] & fa.u_mask[0]
				fa.u_bits[1] = ~fa.u_bits[1] & fa.u_mask[1]
			}
			if num_b < 0 {
				num_b = -num_b
				fb.u_bits[0] = ~fb.u_bits[0] & fb.u_mask[0]
				fb.u_bits[1] = ~fb.u_bits[1] & fb.u_mask[1]
			}
			nsa := crd.crd_clamp(i32((num_a + (det >> 1)) / det), 1, cfg.max_scale)
			nsb := crd.crd_clamp(i32((num_b + (det >> 1)) / det), 1, cfg.max_scale)
			if nsa != fa.scale || nsb != fb.scale {
				fa.scale = nsa; fb.scale = nsb
				changed = true
			}
		}
		if !changed { break }
	}
	poly_canonicalize_factor(fa)
	poly_canonicalize_factor(fb)
}

// Synthesize complementary opposing-cancellation seed pair (A0, B0) via 2-pass bipartite nonzero closure on Omega_A!
// Recovers disjoint/cancelling blocks even under sparse 37.5% Omega_A sampling (ZERO privileged info!).
@(private)
poly_seed_complementary_pair :: proc "contextless" (
	res: ^[POLY_MAX_N][POLY_MAX_N]i32,
	omg: ^Poly_Omega,
	cfg: Poly_Config,
) -> (fa, fb: Poly_Factor, ok: bool) {
	n := int(omg.n_dim)
	full := mask_full(n)
	// Row r1: highest L1 energy on Omega_A
	r1 := -1; best_e1: i64 = 0
	for a in 0 ..< n {
		e: i64 = 0
		for b in 0 ..< n {
			if poly_omega_has(omg, a, b) && poly_split_half(a, b) == 0 { e += poly_abs64(i64(res[a][b])) }
		}
		if e > best_e1 { best_e1 = e; r1 = a }
	}
	if r1 < 0 || best_e1 == 0 { return fa, fb, false }

	// 2-pass bipartite nonzero closure starting from r1 on Omega_A:
	// Collects the full connected component (row_c1, col_c1) of r1 in the nonzero graph of E|_{Omega_A}!
	row_c1: Mask128; col_c1: Mask128
	mask_set(&row_c1, r1)
	for _ in 0 ..< 3 {
		for a in 0 ..< n {
			if !mask_get(row_c1, a) { continue }
			for b in 0 ..< n {
				if poly_omega_has(omg, a, b) && poly_split_half(a, b) == 0 && res[a][b] != 0 { mask_set(&col_c1, b) }
			}
		}
		for a in 0 ..< n {
			if mask_get(row_c1, a) { continue }
			for b in 0 ..< n {
				if mask_get(col_c1, b) && poly_omega_has(omg, a, b) && poly_split_half(a, b) == 0 && res[a][b] != 0 {
					mask_set(&row_c1, a); break
				}
			}
		}
	}

	// Extract rank-1 signs on component 1 (row_c1 x col_c1) and on complement (~row_c1 x ~col_c1)
	mag_sum: i64 = 0; nz_tot := 0
	v_c1: Mask128; v_c2: Mask128
	// Component 1: exact masked sign propagation inside (row_c1 x col_c1) — NEVER treat unknown cols as -1!
	u_tmp, known_u1, known_v1: Mask128
	mask_set(&known_u1, r1); mask_set(&u_tmp, r1)
	for b in 0 ..< n {
		if mask_get(col_c1, b) && poly_omega_has(omg, r1, b) && poly_split_half(r1, b) == 0 && res[r1][b] != 0 {
			mask_set(&known_v1, b)
			if res[r1][b] > 0 { mask_set(&v_c1, b) }
		}
	}
	for _ in 0 ..< 3 {
		for a in 0 ..< n {
			if !mask_get(row_c1, a) { continue }
			h: i64 = 0; cnt := 0
			for b in 0 ..< n {
				if mask_get(known_v1, b) && poly_omega_has(omg, a, b) && poly_split_half(a, b) == 0 && res[a][b] != 0 {
					h += i64(res[a][b]) * (1 if mask_get(v_c1, b) else -1)
					cnt += 1
				}
			}
			if cnt > 0 {
				mask_set(&known_u1, a)
				if h >= 0 { mask_set(&u_tmp, a) } else { mask_clr(&u_tmp, a) }
			}
		}
		for b in 0 ..< n {
			if !mask_get(col_c1, b) { continue }
			h: i64 = 0; cnt := 0
			for a in 0 ..< n {
				if mask_get(known_u1, a) && poly_omega_has(omg, a, b) && poly_split_half(a, b) == 0 && res[a][b] != 0 {
					h += i64(res[a][b]) * (1 if mask_get(u_tmp, a) else -1)
					cnt += 1
				}
			}
			if cnt > 0 {
				mask_set(&known_v1, b)
				if h >= 0 { mask_set(&v_c1, b) } else { mask_clr(&v_c1, b) }
			}
		}
	}

	// Component 2: pick highest-energy row outside row_c1 (or outside col_c1)
	r2 := -1; best_e2: i64 = 0
	for a in 0 ..< n {
		if mask_get(row_c1, a) { continue }
		e: i64 = 0
		for b in 0 ..< n {
			if !mask_get(col_c1, b) && poly_omega_has(omg, a, b) && poly_split_half(a, b) == 0 {
				e += poly_abs64(i64(res[a][b]))
			}
		}
		if e > best_e2 { best_e2 = e; r2 = a }
	}
	if r2 >= 0 {
		u_tmp2, known_u2, known_v2: Mask128
		mask_set(&known_u2, r2); mask_set(&u_tmp2, r2)
		for b in 0 ..< n {
			if !mask_get(col_c1, b) && poly_omega_has(omg, r2, b) && poly_split_half(r2, b) == 0 && res[r2][b] != 0 {
				mask_set(&known_v2, b)
				if res[r2][b] > 0 { mask_set(&v_c2, b) }
			}
		}
		for _ in 0 ..< 3 {
			for a in 0 ..< n {
				if mask_get(row_c1, a) { continue }
				h: i64 = 0; cnt := 0
				for b in 0 ..< n {
					if mask_get(known_v2, b) && poly_omega_has(omg, a, b) && poly_split_half(a, b) == 0 && res[a][b] != 0 {
						h += i64(res[a][b]) * (1 if mask_get(v_c2, b) else -1)
						cnt += 1
					}
				}
				if cnt > 0 {
					mask_set(&known_u2, a)
					if h >= 0 { mask_set(&u_tmp2, a) } else { mask_clr(&u_tmp2, a) }
				}
			}
			for b in 0 ..< n {
				if mask_get(col_c1, b) { continue }
				h: i64 = 0; cnt := 0
				for a in 0 ..< n {
					if mask_get(known_u2, a) && poly_omega_has(omg, a, b) && poly_split_half(a, b) == 0 && res[a][b] != 0 {
						h += i64(res[a][b]) * (1 if mask_get(u_tmp2, a) else -1)
						cnt += 1
					}
				}
				if cnt > 0 {
					mask_set(&known_v2, b)
					if h >= 0 { mask_set(&v_c2, b) } else { mask_clr(&v_c2, b) }
				}
			}
		}
	}

	for a in 0 ..< n {
		for b in 0 ..< n {
			if poly_omega_has(omg, a, b) && poly_split_half(a, b) == 0 && res[a][b] != 0 {
				mag_sum += poly_abs64(i64(res[a][b])); nz_tot += 1
			}
		}
	}
	if nz_tot == 0 { return fa, fb, false }
	half_sc := crd.crd_clamp(i32(max(i64(1), (mag_sum / i64(nz_tot)) >> 1)), 1, cfg.max_scale)

	// v_A = v_c1 on col_c1, v_c2 on ~col_c1; v_B = v_c1 on col_c1, ~v_c2 on ~col_c1 (opposing cancellation symmetry!)
	fa = Poly_Factor{n_dim = omg.n_dim, u_mask = full, v_mask = full, scale = half_sc}
	fb = Poly_Factor{n_dim = omg.n_dim, u_mask = full, v_mask = full, scale = half_sc}
	for b in 0 ..< n {
		if mask_get(col_c1, b) {
			if mask_get(v_c1, b) { mask_set(&fa.v_bits, b); mask_set(&fb.v_bits, b) }
		} else {
			if mask_get(v_c2, b) { mask_set(&fa.v_bits, b) } else { mask_set(&fb.v_bits, b) }
		}
	}
	return fa, fb, true
}

// Helper: populate ws.vres = ws.res - sub_f on Omega_A
@(private)
poly_fill_vres :: proc "contextless" (ws: ^Poly_Workspace, omg: ^Poly_Omega, sub_f: ^Poly_Factor) {
	n := int(omg.n_dim)
	for a in 0 ..< n {
		has_a := mask_get(sub_f.u_mask, a)
		ua: i32 = (1 if mask_get(sub_f.u_bits, a) else -1) if has_a else 0
		for b in 0 ..< n {
			if !poly_omega_has(omg, a, b) || poly_split_half(a, b) != 0 {
				ws.vres[a][b] = 0
				continue
			}
			v := ws.res[a][b]
			if has_a && mask_get(sub_f.v_mask, b) {
				vb: i32 = 1 if mask_get(sub_f.v_bits, b) else -1
				v -= sub_f.scale * ua * vb
			}
			ws.vres[a][b] = v
		}
	}
}

// Cooperative Pair + Triple Coalition Search (Section 3.1):
// Exploits exact interaction identity Delta_2(A+B) = Delta_2(A) + Delta_2(B) - 2<A,B>_Omega,
// alternating virtual-residual joint refinement (E-A -> B -> E-B -> A'), AND strict Omega_B coherence!
poly_try_cooperative_coalition :: proc "contextless" (
	st: ^Poly_Canonical_State,
	ws: ^Poly_Workspace,
	diag: ^Poly_Diag_Counters,
	cfg: Poly_Config,
	obj: Objective_Kind,
	beat_single_score: i64 = 0,
) -> bool {
	if !cfg.enable_coop_pairs { return false }
	cands: [POLY_POOL_CAP]Poly_Candidate
	nc := 0
	for i in 0 ..< min(ws.pools.cnt_a, 6) { cands[nc] = ws.pools.pool_a[i]; nc += 1 }
	for i in 0 ..< min(ws.pools.cnt_b, 6) {
		if nc >= POLY_POOL_CAP { break }
		cands[nc] = ws.pools.pool_b[i]; nc += 1
	}

	best_i := -1; best_j := -1
	best_fa, best_fb: Poly_Factor
	best_pair_score: i64 = 0
	best_pair_b: i64 = 0

	// Helper closure-free evaluator for a candidate pair (ta, tb)
	eval_pair := #force_inline proc "contextless" (
		st: ^Poly_Canonical_State, ws: ^Poly_Workspace, diag: ^Poly_Diag_Counters,
		cfg: Poly_Config, obj: Objective_Kind, ta, tb: ^Poly_Factor,
		beat_single_score: i64,
		best_pair_score, best_pair_b: ^i64, best_fa, best_fb: ^Poly_Factor, found: ^bool,
	) {
		if poly_factors_equiv(ta^, tb^) { return }
		if ta.scale <= 0 || tb.scale <= 0 { return }
		if mask_pop(ta.u_mask) < u32(cfg.min_support) || mask_pop(ta.v_mask) < u32(cfg.min_support) { return }
		if mask_pop(tb.u_mask) < u32(cfg.min_support) || mask_pop(tb.v_mask) < u32(cfg.min_support) { return }
		pa, l1a, _, _ := poly_score_pair_exact(&ws.res, &st.omega, ta, tb, obj, i64(cfg.trim_thresh), i64(cfg.clip_delta), 0)
		pb, l1b, _, _ := poly_score_pair_exact(&ws.res, &st.omega, ta, tb, obj, i64(cfg.trim_thresh), i64(cfg.clip_delta), 1)
		diag.cand_evaluations += 1
		if pa <= 0 || pb <= 0 || l1a <= 0 || l1b <= 0 { return }
		// Strict out-of-sample Omega_B binomial coherence gate (prevents noise leakage through coalitions!)
		if !poly_pair_coherence_ok(&ws.res, &st.omega, ta, tb) { return }
		// Pair must strictly beat BOTH individuals on BOTH disjoint splits Omega_A & Omega_B!
		ia, _, _, _, _ := poly_score_obj_drop(&ws.res, &st.omega, ta, obj, i64(cfg.trim_thresh), i64(cfg.clip_delta), 0)
		ib, _, _, _, _ := poly_score_obj_drop(&ws.res, &st.omega, tb, obj, i64(cfg.trim_thresh), i64(cfg.clip_delta), 0)
		ja, _, _, _, _ := poly_score_obj_drop(&ws.res, &st.omega, ta, obj, i64(cfg.trim_thresh), i64(cfg.clip_delta), 1)
		jb, _, _, _, _ := poly_score_obj_drop(&ws.res, &st.omega, tb, obj, i64(cfg.trim_thresh), i64(cfg.clip_delta), 1)
		if pa <= max(ia, ib) || pb <= max(ja, jb) { return }
		// MDL check for pair
		pair_bits := poly_factor_mdl_bits(ta, st.n_dim) + poly_factor_mdl_bits(tb, st.n_dim)
		if (l1a + l1b) * 2 - pair_bits <= cfg.mdl_margin_bits { return }
		// If competing against an already-admitted single factor, must strictly beat it by >= 20%!
		if beat_single_score > 0 && (pa + pb) * 5 <= beat_single_score * 6 { return }
		if pa + pb > best_pair_score^ {
			best_pair_score^ = pa + pb
			best_pair_b^ = pb
			best_fa^ = ta^
			best_fb^ = tb^
			found^ = true
		}
	}

	found_pair := false

	// Phase 0: Complementary Opposing-Cancellation Seed + Exact 4-State Joint Coupled Optimization!
	if sa0, sb0, ok0 := poly_seed_complementary_pair(&ws.res, &st.omega, cfg); ok0 {
		poly_joint_pair_opt_omega_a(&ws.res, &st.omega, &sa0, &sb0, cfg, obj)
		eval_pair(st, ws, diag, cfg, obj, &sa0, &sb0, beat_single_score, &best_pair_score, &best_pair_b, &best_fa, &best_fb, &found_pair)
	}
	// Also run exact 4-state joint coupled optimization on top (Pool A[0], Pool A[1]) pair to unmix overlapping rank-2/3!
	if ws.pools.cnt_a >= 2 {
		ja := ws.pools.pool_a[0].f; jb := ws.pools.pool_a[1].f
		poly_joint_pair_opt_omega_a(&ws.res, &st.omega, &ja, &jb, cfg, obj)
		eval_pair(st, ws, diag, cfg, obj, &ja, &jb, beat_single_score, &best_pair_score, &best_pair_b, &best_fa, &best_fb, &found_pair)
	}

	// Phase A: Alternating Virtual-Residual Pair Synthesis (E - A -> B -> E - B -> A') strictly on Omega_A!
	// Unmixes overlapping rank-2/3 AND discovers opposing-cancellation pairs (where each single has 0 L1 drop!).
	n_seeds := min(nc, 4)
	for si in 0 ..< n_seeds {
		base := cands[si].f
		// Test both full scale and half scale (for cancelling pairs where nonzero cells equal 2*s!)
		scales := [2]i32{base.scale, max(i32(1), base.scale >> 1)}
		for sc_idx in 0 ..< 2 {
			ta := base
			ta.scale = scales[sc_idx]
			if sc_idx == 1 && ta.scale == base.scale { continue }
			// 2 alternating residual refinement iterations on Omega_A
			tb: Poly_Factor
			tb_ok := false
			for iter in 0 ..< 2 {
				poly_fill_vres(ws, &st.omega, &ta)
				b_cand, ok_b := poly_extract_rank1_from_vres(&ws.vres, &st.omega, cfg)
				if !ok_b { tb_ok = false; break }
				tb = b_cand; tb_ok = true
				if iter == 0 {
					poly_fill_vres(ws, &st.omega, &tb)
					if a_ref, ok_a := poly_extract_rank1_from_vres(&ws.vres, &st.omega, cfg); ok_a {
						ta = a_ref
					}
				}
			}
			if tb_ok {
				poly_canonicalize_factor(&ta); poly_canonicalize_factor(&tb)
				eval_pair(st, ws, diag, cfg, obj, &ta, &tb, beat_single_score, &best_pair_score, &best_pair_b, &best_fa, &best_fb, &found_pair)
				// Also test equalized half-scale pair when scales match closely (opposing cancellation symmetry!)
				if ta.scale != tb.scale {
					avg_s := max(i32(1), (ta.scale + tb.scale) >> 1)
					ea := ta; ea.scale = avg_s
					eb := tb; eb.scale = avg_s
					eval_pair(st, ws, diag, cfg, obj, &ea, &eb, beat_single_score, &best_pair_score, &best_pair_b, &best_fa, &best_fb, &found_pair)
				}
			}
		}
	}

	// Phase B: Direct Pool-A x Pool-B Pairwise Coalition Search with exact <A,B>_Omega interaction check!
	for i in 0 ..< nc {
		for j in (i + 1) ..< nc {
			if poly_factors_equiv(cands[i].f, cands[j].f) { continue }
			fa := cands[i].f; fb := cands[j].f
			ip_a := poly_inner_product_omega(&st.omega, &fa, &fb, 0)
			scales_a := [2]i32{fa.scale, max(i32(1), fa.scale >> 1)}
			scales_b := [2]i32{fb.scale, max(i32(1), fb.scale >> 1)}
			n_sc := 2 if ip_a != 0 else 1
			for sa_i in 0 ..< n_sc {
				for sb_i in 0 ..< n_sc {
					ta := fa; ta.scale = scales_a[sa_i]
					tb := fb; tb.scale = scales_b[sb_i]
					prev := best_pair_score
					eval_pair(st, ws, diag, cfg, obj, &ta, &tb, beat_single_score, &best_pair_score, &best_pair_b, &best_fa, &best_fb, &found_pair)
					if best_pair_score > prev { best_i = i; best_j = j }
				}
			}
		}
	}

	if found_pair && best_pair_b > 0 {
		// Optional triple extension if enabled and a 3rd candidate strictly improves BOTH splits!
		if cfg.enable_coop_triples {
			best_k := -1
			best_tri_score := best_pair_score
			for k in 0 ..< min(nc, 10) {
				if k == best_i || k == best_j { continue }
				fc := cands[k].f
				if poly_factors_equiv(fc, best_fa) || poly_factors_equiv(fc, best_fb) { continue }
				ta, l1a, _ := poly_score_triple_exact(&ws.res, &st.omega, &best_fa, &best_fb, &fc, obj, i64(cfg.trim_thresh), i64(cfg.clip_delta), 0)
				tb, l1b, _ := poly_score_triple_exact(&ws.res, &st.omega, &best_fa, &best_fb, &fc, obj, i64(cfg.trim_thresh), i64(cfg.clip_delta), 1)
				diag.cand_evaluations += 1
				if ta > 0 && tb > best_pair_b && (ta + tb) > best_tri_score {
					tri_bits := poly_factor_mdl_bits(&best_fa, st.n_dim) + poly_factor_mdl_bits(&best_fb, st.n_dim) + poly_factor_mdl_bits(&fc, st.n_dim)
					if (l1a + l1b) * 2 - tri_bits > cfg.mdl_margin_bits {
						best_tri_score = ta + tb
						best_k = k
					}
				}
			}
			if best_k >= 0 {
				s0 := poly_alloc_slot(st, diag, int(cfg.max_active_f))
				s1 := -1; s2 := -1
				for idx in 0 ..< POLY_MAX_F {
					if idx != s0 && (st.factors[idx].state == .FREE || st.factors[idx].state == .EVICTED) {
						if s1 < 0 { s1 = idx } else if s2 < 0 { s2 = idx; break }
					}
				}
				if s0 >= 0 && s1 >= 0 && s2 >= 0 {
					fa, fb, fc := best_fa, best_fb, cands[best_k].f
					fa.flags |= 1; fb.flags |= 1; fc.flags |= 1
					fs := [3]Poly_Factor{fa, fb, fc}
					sg := [3]i32{1, 1, 1}
					sl := [3]int{s0, s1, s2}
					ns := [3]Factor_State{.ACTIVE, .ACTIVE, .ACTIVE}
					if poly_tx_apply_factors(st, ws, diag, fs[:], sg[:], sl[:], ns[:]) {
						diag.births += 3; diag.coalition_births += 1
						return true
					}
				}
			}
		}

		// Atomic pair coalition admission!
		s0 := poly_alloc_slot(st, diag, int(cfg.max_active_f))
		s1 := -1
		act := 0
		for idx in 0 ..< POLY_MAX_F { if st.factors[idx].state == .ACTIVE { act += 1 } }
		if s0 >= 0 && act + 2 <= int(cfg.max_active_f) {
			for idx in 0 ..< POLY_MAX_F {
				if idx != s0 && (st.factors[idx].state == .FREE || st.factors[idx].state == .EVICTED) { s1 = idx; break }
			}
		}
		if s0 >= 0 && s1 >= 0 {
			fa, fb := best_fa, best_fb
			fa.flags |= 1; fb.flags |= 1
			fs := [2]Poly_Factor{fa, fb}
			sg := [2]i32{1, 1}
			sl := [2]int{s0, s1}
			ns := [2]Factor_State{.ACTIVE, .ACTIVE}
			if poly_tx_apply_factors(st, ws, diag, fs[:], sg[:], sl[:], ns[:]) {
				diag.births += 2; diag.coalition_births += 1
				return true
			}
		}
	}
	return false
}

// ============================================================================
// Causal Objective Plasticity (CAP-METRON) + Scale-Adaptive Trim (HC2)
// Strictly inspects observed residual distribution on Omega_A (ZERO privileged labels!).
// ============================================================================
poly_select_causal_objective :: proc "contextless" (
	st: ^Poly_Canonical_State,
	ws: ^Poly_Workspace,
	diag: ^Poly_Diag_Counters,
	cfg: Poly_Config,
) -> (obj: Objective_Kind, eff_cfg: Poly_Config) {
	eff_cfg = cfg
	n := int(st.n_dim)
	sum_abs: i64 = 0
	max_abs: i64 = 0
	nz_a: i64 = 0
	for a in 0 ..< n {
		for b in 0 ..< n {
			if !poly_omega_has(&st.omega, a, b) || poly_split_half(a, b) != 0 { continue }
			av := poly_abs64(i64(ws.res[a][b]))
			if av > 0 {
				sum_abs += av
				if av > max_abs { max_abs = av }
				nz_a += 1
			}
		}
	}
	mean_abs := (sum_abs / nz_a) if nz_a > 0 else 1
	// Scale-adaptive trim ceiling: preserves large true scales (e.g., H14 scale=37) while Winsorizing >2.5x spikes!
	if nz_a >= 8 {
		dyn_trim := i32(clamp((mean_abs * 5) / 2 + 2, i64(cfg.trim_thresh), i64(256)))
		eff_cfg.trim_thresh = dyn_trim
	}
	if cfg.objective != .OBJ_ADAPTIVE_AUTO { return cfg.objective, eff_cfg }

	// Count extreme residual spikes (> 2.5 * mean_abs) strictly on Omega_A
	spike_cnt: i64 = 0
	for a in 0 ..< n {
		for b in 0 ..< n {
			if !poly_omega_has(&st.omega, a, b) || poly_split_half(a, b) != 0 { continue }
			av := poly_abs64(i64(ws.res[a][b]))
			if av * 2 > mean_abs * 5 && av > 6 { spike_cnt += 1 }
		}
	}
	best: Objective_Kind = .OBJ_L2
	if nz_a >= 8 && spike_cnt * 10 >= nz_a * 2 {
		best = .OBJ_L1 // Heavy corruption regime (>= 20% extreme spikes)
	} else if spike_cnt >= 2 && max_abs * 2 >= mean_abs * 5 {
		best = .OBJ_TRIMMED_L2 // Sparse/clustered outlier regime: quadratic core + Winsorized spikes!
	} else {
		best = .OBJ_L2 // Clean / multi-factor overlap regime: exact quadratic precision!
	}
	if best != st.active_obj {
		st.active_obj = best
		diag.obj_switches += 1
	}
	return best, eff_cfg
}

poly_try_wake_sheltered :: proc "contextless" (
	st: ^Poly_Canonical_State,
	ws: ^Poly_Workspace,
	diag: ^Poly_Diag_Counters,
	cfg: Poly_Config,
	obj: Objective_Kind,
) -> bool {
	if !cfg.enable_lifecycle { return false }
	best_slot := -1
	best_sc: i64 = 0
	for i in 0 ..< POLY_MAX_F {
		if st.factors[i].state != .SHELTERED { continue }
		f := st.factors[i]
		ok, sc := poly_admits_single(&ws.res, &st.omega, &f, cfg, obj)
		if ok && sc > best_sc { best_sc = sc; best_slot = i }
	}
	if best_slot < 0 { return false }
	return poly_op_wake(st, ws, diag, best_slot, int(cfg.max_active_f))
}

// Unified discovery & crystallization step (ZERO scenario IDs, ZERO privileged hints!)
poly_try_crystallize :: proc "contextless" (
	st: ^Poly_Canonical_State,
	ws: ^Poly_Workspace,
	diag: ^Poly_Diag_Counters,
	cfg: Poly_Config,
) -> bool {
	if st.e.count < 8 || st.omega.count < 24 {
		diag.refused += 1
		return false
	}
	poly_unpack_e(st, &ws.res)
	obj, ecfg := poly_select_causal_objective(st, ws, diag, cfg)

	// 1. Cheap O(n_E) sheltered reawakening first (CAP-CUSTOS)
	if poly_try_wake_sheltered(st, ws, diag, ecfg, obj) { return true }

	// 2. Populate dual candidate pools (Pool A global + Pool B local/small-core + rejected cache)
	poly_populate_dual_pools(st, ws, diag, ecfg, obj)

	// 3. Evaluate best admitted single candidate across BOTH pools
	best_ok := false
	best_sc: i64 = 0
	best_f: Poly_Factor
	for p in 0 ..< 2 {
		arr := ws.pools.pool_a[:] if p == 0 else ws.pools.pool_b[:]
		cnt := ws.pools.cnt_a if p == 0 else ws.pools.cnt_b
		for i in 0 ..< cnt {
			cand := arr[i].f
			if poly_is_redundant_prediction(st, &cand) {
				diag.redundant_dedup_skipped += 1
				continue
			}
			ok, sc := poly_admits_single(&ws.res, &st.omega, &cand, ecfg, obj)
			if ok && sc > best_sc {
				best_ok = true; best_sc = sc; best_f = cand
			} else if !ok && ecfg.enable_rej_recons {
				// Retain rejected candidate for future coalition reconsideration!
				pool_insert(ws.pools.rej_cache[:], &ws.pools.rej_cnt, POLY_POOL_CAP, arr[i])
			}
		}
	}

	// 4. If single factor admitted, check if residual interference warrants cooperative pair unmixing first,
	//    otherwise polish on full Omega and promote cleanly!
	if best_ok {
		pol := best_f
		poly_topo_morph_step(&pol, &ws.res, &st.omega, ecfg, -1, ecfg.enable_topo_morph)
		if ok_p, sc_p := poly_admits_single(&ws.res, &st.omega, &pol, ecfg, obj); ok_p && sc_p >= best_sc {
			best_f = pol
			best_sc = sc_p
		}
		// If best single still leaves >30% of Omega_B L1 residual (overlapping rank-2/3 interference!),
		// let CAP-POLY try an unmixed cooperative pair coalition before locking in a blended single!
		if ecfg.enable_coop_pairs {
			tot_b_l1: i64 = 0
			n := int(st.n_dim)
			for a in 0 ..< n {
				for b in 0 ..< n {
					if poly_omega_has(&st.omega, a, b) && poly_split_half(a, b) == 1 {
						tot_b_l1 += poly_abs64(i64(ws.res[a][b]))
					}
				}
			}
			_, l1b_best, _, _, _ := poly_score_obj_drop(&ws.res, &st.omega, &best_f, obj, i64(ecfg.trim_thresh), i64(ecfg.clip_delta), 1)
			if tot_b_l1 > 0 && l1b_best * 10 < tot_b_l1 * 7 {
				if poly_try_cooperative_coalition(st, ws, diag, ecfg, obj, best_sc) { return true }
			}
		}
		// Wake equivalent sheltered factor if present (reacquisition!)
		if ecfg.enable_lifecycle {
			for i in 0 ..< POLY_MAX_F {
				if st.factors[i].state == .SHELTERED && poly_factors_equiv(st.factors[i], best_f) {
					if poly_op_wake(st, ws, diag, i, int(ecfg.max_active_f)) {
						diag.reacquisitions += 1
						return true
					}
				}
			}
		}
		_, ok := poly_op_promote(st, ws, diag, best_f, int(ecfg.max_active_f))
		if ok {
			return true
		}
	}

	// 5. Cooperative Coalition Fallback (CAP-POLY): when EVERY individual fails admission,
	//    search pair & triple coalitions exploiting Delta_2(A+B) = Delta_2(A)+Delta_2(B)-2<A,B>_Omega!
	if poly_try_cooperative_coalition(st, ws, diag, ecfg, obj) { return true }

	diag.refused += 1
	return false
}

// ---- Online Observation Update + Counterfactual Factor Health Monitor (Section 2.4 & 3.4) ----
poly_observe_online :: proc "contextless" (
	st: ^Poly_Canonical_State,
	ws: ^Poly_Workspace,
	diag: ^Poly_Diag_Counters,
	cfg: Poly_Config,
	a, b: int,
	target: i32,
) -> (preq_abs_err: u64) {
	st.tick += 1
	poly_omega_set(&st.omega, a, b)

	// Strictly causal prequential prediction error BEFORE seeing target!
	pred := poly_pred(st, a, b)
	preq_abs_err = u64(poly_abs64(i64(target) - i64(pred)))

	// Counterfactual health check for ACTIVE factors (CAP-CUSTOS)
	if cfg.enable_lifecycle {
		err_with := i64(preq_abs_err)
		for i in 0 ..< POLY_MAX_F {
			if st.factors[i].state != .ACTIVE { continue }
			fv := poly_factor_eval(&st.factors[i], a, b)
			if fv == 0 { continue }
			err_without := poly_abs64(i64(target) - i64(pred - fv))
			hurt: u32 = 0
			if err_with < err_without {
				st.factors[i].hits += 1
			} else if err_with > err_without {
				st.factors[i].misses += 1
				hurt = 1
			} else {
				continue
			}
			wlen := u32(clamp(int(cfg.rev_win_len), 8, 24))
			wmask := (u32(1) << wlen) - 1
			st.factors[i].miss_win = ((st.factors[i].miss_win << 1) | hurt) & wmask
			if st.factors[i].win_fill < u8(wlen) { st.factors[i].win_fill += 1 }
			if st.factors[i].win_fill >= u8(min(int(wlen), 12)) {
				if bits.count_ones(st.factors[i].miss_win) >= u32(cfg.rev_miss_thr) {
					_ = poly_op_shelter(st, ws, diag, i)
					pred = poly_pred(st, a, b)
				}
			}
		}
	}

	// Update sparse E with explicit incomplete-acquisition tracking (Section 2.4!)
	raw_err := target - poly_pred(st, a, b)
	if raw_err != 0 {
		clamped := crd.crd_clamp(raw_err, -cfg.update_clamp, cfg.update_clamp)
		diag.donor_crd_calls += 1
		if clamped != raw_err {
			diag.incomplete_acquisitions += 1
		}
		cur := poly_e_get(&st.e, a, b)
		nv := i64(cur) + i64(clamped)
		if nv < -i64(POLY_RES_LIMIT) || nv > i64(POLY_RES_LIMIT) {
			diag.incomplete_acquisitions += 1
			diag.tx_overflow_refusals += 1
		} else {
			if !poly_e_set(&st.e, a, b, i32(nv)) {
				diag.incomplete_acquisitions += 1
				diag.tx_capacity_refusals += 1
			}
		}
	}
	return preq_abs_err
}

// ============================================================================
// 3.3 CAP-SUSCEPT · Gauge-Invariant Perturbation Susceptibility Delta_ij(delta)
// ============================================================================
Suscept_Report :: struct {
	isolated_pred_l1_change:   u64,
	isolated_admit_flips:      u32,
	coherent_pred_l1_change:   u64,
	coherent_admit_flips:      u32,
	selectivity_ratio_x100:    u64, // (coherent_pred_l1_change * 100) / max(1, isolated)
}

poly_measure_susceptibility :: proc "contextless" (
	base_st: ^Poly_Canonical_State,
	ws: ^Poly_Workspace,
	cfg: Poly_Config,
	delta: i32,
) -> (sr: Suscept_Report) {
	n := int(base_st.n_dim)
	// Base discovery outcome A(E)
	st0 := base_st^
	d0: Poly_Diag_Counters
	base_admit := poly_try_crystallize(&st0, ws, &d0, cfg)
	base_pred: [POLY_MAX_N][POLY_MAX_N]i32
	for a in 0 ..< n { for b in 0 ..< n { base_pred[a][b] = poly_pred(&st0, a, b) } }

	// 1. Isolated single-cell corruption E + delta * e_i e_j^T (average over 4 cells)
	for k in 0 ..< 4 {
		st_iso := base_st^
		d_iso: Poly_Diag_Counters
		ci := (k * 3) % n
		cj := (k * 5 + 1) % n
		poly_omega_set(&st_iso.omega, ci, cj)
		_ = poly_e_set(&st_iso.e, ci, cj, poly_e_get(&st_iso.e, ci, cj) + delta)
		iso_admit := poly_try_crystallize(&st_iso, ws, &d_iso, cfg)
		if iso_admit != base_admit { sr.isolated_admit_flips += 1 }
		// Measure canonical prediction change on UNPERTURBED cells (gauge-invariant!)
		for a in 0 ..< n {
			for b in 0 ..< n {
				if a == ci && b == cj { continue }
				sr.isolated_pred_l1_change += u64(poly_abs64(i64(poly_pred(&st_iso, a, b)) - i64(base_pred[a][b])))
			}
		}
	}

	// 2. Coherent structural perturbation (rank-1 block shift on rows 0..n/2, cols 0..n/2)
	st_coh := base_st^
	d_coh: Poly_Diag_Counters
	half := max(4, n >> 1)
	for a in 0 ..< half {
		for b in 0 ..< half {
			if poly_omega_has(&st_coh.omega, a, b) {
				ua: i32 = 1 if (a & 1) == 0 else -1
				vb: i32 = 1 if (b & 1) == 0 else -1
				_ = poly_e_set(&st_coh.e, a, b, poly_e_get(&st_coh.e, a, b) + delta * ua * vb)
			}
		}
	}
	coh_admit := poly_try_crystallize(&st_coh, ws, &d_coh, cfg)
	if coh_admit != base_admit { sr.coherent_admit_flips += 1 }
	for a in 0 ..< n {
		for b in 0 ..< n {
			sr.coherent_pred_l1_change += u64(poly_abs64(i64(poly_pred(&st_coh, a, b)) - i64(base_pred[a][b])))
		}
	}
	denom := max(u64(1), sr.isolated_pred_l1_change >> 2)
	sr.selectivity_ratio_x100 = (sr.coherent_pred_l1_change * 100) / denom
	return sr
}

// ---- Default Reference Configurations & Evaluation Harness ----
poly_default_config :: proc "contextless" (arm: Arm_Id) -> Poly_Config {
	c := Poly_Config{
		arm                 = arm,
		objective           = .OBJ_ADAPTIVE_AUTO,
		enable_coop_pairs   = true,
		enable_coop_triples = true,
		enable_topo_morph   = true,
		enable_lifecycle    = true,
		enable_rej_recons   = true,
		max_active_f        = 8,
		pool_k              = 12,
		max_scale           = 64,
		update_clamp        = 4096,
		trim_thresh         = 10,
		clip_delta          = 6,
		row_gain_lambda     = 0,
		min_support         = 3,
		rev_win_len         = 16,
		rev_miss_thr        = 11,
		cryst_interval      = 64,
		mdl_margin_bits     = 16,
	}
	switch arm {
	case .ARM_DIRECT_SPARSE, .ARM_JOINT_LR_SPARSE, .ARM_CAP_FROZEN_REF:
		c.enable_coop_pairs = false; c.enable_coop_triples = false; c.enable_topo_morph = false; c.enable_lifecycle = false
	case .ARM_GREEDY_SINGLE:
		c.enable_coop_pairs = false; c.enable_coop_triples = false; c.enable_rej_recons = false; c.pool_k = 4; c.objective = .OBJ_L1
	case .ARM_MULTISTART_GREEDY:
		c.enable_coop_pairs = false; c.enable_coop_triples = false; c.enable_rej_recons = false; c.pool_k = 16; c.objective = .OBJ_HYBRID_ROBUST
	case .ARM_COOP_NO_LIFECYCLE:
		c.enable_lifecycle = false
	case .ARM_LIFECYCLE_NO_COOP:
		c.enable_coop_pairs = false; c.enable_coop_triples = false; c.enable_rej_recons = false
	case .ARM_FULL_POLYGENESIS:
		// full 5-branch CAP-POLYGENESIS
	}
	return c
}

// Exact evaluation outcome on a single immutable Poly_World
Trial_Outcome :: struct {
	unseen_abs_sum:   u64,
	unseen_n:         u64,
	preq_abs_sum:     u64,
	preq_n:           u64,
	exc_abs_sum:      u64,
	exc_n:            u64,
	exact_pred_ok:    bool,
	p1_un_sum:        u64,
	p1_un_n:          u64,
	p2_un_sum:        u64,
	p2_un_n:          u64,
	p3_un_sum:        u64,
	p3_un_n:          u64,
	false_births:     u64,
	canonical_hits:   u32,
	planted_rank:     u32,
	ambiguous_world:  bool,
	time_to_disc:     u64,
	time_to_adapt:    u64,
	reacq_latency:    u64,
	diag:             Poly_Diag_Counters,
	mem:              Poly_Mem_Accounting,
	outcome_digest:   u64,
}

poly_eval_world_phase :: proc "contextless" (
	st: ^Poly_Canonical_State,
	w: ^Poly_World,
	phase: int,
	jlr_mode: bool,
	ws: ^Poly_Workspace,
) -> (un_s, un_n, ex_s, ex_n: u64) {
	n := int(w.n_dim)
	exc_idx := 1 if (phase == 1 && w.habitat == .H03_S4_MIGRATING_EXC) else 0
	for a in 0 ..< n {
		for b in 0 ..< n {
			p: i32
			if jlr_mode {
				p = poly_e_get(&st.e, a, b)
				for r in 0 ..< 4 { p += ws.jlr_dq[r][a] * ws.jlr_dk[r][b] }
			} else {
				p = poly_pred(st, a, b)
			}
			ad := u64(poly_abs64(i64(w.c_p[phase][a][b]) - i64(p)))
			if w.is_test[a][b] {
				un_s += ad; un_n += 1
			} else if w.is_exc[exc_idx][a][b] {
				ex_s += ad; ex_n += 1
			}
		}
	}
	return
}

// Run ANY arm on an immutable pre-generated Poly_World (ZERO scenario IDs passed to learner!).
poly_run_world :: proc "contextless" (
	w: ^Poly_World,
	cfg: Poly_Config,
	st: ^Poly_Canonical_State,
	ws: ^Poly_Workspace,
) -> (out: Trial_Outcome) {
	poly_init(st, w.n_dim, cfg.objective)
	ws.pools.rej_cnt = 0
	out.planted_rank = u32(w.planted_rank)
	out.ambiguous_world = w.is_ambiguous

	is_jlr := (cfg.arm == .ARM_JOINT_LR_SPARSE)
	is_dir := (cfg.arm == .ARM_DIRECT_SPARSE)
	if is_jlr {
		rng := w.seed ~ 0xFACC_0007
		for r in 0 ..< 4 {
			for i in 0 ..< int(w.n_dim) {
				ws.jlr_dq[r][i] = 1 if (poly_sm64(&rng) & 1) == 0 else -1
				ws.jlr_dk[r][i] = 1 if (poly_sm64(&rng) & 1) == 0 else -1
			}
		}
	}

	// Scale crystallization cadence with observation volume (~4 checks/pass for N=16..128; zero scenario info!)
	cryst_mod := max(u32(16), max(u32(cfg.cryst_interval), w.obs_len / 4))

	for ph in 0 ..< int(w.n_phases) {
		n_passes := 3 if ph == 0 else (2 if ph == 1 else 1)
		births_before := out.diag.births
		wakes_before  := out.diag.wakes
		ph_start_t    := st.tick
		for pass in 0 ..< n_passes {
			for k in 0 ..< int(w.obs_len) {
				key := int(w.obs_order[ph][k])
				a := key >> 7
				b := key & 0x7F
				y := w.c_p[ph][a][b]

				if is_jlr {
					st.tick += 1
					poly_omega_set(&st.omega, a, b)
					p := poly_e_get(&st.e, a, b)
					for r in 0 ..< 4 { p += ws.jlr_dq[r][a] * ws.jlr_dk[r][b] }
					err := y - p
					out.preq_abs_sum += u64(poly_abs64(i64(err))); out.preq_n += 1
					if pass < n_passes - 1 {
						for r in 0 ..< 4 {
							da := crd.crd_clamp(err * ws.jlr_dk[r][b], -1, 1)
							db := crd.crd_clamp(err * ws.jlr_dq[r][a], -1, 1)
							ws.jlr_dq[r][a] = crd.crd_clamp(ws.jlr_dq[r][a] + da, -16, 16)
							ws.jlr_dk[r][b] = crd.crd_clamp(ws.jlr_dk[r][b] + db, -16, 16)
							out.diag.donor_crd_calls += 4
						}
					} else if err != 0 {
						_ = poly_e_set(&st.e, a, b, poly_e_get(&st.e, a, b) + err)
					}
				} else {
					pe := poly_observe_online(st, ws, &out.diag, cfg, a, b, y)
					out.preq_abs_sum += pe; out.preq_n += 1
					if !is_dir && k > 0 && (u32(k) % cryst_mod == 0) {
						_ = poly_try_crystallize(st, ws, &out.diag, cfg)
					}
				}
				if ph == 0 && out.time_to_disc == 0 && out.diag.births > births_before {
					out.time_to_disc = st.tick - ph_start_t
				}
				if ph == 1 && out.time_to_adapt == 0 && (out.diag.reversals > 0 || out.diag.births > births_before) {
					out.time_to_adapt = st.tick - ph_start_t
				}
				if ph == 2 && out.reacq_latency == 0 && (out.diag.wakes > wakes_before || out.diag.births > births_before) {
					out.reacq_latency = st.tick - ph_start_t
				}
			}
			// End-of-pass consolidation
			if !is_dir && !is_jlr {
				for _ in 0 ..< 3 {
					if !poly_try_crystallize(st, ws, &out.diag, cfg) { break }
				}
			}
		}
		us, un, es, en := poly_eval_world_phase(st, w, ph, is_jlr, ws)
		if ph == 0 { out.p1_un_sum = us; out.p1_un_n = un }
		else if ph == 1 { out.p2_un_sum = us; out.p2_un_n = un }
		else if ph == 2 { out.p3_un_sum = us; out.p3_un_n = un }
		if ph == int(w.n_phases) - 1 {
			out.unseen_abs_sum = us; out.unseen_n = un
			out.exc_abs_sum = es; out.exc_n = en
		}
	}

	out.exact_pred_ok = (out.unseen_n > 0 && out.unseen_abs_sum == 0)
	if w.is_noise_only { out.false_births = out.diag.births }

	// Canonical factor recovery check (ONLY when world is identifiable & not ambiguous!)
	if !w.is_ambiguous && !w.is_noise_only && w.n_phases == 1 {
		for r in 0 ..< int(w.planted_rank) {
			pf := Poly_Factor{
				u_mask = w.planted[r].u_mask, u_bits = w.planted[r].u_bits,
				v_mask = w.planted[r].v_mask, v_bits = w.planted[r].v_bits,
				scale  = w.planted[r].scale,
			}
			poly_canonicalize_factor(&pf)
			for i in 0 ..< POLY_MAX_F {
				if st.factors[i].state == .ACTIVE && poly_factors_equiv(st.factors[i], pf) {
					out.canonical_hits += 1
					break
				}
			}
		}
	}

	out.mem = poly_mem_accounting(st, 0)
	h := poly_mix64(w.world_digest, poly_config_id(cfg))
	h = poly_mix64(h, out.unseen_abs_sum ~ (out.preq_abs_sum << 16))
	out.outcome_digest = poly_mix64(h, out.diag.births ~ (out.diag.reversals << 16) ~ (out.diag.wakes << 32) ~ (out.diag.conserve_drifts << 48))
	return out
}
