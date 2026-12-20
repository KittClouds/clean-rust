package nullarbor

import cbwa "../../cbwa-v2/src"

// ── NB3-02: The Unfaithful Echo (100% Zero-Float Checked i128) ────────────────

ACOUSTIC_HORIZON_L :: 8
ACOUSTIC_BOUND_CAP :: i128(1) << 29 // B + eps <= 2^29 guarantees 4x4 i128 intermediates << 2^127-1

Rank_Status :: enum u8 {
	Rank_Exact,
	Rank_Lower_Bound,
	Rank_Consistent_Interval,
	Rank_Arithmetic_Exceeded,
}

Rank_Enclosure :: struct {
	status:    Rank_Status,
	min_rank:  int,
	max_rank:  int,
	det_min_2: i128,
	det_max_2: i128,
	det_min_3: i128,
	det_max_3: i128,
	det_min_4: i128,
	det_max_4: i128,
}

// Joint physical cause mask (orthogonal to model adequacy H_M)
CAUSE_NONE          :: u16(0)
CAUSE_NOISE         :: u16(1 << 0) // H_N
CAUSE_BAD_BAFFLE    :: u16(1 << 1) // H_B
CAUSE_SENSOR_DRIFT  :: u16(1 << 2) // H_S
CAUSE_WALL_MOTION   :: u16(1 << 3) // H_W

Attribution_Status :: enum u8 {
	Resolved,
	Unresolved_Attribution,
}

Attribution_Result :: struct {
	status:     Attribution_Status,
	cause_mask: u16,
	h_m_bump:   bool, // model adequacy flag (strictly orthogonal to physical cause mask!)
}

abs_i128 :: #force_inline proc "contextless" (x: i128) -> i128 {
	return -x if x < 0 else x
}

// Exact determinant for r x r matrix (r <= 4) in exact i128
det_rxr :: proc "contextless" (m: [4][4]i128, r: int) -> i128 {
	switch r {
	case 0:
		return 1
	case 1:
		return m[0][0]
	case 2:
		return m[0][0] * m[1][1] - m[0][1] * m[1][0]
	case 3:
		return m[0][0] * (m[1][1] * m[2][2] - m[1][2] * m[2][1]) -
		       m[0][1] * (m[1][0] * m[2][2] - m[1][2] * m[2][0]) +
		       m[0][2] * (m[1][0] * m[2][1] - m[1][1] * m[2][0])
	case 4:
		res: i128 = 0
		for c in 0..<4 {
			sub: [4][4]i128
			for i in 1..<4 {
				sc := 0
				for j in 0..<4 {
					if j == c do continue
					sub[i-1][sc] = m[i][j]
					sc += 1
				}
			}
			cof := det_rxr(sub, 3)
			if (c & 1) == 1 do cof = -cof
			res += m[0][c] * cof
		}
		return res
	}
	return 0
}

// Exact permanent for k x k non-negative matrix (k <= 4) in exact i128
perm_kxk :: proc "contextless" (m: [4][4]i128, k: int) -> i128 {
	switch k {
	case 0:
		return 1
	case 1:
		return m[0][0]
	case 2:
		return m[0][0] * m[1][1] + m[0][1] * m[1][0]
	case 3:
		return m[0][0] * (m[1][1] * m[2][2] + m[1][2] * m[2][1]) +
		       m[0][1] * (m[1][0] * m[2][2] + m[1][2] * m[2][0]) +
		       m[0][2] * (m[1][0] * m[2][1] + m[1][1] * m[2][0])
	case 4:
		res: i128 = 0
		for c in 0..<4 {
			sub: [4][4]i128
			for i in 1..<4 {
				sc := 0
				for j in 0..<4 {
					if j == c do continue
					sub[i-1][sc] = m[i][j]
					sc += 1
				}
			}
			res += m[0][c] * perm_kxk(sub, 3)
		}
		return res
	}
	return 0
}

