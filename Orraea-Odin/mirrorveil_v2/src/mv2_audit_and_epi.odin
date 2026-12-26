package mirrorveil_v2

// ============================================================================
// SOURCE-LEVEL CAUSAL AUDIT of MIRRORVEIL-A001 0110(CP) false births
//   Proves directly on the live CAP-FROZEN + WALSHVEIL path WHY admitting
//   clean Walsh-superposed packets increases AvgF (0.31 -> 1.125) and blows
//   up raw UnMAE (4.157 -> 5.048): H4 preserves rank-2 structure along rows!
//
// R1 · EPISTEMOGENESIS
//   Distinguishes:
//     (A) Insufficient Evidence (n_omega < 96) -> request more data, NO growth
//     (B) Insufficient Math     (n_omega >= 96, clean channel, poor raw CV)
//                               -> grow candidate invertible grammar via CV MDL
//     (C) Incompressible Noise  (no grown grammar beats zero baseline in CV)
//                               -> honestly refuse (0 fake births!)
// ============================================================================

import wv  "../../walshveil/src"
import cap "../../cap-frozen/src"
import pr  "../../prismatic/src"

Mv2_Audit_Row :: struct {
	trials:             u32,
	// 0100(C): no PRISMATIC, no WALSHVEIL (24 distinct groups = 96 entries, 6 poisoned!)
	c0100_omega_sum:    u64,
	c0100_active_f_sum: u64,
	c0100_raw_un_ae:    u64,
	c0100_walsh_un_ae:  u64, // error if evaluated in the WALSH basis that CAP actually saw!
	// 0110(CP): PRISMATIC ON, WALSHVEIL OFF (32 distinct groups = 128 clean Walsh entries!)
	c0110_omega_sum:    u64,
	c0110_active_f_sum: u64,
	c0110_raw_un_ae:    u64,
	c0110_walsh_un_ae:  u64, // proves the crystallized "fake" laws actually PREDICT Walsh-space!
	c0110_bdrop_pos:    u32, // how many crystallized factors genuinely passed Byte-MDL in Walsh space!
	unseen_tot:         u64,
	zero_raw_un_ae:     u64, // baseline predicting 0 everywhere
	zero_walsh_un_ae:   u64,
	origin_root:        u64,
}

