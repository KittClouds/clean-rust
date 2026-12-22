package fiber_ocellus

import "core:math"
import "core:simd"
import ar "../../eye_arith"

// ============================================================================
// Blade 2 · [Chrono-Freeze Aegis & Chrono-Ray]
// - Directed interval normals [n_lo, n_hi] = [next_down(x_i - x_j), next_up(x_i - x_j)]
// - Zero-heap stack build tracking top PEEL_FACETS+1 smallest radii
// - Hillclimb Rung H3: #simd[4]f64 vectorized 16-facet dot/margin shield
// - Convex Segment Invariance & O(K_waypoints) Multi-Segment Piecewise Path Certification
// - Honest Directional Chrono-Ray (.Active_Facet_Impact vs .Horizon_Sphere_Reached)
// ============================================================================

dot_iv :: proc "contextless" (a, b: [AEGIS_DIM]f64, dim: int) -> (ar.Interval_F64, bool) {
	acc := ar.Interval_F64{}
	for d := 0; d < dim; d += 1 {
		if !ar.f64_is_finite_bits(a[d]) || !ar.f64_is_finite_bits(b[d]) {
			return {}, false
		}
		p := a[d] * b[d]
		if !ar.f64_is_finite_bits(p) {
			return {}, false
		}
		if a[d] == 0.0 || b[d] == 0.0 {
			continue
		}
		lo := ar.f64_next_down(p)
		hi := ar.f64_next_up(p)
		acc = ar.Interval_F64{
			lo = ar.f64_next_down(acc.lo + lo),
			hi = ar.f64_next_up(acc.hi + hi),
		}
		if !ar.interval_valid(acc) {
			return {}, false
		}
	}
	return acc, true
}

norm2_hi_vec :: proc "contextless" (v: [AEGIS_DIM]f64, dim: int) -> (f64, bool) {
	s := 0.0
	for d := 0; d < dim; d += 1 {
		if !ar.f64_is_finite_bits(v[d]) {
			return f64_nan(), false
		}
		if v[d] == 0.0 {
			continue
		}
		sq := ar.f64_next_up(v[d] * v[d])
		s = ar.f64_next_up(s + sq)
		if !ar.f64_is_finite_bits(s) {
			return f64_nan(), false
		}
	}
	if s == 0.0 {
		return 0.0, true
	}
	r := ar.f64_next_up(math.sqrt(s))
	if !ar.f64_is_finite_bits(r) {
		return f64_nan(), false
	}
	return r, true
}

norm2_iv_vec :: proc "contextless" (v: [AEGIS_DIM]f64, dim: int) -> (ar.Interval_F64, bool) {
	slo, shi := 0.0, 0.0
	for d := 0; d < dim; d += 1 {
		if !ar.f64_is_finite_bits(v[d]) {
			return {}, false
		}
		if v[d] == 0.0 {
			continue
		}
		sq := v[d] * v[d]
		if !ar.f64_is_finite_bits(sq) {
			return {}, false
		}
		p_lo := max(0.0, ar.f64_next_down(sq))
		p_hi := ar.f64_next_up(sq)
		slo = max(0.0, ar.f64_next_down(slo + p_lo))
		shi = ar.f64_next_up(shi + p_hi)
		if !ar.f64_is_finite_bits(shi) {
			return {}, false
		}
	}
	if shi == 0.0 {
		return ar.Interval_F64{}, true
	}
	lo := 0.0 if slo == 0.0 else max(0.0, ar.f64_next_down(math.sqrt(slo)))
	hi := ar.f64_next_up(math.sqrt(shi))
	if !ar.f64_is_finite_bits(hi) {
		return {}, false
	}
	return ar.Interval_F64{lo = lo, hi = hi}, true
}

norm2_hi_iv :: proc "contextless" (lo, hi: [AEGIS_DIM]f64, dim: int) -> (f64, bool) {
	s := 0.0
	for d := 0; d < dim; d += 1 {
		m := max(abs(lo[d]), abs(hi[d]))
		if !ar.f64_is_finite_bits(m) {
			return f64_nan(), false
		}
		if m == 0.0 {
			continue
		}
		sq := ar.f64_next_up(m * m)
		s = ar.f64_next_up(s + sq)
		if !ar.f64_is_finite_bits(s) {
			return f64_nan(), false
		}
	}
	if s == 0.0 {
		return 0.0, true
	}
	r := ar.f64_next_up(math.sqrt(s))
	if !ar.f64_is_finite_bits(r) {
		return f64_nan(), false
	}
	return r, true
}

