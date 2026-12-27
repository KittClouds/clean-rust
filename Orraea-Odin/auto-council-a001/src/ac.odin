package auto_council

// ============================================================================
// AUTO-COUNCIL-A001 · Zero-Blueprint Self-Wiring Organ Council
//
// Starts from a uniform cold K=8 soup (ZERO hand-wired Fano blueprint, ZERO
// hardcoded world->topology mapping). Organs carve their own wiring graph:
//   - Relative Shapley (`credit_law.shapley_credit_exact_int` with fixed
//     relative ranking, curing the S3 additive-overshoot trap!)
//   - Forage-Law Q16 window hunter (`forage_law.compute_hyp_weights_q16`)
//   - Homeo-Law adaptive Schmitt hysteresis (`homeo_law.schmitt_step`)
//   - Directed residual-peel self-wiring (`GW -> PW` vs `PW -> GW`) with
//     metabolic rent regression back to K=2 cladding when V(Z) <= C_tx!
//   - Live unmodified `glasswing-phoenix-a001`, `phantomwing-a003`, `forage_law`,
//     `credit_law`, `homeo_law`, `palindromia-a002`, `perfect-cell-a001`.
//
// Zero floats, zero `do` in `src/*.odin`.
// Authority: proposed · Qualification: HOLD · Review: ai_only_self_audit
// ============================================================================

import pc  "../../perfect-cell-a001/src"
import phx "../../glasswing-phoenix-a001/src"
import pw  "../../phantomwing-a003/src"
import frg "../../forage_law/src"
import crd "../../credit_law/src"
import hm  "../../homeo_law/src"

SEEDS      :: 16
TICKS      :: 2048
EVAL_START :: 256
LATE_START :: 1536
SHAP_WIN   :: 64
N_WIN      :: 3

WIN_OFFSETS := [N_WIN]uint{0, 4, 8}

World_Kind :: enum u8 {
	W0_MAJ5_OFF4    = 0, // Specialist GW world (offset 4)
	W1_3XOR_OFF8    = 1, // Specialist Forage -> PW world (offset 8)
	W2_SPLIT_ASYM   = 2, // Split-Brain: MAJ5(0..4) XOR (b8 & b9) -> requires carving GW -> PW residual edge!
	W3_BOILING_FROG = 3, // Law A (b0^b1) -> Law B ((b0^b1)^(b2&b3)) at t=768 (75% overlap!)
	W4_PAIR_SHIFT   = 4, // Fast 2-bit XOR with abrupt flip at t=1024
	W5_NULL_CTRL    = 5, // True independent RNG -> MUST regress all edges to K=2 cladding!
}

Arch_Kind :: enum u8 {
	C0_FROZEN_COLD = 0, // Negative control: cold uniform K=8 forever, flat vote, no self-wiring
	C1_RAND_STATIC = 1, // Random static wiring (fixed at t=0, never adapts)
	C2_HAND_FANO   = 2, // Hand-wired parallel specialist council (relative Shapley, NO residual self-wiring)
	C3_AUTO_WIRED  = 3, // Zero-blueprint self-wiring: carves Vote vs Residual-Peel edges + regresses unused to K=2!
}

// Self-wired topology state carved by C3_AUTO_WIRED:
Edge_Mode :: enum u8 {
	CLAD_K2       = 0, // Regressed / insulating (no active edge)
	SPECIALIST_GW = 1, // Crystallized GW-dominant specialist path
	SPECIALIST_PW = 2, // Crystallized Forage -> PW path
	SPECIALIST_FP = 3, // Crystallized Fast-Pair path
	PEEL_GW_TO_PW = 4, // Crystallized directed residual peel: GW -> PW (y ^ p_gw)
	PEEL_PW_TO_GW = 5, // Crystallized directed residual peel: PW -> GW (y ^ p_pw)
}

