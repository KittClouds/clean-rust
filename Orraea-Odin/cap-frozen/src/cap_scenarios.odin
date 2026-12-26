package cap_frozen

// ============================================================================
// CAP-FROZEN (Conservative Abstraction Plasticity) · Distilled 6-Scenario Paired-Seed Crucible
//
// EVERY arm receives the EXACT same RNG seed and EXACT same stream order!
// Reports aggregate telemetry across ALL 16 seeds (zero seed-0-only metrics!).
//
// Scenarios:
//   S1_SHARED_LAW_EXC       : rank-2 law (+/-4, +/-1) + 8 +/-9 exc, 25% held-out
//   S2_PURE_NOISE_REFUSE    : uniform random {-4..+4}, 25% held-out (must refuse!)
//   S3_OVERLAPPING_RANK3    : rank-2 full (+/-2,+/-1) + 8x8 partial block (+/-3) + 6 exc
//   S4_MIGRATING_EXCEPTIONS : rank-2 law stays, 8 exceptions move in Phase 2
//   S5_FACTOR_CHANGE_REV    : u1*v1^T flips to u2*v2^T in Phase 2 (tests reversal!)
//   S6_RECURRING_LAW_WAKE   : Law F1 -> Law F2 -> Return to Law F1 (tests shelter wake!)
// ============================================================================

Cap_World :: struct {
	c_p1:    [CAP_N][CAP_N]i16,
	c_p2:    [CAP_N][CAP_N]i16,
	c_p3:    [CAP_N][CAP_N]i16,
	is_exc1: [CAP_N][CAP_N]bool,
	is_exc2: [CAP_N][CAP_N]bool,
	is_test: [CAP_N][CAP_N]bool,
	n_phases: int,
}

cap_rand_sign :: #force_inline proc "contextless" (rng: ^u64) -> i16 {
	return 1 if (cap_sm64(rng) & 1) == 0 else -1
}

cap_place_exc :: proc "contextless" (
	mat: ^[CAP_N][CAP_N]i16,
	mask: ^[CAP_N][CAP_N]bool,
	rng: ^u64,
	count: int,
	mag: i16,
) {
	placed := 0
	for placed < count {
		a := int(cap_sm64(rng) & (CAP_N - 1))
		b := int(cap_sm64(rng) & (CAP_N - 1))
		if mask[a][b] { continue }
		mask[a][b] = true
		mat[a][b] += mag * cap_rand_sign(rng)
		placed += 1
	}
}

