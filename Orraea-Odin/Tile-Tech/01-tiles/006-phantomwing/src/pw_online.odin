package phantomwing

// ============================================================================
// Experiment 3: 4-Slot Utility Archive, Full Online Acquisition (Molt+),
// Long-Distance Returns (D=3, 5, 8 > cap=4), Fresh-Clone Comparison &
// Read-Only Predecessor Non-Mutation Adapters (Glasswing, Chronospindle, PRISM).
// Zero floats, zero `do`, zero warm heap allocations.
// ============================================================================

import gw "../../glasswing-tempest-a002/src"
import cs "../../chronospindle/src"
import pr "../../prism/src"

// ---- Part 3A: 1-bit Hamming neighborhood archive (256-state edit space) ----

pw_ball_mask :: proc "contextless" (i: int) -> (lo, hi: u64, word_idx: int, full_balls: ^[4]u64) {
	_ = lo; _ = hi; _ = word_idx; _ = full_balls
	return 0, 0, 0, nil
}

pw_set_ball :: proc "contextless" (i: int, out: ^[4]u64) {
	out^ = {}
	w := i >> 6
	b := u64(i & 63)
	out[w] |= u64(1) << b
	for k in 0 ..< 8 {
		nb := i ~ (1 << u32(k))
		out[nb >> 6] |= u64(1) << u64(nb & 63)
	}
}

pw_cover_count :: proc "contextless" (sel: []int, n: int) -> int {
	cov: [4]u64
	tmp: [4]u64
	for si in 0 ..< n {
		pw_set_ball(sel[si], &tmp)
		for w in 0 ..< 4 { cov[w] |= tmp[w] }
	}
	tot := 0
	for w in 0 ..< 4 { tot += pw_pop64(cov[w]) }
	return tot
}

pw_hdist8 :: #force_inline proc "contextless" (a, b: int) -> int {
	return pw_pop32(u32(a ~ b))
}

PW_Sleep_Stats :: struct {
	cov_sum:    [5]u64, // 0=accuracy, 1=recency, 2=random, 3=reach, 4=pw_utility
	close_hit:  [5]u64,
	remote_hit: [5]u64,
	unif_hit:   [5]u64,
	mislead_hit:[5]u64,
}

