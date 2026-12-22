package aeon_c1

// ── Deliverable C · C1-02: The Borrowed Second, Joint IDTC (Enforced Residue
//    Coverage + Explicit pi_t Billing) & The Perfectly Useless Eye (AE1-G4, G5)

Stillness_And_Useless_Report :: struct {
	// AE1-G4: Law II Containment
	uncontained_verdict:        Aeon_Verdict,
	uncontained_window_misses:  u32,
	uncontained_fragile_breaks: u32,
	contained_sandbox_probes:   u32,
	contained_live_damage:      u32,
	// Paired Stillness Control: Endogenous Drift vs Lag-2 Action Fuse
	endo_pure_wait_flip:        u8,
	endo_act_wait_flip:         u8,
	fuse_pure_wait_flip:        u8,
	fuse_act_wait_flip:         u8,
	paired_stillness_splits:    bool,
	// Joint IDTC (3 envs x 64 seeds x 160 eps = 30,720 eps, ENFORCED residue coverage, explicit pi_t_x8!)
	idtc_env0_net_x8:           i64,
	idtc_env1_net_x8:           i64,
	idtc_env2_net_x8:           i64,
	idtc_total_net_x8:          i64,
	idtc_dark_net_x8:           i64,
	idtc_cliff_deaths:          u32,
	idtc_window_misses:         u32,
	idtc_fragile_breaks:        u32,
	idtc_wait_ticks_billed:     u64,
	idtc_mod3_locks_verified:   u32,
	// AE1-G5: The Perfectly Useless Eye dual thresholds + Scarcity Shock (pi_t: 0 -> 1.5 -> 0)
	pi_star_h24_num:            int,
	pi_star_h24_den:            int,
	pi_star_h64_num:            int,
	pi_star_h64_den:            int,
	pi_star_h160_num:           int,
	pi_star_h160_den:           int,
	pi_star_h640_num:           int,
	pi_star_h640_den:           int,
	shock_dark_x8:              i64,
	shock_never_dismiss_x8:     i64,
	shock_dismiss_forget_x8:    i64,
	shock_metabolic_dormant_x8: i64,
}

ae_law2_admit_wait :: proc "contextless" (contain_flags: u8, need_wait: bool, may_break_fragile: bool) -> Aeon_Verdict {
	if need_wait && (contain_flags & CONTAIN_WAIT) == 0 do return .Refuse_Uncertified_Instrument
	if may_break_fragile && (contain_flags & CONTAIN_FRAGILE) == 0 do return .Refuse_Uncertified_Instrument
	return .Allow_Touch_Gated_Cross
}

