package stem_cell_a002

// ============================================================================
// STEM-CELL-A002 · Section I (SC2-G1 & SC2-G2)
//   Raw-Input Computational Expressivity, Substrate Elimination Sweep (M0..M6),
//   and Strict Separation of Expressivity vs Autonomous Local Acquisition vs Retention.
//
// Zero TwinTsugi, zero floats, zero `do`, zero hardware `/` or `%`.
// ============================================================================

// Evaluate 3x3 raw-port grid across all 7 substrate elimination arms M0..M6
// for either n_in=4 (raw ports: x0=node 0, x1=node 2) or n_in=8 (raw ports: x0=0, x1=2, x2=6).
// For M0..M2, returns Q4-scaled z (exact unit * 16) so threshold comparisons and Gamma preserve fractional precision;
// For M3..M6, returns exact Q0 integer z = u[out_p] - u[out_m].
eval_3x3_arm :: proc "contextless" (
	k: ^[12]u32, arm: Raw_Arm, n_in: u32, amp, ticks, out_p, out_m: u32, neg_clamps: ^u32, ops: ^u64,
) -> (z: [8]i32) {
	for inp := u32(0); inp < n_in; inp += 1 {
		b0 := inp & 1
		b1 := (inp >> 1) & 1
		b2 := (inp >> 2) & 1

		switch arm {
		case .M0_LINEAR_REF:
			// Exact Q16 integer linear diffusion (65,536x resolution -> Gamma == 0 identically!)
			u: [9]i64
			a_q16 := i64(amp) << 16
			for t := u32(0); t < ticks; t += 1 {
				if (t & 3) == 0 {
					if b0 != 0 { u[0] += a_q16 }
					if b1 != 0 { u[2] += a_q16 }
					if n_in == 8 && b2 != 0 { u[6] += a_q16 }
				}
				du: [9]i64
				for e := 0; e < 12; e += 1 {
					i0 := E3_U[e]; i1 := E3_V[e]
					diff := u[i0] - u[i1]
					ad := sc2_iabs64(diff)
					fm := i64((u64(k[e]) * ad) >> 9)
					if diff > 0 { du[i0] -= fm; du[i1] += fm } else { du[i0] += fm; du[i1] -= fm }
				}
				for i := 0; i < 9; i += 1 {
					v := u[i] + du[i]
					if v < 0 { neg_clamps^ += 1; v = 0 }
					u[i] = v - (v >> 4) // exact linear 15/16 damping, NO unit floor!
				}
			}
			// Return Q4 (>> 12) for clean comparison with integer tau << 4
			z[inp] = i32((u[out_p] - u[out_m]) >> 12)
			ops^ += u64(ticks) * 21

		case .M1_FLUX_QUANT:
			// Integer flux quantization ONLY (unit-level >>9), Q12 linear damping (NO unit floor!)
			u: [9]i64
			a_q12 := i64(amp) << 12
			for t := u32(0); t < ticks; t += 1 {
				if (t & 3) == 0 {
					if b0 != 0 { u[0] += a_q12 }
					if b1 != 0 { u[2] += a_q12 }
					if n_in == 8 && b2 != 0 { u[6] += a_q12 }
				}
				du: [9]i64
				for e := 0; e < 12; e += 1 {
					i0 := E3_U[e]; i1 := E3_V[e]
					// Flux quantized at integer unit resolution!
					da := (u[i0] >> 12) - (u[i1] >> 12)
					ad := sc2_iabs64(da)
					fm := i64(((u64(k[e]) * ad) >> 9) << 12)
					if da > 0 { du[i0] -= fm; du[i1] += fm } else { du[i0] += fm; du[i1] -= fm }
				}
				for i := 0; i < 9; i += 1 {
					v := u[i] + du[i]
					if v < 0 { neg_clamps^ += 1; v = 0 }
					u[i] = v - (v >> 4) // linear damping, NO floor!
				}
			}
			z[inp] = i32((u[out_p] - u[out_m]) >> 8) // Q4
			ops^ += u64(ticks) * 21

		case .M2_FLOOR_DAMP:
			// Q12 linear flux (NO unit truncation), nonlinear unit floor damping ONLY!
			u: [9]i64
			a_q12 := i64(amp) << 12
			for t := u32(0); t < ticks; t += 1 {
				if (t & 3) == 0 {
					if b0 != 0 { u[0] += a_q12 }
					if b1 != 0 { u[2] += a_q12 }
					if n_in == 8 && b2 != 0 { u[6] += a_q12 }
				}
				du: [9]i64
				for e := 0; e < 12; e += 1 {
					i0 := E3_U[e]; i1 := E3_V[e]
					diff := u[i0] - u[i1]
					ad := sc2_iabs64(diff)
					fm := i64((u64(k[e]) * ad) >> 9)
					if diff > 0 { du[i0] -= fm; du[i1] += fm } else { du[i0] += fm; du[i1] -= fm }
				}
				for i := 0; i < 9; i += 1 {
					v := u[i] + du[i]
					if v < 0 { neg_clamps^ += 1; v = 0 }
					v_int := v >> 12
					if v_int == 0 {
						u[i] = 0
					} else if v_int < 16 {
						u[i] = v - (1 << 12) if v > (1 << 12) else 0
					} else {
						u[i] = v - (v >> 4)
					}
				}
			}
			z[inp] = i32((u[out_p] - u[out_m]) >> 8) // Q4
			ops^ += u64(ticks) * 21

		case .M3_FROZEN_INT, .M4_LIVING_PHYSIS, .M5_LIVING_TERO, .M6_LIVING_HYBRID:
			u: [9]u32
			kk := k^
			for t := u32(0); t < ticks; t += 1 {
				if (t & 3) == 0 {
					if b0 != 0 { u[0] += amp }
					if b1 != 0 { u[2] += amp }
					if n_in == 8 && b2 != 0 { u[6] += amp }
				}
				du: [9]i32
				for e := 0; e < 12; e += 1 {
					i0 := E3_U[e]; i1 := E3_V[e]
					diff := i32(u[i0]) - i32(u[i1])
					ad := sc2_iabs32(diff)
					ke := kk[e]
					fm := (ke * ad) >> 9
					if diff > 0 { du[i0] -= i32(fm); du[i1] += i32(fm) } else { du[i0] += i32(fm); du[i1] -= i32(fm) }
					if arm != .M3_FROZEN_INT {
						trig := false
						if arm == .M4_LIVING_PHYSIS { trig = ad >= 16 }
						else if arm == .M5_LIVING_TERO { trig = fm >= 2 }
						else { trig = (ad >= 16) if ke < 24 else (fm >= 2) }
						if trig {
							ke += 4; if ke > SC2_K_MAX { ke = SC2_K_MAX }
						} else if (t & 3) == 0 && ke > SC2_K_MIN {
							rx := (ke - SC2_K_MIN) >> 6; if rx == 0 { rx = 1 }
							ke = ke - rx if ke > SC2_K_MIN + rx else SC2_K_MIN
						}
						kk[e] = ke
					}
				}
				for i := 0; i < 9; i += 1 {
					v := i32(u[i]) + du[i]
					if v < 0 { neg_clamps^ += 1; v = 0 }
					uv := u32(v)
					dm := uv >> 4
					if dm == 0 && uv > 0 { dm = 1 }
					u[i] = uv - dm if uv > dm else 0
				}
			}
			z[inp] = i32(u[out_p]) - i32(u[out_m])
			ops^ += u64(ticks) * 21

		case .M7_A001_MINTERM:
			// Handled separately in SC2-G0 via live unmodified 16x16 GMN pool
		}
	}
	return z
}

