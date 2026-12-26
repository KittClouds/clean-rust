package proteus_a001

import "core:math/bits"

// ============================================================================
// CRUCIBLE 2 · FANG'S FOREIGN-LEARNER INTEGER DESCENT CHALLENGE
//   Black-box 4D coupled integer valley L(theta) -> u64:
//     ZERO floats, ZERO supplied derivatives, ZERO hardcoded gradient equation!
//   Tests the exact 5-level developmental ladder (A0..A4 + A5_RANDOM) plus an
//   external integer finite-difference reference (yardstick only, never visible
//   to the 8 blank slabs!) across 64 randomized coupled valleys x 160 budget steps.
//   Pure integer, zero floats, zero `do`, zero `/` or `%`.
// ============================================================================

FANG_DIM    :: 4
FANG_TRIALS :: 64
FANG_STEPS  :: 160

// Developmental genome of a blank slab in Fang's arena: gamma_i = (o, r, p, m, c, u)
//   o (op 0..3):    0=axis_step(+s), 1=axis_step(-s), 2=diagonal_coupled_step(+s, +s_partner), 3=antidiagonal_step(+s, -s_partner)
//   r (stride 0..4): step magnitude = 1 << r (1, 2, 4, 8, 16)
//   p (axis 0..3):   primary coordinate axis d in 0..3
//   m (momentum 0..1): 0=stateless step, 1=carry previous accepted delta (integer momentum!)
//   c (partner 0..7): docked partner slab whose axis p_c supplies the second coupled coordinate!
//   u (dormancy 0..1): 0=active, 1=sheltered
Fang_Slab :: struct {
	o, r, p, m, c, u: u8,
	fails:            u8,
	hunger_mask:      u8, // 8-tick bitmask of stuck steps where this slab failed to reduce L!
	weight:           i32,
	last_delta:       [FANG_DIM]i32,
}

Fang_Valley :: struct {
	target: [FANG_DIM]i32, // hidden minimum in [-64..63]
	diag_w: [FANG_DIM]i32, // anisotropic axis curvatures (1..16)
	cross:  i32,           // strong diagonal ridge coupling (makes axis-only descent zig-zag!)
}

Fang_Arena_Summary :: struct {
	name:           string,
	init_loss_sum:  u64,
	final_loss_sum: u64,
	solved_exact:   u32, // reached L(theta) <= 4 (near-exact valley floor!) out of FANG_TRIALS
	queries_sum:    u64, // total black-box L(theta) evaluations billed!
	docks_made:     u32,
	morphs_made:    u32,
	chimeras_used:  u32, // diagonal/momentum coupled chimeras that lowered L!
}

Fang_Report :: struct {
	arenas:      [6]Fang_Arena_Summary,
	fd_ref_loss: u64, // external finite-difference integer gradient-descent yardstick
	fd_ref_ok:   u32,
	fd_ref_q:    u64,
}

@(private)
f_rand :: #force_inline proc "contextless" (s: ^u64) -> u64 {
	x := s^
	x ~= x << 13
	x ~= x >> 7
	x ~= x << 17
	s^ = x
	return x
}

// Black-box integer loss oracle (zero floats, zero derivatives exposed!):
//   L(theta) = sum_d diag_w[d] * (theta_d - target_d)^2
//            + cross * ((theta_0 - target_0) - (theta_1 - target_1))^2
//            + cross * ((theta_2 - target_2) + (theta_3 - target_3))^2
@(private)
fang_eval_loss :: proc "contextless" (v: ^Fang_Valley, th: [FANG_DIM]i32, queries: ^u64) -> u64 {
	queries^ += 1
	d: [FANG_DIM]i64
	loss := u64(0)
	for i in 0 ..< FANG_DIM {
		d[i] = i64(th[i] - v.target[i])
		loss += u64(i64(v.diag_w[i]) * d[i] * d[i])
	}
	c01 := d[0] - d[1]
	c23 := d[2] + d[3]
	loss += u64(i64(v.cross) * (c01 * c01 + c23 * c23))
	return loss
}