Row :: struct {
	world:         World_Kind,
	arch:          Arch_Kind,
	acc_pm:        u32,
	late_pm:       u32,
	edge_counts:   [6]u32, // distribution of final carved Edge_Mode across the 16 seeds!
	mean_k_active: u32,    // mean final active conductance K (2 = regressed cladding, 112 = crystallized vein!)
	rewires:       u32,
}

eval_maj5 :: #force_inline proc "contextless" (s: u32) -> u8 {
	return 1 if pc.pc_popcnt16(u16(s & 0x1F)) >= 3 else 0
}

step_world :: proc "contextless" (w: World_Kind, t: int, rng, null_rng: ^u64) -> (x24: u32, y: u8) {
	x24 = u32(pc.pc_xorshift64(rng) & 0x00FF_FFFF)
	switch w {
	case .W0_MAJ5_OFF4:
		y = eval_maj5(x24 >> 4)
	case .W1_3XOR_OFF8:
		s := (x24 >> 8) & 63
		y = u8(((s >> 0) ~ (s >> 1) ~ (s >> 2)) & 1)
	case .W2_SPLIT_ASYM:
		// Split-Brain: MAJ5(bits 0..4) XOR (bit 8 & bit 9)
		m5 := eval_maj5(x24)
		q2 := u8(((x24 >> 8) & 1) & ((x24 >> 9) & 1))
		y = m5 ~ q2
	case .W3_BOILING_FROG:
		b0 := u8((x24 >> 0) & 1); b1 := u8((x24 >> 1) & 1)
		b2 := u8((x24 >> 2) & 1); b3 := u8((x24 >> 3) & 1)
		y = (b0 ~ b1) if t < 768 else ((b0 ~ b1) ~ (b2 & b3))
	case .W4_PAIR_SHIFT:
		y = u8(((x24 >> 0) ~ (x24 >> 1)) & 1)
		if t >= 1024 { y ~= 1 }
	case .W5_NULL_CTRL:
		y = u8(pc.pc_xorshift64(null_rng) & 1)
	}
	return x24, y
}

PW_Alg :: struct {
	obs_mask: u64,
	obs_y:    u64,
	votes:    [64]i8,
	rm_tt:    u64,
	solved:   bool,
	ticks:    u32,
}

pw_pred :: #force_inline proc "contextless" (n: ^PW_Alg, idx6: u8) -> (bit: u8, active: bool) {
	if !n.solved { return 0, false }
	return u8((n.rm_tt >> uint(idx6 & 63)) & 1), true
}

pw_upd :: proc "contextless" (n: ^PW_Alg, idx6: u8, y: u8, basis: ^[pw.PW4_RM2_MAX_BAS]u64, k_bas: int) {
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
			n.rm_tt = res.tt; n.solved = true; return
		}
		if res.inconsistent > 0 && res.obs_count >= 28 {
			bill: u64 = 0
			tt_n, ok_n := pw.pw4_solve_rm2_noisy1(n.obs_y, n.obs_mask, basis[:], k_bas, &bill)
			if ok_n { n.rm_tt = tt_n; n.solved = true }
		}
	}
}

build_rm2_basis :: proc "contextless" (basis: ^[pw.PW4_RM2_MAX_BAS]u64) -> int {
	pins: [6]u64
	for p in 0 ..< 6 {
		m: u64 = 0
		for row_i in uint(0) ..< 64 {
			if ((row_i >> uint(p)) & 1) != 0 { m |= (u64(1) << row_i) }
		}
		pins[p] = m
	}
	return pw.pw4_build_rm2_basis(pins[:], 6, ~u64(0), basis)
}

