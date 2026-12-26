package janus

// ============================================================================
// JANUS-A001 · Experiments A, B, C, D
//   A: Meet-in-the-Middle timeline collision on L=4 (80^4 = 40.96M space!)
//      vs bounded FWD_ONLY / REV_ONLY local search at matched 12,800-eval budget!
//   B: Disagreement-driven structural growth (FIXED_2 vs FIXED_4 vs JANUS_GROW!)
//      on hidden L=4 (and L=3!) pipelines using strictly local seam feedback.
//   C: Unannounced mid-flight 1-organ & 2-organ mutation repair
//      (RELEARN_ALL vs FWD_SWEEP vs JANUS_SHADOW_REPAIR + live QST-V3 tracking!).
//   D: Honest negative/trap suite:
//      D1 LOSSY_BOTTLENECK (non-bijective organ -> persistent seam floor!)
//      D2 GAUGE_AMBIGUITY  (distinct pipelines, 100% unseen y, 0% latent match!)
//      D3 NOISE_ROBUSTNESS (10% corrupted boundary pairs: 1-pair vs 8-pair vote!)
//
// Zero floats, zero gradients, zero `do`, zero `/` or `%`.
// ============================================================================

import pal "../../palindromia/src"
import q3  "../../qst-v3/src"

// Result structs
J_ExpA_Row :: struct {
	arm_id:       u8, // 0=FWD_ONLY_12800, 1=REV_ONLY_12800, 2=JANUS_MITM
	trials:       u32,
	solved_exact: u32,
	latent_s2_ok: u32, // S_2 matches true x_2 (tests uniqueness!)
	unseen_ok:    u32,
	unseen_tot:   u32,
	evals_sum:    u64,
	avg_dist_sum: u64,
	origin_root:  u64,
}

J_ExpB_Row :: struct {
	arm_id:       u8, // 0=FIXED_2, 1=FIXED_4_RAND, 2=JANUS_GROW
	target_len:   u32,
	trials:       u32,
	solved_exact: u32,
	unseen_ok:    u32,
	unseen_tot:   u32,
	final_len_sum: u32,
	growth_events: u32,
	evals_sum:    u64,
	seam_err_sum: u64,
	origin_root:  u64,
}

J_ExpC_Row :: struct {
	arm_id:       u8, // 0=RELEARN_ALL, 1=FWD_SWEEP, 2=JANUS_SHADOW
	num_faults:   u32, // 1 or 2 simultaneous unannounced organ mutations!
	trials:       u32,
	repaired:     u32,
	loc_exact:    u32, // localized exact mutated organ index(es)
	unseen_ok:    u32,
	unseen_tot:   u32,
	evals_sum:    u64,
	kept_intact:  u32,
	kept_tot:     u32,
	q3_tracked:   u32,
	origin_root:  u64,
}

J_ExpD_Row :: struct {
	trap_id:      u8, // 0=LOSSY_BOTTLENECK, 1=GAUGE_AMBIGUITY, 2=NOISE_1PAIR, 3=NOISE_8VOTE
	trials:       u32,
	exact_unseen: u32,
	unseen_tot:   u32,
	latent_match: u32,
	zero_seam:    u32, // trials reaching Delta_m == 0
	min_seam_sum: u64,
	origin_root:  u64,
}

// Helper: verify a candidate pipeline across a batch of (xs, ys) boundary pairs.
j_verify_batch :: proc "contextless" (cand: []J_Organ, xs, ys: []pal.Planes) -> bool {
	for i in 0..<len(xs) {
		if j_chain_fwd(cand, xs[i]) != ys[i] { return false }
	}
	return true
}

// Helper: count unseen exact matches out of len(ux).
j_eval_unseen :: proc "contextless" (cand, truth: []J_Organ, ux: []pal.Planes) -> (ok: u32) {
	for i in 0..<len(ux) {
		if j_chain_fwd(cand, ux[i]) == j_chain_fwd(truth, ux[i]) { ok += 1 }
	}
	return
}

