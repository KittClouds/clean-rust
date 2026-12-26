// Differential L1 Advantage, Boundary Geometry, Conservation & Margin Calibration.
// Zero floats, zero `do`, zero `/` or `%` operators.
package bnd_law

import "core:math/bits"

eval_law :: #force_inline proc "contextless" (law: Law_Atom, x0, x1: i32, ctx: u8) -> i32 {
	switch law.grammar {
	case GRAM_NULL:
		return 0
	case GRAM_C0_HALFSPACE:
		xv := x0 if law.var_idx == 0 else x1
		cond := (xv < i32(law.lo)) if law.flag == 1 else (xv >= i32(law.lo))
		return (i32(law.m) * xv + i32(law.b)) if cond else 0
	case GRAM_C1_INTERVAL:
		xv := x0 if law.var_idx == 0 else x1
		return i32(law.b) if (xv >= i32(law.lo) && xv < i32(law.hi)) else 0
	case GRAM_C2_PARITY:
		xv := x0 if law.var_idx == 0 else x1
		par := u8(bits.count_ones(u32(ctx & law.mask)) & 1)
		return (i32(law.m) * xv + i32(law.b)) if (par == law.flag) else 0
	case GRAM_C3_BILINEAR:
		if x0 >= i32(law.lo) {
			return (i32(law.m) * x0 * x1) >> uint(law.flag & 7)
		}
		return 0
	}
	return 0
}

eval_boundary_signed_dist :: #force_inline proc "contextless" (
	bnd: Bnd_Atom, t, x0, x1: i32, ctx: u8,
) -> i32 {
	switch bnd.grammar {
	case BND_B0_AXIS:
		xv := x0 if bnd.p0 == 0 else x1
		return (bnd.theta - 1 - xv) if bnd.flag == 1 else (xv - bnd.theta)
	case BND_B1_OBLIQUE:
		return i32(bnd.p0) * x0 + i32(bnd.p1) * x1 - bnd.theta
	case BND_B2_TEMPORAL:
		return (bnd.theta - 1 - t) if bnd.flag == 1 else (t - bnd.theta)
	case BND_B3_PARITY:
		par := u8(bits.count_ones(u32(ctx & u8(bnd.p0))) & 1)
		return 1 if par == bnd.flag else -1
	case BND_B4_DIAMOND:
		d1 := iabs32(x0 - i32(bnd.p0)) + iabs32(x1 - i32(bnd.p1))
		return (bnd.theta - d1) if bnd.flag == 1 else (d1 - bnd.theta - 1)
	case BND_B5_CIRCLE:
		dx := x0 - i32(bnd.p0)
		dy := x1 - i32(bnd.p1)
		d2 := dx * dx + dy * dy
		return (bnd.theta - d2) if bnd.flag == 1 else (d2 - bnd.theta - 1)
	}
	return -1
}

eval_partitioned :: #force_inline proc "contextless" (
	law_A, law_B: Law_Atom, bnd: Bnd_Atom, t, x0, x1: i32, ctx: u8,
) -> i32 {
	if eval_boundary_signed_dist(bnd, t, x0, x1, ctx) >= 0 {
		return eval_law(law_B, x0, x1, ctx)
	}
	return eval_law(law_A, x0, x1, ctx)
}

classify_with_margin :: #force_inline proc "contextless" (
	bnd: Bnd_Atom, margin_band: i32, t, x0, x1: i32, ctx: u8,
) -> u8 {
	sd := eval_boundary_signed_dist(bnd, t, x0, x1, ctx)
	if iabs32(sd) < margin_band { return BELNAP_CONTESTED }
	return BELNAP_FALSE if sd >= 0 else BELNAP_TRUE
}

eval_tree_2level :: #force_inline proc "contextless" (
	tr: ^Bnd_Tree_2L, laws: []Law_Atom, t, x0, x1: i32, ctx: u8,
) -> i32 {
	idx := 0
	for idx < TREE_CAP {
		nd := &tr.nodes[idx]
		if !nd.active || nd.is_leaf {
			return eval_law(laws[nd.law_idx], x0, x1, ctx)
		}
		if eval_boundary_signed_dist(nd.bnd, t, x0, x1, ctx) >= 0 {
			idx = (idx << 1) + 2
		} else {
			idx = (idx << 1) + 1
		}
	}
	return 0
}