// Fixed Relative Shapley Vote (cures S3 additive-overshoot trap!):
// Uses `argmax(phi)` when one specialist clearly dominates, or relative `(phi[j] - min_phi)` weights!
relative_shapley_pick :: proc "contextless" (phi: []int, preds: []i32) -> (y: u8, best_org: int) {
	min_p := phi[0]
	best_p := phi[0]
	best_org = 0
	for j in 1 ..< len(phi) {
		if phi[j] < min_p  { min_p = phi[j] }
		if phi[j] > best_p { best_p = phi[j]; best_org = j }
	}
	if preds[best_org] != 0 && best_p > min_p {
		return (1 if preds[best_org] > 0 else 0), best_org
	}
	sum: i32 = 0
	for j in 0 ..< len(phi) {
		w := i32(phi[j] - min_p + 1)
		sum += w * preds[j]
	}
	return (1 if sum >= 0 else 0), best_org
}

Auto_Scratch :: struct {
	gw_main: phx.PHX_Poly_Escalator_V3,
	gw_res:  phx.PHX_Poly_Escalator_V3, // candidate PW -> GW residual peel organ
	pw_win:  [N_WIN]PW_Alg,
	pw_res:  [N_WIN]PW_Alg,             // candidate GW -> PW residual peel organ
}