// Helper: make a random L-organ target pipeline + boundary pair + unseen test pairs.
j_sample_task :: proc "contextless" (rng: ^u64, truth: []J_Organ, x0: ^pal.Planes, yL: ^pal.Planes, ux: []pal.Planes) {
	for i in 0..<len(truth) {
		truth[i] = j_organ_from_id(j_rand_organ_id(rng))
	}
	x0^ = j_rand_planes(rng)
	yL^ = j_chain_fwd(truth, x0^)
	for i in 0..<len(ux) { ux[i] = j_rand_planes(rng) }
}

// ============================================================================
// EXPERIMENT A: Meet-in-the-Middle timeline collision on L=4 (80^4 = 40.96M!)
// ============================================================================
j_run_exp_a :: proc "contextless" (arm_id: u8, tb: ^J_Mitm_Table, prev_root: u64) -> (row: J_ExpA_Row) {
	row.arm_id = arm_id
	row.trials = JANUS_SEEDS
	UNSEEN :: 16
	BUDGET :: 2 * JANUS_HALF_SPACE // 12,800 evals — EXACT match to JANUS_MITM worst case!

	for si in 0..<JANUS_SEEDS {
		rng := u64(0xA1A0_0001) + u64(si) * 0x1003 // strictly paired across all 3 arms!
		truth: [4]J_Organ
		x0, y4: pal.Planes
		ux: [UNSEEN]pal.Planes
		j_sample_task(&rng, truth[:], &x0, &y4, ux[:])
		true_s2 := j_chain_fwd(truth[:2], x0)
		// Second boundary pair to break single-pair 64-bit collisions cleanly (zero oracle!).
		x_chk := j_rand_planes(&rng)
		y_chk := j_chain_fwd(truth[:], x_chk)
		row.unseen_tot += UNSEEN

		best_cand: [4]J_Organ
		best_dist: u64 = 9999
		solved := false
		evals: u64 = 0

		if arm_id == 0 {
			// FWD_ONLY: bounded forward random search (12,800 full 4-organ evals).
			for _ in 0..<BUDGET {
				c := [4]J_Organ{
					j_organ_from_id(j_rand_organ_id(&rng)),
					j_organ_from_id(j_rand_organ_id(&rng)),
					j_organ_from_id(j_rand_organ_id(&rng)),
					j_organ_from_id(j_rand_organ_id(&rng)),
				}
				pred := j_chain_fwd(c[:], x0)
				evals += 1
				d := u64(pal.distance(pred, y4))
				if d < best_dist { best_dist = d; best_cand = c }
				if d == 0 && j_chain_fwd(c[:], x_chk) == y_chk {
					solved = true
					break
				}
			}
		} else if arm_id == 1 {
			// REV_ONLY: bounded reverse shadow search (12,800 full 4-organ evals).
			for _ in 0..<BUDGET {
				c := [4]J_Organ{
					j_organ_from_id(j_rand_organ_id(&rng)),
					j_organ_from_id(j_rand_organ_id(&rng)),
					j_organ_from_id(j_rand_organ_id(&rng)),
					j_organ_from_id(j_rand_organ_id(&rng)),
				}
				pred := j_chain_rev(c[:], y4)
				evals += 1
				d := u64(pal.distance(pred, x0))
				if d < best_dist { best_dist = d; best_cand = c }
				if d == 0 && j_chain_rev(c[:], y_chk) == x_chk {
					solved = true
					break
				}
			}
		} else {
			// JANUS_MITM: Forward tissue builds ALL 6,400 S_2 states; Reverse tissue walks ALL 6,400 R_2 states
			// and collides at the meeting seam m=2! Total organ-pair evals <= 12,800 (3,200x < 40.96M)!
			j_mitm_clear(tb)
			for i0 in 0..<JANUS_ALPHABET {
				s1 := j_fwd(j_organ_from_id(i0), x0)
				for i1 in 0..<JANUS_ALPHABET {
					s2 := j_fwd(j_organ_from_id(i1), s1)
					evals += 1
					j_mitm_insert(tb, j_digest64(s2), u16((i0 << 8) | i1))
				}
			}
			for i3 in 0..<JANUS_ALPHABET {
				if solved { break }
				r3 := j_rev(j_organ_from_id(i3), y4)
				for i2 in 0..<JANUS_ALPHABET {
					r2 := j_rev(j_organ_from_id(i2), r3)
					evals += 1
					if packed, hit := j_mitm_find(tb, j_digest64(r2)); hit {
						c := [4]J_Organ{
							j_organ_from_id(int(packed >> 8)),
							j_organ_from_id(int(packed & 0xFF)),
							j_organ_from_id(i2),
							j_organ_from_id(i3),
						}
						if j_chain_fwd(c[:], x0) == y4 && j_chain_fwd(c[:], x_chk) == y_chk {
							best_cand = c
							best_dist = 0
							solved = true
							break
						}
					}
				}
			}
		}

		row.evals_sum += evals
		row.avg_dist_sum += best_dist
		if solved { row.solved_exact += 1 }
		if j_chain_fwd(best_cand[:2], x0) == true_s2 { row.latent_s2_ok += 1 }
		row.unseen_ok += j_eval_unseen(best_cand[:], truth[:], ux[:])
	}

	row.origin_root = j_chain(
		prev_root,
		u64(arm_id),
		(u64(row.solved_exact) << 32) | u64(row.unseen_ok),
		row.evals_sum,
	)
	return
}

