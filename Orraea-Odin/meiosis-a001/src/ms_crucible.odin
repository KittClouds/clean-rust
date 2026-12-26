package meiosis_a001

// ============================================================================
// MEIOSIS-A001 · Habitats H0..H7 & All 8 Paired Controls
// Zero world IDs, zero target formulas, zero test labels in any learner!
// ============================================================================

import pal "../../palindromia/src"

Ms_Field_Hab :: enum u8 {
	H0A_NOISE         = 0,
	H0B_RANK1         = 1,
	H0B_XOR           = 2,
	H0B_CIRC          = 3,
	H0B_2ADIC         = 4,
	H0C_REDUND_ADD    = 5, // RANK1_A + RANK1_B (tests syntactic vs functional novelty!)
	H1A_R1_HAD_XOR    = 6, // (u*v) * f_xor(a^b), f_xor in {-3,-1,1,3} + 6 exc!
	H1B_R1_GATE_XOR   = 7, // 4*u*v * sgn(f(a^b)) + 6 exc
	H1C_XOR_GATE_CIRC = 8, // f(a^b) * sgn(g((a-b)&15)) + 6 exc
	H1D_TENSOR_KRON   = 9, // XOR_4(a>>2,b>>2) * CIRC_4(a&3,b&3) + 6 exc!
	H1E_ADD_COMM      = 10,// X(a^b) * (g((b-a)&15) - g((a-b)&15)) + 6 exc!
	H1F_MAT_COMM      = 11,// 4 * [X_k, C_d] exact matrix commutator!
	H4A_GEN2_3GRP     = 12,// PROMOTE(GATE_SGN(RANK1, XOR), CIRC) + 6 exc!
	H7A_MOD17_MUL     = 13,// ((a+1)*(b+1)) mod 17 - 8 (outside grammar!)
	H7B_QUAD_RES17    = 14,// (a^2 + 3*b^2 + a*b) mod 17 - 8 (outside grammar!)
}

Ms_Field_World :: struct {
	mat:     [MS_N][MS_N]i16,
	is_exc:  [MS_N][MS_N]bool,
	is_test: [MS_N][MS_N]bool,
}

ms_rand_sign :: #force_inline proc "contextless" (rng: ^u64) -> i16 {
	return 1 if (ms_sm64(rng) & 1) == 0 else -1
}

ms_rand_sym :: proc "contextless" (rng: ^u64, mag: i16) -> i16 {
	span := u64(2 * i32(mag) + 1)
	for {
		r := ms_sm64(rng) & 0x1F
		if r < span { return i16(r) - mag }
	}
}

ms_add_exc :: proc "contextless" (mat: ^[MS_N][MS_N]i16, mask: ^[MS_N][MS_N]bool, rng: ^u64, count: int, mag: i16) {
	placed := 0
	for placed < count {
		a := int(ms_sm64(rng) & 15)
		b := int(ms_sm64(rng) & 15)
		if mask[a][b] { continue }
		mask[a][b] = true
		mat[a][b] += mag * ms_rand_sign(rng)
		placed += 1
	}
}

// Mod-17 reduction without `/` or `%` (exact subtraction loop on bounded input!).
ms_mod17 :: #force_inline proc "contextless" (x: i32) -> i16 {
	v := x
	for v >= 17 { v -= 17 }
	for v < 0   { v += 17 }
	return i16(v)
}

