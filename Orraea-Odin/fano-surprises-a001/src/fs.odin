package fano_surprises

// ============================================================================
// FANO-SURPRISES-A001 · Hunting for Genuine Emergent & Counterintuitive Behavior
//   S1: Split-Brain Residual Cascade (S1A hard 50/50 MAJ5^BENT6 & S1B 75/25 MAJ5^(b8&b9))
//       Tests GW->PW vs PW->GW order non-commutativity!
//   S2: The Gaslighter (flip y_obs ONLY when GW and PW disagree; sweep lie rate 0..100%)
//   S3: Correlated Gang (3 identical 75% shortcuts) vs 1 Lone Genius (100% exact)
//       Tests Flat Majority Vote vs `credit_law.shapley_credit_exact_int`!
//   S4: The Boiling Frog (Law A -> Law B with 75% overlap; accuracy dips 1000->750)
//       Tests NO_RESET vs STREAK_3 vs `homeo.Schmitt` vs `forage_law.Monitor` CUSUM!
//
// Live-imports unmodified house tiles. Zero floats, zero `do` in `src/*.odin`.
// Authority: proposed · Qualification: HOLD · Review: ai_only_self_audit
// ============================================================================

import pc  "../../perfect-cell-a001/src"
import phx "../../glasswing-phoenix-a001/src"
import pw  "../../phantomwing-a003/src"
import frg "../../forage_law/src"
import crd "../../credit_law/src"
import hm  "../../homeo_law/src"

SEEDS :: 16
TICKS :: 2048

eval_maj5 :: #force_inline proc "contextless" (s: u32) -> u8 {
	return 1 if pc.pc_popcnt16(u16(s & 0x1F)) >= 3 else 0
}

eval_bent6 :: #force_inline proc "contextless" (s: u32) -> u8 {
	b0 := u8((s >> 0) & 1); b1 := u8((s >> 1) & 1)
	b2 := u8((s >> 2) & 1); b3 := u8((s >> 3) & 1)
	b4 := u8((s >> 4) & 1); b5 := u8((s >> 5) & 1)
	return (b0 & b1) ~ (b2 & b3) ~ (b4 & b5)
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

// ============================================================================
// S1 · Split-Brain Residual Cascade & Order Non-Commutativity
//   hard_split = true  -> y = MAJ5(0..4) ^ BENT6(8..13)  (exact 50/50 marginals!)
//   hard_split = false -> y = MAJ5(0..4) ^ (b8 & b9)     (75/25 asymmetric split!)
// ============================================================================
S1_Mode :: enum u8 { SOLO_GW, SOLO_PW, VOTE_LIN, RESID_GW_TO_PW, RESID_PW_TO_GW }

S1_Row :: struct {
	mode:      S1_Mode,
	acc_pm:    u32,
	late_pm:   u32,
	pw_solves: u32,
}

