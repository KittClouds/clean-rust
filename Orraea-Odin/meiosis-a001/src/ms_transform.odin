package meiosis_a001

// ============================================================================
// MEIOSIS-A001 · Typed .TRANSFORM Sub-Algebra (Executable Reversible Bijections)
//   LIVE read-only donor: palindromia/src (060).
//   Strictly separate type from .FIELD! Cannot silently reinterpret one as the other.
//
//   Operators: T_PRIMITIVE, T_INV, T_COMPOSE, T_REV_COMM, T_CONJ, T_DIRECT_PROD.
//   Supports exact algebraic inverses, bidirectional meet-in-the-middle (JANUS
//   pattern), finite-probe behavioral equivalence (honestly labeled!), zero
//   floats, zero `do`, zero `/` or `%`.
// ============================================================================

import pal "../../palindromia/src"

MS_TR_PRIMS :: 9 // 0..4 pal.Rule_Mode (2 ticks), 5..8 pure XOR keys (involutions!)

Ms_Trans_Op :: enum u8 {
	T_PRIMITIVE   = 0,
	T_INV         = 1, // A^-1(s)
	T_COMPOSE     = 2, // A(B(s))
	T_REV_COMM    = 3, // A^-1(B^-1(A(B(s))))
	T_CONJ        = 4, // G(A(G^-1(s)))
	T_DIRECT_PROD = 5, // (s0, s1) -> (A(s0), B(s1)) on [2]pal.Planes!
}

Ms_Trans_Gene :: struct {
	subalg:    Ms_Subalgebra, // always .TRANSFORM
	op:        Ms_Trans_Op,
	gen:       u8, // 0..4
	prim:      u8, // 0..8 when op == .T_PRIMITIVE
	p1:        u8, // left / outer G
	p2:        u8, // right / inner A
	op_cost:   u8, // primitive pal calls per invocation
	flags:     u8, // MS_SPEC_*
	active:    bool,
	_pad:      [3]u8,
	probe_sig: u64, // 16-state finite behavioral equivalence fingerprint!
}

Ms_Trans_Rep :: struct {
	genes: [MS_MAX_TGENES]Ms_Trans_Gene,
	count: u8,
}

Ms_Trans_Stats :: struct {
	cand_evals:      u64,
	pal_calls:       u64,
	sterile_rejects: u32,
	equiv_dups:      u32,
	births:          u32,
	new_sp:          u32,
	exact_ok:        u32,
	test_tot:        u32,
}

ms_tr_key_planes :: #force_inline proc "contextless" (key_idx: u8) -> (kp: pal.Planes) {
	rng := u64(0x5452_0001) + u64(key_idx) * 0x9E37_79B9_7F4A_7C15
	kp[0] = ms_sm64(&rng)
	kp[1] = ms_sm64(&rng)
	kp[2] = ms_sm64(&rng)
	kp[3] = ms_sm64(&rng)
	return
}

ms_tr_prim_fwd :: #force_inline proc "contextless" (prim: u8, s: pal.Planes, calls: ^u64) -> pal.Planes {
	if calls != nil { calls^ += 1 }
	if prim < 5 {
		return pal.evolve_planes(pal.Rule_Mode(prim), s, 0, 2)
	}
	return s ~ ms_tr_key_planes(prim - 4)
}

ms_tr_prim_rev :: #force_inline proc "contextless" (prim: u8, s: pal.Planes, calls: ^u64) -> pal.Planes {
	if calls != nil { calls^ += 1 }
	if prim < 5 {
		return pal.reverse_planes(pal.Rule_Mode(prim), s, 2, 2)
	}
	return s ~ ms_tr_key_planes(prim - 4)
}

ms_tr_rep_init_gen0 :: proc "contextless" (rep: ^Ms_Trans_Rep) {
	rep^ = {}
	for p in u8(0)..<MS_TR_PRIMS {
		rep.genes[p] = Ms_Trans_Gene{
			subalg  = .TRANSFORM,
			op      = .T_PRIMITIVE,
			gen     = 0,
			prim    = p,
			op_cost = 1,
			active  = true,
		}
	}
	rep.count = MS_TR_PRIMS
}

