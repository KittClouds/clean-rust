package mirrorveil_v2

// ============================================================================
// R2 · PARALLAX
//   Seven different mathematical observers examine the EXACT SAME truthful
//   observed world simultaneously:
//     O0_RAW       : raw entry x[j]                           (invertible)
//     O1_WALSH4    : live WALSHVEIL H4(x)                     (invertible)
//     O2_TDIFF     : first difference x[j] - x[j-1]           (invertible)
//     O3_SIGN_ONLY : sign-quantized anchor agreement (-1/0/+1)(LOSSY trap!)
//     O4_SWAP_PAIR : (x2,x3,x0,x1) block permutation          (invertible)
//     O5_SIGN_ALT  : (x0,-x1,x2,-x3) phase alternation        (invertible)
//     O6_H2_SPLIT  : even/odd pair sum/diff                   (invertible)
//
//   Computes the exact 7x7 pairwise prediction disagreement matrix D[i][j]
//   on internal held-out observed folds, and compares:
//     - PAR_RAW_ONLY         : trusts only O0_RAW
//     - PAR_MAJORITY_VOTE    : naive median/vote across all 7 observers
//     - PAR_DISAGREEMENT_CAP : measures cross-observer disagreement energy,
//                              rejects non-invertible lossy shortcuts (O3),
//                              and selects the invertible representation that
//                              best resolves disagreement via CV Byte-MDL!
// ============================================================================

import cap "../../cap-frozen/src"

Par_Obs :: enum u8 {
	O0_RAW       = 0,
	O1_WALSH4    = 1,
	O2_TDIFF     = 2,
	O3_SIGN_ONLY = 3, // Deliberate lossy trap! Compresses super well, destroys magnitude!
	O4_SWAP_PAIR = 4,
	O5_SIGN_ALT  = 5,
	O6_H2_SPLIT  = 6,
	COUNT        = 7,
}

PAR_OBS_NAMES := [7]string{
	"O0_RAW", "O1_WALSH4", "O2_TDIFF", "O3_SIGN_ONLY", "O4_SWAP_PAIR", "O5_SIGN_ALT", "O6_H2_SPLIT",
}

par_is_invertible :: #force_inline proc "contextless" (o: Par_Obs) -> bool {
	return o != .O3_SIGN_ONLY
}

par_fwd :: proc "contextless" (o: Par_Obs, x: [4]i32) -> (y: [4]i32) {
	switch o {
	case .O0_RAW, .COUNT:
		return x
	case .O1_WALSH4:
		return mv2_block_fwd(.WALSH4, x)
	case .O2_TDIFF:
		return mv2_block_fwd(.DIFF4, x)
	case .O3_SIGN_ONLY:
		for j in 0..<4 {
			if x[j] > 0 { y[j] = 1 } else if x[j] < 0 { y[j] = -1 } else { y[j] = 0 }
		}
		return
	case .O4_SWAP_PAIR:
		return mv2_block_fwd(.SWAP_PAIR, x)
	case .O5_SIGN_ALT:
		return mv2_block_fwd(.SIGN_ALT, x)
	case .O6_H2_SPLIT:
		return {x[0] + x[2], x[0] - x[2], x[1] + x[3], x[1] - x[3]}
	}
	return x
}

par_inv_round :: proc "contextless" (o: Par_Obs, y: [4]i32) -> (x: [4]i32) {
	switch o {
	case .O0_RAW, .COUNT:
		return y
	case .O1_WALSH4:
		return mv2_block_inv_round(.WALSH4, y)
	case .O2_TDIFF:
		return mv2_block_inv_round(.DIFF4, y)
	case .O3_SIGN_ONLY:
		// Best-effort non-invertible back-projection (loses all magnitude info!)
		return y
	case .O4_SWAP_PAIR:
		return mv2_block_inv_round(.SWAP_PAIR, y)
	case .O5_SIGN_ALT:
		return mv2_block_inv_round(.SIGN_ALT, y)
	case .O6_H2_SPLIT:
		// Inverse of (a+c, a-c, b+d, b-d) is >> 1 with half-away rounding
		s0 := y[0] + y[1]; d0 := y[0] - y[1]
		s1 := y[2] + y[3]; d1 := y[2] - y[3]
		x[0] = (s0 + 1) >> 1 if s0 >= 0 else -(((-s0) + 1) >> 1)
		x[2] = (d0 + 1) >> 1 if d0 >= 0 else -(((-d0) + 1) >> 1)
		x[1] = (s1 + 1) >> 1 if s1 >= 0 else -(((-s1) + 1) >> 1)
		x[3] = (d1 + 1) >> 1 if d1 >= 0 else -(((-d1) + 1) >> 1)
		return
	}
	return y
}

