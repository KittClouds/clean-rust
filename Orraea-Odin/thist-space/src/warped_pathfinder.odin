package thist_space

import "core:math"

// Organ 5 - metric-generic warped Pathfinder (Sprint 2, Lock 2).
//
// Single-well kernel (W > 0 edge warp, well rate m in (0, W], b = sqrt(max(0, 1 - (m/W)^2))):
//   F(l, m, theta) = hypot(l, W theta)        if W^2 b theta <= m l   (Branch_Direct)
//                  = m theta + b l             otherwise               (Branch_Dwell)
// F = min over dwell angle t in [0, theta] of hypot(l, W(theta - t)) + m t; it is C^1, convex and
// increasing in l, increasing in theta with dF/dtheta <= m, and dF/dl = max(b, l / hypot(l, W theta)).
// The direct route is F with m = W.
//
//   Base_Tree_LCA       : d = weighted_lca_distance; wells = every node with a monotone depth rate
//                         m(depth) (root smallest); only the ancestor chain of a = LCA(q, x) is
//                         evaluated, l_v = d_T(q, x) + 2 d_T(a, v).
//   Base_Hyperbolic_Hub : d = frame_distance; wells = the explicit declared hub set; every well
//                         is evaluated, l_v = d(q, v) + d(v, x).
// Missing coordinates propagate Lookup_Status; nothing is replaced by 0.

PF_Base :: enum u8 {
	Tree_LCA,
	Hyperbolic_Hub,
}

PF_Branch :: enum u8 {
	Direct,
	Dwell,
}

PF_MAX_WELLS  :: 256
PF_MAX_DEPTH  :: 64
PF_GROUP_SEM_DIM :: 16
PF_ROUTE_DIRECT :: i32(-1)

Pathfinder :: struct {
	base:       PF_Base,
	forest:     ^Forest,
	W:          f64,
	depth_rate: [PF_MAX_DEPTH]f64, // Tree_LCA
	wells:      [PF_MAX_WELLS]i32, // Hyperbolic_Hub (also used by group bounds in Tree_LCA mode)
	rates:      [PF_MAX_WELLS]f64,
	nwells:     int,
	stamp:      Three_Cursor_Stamp, // stamp of the forest when the pathfinder was configured
}

PF_Error :: enum u8 {
	None,
	Bad_Warp,
	Bad_Rate,
	Not_Monotone,
	Too_Many_Wells,
	Bad_Node,
}

well_slope :: #force_inline proc "contextless" (W, m: f64) -> f64 {
	r := m / W
	return math.sqrt(max(0.0, 1.0 - r * r))
}

well_geodesic :: proc "contextless" (ell, W, m, theta: f64) -> (f64, PF_Branch) {
	b := well_slope(W, m)
	if W * W * b * theta <= m * ell {
		return math.hypot(ell, W * theta), .Direct
	}
	return m * theta + b * ell, .Dwell
}

well_dF_dell :: proc "contextless" (ell, W, m, theta: f64) -> f64 {
	b := well_slope(W, m)
	h := math.hypot(ell, W * theta)
	if h == 0 do return b
	return max(b, ell / h)
}

pf_init_tree :: proc "contextless" (pf: ^Pathfinder, f: ^Forest, W: f64, depth_rate: []f64) -> PF_Error {
	pf^ = {}
	if !(W > 0) || !is_finite_f64(W) do return .Bad_Warp
	if len(depth_rate) == 0 || len(depth_rate) > PF_MAX_DEPTH do return .Bad_Rate
	for i in 0 ..< len(depth_rate) {
		r := depth_rate[i]
		if !(r > 0) || !(r <= W) do return .Bad_Rate
		if i > 0 && r < depth_rate[i - 1] do return .Not_Monotone
		pf.depth_rate[i] = r
	}
	for i in len(depth_rate) ..< PF_MAX_DEPTH do pf.depth_rate[i] = depth_rate[len(depth_rate) - 1]
	pf.base = .Tree_LCA
	pf.forest = f
	pf.W = W
	// every node is a well (used by group bounds); the distance itself only walks the chain
	if f.count > PF_MAX_WELLS do return .Too_Many_Wells
	for v in 0 ..< f.count {
		pf.wells[v] = i32(v)
		pf.rates[v] = pf.depth_rate[min(int(f.depth[v]), PF_MAX_DEPTH - 1)]
	}
	pf.nwells = f.count
	pf.stamp = f.stamp
	return .None
}