// Interval dot lower bound for point dq against directed interval normal [n_lo, n_hi].
facet_dot_lo_scalar :: proc "contextless" (dq, n_lo, n_hi: [AEGIS_DIM]f64, dim: int) -> (f64, bool) {
	s := 0.0
	for d := 0; d < dim; d += 1 {
		xd := dq[d]
		if !ar.f64_is_finite_bits(xd) {
			return f64_nan(), false
		}
		if xd == 0.0 {
			continue
		}
		p0 := xd * n_lo[d]
		p1 := xd * n_hi[d]
		if !ar.f64_is_finite_bits(p0) || !ar.f64_is_finite_bits(p1) {
			return f64_nan(), false
		}
		lo := ar.f64_next_down(min(p0, p1))
		s = ar.f64_next_down(s + lo)
		if !ar.f64_is_finite_bits(s) {
			return f64_nan(), false
		}
	}
	return s, true
}

// Hillclimb Rung H3: #simd[4]f64 lane-vectorized lower bound on dq . [n_lo, n_hi].
// Every product is stepped outward (f64_next_down) before directed accumulation (100% sound!).
facet_dot_lo_simd :: proc "contextless" (dq, n_lo, n_hi: [AEGIS_DIM]f64, dim: int) -> (f64, bool) {
	s := 0.0
	d := 0
	for ; d + 4 <= dim; d += 4 {
		vdq := simd.f64x4{dq[d], dq[d + 1], dq[d + 2], dq[d + 3]}
		vlo := simd.f64x4{n_lo[d], n_lo[d + 1], n_lo[d + 2], n_lo[d + 3]}
		vhi := simd.f64x4{n_hi[d], n_hi[d + 1], n_hi[d + 2], n_hi[d + 3]}
		p0 := vdq * vlo
		p1 := vdq * vhi
		pm := simd.min(p0, p1)
		// Outward-step every lane product and accumulate strictly downward.
		a0 := simd.extract(pm, 0)
		a1 := simd.extract(pm, 1)
		a2 := simd.extract(pm, 2)
		a3 := simd.extract(pm, 3)
		if !ar.f64_is_finite_bits(a0) || !ar.f64_is_finite_bits(a1) ||
		   !ar.f64_is_finite_bits(a2) || !ar.f64_is_finite_bits(a3) {
			return f64_nan(), false
		}
		s = ar.f64_next_down(s + ar.f64_next_down(a0))
		s = ar.f64_next_down(s + ar.f64_next_down(a1))
		s = ar.f64_next_down(s + ar.f64_next_down(a2))
		s = ar.f64_next_down(s + ar.f64_next_down(a3))
		if !ar.f64_is_finite_bits(s) {
			return f64_nan(), false
		}
	}
	for ; d < dim; d += 1 {
		xd := dq[d]
		if !ar.f64_is_finite_bits(xd) {
			return f64_nan(), false
		}
		if xd == 0.0 {
			continue
		}
		p0 := xd * n_lo[d]
		p1 := xd * n_hi[d]
		if !ar.f64_is_finite_bits(p0) || !ar.f64_is_finite_bits(p1) {
			return f64_nan(), false
		}
		s = ar.f64_next_down(s + ar.f64_next_down(min(p0, p1)))
		if !ar.f64_is_finite_bits(s) {
			return f64_nan(), false
		}
	}
	return s, true
}

// Interval dot lower bound for interval dq_iv = [dq_lo, dq_hi] against [n_lo, n_hi] (covers q1 - q0 rounding!).
facet_dot_lo_iv_simd :: proc "contextless" (dq_lo, dq_hi, n_lo, n_hi: [AEGIS_DIM]f64, dim: int) -> (f64, bool) {
	s := 0.0
	d := 0
	for ; d + 4 <= dim; d += 4 {
		vdl := simd.f64x4{dq_lo[d], dq_lo[d + 1], dq_lo[d + 2], dq_lo[d + 3]}
		vdh := simd.f64x4{dq_hi[d], dq_hi[d + 1], dq_hi[d + 2], dq_hi[d + 3]}
		vnl := simd.f64x4{n_lo[d], n_lo[d + 1], n_lo[d + 2], n_lo[d + 3]}
		vnh := simd.f64x4{n_hi[d], n_hi[d + 1], n_hi[d + 2], n_hi[d + 3]}
		pm := simd.min(simd.min(vdl * vnl, vdl * vnh), simd.min(vdh * vnl, vdh * vnh))
		a0 := simd.extract(pm, 0)
		a1 := simd.extract(pm, 1)
		a2 := simd.extract(pm, 2)
		a3 := simd.extract(pm, 3)
		if !ar.f64_is_finite_bits(a0) || !ar.f64_is_finite_bits(a1) ||
		   !ar.f64_is_finite_bits(a2) || !ar.f64_is_finite_bits(a3) {
			return f64_nan(), false
		}
		s = ar.f64_next_down(s + ar.f64_next_down(a0))
		s = ar.f64_next_down(s + ar.f64_next_down(a1))
		s = ar.f64_next_down(s + ar.f64_next_down(a2))
		s = ar.f64_next_down(s + ar.f64_next_down(a3))
		if !ar.f64_is_finite_bits(s) {
			return f64_nan(), false
		}
	}
	for ; d < dim; d += 1 {
		p0 := dq_lo[d] * n_lo[d]
		p1 := dq_lo[d] * n_hi[d]
		p2 := dq_hi[d] * n_lo[d]
		p3 := dq_hi[d] * n_hi[d]
		m := min(p0, p1, p2, p3)
		if !ar.f64_is_finite_bits(m) {
			return f64_nan(), false
		}
		s = ar.f64_next_down(s + ar.f64_next_down(m))
		if !ar.f64_is_finite_bits(s) {
			return f64_nan(), false
		}
	}
	return s, true
}