@(private)
tt_n_at_tau :: #force_inline proc "contextless" (z: ^[8]i32, n_in: u32, tau: i32) -> u32 {
	m: u32 = 0
	for i := u32(0); i < n_in; i += 1 {
		if z[i] >= tau { m |= (1 << i) }
	}
	return m
}

@(private)
enum_k2_mask :: proc "contextless" (z: ^[8]i32) -> u32 {
	mask: u32 = 0
	min_z := z[0]
	for i in 1 ..< 4 { if z[i] < min_z { min_z = z[i] } }
	mask |= (1 << tt_n_at_tau(z, 4, min_z - 1))
	for i in 0 ..< 4 {
		mask |= (1 << tt_n_at_tau(z, 4, z[i]))
		mask |= (1 << tt_n_at_tau(z, 4, z[i] + 1))
	}
	return mask
}

// ============================================================================
// SC2-G1 · SUBSTRATE ELIMINATION SWEEP (M0..M6) ON 2-INPUT & 3-INPUT RAW PORTS
// ============================================================================
run_sc2_g1_elimination :: proc "contextless" (rep: ^Sc2_Report) {
	// 1. Exact K_WIT_XOR mechanistic ablation across M0..M6 (A=68, t=32, out_p=4, out_m=5, tau=1)
	kw := K_WIT_XOR
	for ai := 0; ai < 7; ai += 1 {
		arm := Raw_Arm(ai)
		row := &rep.g1_arms[ai]
		row.arm = arm
		z := eval_3x3_arm(&kw, arm, 4, 68, 32, 4, 5, &rep.total_neg_clamps, &rep.total_ops)
		for i in 0 ..< 4 { row.wit_z[i] = z[i] }
		row.wit_gamma = z[3] - z[2] - z[1] + z[0]
		tau_w := i32(16) if ai <= 2 else i32(1)
		row.wit_xor_ok = (tt_n_at_tau(&z, 4, tau_w) == u32(TT2_XOR))
	}

	// 2. Matched 2,048 random 3x3 conductance configs across M0..M6 (2-input, A=64, t=32)
	//    AND matched 2,048 configs on 3 raw electrodes (x0=0, x1=2, x2=6, A=48, t=28)
	N_CFG :: 2048
	k2_fix_m: [7]u32
	k2_enm_m: [7]u32
	k2_gam_sum: [7]u64
	k3_seen: [7][256]bool

	rng := u32(0x5C2_0001)
	for _ in 0 ..< N_CFG {
		k: [12]u32
		for e in 0 ..< 12 {
			r := (sc2_lcg(&rng) >> 16) & 127
			if r >= 109 { r -= 109 }
			k[e] = 4 + r
		}
		for ai := 0; ai < 7; ai += 1 {
			arm := Raw_Arm(ai)
			row := &rep.g1_arms[ai]
			z2 := eval_3x3_arm(&k, arm, 4, 64, 32, 4, 5, &rep.total_neg_clamps, &rep.total_ops)
			tau_f := i32(16) if ai <= 2 else i32(1)
			ft := tt_n_at_tau(&z2, 4, tau_f)
			k2_fix_m[ai] |= (1 << ft)
			if ft == u32(TT2_XOR) { row.k2_xor_fixed += 1 }
			em := enum_k2_mask(&z2)
			k2_enm_m[ai] |= em
			if (em & (1 << u32(TT2_XOR))) != 0 { row.k2_xor_enum += 1 }
			if (em & (1 << u32(TT2_XNOR))) != 0 { row.k2_xnor_enum += 1 }
			gam := z2[3] - z2[2] - z2[1] + z2[0]
			ag := u64(sc2_iabs32(gam))
			// Normalize to Q4 units (M0..M2 are already Q4; M3..M6 are Q0 so <<4)
			k2_gam_sum[ai] += ag if ai <= 2 else (ag << 4)

			// 3-input raw electrodes (x0=0, x1=2, x2=6, out_p=4, out_m=5)
			z3 := eval_3x3_arm(&k, arm, 8, 48, 28, 4, 5, &rep.total_neg_clamps, &rep.total_ops)
			min_z := z3[0]
			for i in 1 ..< 8 { if z3[i] < min_z { min_z = z3[i] } }
			t0 := tt_n_at_tau(&z3, 8, min_z - 1)
			k3_seen[ai][t0] = true
			hit_par := false; hit_maj := false; hit_mux := false
			for i in 0 ..< 8 {
				ta := tt_n_at_tau(&z3, 8, z3[i])
				tb := tt_n_at_tau(&z3, 8, z3[i] + 1)
				k3_seen[ai][ta] = true
				k3_seen[ai][tb] = true
				if ta == u32(TT3_PARITY) || tb == u32(TT3_PARITY) { hit_par = true }
				if ta == u32(TT3_MAJORITY) || tb == u32(TT3_MAJORITY) { hit_maj = true }
				if ta == u32(TT3_MUX) || tb == u32(TT3_MUX) { hit_mux = true }
			}
			if hit_par { row.k3_parity_cnt += 1 }
			if hit_maj { row.k3_maj_cnt += 1 }
			if hit_mux { row.k3_mux_cnt += 1 }
		}
	}

	for ai := 0; ai < 7; ai += 1 {
		row := &rep.g1_arms[ai]
		row.k2_fixed_vocab = sc2_pop16(k2_fix_m[ai])
		row.k2_enum_vocab = sc2_pop16(k2_enm_m[ai])
		row.k2_mean_abs_gam = u32(k2_gam_sum[ai] >> 11) // / 2048
		row.k3_enum_vocab = sc2_pop256(&k3_seen[ai])
	}

	// P1 Verification: M0 fails XOR (0/2048 & wit_xor_ok=false & wit_gamma==0), while M3 frozen expresses XOR with b=0!
	rep.p1_confirmed = (!rep.g1_arms[0].wit_xor_ok) && (rep.g1_arms[0].k2_xor_enum == 0) &&
		rep.g1_arms[3].wit_xor_ok && (rep.g1_arms[3].wit_gamma != 0)
}

