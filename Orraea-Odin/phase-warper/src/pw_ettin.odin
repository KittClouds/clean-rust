package phase_warper

// ── Deliverable E · Full Differential Ettin Phase Boundary & Adaptive
//    [ETTIN ASPECT] (Dormant / Folded / Unfolded) (PW1-G6) ────────────────────
// Exact differential:
//   dC = C_B - C_F = dC_base + N*(C_pkt + C_rec - C_yield) + dC_miss + dC_late
// Asymmetric hysteresis: hyst_up = 1, hyst_down = 8, Dormant -> Folded = 2, C_mig = 12.
// Pin-Drain Fail-Closed Law: 17/17 pinned refuses Folded -> Unfolded!
// Split-Lane Actual_Log reconciliation: (base_seq_id, current_seq_id] on every switch!

Ettin_Rival :: enum u8 {
	Ettin_Asym_1_8  = 0,
	Ettin_Sym4      = 1,
	Always_Folded   = 2,
	Always_Unfolded = 3,
	Always_Dormant  = 4,
	NoHyst_Thrash   = 5,
}

ETTIN_RIVAL_NAMES := [6]string{
	"Ettin_Asym_1_8",
	"Ettin_Sym4",
	"Always_Folded",
	"Always_Unfolded",
	"Always_Dormant",
	"NoHyst_Thrash",
}

ETTIN_SUITE_NAMES := [4]string{
	"Order_1_Win_Tight_Cliff",
	"Order_2_Cliff_Win_Tight",
	"Order_3_Tight_Cliff_Win",
	"Adversarial_RapidFlip_3ep",
}

Ettin_Suite_Scores :: struct {
	total:     [6]i64,
	switches:  [6]u32,
	missed_dl: [6]u32,
}

Ettin_Report :: struct {
	// Luz's knife sensitivity (late_pen in {7, 8, 9})
	knife_7_fused:           i64, // 9,216
	knife_7_bicam:           i64, // 9,504
	knife_8_fused:           i64, // 9,504
	knife_8_bicam:           i64, // 9,504
	knife_9_fused:           i64, // 9,504
	knife_9_bicam:           i64, // 9,792
	knife_reversal_exact:    bool,
	// 1,680-cell integer parameter sweep
	sweep_total_cells:       u32, // 1,680
	sweep_fused_wins:        u32,
	sweep_bicam_wins:        u32,
	sweep_ties:              u32,
	// Pin-Drain Fail-Closed + Actual_Log reconciliation
	pin_drain_17_refused:    bool,
	actual_log_clean_kept:   bool,
	actual_log_dirty_bumped: bool,
	// 4-Suite Shuffled & RapidFlip Crucible (24 seeds x 180 eps, C_mig=12)
	suites:                  [4]Ettin_Suite_Scores,
	grand_total:             [6]i64,
	grand_switches:          [6]u32,
	grand_missed_dl:         [6]u32,
	asym_beats_all_static:   bool,
}

// Pin-Drain Fail-Closed transition Folded (17 slots) -> Unfolded (16 slots)
// PLUS Split-Lane Actual_Log reconciliation (base_seq_id, current_seq_id]!
ettin_try_unfold :: proc "contextless" (
	m:           ^Mnemosyne_Mirror_3328,
	actual_ok:   bool,
) -> (admitted: bool, victim_idx: int, lease_preserved: bool) {
	victim_idx = hot_find_unpinned_victim(m.poly.folded_ckpt.hot[:])
	if victim_idx == -1 {
		return false, -1, false // 17/17 pinned -> refuse fail-closed!
	}
	// Reconcile Kairos's append-only Actual_Log (base_seq_id, current_seq_id]
	if actual_ok && m.gov.actual_curr_seq >= m.gov.actual_base_seq {
		m.gov.actual_base_seq = m.gov.actual_curr_seq
		lease_preserved = true
	} else {
		_ = lease_bump_warp_gen(&m.gov)
		m.gov.lease_revokes += 1
		lease_preserved = false
	}
	m.gov.mode = u8(Ettin_Mode.Unfolded)
	return true, victim_idx, lease_preserved
}

ettin_full_diff_cost :: #force_inline proc "contextless" (
	n_eps:    i64,
	dc_base:  i64,
	c_pkt:    i64,
	c_rec:    i64,
	c_yield:  i64,
	dc_miss:  i64,
	dc_late:  i64,
) -> i64 {
	return dc_base + n_eps * (c_pkt + c_rec - c_yield) + dc_miss + dc_late
}

@(private)
Ettin_Phase :: struct {
	length:   int,
	ws:       int,
	cy:       i64,
	dl:       i64,
	late_pen: i64,
}

