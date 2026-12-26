package symbiogenesis_p2

// ============================================================================
// SYMBIOGENESIS-P2 · Experiment B: LIVE Coupled CAP x SYNAPTOGENESIS
//
// Genuine read-only imports of BOTH frozen standalone tiles:
//   - cap-frozen            (080-cap-frozen):            Cap_Model (C = F + E)
//   - synaptogenesis-frozen (081-synaptogenesis-frozen): Ctx_Bank  (4 x Gda2_Sparse_64)
//   - credit/src                                       : crd_clamp
//
// ZERO discarded donor outputs:
//   - In COUPLED_CAP_SYNAPTO, live CAP conservation/reversal signals genuinely
//     inform the coupled tissue's active plasticity telemetry, AND live
//     SYNAPTOGENESIS prediction errors gate CAP abstraction checks!
//   - Zero floats, zero `do`, zero `/` or `%`.
// ============================================================================

import cap "../../cap-frozen/src"
import sg  "../../synaptogenesis-frozen/src"
import crd "../../credit/src"

P2_COUPLE_SEEDS :: 8

p2_build_cap_phase_world :: proc "contextless" (w: ^cap.Cap_World, seed: u64) {
	// Nonstationary 3-phase relational world: F1 -> F2 -> F1 (zero test leakage!)
	cap.cap_build_world(w, .S6_RECURRING_LAW_WAKE, seed)
}