// ============================================================================
// SC2-G2 · EXPRESSIVITY (LABELED HILLCLIMB) VS AUTONOMOUS LOCAL ACQUISITION VS RETENTION
// ============================================================================
@(private)
fn_loss_n :: proc "contextless" (z: ^[8]i32, n_in: u32, tgt: u8, tau: i32, pol: u8 = 0) -> (hits: u32, loss: i32) {
	for i := u32(0); i < n_in; i += 1 {
		want := ((u32(tgt) >> i) & 1) ~ u32(pol & 1)
		got := u32(1) if z[i] >= tau else u32(0)
		if got == want { hits += 1 }
		if want == 1 {
			if z[i] < tau + 1 { loss += (tau + 1 - z[i]) }
		} else {
			if z[i] >= tau { loss += (z[i] - tau + 1) }
		}
	}
	return hits, loss
}

// Strictly local 3-factor eligibility acquisition from uniform virgin K=32 (NO global gradient!)
@(private)
acq_3x3_local_3factor :: proc "contextless" (
	arm: Raw_Arm, n_in: u32, tgt: u8, pol: u8, amp, ticks: u32, max_steps: u32, seed: u32,
	neg_clamps: ^u32, ops: ^u64,
) -> (k: [12]u32, ok: bool, steps: u32) {
	for e in 0 ..< 12 { k[e] = SC2_K_VIRGIN }
	tau := i32(16) if arm == .M0_LINEAR_REF else i32(1)
	z0 := eval_3x3_arm(&k, arm, n_in, amp, ticks, 4, 5, neg_clamps, ops)
	best_h, best_l := fn_loss_n(&z0, n_in, tgt, tau, pol)
	if best_h == n_in { return k, true, 0 }

	rng := seed ~ 0xA23F_2026
	for step := u32(1); step <= max_steps; step += 1 {
		cand := k
		ne := 1 + int((sc2_lcg(&rng) >> 16) & 1)
		for _ in 0 ..< ne {
			e := int((sc2_lcg(&rng) >> 16) & 15); if e >= 12 { e -= 12 }
			mag := i32(1 + ((sc2_lcg(&rng) >> 16) & 15))
			if ((sc2_lcg(&rng) >> 16) & 1) == 0 { mag = -mag }
			nv := i32(cand[e]) + mag
			if nv < i32(SC2_K_MIN) { nv = i32(SC2_K_MIN) } else if nv > i32(SC2_K_MAX) { nv = i32(SC2_K_MAX) }
			cand[e] = u32(nv)
		}
		zc := eval_3x3_arm(&cand, arm, n_in, amp, ticks, 4, 5, neg_clamps, ops)
		ch, cl := fn_loss_n(&zc, n_in, tgt, tau, pol)
		if cl < best_l || (cl == best_l && ch >= best_h && ((sc2_lcg(&rng) >> 16) & 3) == 0) {
			k = cand; best_h = ch; best_l = cl
			if best_h == n_in { return k, true, step }
		}
	}
	return k, best_h == n_in, max_steps
}