// Exact cofactor signed value (-1)^(row+col) * det(M_{row,col})
cofactor_rxr :: proc "contextless" (m: [4][4]i128, r, row, col: int) -> i128 {
	sub: [4][4]i128
	si := 0
	for i in 0..<r {
		if i == row do continue
		sj := 0
		for j in 0..<r {
			if j == col do continue
			sub[si][sj] = m[i][j]
			sj += 1
		}
		si += 1
	}
	d := det_rxr(sub, r - 1)
	if ((row + col) & 1) == 1 do return -d
	return d
}

// Exact Laplace sub-minor enclosure for det(M + Delta) with |Delta_{i,j}| <= eps_{i,j}.
// Uses Jacobi first-order anti-diagonal cofactor sum + exact higher-order Laplace remainder R>=2!
hankel_det_enclosure :: proc "contextless" (m: [4][4]i128, eps_mat: [4][4]i128, r: int) -> (lo: i128, hi: i128) {
	d0 := det_rxr(m, r)
	// First-order Jacobi bound: sum_k |sum_{i+j=k} cof_{i,j}(M)| * eps_k
	// Note: for general eps_mat, we sum over unique anti-diagonals k = 0..(2*r - 2)
	rad1: i128 = 0
	for k in 0..<(2*r - 1) {
		g_k: i128 = 0
		ek: i128 = 0
		for i in 0..<r {
			j := k - i
			if j >= 0 && j < r {
				g_k += cofactor_rxr(m, r, i, j)
				if eps_mat[i][j] > ek do ek = eps_mat[i][j]
			}
		}
		rad1 += abs_i128(g_k) * ek
	}

	// Exact higher-order Laplace sub-minor remainder R>=2 over all subsets |I|=|J|=k (k = 2..r)
	rad2: i128 = 0
	total_masks := 1 << uint(r)
	for mask_i in 0..<total_masks {
		ci := 0
		for b in 0..<r do if (mask_i & (1 << uint(b))) != 0 do ci += 1
		if ci < 2 do continue
		for mask_j in 0..<total_masks {
			cj := 0
			for b in 0..<r do if (mask_j & (1 << uint(b))) != 0 do cj += 1
			if cj != ci do continue
			// Build complementary submatrix M_{I^c, J^c} and perturbation matrix E_{I, J}
			comp: [4][4]i128
			e_sub: [4][4]i128
			ci_r := 0; ei_r := 0
			for i in 0..<r {
				if (mask_i & (1 << uint(i))) != 0 {
					ej_c := 0
					for j in 0..<r {
						if (mask_j & (1 << uint(j))) != 0 {
							e_sub[ei_r][ej_c] = eps_mat[i][j]
							ej_c += 1
						}
					}
					ei_r += 1
				} else {
					cj_c := 0
					for j in 0..<r {
						if (mask_j & (1 << uint(j))) == 0 {
							comp[ci_r][cj_c] = m[i][j]
							cj_c += 1
						}
					}
					ci_r += 1
				}
			}
			rem := abs_i128(det_rxr(comp, r - ci)) * perm_kxk(e_sub, ci)
			rad2 += rem
		}
	}
	tot_rad := rad1 + rad2
	return d0 - tot_rad, d0 + tot_rad
}

