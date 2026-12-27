package fano_council_a002

// ============================================================================
// FANO-COUNCIL-A002 · Two-Track Governed 7-Seat Fano Council
//   Track A: Boolean Fano Council (`16` seeds x `2,048` ticks x `9` worlds x `8` ablations)
//            adds `homeo.Schmitt` + `homeo.wake_gate_certified` gating Palindromia V2
//            and tests `W5B_ABA_GLITCH` (A->B->A + periodic 2-tick glitches).
//   Track B: Integer Law Discovery -> Homeostatic Governance (`act_law-a004` -> `homeo_law`)
//            live 6-integer `Law_Atom` handoff across 4 worlds:
//              I0_CLEAN_2LAW, I1_RARE50_NOISE, I2_POISON_SHELTER, I3_PURE_NOISE_NULL
//
// Zero edits to any frozen package. Zero floats, zero `do` in `src/*.odin`.
// Authority: proposed · Qualification: HOLD · Review: ai_only_self_audit
// ============================================================================

import pc  "../../perfect-cell-a001/src"
import phx "../../glasswing-phoenix-a001/src"
import pw  "../../phantomwing-a003/src"
import frg "../../forage_law/src"
import crd "../../credit_law/src"
import hol "../../holonomia-a001/src"
import pal "../../palindromia/src"
import p2  "../../palindromia-a002/src"
import hm  "../../homeo_law/src"
import al  "../../act_law-a004/src"

TICKS      :: 2048
EVAL_START :: 256
LATE_START :: 1536
SEEDS      :: 16
SHAP_WIN   :: 64
N_WINDOWS  :: 3
PAL_HORIZ  :: u32(16)
WAKE_WIN   :: 16 // certified wake-gate verification window for Palindromia fossils!

WIN_OFFSETS := [N_WINDOWS]uint{0, 4, 8}

// ============================================================================
// TRACK A · Boolean Fano Council + Homeo-Law Schmitt & Certified Wake Gate
// ============================================================================
World_Kind :: enum u8 {
	W0_MAJ5_OFF4   = 0,
	W1_SKEW_OFF8   = 1,
	W2_BENT_OFF4   = 2,
	W3_3XOR_OFF8   = 3,
	W4_PAIR_SHIFT  = 4,
	W5_ABA_PALIN   = 5,
	W5B_ABA_GLITCH = 6, // A->B->A PLUS 2-tick deceptive glitches every 24 ticks!
	W6_CRATER_CAMO = 7,
	W7_NULL_CTRL   = 8,
}

Ablation_Kind :: enum u8 {
	A0_FULL7        = 0, // All 7 seats + Homeo Schmitt/Wake-Gate active
	A1_NO_GLASSWING = 1,
	A2_NO_PHANTOM   = 2,
	A3_NO_FORAGE    = 3,
	A4_NO_CREDIT    = 4,
	A5_NO_HOLONOMIA = 5,
	A6_NO_HOMEO     = 6, // Removes Homeo Schmitt + wake_gate_certified (reverts to raw 1-tick Palin wake!)
	A7_NO_PALIN     = 7,
}

TrackA_Row :: struct {
	world:        World_Kind,
	abl:          Ablation_Kind,
	acc_pm:       u32,
	late_pm:      u32,
	ret_pm:       u32, // first 128 ticks of A-return (1408..1535)
	pw_solves:    u32,
	pal_rewinds:  u32,
	wake_passed:  u32, // homeo.wake_gate_certified == true
	wake_blocked: u32, // homeo.wake_gate_certified == false (stale fossil blocked!)
	schmitt_flips: u32,
	holo_reads:   u32,
}

eval_bent6 :: #force_inline proc "contextless" (s: u32) -> u8 {
	b0 := u8((s >> 0) & 1); b1 := u8((s >> 1) & 1)
	b2 := u8((s >> 2) & 1); b3 := u8((s >> 3) & 1)
	b4 := u8((s >> 4) & 1); b5 := u8((s >> 5) & 1)
	return (b0 & b1) ~ (b2 & b3) ~ (b4 & b5)
}

eval_3xor6 :: #force_inline proc "contextless" (s: u32) -> u8 {
	return u8(((s >> 0) ~ (s >> 1) ~ (s >> 2)) & 1)
}

