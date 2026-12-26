package morphogen

// ============================================================================
// MORPHOGEN-A001 · 7 Worlds x 8 Arms Crucible (16 paired seeds = 896 runs!)
// Zero world labels ever passed to any learner!
// Zero floats, zero gradients, zero `do`, zero `/` or `%`.
// ============================================================================


Mg_World :: struct {
	mat:     [3][MG_N][MG_N]i16, // phases 0..2 (only phase 0 used except W6_METAMORPHOSIS!)
	is_exc:  [3][MG_N][MG_N]bool,
	is_test: [MG_N][MG_N]bool,
	phases:  int,
}

mg_rand_sign :: #force_inline proc "contextless" (rng: ^u64) -> i16 {
	return 1 if (mg_sm64(rng) & 1) == 0 else -1
}

// Draw a uniform value in [-mag, +mag] with zero div/mod (rejection sampling).
mg_rand_sym :: proc "contextless" (rng: ^u64, mag: i16) -> i16 {
	span := u64(2 * i32(mag) + 1)
	for {
		r := mg_sm64(rng) & 0x1F
		if r < span { return i16(r) - mag }
	}
}

mg_add_exc :: proc "contextless" (mat: ^[MG_N][MG_N]i16, mask: ^[MG_N][MG_N]bool, rng: ^u64, count: int, mag: i16) {
	placed := 0
	for placed < count {
		a := int(mg_sm64(rng) & 15)
		b := int(mg_sm64(rng) & 15)
		if mask[a][b] { continue }
		mask[a][b] = true
		mat[a][b] += mag * mg_rand_sign(rng)
		placed += 1
	}
}

mg_fill_rank1 :: proc "contextless" (mat: ^[MG_N][MG_N]i16, rng: ^u64, sc: i16) {
	u, v: [MG_N]i16
	for i in 0..<MG_N { u[i] = mg_rand_sign(rng); v[i] = mg_rand_sign(rng) }
	for a in 0..<MG_N {
		for b in 0..<MG_N { mat[a][b] += sc * u[a] * v[b] }
	}
}

mg_fill_xor :: proc "contextless" (mat: ^[MG_N][MG_N]i16, rng: ^u64, mag: i16) {
	lut: [16]i16
	for i in 0..<16 {
		v := mg_rand_sym(rng, mag)
		if v == 0 { v = mag * mg_rand_sign(rng) }
		lut[i] = v
	}
	for a in 0..<MG_N {
		for b in 0..<MG_N { mat[a][b] += lut[(a ~ b) & 15] }
	}
}

mg_fill_circ :: proc "contextless" (mat: ^[MG_N][MG_N]i16, rng: ^u64, mag: i16) {
	lut: [16]i16
	for i in 0..<16 {
		v := mg_rand_sym(rng, mag)
		if v == 0 { v = mag * mg_rand_sign(rng) }
		lut[i] = v
	}
	for a in 0..<MG_N {
		for b in 0..<MG_N { mat[a][b] += lut[(a - b) & 15] }
	}
}

mg_fill_2adic :: proc "contextless" (mat: ^[MG_N][MG_N]i16, rng: ^u64) {
	// Distinct strong 2-adic radial profile across depth_bin 0..4 (guaranteed non-constant!).
	base := [5]i16{-3, 2, -4, 3, 5}
	flip := mg_rand_sign(rng)
	for a in 0..<MG_N {
		for b in 0..<MG_N {
			d := mg_ygg_depth(a, b)
			mat[a][b] += flip * base[d]
		}
	}
}

