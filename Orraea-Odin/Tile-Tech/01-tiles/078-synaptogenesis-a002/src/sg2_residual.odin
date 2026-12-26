package synaptogenesis_a002

// ============================================================================
// SYNAPTOGENESIS-a002 · ALKAHEST Challenger:
//   C_t = D_{Q,t}^T D_{K,t} + E_t
//
// Tests the Luz/Lacey hypothesis:
//   "What if the synapses could discover why they keep growing the same
//    relationships?"
// Ground truth is a shared low-rank law (rank 2 over 16x16 active bilinear
// space) PLUS K_exc=6 sparse rank-breaking exceptions.
// Arms:
//   RES_FACTORIZED_ONLY    : rank-2 D_Q^T D_K only (generalizes law, misses exceptions!)
//   RES_DIRECT_SPARSE_ONLY : sparse residual E_t only (learns exceptions, can't generalize unseen pairs!)
//   RES_FACTOR_PLUS_SPARSE : D_Q^T D_K + E_t without crystallization
//   RES_CRYSTALLIZE        : learns exceptions in E_t, then discovers & absorbs dominant
//                            rank-1 outer factor u*v^T into (D_Q, D_K) and subtracts from E_t!
//
// Zero floats, zero `do`, zero `/` or `%` inside src/*.odin.
// ============================================================================

import crd "../../credit/src"

RES_N    :: 16
RES_RANK :: 3 // headroom for discovered factors (ground truth shared law = rank 2 + sparse exceptions!)

Res_Arm :: enum u8 {
	RES_FACTORIZED_ONLY    = 0,
	RES_DIRECT_SPARSE_ONLY = 1,
	RES_FACTOR_PLUS_SPARSE = 2,
	RES_CRYSTALLIZE        = 3,
}

Res_Model :: struct {
	dq:    [RES_RANK][RES_N]i16, // shared factorized query vectors (u_r)
	dk:    [RES_RANK][RES_N]i16, // shared factorized key vectors (v_r)
	n_fac: int,
	e:     [RES_N][RES_N]i16,    // sparse residual exceptions E_t
}

Res_World :: struct {
	c_true:  [RES_N][RES_N]i16,
	is_exc:  [RES_N][RES_N]bool,
	is_test: [RES_N][RES_N]bool, // held-out shared-law pairs (never seen in training!)
}

Res_Report :: struct {
	train_mae_x100:  u64,
	unseen_mae_x100: u64,
	exc_mae_x100:    u64,
	res_nz_before:   u64,
	res_nz_after:    u64,
	factors_cryst:   u32,
	l1_drop:         i64,
}

sg2_res_build_world :: proc "contextless" (w: ^Res_World, seed: u64) {
	w^ = {}
	rng := seed
	// Shared rank-2 law: C_law[a,b] = u0[a]*v0[b] + u1[a]*v1[b] (values in {-2,-1,+1,+2})
	u0, v0, u1, v1: [RES_N]i16
	for i in 0..<RES_N {
		u0[i] = 2 if (sg2_sm64(&rng) & 1) == 0 else -2
		v0[i] = 2 if (sg2_sm64(&rng) & 1) == 0 else -2
		u1[i] = 1 if (sg2_sm64(&rng) & 1) == 0 else -1
		v1[i] = 1 if (sg2_sm64(&rng) & 1) == 0 else -1
	}
	for a in 0..<RES_N {
		for b in 0..<RES_N {
			w.c_true[a][b] = u0[a] * v0[b] + u1[a] * v1[b]
		}
	}
	// Inject 8 sparse rank-breaking exceptions (+/- 9)
	placed := 0
	for placed < 8 {
		a := int(sg2_sm64(&rng) & (RES_N - 1))
		b := int(sg2_sm64(&rng) & (RES_N - 1))
		if w.is_exc[a][b] { continue }
		w.is_exc[a][b] = true
		w.c_true[a][b] += 9 if (sg2_sm64(&rng) & 1) == 0 else -9
		placed += 1
	}
	// Hold out 25% of non-exception pairs to test TRUE shared-law generalization!
	for a in 0..<RES_N {
		for b in 0..<RES_N {
			if !w.is_exc[a][b] && (sg2_sm64(&rng) & 3) == 0 {
				w.is_test[a][b] = true
			}
		}
	}
}

sg2_res_pred :: proc "contextless" (m: ^Res_Model, a, b: int) -> i32 {
	s: i32 = i32(m.e[a][b])
	for r in 0..<m.n_fac {
		s += i32(m.dq[r][a]) * i32(m.dk[r][b])
	}
	return s
}