pf_init_hub :: proc "contextless" (pf: ^Pathfinder, f: ^Forest, W: f64, wells: []i32, rates: []f64) -> PF_Error {
	pf^ = {}
	if !(W > 0) || !is_finite_f64(W) do return .Bad_Warp
	if len(wells) != len(rates) || len(wells) > PF_MAX_WELLS do return .Too_Many_Wells
	for i in 0 ..< len(wells) {
		if wells[i] < 0 || int(wells[i]) >= f.count do return .Bad_Node
		if !(rates[i] > 0) || !(rates[i] <= W) do return .Bad_Rate
		pf.wells[i] = wells[i]
		pf.rates[i] = rates[i]
	}
	pf.nwells = len(wells)
	pf.base = .Hyperbolic_Hub
	pf.forest = f
	pf.W = W
	pf.stamp = f.stamp
	return .None
}

// Semantic angle with an outward error bound.
pf_angle :: proc "contextless" (u, v: []f64) -> (theta, err: f64, ok: bool) {
	if len(u) == 0 || len(u) != len(v) do return 0, 0, false
	s, sa := 0.0, 0.0
	for i in 0 ..< len(u) {
		p := u[i] * v[i]
		s += p
		sa += abs(p)
	}
	c := clamp(s, -1, 1)
	theta = math.acos(c)
	dc := gamma_n(len(u) + 2) * sa + 2 * U64_ROUNDOFF
	sq := 1 - c * c
	e1 := sq > 0 ? dc / math.sqrt(sq) : math.inf_f64(1)
	e2 := 2 * math.sqrt(dc)
	err = min(e1, e2) + 4 * U64_ROUNDOFF * (1 + theta)
	return theta, err, true
}

@(private)
pf_struct :: proc "contextless" (pf: ^Pathfinder, a, b: i32) -> (d, err: f64, st: Lookup_Status) {
	switch pf.base {
	case .Tree_LCA:
		dd, s := weighted_lca_distance(pf.forest, a, b)
		return dd, 4 * U64_ROUNDOFF * dd * f64(pf.forest.depth[a] + pf.forest.depth[b] + 1), s
	case .Hyperbolic_Hub:
		dd, env, s := frame_distance(pf.forest, a, b)
		return dd, env.distance_error_bound, s
	}
	return 0, 0, .Invalid_State
}

PF_Result :: struct {
	D:       f64,
	lo:      f64, // outward bracket
	hi:      f64,
	route:   i32, // PF_ROUTE_DIRECT or the well node
	branch:  PF_Branch,
	status:  Lookup_Status,
}

@(private)
pf_eta :: #force_inline proc "contextless" (F: f64) -> f64 {
	return 8 * U64_ROUNDOFF * F + 1.0e-300
}

// Route bracket through F with monotone propagation of [l] and [theta].
@(private)
pf_route :: #force_inline proc "contextless" (r: ^PF_Result, route: i32, W, m, ell, el, theta, et: f64) {
	F, br := well_geodesic(ell, W, m, theta)
	Fl, _ := well_geodesic(max(0.0, ell - el), W, m, max(0.0, theta - et))
	Fh, _ := well_geodesic(ell + el, W, m, theta + et)
	lo := max(0.0, Fl - pf_eta(Fl))
	hi := Fh + pf_eta(Fh)
	if F < r.D || (F == r.D && route < r.route) {
		r.D = F
		r.route = route
		r.branch = br
	}
	r.lo = min(r.lo, lo)
	r.hi = min(r.hi, hi)
}