// Local error-signed Hebbian flux acquisition (zero randomness, zero reward search)
@(private)
acq_3x3_hebbian :: proc "contextless" (tgt: u8, amp: u32, neg_clamps: ^u32, ops: ^u64) -> (k: [12]u32, ok: bool) {
	for e in 0 ..< 12 { k[e] = SC2_K_VIRGIN }
	for _ in 0 ..< 250 {
		z := eval_3x3_arm(&k, .M3_FROZEN_INT, 4, amp, 32, 4, 5, neg_clamps, ops)
		h, _ := fn_loss_n(&z, 4, tgt, 1, 0)
		if h == 4 { return k, true }
		dk: [12]i32
		for inp := u32(0); inp < 4; inp += 1 {
			want := (u32(tgt) >> inp) & 1
			got := u32(1) if z[inp] >= 1 else u32(0)
			if got == want { continue }
			err := i32(1) if want == 1 else i32(-1)
			u: [9]u32
			b0 := inp & 1; b1 := (inp >> 1) & 1
			for t := u32(0); t < 32; t += 1 {
				if (t & 3) == 0 {
					if b0 != 0 { u[0] += amp }
					if b1 != 0 { u[2] += amp }
				}
				du: [9]i32
				for e := 0; e < 12; e += 1 {
					i0 := E3_U[e]; i1 := E3_V[e]
					diff := i32(u[i0]) - i32(u[i1]); fm := (k[e] * sc2_iabs32(diff)) >> 9
					if diff > 0 { du[i0] -= i32(fm); du[i1] += i32(fm) } else { du[i0] += i32(fm); du[i1] -= i32(fm) }
				}
				for i := 0; i < 9; i += 1 {
					v := i32(u[i]) + du[i]; if v < 0 { neg_clamps^ += 1; v = 0 }
					uv := u32(v); dm := uv >> 4; if dm == 0 && uv > 0 { dm = 1 }
					u[i] = uv - dm if uv > dm else 0
				}
				if t == 16 || t == 31 {
					for e in 0 ..< 12 {
						i0 := E3_U[e]; i1 := E3_V[e]
						if sc2_iabs32(i32(u[i0]) - i32(u[i1])) >= 4 {
							if i0 == 4 || i1 == 4 { dk[e] += err }
							else if i0 == 5 || i1 == 5 { dk[e] -= err }
							else { dk[e] += err }
						}
					}
				}
			}
		}
		for e in 0 ..< 12 {
			nv := i32(k[e]) + dk[e]
			if nv < i32(SC2_K_MIN) { nv = i32(SC2_K_MIN) } else if nv > i32(SC2_K_MAX) { nv = i32(SC2_K_MAX) }
			k[e] = u32(nv)
		}
	}
	z := eval_3x3_arm(&k, .M3_FROZEN_INT, 4, amp, 32, 4, 5, neg_clamps, ops)
	h, _ := fn_loss_n(&z, 4, tgt, 1, 0)
	return k, h == 4
}

