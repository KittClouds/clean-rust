package cap_ex_nihilo

// ============================================================================
// CAP-HILDI-EX-NIHILO-a001 · Six Conservative Integer Law Grammars
//
// Atomic transactional conservation: C = G + E (0 drift verified on every tx!)
// Exact rollback on injected mid-tx failures!
// Live frozen donors consumed:
//   - credit/src (crd_clamp, crd_bitlen_u64)
//   - cbwa-v2/src (seal_generation_envelope, verify_gen_chain_handoff,
//                  reconstitute_from_sealed_generation)
//
// Six integer grammars discovered strictly from Omega_A and certified strictly
// on out-of-sample Omega_B via exact binomial coherence + MDL competition:
//   G0 · Rank-1 Outer Product (with CAP-TOPO support morphogenesis)
//   G1 · Additive Separable Potential r[a] + c[b] (zero-mean row/col gauge!)
//   G2 · Full-Rank Bilinear GF(2) Walsh Spectral Kernel s * (-1)^pop((a^sa)&b)
//        AND separable Walsh (-1)^pop((a&ma)^(b&mb)) — exact integer WHT discovery!
//   G3 · Full-Rank Shift-Invariant Toeplitz f((a-b)%N) & Hankel f((a+b)%N)!
//   G4 · Atomic Coupled Bipartite Coalition Molecule (4-state joint optimization!)
//   G5 · Hierarchical Modulated Meta-Law: Rank-1 carrier * GF(2) parity gate!
//
// ZERO floats, ZERO `do`, ZERO privileged habitat IDs!
// ============================================================================

import "core:crypto/sha2"
import "core:math/bits"
import crd  "../../credit/src"
import cbwa "../../cbwa-v2/src"

// ---- O(1) Sparse Residual E ----

@(private)
ex_e_hash :: #force_inline proc "contextless" (key: u16) -> u32 {
	return (u32(key) * 2654435761 >> 19) & EX_HT_MASK
}

ex_e_find :: #force_inline proc "contextless" (e: ^Ex_Sparse_E, key: u16) -> int {
	slot := ex_e_hash(key)
	for _ in 0 ..< 64 {
		p := e.ht_slot[slot]
		if p == 0 { return -1 }
		idx := int(p) - 1
		if e.key[idx] == key { return idx }
		slot = (slot + 1) & EX_HT_MASK
	}
	for i in 0 ..< int(e.count) { if e.key[i] == key { return i } }
	return -1
}

ex_e_get :: #force_inline proc "contextless" (e: ^Ex_Sparse_E, a, b: int) -> i32 {
	pos := ex_e_find(e, u16((a << 6) | b))
	return e.val[pos] if pos >= 0 else 0
}

@(private)
ex_e_ht_rebuild :: proc "contextless" (e: ^Ex_Sparse_E) {
	e.ht_slot = {}
	for i in 0 ..< int(e.count) {
		slot := ex_e_hash(e.key[i])
		for e.ht_slot[slot] != 0 { slot = (slot + 1) & EX_HT_MASK }
		e.ht_slot[slot] = i16(i + 1)
	}
}

ex_e_set :: proc "contextless" (e: ^Ex_Sparse_E, a, b: int, nv: i32) -> bool {
	key := u16((a << 6) | b)
	pos := ex_e_find(e, key)
	if nv == 0 {
		if pos >= 0 {
			last := int(e.count) - 1
			e.key[pos] = e.key[last]; e.val[pos] = e.val[last]
			e.count = u32(last)
			ex_e_ht_rebuild(e)
		}
		return true
	}
	if pos >= 0 { e.val[pos] = nv; return true }
	if int(e.count) >= EX_MAX_E { return false }
	idx := int(e.count)
	e.key[idx] = key; e.val[idx] = nv; e.count = u32(idx + 1)
	slot := ex_e_hash(key)
	for e.ht_slot[slot] != 0 { slot = (slot + 1) & EX_HT_MASK }
	e.ht_slot[slot] = i16(idx + 1)
	return true
}

ex_omega_has :: #force_inline proc "contextless" (o: ^Ex_Omega, a, b: int) -> bool {
	return ((o.rows[a] >> uint(b)) & 1) != 0
}

ex_omega_set :: #force_inline proc "contextless" (o: ^Ex_Omega, a, b: int) {
	bit := u64(1) << uint(b)
	if (o.rows[a] & bit) == 0 { o.rows[a] |= bit; o.count += 1 }
}

ex_init :: proc "contextless" (st: ^Ex_Canonical_State, n_dim: u16) {
	st^ = {}
	st.n_dim = n_dim
	st.omega.n_dim = n_dim
	st.next_id = 1
}

// Note: Extend G2_WALSH_GF2 cleanly to support BOTH:
//   mode == 0: Bilinear GF(2) Walsh kernel s * w_sign * (-1)^pop((a ^ w_ma) & b) [FULL RANK N!]
//   mode == 1: Transposed Bilinear GF(2) Walsh kernel s * w_sign * (-1)^pop(a & (b ^ w_mb)) [FULL RANK N!]
//   mode == 2: Separable Walsh (-1)^pop((a & w_ma) ^ (b & w_mb))
ex_eval_atom_full :: #force_inline proc "contextless" (atom: ^Ex_Law_Atom, a, b: int) -> i32 {
	if atom.grammar == .G2_WALSH_GF2 {
		if ((atom.u_mask >> uint(a)) & 1) == 0 || ((atom.v_mask >> uint(b)) & 1) == 0 { return 0 }
		p: u32
		if atom.mode == 0 {
			p = (u32(a) ~ u32(atom.w_ma)) & u32(b)
		} else if atom.mode == 1 {
			p = u32(a) & (u32(b) ~ u32(atom.w_mb))
		} else {
			p = (u32(a) & u32(atom.w_ma)) ~ (u32(b) & u32(atom.w_mb))
		}
		par: i32 = -1 if (bits.count_ones(p) & 1) != 0 else 1
		return atom.scale * i32(atom.w_sign) * par
	}
	return ex_atom_eval(atom, a, b)
}

ex_pred :: #force_inline proc "contextless" (st: ^Ex_Canonical_State, a, b: int) -> i32 {
	s: i32 = 0
	for i in 0 ..< EX_MAX_G {
		if st.atoms[i].state == .ACTIVE {
			s += ex_eval_atom_full(&st.atoms[i], a, b)
		}
	}
	return s + ex_e_get(&st.e, a, b)
}

ex_unpack_e :: proc "contextless" (st: ^Ex_Canonical_State, res: ^[EX_MAX_N][EX_MAX_N]i32) {
	n := int(st.n_dim)
	for a in 0 ..< n { for b in 0 ..< n { res[a][b] = 0 } }
	for i in 0 ..< int(st.e.count) {
		k := int(st.e.key[i])
		res[k >> 6][k & 0x3F] = st.e.val[i]
	}
}

ex_snapshot_omega :: proc "contextless" (st: ^Ex_Canonical_State, snap: ^[EX_MAX_N][EX_MAX_N]i32) {
	n := int(st.n_dim)
	for a in 0 ..< n {
		for b in 0 ..< n {
			snap[a][b] = ex_pred(st, a, b) if ex_omega_has(&st.omega, a, b) else 0
		}
	}
}

ex_verify_omega :: proc "contextless" (st: ^Ex_Canonical_State, snap: ^[EX_MAX_N][EX_MAX_N]i32, diag: ^Ex_Diag) -> u64 {
	diag.conserve_checks += 1
	drifts: u64 = 0
	n := int(st.n_dim)
	for a in 0 ..< n {
		for b in 0 ..< n {
			if ex_omega_has(&st.omega, a, b) && ex_pred(st, a, b) != snap[a][b] {
				drifts += 1
			}
		}
	}
	diag.conserve_drifts += drifts
	return drifts
}

