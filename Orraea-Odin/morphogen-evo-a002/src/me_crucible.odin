package morphogen_evo_a002

// ============================================================================
// MORPHOGEN-EVO-A002 · Crucible Worlds & Heritability Suite
// Zero world IDs ever passed to any learner or repertoire!
// ============================================================================

import cap "../../cap-frozen/src"

Me_World_Id :: enum u8 {
	W0_PURE_NOISE  = 0,
	W1_RANK1       = 1,
	W2_XOR_DYADIC  = 2,
	W3_CIRCULANT   = 3,
	W4_2ADIC_ULTRA = 4,
	W5_R1_MASK_2A  = 5,
	W6_XOR_X_CIRC  = 6,
	W7_R1_X_XOR    = 7,
	W8_GEN2_TRIPLE = 8,
}

Me_World :: struct {
	mat:     [ME_N][ME_N]i16,
	is_exc:  [ME_N][ME_N]bool,
	is_test: [ME_N][ME_N]bool,
}

me_rand_sign :: #force_inline proc "contextless" (rng: ^u64) -> i16 {
	return 1 if (me_sm64(rng) & 1) == 0 else -1
}

me_rand_sym :: proc "contextless" (rng: ^u64, mag: i16) -> i16 {
	span := u64(2 * i32(mag) + 1)
	for {
		r := me_sm64(rng) & 0x1F
		if r < span { return i16(r) - mag }
	}
}

me_add_exc :: proc "contextless" (mat: ^[ME_N][ME_N]i16, mask: ^[ME_N][ME_N]bool, rng: ^u64, count: int, mag: i16) {
	placed := 0
	for placed < count {
		a := int(me_sm64(rng) & 15)
		b := int(me_sm64(rng) & 15)
		if mask[a][b] { continue }
		mask[a][b] = true
		mat[a][b] += mag * me_rand_sign(rng)
		placed += 1
	}
}

me_build_world :: proc "contextless" (w: ^Me_World, wid: Me_World_Id, seed: u64) {
	w^ = {}
	rng := seed

	u, v: [ME_N]i16
	xlut, clut: [16]i16
	for i in 0..<ME_N { u[i] = me_rand_sign(&rng); v[i] = me_rand_sign(&rng) }
	for i in 0..<16 {
		x := me_rand_sym(&rng, 4); if x == 0 { x = 3 * me_rand_sign(&rng) }
		c := me_rand_sym(&rng, 4); if c == 0 { c = 3 * me_rand_sign(&rng) }
		xlut[i] = x; clut[i] = c
	}
	base2a := [5]i16{-3, 2, -4, 3, 5}
	flip2a := me_rand_sign(&rng)

	switch wid {
	case .W0_PURE_NOISE:
		for a in 0..<ME_N { for b in 0..<ME_N { w.mat[a][b] = me_rand_sym(&rng, 4) } }
	case .W1_RANK1:
		for a in 0..<ME_N { for b in 0..<ME_N { w.mat[a][b] = 4 * u[a] * v[b] } }
		me_add_exc(&w.mat, &w.is_exc, &rng, 6, 9)
	case .W2_XOR_DYADIC:
		for a in 0..<ME_N { for b in 0..<ME_N { w.mat[a][b] = xlut[(a ~ b) & 15] } }
		me_add_exc(&w.mat, &w.is_exc, &rng, 6, 9)
	case .W3_CIRCULANT:
		for a in 0..<ME_N { for b in 0..<ME_N { w.mat[a][b] = clut[(a - b) & 15] } }
		me_add_exc(&w.mat, &w.is_exc, &rng, 6, 9)
	case .W4_2ADIC_ULTRA:
		for a in 0..<ME_N { for b in 0..<ME_N { w.mat[a][b] = flip2a * base2a[me_ygg_depth(a, b)] } }
		me_add_exc(&w.mat, &w.is_exc, &rng, 6, 9)
	case .W5_R1_MASK_2A:
		for a in 0..<ME_N {
			for b in 0..<ME_N {
				d := me_ygg_depth(a, b)
				w.mat[a][b] = (4 * u[a] * v[b]) if d >= 1 else 0
			}
		}
		me_add_exc(&w.mat, &w.is_exc, &rng, 6, 9)
	case .W6_XOR_X_CIRC:
		for a in 0..<ME_N {
			for b in 0..<ME_N {
				sg: i16 = 1 if clut[(a - b) & 15] > 0 else -1
				w.mat[a][b] = xlut[(a ~ b) & 15] * sg
			}
		}
		me_add_exc(&w.mat, &w.is_exc, &rng, 6, 9)
	case .W7_R1_X_XOR:
		for a in 0..<ME_N {
			for b in 0..<ME_N {
				sg: i16 = 1 if xlut[(a ~ b) & 15] > 0 else -1
				w.mat[a][b] = 4 * u[a] * v[b] * sg
			}
		}
		me_add_exc(&w.mat, &w.is_exc, &rng, 6, 9)
	case .W8_GEN2_TRIPLE:
		for a in 0..<ME_N {
			for b in 0..<ME_N {
				d := me_ygg_depth(a, b)
				sg: i16 = 1 if xlut[(a ~ b) & 15] > 0 else -1
				w.mat[a][b] = (4 * u[a] * v[b] * sg) if d >= 1 else 0
			}
		}
		me_add_exc(&w.mat, &w.is_exc, &rng, 6, 9)
	}

	for a in 0..<ME_N {
		for b in 0..<ME_N {
			if (me_sm64(&rng) & 3) == 0 { w.is_test[a][b] = true }
		}
	}
}