mg_build_world :: proc "contextless" (w: ^Mg_World, wid: Mg_World_Id, seed: u64) {
	w^ = {}
	rng := seed
	w.phases = 1

	switch wid {
	case .W0_PURE_NOISE:
		for a in 0..<MG_N {
			for b in 0..<MG_N { w.mat[0][a][b] = mg_rand_sym(&rng, 4) }
		}
	case .W1_RANK1:
		mg_fill_rank1(&w.mat[0], &rng, 4)
		mg_add_exc(&w.mat[0], &w.is_exc[0], &rng, 6, 9)
	case .W2_XOR_DYADIC:
		mg_fill_xor(&w.mat[0], &rng, 3)
		mg_add_exc(&w.mat[0], &w.is_exc[0], &rng, 6, 9)
	case .W3_CIRCULANT:
		mg_fill_circ(&w.mat[0], &rng, 3)
		mg_add_exc(&w.mat[0], &w.is_exc[0], &rng, 6, 9)
	case .W4_2ADIC_ULTRA:
		mg_fill_2adic(&w.mat[0], &rng)
		mg_add_exc(&w.mat[0], &w.is_exc[0], &rng, 6, 9)
	case .W5_TRIPLE_COMPOUND:
		// All THREE distinct geometries superposed simultaneously + 6 +/-9 exceptions!
		mg_fill_rank1(&w.mat[0], &rng, 4)
		mg_fill_xor(&w.mat[0], &rng, 2)
		mg_fill_2adic(&w.mat[0], &rng)
		mg_add_exc(&w.mat[0], &w.is_exc[0], &rng, 6, 9)
	case .W6_METAMORPHOSIS:
		w.phases = 3
		mg_fill_rank1(&w.mat[0], &rng, 4)
		mg_add_exc(&w.mat[0], &w.is_exc[0], &rng, 4, 9)
		mg_fill_xor(&w.mat[1], &rng, 3)
		mg_add_exc(&w.mat[1], &w.is_exc[1], &rng, 4, 9)
		mg_fill_circ(&w.mat[2], &rng, 3)
		mg_add_exc(&w.mat[2], &w.is_exc[2], &rng, 4, 9)
	}

	// Deterministic 25% held-out unseen split (64 test entries, 192 observed!).
	for a in 0..<MG_N {
		for b in 0..<MG_N {
			if (mg_sm64(&rng) & 3) == 0 {
				w.is_test[a][b] = true
			}
		}
	}
}

// One organogenesis step strictly from the organism's residual E (zero world IDs!).
mg_grow_step :: proc "contextless" (org: ^Mg_Organism, arm: Mg_Arm_Id, rng: ^u64) -> bool {
	if arm == .DIRECT_SPARSE { return false }

	allowed: [4]Mg_Kind = {.RANK1, .XOR_DYADIC, .CIRCULANT, .ULTRA_2ADIC}
	n_allowed := 4
	use_split := true

	switch arm {
	case .DIRECT_SPARSE: return false
	case .MONO_RANK1:     allowed[0] = .RANK1; n_allowed = 1
	case .MONO_XOR:       allowed[0] = .XOR_DYADIC; n_allowed = 1
	case .MONO_CIRC:      allowed[0] = .CIRCULANT; n_allowed = 1
	case .MONO_2ADIC:     allowed[0] = .ULTRA_2ADIC; n_allowed = 1
	case .MORPH_RANDOM:
		pick := allowed[mg_sm64(rng) & 3]
		allowed[0] = pick; n_allowed = 1
	case .MORPH_BLIND_OM:
		use_split = false
	case .MORPH_FULL:
		use_split = true
	}

	fit_split := 0 if use_split else -1
	score_split := 1 if use_split else -1

	best_gain: i64 = 0
	best_l1: i64 = 0
	best_cand: Mg_Organ
	found := false

	for i in 0..<n_allowed {
		cand, ok := mg_propose_species(org, allowed[i], fit_split)
		if !ok { continue }
		gain, l1_drop := mg_score_mdl(org, &cand, score_split)
		// Minimum out-of-sample L1 threshold prevents 1-entry noise flukes!
		min_l1: i64 = 24 if use_split else 1
		if gain > best_gain && l1_drop >= min_l1 {
			best_gain = gain
			best_l1 = l1_drop
			best_cand = cand
			found = true
		}
	}
	if !found { return false }
	return mg_absorb_organ(org, &best_cand)
}