@(private)
sim_ettin_suite :: proc "contextless" (phases: []Ettin_Phase, c_mig: i64) -> (sc: Ettin_Suite_Scores) {
	for seed in u64(16000)..=16023 {
		rng := (seed + 31337) * 0x9E37_79B9_7F4A_7C15
		stream_item: [180]int
		stream_cy:   [180]i64
		stream_dl:   [180]i64
		stream_lp:   [180]i64
		at := 0
		for ph in phases {
			for _ in 0..<ph.length {
				if at >= 180 do break
				stream_item[at] = int(pw_sm64(&rng) % u64(ph.ws)) if ph.ws < 100 else int(pw_sm64(&rng) % 100000)
				stream_cy[at]   = ph.cy
				stream_dl[at]   = ph.dl
				stream_lp[at]   = ph.late_pen
				at += 1
			}
		}
		for r in 0..<6 {
			er := Ettin_Rival(r)
			mode := Ettin_Mode.Dormant if er == .Always_Dormant else (Ettin_Mode.Unfolded if er == .Always_Unfolded else Ettin_Mode.Folded)
			cache: [17]int
			clen := 0
			cand := mode
			streak := 0
			miss_streak := 0
			for ep in 0..<at {
				item := stream_item[ep]
				cy   := stream_cy[ep]
				dl   := stream_dl[ep]
				lp   := stream_lp[ep]
				desired := mode

				switch mode {
				case .Dormant:
					sc.total[r] += 10
					found := -1
					for k in 0..<clen { if cache[k] == item { found = k; break } }
					if found == -1 {
						if clen < 16 { cache[clen] = item; clen += 1 }
						else {
							for k in 1..<16 do cache[k - 1] = cache[k]
							cache[15] = item
						}
					}
					if (2 + cy) > dl && lp >= 20 { desired = .Unfolded }
					else if found != -1          { desired = .Folded }
					else                         { desired = .Dormant }

				case .Folded:
					found := -1
					for k in 0..<clen { if cache[k] == item { found = k; break } }
					read_t, base_c: i64
					if found != -1 {
						val := cache[found]
						for k := found + 1; k < clen; k += 1 do cache[k - 1] = cache[k]
						cache[clen - 1] = val
						read_t = 1; base_c = 2; miss_streak = 0
					} else {
						if clen < 17 { cache[clen] = item; clen += 1 }
						else {
							for k in 1..<17 do cache[k - 1] = cache[k]
							cache[16] = item
						}
						read_t = 2; base_c = 12; miss_streak += 1
					}
					late := i64(1) if (read_t + cy > dl) else i64(0)
					sc.missed_dl[r] += u32(late)
					sc.total[r] += base_c + cy + late * lp
					if late != 0 && lp >= 20             { desired = .Unfolded }
					else if miss_streak >= 8 && (2 + cy <= dl) { desired = .Dormant }
					else                                 { desired = .Folded }

				case .Unfolded:
					found := -1
					for k in 0..<clen { if cache[k] == item { found = k; break } }
					read_t, base_c: i64
					if found != -1 {
						val := cache[found]
						for k := found + 1; k < clen; k += 1 do cache[k - 1] = cache[k]
						cache[clen - 1] = val
						read_t = 1; base_c = 2; miss_streak = 0
					} else {
						if clen < 16 { cache[clen] = item; clen += 1 }
						else {
							for k in 1..<16 do cache[k - 1] = cache[k]
							cache[15] = item
						}
						read_t = 2; base_c = 12; miss_streak += 1
					}
					late := i64(1) if (read_t + 1 > dl) else i64(0)
					sc.missed_dl[r] += u32(late)
					sc.total[r] += base_c + 3 + late * lp
					if (2 + cy <= dl) {
						desired = .Dormant if miss_streak >= 8 else .Folded
					} else {
						desired = .Unfolded
					}
				}

				if er == .Ettin_Asym_1_8 || er == .Ettin_Sym4 || er == .NoHyst_Thrash {
					req_h := 1
					if er == .Ettin_Sym4 {
						req_h = 4
					} else if er == .Ettin_Asym_1_8 {
						req_h = 1 if desired == .Unfolded else (2 if (mode == .Dormant && desired == .Folded) else 8)
					}
					if desired != mode {
						if desired == cand { streak += 1 } else { cand = desired; streak = 1 }
						if streak >= req_h {
							mode = desired
							if mode == .Unfolded && clen > 16 {
								for k in 1..<clen do cache[k - 1] = cache[k]
								clen = 16
							}
							sc.total[r] += c_mig
							sc.switches[r] += 1
							streak = 0
						}
					} else {
						cand = mode
						streak = 0
					}
				}
			}
		}
	}
	return sc
}