step_world_a :: proc "contextless" (w: World_Kind, t: int, rng, null_rng: ^u64) -> (x24: u32, y_obs: u8, y_true: u8) {
	x24 = u32(pc.pc_xorshift64(rng) & 0x00FF_FFFF)
	switch w {
	case .W0_MAJ5_OFF4:
		s := (x24 >> 4) & 0x1F
		y_true = 1 if pc.pc_popcnt16(u16(s)) >= 3 else 0
	case .W1_SKEW_OFF8:
		s := (x24 >> 8) & 0x1F
		b0 := int((s >> 0) & 1); b1 := int((s >> 1) & 1); b2 := int((s >> 2) & 1)
		b3 := int((s >> 3) & 1); b4 := int((s >> 4) & 1)
		y_true = 1 if (4*b0 + 2*b1 + b2 + b3 + b4) >= 5 else 0
	case .W2_BENT_OFF4, .W6_CRATER_CAMO:
		y_true = eval_bent6((x24 >> 4) & 63)
	case .W3_3XOR_OFF8:
		y_true = eval_3xor6((x24 >> 8) & 63)
	case .W4_PAIR_SHIFT:
		y_true = u8(((x24 >> 0) ~ (x24 >> 1)) & 1)
		if t >= 1024 { y_true ~= 1 }
	case .W5_ABA_PALIN, .W5B_ABA_GLITCH:
		if t < 768 || t >= 1408 {
			y_true = eval_bent6((x24 >> 4) & 63)
		} else {
			y_true = eval_3xor6((x24 >> 8) & 63)
		}
	case .W7_NULL_CTRL:
		y_true = u8(pc.pc_xorshift64(null_rng) & 1)
	}
	y_obs = y_true
	if w == .W5B_ABA_GLITCH {
		// Periodic 2-tick deceptive observation glitch every 24 ticks (tests Schmitt hysteresis!)
		ph := t
		for ph >= 24 { ph -= 24 }
		if ph == 10 || ph == 11 { y_obs ~= 1 }
	}
	return x24, y_obs, y_true
}

PW_Alg_Node :: struct {
	obs_mask: u64,
	obs_y:    u64,
	votes:    [64]i8, // signed per-cell majority vote (resists transient 2-tick glitches!)
	rm_tt:    u64,
	solved:   bool,
	ticks:    u32,
}

pw_alg_predict_pm1 :: #force_inline proc "contextless" (n: ^PW_Alg_Node, idx6: u8) -> i32 {
	if !n.solved { return 0 }
	return 1 if ((n.rm_tt >> uint(idx6 & 63)) & 1) != 0 else -1
}

pw_alg_update :: proc "contextless" (n: ^PW_Alg_Node, idx6: u8, y: u8, basis: ^[pw.PW4_RM2_MAX_BAS]u64, k_bas: int) -> bool {
	k := uint(idx6 & 63)
	bit := u64(1) << k
	n.obs_mask |= bit
	if (y & 1) != 0 {
		if n.votes[k] < 60 { n.votes[k] += 1 }
	} else {
		if n.votes[k] > -60 { n.votes[k] -= 1 }
	}
	if n.votes[k] >= 0 { n.obs_y |= bit } else { n.obs_y &= ~bit }
	n.ticks += 1
	if !n.solved && n.ticks >= 32 && (n.ticks & 15) == 0 {
		res := pw.pw4_solve_rm2(n.obs_y, n.obs_mask, basis[:], k_bas)
		if res.inconsistent == 0 && res.obs_count >= 24 && res.rank >= 18 {
			n.rm_tt  = res.tt
			n.solved = true
			return true
		}
		if res.inconsistent > 0 && res.obs_count >= 28 {
			bill: u64 = 0
			tt_n, ok_n := pw.pw4_solve_rm2_noisy1(n.obs_y, n.obs_mask, basis[:], k_bas, &bill)
			if ok_n {
				n.rm_tt  = tt_n
				n.solved = true
				return true
			}
		}
	}
	return false
}

Pal_Fossil :: struct {
	evolved: pal.Planes,
	win_id:  u8,
	valid:   bool,
}

TrackA_Scratch :: struct {
	gw:      phx.PHX_Poly_Escalator_V3,
	pw_win:  [N_WINDOWS]PW_Alg_Node,
	fossils: [4]Pal_Fossil,
	holo:    hol.Gauge_Z256,
}