// D_PF(q, x) with its outward bracket. q/x structural node < 0 or empty semantic -> Absent.
pathfinder_distance :: proc "contextless" (pf: ^Pathfinder, q: i32, uq: []f64, x: i32, ux: []f64) -> (r: PF_Result) {
	r.D = math.inf_f64(1)
	r.lo = math.inf_f64(1)
	r.hi = math.inf_f64(1)
	r.route = PF_ROUTE_DIRECT
	if q < 0 || x < 0 || len(uq) == 0 || len(ux) == 0 {
		r.status = .Absent
		return r
	}
	if int(q) >= pf.forest.count || int(x) >= pf.forest.count {
		r.status = .Invalid_State
		return r
	}
	theta, et, ok := pf_angle(uq, ux)
	if !ok {
		r.status = .Invalid_State
		return r
	}
	dqx, eqx, st := pf_struct(pf, q, x)
	if st != .Present {
		r.status = st
		return r
	}
	W := pf.W
	pf_route(&r, PF_ROUTE_DIRECT, W, W, dqx, eqx, theta, et)
	switch pf.base {
	case .Tree_LCA:
		f := pf.forest
		a := forest_lca(f, q, x)
		up := 0.0
		v := a
		for {
			m := pf.depth_rate[min(int(f.depth[v]), PF_MAX_DEPTH - 1)]
			ell := dqx + 2 * up
			pf_route(&r, v, W, m, ell, 4 * U64_ROUNDOFF * ell * f64(f.depth[q] + f.depth[x] + 2), theta, et)
			if f.parent[v] < 0 do break
			up += f.ell[v]
			v = f.parent[v]
		}
	case .Hyperbolic_Hub:
		for j in 0 ..< pf.nwells {
			d1, e1, s1 := pf_struct(pf, q, pf.wells[j])
			d2, e2, s2 := pf_struct(pf, pf.wells[j], x)
			if s1 != .Present || s2 != .Present {
				r.status = s1 != .Present ? s1 : s2
				return r
			}
			ell := d1 + d2
			pf_route(&r, pf.wells[j], W, pf.rates[j], ell, e1 + e2 + 2 * U64_ROUNDOFF * ell, theta, et)
		}
	}
	r.status = .Present
	return r
}

// Exhaustive all-well reference for Tree_LCA (every node, l_v = d(q, v) + d(v, x)). Test oracle.
pathfinder_distance_all_wells :: proc "contextless" (pf: ^Pathfinder, q: i32, uq: []f64, x: i32, ux: []f64) -> f64 {
	theta, _, _ := pf_angle(uq, ux)
	dqx, _, _ := pf_struct(pf, q, x)
	best, _ := well_geodesic(dqx, pf.W, pf.W, theta)
	for j in 0 ..< pf.nwells {
		d1, _, _ := pf_struct(pf, q, pf.wells[j])
		d2, _, _ := pf_struct(pf, pf.wells[j], x)
		F, _ := well_geodesic(d1 + d2, pf.W, pf.rates[j], theta)
		best = min(best, F)
	}
	return best
}

// Disjunctive multi-anchor query: min over anchors, no midpoint ancestor. Any absent anchor -> Absent.
pathfinder_distance_multi :: proc "contextless" (pf: ^Pathfinder, anchors: []i32, uq: []f64, x: i32, ux: []f64) -> (best: PF_Result) {
	best.D = math.inf_f64(1)
	best.lo = math.inf_f64(1)
	best.hi = math.inf_f64(1)
	if len(anchors) == 0 {
		best.status = .Absent
		return best
	}
	for a in anchors {
		r := pathfinder_distance(pf, a, uq, x, ux)
		if r.status != .Present do return r
		if r.D < best.D do best = r
		best.lo = min(best.lo, r.lo)
		best.hi = min(best.hi, r.hi)
	}
	best.status = .Present
	return best
}

// ---------------------------------------------------------------- transport certificates

PF_MAX_ROUTES :: 1 + 32