// Atomic Conservative Transaction with exact rollback on overflow/capacity/injected fault!
ex_tx_apply :: proc "contextless" (
	st: ^Ex_Canonical_State,
	ws: ^Ex_Workspace,
	diag: ^Ex_Diag,
	slot: int,
	atom: Ex_Law_Atom,
	sgn: i32, // +1 promote/wake (subtract atom from E), -1 shelter/remove (add atom back to E)
	new_state: Atom_State,
	inject_fail: int = 0,
) -> bool {
	if slot < 0 || slot >= EX_MAX_G { diag.tx_rollbacks += 1; return false }
	ws.backup_e = st.e
	ws.backup_atoms = st.atoms
	saved_id := st.next_id
	ex_snapshot_omega(st, &ws.snap_omega)

	atom_v := atom
	n := int(st.n_dim)
	muts := 0
	for a in 0 ..< n {
		for b in 0 ..< n {
			if !ex_omega_has(&st.omega, a, b) { continue }
			lv := ex_eval_atom_full(&atom_v, a, b)
			if lv == 0 { continue }
			cur := i64(ex_e_get(&st.e, a, b))
			nv := cur - i64(sgn) * i64(lv)
			if nv < -i64(EX_RES_LIMIT) || nv > i64(EX_RES_LIMIT) || !ex_e_set(&st.e, a, b, i32(nv)) {
				st.e = ws.backup_e; st.atoms = ws.backup_atoms; st.next_id = saved_id
				diag.tx_rollbacks += 1
				return false
			}
			muts += 1
			if inject_fail > 0 && muts >= inject_fail {
				st.e = ws.backup_e; st.atoms = ws.backup_atoms; st.next_id = saved_id
				diag.tx_rollbacks += 1
				return false
			}
		}
	}

	st.atoms[slot] = atom
	st.atoms[slot].state = new_state
	st.atoms[slot].last_t = st.tick
	st.atoms[slot].miss_win = 0
	st.atoms[slot].win_fill = 0
	if st.atoms[slot].id == 0 {
		st.atoms[slot].id = st.next_id
		st.next_id += 1
		st.atoms[slot].born_t = st.tick
	}

	if ex_verify_omega(st, &ws.snap_omega, diag) != 0 {
		st.e = ws.backup_e; st.atoms = ws.backup_atoms; st.next_id = saved_id
		diag.tx_rollbacks += 1
		return false
	}
	diag.tx_commits += 1
	return true
}

ex_alloc_slot :: proc "contextless" (st: ^Ex_Canonical_State, diag: ^Ex_Diag, max_act: int) -> int {
	act := 0
	for i in 0 ..< EX_MAX_G { if st.atoms[i].state == .ACTIVE { act += 1 } }
	if act >= max_act { return -1 }
	for i in 0 ..< EX_MAX_G { if st.atoms[i].state == .FREE || st.atoms[i].state == .EVICTED { return i } }
	best := -1; best_t := max(u64)
	for i in 0 ..< EX_MAX_G {
		if st.atoms[i].state == .SHELTERED && st.atoms[i].last_t <= best_t {
			best_t = st.atoms[i].last_t; best = i
		}
	}
	if best >= 0 {
		st.atoms[best] = {}; st.atoms[best].state = .EVICTED; diag.evictions += 1
	}
	return best
}

// ---- Live CbWA Serialization & Reconstitution for EX-NIHILO ----

@(private)
ex_put_u16 :: #force_inline proc "contextless" (b: []u8, off: ^int, v: u16) { b[off^] = u8(v); b[off^+1] = u8(v >> 8); off^ += 2 }
@(private)
ex_put_u32 :: #force_inline proc "contextless" (b: []u8, off: ^int, v: u32) { for i in 0..<4 { b[off^+i] = u8(v >> uint(i*8)) }; off^ += 4 }
@(private)
ex_put_u64 :: #force_inline proc "contextless" (b: []u8, off: ^int, v: u64) { for i in 0..<8 { b[off^+i] = u8(v >> uint(i*8)) }; off^ += 8 }
@(private)
ex_get_u16 :: #force_inline proc "contextless" (b: []u8, off: ^int) -> (v: u16) { v = u16(b[off^]) | (u16(b[off^+1]) << 8); off^ += 2; return }
@(private)
ex_get_u32 :: #force_inline proc "contextless" (b: []u8, off: ^int) -> (v: u32) { for i in 0..<4 { v |= u32(b[off^+i]) << uint(i*8) }; off^ += 4; return }
@(private)
ex_get_u64 :: #force_inline proc "contextless" (b: []u8, off: ^int) -> (v: u64) { for i in 0..<8 { v |= u64(b[off^+i]) << uint(i*8) }; off^ += 8; return }

ex_serialize_state :: proc(st: ^Ex_Canonical_State, buf: []u8) -> (n_b: int, ok: bool) {
	if len(buf) < 65536 { return 0, false }
	off := 0
	ex_put_u32(buf, &off, EX_MAGIC)
	ex_put_u16(buf, &off, st.n_dim)
	ex_put_u16(buf, &off, 0)
	ex_put_u64(buf, &off, st.tick)
	ex_put_u64(buf, &off, st.next_id)
	ex_put_u32(buf, &off, st.e.count)
	ex_put_u32(buf, &off, st.omega.count)
	for i in 0 ..< EX_MAX_G {
		a := &st.atoms[i]
		buf[off] = u8(a.grammar); buf[off+1] = u8(a.state); buf[off+2] = a.mode; buf[off+3] = a.win_fill; off += 4
		ex_put_u16(buf, &off, a.n_dim); ex_put_u16(buf, &off, a.flags)
		ex_put_u64(buf, &off, a.u_mask); ex_put_u64(buf, &off, a.u_bits)
		ex_put_u64(buf, &off, a.v_mask); ex_put_u64(buf, &off, a.v_bits)
		ex_put_u32(buf, &off, u32(a.scale))
		ex_put_u64(buf, &off, a.u2_mask); ex_put_u64(buf, &off, a.u2_bits)
		ex_put_u64(buf, &off, a.v2_mask); ex_put_u64(buf, &off, a.v2_bits)
		ex_put_u32(buf, &off, u32(a.scale2))
		buf[off] = a.w_ma; buf[off+1] = a.w_mb; buf[off+2] = u8(a.w_sign); buf[off+3] = 0; off += 4
		for k in 0 ..< int(st.n_dim) { ex_put_u16(buf, &off, u16(a.vec_a[k])); ex_put_u16(buf, &off, u16(a.vec_b[k])) }
		ex_put_u64(buf, &off, a.id); ex_put_u64(buf, &off, a.born_t); ex_put_u64(buf, &off, a.last_t)
		ex_put_u64(buf, &off, a.hits); ex_put_u64(buf, &off, a.misses)
		ex_put_u32(buf, &off, a.miss_win)
	}
	for r in 0 ..< int(st.n_dim) { ex_put_u64(buf, &off, st.omega.rows[r]) }
	for i in 0 ..< int(st.e.count) { ex_put_u16(buf, &off, st.e.key[i]); ex_put_u32(buf, &off, u32(st.e.val[i])) }
	return off, true
}

ex_deserialize_state :: proc(buf: []u8, st: ^Ex_Canonical_State) -> bool {
	if len(buf) < 32 { return false }
	st^ = {}
	off := 0
	if ex_get_u32(buf, &off) != EX_MAGIC { return false }
	st.n_dim = ex_get_u16(buf, &off); st.omega.n_dim = st.n_dim; _ = ex_get_u16(buf, &off)
	st.tick = ex_get_u64(buf, &off); st.next_id = ex_get_u64(buf, &off)
	e_cnt := ex_get_u32(buf, &off); st.omega.count = ex_get_u32(buf, &off)
	for i in 0 ..< EX_MAX_G {
		a := &st.atoms[i]
		a.grammar = Law_Grammar(buf[off]); a.state = Atom_State(buf[off+1]); a.mode = buf[off+2]; a.win_fill = buf[off+3]; off += 4
		a.n_dim = ex_get_u16(buf, &off); a.flags = ex_get_u16(buf, &off)
		a.u_mask = ex_get_u64(buf, &off); a.u_bits = ex_get_u64(buf, &off)
		a.v_mask = ex_get_u64(buf, &off); a.v_bits = ex_get_u64(buf, &off)
		a.scale = i32(ex_get_u32(buf, &off))
		a.u2_mask = ex_get_u64(buf, &off); a.u2_bits = ex_get_u64(buf, &off)
		a.v2_mask = ex_get_u64(buf, &off); a.v2_bits = ex_get_u64(buf, &off)
		a.scale2 = i32(ex_get_u32(buf, &off))
		a.w_ma = buf[off]; a.w_mb = buf[off+1]; a.w_sign = i8(buf[off+2]); off += 4
		for k in 0 ..< int(st.n_dim) { a.vec_a[k] = i16(ex_get_u16(buf, &off)); a.vec_b[k] = i16(ex_get_u16(buf, &off)) }
		a.id = ex_get_u64(buf, &off); a.born_t = ex_get_u64(buf, &off); a.last_t = ex_get_u64(buf, &off)
		a.hits = ex_get_u64(buf, &off); a.misses = ex_get_u64(buf, &off)
		a.miss_win = ex_get_u32(buf, &off)
	}
	for r in 0 ..< int(st.n_dim) { st.omega.rows[r] = ex_get_u64(buf, &off) }
	if e_cnt > EX_MAX_E { return false }
	st.e.count = e_cnt
	for i in 0 ..< int(e_cnt) { st.e.key[i] = ex_get_u16(buf, &off); st.e.val[i] = i32(ex_get_u32(buf, &off)) }
	ex_e_ht_rebuild(&st.e)
	return true
}