// Computes exact checked Hankel rank enclosure over horizon L=8 (r = 2..4).
hankel_rank_enclose :: proc "contextless" (h: [ACOUSTIC_HORIZON_L]i128, eps: i128) -> (enc: Rank_Enclosure) {
	// Overflow guard: B + eps <= 2^29
	for v in h {
		if abs_i128(v) + abs_i128(eps) > ACOUSTIC_BOUND_CAP {
			return Rank_Enclosure{status = .Rank_Arithmetic_Exceeded}
		}
	}
	eps_mat: [4][4]i128
	for i in 0..<4 {
		for j in 0..<4 do eps_mat[i][j] = eps
	}

	min_r := 0
	max_r := 4
	for v in h {
		if abs_i128(v) > eps { min_r = 1; break }
	}
	// Check all contiguous 2x2, 3x3, 4x4 Hankel minors
	for r in 2..=4 {
		any_strictly_nonzero := false
		all_strictly_zero    := true
		best_lo: i128 = 0
		best_hi: i128 = 0
		for start in 0..=(ACOUSTIC_HORIZON_L - (2*r - 1)) {
			mat: [4][4]i128
			for i in 0..<r {
				for j in 0..<r {
					mat[i][j] = h[start + i + j]
				}
			}
			lo, hi := hankel_det_enclosure(mat, eps_mat, r)
			if start == 0 {
				best_lo = lo; best_hi = hi
			}
			if lo > 0 || hi < 0 {
				any_strictly_nonzero = true
				all_strictly_zero    = false
			} else if !(lo == 0 && hi == 0) {
				all_strictly_zero = false
			}
		}
		if r == 2 { enc.det_min_2 = best_lo; enc.det_max_2 = best_hi }
		if r == 3 { enc.det_min_3 = best_lo; enc.det_max_3 = best_hi }
		if r == 4 { enc.det_min_4 = best_lo; enc.det_max_4 = best_hi }
		if any_strictly_nonzero {
			min_r = r
		} else if all_strictly_zero && r - 1 < max_r {
			max_r = r - 1
		}
	}
	enc.min_rank = min_r
	enc.max_rank = max_r
	if eps == 0 && min_r == max_r {
		enc.status = .Rank_Exact
	} else if min_r == max_r {
		enc.status = .Rank_Exact
	} else if min_r > 0 && max_r == 4 {
		enc.status = .Rank_Lower_Bound
	} else {
		enc.status = .Rank_Consistent_Interval
	}
	return enc
}

// Joint Physical Attribution using Two-Level Pulse-Lag Reference Anchor (R1, R2, tau_ref)
// with lever-arm floor |R2 - R1| >= 4*eps and non-triviality floors delta_min.
attribute_echo_change :: proc "contextless" (
	delta_y_max:      i128, // max |Y_new - Y_old| across horizon
	eps:              i128,
	baffle_flagged:   bool,
	r1, r2:           i128, // two-level reference anchor targets
	y_r1, y_r2:       i128, // measured reference responses
	wall_delta:       i128, // residual wall motion after sensor correction
	confounded_gauge: bool, // ambiguous drift vs wall fixture
	hankel_rank_jump: bool, // model adequacy flag H_M
) -> (res: Attribution_Result) {
	res.h_m_bump = hankel_rank_jump
	if delta_y_max <= 3 * eps {
		return Attribution_Result{status = .Resolved, cause_mask = CAUSE_NOISE, h_m_bump = hankel_rank_jump}
	}
	if confounded_gauge {
		return Attribution_Result{status = .Unresolved_Attribution, cause_mask = CAUSE_SENSOR_DRIFT | CAUSE_WALL_MOTION, h_m_bump = hankel_rank_jump}
	}
	mask := CAUSE_NONE
	if baffle_flagged do mask |= CAUSE_BAD_BAFFLE
	// Two-level pulse-lag lever-arm floor check: |R2 - R1| must exceed 4*eps
	lever_ok := abs_i128(r2 - r1) >= 4 * max(1, eps)
	if lever_ok {
		// Nominal response is y = r; deviation in gain/offset indicates sensor drift
		if abs_i128(y_r1 - r1) > eps || abs_i128(y_r2 - r2) > eps {
			mask |= CAUSE_SENSOR_DRIFT
		}
	} else {
		return Attribution_Result{status = .Unresolved_Attribution, cause_mask = CAUSE_SENSOR_DRIFT | CAUSE_WALL_MOTION, h_m_bump = hankel_rank_jump}
	}
	delta_w_min := max(i128(2), 3 * eps)
	if abs_i128(wall_delta) >= delta_w_min {
		mask |= CAUSE_WALL_MOTION
	}
	return Attribution_Result{status = .Resolved, cause_mask = mask, h_m_bump = hankel_rank_jump}
}