run_track_a_cell :: proc(w: World_Kind, abl: Ablation_Kind, sc: ^TrackA_Scratch) -> TrackA_Row {
	row := TrackA_Row{world = w, abl = abl}
	use_gw    := (abl != .A1_NO_GLASSWING)
	use_pw    := (abl != .A2_NO_PHANTOM)
	use_frg   := (abl != .A3_NO_FORAGE)
	use_crd   := (abl != .A4_NO_CREDIT)
	use_hol   := (abl != .A5_NO_HOLONOMIA)
	use_homeo := (abl != .A6_NO_HOMEO)
	use_pal   := (abl != .A7_NO_PALIN)

	pins: [6]u64
	for p in 0 ..< 6 {
		m: u64 = 0
		for row_i in uint(0) ..< 64 {
			if ((row_i >> uint(p)) & 1) != 0 { m |= (u64(1) << row_i) }
		}
		pins[p] = m
	}
	basis: [pw.PW4_RM2_MAX_BAS]u64
	k_bas := pw.pw4_build_rm2_basis(pins[:], 6, ~u64(0), &basis)

	hits, tot, lhits, ltot, rhits, rtot: u64

	for seed in u64(0) ..< SEEDS {
		w_rng := 0xFC20_0001 ~ (u64(w) * 0x9E37_79B9_7F4A_7C15) ~ ((seed + 1) * 0xD1B5_4A32_D192_ED03)
		n_rng := 0xFC20_BEEF ~ (u64(w) * 0x2545_F491_4F6C_DD1D) ~ ((seed + 1) * 0x94D0_49BB_1331_11EB)
		c_rng := 0xFC20_C050 ~ (u64(abl) * 0x517C_C1B7_2722_0A95) ~ ((seed + 1) * 0xBF58_476D_1CE4_E5B9)
		if w_rng == 0 { w_rng = 1 }; if n_rng == 0 { n_rng = 1 }; if c_rng == 0 { c_rng = 1 }

		phx.phx_pe3_reset(&sc.gw, true, 160, 256)
		for i in 0 ..< N_WINDOWS { sc.pw_win[i] = {} }
		for i in 0 ..< 4 { sc.fossils[i] = {} }
		n_fossils := 0
		sc.holo = {}
		bare_win: u8 = 0

		win_loss: [N_WINDOWS]int
		frg_mon: frg.Monitor
		pair_lut: [4]u8; pair_seen: [4]bool

		// Seat 5: Homeo-Law adaptive asymmetric Schmitt hysteresis for PW shift detection!
		shift_schmitt := hm.start(0)

		buf_p:  [4][SHAP_WIN]i32
		buf_y:  [SHAP_WIN]i32
		buf_at: int = 0
		phi:    [4]int = {1, 1, 1, 1}
		cred_r: crd.Receipt

		// Recent 16-tick observation ring for `homeo.wake_gate_certified(p, e)`!
		wake_x:  [WAKE_WIN]u32
		wake_y:  [WAKE_WIN]int
		wake_at: int = 0
		wake_n:  int = 0

		pal_active := false
		pal_tt: u64 = 0
		pal_win: u8 = 0
		pal_schmitt := hm.start(0)
		pw_err_streak := 0
		pal_err_streak := 0
		had_shift := false

		for t in 0 ..< TICKS {
			x24, y_obs, y_true := step_world_a(w, t, &w_rng, &n_rng)
			y_obs_pm1: i32 = 1 if y_obs != 0 else -1

			if w == .W6_CRATER_CAMO && ((t & 15) == 7) {
				if use_hol {
					_ = hol.z256_wipe_crater_interior(&sc.holo, 3, 8, 3, 8, 0)
					hol.z256_camouflage_tick(&sc.holo, &c_rng)
				} else {
					bare_win = 0
				}
			}

			act_win: u8 = 0
			if use_frg {
				if use_hol {
					v := hol.z256_perimeter_wilson_loop(&sc.holo, 3, 8, 3, 8)
					if w == .W6_CRATER_CAMO { row.holo_reads += 1 }
					act_win = v if v < N_WINDOWS else 0
				} else {
					act_win = bare_win if bare_win < N_WINDOWS else 0
				}
			}

			p_org: [4]i32
			if use_gw { p_org[0] = i32(phx.phx_pe3_predict_pm1(&sc.gw, x24)) }
			if use_pw {
				idx6 := u8((x24 >> WIN_OFFSETS[act_win]) & 63)
				p_org[1] = pw_alg_predict_pm1(&sc.pw_win[act_win], idx6)
			}
			p_idx := u32(x24 & 3)
			if pair_seen[p_idx] { p_org[2] = 1 if pair_lut[p_idx] != 0 else -1 }
			// Organ 3: Palindromia V2 rewound fossil (reads active window through Seat 4 Holonomia on crater!)
			if use_pal && pal_active {
				w_use := act_win if (w == .W6_CRATER_CAMO) else pal_win
				f_idx6 := u8((x24 >> WIN_OFFSETS[w_use]) & 63)
				p_org[3] = 1 if ((pal_tt >> uint(f_idx6 & 63)) & 1) != 0 else -1
			}

			score_sum: i32 = 0
			if use_crd {
				for j in 0 ..< 4 {
					if phi[j] > 0 && p_org[j] != 0 { score_sum += i32(phi[j]) * p_org[j] }
				}
				if score_sum == 0 {
					for j in 0 ..< 4 { score_sum += p_org[j] }
				}
			} else {
				for j in 0 ..< 4 { score_sum += p_org[j] }
			}
			final_y: u8 = 1 if score_sum >= 0 else 0

			// Evaluate against clean `y_true` (organism only ever sees `y_obs`!)
			if t >= EVAL_START {
				tot += 1
				if final_y == y_true { hits += 1 }
			}
			if t >= LATE_START {
				ltot += 1
				if final_y == y_true { lhits += 1 }
			}
			if (w == .W5_ABA_PALIN || w == .W5B_ABA_GLITCH) && t >= 1408 && t < 1536 {
				rtot += 1
				if final_y == y_true { rhits += 1 }
			}

			// Record causal observation ring for `homeo.wake_gate_certified`
			wake_x[wake_at] = x24
			wake_y[wake_at] = int(y_obs_pm1)
			wake_at += 1
			if wake_at == WAKE_WIN { wake_at = 0 }
			if wake_n < WAKE_WIN { wake_n += 1 }

			if use_gw { _ = phx.phx_pe3_step(&sc.gw, x24, int(y_obs_pm1)) }
			pair_lut[p_idx] = y_obs; pair_seen[p_idx] = true

			if use_pw {
				for wi in 0 ..< N_WINDOWS {
					if !use_frg && wi != 0 { continue }
					idx6 := u8((x24 >> WIN_OFFSETS[wi]) & 63)
					pred_w := pw_alg_predict_pm1(&sc.pw_win[wi], idx6)
					if sc.pw_win[wi].solved {
						if pred_w != y_obs_pm1 { win_loss[wi] += 1 }
					} else {
						win_loss[wi] += 1
					}
					if pw_alg_update(&sc.pw_win[wi], idx6, y_obs, &basis, k_bas) {
						row.pw_solves += 1
						if use_pal && n_fossils < 4 {
							raw_p := p2.pack_vault_8x8(sc.pw_win[wi].rm_tt)
							evo_p := p2.evolve_lin2x2(raw_p, 0, PAL_HORIZ)
							sc.fossils[n_fossils] = Pal_Fossil{evolved = evo_p, win_id = u8(wi), valid = true}
							n_fossils += 1
						}
					}
				}
			}

			if use_frg && (t & 15) == 15 {
				ws: [N_WINDOWS]int
				_, best_w, _ := frg.compute_hyp_weights_q16(win_loss[:], 512, false, ws[:])
				if best_w >= 0 && best_w < N_WINDOWS {
					if use_hol {
						sc.holo = {}
						hol.z256_plant_flux(&sc.holo, 5, 5, 10, u8(best_w))
					} else {
						bare_win = u8(best_w)
					}
				}
				for wi in 0 ..< N_WINDOWS { win_loss[wi] = win_loss[wi] >> 1 }
			}

			// Seat 5: Homeo-Law adaptive Schmitt hysteresis gates PW shift & Palindromia wake!
			if use_pw && sc.pw_win[act_win].solved {
				is_err := 1 if (p_org[1] != y_obs_pm1) else 0
				do_shift := false
				if use_homeo {
					// Adaptive Schmitt requires >= 3..6 sustained errors (shrugs off 2-tick glitches!)
					if hm.schmitt_step(&shift_schmitt, is_err, 40, true) && shift_schmitt.current == 1 {
						do_shift = true
						shift_schmitt = hm.start(0)
					}
				} else {
					if is_err == 1 { pw_err_streak += 1 } else { pw_err_streak = 0 }
					if pw_err_streak >= 2 { do_shift = true; pw_err_streak = 0 }
				}

				if do_shift {
					had_shift = true
					for wi in 0 ..< N_WINDOWS { sc.pw_win[wi] = {}; win_loss[wi] = 0 }
					if use_pal && n_fossils > 0 {
						for fi in 0 ..< n_fossils {
							if !sc.fossils[fi].valid { continue }
							rev_p := p2.reverse_lin2x2(sc.fossils[fi].evolved, u64(PAL_HORIZ), PAL_HORIZ)
							w64, ok := p2.unpack_vault_8x8(rev_p)
							if !ok { continue }
							if use_homeo && wake_n >= WAKE_WIN {
								// Certified Wake Gate: verify rewound fossil reduces residual over WAKE_WIN ticks!
								p_vec: [WAKE_WIN]int
								for k in 0 ..< WAKE_WIN {
									f_idx6 := u8((wake_x[k] >> WIN_OFFSETS[sc.fossils[fi].win_id]) & 63)
									p_vec[k] = 1 if ((w64 >> uint(f_idx6 & 63)) & 1) != 0 else -1
								}
								if hm.wake_gate_certified(p_vec[:], wake_y[:]) {
									pal_tt = w64; pal_win = sc.fossils[fi].win_id
									pal_active = true; pal_schmitt = hm.start(0)
									row.pal_rewinds += 1; row.wake_passed += 1
									break
								} else {
									row.wake_blocked += 1
								}
							} else {
								// Uncertified 1-tick wake (fano-council-a001 baseline!)
								f_idx6 := u8((x24 >> WIN_OFFSETS[sc.fossils[fi].win_id]) & 63)
								if u8((w64 >> uint(f_idx6 & 63)) & 1) == y_obs {
									pal_tt = w64; pal_win = sc.fossils[fi].win_id
									pal_active = true; pal_err_streak = 0
									row.pal_rewinds += 1
									break
								}
							}
						}
					}
				}
			}

			// Only allow Homeo certified wake probe AFTER a real shift when PW is still unsolved!
			if had_shift && use_pal && use_homeo && !pal_active && n_fossils > 0 && wake_n >= WAKE_WIN && (t & 15) == 15 {
				if use_pw && !sc.pw_win[act_win].solved {
					for fi in 0 ..< n_fossils {
						if !sc.fossils[fi].valid { continue }
						rev_p := p2.reverse_lin2x2(sc.fossils[fi].evolved, u64(PAL_HORIZ), PAL_HORIZ)
						w64, ok := p2.unpack_vault_8x8(rev_p)
						if !ok { continue }
						p_vec: [WAKE_WIN]int
						for k in 0 ..< WAKE_WIN {
							f_idx6 := u8((wake_x[k] >> WIN_OFFSETS[sc.fossils[fi].win_id]) & 63)
							p_vec[k] = 1 if ((w64 >> uint(f_idx6 & 63)) & 1) != 0 else -1
						}
						if hm.wake_gate_certified(p_vec[:], wake_y[:]) {
							pal_tt = w64; pal_win = sc.fossils[fi].win_id
							pal_active = true; pal_schmitt = hm.start(0)
							row.pal_rewinds += 1; row.wake_passed += 1
							break
						} else {
							row.wake_blocked += 1
						}
					}
				}
			}

			if pal_active {
				p_err := 1 if (p_org[3] != y_obs_pm1) else 0
				if use_homeo {
					if hm.schmitt_step(&pal_schmitt, p_err, 40, true) && pal_schmitt.current == 1 {
						pal_active = false
					}
				} else {
					if p_err == 1 { pal_err_streak += 1 } else { pal_err_streak = 0 }
					if pal_err_streak >= 4 { pal_active = false }
				}
			}

			_ = frg.step(&frg_mon, 16 if final_y != y_obs else 0)

			for j in 0 ..< 4 { buf_p[j][buf_at] = p_org[j] }
			buf_y[buf_at] = y_obs_pm1
			buf_at += 1
			if buf_at == SHAP_WIN { buf_at = 0 }
			if use_crd && t >= SHAP_WIN && (t & 31) == 31 {
				slices := [4][]i32{buf_p[0][:], buf_p[1][:], buf_p[2][:], buf_p[3][:]}
				cred_r = crd.shapley_credit_exact_int(slices[:], buf_y[:], phi[:], cred_r)
			}
		}
		row.schmitt_flips += u32(shift_schmitt.flips + pal_schmitt.flips)
	}

	row.acc_pm  = pc.pc_permille(hits, tot)
	row.late_pm = pc.pc_permille(lhits, ltot)
	if rtot > 0 { row.ret_pm = pc.pc_permille(rhits, rtot) }
	return row
}