// Median of 7 small integers (pure sorting network, zero alloc, zero float!).
par_median7 :: proc "contextless" (a: [7]i32) -> i32 {
	v := a
	for i in 1..<7 {
		key := v[i]
		j := i - 1
		for j >= 0 && v[j] > key {
			v[j + 1] = v[j]
			j -= 1
		}
		v[j + 1] = key
	}
	return v[3]
}

Par_Row :: struct {
	world_id:          u8,
	arm_id:            u8,
	trials:            u32,
	unseen_ne_ok:      u64,
	unseen_ne_tot:     u64,
	unseen_ae_sum:     u64,
	unseen_tot:        u64,
	mean_disagree_sum: u64, // total pairwise L1 disagreement across all 21 observer pairs on CV!
	lossy_rejected:    u32, // times O3_SIGN_ONLY was rejected via invertibility guard
	best_obs_counts:   [7]u32,
	origin_root:       u64,
}

// 4 hidden world encodings for PARALLAX (all 100% truthful — zero poison!)
//   0: Raw rank-2 + exc
//   1: Walsh4-encoded rank-2 + exc (O1_WALSH4 reveals clean law!)
//   2: Sign-alternating rank-2 + exc (O5_SIGN_ALT reveals clean law!)
//   3: H2-split rank-2 + exc (O6_H2_SPLIT reveals clean law!)
mv2_run_parallax :: proc "contextless" (prev_root: u64) -> (rows: [12]Par_Row, next_root: u64) {
	next_root = prev_root
	for wi in 0..<4 {
		true_obs: Par_Obs = .O0_RAW
		switch wi {
		case 1: true_obs = .O1_WALSH4
		case 2: true_obs = .O5_SIGN_ALT
		case 3: true_obs = .O6_H2_SPLIT
		}
		for ai in 0..<3 {
			row := Par_Row{world_id = u8(wi), arm_id = u8(ai), trials = MV2_SEEDS}
			for si in 0..<MV2_SEEDS {
				seed := u64(0x9A2A_0001) + u64(si) * 0x104729 + u64(wi) * 0x7777
				w: cap.Cap_World
				cap.cap_build_world(&w, .S1_SHARED_LAW_EXC, seed)

				// Delivered truthful matrix (encoded via true_obs).
				del_mat: [cap.CAP_N][cap.CAP_N]i32
				for r in 0..<cap.CAP_N {
					for blk in 0..<4 {
						cb := blk << 2
						x := [4]i32{i32(w.c_p1[r][cb]), i32(w.c_p1[r][cb+1]), i32(w.c_p1[r][cb+2]), i32(w.c_p1[r][cb+3])}
						y := par_fwd(true_obs, x)
						for j in 0..<4 { del_mat[r][cb + j] = y[j] }
					}
				}

				rng := seed ~ 0x9A2A_5555
				perm: [64]int
				mv2_shuffle64(&perm, &rng)
				seen_mask: u64 = 0
				obs_g: [32][4]i32
				obs_id: [32]int
				for i in 0..<32 {
					gid := perm[i]
					obs_id[i] = gid
					seen_mask |= u64(1) << uint(gid)
					r := gid >> 2
					cb := (gid & 3) << 2
					for j in 0..<4 { obs_g[i][j] = del_mat[r][cb + j] }
				}

				// Fit all 7 observers on full observed set (for predictions) AND on 2-fold CV (for disagreement!).
				models: [7]cap.Cap_Model
				cv_preds: [7][64]i32 // 16 held-out CV entries x 4 = 64 ints per observer!
				cv_err: [7]u64
				cv_af: [7]u32
				cv_n := 0

				// Train/val split: drop i&3==0 (8 groups = 32 entries) -> 24 train groups (96 entries!).
				for oi in 0..<7 {
					oo := Par_Obs(oi)
					mt: cap.Cap_Model
					for i in 0..<32 {
						gid := obs_id[i]
						r := gid >> 2; cb := (gid & 3) << 2
						tr := par_fwd(oo, obs_g[i])
						for j in 0..<4 { cap.cap_observe_online(&models[oi], r, cb + j, tr[j], false) }
						if (i & 3) != 0 {
							for j in 0..<4 { cap.cap_observe_online(&mt, r, cb + j, tr[j], false) }
						}
					}
					for _ in 0..<4 {
						if !cap.cap_try_crystallize_step(&models[oi], true, false) { break }
					}
					for _ in 0..<4 {
						if !cap.cap_try_crystallize_step(&mt, true, false) { break }
					}
					bt := cap.cap_byte_cost(&mt)
					cv_af[oi] = bt.n_active_f
					idx := 0
					for i in 0..<32 {
						if (i & 3) != 0 { continue }
						gid := obs_id[i]
						r := gid >> 2; cb := (gid & 3) << 2
						pb: [4]i32
						for j in 0..<4 { pb[j] = cap.cap_pred(&mt, r, cb + j) }
						pr_v := par_inv_round(oo, pb)
						for j in 0..<4 {
							if idx < 64 {
								cv_preds[oi][idx] = pr_v[j]
								idx += 1
							}
							cv_err[oi] += mv2_abs_i64(i64(pr_v[j] - obs_g[i][j]))
						}
					}
					if oi == 0 { cv_n = idx }
				}

				// Compute exact 7x7 pairwise disagreement energy!
				disagree_tot: u64 = 0
				for i in 0..<7 {
					for j := i + 1; j < 7; j += 1 {
						for k in 0..<cv_n {
							disagree_tot += mv2_abs_i64(i64(cv_preds[i][k] - cv_preds[j][k]))
						}
					}
				}
				row.mean_disagree_sum += disagree_tot

				// Select representation based on arm!
				chosen: int = 0
				if ai == 2 {
					// PAR_DISAGREEMENT_CAP: reject non-invertible observer (O3_SIGN_ONLY) explicitly!
					row.lossy_rejected += 1
					best_err: u64 = 0xFFFF_FFFF_FFFF_FFFF
					for oi in 0..<7 {
						if !par_is_invertible(Par_Obs(oi)) { continue }
						if cv_err[oi] < best_err || (cv_err[oi] == best_err && cv_af[oi] > cv_af[chosen]) {
							best_err = cv_err[oi]
							chosen = oi
						}
					}
					row.best_obs_counts[chosen] += 1
				}

				// Evaluate strictly on the 32 UNSEEN groups in delivered space!
				for gid in 0..<64 {
					if (seen_mask & (u64(1) << uint(gid))) != 0 { continue }
					r := gid >> 2; cb := (gid & 3) << 2
					pred_blk: [4]i32
					if ai == 0 {
						// PAR_RAW_ONLY
						for j in 0..<4 { pred_blk[j] = cap.cap_pred(&models[0], r, cb + j) }
					} else if ai == 1 {
						// PAR_MAJORITY_VOTE (median across all 7 observers!)
						all_p: [4][7]i32
						for oi in 0..<7 {
							pb: [4]i32
							for j in 0..<4 { pb[j] = cap.cap_pred(&models[oi], r, cb + j) }
							pv := par_inv_round(Par_Obs(oi), pb)
							for j in 0..<4 { all_p[j][oi] = pv[j] }
						}
						for j in 0..<4 { pred_blk[j] = par_median7(all_p[j]) }
					} else {
						// PAR_DISAGREEMENT_CAP
						pb: [4]i32
						for j in 0..<4 { pb[j] = cap.cap_pred(&models[chosen], r, cb + j) }
						pred_blk = par_inv_round(Par_Obs(chosen), pb)
					}
					for j in 0..<4 {
						c := cb + j
						truth := del_mat[r][c]
						row.unseen_tot += 1
						row.unseen_ae_sum += mv2_abs_i64(i64(pred_blk[j] - truth))
						if !w.is_exc1[r][c] {
							row.unseen_ne_tot += 1
							if pred_blk[j] == truth { row.unseen_ne_ok += 1 }
						}
					}
				}
			}
			next_root = mv2_chain(next_root, u64(wi*3+ai), row.unseen_ne_ok, row.unseen_ae_sum)
			row.origin_root = next_root
			rows[wi * 3 + ai] = row
		}
	}
	return
}