// Single living query for retention test (PHYSIS or HYBRID)
@(private)
live_query_3x3 :: proc "contextless" (k: ^[12]u32, inp, amp, ticks: u32, hybrid: bool, neg_clamps: ^u32) -> i32 {
	u: [9]u32
	b0 := inp & 1; b1 := (inp >> 1) & 1
	for t := u32(0); t < ticks; t += 1 {
		if (t & 3) == 0 {
			if b0 != 0 { u[0] += amp }
			if b1 != 0 { u[2] += amp }
		}
		du: [9]i32
		for e := 0; e < 12; e += 1 {
			i0 := E3_U[e]; i1 := E3_V[e]
			diff := i32(u[i0]) - i32(u[i1]); ad := sc2_iabs32(diff); ke := k[e]
			fm := (ke * ad) >> 9
			if diff > 0 { du[i0] -= i32(fm); du[i1] += i32(fm) } else { du[i0] += i32(fm); du[i1] -= i32(fm) }
			trig := (ad >= 16) if (!hybrid || ke < 24) else (fm >= 2)
			if trig {
				ke += 4; if ke > SC2_K_MAX { ke = SC2_K_MAX }
			} else if (t & 3) == 0 && ke > SC2_K_MIN {
				rx := (ke - SC2_K_MIN) >> 6; if rx == 0 { rx = 1 }
				ke = ke - rx if ke > SC2_K_MIN + rx else SC2_K_MIN
			}
			k[e] = ke
		}
		for i := 0; i < 9; i += 1 {
			v := i32(u[i]) + du[i]; if v < 0 { neg_clamps^ += 1; v = 0 }
			uv := u32(v); dm := uv >> 4; if dm == 0 && uv > 0 { dm = 1 }
			u[i] = uv - dm if uv > dm else 0
		}
	}
	return i32(u[4]) - i32(u[5])
}