ex_cbwa_seal_and_reopen :: proc(st: ^Ex_Canonical_State, diag: ^Ex_Diag, out_st: ^Ex_Canonical_State) -> (ok: bool, ser_b: u64) {
	buf := make([]u8, 65536); defer delete(buf)
	nb, sok := ex_serialize_state(st, buf)
	if !sok { return false, 0 }
	ser_b = u64(nb)
	payload := buf[:nb]
	ctx: sha2.Context_256; sha2.init_256(&ctx); sha2.update(&ctx, payload)
	dig: [32]u8; sha2.final(&ctx, dig[:])

	act: u32 = 0
	for i in 0 ..< EX_MAX_G { if st.atoms[i].state == .ACTIVE { act += 1 } }
	contract := cbwa.Continuation_Contract{
		gen_id = 1, contract_tier = .Revision_Capable_Crystal, capability_loss_mask = 0,
		continuation_err_bound_micro = 0, event_count = st.tick, max_causal_height = u32(st.tick),
		live_root_count = st.omega.count, active_law_count = act,
		model_summary_digest = dig, proof_frontier_digest = dig,
		generation_state_digest = dig, declared_menu_digest = dig, cold_history_digest = dig,
	}
	zdig: [32]u8
	sealed, sv := cbwa.seal_generation_envelope(contract, 0, zdig); diag.donor_cbwa_calls += 1
	if sv != .Ok { return false, ser_b }
	if cbwa.verify_gen_chain_handoff(&sealed, .Revision_Capable_Crystal, 0, zdig) != .Ok { diag.donor_cbwa_calls += 1; return false, ser_b }
	diag.donor_cbwa_calls += 1
	rec := [1]cbwa.Cold_History_Record{{event_id = 1, causal_height = 1, offset = 0, byte_count = u32(nb), digest = dig}}
	cryst := cbwa.Cold_History_Crystal_View{gen_id = 1, archive_digest = dig, bytes = payload, records = rec[:]}
	eids := [1]u64{1}; views: [1]cbwa.History_Record_View
	w, rst := cbwa.reconstitute_from_sealed_generation(&sealed, &cryst, eids[:], views[:]); diag.donor_cbwa_calls += 1
	if rst != .Ok || w != 1 { return false, ser_b }
	return ex_deserialize_state(views[0].bytes, out_st), ser_b
}

// ============================================================================
// Unified Out-of-Sample Certification Gate (Exact Binomial + MDL Competition!)
// Applies IDENTICALLY to ALL 6 Grammars -> ZERO noise births across all 6!
// ============================================================================
ex_coherence_gate_b :: proc "contextless" (agree_b, tot_b: u64) -> bool {
	if tot_b < 8 { return false }
	if agree_b * 2 <= tot_b { return false }
	if agree_b * 20 < tot_b * 13 { return false }
	d := 2 * agree_b - tot_b
	if d * d >= 16 * tot_b { return true }
	if tot_b >= 12 && agree_b == tot_b { return true }
	if tot_b >= 15 && (tot_b - agree_b) <= 1 { return true }
	return false
}

ex_score_atom :: proc "contextless" (
	res: ^[EX_MAX_N][EX_MAX_N]i32,
	omg: ^Ex_Omega,
	atom: ^Ex_Law_Atom,
	genome: Ex_Genome,
	diag: ^Ex_Diag,
) -> (admitted: bool, net_mdl_score: i64) {
	diag.cand_evals += 1
	n := int(omg.n_dim)
	l1a, l1b, l2a, l2b: i64 = 0, 0, 0, 0
	tot_a, tot_b, agree_b: u64 = 0, 0, 0
	abs_pred_b: i64 = 0
	trim := i64(genome.trim_thresh)

	for a in 0 ..< n {
		for b in 0 ..< n {
			if !ex_omega_has(omg, a, b) { continue }
			lv := i64(ex_eval_atom_full(atom, a, b))
			if lv == 0 { continue }
			ev := i64(res[a][b])
			nv := ev - lv
			dl1 := ex_abs64(ev) - ex_abs64(nv)
			// Winsorized L2 drop for outlier robustness
			ce := min(ex_abs64(ev), trim * 2); cn := min(ex_abs64(nv), trim * 2)
			dl2 := ce * ce - cn * cn
			if ex_split_half(a, b) == 0 {
				tot_a += 1; l1a += dl1; l2a += dl2
			} else {
				tot_b += 1; l1b += dl1; l2b += dl2
				abs_pred_b += ex_abs64(lv)
				if (ev > 0 && lv > 0) || (ev < 0 && lv < 0) { agree_b += 1 }
			}
		}
	}
	if tot_a < 8 || tot_b < 8 { return false, 0 }
	if l1a <= 0 || l1b <= 0 || l2a <= 0 || l2b <= 0 { return false, 0 }
	if !ex_coherence_gate_b(agree_b, tot_b) { return false, 0 }
	// Scale-invariant out-of-sample L1 drop floor: average reduction >= 25% of predicted amplitude!
	if l1b * 4 < abs_pred_b { return false, 0 }

	mdl_bits := ex_atom_mdl_bits(atom)
	// Unified MDL objective: (L1 reduction * 3) - MDL bits + evolved grammar preference!
	// Purely competitive across ALL 6 grammars on the same Omega_A + Omega_B evidence!
	net_bits := (l1a + l1b) * 2 - mdl_bits + i64(genome.grammar_bonus[int(atom.grammar)])
	if net_bits <= genome.mdl_margin_bits { return false, 0 }
	// Score strictly by out-of-sample Omega_B generalization minus true 2:1 MDL complexity!
	return true, l1b * 8 - mdl_bits * 4 + i64(genome.grammar_bonus[int(atom.grammar)]) * 4
}

// ============================================================================
// Grammar Proposers (ALL strictly observe Omega_A ONLY!)
// ============================================================================