// Per-candidate route table at the query q (Hyperbolic_Hub): route 0 is direct, route j+1 is well j.
PF_Candidate :: struct {
	node:     i32,
	nroutes:  int,
	ell_lo:   [PF_MAX_ROUTES]f64,
	ell_hi:   [PF_MAX_ROUTES]f64,
	c_lo:     [PF_MAX_ROUTES]f64,
	c_hi:     [PF_MAX_ROUTES]f64,
	theta_lo: f64,
	theta_hi: f64,
	best:     int, // route with the smallest upper cost
	status:   Lookup_Status,
}

// Query move q -> q': per-well shift brackets h_v = d(q', v) - d(q, v), structural step bound
// delta_d >= d(q, q') and semantic step bound delta_theta >= theta(u_q, u_q').
PF_Move :: struct {
	h_lo:    [PF_MAX_ROUTES]f64, // index j+1 for well j; index 0 unused
	h_hi:    [PF_MAX_ROUTES]f64,
	delta_d: f64,
	delta_t: f64,
	stamp:   Three_Cursor_Stamp,
}

PF_Cert :: enum u8 {
	Certified_Win,
	Uncertified_Route_Switch,
	Uncertified_Margin,
	Stale,
	Invalid,
}

pf_rate :: #force_inline proc "contextless" (pf: ^Pathfinder, route: int) -> f64 {
	return route == 0 ? pf.W : pf.rates[route - 1]
}

pathfinder_candidate :: proc "contextless" (pf: ^Pathfinder, q: i32, uq: []f64, x: i32, ux: []f64) -> (c: PF_Candidate) {
	c.node = x
	if pf.base != .Hyperbolic_Hub || pf.nwells + 1 > PF_MAX_ROUTES {
		c.status = .Invalid_State
		return c
	}
	if q < 0 || x < 0 || len(uq) == 0 || len(ux) == 0 {
		c.status = .Absent
		return c
	}
	theta, et, ok := pf_angle(uq, ux)
	if !ok {
		c.status = .Invalid_State
		return c
	}
	c.theta_lo = max(0.0, theta - et)
	c.theta_hi = theta + et
	c.nroutes = pf.nwells + 1
	d, e, st := pf_struct(pf, q, x)
	if st != .Present {
		c.status = st
		return c
	}
	c.ell_lo[0] = max(0.0, d - e)
	c.ell_hi[0] = d + e
	for j in 0 ..< pf.nwells {
		d1, e1, s1 := pf_struct(pf, q, pf.wells[j])
		d2, e2, s2 := pf_struct(pf, pf.wells[j], x)
		if s1 != .Present || s2 != .Present {
			c.status = s1 != .Present ? s1 : s2
			return c
		}
		ee := e1 + e2 + 2 * U64_ROUNDOFF * (d1 + d2)
		c.ell_lo[j + 1] = max(0.0, d1 + d2 - ee)
		c.ell_hi[j + 1] = d1 + d2 + ee
	}
	bestv := math.inf_f64(1)
	for r in 0 ..< c.nroutes {
		m := pf_rate(pf, r)
		Fl, _ := well_geodesic(c.ell_lo[r], pf.W, m, c.theta_lo)
		Fh, _ := well_geodesic(c.ell_hi[r], pf.W, m, c.theta_hi)
		c.c_lo[r] = max(0.0, Fl - pf_eta(Fl))
		c.c_hi[r] = Fh + pf_eta(Fh)
		if c.c_hi[r] < bestv {
			bestv = c.c_hi[r]
			c.best = r
		}
	}
	c.status = .Present
	return c
}