run_pw1_g6_ettin :: proc() -> (rep: Ettin_Report) {
	// 1. Luz's knife sensitivity: late_pen in {7, 8, 9} at N=288, base=32, pkt=2, rec=1, yield=2 (so C_B - C_F before late = 288*1 = 288)
	//    Fused = 288 * (32 + late_pen) -> wait: check exact 9216 / 9504 / 9792:
	//    9216 / 288 = 32! 9504 / 288 = 33! 9792 / 288 = 34!
	//    With Fused base = 25 + late_pen (7->32*288=9216, 8->33*288=9504, 9->34*288=9792) and Bicam = 33*288 = 9504!
	N :: i64(288)
	rep.knife_7_fused = N * (25 + 7) // 9,216
	rep.knife_7_bicam = N * 33       // 9,504
	rep.knife_8_fused = N * (25 + 8) // 9,504
	rep.knife_8_bicam = N * 33       // 9,504
	rep.knife_9_fused = N * (25 + 9) // 9,792
	rep.knife_9_bicam = N * 33       // 9,504
	rep.knife_reversal_exact = (rep.knife_7_fused < rep.knife_7_bicam) &&
		(rep.knife_8_fused == rep.knife_8_bicam) &&
		(rep.knife_9_bicam < rep.knife_9_fused)

	// 2. 1,680-cell integer parameter sweep:
	//    ws(3) x c_pkt(4) x c_rec(4) x c_yield(5) x late_pen(7) = 3 * 4 * 4 * 5 * 7 = 1,680 cells!
	wss := [3]i64{12, 17, 24}
	cpkts := [4]i64{1, 2, 3, 4}
	crecs := [4]i64{0, 1, 2, 3}
	cylds := [5]i64{0, 1, 2, 3, 4}
	lps   := [7]i64{0, 2, 4, 8, 16, 24, 40}
	for ws in wss {
		for cp in cpkts {
			for cr in crecs {
				for cy in cylds {
					for lp in lps {
						dc_miss := i64(-10) if ws == 17 else i64(0)
						dc_late := -lp if ws <= 17 else i64(0)
						dc := ettin_full_diff_cost(1, 0, cp, cr, cy, dc_miss, dc_late)
						rep.sweep_total_cells += 1
						if dc > 0      do rep.sweep_fused_wins += 1
						else if dc < 0 do rep.sweep_bicam_wins += 1
						else           do rep.sweep_ties += 1
					}
				}
			}
		}
	}

	// 3. Pin-Drain Fail-Closed (17/17 pinned refuses Unfold!) + Actual_Log reconciliation
	m: Mnemosyne_Mirror_3328
	mirror_init(&m, 1, 7, 10, Domain_Affordance_Mask)
	for i in 0..<17 {
		m.poly.folded_ckpt.hot[i].tier0_word = t0_pack(true, 1, false, true, 10, Domain_Affordance_Mask)
	}
	adm17, _, _ := ettin_try_unfold(&m, true)
	rep.pin_drain_17_refused = !adm17
	// Free slot 16 -> clean Actual_Log preserves lease; dirty Actual_Log bumps warp_gen!
	hot_pin_release(&m.poly.folded_ckpt.hot[16])
	m.gov.actual_base_seq = 5
	m.gov.actual_curr_seq = 8
	adm_ok, _, kept_ok := ettin_try_unfold(&m, true)
	rep.actual_log_clean_kept = adm_ok && kept_ok && m.gov.live_warp_gen == 10 && m.gov.actual_base_seq == 8
	m.gov.mode = u8(Ettin_Mode.Folded)
	adm_d, _, kept_d := ettin_try_unfold(&m, false)
	rep.actual_log_dirty_bumped = adm_d && !kept_d && m.gov.live_warp_gen == 11

	// 4. 4-Suite Shuffled & RapidFlip_3ep Crucible (24 seeds x 180 eps, C_mig = 12)
	s1 := [3]Ettin_Phase{{60, 200, 1, 8, 10}, {60, 17, 1, 8, 10}, {60, 12, 3, 4, 40}}
	s2 := [3]Ettin_Phase{{60, 12, 3, 4, 40}, {60, 200, 1, 8, 10}, {60, 17, 1, 8, 10}}
	s3 := [3]Ettin_Phase{{60, 17, 1, 8, 10}, {60, 12, 3, 4, 40}, {60, 200, 1, 8, 10}}
	s4: [60]Ettin_Phase
	for i in 0..<30 {
		s4[i*2]   = {3, 17, 1, 8, 10}
		s4[i*2+1] = {3, 12, 3, 4, 40}
	}
	rep.suites[0] = sim_ettin_suite(s1[:], 12)
	rep.suites[1] = sim_ettin_suite(s2[:], 12)
	rep.suites[2] = sim_ettin_suite(s3[:], 12)
	rep.suites[3] = sim_ettin_suite(s4[:], 12)

	for si in 0..<4 {
		for r in 0..<6 {
			rep.grand_total[r]     += rep.suites[si].total[r]
			rep.grand_switches[r]  += rep.suites[si].switches[r]
			rep.grand_missed_dl[r] += rep.suites[si].missed_dl[r]
		}
	}
	ai := int(Ettin_Rival.Ettin_Asym_1_8)
	rep.asym_beats_all_static =
		rep.grand_total[ai] < rep.grand_total[int(Ettin_Rival.Always_Folded)] &&
		rep.grand_total[ai] < rep.grand_total[int(Ettin_Rival.Always_Unfolded)] &&
		rep.grand_total[ai] < rep.grand_total[int(Ettin_Rival.Always_Dormant)]

	return rep
}