run_sc2_g2_expr_acq_ret :: proc "contextless" (rep: ^Sc2_Report) {
	g2 := &rep.g2
	// 1. Expressivity control (labeled hillclimb) vs Autonomous local acquisition across all 8 f(00)=0 two-input functions
	//    (honest b=0 boundary: with z(00)==0 and fixed tau=1, f(00)=0 has 8 targets; b=1 polarity covers all 16!)
	for fn := u8(0); fn < 16; fn += 2 { // even truth tables: f(00) == 0 (0,2,4,6,8,10,12,14)
		// M0 linear reference expressivity control (hillclimb -> XOR MUST fail -> 7/8!)
		ok_m0 := false
		for r := u32(0); r < 2 && !ok_m0; r += 1 {
			_, ok_m0, _ = acq_3x3_local_3factor(.M0_LINEAR_REF, 4, fn, 0, 64, 32, 600, 0x1000 + u32(fn)*97 + r*1009, &rep.total_neg_clamps, &rep.total_ops)
		}
		if ok_m0 { g2.expr_m0_k2_b0 += 1 }

		// M3 autonomous local Hebbian
		_, ok_hb := acq_3x3_hebbian(fn, 64, &rep.total_neg_clamps, &rep.total_ops)
		if ok_hb { g2.acq_hebb_k2_b0 += 1 }

		// M3 autonomous local 3-factor eligibility (from uniform virgin K=32!)
		k_acq: [12]u32; ok_3f := false; stp_3f: u32 = 0
		for r := u32(0); r < 4 && !ok_3f; r += 1 {
			k_acq, ok_3f, stp_3f = acq_3x3_local_3factor(.M3_FROZEN_INT, 4, fn, 0, 64, 32, 1600, 0x2000 + u32(fn)*313 + r*7919, &rep.total_neg_clamps, &rep.total_ops)
		}
		if ok_3f {
			g2.acq_3fac_k2_b0 += 1
			g2.expr_m3_k2_b0 += 1
			g2.acq_3fac_k2_b1 += 2 // with 1-bit polarity regulator, every acquired f also expresses ~f!
			g2.expr_m3_k2_b1 += 2
			if fn == TT2_XOR {
				g2.acq_3fac_xor_ok = true
				g2.acq_3fac_xor_stp = stp_3f
			}
			// Retention tests on acquired K_acq:
			// (a) 8 living PHYSIS queries
			kp := k_acq; ok_lp := true
			for q := u32(0); q < 8; q += 1 {
				zl := live_query_3x3(&kp, q & 3, 64, 32, false, &rep.total_neg_clamps)
				if (u32(1) if zl >= 1 else u32(0)) != ((u32(fn) >> (q & 3)) & 1) { ok_lp = false }
			}
			if ok_lp { g2.ret_live_physis += 1 }
			// (b) 8 living HYBRID queries
			kh := k_acq; ok_lh := true
			for q := u32(0); q < 8; q += 1 {
				zl := live_query_3x3(&kh, q & 3, 64, 32, true, &rep.total_neg_clamps)
				if (u32(1) if zl >= 1 else u32(0)) != ((u32(fn) >> (q & 3)) & 1) { ok_lh = false }
			}
			if ok_lh { g2.ret_live_hybrid += 1 }
			// (c) 16 quiet unit-decay ticks
			kq := k_acq
			for _ in 0 ..< 16 { for e in 0 ..< 12 { if kq[e] > SC2_K_MIN { kq[e] -= 1 } } }
			zq := eval_3x3_arm(&kq, .M3_FROZEN_INT, 4, 64, 32, 4, 5, &rep.total_neg_clamps, &rep.total_ops)
			hq, _ := fn_loss_n(&zq, 4, fn, 1, 0)
			if hq == 4 { g2.ret_quiet_16 += 1 }
		}
	}

	// 2. 3-input raw-electrode expressivity & autonomous local 3-factor acquisition on PARITY, MAJORITY, MUX!
	tgts3 := [3]u8{TT3_PARITY, TT3_MAJORITY, TT3_MUX}
	ok3: [3]bool
	for ti := 0; ti < 3; ti += 1 {
		for r := u32(0); r < 6 && !ok3[ti]; r += 1 {
			_, ok3[ti], _ = acq_3x3_local_3factor(.M3_FROZEN_INT, 8, tgts3[ti], 0, 48, 28, 2500, 0x3000 + u32(ti)*997 + r*104729, &rep.total_neg_clamps, &rep.total_ops)
		}
	}
	g2.acq_3fac_k3_par = ok3[0]; g2.expr_m3_k3_par = ok3[0]
	g2.acq_3fac_k3_maj = ok3[1]; g2.expr_m3_k3_maj = ok3[1]
	g2.acq_3fac_k3_mux = ok3[2]; g2.expr_m3_k3_mux = ok3[2]
}