Me_Eval_Row :: struct {
	world:               Me_World_Id,
	arm_id:              u8,
	trials:              u32,
	un_ne_ok:            u64,
	un_ne_tot:           u64,
	un_ne_ae:            u64,
	packed_b_sum:        u64,
	births_sum:          u64,
	gen1_sum:            u64,
	gen2_sum:            u64,
	new_sp_sum:          u64,
	cand_evals_sum:      u64,
	fit_prim_calls_sum:  u64,
	mod_em_calls_sum:    u64,
	mdl_score_calls_sum: u64,
	prim_cell_ops_sum:   u64,
	drifts_sum:          u64,
	rollbacks:           u64,
	rep_rollbacks:       u64,
	rep_full_refusals:   u64,
	rep_final:           u32,
	has_gen2_sample:     bool,
	gen2_sample_idx:     u8,
	gen2_sample:         Me_Gene,
	origin_root:         u64,
}

me_eval_world :: proc "contextless" (org: ^Me_Organism, w: ^Me_World) -> (ne_ok, ne_tot, ne_ae: u64) {
	for a in 0..<ME_N {
		for b in 0..<ME_N {
			if !w.is_test[a][b] || w.is_exc[a][b] { continue }
			pred := me_pred(org, a, b)
			truth := i32(w.mat[a][b])
			ne_tot += 1
			ne_ae += u64(me_abs_i64(i64(pred - truth)))
			if pred == truth { ne_ok += 1 }
		}
	}
	return
}

me_run_row :: proc "contextless" (
	wid: Me_World_Id,
	arm_id: u8,
	max_gen: u8,
	allow_repro: bool,
	seed_salt: u64,
	inherited_rep: ^Me_Repertoire,
	prev_root: u64,
) -> (row: Me_Eval_Row, last_rep: Me_Repertoire) {
	row.world = wid
	row.arm_id = arm_id
	row.trials = ME_SEEDS

	me_rep_init_gen0(&last_rep)
	if inherited_rep != nil { last_rep = inherited_rep^ }

	for si in 0..<ME_SEEDS {
		seed := seed_salt + u64(wid) * 0x100000 + u64(si) * 0x104729
		w: Me_World
		me_build_world(&w, wid, seed)

		rep: Me_Repertoire
		if arm_id == 2 && inherited_rep != nil {
			rep = inherited_rep^
		} else {
			me_rep_init_gen0(&rep)
		}

		org: Me_Organism
		for a in 0..<ME_N {
			for b in 0..<ME_N {
				if !w.is_test[a][b] { me_observe(&org, a, b, i32(w.mat[a][b])) }
			}
		}

		allow_gen: u8 = 0 if arm_id == 0 else max_gen
		do_repro := (arm_id != 0) && allow_repro
		promote := (arm_id >= 1) && allow_repro
		for _ in 0..<3 {
			born, is_new := me_evolve_step(&org, &rep, allow_gen, do_repro, promote)
			if is_new { row.new_sp_sum += 1 }
			if !born { break }
		}
		if si == 0 || rep.count > last_rep.count { last_rep = rep }
		if !row.has_gen2_sample {
			for gi in u8(4)..<rep.count {
				if rep.genes[gi].active && rep.genes[gi].gen >= 2 {
					row.has_gen2_sample = true
					row.gen2_sample_idx = gi
					row.gen2_sample = rep.genes[gi]
					break
				}
			}
		}

		ok, tot, ae := me_eval_world(&org, &w)
		row.un_ne_ok += ok
		row.un_ne_tot += tot
		row.un_ne_ae += ae
		row.packed_b_sum += me_packed_bytes(&org)
		row.births_sum += u64(org.births)
		row.gen1_sum += u64(org.gen1_births)
		row.gen2_sum += u64(org.gen2_births)
		row.cand_evals_sum += org.cand_evals
		row.fit_prim_calls_sum += org.fit_prim_calls
		row.mod_em_calls_sum += org.mod_em_calls
		row.mdl_score_calls_sum += org.mdl_score_calls
		row.prim_cell_ops_sum += org.prim_cell_ops
		row.drifts_sum += u64(org.conserve_drifts)
		row.rollbacks += u64(org.rollback_count)
		row.rep_rollbacks += u64(org.rep_rollbacks)
		row.rep_full_refusals += u64(org.tx_refusals_rep_full)
		if u32(rep.count) > row.rep_final { row.rep_final = u32(rep.count) }
	}

	row.origin_root = me_chain(
		prev_root,
		(u64(wid) << 8) | u64(arm_id),
		(row.un_ne_ok << 32) | row.un_ne_ae,
		(row.gen1_sum << 32) | (row.gen2_sum << 16) | (row.prim_cell_ops_sum & 0xFFFF),
	)
	return
}

me_check_omega_count :: proc "contextless" (org: ^Me_Organism) -> u32 {
	return cap.cap_omega_count(&org.omega)
}