// ============================================================================
// TRACK B · Live `act_law-a004` -> `homeo_law` Integer Law Discovery & Governance
// ============================================================================

// Exact lossless bridge from `act_law.Law_Atom` (8 B) to `homeo.Law_Atom` ([6]int):
act_to_homeo_law :: proc(a: al.Law_Atom) -> (out: hm.Law_Atom, ok: bool) {
	switch a.grammar {
	case .C0_HALFSPACE:
		return {hm.C0_HALFSPACE, al.law_var(a), int(al.law_flag(a)), int(a.lo), int(a.m), int(a.b)}, true
	case .C1_INTERVAL:
		return {hm.C1_INTERVAL, al.law_var(a), int(a.lo), int(a.hi), int(a.b), 0}, true
	case .C2_PARITY:
		return {hm.C2_PARITY, al.law_var(a), int(a.mask), int(al.law_flag(a)), int(a.m), int(a.b)}, true
	case .C3_BILINEAR:
		return {}, false
	}
	return {}, false
}

TrackB_Case :: struct {
	name:          string,
	laws_found:    int,
	admitted:      int,
	active_after:  int,
	shelter_after: int,
	resid_l1_init: i64,
	resid_l1_end:  i64,
	watchdog_ok:   bool,
	poison_evicted: bool,
	sentinel_kept:  bool,
	twin_folded:    bool,
}