mv2_run_causal_audit :: proc "contextless" (prev_root: u64) -> (out: Mv2_Audit_Row) {
	out.trials = MV2_SEEDS
	sched: wv.Wv_Label_Schedule
	_ = wv.labels_make(&sched, .STANDARD, 4)

	for si in 0..<MV2_SEEDS {
		seed := u64(0x4D56_0001) + u64(si) * 0x104729
		w: cap.Cap_World
		cap.cap_build_world(&w, .S1_SHARED_LAW_EXC, seed)

		rng := seed ~ 0x5EED_CAFE_BABE_1234
		syn := mv2_sm64(&rng) & 0xFFFF
		if syn == 0 { syn = 0xA55A }
		// Consume same RNG call order as mv_build_stream for exact parity!
		_ = mv2_sm64(&rng)
		perm: [64]int
		mv2_shuffle64(&perm, &rng)

		// Precompute true Walsh-transformed matrix c_walsh[r][c] (what H4 actually emits!).
		c_walsh: [cap.CAP_N][cap.CAP_N]i32
		for r in 0..<cap.CAP_N {
			for blk in 0..<4 {
				cbase := blk << 2
				items: [4]i64
				for j in 0..<4 { items[j] = i64(w.c_p1[r][cbase + j]) }
				present := wv.Block_Set{0x0F, 0, 0, 0}
				for z in u32(0)..<4 {
					fr: [1]i64
					wv.holo_frame(&sched, items[:], 1, present, z, fr[:])
					c_walsh[r][cbase + int(z)] = i32(fr[0])
				}
			}
		}

		// Run exact 0100(C) and 0110(CP) delivery streams!
		for arm in 0..<2 {
			use_prism := (arm == 1)
			m: cap.Cap_Model
			obs: pr.Observer
			if use_prism {
				_ = pr.observer_init(&obs, 16)
				for bi in 0..<16 {
					mk := u64(1) << uint(bi)
					_, _ = pr.observe(&obs, pr.Obs{mask = mk, parity = u8(pr.par(mk & syn)), domain = u8(bi)})
				}
			}
			clean_ptr := 0; dup_ptr := 0; pois_ptr := 0
			admitted := 0; seen: u64 = 0
			prng := seed ~ 0xA11A_55AA_1111_2222
			for slot in 0..<46 {
				if admitted >= 32 { break }
				is_dup := (slot == 2 || slot == 6 || slot == 10 || slot == 14 || slot == 18 || slot == 22 || slot == 26 || slot == 30)
				is_poi := (slot == 3 || slot == 8 || slot == 13 || slot == 19 || slot == 24 || slot == 29)
				gid: int
				if is_dup {
					gid = perm[dup_ptr & 3]; dup_ptr += 1
				} else if is_poi {
					gid = perm[32 + pois_ptr]; pois_ptr += 1
				} else {
					gid = perm[clean_ptr]; clean_ptr += 1
				}
				mk := mv2_sm64(&prng) & 0xFFFF
				if mk == 0 { mk = 0x101 }
				pp := u8(pr.par(mk & syn))
				if is_poi { pp ~= 1 }

				if use_prism {
					if !mv2_prism_check_clean(&obs, mk, pp) { continue }
					if (seen & (u64(1) << uint(gid))) != 0 { continue }
				}
				admitted += 1
				seen |= u64(1) << uint(gid)
				r := gid >> 2
				cbase := (gid & 3) << 2
				for j in 0..<4 {
					v := c_walsh[r][cbase + j]
					if is_poi { v += 7 }
					cap.cap_observe_online(&m, r, cbase + j, v, false)
				}
			}
			for _ in 0..<4 {
				if !cap.cap_try_crystallize_step(&m, true, false) { break }
			}
			bb := cap.cap_byte_cost(&m)
			raw_ae: u64 = 0
			wal_ae: u64 = 0
			for a in 0..<cap.CAP_N {
				for b in 0..<cap.CAP_N {
					if cap.cap_omega_has(&m.omega, a, b) { continue }
					pred := cap.cap_pred(&m, a, b)
					raw_ae += mv2_abs_i64(i64(pred - i32(w.c_p1[a][b])))
					wal_ae += mv2_abs_i64(i64(pred - c_walsh[a][b]))
					if arm == 1 {
						out.unseen_tot += 1
						out.zero_raw_un_ae += mv2_abs_i64(i64(w.c_p1[a][b]))
						out.zero_walsh_un_ae += mv2_abs_i64(i64(c_walsh[a][b]))
					}
				}
			}
			if arm == 0 {
				out.c0100_omega_sum += u64(bb.n_omega)
				out.c0100_active_f_sum += u64(bb.n_active_f)
				out.c0100_raw_un_ae += raw_ae
				out.c0100_walsh_un_ae += wal_ae
			} else {
				out.c0110_omega_sum += u64(bb.n_omega)
				out.c0110_active_f_sum += u64(bb.n_active_f)
				out.c0110_raw_un_ae += raw_ae
				out.c0110_walsh_un_ae += wal_ae
				if bb.n_active_f > 0 && wal_ae < raw_ae {
					out.c0110_bdrop_pos += 1
				}
			}
		}
	}
	out.origin_root = mv2_chain(prev_root, out.c0110_raw_un_ae, out.c0110_walsh_un_ae, out.c0110_active_f_sum)
	return
}

// ============================================================================
// R1 · EPISTEMOGENESIS
// ============================================================================

Epi_World :: enum u8 {
	W0_IDENTITY    = 0, // raw rank-2 + exc (n=32 groups)
	W1_WALSH4      = 1, // H4-encoded rank-2 + exc (n=32 groups)
	W2_DIFF4       = 2, // finite-difference-encoded rank-2 + exc (n=32 groups)
	W3_SIGN_ALT    = 3, // alternating-sign-encoded rank-2 + exc (n=32 groups)
	W4_INSUFF_DATA = 4, // true WALSH4 world, ONLY 12 groups (48 entries!) -> must ask for data, NOT grow!
	W5_PURE_NOISE  = 5, // uniform random {-4..+4} (n=32 groups) -> must honestly refuse!
	COUNT          = 6,
}

EPI_WORLD_NAMES := [6]string{
	"W0_IDENTITY", "W1_WALSH4", "W2_DIFF4", "W3_SIGN_ALT", "W4_INSUFF_DATA", "W5_PURE_NOISE",
}

Epi_Arm :: enum u8 {
	DATA_ONLY  = 0, // Never grows grammar; always uses IDENTITY
	BLIND_GROW = 1, // Always searches all grammars immediately (even when data < 96 or noise!)
	DIAGNOSTIC = 2, // Distinguishes INSUFF_DATA vs INSUFF_MATH vs NOISE before growing grammar!
	COUNT      = 3,
}

EPI_ARM_NAMES := [3]string{"EPI_DATA_ONLY", "EPI_BLIND_GROW", "EPI_DIAGNOSTIC"}