run_cell :: proc(w: World_Kind, arch: Arch_Kind, sc: ^Auto_Scratch) -> Row {
	row := Row{world = w, arch = arch}
	basis: [pw.PW4_RM2_MAX_BAS]u64
	k_bas := build_rm2_basis(&basis)
	hits, tot, lhits, ltot: u64
	k_sum: u64

	for seed in u64(0) ..< SEEDS {
		w_rng := 0xAC01_0001 ~ (u64(w) * 0x9E37_79B9_7F4A_7C15) ~ ((seed + 1) * 0xD1B5_4A32_D192_ED03)
		n_rng := 0xAC01_BEEF ~ (u64(w) * 0x2545_F491_4F6C_DD1D) ~ ((seed + 1) * 0x94D0_49BB_1331_11EB)
		if w_rng == 0 { w_rng = 1 }; if n_rng == 0 { n_rng = 1 }

		phx.phx_pe3_reset(&sc.gw_main, true, 160, 256)
		phx.phx_pe3_reset(&sc.gw_res,  true, 160, 256)
		for wi in 0 ..< N_WIN { sc.pw_win[wi] = {}; sc.pw_res[wi] = {} }

		pair_lut: [4]u8; pair_seen: [4]bool
		win_loss: [N_WIN]int
		res_win_loss: [N_WIN]int
		act_win: u8 = 0
		res_win: u8 = 0

		// Conductance K starts uniform cold K=8 (ZERO Fano blueprint!)
		k_active: i32 = 8
		mode := Edge_Mode.CLAD_K2
		if arch == .C1_RAND_STATIC {
			// Fixed random wiring chosen blindly at t=0
			pick := u32(pc.pc_xorshift64(&n_rng)) & 3
			act_win = u8(pick % N_WIN)
			mode = Edge_Mode(1 + (pick & 3))
		}

		// 5 candidate organs in Shapley court (0=GW, 1=PW, 2=FastPair, 3=PEEL_GW->PW, 4=PEEL_PW->GW)
		buf_p: [5][SHAP_WIN]i32
		buf_y: [SHAP_WIN]i32
		buf_at := 0
		phi: [5]int = {1, 1, 1, 1, 1}
		cred_r: crd.Receipt
		n_org := 5 if arch == .C3_AUTO_WIRED else 3

		// Sliding 64-tick accuracy for each of the 5 candidate pathways (for rent-gated crystallization!)
		win_hits: [5]u64
		pw_schm := hm.start(0)

		for t in 0 ..< TICKS {
			x24, y := step_world(w, t, &w_rng, &n_rng)
			y_pm1: i32 = 1 if y != 0 else -1

			// ---- Strictly Causal Predictions from All Candidate Organs BEFORE Seeing `y` ----
			p_org: [5]i32
			// 0: Glasswing
			g_bit: u8 = 1 if phx.phx_pe3_predict_pm1(&sc.gw_main, x24) > 0 else 0
			p_org[0] = 1 if g_bit != 0 else -1

			// 1: Phantomwing on active Forage window
			idx_pw := u8((x24 >> WIN_OFFSETS[act_win]) & 63)
			pw_b, pw_ok := pw_pred(&sc.pw_win[act_win], idx_pw)
			p_org[1] = (1 if pw_b != 0 else -1) if pw_ok else 0

			// 2: Fast-Pair reflex
			fp_idx := u32(x24 & 3)
			if pair_seen[fp_idx] { p_org[2] = 1 if pair_lut[fp_idx] != 0 else -1 }

			// 3: Candidate directed residual edge GW -> PW (PW predicts residual y ^ g_bit!)
			idx_res := u8((x24 >> WIN_OFFSETS[res_win]) & 63)
			pr_b, pr_ok := pw_pred(&sc.pw_res[res_win], idx_res)
			if pr_ok {
				comb := g_bit ~ pr_b
				p_org[3] = 1 if comb != 0 else -1
			}

			// 4: Candidate directed residual edge PW -> GW (GW predicts residual y ^ pw_b!)
			if pw_ok {
				gr_b: u8 = 1 if phx.phx_pe3_predict_pm1(&sc.gw_res, x24) > 0 else 0
				comb := pw_b ~ gr_b
				p_org[4] = 1 if comb != 0 else -1
			}

			// ---- Decision Policy per Architecture ----
			final_y: u8 = 0
			switch arch {
			case .C0_FROZEN_COLD:
				s := p_org[0] + p_org[1] + p_org[2]
				final_y = 1 if s >= 0 else 0
			case .C1_RAND_STATIC:
				pick_idx := int(mode) - 1
				if pick_idx >= 0 && pick_idx < 3 && p_org[pick_idx] != 0 {
					final_y = 1 if p_org[pick_idx] > 0 else 0
				} else {
					final_y = g_bit
				}
			case .C2_HAND_FANO:
				final_y, _ = relative_shapley_pick(phi[:3], p_org[:3])
			case .C3_AUTO_WIRED:
				if mode == .CLAD_K2 {
					// Cold/sleeping: use relative Shapley over whatever is awake
					final_y, _ = relative_shapley_pick(phi[:5], p_org[:5])
				} else {
					idx := int(mode) - 1
					if idx >= 0 && idx < 5 && p_org[idx] != 0 {
						final_y = 1 if p_org[idx] > 0 else 0
					} else {
						final_y, _ = relative_shapley_pick(phi[:5], p_org[:5])
					}
				}
			}

			if t >= EVAL_START {
				tot += 1
				if final_y == y { hits += 1 }
			}
			if t >= LATE_START {
				ltot += 1
				if final_y == y { lhits += 1 }
			}

			// ---- Causal Post-Tick Updates ----
			_ = phx.phx_pe3_step(&sc.gw_main, x24, int(y_pm1))
			pair_lut[fp_idx] = y; pair_seen[fp_idx] = true

			// Forage probes all 3 windows for PW (C2 and C3; C0/C1 stay static!)
			for wi in 0 ..< N_WIN {
				if (arch == .C0_FROZEN_COLD || arch == .C1_RAND_STATIC) && wi != int(act_win) { continue }
				idx6 := u8((x24 >> WIN_OFFSETS[wi]) & 63)
				pb, pok := pw_pred(&sc.pw_win[wi], idx6)
				if pok {
					if pb != y { win_loss[wi] += 1 }
				} else {
					win_loss[wi] += 1
				}
				pw_upd(&sc.pw_win[wi], idx6, y, &basis, k_bas)

				// C3_AUTO_WIRED: also let candidate GW -> PW residual edge train once GW locks (phase >= 1)!
				if arch == .C3_AUTO_WIRED && sc.gw_main.phase >= 1 {
					r_y := y ~ g_bit
					rb, rok := pw_pred(&sc.pw_res[wi], idx6)
					if rok {
						if rb != r_y { res_win_loss[wi] += 1 }
					} else {
						res_win_loss[wi] += 1
					}
					pw_upd(&sc.pw_res[wi], idx6, r_y, &basis, k_bas)
				}
			}

			// Candidate PW -> GW residual edge
			if arch == .C3_AUTO_WIRED && pw_ok {
				r_y := y ~ pw_b
				_ = phx.phx_pe3_step(&sc.gw_res, x24, 1 if r_y != 0 else -1)
			}

			// Forage Q16 window selection every 16 ticks
			if (arch == .C2_HAND_FANO || arch == .C3_AUTO_WIRED) && (t & 15) == 15 {
				ws: [N_WIN]int
				_, bw, _ := frg.compute_hyp_weights_q16(win_loss[:], 512, false, ws[:])
				if bw >= 0 && bw < N_WIN { act_win = u8(bw) }
				for wi in 0 ..< N_WIN { win_loss[wi] = win_loss[wi] >> 1 }

				if arch == .C3_AUTO_WIRED {
					rws: [N_WIN]int
					_, rbw, _ := frg.compute_hyp_weights_q16(res_win_loss[:], 512, false, rws[:])
					if rbw >= 0 && rbw < N_WIN { res_win = u8(rbw) }
					for wi in 0 ..< N_WIN { res_win_loss[wi] = res_win_loss[wi] >> 1 }
				}
			}

			// Homeo-Law adaptive Schmitt hysteresis detects Boiling Frog / regime shift on PW!
			if (arch == .C2_HAND_FANO || arch == .C3_AUTO_WIRED) && pw_ok {
				is_err := 1 if (pw_b != y) else 0
				if hm.schmitt_step(&pw_schm, is_err, 40, true) && pw_schm.current == 1 {
					for wi in 0 ..< N_WIN { sc.pw_win[wi] = {}; win_loss[wi] = 0 }
					pw_schm = hm.start(0)
					row.rewires += 1
				}
			}

			// Track 64-tick sliding accuracy for rent-gated self-wiring!
			for j in 0 ..< 5 {
				hit_j := (p_org[j] == y_pm1)
				win_hits[j] = (win_hits[j] << 1) | u64(hit_j)
				buf_p[j][buf_at] = p_org[j]
			}
			buf_y[buf_at] = y_pm1
			buf_at += 1
			if buf_at == SHAP_WIN { buf_at = 0 }

			// Exact integer Shapley credit + Self-Wiring Conductance Crystallization / Regression!
			if (arch == .C2_HAND_FANO || arch == .C3_AUTO_WIRED) && t >= SHAP_WIN && (t & 31) == 31 {
				if n_org == 3 {
					sl := [3][]i32{buf_p[0][:], buf_p[1][:], buf_p[2][:]}
					cred_r = crd.shapley_credit_exact_int(sl[:], buf_y[:], phi[:3], cred_r)
				} else {
					sl := [5][]i32{buf_p[0][:], buf_p[1][:], buf_p[2][:], buf_p[3][:], buf_p[4][:]}
					cred_r = crd.shapley_credit_exact_int(sl[:], buf_y[:], phi[:5], cred_r)
				}

				if arch == .C3_AUTO_WIRED && t >= 128 {
					// Rent-gated self-wiring: only crystallize an edge if its 64-tick accuracy beats chance + rent (>= 44/64 = 68.75%)!
					// Residual edges pay a small extra rent (+3 ticks over best single organ) so they ONLY crystallize when genuinely needed!
					best_single_h := u32(0)
					best_single_j := -1
					for j in 0 ..< 3 {
						h := pc.pc_popcnt16(u16(win_hits[j] & 0xFFFF)) +
						     pc.pc_popcnt16(u16((win_hits[j] >> 16) & 0xFFFF)) +
						     pc.pc_popcnt16(u16((win_hits[j] >> 32) & 0xFFFF)) +
						     pc.pc_popcnt16(u16((win_hits[j] >> 48) & 0xFFFF))
						if h > best_single_h { best_single_h = h; best_single_j = j }
					}
					best_res_h := u32(0)
					best_res_j := -1
					for j in 3 ..< 5 {
						h := pc.pc_popcnt16(u16(win_hits[j] & 0xFFFF)) +
						     pc.pc_popcnt16(u16((win_hits[j] >> 16) & 0xFFFF)) +
						     pc.pc_popcnt16(u16((win_hits[j] >> 32) & 0xFFFF)) +
						     pc.pc_popcnt16(u16((win_hits[j] >> 48) & 0xFFFF))
						if h > best_res_h { best_res_h = h; best_res_j = j }
					}

					next_mode := Edge_Mode.CLAD_K2
					if best_res_j >= 0 && best_res_h >= 44 && best_res_h >= best_single_h + 3 {
						next_mode = Edge_Mode(best_res_j + 1)
						k_active = 112 // Crystallized residual vein!
					} else if best_single_j >= 0 && best_single_h >= 44 {
						next_mode = Edge_Mode(best_single_j + 1)
						k_active = 112 // Crystallized specialist vein!
					} else {
						// Nothing earns its rent -> REGRESS ALL EDGES TO K=2 CLADDING!
						next_mode = .CLAD_K2
						k_active = 2
					}
					if next_mode != mode {
						mode = next_mode
						row.rewires += 1
					}
				}
			}
		}
		row.edge_counts[mode] += 1
		k_sum += u64(k_active)
	}

	row.acc_pm        = pc.pc_permille(hits, tot)
	row.late_pm       = pc.pc_permille(lhits, ltot)
	row.mean_k_active = u32(k_sum / SEEDS)
	return row
}