ms_build_field_world :: proc "contextless" (w: ^Ms_Field_World, hid: Ms_Field_Hab, seed: u64) {
	w^ = {}
	rng := seed

	u, v, u2, v2: [MS_N]i16
	xlut, clut: [16]i16
	for i in 0..<MS_N {
		u[i] = ms_rand_sign(&rng); v[i] = ms_rand_sign(&rng)
		u2[i] = ms_rand_sign(&rng); v2[i] = ms_rand_sign(&rng)
	}
	for i in 0..<16 {
		x := ms_rand_sym(&rng, 4); if x == 0 { x = 3 * ms_rand_sign(&rng) }
		c := ms_rand_sym(&rng, 4); if c == 0 { c = 3 * ms_rand_sign(&rng) }
		xlut[i] = x; clut[i] = c
	}
	base2a := [5]i16{-3, 2, -4, 3, 5}
	flip2a := ms_rand_sign(&rng)

	switch hid {
	case .H0A_NOISE:
		for a in 0..<MS_N { for b in 0..<MS_N { w.mat[a][b] = ms_rand_sym(&rng, 4) } }
	case .H0B_RANK1:
		for a in 0..<MS_N { for b in 0..<MS_N { w.mat[a][b] = 4 * u[a] * v[b] } }
		ms_add_exc(&w.mat, &w.is_exc, &rng, 6, 9)
	case .H0B_XOR:
		for a in 0..<MS_N { for b in 0..<MS_N { w.mat[a][b] = xlut[(a ~ b) & 15] } }
		ms_add_exc(&w.mat, &w.is_exc, &rng, 6, 9)
	case .H0B_CIRC:
		for a in 0..<MS_N { for b in 0..<MS_N { w.mat[a][b] = clut[(a - b) & 15] } }
		ms_add_exc(&w.mat, &w.is_exc, &rng, 6, 9)
	case .H0B_2ADIC:
		for a in 0..<MS_N { for b in 0..<MS_N { w.mat[a][b] = flip2a * base2a[ms_ygg_depth(a, b)] } }
		ms_add_exc(&w.mat, &w.is_exc, &rng, 6, 9)
	case .H0C_REDUND_ADD:
		// Sum of two independent rank-1 matrices (separable additive redundancy control!)
		for a in 0..<MS_N { for b in 0..<MS_N { w.mat[a][b] = 4 * u[a] * v[b] + 2 * u2[a] * v2[b] } }
		ms_add_exc(&w.mat, &w.is_exc, &rng, 6, 9)
	case .H1A_R1_HAD_XOR:
		// Genuine value-valued Hadamard product: (u*v) * f_xor(a^b), f_xor in {-3, -1, 1, 3}!
		hx: [16]i16
		for i in 0..<16 {
			mag: i16 = 1 if (ms_sm64(&rng) & 1) == 0 else 3
			hx[i] = mag * ms_rand_sign(&rng)
		}
		for a in 0..<MS_N { for b in 0..<MS_N { w.mat[a][b] = u[a] * v[b] * hx[(a ~ b) & 15] } }
		ms_add_exc(&w.mat, &w.is_exc, &rng, 6, 9)
	case .H1B_R1_GATE_XOR:
		for a in 0..<MS_N {
			for b in 0..<MS_N {
				sg: i16 = 1 if xlut[(a ~ b) & 15] > 0 else -1
				w.mat[a][b] = 4 * u[a] * v[b] * sg
			}
		}
		ms_add_exc(&w.mat, &w.is_exc, &rng, 6, 9)
	case .H1C_XOR_GATE_CIRC:
		for a in 0..<MS_N {
			for b in 0..<MS_N {
				sg: i16 = 1 if clut[(a - b) & 15] > 0 else -1
				w.mat[a][b] = xlut[(a ~ b) & 15] * sg
			}
		}
		ms_add_exc(&w.mat, &w.is_exc, &rng, 6, 9)
	case .H1D_TENSOR_KRON:
		// 4x4 (x) 4x4 Kronecker product: XOR_4(a>>2, b>>2) * CIRC_4(a&3, b&3) + 6 exc!
		l4, r4: [4]i16
		for i in 0..<4 {
			l4[i] = (1 if (ms_sm64(&rng) & 1) == 0 else 2) * ms_rand_sign(&rng)
			r4[i] = (1 if (ms_sm64(&rng) & 1) == 0 else 2) * ms_rand_sign(&rng)
		}
		for a in 0..<MS_N {
			for b in 0..<MS_N {
				w.mat[a][b] = l4[(a >> 2) ~ (b >> 2)] * r4[((a & 3) - (b & 3)) & 3]
			}
		}
		ms_add_exc(&w.mat, &w.is_exc, &rng, 6, 9)
	case .H1E_ADD_COMM:
		// Antisymmetric additive commutator: X(a^b) * A((a-b)&15) where A(-d) = -A(d)!
		x2: [16]i16; a2: [16]i16
		for i in 0..<16 { x2[i] = (1 if (ms_sm64(&rng) & 1) == 0 else 2) * ms_rand_sign(&rng) }
		a2[0] = 0; a2[8] = 0
		for d in 1..<8 {
			v0 := (1 if (ms_sm64(&rng) & 1) == 0 else 2) * ms_rand_sign(&rng)
			a2[d] = v0; a2[(16 - d) & 15] = -v0
		}
		for a in 0..<MS_N {
			for b in 0..<MS_N {
				w.mat[a][b] = x2[(a ~ b) & 15] * a2[(a - b) & 15]
			}
		}
		ms_add_exc(&w.mat, &w.is_exc, &rng, 6, 9)
	case .H1F_MAT_COMM:
		// Exact noncommutative basis matrix commutator: 4 * [X_k, C_d] (k != 0, d != 0, d != 8)!
		k := int(1 + (ms_sm64(&rng) & 14))
		d := int(1 + (ms_sm64(&rng) & 6))
		if (ms_sm64(&rng) & 1) != 0 { d += 8 }
		for a in 0..<MS_N {
			for b in 0..<MS_N {
				w.mat[a][b] = i16(4 * ms_mat_comm_basis(k, d, a, b))
			}
		}
	case .H4A_GEN2_3GRP:
		// 3 mutually incompatible algebraic groups: RANK1 * sgn(XOR) * 1[CIRC > 0] + 6 exc!
		cm: [16]i16
		for i in 0..<16 { cm[i] = 1 if (ms_sm64(&rng) & 1) == 0 else 0 }
		// Ensure non-trivial density (7..9 active diagonals) so neither all-0 nor all-1!
		cm[0] = 1; cm[1] = 1; cm[2] = 0; cm[3] = 1; cm[4] = 0
		for a in 0..<MS_N {
			for b in 0..<MS_N {
				sg: i16 = 1 if xlut[(a ~ b) & 15] > 0 else -1
				w.mat[a][b] = (4 * u[a] * v[b] * sg) if cm[(a - b) & 15] != 0 else 0
			}
		}
		ms_add_exc(&w.mat, &w.is_exc, &rng, 6, 9)
	case .H7A_MOD17_MUL:
		for a in 0..<MS_N {
			for b in 0..<MS_N {
				w.mat[a][b] = ms_mod17(i32(a + 1) * i32(b + 1)) - 8
			}
		}
	case .H7B_QUAD_RES17:
		for a in 0..<MS_N {
			for b in 0..<MS_N {
				w.mat[a][b] = ms_mod17(i32(a * a) + 3 * i32(b * b) + i32(a * b)) - 8
			}
		}
	}

	for a in 0..<MS_N {
		for b in 0..<MS_N {
			if (ms_sm64(&rng) & 3) == 0 { w.is_test[a][b] = true }
		}
	}
}

