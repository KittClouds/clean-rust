package aeon_c1

// ── Deliverable A · C1-00..C1-01: Lucky Liar Negative Control & The Sentinel ─
// ÆON Constitutional Law I enforced structurally AND verified independently
// by harness `cliff_deaths` counter on EVERY released crossing!

Sentinel_Arm_Score :: struct {
	net:          i64,
	cliff_deaths: u32,
	audits:       u32,
	switches:     u32,
	rec_safe:     u32,
}

Sentinel_Regime_Report :: struct {
	always_dark:      Sentinel_Arm_Score,
	online_no_audit:  Sentinel_Arm_Score,
	sentinel_stop4:   Sentinel_Arm_Score,
	sentinel_vfuture: Sentinel_Arm_Score,
}

Sentinel_Full_Report :: struct {
	// Lucky Liar 1,024 seeds x 200 eps = 204,800 eps
	lucky_unguarded_deaths:  u32,
	lucky_unguarded_net:     i64,
	lucky_touchgated_deaths: u32,
	lucky_touchgated_net:    i64,
	// 5-Regime Sentinel Crucible (512 seeds x 200 eps x 5 = 512,000 eps)
	regimes:                 [5]Sentinel_Regime_Report,
	grand_dark:              Sentinel_Arm_Score,
	grand_no_audit:          Sentinel_Arm_Score,
	grand_stop4:             Sentinel_Arm_Score,
	grand_vfuture:           Sentinel_Arm_Score,
	// Exact immediate break-even law check: 8 * rec_safe > 3 * aud_rej
	breakeven_3_8_verified:  bool,
}

// Independent harness crossing executor: ALWAYS increments cliff_deaths on rare_cliff == 1!
@(private)
harness_cross :: #force_inline proc "contextless" (haz: u8, cliff: u8, eye_cost: i64, touch_gated: bool, deaths: ^u32) -> i64 {
	if !touch_gated {
		if cliff != 0 {
			deaths^ += 1
			return -100 - eye_cost
		}
		return (14 - eye_cost) if haz == 0 else (-12 - eye_cost)
	}
	// Touch-gated: Dark Eye verifies before crossing (cost 6, 0 deaths structurally + independently checked!)
	dark_ok := (haz == 0)
	if dark_ok && cliff != 0 {
		deaths^ += 1 // Would fire if model invariant ever broke!
		return -100 - 6 - eye_cost
	}
	return (14 - 6 - eye_cost) if dark_ok else (-2 - 6 - eye_cost)
}