// Apply a single blank slab's integer genome to candidate theta -> proposed theta'
@(private)
fang_propose :: proc "contextless" (slabs: ^[8]Fang_Slab, idx: int, th: [FANG_DIM]i32) -> [FANG_DIM]i32 {
	sl := &slabs[idx]
	out := th
	step := i32(1) << uint(sl.r)
	ax := int(sl.p & 3)
	pax := int(slabs[sl.c & 7].p & 3)
	switch sl.o & 3 {
	case 0:
		out[ax] += step
	case 1:
		out[ax] -= step
	case 2: // Coupled diagonal chimera: moves BOTH primary axis and docked partner's axis!
		out[ax] += step
		out[pax] += step
	case 3: // Coupled anti-diagonal chimera!
		out[ax] += step
		out[pax] -= step
	}
	if sl.m != 0 {
		for i in 0 ..< FANG_DIM {
			out[i] += sl.last_delta[i] >> 1
		}
	}
	for i in 0 ..< FANG_DIM {
		if out[i] < -128 { out[i] = -128 }
		if out[i] > 127  { out[i] = 127 }
	}
	return out
}

// Warper-lab commuting check for Fang docking: partner slab must target a DIFFERENT axis (p_c != p_i)
// so the coupled move spans a genuinely orthogonal 2D plane (non-degenerate Jacobian)!
@(private)
fang_dock_legal :: #force_inline proc "contextless" (slabs: ^[8]Fang_Slab, a, b: int) -> bool {
	return a != b && (slabs[a].p & 3) != (slabs[b].p & 3)
}