// Interval dot upper bound for [u_lo, u_hi] . [n_lo, n_hi] (used by Chrono-Ray).
facet_dot_hi_iv :: proc "contextless" (u_lo, u_hi, n_lo, n_hi: [AEGIS_DIM]f64, dim: int) -> (f64, bool) {
	s := 0.0
	for d := 0; d < dim; d += 1 {
		p0 := u_lo[d] * n_lo[d]
		p1 := u_lo[d] * n_hi[d]
		p2 := u_hi[d] * n_lo[d]
		p3 := u_hi[d] * n_hi[d]
		m := max(p0, p1, p2, p3)
		if !ar.f64_is_finite_bits(m) {
			return f64_nan(), false
		}
		s = ar.f64_next_up(s + ar.f64_next_up(m))
		if !ar.f64_is_finite_bits(s) {
			return f64_nan(), false
		}
	}
	return s, true
}

Facet_Candidate :: struct {
	r_lo:   f64,
	m_lo:   f64,
	winner: u64,
	chall:  u64,
	n_lo:   [AEGIS_DIM]f64,
	n_hi:   [AEGIS_DIM]f64,
}

// Zero-heap-allocation Chrono-Freeze Aegis builder.
// Refuses fail-closed if top-k boundary ties or overlaps under directed interval scoring.
aegis_build :: proc (
	X:             [][AEGIS_DIM]f64,
	handles:       []u64,
	q0:            [AEGIS_DIM]f64,
	dim:           int,
	k_top:         int,
	birth_epoch:   u64,
	lens_guard:    u64,
	lens_collapse: u64,
	hub_mask:      u64,
	winners_out:   []int,
) -> (aegis: Chrono_Aegis, ok: bool) {
	n := len(X)
	if n == 0 || len(handles) != n || dim <= 0 || dim > AEGIS_DIM || k_top <= 0 || k_top >= n || len(winners_out) < k_top {
		return {}, false
	}

	// Score all items with directed interval bounds (max N=256 supported on stack).
	MAX_CORPUS :: 256
	if n > MAX_CORPUS {
		return {}, false
	}
	scores_iv: [MAX_CORPUS]ar.Interval_F64
	order: [MAX_CORPUS]int
	for i := 0; i < n; i += 1 {
		sc, ok_d := dot_iv(q0, X[i], dim)
		if !ok_d {
			return {}, false
		}
		scores_iv[i] = sc
		order[i] = i
	}
	// Deterministic insertion sort by descending score midpoint (epistemic boundary strictly checked below).
	for i := 1; i < n; i += 1 {
		key := order[i]
		km := 0.5 * (scores_iv[key].lo + scores_iv[key].hi)
		j := i - 1
		for j >= 0 {
			jm := 0.5 * (scores_iv[order[j]].lo + scores_iv[order[j]].hi)
			if jm >= km {
				break
			}
			order[j + 1] = order[j]
			j -= 1
		}
		order[j + 1] = key
	}
	for i := 0; i < k_top; i += 1 {
		winners_out[i] = order[i]
	}

	// Maintain top PEEL_FACETS + 1 smallest-radius cross-boundary pairs inline (zero heap alloc).
	KEEP :: PEEL_FACETS + 1
	best: [KEEP]Facet_Candidate
	kept := 0
	total_pairs := 0
	for wi := 0; wi < k_top; wi += 1 {
		ii := order[wi]
		for oi := k_top; oi < n; oi += 1 {
			jj := order[oi]
			m_lo := ar.f64_next_down(scores_iv[ii].lo - scores_iv[jj].hi)
			if !ar.f64_is_finite_bits(m_lo) || m_lo <= 0.0 {
				// Boundary tie or interval overlap: fail closed (never break ties on raw handle!).
				return {}, false
			}
			n_lo, n_hi: [AEGIS_DIM]f64
			for d := 0; d < dim; d += 1 {
				diff := X[ii][d] - X[jj][d]
				if !ar.f64_is_finite_bits(diff) {
					return {}, false
				}
				n_lo[d] = ar.f64_next_down(diff)
				n_hi[d] = ar.f64_next_up(diff)
			}
			norm_hi, ok_n := norm2_hi_iv(n_lo, n_hi, dim)
			if !ok_n {
				return {}, false
			}
			r_lo := f64_pos_inf()
			if norm_hi > 0.0 {
				r_lo = max(0.0, ar.f64_next_down(m_lo / norm_hi))
			}
			total_pairs += 1
			if kept < KEEP || r_lo < best[KEEP - 1].r_lo {
				pos := kept
				if pos >= KEEP {
					pos = KEEP - 1
				} else {
					kept += 1
				}
				for pos > 0 && r_lo < best[pos - 1].r_lo {
					best[pos] = best[pos - 1]
					pos -= 1
				}
				best[pos] = Facet_Candidate{
					r_lo   = r_lo,
					m_lo   = m_lo,
					winner = handles[ii],
					chall  = handles[jj],
					n_lo   = n_lo,
					n_hi   = n_hi,
				}
			}
		}
	}
	if kept == 0 {
		return {}, false
	}

	peel_n := min(kept, PEEL_FACETS)
	r_rest := f64_pos_inf()
	if total_pairs > PEEL_FACETS {
		r_rest = best[PEEL_FACETS].r_lo
	}
	aegis = Chrono_Aegis{
		q0            = q0,
		r_rest_lo     = r_rest,
		r_classic_lo  = best[0].r_lo,
		birth_epoch   = birth_epoch,
		lens_guard    = lens_guard,
		lens_collapse = lens_collapse,
		hub_mask      = hub_mask,
		dim           = u8(dim),
		facet_count   = u8(peel_n),
	}
	for f := 0; f < peel_n; f += 1 {
		aegis.facet_n_lo[f] = best[f].n_lo
		aegis.facet_n_hi[f] = best[f].n_hi
		aegis.facet_m_lo[f] = best[f].m_lo
		aegis.facet_winner[f] = best[f].winner
		aegis.facet_chall[f] = best[f].chall
	}
	return aegis, true
}