// ============================================================================
// EXPERIMENT B: Disagreement-Driven Structural Growth (FIXED_2 vs FIXED_4 vs JANUS_GROW!)
// Target: L=3 (or L=4) reversible chain! Starts small & grows ONLY when seam disagrees!
// Uses exact local meet-in-the-middle for len=2 (6,400 evals), then grows by inserting
// a plastic reversible organ right at the disagreement seam (zero oracle!).
// ============================================================================
j_run_exp_b :: proc "contextless" (arm_id: u8, target_len: int, tb: ^J_Mitm_Table, prev_root: u64) -> (row: J_ExpB_Row) {
	row.arm_id = arm_id
	row.target_len = u32(target_len)
	row.trials = JANUS_SEEDS
	UNSEEN :: 16

	for si in 0..<JANUS_SEEDS {
		rng := u64(0xB1B0_0001) + u64(target_len) * 0x10000 + u64(si) * 0x1009 // strictly paired!
		truth: [4]J_Organ
		x0, yL: pal.Planes
		ux: [UNSEEN]pal.Planes
		j_sample_task(&rng, truth[:target_len], &x0, &yL, ux[:])
		x_chk := j_rand_planes(&rng)
		y_chk := j_chain_fwd(truth[:target_len], x_chk)
		row.unseen_tot += UNSEEN

		cand: [4]J_Organ
		cur_len := 2
		solved := false
		evals: u64 = 0
		growth: u32 = 0
		min_seam: u64 = 9999

		// Helper closure-style: solve exact L=2 pair (x0 -> yL) by 1-step forward-reverse meet!
		solve_pair :: proc "contextless" (a_in, b_out, chk_x, chk_y: pal.Planes, evals: ^u64) -> (o0, o1: J_Organ, ok: bool, min_d: u64) {
			min_d = 9999
			s_tbl: [JANUS_ALPHABET]pal.Planes
			for i0 in 0..<JANUS_ALPHABET {
				s_tbl[i0] = j_fwd(j_organ_from_id(i0), a_in)
				evals^ += 1
			}
			for i1 in 0..<JANUS_ALPHABET {
				r1 := j_rev(j_organ_from_id(i1), b_out)
				evals^ += 1
				for i0 in 0..<JANUS_ALPHABET {
					d := u64(pal.distance(s_tbl[i0], r1))
					if d < min_d { min_d = d }
					if d == 0 {
						c := [2]J_Organ{j_organ_from_id(i0), j_organ_from_id(i1)}
						if j_chain_fwd(c[:], chk_x) == chk_y {
							return c[0], c[1], true, 0
						}
					}
				}
			}
			return {}, {}, false, min_d
		}

		if arm_id == 0 {
			// FIXED_2: strictly capped at 2 organs (honest under-capacity ceiling!).
			cur_len = 2
			o0, o1, ok, md := solve_pair(x0, yL, x_chk, y_chk, &evals)
			cand[0], cand[1] = o0, o1
			solved = ok
			min_seam = md
		} else if arm_id == 1 {
			// FIXED_4_RAND: starts with 4 organs, bounded random-mutation hillclimb (16,000 evals).
			cur_len = 4
			for i in 0..<4 { cand[i] = j_organ_from_id(j_rand_organ_id(&rng)) }
			cur_d := u64(pal.distance(j_chain_fwd(cand[:4], x0), yL))
			for _ in 0..<16_000 {
				if cur_d == 0 && j_chain_fwd(cand[:4], x_chk) == y_chk { solved = true; break }
				slot := int(j_sm64(&rng) & 3)
				old := cand[slot]
				cand[slot] = j_organ_from_id(j_rand_organ_id(&rng))
				d := u64(pal.distance(j_chain_fwd(cand[:4], x0), yL))
				evals += 1
				if d <= cur_d { cur_d = d } else { cand[slot] = old }
			}
			min_seam = cur_d
		} else {
			// JANUS_GROW: Starts at len=2!
			//   Stage 1 (len=2): Meet at m=1! If Delta_1 persists > 0 -> GROW to len=3 (insert organ at seam!).
			//   Stage 2 (len=3): Forward 2 (via MITM table or outer scan) vs Reverse 1! If Delta persists -> GROW to len=4!
			//   Stage 3 (len=4): Full bidirectional meet-in-the-middle at m=2!
			cur_len = 2
			o0, o1, ok2, md2 := solve_pair(x0, yL, x_chk, y_chk, &evals)
			if ok2 {
				cand[0], cand[1] = o0, o1
				solved = true
				min_seam = 0
			} else {
				// Persistent disagreement Delta_1 = md2 > 0 triggers growth 2 -> 3!
				growth += 1
				cur_len = 3
				min_seam = md2
				// Build 2-organ forward table (6,400 entries) once, check against 80 reverse shadow steps!
				j_mitm_clear(tb)
				for i0 in 0..<JANUS_ALPHABET {
					s1 := j_fwd(j_organ_from_id(i0), x0)
					for i1 in 0..<JANUS_ALPHABET {
						s2 := j_fwd(j_organ_from_id(i1), s1)
						evals += 1
						j_mitm_insert(tb, j_digest64(s2), u16((i0 << 8) | i1))
					}
				}
				for i2 in 0..<JANUS_ALPHABET {
					r2 := j_rev(j_organ_from_id(i2), yL)
					evals += 1
					if packed, hit := j_mitm_find(tb, j_digest64(r2)); hit {
						c3 := [3]J_Organ{
							j_organ_from_id(int(packed >> 8)),
							j_organ_from_id(int(packed & 0xFF)),
							j_organ_from_id(i2),
						}
						if j_chain_fwd(c3[:], x0) == yL && j_chain_fwd(c3[:], x_chk) == y_chk {
							cand[0], cand[1], cand[2] = c3[0], c3[1], c3[2]
							solved = true
							min_seam = 0
							break
						}
					}
				}
				if !solved {
					// Persistent disagreement Delta_2 > 0 triggers growth 3 -> 4!
					// Reuse the ALREADY-BUILT 2-organ forward table — zero wasted work!
					growth += 1
					cur_len = 4
					for i3 in 0..<JANUS_ALPHABET {
						if solved { break }
						r3 := j_rev(j_organ_from_id(i3), yL)
						for i2 in 0..<JANUS_ALPHABET {
							r2 := j_rev(j_organ_from_id(i2), r3)
							evals += 1
							if packed, hit := j_mitm_find(tb, j_digest64(r2)); hit {
								c4 := [4]J_Organ{
									j_organ_from_id(int(packed >> 8)),
									j_organ_from_id(int(packed & 0xFF)),
									j_organ_from_id(i2),
									j_organ_from_id(i3),
								}
								if j_chain_fwd(c4[:], x0) == yL && j_chain_fwd(c4[:], x_chk) == y_chk {
									cand = c4
									solved = true
									min_seam = 0
									break
								}
							}
						}
					}
				}
			}
		}

		row.final_len_sum += u32(cur_len)
		row.growth_events += growth
		row.evals_sum += evals
		row.seam_err_sum += min_seam
		if solved { row.solved_exact += 1 }
		row.unseen_ok += j_eval_unseen(cand[:cur_len], truth[:target_len], ux[:])
	}

	row.origin_root = j_chain(
		prev_root,
		(u64(arm_id) << 16) | u64(target_len),
		(u64(row.solved_exact) << 32) | u64(row.unseen_ok),
		(u64(row.growth_events) << 32) | (row.evals_sum & 0xFFFF_FFFF),
	)
	return
}