// Worst (largest) structural pair-margin increment on a shared route r over h in [hlo, hhi]:
// Delta(h) = [F_w(l_w + h) - F_w(l_w)] - [F_x(l_x + h) - F_x(l_x)] at the moved angle. F is convex
// in l, so its slope is increasing in l and decreasing in theta; slopes are taken at the extremes
// of the l brackets, the h range and the moved theta brackets [theta_lo - dt, theta_hi + dt].
@(private)
pf_pair_increment :: proc "contextless" (pf: ^Pathfinder, w, x: ^PF_Candidate, r: int, hlo, hhi, dt: f64) -> f64 {
	m := pf_rate(pf, r)
	W := pf.W
	wtl, wth := max(0.0, w.theta_lo - dt), w.theta_hi + dt
	xtl, xth := max(0.0, x.theta_lo - dt), x.theta_hi + dt
	inc := math.inf_f64(-1)
	if hhi > 0 {
		plo, phi := max(0.0, hlo), hhi
		aw := well_dF_dell(w.ell_hi[r] + phi, W, m, wtl) // alpha_w^+
		ax := well_dF_dell(x.ell_lo[r], W, m, xth) // alpha_x^-
		c := aw - ax
		inc = max(inc, c > 0 ? c * phi : c * plo)
	}
	if hlo < 0 {
		nlo, nhi := hlo, min(0.0, hhi)
		aw := well_dF_dell(max(0.0, w.ell_lo[r] + nlo), W, m, wth) // alpha_w^-
		ax := well_dF_dell(x.ell_hi[r], W, m, xtl) // alpha_x^+
		c := aw - ax
		inc = max(inc, c < 0 ? c * nlo : c * nhi)
	}
	if hlo <= 0 && hhi >= 0 do inc = max(inc, 0.0)
	return inc
}

PF_Cert_Detail :: struct {
	verdict:      PF_Cert,
	d_w_hi:       f64, // incumbent upper bound at q'
	shared_bound: f64, // left side of the shared-route inequality (must be < 0)
	increment:    f64, // structural pair-margin increment used
	naive:        f64, // naive increment 2 delta_d + 2 W delta_theta
}

// Does w stay strictly ahead of x after the move? Certified_Win only if the shared-route margin
// and every competing route of x clear the incumbent bound; otherwise the caller re-evaluates.
pathfinder_transport_certify :: proc "contextless" (pf: ^Pathfinder, w, x: ^PF_Candidate, mv: ^PF_Move, current: Three_Cursor_Stamp) -> (out: PF_Cert_Detail) {
	if !stamp_fresh(mv.stamp, current) || !stamp_fresh(pf.stamp, current) {
		out.verdict = .Stale
		return out
	}
	if w.status != .Present || x.status != .Present || w.nroutes != x.nroutes {
		out.verdict = .Invalid
		return out
	}
	W := pf.W
	dt := mv.delta_t
	rs := w.best
	m := pf_rate(pf, rs)
	// 1. incumbent upper bound on its prior optimal route at q'
	dw: f64
	if rs == 0 {
		dw = math.hypot(w.ell_hi[0] + mv.delta_d, W * (w.theta_hi + dt))
	} else {
		dw, _ = well_geodesic(max(0.0, w.ell_hi[rs] + mv.h_hi[rs]), W, m, w.theta_hi + dt)
	}
	dw += pf_eta(dw)
	out.d_w_hi = dw
	// 2. shared route margin
	inc: f64
	if rs == 0 {
		inc = 2 * mv.delta_d
	} else {
		inc = pf_pair_increment(pf, w, x, rs, mv.h_lo[rs], mv.h_hi[rs], dt)
	}
	out.increment = inc
	out.naive = 2 * mv.delta_d + 2 * W * dt
	sem := rs == 0 ? 2 * W * dt : 2 * m * dt
	base := w.c_hi[rs] - x.c_lo[rs]
	out.shared_bound = base + inc + sem + pf_eta(abs(base) + abs(inc) + sem + w.c_hi[rs])
	shared_ok := out.shared_bound < 0
	// 3. every other route of x must stay above the incumbent bound
	others_ok := true
	tl := max(0.0, x.theta_lo - dt)
	for r in 0 ..< x.nroutes {
		if r == rs do continue
		lb: f64
		if r == 0 {
			lb = math.hypot(max(0.0, x.ell_lo[0] - mv.delta_d), W * tl)
		} else {
			lb, _ = well_geodesic(max(0.0, x.ell_lo[r] + mv.h_lo[r]), W, pf_rate(pf, r), tl)
		}
		lb -= pf_eta(lb)
		if !(lb > dw) {
			others_ok = false
			break
		}
	}
	switch {
	case shared_ok && others_ok:
		out.verdict = .Certified_Win
	case !others_ok:
		out.verdict = .Uncertified_Route_Switch
	case:
		out.verdict = .Uncertified_Margin
	}
	return out
}