// Classic baseline stability ball (uses only r_classic_lo).
aegis_certify_classic_dq :: proc "contextless" (aegis: ^Chrono_Aegis, dq: [AEGIS_DIM]f64) -> bool {
	n_hi, ok := norm2_hi_vec(dq, int(aegis.dim))
	if !ok {
		return false
	}
	return n_hi < aegis.r_classic_lo
}

// Scalar 16-facet Aegis check on exact shift dq.
aegis_certify_dq_scalar :: proc "contextless" (aegis: ^Chrono_Aegis, dq: [AEGIS_DIM]f64) -> bool {
	dim := int(aegis.dim)
	n_hi, ok := norm2_hi_vec(dq, dim)
	if !ok || n_hi >= aegis.r_rest_lo {
		return false
	}
	fc := int(aegis.facet_count)
	for f := 0; f < fc; f += 1 {
		d_lo, ok_d := facet_dot_lo_scalar(dq, aegis.facet_n_lo[f], aegis.facet_n_hi[f], dim)
		if !ok_d || !(ar.f64_next_down(aegis.facet_m_lo[f] + d_lo) > 0.0) {
			return false
		}
	}
	return true
}

// Hillclimb Rung H3: #simd[4]f64 16-facet Aegis check on exact shift dq.
aegis_certify_dq_simd :: proc "contextless" (aegis: ^Chrono_Aegis, dq: [AEGIS_DIM]f64) -> bool {
	dim := int(aegis.dim)
	n_hi, ok := norm2_hi_vec(dq, dim)
	if !ok || n_hi >= aegis.r_rest_lo {
		return false
	}
	fc := int(aegis.facet_count)
	for f := 0; f < fc; f += 1 {
		d_lo, ok_d := facet_dot_lo_simd(dq, aegis.facet_n_lo[f], aegis.facet_n_hi[f], dim)
		if !ok_d || !(ar.f64_next_down(aegis.facet_m_lo[f] + d_lo) > 0.0) {
			return false
		}
	}
	return true
}