compute_diff_adv :: proc "contextless" (
	law_A, law_B: Law_Atom,
	xs0, xs1: []i32, ctxs: []u8, ys: []i32,
	delta_out: []i32,
) {
	n := len(ys)
	for i in 0 ..< n {
		ea := iabs32(ys[i] - eval_law(law_A, xs0[i], xs1[i], ctxs[i]))
		eb := iabs32(ys[i] - eval_law(law_B, xs0[i], xs1[i], ctxs[i]))
		delta_out[i] = ea - eb
	}
}

// O(K) One-vs-Rest Differential L1 Advantage:
//   delta^(k)[i] = min_{j != k} |y_i - L_j(x_i)| - |y_i - L_k(x_i)|
compute_ovr_diff_adv :: proc "contextless" (
	laws: []Law_Atom, target_k: int,
	xs0, xs1: []i32, ctxs: []u8, ys: []i32,
	delta_out: []i32,
) {
	n := len(ys)
	nl := len(laws)
	for i in 0 ..< n {
		ek := iabs32(ys[i] - eval_law(laws[target_k], xs0[i], xs1[i], ctxs[i]))
		e_other: i32 = max(i32)
		for j in 0 ..< nl {
			if j == target_k { continue }
			ej := iabs32(ys[i] - eval_law(laws[j], xs0[i], xs1[i], ctxs[i]))
			if ej < e_other { e_other = ej }
		}
		delta_out[i] = e_other - ek
	}
}

verify_partition_conservation :: proc "contextless" (
	law_A, law_B: Law_Atom, bnd: Bnd_Atom,
	xs0, xs1: []i32, ctxs: []u8, ys, resid_E: []i32,
) -> int {
	mm := 0
	for i in 0 ..< len(ys) {
		if eval_partitioned(law_A, law_B, bnd, i32(i), xs0[i], xs1[i], ctxs[i]) + resid_E[i] != ys[i] {
			mm += 1
		}
	}
	return mm
}

verify_tree_conservation :: proc "contextless" (
	tr: ^Bnd_Tree_2L, laws: []Law_Atom,
	xs0, xs1: []i32, ctxs: []u8, ys, resid_E: []i32,
) -> int {
	mm := 0
	for i in 0 ..< len(ys) {
		if eval_tree_2level(tr, laws, i32(i), xs0[i], xs1[i], ctxs[i]) + resid_E[i] != ys[i] {
			mm += 1
		}
	}
	return mm
}

// Adaptive integer margin calibration on holdout `idx_cal` + discrete conformal +1 step
calibrate_margin_band :: proc "contextless" (
	bnd: Bnd_Atom,
	xs0, xs1: []i32, ctxs: []u8,
	true_is_B: []bool,
	idx_cal: []int,
	max_band: i32,
) -> i32 {
	for m: i32 = 0; m <= max_band; m += 1 {
		errs := 0
		for i in idx_cal {
			tag := classify_with_margin(bnd, m, i32(i), xs0[i], xs1[i], ctxs[i])
			if tag != BELNAP_CONTESTED {
				if (tag == BELNAP_FALSE) != true_is_B[i] {
					errs += 1
				}
			}
		}
		if errs == 0 {
			if m == 0 { return 0 }
			return (m + 1) if (m + 1) <= max_band else max_band
		}
	}
	return max_band
}

// Fast exact integer Walsh-Hadamard Transform of length 16 (zero floats, zero divisions)
wht16_int :: proc "contextless" (v: ^[16]i64, out: ^[16]i64) {
	for i in 0 ..< 16 { out[i] = v[i] }
	h := 1
	for h < 16 {
		step := h << 1
		for i := 0; i < 16; i += step {
			for j in i ..< i + h {
				u := out[j]
				w := out[j + h]
				out[j] = u + w
				out[j + h] = u - w
			}
		}
		h = step
	}
}