// Direct verification of the S3 Relative Shapley fix on Correlated Gang vs Lone Genius!
verify_s3_relative_shapley :: proc() -> (flat_pm, old_pos_pm, rel_shap_pm: u32) {
	fh, oh, rh, tot: u64
	for seed in u64(0) ..< SEEDS {
		rng := 0x5300_0001 ~ ((seed + 1) * 0xD1B5_4A32_D192_ED03)
		buf_p: [4][64]i32; buf_y: [64]i32; buf_at := 0
		phi: [4]int = {1, 1, 1, 1}
		cred_r: crd.Receipt
		for t in 0 ..< 1024 {
			x := u32(pc.pc_xorshift64(&rng) & 7)
			b0 := u8((x >> 0) & 1); b1 := u8((x >> 1) & 1); b2 := u8((x >> 2) & 1)
			y := u8(1) if (b0 + b1 + b2) >= 2 else 0
			y_pm1: i32 = 1 if y != 0 else -1
			g_pm1: i32 = 1 if b0 != 0 else -1
			p := [4]i32{g_pm1, g_pm1, g_pm1, y_pm1}

			flat_y: u8 = 1 if (p[0] + p[1] + p[2] + p[3]) >= 0 else 0
			old_s: i32 = 0
			for j in 0 ..< 4 { if phi[j] > 0 { old_s += i32(phi[j]) * p[j] } }
			old_y: u8 = 1 if old_s >= 0 else 0
			rel_y, _ := relative_shapley_pick(phi[:], p[:])

			if t >= 128 {
				tot += 1
				if flat_y == y { fh += 1 }
				if old_y  == y { oh += 1 }
				if rel_y  == y { rh += 1 }
			}
			for j in 0 ..< 4 { buf_p[j][buf_at] = p[j] }
			buf_y[buf_at] = y_pm1
			buf_at += 1
			if buf_at == 64 { buf_at = 0 }
			if t >= 64 && (t & 31) == 31 {
				sl := [4][]i32{buf_p[0][:], buf_p[1][:], buf_p[2][:], buf_p[3][:]}
				cred_r = crd.shapley_credit_exact_int(sl[:], buf_y[:], phi[:], cred_r)
			}
		}
	}
	return pc.pc_permille(fh, tot), pc.pc_permille(oh, tot), pc.pc_permille(rh, tot)
}