// Full outward-rounded query certification accounting for q1 - q0 subtraction rounding.
aegis_certify_q1_simd :: proc "contextless" (aegis: ^Chrono_Aegis, q1: [AEGIS_DIM]f64) -> bool {
	dim := int(aegis.dim)
	dq_lo, dq_hi: [AEGIS_DIM]f64
	for d := 0; d < dim; d += 1 {
		diff := q1[d] - aegis.q0[d]
		if !ar.f64_is_finite_bits(diff) {
			return false
		}
		dq_lo[d] = ar.f64_next_down(diff)
		dq_hi[d] = ar.f64_next_up(diff)
	}
	n_hi, ok := norm2_hi_iv(dq_lo, dq_hi, dim)
	if !ok || n_hi >= aegis.r_rest_lo {
		return false
	}
	fc := int(aegis.facet_count)
	for f := 0; f < fc; f += 1 {
		d_lo, ok_d := facet_dot_lo_iv_simd(dq_lo, dq_hi, aegis.facet_n_lo[f], aegis.facet_n_hi[f], dim)
		if !ok_d || !(ar.f64_next_down(aegis.facet_m_lo[f] + d_lo) > 0.0) {
			return false
		}
	}
	return true
}

// Convex Segment Invariance: certifying endpoints certifies 100% of [qa, qb].
aegis_certify_segment :: proc "contextless" (aegis: ^Chrono_Aegis, qa, qb: [AEGIS_DIM]f64) -> bool {
	return aegis_certify_q1_simd(aegis, qa) && aegis_certify_q1_simd(aegis, qb)
}

// Multi-Segment Piecewise Path Certification in O(K_waypoints) (Hillclimb Expansion).
aegis_certify_path :: proc "contextless" (aegis: ^Chrono_Aegis, waypoints: [][AEGIS_DIM]f64) -> (all_ok: bool, first_broken_seg: int) {
	if len(waypoints) == 0 {
		return false, -1
	}
	for i := 0; i < len(waypoints); i += 1 {
		if !aegis_certify_q1_simd(aegis, waypoints[i]) {
			return false, max(0, i - 1)
		}
	}
	return true, -1
}

// Honest Directional Chrono-Ray along ray q(t) = q0 + t * (v / ||v||_2).
// Distinguishes .Active_Facet_Impact (exact first wall) from .Horizon_Sphere_Reached (no fabricated wall ID).
aegis_chrono_ray :: proc "contextless" (aegis: ^Chrono_Aegis, v: [AEGIS_DIM]f64) -> Chrono_Ray_Result {
	dim := int(aegis.dim)
	nv, ok_n := norm2_iv_vec(v, dim)
	if !ok_n || nv.lo <= 0.0 {
		return Chrono_Ray_Result{status = .Refused_Invalid_Ray}
	}
	u_lo, u_hi: [AEGIS_DIM]f64
	for d := 0; d < dim; d += 1 {
		ui, ok_d := iv_div_pos(iv_point(v[d]), nv)
		if !ok_d {
			return Chrono_Ray_Result{status = .Refused_Invalid_Ray}
		}
		u_lo[d] = ui.lo
		u_hi[d] = ui.hi
	}
	best_t := aegis.r_rest_lo
	hit := false
	best_w := u64(0)
	best_c := u64(0)
	ties := u8(0)
	fc := int(aegis.facet_count)
	for f := 0; f < fc; f += 1 {
		vn_hi, ok_vn := facet_dot_hi_iv(u_lo, u_hi, aegis.facet_n_lo[f], aegis.facet_n_hi[f], dim)
		if !ok_vn {
			return Chrono_Ray_Result{status = .Refused_Invalid_Ray}
		}
		if vn_hi < 0.0 {
			t_f := max(0.0, ar.f64_next_down(aegis.facet_m_lo[f] / (-vn_hi)))
			if !ar.f64_is_finite_bits(t_f) {
				continue
			}
			if t_f < best_t {
				best_t = t_f
				hit = true
				best_w = aegis.facet_winner[f]
				best_c = aegis.facet_chall[f]
				ties = 1
			} else if hit && t_f == best_t {
				ties += 1
			}
		}
	}
	if hit && best_t < aegis.r_rest_lo {
		return Chrono_Ray_Result{
			status      = .Active_Facet_Impact,
			tie_count   = ties,
			t_impact_lo = best_t,
			winner      = best_w,
			chall       = best_c,
		}
	}
	return Chrono_Ray_Result{
		status      = .Horizon_Sphere_Reached,
		t_impact_lo = aegis.r_rest_lo,
	}
}