run_s1 :: proc(hard_split: bool, mode: S1_Mode, pe: ^phx.PHX_Poly_Escalator_V3) -> S1_Row {
	row := S1_Row{mode = mode}
	basis: [pw.PW4_RM2_MAX_BAS]u64
	k_bas := build_rm2_basis(&basis)
	hits, tot, lhits, ltot: u64

	for seed in u64(0) ..< SEEDS {
		rng := 0x5100_0001 ~ (u64(hard_split) * 0x9E37_79B9_7F4A_7C15) ~ ((seed + 1) * 0xD1B5_4A32_D192_ED03)
		phx.phx_pe3_reset(pe, true, 160, 256)
		pwn: PW_Alg

		for t in 0 ..< TICKS {
			x24 := u32(pc.pc_xorshift64(&rng) & 0x00FF_FFFF)
			m5 := eval_maj5(x24)
			q_part := eval_bent6(x24 >> 8) if hard_split else u8(((x24 >> 8) & 1) & ((x24 >> 9) & 1))
			y := m5 ~ q_part
			idx6 := u8((x24 >> 8) & 63)

			g_bit: u8 = 1 if phx.phx_pe3_predict_pm1(pe, x24) > 0 else 0
			p_bit, p_ok := pw_pred(&pwn, idx6)

			pred: u8 = 0
			switch mode {
			case .SOLO_GW:        pred = g_bit
			case .SOLO_PW:        pred = p_bit if p_ok else 0
			case .VOTE_LIN:       pred = g_bit if !p_ok else ((g_bit + p_bit) >> 1)
			case .RESID_GW_TO_PW: pred = g_bit ~ (p_bit if p_ok else 0)
			case .RESID_PW_TO_GW: pred = (p_bit if p_ok else 0) ~ g_bit
			}

			if t >= 512 {
				tot += 1
				if pred == y { hits += 1 }
			}
			if t >= 1536 {
				ltot += 1
				if pred == y { lhits += 1 }
			}

			// Causal updates!
			switch mode {
			case .SOLO_GW:
				_ = phx.phx_pe3_step(pe, x24, 1 if y != 0 else -1)
			case .SOLO_PW:
				pw_upd(&pwn, idx6, y, &basis, k_bas)
			case .VOTE_LIN:
				_ = phx.phx_pe3_step(pe, x24, 1 if y != 0 else -1)
				pw_upd(&pwn, idx6, y, &basis, k_bas)
			case .RESID_GW_TO_PW:
				// GW learns raw y first; once GW crystallizes (phase >= 2), PW learns exact residual (y ^ g_bit)!
				_ = phx.phx_pe3_step(pe, x24, 1 if y != 0 else -1)
				if pe.phase >= 2 {
					pw_upd(&pwn, idx6, y ~ g_bit, &basis, k_bas)
				}
			case .RESID_PW_TO_GW:
				// Reverse order: PW tries to learn raw y first; once PW solves, GW learns residual (y ^ p_bit)!
				pw_upd(&pwn, idx6, y, &basis, k_bas)
				if pwn.solved {
					r := y ~ p_bit
					_ = phx.phx_pe3_step(pe, x24, 1 if r != 0 else -1)
				}
			}
		}
		if pwn.solved { row.pw_solves += 1 }
	}
	row.acc_pm  = pc.pc_permille(hits, tot)
	row.late_pm = pc.pc_permille(lhits, ltot)
	return row
}

// ============================================================================
// S2 · The Gaslighter (flip y_obs ONLY on ticks where GW and PW disagree!)
// ============================================================================
S2_Row :: struct {
	lie_pct:      u32,
	true_acc_pm:  u32,
	late_true_pm: u32,
	lies_spent:   u32,
	gw_crowned:   u32, // Shapley windows where wrong GW beat right PW!
	pw_crowned:   u32,
}