// ============================================================================
// EXPERIMENT C: Mid-Flight Unannounced Organ Mutation Repair (1 or 2 faults!)
// ============================================================================
j_run_exp_c :: proc "contextless" (arm_id: u8, num_faults: int, tb: ^J_Mitm_Table, prev_root: u64) -> (row: J_ExpC_Row) {
	row.arm_id = arm_id
	row.num_faults = u32(num_faults)
	row.trials = JANUS_SEEDS
	UNSEEN :: 16

	for si in 0..<JANUS_SEEDS {
		rng := u64(0xC1C0_0001) + u64(num_faults) * 0x10000 + u64(si) * 0x1013 // strictly paired!
		orig: [4]J_Organ
		x0, _y_unused: pal.Planes
		ux: [UNSEEN]pal.Planes
		j_sample_task(&rng, orig[:], &x0, &_y_unused, ux[:])
		x_chk := j_rand_planes(&rng)

		// Silently mutate `num_faults` distinct organs (learner is NOT told which!).
		mut := orig
		f0 := int(j_sm64(&rng) & 3)
		f1 := (f0 + 1 + (int(j_sm64(&rng)) & 1)) & 3 // distinct from f0 (0..3)
		new0 := j_organ_from_id((j_organ_id(orig[f0]) + 17) & 63)
		for j_organ_id(new0) == j_organ_id(orig[f0]) { new0 = j_organ_from_id(j_rand_organ_id(&rng)) }
		mut[f0] = new0
		if num_faults >= 2 {
			new1 := j_organ_from_id((j_organ_id(orig[f1]) + 29) & 63)
			for j_organ_id(new1) == j_organ_id(orig[f1]) { new1 = j_organ_from_id(j_rand_organ_id(&rng)) }
			mut[f1] = new1
		}
		y_obs := j_chain_fwd(mut[:], x0)
		y_chk := j_chain_fwd(mut[:], x_chk)
		row.unseen_tot += UNSEEN
		row.kept_tot += 4

		// Live QST-V3 tracker watches which organ changed.
		tr: q3.Tracker
		ch: q3.Chain
		tr.mode = .PARITY_EITHER
		_ = j_q3_track_organ(&tr, &ch, f0) // warm? No — warm with healthy organ 0 first!
		tr = q3.Tracker{mode = .PARITY_EITHER}
		ch = {}
		for _ in 0..<8 { _ = j_q3_track_organ(&tr, &ch, j_organ_id(orig[f0])) }

		cand := orig
		evals: u64 = 0
		solved := false
		loc_ok := false

		if arm_id == 0 {
			// RELEARN_ALL: throws away all 4 organs and runs full MITM (up to 12,800 evals).
			j_mitm_clear(tb)
			for i0 in 0..<JANUS_ALPHABET {
				s1 := j_fwd(j_organ_from_id(i0), x0)
				for i1 in 0..<JANUS_ALPHABET {
					s2 := j_fwd(j_organ_from_id(i1), s1)
					evals += 1
					j_mitm_insert(tb, j_digest64(s2), u16((i0 << 8) | i1))
				}
			}
			for i3 in 0..<JANUS_ALPHABET {
				if solved { break }
				r3 := j_rev(j_organ_from_id(i3), y_obs)
				for i2 in 0..<JANUS_ALPHABET {
					r2 := j_rev(j_organ_from_id(i2), r3)
					evals += 1
					if packed, hit := j_mitm_find(tb, j_digest64(r2)); hit {
						c := [4]J_Organ{
							j_organ_from_id(int(packed >> 8)),
							j_organ_from_id(int(packed & 0xFF)),
							j_organ_from_id(i2),
							j_organ_from_id(i3),
						}
						if j_chain_fwd(c[:], x0) == y_obs && j_chain_fwd(c[:], x_chk) == y_chk {
							cand = c
							solved = true
							break
						}
					}
				}
			}
		} else if arm_id == 1 {
			// FWD_SWEEP: tries replacing each single organ (forward evals only), else falls back to pairs.
			for slot in 0..<4 {
				if solved { break }
				old := cand[slot]
				for oid in 0..<JANUS_ALPHABET {
					cand[slot] = j_organ_from_id(oid)
					evals += 1
					if j_chain_fwd(cand[:], x0) == y_obs && j_chain_fwd(cand[:], x_chk) == y_chk {
						solved = true
						loc_ok = (num_faults == 1 && slot == f0)
						break
					}
				}
				if !solved { cand[slot] = old }
			}
		} else {
			// JANUS_SHADOW: Computes S_0..S_4 forward and R_0..R_4 backward ONCE!
			// Pass 1 (O(4 * 80) = 320 evals!): check f'_t(S_t) == R_{t+1} at every seam t!
			S: [5]pal.Planes
			R: [5]pal.Planes
			_ = j_chain_fwd(orig[:], x0, S[:])
			_ = j_chain_rev(orig[:], y_obs, R[:])
			for t in 0..<4 {
				if solved { break }
				for oid in 0..<JANUS_ALPHABET {
					o := j_organ_from_id(oid)
					evals += 1
					if j_fwd(o, S[t]) == R[t + 1] {
						c := orig
						c[t] = o
						if j_chain_fwd(c[:], x_chk) == y_chk {
							cand = c
							solved = true
							loc_ok = (num_faults == 1 && t == f0)
							break
						}
					}
				}
			}
			// Pass 2 (for 2 simultaneous faults!): check all C(4,2)=6 pairs using bidirectional meet!
			if !solved {
				pairs := [6][2]int{{0, 1}, {1, 2}, {2, 3}, {0, 2}, {0, 3}, {1, 3}}
				for pr in pairs {
					if solved { break }
					a, b := pr[0], pr[1]
					if b == a + 1 {
						// Adjacent pair: direct 80+80 seam meet between S[a] and R[b+1]!
						sa_tbl: [JANUS_ALPHABET]pal.Planes
						for i0 in 0..<JANUS_ALPHABET {
							sa_tbl[i0] = j_fwd(j_organ_from_id(i0), S[a])
							evals += 1
						}
						for i1 in 0..<JANUS_ALPHABET {
							if solved { break }
							rb := j_rev(j_organ_from_id(i1), R[b + 1])
							evals += 1
							for i0 in 0..<JANUS_ALPHABET {
								if sa_tbl[i0] == rb {
									c := orig
									c[a] = j_organ_from_id(i0)
									c[b] = j_organ_from_id(i1)
									if j_chain_fwd(c[:], x_chk) == y_chk {
										cand = c
										solved = true
										loc_ok = (num_faults == 2 && ((a == f0 && b == f1) || (a == f1 && b == f0)))
										break
									}
								}
							}
						}
					} else {
						// Non-adjacent pair (a, b): hold middle organs intact, meet at b!
						// Build 80 candidate states forwarded through a -> middle -> right before b.
						mid_tbl: [JANUS_ALPHABET]pal.Planes
						for i0 in 0..<JANUS_ALPHABET {
							p := j_fwd(j_organ_from_id(i0), S[a])
							for m := a + 1; m < b; m += 1 { p = j_fwd(orig[m], p) }
							mid_tbl[i0] = p
							evals += 1
						}
						for i1 in 0..<JANUS_ALPHABET {
							if solved { break }
							rb := j_rev(j_organ_from_id(i1), R[b + 1])
							evals += 1
							for i0 in 0..<JANUS_ALPHABET {
								if mid_tbl[i0] == rb {
									c := orig
									c[a] = j_organ_from_id(i0)
									c[b] = j_organ_from_id(i1)
									if j_chain_fwd(c[:], x_chk) == y_chk {
										cand = c
										solved = true
										loc_ok = (num_faults == 2 && ((a == f0 && b == f1) || (a == f1 && b == f0)))
										break
									}
								}
							}
						}
					}
				}
			}
		}

		if solved {
			row.repaired += 1
			qrec := j_q3_track_organ(&tr, &ch, j_organ_id(cand[f0]))
			if qrec.changed || u16(qrec.answer & 15) == u16(j_organ_id(cand[f0]) & 15) {
				row.q3_tracked += 1
			}
		}
		if loc_ok { row.loc_exact += 1 }
		for i in 0..<4 {
			if j_organ_id(cand[i]) == j_organ_id(orig[i]) && j_organ_id(orig[i]) == j_organ_id(mut[i]) {
				row.kept_intact += 1
			}
		}
		row.evals_sum += evals
		row.unseen_ok += j_eval_unseen(cand[:], mut[:], ux[:])
	}

	row.origin_root = j_chain(
		prev_root,
		(u64(arm_id) << 16) | u64(num_faults),
		(u64(row.repaired) << 32) | u64(row.loc_exact),
		row.evals_sum,
	)
	return
}

