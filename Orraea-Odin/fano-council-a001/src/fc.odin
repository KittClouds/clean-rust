package fano_council

// ============================================================================
// FANO-COUNCIL-A001 · 7-Organ Complementary Fano PG(2,2) Council
//
// 7 distinct seats on the Fano plane (1 Glasswing, 1 Phantomwing, + 5 complements):
//   Seat 0: Glasswing V3   (`glasswing-phoenix-a001` PHX_Poly_Escalator_V3) -> Maj5 + Skew LTF
//   Seat 1: Phantomwing V4 (`phantomwing-a003` pw4_solve_rm2, ZERO LUT fallback!) -> Bent + 3-XOR
//   Seat 2: Forage-Law     (`forage_law` compute_hyp_weights_q16 + CUSUM Monitor) -> 6b window hunt + drift
//   Seat 3: Credit-Law     (`credit_law` shapley_credit_exact_int) -> exact Shapley coalition credit
//   Seat 4: Holonomia      (`holonomia-a001` Gauge_Z256 Stokes perimeter) -> crater- & camo-proof routing
//   Seat 5: Palindromia V2 (`palindromia-a002` pack/evolve/reverse/unpack) -> zero-shadow A->B->A fossil
//   Seat 6: Fast-Pair      (Perfect Cell 2-bit reflex) -> instant cold-start & abrupt flip
//
// Zero floats, zero `do`, zero `/` or `%` in `src/*.odin`.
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

TICKS      :: 2048
EVAL_START :: 256
LATE_START :: 1536
SEEDS      :: 16
SHAP_WIN   :: 64  // exact Shapley evaluation window (<= 256)
N_WINDOWS  :: 3   // candidate 6-bit windows on the 24-bit bus: offsets {0, 4, 8}
PAL_HORIZ  :: u32(16)

WIN_OFFSETS := [N_WINDOWS]uint{0, 4, 8}

World_Kind :: enum u8 {
	W0_MAJ5_OFF4  = 0, // 5-bit majority hidden at bus offset 4
	W1_SKEW_OFF8  = 1, // Skewed LTF 4a+2b+c+d+e>=5 hidden at bus offset 8
	W2_BENT_OFF4  = 2, // 6-bit quadratic bent hidden at bus offset 4 (Forage -> PW -> Credit!)
	W3_3XOR_OFF8  = 3, // Pure 3-way parity hidden at bus offset 8 (Forage -> PW -> Credit!)
	W4_PAIR_SHIFT = 4, // 2-bit XOR at offset 0 that abruptly flips at t=1024
	W5_ABA_PALIN  = 5, // W2_BENT (0..767) -> W3_3XOR (768..1407) -> W2_BENT (1408..2047)
	W6_CRATER_CAMO = 6, // W2_BENT_OFF4 under 6x6 interior crater wipes + 99.6% RAM camouflage!
	W7_NULL_CTRL  = 7, // True independent RNG (~500 pm binary negative control)
}

Ablation_Kind :: enum u8 {
	A0_FULL_FANO7   = 0, // All 7 complementary seats active
	A1_NO_GLASSWING = 1, // Drops Seat 0 (Glasswing Poly V3)
	A2_NO_PHANTOM   = 2, // Drops Seat 1 (Phantomwing RM2)
	A3_NO_FORAGE    = 3, // Drops Seat 2 (Forage window hunt -> stuck at offset 0!)
	A4_NO_CREDIT    = 4, // Drops Seat 3 (Credit Shapley -> flat vote!)
	A5_NO_HOLONOMIA = 5, // Drops Seat 4 (Holonomia Z256 Stokes -> bare 1B register!)
	A6_NO_PALIN     = 6, // Drops Seat 5 (Palindromia fossil vault -> relearn A from scratch!)
}

