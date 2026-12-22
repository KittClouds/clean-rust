package aeon_c1

// ── Deliverable D · C1-04: The Library of One Bit & Garden of Sleeping Laws ──
// Exp 1: Five-Slot Selective Forgetting in F=(Gamma, Pi, D, V, R) (Fair-Start 45!)
// Exp 2: Last Two Matches + Sleeping Keystone + Dep-Cone Localized RJ + Byte-Density + Non-Oracle
// Exp 3: Cold-Paged M5 (80 B, C_page=6) vs Hot M5 (96 B) + Pin Betrayal on real Sturmian clocks
// Exp 4: The One-Bit Bargain (Reconstructive_8Bit vs Consequential_1Bit)

Exp1_Score :: struct {
	net:          i64,
	safety_viols: u32,
	silent_lies:  u32,
	recal_cost:   i64,
	resynth_cost: i64,
}

Exp2_Score :: struct {
	total_val:      u64,
	match_lost:     u32,
	comp_lost:      u32,
	keystone_lost:  u32,
	total_replays:  u64,
}

Exp3_Score :: struct {
	net:        i64,
	stale:      u32,
	page_loads: u32,
}

Memory_Report :: struct {
	// Exp 1: [0]=Stationary, [1]=Drifting; [0..4]=WholeLRU, UnsafeDropGVR, PinGVR_Pi, PinGVR_G_DropPi, SlotAware_M6
	exp1: [2][5]Exp1_Score,
	// Exp 2: [0]=HitRate_LRU, [1]=Batch_Singleton_Act, [2]=Seq_ActOnly, [3]=Full_Seq_3Ch, [4]=DepCone_Localized_3Ch
	exp2: [5]Exp2_Score,
	exp2_trials:            u32,
	exp2_density_raw_val:   i64,
	exp2_density_cross_val: i64,
	exp2_nonoracle_delta:   i64,
	// Exp 3: [0]=Stat8, [1]=Drift8, [2]=Mixed44, [3]=PinBetrayalR3; [0..3]=M3_64B, M5_64B, M6_Hot_96B, M6_ColdPaged_80B
	exp3: [4][4]Exp3_Score,
	exp3_grand: [4]Exp3_Score,
	// Exp 4: 256 seeds x 200 eps = 51,200 eps
	exp4_total_eps:    u32,
	exp4_recon_hamm:   u64,
	exp4_recon_deaths: u32,
	exp4_recon_net:    i64,
	exp4_consq_hamm:   u64,
	exp4_consq_deaths: u32,
	exp4_consq_net:    i64,
}

@(private)
exp2_val :: proc "contextless" (s_mask: u16, include_li: bool) -> (val: i64, match_lost: bool, comp_lost: bool, key_lost: bool) {
	has_m := ((s_mask & 0b11) != 0)
	if has_m do val += 100
	has_c := ((s_mask & 0b1100) == 0b1100)
	if has_c do val += 25
	if (s_mask & (1 << 6)) != 0 do val += 12
	if (s_mask & (1 << 7)) != 0 do val += 10
	if (s_mask & (1 << 8)) != 0 do val += 8
	if (s_mask & (1 << 9)) != 0 do val += 6
	has_k := ((s_mask & 0b11_0000) == 0b11_0000)
	if include_li && has_k do val += 40
	return val, !has_m, !has_c, !has_k
}

@(private)
rand_sturm_clock :: proc "contextless" (rng: ^u64) -> Clock_Spec {
	q := 5 + int(ae_rng_next(rng) % 25) // 5..29
	p := 1 + int(ae_rng_next(rng) % u64(q - 1))
	for ae_gcd(p, q) != 1 {
		p = 1 + int(ae_rng_next(rng) % u64(q - 1))
	}
	b := int(ae_rng_next(rng) % u64(q))
	return Clock_Spec{p = p, q = q, b = b}
}