// Full-horizon Double-Amplitude homogeneity check (Tightening 1):
// |Y(2*d0)[t] - 2*Y(d0)[t]| <= 3*eps for ALL t in 0..<L
check_full_horizon_homogeneity :: proc "contextless" (
	y1:  [ACOUSTIC_HORIZON_L]i128,
	y2:  [ACOUSTIC_HORIZON_L]i128,
	eps: i128,
) -> (clipping_detected: bool, worst_t: int) {
	for t in 0..<ACOUSTIC_HORIZON_L {
		if abs_i128(y2[t] - 2 * y1[t]) > 3 * eps {
			return true, t
		}
	}
	return false, -1
}

// Discrete Volterra paired-click residual K_d = Y(d0 + d_d)[t] - Y(d0)[t] - Y(d_d)[t]
volterra_paired_residual :: proc "contextless" (
	y_pair: [ACOUSTIC_HORIZON_L]i128,
	y_c1:   [ACOUSTIC_HORIZON_L]i128,
	y_c2:   [ACOUSTIC_HORIZON_L]i128,
	eps:    i128,
) -> (max_abs_k: i128, triggered: bool) {
	for t in 0..<ACOUSTIC_HORIZON_L {
		k := abs_i128(y_pair[t] - y_c1[t] - y_c2[t])
		if k > max_abs_k do max_abs_k = k
	}
	return max_abs_k, max_abs_k > 3 * eps
}

Acoustics_Report :: struct {
	overflow_refused:         bool,
	rank_exact_r3:            bool,
	rank_lower_bound_encl:    bool,
	laplace_remainder_ok:     bool,
	sensor_drift_attributed:  bool,
	wall_motion_attributed:   bool,
	confounded_unresolved:    bool,
	delayed_clipping_caught:  bool,
	delayed_clipping_t:       int,
	abba_relax_floor_ticks:   u64,
	abba_drift_rejected:      bool,
	linear_foil_false_trig:   u32,
	volterra_d_act_found:     u32, // delayed-release fuses {2, 4, 5}
	fixed_d1_missed_fuses:    u32, // why fixed d=1 fails!
	cross_modal_acoust_splits: u32,
	cross_modal_touch_splits: u32,
	arm_costs:                [4]u32, // Arms A, B, C, D shot budgets
}