// Evaluate one phase on strictly held-out unseen entries.
mg_eval_phase :: proc "contextless" (org: ^Mg_Organism, w: ^Mg_World, ph: int) -> (all_ok, all_tot, ne_ok, ne_tot, all_ae, ne_ae: u64) {
	for a in 0..<MG_N {
		for b in 0..<MG_N {
			if !w.is_test[a][b] { continue }
			pred := mg_pred(org, a, b)
			truth := i32(w.mat[ph][a][b])
			ae := u64(mg_abs_i64(i64(pred - truth)))
			all_tot += 1
			all_ae += ae
			if pred == truth { all_ok += 1 }
			if !w.is_exc[ph][a][b] {
				ne_tot += 1
				ne_ae += ae
				if pred == truth { ne_ok += 1 }
			}
		}
	}
	return
}

// Run one (world, arm) cell across MG_SEEDS strictly paired seeds!
mg_run_cell :: proc "contextless" (wid: Mg_World_Id, arm: Mg_Arm_Id, prev_root: u64) -> (row: Mg_Row) {
	row.world = wid
	row.arm = arm
	row.trials = MG_SEEDS

	for si in 0..<MG_SEEDS {
		seed := u64(0x4D47_0001) + u64(wid) * 0x100000 + u64(si) * 0x104729 // strictly paired across arms!
		w: Mg_World
		mg_build_world(&w, wid, seed)

		org: Mg_Organism
		rng_arm := seed ~ 0x9988_7766_5544_3322

		for ph in 0..<w.phases {
			// Stream all observed (non-test) entries into E (on W6 phase change, old organs remain until audited!).
			for a in 0..<MG_N {
				for b in 0..<MG_N {
					if w.is_test[a][b] { continue }
					mg_observe(&org, a, b, i32(w.mat[ph][a][b]))
				}
			}
			// On metamorphosis (or any phase after 0), audit obsolete organs & reverse them losslessly!
			if ph > 0 {
				mg_audit_reversals(&org)
			}
			// Grow up to 4 organs strictly guided by residual E!
			for _ in 0..<4 {
				if !mg_grow_step(&org, arm, &rng_arm) { break }
			}
			// Coordinate backfit pass for MORPH_FULL / MORPH_BLIND_OM (lets earlier organs re-specialize after peeling!).
			if (arm == .MORPH_FULL || arm == .MORPH_BLIND_OM) && org.births >= 2 {
				all4 := [4]Mg_Kind{.RANK1, .XOR_DYADIC, .CIRCULANT, .ULTRA_2ADIC}
				mg_backfit_pass(&org, all4[:], arm == .MORPH_FULL)
				// Allow 1 extra growth step if backfitting cleanly exposed a new species!
				_ = mg_grow_step(&org, arm, &rng_arm)
			}

			a_ok, a_tot, n_ok, n_tot, a_ae, n_ae := mg_eval_phase(&org, &w, ph)
			if ph == 0 {
				row.p1_ne_ok += n_ok; row.p1_ne_tot += n_tot
			} else if ph == 1 {
				row.p2_ne_ok += n_ok; row.p2_ne_tot += n_tot
			} else if ph == 2 {
				row.p3_ne_ok += n_ok; row.p3_ne_tot += n_tot
			}
			// Aggregate overall (for single-phase worlds = phase 0; for W6 = all 3 phases summed!).
			row.un_all_ok += a_ok; row.un_all_tot += a_tot
			row.un_ne_ok += n_ok; row.un_ne_tot += n_tot
			row.un_all_ae += a_ae; row.un_ne_ae += n_ae
		}

		row.packed_b_sum += mg_packed_bytes(&org)
		row.births_sum += u64(org.births)
		row.reversals_sum += u64(org.reversals)
		row.drifts_sum += u64(org.conserve_drifts)
		row.xor_spec_nz_sum += u64(org.xor_spec_nz_sum)
		for k in 0..<5 {
			row.born_by_kind[k] += u64(org.born_by_kind[k])
			row.active_by_kind[k] += u64(org.active_by_kind[k])
		}
	}

	row.origin_root = mg_chain(
		prev_root,
		(u64(wid) << 8) | u64(arm),
		(row.un_ne_ok << 32) | row.un_ne_ae,
		(row.births_sum << 32) | (row.reversals_sum << 16) | row.drifts_sum,
	)
	return
}