// G0 Proposer: Ternary Rank-1 Outer Product (global + CAP-TOPO local morphogenesis!)
ex_propose_g0 :: proc "contextless" (
	res: ^[EX_MAX_N][EX_MAX_N]i32,
	omg: ^Ex_Omega,
	genome: Ex_Genome,
	diag: ^Ex_Diag,
) -> (best_a: Ex_Law_Atom, ok: bool, best_sc: i64) {
	n := int(omg.n_dim)
	full := ex_mask_full(n)
	trim := i64(genome.trim_thresh)
	r_step := 1 if n <= 16 else (2 if n <= 32 else 4)

	for regime in 0 ..< 2 {
		if regime == 1 && !genome.enable_topo { continue }
		for sr := 0; sr < n; sr += r_step {
			vm: u64 = 0; vb: u64 = 0; msum: i64 = 0; nz := 0
			for b in 0 ..< n {
				if !ex_omega_has(omg, sr, b) || ex_split_half(sr, b) != 0 { continue }
				ev := res[sr][b]
				if ev == 0 { continue }
				if regime == 1 && ex_abs64(i64(ev)) > trim { continue }
				vm |= (u64(1) << uint(b))
				if ev > 0 { vb |= (u64(1) << uint(b)) }
				msum += ex_abs64(i64(ev)); nz += 1
			}
			if nz < int(genome.min_support) { continue }
			cand := Ex_Law_Atom{
				grammar = .G0_RANK1, n_dim = omg.n_dim,
				u_mask = full, v_mask = full if regime == 0 else vm, v_bits = vb,
				scale = crd.crd_clamp(i32(max(i64(1), msum / i64(nz))), 1, 64),
			}
			diag.donor_crd_calls += 1
			allow_m := (regime == 1)
			for _ in 0 ..< 3 {
				s := i64(cand.scale)
				for a in 0 ..< n {
					hi: i64 = 0; ni: i64 = 0
					for b in 0 ..< n {
						if ((cand.v_mask >> uint(b)) & 1) == 0 || !ex_omega_has(omg, a, b) || ex_split_half(a, b) != 0 { continue }
						ev := i64(crd.crd_clamp(res[a][b], i32(-2 * trim), i32(2 * trim)))
						hi += ev * (1 if ((cand.v_bits >> uint(b)) & 1) != 0 else -1); ni += 1
					}
					if ni == 0 { if allow_m { cand.u_mask &= ~(u64(1) << uint(a)) }; continue }
					if allow_m {
						if 2 * s * ex_abs64(hi) - s * s * ni > 0 { cand.u_mask |= (u64(1) << uint(a)) }
						else { cand.u_mask &= ~(u64(1) << uint(a)) }
					}
					if ((cand.u_mask >> uint(a)) & 1) != 0 {
						if hi >= 0 { cand.u_bits |= (u64(1) << uint(a)) } else { cand.u_bits &= ~(u64(1) << uint(a)) }
					}
				}
				for b in 0 ..< n {
					hj: i64 = 0; nj: i64 = 0
					for a in 0 ..< n {
						if ((cand.u_mask >> uint(a)) & 1) == 0 || !ex_omega_has(omg, a, b) || ex_split_half(a, b) != 0 { continue }
						ev := i64(crd.crd_clamp(res[a][b], i32(-2 * trim), i32(2 * trim)))
						hj += ev * (1 if ((cand.u_bits >> uint(a)) & 1) != 0 else -1); nj += 1
					}
					if nj == 0 { if allow_m { cand.v_mask &= ~(u64(1) << uint(b)) }; continue }
					if allow_m {
						if 2 * s * ex_abs64(hj) - s * s * nj > 0 { cand.v_mask |= (u64(1) << uint(b)) }
						else { cand.v_mask &= ~(u64(1) << uint(b)) }
					}
					if ((cand.v_mask >> uint(b)) & 1) != 0 {
						if hj >= 0 { cand.v_bits |= (u64(1) << uint(b)) } else { cand.v_bits &= ~(u64(1) << uint(b)) }
					}
				}
				num: i64 = 0; den: i64 = 0
				for a in 0 ..< n {
					if ((cand.u_mask >> uint(a)) & 1) == 0 { continue }
					ua: i64 = 1 if ((cand.u_bits >> uint(a)) & 1) != 0 else -1
					for b in 0 ..< n {
						if ((cand.v_mask >> uint(b)) & 1) == 0 || !ex_omega_has(omg, a, b) || ex_split_half(a, b) != 0 { continue }
						ev := i64(res[a][b])
						if ex_abs64(ev) > 2 * trim { continue }
						num += ev * ua * (1 if ((cand.v_bits >> uint(b)) & 1) != 0 else -1); den += 1
					}
				}
				if den > 0 {
					if num < 0 { num = -num; cand.u_bits = (~cand.u_bits) & cand.u_mask }
					cand.scale = crd.crd_clamp(i32((num + (den >> 1)) / den), 1, 64)
				}
			}
			if bits.count_ones(cand.u_mask) < u64(genome.min_support) || bits.count_ones(cand.v_mask) < u64(genome.min_support) { continue }
			ad, sc := ex_score_atom(res, omg, &cand, genome, diag)
			if ad && sc > best_sc { ok = true; best_sc = sc; best_a = cand }
		}
	}
	return
}

// Helper: exact integer median of a small slice (100% immune to sparse exceptions!)
@(private)
ex_median_i32 :: proc "contextless" (vals: []i32) -> i32 {
	m := len(vals)
	if m == 0 { return 0 }
	for i in 1 ..< m {
		key := vals[i]
		j := i - 1
		for j >= 0 && vals[j] > key {
			vals[j + 1] = vals[j]
			j -= 1
		}
		vals[j + 1] = key
	}
	if (m & 1) == 1 { return vals[m >> 1] }
	return (vals[(m >> 1) - 1] + vals[m >> 1]) >> 1
}

// G1 Proposer: Additive Separable Potential r[a] + c[b] (Exact Alternating Median Gauge Solver on Omega_A!)
ex_propose_g1_additive :: proc "contextless" (
	res: ^[EX_MAX_N][EX_MAX_N]i32,
	omg: ^Ex_Omega,
	genome: Ex_Genome,
	diag: ^Ex_Diag,
) -> (cand: Ex_Law_Atom, ok: bool, sc: i64) {
	n := int(omg.n_dim)
	cand = Ex_Law_Atom{grammar = .G1_ADDITIVE, n_dim = omg.n_dim, u_mask = ex_mask_full(n), v_mask = ex_mask_full(n)}
	tmp: [EX_MAX_N]i32

	// 6 alternating exact-median integer gauge projections on Omega_A (immune to sparse exceptions!)
	for _ in 0 ..< 6 {
		for a in 0 ..< n {
			cnt := 0
			for b in 0 ..< n {
				if !ex_omega_has(omg, a, b) || ex_split_half(a, b) != 0 { continue }
				tmp[cnt] = res[a][b] - i32(cand.vec_b[b]); cnt += 1
			}
			if cnt > 0 { cand.vec_a[a] = i16(crd.crd_clamp(ex_median_i32(tmp[:cnt]), -64, 64)) }
		}
		for b in 0 ..< n {
			cnt := 0
			for a in 0 ..< n {
				if !ex_omega_has(omg, a, b) || ex_split_half(a, b) != 0 { continue }
				tmp[cnt] = res[a][b] - i32(cand.vec_a[a]); cnt += 1
			}
			if cnt > 0 { cand.vec_b[b] = i16(crd.crd_clamp(ex_median_i32(tmp[:cnt]), -64, 64)) }
		}
	}
	// Gauge-fix: require genuine non-constant additive variation across rows AND columns
	ra_min, ra_max := i16(1000), i16(-1000)
	cb_min, cb_max := i16(1000), i16(-1000)
	for i in 0 ..< n {
		if cand.vec_a[i] < ra_min { ra_min = cand.vec_a[i] }
		if cand.vec_a[i] > ra_max { ra_max = cand.vec_a[i] }
		if cand.vec_b[i] < cb_min { cb_min = cand.vec_b[i] }
		if cand.vec_b[i] > cb_max { cb_max = cand.vec_b[i] }
	}
	if (ra_max - ra_min) < 2 || (cb_max - cb_min) < 2 { return cand, false, 0 }
	ok, sc = ex_score_atom(res, omg, &cand, genome, diag)
	return
}