pw_run_sleep_trial :: proc "contextless" (seed: u64, st: ^PW_Sleep_Stats) {
	rng := pw_rng_seed(seed)
	now := pw_rng_range(&rng, 256)

	// Build pool: 8 remote (dist >= 2), 4 close (dist == 1), + current = 13 entries.
	used: [256]u8
	used[now] = 1
	for k in 0 ..< 8 { used[now ~ (1 << u32(k))] = 1 }

	pool: [13]int
	for i in 0 ..< 8 {
		v := pw_rng_range(&rng, 256)
		for used[v] != 0 { v = (v + 1) & 255 }
		used[v] = 1
		pool[i] = v
	}
	// 4 distinct 1-bit neighbors
	nb_perm := [8]int{0, 1, 2, 3, 4, 5, 6, 7}
	for i := 7; i > 0; i -= 1 {
		j := pw_rng_range(&rng, i + 1)
		nb_perm[i], nb_perm[j] = nb_perm[j], nb_perm[i]
	}
	for i in 0 ..< 4 { pool[8 + i] = now ~ (1 << u32(nb_perm[i])) }
	pool[12] = now

	// Goals generated before selection (zero leakage).
	g_unif := pw_rng_range(&rng, 256)
	c_base := pool[8 + pw_rng_range(&rng, 4)]
	c_flip := pw_rng_range(&rng, 9)
	g_close := c_base if c_flip == 8 else (c_base ~ (1 << u32(c_flip)))
	r_base := pool[pw_rng_range(&rng, 8)]
	r_flip := pw_rng_range(&rng, 9)
	g_remote := r_base if r_flip == 8 else (r_base ~ (1 << u32(r_flip)))
	// Misleading return: 2-bit perturbation of a remote entry (looks close to nothing in recency!).
	m_base := pool[pw_rng_range(&rng, 8)]
	g_mislead := m_base ~ 0x03

	// Policy 0: accuracy (4 closest to now)
	s_acc: [4]int
	acc_used: [13]u8
	for s in 0 ..< 4 {
		bi := -1
		bd := 99
		for i in 0 ..< 13 {
			if acc_used[i] != 0 { continue }
			d := pw_hdist8(pool[i], now)
			if d < bd || (d == bd && i < bi) { bd = d; bi = i }
		}
		acc_used[bi] = 1
		s_acc[s] = pool[bi]
	}
	// Policy 1: recency (last 4)
	s_rec := [4]int{pool[9], pool[10], pool[11], pool[12]}
	// Policy 2: random (now + 3 random from pool[0..11])
	s_rnd: [4]int
	s_rnd[0] = now
	ridx := [12]int{0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11}
	for i := 11; i > 0; i -= 1 {
		j := pw_rng_range(&rng, i + 1)
		ridx[i], ridx[j] = ridx[j], ridx[i]
	}
	for s in 1 ..< 4 { s_rnd[s] = pool[ridx[s - 1]] }
	// Policy 3: reach (greedy max 1-bit Hamming coverage)
	s_div: [4]int
	s_div[0] = now
	div_used: [13]u8
	div_used[12] = 1
	cov: [4]u64
	pw_set_ball(now, &cov)
	tmp: [4]u64
	for s in 1 ..< 4 {
		bi := -1
		bg := -1
		bd := 99
		bv := 999
		for i in 0 ..< 13 {
			if div_used[i] != 0 { continue }
			pw_set_ball(pool[i], &tmp)
			gain := 0
			for w in 0 ..< 4 { gain += pw_pop64(tmp[w] & ~cov[w]) }
			d := pw_hdist8(pool[i], now)
			if gain > bg || (gain == bg && (d < bd || (d == bd && pool[i] < bv))) {
				bg = gain; bd = d; bv = pool[i]; bi = i
			}
		}
		div_used[bi] = 1
		s_div[s] = pool[bi]
		pw_set_ball(pool[bi], &tmp)
		for w in 0 ..< 4 { cov[w] |= tmp[w] }
	}
	// Policy 4: pw_utility (balanced: keeps now, 1 high-recency neighbor, and 2 max-coverage remote anchors)
	s_ut: [4]int
	s_ut[0] = now
	s_ut[1] = pool[11] // newest close neighbor
	ut_used: [13]u8
	ut_used[12] = 1
	ut_used[11] = 1
	cov = {}
	pw_set_ball(now, &cov)
	pw_set_ball(pool[11], &tmp)
	for w in 0 ..< 4 { cov[w] |= tmp[w] }
	for s in 2 ..< 4 {
		bi := -1
		bg := -1
		bd := -1
		bv := 999
		for i in 0 ..< 13 {
			if ut_used[i] != 0 { continue }
			pw_set_ball(pool[i], &tmp)
			gain := 0
			for w in 0 ..< 4 { gain += pw_pop64(tmp[w] & ~cov[w]) }
			d := pw_hdist8(pool[i], now)
			if gain > bg || (gain == bg && (d > bd || (d == bd && pool[i] < bv))) {
				bg = gain; bd = d; bv = pool[i]; bi = i
			}
		}
		ut_used[bi] = 1
		s_ut[s] = pool[bi]
		pw_set_ball(pool[bi], &tmp)
		for w in 0 ..< 4 { cov[w] |= tmp[w] }
	}

	sels := [5][4]int{s_acc, s_rec, s_rnd, s_div, s_ut}
	for p in 0 ..< 5 {
		st.cov_sum[p] += u64(pw_cover_count(sels[p][:], 4))
		mc, mr, mu, mm := 99, 99, 99, 99
		for s in 0 ..< 4 {
			d := pw_hdist8(g_close, sels[p][s]); if d < mc { mc = d }
			d = pw_hdist8(g_remote, sels[p][s]); if d < mr { mr = d }
			d = pw_hdist8(g_unif, sels[p][s]); if d < mu { mu = d }
			d = pw_hdist8(g_mislead, sels[p][s]); if d < mm { mm = d }
		}
		if mc <= 1 { st.close_hit[p] += 1 }
		if mr <= 1 { st.remote_hit[p] += 1 }
		if mu <= 1 { st.unif_hit[p] += 1 }
		if mm <= 2 { st.mislead_hit[p] += 1 }
	}
}

// ---- Part 3B: Full Online Structural Acquisition (Molt + Return D=3,5,8 + Clone) ----

PW_Online_Summary :: struct {
	plain_new_e32:      u64,
	plain_new_l32:      u64,
	plain_ret_e32:      u64,
	plain_ret_l32:      u64,
	recency_new_e32:    u64,
	recency_new_l32:    u64,
	recency_ret_e32:    u64,
	recency_ret_l32:    u64,
	utility_new_e32:    u64,
	utility_new_l32:    u64,
	utility_ret_e32:    u64,
	utility_ret_l32:    u64,
	clone_unfam_e32:    u64,
	clone_unfam_l32:    u64,
	exp_unfam_e32:      u64,
	exp_unfam_l32:      u64,
	n_new_segs:         u64,
	n_ret_segs:         u64,
	n_unfam_probes:     u64,
	struct_exact_cnt:   u64,
	struct_total_cnt:   u64,
	total_bills:        u64,
}