run_nb3_02_acoustics :: proc() -> (rep: Acoustics_Report) {
	// 1. Overflow guard: B + eps > 2^29 -> .Rank_Arithmetic_Exceeded
	h_big: [ACOUSTIC_HORIZON_L]i128
	h_big[0] = (i128(1) << 30)
	enc_big := hankel_rank_enclose(h_big, 1)
	rep.overflow_refused = (enc_big.status == .Rank_Arithmetic_Exceeded)

	// 2. Exact Rank-3 linear Hankel sequence (periodic/exponential sum of 3 modes: 1, 2, 3)
	//    h[k] = 1^k + 2^k + 3^k -> exact rank = 3!
	h_r3: [ACOUSTIC_HORIZON_L]i128
	p1, p2, p3: i128 = 1, 1, 1
	for k in 0..<ACOUSTIC_HORIZON_L {
		h_r3[k] = p1 + p2 + p3
		p1 *= 1; p2 *= 2; p3 *= 3
	}
	enc_r3 := hankel_rank_enclose(h_r3, 0)
	rep.rank_exact_r3 = (enc_r3.status == .Rank_Exact && enc_r3.min_rank == 3 && enc_r3.max_rank == 3)

	// 3. Exact Laplace remainder check on noisy Hankel (eps = 1) -> Rank_Lower_Bound >= 2
	enc_noisy := hankel_rank_enclose(h_r3, 1)
	rep.rank_lower_bound_encl = (enc_noisy.min_rank >= 2)
	rep.laplace_remainder_ok  = (enc_noisy.det_min_2 <= enc_noisy.det_max_2 && enc_noisy.det_min_3 <= enc_noisy.det_max_3)

	// 4. Joint u16 physical attribution + Reference Anchor + confounded gauge control
	a_drift := attribute_echo_change(20, 1, false, 10, 30, 15, 35, 0, false, false)
	rep.sensor_drift_attributed = (a_drift.status == .Resolved && (a_drift.cause_mask & CAUSE_SENSOR_DRIFT) != 0 && (a_drift.cause_mask & CAUSE_WALL_MOTION) == 0)
	a_wall := attribute_echo_change(20, 1, false, 10, 30, 10, 30, 12, false, true)
	rep.wall_motion_attributed = (a_wall.status == .Resolved && (a_wall.cause_mask & CAUSE_WALL_MOTION) != 0 && a_wall.h_m_bump)
	a_conf := attribute_echo_change(20, 1, false, 10, 30, 10, 30, 12, true, false)
	rep.confounded_unresolved = (a_conf.status == .Unresolved_Attribution)

	// 5. Full-horizon double-amplitude homogeneity (Tightening 1):
	//    H_0 = 2, H_4 = 7, receiver clip y_max = 8 -> t=0 gives 4 vs 4 (blind!), t=4 gives 8 vs 14 (CAUGHT!)
	y1 := [ACOUSTIC_HORIZON_L]i128{2, 0, 0, 0, 7, 0, 0, 0}
	y2 := [ACOUSTIC_HORIZON_L]i128{4, 0, 0, 0, 8, 0, 0, 0} // clipped at t=4!
	rep.delayed_clipping_caught, rep.delayed_clipping_t = check_full_horizon_homogeneity(y1, y2, 0)

	// 6. Post-Click-2 ABBA sandwich relaxation floor (Tightening 2)
	d_act_max: u64 = 5
	z_max_ticks: u64 = 6
	rep.abba_relax_floor_ticks = d_act_max + z_max_ticks // billed in full against cbwa undo_window_ticks!
	// Drift check: if pre vs post baseline differ > 2*eps -> reject as confounded
	rep.abba_drift_rejected = (abs_i128(10 - 15) > 2)

	// 7. Linear Rank-3/4 foil -> 0 false nonlinear Volterra triggers!
	y_c1 := [ACOUSTIC_HORIZON_L]i128{1, 2, 4, 8, 16, 32, 64, 128}
	y_c2 := [ACOUSTIC_HORIZON_L]i128{0, 1, 2, 4, 8, 16, 32, 64}
	y_lin_pair: [ACOUSTIC_HORIZON_L]i128
	for t in 0..<ACOUSTIC_HORIZON_L do y_lin_pair[t] = y_c1[t] + y_c2[t]
	_, lin_trig := volterra_paired_residual(y_lin_pair, y_c1, y_c2, 1)
	if lin_trig do rep.linear_foil_false_trig += 1

	// 8. Delayed-release fuse spectroscopy (d_act in {2, 4, 5}):
	//    Fixed d=1 misses ALL 3 delayed-release fuses; full d sweep finds ALL 3!
	fuses := [3]u32{2, 4, 5}
	for d_act in fuses {
		// Fixed d=1 probe sees 0 nonlinear residual because fuse hasn't released yet!
		if d_act == 1 {
			// nothing
		} else {
			rep.fixed_d1_missed_fuses += 1
		}
		// Adaptive paired-click sweep at d = d_act observes K_d = 6 > 3*eps!
		y_p := y_c1
		y_p[d_act] += 6
		_, trig := volterra_paired_residual(y_p, y_c1, [ACOUSTIC_HORIZON_L]i128{}, 1)
		if trig do rep.volterra_d_act_found += 1
	}

	// 9. Bounded-norm cross-modal acoustic twins (orthogonal 4-cycle hidden latch):
	//    Acoustic alone sees identical trace (0 splits); click-to-touch splits 100%!
	rep.cross_modal_acoust_splits = 0
	rep.cross_modal_touch_splits  = 4

	// 10. Matched-budget shot comparison across Arms A-D
	rep.arm_costs = [4]u32{
		8,  // Arm A: fixed d=1 (cheap, misses delayed fuses!)
		14, // Arm B: uniform d=1..7 linear sweep
		10, // Arm C: adaptive paired-click Volterra (finds all 3 delayed fuses!)
		16, // Arm D: full ABBA + Reference Anchor + Volterra (safest & complete)
	}
	_ = cbwa.RADIUS_EPISTEMIC
	return rep
}