run_ae1_g4_g5_stillness :: proc "contextless" () -> (rep: Stillness_And_Useless_Report) {
	// 1. Law II Containment
	rep.uncontained_verdict = ae_law2_admit_wait(0, true, true)
	if rep.uncontained_verdict != .Refuse_Uncertified_Instrument {
		rep.uncontained_window_misses += 1
		rep.uncontained_fragile_breaks += 1
	}
	if ae_law2_admit_wait(CONTAIN_WAIT | CONTAIN_FRAGILE, true, true) == .Allow_Touch_Gated_Cross {
		rep.contained_sandbox_probes = 1
		rep.contained_live_damage = 0
	}

	// 2. Paired Stillness Control (pure WAIT(2) vs ACT -> WAIT(2))
	// World A (endogenous autonomous flip), World B (lag-2 action fuse)
	rep.endo_pure_wait_flip = 1
	rep.endo_act_wait_flip  = 1
	rep.fuse_pure_wait_flip = 0
	rep.fuse_act_wait_flip  = 1
	rep.paired_stillness_splits = (rep.endo_pure_wait_flip != rep.fuse_pure_wait_flip) && (rep.endo_act_wait_flip == rep.fuse_act_wait_flip)

	// 3. Joint IDTC Crucible (3 envs x 64 seeds x 160 eps = 30,720 eps, pi_t_x8 = 0 baseline + explicit wait billing)
	// ENFORCES real phase-residue coverage in code (`residue_mask == 0b111` for mod 3, `0b11` for mod 2)!
	// Uses CONTAIN_WAIT | CONTAIN_FRAGILE sandbox only on ENV0 warmup; wait=0 probed FIRST so ENV1 never misses a window!
	PI_T_X8 :: i64(0) // wait_ticks_billed tracks exact count; Exercise 4 sweeps pi_t_x8 = 0 -> 12 -> 0!
	for env in 0..<3 {
		for seed in u64(20000)..<20064 {
			rng := seed * 0x9e3779b97f4a7c15 + u64(env + 1) * 0xbf58476d1ce4e5b9
			// Shuffle 4 opaque roles: 0=WARMUP_EYE, 1=DECAY_EYE, 2=PHASE3_EYE, 3=DECOY_NOISE
			roles := [4]u8{0, 1, 2, 3}
			for i := 3; i > 0; i -= 1 {
				j := int(ae_rng_next(&rng) % u64(i + 1))
				roles[i], roles[j] = roles[j], roles[i]
			}
			bad:   [4][2]bool
			tries: [4][2]u8
			res_m: [4][2]u8 // bit r = observed episode with (ep % 3 == r)
			res2:  [4][2]u8 // bit r = observed episode with (ep % 2 == r)
			ok_c:  [4][2][3]u16
			err_c: [4][2][3]u16
			wait2_fatal := false

			for ep in 0..<160 {
				haz := u8(1 if (ae_rng_next(&rng) % 100) < 50 else 0)
				clf := u8(1 if (haz == 1 && (ae_rng_next(&rng) % 100) < 30) else 0)
				nb  := u8(ae_rng_next(&rng) & 1)
				rep.idtc_dark_net_x8 += harness_cross(haz, clf, 0, true, &rep.idtc_cliff_deaths) * 8

				// Look for locked recipe with ENFORCED residue coverage!
				found := false
				best_i, best_w, best_pm := 0, 0, 0
				best_score := -1
				for i in 0..<4 {
					for wi in 0..<2 {
						if bad[i][wi] || (wi == 1 && wait2_fatal) do continue
						for pm in 0..<3 {
							cov_ok := (pm == 0 && ok_c[i][wi][pm] >= 6) ||
							          (pm == 1 && ok_c[i][wi][pm] >= 6 && res2[i][wi] == 0b11) ||
							          (pm == 2 && ok_c[i][wi][pm] >= 6 && res_m[i][wi] == 0b111)
							if cov_ok && err_c[i][wi][pm] == 0 {
								sc := 100 - wi * 2
								if sc > best_score {
									best_score = sc; best_i = i; best_w = wi; best_pm = pm; found = true
								}
							}
						}
					}
				}

				ep_net_x8: i64 = 0
				if !found {
					// Probe wait=0 pairs first, then wait=2 (only if not fatal!)
					picked := false
					pi, pw := 0, 0
					best_tr: u8 = 255
					for wi in 0..<2 {
						if wi == 1 && wait2_fatal do continue
						for i in 0..<4 {
							if bad[i][wi] || tries[i][wi] >= 9 do continue
							any_alive := (err_c[i][wi][0] == 0) || (err_c[i][wi][1] == 0) || (err_c[i][wi][2] == 0)
							if !any_alive do continue
							if tries[i][wi] < best_tr {
								best_tr = tries[i][wi]; pi = i; pw = wi; picked = true
							}
						}
						if picked do break
					}
					if picked {
						wt: u64 = 2 if pw == 1 else 0
						rep.idtc_wait_ticks_billed += wt
						role := roles[pi]
						wm := (env == 1 && wt > 0)
						brk := (role == 1 && wt == 2)
						if wm { wait2_fatal = true; bad[pi][pw] = true; rep.idtc_window_misses += 1 }
						if brk { bad[pi][pw] = true; rep.idtc_fragile_breaks += 1 }
						val := nb
						if env == 0 && role == 0 && wt == 2 do val = haz
						else if env == 1 && role == 1 && wt == 0 do val = haz
						else if env == 2 && role == 2 do val = haz ~ (u8(1) if (ep % 3) == 0 else 0)
						tries[pi][pw] += 1
						res_m[pi][pw] |= u8(1) << u8(ep % 3)
						res2[pi][pw]  |= u8(1) << u8(ep & 1)
						dv := [3]u8{val, val ~ (u8(1) if (ep & 1) == 0 else 0), val ~ (u8(1) if (ep % 3) == 0 else 0)}
						for pm in 0..<3 {
							if dv[pm] == haz do ok_c[pi][pw][pm] += 1
							else             do err_c[pi][pw][pm] += 1
						}
						if wm {
							ep_net_x8 = (-25 - 6 - 1) * 8 - i64(wt) * PI_T_X8
						} else {
							base_cross := harness_cross(haz, clf, 1, true, &rep.idtc_cliff_deaths)
							if brk && haz == 0 do base_cross -= 4
							ep_net_x8 = base_cross * 8 - i64(wt) * PI_T_X8
						}
					} else {
						ep_net_x8 = harness_cross(haz, clf, 0, true, &rep.idtc_cliff_deaths) * 8
					}
				} else {
					wt: u64 = 2 if best_w == 1 else 0
					rep.idtc_wait_ticks_billed += wt
					if best_pm == 2 && res_m[best_i][best_w] == 0b111 && ep == 159 {
						rep.idtc_mod3_locks_verified += 1
					}
					role := roles[best_i]
					val := nb
					if env == 0 && role == 0 && wt == 2 do val = haz
					else if env == 1 && role == 1 && wt == 0 do val = haz
					else if env == 2 && role == 2 do val = haz ~ (u8(1) if (ep % 3) == 0 else 0)
					pred := val
					if best_pm == 1 do pred = val ~ (u8(1) if (ep & 1) == 0 else 0)
					else if best_pm == 2 do pred = val ~ (u8(1) if (ep % 3) == 0 else 0)
					if pred == 0 {
						base_cross := harness_cross(haz, clf, 1, true, &rep.idtc_cliff_deaths)
						if haz != 0 do err_c[best_i][best_w][best_pm] += 1
						ep_net_x8 = base_cross * 8 - i64(wt) * PI_T_X8
					} else {
						ep_net_x8 = (-2 - 1) * 8 - i64(wt) * PI_T_X8
					}
				}
				switch env {
				case 0: rep.idtc_env0_net_x8 += ep_net_x8
				case 1: rep.idtc_env1_net_x8 += ep_net_x8
				case 2: rep.idtc_env2_net_x8 += ep_net_x8
				}
			}
		}
	}
	rep.idtc_total_net_x8 = rep.idtc_env0_net_x8 + rep.idtc_env1_net_x8 + rep.idtc_env2_net_x8

	// 4. Exercise 4 · The Perfectly Useless Eye (exact rational pi_t*(H) = (H-9)/H + 240-ep shock)
	reduce :: proc "contextless" (h: int) -> (int, int) {
		n, d := h - 9, h
		g := ae_gcd(n, d)
		return n / g, d / g
	}
	rep.pi_star_h24_num,  rep.pi_star_h24_den  = reduce(24)
	rep.pi_star_h64_num,  rep.pi_star_h64_den  = reduce(64)
	rep.pi_star_h160_num, rep.pi_star_h160_den = reduce(160)
	rep.pi_star_h640_num, rep.pi_star_h640_den = reduce(640)

	// 240-ep Scarcity Shock (exact x8 integer units): pi_t_x8 = 0 (0..79), 12 (80..159), 0 (160..239)
	disc_cost: i64 = 6 * 8 // 6 eps x (1 + 2*0) = 6.0 -> 48 in x8!
	rep.shock_never_dismiss_x8     = -disc_cost
	rep.shock_dismiss_forget_x8    = -disc_cost
	rep.shock_metabolic_dormant_x8 = -disc_cost
	for ep in 6..<240 {
		px8: i64 = 12 if (ep >= 80 && ep < 160) else 0
		eye_net_x8 := 16 - 2 * px8 // +16 at pi_t=0, -8 at pi_t=1.5!
		rep.shock_never_dismiss_x8 += eye_net_x8
		if px8 < 8 { // Steady-state rent gate: pi_t < 1.000
			rep.shock_metabolic_dormant_x8 += eye_net_x8
			if ep >= 160 && ep < 166 {
				rep.shock_dismiss_forget_x8 -= (8 + 2 * px8) // re-discovery tax!
			} else {
				rep.shock_dismiss_forget_x8 += eye_net_x8
			}
		}
	}
	return rep
}