cap_build_world :: proc "contextless" (w: ^Cap_World, sc: Cap_Scenario, seed: u64) {
	w^ = {}
	rng := seed
	w.n_phases = 1

	u0, v0, u1, v1, u2, v2: [CAP_N]i16
	for i in 0..<CAP_N {
		u0[i] = cap_rand_sign(&rng)
		v0[i] = cap_rand_sign(&rng)
		u1[i] = cap_rand_sign(&rng)
		v1[i] = cap_rand_sign(&rng)
		u2[i] = cap_rand_sign(&rng)
		v2[i] = cap_rand_sign(&rng)
	}

	switch sc {
	case .S1_SHARED_LAW_EXC:
		for a in 0..<CAP_N {
			for b in 0..<CAP_N {
				w.c_p1[a][b] = 4 * u0[a] * v0[b] + 1 * u1[a] * v1[b]
			}
		}
		cap_place_exc(&w.c_p1, &w.is_exc1, &rng, 8, 9)
		for a in 0..<CAP_N {
			for b in 0..<CAP_N {
				if !w.is_exc1[a][b] && (cap_sm64(&rng) & 3) == 0 {
					w.is_test[a][b] = true
				}
			}
		}

	case .S2_PURE_NOISE_REFUSE:
		// Pure uniform integer noise in {-4..+4} (rejection sampling avoids `/` and `%`!)
		for a in 0..<CAP_N {
			for b in 0..<CAP_N {
				val: i16 = 0
				for {
					r := cap_sm64(&rng) & 0xF // 0..15
					if r < 9 {
						val = i16(r) - 4 // -4..+4 uniform
						break
					}
				}
				w.c_p1[a][b] = val
				if (cap_sm64(&rng) & 3) == 0 { w.is_test[a][b] = true }
			}
		}

	case .S3_OVERLAPPING_RANK3:
		// Full (+/-2) + Full (+/-1) + Partial 8x8 block [0..7]x[4..11] (+/-3) + 6 exceptions
		for a in 0..<CAP_N {
			for b in 0..<CAP_N {
				s := 2 * u0[a] * v0[b] + 1 * u1[a] * v1[b]
				if a < 8 && b >= 4 && b < 12 {
					s += 3 * u2[a] * v2[b]
				}
				w.c_p1[a][b] = s
			}
		}
		cap_place_exc(&w.c_p1, &w.is_exc1, &rng, 6, 9)
		for a in 0..<CAP_N {
			for b in 0..<CAP_N {
				if !w.is_exc1[a][b] && (cap_sm64(&rng) & 3) == 0 {
					w.is_test[a][b] = true
				}
			}
		}

	case .S4_MIGRATING_EXCEPTIONS:
		w.n_phases = 2
		for a in 0..<CAP_N {
			for b in 0..<CAP_N {
				base := 4 * u0[a] * v0[b] + 1 * u1[a] * v1[b]
				w.c_p1[a][b] = base
				w.c_p2[a][b] = base
			}
		}
		cap_place_exc(&w.c_p1, &w.is_exc1, &rng, 8, 9)
		cap_place_exc(&w.c_p2, &w.is_exc2, &rng, 8, 9)
		for a in 0..<CAP_N {
			for b in 0..<CAP_N {
				if !w.is_exc1[a][b] && !w.is_exc2[a][b] && (cap_sm64(&rng) & 3) == 0 {
					w.is_test[a][b] = true
				}
			}
		}

	case .S5_FACTOR_CHANGE_REV:
		// Phase 1: 4*u0*v0 + 2*u1*v1; Phase 2: 4*u0*v0 + 2*u2*v2 (second factor changes!)
		w.n_phases = 2
		for a in 0..<CAP_N {
			for b in 0..<CAP_N {
				w.c_p1[a][b] = 4 * u0[a] * v0[b] + 2 * u1[a] * v1[b]
				w.c_p2[a][b] = 4 * u0[a] * v0[b] + 2 * u2[a] * v2[b]
			}
		}
		for a in 0..<CAP_N {
			for b in 0..<CAP_N {
				if (cap_sm64(&rng) & 3) == 0 { w.is_test[a][b] = true }
			}
		}

	case .S6_RECURRING_LAW_WAKE:
		// Phase 1: F1 (4*u0*v0 + 2*u1*v1), Phase 2: F2 (4*u2*v2 + 2*u0*v1), Phase 3: F1 returns!
		w.n_phases = 3
		for a in 0..<CAP_N {
			for b in 0..<CAP_N {
				f1 := 4 * u0[a] * v0[b] + 2 * u1[a] * v1[b]
				f2 := 4 * u2[a] * v2[b] + 2 * u0[a] * v1[b]
				w.c_p1[a][b] = f1
				w.c_p2[a][b] = f2
				w.c_p3[a][b] = f1
			}
		}
		for a in 0..<CAP_N {
			for b in 0..<CAP_N {
				if (cap_sm64(&rng) & 3) == 0 { w.is_test[a][b] = true }
			}
		}
	}
}

cap_eval_matrix :: proc "contextless" (
	m: ^Cap_Model,
	jlr: ^Cap_Joint_LR,
	is_jlr: bool,
	target: ^[CAP_N][CAP_N]i16,
	exc_mask: ^[CAP_N][CAP_N]bool,
	is_test: ^[CAP_N][CAP_N]bool,
) -> (tr_s, tr_n, un_s, un_n, ex_s, ex_n: u64) {
	for a in 0..<CAP_N {
		for b in 0..<CAP_N {
			p := cap_jlr_pred(jlr, &m.e, a, b) if is_jlr else cap_pred(m, a, b)
			ad := u64(cap_abs_i64(i64(target[a][b]) - i64(p)))
			if is_test[a][b] {
				un_s += ad; un_n += 1
			} else if exc_mask[a][b] {
				ex_s += ad; ex_n += 1
			} else {
				tr_s += ad; tr_n += 1
			}
		}
	}
	return
}