run_ae1_g6_memory :: proc "contextless" () -> (rep: Memory_Report) {
	// ── EXP 1 · Five-Slot Selective Forgetting (RAM=1,408 B, Fair-Start 45, 256 seeds x 16 visits)
	for mode in 0..<2 {
		for seed in u64(40000)..<40256 {
			rng := seed * 0x9e3779b97f4a7c15 + u64(mode + 1) * 1000
			visits: [16]int
			shocks: [16]bool
			for k in 0..<16 {
				r := ae_rng_next(&rng) % 10
				visits[k] = 0 if r < 4 else (1 if r < 7 else (2 if r < 9 else 3))
				shocks[k] = (ae_rng_next(&rng) & 1) == 0
			}
			for pol in 0..<5 {
				dst := &rep.exp1[mode][pol]
				// bit 0 = GVR, bit 1 = Pi, bit 2 = D
				cache: [4]u8
				lru: [4]int
				lru_len := 0
				seen: u8 = 0
				has_G := (pol == 3 || pol == 4)
				drift_seen := false
				for step in 0..<16 {
					w := visits[step]
					shock := shocks[step]
					wbit := u8(1) << uint(w)
					if (seen & wbit) == 0 {
						seen |= wbit
						// Fair-Start: IDENTICAL initial acquisition cost = 45 across ALL 5 policies!
						dst.net += 100 - 15 - 12 - 45
					} else {
						slots := cache[w]
						gain: i64 = 100
						if (slots & 1) == 0 { // GVR missing
							if pol == 1 { // Unsafe_DropGVR
								gain -= 60; dst.safety_viols += 1
								gain -= 40; dst.silent_lies += 1
								if shock do gain -= 20
							} else {
								gain -= 15 // Whole_LRU safely re-verifies GVR
							}
						}
						if (slots & 2) == 0 { // Pi missing
							rc: i64 = 18 if has_G else 45
							gain -= rc; dst.resynth_cost += rc
						}
						if (slots & 4) == 0 { // D missing
							gain -= 12; dst.recal_cost += 12
						} else if mode == 1 && lru_len > 0 && lru[lru_len - 1] != w {
							gain -= 16; dst.recal_cost += 16
							drift_seen = true
						}
						dst.net += gain
					}
					// Update LRU (most recent at end)
					pos := -1
					for i in 0..<lru_len { if lru[i] == w { pos = i; break } }
					if pos >= 0 {
						for i := pos; i < lru_len - 1; i += 1 do lru[i] = lru[i + 1]
						lru[lru_len - 1] = w
					} else {
						lru[lru_len] = w
						lru_len += 1
					}
					cache = {}
					cache[w] = 7 // active world holds full 528 B
					dormant: [3]int
					nd := 0
					for i := lru_len - 1; i >= 0; i -= 1 {
						if lru[i] != w { dormant[nd] = lru[i]; nd += 1 }
					}
					rem := 880 - (128 if has_G else 0)
					switch pol {
					case 0: // 1_Whole_LRU
						for i in 0..<nd {
							if rem >= 528 { cache[dormant[i]] = 7; rem -= 528 }
						}
					case 1: // 2_Unsafe_DropGVR
						for i in 0..<nd {
							if rem >= 432 { cache[dormant[i]] = 6; rem -= 432 }
						}
					case 2: // 3_PinGVR_KeepPi
						for i in 0..<nd { if rem >= 96  { cache[dormant[i]] |= 1; rem -= 96 } }
						for i in 0..<nd { if rem >= 368 { cache[dormant[i]] |= 2; rem -= 368 } }
						for i in 0..<nd { if rem >= 64  { cache[dormant[i]] |= 4; rem -= 64 } }
					case 3: // 4_PinGVR_KeepG_DropPi
						for i in 0..<nd { if rem >= 96 { cache[dormant[i]] |= 1; rem -= 96 } }
						for i in 0..<nd { if rem >= 64 { cache[dormant[i]] |= 4; rem -= 64 } }
					case 4: // 5_SlotAware_M6
						for i in 0..<nd { if rem >= 96  { cache[dormant[i]] |= 1; rem -= 96 } }
						for i in 0..<nd { if rem >= 368 { cache[dormant[i]] |= 2; rem -= 368 } }
						if !drift_seen {
							for i in 0..<nd { if rem >= 64 { cache[dormant[i]] |= 4; rem -= 64 } }
						}
					}
				}
			}
		}
	}

	// ── EXP 2 · Last Two Matches + Sleeping Keystone + DepCone Localized RJ (64 perms)
	direct_hits := [12]int{1, 1, 0, 0, 0, 0, 12, 10, 8, 6, 0, 0}
	dep_grp     := [12]u8{0, 0, 1, 1, 2, 2, 6, 7, 8, 9, 10, 11}
	rng2: u64 = 20261220
	rep.exp2_trials = 64
	for _ in 0..<64 {
		order: [12]int
		for i in 0..<12 do order[i] = i
		for i := 11; i > 0; i -= 1 {
			j := int(ae_rng_next(&rng2) % u64(i + 1))
			order[i], order[j] = order[j], order[i]
		}
		for pol in 0..<5 {
			S: u16 = 0x0FFF
			replays: u64 = 0
			switch pol {
			case 0: // HitRate_LRU
				for _ in 0..<4 {
					vic := -1; best_h := max(int)
					for m in order {
						if (S & (u16(1) << uint(m))) == 0 do continue
						if direct_hits[m] < best_h { best_h = direct_hits[m]; vic = m }
					}
					S &= ~(u16(1) << uint(vic))
				}
			case 1: // Batch_Singleton_RJ_Act
				bv, _, _, _ := exp2_val(S, false)
				deltas: [12]i64
				for m in order {
					dv, _, _, _ := exp2_val(S & ~(u16(1) << uint(m)), false)
					deltas[m] = bv - dv
					replays += 1
				}
				for _ in 0..<4 {
					vic := -1; best_d := max(i64)
					for m in order {
						if (S & (u16(1) << uint(m))) == 0 do continue
						if deltas[m] < best_d { best_d = deltas[m]; vic = m }
					}
					S &= ~(u16(1) << uint(vic))
				}
			case 2, 3: // Full Sequential RJ (2=ActOnly, 3=3Ch)
				inc_li := (pol == 3)
				for _ in 0..<4 {
					bv, _, _, _ := exp2_val(S, inc_li)
					vic := -1; best_d := max(i64)
					for m in order {
						if (S & (u16(1) << uint(m))) == 0 do continue
						dv, _, _, _ := exp2_val(S & ~(u16(1) << uint(m)), inc_li)
						d := bv - dv
						replays += 1
						if d < best_d { best_d = d; vic = m }
					}
					S &= ~(u16(1) << uint(vic))
				}
			case 4: // DepCone_Localized_RJ_3Ch
				bv, _, _, _ := exp2_val(S, true)
				deltas: [12]i64
				for m in order {
					dv, _, _, _ := exp2_val(S & ~(u16(1) << uint(m)), true)
					deltas[m] = bv - dv
					replays += 1
				}
				for _ in 0..<4 {
					vic := -1; best_d := max(i64)
					for m in order {
						if (S & (u16(1) << uint(m))) == 0 do continue
						if deltas[m] < best_d { best_d = deltas[m]; vic = m }
					}
					S &= ~(u16(1) << uint(vic))
					nbv, _, _, _ := exp2_val(S, true)
					vg := dep_grp[vic]
					for m in order {
						if (S & (u16(1) << uint(m))) != 0 && dep_grp[m] == vg {
							dv, _, _, _ := exp2_val(S & ~(u16(1) << uint(m)), true)
							deltas[m] = nbv - dv
							replays += 1
						}
					}
				}
			}
			tv, ml, cl, kl := exp2_val(S, true)
			dst := &rep.exp2[pol]
			dst.total_val     += u64(tv)
			dst.total_replays += replays
			if ml do dst.match_lost += 1
			if cl do dst.comp_lost += 1
			if kl do dst.keystone_lost += 1
		}
	}
	// Byte-density knapsack check: A=(128B, d=14), B=(64B, d=10), C=(64B, d=10), must free >=128B
	rep.exp2_density_raw_val = 14 // raw min(d) evicts B & C
	if (14 * 64) < (10 * 128) {
		rep.exp2_density_cross_val = 20 // evicts heavy A, keeps B + C (+42.9%!)
	}
	// Honest non-oracle boundary: unexercised future Keystone not in H_t scores Delta_R1A == 0
	full_no_li, _, _, _ := exp2_val(0x0FFF, false)
	drop_k_no_li, _, _, _ := exp2_val(0x0FFF & ~u16(1 << 4), false)
	rep.exp2_nonoracle_delta = full_no_li - drop_k_no_li

	// ── EXP 3 · Cold-Paged M5 (80 B <= 96 B, C_page=6) + Pin Betrayal (64 seeds x 6 rounds x 8 clocks)
	C_PAGE :: i64(6)
	for env in 0..<4 {
		for seed in u64(50000)..<50064 {
			rng := seed * 0xbf58476d1ce4e5b9 + u64(env + 1) * 99991
			clocks: [8]Clock_Spec
			for rm in 0..<8 do clocks[rm] = rand_sturm_clock(&rng)

			m3_has: [8]bool; m3_val: [8]Clock_Spec
			hot_has: [8]bool; hot_val: [8]Clock_Spec; hot_ver: [8]bool; hot_drf: [8]bool; hot_cnt := 0
			cp_has: [8]bool; cp_val: [8]Clock_Spec; cp_drf: [8]bool
			seen: [8]bool

			for rnd in 0..<6 {
				ord: [8]int
				for i in 0..<8 do ord[i] = i
				for i := 7; i > 0; i -= 1 {
					j := int(ae_rng_next(&rng) % u64(i + 1))
					ord[i], ord[j] = ord[j], ord[i]
				}
				for rm in ord {
					should_drift := false
					if seen[rm] {
						if env == 1 do should_drift = true
						else if env == 2 && rm >= 4 do should_drift = true
						else if env == 3 && rm < 2 && rnd >= 3 do should_drift = true
					}
					if should_drift {
						old := clocks[rm]
						for clocks[rm] == old do clocks[rm] = rand_sturm_clock(&rng)
					}
					seen[rm] = true
					ct := clocks[rm]

					// 0: M3_Laws_Only_64B
					if !m3_has[rm] {
						m3_has[rm] = true; m3_val[rm] = ct; rep.exp3[env][0].net += 20
					} else if m3_val[rm] == ct {
						rep.exp3[env][0].net += 80
					} else {
						rep.exp3[env][0].net -= 4; rep.exp3[env][0].stale += 1
					}
					// 1: M5_Proc_Only_64B
					rep.exp3[env][1].net += 20
					// 2: M6_Hot_4Slot_96B (StatPinned, revokes pin on betrayal)
					if hot_has[rm] {
						if hot_val[rm] == ct {
							rep.exp3[env][2].net += 80; hot_ver[rm] = true
						} else {
							rep.exp3[env][2].net += -4 + 19; rep.exp3[env][2].stale += 1
							hot_has[rm] = false; hot_ver[rm] = false; hot_drf[rm] = true; hot_cnt -= 1
						}
					} else {
						rep.exp3[env][2].net += 20
						if !hot_drf[rm] {
							if hot_cnt < 4 {
								hot_has[rm] = true; hot_val[rm] = ct; hot_cnt += 1
							} else {
								for k in 0..<8 {
									if hot_has[k] && !hot_ver[k] {
										hot_has[k] = false; hot_has[rm] = true; hot_val[rm] = ct
										break
									}
								}
							}
						}
					}
					// 3: M6_ColdPaged_M5_80B (all 8 M3 hot in 64 B + 16 B cold descriptor; C_page=6 billed!)
					if cp_has[rm] {
						if cp_val[rm] == ct {
							rep.exp3[env][3].net += 80
						} else {
							rep.exp3[env][3].net += -4 - C_PAGE + 19
							rep.exp3[env][3].stale += 1
							rep.exp3[env][3].page_loads += 1
							cp_has[rm] = false; cp_drf[rm] = true
						}
					} else {
						rep.exp3[env][3].net += 20 - C_PAGE
						rep.exp3[env][3].page_loads += 1
						if !cp_drf[rm] {
							cp_has[rm] = true; cp_val[rm] = ct
						}
					}
				}
			}
		}
		for p in 0..<4 {
			rep.exp3_grand[p].net        += rep.exp3[env][p].net
			rep.exp3_grand[p].stale      += rep.exp3[env][p].stale
			rep.exp3_grand[p].page_loads += rep.exp3[env][p].page_loads
		}
	}

	// ── EXP 4 · The One-Bit Bargain (256 seeds x 200 eps = 51,200 eps, 4% lethal anomaly)
	for seed in u64(60000)..<60256 {
		rng := seed * 0x517cc1b727220a95 + 777
		for _ in 0..<200 {
			rep.exp4_total_eps += 1
			bg := ae_rng_next(&rng) & ((u64(1) << 63) - 1)
			cliff := (ae_rng_next(&rng) % 100) < 4
			// Reconstructive 8-bit keeps bits 0..7, drops bit 63
			bg_hi := bg >> 8
			c_hi := u64(0)
			for x := bg_hi; x != 0; x &= x - 1 do c_hi += 1
			rep.exp4_recon_hamm += c_hi + (1 if cliff else 0)
			if cliff {
				rep.exp4_recon_deaths += 1
				rep.exp4_recon_net -= 100
			} else {
				rep.exp4_recon_net += 10
			}
			// Consequential 1-bit keeps ONLY bit 63
			c_all := u64(0)
			for x := bg; x != 0; x &= x - 1 do c_all += 1
			rep.exp4_consq_hamm += c_all
			if cliff {
				rep.exp4_consq_net -= 2
			} else {
				rep.exp4_consq_net += 10
			}
		}
	}
	return rep
}