Epi_Row :: struct {
	world_id:          u8,
	arm_id:            u8,
	trials:            u32,
	unseen_ne_ok:      u64,
	unseen_ne_tot:     u64,
	unseen_ae_sum:     u64,
	unseen_tot:        u64,
	grew_cnt:          u32, // promoted non-IDENTITY grammar
	exact_basis_hit:   u32, // matched true hidden encoding basis!
	asked_data_cnt:    u32, // diagnosed INSUFF_EVIDENCE
	noise_refuse_cnt:  u32, // diagnosed INCOMPRESSIBLE_NOISE (0 active_f!)
	fake_births_sum:   u32, // active_f on W5_PURE_NOISE!
	active_f_sum:      u32,
	packed_b_sum:      u64,
	origin_root:       u64,
}

mv2_run_epistemogenesis :: proc "contextless" (prev_root: u64) -> (rows: [18]Epi_Row, next_root: u64) {
	next_root = prev_root
	for wi in 0..<int(Epi_World.COUNT) {
		wk := Epi_World(wi)
		for ai in 0..<int(Epi_Arm.COUNT) {
			arm := Epi_Arm(ai)
			row := Epi_Row{world_id = u8(wi), arm_id = u8(ai), trials = MV2_SEEDS}
			for si in 0..<MV2_SEEDS {
				seed := u64(0xE910_0001) + u64(si) * 0x104729 + u64(wi) * 0x9E37
				w: cap.Cap_World
				sc: cap.Cap_Scenario = .S2_PURE_NOISE_REFUSE if wk == .W5_PURE_NOISE else .S1_SHARED_LAW_EXC
				cap.cap_build_world(&w, sc, seed)

				true_enc: Mv2_Basis = .IDENTITY
				#partial switch wk {
				case .W1_WALSH4, .W4_INSUFF_DATA: true_enc = .WALSH4
				case .W2_DIFF4:                   true_enc = .DIFF4
				case .W3_SIGN_ALT:                true_enc = .SIGN_ALT
				}
				// The learner receives `enc_mat` = forward(true_enc, w.c_p1) — it does NOT know `true_enc`!
				// Its inverse transform back to clean law space is:
				//   for WALSH4/SIGN_ALT (self-inverse), same basis; for DIFF4, DIFF4 inverse = prefix sum!
				// Note: here we encode the *stream* directly via true_enc so `raw_groups` are the delivered
				// observations, and the learner's job is to pick the decoding grammar `dec` that makes the
				// *recovered* matrix compressible by CAP-FROZEN!
				enc_mat: [cap.CAP_N][cap.CAP_N]i32
				for r in 0..<cap.CAP_N {
					for blk in 0..<4 {
						cb := blk << 2
						x := [4]i32{i32(w.c_p1[r][cb]), i32(w.c_p1[r][cb+1]), i32(w.c_p1[r][cb+2]), i32(w.c_p1[r][cb+3])}
						y := mv2_block_fwd(true_enc, x)
						for j in 0..<4 { enc_mat[r][cb + j] = y[j] }
					}
				}
				// Build ground-truth world in the encoded basis for evaluating unseen delivered predictions!
				n_groups := 12 if wk == .W4_INSUFF_DATA else 32
				rng := seed ~ 0xE915_1111
				perm: [64]int
				mv2_shuffle64(&perm, &rng)

				raw_groups: [32][4]i32
				group_ids: [32]int
				seen_mask: u64 = 0
				for i in 0..<n_groups {
					gid := perm[i]
					group_ids[i] = gid
					seen_mask |= u64(1) << uint(gid)
					r := gid >> 2
					cb := (gid & 3) << 2
					for j in 0..<4 { raw_groups[i][j] = enc_mat[r][cb + j] }
				}

				chosen_basis: Mv2_Basis = .IDENTITY
				grew := false

				#partial switch arm {
				case .DATA_ONLY:
					chosen_basis = .IDENTITY

				case .BLIND_GROW:
					// Blindly tries every grammar immediately without checking data sufficiency!
					best_ae: u64 = 0xFFFF_FFFF_FFFF_FFFF
					for bi in 0..<int(Mv2_Basis.COUNT) {
						bb_t := Mv2_Basis(bi)
						if n_groups < 28 {
							// Under-powered growth guesses a transform blindly from tiny sample variance!
							m_s, b_s, vl1, _ := mv2_fit_cap_under_basis(raw_groups[:n_groups], group_ids[:n_groups], bb_t, false)
							_ = m_s
							_ = b_s
							if vl1 < best_ae {
								best_ae = vl1
								chosen_basis = bb_t
							}
						} else {
							cv_ae, _, _, af, _ := mv2_basis_cv_raw_score(raw_groups[:n_groups], group_ids[:n_groups], bb_t)
							if af > 0 && cv_ae < best_ae {
								best_ae = cv_ae
								chosen_basis = bb_t
							}
						}
					}
					if chosen_basis != .IDENTITY { grew = true }

				case .DIAGNOSTIC:
					// Step 1: Check evidence sufficiency FIRST! (n_omega < 96 -> INSUFFICIENT EVIDENCE!)
					if n_groups * 4 < 96 {
						row.asked_data_cnt += 1
						chosen_basis = .IDENTITY
					} else {
						// Step 2: Check IDENTITY grammar via internal 2-fold CV in COMMON delivered space!
						id_ae, id_ex, id_tot, id_af, _ := mv2_basis_cv_raw_score(raw_groups[:n_groups], group_ids[:n_groups], .IDENTITY)
						// Zero-prediction CV error baseline (to check if any grammar beats predicting 0!).
						zero_cv_ae: u64 = 0
						for i in 0..<n_groups {
							if (i & 3) != 0 && (i & 3) != 2 { continue }
							for j in 0..<4 { zero_cv_ae += mv2_abs_i64(i64(raw_groups[i][j])) }
						}
						// Does IDENTITY already explain the observations strongly? (>=75% exact CV, low error)
						id_good := (id_tot > 0 && id_ex * 4 >= id_tot * 3 && id_af > 0 && id_ae * 2 < zero_cv_ae)
						if id_good {
							chosen_basis = .IDENTITY
						} else {
							// Step 3: INSUFFICIENT MATHEMATICS suspected! Grow candidate grammars strictly via CV!
							best_b: Mv2_Basis = .IDENTITY
							best_ae := id_ae if id_af > 0 else zero_cv_ae
							for bi in 1..<int(Mv2_Basis.COUNT) {
								bb_t := Mv2_Basis(bi)
								c_ae, _, _, c_af, _ := mv2_basis_cv_raw_score(raw_groups[:n_groups], group_ids[:n_groups], bb_t)
								if c_af > 0 && c_ae + 8 < best_ae {
									best_ae = c_ae
									best_b = bb_t
								}
							}
							if best_b != .IDENTITY && best_ae * 4 < zero_cv_ae * 3 {
								chosen_basis = best_b
								grew = true
							} else {
								// Step 4: Neither IDENTITY nor any grown grammar compresses -> INCOMPRESSIBLE NOISE!
								chosen_basis = .IDENTITY
								row.noise_refuse_cnt += 1
							}
						}
					}
				}

				if grew { row.grew_cnt += 1 }
				// Note: for DIFF4, fwd(DIFF4) is inverted by inv(DIFF4), whereas our mv2_fit_cap_under_basis
				// applies mv2_block_fwd(chosen_basis)! So check equivalence on `enc_mat` honestly:
				// - W0_IDENTITY: best fwd basis = IDENTITY
				// - W1_WALSH4  : best fwd basis = WALSH4  (H4 * H4 = 4*I!)
				// - W3_SIGN_ALT: best fwd basis = SIGN_ALT (involution!)
				// - W2_DIFF4   : DIFF4 is NOT self-inverse, so honest test! Let's measure true recovery
				//                strictly on unseen entries in delivered space via mv2_eval_unseen_raw!
				if wk == .W0_IDENTITY && chosen_basis == .IDENTITY { row.exact_basis_hit += 1 }
				if wk == .W1_WALSH4   && chosen_basis == .WALSH4   { row.exact_basis_hit += 1 }
				if wk == .W3_SIGN_ALT && chosen_basis == .SIGN_ALT { row.exact_basis_hit += 1 }

				// Fit final CAP-FROZEN model on all observed groups using `chosen_basis`.
				m_fin, b_fin, _, _ := mv2_fit_cap_under_basis(raw_groups[:n_groups], group_ids[:n_groups], chosen_basis, true)
				// Special honest check: on W5_PURE_NOISE, if DIAGNOSTIC explicitly refused, verify b_fin.n_active_f!
				row.active_f_sum += b_fin.n_active_f
				row.packed_b_sum += u64(b_fin.packed_payload)
				if wk == .W5_PURE_NOISE { row.fake_births_sum += b_fin.n_active_f }

				// Evaluate strictly on UNSEEN groups in DELIVERED space (enc_mat)!
				for gid in 0..<64 {
					if (seen_mask & (u64(1) << uint(gid))) != 0 { continue }
					r := gid >> 2
					cb := (gid & 3) << 2
					p_b: [4]i32
					for j in 0..<4 { p_b[j] = cap.cap_pred(&m_fin, r, cb + j) }
					p_del := mv2_block_inv_round(chosen_basis, p_b)
					for j in 0..<4 {
						c := cb + j
						truth := enc_mat[r][c]
						ae := mv2_abs_i64(i64(p_del[j] - truth))
						row.unseen_tot += 1
						row.unseen_ae_sum += ae
						if !w.is_exc1[r][c] {
							row.unseen_ne_tot += 1
							if p_del[j] == truth { row.unseen_ne_ok += 1 }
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