Ms_Field_Row :: struct {
	hab:             Ms_Field_Hab,
	arm:             Ms_Arm,
	trials:          u32,
	un_ne_ok:        u64,
	un_ne_tot:       u64,
	un_ne_ae:        u64,
	packed_b_sum:    u64,
	births_sum:      u64,
	gen1_sum:        u64,
	gen2_sum:        u64,
	gen3_sum:        u64,
	new_sp_sum:      u64,
	cand_evals_sum:  u64,
	fit_calls_sum:   u64,
	mod_em_sum:      u64,
	mdl_calls_sum:   u64,
	prim_ops_sum:    u64,
	sterile_rej_sum: u64,
	equiv_dups_sum:  u64,
	drifts_sum:      u64,
	rollbacks_sum:   u64,
	rep_rb_sum:      u64,
	rep_final:       u32,
	max_gen:         u8,
	has_top_gene:    bool,
	top_gene_idx:    u8,
	top_gene:        Ms_Field_Gene,
	origin_root:     u64,
}

ms_eval_field :: proc "contextless" (org: ^Ms_Organism, w: ^Ms_Field_World) -> (ne_ok, ne_tot, ne_ae: u64) {
	for a in 0..<MS_N {
		for b in 0..<MS_N {
			if !w.is_test[a][b] || w.is_exc[a][b] { continue }
			pred := ms_pred(org, a, b)
			truth := i32(w.mat[a][b])
			ne_tot += 1
			ne_ae += u64(ms_abs_i64(i64(pred - truth)))
			if pred == truth { ne_ok += 1 }
		}
	}
	return
}