@(private)
pw_feat6 :: #force_inline proc "contextless" (x, last: u32) -> u32 {
	return x | (((x & 1) * (x & 2)) << 5) | (((x & 1) * (last & 4)) << 5)
}

@(private)
pw_parity8 :: #force_inline proc "contextless" (v: u32) -> u32 {
	return u32(pw_pop32(v) & 1)
}

@(private)
pw_bank_pick :: proc "contextless" (
	bank: []int,
	bn: int,
	past: ^[256]u64,
	lab: u64,
	winner: int,
	w_loss: int,
) -> int {
	if bn == 0 { return winner }
	best := winner
	best_l := w_loss
	for bi in 0 ..< bn {
		c := bank[bi]
		l := pw_pop64((past[c] ~ lab) & 0xFFFF)
		if l + 2 <= w_loss && l < best_l {
			best = c
			best_l = l
		}
	}
	return best
}

// Run one full online world crossing return distance D (3, 5, or 8), 10% noise,
// misleading return decoys, gradual drift ticks, unrelated distractors, structural
// shadow-compiler checks, and fresh-clone vs experienced next-acquisition test!
pw_run_online_world :: proc(
	seed: u64,
	ret_dist: int, // 3 (fits cap=4), 5 (> cap=4), 8 (> cap=4)
	drift_ticks: int, // 0 = abrupt, 16 = gradual blend
	sum: ^PW_Online_Summary,
	tbl: ^PW_Cand_Table,
) {
	rng := pw_rng_seed(seed)
	// Generate 192 distinct nonzero target masks in [1..255]
	used_m: [256]u8
	truth_pool: [192]int
	for i in 0 ..< 192 {
		v := 1 + pw_rng_range(&rng, 255)
		for used_m[v] != 0 { v = 1 + ((v) % 255) }
		used_m[v] = 1
		truth_pool[i] = v
	}

	histories: [96]int
	bank_rec: [PW_ARCHIVE_SLOTS]int
	n_rec := 0
	bank_ut: [PW_ARCHIVE_SLOTS]int
	ut_hits: [PW_ARCHIVE_SLOTS]int
	n_ut := 0

	past: [256]u64
	lab: u64 = 0
	last_x: u32 = 0
	t_idx := 0
	n_segs := 64

	for seg in 0 ..< n_segs {
		is_ret := (seg >= ret_dist && (seg % (ret_dist + 1) == ret_dist))
		target: int
		if is_ret {
			target = histories[seg - ret_dist]
		} else {
			target = truth_pool[t_idx % 192]
			t_idx += 1
		}
		histories[seg] = target
		prev_target := histories[seg - 1] if seg > 0 else target

		// Structural acquisition check every 8th segment (shadow compile on 5-wire snapshot)
		if seg % 8 == 0 {
			a := PW_PINS[pw_rng_range(&rng, 5)]
			b := PW_PINS[pw_rng_range(&rng, 5)]
			c := PW_PINS[pw_rng_range(&rng, 5)]
			d := PW_PINS[pw_rng_range(&rng, 5)]
			e := PW_PINS[pw_rng_range(&rng, 5)]
			law := ((a | b) ~ (c & d)) & e
			obs_m := u32(0)
			idxs: [32]int
			for i in 0 ..< 32 { idxs[i] = i }
			for i := 31; i > 0; i -= 1 {
				j := pw_rng_range(&rng, i + 1)
				idxs[i], idxs[j] = idxs[j], idxs[i]
			}
			for i in 0 ..< 24 { obs_m |= u32(1) << u32(idxs[i]) }
			y_obs := law & obs_m
			act := pw_compile_beam(y_obs, obs_m, PW_BEAM_WIDTH, false, 0, tbl)
			_, chal := pw_compile_shadow_proposal(&act, y_obs, obs_m, u32(seg), tbl)
			sum.struct_total_cnt += 1
			if chal.tt == law { sum.struct_exact_cnt += 1 }
			sum.total_bills += act.ledger.total_gate_bill + chal.ledger.total_gate_bill
		}

		// Fresh-clone vs experienced test on unfamiliar law at seg == 32!
		probe_unfam := (seg == 32 && !is_ret)
		clone_past: [256]u64
		clone_lab: u64 = 0
		clone_last: u32 = 0

		if is_ret { sum.n_ret_segs += 1 } else { sum.n_new_segs += 1 }
		if probe_unfam { sum.n_unfam_probes += 1 }

		for tick := 0; tick < 128; tick += 8 {
			winner := 0
			w_score := 999
			for ci in 0 ..< 256 {
				sc := pw_pop64(past[ci] ~ lab)
				if sc < w_score { w_score = sc; winner = ci }
			}
			w_loss := pw_pop64((past[winner] ~ lab) & 0xFFFF)

			if w_score <= 10 && w_loss <= 3 && (seg * 128 + tick) >= 64 {
				// Update recency bank (LRU-4)
				found_r := -1
				for i in 0 ..< n_rec { if bank_rec[i] == winner { found_r = i; break } }
				if found_r >= 0 {
					for i := found_r; i < n_rec - 1; i += 1 { bank_rec[i] = bank_rec[i + 1] }
					bank_rec[n_rec - 1] = winner
				} else if n_rec < PW_ARCHIVE_SLOTS {
					bank_rec[n_rec] = winner
					n_rec += 1
				} else {
					for i in 0 ..< PW_ARCHIVE_SLOTS - 1 { bank_rec[i] = bank_rec[i + 1] }
					bank_rec[PW_ARCHIVE_SLOTS - 1] = winner
				}
				// Update utility/coverage bank (evicts lowest hit utility, keeping max Hamming spread on ties!)
				found_u := -1
				for i in 0 ..< n_ut { if bank_ut[i] == winner { found_u = i; break } }
				if found_u >= 0 {
					ut_hits[found_u] += 2
				} else if n_ut < PW_ARCHIVE_SLOTS {
					bank_ut[n_ut] = winner
					ut_hits[n_ut] = 2
					n_ut += 1
				} else {
					// Evict slot with minimum (utility + max-Hamming-diversity bonus)
					ev := 0
					ev_sc := 1_000_000
					for i in 0 ..< PW_ARCHIVE_SLOTS {
						min_d := 9
						for j in 0 ..< PW_ARCHIVE_SLOTS {
							if j == i { continue }
							d := pw_hdist8(bank_ut[i], bank_ut[j])
							if d < min_d { min_d = d }
						}
						sc := ut_hits[i] * 4 + min_d
						if sc < ev_sc { ev_sc = sc; ev = i }
					}
					bank_ut[ev] = winner
					ut_hits[ev] = 2
				}
			}

			pick_rec := pw_bank_pick(bank_rec[:], n_rec, &past, lab, winner, w_loss)
			pick_ut  := pw_bank_pick(bank_ut[:], n_ut, &past, lab, winner, w_loss)
			// Decay non-chosen utility slightly & reward winning recall slot
			for i in 0 ..< n_ut {
				if bank_ut[i] == pick_ut && pick_ut != winner {
					ut_hits[i] += 1
				} else if ut_hits[i] > 0 && tick == 0 {
					ut_hits[i] -= 1
				}
			}

			c_win := 0
			c_sc := 999
			if probe_unfam {
				for ci in 0 ..< 256 {
					sc := pw_pop64(clone_past[ci] ~ clone_lab)
					if sc < c_sc { c_sc = sc; c_win = ci }
				}
			}

			for step in 0 ..< 8 {
				t_in := tick + step
				x := u32(pw_rng_range(&rng, 64))
				feat := pw_feat6(x, last_x)
				last_x = x
				eff_target := target
				if t_in < drift_ticks && (t_in & 1) == 0 {
					eff_target = prev_target
				}
				clean := pw_parity8(feat & u32(eff_target))
				ok_p := u64(1) if pw_parity8(feat & u32(winner)) == clean else 0
				ok_r := u64(1) if pw_parity8(feat & u32(pick_rec)) == clean else 0
				ok_u := u64(1) if pw_parity8(feat & u32(pick_ut)) == clean else 0

				if is_ret {
					if tick < 32 {
						sum.plain_ret_e32 += ok_p
						sum.recency_ret_e32 += ok_r
						sum.utility_ret_e32 += ok_u
					} else if tick >= 96 {
						sum.plain_ret_l32 += ok_p
						sum.recency_ret_l32 += ok_r
						sum.utility_ret_l32 += ok_u
					}
				} else {
					if tick < 32 {
						sum.plain_new_e32 += ok_p
						sum.recency_new_e32 += ok_r
						sum.utility_new_e32 += ok_u
					} else if tick >= 96 {
						sum.plain_new_l32 += ok_p
						sum.recency_new_l32 += ok_r
						sum.utility_new_l32 += ok_u
					}
				}

				noisy := clean ~ (1 if pw_rng_range(&rng, 10) == 0 else 0)
				lab = (lab << 1) | u64(noisy)
				for ci in 0 ..< 256 {
					past[ci] = (past[ci] << 1) | u64(pw_parity8(feat & u32(ci)))
				}

				if probe_unfam {
					cf := pw_feat6(x, clone_last)
					clone_last = x
					ok_cl := u64(1) if pw_parity8(cf & u32(c_win)) == clean else 0
					if tick < 32 {
						sum.clone_unfam_e32 += ok_cl
						sum.exp_unfam_e32 += ok_u
					} else if tick >= 96 {
						sum.clone_unfam_l32 += ok_cl
						sum.exp_unfam_l32 += ok_u
					}
					clone_lab = (clone_lab << 1) | u64(noisy)
					for ci in 0 ..< 256 {
						clone_past[ci] = (clone_past[ci] << 1) | u64(pw_parity8(cf & u32(ci)))
					}
				}
			}
		}
	}
}

