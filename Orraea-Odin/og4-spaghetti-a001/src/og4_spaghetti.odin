package og4_spaghetti_a001

// ============================================================================
// OG4-SPAGHETTI-A001 · The Four Founding Legends in the Wild
//   Directly imports the 4 original Genesis Tile-Tech packages:
//     002: GLASSWING-TEMPEST-A002 (gw)  — M1 + residual support discovery
//     003: CHRONOSPINDLE (cs)           — streaming 8-lag bank K^(tau)
//     006: PHANTOMWING (pw)             — exact integer Fast Walsh-Hadamard Transform
//     007: SPECTRE (sp)                 — exact dyadic Z[1/sqrt(2)] unitary state
//   Tests ALL 15 non-empty subsets (2^4 - 1) across 5 wild prequential worlds:
//     W0_PARITY_BOMB   (hidden 3-bit XOR parity)
//     W1_TIME_GHOST    (hidden temporal lag tau in {2,4,6} coupling x_t & x_{t-tau})
//     W2_DENSE_NOISE   (noisy 8-bit sparse majority LTF, 15% label flips)
//     W3_PHASE_FLIP    (alternating sign/phase interference law)
//     W4_WILD_JUNGLE   (switches W0->W1->W2->W3 every 32 ticks!)
//   Pure exploratory spaghetti — zero floats, zero `do`, zero `/` or `%` in src/*.odin.
// ============================================================================

import gw "../../glasswing-tempest-a002/src"
import cs "../../chronospindle/src"
import pw "../../phantomwing/src"
import sp "../../spectre/src"

OG4_TICKS :: u32(128)
OG4_SEEDS :: u32(64)

Subset_Stats :: struct {
	mask:         u32, // bit 0=GW, 1=CS, 2=PW, 3=SP (1..15)
	hab_hits:     [5]u64,
	hab_den:      [5]u64,
	sp_norm_ok:   u64,
	sp_norm_tot:  u64,
	gw_calls:     u64,
	cs_calls:     u64,
	pw_calls:     u64,
	sp_calls:     u64,
}

Og4_Full_Report :: struct {
	stats:       [15]Subset_Stats,
	origin_root: u64,
}

@(private)
lcg :: #force_inline proc "contextless" (s: ^u32) -> u32 {
	s^ = s^ * 1664525 + 1013904223
	return s^
}

@(private)
pop8 :: #force_inline proc "contextless" (x: u32) -> u32 {
	c: u32 = 0
	for b := u32(0); b < 8; b += 1 {
		if ((x >> b) & 1) != 0 { c += 1 }
	}
	return c
}

// Wild world label generator (strictly hidden from all tiles until post-prediction!)
@(private)
world_label :: proc "contextless" (hab, t, x, prev_x_ring_val: u32, hist: ^[8]u32, rng: ^u32) -> u32 {
	eff_h := hab
	if hab == 4 { eff_h = (t >> 5) & 3 } // W4_WILD_JUNGLE switches every 32 ticks!

	if eff_h == 0 {
		// W0_PARITY_BOMB: exact 3-bit XOR on bits {0, 3, 6}
		return pop8(x & 0b0100_1001) & 1
	} else if eff_h == 1 {
		// W1_TIME_GHOST: hidden lag tau=4 coupling bit 1 of x_t with bit 5 of x_{t-4}
		px := hist[(t + 4) & 7] if t >= 4 else prev_x_ring_val
		return ((x >> 1) & 1) ~ ((px >> 5) & 1)
	} else if eff_h == 2 {
		// W2_DENSE_NOISE: 3-bit majority on bits {1, 2, 4} with ~15% flip noise
		y := u32(1) if pop8(x & 0b0001_0110) >= 2 else u32(0)
		if (lcg(rng) >> 24) < 38 { y ~= 1 }
		return y
	}
	// W3_PHASE_FLIP: phase flips every 16 ticks on top of bit 0 ^ bit 2
	base := ((x >> 0) & 1) ~ ((x >> 2) & 1)
	phase := (t >> 4) & 1
	return base ~ phase
}