cap_run_one_phase_stream :: proc "contextless" (
	m: ^Cap_Model,
	jlr: ^Cap_Joint_LR,
	arm: Cap_Arm,
	target: ^[CAP_N][CAP_N]i16,
	is_test: ^[CAP_N][CAP_N]bool,
	order_seed: u64,
	n_passes: int,
	allow_partial_mask: bool,
) {
	// Build shuffled index array of observed pairs (strictly identical per seed across ALL arms!).
	pairs: [CAP_MAX_E]u8
	np := 0
	for a in 0..<CAP_N {
		for b in 0..<CAP_N {
			if !is_test[a][b] {
				pairs[np] = u8((a << 4) | b)
				np += 1
			}
		}
	}
	rng := order_seed
	// Fisher-Yates without `/` or `%`: random swap via rejection mask.
	for i := np - 1; i > 0; i -= 1 {
		j := 0
		for {
			r := int(cap_sm64(&rng) & 0xFF)
			if r <= i { j = r; break }
		}
		pairs[i], pairs[j] = pairs[j], pairs[i]
	}

	is_jlr := arm == .JOINT_LR_SPARSE
	allow_rev := arm == .ONLINE_CAP_FULL
	allow_online_cryst := arm == .ONLINE_MDL_CRYST || arm == .ONLINE_CAP_FULL

	for pass in 0..<n_passes {
		for k in 0..<np {
			key := int(pairs[k])
			a := key >> 4
			b := key & 0xF
			y := i32(target[a][b])
			if is_jlr {
				// Let low-rank learn cleanly on passes 0..n_passes-2 (or all passes if n_passes==1,
				// then finish with residual E touch-up).
				cap_jlr_observe_online(jlr, &m.e, &m.omega, a, b, y, n_passes > 1 && pass == n_passes - 1)
			} else {
				cap_observe_online(m, a, b, y, allow_rev)
			}

			// Continual online crystallization trigger every 64 events (no batch-after-12 wait!)
			if allow_online_cryst && k > 0 && ((k & 63) == 0) {
				if allow_rev { cap_audit_global_reversals(m) }
				_ = cap_try_crystallize_step(m, allow_rev, allow_partial_mask)
			}
		}
		// End-of-pass online abstraction consolidation
		if allow_online_cryst {
			if allow_rev { cap_audit_global_reversals(m) }
			for _ in 0..<2 {
				if !cap_try_crystallize_step(m, allow_rev, allow_partial_mask) { break }
			}
		}
	}

	if arm == .BATCH_L1_CRYST {
		for _ in 0..<3 {
			if !cap_try_crystallize_legacy_a002(m) { break }
		}
		// Legacy residual touch-up strictly on observed Omega (matches a002).
		for k in 0..<np {
			key := int(pairs[k])
			a := key >> 4
			b := key & 0xF
			err := i32(target[a][b]) - cap_pred(m, a, b)
			if err != 0 { _ = cap_e_add_checked(&m.e, a, b, err) }
		}
	}
}

cap_init_jlr :: proc "contextless" (jlr: ^Cap_Joint_LR, seed: u64) {
	rng := seed ~ 0xFACC_0003
	for r in 0..<CAP_JLR_RANK {
		for i in 0..<CAP_N {
			jlr.dq[r][i] = cap_rand_sign(&rng)
			jlr.dk[r][i] = cap_rand_sign(&rng)
		}
	}
}