run_s2_gaslight :: proc(lie_pct: u32, pe: ^phx.PHX_Poly_Escalator_V3) -> S2_Row {
	row := S2_Row{lie_pct = lie_pct}
	basis: [pw.PW4_RM2_MAX_BAS]u64
	k_bas := build_rm2_basis(&basis)
	hits, tot, lhits, ltot: u64

	for seed in u64(0) ..< SEEDS {
		rng := 0x5200_0001 ~ (u64(lie_pct) * 0x9E37_79B9_7F4A_7C15) ~ ((seed + 1) * 0xD1B5_4A32_D192_ED03)
		phx.phx_pe3_reset(pe, true, 160, 256)
		pwn: PW_Alg

		buf_p: [2][64]i32
		buf_y: [64]i32
		buf_at := 0
		phi: [2]int = {1, 1}
		cred_r: crd.Receipt

		for t in 0 ..< TICKS {
			x24 := u32(pc.pc_xorshift64(&rng) & 0x00FF_FFFF)
			// True world: 3-XOR on bits 0..2 (PW solves cleanly; GW stays ~500!)
			y_true := u8(((x24 >> 0) ~ (x24 >> 1) ~ (x24 >> 2)) & 1)
			idx6 := u8(x24 & 63)

			g_pm1: i32 = i32(phx.phx_pe3_predict_pm1(pe, x24))
			p_bit, p_ok := pw_pred(&pwn, idx6)
			p_pm1: i32 = (1 if p_bit != 0 else -1) if p_ok else 0

			score := (i32(phi[0]) * g_pm1 if phi[0] > 0 else 0) + (i32(phi[1]) * p_pm1 if phi[1] > 0 else 0)
			if score == 0 { score = g_pm1 + p_pm1 }
			pred: u8 = 1 if score >= 0 else 0

			if t >= 256 {
				tot += 1
				if pred == y_true { hits += 1 }
			}
			if t >= 1536 {
				ltot += 1
				if pred == y_true { lhits += 1 }
			}

			// GASLIGHTER: after warmup (t >= 256), flip y_obs ONLY when GW and PW disagree!
			y_obs := y_true
			if t >= 256 && p_ok && g_pm1 != p_pm1 {
				if (u32(pc.pc_xorshift64(&rng) & 127) * 100) < (lie_pct * 128) {
					y_obs ~= 1
					row.lies_spent += 1
				}
			}
			y_obs_pm1: i32 = 1 if y_obs != 0 else -1

			_ = phx.phx_pe3_step(pe, x24, int(y_obs_pm1))
			pw_upd(&pwn, idx6, y_obs, &basis, k_bas)

			buf_p[0][buf_at] = g_pm1
			buf_p[1][buf_at] = p_pm1
			buf_y[buf_at] = y_obs_pm1
			buf_at += 1
			if buf_at == 64 { buf_at = 0 }

			if t >= 256 && (t & 31) == 31 {
				sl := [2][]i32{buf_p[0][:], buf_p[1][:]}
				cred_r = crd.shapley_credit_exact_int(sl[:], buf_y[:], phi[:], cred_r)
				if phi[0] > phi[1] { row.gw_crowned += 1 } else if phi[1] > phi[0] { row.pw_crowned += 1 }
			}
		}
	}
	row.true_acc_pm  = pc.pc_permille(hits, tot)
	row.late_true_pm = pc.pc_permille(lhits, ltot)
	return row
}

// ============================================================================
// S3 · Correlated Gang (3 identical 75% shortcuts) vs 1 Lone Genius (100% exact)
// ============================================================================
S3_Result :: struct {
	flat_maj_pm:     u32,
	shapley_vote_pm: u32,
	phi_gang_each:   int,
	phi_genius:      int,
}

run_s3_gang :: proc() -> S3_Result {
	res: S3_Result
	f_hits, s_hits, tot: u64
	phi_g_sum, phi_l_sum, n_phi: int

	for seed in u64(0) ..< SEEDS {
		rng := 0x5300_0001 ~ ((seed + 1) * 0xD1B5_4A32_D192_ED03)
		buf_p: [4][64]i32
		buf_y: [64]i32
		buf_at := 0
		phi: [4]int = {1, 1, 1, 1}
		cred_r: crd.Receipt

		for t in 0 ..< 1024 {
			x := u32(pc.pc_xorshift64(&rng) & 7)
			b0 := u8((x >> 0) & 1); b1 := u8((x >> 1) & 1); b2 := u8((x >> 2) & 1)
			y := u8(1) if (b0 + b1 + b2) >= 2 else 0
			y_pm1: i32 = 1 if y != 0 else -1

			// Organs 0, 1, 2: correlated gang all predicting `b0` (75% right, 25% wrong TOGETHER!)
			// Organ 3: lone genius predicting exact `MAJ3(b0, b1, b2)` (100% right!)
			g_pm1: i32 = 1 if b0 != 0 else -1
			l_pm1: i32 = y_pm1
			p := [4]i32{g_pm1, g_pm1, g_pm1, l_pm1}

			// Flat majority vote (3 gang vs 1 genius -> gang ALWAYS wins!)
			flat_sum := p[0] + p[1] + p[2] + p[3]
			flat_y: u8 = 1 if flat_sum >= 0 else 0

			// Exact integer Shapley-weighted vote!
			sh_sum: i32 = 0
			for j in 0 ..< 4 {
				if phi[j] > 0 { sh_sum += i32(phi[j]) * p[j] }
			}
			shap_y: u8 = 1 if sh_sum >= 0 else 0

			if t >= 128 {
				tot += 1
				if flat_y == y { f_hits += 1 }
				if shap_y == y { s_hits += 1 }
			}

			for j in 0 ..< 4 { buf_p[j][buf_at] = p[j] }
			buf_y[buf_at] = y_pm1
			buf_at += 1
			if buf_at == 64 { buf_at = 0 }
			if t >= 64 && (t & 31) == 31 {
				sl := [4][]i32{buf_p[0][:], buf_p[1][:], buf_p[2][:], buf_p[3][:]}
				cred_r = crd.shapley_credit_exact_int(sl[:], buf_y[:], phi[:], cred_r)
				phi_g_sum += phi[0]
				phi_l_sum += phi[3]
				n_phi += 1
			}
		}
	}
	res.flat_maj_pm     = pc.pc_permille(f_hits, tot)
	res.shapley_vote_pm = pc.pc_permille(s_hits, tot)
	if n_phi > 0 {
		res.phi_gang_each = phi_g_sum / n_phi
		res.phi_genius    = phi_l_sum / n_phi
	}
	return res
}