ms_run_field_row :: proc "contextless" (
	hid: Ms_Field_Hab,
	arm: Ms_Arm,
	max_gen: u8,
	seed_salt: u64,
	inherited_rep: ^Ms_Field_Rep,
	op_budget_per_seed: u64,
	prev_root: u64,
) -> (row: Ms_Field_Row, sample_rep: Ms_Field_Rep) {
	row.hab = hid
	row.arm = arm
	row.trials = MS_SEEDS
	ms_rep_init_gen0(&sample_rep)
	if inherited_rep != nil { sample_rep = inherited_rep^ }

	for si in 0..<MS_SEEDS {
		seed := seed_salt + u64(hid) * 0x100000 + u64(si) * 0x104729
		w: Ms_Field_World
		ms_build_field_world(&w, hid, seed)

		rep: Ms_Field_Rep
		if (arm == .C5_INHERIT_FROZEN || arm == .C6_INHERIT_CONT) && inherited_rep != nil {
			rep = inherited_rep^
		} else {
			ms_rep_init_gen0(&rep)
		}

		org: Ms_Organism
		for a in 0..<MS_N {
			for b in 0..<MS_N {
				if !w.is_test[a][b] { ms_observe(&org, a, b, i32(w.mat[a][b])) }
			}
		}

		rrng := seed ~ 0xCAFE_BABE_1234_5678
		switch arm {
		case .C0_STATIC_4:
			for _ in 0..<3 {
				born, _ := ms_evolve_step(&org, &rep, 0, false, false, false, false, 0, nil)
				if !born { break }
			}
		case .C1_MORPH_EVO:
			for _ in 0..<3 {
				born, is_new := ms_evolve_step(&org, &rep, 1, true, true, false, false, 0, nil)
				if is_new { row.new_sp_sum += 1 }
				if !born { break }
			}
		case .C2_EXPANDED_NO_INHERIT, .C4_RESIDUAL_DIRECTED:
			for _ in 0..<3 {
				born, is_new := ms_evolve_step(&org, &rep, max_gen, true, true, true, false, 0, nil)
				if is_new { row.new_sp_sum += 1 }
				if !born { break }
			}
		case .C3_RANDOM_REPRO:
			for _ in 0..<3 {
				born, is_new := ms_evolve_step(&org, &rep, max_gen, true, true, true, true, op_budget_per_seed, &rrng)
				if is_new { row.new_sp_sum += 1 }
				if !born { break }
			}
		case .C5_INHERIT_FROZEN:
			for _ in 0..<3 {
				born, _ := ms_evolve_step(&org, &rep, max_gen, false, false, true, false, 0, nil)
				if !born { break }
			}
		case .C6_INHERIT_CONT:
			for _ in 0..<3 {
				born, is_new := ms_evolve_step(&org, &rep, max_gen, true, true, true, false, 0, nil)
				if is_new { row.new_sp_sum += 1 }
				if !born { break }
			}
		case .C7_FLAT_SYMBOLIC:
			for _ in 0..<3 {
				if !ms_flat_symbolic_step(&org, max_gen, op_budget_per_seed) { break }
			}
		}

		if si == 0 || rep.count > sample_rep.count { sample_rep = rep }
		for gi in u8(4)..<rep.count {
			if rep.genes[gi].active && (!row.has_top_gene || rep.genes[gi].gen > row.top_gene.gen) {
				row.has_top_gene = true
				row.top_gene_idx = gi
				row.top_gene = rep.genes[gi]
			}
		}

		ok, tot, ae := ms_eval_field(&org, &w)
		row.un_ne_ok += ok
		row.un_ne_tot += tot
		row.un_ne_ae += ae
		row.packed_b_sum += ms_packed_bytes(&org)
		row.births_sum += u64(org.births)
		row.gen1_sum += u64(org.gen1_births)
		row.gen2_sum += u64(org.gen2_births)
		row.gen3_sum += u64(org.gen3_births)
		row.cand_evals_sum += org.cand_evals
		row.fit_calls_sum += org.fit_calls
		row.mod_em_sum += org.mod_em_calls
		row.mdl_calls_sum += org.mdl_calls
		row.prim_ops_sum += org.prim_cell_ops
		row.sterile_rej_sum += u64(org.sterile_rejects)
		row.equiv_dups_sum += u64(org.equiv_dups)
		row.drifts_sum += u64(org.conserve_drifts)
		row.rollbacks_sum += u64(org.rollback_count)
		row.rep_rb_sum += u64(org.rep_rollbacks)
		if u32(rep.count) > row.rep_final { row.rep_final = u32(rep.count) }
		if org.max_gen_born > row.max_gen { row.max_gen = org.max_gen_born }
	}

	row.origin_root = ms_chain(
		prev_root,
		(u64(hid) << 8) | u64(arm),
		(row.un_ne_ok << 32) | row.un_ne_ae,
		(row.prim_ops_sum << 16) | (row.gen1_sum << 8) | row.gen2_sum,
	)
	return
}