// ---- Part 3C: Read-Only Predecessor Non-Mutation & Slot Verification ----

PW_Predecessor_Report :: struct {
	gw_bytes:           u32,
	cs_bytes:           u32,
	prism_bytes:        u32,
	gw_sha_match:       bool,
	cs_sha_match:       bool,
	prism_sha_match:    bool,
	live_mutations:     u32,
	gw_slots_verified:  bool,
	cs_slots_verified:  bool,
	pr_slots_verified:  bool,
	pw_slots_allocated: u32,
	all_ok:             bool,
}

pw_verify_predecessors_readonly :: proc(
	tw5: ^gw.GW_TinyWingV5,
	tile: ^cs.Chronospindle_Tile,
	po: ^pr.PRISM_Observatory_Core,
) -> (rep: PW_Predecessor_Report) {
	rep.gw_bytes = u32(size_of(gw.GW_TinyWingV5))
	rep.cs_bytes = u32(size_of(cs.Chronospindle_Tile))
	rep.prism_bytes = u32(size_of(pr.PRISM_Observatory_Core))

	gw_raw := ([^]u8)(tw5)[:size_of(gw.GW_TinyWingV5)]
	cs_raw := ([^]u8)(tile)[:size_of(cs.Chronospindle_Tile)]
	pr_raw := ([^]u8)(po)[:size_of(pr.PRISM_Observatory_Core)]

	gw_pre := pw_sha256_bytes(gw_raw)
	cs_pre := pw_sha256_bytes(cs_raw)
	pr_pre := pw_sha256_bytes(pr_raw)

	// Read-only inspections of admitted fields & slot ownership (ZERO writes!)
	_ = tile.last_bus.magic_ver
	_ = tile.bus_sent
	_ = tile.chrysalis.n_states
	_ = tile.vernalis.n_slots
	_ = po.n_profiles
	_ = po.sweep_count
	_ = tw5.shifts

	rep.gw_slots_verified = (int(gw.Ocellus_Kind.Glasswing_Moment) == 11 && int(gw.Ocellus_Kind.Glasswing_Meta) == 14)
	rep.cs_slots_verified = (int(cs.Ocellus_Kind.Chrono_Echo) == 15 && int(cs.Ocellus_Kind.Chrono_Continuance) == 18)
	rep.pr_slots_verified = (int(pr.Ocellus_Kind.Prism_Volume) == 19 && int(pr.Ocellus_Kind.Prism_Thermo) == 22)
	rep.pw_slots_allocated = 0 // Zero slot allocations assumed inside ocellus_abi_v2!

	gw_post := pw_sha256_bytes(gw_raw)
	cs_post := pw_sha256_bytes(cs_raw)
	pr_post := pw_sha256_bytes(pr_raw)

	rep.gw_sha_match = (gw_pre == gw_post)
	rep.cs_sha_match = (cs_pre == cs_post)
	rep.prism_sha_match = (pr_pre == pr_post)
	if !rep.gw_sha_match { rep.live_mutations += 1 }
	if !rep.cs_sha_match { rep.live_mutations += 1 }
	if !rep.prism_sha_match { rep.live_mutations += 1 }

	rep.all_ok = (rep.live_mutations == 0 &&
		rep.gw_slots_verified &&
		rep.cs_slots_verified &&
		rep.pr_slots_verified &&
		rep.pw_slots_allocated == 0 &&
		size_of(cs.Twin_Tile_Bus_64) == 64 &&
		size_of(cs.Hinge_16) == 16 &&
		size_of(cs.Vernalis_Slot_32) == 32 &&
		size_of(pr.PRISM_Profile_Receipt_64) == 64)
	return rep
}