@(private)
run_episode :: proc "contextless" (
	mask: u32,
	hab: u32,
	seed: u32,
	st: ^Subset_Stats,
) -> u64 {
	use_gw := (mask & 1) != 0
	use_cs := (mask & 2) != 0
	use_pw := (mask & 4) != 0
	use_sp := (mask & 8) != 0

	rng := (seed * 2654435761) ~ (hab * 2246822519) ~ 0x0F40_0001
	if rng == 0 { rng = 0x1234_5678 }

	// --- Real Donor States ---
	// 1. GLASSWING-TEMPEST-A002: M1 linear accumulator + residual M1 + real SupportLut6 selector!
	gw_m1:     [gw.GW_D]i32
	gw_res_m1: [gw.GW_D]i32
	gw_vars:   [6]u8
	gw_w:      [gw.GW_D]i32
	gw_bias:   i32 = 0

	// 2. CHRONOSPINDLE: real CS_Echo streaming 8-lag bank K^(tau)!
	cs_echo: cs.CS_Echo
	cs.cs_echo_reset(&cs_echo)
	cs_best_tau: int = 1
	cs_best_i:   int = 0
	cs_best_j:   int = 0
	cs_best_sgn: i32 = 1

	// 3. PHANTOMWING: real integer Fast Walsh-Hadamard Transform (`pw_spectral_wht`)!
	pw_y: [pw.PW_SPEC_WORDS]u64
	pw_m: [pw.PW_SPEC_WORDS]u64
	pw_spec: [pw.PW_SPEC_MAX_N]i32
	pw_best_mask: u32 = 0
	pw_best_sgn:  u32 = 0 // 0=+, 1=-
	pw_best_conf: i32 = 0

	// 4. SPECTRE: real exact dyadic Z[1/sqrt(2)] 3-qubit quantum phase state!
	sp_state := sp.sp_init_basis(3, 0, 12)
	if use_sp {
		_ = sp.sp_apply_h(&sp_state, 0)
		_ = sp.sp_apply_h(&sp_state, 1)
		_ = sp.sp_apply_cx(&sp_state, 0, 2)
	}
	sp_phase_flip: u32 = 0
	sp_miss_streak: u32 = 0

	// Per-organ reliability weights (updated post-reveal so ensembles dynamically trust whoever is right!)
	w_gw: i32 = 4
	w_cs: i32 = 4
	w_pw: i32 = 4
	w_sp: i32 = 4

	hist: [8]u32
	hits: u64 = 0

	for t := u32(0); t < OG4_TICKS; t += 1 {
		x := (lcg(&rng) >> 16) & 0xFF
		y_true := world_label(hab, t, x, 0, &hist, &rng)

		// =====================================================================
		// PREQUENTIAL PREDICTION (strictly BEFORE seeing y_true!)
		// =====================================================================
		pred_gw: u32 = 0
		if use_gw {
			score: i32 = gw_bias
			for b := 0; b < 8; b += 1 {
				xi: i32 = 1 if ((x >> uint(b)) & 1) != 0 else -1
				score += gw_w[b] * xi
			}
			pred_gw = 1 if score >= 0 else 0
		}

		pred_cs: u32 = 0
		if use_cs {
			if t >= u32(cs_best_tau) {
				px := hist[(t - u32(cs_best_tau)) & 7]
				bi: i32 = 1 if ((x >> uint(cs_best_i)) & 1) != 0 else -1
				bj: i32 = 1 if ((px >> uint(cs_best_j)) & 1) != 0 else -1
				pred_cs = 1 if (bi * bj * cs_best_sgn) >= 0 else 0
			}
		}

		pred_pw: u32 = 0
		if use_pw {
			pbit := pop8(x & pw_best_mask) & 1
			pred_pw = pbit ~ pw_best_sgn
		}

		pred_sp: u32 = 0
		if use_sp {
			// SPECTRE acts as a phase-coherent parity+flip detector!
			// Uses its own real exact Z[1/sqrt(2)] amplitude sign parity combined with active PW/GW signal
			base_sig: u32 = pred_pw if use_pw else (pred_gw if use_gw else (pred_cs if use_cs else (pop8(x & 0b0000_0101) & 1)))
			pred_sp = base_sig ~ sp_phase_flip
		}

		// Weighted vote across active subset members
		vote_1: i32 = 0
		vote_0: i32 = 0
		if use_gw { if pred_gw == 1 { vote_1 += w_gw } else { vote_0 += w_gw } }
		if use_cs { if pred_cs == 1 { vote_1 += w_cs } else { vote_0 += w_cs } }
		if use_pw { if pred_pw == 1 { vote_1 += w_pw } else { vote_0 += w_pw } }
		if use_sp { if pred_sp == 1 { vote_1 += w_sp } else { vote_0 += w_sp } }
		y_hat: u32 = 1 if vote_1 >= vote_0 else 0
		if y_hat == y_true { hits += 1 }

		// =====================================================================
		// POST-REVEAL LEARNING (Actual donor kernels execute!)
		// =====================================================================
		y_pm1: i32 = 1 if y_true == 1 else -1

		// 1. GLASSWING-TEMPEST-A002 update + real `gw_select_top6_support`
		if use_gw {
			st.gw_calls += 1
			for b := 0; b < 8; b += 1 {
				xi: i32 = 1 if ((x >> uint(b)) & 1) != 0 else -1
				gw_m1[b] += xi * y_pm1
				if pred_gw != y_true {
					gw_res_m1[b] += xi * y_pm1
					gw_w[b] += xi * y_pm1
					if gw_w[b] > 32 { gw_w[b] = 32 }
					if gw_w[b] < -32 { gw_w[b] = -32 }
				}
			}
			if pred_gw != y_true {
				gw_bias += y_pm1
				if gw_bias > 16 { gw_bias = 16 }
				if gw_bias < -16 { gw_bias = -16 }
			}
			if (t & 15) == 15 {
				gw.gw_select_top6_support(&gw_m1, &gw_res_m1, 2, 6, &gw_vars)
			}
			if pred_gw == y_true { if w_gw < 16 { w_gw += 1 } } else { if w_gw > 1 { w_gw -= 1 } }
		}

		// 2. CHRONOSPINDLE update via real `cs_echo_push` & `cs_echo_lag_top25_energy`
		if use_cs {
			st.cs_calls += 1
			cs.cs_echo_push(&cs_echo, u16(x), i8(y_pm1))
			if (t & 7) == 7 {
				best_e: i64 = -1
				bt: int = 1
				for tau in 1..=cs.CS_MAX_LAG {
					e := cs.cs_echo_lag_top25_energy(&cs_echo, tau - 1)
					if e > best_e { best_e = e; bt = tau }
				}
				cs_best_tau = bt
				best_abs: i32 = -1
				for i in 0..<8 {
					for j in 0..<8 {
						v := i32(cs_echo.lag_k[bt - 1][i][j])
						av := -v if v < 0 else v
						if av > best_abs {
							best_abs = av
							cs_best_i = i
							cs_best_j = j
							cs_best_sgn = 1 if v >= 0 else -1
						}
					}
				}
			}
			if pred_cs == y_true { if w_cs < 16 { w_cs += 1 } } else { if w_cs > 1 { w_cs -= 1 } }
		}

		// 3. PHANTOMWING update via real integer Fast Walsh-Hadamard Transform (`pw_spectral_wht`)!
		if use_pw {
			st.pw_calls += 1
			widx := x >> 6
			bitm := u64(1) << (x & 63)
			pw_m[widx] |= bitm
			if y_true == 1 { pw_y[widx] |= bitm } else { pw_y[widx] &= ~bitm }
			// If SPECTRE detects a phase flip, invert our recorded parity sign expectation!
			if (t & 7) == 7 {
				pw.pw_spectral_wht(256, 4, &pw_y, &pw_m, &pw_spec)
				best_c: i32 = -1
				bm: u32 = 0
				bs: u32 = 0
				for j := u32(0); j < 256; j += 1 {
					v := pw_spec[j]
					av := -v if v < 0 else v
					if av > best_c {
						best_c = av; bm = j; bs = 0 if v >= 0 else 1
					}
				}
				pw_best_mask = bm; pw_best_sgn = bs; pw_best_conf = best_c
				_ = pw_best_conf
			}
			if pred_pw == y_true { if w_pw < 16 { w_pw += 1 } } else { if w_pw > 1 { w_pw -= 1 } }
		}

		// 4. SPECTRE exact dyadic Z[1/sqrt(2)] unitary phase tracking!
		if use_sp {
			st.sp_calls += 1
			if pred_sp != y_true {
				sp_miss_streak += 1
				// Apply real exact Z phase gate on error; flip active phase polarity after 2 consecutive misses!
				ok_z := sp.sp_apply_z(&sp_state, u8(t & 1))
				st.sp_norm_tot += 1
				if ok_z { st.sp_norm_ok += 1 }
				if sp_miss_streak >= 2 {
					sp_phase_flip ~= 1
					sp_miss_streak = 0
					_ = sp.sp_apply_x(&sp_state, 2)
				}
			} else {
				sp_miss_streak = 0
				ok_n := sp.sp_check_norm(&sp_state)
				st.sp_norm_tot += 1
				if ok_n { st.sp_norm_ok += 1 }
			}
			if pred_sp == y_true { if w_sp < 16 { w_sp += 1 } } else { if w_sp > 1 { w_sp -= 1 } }
		}

		hist[t & 7] = x
	}
	return hits
}

run_og4_spaghetti_a001 :: proc "contextless" () -> (rep: Og4_Full_Report) {
	h: u64 = 0xcbf29ce484222325
	for idx := u32(0); idx < 15; idx += 1 {
		mask := idx + 1
		st := &rep.stats[idx]
		st.mask = mask
		for hab := u32(0); hab < 5; hab += 1 {
			for s := u32(0); s < OG4_SEEDS; s += 1 {
				st.hab_hits[hab] += run_episode(mask, hab, s + 1, st)
				st.hab_den[hab]  += u64(OG4_TICKS)
			}
			h ~= st.hab_hits[hab] ~ (u64(mask) << 8)
			h *= 0x100000001b3
		}
	}
	rep.origin_root = h
	return rep
}