// Forward evaluation of ANY typed .TRANSFORM gene (bounded depth <= 4).
ms_tr_eval_fwd :: proc "contextless" (rep: ^Ms_Trans_Rep, gi: u8, s: pal.Planes, calls: ^u64, depth: int = 0) -> pal.Planes {
	if gi >= rep.count || !rep.genes[gi].active || depth > 4 { return s }
	g := rep.genes[gi]
	switch g.op {
	case .T_PRIMITIVE:
		return ms_tr_prim_fwd(g.prim, s, calls)
	case .T_INV:
		return ms_tr_eval_rev(rep, g.p1, s, calls, depth + 1)
	case .T_COMPOSE:
		// A(B(s))
		mid := ms_tr_eval_fwd(rep, g.p2, s, calls, depth + 1)
		return ms_tr_eval_fwd(rep, g.p1, mid, calls, depth + 1)
	case .T_REV_COMM:
		// A^-1(B^-1(A(B(s))))
		x1 := ms_tr_eval_fwd(rep, g.p2, s, calls, depth + 1)
		x2 := ms_tr_eval_fwd(rep, g.p1, x1, calls, depth + 1)
		x3 := ms_tr_eval_rev(rep, g.p2, x2, calls, depth + 1)
		return ms_tr_eval_rev(rep, g.p1, x3, calls, depth + 1)
	case .T_CONJ:
		// G(A(G^-1(s)))
		x1 := ms_tr_eval_rev(rep, g.p1, s, calls, depth + 1)
		x2 := ms_tr_eval_fwd(rep, g.p2, x1, calls, depth + 1)
		return ms_tr_eval_fwd(rep, g.p1, x2, calls, depth + 1)
	case .T_DIRECT_PROD:
		// Single-plane fallback refuses silent reinterpretation — use ms_tr_pair_fwd!
		return s
	}
	return s
}

// Exact algebraic inverse of ANY typed .TRANSFORM gene!
ms_tr_eval_rev :: proc "contextless" (rep: ^Ms_Trans_Rep, gi: u8, s: pal.Planes, calls: ^u64, depth: int = 0) -> pal.Planes {
	if gi >= rep.count || !rep.genes[gi].active || depth > 4 { return s }
	g := rep.genes[gi]
	switch g.op {
	case .T_PRIMITIVE:
		return ms_tr_prim_rev(g.prim, s, calls)
	case .T_INV:
		return ms_tr_eval_fwd(rep, g.p1, s, calls, depth + 1)
	case .T_COMPOSE:
		// (A o B)^-1 = B^-1 o A^-1
		mid := ms_tr_eval_rev(rep, g.p1, s, calls, depth + 1)
		return ms_tr_eval_rev(rep, g.p2, mid, calls, depth + 1)
	case .T_REV_COMM:
		// [A, B]^-1 = B^-1(A^-1(B(A(s))))
		x1 := ms_tr_eval_fwd(rep, g.p1, s, calls, depth + 1)
		x2 := ms_tr_eval_fwd(rep, g.p2, x1, calls, depth + 1)
		x3 := ms_tr_eval_rev(rep, g.p1, x2, calls, depth + 1)
		return ms_tr_eval_rev(rep, g.p2, x3, calls, depth + 1)
	case .T_CONJ:
		// (G A G^-1)^-1 = G A^-1 G^-1
		x1 := ms_tr_eval_rev(rep, g.p1, s, calls, depth + 1)
		x2 := ms_tr_eval_rev(rep, g.p2, x1, calls, depth + 1)
		return ms_tr_eval_fwd(rep, g.p1, x2, calls, depth + 1)
	case .T_DIRECT_PROD:
		return s
	}
	return s
}