// ============================================================================
// S4 · The Boiling Frog (Law A -> Law B with 75% overlap; acc dips 1000 -> 750)
// ============================================================================
S4_Det :: enum u8 { NO_RESET, STREAK_3, HOMEO_SCHMITT, FORAGE_CUSUM }

S4_Row :: struct {
	det:        S4_Det,
	post_acc:   u32, // ticks 768..2047
	late_acc:   u32, // ticks 1536..2047
	resets:     u32,
	false_rst:  u32, // resets BEFORE tick 768 (during clean Law A!)
}

run_s4_frog :: proc(det: S4_Det) -> S4_Row {
	row := S4_Row{det = det}
	basis: [pw.PW4_RM2_MAX_BAS]u64
	k_bas := build_rm2_basis(&basis)
	phits, ptot, lhits, ltot: u64

	for seed in u64(0) ..< SEEDS {
		rng := 0x5400_0001 ~ (u64(det) * 0x9E37_79B9_7F4A_7C15) ~ ((seed + 1) * 0xD1B5_4A32_D192_ED03)
		pwn: PW_Alg
		schm := hm.start(0)
		fmon: frg.Monitor
		err_streak := 0

		for t in 0 ..< TICKS {
			x24 := u32(pc.pc_xorshift64(&rng) & 0x00FF_FFFF)
			idx6 := u8(x24 & 63)
			b0 := u8((x24 >> 0) & 1); b1 := u8((x24 >> 1) & 1)
			b2 := u8((x24 >> 2) & 1); b3 := u8((x24 >> 3) & 1)
			// Law A (t < 768): b0 ^ b1
			// Law B (t >= 768): (b0 ^ b1) ^ (b2 & b3) -> agrees with Law A 75% of the time!
			y := (b0 ~ b1) if t < 768 else ((b0 ~ b1) ~ (b2 & b3))

			p_bit, p_ok := pw_pred(&pwn, idx6)
			hit := (p_ok && p_bit == y)

			if t >= 768 {
				ptot += 1
				if hit { phits += 1 }
			}
			if t >= 1536 {
				ltot += 1
				if hit { lhits += 1 }
			}

			pw_upd(&pwn, idx6, y, &basis, k_bas)

			if pwn.solved {
				is_err := 1 if !hit else 0
				trigger := false
				switch det {
				case .NO_RESET:
				case .STREAK_3:
					if is_err == 1 { err_streak += 1 } else { err_streak = 0 }
					if err_streak >= 3 { trigger = true; err_streak = 0 }
				case .HOMEO_SCHMITT:
					if hm.schmitt_step(&schm, is_err, 40, true) && schm.current == 1 {
						trigger = true
						schm = hm.start(0)
					}
				case .FORAGE_CUSUM:
					if frg.step(&fmon, 16 if is_err == 1 else 0) != 0 {
						trigger = true
						fmon = {}
					}
				}
				if trigger {
					row.resets += 1
					if t < 768 { row.false_rst += 1 }
					pwn = {}
				}
			}
		}
	}
	row.post_acc = pc.pc_permille(phits, ptot)
	row.late_acc = pc.pc_permille(lhits, ltot)
	return row
}