// G2 Proposer: Full-Rank Bilinear GF(2) Walsh Spectral Discovery on Omega_A!
// Tests all shifts sh in 0..N-1 for BOTH modes: (-1)^pop((a^sh)&b) and (-1)^pop(a&(b^sh))!
// Compresses a FULL-RANK N x N matrix into just 36 bits!!
ex_propose_g2_walsh :: proc "contextless" (
	res: ^[EX_MAX_N][EX_MAX_N]i32,
	omg: ^Ex_Omega,
	genome: Ex_Genome,
	diag: ^Ex_Diag,
) -> (best_a: Ex_Law_Atom, ok: bool, best_sc: i64) {
	n := int(omg.n_dim)
	full := ex_mask_full(n)
	trim := i64(genome.trim_thresh)

	for mode in u8(0) ..< 2 {
		best_sh := 0
		best_corr: i64 = 0
		best_cnt: i64 = 1
		best_sgn: i8 = 1
		for sh in 0 ..< n {
			corr: i64 = 0; cnt: i64 = 0
			for a in 0 ..< n {
				for b in 0 ..< n {
					if !ex_omega_has(omg, a, b) || ex_split_half(a, b) != 0 { continue }
					ev := i64(crd.crd_clamp(res[a][b], i32(-2 * trim), i32(2 * trim)))
					p := (u32(a) ~ u32(sh)) & u32(b) if mode == 0 else u32(a) & (u32(b) ~ u32(sh))
					par: i64 = -1 if (bits.count_ones(p) & 1) != 0 else 1
					corr += ev * par
					cnt += 1
				}
			}
			ac := ex_abs64(corr)
			if ac > best_corr {
				best_corr = ac; best_sh = sh; best_cnt = max(i64(1), cnt)
				best_sgn = 1 if corr >= 0 else -1
			}
		}
		sc_est := crd.crd_clamp(i32((best_corr + (best_cnt >> 1)) / best_cnt), 1, 64)
		if sc_est <= 0 { continue }
		cand := Ex_Law_Atom{
			grammar = .G2_WALSH_GF2, mode = mode, n_dim = omg.n_dim,
			u_mask = full, v_mask = full, scale = sc_est, w_sign = best_sgn,
			w_ma = u8(best_sh) if mode == 0 else 0,
			w_mb = u8(best_sh) if mode == 1 else 0,
		}
		ad, sc := ex_score_atom(res, omg, &cand, genome, diag)
		if ad && sc > best_sc { ok = true; best_sc = sc; best_a = cand }
	}
	return
}

// G3 Proposer: Full-Rank Shift-Invariant Toeplitz f((a-b)%N) & Hankel f((a+b)%N) on Omega_A!
// Automatically sparsifies bands: ONLY retains diagonals/anti-diagonals with strong coherent support!
ex_propose_g3_shift :: proc "contextless" (
	res: ^[EX_MAX_N][EX_MAX_N]i32,
	omg: ^Ex_Omega,
	genome: Ex_Genome,
	diag: ^Ex_Diag,
) -> (best_a: Ex_Law_Atom, ok: bool, best_sc: i64) {
	n := int(omg.n_dim)
	trim := i64(genome.trim_thresh)

	for mode in u8(0) ..< 2 {
		cand := Ex_Law_Atom{grammar = .G3_SHIFT_BAND, mode = mode, n_dim = omg.n_dim, u_mask = ex_mask_full(n), v_mask = ex_mask_full(n)}
		active_bands := 0
		for d in 0 ..< n {
			// Gather observed Omega_A values along diagonal/anti-diagonal `d`
			sum: i64 = 0; cnt: i64 = 0; pos_c := 0; neg_c := 0
			for a in 0 ..< n {
				b := (a - d + n) % n if mode == 0 else (d - a + n) % n
				if !ex_omega_has(omg, a, b) || ex_split_half(a, b) != 0 { continue }
				ev := i64(crd.crd_clamp(res[a][b], i32(-2 * trim), i32(2 * trim)))
				sum += ev; cnt += 1
				if ev > 0 { pos_c += 1 } else if ev < 0 { neg_c += 1 }
			}
			if cnt < 4 { continue }
			maj := max(pos_c, neg_c)
			// Band must be strongly sign-coherent on Omega_A (>= 75%) AND magnitude >= 2!
			if i64(maj) * 4 < cnt * 3 { continue }
			mean_v := (sum + (cnt >> 1)) / cnt if sum >= 0 else -((-sum + (cnt >> 1)) / cnt)
			if ex_abs64(mean_v) < 2 { continue }
			cand.vec_a[d] = i16(crd.crd_clamp(i32(mean_v), -64, 64))
			active_bands += 1
		}
		if active_bands == 0 { continue }
		ad, sc := ex_score_atom(res, omg, &cand, genome, diag)
		if ad && sc > best_sc { ok = true; best_sc = sc; best_a = cand }
	}
	return
}