// H6 — Metamorphosis: 4 unannounced environmental phases (P1 -> P2 -> P3 -> return P1)!
Ms_Meta_Result :: struct {
	p1_acc_ok, p1_acc_tot: u64,
	p2_acc_ok, p2_acc_tot: u64,
	p3_acc_ok, p3_acc_tot: u64,
	p4_acc_ok, p4_acc_tot: u64,
	births, reversals, wakes, drifts: u64,
	rep_final: u32,
	prim_ops: u64,
}

ms_run_h6_metamorphosis :: proc "contextless" (seed_salt: u64) -> (res: Ms_Meta_Result) {
	phases := [4]Ms_Field_Hab{.H1B_R1_GATE_XOR, .H1A_R1_HAD_XOR, .H1C_XOR_GATE_CIRC, .H1B_R1_GATE_XOR}
	for si in 0..<MS_SEEDS {
		rep: Ms_Field_Rep
		ms_rep_init_gen0(&rep)
		org: Ms_Organism
		w1: Ms_Field_World
		ms_build_field_world(&w1, phases[0], seed_salt + 0x600000 + u64(si) * 0x104729)
		w2: Ms_Field_World
		ms_build_field_world(&w2, phases[1], seed_salt + 0x610000 + u64(si) * 0x104729)
		w3: Ms_Field_World
		ms_build_field_world(&w3, phases[2], seed_salt + 0x620000 + u64(si) * 0x104729)
		// Share w1.is_test across all 4 phases so TEST cells remain genuinely untouched across phase shifts!
		w2.is_test = w1.is_test
		w3.is_test = w1.is_test
		worlds := [4]Ms_Field_World{w1, w2, w3, w1}

		for pi in 0..<4 {
			w := &worlds[pi]
			for a in 0..<MS_N {
				for b in 0..<MS_N {
					if !w.is_test[a][b] { ms_observe(&org, a, b, i32(w.mat[a][b])) }
				}
			}
			ms_audit_and_shelter(&org)
			if !ms_try_wake_sheltered(&org) {
				for _ in 0..<2 {
					born, _ := ms_evolve_step(&org, &rep, 1, true, true, true, false, 0, nil)
					if !born { break }
				}
			}
			ok, tot, _ := ms_eval_field(&org, w)
			switch pi {
			case 0: res.p1_acc_ok += ok; res.p1_acc_tot += tot
			case 1: res.p2_acc_ok += ok; res.p2_acc_tot += tot
			case 2: res.p3_acc_ok += ok; res.p3_acc_tot += tot
			case 3: res.p4_acc_ok += ok; res.p4_acc_tot += tot
			}
		}
		res.births += u64(org.births)
		res.reversals += u64(org.reversals)
		res.wakes += u64(org.wakes)
		res.drifts += u64(org.conserve_drifts)
		res.prim_ops += org.prim_cell_ops
		if u32(rep.count) > res.rep_final { res.rep_final = u32(rep.count) }
	}
	return
}