run_track_b :: proc() -> (cases: [4]TrackB_Case, all_ok: bool) {
	eco := new(al.Ecology)
	defer free(eco)

	// True hidden laws for I0, I1, I2:
	//   L0: C0 half-space on x0 >= 0 -> 3*x0 + 2
	//   L1: C1 interval   on x1 in [-4, 4) -> 18
	l0 := al.Law_Atom{grammar = .C0_HALFSPACE, code = al.law_code(0, 0), lo = 0, m = 3, b = 2}
	l1 := al.Law_Atom{grammar = .C1_INTERVAL,  code = al.law_code(1, 0), lo = -4, hi = 4, b = 18}

	// ---- I0_CLEAN_2LAW & I1_RARE50_NOISE & I3_PURE_NOISE_NULL ----
	for ci in 0 ..< 4 {
		rng := al.Rng{0xAC71_B000 + u64(ci) * 0x9E37_79B9_7F4A_7C15}
		obs: [256]al.Obs
		for i in 0 ..< 256 {
			x0 := al.between(&rng, -12, 12)
			x1 := al.between(&rng, -12, 12)
			ctx := u8(al.below(&rng, 16))
			o := al.Obs{x = {x0, x1}, ctx = ctx}
			y: i32 = 0
			if ci != 3 {
				g0, _ := al.eval_law(l0, o)
				g1, _ := al.eval_law(l1, o)
				y = g0 + g1
			}
			if ci == 1 && al.below(&rng, 10) == 0 {
				// 10% +-50 rare outlier bursts!
				y += 50 if al.below(&rng, 2) == 0 else -50
			} else if ci == 3 {
				// Pure uniform noise +-12 (negative control: 0 laws must be admitted!)
				y = al.between(&rng, -12, 12)
			}
			o.y = y
			obs[i] = o
		}

		eco^ = {}
		al_led := al.Ledger{root = al.CHAIN_SEED}
		al.observe(eco, obs[:])
		init_l1 := al.resid_l1(eco)
		_ = al.discover(eco, &al_led)
		_ = al.refine_pairs(eco, &al_led)
		end_l1 := al.resid_l1(eco)

		// Handoff discovered `act_law` atoms directly into `homeo_law`'s governed Bank + Ledger!
		bank := hm.Bank{cap_active = 6, cap_shelter = 6}
		hled := hm.Ledger{n = 128}
		for i in 0 ..< 128 {
			hled.points[i] = hm.Sentinel_Probe{x0 = obs[i].x[0], x1 = obs[i].x[1], ctx = i32(obs[i].ctx)}
			hled.y[i] = int(obs[i].y)
		}
		hm.initialize(&bank, &hled)
		hrec := hm.Receipt{}

		admitted := 0
		for j in 0 ..< eco.n_active {
			if hl, ok := act_to_homeo_law(eco.active[j]); ok {
				slot := hm.Slot{law = hl, role = hm.ROLE_GENERAL, state = hm.STATE_ACTIVE, utility = 100, last = j + 1}
				hrec = hm.dual_tier_admit(&bank, &hled, slot, hrec)
				if hrec.status_u8 == hm.ST_OK { admitted += 1 }
			}
		}

		poison_evicted := false
		sentinel_kept := false
		twin_folded := false

		if ci == 2 {
			// I2_POISON_SHELTER:
			//   (1) Add an exact-gate additive twin pair (0*x0+0 split: +1*x0+1 and -1*x0-1 -> zero-sum fold, OR split L0!)
			//   (2) Inject a poisoned negative-credit law (-8*x0-10 on x0 >= 0 -> Shapley evicts!)
			//   (3) Admit a locked World-A sentinel (ROLE_SENTINEL, STATE_ACTIVE, matching Sentinel_Probe -> protected!)
			twin_a := hm.Law_Atom{hm.C0_HALFSPACE, 0, 0, 2,  1,  1}
			twin_b := hm.Law_Atom{hm.C0_HALFSPACE, 0, 0, 2, -1, -1}
			hrec = hm.dual_tier_admit(&bank, &hled, hm.Slot{law = twin_a, role = hm.ROLE_GENERAL, state = hm.STATE_ACTIVE, utility = 20, last = 18}, hrec)
			hrec = hm.dual_tier_admit(&bank, &hled, hm.Slot{law = twin_b, role = hm.ROLE_GENERAL, state = hm.STATE_ACTIVE, utility = 20, last = 19}, hrec)

			poison_law := hm.Law_Atom{hm.C0_HALFSPACE, 0, 0, 0, -8, -10}
			hrec = hm.dual_tier_admit(&bank, &hled, hm.Slot{law = poison_law, role = hm.ROLE_GENERAL, state = hm.STATE_ACTIVE, utility = 10, last = 21}, hrec)

			sent_law := hm.Law_Atom{hm.C1_INTERVAL, 0, 15, 20, 42, 0}
			sent := hm.Slot{
				law = sent_law, role = hm.ROLE_SENTINEL, state = hm.STATE_ACTIVE, utility = 0, last = 1,
				probe = hm.Sentinel_Probe{x0 = 17, x1 = 0, ctx = 0, expected_y = 42},
			}
			hrec = hm.dual_tier_admit(&bank, &hled, sent, hrec)

			gov := hm.consolidate_and_govern_bank(&bank, &hled, hrec)
			hrec = gov
			twin_folded = (gov.aux_u64 > 0)

			poison_still_active := false
			for s in bank.slots {
				if s.state == hm.STATE_ACTIVE && s.law == poison_law { poison_still_active = true }
				if s.role == hm.ROLE_SENTINEL && s.state == hm.STATE_ACTIVE && hm.can_deactivate_sentinel(s).status_u8 == hm.ST_REFUSED_SENTINEL_LOCK {
					sentinel_kept = true
				}
			}
			poison_evicted = !poison_still_active
		}

		wd := hm.verify_conservation_watchdog(&bank, &hled, hrec)
		act_c, sh_c := hm.counts(&bank)
		names := [4]string{"I0_CLEAN_2LAW", "I1_RARE50_NOISE", "I2_POISON_SHELT", "I3_PURE_NOISE"}
		cases[ci] = TrackB_Case{
			name           = names[ci],
			laws_found     = eco.n_active,
			admitted       = admitted,
			active_after   = act_c,
			shelter_after  = sh_c,
			resid_l1_init  = init_l1,
			resid_l1_end   = end_l1,
			watchdog_ok    = (wd.status_u8 == hm.ST_OK),
			poison_evicted = poison_evicted,
			sentinel_kept  = sentinel_kept,
			twin_folded    = twin_folded,
		}
	}

	all_ok = (cases[0].laws_found == 2 && cases[0].resid_l1_end == 0 && cases[0].watchdog_ok) &&
	         (cases[1].laws_found == 2 && cases[1].watchdog_ok) &&
	         (cases[2].watchdog_ok && cases[2].poison_evicted && cases[2].sentinel_kept && cases[2].twin_folded) &&
	         (cases[3].laws_found == 0 && cases[3].watchdog_ok)
	return cases, all_ok
}