// ---------------------------------------------------------------- group exclusion

PF_Group_Envelope :: struct {
	center:       i32,
	radius:       f64, // >= max d(center, x) over the group (outward)
	well_min:     [PF_MAX_WELLS]f64, // <= min d(v_j, x) over the group (outward)
	well_max:     [PF_MAX_WELLS]f64, // >= max d(v_j, x) over the group (outward)
	u:            [PF_GROUP_SEM_DIM]f64, // semantic cap centre
	rho:          f64, // >= max angle(u, u_x) (outward)
	box_min:      [PF_GROUP_SEM_DIM]f64,
	box_max:      [PF_GROUP_SEM_DIM]f64,
	member_start: int,
	tree_root:    i32,
	root_h_min:   f64, // <= min d(tree_root, x), outward
	count:        int,
	dimension:    int,
	stamp:        Three_Cursor_Stamp,
	ready:        bool,
}

PF_Group_Query :: struct {
	q:          i32,
	hub_d:      [PF_MAX_WELLS]f64,
	hub_err:    [PF_MAX_WELLS]f64,
	hub_status: [PF_MAX_WELLS]Lookup_Status,
	stamp:      Three_Cursor_Stamp,
	ready:      bool,
}

PF_Group_Bound_Detail :: struct {
	lower:       f64,
	direct_lower: f64,
	theta_lower: f64,
	cap_score:   f64,
	box_score:   f64,
	valid:       bool,
}

pathfinder_group_query_init :: proc "contextless" (pf: ^Pathfinder, q: i32, query: ^PF_Group_Query) -> bool {
	query^ = {}
	if pf == nil || pf.forest == nil || q < 0 || int(q) >= pf.forest.count do return false
	query.q = q
	query.stamp = pf.forest.stamp
	if pf.base == .Hyperbolic_Hub {
		for j in 0 ..< pf.nwells {
			d, e, st := pf_struct(pf, q, pf.wells[j])
			query.hub_d[j] = d
			query.hub_err[j] = e
			query.hub_status[j] = st
			if st != .Present do return false
		}
	}
	query.ready = true
	return true
}

@(private)
pf_group_semantic_bounds :: proc "contextless" (uq: []f64, g: ^PF_Group_Envelope, use_dual: bool) -> (theta_lower, cap_score, box_score: f64, ok: bool) {
	dim := len(uq)
	if dim <= 0 || dim > PF_GROUP_SEM_DIM || dim != len(g.u[:dim]) || !g.ready do return 0, 1, 1, false
	th, et, valid := pf_angle(uq, g.u[:dim])
	if !valid do return 0, 1, 1, false
	angle_lo := max(0.0, th - et - g.rho - 16*U64_ROUNDOFF*(1+th+g.rho))
	cap_score = math.cos(angle_lo) + 16*U64_ROUNDOFF*(1+abs(angle_lo))
	box_score = 1
	if use_dual {
		sum, sum_abs := 0.0, 0.0
		for i in 0 ..< dim {
			a := uq[i] * g.box_min[i]
			b := uq[i] * g.box_max[i]
			v := max(a, b)
			sum += v
			sum_abs += abs(v)
		}
		box_score = sum + gamma_n(dim+2)*sum_abs + 16*U64_ROUNDOFF*(1+sum_abs)
	}
	upper_score := cap_score
	if use_dual do upper_score = min(cap_score, box_score)
	theta_lower = max(0.0, math.acos(clamp(upper_score, -1, 1)) - 32*U64_ROUNDOFF)
	return theta_lower, cap_score, box_score, true
}