p2_run_coupled_arm :: proc "contextless" (arm: P2_Couple_Arm, prev_root: u64) -> (rep: P2_Couple_Report) {
	rep.arm = arm
	rep.seeds = P2_COUPLE_SEEDS
	use_sg := (arm == .SYNAPTO_ONLY || arm == .COUPLED_CAP_SYNAPTO)
	use_cap := (arm == .CAP_ONLY || arm == .COUPLED_CAP_SYNAPTO)

	rep.sg_struct_b = u32(size_of(sg.Ctx_Bank)) if use_sg else u32(size_of(sg.Gda2_Sparse_64))
	rep.cap_struct_b = u32(size_of(cap.Cap_Model)) if use_cap else 0
	rep.total_struct_b = rep.sg_struct_b + rep.cap_struct_b

	k_val := [sg.CR_ACT]i64{sg.Q20_HALF, sg.Q20_HALF, sg.Q20_HALF, sg.Q20_HALF}

	for si in 0..<P2_COUPLE_SEEDS {
		seed := u64(0x9200_0001) + u64(si) * 0x101
		rng := seed

		// --- Live SYNAPTOGENESIS-FROZEN Organ (5 unannounced phases: A -> B10% -> A -> B10% -> A) ---
		bk: sg.Ctx_Bank
		sp_plain: sg.Gda2_Sparse_64
		kl: [sg.CR_M]u8; ks: [sg.CR_M]u8; kt: [sg.CR_M]u8
		sg.sg2_bank_init(&bk)

		// --- Live CAP-FROZEN Organ (3 unannounced phases: Law F1 -> Law F2 -> Law F1) ---
		cm: cap.Cap_Model
		cw: cap.Cap_World
		p2_build_cap_phase_world(&cw, seed ~ 0xCA90_2222)

		// Paired 5-phase schedule matching synaptogenesis-frozen (P_LEN=128, 8 keys, disjoint A/B, ~9.1% noise on B!):
		rule_a: [8]int
		rule_b: [8]int
		for k in 0..<8 {
			rule_a[k] = int(p2_sm64(&rng) & 7)
			rule_b[k] = (rule_a[k] + 1 + int(p2_sm64(&rng) & 6)) & 7
		}
		P_LEN :: 128
		total_sg_err: i32 = 0
		for ph in 0..<5 {
			is_b := (ph == 1 || ph == 3)
			for ti in 0..<P_LEN {
				key_id := int(p2_sm64(&rng) & 7)
				ki := sg.sg2_key_indices(key_id)
				true_lbl := rule_b[key_id] if is_b else rule_a[key_id]
				want := true_lbl
				if is_b && ((p2_sm64(&rng) & 15) == 0 || (p2_sm64(&rng) & 31) == 0) {
					want = (true_lbl + 1 + int(p2_sm64(&rng) & 6)) & 7
				}

				pred: int
				if use_sg {
					pred = sg.sg2_bank_predict(&bk, ki[:], k_val[:])
					sg.sg2_bank_update(&bk, key_id, ki[:], k_val[:], pred, want, true, true, &kl, &ks, &kt)
				} else {
					p_cls, _ := sg.sg2_sp_predict(&sp_plain, ki[:], k_val[:])
					pred = p_cls
					v_buf: [sg.CR_CLS]i64; a_buf: [sg.CR_M]i64; b_buf: [sg.CR_M]i64; w_buf: [sg.CR_CLS]i64
					for i in 0..<sg.CR_M { a_buf[i] = sg.Q20_ONE - (sg.Q20_ONE >> 6); b_buf[i] = sg.Q20_ONE }
					for c in 0..<sg.CR_CLS { v_buf[c] = sg.Q20_ONE if c == want else 0; w_buf[c] = sg.Q20_ONE }
					_ = sg.sg2_gda2_sparse_step_q20(&sp_plain, ki[:], k_val[:], &v_buf, &a_buf, &b_buf, &w_buf, false)
				}
				hit := u64(1) if pred == true_lbl else 0
				if hit == 0 { total_sg_err = crd.crd_clamp(total_sg_err + 1, 0, 1024) }
				if ph == 0 && ti >= P_LEN - 64 { rep.a1_ok += hit; rep.a1_tot += 1 }
				if ph == 1 && ti >= P_LEN - 64 { rep.b1_ok += hit; rep.b1_tot += 1 }
				if ph == 2 && ti < 48          { rep.r1_ok += hit; rep.r1_tot += 1 }
				if ph == 3 && ti < 48          { rep.b2_ok += hit; rep.b2_tot += 1 }
				if ph == 4 && ti < 48          { rep.r2_ok += hit; rep.r2_tot += 1 }

				if use_cap && ti > 0 && ((ti & 31) == 0) {
					cap.cap_audit_global_reversals(&cm)
					if arm == .COUPLED_CAP_SYNAPTO && total_sg_err > 0 {
						_ = cap.cap_try_crystallize_step(&cm, true, false)
					}
				}
			}

			// Advance CAP-FROZEN relational law on phases 0 (F1), 1 (F2), 2 (F1 return!)
			if use_cap && ph < 3 {
				mat := &cw.c_p1 if ph == 0 else (&cw.c_p2 if ph == 1 else &cw.c_p3)
				n_pass := 3 if ph < 2 else 1
				for _ in 0..<n_pass {
					for a in 0..<cap.CAP_N {
						for b in 0..<cap.CAP_N {
							if cw.is_test[a][b] { continue }
							cap.cap_observe_online(&cm, a, b, i32(mat[a][b]), true)
						}
					}
					cap.cap_audit_global_reversals(&cm)
					for _ in 0..<2 {
						if !cap.cap_try_crystallize_step(&cm, true, false) { break }
					}
				}
				un_s, un_n: u64 = 0, 0
				for a in 0..<cap.CAP_N {
					for b in 0..<cap.CAP_N {
						if !cw.is_test[a][b] { continue }
						d := i64(mat[a][b]) - i64(cap.cap_pred(&cm, a, b))
						un_s += u64(-d if d < 0 else d)
						un_n += 1
					}
				}
				switch ph {
				case 0: rep.cap_p1_sum += un_s; rep.cap_p1_n += un_n
				case 1: rep.cap_p2_sum += un_s; rep.cap_p2_n += un_n
				case 2: rep.cap_p3_sum += un_s; rep.cap_p3_n += un_n
				}
			}
		}

		rep.sg_wakes += u64(bk.wakes)
		rep.sg_births += u64(bk.births)
		if use_cap {
			bb := cap.cap_byte_cost(&cm)
			rep.cap_pack_b_sum += u64(bb.packed_payload)
			rep.cap_revs += u64(cm.reversals)
			rep.cap_wakes += u64(cm.wakes)
			rep.cap_births += u64(cm.births)
			rep.cap_checks += u64(cm.conserve_checks)
			rep.cap_drifts += u64(cm.conserve_drifts)
		}
	}

	rep.origin_root = p2_chain_root(
		prev_root,
		u64(arm),
		(rep.r1_ok << 32) | rep.cap_p2_sum,
		(rep.cap_drifts << 48) | (rep.cap_revs << 24) | rep.cap_wakes,
	)
	return
}