cap_run_scenario_agg :: proc "contextless" (
	sc: Cap_Scenario,
	arm: Cap_Arm,
	prev_root: u64,
) -> (rep: Cap_Agg_Report) {
	rep.scenario = sc
	rep.arm = arm
	rep.seeds = CAP_SEEDS
	allow_partial := sc == .S3_OVERLAPPING_RANK3
	is_jlr := arm == .JOINT_LR_SPARSE

	for si in 0..<CAP_SEEDS {
		// IDENTICAL seed across ALL 5 arms (fixes Great Debate X red-marker #2!).
		seed := u64(0xCA90_0000) + u64(sc) * 0x10000 + u64(si) * 0x101 + 1
		w: Cap_World
		cap_build_world(&w, sc, seed)

		m: Cap_Model
		jlr: Cap_Joint_LR
		if is_jlr { cap_init_jlr(&jlr, seed) }

		// Phase 1
		cap_run_one_phase_stream(&m, &jlr, arm, &w.c_p1, &w.is_test, seed ~ 0x1111, 4, allow_partial)
		tr1, trn1, un1, unn1, ex1, exn1 := cap_eval_matrix(&m, &jlr, is_jlr, &w.c_p1, &w.is_exc1, &w.is_test)
		rep.p1_un_sum += un1; rep.p1_un_n += unn1

		if w.n_phases == 1 {
			rep.tr_sum += tr1; rep.tr_n += trn1
			rep.un_sum += un1; rep.un_n += unn1
			rep.ex_sum += ex1; rep.ex_n += exn1
		} else if w.n_phases == 2 {
			// Phase 2 (S4 migrating exceptions OR S5 factor change!)
			cap_run_one_phase_stream(&m, &jlr, arm, &w.c_p2, &w.is_test, seed ~ 0x2222, 3, allow_partial)
			exc2 := &w.is_exc2 if sc == .S4_MIGRATING_EXCEPTIONS else &w.is_exc1
			tr2, trn2, un2, unn2, ex2, exn2 := cap_eval_matrix(&m, &jlr, is_jlr, &w.c_p2, exc2, &w.is_test)
			rep.p2_un_sum += un2; rep.p2_un_n += unn2
			rep.tr_sum += tr2; rep.tr_n += trn2
			rep.un_sum += un2; rep.un_n += unn2
			rep.ex_sum += ex2; rep.ex_n += exn2
		} else {
			// Phase 2 -> Phase 3 (S6 recurring law wake: F1 -> F2 -> F1!)
			cap_run_one_phase_stream(&m, &jlr, arm, &w.c_p2, &w.is_test, seed ~ 0x2222, 3, allow_partial)
			_, _, un2, unn2, _, _ := cap_eval_matrix(&m, &jlr, is_jlr, &w.c_p2, &w.is_exc1, &w.is_test)
			rep.p2_un_sum += un2; rep.p2_un_n += unn2

			// Shorter Phase 3 (1 pass!) highlights fast awakening vs rediscovery!
			cap_run_one_phase_stream(&m, &jlr, arm, &w.c_p3, &w.is_test, seed ~ 0x3333, 1, allow_partial)
			tr3, trn3, un3, unn3, ex3, exn3 := cap_eval_matrix(&m, &jlr, is_jlr, &w.c_p3, &w.is_exc1, &w.is_test)
			rep.p3_un_sum += un3; rep.p3_un_n += unn3
			rep.tr_sum += tr3; rep.tr_n += trn3
			rep.un_sum += un3; rep.un_n += unn3
			rep.ex_sum += ex3; rep.ex_n += exn3
		}

		// Honest physical byte accounting (ALL arms include E + Omega + factors/JLR!)
		bb := cap_byte_cost(&m)
		if is_jlr {
			packed_jlr := u32(size_of(Cap_Joint_LR)) + bb.n_e * CAP_ENT_PACK_B + CAP_OMG_PACK_B
			rep.packed_b_sum += u64(packed_jlr)
			rep.resident_b_sum += u64(packed_jlr + 4)
			rep.struct_b = u32(size_of(Cap_Joint_LR) + size_of(Cap_Sparse_E) + size_of(Cap_Omega))
		} else {
			rep.packed_b_sum += u64(bb.packed_payload)
			rep.resident_b_sum += u64(bb.active_res)
			rep.struct_b = bb.total_struct
		}
		rep.n_e_sum += u64(bb.n_e)
		rep.active_f_sum += u64(bb.n_active_f)
		rep.sheltered_f_sum += u64(bb.n_sheltered_f)
		rep.births_sum += u64(m.births)
		rep.reversals_sum += u64(m.reversals)
		rep.wakes_sum += u64(m.wakes)
		rep.refused_sum += u64(m.refused)
		rep.checks_sum += u64(m.conserve_checks)
		rep.drifts_sum += u64(m.conserve_drifts)
	}

	root := cap_chain_root(
		prev_root,
		(u64(sc) << 8) | u64(arm),
		rep.un_sum ~ (rep.packed_b_sum << 16),
		rep.reversals_sum ~ (rep.wakes_sum << 16) ~ (rep.births_sum << 32) ~ (rep.drifts_sum << 48),
	)
	rep.receipt = Cap_Receipt_64{
		magic_ver    = CAP_MAGIC_VERSION,
		scenario_id  = u8(sc),
		arm_id       = u8(arm),
		active_f     = u8(rep.active_f_sum >> 4),
		sheltered_f  = u8(rep.sheltered_f_sum >> 4),
		n_e          = u32(rep.n_e_sum >> 4),
		packed_bytes = u32(rep.packed_b_sum >> 4),
		unseen_sum   = rep.un_sum,
		train_sum    = rep.tr_sum,
		exc_sum      = rep.ex_sum,
		drifts       = u32(rep.drifts_sum),
		reversals    = u32(rep.reversals_sum),
		wakes        = u32(rep.wakes_sum),
		births       = u32(rep.births_sum),
		origin_root  = root,
	}
	return
}