// Explicit paired-register direct product: (s0, s1) -> (A(s0), B(s1)).
ms_tr_pair_fwd :: proc "contextless" (rep: ^Ms_Trans_Rep, a_idx, b_idx: u8, s: [2]pal.Planes, calls: ^u64) -> [2]pal.Planes {
	return {ms_tr_eval_fwd(rep, a_idx, s[0], calls), ms_tr_eval_fwd(rep, b_idx, s[1], calls)}
}

ms_tr_pair_rev :: proc "contextless" (rep: ^Ms_Trans_Rep, a_idx, b_idx: u8, s: [2]pal.Planes, calls: ^u64) -> [2]pal.Planes {
	return {ms_tr_eval_rev(rep, a_idx, s[0], calls), ms_tr_eval_rev(rep, b_idx, s[1], calls)}
}

// Deterministic 16-state finite behavioral equivalence fingerprint (separate from train/val/test!).
ms_tr_probe_sig :: proc "contextless" (rep: ^Ms_Trans_Rep, gi: u8, calls: ^u64) -> (sig: u64, is_id: bool) {
	rng := u64(0x90B1_E501)
	h: u64 = 0xCBF2_9CE4_8422_2325
	is_id = true
	for _ in 0..<16 {
		x := pal.Planes{ms_sm64(&rng), ms_sm64(&rng), ms_sm64(&rng), ms_sm64(&rng)}
		y := ms_tr_eval_fwd(rep, gi, x, calls)
		if y != x { is_id = false }
		for k in 0..<4 { h = (h ~ y[k]) * 0x1000_0000_1B3 }
	}
	return h, is_id
}

ms_tr_probe_id_sig :: proc "contextless" () -> u64 {
	rng := u64(0x90B1_E501)
	h: u64 = 0xCBF2_9CE4_8422_2325
	for _ in 0..<16 {
		x := pal.Planes{ms_sm64(&rng), ms_sm64(&rng), ms_sm64(&rng), ms_sm64(&rng)}
		for k in 0..<4 { h = (h ~ x[k]) * 0x1000_0000_1B3 }
	}
	return h
}

ms_tr_rep_register :: proc "contextless" (rep: ^Ms_Trans_Rep, g: Ms_Trans_Gene) -> (idx: u8, added: bool) {
	if g.subalg != .TRANSFORM { return 0xFF, false }
	for i in u8(0)..<rep.count {
		ex := rep.genes[i]
		if ex.active && ex.op == g.op && ex.p1 == g.p1 && ex.p2 == g.p2 && ex.prim == g.prim {
			return i, false
		}
	}
	if int(rep.count) >= MS_MAX_TGENES { return 0xFF, false }
	idx = rep.count
	ng := g
	ng.active = true
	ng.flags |= MS_SPEC_SYNTACTIC_NOVEL
	rep.genes[idx] = ng
	rep.count += 1
	return idx, true
}

// Verify candidate gene `gi` matches ALL `(x, y)` pairs in `xs/ys`!
ms_tr_matches_all :: proc "contextless" (rep: ^Ms_Trans_Rep, gi: u8, xs, ys: []pal.Planes, calls: ^u64) -> bool {
	for i in 0..<len(xs) {
		if ms_tr_eval_fwd(rep, gi, xs[i], calls) != ys[i] { return false }
	}
	return true
}