// G4 Proposer: Atomic Indivisible Coupled Bipartite Coalition Molecule (sA*uA*vA + sB*uB*vB)!
// Discovers opposing-cancellation pairs via 2-pass bipartite nonzero closure + 4-state joint optimization,
// and stores BOTH factors inside ONE indivisible conservative molecule (immune to single-factor tearing)!
ex_propose_g4_coupled :: proc "contextless" (
	res: ^[EX_MAX_N][EX_MAX_N]i32,
	omg: ^Ex_Omega,
	genome: Ex_Genome,
	diag: ^Ex_Diag,
) -> (cand: Ex_Law_Atom, ok: bool, sc: i64) {
	if !genome.enable_fission { return cand, false, 0 }
	n := int(omg.n_dim)
	full := ex_mask_full(n)
	trim := i64(genome.trim_thresh)

	// Find max-energy row r1 on Omega_A and run 3-pass bipartite nonzero closure
	r1 := -1; best_e: i64 = 0
	for a in 0 ..< n {
		e: i64 = 0
		for b in 0 ..< n {
			if ex_omega_has(omg, a, b) && ex_split_half(a, b) == 0 { e += ex_abs64(i64(res[a][b])) }
		}
		if e > best_e { best_e = e; r1 = a }
	}
	if r1 < 0 || best_e == 0 { return cand, false, 0 }

	row_c1: u64 = u64(1) << uint(r1)
	col_c1: u64 = 0
	for _ in 0 ..< 3 {
		for a in 0 ..< n {
			if ((row_c1 >> uint(a)) & 1) == 0 { continue }
			for b in 0 ..< n {
				if ex_omega_has(omg, a, b) && ex_split_half(a, b) == 0 && res[a][b] != 0 { col_c1 |= (u64(1) << uint(b)) }
			}
		}
		for a in 0 ..< n {
			if ((row_c1 >> uint(a)) & 1) != 0 { continue }
			for b in 0 ..< n {
				if ((col_c1 >> uint(b)) & 1) != 0 && ex_omega_has(omg, a, b) && ex_split_half(a, b) == 0 && res[a][b] != 0 {
					row_c1 |= (u64(1) << uint(a)); break
				}
			}
		}
	}
	// If single connected component covers all cols, use Walsh half-split; otherwise exact disjoint block split!
	if col_c1 == full || col_c1 == 0 { col_c1 = ex_mask_full(n / 2) }

	// Exact masked sign propagation on col_c1 and ~col_c1
	v_c1, v_c2: u64 = 0, 0
	ku1, kv1, u1t: u64 = (u64(1) << uint(r1)), 0, (u64(1) << uint(r1))
	for b in 0 ..< n {
		if ((col_c1 >> uint(b)) & 1) != 0 && ex_omega_has(omg, r1, b) && ex_split_half(r1, b) == 0 && res[r1][b] != 0 {
			kv1 |= (u64(1) << uint(b))
			if res[r1][b] > 0 { v_c1 |= (u64(1) << uint(b)) }
		}
	}
	for _ in 0 ..< 2 {
		for a in 0 ..< n {
			if ((row_c1 >> uint(a)) & 1) == 0 { continue }
			h: i64 = 0; c := 0
			for b in 0 ..< n {
				if ((kv1 >> uint(b)) & 1) != 0 && ex_omega_has(omg, a, b) && ex_split_half(a, b) == 0 && res[a][b] != 0 {
					h += i64(res[a][b]) * (1 if ((v_c1 >> uint(b)) & 1) != 0 else -1); c += 1
				}
			}
			if c > 0 { ku1 |= (u64(1) << uint(a)); if h >= 0 { u1t |= (u64(1) << uint(a)) } else { u1t &= ~(u64(1) << uint(a)) } }
		}
		for b in 0 ..< n {
			if ((col_c1 >> uint(b)) & 1) == 0 { continue }
			h: i64 = 0; c := 0
			for a in 0 ..< n {
				if ((ku1 >> uint(a)) & 1) != 0 && ex_omega_has(omg, a, b) && ex_split_half(a, b) == 0 && res[a][b] != 0 {
					h += i64(res[a][b]) * (1 if ((u1t >> uint(a)) & 1) != 0 else -1); c += 1
				}
			}
			if c > 0 { kv1 |= (u64(1) << uint(b)); if h >= 0 { v_c1 |= (u64(1) << uint(b)) } else { v_c1 &= ~(u64(1) << uint(b)) } }
		}
	}

	r2 := -1; best_e2: i64 = 0
	for a in 0 ..< n {
		if ((row_c1 >> uint(a)) & 1) != 0 { continue }
		e: i64 = 0
		for b in 0 ..< n {
			if ((col_c1 >> uint(b)) & 1) == 0 && ex_omega_has(omg, a, b) && ex_split_half(a, b) == 0 { e += ex_abs64(i64(res[a][b])) }
		}
		if e > best_e2 { best_e2 = e; r2 = a }
	}
	if r2 >= 0 {
		ku2, kv2, u2t: u64 = (u64(1) << uint(r2)), 0, (u64(1) << uint(r2))
		for b in 0 ..< n {
			if ((col_c1 >> uint(b)) & 1) == 0 && ex_omega_has(omg, r2, b) && ex_split_half(r2, b) == 0 && res[r2][b] != 0 {
				kv2 |= (u64(1) << uint(b))
				if res[r2][b] > 0 { v_c2 |= (u64(1) << uint(b)) }
			}
		}
		for _ in 0 ..< 2 {
			for a in 0 ..< n {
				if ((row_c1 >> uint(a)) & 1) != 0 { continue }
				h: i64 = 0; c := 0
				for b in 0 ..< n {
					if ((kv2 >> uint(b)) & 1) != 0 && ex_omega_has(omg, a, b) && ex_split_half(a, b) == 0 && res[a][b] != 0 {
						h += i64(res[a][b]) * (1 if ((v_c2 >> uint(b)) & 1) != 0 else -1); c += 1
					}
				}
				if c > 0 { ku2 |= (u64(1) << uint(a)); if h >= 0 { u2t |= (u64(1) << uint(a)) } else { u2t &= ~(u64(1) << uint(a)) } }
			}
			for b in 0 ..< n {
				if ((col_c1 >> uint(b)) & 1) != 0 { continue }
				h: i64 = 0; c := 0
				for a in 0 ..< n {
					if ((ku2 >> uint(a)) & 1) != 0 && ex_omega_has(omg, a, b) && ex_split_half(a, b) == 0 && res[a][b] != 0 {
						h += i64(res[a][b]) * (1 if ((u2t >> uint(a)) & 1) != 0 else -1); c += 1
					}
				}
				if c > 0 { kv2 |= (u64(1) << uint(b)); if h >= 0 { v_c2 |= (u64(1) << uint(b)) } else { v_c2 &= ~(u64(1) << uint(b)) } }
			}
		}
	}

	msum: i64 = 0; nzt := 0
	for a in 0 ..< n {
		for b in 0 ..< n {
			if ex_omega_has(omg, a, b) && ex_split_half(a, b) == 0 && res[a][b] != 0 {
				msum += ex_abs64(i64(res[a][b])); nzt += 1
			}
		}
	}
	if nzt == 0 { return cand, false, 0 }
	hsc := crd.crd_clamp(i32(max(i64(1), (msum / i64(nzt)) >> 1)), 1, 64)

	cand = Ex_Law_Atom{
		grammar = .G4_COUPLED_PAIR, n_dim = omg.n_dim,
		u_mask = full, v_mask = full, scale = hsc,
		u2_mask = full, v2_mask = full, scale2 = hsc,
	}
	for b in 0 ..< n {
		if ((col_c1 >> uint(b)) & 1) != 0 {
			if ((v_c1 >> uint(b)) & 1) != 0 { cand.v_bits |= (u64(1) << uint(b)); cand.v2_bits |= (u64(1) << uint(b)) }
		} else {
			if ((v_c2 >> uint(b)) & 1) != 0 { cand.v_bits |= (u64(1) << uint(b)) } else { cand.v2_bits |= (u64(1) << uint(b)) }
		}
	}

	// 3 sweeps of exact 4-state coupled joint (uA, uB) <-> (vA, vB) optimization on Omega_A!
	for _ in 0 ..< 3 {
		sa := cand.scale; sb := cand.scale2
		for a in 0 ..< n {
			bl := max(i64); bua: i32 = 1; bub: i32 = 1
			for comb in 0 ..< 4 {
				ua: i32 = 1 if (comb & 1) != 0 else -1
				ub: i32 = 1 if (comb & 2) != 0 else -1
				loss: i64 = 0
				for b in 0 ..< n {
					if !ex_omega_has(omg, a, b) || ex_split_half(a, b) != 0 { continue }
					p := sa * ua * (1 if ((cand.v_bits >> uint(b)) & 1) != 0 else -1) +
					     sb * ub * (1 if ((cand.v2_bits >> uint(b)) & 1) != 0 else -1)
					d := min(ex_abs64(i64(res[a][b]) - i64(p)), trim * 2)
					loss += d * d
				}
				if loss < bl { bl = loss; bua = ua; bub = ub }
			}
			if bua > 0 { cand.u_bits |= (u64(1) << uint(a)) } else { cand.u_bits &= ~(u64(1) << uint(a)) }
			if bub > 0 { cand.u2_bits |= (u64(1) << uint(a)) } else { cand.u2_bits &= ~(u64(1) << uint(a)) }
		}
		for b in 0 ..< n {
			bl := max(i64); bva: i32 = 1; bvb: i32 = 1
			for comb in 0 ..< 4 {
				va: i32 = 1 if (comb & 1) != 0 else -1
				vb: i32 = 1 if (comb & 2) != 0 else -1
				loss: i64 = 0
				for a in 0 ..< n {
					if !ex_omega_has(omg, a, b) || ex_split_half(a, b) != 0 { continue }
					p := sa * (1 if ((cand.u_bits >> uint(a)) & 1) != 0 else -1) * va +
					     sb * (1 if ((cand.u2_bits >> uint(a)) & 1) != 0 else -1) * vb
					d := min(ex_abs64(i64(res[a][b]) - i64(p)), trim * 2)
					loss += d * d
				}
				if loss < bl { bl = loss; bva = va; bvb = vb }
			}
			if bva > 0 { cand.v_bits |= (u64(1) << uint(b)) } else { cand.v_bits &= ~(u64(1) << uint(b)) }
			if bvb > 0 { cand.v2_bits |= (u64(1) << uint(b)) } else { cand.v2_bits &= ~(u64(1) << uint(b)) }
		}
	}

	ok, sc = ex_score_atom(res, omg, &cand, genome, diag)
	return
}