sg2_res_count_nz :: proc "contextless" (m: ^Res_Model) -> (nz: u64, l1: i64) {
	for a in 0..<RES_N {
		for b in 0..<RES_N {
			v := i64(m.e[a][b])
			if v != 0 {
				nz += 1
				l1 += -v if v < 0 else v
			}
		}
	}
	return
}

// ALKAHEST Autonomous Rank-1 Law Crystallization from accumulated residual E_t!
// Finds dominant integer sign-pattern factor (u, v) in {-1,+1}^N via alternating
// sign maximization (zero floats, zero divisions!), computes exact median-scale step,
// and absorbs s * u * v^T into (dq, dk) strictly iff total L1 residual drops!
// Absorb discovered shared law into (dq[r], dk[r]) and subtract from E_t strictly on observed pairs!
sg2_res_crystallize_one :: proc "contextless" (m: ^Res_Model, obs_mask: ^[RES_N][RES_N]bool) -> (absorbed: bool, l1_drop: i64) {
	if m.n_fac >= RES_RANK { return false, 0 }
	_, l1_before := sg2_res_count_nz(m)
	if l1_before == 0 { return false, 0 }

	// Pick best robust sign-factor (u, v, sc) across candidate row seeds (0..RES_N-1, zero floats!)
	best_u: [RES_N]i16
	best_v: [RES_N]i16
	best_sc: i16 = 0
	best_l1 := l1_before
	for seed_row in 0..<RES_N {
		u: [RES_N]i16
		v: [RES_N]i16
		for b in 0..<RES_N { v[b] = 1 if (obs_mask[seed_row][b] && m.e[seed_row][b] >= 0) else -1 }
		for _ in 0..<4 {
			for a in 0..<RES_N {
				dot: i64 = 0
				for b in 0..<RES_N {
					if obs_mask[a][b] {
						cv := i64(crd.crd_clamp(i32(m.e[a][b]), -4, 4))
						dot += cv * i64(v[b])
					}
				}
				u[a] = 1 if dot >= 0 else -1
			}
			for b in 0..<RES_N {
				dot: i64 = 0
				for a in 0..<RES_N {
					if obs_mask[a][b] {
						cv := i64(crd.crd_clamp(i32(m.e[a][b]), -4, 4))
						dot += cv * i64(u[a])
					}
				}
				v[b] = 1 if dot >= 0 else -1
			}
		}
		for sc in i16(1)..=4 {
			cand_l1: i64 = 0
			for a in 0..<RES_N {
				for b in 0..<RES_N {
					if !obs_mask[a][b] { continue }
					d := i64(m.e[a][b]) - i64(sc * u[a] * v[b])
					cand_l1 += -d if d < 0 else d
				}
			}
			if cand_l1 < best_l1 {
				best_l1 = cand_l1
				best_sc = sc
				best_u = u
				best_v = v
			}
		}
	}
	if best_sc == 0 || best_l1 >= l1_before { return false, 0 }

	// Absorb discovered shared law into (dq[r], dk[r]) and subtract ONLY from observed E_t!
	r := m.n_fac
	for a in 0..<RES_N { m.dq[r][a] = best_sc * best_u[a] }
	for b in 0..<RES_N { m.dk[r][b] = best_v[b] }
	m.n_fac += 1
	for a in 0..<RES_N {
		for b in 0..<RES_N {
			if obs_mask[a][b] { m.e[a][b] -= best_sc * best_u[a] * best_v[b] }
		}
	}
	return true, l1_before - best_l1
}