// Discover an unknown reversible state transform from Omega_A (`fit_x/fit_y`) and validate on
// disjoint Omega_B (`val_x/val_y`) — zero world IDs, zero target AST leaked!
// Supports:
//   - Direct primitive & inherited repertoire match (cheapest!)
//   - Template basis reuse: if `basis_hint >= 0` (inherited CONJ(G, ·) basis index!) tries CONJ(G, g) first!
//   - Reproduction: T_COMPOSE(A, B), T_REV_COMM(A, B), T_CONJ(G, A), and Gen-2 T_CONJ(G, T_COMPOSE(A,B)) / T_CONJ(G, T_REV_COMM(A,B))!
//   - Flat symbolic (`flat_mode == true`): no inherited repertoire or basis reuse, matched `call_budget`!
ms_tr_discover :: proc "contextless" (
	rep: ^Ms_Trans_Rep,
	fit_x, fit_y: []pal.Planes,
	val_x, val_y: []pal.Planes,
	allow_repro: bool,
	promote_rep: bool,
	basis_hint: i8, // -1 if none; inherited outer conjugation basis G (parameter-free species slot!)
	flat_mode: bool,
	random_mode: bool,
	call_budget: u64,
	rng: ^u64,
	st: ^Ms_Trans_Stats,
) -> (found: bool, gene_idx: u8, new_sp: bool, op_cost: u8, matched_gen: u8) {
	id_sig := ms_tr_probe_id_sig()
	start_calls := st.pal_calls

	// Check sterile identity shortcut on Omega_A + Omega_B!
	all_id := true
	for i in 0..<len(fit_x) { if fit_x[i] != fit_y[i] { all_id = false; break } }
	if all_id {
		for i in 0..<len(val_x) { if val_x[i] != val_y[i] { all_id = false; break } }
	}
	if all_id {
		st.sterile_rejects += 1
		return false, 0xFF, false, 0, 0
	}

	// Stage 1: Existing genes in repertoire (if flat_mode, ONLY Gen-0 primitives!).
	limit_gi := u8(MS_TR_PRIMS) if flat_mode else rep.count
	for gi in u8(0)..<limit_gi {
		st.cand_evals += 1
		if ms_tr_matches_all(rep, gi, fit_x, fit_y, &st.pal_calls) && ms_tr_matches_all(rep, gi, val_x, val_y, &st.pal_calls) {
			return true, gi, false, rep.genes[gi].op_cost, rep.genes[gi].gen
		}
	}

	// Stage 1b: If an inherited conjugation basis `G` is known (H5 transfer of hidden-basis schema!),
	// transform (fit_x, fit_y) -> (G^-1(fit_x), G^-1(fit_y)) and check Gen-0 + existing repertoire FIRST!
	if !flat_mode && basis_hint >= 0 && u8(basis_hint) < MS_TR_PRIMS {
		g_idx := u8(basis_hint)
		ux: [4]pal.Planes; uy: [4]pal.Planes
		for i in 0..<len(fit_x) {
			ux[i] = ms_tr_prim_rev(g_idx, fit_x[i], &st.pal_calls)
			uy[i] = ms_tr_prim_rev(g_idx, fit_y[i], &st.pal_calls)
		}
		for a in u8(0)..<MS_TR_PRIMS {
			st.cand_evals += 1
			if ms_tr_matches_all(rep, a, ux[:len(fit_x)], uy[:len(fit_y)], &st.pal_calls) {
				cg := Ms_Trans_Gene{subalg = .TRANSFORM, op = .T_CONJ, gen = 1, p1 = g_idx, p2 = a, op_cost = 3, active = true}
				tmp := rep.count
				if int(tmp) >= MS_MAX_TGENES { break }
				rep.genes[tmp] = cg; rep.count += 1
				okv := ms_tr_matches_all(rep, tmp, val_x, val_y, &st.pal_calls)
				rep.genes[tmp] = {}; rep.count -= 1
				if okv {
					gid := tmp; added := false
					if promote_rep {
						gid, added = ms_tr_rep_register(rep, cg)
						if gid != 0xFF { st.new_sp += 1 if added else 0 }
					}
					return true, gid, added, cg.op_cost, cg.gen
				}
			}
		}
		// Check depth-2 inner COMPOSE(a, b) or REV_COMM(a, b) under inherited basis G!
		for a in u8(0)..<MS_TR_PRIMS {
			for b in u8(0)..<MS_TR_PRIMS {
				if a == b || (call_budget > 0 && (st.pal_calls - start_calls) >= call_budget) { continue }
				// COMPOSE
				mid_ok := true
				for i in 0..<len(fit_x) {
					m1 := ms_tr_prim_fwd(b, ux[i], &st.pal_calls)
					m2 := ms_tr_prim_fwd(a, m1, &st.pal_calls)
					if m2 != uy[i] { mid_ok = false; break }
				}
				st.cand_evals += 1
				if mid_ok {
					c_in := Ms_Trans_Gene{subalg = .TRANSFORM, op = .T_COMPOSE, gen = 1, p1 = a, p2 = b, op_cost = 2, active = true}
					tmp1 := rep.count
					if int(tmp1) + 1 >= MS_MAX_TGENES { continue }
					rep.genes[tmp1] = c_in; rep.count += 1
					cg := Ms_Trans_Gene{subalg = .TRANSFORM, op = .T_CONJ, gen = 2, p1 = g_idx, p2 = tmp1, op_cost = 4, active = true}
					tmp2 := rep.count
					rep.genes[tmp2] = cg; rep.count += 1
					okv := ms_tr_matches_all(rep, tmp2, val_x, val_y, &st.pal_calls)
					rep.genes[tmp2] = {}; rep.count -= 1
					rep.genes[tmp1] = {}; rep.count -= 1
					if okv {
						added := false; gid := tmp2
						if promote_rep {
							i1, a1 := ms_tr_rep_register(rep, c_in)
							cg.p2 = i1
							gid, added = ms_tr_rep_register(rep, cg)
							if a1 { st.new_sp += 1 }
							if added { st.new_sp += 1 }
						}
						return true, gid, added, cg.op_cost, cg.gen
					}
				}
				// REV_COMM
				rc_ok := true
				for i in 0..<len(fit_x) {
					x1 := ms_tr_prim_fwd(b, ux[i], &st.pal_calls)
					x2 := ms_tr_prim_fwd(a, x1, &st.pal_calls)
					x3 := ms_tr_prim_rev(b, x2, &st.pal_calls)
					x4 := ms_tr_prim_rev(a, x3, &st.pal_calls)
					if x4 != uy[i] { rc_ok = false; break }
				}
				st.cand_evals += 1
				if rc_ok {
					c_in := Ms_Trans_Gene{subalg = .TRANSFORM, op = .T_REV_COMM, gen = 1, p1 = a, p2 = b, op_cost = 4, active = true}
					tmp1 := rep.count
					if int(tmp1) + 1 >= MS_MAX_TGENES { continue }
					rep.genes[tmp1] = c_in; rep.count += 1
					cg := Ms_Trans_Gene{subalg = .TRANSFORM, op = .T_CONJ, gen = 2, p1 = g_idx, p2 = tmp1, op_cost = 6, active = true}
					tmp2 := rep.count
					rep.genes[tmp2] = cg; rep.count += 1
					okv := ms_tr_matches_all(rep, tmp2, val_x, val_y, &st.pal_calls)
					rep.genes[tmp2] = {}; rep.count -= 1
					rep.genes[tmp1] = {}; rep.count -= 1
					if okv {
						added := false; gid := tmp2
						if promote_rep {
							i1, a1 := ms_tr_rep_register(rep, c_in)
							cg.p2 = i1
							gid, added = ms_tr_rep_register(rep, cg)
							if a1 { st.new_sp += 1 }
							if added { st.new_sp += 1 }
						}
						return true, gid, added, cg.op_cost, cg.gen
					}
				}
			}
		}
	}

	if !allow_repro && !flat_mode { return false, 0xFF, false, 0, 0 }

	// Helper to validate + audit equivalence + register one candidate transform gene.
	try_cand :: proc "contextless" (
		rep: ^Ms_Trans_Rep, cg: Ms_Trans_Gene,
		fit_x, fit_y, val_x, val_y: []pal.Planes,
		id_sig: u64, promote_rep: bool, st: ^Ms_Trans_Stats,
	) -> (ok: bool, gid: u8, added: bool) {
		if int(rep.count) >= MS_MAX_TGENES { return false, 0xFF, false }
		tmp := rep.count
		rep.genes[tmp] = cg; rep.count += 1
		st.cand_evals += 1
		hit := ms_tr_matches_all(rep, tmp, fit_x, fit_y, &st.pal_calls) && ms_tr_matches_all(rep, tmp, val_x, val_y, &st.pal_calls)
		if !hit {
			rep.genes[tmp] = {}; rep.count -= 1
			return false, 0xFF, false
		}
		sig, is_id := ms_tr_probe_sig(rep, tmp, &st.pal_calls)
		rep.genes[tmp] = {}; rep.count -= 1
		if is_id || sig == id_sig { st.sterile_rejects += 1; return false, 0xFF, false }
		c := cg; c.probe_sig = sig; c.flags |= MS_SPEC_REP_NOVEL
		gid = tmp
		if promote_rep {
			gid, added = ms_tr_rep_register(rep, c)
			if added { st.new_sp += 1 }
		}
		return true, gid, added
	}

	// Stage 2: Random reproduction control (`C3_RANDOM_REPRO`) under matched call_budget!
	if random_mode && rng != nil {
		for _ in 0..<256 {
			if call_budget > 0 && (st.pal_calls - start_calls) >= call_budget { break }
			op_r := int(ms_sm64(rng) & 3)
			a := u8(ms_sm64(rng) & 15); for a >= MS_TR_PRIMS { a -= MS_TR_PRIMS }
			b := u8(ms_sm64(rng) & 15); for b >= MS_TR_PRIMS { b -= MS_TR_PRIMS }
			if a == b { continue }
			op := Ms_Trans_Op.T_COMPOSE
			cost: u8 = 2
			if op_r == 1 { op = .T_REV_COMM; cost = 4 }
			else if op_r == 2 { op = .T_CONJ; cost = 3 }
			else if op_r == 3 { op = .T_INV; cost = 1 }
			cg := Ms_Trans_Gene{subalg = .TRANSFORM, op = op, gen = 1, p1 = a, p2 = b, op_cost = cost, active = true}
			if ok, gid, add := try_cand(rep, cg, fit_x, fit_y, val_x, val_y, id_sig, promote_rep, st); ok {
				return true, gid, add, cost, 1
			}
		}
		return false, 0xFF, false, 0, 0
	}

	// Stage 2: Exhaustive Gen-1 search across {COMPOSE, REV_COMM, CONJ, INV} (uses bidirectional G^-1 on Omega_A!).
	for a in u8(0)..<MS_TR_PRIMS {
		if call_budget > 0 && (st.pal_calls - start_calls) >= call_budget { break }
		for b in u8(0)..<MS_TR_PRIMS {
			if a == b { continue }
			if call_budget > 0 && (st.pal_calls - start_calls) >= call_budget { break }
			for op in ([]Ms_Trans_Op{.T_COMPOSE, .T_CONJ, .T_REV_COMM}) {
				cost: u8 = 2 if op == .T_COMPOSE else (3 if op == .T_CONJ else 4)
				cg := Ms_Trans_Gene{subalg = .TRANSFORM, op = op, gen = 1, p1 = a, p2 = b, op_cost = cost, active = true}
				if ok, gid, add := try_cand(rep, cg, fit_x, fit_y, val_x, val_y, id_sig, promote_rep, st); ok {
					return true, gid, add, cost, 1
				}
			}
		}
	}

	// Stage 3: Gen-2 hidden-basis discovery via bidirectional meet-in-the-middle!
	// Unwrap candidate outer basis G in 0..8 -> search inner depth-1 COMPOSE/REV_COMM!
	for g_idx in u8(0)..<MS_TR_PRIMS {
		if call_budget > 0 && (st.pal_calls - start_calls) >= call_budget { break }
		ux: [4]pal.Planes; uy: [4]pal.Planes
		for i in 0..<len(fit_x) {
			ux[i] = ms_tr_prim_rev(g_idx, fit_x[i], &st.pal_calls)
			uy[i] = ms_tr_prim_rev(g_idx, fit_y[i], &st.pal_calls)
		}
		for a in u8(0)..<MS_TR_PRIMS {
			if call_budget > 0 && (st.pal_calls - start_calls) >= call_budget { break }
			for b in u8(0)..<MS_TR_PRIMS {
				if a == b { continue }
				if call_budget > 0 && (st.pal_calls - start_calls) >= call_budget { break }
				// Inner COMPOSE(a, b)
				ok_c := true
				for i in 0..<len(fit_x) {
					m := ms_tr_prim_fwd(a, ms_tr_prim_fwd(b, ux[i], &st.pal_calls), &st.pal_calls)
					if m != uy[i] { ok_c = false; break }
				}
				st.cand_evals += 1
				if ok_c && int(rep.count) + 1 < MS_MAX_TGENES {
					c_in := Ms_Trans_Gene{subalg = .TRANSFORM, op = .T_COMPOSE, gen = 1, p1 = a, p2 = b, op_cost = 2, active = true}
					t1 := rep.count; rep.genes[t1] = c_in; rep.count += 1
					cg := Ms_Trans_Gene{subalg = .TRANSFORM, op = .T_CONJ, gen = 2, p1 = g_idx, p2 = t1, op_cost = 4, active = true}
					t2 := rep.count; rep.genes[t2] = cg; rep.count += 1
					okv := ms_tr_matches_all(rep, t2, val_x, val_y, &st.pal_calls)
					rep.genes[t2] = {}; rep.count -= 1
					rep.genes[t1] = {}; rep.count -= 1
					if okv {
						added := false; gid := t2
						if promote_rep {
							i1, a1 := ms_tr_rep_register(rep, c_in)
							cg.p2 = i1
							gid, added = ms_tr_rep_register(rep, cg)
							if a1 { st.new_sp += 1 }
							if added { st.new_sp += 1 }
						}
						return true, gid, added, 4, 2
					}
				}
				// Inner REV_COMM(a, b)
				ok_r := true
				for i in 0..<len(fit_x) {
					x1 := ms_tr_prim_fwd(b, ux[i], &st.pal_calls)
					x2 := ms_tr_prim_fwd(a, x1, &st.pal_calls)
					x3 := ms_tr_prim_rev(b, x2, &st.pal_calls)
					x4 := ms_tr_prim_rev(a, x3, &st.pal_calls)
					if x4 != uy[i] { ok_r = false; break }
				}
				st.cand_evals += 1
				if ok_r && int(rep.count) + 1 < MS_MAX_TGENES {
					c_in := Ms_Trans_Gene{subalg = .TRANSFORM, op = .T_REV_COMM, gen = 1, p1 = a, p2 = b, op_cost = 4, active = true}
					t1 := rep.count; rep.genes[t1] = c_in; rep.count += 1
					cg := Ms_Trans_Gene{subalg = .TRANSFORM, op = .T_CONJ, gen = 2, p1 = g_idx, p2 = t1, op_cost = 6, active = true}
					t2 := rep.count; rep.genes[t2] = cg; rep.count += 1
					okv := ms_tr_matches_all(rep, t2, val_x, val_y, &st.pal_calls)
					rep.genes[t2] = {}; rep.count -= 1
					rep.genes[t1] = {}; rep.count -= 1
					if okv {
						added := false; gid := t2
						if promote_rep {
							i1, a1 := ms_tr_rep_register(rep, c_in)
							cg.p2 = i1
							gid, added = ms_tr_rep_register(rep, cg)
							if a1 { st.new_sp += 1 }
							if added { st.new_sp += 1 }
						}
						return true, gid, added, 6, 2
					}
				}
			}
		}
	}

	return false, 0xFF, false, 0, 0
}