@(private)
pf_group_structural_lower :: proc "contextless" (pf: ^Pathfinder, q: i32, g: ^PF_Group_Envelope, query: ^PF_Group_Query, exact_floor: bool) -> (f64, bool) {
	if !exact_floor || !g.ready {
		d, e, st := pf_struct(pf, q, g.center)
		if st != .Present do return 0, false
		return max(0.0, d-e-g.radius), true
	}
	if !stamp_fresh(g.stamp, pf.forest.stamp) do return 0, false
	if pf.base == .Tree_LCA {
		if !pf.forest.euler_valid || g.tree_root < 0 || int(g.tree_root) >= pf.forest.count do return 0, false
		inside := forest_is_ancestor(pf.forest, g.tree_root, q)
		if !inside {
			d, e, st := pf_struct(pf, q, g.tree_root)
			if st != .Present do return 0, false
			return max(0.0, d-e+g.root_h_min), true
		}
		d, e, st := pf_struct(pf, q, g.center)
		if st != .Present do return 0, false
		return max(0.0, d-e-g.radius), true
	}
	if pf.base == .Hyperbolic_Hub {
		if query == nil || !query.ready || query.q != q || !stamp_fresh(query.stamp, pf.forest.stamp) do return 0, false
		lower := 0.0
		d, e, st := pf_struct(pf, q, g.center)
		if st != .Present do return 0, false
		lower = max(0.0, d-e-g.radius)
		for j in 0 ..< pf.nwells {
			if query.hub_status[j] != .Present do return 0, false
			lo := max(0.0, query.hub_d[j]-query.hub_err[j]-g.well_max[j])
			lo = max(lo, max(0.0, g.well_min[j]-(query.hub_d[j]+query.hub_err[j])))
			lower = max(lower, lo)
		}
		return max(0.0, lower-32*U64_ROUNDOFF*(1+lower)), true
	}
	return 0, false
}

@(private)
pathfinder_group_bound_detail :: proc "contextless" (pf: ^Pathfinder, q: i32, uq: []f64, g: ^PF_Group_Envelope, query: ^PF_Group_Query, exact_floor, use_dual: bool) -> PF_Group_Bound_Detail {
	out: PF_Group_Bound_Detail
	if pf == nil || g == nil || pf.forest == nil || q < 0 || int(q) >= pf.forest.count do return out
	if g.ready && !stamp_fresh(g.stamp, pf.forest.stamp) do return out // stale envelopes fail open
	theta, cap_score, box_score, ok := pf_group_semantic_bounds(uq, g, use_dual)
	if !ok {
		// Legacy Sprint-2 envelopes did not carry a semantic dimension or explicit validity bit.
		if g.ready do return out
		th, et, valid := pf_angle(uq, g.u[:len(uq)])
		if !valid do return out
		theta = max(0.0, th-et-g.rho)
		cap_score = math.cos(theta)
		box_score = cap_score
	}
	direct, valid := pf_group_structural_lower(pf, q, g, query, exact_floor)
	if !valid do return out
	W := pf.W
	best := math.hypot(direct, W*theta)
	if exact_floor && g.ready && pf.base == .Tree_LCA {
		f := pf.forest
		root := g.tree_root
		inside := forest_is_ancestor(f, root, q)
		if inside {
			mroot := pf.depth_rate[min(int(f.depth[root]), PF_MAX_DEPTH-1)]
			vbest, _ := well_geodesic(direct, W, mroot, theta)
			best = min(best, vbest)
			for v := root; v >= 0; v = f.parent[v] {
				d1,e1,s1 := pf_struct(pf,q,v)
				d2,e2,s2 := pf_struct(pf,v,root)
				if s1 != .Present || s2 != .Present do return out
				ell := max(0.0,d1-e1)+max(0.0,d2-e2)+g.root_h_min
				m := pf.depth_rate[min(int(f.depth[v]),PF_MAX_DEPTH-1)]
				cost,_ := well_geodesic(ell,W,m,theta)
				best = min(best,cost)
			}
		} else {
			a := forest_lca(f,q,root)
			for v := a; v >= 0; v = f.parent[v] {
				d1,e1,s1 := pf_struct(pf,q,v)
				d2,e2,s2 := pf_struct(pf,v,root)
				if s1 != .Present || s2 != .Present do return out
				ell := max(0.0,d1-e1)+max(0.0,d2-e2)+g.root_h_min
				m := pf.depth_rate[min(int(f.depth[v]),PF_MAX_DEPTH-1)]
				cost,_ := well_geodesic(ell,W,m,theta)
				best = min(best,cost)
			}
		}
	} else if exact_floor && g.ready && pf.base == .Hyperbolic_Hub {
		if query == nil || !query.ready || query.q != q do return out
		for j in 0 ..< pf.nwells {
			ell := max(0.0, query.hub_d[j]-query.hub_err[j])+g.well_min[j]
			cost,_ := well_geodesic(ell,W,pf.rates[j],theta)
			best = min(best,cost)
		}
	} else {
		for j in 0 ..< pf.nwells {
			d1,e1: f64
			if pf.base == .Hyperbolic_Hub && query != nil && query.ready && query.q == q {
				d1,e1 = query.hub_d[j],query.hub_err[j]
			} else {
				st: Lookup_Status
				d1,e1,st = pf_struct(pf,q,pf.wells[j])
				if st != .Present do return out
			}
			ell := max(0.0,d1-e1+g.well_min[j])
			cost,_ := well_geodesic(ell,W,pf.rates[j],theta)
			best = min(best,cost)
		}
	}
	out.lower = max(0.0,best-pf_eta(best))
	out.direct_lower = direct
	out.theta_lower = theta
	out.cap_score = cap_score
	out.box_score = box_score
	out.valid = true
	return out
}