Row :: struct {
	world:        World_Kind,
	abl:          Ablation_Kind,
	acc_pm:       u32, // ticks 256..2047
	late_pm:      u32, // ticks 1536..2047
	ret_pm:       u32, // W5_ABA first 128 ticks of A-return (1408..1535)
	pw_solves:    u32, // pure algebraic RM(2) exact solves (zero LUT fallback!)
	pal_rewinds:  u32, // verified zero-shadow Palindromia fossil recalls
	holo_reads:   u32, // Holonomia Stokes perimeter reads surviving crater wipes
	shap_calls:   u32, // exact integer Shapley credit calls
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

step_world :: proc "contextless" (w: World_Kind, t: int, rng, null_rng: ^u64) -> (x24: u32, y: u8) {
	x24 = u32(pc.pc_xorshift64(rng) & 0x00FF_FFFF)
	switch w {
	case .W0_MAJ5_OFF4:
		s := (x24 >> 4) & 0x1F
		y = 1 if pc.pc_popcnt16(u16(s)) >= 3 else 0
	case .W1_SKEW_OFF8:
		s := (x24 >> 8) & 0x1F
		b0 := int((s >> 0) & 1); b1 := int((s >> 1) & 1); b2 := int((s >> 2) & 1)
		b3 := int((s >> 3) & 1); b4 := int((s >> 4) & 1)
		y = 1 if (4*b0 + 2*b1 + b2 + b3 + b4) >= 5 else 0
	case .W2_BENT_OFF4, .W6_CRATER_CAMO:
		y = eval_bent6((x24 >> 4) & 63)
	case .W3_3XOR_OFF8:
		y = eval_3xor6((x24 >> 8) & 63)
	case .W4_PAIR_SHIFT:
		y = u8(((x24 >> 0) ~ (x24 >> 1)) & 1)
		if t >= 1024 { y ~= 1 }
	case .W5_ABA_PALIN:
		if t < 768 || t >= 1408 {
			y = eval_bent6((x24 >> 4) & 63)
		} else {
			y = eval_3xor6((x24 >> 8) & 63)
		}
	case .W7_NULL_CTRL:
		y = u8(pc.pc_xorshift64(null_rng) & 1)
	}
	return x24, y
}

// Pure algebraic Phantomwing RM(2) node — ZERO obs_y lookup fallback!
// If RM(2) has not found a consistent algebraic polynomial, it ABSTAINS (0 in {-1, 0, +1}).
PW_Alg_Node :: struct {
	obs_mask: u64,
	obs_y:    u64,
	rm_tt:    u64,
	solved:   bool,
	ticks:    u32,
}

pw_alg_predict_pm1 :: #force_inline proc "contextless" (n: ^PW_Alg_Node, idx6: u8) -> i32 {
	if !n.solved { return 0 } // honest abstention!
	return 1 if ((n.rm_tt >> uint(idx6 & 63)) & 1) != 0 else -1
}

pw_alg_update :: proc "contextless" (n: ^PW_Alg_Node, idx6: u8, y: u8, basis: ^[pw.PW4_RM2_MAX_BAS]u64, k_bas: int) -> bool {
	k := uint(idx6 & 63)
	bit := u64(1) << k
	n.obs_mask |= bit
	if (y & 1) != 0 { n.obs_y |= bit } else { n.obs_y &= ~bit }
	n.ticks += 1
	if !n.solved && n.ticks >= 32 && (n.ticks & 15) == 0 {
		res := pw.pw4_solve_rm2(n.obs_y, n.obs_mask, basis[:], k_bas)
		if res.inconsistent == 0 && res.obs_count >= 24 && res.rank >= 18 {
			n.rm_tt  = res.tt
			n.solved = true
			return true
		}
	}
	return false
}

// Zero-shadow Palindromia V2 reversible fossil slot (stores ONLY evolved pal.Planes + window tag!)
Pal_Fossil :: struct {
	evolved: pal.Planes, // 32 B reversible evolved grid (NO plaintext truth table!)
	win_id:  u8,
	valid:   bool,
}

Council_Scratch :: struct {
	gw:       phx.PHX_Poly_Escalator_V3,
	pw_win:   [N_WINDOWS]PW_Alg_Node, // Forage probes candidate windows; only active window predicts
	fossils:  [4]Pal_Fossil,
	holo:     hol.Gauge_Z256,
}