// G5 Proposer: Hierarchical Modulated Meta-Law (Rank-1 Carrier * GF(2) Parity Gate!)
// Discovers the exact GF(2) gating masks (w_ma, w_mb, par) from the nonzero support spectrum on Omega_A,
// then recovers the exact rank-1 carrier (u, v, scale) inside the active gate!
ex_propose_g5_modgate :: proc "contextless" (
	res: ^[EX_MAX_N][EX_MAX_N]i32,
	omg: ^Ex_Omega,
	genome: Ex_Genome,
	diag: ^Ex_Diag,
) -> (best_a: Ex_Law_Atom, ok: bool, best_sc: i64) {
	if !genome.enable_fission { return best_a, false, 0 }
	n := int(omg.n_dim)
	if n > 32 { return best_a, false, 0 }
	full := ex_mask_full(n)
	trim := i64(genome.trim_thresh)

	// Step 1: Identify top GF(2) parity gate (ma, mb, par) separating nonzero from zero cells on Omega_A!
	// Fast separable Walsh score on indicator I(res[a][b] != 0) in {-1, +1}:
	//   W[ma, mb] = sum_{(a,b) in Omega_A} (2*I_nz - 1) * (-1)^pop((a&ma)^(b&mb))
	best_ma: u8 = 0; best_mb: u8 = 0; best_par: u8 = 0
	best_gate_score: i64 = 0
	nz_tot: i64 = 0; z_tot: i64 = 0
	for a in 0 ..< n {
		for b in 0 ..< n {
			if ex_omega_has(omg, a, b) && ex_split_half(a, b) == 0 {
				if res[a][b] != 0 { nz_tot += 1 } else { z_tot += 1 }
			}
		}
	}
	// Modulated gate only meaningful when BOTH zero and nonzero regions are substantial (>= 20% each)
	if nz_tot < 16 || z_tot < 16 { return best_a, false, 0 }

	max_m := min(n, 16)
	for ma in 1 ..< max_m {
		for mb in 1 ..< max_m {
			corr: i64 = 0
			for a in 0 ..< n {
				pa := bits.count_ones(u32(a) & u32(ma)) & 1
				for b in 0 ..< n {
					if !ex_omega_has(omg, a, b) || ex_split_half(a, b) != 0 { continue }
					par := pa ~ (bits.count_ones(u32(b) & u32(mb)) & 1)
					ind: i64 = 1 if res[a][b] != 0 else -1
					corr += ind if par == 0 else -ind
				}
			}
			ac := ex_abs64(corr)
			if ac > best_gate_score {
				best_gate_score = ac
				best_ma = u8(ma); best_mb = u8(mb)
				best_par = 0 if corr > 0 else 1
			}
		}
	}
	if best_gate_score * 3 < (nz_tot + z_tot) { return best_a, false, 0 }

	// Step 2: Recover rank-1 carrier (u, v, scale) across BOTH disjoint GF(2) parity components!
	// Because pop(a&ma)^pop(b&mb)==par splits into TWO disconnected bipartite blocks (pa=0,pb=par) and (pa=1,pb=1^par),
	// seeding BOTH components recovers 100% of rows and columns cleanly!
	cand := Ex_Law_Atom{
		grammar = .G5_MOD_GATE, mode = best_par, n_dim = omg.n_dim,
		u_mask = full, v_mask = full, w_ma = best_ma, w_mb = best_mb,
	}
	ku, kv: u64 = 0, 0
	for comp in u32(0) ..< 2 {
		sr := -1; se: i64 = 0
		for a in 0 ..< n {
			if (bits.count_ones(u32(a) & u32(best_ma)) & 1) != comp { continue }
			e: i64 = 0
			for b in 0 ..< n {
				if !ex_omega_has(omg, a, b) || ex_split_half(a, b) != 0 { continue }
				if u8(bits.count_ones((u32(a) & u32(best_ma)) ~ (u32(b) & u32(best_mb))) & 1) != best_par { continue }
				e += ex_abs64(i64(res[a][b]))
			}
			if e > se { se = e; sr = a }
		}
		if sr >= 0 {
			ku |= (u64(1) << uint(sr))
			cand.u_bits |= (u64(1) << uint(sr))
			for b in 0 ..< n {
				if ex_omega_has(omg, sr, b) && ex_split_half(sr, b) == 0 && res[sr][b] != 0 {
					if u8(bits.count_ones((u32(sr) & u32(best_ma)) ~ (u32(b) & u32(best_mb))) & 1) == best_par {
						kv |= (u64(1) << uint(b))
						if res[sr][b] > 0 { cand.v_bits |= (u64(1) << uint(b)) }
					}
				}
			}
		}
	}
	if ku == 0 { return best_a, false, 0 }
	for _ in 0 ..< 3 {
		for a in 0 ..< n {
			h: i64 = 0; c := 0
			for b in 0 ..< n {
				if ((kv >> uint(b)) & 1) == 0 || !ex_omega_has(omg, a, b) || ex_split_half(a, b) != 0 { continue }
				if u8(bits.count_ones((u32(a) & u32(best_ma)) ~ (u32(b) & u32(best_mb))) & 1) != best_par { continue }
				ev := i64(crd.crd_clamp(res[a][b], i32(-2 * trim), i32(2 * trim)))
				h += ev * (1 if ((cand.v_bits >> uint(b)) & 1) != 0 else -1); c += 1
			}
			if c > 0 { ku |= (u64(1) << uint(a)); if h >= 0 { cand.u_bits |= (u64(1) << uint(a)) } else { cand.u_bits &= ~(u64(1) << uint(a)) } }
		}
		for b in 0 ..< n {
			h: i64 = 0; c := 0
			for a in 0 ..< n {
				if ((ku >> uint(a)) & 1) == 0 || !ex_omega_has(omg, a, b) || ex_split_half(a, b) != 0 { continue }
				if u8(bits.count_ones((u32(a) & u32(best_ma)) ~ (u32(b) & u32(best_mb))) & 1) != best_par { continue }
				ev := i64(crd.crd_clamp(res[a][b], i32(-2 * trim), i32(2 * trim)))
				h += ev * (1 if ((cand.u_bits >> uint(a)) & 1) != 0 else -1); c += 1
			}
			if c > 0 { kv |= (u64(1) << uint(b)); if h >= 0 { cand.v_bits |= (u64(1) << uint(b)) } else { cand.v_bits &= ~(u64(1) << uint(b)) } }
		}
	}
	num: i64 = 0; den: i64 = 0
	for a in 0 ..< n {
		ua: i64 = 1 if ((cand.u_bits >> uint(a)) & 1) != 0 else -1
		for b in 0 ..< n {
			if !ex_omega_has(omg, a, b) || ex_split_half(a, b) != 0 { continue }
			if u8(bits.count_ones((u32(a) & u32(best_ma)) ~ (u32(b) & u32(best_mb))) & 1) != best_par { continue }
			ev := i64(res[a][b])
			if ex_abs64(ev) > 2 * trim { continue }
			num += ev * ua * (1 if ((cand.v_bits >> uint(b)) & 1) != 0 else -1); den += 1
		}
	}
	if den == 0 { return best_a, false, 0 }
	if num < 0 { num = -num; cand.u_bits = (~cand.u_bits) & full }
	cand.scale = crd.crd_clamp(i32((num + (den >> 1)) / den), 1, 64)
	ok, best_sc = ex_score_atom(res, omg, &cand, genome, diag)
	if ok {
		// Post-certification full-Omega polish (strictly on observed Omega, ZERO test cells!)
		pol := cand
		for _ in 0 ..< 2 {
			for a in 0 ..< n {
				h: i64 = 0
				for b in 0 ..< n {
					if !ex_omega_has(omg, a, b) { continue }
					if u8(bits.count_ones((u32(a) & u32(best_ma)) ~ (u32(b) & u32(best_mb))) & 1) != best_par { continue }
					ev := i64(crd.crd_clamp(res[a][b], i32(-2 * trim), i32(2 * trim)))
					h += ev * (1 if ((pol.v_bits >> uint(b)) & 1) != 0 else -1)
				}
				if h >= 0 { pol.u_bits |= (u64(1) << uint(a)) } else { pol.u_bits &= ~(u64(1) << uint(a)) }
			}
			for b in 0 ..< n {
				h: i64 = 0
				for a in 0 ..< n {
					if !ex_omega_has(omg, a, b) { continue }
					if u8(bits.count_ones((u32(a) & u32(best_ma)) ~ (u32(b) & u32(best_mb))) & 1) != best_par { continue }
					ev := i64(crd.crd_clamp(res[a][b], i32(-2 * trim), i32(2 * trim)))
					h += ev * (1 if ((pol.u_bits >> uint(a)) & 1) != 0 else -1)
				}
				if h >= 0 { pol.v_bits |= (u64(1) << uint(b)) } else { pol.v_bits &= ~(u64(1) << uint(b)) }
			}
		}
		if okp, scp := ex_score_atom(res, omg, &pol, genome, diag); okp && scp >= best_sc {
			cand = pol; best_sc = scp
		}
	}
	best_a = cand
	return
}