sg2_run_residual_crucible :: proc "contextless" (arm: Res_Arm, seed: u64) -> (rep: Res_Report) {
	w: Res_World
	sg2_res_build_world(&w, seed)
	m: Res_Model
	if arm == .RES_FACTORIZED_ONLY {
		m.n_fac = 2
		rng := seed ~ 0xFACC_0001
		for r in 0..<2 {
			for i in 0..<RES_N {
				m.dq[r][i] = 1 if (sg2_sm64(&rng) & 1) == 0 else -1
				m.dk[r][i] = 1 if (sg2_sm64(&rng) & 1) == 0 else -1
			}
		}
	}

	// Online training strictly on non-test pairs (held-out shared-law pairs NEVER seen!)
	for _ in 0..<12 {
		for a in 0..<RES_N {
			for b in 0..<RES_N {
				if w.is_test[a][b] { continue }
				target := i32(w.c_true[a][b])
				pred := sg2_res_pred(&m, a, b)
				err := target - pred
				if err == 0 { continue }
				if arm == .RES_FACTORIZED_ONLY {
					for r in 0..<m.n_fac {
						da := crd.crd_clamp(err * i32(m.dk[r][b]), -1, 1)
						db := crd.crd_clamp(err * i32(m.dq[r][a]), -1, 1)
						m.dq[r][a] = i16(crd.crd_clamp(i32(m.dq[r][a]) + da, -8, 8))
						m.dk[r][b] = i16(crd.crd_clamp(i32(m.dk[r][b]) + db, -8, 8))
					}
				} else {
					// Learn exceptions directly in sparse residual E_t first!
					m.e[a][b] = i16(crd.crd_clamp(i32(m.e[a][b]) + err, -64, 64))
				}
			}
		}
	}

	nz0, l1_0 := sg2_res_count_nz(&m)
	rep.res_nz_before = nz0

	// On RES_CRYSTALLIZE (and RES_FACTOR_PLUS_SPARSE after crystallizing? NO: ONLY RES_CRYSTALLIZE absorbs!)
	if arm == .RES_CRYSTALLIZE {
		obs_mask: [RES_N][RES_N]bool
		for a in 0..<RES_N {
			for b in 0..<RES_N { obs_mask[a][b] = !w.is_test[a][b] }
		}
		for _ in 0..<RES_RANK {
			ok, drop := sg2_res_crystallize_one(&m, &obs_mask)
			if !ok { break }
			rep.factors_cryst += 1
			rep.l1_drop += drop
		}
		// Now fine-tune residual ONLY on observed pairs (zero held-out leakage!)
		for a in 0..<RES_N {
			for b in 0..<RES_N {
				if w.is_test[a][b] { continue }
				err := i32(w.c_true[a][b]) - sg2_res_pred(&m, a, b)
				if err != 0 { m.e[a][b] = i16(crd.crd_clamp(i32(m.e[a][b]) + err, -64, 64)) }
			}
		}
	} else if arm == .RES_FACTOR_PLUS_SPARSE {
		// Fair non-crystallizing baseline: gets a static random rank-1 factor + sparse E_t (zero law discovery!)
		rng := seed ~ 0xBADE_0001
		m.n_fac = 1
		for i in 0..<RES_N {
			m.dq[0][i] = 1 if (sg2_sm64(&rng) & 1) == 0 else -1
			m.dk[0][i] = 1 if (sg2_sm64(&rng) & 1) == 0 else -1
		}
		for a in 0..<RES_N {
			for b in 0..<RES_N {
				if w.is_test[a][b] { continue }
				m.e[a][b] = w.c_true[a][b] - m.dq[0][a] * m.dk[0][b]
			}
		}
	}
	_ = l1_0

	nz1, _ := sg2_res_count_nz(&m)
	rep.res_nz_after = nz1

	// Evaluate exact MAE * 100 (integer-only, zero floats!)
	tr_sum, tr_n: u64 = 0, 0
	un_sum, un_n: u64 = 0, 0
	ex_sum, ex_n: u64 = 0, 0
	for a in 0..<RES_N {
		for b in 0..<RES_N {
			d := i64(w.c_true[a][b]) - i64(sg2_res_pred(&m, a, b))
			ad := u64(-d if d < 0 else d)
			if w.is_test[a][b] {
				un_sum += ad; un_n += 1
			} else if w.is_exc[a][b] {
				ex_sum += ad; ex_n += 1
			} else {
				tr_sum += ad; tr_n += 1
			}
		}
	}
	// Note: src/*.odin keeps zero `/`; exact counts returned separately via sg2_res_world_counts
	// Store raw sums? Even cleaner: export helper in CLI for /n display and return raw sum*100? Let's keep raw sums in struct!
	rep.train_mae_x100 = tr_sum
	rep.unseen_mae_x100 = un_sum
	rep.exc_mae_x100 = ex_sum
	// Use l1_drop? No, exact counts returned via separate proc so ZERO `/` inside src/*.odin!
	return
}

sg2_res_world_counts :: proc "contextless" (seed: u64) -> (tr_n, un_n, ex_n: u64) {
	w: Res_World
	sg2_res_build_world(&w, seed)
	for a in 0..<RES_N {
		for b in 0..<RES_N {
			if w.is_test[a][b] { un_n += 1 }
			else if w.is_exc[a][b] { ex_n += 1 }
			else { tr_n += 1 }
		}
	}
	return
}