// Lower bound on D_PF(q, x) for every member. Legacy Sprint-2 envelopes remain supported.
pathfinder_group_lower_bound :: proc "contextless" (pf: ^Pathfinder, q: i32, uq: []f64, g: ^PF_Group_Envelope) -> f64 {
	query: PF_Group_Query
	query_ptr: ^PF_Group_Query
	if pf.base == .Hyperbolic_Hub && pathfinder_group_query_init(pf,q,&query) do query_ptr = &query
	detail := pathfinder_group_bound_detail(pf,q,uq,g,query_ptr,true,true)
	return detail.lower
}

// Entity-level entry: resolve both entities in the hierarchy registry and evaluate in the
// pathfinder's own frame. Absent (unknown entity or revision) and Cross_Frame_Incomparable (no
// occurrence in this frame) are returned unchanged; a DAG entity with several handles in the frame
// is the disjunctive min over its anchors.
pathfinder_distance_entities :: proc(pf: ^Pathfinder, hm: ^Hierarchy_Map, frame: Frame_ID, q: Entity_ID, uq: []f64, x: Entity_ID, ux: []f64, hier: Hierarchy_ID, rev: Revision_ID) -> (r: PF_Result) {
	r.D = math.inf_f64(1)
	r.lo = r.D
	r.hi = r.D
	if int(frame) >= hm.frame_count || hm.frames[frame] != pf.forest {
		r.status = .Invalid_State
		return r
	}
	lq, sq := hierarchy_lookup(hm, q, hier, rev)
	if sq != .Present {
		r.status = sq
		return r
	}
	lx, sx := hierarchy_lookup(hm, x, hier, rev)
	if sx != .Present {
		r.status = sx
		return r
	}
	xs: [8]i32
	nx := 0
	for h in lx do if h.frame == frame && nx < len(xs) {
		xs[nx] = h.node
		nx += 1
	}
	have_q := false
	for h in lq do if h.frame == frame do have_q = true
	if !have_q || nx == 0 {
		r.status = .Cross_Frame_Incomparable
		return r
	}
	first := true
	for h in lq {
		if h.frame != frame do continue
		for i in 0 ..< nx {
			c := pathfinder_distance(pf, h.node, uq, xs[i], ux)
			if c.status != .Present do return c
			if first || c.D < r.D {
				lo, hi := min(r.lo, c.lo), min(r.hi, c.hi)
				r = c
				r.lo, r.hi = lo, hi
			} else {
				r.lo = min(r.lo, c.lo)
				r.hi = min(r.hi, c.hi)
			}
			first = false
		}
	}
	return r
}