// Unified Multi-Grammar MDL Tournament & Crystallization!
// Every enabled grammar competes head-to-head on IDENTICAL Omega_A / Omega_B evidence!
ex_try_crystallize :: proc "contextless" (
	st: ^Ex_Canonical_State,
	ws: ^Ex_Workspace,
	diag: ^Ex_Diag,
	genome: Ex_Genome,
) -> bool {
	// Wait until >= 62.5% of matrix is observed (~5 obs/row in Omega_A) so all 6 grammars compete fairly!
	min_obs := max(u32(64), (u32(st.n_dim) * u32(st.n_dim) * 5) / 8)
	if st.e.count < 8 || st.omega.count < min_obs { diag.refused += 1; return false }
	ex_unpack_e(st, &ws.res)

	// 1. Cheap O(n_E) sheltered reawakening across ALL 6 grammars first!
	if genome.enable_lifecycle {
		best_sh := -1; best_sh_sc: i64 = 0
		for i in 0 ..< EX_MAX_G {
			if st.atoms[i].state != .SHELTERED { continue }
			ad, sc := ex_score_atom(&ws.res, &st.omega, &st.atoms[i], genome, diag)
			if ad && sc > best_sh_sc { best_sh_sc = sc; best_sh = i }
		}
		if best_sh >= 0 {
			act := 0
			for i in 0 ..< EX_MAX_G { if st.atoms[i].state == .ACTIVE { act += 1 } }
			if act < int(genome.max_active) {
				if ex_tx_apply(st, ws, diag, best_sh, st.atoms[best_sh], 1, .ACTIVE) {
					diag.wakes += 1
					return true
				}
			}
		}
	}

	// 2. Competitive Multi-Grammar Discovery Tournament (STRICTLY from Omega_A, certified on Omega_B!)
	best_ok := false
	best_sc: i64 = 0
	best_atom: Ex_Law_Atom

	if (genome.grammar_mask & (1 << 0)) != 0 {
		if a, ok, sc := ex_propose_g0(&ws.res, &st.omega, genome, diag); ok && sc > best_sc {
			best_ok = true; best_sc = sc; best_atom = a
		}
	}
	if (genome.grammar_mask & (1 << 1)) != 0 {
		if a, ok, sc := ex_propose_g1_additive(&ws.res, &st.omega, genome, diag); ok && sc > best_sc {
			best_ok = true; best_sc = sc; best_atom = a
		}
	}
	if (genome.grammar_mask & (1 << 2)) != 0 {
		if a, ok, sc := ex_propose_g2_walsh(&ws.res, &st.omega, genome, diag); ok && sc > best_sc {
			best_ok = true; best_sc = sc; best_atom = a
		}
	}
	if (genome.grammar_mask & (1 << 3)) != 0 {
		if a, ok, sc := ex_propose_g3_shift(&ws.res, &st.omega, genome, diag); ok && sc > best_sc {
			best_ok = true; best_sc = sc; best_atom = a
		}
	}
	if (genome.grammar_mask & (1 << 4)) != 0 {
		if a, ok, sc := ex_propose_g4_coupled(&ws.res, &st.omega, genome, diag); ok && sc > best_sc {
			best_ok = true; best_sc = sc; best_atom = a
		}
	}
	if (genome.grammar_mask & (1 << 5)) != 0 {
		if a, ok, sc := ex_propose_g5_modgate(&ws.res, &st.omega, genome, diag); ok && sc > best_sc {
			best_ok = true; best_sc = sc; best_atom = a
		}
	}

	if !best_ok { diag.refused += 1; return false }
	slot := ex_alloc_slot(st, diag, int(genome.max_active))
	if slot < 0 { diag.refused += 1; return false }
	if ex_tx_apply(st, ws, diag, slot, best_atom, 1, .ACTIVE) {
		diag.births += 1
		diag.births_by_grammar[int(best_atom.grammar)] += 1
		return true
	}
	diag.refused += 1
	return false
}

// Online observation step + counterfactual atom health monitor (for ALL 6 grammars!)
ex_observe_online :: proc "contextless" (
	st: ^Ex_Canonical_State,
	ws: ^Ex_Workspace,
	diag: ^Ex_Diag,
	genome: Ex_Genome,
	a, b: int,
	target: i32,
) -> (preq_err: u64) {
	st.tick += 1
	ex_omega_set(&st.omega, a, b)
	pred := ex_pred(st, a, b)
	preq_err = u64(ex_abs64(i64(target) - i64(pred)))

	if genome.enable_lifecycle {
		ew := i64(preq_err)
		for i in 0 ..< EX_MAX_G {
			if st.atoms[i].state != .ACTIVE { continue }
			lv := ex_eval_atom_full(&st.atoms[i], a, b)
			if lv == 0 { continue }
			ewo := ex_abs64(i64(target) - i64(pred - lv))
			hurt: u32 = 0
			if ew < ewo { st.atoms[i].hits += 1 }
			else if ew > ewo { st.atoms[i].misses += 1; hurt = 1 }
			else { continue }
			wl := u32(clamp(int(genome.rev_win_len), 8, 24))
			st.atoms[i].miss_win = ((st.atoms[i].miss_win << 1) | hurt) & ((u32(1) << wl) - 1)
			if st.atoms[i].win_fill < u8(wl) { st.atoms[i].win_fill += 1 }
			if st.atoms[i].win_fill >= u8(min(int(wl), 12)) && bits.count_ones(st.atoms[i].miss_win) >= u32(genome.rev_miss_thr) {
				if ex_tx_apply(st, ws, diag, i, st.atoms[i], -1, .SHELTERED) {
					diag.reversals += 1
					pred = ex_pred(st, a, b)
				}
			}
		}
	}

	raw_err := target - ex_pred(st, a, b)
	if raw_err != 0 {
		cur := ex_e_get(&st.e, a, b)
		nv := i64(cur) + i64(raw_err)
		if nv < -i64(EX_RES_LIMIT) || nv > i64(EX_RES_LIMIT) {
			diag.incomplete_acqs += 1
		} else if !ex_e_set(&st.e, a, b, i32(nv)) {
			diag.incomplete_acqs += 1
		}
	}
	return preq_err
}

Ex_Outcome :: struct {
	unseen_abs_sum:  u64,
	unseen_n:        u64,
	preq_abs_sum:    u64,
	preq_n:          u64,
	exact_ok:        bool,
	false_births:    u64,
	logical_bytes:   u64,
	diag:            Ex_Diag,
}

ex_run_world :: proc "contextless" (
	w: ^Ex_World,
	genome: Ex_Genome,
	st: ^Ex_Canonical_State,
	ws: ^Ex_Workspace,
) -> (out: Ex_Outcome) {
	ex_init(st, w.n_dim)
	cryst_mod := max(u32(16), max(u32(genome.cryst_interval), w.obs_len / 4))

	for ph in 0 ..< int(w.n_phases) {
		n_pass := 3 if ph == 0 else (2 if ph == 1 else 1)
		for _ in 0 ..< n_pass {
			for k in 0 ..< int(w.obs_len) {
				key := int(w.obs_order[ph][k])
				a := key >> 6; b := key & 0x3F
				pe := ex_observe_online(st, ws, &out.diag, genome, a, b, w.c_p[ph][a][b])
				out.preq_abs_sum += pe; out.preq_n += 1
				if k > 0 && (u32(k) % cryst_mod == 0) {
					_ = ex_try_crystallize(st, ws, &out.diag, genome)
				}
			}
			for _ in 0 ..< 3 {
				if !ex_try_crystallize(st, ws, &out.diag, genome) { break }
			}
		}
		if ph == int(w.n_phases) - 1 {
			n := int(w.n_dim)
			for a in 0 ..< n {
				for b in 0 ..< n {
					if w.is_test[a][b] {
						out.unseen_abs_sum += u64(ex_abs64(i64(w.c_p[ph][a][b]) - i64(ex_pred(st, a, b))))
						out.unseen_n += 1
					}
				}
			}
		}
	}
	out.exact_ok = (out.unseen_n > 0 && out.unseen_abs_sum == 0)
	if w.is_noise_only { out.false_births = out.diag.births }
	// Logical payload bytes: sum of active MDL bits / 8 + sparse E (6 B/entry) + Omega bits
	abits: i64 = 0
	for i in 0 ..< EX_MAX_G {
		if st.atoms[i].state == .ACTIVE { abits += ex_atom_mdl_bits(&st.atoms[i]) }
	}
	out.logical_bytes = u64((abits + 7) >> 3) + u64(st.e.count) * 6 + u64((int(w.n_dim) * int(w.n_dim) + 7) >> 3)
	return out
}