run_cell :: proc (w: World_Kind, abl: Ablation_Kind, sc: ^Council_Scratch) -> Row {
	row := Row{world = w, abl = abl}

	use_gw    := (abl != .A1_NO_GLASSWING)
	use_pw    := (abl != .A2_NO_PHANTOM)
	use_frg   := (abl != .A3_NO_FORAGE)
	use_crd   := (abl != .A4_NO_CREDIT)
	use_hol   := (abl != .A5_NO_HOLONOMIA)
	use_pal   := (abl != .A6_NO_PALIN)

	// Build exact 6-variable RM(2) basis once (22 basis columns over 64-row truth table)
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
		w_rng := 0xFC07_0001 ~ (u64(w) * 0x9E37_79B9_7F4A_7C15) ~ ((seed + 1) * 0xD1B5_4A32_D192_ED03)
		n_rng := 0xFC07_BEEF ~ (u64(w) * 0x2545_F491_4F6C_DD1D) ~ ((seed + 1) * 0x94D0_49BB_1331_11EB)
		c_rng := 0xFC07_C050 ~ (u64(abl) * 0x517C_C1B7_2722_0A95) ~ ((seed + 1) * 0xBF58_476D_1CE4_E5B9)
		if w_rng == 0 { w_rng = 1 }; if n_rng == 0 { n_rng = 1 }; if c_rng == 0 { c_rng = 1 }

		phx.phx_pe3_reset(&sc.gw, true, 160, 256)
		for i in 0 ..< N_WINDOWS { sc.pw_win[i] = {} }
		for i in 0 ..< 4 { sc.fossils[i] = {} }
		n_fossils := 0

		// Seat 4: Holonomia Z256 Stokes perimeter flux (or bare 1-byte reg) holds active Forage window ID!
		sc.holo = {}
		bare_win: u8 = 0

		// Seat 2: Forage-Law window loss tracker + CUSUM drift monitor
		win_loss: [N_WINDOWS]int
		frg_mon: frg.Monitor

		// Seat 6: Fast-Pair online reflex (2-bit XOR on bits 0..1)
		pair_lut: [4]u8; pair_seen: [4]bool

		// Seat 3: Credit-Law exact Shapley ring buffer for 4 predicting organs:
		//   organ 0 = Glasswing, organ 1 = Phantomwing, organ 2 = Fast-Pair, organ 3 = Palindromia Fossil
		buf_p:  [4][SHAP_WIN]i32
		buf_y:  [SHAP_WIN]i32
		buf_at: int = 0
		phi:    [4]int = {1, 1, 1, 1}
		cred_r: crd.Receipt

		// Active rewound Palindromia fossil cache (populated ONLY by paying reverse_lin2x2!)
		pal_active := false
		pal_tt: u64 = 0
		pal_win: u8 = 0
		pal_err_streak := 0
		pw_err_streak  := 0

		for t in 0 ..< TICKS {
			x24, y := step_world(w, t, &w_rng, &n_rng)
			y_pm1: i32 = 1 if y != 0 else -1

			// ---- W6_CRATER_CAMO: Wipe entire 6x6 interior crater + 99.6% RAM camouflage every 16th tick! ----
			if w == .W6_CRATER_CAMO && ((t & 15) == 7) {
				if use_hol {
					_ = hol.z256_wipe_crater_interior(&sc.holo, 3, 8, 3, 8, 0)
					hol.z256_camouflage_tick(&sc.holo, &c_rng)
				} else {
					bare_win = 0 // crater wipes unprotected interior register!
				}
			}

			// ---- Read Active Window ID via Seat 4 (Holonomia Stokes Perimeter) ----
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

			// ---- Strictly Causal Predictions from the 4 Predicting Seats BEFORE Seeing `y` ----
			p_org: [4]i32
			// Organ 0: Glasswing Poly V3
			if use_gw {
				p_org[0] = i32(phx.phx_pe3_predict_pm1(&sc.gw, x24))
			}
			// Organ 1: Phantomwing RM(2) on Forage-selected 6-bit window (ZERO LUT fallback!)
			if use_pw {
				idx6 := u8((x24 >> WIN_OFFSETS[act_win]) & 63)
				p_org[1] = pw_alg_predict_pm1(&sc.pw_win[act_win], idx6)
			}
			// Organ 2: Fast-Pair reflex (offset 0, bits 0..1)
			p_idx := u32(x24 & 3)
			if pair_seen[p_idx] {
				p_org[2] = 1 if pair_lut[p_idx] != 0 else -1
			}
			// Organ 3: Palindromia V2 rewound fossil (only active after verified reverse_lin2x2!)
			if use_pal && pal_active {
				f_idx6 := u8((x24 >> WIN_OFFSETS[pal_win]) & 63)
				p_org[3] = 1 if ((pal_tt >> uint(f_idx6 & 63)) & 1) != 0 else -1
			}

			// ---- Seat 3: Credit-Law Shapley-Weighted Council Vote (vs Flat Vote Ablation) ----
			score_sum: i32 = 0
			if use_crd {
				// Pick/weight by positive exact Shapley credit phi[j]!
				for j in 0 ..< 4 {
					if phi[j] > 0 && p_org[j] != 0 {
						score_sum += i32(phi[j]) * p_org[j]
					}
				}
				if score_sum == 0 {
					for j in 0 ..< 4 { score_sum += p_org[j] }
				}
			} else {
				// Ablation A4_NO_CREDIT: flat unweighted Fano vote!
				for j in 0 ..< 4 { score_sum += p_org[j] }
			}
			final_y: u8 = 1 if score_sum >= 0 else 0

			if t >= EVAL_START {
				tot += 1
				if final_y == y { hits += 1 }
			}
			if t >= LATE_START {
				ltot += 1
				if final_y == y { lhits += 1 }
			}
			if w == .W5_ABA_PALIN && t >= 1408 && t < 1536 {
				rtot += 1
				if final_y == y { rhits += 1 }
			}

			// ---- Post-Tick Causal Feedback & Organ Updates ----
			// 1. Seat 0: Glasswing update
			if use_gw {
				_ = phx.phx_pe3_step(&sc.gw, x24, int(y_pm1))
			}
			// 2. Seat 6: Fast-Pair update
			pair_lut[p_idx] = y; pair_seen[p_idx] = true

			// 3. Seat 1 + Seat 2: Forage evaluates all 3 candidate 6-bit windows & Phantomwing solves RM(2)
			if use_pw {
				for wi in 0 ..< N_WINDOWS {
					if !use_frg && wi != 0 { continue }
					idx6 := u8((x24 >> WIN_OFFSETS[wi]) & 63)
					pred_w := pw_alg_predict_pm1(&sc.pw_win[wi], idx6)
					if sc.pw_win[wi].solved {
						if pred_w != y_pm1 { win_loss[wi] += 1 }
					} else {
						win_loss[wi] += 1 // unsolved windows pay mild exploration loss
					}
					if pw_alg_update(&sc.pw_win[wi], idx6, y, &basis, k_bas) {
						row.pw_solves += 1
						// Seat 5: Archive newly solved RM(2) polynomial into zero-shadow Palindromia V2 vault!
						if use_pal && n_fossils < 4 {
							raw_p := p2.pack_vault_8x8(sc.pw_win[wi].rm_tt)
							evo_p := p2.evolve_lin2x2(raw_p, 0, PAL_HORIZ)
							sc.fossils[n_fossils] = Pal_Fossil{evolved = evo_p, win_id = u8(wi), valid = true}
							n_fossils += 1
						}
					}
				}
			}

			// Seat 2: Forage-Law Bayesian Q16 window selection every 16 ticks -> commit via Seat 4 (TwinTsugi)!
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
				// Gentle decay on window losses so Forage can follow regime shifts!
				for wi in 0 ..< N_WINDOWS { win_loss[wi] = win_loss[wi] >> 1 }
			}

			// Seat 2 CUSUM + Seat 5 Palindromia V2 shift detection & zero-shadow fossil resurrection!
			if use_pw && sc.pw_win[act_win].solved {
				if p_org[1] != y_pm1 { pw_err_streak += 1 } else { pw_err_streak = 0 }
				if pw_err_streak >= 6 {
					// World shifted! Reset PW nodes and probe zero-shadow Palindromia fossils first!
					for wi in 0 ..< N_WINDOWS { sc.pw_win[wi] = {}; win_loss[wi] = 0 }
					pw_err_streak = 0
					if use_pal && n_fossils > 0 {
						// Rewind each zero-shadow fossil via reverse_lin2x2 and check immediate match!
						for fi in 0 ..< n_fossils {
							if !sc.fossils[fi].valid { continue }
							rev_p := p2.reverse_lin2x2(sc.fossils[fi].evolved, u64(PAL_HORIZ), PAL_HORIZ)
							w64, ok := p2.unpack_vault_8x8(rev_p)
							if ok {
								f_idx6 := u8((x24 >> WIN_OFFSETS[sc.fossils[fi].win_id]) & 63)
								fp := u8((w64 >> uint(f_idx6 & 63)) & 1)
								if fp == y {
									pal_tt = w64
									pal_win = sc.fossils[fi].win_id
									pal_active = true
									pal_err_streak = 0
									row.pal_rewinds += 1
									break
								}
							}
						}
					}
				}
			}
			if pal_active {
				if p_org[3] != y_pm1 { pal_err_streak += 1 } else { pal_err_streak = 0 }
				if pal_err_streak >= 4 { pal_active = false }
			}

			// Forage CUSUM step on council error
			_ = frg.step(&frg_mon, 16 if final_y != y else 0)

			// Seat 3: Record into Shapley ring buffer & compute exact integer Shapley credit every 32 ticks!
			for j in 0 ..< 4 { buf_p[j][buf_at] = p_org[j] }
			buf_y[buf_at] = y_pm1
			buf_at += 1
			if buf_at == SHAP_WIN { buf_at = 0 }

			if use_crd && t >= SHAP_WIN && (t & 31) == 31 {
				slices := [4][]i32{buf_p[0][:], buf_p[1][:], buf_p[2][:], buf_p[3][:]}
				cred_r = crd.shapley_credit_exact_int(slices[:], buf_y[:], phi[:], cred_r)
				row.shap_calls += 1
			}
		}
	}

	row.acc_pm  = pc.pc_permille(hits, tot)
	row.late_pm = pc.pc_permille(lhits, ltot)
	if rtot > 0 { row.ret_pm = pc.pc_permille(rhits, rtot) }
	return row
}