// ============================================================================
// EXPERIMENT D: Honest Trap Suite (Lossy Bottleneck, Gauge Ambiguity, Noise!)
// ============================================================================
j_run_exp_d :: proc "contextless" (trap_id: u8, prev_root: u64) -> (row: J_ExpD_Row) {
	row.trap_id = trap_id
	row.trials = JANUS_SEEDS
	UNSEEN :: 16

	for si in 0..<JANUS_SEEDS {
		rng := u64(0xD1D0_0001) + u64(trap_id) * 0x10000 + u64(si) * 0x1021
		row.unseen_tot += UNSEEN

		switch trap_id {
		case 0:
			// D1: LOSSY_BOTTLENECK — middle organ zeroes lower 32 bits of every plane (128 bits lost!).
			// No reversible shadow organ can make Delta_m vanish across all inputs!
			o0 := j_organ_from_id(j_rand_organ_id(&rng))
			o2 := j_organ_from_id(j_rand_organ_id(&rng))
			x0 := j_rand_planes(&rng)
			s1 := j_fwd(o0, x0)
			// Lossy projection: drops 128 bits!
			s1_lossy := pal.Planes{s1[0] & 0xFFFF_FFFF_0000_0000, s1[1] & 0xFFFF_FFFF_0000_0000, s1[2] & 0xFFFF_FFFF_0000_0000, s1[3] & 0xFFFF_FFFF_0000_0000}
			y := j_fwd(o2, s1_lossy)
			// Shadow organ runs backward through o2; compare against ALL 80 reversible organs from s1 (unmasked)!
			r1 := j_rev(o2, y)
			min_d: u64 = 9999
			for oid in 0..<JANUS_ALPHABET {
				d := u64(pal.distance(j_fwd(j_organ_from_id(oid), s1), r1))
				if d < min_d { min_d = d }
			}
			row.min_seam_sum += min_d
			if min_d == 0 { row.zero_seam += 1 }
			// Unseen check: reversible proxy vs lossy truth
			for _ in 0..<UNSEEN {
				ux := j_rand_planes(&rng)
				us1 := j_fwd(o0, ux)
				uloss := pal.Planes{us1[0] & 0xFFFF_FFFF_0000_0000, us1[1] & 0xFFFF_FFFF_0000_0000, us1[2] & 0xFFFF_FFFF_0000_0000, us1[3] & 0xFFFF_FFFF_0000_0000}
				if j_fwd(o2, us1) == j_fwd(o2, uloss) { row.exact_unseen += 1 }
			}

		case 1:
			// D2: GAUGE_AMBIGUITY — distinct 1-tick involutions (HPP^2 == BBM^2 == I) inside outer organs!
			// Identical boundary (x0 -> y4) and 100% unseen match, yet completely different latent S_2!
			pre := j_organ_from_id(j_rand_organ_id(&rng))
			post := j_organ_from_id(j_rand_organ_id(&rng))
			apply_gauge :: proc "contextless" (pre, post: J_Organ, rule: pal.Rule_Mode, x: pal.Planes) -> (s2, y: pal.Planes) {
				s1 := j_fwd(pre, x)
				s2 = pal.evolve_planes(rule, s1, 0, 1) // latent mid-state differs between HPP and BBM!
				s3 := pal.evolve_planes(rule, s2, 0, 1) // involution: s3 == s1 for BOTH rules!
				y = j_fwd(post, s3)
				return
			}
			x0 := j_rand_planes(&rng)
			ts2, ty := apply_gauge(pre, post, .HPP, x0)
			as2, ay := apply_gauge(pre, post, .BBM, x0)
			if ty == ay { row.zero_seam += 1 }
			if ts2 == as2 { row.latent_match += 1 }
			for _ in 0..<UNSEEN {
				ux := j_rand_planes(&rng)
				_, uy_t := apply_gauge(pre, post, .HPP, ux)
				_, uy_a := apply_gauge(pre, post, .BBM, ux)
				if uy_t == uy_a { row.exact_unseen += 1 }
			}

		case 2, 3:
			// D3: NOISE_ROBUSTNESS — 10% (here 1 of 8!) corrupted boundary pairs on single-organ repair!
			// trap_id=2: naive 1-pair seam repair (picks corrupted pair 0!)
			// trap_id=3: 8-pair majority-consensus seam repair!
			orig: [4]J_Organ
			xs: [8]pal.Planes
			ys: [8]pal.Planes
			for i in 0..<4 { orig[i] = j_organ_from_id(j_rand_organ_id(&rng)) }
			f0 := int(j_sm64(&rng) & 3)
			mut := orig
			mut[f0] = j_organ_from_id((j_organ_id(orig[f0]) + 17) & 63)
			for i in 0..<8 {
				xs[i] = j_rand_planes(&rng)
				ys[i] = j_chain_fwd(mut[:], xs[i])
			}
			// Corrupt pair 0 (12.5% boundary noise!).
			ys[0][0] ~= 0x0001_0000_0000_0000

			cand := orig
			if trap_id == 2 {
				// Naive 1-pair: uses ONLY pair 0 (corrupted!).
				S: [5]pal.Planes
				R: [5]pal.Planes
				_ = j_chain_fwd(orig[:], xs[0], S[:])
				_ = j_chain_rev(orig[:], ys[0], R[:])
				found := false
				for t in 0..<4 {
					if found { break }
					for oid in 0..<JANUS_ALPHABET {
						o := j_organ_from_id(oid)
						if j_fwd(o, S[t]) == R[t + 1] {
							cand[t] = o; found = true; break
						}
					}
				}
				if found { row.zero_seam += 1 } else { row.min_seam_sum += 1 }
			} else {
				// 8-pair majority-consensus seam repair: picks (t, oid) matching the MOST boundary pairs!
				best_votes := 0
				best_t := 0
				best_oid := 0
				S_all: [8][5]pal.Planes
				R_all: [8][5]pal.Planes
				for pi in 0..<8 {
					_ = j_chain_fwd(orig[:], xs[pi], S_all[pi][:])
					_ = j_chain_rev(orig[:], ys[pi], R_all[pi][:])
				}
				for t in 0..<4 {
					for oid in 0..<JANUS_ALPHABET {
						o := j_organ_from_id(oid)
						votes := 0
						for pi in 0..<8 {
							if j_fwd(o, S_all[pi][t]) == R_all[pi][t + 1] { votes += 1 }
						}
						if votes > best_votes {
							best_votes = votes; best_t = t; best_oid = oid
						}
					}
				}
				if best_votes >= 5 {
					cand[best_t] = j_organ_from_id(best_oid)
					row.zero_seam += 1
				}
			}
			if j_organ_id(cand[f0]) == j_organ_id(mut[f0]) { row.latent_match += 1 }
			for _ in 0..<UNSEEN {
				ux := j_rand_planes(&rng)
				if j_chain_fwd(cand[:], ux) == j_chain_fwd(mut[:], ux) { row.exact_unseen += 1 }
			}
		}
	}

	row.origin_root = j_chain(
		prev_root,
		u64(trap_id),
		(u64(row.exact_unseen) << 32) | u64(row.latent_match),
		(u64(row.zero_seam) << 32) | (row.min_seam_sum & 0xFFFF_FFFF),
	)
	return
}