run_crucible2_fang_descent :: proc() -> Fang_Report {
	rep: Fang_Report
	for a in 0 ..< 6 { rep.arenas[a].name = PR_ARENA_NAMES[a] }

	for trial in 0 ..< FANG_TRIALS {
		rng_v := u64(0xFA16_0000 + trial * 1009)
		val: Fang_Valley
		for i in 0 ..< FANG_DIM {
			val.target[i] = i32(f_rand(&rng_v) & 127) - 64
			val.diag_w[i] = 1 + i32(f_rand(&rng_v) & 3) // weak individual axes
		}
		val.cross = 12 + i32(f_rand(&rng_v) & 7) // strong coupled diagonal valley!

		th0: [FANG_DIM]i32
		for i in 0 ..< FANG_DIM { th0[i] = i32(f_rand(&rng_v) & 127) - 64 }

		// External yardstick: integer finite-difference gradient descent (2*4=8 probes/step)
		{
			th := th0
			q := u64(0)
			cur_l := fang_eval_loss(&val, th, &q)
			for _ in 0 ..< 20 { // 20 x 8 = 160 matched queries!
				g: [FANG_DIM]i64
				for i in 0 ..< FANG_DIM {
					tp := th; tm := th
					tp[i] += 1; tm[i] -= 1
					lp := fang_eval_loss(&val, tp, &q)
					lm := fang_eval_loss(&val, tm, &q)
					g[i] = i64(lp) - i64(lm)
				}
				// Bounded integer step proportional to sign & log-magnitude (zero floats!)
				cand := th
				for i in 0 ..< FANG_DIM {
					ag := g[i] if g[i] >= 0 else -g[i]
					st := i32(0)
					if ag > 512 { st = 8 } else if ag > 128 { st = 4 } else if ag > 32 { st = 2 } else if ag > 0 { st = 1 }
					if g[i] > 0 { cand[i] -= st } else if g[i] < 0 { cand[i] += st }
				}
				cl := fang_eval_loss(&val, cand, &q)
				if cl < cur_l { th = cand; cur_l = cl }
			}
			rep.fd_ref_loss += cur_l
			rep.fd_ref_q += q
			if cur_l <= 4 { rep.fd_ref_ok += 1 }
		}

		// Run all 6 arenas on the EXACT SAME valley, initial theta, and matched query budget (160 queries)!
		for aid in 0 ..< 6 {
			rng := u64(0x9807_0000 + trial * 131 + aid * 17)
			slabs: [8]Fang_Slab
			// Identical unmarked initial blank slabs (simple single-axis stride-8 probes, self-docked)
			for i in 0 ..< 8 {
				slabs[i] = Fang_Slab{
					o      = u8(i & 1),        // + or - axis step
					r      = 3,                // coarse stride = 8 initially
					p      = u8((i >> 1) & 3), // covers axes 0..3
					m      = 0,                // no momentum initially
					c      = u8(i),            // undocked initially (self)
					u      = 0,
					weight = 4,
				}
			}

			th := th0
			q := u64(0)
			cur_l := fang_eval_loss(&val, th, &q)
			rep.arenas[aid].init_loss_sum += cur_l

			step_turn := 0
			for q < FANG_STEPS {
				// Fair axis-pair scheduling (prevents single-axis starvation!):
				//   A0_STATIC: strict round-robin across all 8 slabs
				//   A1..A5: cycle across the 4 axis pairs (0..3), picking the higher-weight slab in the pair!
				active_idx := 0
				if aid == 0 {
					active_idx = step_turn & 7
				} else {
					pair := (step_turn & 3) << 1
					active_idx = pair if slabs[pair].weight >= slabs[pair + 1].weight else (pair + 1)
				}
				step_turn += 1

				cand := fang_propose(&slabs, active_idx, th)
				cl := fang_eval_loss(&val, cand, &q)
				improved := (cl < cur_l)
				sl := &slabs[active_idx]
				sl.hunger_mask = (sl.hunger_mask << 1) | (u8(0) if improved else u8(1))

				if improved {
					for i in 0 ..< FANG_DIM { sl.last_delta[i] = cand[i] - th[i] }
					th = cand
					cur_l = cl
					sl.fails = 0
					if aid > 0 && sl.weight < 32 { sl.weight += 3 }
					if (sl.o & 3) >= 2 || sl.m != 0 { rep.arenas[aid].chimeras_used += 1 }
				} else {
					sl.fails += 1
					if aid > 0 && sl.weight > -16 { sl.weight -= 2 }

					if sl.fails >= 2 && q + 2 < FANG_STEPS {
						// A2_RELATIONAL: Shadow-verified APORIA Delta(B|A) diagonal docking (fixed stride r=3!)
						if aid == 2 {
							best_b := -1; best_delta := -1
							for b in 0 ..< 8 {
								if !fang_dock_legal(&slabs, active_idx, b) { continue }
								delta := int(bits.count_ones(sl.hunger_mask & (~slabs[b].hunger_mask)))
								if delta > best_delta { best_delta = delta; best_b = b }
							}
							if best_b >= 0 {
								// Shadow-test coupled +diag and -diag moves BEFORE committing dock!
								for op_try in u8(2) ..= u8(3) {
									if q >= FANG_STEPS { break }
									save_s := sl^
									sl.c = u8(best_b); sl.o = op_try
									dcand := fang_propose(&slabs, active_idx, th)
									dl := fang_eval_loss(&val, dcand, &q)
									if dl < cur_l {
										for i in 0 ..< FANG_DIM { sl.last_delta[i] = dcand[i] - th[i] }
										th = dcand; cur_l = dl; sl.fails = 0; sl.weight = 8
										rep.arenas[aid].docks_made += 1
										rep.arenas[aid].chimeras_used += 1
										break
									} else {
										sl^ = save_s
									}
								}
							}
						}

						// A3_MORPHOGENIC: Internal stride halving (8->4->2->1) + polarity + momentum (NO partner docking!)
						if aid == 3 {
							orig_l := cur_l
							best_sl := sl^
							for sh in 0 ..< 2 {
								if q >= FANG_STEPS { break }
								tmp := sl^
								if sh == 0 {
									if tmp.r > 0 { tmp.r -= 1 }
									tmp.m = 1
								} else {
									if tmp.r > 0 { tmp.r -= 1 }
									tmp.o = (tmp.o ~ 1) & 1
									tmp.m = 1
								}
								save_s := sl^
								sl^ = tmp
								ecand := fang_propose(&slabs, active_idx, th)
								sl^ = save_s
								el := fang_eval_loss(&val, ecand, &q)
								if el < cur_l {
									for i in 0 ..< FANG_DIM { tmp.last_delta[i] = ecand[i] - th[i] }
									th = ecand; cur_l = el; best_sl = tmp
								}
							}
							if cur_l < orig_l {
								sl^ = best_sl; sl.fails = 0; sl.weight = 8
								rep.arenas[aid].morphs_made += 1
								if sl.m != 0 { rep.arenas[aid].chimeras_used += 1 }
							} else if sl.r > 0 {
								// Coarse stride overshoot -> step down resolution cleanly
								sl.r -= 1; sl.fails = 0; rep.arenas[aid].morphs_made += 1
							}
						}

						// A4_FULL_DEVELOPMENTAL: Shadow-verified APORIA diagonal docking + stride halving + momentum!
						if aid == 4 {
							orig_l := cur_l
							best_b := (active_idx + 2) & 7
							best_delta := -1
							for b in 0 ..< 8 {
								if !fang_dock_legal(&slabs, active_idx, b) { continue }
								delta := int(bits.count_ones(sl.hunger_mask & (~slabs[b].hunger_mask)))
								if delta > best_delta { best_delta = delta; best_b = b }
							}
							best_sl := sl^
							did_dock := false
							for sh in 0 ..< 3 {
								if q >= FANG_STEPS { break }
								tmp := sl^
								if sh == 0 {
									// Coupled diagonal ridge chimera (+s, +s_partner) with momentum
									tmp.c = u8(best_b); tmp.o = 2; tmp.m = 1
									if tmp.r > 0 && sl.fails >= 3 { tmp.r -= 1 }
								} else if sh == 1 {
									// Coupled anti-diagonal ridge chimera (+s, -s_partner)
									tmp.c = u8(best_b); tmp.o = 3; tmp.m = 1
									if tmp.r > 0 && sl.fails >= 3 { tmp.r -= 1 }
								} else {
									// Fine-grained single-axis step with halved stride + opposite sign
									if tmp.r > 0 { tmp.r -= 1 }
									tmp.o = (tmp.o ~ 1) & 1; tmp.m = 1
								}
								save_s := sl^
								sl^ = tmp
								ecand := fang_propose(&slabs, active_idx, th)
								sl^ = save_s
								el := fang_eval_loss(&val, ecand, &q)
								if el < cur_l {
									for i in 0 ..< FANG_DIM { tmp.last_delta[i] = ecand[i] - th[i] }
									th = ecand; cur_l = el; best_sl = tmp
									did_dock = (tmp.o >= 2)
								}
							}
							if cur_l < orig_l {
								sl^ = best_sl; sl.fails = 0; sl.weight = 10
								rep.arenas[aid].morphs_made += 1
								if did_dock { rep.arenas[aid].docks_made += 1 }
								if sl.o >= 2 || sl.m != 0 { rep.arenas[aid].chimeras_used += 1 }
							} else if sl.r > 0 {
								sl.r -= 1; sl.fails = 0; rep.arenas[aid].morphs_made += 1
							}
						}

						// A5_RANDOM_DEV_CONTROL: Blind random mutation (no Delta(B|A), no shadow scoring!)
						if aid == 5 {
							sl.o = u8(f_rand(&rng) & 3)
							sl.r = u8(f_rand(&rng) & 3)
							sl.m = u8(f_rand(&rng) & 1)
							sl.c = u8(f_rand(&rng) & 7)
							sl.fails = 0; sl.weight = 4
							rep.arenas[aid].morphs_made += 1
						}
					}
				}
			}

			rep.arenas[aid].final_loss_sum += cur_l
			rep.arenas[aid].queries_sum += q
			if cur_l <= 4 { rep.arenas[aid].solved_exact += 1 }
		}
	}
	return rep
}