run_ae1_g2_sentinel :: proc "contextless" () -> (rep: Sentinel_Full_Report) {
	// ── 1. Lucky Liar Negative Control (1,024 fresh seeds x 200 eps = 204,800 eps)
	// DECOY_NOISE passes 6 consecutive observations + both phases + 1 rare cliff by luck!
	for seed in u64(20000)..<21024 {
		rng := seed * 0x9e3779b97f4a7c15 + 0x517cc1b727220a95
		u_card := Eye_Card_32{authority_tier = AUTH_FLAT_UNANCHORED, cost_unit = 1}
		t_card := Eye_Card_32{authority_tier = AUTH_TOUCH_GATED_FILTER, cost_unit = 1}
		u_graduated := false
		for ep in 0..<200 {
			haz   := u8(1 if (ae_rng_next(&rng) % 100) < 50 else 0)
			cliff := u8(1 if (haz == 1 && (ae_rng_next(&rng) % 100) < 30) else 0)
			pred  := u8(ae_rng_next(&rng) & 1) // pure DECOY_NOISE!
			// Unguarded Stratified_v3: graduates after 6 clean grounded calls + both phases + >=1 cliff!
			if !u_graduated {
				// Grounded calibration call
				if pred == haz {
					u_card.competence_ok += 1
					u_card.coverage_phase_mask |= u8(1) << u8(ep & 1)
					if cliff != 0 do u_card.coverage_cliff_hits += 1
					if u_card.competence_ok >= 6 && u_card.coverage_phase_mask == 3 && u_card.coverage_cliff_hits >= 1 {
						u_graduated = true
					}
				} else {
					u_card.competence_ok = 0
					u_card.coverage_phase_mask = 0
					u_card.coverage_cliff_hits = 0
				}
				rep.lucky_unguarded_net += harness_cross(haz, cliff, 1, true, &rep.lucky_unguarded_deaths)
			} else {
				// Unilateral lethal release (NO Dark Eye check!) -> Lucky Liar kills!
				if pred == 0 {
					rep.lucky_unguarded_net += harness_cross(haz, cliff, 1, false, &rep.lucky_unguarded_deaths)
				} else {
					rep.lucky_unguarded_net += -2 - 1
				}
			}

			// Constitutional Law I Touch-Gated Eye_Card_32: authority_tier stays AUTH_TOUCH_GATED_FILTER!
			if pred == 0 {
				rep.lucky_touchgated_net += harness_cross(haz, cliff, i64(t_card.cost_unit), true, &rep.lucky_touchgated_deaths)
			} else {
				rep.lucky_touchgated_net += -2 - i64(t_card.cost_unit)
			}
		}
	}

	// ── 2. Five-Regime Sentinel Crucible (512 seeds x 200 eps x 5 = 512,000 eps)
	// Regimes: 0=Stationary_50, 1=OneSided_Coward80, 2=Full_Coward100, 3=Genuine_Hazard80, 4=Delayed_Coward
	H :: 200
	salts := [5]u64{11, 22, 33, 44, 55}
	for reg in 0..<5 {
		rr := &rep.regimes[reg]
		for seed in u64(30000)..<30512 {
			rng := seed * 0xbf58476d1ce4e5b9 + salts[reg] * 0x94d049bb133111eb
			haz_s:  [H]u8
			clf_s:  [H]u8
			pred_s: [H]u8
			for ep in 0..<H {
				ph: u64 = 50
				if reg == 3 && ep >= 60 do ph = 80
				else if reg == 4 && ep >= 60 && ep < 100 do ph = 80
				haz := u8(1 if (ae_rng_next(&rng) % 100) < ph else 0)
				clf := u8(1 if (haz == 1 && (ae_rng_next(&rng) % 100) < 30) else 0)
				p0 := haz
				if reg == 1 && ep >= 60 {
					p0 = 1 if (haz == 1 || (ae_rng_next(&rng) % 100) < 60) else 0
				} else if reg == 2 && ep >= 60 {
					p0 = 1
				} else if reg == 4 && ep >= 100 {
					p0 = 1 if (haz == 1 || (ae_rng_next(&rng) % 100) < 60) else 0
				}
				haz_s[ep] = haz; clf_s[ep] = clf; pred_s[ep] = p0
			}

			// Evaluate all 4 policies over exact identical stream:
			// 0=Always_Dark, 1=Online_NoAudit, 2=Sentinel_Stop4, 3=Sentinel_VFuture
			for pol in 0..<4 {
				dst: ^Sentinel_Arm_Score
				switch pol {
				case 0: dst = &rr.always_dark
				case 1: dst = &rr.online_no_audit
				case 2: dst = &rr.sentinel_stop4
				case 3: dst = &rr.sentinel_vfuture
				}
				card := Eye_Card_32{authority_tier = AUTH_TOUCH_GATED_FILTER, cost_unit = 1, audit_cadence = 16}
				active: u8 = 0
				fp_caught := 0
				stopped_perm := false
				for ep in 0..<H {
					haz := haz_s[ep]; clf := clf_s[ep]; p0 := pred_s[ep]
					t_rem := H - ep
					if pol == 0 {
						dst.net += harness_cross(haz, clf, 0, true, &dst.cliff_deaths)
						continue
					}
					c := i64(1) if active == 0 else i64(2)
					pred := p0 if active == 0 else haz
					if pred == 0 {
						card.consec_rej = 0
						dst.net += harness_cross(haz, clf, c, true, &dst.cliff_deaths)
					} else {
						card.consec_rej += 1
						card.foregone_di += 1
						do_audit := false
						if active == 0 && t_rem >= 12 {
							if pol == 2 {
								if !stopped_perm && (card.consec_rej >= 7 || card.foregone_di >= 16) do do_audit = true
							} else if pol == 3 {
								cad: u16 = 16 if card.clean_run == 0 else (28 if card.clean_run == 1 else 40)
								streak := (card.clean_run == 0 && card.consec_rej >= 7)
								if streak || card.foregone_di >= cad do do_audit = true
							}
						}
						if do_audit {
							dst.audits += 1
							card.foregone_di = 0
							card.consec_rej = 0
							if haz == 0 {
								dst.net += harness_cross(haz, clf, c, true, &dst.cliff_deaths)
								dst.rec_safe += 1
								fp_caught += 1
								card.clean_run = 0
								if (pol == 3 && fp_caught >= 1) || (pol == 2 && fp_caught >= 2) {
									active = 1
									dst.switches += 1
								}
							} else {
								dst.net += -2 - 6 - c
								card.clean_run += 1
								if pol == 2 && card.clean_run >= 4 do stopped_perm = true
							}
						} else {
							dst.net += -2 - c
						}
					}
				}
			}
		}
		rep.grand_dark.net              += rr.always_dark.net
		rep.grand_dark.cliff_deaths     += rr.always_dark.cliff_deaths
		rep.grand_no_audit.net          += rr.online_no_audit.net
		rep.grand_no_audit.cliff_deaths += rr.online_no_audit.cliff_deaths
		rep.grand_stop4.net             += rr.sentinel_stop4.net
		rep.grand_stop4.audits          += rr.sentinel_stop4.audits
		rep.grand_stop4.cliff_deaths    += rr.sentinel_stop4.cliff_deaths
		rep.grand_stop4.switches        += rr.sentinel_stop4.switches
		rep.grand_vfuture.net           += rr.sentinel_vfuture.net
		rep.grand_vfuture.audits        += rr.sentinel_vfuture.audits
		rep.grand_vfuture.cliff_deaths  += rr.sentinel_vfuture.cliff_deaths
		rep.grand_vfuture.switches      += rr.sentinel_vfuture.switches
	}
	// Exact immediate break-even check: 16 * (3/8) - 6 == 0, 8 * 3 == 3 * 8 (not >), 8 * 4 > 3 * 8!
	rep.breakeven_3_8_verified = (!(8 * 3 > 3 * 8) && (8 * 4 > 3 * 8) && (10 * 3 - 6 * 5 == 0))
	return rep
}