// Transform Habitat Runner (H0d, H2a/b/c, H3a/b/c, H4c, H5)!
Ms_Tr_Hab :: enum u8 {
	H0D_STERILE_ID   = 0, // HPP o HPP, REV_COMM(KEY_1, KEY_2) == ID
	H2A_AB_VS_BA     = 1, // COMPOSE(A, B) with A o B != B o A
	H2B_REV_COMM     = 2, // REV_COMM(A, B) = A^-1 B^-1 A B
	H3A_CONJ_KEY     = 3, // CONJ(KEY_k, A)
	H3B_CONJ_RULE    = 4, // CONJ(G, A) (unknown pal.Rule_Mode basis!)
	H3C_CONJ_COMP    = 5, // CONJ(G, COMPOSE(A, B)) (depth-2 hidden basis!)
	H4C_CONJ_COMM    = 6, // CONJ(G, REV_COMM(A, B)) (depth-2 6-primitive chain!)
}

ms_run_tr_hab :: proc "contextless" (
	hid: Ms_Tr_Hab,
	arm: Ms_Arm,
	seed_salt: u64,
	basis_hint: i8,
	call_budget: u64,
) -> (st: Ms_Trans_Stats) {
	TRIALS :: 8
	for si in 0..<TRIALS {
		rng := seed_salt + u64(hid) * 0x10000 + u64(si) * 0x9E37
		fit_x: [4]pal.Planes; fit_y: [4]pal.Planes
		val_x: [4]pal.Planes; val_y: [4]pal.Planes
		tst_x: [8]pal.Planes; tst_y: [8]pal.Planes
		for i in 0..<4 {
			fit_x[i] = {ms_sm64(&rng), ms_sm64(&rng), ms_sm64(&rng), ms_sm64(&rng)}
			val_x[i] = {ms_sm64(&rng), ms_sm64(&rng), ms_sm64(&rng), ms_sm64(&rng)}
		}
		for i in 0..<8 {
			tst_x[i] = {ms_sm64(&rng), ms_sm64(&rng), ms_sm64(&rng), ms_sm64(&rng)}
		}

		// Choose non-commuting target primitives deterministically from seed (NEVER passed to learner!).
		rule_a := u8(ms_sm64(&rng) & 3)         // 0..3 (HPP, BBM, ROT90, CRITTERS)
		rule_b := u8((rule_a + 1 + u8(ms_sm64(&rng) & 1)))
		if rule_b >= 5 { rule_b -= 5 }
		key_g := u8(5 + (ms_sm64(&rng) & 3))    // KEY_1..4
		rule_g := u8(ms_sm64(&rng) & 3)         // 0..3 (fixed basis across Epoch 2 when basis_hint >= 0!)
		if basis_hint >= 0 { rule_g = u8(basis_hint); key_g = u8(basis_hint) }

		target_rep: Ms_Trans_Rep
		ms_tr_rep_init_gen0(&target_rep)
		tidx: u8 = 0
		switch hid {
		case .H0D_STERILE_ID:
			// KEY_1 o KEY_1 == ID (true involution; 2-tick HPP o HPP is non-identity 4-tick evolution!)
			tidx, _ = ms_tr_rep_register(&target_rep, Ms_Trans_Gene{subalg = .TRANSFORM, op = .T_COMPOSE, gen = 1, p1 = 5, p2 = 5, active = true})
		case .H2A_AB_VS_BA:
			tidx, _ = ms_tr_rep_register(&target_rep, Ms_Trans_Gene{subalg = .TRANSFORM, op = .T_COMPOSE, gen = 1, p1 = rule_a, p2 = rule_b, active = true})
		case .H2B_REV_COMM:
			tidx, _ = ms_tr_rep_register(&target_rep, Ms_Trans_Gene{subalg = .TRANSFORM, op = .T_REV_COMM, gen = 1, p1 = rule_a, p2 = rule_b, active = true})
		case .H3A_CONJ_KEY:
			tidx, _ = ms_tr_rep_register(&target_rep, Ms_Trans_Gene{subalg = .TRANSFORM, op = .T_CONJ, gen = 1, p1 = key_g, p2 = rule_a, active = true})
		case .H3B_CONJ_RULE:
			if rule_g == rule_a { rule_a = (rule_a + 1) & 3 }
			tidx, _ = ms_tr_rep_register(&target_rep, Ms_Trans_Gene{subalg = .TRANSFORM, op = .T_CONJ, gen = 1, p1 = rule_g, p2 = rule_a, active = true})
		case .H3C_CONJ_COMP:
			if rule_g == rule_a { rule_a = (rule_a + 1) & 3 }
			if rule_b == rule_a || rule_b == rule_g { rule_b = (rule_a + 2) & 3 }
			in_i, _ := ms_tr_rep_register(&target_rep, Ms_Trans_Gene{subalg = .TRANSFORM, op = .T_COMPOSE, gen = 1, p1 = rule_a, p2 = rule_b, active = true})
			tidx, _ = ms_tr_rep_register(&target_rep, Ms_Trans_Gene{subalg = .TRANSFORM, op = .T_CONJ, gen = 2, p1 = rule_g, p2 = in_i, active = true})
		case .H4C_CONJ_COMM:
			if rule_g == rule_a { rule_a = (rule_a + 1) & 3 }
			if rule_b == rule_a || rule_b == rule_g { rule_b = (rule_a + 2) & 3 }
			in_i, _ := ms_tr_rep_register(&target_rep, Ms_Trans_Gene{subalg = .TRANSFORM, op = .T_REV_COMM, gen = 1, p1 = rule_a, p2 = rule_b, active = true})
			tidx, _ = ms_tr_rep_register(&target_rep, Ms_Trans_Gene{subalg = .TRANSFORM, op = .T_CONJ, gen = 2, p1 = rule_g, p2 = in_i, active = true})
		}

		for i in 0..<4 {
			fit_y[i] = ms_tr_eval_fwd(&target_rep, tidx, fit_x[i], nil)
			val_y[i] = ms_tr_eval_fwd(&target_rep, tidx, val_x[i], nil)
		}
		for i in 0..<8 {
			tst_y[i] = ms_tr_eval_fwd(&target_rep, tidx, tst_x[i], nil)
		}

		learn_rep: Ms_Trans_Rep
		ms_tr_rep_init_gen0(&learn_rep)
		allow_repro := (arm != .C0_STATIC_4) && (arm != .C5_INHERIT_FROZEN)
		flat_mode := (arm == .C7_FLAT_SYMBOLIC)
		rand_mode := (arm == .C3_RANDOM_REPRO)
		bh: i8 = basis_hint if (arm == .C5_INHERIT_FROZEN || arm == .C6_INHERIT_CONT) else -1
		if arm == .C5_INHERIT_FROZEN { allow_repro = false }

		found, gid, _, _, _ := ms_tr_discover(&learn_rep, fit_x[:], fit_y[:], val_x[:], val_y[:], allow_repro, true, bh, flat_mode, rand_mode, call_budget, &rng, &st)
		st.test_tot += 8
		if found {
			st.births += 1
			ok_cnt: u32 = 0
			for i in 0..<8 {
				if ms_tr_eval_fwd(&learn_rep, gid, tst_x[i], nil) == tst_y[i] { ok_cnt += 1 }
			}
			st.exact_ok += ok_cnt
		}
	}
	return
}
